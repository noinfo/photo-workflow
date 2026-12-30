import Core
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Makes small previews when a tile first needs one, and keeps them as files. One at a time, to stay out of the
/// way of a running import.
actor Thumbnails {
    static let shared = Thumbnails()
    private static let size = 640

    func image(_ asset: Asset, in library: Library) -> UIImage? {
        // The tile may have scrolled away while it waited for its turn.
        guard !Task.isCancelled else { return nil }
        let file = library.thumbnail(asset)
        if let saved = UIImage(contentsOfFile: file.path) { return saved.preparingForDisplay() }
        guard let image = Self.make(library.original(asset), kind: asset.kind) else { return nil }
        Self.save(image, to: file)
        return UIImage(cgImage: image)
    }

    /// A small version of an edited photo, nil if it is not developed yet.
    func edited(_ preview: URL) -> UIImage? {
        guard !Task.isCancelled, FileManager.default.fileExists(atPath: preview.path) else { return nil }
        return Self.make(preview, kind: .jpeg).map { UIImage(cgImage: $0) }
    }

    private static func make(_ url: URL, kind: FileKind) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        func thumbnail(_ option: CFString) -> CGImage? {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
                option: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size,
            ] as CFDictionary)
        }
        // A RAW holds a large preview, which is much faster than developing it. The one in a JPEG is tiny.
        if kind == .raw, let preview = thumbnail(kCGImageSourceCreateThumbnailFromImageIfAbsent),
           max(preview.width, preview.height) >= size * 3 / 4 {
            return preview
        }
        return thumbnail(kCGImageSourceCreateThumbnailFromImageAlways)
    }

    /// If this fails, the preview is simply made again next time.
    private static func save(_ image: CGImage, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        if CGImageDestinationFinalize(output) { try? (data as Data).write(to: url, options: .atomic) }
    }
}
