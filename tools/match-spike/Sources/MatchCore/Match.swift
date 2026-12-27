/// 8-bit encoded sRGB pixels, RGBA, rows top to bottom.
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

    func luma(_ x: Int, _ y: Int) -> Float {
        let c = color(x, y)
        return 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
    }
}

public enum MatchError: Error, Equatable, CustomStringConvertible {
    case aspectMismatch(raw: Double, jpeg: Double)
    case tooFewSamples(Int)
    case cannotDecode(String)

    public var description: String {
        switch self {
        case let .aspectMismatch(raw, jpeg):
            "shapes differ (RAW \(raw), JPEG \(jpeg)): crop mode, digital zoom, or the wrong file"
        case let .tooFewSamples(n): "only \(n) usable pixels: too much clipping, noise or detail"
        case let .cannotDecode(name): "cannot decode \(name)"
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

public struct MatchResult: Sendable {
    public let lut: LUT3D
    /// Held-out blocks, smooth unclipped pixels: the number the plan's targets use.
    public let error: ColorError
    /// The same pixels without the match, for comparison.
    public let errorBefore: ColorError
    /// Random pixels of the whole frame, including edges and clipped areas.
    public let errorWholeFrame: ColorError
    /// Average color of small tiles over the whole frame: texture, noise and sharpening
    /// mostly cancel out, while wrong color in detailed or clipped areas still shows.
    public let errorWithoutTexture: ColorError
    /// Fraction of cube cells with samples of their own.
    public let coverage: Double
    /// Fraction of the frame that was usable for fitting.
    public let usable: Double
    /// Correlation of the center patch, 1 is perfect.
    public let alignment: Double

    /// Thresholds from plan/04 §4.6.
    public var quality: String {
        if error.mean >= 4 || error.p95 >= 9 || coverage < 0.01 { return "Poor" }
        if error.mean < 1.5 && error.p95 < 4 && coverage > 0.08 { return "Excellent" }
        if error.mean < 2.5 && error.p95 < 6 { return "Good" }
        return "Fair"
    }
}

/// Both images must already be scaled to the same size.
public func match(raw: PixelImage, jpeg: PixelImage, maxSamples: Int = 200_000) throws -> MatchResult {
    precondition(raw.width == jpeg.width && raw.height == jpeg.height)
    let maxShift = 4
    let (dx, dy, alignment) = align(raw: raw, jpeg: jpeg, maxShift: maxShift)
    var random = SplitMix64(state: 1)

    let mask = EdgeMask(jpeg)
    let xs = maxShift..<(jpeg.width - maxShift), ys = maxShift..<(jpeg.height - maxShift)
    var usable: [(x: Int, y: Int)] = []
    for y in ys { for x in xs {
        if !isClipped(jpeg, x, y), !isClipped(raw, x + dx, y + dy), mask.isSmooth(x, y) {
            usable.append((x, y))
        }
    } }
    let usableFraction = Double(usable.count) / Double(xs.count * ys.count)

    // Whole blocks are held out, so the test pixels are not neighbors of fitted ones.
    let block = max(8, max(jpeg.width, jpeg.height) / 24)
    var fitRaw: [SIMD3<Float>] = [], fitJPEG: [SIMD3<Float>] = []
    var testRaw: [SIMD3<Float>] = [], testJPEG: [SIMD3<Float>] = []
    for i in 0..<min(maxSamples, usable.count) {
        usable.swapAt(i, Int.random(in: i..<usable.count, using: &random))
        let (x, y) = usable[i]
        let r = raw.color(x + dx, y + dy), j = jpeg.color(x, y)
        if (x / block + 2 * (y / block)) % 5 == 0 {
            testRaw.append(r); testJPEG.append(j)
        } else {
            fitRaw.append(r); fitJPEG.append(j)
        }
    }
    guard fitRaw.count >= 1000, testRaw.count >= 100 else {
        throw MatchError.tooFewSamples(usable.count)
    }

    let (lut, coverage) = fitLUT(raw: fitRaw, jpeg: fitJPEG)
    func error(_ raw: [SIMD3<Float>], _ jpeg: [SIMD3<Float>], _ lut: LUT3D?) -> ColorError {
        ColorError(zip(raw, jpeg).map { r, j in
            deltaE00(labFromSRGB(lut?.apply(r) ?? r), labFromSRGB(j))
        })
    }
    var frameRaw: [SIMD3<Float>] = [], frameJPEG: [SIMD3<Float>] = []
    for _ in 0..<20_000 {
        let x = Int.random(in: xs, using: &random), y = Int.random(in: ys, using: &random)
        frameRaw.append(raw.color(x + dx, y + dy))
        frameJPEG.append(jpeg.color(x, y))
    }
    let tile = max(4, max(jpeg.width, jpeg.height) / 125)
    var tileErrors: [Double] = []
    for top in stride(from: ys.lowerBound, through: ys.upperBound - tile, by: tile) {
        for left in stride(from: xs.lowerBound, through: xs.upperBound - tile, by: tile) {
            var matched = SIMD3<Float>.zero, camera = SIMD3<Float>.zero
            for y in top..<(top + tile) { for x in left..<(left + tile) {
                matched += lut.apply(raw.color(x + dx, y + dy))
                camera += jpeg.color(x, y)
            } }
            let count = Float(tile * tile)
            tileErrors.append(deltaE00(labFromSRGB(matched / count), labFromSRGB(camera / count)))
        }
    }
    return MatchResult(
        lut: lut,
        error: error(testRaw, testJPEG, lut),
        errorBefore: error(testRaw, testJPEG, nil),
        errorWholeFrame: error(frameRaw, frameJPEG, lut),
        errorWithoutTexture: ColorError(tileErrors),
        coverage: coverage, usable: usableFraction, alignment: alignment
    )
}

private func isClipped(_ image: PixelImage, _ x: Int, _ y: Int) -> Bool {
    let i = (y * image.width + x) * 4
    return (0..<3).contains { image.rgba[i + $0] <= 2 || image.rgba[i + $0] >= 250 }
}

/// The shift where raw(x + dx, y + dy) best lines up with jpeg(x, y).
func align(raw: PixelImage, jpeg: PixelImage, maxShift: Int) -> (dx: Int, dy: Int, score: Double) {
    let w = min(512, jpeg.width - 2 * maxShift), h = min(512, jpeg.height - 2 * maxShift)
    let x0 = (jpeg.width - w) / 2, y0 = (jpeg.height - h) / 2
    func patch(_ image: PixelImage, _ dx: Int, _ dy: Int) -> [Float] {
        var values: [Float] = []
        values.reserveCapacity(w * h)
        for y in y0..<(y0 + h) { for x in x0..<(x0 + w) { values.append(image.luma(x + dx, y + dy)) } }
        let mean = values.reduce(0, +) / Float(values.count)
        for i in values.indices { values[i] -= mean }
        return values
    }
    func dot(_ a: [Float], _ b: [Float]) -> Double {
        var sum: Float = 0
        for i in a.indices { sum += a[i] * b[i] }
        return Double(sum)
    }
    let target = patch(jpeg, 0, 0)
    let targetPower = dot(target, target)
    var best = (dx: 0, dy: 0, score: 0.0)
    // No shift comes first, so a featureless patch stays where it is.
    let shifts = (-maxShift...maxShift).sorted { abs($0) < abs($1) }
    for dy in shifts { for dx in shifts {
        let candidate = patch(raw, dx, dy)
        let power = targetPower * dot(candidate, candidate)
        guard power > 0 else { continue }
        let score = dot(target, candidate) / power.squareRoot()
        if score > best.score { best = (dx, dy, score) }
    } }
    return best
}

/// Marks JPEG pixels that differ from their surroundings: edges, sharpening halos, noise.
private struct EdgeMask {
    let image: PixelImage
    let sums: [UInt32]  // summed-area table per channel, with a leading zero row and column
    let radius = 3

    init(_ image: PixelImage) {
        self.image = image
        let stride = image.width + 1
        var sums = [UInt32](repeating: 0, count: stride * (image.height + 1) * 3)
        for y in 0..<image.height {
            var row = SIMD3<UInt32>.zero
            for x in 0..<image.width {
                let p = (y * image.width + x) * 4
                let above = (y * stride + x + 1) * 3, here = above + stride * 3
                for c in 0..<3 {
                    row[c] += UInt32(image.rgba[p + c])
                    sums[here + c] = sums[above + c] + row[c]
                }
            }
        }
        self.sums = sums
    }

    func isSmooth(_ x: Int, _ y: Int) -> Bool {
        let stride = image.width + 1, side = 2 * radius + 1
        let top = (y - radius) * stride, bottom = (y + radius + 1) * stride
        let left = x - radius, right = x + radius + 1
        let p = (y * image.width + x) * 4
        for c in 0..<3 {
            let sum = Int(sums[(bottom + right) * 3 + c]) + Int(sums[(top + left) * 3 + c])
                - Int(sums[(top + right) * 3 + c]) - Int(sums[(bottom + left) * 3 + c])
            if abs(sum - Int(image.rgba[p + c]) * side * side) > 2 * side * side { return false }
        }
        return true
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
