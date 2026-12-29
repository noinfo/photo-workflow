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
    /// Remembers the opened RAW, so that a slider only repeats what it changes.
    private let editContext = CIContext(options: [.cacheIntermediates: true])

    /// The photo that was edited last. Only one, because it keeps several hundred MB.
    private var editing: (raw: Asset, jpeg: Asset?, photo: EditablePhoto)? {
        didSet { if editing == nil { editContext.clearCaches() } }
    }

    /// Writes the result to a file and returns it. Finished photos are not matched again.
    func develop(_ raw: Asset, matchedTo jpeg: Asset?, edits: Edits, in library: Library) throws -> URL {
        // The user may have moved on while this photo waited for its turn.
        try Task.checkCancellation()
        if editing?.raw != raw { editing = nil }
        let target = library.preview(ofRAW: raw, matchedTo: jpeg, edits: edits)
        if FileManager.default.fileExists(atPath: target.path) { return target }
        try autoreleasepool {
            let image = edits == Edits()
                ? try match(raw, to: jpeg, in: library).image
                : try editable(raw, matchedTo: jpeg, in: library).image(edits)
            let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
            let renderer = edits == Edits() ? context : editContext
            guard let data = renderer.jpegRepresentation(of: image, colorSpace: matchSpace, options: [quality: 0.95]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        }
        if edits != Edits() { try library.removeEditedPreviews(ofRAW: raw, except: target) }
        return target
    }

    /// The photo with these edits, straight to the screen. The first call for a photo has to match it again.
    func show(_ raw: Asset, matchedTo jpeg: Asset?, edits: Edits, in library: Library) throws -> CGImage {
        // While a slider moves, only the newest of the waiting positions counts.
        try Task.checkCancellation()
        return try autoreleasepool {
            let photo = try editable(raw, matchedTo: jpeg, in: library)
            let clock = ContinuousClock(), start = clock.now
            let image = try photo.image(edits)
            guard let pixels = editContext.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: matchSpace) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            logger.info("\(raw.fileName, privacy: .public): edit \(milliseconds(clock.now - start), privacy: .public)")
            return pixels
        }
    }

    /// shortcut: matches again each time editing starts, store the match if that second gets in the way.
    private func editable(_ raw: Asset, matchedTo jpeg: Asset?, in library: Library) throws -> EditablePhoto {
        if let editing, editing.raw == raw, editing.jpeg == jpeg { return editing.photo }
        editing = nil
        let matched = try jpeg.map { try match(raw, to: $0, in: library) }
        let photo = try EditablePhoto(
            library.original(raw), longEdge: Self.longEdge,
            match: matched.flatMap { result in result.fit.map { (fit: $0, finished: result.image) } }, context: editContext
        )
        editing = (raw, jpeg, photo)
        return photo
    }

    private func match(_ raw: Asset, to jpeg: Asset?, in library: Library) throws -> (image: CIImage, fit: MatchFit?) {
        let clock = ContinuousClock(), start = clock.now
        // Both are opened once and kept as pixels. Otherwise Core Image does it again for each use below.
        let neutral = try fixed(Self.small(neutralRAW(library.original(raw)).image, longEdge: 3000))
        guard let jpeg else { return (Self.small(neutral, longEdge: Self.longEdge), nil) }
        let decoded = clock.now
        let camera = try fixed(Self.small(cameraJPEG(library.original(jpeg)), longEdge: 3000))
        let fit = try fitMatch(raw: neutral, jpeg: camera, context: context)
        let image = matchedImage(fit, raw: neutral, jpeg: Self.small(camera, longEdge: Self.longEdge), context: context)
        let times = "RAW \(milliseconds(decoded - start)), rest \(milliseconds(clock.now - decoded))"
        logger.info("\(raw.fileName, privacy: .public): \(times, privacy: .public)")
        return (image, fit)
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

private extension EditablePhoto {
    func image(_ edits: Edits) throws -> CIImage {
        try image(exposure: edits.exposure, warmth: edits.warmth, tint: edits.tint)
    }
}

private func milliseconds(_ duration: Duration) -> String {
    duration.formatted(Duration.UnitsFormatStyle(allowedUnits: [.milliseconds], width: .narrow))
}
