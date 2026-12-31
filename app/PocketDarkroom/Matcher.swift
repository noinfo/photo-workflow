import Core
import CoreImage
import Foundation
import ImageIO
import MatchCore
import OSLog
import Synchronization

private let logger = Logger(subsystem: "pocketdarkroom", category: "match")

/// Develops RAWs to look like their camera JPEG, one at a time, because each needs several hundred MB.
actor Matcher {
    static let shared = Matcher()
    /// shortcut: too small to judge sharpness at 100%, raise it once the last steps of the match run on the GPU.
    static let longEdge = 2048
    private let context = CIContext(options: [.cacheIntermediates: false])
    /// Remembers the opened RAW, so that a slider only repeats what it changes.
    /// The usual 256 MB hardly hold one RAW at full size, so the next change would open it again.
    private let editContext = CIContext(options: [
        .cacheIntermediates: true, .memoryTarget: min(1024, ProcessInfo.processInfo.physicalMemory / 8_000_000),
    ])

    /// The photo that was edited last. Only one, because it keeps several hundred MB.
    private var editing: (raw: Asset, jpeg: Asset?, photo: EditablePhoto, full: EditablePhoto?)? {
        didSet { if editing == nil { editContext.clearCaches() } }
    }

    /// Those of the last `detail`, for the log.
    private var detailEdits = Edits()

    /// Goes up whenever the app leaves or returns to the screen. The system refuses graphics work in the background,
    /// and an image from that time may be black, so nothing is kept unless this was even and did not change.
    static let screenChanges = Atomic(0)
    private var changesAtStart = 0

    /// Writes the result to a file and returns it. Finished photos are not matched again.
    func develop(_ raw: Asset, matchedTo jpeg: Asset?, edits: Edits, in library: Library) throws -> URL {
        // The user may have moved on while this photo waited for its turn.
        try Task.checkCancellation()
        changesAtStart = Self.screenChanges.load(ordering: .relaxed)
        if editing?.raw != raw { editing = nil }
        let target = library.preview(ofRAW: raw, matchedTo: jpeg, edits: edits)
        var files = [target]
        if let jpeg, edits == Edits() { files.append(library.match(ofRAW: raw, to: jpeg)) }
        if files.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) { return target }
        guard changesAtStart.isMultiple(of: 2) else { throw CancellationError() }
        try autoreleasepool {
            if edits == Edits() {
                try match(raw, to: jpeg, in: library)
            } else {
                let photo = try editable(raw, matchedTo: jpeg, in: library)
                if edits.crop == Crop() {
                    try write(photo.image(edits), to: target, quality: 0.95, with: editContext)
                } else {
                    try save(jpegData(pixels(photo, edits, quality: .high)), to: target)
                }
                try library.removeEditedPreviews(ofRAW: raw, except: target)
            }
        }
        return target
    }

    /// The photo with these edits, straight to the screen.
    func show(_ raw: Asset, matchedTo jpeg: Asset?, edits: Edits, in library: Library) throws -> CGImage {
        // While a slider moves, only the newest of the waiting positions counts.
        try Task.checkCancellation()
        return try autoreleasepool {
            let photo = try editable(raw, matchedTo: jpeg, in: library)
            let clock = ContinuousClock(), start = clock.now
            defer { logger.info("\(raw.fileName, privacy: .public): edit \(milliseconds(clock.now - start), privacy: .public)") }
            return try pixels(photo, edits, quality: .low)
        }
    }

    /// What is on screen while zoomed in, from all pixels of the RAW.
    func detail(_ raw: Asset, matchedTo jpeg: Asset?, edits: Edits, look: Look, in library: Library) throws -> CGImage {
        try Task.checkCancellation()
        return try autoreleasepool {
            let photo = try editable(raw, matchedTo: jpeg, in: library)
            let full = try editing?.full ?? enlarged(photo, raw, matchedTo: jpeg, in: library)
            let clock = ContinuousClock(), start = clock.now
            defer { logger.info("\(raw.fileName, privacy: .public): detail \(milliseconds(clock.now - start), privacy: .public)") }
            detailEdits = edits
            return try rendered(full.image(edits).part(look.part, of: edits.crop, largestWidth: look.width), with: editContext)
        }
    }

    private func enlarged(
        _ photo: EditablePhoto, _ raw: Asset, matchedTo jpeg: Asset?, in library: Library
    ) throws -> EditablePhoto {
        let clock = ContinuousClock(), start = clock.now, changes = Self.screenChanges.load(ordering: .relaxed)
        let full = try photo.enlarged(camera: jpeg.map { try cameraJPEG(library.original($0)) }, context: editContext)
        guard changes.isMultiple(of: 2), changes == Self.screenChanges.load(ordering: .relaxed) else { throw CancellationError() }
        editing?.full = full
        let time = milliseconds(clock.now - start)
        logger.info("\(raw.fileName, privacy: .public): full size ready \(time, privacy: .public), \(full.decoder, privacy: .public)")
        return full
    }

    /// The same part of the camera JPEG, to compare.
    func detail(ofCamera jpeg: Asset, crop: Crop, look: Look, in library: Library) throws -> CGImage {
        try Task.checkCancellation()
        defer { context.clearCaches() }
        return try autoreleasepool {
            let camera = try cameraJPEG(library.original(jpeg)).part(look.part, of: crop, largestWidth: look.width)
            let image = try rendered(camera, with: context)
            #if DEBUG
            logNoise(CIImage(cgImage: image), jpeg, crop: crop, look: look)
            #endif
            return image
        }
    }

    #if DEBUG
    /// `camera` is the part of the JPEG that is on screen.
    private func logNoise(_ camera: CIImage, _ jpeg: Asset, crop: Crop, look: Look) {
        guard let full = editing?.full, editing?.jpeg == jpeg else {
            return logger.info("\(jpeg.fileName, privacy: .public): noise not measured, no RAW at full size")
        }
        do {
            let photos = try [Edits(), detailEdits].map { try full.image($0).part(look.part, of: crop, largestWidth: look.width) }
            let levels = try grain([camera] + photos, context: editContext).map { $0.formatted(.number.precision(.fractionLength(2))) }
            let text = "JPEG \(levels[0]), RAW \(levels[1]), with edits \(levels[2])"
            logger.info("\(jpeg.fileName, privacy: .public): noise in the middle: \(text, privacy: .public)")
        } catch { logger.info("\(jpeg.fileName, privacy: .public): noise not measured, \(error, privacy: .public)") }
    }
    #endif

    private func rendered(_ image: CIImage, with context: CIContext) throws -> CGImage {
        guard let pixels = context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: matchSpace) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return pixels
    }

    /// A higher quality takes longer for a straightened photo.
    private func pixels(_ photo: EditablePhoto, _ edits: Edits, quality: CGInterpolationQuality) throws -> CGImage {
        guard let cropped = try rendered(photo.image(edits), with: editContext).cropped(edits.crop, quality: quality) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return cropped
    }

    /// The edits with the white balance that makes this spot gray, nil if the spot has no color cast to remove.
    /// `spot` is a place in the cropped photo, from 0 to 1, from the top left.
    func neutralize(_ spot: CGPoint, _ raw: Asset, matchedTo jpeg: Asset?, edits: Edits, in library: Library) throws -> Edits? {
        try autoreleasepool {
            let photo = try editable(raw, matchedTo: jpeg, in: library)
            var edits = edits
            let spot = edits.crop.photoPoint(spot, photo: photo.aspect)
            let (found, trace) = try photo.whiteBalance(
                at: spot, exposure: edits.exposure, warmth: edits.warmth, tint: edits.tint, context: editContext
            )
            logger.info("\(raw.fileName, privacy: .public): eyedropper \(trace, privacy: .public)")
            guard let found else { return nil }
            (edits.warmth, edits.tint) = (found.warmth, found.tint)
            let result = "\(Int(photo.temperature)) K as shot, temperature \(found.warmth), tint \(found.tint)"
            logger.info("\(raw.fileName, privacy: .public): eyedropper \(result, privacy: .public)")
            return edits
        }
    }

    private func editable(_ raw: Asset, matchedTo jpeg: Asset?, in library: Library) throws -> EditablePhoto {
        if let editing, editing.raw == raw, editing.jpeg == jpeg { return editing.photo }
        editing = nil
        let finished = try develop(raw, matchedTo: jpeg, edits: Edits(), in: library)
        let clock = ContinuousClock(), start = clock.now
        let match = try jpeg.map {
            (fit: try MatchFit(data: Data(contentsOf: library.match(ofRAW: raw, to: $0))), finished: try cameraJPEG(finished))
        }
        let photo = try EditablePhoto(library.original(raw), longEdge: Self.longEdge, match: match, context: editContext)
        logger.info("\(raw.fileName, privacy: .public): ready to edit \(milliseconds(clock.now - start), privacy: .public)")
        editing = (raw, jpeg, photo, nil)
        return photo
    }

    private func match(_ raw: Asset, to jpeg: Asset?, in library: Library) throws {
        // Core Image keeps what it needed for each photo. After about 60 of them that was 6 GB, and the app stopped.
        defer { context.clearCaches() }
        let clock = ContinuousClock(), start = clock.now, target = library.preview(ofRAW: raw, matchedTo: jpeg)
        // Both are opened once and kept as pixels. Otherwise Core Image does it again for each use below.
        let neutral = try fixed(Self.small(neutralRAW(library.original(raw)).image, longEdge: 3000))
        guard let jpeg else {
            return try write(Self.small(neutral, longEdge: Self.longEdge), to: target, quality: 0.95, with: context)
        }
        let decoded = clock.now
        let camera = try fixed(Self.small(cameraJPEG(library.original(jpeg)), longEdge: 3000))
        let fit = try fitMatch(raw: neutral, jpeg: camera, context: context)
        let image = try matchedImage(fit, raw: neutral, jpeg: Self.small(camera, longEdge: Self.longEdge), context: context)
        // Best quality, because edits build on this file: brightened shadows would show the usual JPEG blocks.
        try write(image, to: target, quality: 1, with: context)
        try fit.data().write(to: library.match(ofRAW: raw, to: jpeg), options: .atomic)
        let times = "RAW \(milliseconds(decoded - start)), rest \(milliseconds(clock.now - decoded))"
        logger.info("\(raw.fileName, privacy: .public): \(times, privacy: .public)")
    }

    private func write(_ image: CIImage, to url: URL, quality: Double, with context: CIContext) throws {
        let key = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let data = context.jpegRepresentation(of: image, colorSpace: matchSpace, options: [key: quality]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try save(data, to: url)
    }

    private func jpegData(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    private func save(_ data: Data, to url: URL) throws {
        guard Self.screenChanges.load(ordering: .relaxed) == changesAtStart else { throw CancellationError() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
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
    /// Not cropped.
    func image(_ edits: Edits) throws -> CIImage {
        try image(
            exposure: edits.exposure, contrast: edits.contrast, highlights: edits.highlights, shadows: edits.shadows,
            warmth: edits.warmth, tint: edits.tint, clarity: edits.clarity
        )
    }
}

private func milliseconds(_ duration: Duration) -> String {
    duration.formatted(Duration.UnitsFormatStyle(allowedUnits: [.milliseconds], width: .narrow))
}
