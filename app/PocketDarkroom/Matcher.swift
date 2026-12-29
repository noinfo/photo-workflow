import Core
import CoreImage
import Foundation
import ImageIO
import MatchCore
import OSLog

private let logger = Logger(subsystem: "pocketdarkroom", category: "match")

/// Develops RAWs to look like their camera JPEG, one at a time, because each needs several hundred MB.
actor Matcher {
    static let shared = Matcher()
    /// shortcut: too small to judge sharpness at 100%, raise it once the last steps of the match run on the GPU.
    static let longEdge = 2048
    private let context = CIContext(options: [.cacheIntermediates: false])

    /// Writes the result to a file and returns it. Finished photos are not matched again.
    func develop(_ raw: Asset, matchedTo jpeg: Asset?, in library: Library) throws -> URL {
        // The user may have moved on while this photo waited for its turn.
        try Task.checkCancellation()
        let target = library.preview(ofRAW: raw, matchedTo: jpeg)
        if FileManager.default.fileExists(atPath: target.path) { return target }
        try autoreleasepool {
            let clock = ContinuousClock(), start = clock.now
            // Both are opened once and kept as pixels. Otherwise Core Image does it again for each use below.
            let neutral = try fixed(Self.small(neutralRAW(library.original(raw)).image, longEdge: 3000))
            let decoded = clock.now
            let image: CIImage
            if let jpeg {
                let camera = try fixed(Self.small(cameraJPEG(library.original(jpeg)), longEdge: 3000))
                let fit = try fitMatch(raw: neutral, jpeg: camera, context: context)
                image = matchedImage(fit, raw: neutral, jpeg: Self.small(camera, longEdge: Self.longEdge), context: context)
            } else {
                image = Self.small(neutral, longEdge: Self.longEdge)
            }
            let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
            guard let data = context.jpegRepresentation(of: image, colorSpace: matchSpace, options: [quality: 0.95]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
            let format = Duration.UnitsFormatStyle(allowedUnits: [.milliseconds], width: .narrow)
            let times = "RAW \((decoded - start).formatted(format)), rest \((clock.now - decoded).formatted(format))"
            logger.info("\(raw.fileName, privacy: .public): \(times, privacy: .public)")
        }
        return target
    }

    private func fixed(_ image: CIImage) throws -> CIImage {
        guard let pixels = context.createCGImage(image, from: image.extent, format: .RGBAh, colorSpace: matchSpace) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return CIImage(cgImage: pixels)
    }

    private static func small(_ image: CIImage, longEdge: Int) -> CIImage {
        let size = image.extent.size, scale = min(1, CGFloat(longEdge) / max(size.width, size.height))
        return resized(image, width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()))
    }
}
