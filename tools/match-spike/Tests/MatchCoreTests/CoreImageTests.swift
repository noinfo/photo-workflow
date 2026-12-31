#if canImport(CoreImage)
import CoreImage
import Foundation
import Testing
@testable import MatchCore

func ciImage(_ image: PixelImage) -> CIImage {
    CIImage(
        bitmapData: Data(image.rgba), bytesPerRow: image.width * 4,
        size: CGSize(width: image.width, height: image.height), format: .RGBA8, colorSpace: matchSpace
    )
}

@Test func matchesThroughCoreImage() throws {
    let context = CIContext()
    let raw = ciImage(testImage()), look = testImage(look: filmLook)
    // Through a real JPEG file, at another size than the RAW.
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).jpg")
    defer { try? FileManager.default.removeItem(at: url) }
    let camera = resized(ciImage(look), width: 960, height: 640)
    try context.writeJPEGRepresentation(
        of: camera, to: url, colorSpace: matchSpace,
        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95]
    )
    let result = try match(raw: raw, jpeg: cameraJPEG(url), context: context)
    #expect(result.errorBefore.mean > 3)
    #expect(result.error.mean < 1.5)
}

@Test func gpuCubeAgreesWithTheMeasuredOne() throws {
    let source = testImage()
    let lut = try match(raw: source, jpeg: testImage(look: filmLook)).lut
    let gpu = try pixels(applying(lut, to: ciImage(source)), width: source.width, height: source.height, context: CIContext())
    for y in stride(from: 0, to: source.height, by: 7) {
        for x in stride(from: 0, to: source.width, by: 7) {
            #expect(distance(gpu.color(x, y), lut.apply(source.color(x, y))) < 2.5 / 255)
        }
    }
}

@Test func matchedImageKeepsSizeAndPlace() throws {
    let context = CIContext(), source = testImage(), look = testImage(look: filmLook)
    let result = try match(raw: source, jpeg: look)
    let image = try matchedImage(result.fit, raw: ciImage(source), jpeg: ciImage(look), context: context)
    let out = try pixels(image, width: source.width, height: source.height, context: context)
    #expect(distance(out.color(100, 40), look.color(100, 40)) < 0.03)
    #expect(distance(out.color(400, 290), look.color(400, 290)) < 0.03)
}

@Test func editsGoUnderTheMatch() throws {
    let context = CIContext(), url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).dng")
    defer { try? FileManager.default.removeItem(at: url) }
    try sampleDNG(width: 960, height: 640).write(to: url)
    let raw = try neutralRAW(url).image
    // The camera's look: brighter and warmer.
    let source = try pixels(raw, width: 960, height: 640, context: context)
    let look = ciImage(PixelImage(width: 960, height: 640, rgba: (0..<(960 * 640)).flatMap { i -> [UInt8] in
        let c = filmLook(source.color(i % 960, i / 960)) * 255
        return [UInt8(c.x.rounded()), UInt8(c.y.rounded()), UInt8(c.z.rounded()), 255]
    }))
    let fit = try fitMatch(raw: raw, jpeg: look, context: context)
    let small = resized(look, width: 480, height: 320)
    let finished = try matchedImage(fit, raw: raw, jpeg: small, context: context)
    let photo = try EditablePhoto(url, longEdge: 480, match: (fit, finished), context: context)
    func average(_ image: CIImage) throws -> SIMD3<Float> {
        let p = try pixels(image, width: 48, height: 32, context: context)
        return (0..<(48 * 32)).map { p.color($0 % 48, $0 / 48) }.reduce(.zero, +) / Float(48 * 32)
    }
    let unedited = try average(photo.image())
    #expect(try distance(unedited, average(finished)) < 0.01)
    let darker = try average(photo.image(exposure: -1))
    #expect(darker.max() < unedited.min())
    let warmer = try average(photo.image(warmth: 36))
    #expect(warmer.x / warmer.z > 1.05 * unedited.x / unedited.z)
    let magenta = try average(photo.image(tint: 60))
    #expect((magenta.x + magenta.z) / magenta.y > 1.03 * (unedited.x + unedited.z) / unedited.y)
    // The 75 darkest and 75 brightest of 1536 pixels, found in the unedited photo.
    let before = try pixels(photo.image(), width: 48, height: 32, context: context)
    let order = (0..<(48 * 32)).sorted { before.color($0 % 48, $0 / 48).max() < before.color($1 % 48, $1 / 48).max() }
    func change(_ image: CIImage) throws -> (dark: Float, bright: Float) {
        let after = try pixels(image, width: 48, height: 32, context: context)
        func mean(_ places: ArraySlice<Int>) -> Float {
            places.map { (after.color($0 % 48, $0 / 48) - before.color($0 % 48, $0 / 48)).sum() / 3 }.reduce(0, +) / Float(places.count)
        }
        return (mean(order.prefix(75)), mean(order.suffix(75)))
    }
    let recovered = try change(photo.image(highlights: -100))
    #expect(recovered.bright < -0.02 && recovered.bright < recovered.dark)
    let lifted = try change(photo.image(shadows: 100))
    #expect(lifted.dark > 0.02 && lifted.dark > lifted.bright)
    let stronger = try change(photo.image(contrast: 100)), flatter = try change(photo.image(contrast: -100))
    #expect(stronger.bright - stronger.dark > 0.02 && flatter.bright - flatter.dark < -0.02)
    // At full size it is the same photo, with more to see.
    let plain = try photo.enlarged(camera: nil, context: context).image()
    // With itself as the camera JPEG, all has to stay as it is.
    let full = try photo.enlarged(camera: plain, context: context)
    #expect(try full.image().extent.size == CGSize(width: 960, height: 640))
    for edited in [try (photo.image(), full.image()), try (photo.image(exposure: -1, highlights: -60, shadows: 60, warmth: 20, clarity: 50),
                                                         full.image(exposure: -1, highlights: -60, shadows: 60, warmth: 20, clarity: 50))] {
        let small = try pixels(edited.0, width: 48, height: 32, context: context)
        let large = try pixels(edited.1, width: 48, height: 32, context: context)
        let off = (0..<(48 * 32)).map { distance(small.color($0 % 48, $0 / 48), large.color($0 % 48, $0 / 48)) }
        #expect(off.reduce(0, +) / Float(off.count) < 0.02)
    }
    // The eyedropper, on the place that is closest to gray anyway, after both sliders were moved.
    func cast(_ image: CIImage, _ i: Int) throws -> Float {
        let color = try pixels(image, width: 48, height: 32, context: context).color(i % 48, i / 48)
        return color.max() - color.min()
    }
    let gray = try #require((0..<(48 * 32)).min { a, b in
        let (a, b) = (before.color(a % 48, a / 48), before.color(b % 48, b / 48))
        return a.max() - a.min() < b.max() - b.min()
    })
    let result = try photo.whiteBalance(
        at: CGPoint(x: (Double(gray % 48) + 0.5) / 48, y: (Double(gray / 48) + 0.5) / 32), warmth: 9, tint: -20, context: context
    )
    let balanced = try #require(result.found, "\(result.trace)")
    let shifted = try cast(photo.image(contrast: 20, warmth: 9, tint: -20), gray)
    #expect(try cast(photo.image(contrast: 20, warmth: balanced.warmth, tint: balanced.tint), gray) < shifted / 3)
    // Going back is exact, because nothing builds on the earlier edits.
    #expect(try distance(average(photo.image()), unedited) < 0.002)
}

/// A lamp, of which the camera has only balanced out a part. Needs more than the decoder can do.
@Test func theEyedropperReachesWarmLight() throws {
    let context = CIContext(), folder = FileManager.default.temporaryDirectory
    let lamp = [1.7, 1, 0.4], warmer = [1.7 * 1.26, 0.7, 0.4 * 0.25]
    func photo(_ light: [Double], _ asShot: [Double]) throws -> EditablePhoto {
        let url = folder.appending(path: "\(UUID()).dng")
        try sampleDNG(width: 960, height: 640, light: light, asShot: asShot).write(to: url)
        return try EditablePhoto(url, longEdge: 480, match: nil, context: context)
    }
    func color(_ image: CIImage, _ i: Int) throws -> SIMD3<Float> {
        try pixels(image, width: 48, height: 32, context: context).color(i % 48, i / 48)
    }
    // Gray in the scene, so found in the same scene in white light.
    let white = try pixels(photo([1, 1, 1], [1, 1, 1]).image(), width: 48, height: 32, context: context)
    let gray = try #require((0..<(48 * 32)).min { a, b in
        let (a, b) = (white.color(a % 48, a / 48), white.color(b % 48, b / 48))
        return a.max() - a.min() < b.max() - b.min()
    })
    let warm = try photo(warmer, lamp), before = try color(warm.image(), gray)
    func balance(_ exposure: Double) throws -> (warmth: Double, tint: Double) {
        let result = try warm.whiteBalance(
            at: CGPoint(x: (Double(gray % 48) + 0.5) / 48, y: (Double(gray / 48) + 0.5) / 32), exposure: exposure, warmth: 0, tint: 0,
            context: context
        )
        return try #require(result.found, "\(result.trace)")
    }
    let found = try balance(0)
    let after = try color(warm.image(warmth: found.warmth, tint: found.tint), gray)
    #expect(before.x - before.z > 0.1)
    #expect(after.max() - after.min() < 0.03, "\(found) from \(warm.temperature) K: \(before) to \(after)")
    // So bright that it is plain white in the photo. The RAW still has the color.
    let burned = try color(warm.image(exposure: 5), gray), fromWhite = try balance(5)
    #expect(burned.min() > 0.95)
    #expect(abs(fromWhite.warmth - found.warmth) < 10 && abs(fromWhite.tint - found.tint) < 15, "\(fromWhite), not \(found)")
}

/// However far the sliders go, brighter must stay brighter, give or take half a step of 8 bits. Otherwise skies get dark rings around the sun.
@Test func lightSlidersKeepTheOrderOfTones() throws {
    let context = CIContext(), width = 256
    let ramp = ciImage(PixelImage(width: width, height: 4, rgba: (0..<(width * 4)).flatMap { i -> [UInt8] in
        let value = UInt8(i % width)
        return [value, value, value, 255]
    }))
    func check(_ image: CIImage, _ name: String, _ context: CIContext) throws {
        let out = try floatPixels(image, width: width, height: 4, context: context)
        let light = out.planes[0].values
        for x in 1..<width { #expect(light[width + x] >= light[width + x - 1] - 0.002, "\(name) at \(x)") }
    }
    // The first render of a context once came out wrong, in one of three runs.
    let dark = ramp.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -highlightStops])
    for round in 0..<20 {
        try check(toned(ramp, darker: dark, highlights: -100, shadows: 0), "round \(round)", CIContext())
    }
    for amount in [-100.0, -50, 50, 100] {
        let darker = ramp.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: min(0, amount / 100 * highlightStops)])
        try check(toned(ramp, darker: darker, highlights: amount, shadows: 0), "highlights \(amount)", context)
        try check(toned(ramp, darker: ramp, highlights: 0, shadows: amount), "shadows \(amount)", context)
        try check(toned(ramp, darker: darker, highlights: amount, shadows: -amount), "both \(amount)", context)
        try check(contrasted(ramp, amount), "contrast \(amount)", context)
        try check(clarified(ramp, amount), "clarity \(amount)", context)
    }
}

/// Clouds must not turn into a flat gray.
@Test func fineDetailFollowsTheSliders() throws {
    let context = CIContext(), width = 256
    let stripes = ciImage(PixelImage(width: width, height: 64, rgba: (0..<(width * 64)).flatMap { i -> [UInt8] in
        let value: UInt8 = (i % width / 6) % 2 == 0 ? 215 : 200
        return [value, value, value, 255]
    }))
    func contrast(_ image: CIImage) throws -> Float {
        let light = try floatPixels(image, width: width, height: 64, context: context).planes[0].values
        let middle = light[(width * 32 + 60)..<(width * 32 + 190)]
        return middle.max()! - middle.min()!
    }
    let darker = stripes.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -highlightStops])
    let after = try contrast(toned(stripes, darker: darker, highlights: -100, shadows: 0))
    #expect(try after > 0.4 * contrast(stripes))
    // The same stripes show what clarity does.
    #expect(try contrast(clarified(stripes, 100)) > 1.4 * contrast(stripes))
    #expect(try contrast(clarified(stripes, -100)) < 0.7 * contrast(stripes))
}

/// Noise and texture are equally strong here. Only the camera JPEG tells which is which.
@Test func noiseGoesAndTextureStays() throws {
    let context = CIContext(), width = 256, height = 128
    var random = SplitMix64(state: 5)
    func image(noise: Int) -> CIImage {
        var rgba: [UInt8] = []
        for i in 0..<(width * height) {
            let x = i % width, stripe = x < width / 2 ? 0 : (x / 6 % 2 == 0 ? 12 : -12)
            for _ in 0..<3 { rgba.append(UInt8(128 + stripe + Int.random(in: -noise...noise, using: &random))) }
            rgba.append(255)
        }
        return ciImage(PixelImage(width: width, height: height, rgba: rgba))
    }
    /// How far the flat left side is from even, and how much the stripes on the right differ, in lightness.
    func measured(_ image: CIImage) throws -> (noise: Float, stripes: Float) {
        let light = try floatPixels(image, width: width, height: height, context: context).planes[0].values
        var noise: Float = 0, bright: Float = 0, dark: Float = 0
        for y in 20..<108 {
            for x in 20..<108 { noise += abs(light[y * width + x] - 128.0 / 255) / Float(88 * 88) }
            for x in 150..<234 {
                if x / 6 % 2 == 0 { bright += light[y * width + x] / Float(88 * 42) } else { dark += light[y * width + x] / Float(88 * 42) }
            }
        }
        return (noise, bright - dark)
    }
    let noisy = image(noise: 16), clean = image(noise: 0), even = CIImage(color: .white).cropped(to: noisy.extent)
    let factors = try detailFactors(for: noisy, like: clean, times: even)
    let before = try measured(noisy), after = try measured(matched(noisy, Alignment(), gain: factors)), wanted = try measured(clean)
    #expect(after.noise < 0.35 * before.noise, "\(after.noise) of \(before.noise)")
    #expect(abs(after.stripes / wanted.stripes - 1) < 0.2, "\(after.stripes) instead of \(wanted.stripes)")
}

@Test func gpuPutsTheMatchInTheSamePlace() throws {
    let context = CIContext(), source = FloatImage(testImage())
    // Clearly off in x, y and toward the edges, so that a wrong sign or direction shows.
    var alignment = Alignment()
    alignment.terms = [0.02, -0.03, 0.01, 0.01, 0.005]
    let cube = alignment.warped(source)
    let gain = GainMap(cube: cube, finished: FloatImage(testImage(look: filmLook)))
    let wanted = PixelImage(gain.apply(to: cube))
    let image = try matched(ciImage(testImage()), alignment, gain: gain.image)
    let out = try pixels(image, width: source.width, height: source.height, context: context)
    var far = 0
    for y in 0..<source.height { for x in 0..<source.width where distance(out.color(x, y), wanted.color(x, y)) > 0.03 { far += 1 } }
    // Only hard edges may differ, because the two blend neighboring pixels differently.
    #expect(Double(far) / Double(source.width * source.height) < 0.05)
}

@Test func anEmptyRenderIsAnError() throws {
    let context = CIContext(), nothing = CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
    #expect(throws: MatchError.renderFailed) { try pixels(nothing, width: 300, height: 200, context: context) }
    #expect(throws: MatchError.renderFailed) { try floatPixels(nothing, width: 300, height: 200, context: context) }
}

@Test func refusesDifferentShapes() {
    let raw = ciImage(testImage())
    let square = raw.cropped(to: CGRect(x: 0, y: 0, width: 320, height: 320))
    #expect(throws: MatchError.self) { try match(raw: raw, jpeg: square, context: CIContext()) }
}

@Test func reportsAnUnreadableRAW() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).ARW")
    try Data("not a photo".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: MatchError.self) { try neutralRAW(url) }
}
#endif
