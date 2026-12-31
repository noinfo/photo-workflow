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
    try writeShareCopy(of: original, original: original, to: copy, longEdge: 100_000)
    let fullSize = try #require(CGImageSourceCreateWithURL(copy as CFURL, nil))
    let whole = try #require(CGImageSourceCopyPropertiesAtIndex(fullSize, 0, nil) as? [CFString: Any])
    #expect(whole[kCGImagePropertyPixelWidth] as? Int == 400 && whole[kCGImagePropertyPixelHeight] as? Int == 600)
    #expect(throws: (any Error).self) { try writeShareCopy(of: folder, original: original, to: copy) }
}

/// Four colors, one in each quarter, show where everything ends up.
@Test func cropsLikeTheEditorShowsIt() throws {
    let colors: [[UInt8]] = [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255], [255, 255, 0, 255]]
    let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.noneSkipLast.rawValue
    // From the top left in reading order.
    var bytes: [UInt8] = []
    for y in 0..<40 {
        for x in 0..<60 { bytes += colors[y / 20 * 2 + x / 30] }
    }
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
        func color(_ x: Int, _ y: Int) -> [Int] {
            let start = (y * width + x) * 4
            return out[start..<(start + 3)].map { Int($0) }
        }
        // Every color has at least one full channel.
        var darkest = 255
        for y in 0..<height {
            for x in 0..<width { darkest = min(darkest, color(x, y).max() ?? 0) }
        }
        #expect(darkest > 120, "dark border")
        var found: [Int?] = []
        for (x, y) in [(1, 1), (3, 1), (1, 3), (3, 3)] {
            let seen = color(width * x / 4, height * y / 4)
            found.append(colors.firstIndex { (known: [UInt8]) -> Bool in
                (0..<3).allSatisfy { (i: Int) -> Bool in abs(Int(known[i]) - seen[i]) < 8 }
            })
        }
        return (CGSize(width: width, height: height), found)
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
    // Zoomed in, a part must show what is there in the whole.
    for crop in [Crop(), crop, tilted, Crop(left: 0.2, top: 0.1, turns: 1)] {
        let cropped = photo.cropped(crop)
        let whole = CIImage(cgImage: try #require(cropped)), full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let rect = CGRect(x: 0.6, y: 0.1, width: 0.3, height: 0.2), context = CIContext()
        func average(_ image: CIImage) -> [Int] {
            let mean = image.applyingFilter("CIAreaAverage", parameters: ["inputExtent": CIVector(cgRect: image.extent)])
            var out = [UInt8](repeating: 0, count: 4)
            context.render(mean, toBitmap: &out, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: space)
            return out.map { Int($0) }
        }
        let one = average(CIImage(cgImage: photo).part(rect, of: crop, largestWidth: 1000))
        let other = average(whole.part(rect, of: Crop(), largestWidth: 1000))
        for channel in 0..<4 { #expect(abs(one[channel] - other[channel]) < 25, "\(crop): \(one), not \(other)") }
        #expect(CIImage(cgImage: photo).part(full, of: crop, largestWidth: 20).extent.width == 20)
    }
}
#endif
