import Foundation
import Testing
@testable import DeviceSpike

struct FilesTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var card: URL { root.appendingPathComponent("DCIM") }
    private var copies: URL { root.appendingPathComponent("Copies") }

    private func write(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func copiesComparesAndPairs() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        // The same name in two folders, as cameras do after 9999 photos.
        for (path, text) in [
            ("100MSDCF/DSC1.ARW", "raw1"), ("100MSDCF/DSC1.JPG", "jpg1"), ("101MSDCF/DSC1.ARW", "raw2"),
            ("101MSDCF/DSC2.JPG", "jpg2"), ("101MSDCF/C1.MP4", "video"),
        ] { try write(text, card.appendingPathComponent(path)) }
        let photos = try filesBelow(card).filter { isPhoto($0.lastPathComponent) }
        #expect(photos.count == 4)
        for photo in photos { #expect(try copyPhoto(photo, into: copies).copied) }
        // Running it again resumes instead of copying twice.
        for photo in photos { #expect(try !copyPhoto(photo, into: copies).copied) }
        #expect(try compare(copies: copies, card: card).identical == 4)
        #expect(photoPairs(try filesBelow(copies)).map { shortPath($0.raw) } == ["100MSDCF/DSC1.ARW"])

        // Same size, other content.
        try write("rawX", copies.appendingPathComponent("100MSDCF/DSC1.ARW"))
        let result = try compare(copies: copies, card: card)
        #expect(result.identical == 3)
        #expect(result.different == ["100MSDCF/DSC1.ARW"])
    }

    @Test func aCutOffCopyIsReplaced() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = card.appendingPathComponent("100MSDCF/DSC1.ARW")
        try write("complete", photo)
        try write("comp", copies.appendingPathComponent("100MSDCF/DSC1.ARW"))
        #expect(try copyPhoto(photo, into: copies).copied)
        #expect(try compare(copies: copies, card: card).identical == 1)
    }

    @Test func anUnpluggedCardIsAnError() {
        #expect(throws: (any Error).self) { try filesBelow(card) }
    }

    @Test func countsByType() {
        #expect(countByType(["a.ARW", "b.arw", "c.JPG"]) == "2 ARW, 1 JPG")
        #expect(countByType([]) == "no files")
    }
}
