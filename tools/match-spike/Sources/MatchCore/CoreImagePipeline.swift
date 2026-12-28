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

func pixels(_ image: CIImage, width: Int, height: Int, context: CIContext) -> PixelImage {
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    context.render(
        resized(image, width: width, height: height), toBitmap: &rgba, rowBytes: width * 4,
        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBA8, colorSpace: matchSpace
    )
    return PixelImage(width: width, height: height, rgba: rgba)
}

func floatPixels(_ image: CIImage, width: Int, height: Int, context: CIContext) -> FloatImage {
    var rgba = [Float](repeating: 0, count: width * height * 4)
    context.render(
        resized(image, width: width, height: height), toBitmap: &rgba, rowBytes: width * 16,
        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAf, colorSpace: matchSpace
    )
    return FloatImage(width: width, height: height, rgba: rgba)
}

/// The full match at the size of the JPEG: color on the GPU, then detail, then local correction.
/// shortcut: the last two run on the CPU with about 1 GB at 20 MP, move it to the GPU for the app.
public func matchedImage(
    _ result: MatchResult, raw: CIImage, jpeg: CIImage, context: CIContext
) -> (image: CIImage, detail: DetailTransfer, check: (error: ColorError, spots: [ColorSpot])) {
    let width = Int(jpeg.extent.width), height = Int(jpeg.extent.height)
    let color = floatPixels(
        applying(result.lut, to: resized(raw, width: width, height: height)),
        width: width, height: height, context: context
    )
    let camera = floatPixels(jpeg, width: width, height: height, context: context)
    let dx = Int((result.shift.x * Double(width)).rounded()), dy = Int((result.shift.y * Double(width)).rounded())
    // Nine pieces across the frame are enough to measure the detail.
    let margin = max(abs(dx), abs(dy))
    let w = min(640, width / 3 - margin), h = min(640, height / 3 - margin)
    var pieces: [(matched: FloatImage, jpeg: FloatImage)] = []
    for row in 0..<3 { for column in 0..<3 {
        let x = margin + (width - 2 * margin - w) * column / 2
        let y = margin + (height - 2 * margin - h) * row / 2
        pieces.append((
            color.cropped(x: x + dx, y: y + dy, width: w, height: h),
            camera.cropped(x: x, y: y, width: w, height: h)
        ))
    } }
    let detail = DetailTransfer(pieces: pieces)
    // Last, so that it also evens out what the detail step does to small objects.
    let detailed = detail.apply(to: color)
    let finished = LocalCorrection(matched: detailed, jpeg: camera, shift: (dx, dy)).apply(to: detailed)
    let rgba = finished.rgba
    let image = CIImage(
        bitmapData: rgba.withUnsafeBytes { Data($0) }, bytesPerRow: width * 16,
        size: CGSize(width: width, height: height), format: .RGBAf, colorSpace: matchSpace
    )
    let smallWidth = min(300, width), smallHeight = max(1, height * smallWidth / width)
    let neutral = floatPixels(raw, width: width, height: height, context: context)
    let check = finalCheck(
        raw: neutral.averaged(width: smallWidth, height: smallHeight),
        matched: finished.averaged(width: smallWidth, height: smallHeight),
        camera: camera.averaged(width: smallWidth, height: smallHeight, dx: -dx, dy: -dy)
    )
    return (image, detail, check)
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
