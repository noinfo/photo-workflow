import Core
import Foundation

/// A folder the user picked, for example on a card. The fallback when a camera or reader is not recognized.
public final class FolderSource: PhotoSource {
    private let root: URL
    private let hasAccess: Bool

    public init(_ root: URL) {
        self.root = root
        #if canImport(Darwin)
        hasAccess = root.startAccessingSecurityScopedResource()
        #else
        hasAccess = false
        #endif
    }

    deinit {
        #if canImport(Darwin)
        if hasAccess { root.stopAccessingSecurityScopedResource() }
        #endif
    }

    public func list() async throws -> [SourceFile] {
        let files = try FileManager.default.subpathsOfDirectory(atPath: root.path)
        return files.sorted().compactMap { path in
            let url = root.appendingPathComponent(path), name = url.lastPathComponent
            guard !name.hasPrefix("."), let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { return nil }
            return SourceFile(id: path, name: name, folder: (path as NSString).deletingLastPathComponent,
                              size: Int64(values.fileSize ?? 0))
        }
    }

    public func read(_ file: SourceFile, at offset: Int64, length: Int) async throws -> Data {
        do {
            let input = try FileHandle(forReadingFrom: root.appendingPathComponent(file.id))
            defer { try? input.close() }
            try input.seek(toOffset: UInt64(offset))
            return try input.read(upToCount: length) ?? Data()
        } catch {
            // If the folder itself is gone, so is the card.
            if (try? FileManager.default.contentsOfDirectory(atPath: root.path)) == nil { throw SourceDisconnected() }
            throw error
        }
    }
}
