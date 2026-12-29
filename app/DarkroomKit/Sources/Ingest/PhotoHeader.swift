import Foundation

/// Camera and time from the first part of a JPEG or ARW file. An ARW is a TIFF file, and a JPEG carries a small
/// TIFF file in its Exif block. Read by hand, because the system needs the whole file for an ARW.
public struct PhotoHeader: Hashable, Sendable {
    public var cameraModel: String?
    public var captureDate: Date?

    /// Enough to hold the tables of both formats.
    public static let length = 128 * 1024

    public init(cameraModel: String? = nil, captureDate: Date? = nil) {
        self.cameraModel = cameraModel
        self.captureDate = captureDate
    }

    /// From texts as the camera writes them, such as "2026:12:28 14:05:09".
    public init(cameraModel: String?, exifDate: String?) {
        self.init(cameraModel: cameraModel?.trimmingCharacters(in: .whitespaces), captureDate: exifDate.flatMap(Self.date))
    }

    /// Damaged files give an empty header, never a crash.
    public init(_ data: Data) {
        let bytes = [UInt8](data)
        guard let tiff = TIFF(bytes) ?? Self.exifBlock(bytes).flatMap({ TIFF($0) }) else { return }
        let main = tiff.entries(at: tiff.start)
        cameraModel = main[0x0110].flatMap(tiff.text)
        guard let exif = main[0x8769].flatMap(tiff.number) else { return }
        captureDate = tiff.entries(at: exif)[0x9003].flatMap(tiff.text).flatMap(Self.date)
    }

    private static func exifBlock(_ bytes: [UInt8]) -> [UInt8]? {
        guard bytes.starts(with: [0xFF, 0xD8]) else { return nil }
        var position = 2
        while position + 4 <= bytes.count, bytes[position] == 0xFF, bytes[position + 1] != 0xDA {
            let length = Int(bytes[position + 2]) << 8 | Int(bytes[position + 3])
            let end = min(position + 2 + length, bytes.count)
            guard length >= 2, position + 4 <= end else { return nil }
            let content = bytes[(position + 4)..<end]
            if bytes[position + 1] == 0xE1, content.starts(with: Array("Exif\0\0".utf8)) { return Array(content.dropFirst(6)) }
            position = end
        }
        return nil
    }

    /// "2026:12:28 14:05:09"
    private static func date(_ text: String) -> Date? {
        let parts = text.split(whereSeparator: { ": ".contains($0) }).compactMap { Int($0) }
        guard parts.count == 6, parts[0] > 1970, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5]
        ))
    }
}

private struct TIFF {
    struct Entry { let type: Int, count: Int, valueAt: Int }

    let bytes: [UInt8]
    let isLittle: Bool
    private(set) var start = 0

    init?(_ bytes: [UInt8]) {
        guard bytes.count >= 8 else { return nil }
        if bytes.starts(with: [0x49, 0x49, 0x2A, 0]) { isLittle = true }
        else if bytes.starts(with: [0x4D, 0x4D, 0, 0x2A]) { isLittle = false }
        else { return nil }
        self.bytes = bytes
        start = value(at: 4, size: 4) ?? 0
    }

    private func value(at position: Int, size: Int) -> Int? {
        guard position >= 0, position + size <= bytes.count else { return nil }
        let slice = bytes[position..<(position + size)]
        return (isLittle ? Array(slice.reversed()) : Array(slice)).reduce(0) { $0 << 8 | Int($1) }
    }

    func entries(at position: Int) -> [Int: Entry] {
        guard position > 0, let count = value(at: position, size: 2) else { return [:] }
        var result: [Int: Entry] = [:]
        for index in 0..<count {
            let entry = position + 2 + index * 12
            guard let tag = value(at: entry, size: 2), let type = value(at: entry + 2, size: 2),
                  let length = value(at: entry + 4, size: 4), entry + 12 <= bytes.count else { break }
            result[tag] = Entry(type: type, count: length, valueAt: entry + 8)
        }
        return result
    }

    func number(_ entry: Entry) -> Int? { value(at: entry.valueAt, size: entry.type == 3 ? 2 : 4) }

    func text(_ entry: Entry) -> String? {
        guard entry.type == 2, entry.count > 0,
              let from = entry.count <= 4 ? entry.valueAt : value(at: entry.valueAt, size: 4),
              from + entry.count <= bytes.count else { return nil }
        let text = String(decoding: bytes[from..<(from + entry.count)].prefix { $0 != 0 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}
