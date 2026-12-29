import Foundation

let photoExtensions: Set<String> = ["arw", "jpg", "jpeg", "hif", "heif", "heic"]

func isPhoto(_ name: String) -> Bool {
    photoExtensions.contains((name as NSString).pathExtension.lowercased())
}

/// "20 ARW, 20 JPG, 1 MP4"
func countByType(_ names: [String]) -> String {
    let counts = Dictionary(grouping: names) { ($0 as NSString).pathExtension.uppercased() }.mapValues(\.count)
    if counts.isEmpty { return "no files" }
    return counts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key.isEmpty ? "without type" : $0.key)" }
        .joined(separator: ", ")
}

func speed(bytes: Int64, seconds: Double) -> String {
    String(format: "%.0f MB in %.1f s, %.0f MB/s", Double(bytes) / 1e6, seconds, Double(bytes) / 1e6 / max(seconds, 0.001))
}

func size(of url: URL) -> Int64? {
    ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value
}

/// All files below a folder. Errors are reported, because an unplugged card must not look like an empty one.
func filesBelow(_ folder: URL) throws -> [URL] {
    var failure: Error?
    guard let walk = FileManager.default.enumerator(
        at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles],
        errorHandler: { _, error in failure = error; return false }
    ) else { throw CocoaError(.fileReadUnknown) }
    let files = walk.compactMap { $0 as? URL }.filter {
        (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }
    if let failure { throw failure }
    return files.sorted { $0.path < $1.path }
}

/// Folder and name, such as 100MSDCF/DSC00001.ARW. Cameras reuse file names in a new folder.
func shortPath(_ url: URL) -> String {
    url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
}

/// Copies one file unless a complete copy is there. An interrupted copy never gets the final name.
func copyPhoto(_ source: URL, into folder: URL) throws -> (bytes: Int64, copied: Bool) {
    let target = folder.appendingPathComponent(shortPath(source))
    guard let bytes = size(of: source) else { throw CocoaError(.fileReadNoSuchFile) }
    if size(of: target) == bytes { return (bytes, false) }
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    let partial = target.appendingPathExtension("partial")
    try? FileManager.default.removeItem(at: partial)
    try FileManager.default.copyItem(at: source, to: partial)
    try? FileManager.default.removeItem(at: target)
    try FileManager.default.moveItem(at: partial, to: target)
    return (bytes, true)
}

struct Comparison {
    var identical = 0
    var different: [String] = []
    var missing = 0
}

/// Compares the copies byte by byte with the files on the card.
func compare(copies: URL, card: URL) throws -> Comparison {
    let originals = Dictionary(try filesBelow(card).map { (shortPath($0), $0) }, uniquingKeysWith: { first, _ in first })
    var result = Comparison()
    for copy in try filesBelow(copies) where isPhoto(copy.lastPathComponent) {
        guard let original = originals[shortPath(copy)] else { result.missing += 1; continue }
        if FileManager.default.contentsEqual(atPath: copy.path, andPath: original.path) {
            result.identical += 1
        } else {
            result.different.append(shortPath(copy))
        }
    }
    return result
}

/// RAW and JPEG with the same name in the same folder.
func photoPairs(_ files: [URL]) -> [(raw: URL, jpeg: URL)] {
    var jpegs: [String: URL] = [:]
    for file in files where ["jpg", "jpeg"].contains(file.pathExtension.lowercased()) {
        jpegs[shortPath(file.deletingPathExtension())] = file
    }
    return files.filter { $0.pathExtension.lowercased() == "arw" }.compactMap { raw in
        jpegs[shortPath(raw.deletingPathExtension())].map { (raw, $0) }
    }
}
