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

/// One spot where the match and the camera differ, as average colors of a small area.
public struct ColorSpot: Sendable {
    /// Center, as fractions of the width and height from the top left.
    public let x: Double, y: Double
    public let raw: SIMD3<Float>, matched: SIMD3<Float>, camera: SIMD3<Float>
    public let error: Double
}

public struct MatchResult: Sendable {
    /// Fitted to the whole frame. The scores come from a fit that never saw the held-out blocks.
    public let lut: LUT3D
    /// Where jpeg(x, y) is found in the RAW: at (x + dx, y + dy), as fractions of the width.
    public let shift: SIMD2<Double>
    /// Smooth, unclipped pixels: the number the plan's targets use.
    public let error: ColorError
    /// The same pixels without the match, for comparison.
    public let errorBefore: ColorError
    /// Average color of small tiles anywhere in the frame: texture, noise and sharpening
    /// mostly cancel out, while wrong color in detailed or clipped areas still shows.
    public let errorWithoutTexture: ColorError
    /// The same for dark tiles only, and how much too light (+) or dark (-) they are. Nil without dark tiles.
    public let shadows: (error: ColorError, lightness: Double)?
    /// How far the lightness is off by area of the frame, in L units. One cube for the whole
    /// frame cannot follow local processing in the camera, such as DRO, so that ends up here.
    public let localLightness: Double
    /// The three largest differences, apart from each other.
    public let worstSpots: [ColorSpot]
    /// Fraction of cube cells with samples of their own.
    public let coverage: Double
    /// Fraction of the frame that is smooth and unclipped.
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
    let rawSums = AreaSums(raw), jpegSums = AreaSums(jpeg)
    // Room for the shift plus the averaging window.
    let border = maxShift + 3
    let xs = border..<(jpeg.width - border), ys = border..<(jpeg.height - border)
    var random = SplitMix64(state: 1)

    // Whole blocks are held out, so the test pixels are not neighbors of fitted ones.
    let block = max(8, max(jpeg.width, jpeg.height) / 24)
    func isHeldOut(_ x: Int, _ y: Int) -> Bool { (x / block + 2 * (y / block)) % 5 == 0 }

    // Test pixels: smooth and unclipped.
    var usableCount = 0
    var test: [(x: Int, y: Int)] = []
    for y in ys { for x in xs {
        guard !isClipped(jpeg, x, y), !isClipped(raw, x + dx, y + dy),
              jpegSums.isSmooth(jpeg, x, y) else { continue }
        usableCount += 1
        if isHeldOut(x, y) { test.append((x, y)) }
    } }
    guard test.count >= 100 else { throw MatchError.tooFewSamples(usableCount) }
    let testCount = min(maxSamples / 5, test.count)
    for i in 0..<testCount { test.swapAt(i, Int.random(in: i..<test.count, using: &random)) }
    test.removeSubrange(testCount...)

    // Fit samples: small averages from anywhere, so textured, dark and saturated areas count too.
    // Averaging cancels texture and sharpening; windows across a color edge get little weight.
    var samples = Samples(), training = Samples()
    for _ in 0..<maxSamples {
        let x = Int.random(in: xs, using: &random), y = Int.random(in: ys, using: &random)
        let edge = jpegSums.unevenness(x, y) / 4
        let r = rawSums.mean(x + dx, y + dy, radius: 3), j = jpegSums.mean(x, y, radius: 3)
        let weight = 1 / (1 + edge * edge)
        samples.add(r, j, weight)
        if !isHeldOut(x, y) { training.add(r, j, weight) }
    }
    let trained = fitLUT(raw: training.raw, jpeg: training.jpeg, weights: training.weights).lut
    let (lut, coverage) = fitLUT(raw: samples.raw, jpeg: samples.jpeg, weights: samples.weights)

    func error(_ lut: LUT3D?) -> ColorError {
        ColorError(test.map { x, y in
            let r = raw.color(x + dx, y + dy)
            return deltaE00(labFromP3(lut?.apply(r) ?? r), labFromP3(jpeg.color(x, y)))
        })
    }

    let tile = max(4, max(jpeg.width, jpeg.height) / 125)
    var tileErrors: [Double] = [], darkErrors: [Double] = [], darkLightness: [Double] = []
    let tops = Array(stride(from: ys.lowerBound, through: ys.upperBound - tile, by: tile))
    let lefts = Array(stride(from: xs.lowerBound, through: xs.upperBound - tile, by: tile))
    var tiles: [(raw: SIMD3<Float>, matched: SIMD3<Float>, camera: SIMD3<Float>)] = []
    let areas = 8
    var areaLightness = [Double](repeating: 0, count: areas * areas), areaTiles = areaLightness
    for top in tops {
        for left in lefts {
            let last = tile - 1
            let heldOut = isHeldOut(left, top) && isHeldOut(left + last, top)
                && isHeldOut(left, top + last) && isHeldOut(left + last, top + last)
            var matched = SIMD3<Float>.zero, scored = matched, camera = matched, neutral = matched
            for y in top...(top + last) { for x in left...(left + last) {
                let r = raw.color(x + dx, y + dy)
                neutral += r
                matched += lut.apply(r)
                if heldOut { scored += trained.apply(r) }
                camera += jpeg.color(x, y)
            } }
            let count = Float(tile * tile)
            tiles.append((neutral / count, matched / count, camera / count))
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
    // Spots are three by three tiles, so that misaligned edges do not crowd out real color errors.
    var spots: [(column: Int, row: Int, spot: ColorSpot)] = []
    for row in stride(from: 1, to: tops.count - 1, by: 1) { for column in stride(from: 1, to: lefts.count - 1, by: 1) {
        var raw = SIMD3<Float>.zero, matched = raw, camera = raw
        for r in (row - 1)...(row + 1) { for c in (column - 1)...(column + 1) {
            let one = tiles[r * lefts.count + c]
            raw += one.raw / 9; matched += one.matched / 9; camera += one.camera / 9
        } }
        spots.append((column, row, ColorSpot(
            x: (Double(lefts[column]) + Double(tile) / 2) / Double(jpeg.width),
            y: (Double(tops[row]) + Double(tile) / 2) / Double(jpeg.height),
            raw: raw, matched: matched, camera: camera, error: deltaE00(labFromP3(matched), labFromP3(camera))
        )))
    } }
    spots.sort { $0.spot.error > $1.spot.error }
    var worst: [(column: Int, row: Int, spot: ColorSpot)] = []
    for candidate in spots where worst.count < 3 {
        if worst.allSatisfy({ max(abs($0.column - candidate.column), abs($0.row - candidate.row)) > 5 }) {
            worst.append(candidate)
        }
    }

    let areaMeans = zip(areaLightness, areaTiles).filter { $1 > 0 }.map { $0 / $1 }
    let areaSquares = areaMeans.map { $0 * $0 }.reduce(0, +)

    return MatchResult(
        lut: lut,
        shift: SIMD2(Double(dx), Double(dy)) / Double(jpeg.width),
        error: error(trained), errorBefore: error(nil),
        errorWithoutTexture: ColorError(tileErrors),
        shadows: darkErrors.count < 20 ? nil
            : (ColorError(darkErrors), darkLightness.reduce(0, +) / Double(darkLightness.count)),
        localLightness: (areaSquares / Double(areaMeans.count)).squareRoot(),
        worstSpots: worst.map { $0.spot },
        coverage: coverage,
        usable: Double(usableCount) / Double(xs.count * ys.count), alignment: alignment
    )
}

private struct Samples {
    var raw: [SIMD3<Float>] = [], jpeg: [SIMD3<Float>] = [], weights: [Float] = []

    mutating func add(_ r: SIMD3<Float>, _ j: SIMD3<Float>, _ weight: Float) {
        raw.append(r); jpeg.append(j); weights.append(weight)
    }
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
        for y in y0..<(y0 + h) { for x in x0..<(x0 + w) { values.append(image.luma(image.color(x + dx, y + dy))) } }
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

/// Summed-area table per channel, with a leading zero row and column: fast averages of any window.
private struct AreaSums {
    let stride: Int
    let sums: [UInt32]

    init(_ image: PixelImage) {
        stride = image.width + 1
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

    private func total(_ x: Int, _ y: Int, radius: Int) -> SIMD3<Int> {
        let top = (y - radius) * stride, bottom = (y + radius + 1) * stride
        let left = x - radius, right = x + radius + 1
        var total = SIMD3<Int>.zero
        for c in 0..<3 {
            total[c] = Int(sums[(bottom + right) * 3 + c]) + Int(sums[(top + left) * 3 + c])
                - Int(sums[(top + right) * 3 + c]) - Int(sums[(bottom + left) * 3 + c])
        }
        return total
    }

    func mean(_ x: Int, _ y: Int, radius: Int) -> SIMD3<Float> {
        let side = 2 * radius + 1
        return SIMD3<Float>(total(x, y, radius: radius)) / Float(255 * side * side)
    }

    /// Edges, sharpening halos and noise differ from their surroundings.
    func isSmooth(_ image: PixelImage, _ x: Int, _ y: Int) -> Bool {
        let sum = total(x, y, radius: 3), p = (y * image.width + x) * 4
        return (0..<3).allSatisfy { abs(sum[$0] - Int(image.rgba[p + $0]) * 49) <= 2 * 49 }
    }

    /// Largest difference between the four corners of the averaging window, in 8-bit levels.
    /// High on color edges, low on fine texture.
    func unevenness(_ x: Int, _ y: Int) -> Float {
        let corners = [(-2, -2), (2, -2), (-2, 2), (2, 2)].map { total(x + $0, y + $1, radius: 1) }
        return (0..<3).map { c in
            let values = corners.map { $0[c] }
            return Float(values.max()! - values.min()!) / 9
        }.max()!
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
