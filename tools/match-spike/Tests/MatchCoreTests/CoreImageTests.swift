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
    let unedited = try average(photo.image(exposure: 0, warmth: 0, tint: 0))
    #expect(try distance(unedited, average(finished)) < 0.01)
    let darker = try average(photo.image(exposure: -1, warmth: 0, tint: 0))
    #expect(darker.max() < unedited.min())
    let warmer = try average(photo.image(exposure: 0, warmth: 60, tint: 0))
    #expect(warmer.x / warmer.z > 1.05 * unedited.x / unedited.z)
    let magenta = try average(photo.image(exposure: 0, warmth: 0, tint: 60))
    #expect((magenta.x + magenta.z) / magenta.y > 1.03 * (unedited.x + unedited.z) / unedited.y)
    // Going back is exact, because nothing builds on the earlier edits.
    #expect(try distance(average(photo.image(exposure: 0, warmth: 0, tint: 0)), unedited) < 0.002)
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
