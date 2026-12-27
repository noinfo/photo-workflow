import Foundation

/// The folder itself if it does not exist yet, otherwise the first free "name-2", "name-3", ...
public func unusedFolder(_ wanted: URL) -> URL {
    var candidate = wanted, number = 2
    while FileManager.default.fileExists(atPath: candidate.path) {
        candidate = wanted.deletingLastPathComponent()
            .appendingPathComponent("\(wanted.lastPathComponent)-\(number)", isDirectory: true)
        number += 1
    }
    return candidate
}
