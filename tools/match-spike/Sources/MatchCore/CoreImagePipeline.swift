#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

public let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
/// Fit and apply happen here: vivid reds and greens in a RAW lie outside sRGB and would all
/// be cut to the same color before the match could tell them apart.
public let matchSpace = CGColorSpace(name: CGColorSpace.displayP3)!

/// The one neutral RAW decode. Fit and apply must both start from this image.
public func neutralRAW(_ url: URL) throws -> (image: CIImage, decoder: String) {
    guard let filter = CIRAWFilter(imageURL: url) else {
        throw MatchError.cannotDecode(url.lastPathComponent)
    }
    // Spatial processing would blur the color relation; everything else stays as shot.
    filter.localToneMapAmount = 0
    filter.sharpnessAmount = 0
    filter.extendedDynamicRangeAmount = 0
    // The camera JPEG is lens corrected, so the RAW must be too.
    if filter.isLensCorrectionSupported { filter.isLensCorrectionEnabled = true }
    guard let image = filter.outputImage, !image.extent.isEmpty, !image.extent.isInfinite else {
        throw MatchError.cannotDecode(url.lastPathComponent)
    }
    return (image, filter.decoderVersion.rawValue)
}

/// Core Image converts from the embedded profile; without one it assumes sRGB.
public func cameraJPEG(_ url: URL) throws -> CIImage {
    guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
        throw MatchError.cannotDecode(url.lastPathComponent)
    }
    return image
}

/// Scales both images to one working size and fits the match.
public func match(raw: CIImage, jpeg: CIImage, maxEdge: CGFloat = 3000, context: CIContext) throws -> MatchResult {
    let rawAspect = raw.extent.width / raw.extent.height
    let jpegAspect = jpeg.extent.width / jpeg.extent.height
    guard abs(rawAspect / jpegAspect - 1) <= 0.01 else {
        throw MatchError.aspectMismatch(raw: rawAspect, jpeg: jpegAspect)
    }
    func longEdge(_ image: CIImage) -> CGFloat { max(image.extent.width, image.extent.height) }
    let scale = min(maxEdge, longEdge(raw), longEdge(jpeg)) / longEdge(jpeg)
    let width = Int((jpeg.extent.width * scale).rounded())
    let height = Int((jpeg.extent.height * scale).rounded())
    return try match(
        raw: pixels(raw, width: width, height: height, context: context),
        jpeg: pixels(jpeg, width: width, height: height, context: context)
    )
}

/// Resamples to an exact size with its origin at zero.
public func resized(_ image: CIImage, width: Int, height: Int) -> CIImage {
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    let origin = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
    if origin.extent.size == bounds.size { return origin }
    let filter = CIFilter.lanczosScaleTransform()
    filter.inputImage = origin.clampedToExtent()
    let vertical = bounds.height / origin.extent.height
    filter.scale = Float(vertical)
    filter.aspectRatio = Float(bounds.width / origin.extent.width / vertical)
    return filter.outputImage!.cropped(to: bounds)
}

public func pixels(_ image: CIImage, width: Int, height: Int, context: CIContext) -> PixelImage {
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    context.render(
        resized(image, width: width, height: height), toBitmap: &rgba, rowBytes: width * 4,
        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBA8, colorSpace: matchSpace
    )
    return PixelImage(width: width, height: height, rgba: rgba)
}

public func ciImage(_ image: PixelImage) -> CIImage {
    CIImage(
        bitmapData: Data(image.rgba), bytesPerRow: image.width * 4,
        size: CGSize(width: image.width, height: image.height), format: .RGBA8, colorSpace: matchSpace
    )
}

/// The full match at full size: color on the GPU, then detail.
/// shortcut: detail runs on the CPU in 8 bits, move it to the GPU for the app.
public func matchedImage(_ result: MatchResult, raw: CIImage, context: CIContext) -> CIImage {
    let color = applying(result.lut, to: raw)
    let bitmap = pixels(
        color, width: Int(raw.extent.width.rounded()), height: Int(raw.extent.height.rounded()), context: context
    )
    return ciImage(result.detail.apply(to: bitmap))
}

/// Applies the cube on the GPU, in the encoded space it was fitted in.
public func applying(_ lut: LUT3D, to image: CIImage) -> CIImage {
    let filter = CIFilter.colorCubeWithColorSpace()
    filter.inputImage = image
    filter.cubeDimension = Float(lut.size)
    filter.cubeData = lut.values.map { SIMD4<Float>($0, 1) }.withUnsafeBytes { Data($0) }
    filter.colorSpace = matchSpace
    return filter.outputImage!
}
#endif
