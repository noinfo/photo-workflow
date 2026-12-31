#if canImport(CoreImage)
import CoreImage
import CoreVideo
import Foundation

/// A photo opened for editing: every change develops the RAW again and puts the match on top.
///
/// All of it runs on the GPU. Keep this object while the photo is open, and give it a context that caches
/// intermediates: then Core Image reads the RAW only once.
public final class EditablePhoto {
    private let url: URL, filter: CIRAWFilter
    private let width: Int, height: Int
    private let exposure: Float, tint: Float
    /// The white balance the camera chose, in kelvin.
    public let temperature: Float
    /// How much warmer the light is than the decoder can balance out, in mired.
    private var warmerLight: Float = 0
    private var match: (fit: MatchFit, map: GainMap, gain: CIImage)?
    /// Only for an enlarged one: the photo it was made from.
    private var small: EditablePhoto?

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
            let map = try GainMap(cube: cube, finished: pixels(match.finished))
            self.match = (match.fit, map, map.image)
        }
    }

    /// The same photo with all pixels of the RAW, to look at a part of it or to export it. Not for the eyedropper.
    ///
    /// The colors still come from the small one. `camera` is the camera JPEG at full size: noise and fine detail are
    /// brought to its level. Without it, or if it is smaller than the RAW, they stay as they are in the RAW.
    public func enlarged(camera: CIImage?, context: CIContext) throws -> EditablePhoto {
        try EditablePhoto(enlarging: self, camera: camera, context: context)
    }

    private init(enlarging small: EditablePhoto, camera: CIImage?, context: CIContext) throws {
        self.small = small
        url = small.url
        filter = try neutralFilter(url)
        (exposure, temperature, tint) = (small.exposure, small.temperature, small.tint)
        let own = try MatchCore.developed(filter, url).extent.size
        let camera = camera.flatMap { $0.extent.width > 0.95 * own.width && $0.extent.height > 0.95 * own.height ? $0 : nil }
        // A few pixels more or less are normal. The size of the JPEG, so that both show noise equally fine.
        let size = camera?.extent.size ?? own
        (width, height) = (Int(size.width), Int(size.height))
        guard let match = small.match else { return }
        let scale = CGAffineTransform(scaleX: size.width / CGFloat(small.width), y: size.height / CGFloat(small.height))
        let gain = match.gain.clampedToExtent().transformed(by: scale).cropped(to: bounds)
        self.match = (match.fit, match.map, gain)
        guard let camera else { return }
        // Measured in nine places, like in `matchedImage`, but put on as factors, so that edits cannot bring the noise back.
        let photo = try placed(raw(), match.fit, gain: gain), w = min(640, width / 6), h = min(640, height / 6)
        var pieces: [(matched: FloatImage, jpeg: FloatImage)] = []
        for row in 0..<3 { for column in 0..<3 {
            let area = CGRect(x: (width - w) * column / 2, y: (height - h) * row / 2, width: w, height: h)
            func piece(_ image: CIImage) throws -> FloatImage {
                try floatPixels(image.cropped(to: area), width: w, height: h, context: context)
            }
            try pieces.append((piece(photo), piece(camera)))
        } }
        let factors = try DetailTransfer(pieces: pieces).factors(for: photo, times: gain)
        self.match = (match.fit, match.map, try stored(factors, context: context))
    }

    /// Width divided by height.
    public var aspect: Double { Double(width) / Double(height) }

    private var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }

    private func raw() throws -> CIImage {
        let image = try resized(developed(filter, url), width: width, height: height)
        guard warmerLight != 0 else { return image }
        // How red and blue change against green in the glow of a hot body, by Wien's law.
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: CGFloat(exp(-0.0031 * warmerLight)), y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(exp(0.0053 * warmerLight)), w: 0),
        ])
    }

    private func placed(_ raw: CIImage, _ fit: MatchFit, gain: CIImage) throws -> CIImage {
        try matched(applying(fit.lut, to: raw), fit.alignment, gain: gain)
    }

    /// Without the match.
    private func rawImage(exposure: Double, warmth: Double, tint: Double) throws -> CIImage {
        filter.exposure = self.exposure + Float(exposure)
        // In mired, where equal steps look equally big in any light. A lamp can need more than 300 to turn neutral if the
        // camera was set to daylight. The decoder stops at 2000 kelvin.
        let light = 1e6 / temperature - Float(warmth) * 5, decoded = min(max(light, 20), 500)
        filter.neutralTemperature = warmth == 0 ? temperature : 1e6 / decoded
        warmerLight = warmth == 0 ? 0 : light - decoded
        filter.neutralTint = self.tint + Float(tint) * 1.5
        return try raw()
    }

    /// `exposure` is in stops. All others go from -100 to 100, `warmth` toward yellow and `tint` toward magenta.
    /// Highlights and shadows go under the match like the exposure, contrast and clarity on top of it.
    public func image(
        exposure: Double = 0, contrast: Double = 0, highlights: Double = 0, shadows: Double = 0,
        warmth: Double = 0, tint: Double = 0, clarity: Double = 0
    ) throws -> CIImage {
        func steps(_ photo: EditablePhoto, guide: CIImage?) throws -> (raw: CIImage, finished: CIImage) {
            try photo.beforeClarity(
                exposure: exposure, contrast: contrast, highlights: highlights, shadows: shadows, warmth: warmth, tint: tint,
                guide: guide
            )
        }
        // The surroundings of a pixel are looked up in the small photo. Otherwise a zoomed-in part would need the whole
        // RAW at full size for every change.
        let needsGuide = highlights != 0 || shadows != 0 || clarity != 0
        let guide = try needsGuide ? small.map { try steps($0, guide: nil) } : nil
        let image = try steps(self, guide: guide?.raw).finished
        return try clarity == 0 ? image : clarified(image, clarity, guide: guide?.finished)
    }

    private func beforeClarity(
        exposure: Double, contrast: Double, highlights: Double, shadows: Double, warmth: Double, tint: Double, guide: CIImage?
    ) throws -> (raw: CIImage, finished: CIImage) {
        let raw = try rawImage(exposure: exposure, warmth: warmth, tint: tint)
        var image = raw
        if highlights != 0 || shadows != 0 {
            var darker = image
            if highlights < 0 {
                // Developed darker, because only the decoder still has what is above white.
                filter.exposure += Float(highlights / 100 * highlightStops)
                darker = try self.raw()
            }
            image = try toned(image, darker: darker, highlights: highlights, shadows: shadows, guide: guide)
        }
        if let match { image = try placed(image, match.fit, gain: match.gain) }
        if contrast != 0 { image = try contrasted(image, contrast) }
        return (raw, image)
    }

    /// The warmth and tint that make a spot gray. `spot` goes from 0 to 1, from the top left, the others are what is set
    /// now. Finds nil if the spot shows no color cast to remove, because it is gray already or burned out. `trace` says
    /// for the log how it got there.
    ///
    /// The sliders besides these are left out, because they keep gray gray, or nearly so.
    public func whiteBalance(
        at spot: CGPoint, exposure: Double = 0, warmth: Double, tint: Double, context: CIContext
    ) throws -> (found: (warmth: Double, tint: Double)?, trace: String) {
        // Large enough to average out noise, small enough to aim at a shirt button.
        let side = min(max(5, max(width, height) / 100), width, height)
        func start(_ center: Double, _ size: Int) -> Int { min(max(Int(center) - side / 2, 0), size - side) }
        let center = SIMD2(Double(spot.x) * Double(width), Double(spot.y) * Double(height))
        // Before the match moved it.
        let half = SIMD2(Double(width), Double(height)) / 2, unit = max(half.x, half.y)
        let source = center + (match?.fit.alignment.offset((center - half) / unit) ?? .zero) * unit
        let area = CGRect(x: start(source.x, width), y: height - side - start(source.y, height), width: side, height: side)
        let gain = match?.map.cropped(x: start(center.x, width), y: start(center.y, height), width: side, height: side)
        // Tries many settings, so the GPU only develops the spot, and the match is put on here.
        func color(_ place: SIMD2<Double>, _ darker: Double) throws -> (cast: SIMD2<Double>, brightest: Double) {
            var image = try rawImage(exposure: exposure - darker, warmth: place.x, tint: place.y)
            if let match { image = applying(match.fit.lut, to: image) }
            var pixels = try floatPixels(image.cropped(to: area), width: side, height: side, context: context)
            if let gain { pixels = gain.apply(to: pixels) }
            func mean(_ plane: Plane) -> Double { Double(plane.values.reduce(0, +)) / Double(plane.values.count) }
            let light = mean(pixels.planes[0]), blue = mean(pixels.planes[1]), red = mean(pixels.planes[2])
            let green = -(Double(FloatImage.red) * red + Double(FloatImage.blue) * blue) / Double(FloatImage.green)
            let brightest = light + max(red, green, blue)
            // Relative, or dark would count as gray.
            return (SIMD2(blue, red) / max(brightest, 0.05), brightest)
        }
        func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(3)).locale(Locale(identifier: "en"))) }
        // What is burned out in the photo looks white in any light, and close to that all colors look pale. The RAW often
        // still knows them.
        let start = SIMD2(warmth, tint), burnedOut = 0.85
        var closest: SIMD2<Double>?, trace: [String] = []
        for darker in 0...8 {
            let before = try color(start, Double(darker))
            trace.append("\(darker) stops darker: light \(text(before.brightest)), blue \(text(before.cast.x)), red \(text(before.cast.y))")
            let found = try neutralBalance(from: start) {
                let tried = try color($0, Double(darker))
                return tried.brightest < burnedOut ? tried.cast : nil
            }
            guard let found else { continue }
            trace.append("closest \(found.place.x) \(found.place.y) with \(text(found.cast))")
            if found.place != start {
                if found.cast < neutralEnough { return ((found.place.x, found.place.y), trace.joined(separator: ", ")) }
                closest = closest ?? found.place
            }
            // Some looks end below full white, so a light spot that does not react can be burned out too.
            guard before.brightest > 0.7 else { break }
        }
        return (closest.map { ($0.x, $0.y) }, trace.joined(separator: ", "))
    }
}

/// How much darker -100 makes the brightest areas.
let highlightStops = 2.0

/// Highlights and shadows, blended in by how bright the surroundings of a pixel are. So fine detail keeps its
/// contrast, and middle tones hardly move.
/// `darker` is the same photo with the exposure for these highlights, used only when they are negative.
/// `guide` is a smaller version of `image` to find the surroundings in.
func toned(
    _ image: CIImage, darker: CIImage, highlights: Double, shadows: Double, guide: CIImage? = nil
) throws -> CIImage {
    let linear = CGColorSpace(name: CGColorSpace.linearDisplayP3)!
    let amounts = CIVector(x: highlights / 100, y: shadows / 100)
    guard let input = image.matchedFromWorkingSpace(to: linear), let darker = darker.matchedFromWorkingSpace(to: linear),
          let guide = (guide ?? image).matchedFromWorkingSpace(to: linear),
          let output = try kernel("toned").apply(
              extent: image.extent, roiCallback: { $1 },
              arguments: [input, darker, surroundings(guide, edge: 0.003, for: image.extent), amounts]
          )?.matchedToWorkingSpace(from: linear)
    else { throw CocoaError(.featureUnsupported) }
    return output
}

/// For each place the factor and offset that turn a pixel's brightness into that of its surroundings. A guided
/// filter: it smooths texture but stops at strong edges, where a plain blur would leave halos. `edge` is the variance
/// in brightness from which something counts as one.
///
/// The result is for a photo of the size `extent`, whatever size `linear` has.
///
/// Cropped at the end, because a kernel sometimes read the endless result of the blur at the wrong scale.
private func surroundings(_ linear: CIImage, edge: Double, for extent: CGRect) throws -> CIImage {
    let size = linear.extent.size, scale = min(1, 256 / max(size.width, size.height))
    func measured(_ name: String, _ image: CIImage, _ extent: CGRect, _ more: [Any] = []) throws -> CIImage {
        guard let output = try kernel(name).apply(extent: extent, roiCallback: { $1 }, arguments: [image] + more) else {
            throw CocoaError(.featureUnsupported)
        }
        return output
    }
    let small = CGRect(x: 0, y: 0, width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    let brightness = try measured("brightness", linear, linear.extent).clampedToExtent()
        .transformed(by: .init(scaleX: scale, y: scale)).applyingGaussianBlur(sigma: 5).cropped(to: small)
    return try measured("smoothing", brightness, small, [CIVector(x: edge, y: 0)]).clampedToExtent()
        .applyingGaussianBlur(sigma: 5)
        .transformed(by: .init(scaleX: extent.width / size.width / scale, y: extent.height / size.height / scale))
        .cropped(to: extent)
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

/// Makes the difference between a pixel and its surroundings bigger or smaller, most of all in middle tones.
func clarified(_ image: CIImage, _ clarity: Double, guide: CIImage? = nil) throws -> CIImage {
    let linear = CGColorSpace(name: CGColorSpace.linearDisplayP3)!
    guard let input = image.matchedFromWorkingSpace(to: linear),
          let guide = (guide ?? image).matchedFromWorkingSpace(to: linear),
          let output = try kernel("clarified").apply(
              extent: image.extent, roiCallback: { $1 },
              arguments: [input, surroundings(guide, edge: 0.005, for: image.extent), CIVector(x: clarity / 100, y: 0)]
          )?.matchedToWorkingSpace(from: linear)
    else { throw CocoaError(.featureUnsupported) }
    return output
}

/// `Alignment.warped` and `GainMap.apply` in one step on the GPU. `cube` is the photo after the color cube.
func matched(_ cube: CIImage, _ alignment: Alignment, gain: CIImage) throws -> CIImage {
    let size = cube.extent.size, terms = alignment.terms.map { CGFloat($0) }
    let reach = alignment.largestOffset(width: Int(size.width), height: Int(size.height)) * max(size.width, size.height) + 2
    let linear = CGColorSpace(name: CGColorSpace.linearDisplayP3)!
    let around = cube.extent.insetBy(dx: -reach, dy: -reach).integral
    guard let input = cube.clampedToExtent().cropped(to: around).matchedFromWorkingSpace(to: linear),
          let output = try kernel("matched").apply(
              extent: cube.extent, roiCallback: { $0 == 0 ? $1.insetBy(dx: -reach, dy: -reach) : $1 },
              arguments: [input, gain, CIVector(x: size.width, y: size.height), CIVector(x: terms[0], y: terms[1]),
                          CIVector(x: terms[2], y: terms[3], z: terms[4])]
          )?.matchedToWorkingSpace(from: linear)
    else { throw CocoaError(.featureUnsupported) }
    return output
}

extension DetailTransfer {
    /// `apply` on the GPU. Returns the factors that `matched` puts on the photo instead of `gain` to get the same result.
    /// `photo` already has `gain`.
    func factors(for photo: CIImage, times gain: CIImage) throws -> CIImage {
        let extent = photo.extent
        func run(_ name: String, _ arguments: [Any], reach: CGFloat = 0) throws -> CIImage {
            let table = CGRect(x: 0, y: 0, width: Self.bins, height: 1)
            guard let output = try kernel(name).apply(
                // Only the last step has a table, in the fifth place.
                extent: extent, roiCallback: { $0 == 4 ? table : $1.insetBy(dx: -reach, dy: -reach) }, arguments: arguments
            ) else { throw CocoaError(.featureUnsupported) }
            return output
        }
        func smoothed(_ image: CIImage, _ step: Int) throws -> CIImage {
            let step = CGFloat(step)
            let across = try run("spline", [image.clampedToExtent(), CIVector(x: step, y: 0)], reach: 2 * step)
            return try run("spline", [across.clampedToExtent(), CIVector(x: 0, y: step)], reach: 2 * step)
        }
        guard let encoded = photo.matchedFromWorkingSpace(to: matchSpace) else { throw CocoaError(.featureUnsupported) }
        var smoother = [try run("planes", [encoded])]
        for level in 0..<Self.levels { smoother.append(try smoothed(smoother[level], 1 << level)) }
        var sum = smoother[Self.levels]
        for level in 0..<Self.levels {
            let fine = smoother[level], coarse = smoother[level + 1]
            let power = try smoothed(smoothed(run("power", [fine, coarse]), 1 << level), 2 << level)
            let table: [Float] = (0..<Self.bins).flatMap { bin -> [Float] in (0..<3).map { gains[$0][level][bin] } + [1] }
            let image = CIImage(
                bitmapData: table.withUnsafeBytes { Data($0) }, bytesPerRow: Self.bins * 16,
                size: CGSize(width: Self.bins, height: 1), format: .RGBAf, colorSpace: nil
            )
            sum = try run("addBand", [sum, fine, coarse, power, image])
        }
        return try run("factors", [sum, encoded, gain])
    }
}

/// Calculated once and kept, in memory that the GPU uses directly: about 160 MB for 20 megapixels.
private func stored(_ image: CIImage, context: CIContext) throws -> CIImage {
    var buffer: CVPixelBuffer?
    let options: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true]
    CVPixelBufferCreate(
        nil, Int(image.extent.width), Int(image.extent.height), kCVPixelFormatType_64RGBAHalf, options as CFDictionary, &buffer
    )
    // The same space in and out, so the numbers stay as they are.
    guard let buffer, let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { throw MatchError.renderFailed }
    let target = CIRenderDestination(pixelBuffer: buffer)
    target.colorSpace = space
    _ = try context.startTask(toRender: image, to: target).waitUntilCompleted()
    return CIImage(cvPixelBuffer: buffer, options: [.colorSpace: space])
}

/// Compiled when first used, because Swift packages cannot build Core Image kernels.
/// Each kernel is compiled on its own. Core Image cannot always tell kernels from the same text apart, and then runs one
/// with the inputs of another: the colors are wrong, or Metal's checks stop the app.
/// 0.004 is `GainMap.floor`. The steps from "planes" on are those of `DetailTransfer.apply`. The alignment counts y from the top, Core Image from the bottom.
private let kernels = Result<[CIKernel], any Error> {
    let parts = """
        #include <CoreImage/CoreImage.h>
        using namespace metal;

        static float lightness(float3 color) {
            return pow(clamp(max(color.r, max(color.g, color.b)), 0.0, 1.0), 1 / 2.2);
        }

        static float3 decoded(float3 color) {
            float3 c = clamp(color, 0.0, 1.0);
            return select(pow((c + 0.055) / 1.055, float3(2.4)), c / 12.92, c <= 0.04045);
        }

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
            coreimage::sampler photo, coreimage::sampler darker, coreimage::sampler surroundings, float2 amounts,
            coreimage::destination dest
        ) {
            float3 color = photo.sample(photo.transform(dest.coord())).rgb;
            float2 local = surroundings.sample(surroundings.transform(dest.coord())).rg;
            float around = clamp(local.x * lightness(color) + local.y, 0.0, 1.0);
            if (amounts.x < 0) {
                // The most that can be blended in without light gray ending up brighter than white.
                float darkest = exp2(\(highlightStops) * amounts.x), linear = pow(around, 2.2);
                float curve = pow(1 + (1 / (darkest * darkest * darkest) - 1) * linear * linear * linear, -1 / 3.0);
                color = mix(color, darker.sample(darker.transform(dest.coord())).rgb, (1 - curve) / (1 - darkest));
            } else {
                color *= exp2(0.75 * amounts.x * smoothstep(0.3, 1.0, around));
            }
            return float4(color * exp2(2.25 * amounts.y * (1 - smoothstep(0.0, 0.8, around))), 1);
        }

        [[stitchable]] float4 brightness(coreimage::sampler photo, coreimage::destination dest) {
            float value = lightness(photo.sample(photo.transform(dest.coord())).rgb);
            return float4(value, value * value, 0, 1);
        }

        [[stitchable]] float4 smoothing(coreimage::sampler blurred, float2 edge, coreimage::destination dest) {
            float2 mean = blurred.sample(blurred.transform(dest.coord())).rg;
            float spread = max(mean.y - mean.x * mean.x, 0.0), keep = spread / (spread + edge.x);
            return float4(keep, mean.x * (1 - keep), 0, 1);
        }

        [[stitchable]] float4 clarified(
            coreimage::sampler photo, coreimage::sampler surroundings, float2 amount, coreimage::destination dest
        ) {
            float3 color = photo.sample(photo.transform(dest.coord())).rgb;
            float2 local = surroundings.sample(surroundings.transform(dest.coord())).rg;
            float own = lightness(color), around = clamp(local.x * own + local.y, 0.0, 1.0);
            float wanted = clamp(own + amount.x * (amount.x > 0 ? 1.3 : 1.0) * 4 * around * (1 - around) * (own - around), 0.0, 1.0);
            return float4(color * pow(wanted / max(own, 0.001), 2.2), 1);
        }

        [[stitchable]] float4 contrasted(coreimage::sampler photo, float2 amount, coreimage::destination dest) {
            float3 color = clamp(photo.sample(photo.transform(dest.coord())).rgb, 0.0, 1.0);
            return float4(color + 0.8 * amount.x * color * (1 - color) * (2 * color - 1), 1);
        }

        [[stitchable]] float4 planes(coreimage::sampler photo, coreimage::destination dest) {
            float3 color = photo.sample(photo.transform(dest.coord())).rgb;
            float light = dot(color, float3(0.229, 0.692, 0.079));
            return float4(light, color.b - light, color.r - light, 1);
        }

        [[stitchable]] float4 spline(coreimage::sampler image, float2 step, coreimage::destination dest) {
            float2 place = dest.coord();
            float3 near = image.sample(image.transform(place - step)).rgb + image.sample(image.transform(place + step)).rgb;
            float3 far = image.sample(image.transform(place - 2 * step)).rgb + image.sample(image.transform(place + 2 * step)).rgb;
            return float4((far + 4 * near + 6 * image.sample(image.transform(place)).rgb) / 16, 1);
        }

        [[stitchable]] float4 power(coreimage::sampler fine, coreimage::sampler coarse, coreimage::destination dest) {
            // In levels of 8 bits, because the plain numbers are too small for half precision.
            float3 band = fine.sample(fine.transform(dest.coord())).rgb - coarse.sample(coarse.transform(dest.coord())).rgb;
            return float4(band * band * 255 * 255, 1);
        }

        [[stitchable]] float4 addBand(
            coreimage::sampler sum, coreimage::sampler fine, coreimage::sampler coarse, coreimage::sampler power,
            coreimage::sampler table, coreimage::destination dest
        ) {
            float3 band = fine.sample(fine.transform(dest.coord())).rgb - coarse.sample(coarse.transform(dest.coord())).rgb;
            float3 levels = sqrt(max(power.sample(power.transform(dest.coord())).rgb, float3(0)));
            float3 position = clamp(2 * log2(max(levels, float3(0.25)) / 0.25), 0.0, 15.0);
            float3 low = min(floor(position), float3(14)), gain;
            for (int i = 0; i < 3; i++) {
                float a = table.sample(table.transform(float2(low[i] + 0.5, 0.5)))[i];
                float b = table.sample(table.transform(float2(low[i] + 1.5, 0.5)))[i];
                gain[i] = mix(a, b, position[i] - low[i]);
            }
            return float4(sum.sample(sum.transform(dest.coord())).rgb + band * gain, 1);
        }

        [[stitchable]] float4 factors(
            coreimage::sampler planes, coreimage::sampler photo, coreimage::sampler gain, coreimage::destination dest
        ) {
            float3 p = planes.sample(planes.transform(dest.coord())).rgb;
            float blue = p.x + p.y, red = p.x + p.z, green = (p.x - 0.229 * red - 0.079 * blue) / 0.692;
            float3 before = photo.sample(photo.transform(dest.coord())).rgb;
            float3 factor = (decoded(float3(red, green, blue)) + 0.004) / (decoded(before) + 0.004);
            return float4(factor * gain.sample(gain.transform(dest.coord())).rgb, 1);
        }
        """.components(separatedBy: "[[stitchable]]")
    return try parts.dropFirst().flatMap { try CIKernel.kernels(withMetalString: parts[0] + "[[stitchable]]" + $0) }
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
