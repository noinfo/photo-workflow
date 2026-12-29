#if canImport(ImageIO)
import CoreGraphics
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
#endif
