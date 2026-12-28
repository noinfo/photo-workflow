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
    let gpu = pixels(applying(lut, to: ciImage(source)), width: source.width, height: source.height, context: CIContext())
    for y in stride(from: 0, to: source.height, by: 7) {
        for x in stride(from: 0, to: source.width, by: 7) {
            #expect(distance(gpu.color(x, y), lut.apply(source.color(x, y))) < 2.5 / 255)
        }
    }
}

@Test func matchedImageKeepsSizeAndPlace() throws {
    let context = CIContext(), source = testImage(), look = testImage(look: filmLook)
    let result = try match(raw: source, jpeg: look)
    let image = matchedImage(result, raw: ciImage(source), jpeg: ciImage(look), context: context).image
    let out = pixels(image, width: source.width, height: source.height, context: context)
    #expect(distance(out.color(100, 40), look.color(100, 40)) < 0.03)
    #expect(distance(out.color(400, 290), look.color(400, 290)) < 0.03)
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
