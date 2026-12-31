#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

public let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
/// Fit and apply happen here: vivid reds and greens in a RAW lie outside sRGB and would all
/// be cut to the same color before the match could tell them apart.
public let matchSpace = CGColorSpace(name: CGColorSpace.displayP3)!

/// The one neutral RAW decode. Fit and apply must both start from this image.
/// Edits belong in here, before the color cube: only the decoder still has what is above white.
/// `exposure` is in stops, `warmth` in kelvin on top of the white balance as shot.
public func neutralRAW(_ url: URL, exposure: Float = 0, warmth: Float = 0) throws -> (image: CIImage, decoder: String) {
    let filter = try neutralFilter(url)
    if exposure != 0 { filter.exposure += exposure }
    if warmth != 0 { filter.neutralTemperature += warmth }
    return (try developed(filter, url), filter.decoderVersion.rawValue)
}

/// `newest` takes the decoder that removes noise while it puts the colors together (RAW 9, from iPadOS 27 on, for the
/// cameras Apple lists), if there is one. It is slower, and its colors are almost the same.
func neutralFilter(_ url: URL, newest: Bool = false) throws -> CIRAWFilter {
    guard let filter = CIRAWFilter(imageURL: url) else {
        throw MatchError.cannotDecode(url.lastPathComponent)
    }
    // By its text, because the name is missing in Xcode 26. First of all, because it resets the settings.
    if newest, let version = filter.supportedDecoderVersions.first(where: { $0.rawValue == "9" }) { filter.decoderVersion = version }
    // Spatial processing would blur the color relation; everything else stays as shot.
    filter.localToneMapAmount = 0
    filter.sharpnessAmount = 0
    filter.extendedDynamicRangeAmount = 0
    // The camera JPEG is lens corrected, so the RAW must be too.
    if filter.isLensCorrectionSupported { filter.isLensCorrectionEnabled = true }
    return filter
}

func developed(_ filter: CIRAWFilter, _ url: URL) throws -> CIImage {
    guard let image = filter.outputImage, !image.extent.isEmpty, !image.extent.isInfinite else {
        throw MatchError.cannotDecode(url.lastPathComponent)
    }
    return image
}

/// Core Image converts from the embedded profile; without one it assumes sRGB.
public func cameraJPEG(_ url: URL) throws -> CIImage {
    guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
        throw MatchError.cannotDecode(url.lastPathComponent)
    }
    return image
}

/// Scales both images to one working size and fits the match, with scores.
public func match(raw: CIImage, jpeg: CIImage, maxEdge: CGFloat = 3000, context: CIContext) throws -> MatchResult {
    let (raw, jpeg) = try sameSize(raw: raw, jpeg: jpeg, maxEdge: maxEdge, context: context)
    return try match(raw: raw, jpeg: jpeg)
}

/// The same without scores, which takes half the time.
public func fitMatch(raw: CIImage, jpeg: CIImage, maxEdge: CGFloat = 3000, context: CIContext) throws -> MatchFit {
    let (raw, jpeg) = try sameSize(raw: raw, jpeg: jpeg, maxEdge: maxEdge, context: context)
    return fitMatch(raw: raw, jpeg: jpeg)
}

private func sameSize(
    raw: CIImage, jpeg: CIImage, maxEdge: CGFloat, context: CIContext
) throws -> (raw: PixelImage, jpeg: PixelImage) {
    let rawAspect = raw.extent.width / raw.extent.height
    let jpegAspect = jpeg.extent.width / jpeg.extent.height
    guard abs(rawAspect / jpegAspect - 1) <= 0.01 else {
        throw MatchError.aspectMismatch(raw: rawAspect, jpeg: jpegAspect)
    }
    func longEdge(_ image: CIImage) -> CGFloat { max(image.extent.width, image.extent.height) }
    let scale = min(maxEdge, longEdge(raw), longEdge(jpeg)) / longEdge(jpeg)
    let width = Int((jpeg.extent.width * scale).rounded())
    let height = Int((jpeg.extent.height * scale).rounded())
    return try (
        pixels(raw, width: width, height: height, context: context),
        pixels(jpeg, width: width, height: height, context: context)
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

/// A render that runs out of memory only writes to the log and leaves the pixels empty. All images here are opaque, so
/// that shows in the alpha. Without this check a black photo would be matched and saved.
private func checkRendered<Value: Numeric>(_ rgba: [Value]) throws {
    // Spread over the image, because it may be rendered in pieces.
    guard stride(from: 3, to: rgba.count, by: 4 * 997).allSatisfy({ rgba[$0] != .zero }) else { throw MatchError.renderFailed }
}

func pixels(_ image: CIImage, width: Int, height: Int, context: CIContext) throws -> PixelImage {
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    context.render(
        resized(image, width: width, height: height), toBitmap: &rgba, rowBytes: width * 4,
        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBA8, colorSpace: matchSpace
    )
    try checkRendered(rgba)
    return PixelImage(width: width, height: height, rgba: rgba)
}

func floatPixels(_ image: CIImage, width: Int, height: Int, context: CIContext) throws -> FloatImage {
    var rgba = [Float](repeating: 0, count: width * height * 4)
    context.render(
        resized(image, width: width, height: height), toBitmap: &rgba, rowBytes: width * 16,
        bounds: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBAf, colorSpace: matchSpace
    )
    try checkRendered(rgba)
    return FloatImage(width: width, height: height, rgba: rgba)
}

/// The full match at the size of the JPEG: color on the GPU, then detail, then local correction.
/// shortcut: the last two run on the CPU with about 1 GB at 20 MP, move them to the GPU for a zoomable full size.
public func matchedImage(_ fit: MatchFit, raw: CIImage, jpeg: CIImage, context: CIContext) throws -> CIImage {
    try picture(finished(fit, raw: raw, jpeg: jpeg, context: context).image)
}

private func finished(
    _ fit: MatchFit, raw: CIImage, jpeg: CIImage, context: CIContext
) throws -> (image: FloatImage, camera: FloatImage, detail: DetailTransfer) {
    let width = Int(jpeg.extent.width), height = Int(jpeg.extent.height)
    let color = try fit.alignment.warped(floatPixels(
        applying(fit.lut, to: resized(raw, width: width, height: height)),
        width: width, height: height, context: context
    ))
    let camera = try floatPixels(jpeg, width: width, height: height, context: context)
    // Nine pieces across the frame are enough to measure the detail, at most a quarter of it in all.
    let w = min(640, width / 6), h = min(640, height / 6)
    var pieces: [(matched: FloatImage, jpeg: FloatImage)] = []
    for row in 0..<3 { for column in 0..<3 {
        let x = (width - w) * column / 2, y = (height - h) * row / 2
        pieces.append((color.cropped(x: x, y: y, width: w, height: h), camera.cropped(x: x, y: y, width: w, height: h)))
    } }
    let detail = DetailTransfer(pieces: pieces)
    // Last, so that it also evens out what the detail step does to small objects.
    let detailed = detail.apply(to: color)
    return (LocalCorrection(matched: detailed, jpeg: camera).apply(to: detailed), camera, detail)
}

private func picture(_ image: FloatImage) -> CIImage {
    CIImage(
        bitmapData: image.rgba.withUnsafeBytes { Data($0) }, bytesPerRow: image.width * 16,
        size: CGSize(width: image.width, height: image.height), format: .RGBAf, colorSpace: matchSpace
    )
}

/// The full match, and how far it still is from the camera JPEG.
public func checkedMatch(
    _ result: MatchResult, raw: CIImage, jpeg: CIImage, context: CIContext
) throws -> (image: CIImage, detail: DetailTransfer, check: (error: ColorError, spots: [ColorSpot])) {
    let width = Int(jpeg.extent.width), height = Int(jpeg.extent.height)
    let (finished, camera, detail) = try finished(result.fit, raw: raw, jpeg: jpeg, context: context)
    let smallWidth = min(300, width), smallHeight = max(1, height * smallWidth / width)
    let neutral = try result.alignment.warped(floatPixels(raw, width: width, height: height, context: context))
    let check = finalCheck(
        raw: neutral.averaged(width: smallWidth, height: smallHeight),
        matched: finished.averaged(width: smallWidth, height: smallHeight),
        camera: camera.averaged(width: smallWidth, height: smallHeight)
    )
    return (picture(finished), detail, check)
}

/// The matched photo with edits on top, next to the same edits without the match.
public struct EditTest {
    public let name: String
    public let matched: CIImage
    public let plain: CIImage
}

/// Develops the RAW again with different exposure and white balance and puts the match on top,
/// at a small size. `finished` is the image from `checkedMatch`.
public func editTests(
    _ result: MatchResult, finished: CIImage, raw: URL, width: Int, height: Int, context: CIContext
) throws -> (tests: [EditTest], recovered: Double?) {
    func small(_ image: CIImage) throws -> FloatImage {
        try floatPixels(image, width: width, height: height, context: context)
    }
    func developed(_ exposure: Float, _ warmth: Float) throws -> (plain: FloatImage, cube: FloatImage) {
        let image = try neutralRAW(raw, exposure: exposure, warmth: warmth).image
        let size = resized(image, width: width, height: height)
        return try (result.alignment.warped(small(size)), result.alignment.warped(small(applying(result.lut, to: size))))
    }
    let neutral = try developed(0, 0)
    let gain = try GainMap(cube: neutral.cube, finished: small(finished))
    let edits: [(name: String, exposure: Float, warmth: Float)] = [
        ("-2 stops", -2, 0), ("-1 stop", -1, 0), ("unedited", 0, 0), ("+1 stop", 1, 0), ("+2 stops", 2, 0),
        ("cooler", 0, -1000), ("warmer", 0, 1000),
    ]
    var tests: [EditTest] = []
    var recovered: Double?
    for edit in edits {
        let photo = try edit.name == "unedited" ? neutral : developed(edit.exposure, edit.warmth)
        if edit.exposure == -2 {
            recovered = recoveredHighlights(neutral: PixelImage(neutral.plain), darker: PixelImage(photo.plain))
        }
        let matched = gain.apply(to: photo.cube)
        tests.append(EditTest(name: edit.name, matched: picture(matched), plain: picture(photo.plain)))
    }
    return (tests, recovered)
}

/// How grainy images of the same place are, in levels of 8 bits, for the log. Measured in the middle, where the first
/// one is calmest.
public func grain(_ images: [CIImage], context: CIContext) throws -> [Double] {
    guard let extent = images.first?.extent else { return [] }
    let width = min(512, Int(extent.width)), height = min(512, Int(extent.height))
    let area = CGRect(x: (Int(extent.width) - width) / 2, y: (Int(extent.height) - height) / 2, width: width, height: height)
    let powers = try images.map { image -> [Float] in
        var light = try floatPixels(image.cropped(to: area), width: width, height: height, context: context).planes[0]
        return light.splitBand(0).localPower(0).values
    }
    let calm = powers[0].indices.sorted { powers[0][$0] < powers[0][$1] }.prefix(width * height / 4)
    return powers.map { power in (calm.reduce(0) { $0 + Double(power[$1]) } / Double(max(calm.count, 1))).squareRoot() * 255 }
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
