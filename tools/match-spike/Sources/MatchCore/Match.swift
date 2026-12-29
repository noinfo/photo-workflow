import Foundation

/// 8-bit encoded Display P3 pixels, RGBA, rows top to bottom.
public struct PixelImage: Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(rgba.count == width * height * 4)
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    func color(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let i = (y * width + x) * 4
        return SIMD3(Float(rgba[i]), Float(rgba[i + 1]), Float(rgba[i + 2])) / 255
    }

    func luma(_ c: SIMD3<Float>) -> Float { 0.229 * c.x + 0.692 * c.y + 0.079 * c.z }
}

public enum MatchError: Error, Equatable, CustomStringConvertible {
    case aspectMismatch(raw: Double, jpeg: Double)
    case tooFewSamples(Int)
    case cannotDecode(String)
    case renderFailed

    public var description: String {
        switch self {
        case let .aspectMismatch(raw, jpeg):
            "shapes differ (RAW \(raw), JPEG \(jpeg)): crop mode, digital zoom, or the wrong file"
        case let .tooFewSamples(n): "only \(n) usable pixels: too much clipping, noise or detail"
        case let .cannotDecode(name): "cannot decode \(name)"
        case .renderFailed: "the graphics memory ran out"
        }
    }
}

public struct ColorError: Sendable {
    public let mean: Double
    public let p95: Double

    init(_ values: [Double]) {
        let sorted = values.sorted()
        mean = sorted.reduce(0, +) / Double(sorted.count)
        p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
    }
}

/// What it takes to make a RAW look like its JPEG.
public struct MatchFit: Sendable {
    /// Fitted to the whole frame.
    public let lut: LUT3D
    /// Brings the RAW onto the JPEG. The cube was fitted after this step.
    public let alignment: Alignment
    /// Fraction of cube cells with samples of their own.
    public let coverage: Double
}

/// A match as a file of about 430 KB.
extension MatchFit {
    private struct Stored: Codable {
        let size: Int, colors: Data, terms: [Double], score: Double, coverage: Double
    }

    public func data() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var numbers: [Float] = []
        for color in lut.values { numbers += [color.x, color.y, color.z] }
        let colors = numbers.withUnsafeBytes { Data($0) }
        return try encoder.encode(Stored(
            size: lut.size, colors: colors, terms: alignment.terms, score: alignment.score, coverage: coverage
        ))
    }

    public init(data: Data) throws {
        let stored = try PropertyListDecoder().decode(Stored.self, from: data)
        let count = stored.size * stored.size * stored.size
        guard stored.size > 1, stored.colors.count == count * 12, stored.terms.count == 5 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let numbers: [Float] = stored.colors.withUnsafeBytes { bytes in
            (0..<(count * 3)).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
        let values = (0..<count).map { SIMD3(numbers[$0 * 3], numbers[$0 * 3 + 1], numbers[$0 * 3 + 2]) }
        var alignment = Alignment()
        alignment.terms = stored.terms
        alignment.score = stored.score
        self.init(lut: LUT3D(size: stored.size, values: values), alignment: alignment, coverage: stored.coverage)
    }
}

/// A match with scores. They come from a second fit that never saw the held-out blocks.
public struct MatchResult: Sendable {
    public let fit: MatchFit
    public var lut: LUT3D { fit.lut }
    public var alignment: Alignment { fit.alignment }
    public var coverage: Double { fit.coverage }
    /// Smooth, unclipped pixels: the number the plan's targets use.
    public let error: ColorError
    /// The same pixels without the match, for comparison.
    public let errorBefore: ColorError
    /// Color cube only, before detail and local correction.
    /// Average color of small tiles anywhere in the frame: texture, noise and sharpening
    /// mostly cancel out, while wrong color in detailed or clipped areas still shows.
    public let errorWithoutTexture: ColorError
    /// The same for dark tiles only, and how much too light (+) or dark (-) they are. Nil without dark tiles.
    public let shadows: (error: ColorError, lightness: Double)?
    /// How far the lightness is off by area of the frame, in L units. One cube for the whole
    /// frame cannot follow local processing in the camera, such as DRO, so that ends up here.
    public let localLightness: Double
    /// Fraction of the frame that is smooth and unclipped.
    public let usable: Double

    /// Thresholds from plan/04 §4.6.
    public var quality: String {
        if error.mean >= 4 || error.p95 >= 9 || coverage < 0.01 { return "Poor" }
        if error.mean < 1.5 && error.p95 < 4 && coverage > 0.08 { return "Excellent" }
        if error.mean < 2.5 && error.p95 < 6 { return "Good" }
        return "Fair"
    }
}

/// Room for the averaging window, and for edges where the RAW may end early.
private let border = 7

/// Both images must already be scaled to the same size.
public func fitMatch(raw: PixelImage, jpeg: PixelImage, maxSamples: Int = 200_000) -> MatchFit {
    aligned(raw: raw, jpeg: jpeg, maxSamples: maxSamples).fit
}

private func aligned(raw unaligned: PixelImage, jpeg: PixelImage, maxSamples: Int) -> (fit: MatchFit, raw: PixelImage, samples: [Sample]) {
    precondition(unaligned.width == jpeg.width && unaligned.height == jpeg.height)
    let alignment = Alignment(raw: unaligned, jpeg: jpeg)
    let raw = alignment.warped(unaligned)
    // Small averages from anywhere, so textured, dark and saturated areas count too.
    // Averaging cancels texture and sharpening; windows across a color edge get little weight.
    var random = SplitMix64(state: 1)
    let places = (0..<maxSamples).map { _ in
        (x: Int.random(in: border..<(jpeg.width - border), using: &random),
         y: Int.random(in: border..<(jpeg.height - border), using: &random))
    }
    let samples: [Sample] = parallelRows(maxSamples, width: 1) { i, out in
        let (x, y) = places[i], edge = jpeg.unevenness(x, y) / 4
        out[0] = Sample(x: x, y: y, raw: raw.mean(x, y, radius: 3), jpeg: jpeg.mean(x, y, radius: 3), weight: 1 / (1 + edge * edge))
    }
    let (lut, coverage) = fitLUT(raw: samples.map(\.raw), jpeg: samples.map(\.jpeg), weights: samples.map(\.weight))
    return (MatchFit(lut: lut, alignment: alignment, coverage: coverage), raw, samples)
}

/// The same fit, and how good it is.
public func match(raw unaligned: PixelImage, jpeg: PixelImage, maxSamples: Int = 200_000) throws -> MatchResult {
    let (fit, raw, samples) = aligned(raw: unaligned, jpeg: jpeg, maxSamples: maxSamples)
    let lut = fit.lut
    let xs = border..<(jpeg.width - border), ys = border..<(jpeg.height - border)
    var random = SplitMix64(state: 2)

    // Whole blocks are held out, so the test pixels are not neighbors of fitted ones.
    let block = max(8, max(jpeg.width, jpeg.height) / 24)
    func isHeldOut(_ x: Int, _ y: Int) -> Bool { (x / block + 2 * (y / block)) % 5 == 0 }

    // Test pixels: smooth and unclipped.
    var usableCount = 0
    var test: [(x: Int, y: Int)] = []
    for y in ys { for x in xs {
        guard !isClipped(jpeg, x, y), !isClipped(raw, x, y),
              jpeg.isSmooth(x, y) else { continue }
        usableCount += 1
        if isHeldOut(x, y) { test.append((x, y)) }
    } }
    guard test.count >= 100 else { throw MatchError.tooFewSamples(usableCount) }
    let testCount = min(maxSamples / 5, test.count)
    for i in 0..<testCount { test.swapAt(i, Int.random(in: i..<test.count, using: &random)) }
    test.removeSubrange(testCount...)

    let training = samples.filter { !isHeldOut($0.x, $0.y) }
    let trained = fitLUT(raw: training.map(\.raw), jpeg: training.map(\.jpeg), weights: training.map(\.weight)).lut

    func error(_ lut: LUT3D?) -> ColorError {
        ColorError(test.map { x, y in
            let r = raw.color(x, y)
            return deltaE00(labFromP3(lut?.apply(r) ?? r), labFromP3(jpeg.color(x, y)))
        })
    }

    let tile = max(4, max(jpeg.width, jpeg.height) / 125)
    var tileErrors: [Double] = [], darkErrors: [Double] = [], darkLightness: [Double] = []
    let areas = 8
    var areaLightness = [Double](repeating: 0, count: areas * areas), areaTiles = areaLightness
    for top in stride(from: ys.lowerBound, through: ys.upperBound - tile, by: tile) {
        for left in stride(from: xs.lowerBound, through: xs.upperBound - tile, by: tile) {
            let last = tile - 1
            let heldOut = isHeldOut(left, top) && isHeldOut(left + last, top)
                && isHeldOut(left, top + last) && isHeldOut(left + last, top + last)
            var matched = SIMD3<Float>.zero, scored = matched, camera = matched
            for y in top...(top + last) { for x in left...(left + last) {
                let r = raw.color(x, y)
                matched += lut.apply(r)
                if heldOut { scored += trained.apply(r) }
                camera += jpeg.color(x, y)
            } }
            let count = Float(tile * tile)
            let cameraLab = labFromP3(camera / count)
            let area = top * areas / jpeg.height * areas + left * areas / jpeg.width
            areaLightness[area] += labFromP3(matched / count).x - cameraLab.x
            areaTiles[area] += 1
            guard heldOut else { continue }
            let lab = labFromP3(scored / count)
            tileErrors.append(deltaE00(lab, cameraLab))
            if cameraLab.x < 25 {
                darkErrors.append(tileErrors.last!)
                darkLightness.append(lab.x - cameraLab.x)
            }
        }
    }
    guard !tileErrors.isEmpty else { throw MatchError.tooFewSamples(usableCount) }
    let areaMeans = zip(areaLightness, areaTiles).filter { $1 > 0 }.map { $0 / $1 }
    let areaSquares = areaMeans.map { $0 * $0 }.reduce(0, +)

    return MatchResult(
        fit: fit,
        error: error(trained), errorBefore: error(nil),
        errorWithoutTexture: ColorError(tileErrors),
        shadows: darkErrors.count < 20 ? nil
            : (ColorError(darkErrors), darkLightness.reduce(0, +) / Double(darkLightness.count)),
        localLightness: (areaSquares / Double(areaMeans.count)).squareRoot(),
        usable: Double(usableCount) / Double(xs.count * ys.count)
    )
}

private struct Sample: BitwiseCopyable {
    let x: Int, y: Int
    let raw: SIMD3<Float>, jpeg: SIMD3<Float>
    let weight: Float
}

private func isClipped(_ image: PixelImage, _ x: Int, _ y: Int) -> Bool {
    let i = (y * image.width + x) * 4
    return (0..<3).contains { image.rgba[i + $0] <= 2 || image.rgba[i + $0] >= 250 }
}

extension PixelImage {
    private func total(_ x: Int, _ y: Int, radius: Int) -> SIMD3<Int> {
        rgba.withUnsafeBufferPointer { pixels in
            var total = SIMD3<Int>.zero
            for row in (y - radius)...(y + radius) { for column in (x - radius)...(x + radius) {
                let i = (row * width + column) * 4
                total &+= SIMD3(Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
            } }
            return total
        }
    }

    fileprivate func mean(_ x: Int, _ y: Int, radius: Int) -> SIMD3<Float> {
        let side = 2 * radius + 1
        return SIMD3<Float>(total(x, y, radius: radius)) / Float(255 * side * side)
    }

    /// Edges, sharpening halos and noise differ from their surroundings.
    fileprivate func isSmooth(_ x: Int, _ y: Int) -> Bool {
        let sum = total(x, y, radius: 3), p = (y * width + x) * 4
        return (0..<3).allSatisfy { abs(sum[$0] - Int(rgba[p + $0]) * 49) <= 2 * 49 }
    }

    /// Largest difference between the four corners of the averaging window, in 8-bit levels.
    /// High on color edges, low on fine texture.
    fileprivate func unevenness(_ x: Int, _ y: Int) -> Float {
        let a = total(x - 2, y - 2, radius: 1), b = total(x + 2, y - 2, radius: 1)
        let c = total(x - 2, y + 2, radius: 1), d = total(x + 2, y + 2, radius: 1)
        return (0..<3).map { Float(max(a[$0], b[$0], c[$0], d[$0]) - min(a[$0], b[$0], c[$0], d[$0])) / 9 }.max()!
    }
}

/// Fixed seed, so the same pair always gives the same result.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
