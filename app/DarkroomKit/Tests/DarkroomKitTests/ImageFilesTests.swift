#if canImport(ImageIO)
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
@testable import Core

@Test func aShareCopyIsSmallUprightAndWithoutLocation() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let original = folder.appendingPathComponent("camera.jpg"), copy = folder.appendingPathComponent("copy.jpg")
    let canvas = try #require(CGContext(
        data: nil, width: 600, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ))
    canvas.setFillColor(CGColor(gray: 0.5, alpha: 1))
    canvas.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
    let output = try #require(CGImageDestinationCreateWithURL(original as CFURL, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(output, try #require(canvas.makeImage()), [
        // Taken with the camera turned.
        kCGImagePropertyOrientation: 6,
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: "2026:12:28 10:00:00", kCGImagePropertyExifBodySerialNumber: "12345",
        ],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "DSC-RX100M7A"],
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 52.5, kCGImagePropertyGPSLatitudeRef: "N"],
    ] as CFDictionary)
    #expect(CGImageDestinationFinalize(output))

    #expect(imageAspect(original) == 400.0 / 600)
    #expect(imageAspect(folder) == nil)

    try writeShareCopy(of: original, original: original, to: copy, longEdge: 300)
    let source = try #require(CGImageSourceCreateWithURL(copy as CFURL, nil))
    let all = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    #expect(all[kCGImagePropertyPixelWidth] as? Int == 200 && all[kCGImagePropertyPixelHeight] as? Int == 300)
    #expect(all[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
    #expect((all[kCGImagePropertyProfileName] as? String)?.contains("sRGB") == true)
    let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any]
    #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2026:12:28 10:00:00")
    #expect(exif?[kCGImagePropertyExifBodySerialNumber] == nil)
    #expect((all[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "DSC-RX100M7A")
    #expect(all[kCGImagePropertyGPSDictionary] == nil)
    #expect(throws: (any Error).self) { try writeShareCopy(of: folder, original: original, to: copy) }
}

/// Four colors, one in each quarter, show where everything ends up.
@Test func cropsLikeTheEditorShowsIt() throws {
    let colors: [[UInt8]] = [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [255, 255, 0, 255]]
    let space = CGColorSpace(name: CGColorSpace.sRGB)!, context = CIContext()
    // From the top left in reading order.
    let bytes = (0..<(60 * 40)).flatMap { colors[$0 / 60 / 20 * 2 + $0 % 60 / 30] }
    let photo = CIImage(
        bitmapData: Data(bytes), bytesPerRow: 240, size: CGSize(width: 60, height: 40), format: .RGBA8, colorSpace: space
    )
    func quarters(_ crop: Crop) throws -> (size: CGSize, colors: [Int?]) {
        let image = photo.cropped(crop), width = Int(image.extent.width), height = Int(image.extent.height)
        var out = [UInt8](repeating: 0, count: width * height * 4)
        context.render(image, toBitmap: &out, rowBytes: width * 4, bounds: image.extent, format: .RGBA8, colorSpace: space)
        #expect((0..<(width * height)).allSatisfy { out[$0 * 4 + 3] == 255 }, "see-through border")
        return (image.extent.size, [(1, 1), (3, 1), (1, 3), (3, 3)].map { x, y in
            let i = (height * y / 4 * width + width * x / 4) * 4
            return colors.firstIndex { color in (0..<3).allSatisfy { abs(Int(color[$0]) - Int(out[i + $0])) < 8 } }
        })
    }
    var crop = Crop()
    #expect(try quarters(crop).colors == [0, 1, 2, 3])
    crop.turn()
    #expect(try quarters(crop).colors == [2, 0, 3, 1])
    #expect(try quarters(crop).size == CGSize(width: 40, height: 60))
    crop.mirror()
    #expect(try quarters(crop).colors == [0, 2, 1, 3])
    let tilted = Crop().straightened(5, photo: 1.5)
    #expect(try quarters(tilted).colors == [0, 1, 2, 3])
    #expect(try quarters(Crop(left: 0.5, bottom: 0.5)).colors == [1, 1, 1, 1])
    #expect(try quarters(Crop(left: 0.5, bottom: 0.5)).size == CGSize(width: 30, height: 20))
}
#endif
