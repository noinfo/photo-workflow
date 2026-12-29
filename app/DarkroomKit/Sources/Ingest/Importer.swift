import Core
import Foundation

public struct SourceFile: Hashable, Sendable, Identifiable {
    /// Whatever the source needs to find the file again.
    public let id: String
    public let name: String
    public let folder: String
    public let size: Int64

    public init(id: String, name: String, folder: String, size: Int64) {
        self.id = id
        self.name = name
        self.folder = folder
        self.size = size
    }

    public var kind: FileKind? {
        switch (name as NSString).pathExtension.lowercased() {
        case "arw": .raw
        case "jpg", "jpeg": .jpeg
        default: nil
        }
    }
}

/// A camera, a card or a folder. Only ever read from.
public protocol PhotoSource: Sendable {
    func list() async throws -> [SourceFile]
    /// Exactly `length` bytes, or fewer only at the end of the file.
    func read(_ file: SourceFile, at offset: Int64, length: Int) async throws -> Data
    /// Camera and time, without fetching the whole file.
    func header(of file: SourceFile) async throws -> PhotoHeader
}

extension PhotoSource {
    public func header(of file: SourceFile) async throws -> PhotoHeader {
        PhotoHeader(try await read(file, at: 0, length: Int(min(file.size, Int64(PhotoHeader.length)))))
    }
}

/// Thrown by a source when it is gone, as opposed to one bad file.
public struct SourceDisconnected: Error {
    public init() {}
}

public protocol ContentHasher {
    mutating func update(_ data: Data)
    mutating func finish() -> String
}

#if canImport(CryptoKit)
import CryptoKit

public struct SHA256Hasher: ContentHasher {
    private var hash = SHA256()
    public init() {}
    public mutating func update(_ data: Data) { hash.update(data: data) }
    public mutating func finish() -> String { hash.finalize().map { String(format: "%02x", $0) }.joined() }
}
#endif

/// What the user sees before anything is copied.
public struct Review: Sendable {
    public struct Item: Sendable {
        public let file: SourceFile
        public let header: PhotoHeader
    }

    public var new: [Item] = []
    public var pairs = 0
    // Names, so that nothing is skipped silently.
    public var rawOnly: [String] = []
    public var jpegOnly: [String] = []
    public var alreadyImported: [String] = []
    /// Videos and everything else that is not a photo.
    public var ignored = 0
    /// Photos without readable camera or time. They are imported, but cannot be paired safely.
    public var unclear: [String] = []
    /// Where these photos most likely belong: an import that was cut off, or JPEGs that wait for their RAW.
    public var suggestedProject: String?

    public var bytes: Int64 { new.reduce(0) { $0 + $1.file.size } }
}

public struct ImportProgress: Sendable, Equatable {
    public var jpegs = 0, jpegTotal = 0, raws = 0, rawTotal = 0
    public init() {}
    public var isDone: Bool { jpegs == jpegTotal && raws == rawTotal }
}

public enum ImportResult: Sendable, Equatable {
    /// Every file was copied and checked, except the named ones.
    case complete(failed: [String])
    case paused(PauseReason)
}

public enum PauseReason: Sendable, Equatable { case disconnected, cancelled, noSpace }

public struct Importer: Sendable {
    private let library: Library
    private let source: any PhotoSource
    private let makeHasher: @Sendable () -> any ContentHasher
    private static let piece = 4 * 1024 * 1024

    public init(library: Library, source: any PhotoSource, makeHasher: @escaping @Sendable () -> any ContentHasher) {
        self.library = library
        self.source = source
        self.makeHasher = makeHasher
    }

    // MARK: Before copying

    public func review(progress: @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> Review {
        let files = try await source.list()
        let photos = files.filter { $0.kind != nil }
        var review = Review()
        review.ignored = files.count - photos.count
        var projects: [String: Int] = [:]
        for (index, file) in photos.enumerated() {
            try Task.checkCancellation()
            progress(index, photos.count)
            var header = PhotoHeader()
            do {
                header = try await source.header(of: file)
            } catch let error as SourceDisconnected {
                throw error
            } catch {
                // One unreadable file must not end the scan. It fails by name when it is copied.
            }
            if try library.isImported(
                name: file.name, size: file.size, captureDate: header.captureDate, cameraModel: header.cameraModel
            ) {
                review.alreadyImported.append(file.name)
                continue
            }
            if header.captureDate == nil || header.cameraModel == nil { review.unclear.append(file.name) }
            let asset = asset(file, header, project: "", batch: "")
            for single in try library.singles(named: stem(file.name)) {
                if let other = single.raw ?? single.jpeg, belongTogether(asset, other) {
                    projects[other.projectID, default: 0] += 1
                }
            }
            review.new.append(.init(file: file, header: header))
        }
        count(&review)
        review.suggestedProject = try projects.max { $0.value < $1.value }?.key ?? library.pausedProject()
        return review
    }

    private func count(_ review: inout Review) {
        let groups = Dictionary(grouping: review.new) { $0.file.folder + "/" + stem($0.file.name) }
        for (_, group) in groups.sorted(by: { $0.key < $1.key }) {
            let assets = group.map { asset($0.file, $0.header, project: "", batch: "") }
            let raws = assets.filter { $0.kind == .raw }, jpegs = assets.filter { $0.kind == .jpeg }
            if raws.count == 1, jpegs.count == 1, belongTogether(raws[0], jpegs[0]) {
                review.pairs += 1
            } else {
                review.rawOnly += raws.map(\.fileName)
                review.jpegOnly += jpegs.map(\.fileName)
            }
        }
    }

    private func asset(
        _ file: SourceFile, _ header: PhotoHeader, project: String, batch: String, id: String = UUID().uuidString,
        hash: String = ""
    ) -> Asset {
        Asset(id: id, projectID: project, batchID: batch, kind: file.kind ?? .jpeg, fileName: file.name,
              folder: file.folder, fileSize: file.size, contentHash: hash, captureDate: header.captureDate,
              cameraModel: header.cameraModel)
    }

    // MARK: Copying

    /// Copies JPEGs first, then RAWs, newest first. Safe to stop at any time: what is recorded is complete,
    /// and importing again skips it.
    public func run(
        _ items: [Review.Item], into projectID: String, progress: @Sendable (ImportProgress) -> Void = { _ in }
    ) async throws -> ImportResult {
        let sorted = items.sorted {
            if $0.file.kind != $1.file.kind { return $0.file.kind == .jpeg }
            let first = $0.header.captureDate ?? .distantPast, second = $1.header.captureDate ?? .distantPast
            return first == second ? $0.file.name > $1.file.name : first > second
        }
        var state = ImportProgress()
        state.jpegTotal = items.count { $0.file.kind == .jpeg }
        state.rawTotal = items.count - state.jpegTotal
        progress(state)

        let batch = try library.startBatch(in: projectID)
        var failed: [String] = []
        var paused: PauseReason?
        for item in sorted {
            do {
                try Task.checkCancellation()
                do {
                    try await copy(item, project: projectID, batch: batch)
                } catch is CopyDiffers {
                    try await copy(item, project: projectID, batch: batch)
                }
            } catch is CancellationError {
                paused = .cancelled
            } catch is SourceDisconnected {
                paused = .disconnected
            } catch let error as DatabaseError {
                try? library.endBatch(batch, complete: false)
                throw error
            } catch {
                if isOutOfSpace(error) { paused = .noSpace } else { failed.append(item.file.name) }
            }
            if paused != nil { break }
            if item.file.kind == .jpeg { state.jpegs += 1 } else { state.raws += 1 }
            progress(state)
        }
        try library.endBatch(batch, complete: paused == nil)
        if let paused { return .paused(paused) }
        try library.markAmbiguous(in: projectID)
        return .complete(failed: failed)
    }

    private struct CopyDiffers: Error {}

    private func copy(_ item: Review.Item, project: String, batch: String) async throws {
        let id = UUID().uuidString, files = FileManager.default
        try files.createDirectory(at: library.incoming, withIntermediateDirectories: true)
        let temporary = library.incoming.appendingPathComponent(id)
        defer { try? files.removeItem(at: temporary) }
        guard files.createFile(atPath: temporary.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }

        var hasher = makeHasher(), offset: Int64 = 0, header = item.header
        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        while offset < item.file.size {
            try Task.checkCancellation()
            let length = Int(min(Int64(Self.piece), item.file.size - offset))
            let data = try await source.read(item.file, at: offset, length: length)
            guard data.count == length else { throw CopyDiffers() }
            // The scan may have failed to read it.
            if offset == 0, header.captureDate == nil || header.cameraModel == nil { header = PhotoHeader(data) }
            hasher.update(data)
            try output.write(contentsOf: data)
            offset += Int64(length)
        }
        try output.synchronize()
        let hash = hasher.finish()
        guard try self.hash(of: temporary) == hash else { throw CopyDiffers() }
        if try library.hasContent(hash) { return }

        let asset = asset(item.file, header, project: project, batch: batch, id: id, hash: hash)
        let target = library.original(asset)
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: temporary, to: target)
        do {
            try library.add(asset)
        } catch {
            try? files.removeItem(at: target.deletingLastPathComponent())
            throw error
        }
    }

    private func hash(of url: URL) throws -> String {
        var hasher = makeHasher()
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        while let data = try input.read(upToCount: Self.piece), !data.isEmpty { hasher.update(data) }
        return hasher.finish()
    }

    private func isOutOfSpace(_ error: any Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileWriteOutOfSpace.rawValue { return true }
        if error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC) { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? any Error).map(isOutOfSpace) ?? false
    }
}
