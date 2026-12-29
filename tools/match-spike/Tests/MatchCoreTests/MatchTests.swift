import Foundation
import Testing
@testable import MatchCore

/// Soft color gradients plus a few hard-edged squares to align on.
/// With `twice`, the left and right half are the same scene.
func testImage(shift: (x: Int, y: Int) = (0, 0), twice: Bool = false, look: (SIMD3<Float>) -> SIMD3<Float> = { $0 }) -> PixelImage {
    let width = 480, height = 320
    var rgba: [UInt8] = []
    for y in 0..<height { for x in 0..<width {
        let u = Float((twice ? x % 240 : x) + shift.x), v = Float(y + shift.y)
        let waves = SIMD3<Float>(sin(u / 90), sin(v / 70), cos((u + v) / 110))
        var c = waves * 0.35 + 0.5
        if (Int(u) / 24) % 5 == 0 && (Int(v) / 24) % 4 == 0 { c = SIMD3(repeating: 0.8) - c * 0.5 }
        let out = look(c).clamped(lowerBound: .zero, upperBound: .one) * 255
        rgba += [UInt8(out.x.rounded()), UInt8(out.y.rounded()), UInt8(out.z.rounded()), 255]
    } }
    return PixelImage(width: width, height: height, rgba: rgba)
}

func filmLook(_ c: SIMD3<Float>) -> SIMD3<Float> {
    let warm = SIMD3(0.95 * c.x + 0.05 * c.y, 0.92 * c.y + 0.04 * c.x, 0.85 * c.z + 0.03)
    return SIMD3(pow(warm.x, 0.8), pow(warm.y, 0.85), pow(warm.z, 0.9))
}

func monochrome(_ c: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(repeating: pow(0.3 * c.x + 0.6 * c.y + 0.1 * c.z, 0.8))
}

@Test func deltaEMatchesPublishedValues() {
    // Sharma, Wu, Dalal test data, including the hue wraparound cases.
    let cases: [(SIMD3<Double>, SIMD3<Double>, Double)] = [
        (.init(50, 2.6772, -79.7751), .init(50, 0, -82.7485), 2.0425),
        (.init(50, 0, 0), .init(50, -1, 2), 2.3669),
        (.init(50, 2.49, -0.001), .init(50, -2.49, 0.0011), 7.2195),
        (.init(50, 2.5, 0), .init(73, 25, -18), 27.1492),
        (.init(50, 2.5, 0), .init(61, -5, 29), 22.8977),
        (.init(60.2574, -34.0099, 36.2677), .init(60.4626, -34.1751, 39.4387), 1.2644),
        (.init(2.0776, 0.0795, -1.1350), .init(0.9033, -0.0636, -0.5514), 0.9082),
    ]
    for (a, b, expected) in cases {
        #expect(abs(deltaE00(a, b) - expected) < 0.0001)
        #expect(abs(deltaE00(b, a) - expected) < 0.0001)
    }
}

@Test func labMatchesReference() {
    let lab = labFromP3(SIMD3(200, 100, 50) / 255)
    #expect(abs(lab.x - 54.337) < 0.02 && abs(lab.y - 45.100) < 0.05 && abs(lab.z - 55.322) < 0.05)
}

@Test(arguments: [filmLook, monochrome])
func recoversAKnownLook(look: @Sendable (SIMD3<Float>) -> SIMD3<Float>) throws {
    let result = try match(raw: testImage(), jpeg: testImage(look: look))
    #expect(result.errorBefore.mean > 3)
    #expect(result.error.mean < 1)
    #expect(result.error.p95 < 2)
}

@Test func blackAndWhiteStaysNeutralForUnseenColors() throws {
    let lut = try match(raw: testImage(), jpeg: testImage(look: monochrome)).lut
    for c in [SIMD3<Float>(1, 0, 0), SIMD3(0, 0, 1), SIMD3(1, 1, 0), SIMD3(0, 1, 1)] {
        let out = lut.apply(c)
        #expect(out.max() - out.min() < 0.05)
    }
}

/// Texture at all sizes, like foliage, sampled through a lens with the given radial stretch.
func foliage(width: Int = 1500, height: Int = 1000, stretch: Double = 0, bend: Double = 0, shift: Double = 0,
             look: (SIMD3<Float>) -> SIMD3<Float> = { $0 }) -> PixelImage {
    var random = SplitMix64(state: 21)
    let waves = (0..<40).map { _ in
        let size = Double.random(in: 5...80, using: &random), angle = Double.random(in: 0...6.283, using: &random)
        return (kx: cos(angle) / size, ky: sin(angle) / size, phase: Double.random(in: 0...6.283, using: &random))
    }
    var rgba: [UInt8] = []
    rgba.reserveCapacity(width * height * 4)
    let half = Double(width) / 2
    for y in 0..<height { for x in 0..<width {
        let ux = (Double(x) - Double(width - 1) / 2) / half, uy = (Double(y) - Double(height - 1) / 2) / half
        let r2 = ux * ux + uy * uy, k = 1 + stretch + bend * r2
        let px = (ux * k + shift) * half, py = uy * k * half
        var v = 0.0
        for wave in waves { v += sin(px * wave.kx + py * wave.ky + wave.phase) }
        let f = Float(0.5 + 0.045 * v)
        let c = look(SIMD3<Float>(f, 0.15 + 0.7 * f, 0.6 - 0.4 * f)).clamped(lowerBound: .zero, upperBound: .one) * 255
        rgba += [UInt8(c.x), UInt8(c.y), UInt8(c.z), 255]
    } }
    return PixelImage(width: width, height: height, rgba: rgba)
}

/// Both directions: the JPEG shows a little less than the RAW, or reaches past its edges.
@Test(arguments: [-1.0, 1.0]) func findsLensDistortion(_ sign: Double) {
    let stretch = 0.005 * sign, bend = 0.025 * sign
    let found = Alignment(raw: foliage(), jpeg: foliage(stretch: stretch, bend: bend, shift: 0.002, look: filmLook))
    #expect(found.score > 0.95)
    for u in [SIMD2(0.0, 0.0), SIMD2(0.9, 0.1), SIMD2(-0.9, 0.6), SIMD2(0.3, -0.6), SIMD2(-0.95, -0.62)] {
        let r2 = (u * u).sum(), wanted = u * (stretch + bend * r2) + SIMD2(0.002, 0)
        let miss = found.offset(u) - wanted
        // In pixels of a 1500 pixel frame.
        #expect((miss * miss).sum().squareRoot() * 750 < 0.75)
    }
}

@Test func distortedPairsStillMatch() throws {
    let result = try match(raw: foliage(), jpeg: foliage(stretch: -0.005, bend: -0.025, look: filmLook))
    #expect(result.errorWithoutTexture.mean < 1)
}

@Test func alignedPairsStayInPlace() {
    let found = Alignment(raw: foliage(), jpeg: foliage(look: filmLook))
    #expect(found.largestOffset(width: 1500, height: 1000) * 1500 < 0.25)
}

@Test func unrelatedImagesScorePoor() throws {
    // Same colors in other places: nothing consistent to learn.
    let raw = testImage(), other = testImage(shift: (211, 137))
    #expect(try match(raw: raw, jpeg: other).quality == "Poor")
}

/// Adds a fine checkerboard to the left half, which the fit then skips as texture.
func textured(_ image: PixelImage, tint: Int = 0) -> PixelImage {
    var rgba = image.rgba
    for y in 0..<image.height { for x in 0..<(image.width / 2) {
        let i = (y * image.width + x) * 4, wave = (x + y) % 2 == 0 ? 12 : -12
        rgba[i] = UInt8(clamping: Int(rgba[i]) + wave + tint)
        rgba[i + 1] = UInt8(clamping: Int(rgba[i + 1]) + wave)
        rgba[i + 2] = UInt8(clamping: Int(rgba[i + 2]) + wave - tint)
    } }
    return PixelImage(width: image.width, height: image.height, rgba: rgba)
}

@Test func tileScoreIgnoresTexture() throws {
    let result = try match(raw: testImage(), jpeg: textured(testImage(look: filmLook)))
    #expect(result.errorWithoutTexture.mean < 1)
}

@Test func tileScoreCatchesWrongColorTheMainScoreCannotSee() throws {
    // The same colors mean two things, so the textured half has to come out wrong.
    let result = try match(
        raw: testImage(twice: true), jpeg: textured(testImage(twice: true, look: filmLook), tint: 20)
    )
    #expect(result.errorWithoutTexture.mean > 1.5)
}

/// A photo with a patch whose colors appear nowhere else, and only with texture on top.
func scene(patch: SIMD3<Float>, grain: Float, look: (SIMD3<Float>) -> SIMD3<Float>) -> PixelImage {
    var rgba = testImage(look: look).rgba
    for y in 180..<300 { for x in 260..<460 {
        let wave: Float = (x + y) % 2 == 0 ? grain : -grain
        let c = (look(patch) + wave).clamped(lowerBound: .zero, upperBound: .one) * 255
        let i = (y * 480 + x) * 4
        for k in 0..<3 { rgba[i + k] = UInt8(c[k].rounded()) }
    } }
    return PixelImage(width: 480, height: 320, rgba: rgba)
}

/// The film look, except that one color goes its own way, as camera color often does.
func bent(around center: SIMD3<Float>, by change: SIMD3<Float>) -> (SIMD3<Float>) -> SIMD3<Float> {
    { c in
        let d = c - center
        return filmLook(c) + change * exp(-(d * d).sum() / 0.01)
    }
}

@Test(arguments: [
    (SIMD3<Float>(0.62, 0.52, 0.12), SIMD3<Float>(0.08, -0.06, 0.08)),  // textured sand
    (SIMD3<Float>(1.00, 0.10, 0.08), SIMD3<Float>(-0.15, 0.08, 0.05)),  // clipped red petals
    (SIMD3<Float>(0.02, 0.02, 0.02), SIMD3<Float>(0.08, 0.08, 0.10)),  // lifted deep shadows
])
func learnsColorsThatOnlyOccurInDifficultAreas(patch: SIMD3<Float>, change: SIMD3<Float>) throws {
    let look = bent(around: patch, by: change)
    let grain: Float = 0.03
    let lut = try match(
        raw: scene(patch: patch, grain: 0, look: { $0 }), jpeg: scene(patch: patch, grain: grain, look: look)
    ).lut
    let wanted = look(patch).clamped(lowerBound: .zero, upperBound: .one)
    #expect(deltaE00(labFromP3(lut.apply(patch)), labFromP3(wanted)) < 2)
}

@Test func localBrighteningIsReportedAsUneven() throws {
    let raw = testImage(twice: true), plain = testImage(twice: true, look: filmLook)
    var rgba = plain.rgba
    for y in 0..<plain.height { for x in 0..<(plain.width / 2) { for c in 0..<3 {
        let i = (y * plain.width + x) * 4 + c
        rgba[i] = UInt8(clamping: Int(rgba[i]) + 25)
    } } }
    let brightened = PixelImage(width: plain.width, height: plain.height, rgba: rgba)
    let even = try match(raw: raw, jpeg: plain).localLightness
    let uneven = try match(raw: raw, jpeg: brightened).localLightness
    #expect(even < 0.5)
    #expect(uneven > 2)
}

/// Many objects with nearly the same skin-like colors, each rendered a little differently by the
/// camera, as happens within one photo. Noise in the RAW must not hop between their colors.
@Test func noiseDoesNotTurnIntoBlotches() {
    var random = SplitMix64(state: 7)
    func noise(_ size: Float) -> SIMD3<Float> {
        func one() -> Float { (Float.random(in: -1...1, using: &random) + Float.random(in: -1...1, using: &random)) * size }
        return SIMD3(one(), one(), one())
    }
    let objects = (0..<40).map { _ in (color: SIMD3<Float>(0.62, 0.48, 0.395) + noise(0.06), offset: noise(0.06)) }
    var raw: [SIMD3<Float>] = [], jpeg: [SIMD3<Float>] = []
    for i in 0..<60_000 {
        let object = objects[i % objects.count], c = object.color + noise(0.006)
        raw.append(c + noise(0.006))
        jpeg.append(filmLook(c) + object.offset + noise(0.01))
    }
    let lut = fitLUT(raw: raw, jpeg: jpeg, weights: Array(repeating: 1, count: raw.count)).lut
    func colorPower(_ d: SIMD3<Float>) -> Float { (d.x - d.y) * (d.x - d.y) + (d.z - d.y) * (d.z - d.y) }
    var before: Float = 0, after: Float = 0
    for i in 0..<20_000 {
        let patch = objects[i % objects.count].color, n = noise(0.015)
        before += colorPower(n)
        after += colorPower(lut.apply(patch + n) - lut.apply(patch))
    }
    #expect((after / before).squareRoot() < 1.45)
}

/// A small orange object in a photo full of browns, greens and blues has to keep its own color.
@Test func smallDistinctObjectsKeepTheirColor() {
    var random = SplitMix64(state: 7)
    func noise() -> SIMD3<Float> {
        func one() -> Float { (Float.random(in: -1...1, using: &random) + Float.random(in: -1...1, using: &random)) * 0.03 }
        return SIMD3(one(), one(), one())
    }
    let common = [SIMD3<Float>(0.5, 0.35, 0.25), SIMD3(0.35, 0.45, 0.2), SIMD3(0.5, 0.6, 0.75), SIMD3(0.3, 0.28, 0.26)]
    var raw: [SIMD3<Float>] = [], jpeg: [SIMD3<Float>] = []
    for i in 0..<200_000 {
        let c = common[i % common.count] * Float.random(in: 0.4...1.25, using: &random) + noise()
        raw.append(c.clamped(lowerBound: .zero, upperBound: .one))
        jpeg.append(filmLook(raw[i]))
    }
    let orange = SIMD3<Float>(0.78, 0.42, 0.15), wanted = filmLook(orange) + SIMD3(0.06, 0.05, -0.05)
    for _ in 0..<100 {
        let n = noise()
        raw.append(orange + n)
        jpeg.append(wanted + n)
    }
    let lut = fitLUT(raw: raw, jpeg: jpeg, weights: Array(repeating: 1, count: raw.count)).lut
    #expect(deltaE00(labFromP3(lut.apply(orange)), labFromP3(wanted)) < 1)
}

/// Same matched color, two camera colors: orange prints here, skin there, on a white shirt.
func shirt(_ print: SIMD3<Float>, _ skin: SIMD3<Float>) -> FloatImage {
    floatImage(width: 900, height: 600) { x, y in
        if (300..<330).contains(x) && (200..<240).contains(y) { return print }
        if (345..<700).contains(x) && (150..<450).contains(y) { return skin }
        return SIMD3<Float>(0.85, 0.83, 0.80)
    }
}

@Test func localCorrectionSeparatesEqualColors() {
    let same = SIMD3<Float>(0.65, 0.41, 0.28)
    let orange = SIMD3<Float>(0.74, 0.44, 0.33), skin = SIMD3<Float>(0.64, 0.42, 0.30)
    let matched = shirt(same, same), camera = shirt(orange, skin)
    let out = LocalCorrection(matched: matched, jpeg: camera).apply(to: matched).rgba
    func color(_ x: Int, _ y: Int) -> SIMD3<Float> {
        let i = (y * 900 + x) * 4
        return SIMD3(out[i], out[i + 1], out[i + 2])
    }
    #expect(deltaE00(labFromP3(same), labFromP3(orange)) > 4)
    #expect(deltaE00(labFromP3(color(315, 220)), labFromP3(orange)) < 1.5)
    #expect(deltaE00(labFromP3(color(500, 300)), labFromP3(skin)) < 0.5)
    #expect(deltaE00(labFromP3(color(100, 100)), labFromP3(SIMD3(0.85, 0.83, 0.80))) < 0.5)
}

/// Both images come from one exposure, so they share their texture; the camera's is warmer.
@Test func localCorrectionKeepsTexture() {
    var random = SplitMix64(state: 11)
    let grain = (0..<(1200 * 800)).map { _ in Float.random(in: -0.03...0.03, using: &random) }
    func image(_ tint: SIMD3<Float>) -> FloatImage {
        floatImage(width: 1200, height: 800) { x, y in
            let n = grain[y * 1200 + x]
            return SIMD3<Float>(0.5 + n + Float(x) / 6000, 0.45 + n, 0.4 + n) + tint
        }
    }
    let matched = image(.zero), camera = image(SIMD3(0.04, 0, -0.03))
    let out = LocalCorrection(matched: matched, jpeg: camera).apply(to: matched)
    let ratio = roughness(out, plane: 0, left: true) / roughness(matched, plane: 0, left: true)
    #expect(ratio > 0.95 && ratio < 1.05)
}

@Test func averagingInventsNoDarkSpots() {
    // Thin bright lines on dark ground, where a sharper filter would dip below the ground.
    let ground = SIMD3<Float>(0.12, 0.08, 0.05)
    let image = floatImage(width: 600, height: 400) { x, _ in x % 90 < 6 ? SIMD3<Float>(repeating: 0.95) : ground }
    let small = image.averaged(width: 50, height: 33)
    for x in 0..<50 { #expect((small.color(x, 16) - ground).min() > -0.005) }
}

@Test func finalCheckFindsASmallWrongSpot() {
    let camera = testImage(look: filmLook)
    var rgba = camera.rgba
    for y in 200..<206 { for x in 300..<306 {
        rgba[(y * 480 + x) * 4] = UInt8(clamping: Int(rgba[(y * 480 + x) * 4]) - 60)
    } }
    let result = finalCheck(raw: testImage(), matched: PixelImage(width: 480, height: 320, rgba: rgba), camera: camera)
    #expect(result.error.mean < 0.1 && result.spots.count == 3)
    #expect(abs(result.spots[0].x - 303.0 / 480) < 0.01 && abs(result.spots[0].y - 203.0 / 320) < 0.01)
    #expect(result.spots[0].error > 5 && result.spots[1].error == 0)
}

func floatImage(width: Int = 256, height: Int = 256, _ color: (Int, Int) -> SIMD3<Float>) -> FloatImage {
    var rgba: [Float] = []
    for y in 0..<height { for x in 0..<width {
        let c = color(x, y)
        rgba += [c.x, c.y, c.z, 1]
    } }
    return FloatImage(width: width, height: height, rgba: rgba)
}

/// RMS difference between neighbors, for one plane (0 lightness, 1 and 2 color) and half of the image.
func roughness(_ image: FloatImage, plane: Int, left: Bool) -> Float {
    var sum: Float = 0, n: Float = 0
    for y in 16..<(image.height - 16) { for x in (left ? 16..<112 : 144..<240) {
        let v = image.planes[plane].values, i = y * image.width + x
        sum += (v[i + 1] - v[i]) * (v[i + 1] - v[i]); n += 1
    } }
    return (sum / n).squareRoot()
}

@Test func sharpensTextureButCalmsSkin() {
    // Left: even skin. Right: woven texture. The camera smooths one and sharpens the other.
    var random = SplitMix64(state: 3)
    func make(noise: Float, colorNoise: Float, texture: Float) -> FloatImage {
        floatImage { x, y in
            let n = Float.random(in: -noise...noise, using: &random)
            let c = Float.random(in: -colorNoise...colorNoise, using: &random)
            let weave: Float = x < 128 ? 0 : ((x / 2 + y / 2) % 2 == 0 ? texture : -texture)
            return SIMD3<Float>(0.6 + n + weave + c, 0.5 + n + weave, 0.4 + n + weave - c)
        }
    }
    let matched = make(noise: 0.02, colorNoise: 0.02, texture: 0.05)
    let camera = make(noise: 0.008, colorNoise: 0.004, texture: 0.12)
    let transfer = DetailTransfer(pieces: [(matched, camera)])
    let out = transfer.apply(to: matched)
    #expect(transfer.detail > 1.5 && transfer.colorNoise > 2)
    for (plane, left) in [(0, true), (0, false), (1, true), (2, true)] {
        let ratio = roughness(out, plane: plane, left: left) / roughness(camera, plane: plane, left: left)
        #expect(ratio > 0.7 && ratio < 1.4, "plane \(plane), left \(left)")
    }
    // The average color has to stay.
    for plane in 0..<3 {
        let before = matched.planes[plane].values.reduce(0, +), after = out.planes[plane].values.reduce(0, +)
        #expect(abs(before - after) / Float(256 * 256) < 0.001)
    }
}

@Test func equalImagesStayAsTheyAre() {
    let image = floatImage { x, y in SIMD3<Float>(Float(x) / 300, Float((x * 7 + y * 13) % 32) / 64, Float(y) / 300) }
    let out = DetailTransfer(pieces: [(image, image)]).apply(to: image)
    let largest = zip(out.rgba, image.rgba).map { abs($0 - $1) }.max()!
    #expect(largest < 0.001)
}

@Test func earlierResultsAreKept() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: base) }
    let wanted = base.appendingPathComponent("results", isDirectory: true)
    #expect(unusedFolder(wanted).lastPathComponent == "results")
    for expected in ["results-2", "results-3"] {
        try FileManager.default.createDirectory(at: unusedFolder(wanted), withIntermediateDirectories: true)
        #expect(unusedFolder(wanted).lastPathComponent == expected)
    }
}

@Test func refusesAClippedFrame() {
    let white = PixelImage(width: 64, height: 64, rgba: Array(repeating: 255, count: 64 * 64 * 4))
    #expect(throws: MatchError.tooFewSamples(0)) { try match(raw: white, jpeg: white) }
}

@Test func lutReturnsItsLatticeValues() {
    let raw: [SIMD3<Float>] = (0..<2000).map { i in
        let r = Float(i % 13) / 12, g = Float(i % 11) / 10, b = Float(i % 7) / 6
        return SIMD3<Float>(r, g, b)
    }
    let (lut, _) = fitLUT(raw: raw, jpeg: raw, weights: Array(repeating: 1, count: raw.count))
    for (r, g, b) in [(0, 0, 0), (32, 32, 32), (5, 20, 31)] {
        let node = SIMD3<Float>(Float(r), Float(g), Float(b)) / 32
        let out = lut.apply(node)
        #expect(distance(out, lut.values[lut.index(r, g, b)]) < 1e-5)
        #expect(distance(out, node) < 0.01)
    }
}

/// Largest difference in any channel.
func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    let d = a - b
    return max(abs(d.x), abs(d.y), abs(d.z))
}

@Test func aStoredMatchIsTheSame() throws {
    var fit = fitMatch(raw: testImage(), jpeg: testImage(look: filmLook))
    var alignment = fit.alignment
    alignment.terms = [0.01, -0.02, 0.003, 0.004, -0.005]
    fit = MatchFit(lut: fit.lut, alignment: alignment, coverage: fit.coverage)
    let data = try fit.data(), copy = try MatchFit(data: data)
    #expect(copy.lut.size == fit.lut.size && copy.lut.values == fit.lut.values)
    #expect(copy.alignment.terms == alignment.terms && copy.alignment.score == alignment.score)
    #expect(copy.coverage == fit.coverage)
    // A damaged file must be an error, not a wrong look.
    #expect(throws: (any Error).self) { try MatchFit(data: data.dropLast(100)) }
    #expect(throws: (any Error).self) { try MatchFit(data: Data()) }
}

@Test func gainMapCarriesTheLookToOtherExposures() {
    // The camera lightens and warms the right half. A brighter or darker photo needs the same factor.
    let width = 64, height = 16
    func scene(_ exposure: Float, camera: Bool) -> FloatImage {
        var rgba: [Float] = []
        for y in 0..<height { for x in 0..<width {
            let light = 0.02 + 0.2 * Float(y) / Float(height)
            let look: SIMD3<Float> = camera && x >= width / 2 ? SIMD3(1.5, 1.2, 0.9) : SIMD3(1, 1, 1)
            for channel in 0..<3 { rgba.append(pow(light * exposure * look[channel], 1 / 2.4) * 1.055 - 0.055) }
            rgba.append(1)
        } }
        return FloatImage(width: width, height: height, rgba: rgba)
    }
    let map = GainMap(cube: scene(1, camera: false), finished: scene(1, camera: true))
    for exposure: Float in [0.25, 0.5, 1, 2, 3] {
        let out = map.apply(to: scene(exposure, camera: false)).rgba
        let wanted = scene(exposure, camera: true).rgba
        #expect(zip(out, wanted).allSatisfy { abs($0 - $1) < 0.02 })
    }
}

@Test func gainMapStaysCalmInBlackAndWhite() {
    func flat(_ v: Float) -> FloatImage {
        FloatImage(width: 4, height: 4, rgba: (0..<16).flatMap { _ in [v, v, v, 1] })
    }
    // Black that the detail step lifted a little must not explode when brightened.
    #expect(GainMap(cube: flat(0), finished: flat(0.02)).apply(to: flat(0.1)).rgba[0] < 0.14)
    #expect(abs(GainMap(cube: flat(1), finished: flat(1)).apply(to: flat(0.6)).rgba[0] - 0.6) < 0.001)
}

@Test func tellsRecoveredFromLostHighlights() {
    func image(_ value: (Int) -> UInt8) -> PixelImage {
        PixelImage(width: 100, height: 10, rgba: (0..<1000).flatMap { i in [UInt8](repeating: value(i % 100), count: 3) + [255] })
    }
    let white = image { _ in 255 }
    #expect(recoveredHighlights(neutral: white, darker: image { _ in 140 }) == 0)
    #expect(recoveredHighlights(neutral: white, darker: image { UInt8(80 + $0) })! > 0.8)
    #expect(recoveredHighlights(neutral: image { _ in 200 }, darker: image { _ in 100 }) == nil)
}
