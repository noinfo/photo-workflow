#if canImport(CoreImage)
import CoreImage
import Foundation

/// A photo opened for editing: every change develops the RAW again and puts the match on top.
///
/// All of it runs on the GPU. Keep this object while the photo is open, and give it a context that caches
/// intermediates: then Core Image reads the RAW only once.
public final class EditablePhoto {
    private let url: URL, filter: CIRAWFilter
    private let width: Int, height: Int
    private let exposure: Float, temperature: Float, tint: Float
    private var match: (fit: MatchFit, gain: CIImage)?

    /// `fit` and `finished`, the image from `matchedImage`, are nil for a RAW without a JPEG.
    public init(_ url: URL, longEdge: Int, match: (fit: MatchFit, finished: CIImage)?, context: CIContext) throws {
        self.url = url
        filter = try neutralFilter(url)
        filter.scaleFactor = min(1, Float(longEdge) / Float(max(filter.nativeSize.width, filter.nativeSize.height)))
        (exposure, temperature, tint) = (filter.exposure, filter.neutralTemperature, filter.neutralTint)
        let size = try match?.finished.extent.size ?? developed(filter, url).extent.size
        (width, height) = (Int(size.width), Int(size.height))
        if let match {
            func pixels(_ image: CIImage) throws -> FloatImage {
                try floatPixels(image, width: width, height: height, context: context)
            }
            // Measured on what this object itself shows, so that without edits the result is the finished match.
            let cube = try pixels(placed(raw(), match.fit, gain: CIImage(color: .white).cropped(to: bounds)))
            self.match = try (match.fit, GainMap(cube: cube, finished: pixels(match.finished)).image)
        }
    }

    private var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }

    private func raw() throws -> CIImage { try resized(developed(filter, url), width: width, height: height) }

    private func placed(_ raw: CIImage, _ fit: MatchFit, gain: CIImage) throws -> CIImage {
        try matched(applying(fit.lut, to: raw), fit.alignment, gain: gain)
    }

    /// `exposure` is in stops. All others go from -100 to 100, `warmth` toward yellow and `tint` toward magenta.
    /// Highlights and shadows go under the match like the exposure, contrast on top of it.
    public func image(
        exposure: Double = 0, contrast: Double = 0, highlights: Double = 0, shadows: Double = 0,
        warmth: Double = 0, tint: Double = 0
    ) throws -> CIImage {
        filter.exposure = self.exposure + Float(exposure)
        // In mired, where equal steps look equally big in any light. 100 is about from daylight to shade.
        let warmer = 1e6 / min(max(1e6 / temperature - Float(warmth) * 0.6, 20), 500)
        filter.neutralTemperature = warmth == 0 ? temperature : warmer
        filter.neutralTint = self.tint + Float(tint)
        var image = try raw()
        if highlights != 0 || shadows != 0 {
            var darker = image
            if highlights < 0 {
                // Developed darker, because only the decoder still has what is above white.
                filter.exposure += Float(highlights / 100 * highlightStops)
                darker = try raw()
            }
            image = try toned(image, darker: darker, highlights: highlights, shadows: shadows)
        }
        if let match { image = try placed(image, match.fit, gain: match.gain) }
        return try contrast == 0 ? image : contrasted(image, contrast)
    }
}

/// How much darker -100 makes the brightest areas. With 2 stops, light gray would end up brighter than white.
let highlightStops = 1.5

/// Highlights and shadows, blended in by how bright a pixel is, so that middle tones hardly move.
/// `darker` is the same photo with the exposure for these highlights, used only when they are negative.
func toned(_ image: CIImage, darker: CIImage, highlights: Double, shadows: Double) throws -> CIImage {
    let linear = CGColorSpace(name: CGColorSpace.linearDisplayP3)!
    let amounts = CIVector(x: highlights / 100, y: shadows / 100)
    guard let input = image.matchedFromWorkingSpace(to: linear), let darker = darker.matchedFromWorkingSpace(to: linear),
          let output = try kernel("toned").apply(
              extent: image.extent, roiCallback: { $1 }, arguments: [input, darker, amounts]
          )?.matchedToWorkingSpace(from: linear)
    else { throw CocoaError(.featureUnsupported) }
    return output
}

/// An S-curve that keeps black, middle gray and white where they are.
func contrasted(_ image: CIImage, _ contrast: Double) throws -> CIImage {
    guard let input = image.matchedFromWorkingSpace(to: matchSpace),
          let output = try kernel("contrasted").apply(
              extent: image.extent, roiCallback: { $1 }, arguments: [input, CIVector(x: contrast / 100, y: 0)]
          )?.matchedToWorkingSpace(from: matchSpace)
    else { throw CocoaError(.featureUnsupported) }
    return output
}

/// `Alignment.warped` and `GainMap.apply` in one step on the GPU. `cube` is the photo after the color cube.
func matched(_ cube: CIImage, _ alignment: Alignment, gain: CIImage) throws -> CIImage {
    let size = cube.extent.size, terms = alignment.terms.map { CGFloat($0) }
    let reach = alignment.largestOffset(width: Int(size.width), height: Int(size.height)) * max(size.width, size.height) + 2
    let linear = CGColorSpace(name: CGColorSpace.linearDisplayP3)!
    guard let input = cube.clampedToExtent().matchedFromWorkingSpace(to: linear),
          let output = try kernel("matched").apply(
              extent: cube.extent, roiCallback: { $0 == 0 ? $1.insetBy(dx: -reach, dy: -reach) : $1 },
              arguments: [input, gain, CIVector(x: size.width, y: size.height), CIVector(x: terms[0], y: terms[1]),
                          CIVector(x: terms[2], y: terms[3], z: terms[4])]
          )?.matchedToWorkingSpace(from: linear)
    else { throw CocoaError(.featureUnsupported) }
    return output
}

/// Compiled when first used, because Swift packages cannot build Core Image kernels.
/// 0.004 is `GainMap.floor`. The alignment counts y from the top, Core Image from the bottom.
private let kernels = Result {
    try CIKernel.kernels(withMetalString: """
        #include <CoreImage/CoreImage.h>
        using namespace metal;

        [[stitchable]] float4 matched(
            coreimage::sampler photo, coreimage::sampler gain, float2 size, float2 shift, float3 stretch,
            coreimage::destination dest
        ) {
            float2 position = dest.coord();
            float unit = max(size.x, size.y) / 2;
            float2 u = (position - size / 2) / unit * float2(1, -1);
            float r2 = dot(u, u);
            float2 offset = (shift + u * (stretch.x + r2 * (stretch.y + r2 * stretch.z))) * float2(1, -1) * unit;
            float3 color = photo.sample(photo.transform(position + offset)).rgb;
            float3 factor = gain.sample(gain.transform(position)).rgb;
            return float4((color + 0.004) * factor - 0.004, 1);
        }

        [[stitchable]] float4 toned(
            coreimage::sampler photo, coreimage::sampler darker, float2 amounts, coreimage::destination dest
        ) {
            float3 color = photo.sample(photo.transform(dest.coord())).rgb;
            float brightness = pow(clamp(max(color.r, max(color.g, color.b)), 0.0, 1.0), 1 / 2.2);
            float bright = smoothstep(0.3, 1.0, brightness), dark = 1 - smoothstep(0.0, 0.7, brightness);
            if (amounts.x < 0) {
                color = mix(color, darker.sample(darker.transform(dest.coord())).rgb, bright);
            } else {
                color *= exp2(0.75 * amounts.x * bright);
            }
            return float4(color * exp2(1.5 * amounts.y * dark), 1);
        }

        [[stitchable]] float4 contrasted(coreimage::sampler photo, float2 amount, coreimage::destination dest) {
            float3 color = clamp(photo.sample(photo.transform(dest.coord())).rgb, 0.0, 1.0);
            return float4(color + 0.8 * amount.x * color * (1 - color) * (2 * color - 1), 1);
        }
        """)
}

private func kernel(_ name: String) throws -> CIKernel {
    guard let kernel = try kernels.get().first(where: { $0.name == name }) else { throw CocoaError(.featureUnsupported) }
    return kernel
}

extension GainMap {
    /// The factors as they are, without a color space that would convert them.
    var image: CIImage {
        let gains = gains, width = width
        let rgba: [Float] = parallelRows(height, width: width * 4) { row, out in
            for x in 0..<width {
                let gain = gains[row * width + x]
                for channel in 0..<3 { out[x * 4 + channel] = gain[channel] }
                out[x * 4 + 3] = 1
            }
        }
        return CIImage(
            bitmapData: rgba.withUnsafeBytes { Data($0) }, bytesPerRow: width * 16,
            size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: nil
        )
    }
}
#endif
