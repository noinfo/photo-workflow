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

/// Four colors, one in each quarter, show where everything ends up.
@Test func cropsLikeTheEditorShowsIt() throws {
    let colors: [[UInt8]] = [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [255, 255, 0, 255]]
    let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.noneSkipLast.rawValue
    // From the top left in reading order.
    let bytes = (0..<(60 * 40)).flatMap { colors[$0 / 60 / 20 * 2 + $0 % 60 / 30] }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let photo = CGImage(
        width: 60, height: 40, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 240, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
    func quarters(_ crop: Crop) throws -> (size: CGSize, colors: [Int?]) {
        let cropped = photo.cropped(crop)
        let image = try #require(cropped), width = image.width, height = image.height
        var out = [UInt8](repeating: 0, count: width * height * 4)
        out.withUnsafeMutableBytes {
            let context = CGContext(
                data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: info
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // Every color has at least one full channel.
        #expect((0..<(width * height)).allSatisfy { out[($0 * 4)..<($0 * 4 + 3)].max()! > 120 }, "dark border")
        return (CGSize(width: width, height: height), [(1, 1), (3, 1), (1, 3), (3, 3)].map { x, y in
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
