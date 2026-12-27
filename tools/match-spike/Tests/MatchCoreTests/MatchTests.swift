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

@Test func findsASmallShift() throws {
    let result = align(raw: testImage(), jpeg: testImage(shift: (3, -2), look: filmLook), maxShift: 4)
    #expect(result.dx == 3 && result.dy == -2)
    #expect(result.score > 0.9)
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

@Test func restoresLostDetailWithoutShiftingColor() {
    let sharp = textured(testImage())
    let plane = sharp.lumaPlane(applying: nil), soft = plane.blurred(sigma: 0.6)
    var rgba = sharp.rgba
    for i in plane.values.indices { for c in 0..<3 {
        let value = Float(rgba[i * 4 + c]) + (soft.values[i] - plane.values[i]) * 0.5 * 255
        rgba[i * 4 + c] = UInt8(min(max(value, 0), 255).rounded())
    } }
    let blurred = PixelImage(width: sharp.width, height: sharp.height, rgba: rgba)
    let gain = DetailGain(matched: blurred.lumaPlane(applying: nil), jpeg: plane)
    #expect(gain.fine > 1.5)
    let restored = gain.apply(to: blurred)
    func difference(_ a: PixelImage) -> Float {
        zip(a.rgba, sharp.rgba).reduce(Float(0)) { $0 + abs(Float($1.0) - Float($1.1)) } / Float(a.rgba.count)
    }
    #expect(difference(restored) < difference(blurred) * 0.4)
}

@Test func equalImagesNeedNoExtraDetail() {
    let plane = textured(testImage()).lumaPlane(applying: nil)
    let gain = DetailGain(matched: plane, jpeg: plane)
    #expect(gain.fine == 1 && gain.medium == 1)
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
