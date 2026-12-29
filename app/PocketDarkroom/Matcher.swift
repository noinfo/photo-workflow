import Core
import CoreImage
import Foundation
import ImageIO
import MatchCore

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
            let neutral = try neutralRAW(library.original(raw)).image
            let image: CIImage
            if let jpeg {
                let camera = try cameraJPEG(library.original(jpeg))
                let result = try match(raw: neutral, jpeg: camera, context: context)
                image = matchedImage(result, raw: neutral, jpeg: Self.small(camera), context: context)
            } else {
                image = Self.small(neutral)
            }
            let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
            guard let data = context.jpegRepresentation(of: image, colorSpace: matchSpace, options: [quality: 0.95]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        }
        return target
    }

    private static func small(_ image: CIImage) -> CIImage {
        let size = image.extent.size, scale = min(1, CGFloat(longEdge) / max(size.width, size.height))
        return resized(image, width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()))
    }
}
