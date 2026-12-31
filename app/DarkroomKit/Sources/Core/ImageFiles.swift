#if canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO

/// Writes a JPEG for other people, not larger than `source`: upright, in sRGB, because some apps ignore any other color space.
/// Capture data comes from `original`, the camera's file, and only what is listed here: never the location, the maker
/// notes or serial numbers.
public func writeShareCopy(of source: URL, original: URL, to target: URL, longEdge: Int = 2048, quality: Double = 0.9) throws {
    let options = [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: longEdge,
    ] as CFDictionary
    guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options),
          let canvas = CGContext(
              data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
          )
    else { throw CocoaError(.fileReadCorruptFile) }
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

    var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
    if let camera = CGImageSourceCreateWithURL(original as CFURL, nil),
       let all = CGImageSourceCopyPropertiesAtIndex(camera, 0, nil) as? [CFString: Any] {
        for (group, keys) in sharedProperties {
            let values = (all[group] as? [CFString: Any] ?? [:]).filter { keys.contains($0.key) }
            if !values.isEmpty { properties[group] = values }
        }
    }
    guard let result = canvas.makeImage(),
          let output = CGImageDestinationCreateWithURL(target as CFURL, "public.jpeg" as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(output, result, properties as CFDictionary)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
}

/// Width divided by height, after turning the photo the way it was held. Reads only the start of the file.
public func imageAspect(_ url: URL) -> Double? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = all[kCGImagePropertyPixelWidth] as? Double, let height = all[kCGImagePropertyPixelHeight] as? Double,
          width > 0, height > 0
    else { return nil }
    // From 5 on, the camera was held upright.
    return all[kCGImagePropertyOrientation] as? Int ?? 1 >= 5 ? height / width : width / height
}

private var sharedProperties: [CFString: Set<CFString>] {
    [
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal, kCGImagePropertyExifDateTimeDigitized,
            kCGImagePropertyExifOffsetTimeOriginal, kCGImagePropertyExifSubsecTimeOriginal,
            kCGImagePropertyExifExposureTime, kCGImagePropertyExifFNumber, kCGImagePropertyExifISOSpeedRatings,
            kCGImagePropertyExifFocalLength, kCGImagePropertyExifFocalLenIn35mmFilm, kCGImagePropertyExifLensModel,
        ],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFDateTime,
            kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright,
        ],
    ]
}
#endif
