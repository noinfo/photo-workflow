import Foundation
import Testing
@testable import Core
@testable import Ingest

/// Tells different files apart; the app uses SHA-256.
struct TestHasher: ContentHasher {
    var value: UInt64 = 0xcbf2_9ce4_8422_2325
    mutating func update(_ data: Data) { for byte in data { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 } }
    mutating func finish() -> String { String(value, radix: 16) }
}

final class Counter: @unchecked Sendable {
    private(set) var count = 0
    func next() -> Int {
        count += 1
        return count
    }
}

/// A TIFF header as in an ARW, or wrapped as in a JPEG, followed by `body`.
func photoFile(_ camera: String?, _ time: String?, jpeg: Bool, body: String) -> Data {
    func little(_ value: Int, _ size: Int) -> [UInt8] { (0..<size).map { UInt8(value >> ($0 * 8) & 0xFF) } }
    // Texts of up to 4 bytes would have to be stored in the entry itself, so they are padded.
    let model = Array((camera ?? "").utf8) + Array(repeating: 0, count: 5), date = Array((time ?? "").utf8) + Array(repeating: 0, count: 5)
    // Main table at 8 with two entries, Exif table at 38 with one, then the texts at 56.
    var tiff: [UInt8] = [0x49, 0x49, 0x2A, 0] + little(8, 4)
    tiff += little(2, 2) + little(0x0110, 2) + little(2, 2) + little(model.count, 4) + little(56, 4)
    tiff += little(0x8769, 2) + little(4, 2) + little(1, 4) + little(38, 4) + little(0, 4)
    tiff += little(1, 2) + little(0x9003, 2) + little(2, 2) + little(date.count, 4) + little(56 + model.count, 4) + little(0, 4)
    tiff += model + date
    guard jpeg else { return Data(tiff + Array(body.utf8)) }
    let exif = Array("Exif\0\0".utf8) + tiff
    return Data([0xFF, 0xD8, 0xFF, 0xE1, UInt8((exif.count + 2) >> 8), UInt8((exif.count + 2) & 0xFF)] + exif + [0xFF, 0xDA]
        + Array(body.utf8))
}

/// A card in memory that can be unplugged or have bad files.
final class FakeCard: PhotoSource, @unchecked Sendable {
    var files: [(folder: String, name: String, data: Data)] = []
    var bad: Set<String> = []
    var readsUntilUnplugged = Int.max
    var damageOnce: String?
    var order: [String] = []

    func add(_ path: String, _ camera: String? = "DSC-RX100M7A", _ time: String? = "2026:12:28 10:00:00") {
        let parts = path.split(separator: "/").map(String.init)
        files.append((parts[0], parts[1], photoFile(camera, time, jpeg: parts[1].lowercased().hasSuffix("jpg"), body: path)))
    }

    func list() async throws -> [SourceFile] {
        files.map { SourceFile(id: $0.folder + "/" + $0.name, name: $0.name, folder: $0.folder, size: Int64($0.data.count)) }
    }

    func read(_ file: SourceFile, at offset: Int64, length: Int) async throws -> Data {
        readsUntilUnplugged -= 1
        if readsUntilUnplugged < 0 { throw SourceDisconnected() }
        if bad.contains(file.name) { throw CocoaError(.fileReadCorruptFile) }
        order.append(file.name)
        let data = files.first { $0.folder + "/" + $0.name == file.id }!.data
        if damageOnce == file.name, length < PhotoHeader.length {
            damageOnce = nil
            return Data(data.dropLast())
        }
        return data.dropFirst(Int(offset)).prefix(length)
    }
}

struct ImportTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let library: Library
    let card = FakeCard()

    init() throws { library = try Library(root: root) }

    func importer() -> Importer { Importer(library: library, source: card) { TestHasher() } }

    /// Reviews and imports everything new.
    @discardableResult func importAll(into project: Project) async throws -> ImportResult {
        let review = try await importer().review()
        return try await importer().run(review.new, into: project.id)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    @Test func readsCameraAndTime() {
        for jpeg in [true, false] {
            let header = PhotoHeader(photoFile("ILCE-6400", "2026:12:28 14:05:09", jpeg: jpeg, body: "x"))
            #expect(header.cameraModel == "ILCE-6400")
            #expect(header.captureDate == Date(timeIntervalSince1970: 1_798_466_709))
        }
    }

    @Test func damagedHeadersAreEmptyNotFatal() {
        let file = photoFile("ILCE-6400", "2026:12:28 14:05:09", jpeg: true, body: "")
        for length in 0..<file.count { _ = PhotoHeader(file.prefix(length)) }
        var random = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            var broken = file
            for _ in 0..<4 { broken[Int.random(in: 0..<file.count, using: &random)] = UInt8.random(in: 0...255, using: &random) }
            _ = PhotoHeader(broken)
        }
    }

    @Test func pairsAndCopiesExactly() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW")
        card.add("100MSDCF/DSC00001.JPG")
        card.add("100MSDCF/DSC00002.ARW", "DSC-RX100M7A", "2026:12:28 10:01:00")
        card.files.append(("100MSDCF", "C0001.MP4", Data("video".utf8)))
        let review = try await importer().review()
        #expect((review.pairs, review.rawOnly, review.jpegOnly, review.ignored) == (1, ["DSC00002.ARW"], [], 1))
        let project = try library.createProject("Walk")
        #expect(try await importer().run(review.new, into: project.id) == .complete(failed: []))
        let photos = try library.photos(in: project.id)
        #expect(photos.map(\.confidence) == [.exact, .unpaired])
        for asset in photos.flatMap({ [$0.raw, $0.jpeg] }).compactMap({ $0 }) {
            let original = card.files.first { $0.name == asset.fileName }!.data
            #expect(try Data(contentsOf: library.original(asset)) == original)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.incoming.path).isEmpty)
    }

    @Test func jpegsComeFirstNewestFirst() async throws {
        defer { cleanUp() }
        for index in 1...3 {
            card.add("100MSDCF/DSC0000\(index).ARW", "A", "2026:12:28 10:0\(index):00")
            card.add("100MSDCF/DSC0000\(index).JPG", "A", "2026:12:28 10:0\(index):00")
        }
        let review = try await importer().review()
        card.order = []
        _ = try await importer().run(review.new, into: library.createProject("P").id)
        #expect(card.order == ["DSC00003.JPG", "DSC00002.JPG", "DSC00001.JPG", "DSC00003.ARW", "DSC00002.ARW", "DSC00001.ARW"])
    }

    @Test func sameNameInTwoFoldersIsNeverMixedUp() async throws {
        defer { cleanUp() }
        // The same second, so only the folder tells them apart.
        for folder in ["100MSDCF", "101MSDCF"] {
            card.add(folder + "/DSC00001.ARW")
            card.add(folder + "/DSC00001.JPG")
        }
        let project = try library.createProject("P")
        try await importAll(into: project)
        let photos = try library.photos(in: project.id)
        #expect(photos.count == 2)
        #expect(photos.allSatisfy { $0.confidence == .exact && $0.raw?.folder == $0.jpeg?.folder })
    }

    @Test func burstPairsByNameAndAsksWhenRenamed() async throws {
        defer { cleanUp() }
        for index in 10..<40 {
            let time = "2026:12:28 10:00:0\((index - 10) / 10)"
            card.add("100MSDCF/DSC000\(index).ARW", "A", time)
            card.add("100MSDCF/DSC000\(index).JPG", "A", time)
        }
        let first = try library.createProject("Burst")
        try await importAll(into: first)
        #expect(try library.photos(in: first.id).map(\.confidence) == Array(repeating: .exact, count: 30))

        let renamed = card.files
        card.files = renamed.map { file in
            let name = file.name.hasSuffix("JPG") ? "Party" + file.name : file.name
            return (file.folder, name, file.data + Data("second".utf8))
        }
        let second = try library.createProject("Renamed")
        try await importAll(into: second)
        let photos = try library.photos(in: second.id)
        #expect(photos.count == 60)
        #expect(photos.allSatisfy { $0.confidence == .ambiguous })
    }

    @Test func otherCameraOrTimeIsNotAPair() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW", "ILCE-6400", "2026:12:28 10:00:00")
        card.add("100MSDCF/DSC00001.JPG", "DSC-RX100M7A", "2026:12:28 10:00:00")
        card.add("100MSDCF/DSC00002.ARW", "ILCE-6400", "2026:12:28 11:00:00")
        card.add("100MSDCF/DSC00002.JPG", "ILCE-6400", "2026:12:28 11:00:03")
        card.add("100MSDCF/DSC00003.ARW", nil, nil)
        card.add("100MSDCF/DSC00003.JPG", "ILCE-6400", "2026:12:28 12:00:00")
        let project = try library.createProject("P")
        try await importAll(into: project)
        let photos = try library.photos(in: project.id)
        #expect(photos.count == 6)
        #expect(photos.filter { $0.confidence == .ambiguous }.allSatisfy { $0.name == "dsc00003" })
        #expect(photos.count { $0.confidence == .ambiguous } == 2)
    }

    @Test func importingAgainAddsNothingEvenInAnotherProject() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW")
        card.add("100MSDCF/DSC00001.JPG")
        card.add("100MSDCF/DSC00002.JPG", nil, nil)
        try await importAll(into: library.createProject("First"))
        let review = try await importer().review()
        // Without camera and time only the content can tell.
        #expect(review.alreadyImported.count == 2)
        #expect(review.new.map(\.file.name) == ["DSC00002.JPG"])
        let other = try library.createProject("Second")
        #expect(try await importer().run(review.new, into: other.id) == .complete(failed: []))
        #expect(try library.photos(in: other.id).isEmpty)
    }

    @Test func resumesAfterUnplugging() async throws {
        defer { cleanUp() }
        for index in 1...5 {
            card.add("100MSDCF/DSC0000\(index).ARW", "A", "2026:12:28 10:0\(index):00")
            card.add("100MSDCF/DSC0000\(index).JPG", "A", "2026:12:28 10:0\(index):00")
        }
        let project = try library.createProject("P"), review = try await importer().review()
        card.readsUntilUnplugged = 7
        #expect(try await importer().run(review.new, into: project.id) == .paused(.disconnected))
        #expect(try library.photos(in: project.id).count == 5)

        // As after a restart of the app, with half a file left over.
        try Data("half".utf8).write(to: library.incoming.appendingPathComponent("rest"))
        let reopened = try Library(root: root)
        #expect(!FileManager.default.fileExists(atPath: reopened.incoming.path))
        card.readsUntilUnplugged = .max
        let importer = Importer(library: reopened, source: card) { TestHasher() }
        let rest = try await importer.review()
        #expect(rest.alreadyImported.count == 7)
        #expect(rest.suggestedProject == project.id)
        #expect(try await importer.run(rest.new, into: project.id) == .complete(failed: []))
        let photos = try reopened.photos(in: project.id)
        #expect(photos.count == 5 && photos.allSatisfy { $0.confidence == .exact })
        #expect(try reopened.pausedProject() == nil)
    }

    @Test func aKilledImportCountsAsPaused() throws {
        defer { cleanUp() }
        let project = try library.createProject("P")
        _ = try library.startBatch(in: project.id)
        #expect(try Library(root: root).pausedProject() == project.id)
    }

    @Test func lateRawJoinsItsJpeg() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.JPG")
        let project = try library.createProject("Party")
        try await importAll(into: project)
        // Other files of the same card arrive later, maybe from another folder name.
        card.files = []
        card.add("DCIM/DSC00001.JPG")
        card.files[0].data = photoFile("DSC-RX100M7A", "2026:12:28 10:00:00", jpeg: true, body: "100MSDCF/DSC00001.JPG")
        card.add("DCIM/DSC00001.ARW")
        let review = try await importer().review()
        #expect(review.alreadyImported.count == 1)
        #expect(review.suggestedProject == project.id)
        _ = try await importer().run(review.new, into: project.id)
        let photos = try library.photos(in: project.id)
        #expect(photos.count == 1 && photos[0].raw != nil && photos[0].jpeg != nil && photos[0].confidence == .exact)
        let raw = try #require(photos.first?.raw)
        #expect(library.preview(ofRAW: raw, matchedTo: photos[0].jpeg) != library.preview(ofRAW: raw, matchedTo: nil))
    }

    @Test func aBadFileIsNamedAndTheRestArrives() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW")
        card.add("100MSDCF/DSC00002.ARW", "A", "2026:12:28 10:01:00")
        card.bad = ["DSC00001.ARW"]
        let project = try library.createProject("P")
        #expect(try await importAll(into: project) == .complete(failed: ["DSC00001.ARW"]))
        #expect(try library.photos(in: project.id).map(\.name) == ["dsc00002"])
    }

    @Test func aDamagedCopyIsRetriedOnce() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW")
        let review = try await importer().review()
        card.damageOnce = "DSC00001.ARW"
        let project = try library.createProject("P")
        #expect(try await importer().run(review.new, into: project.id) == .complete(failed: []))
        #expect(card.damageOnce == nil)
        let copy = try #require(library.photos(in: project.id).first?.raw)
        #expect(try Data(contentsOf: library.original(copy)) == card.files[0].data)
    }

    @Test func aCopyDamagedOnThisDeviceIsNeverReportedAsImported() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW")
        // Every second hasher reads the copy back. A different result stands for damaged storage.
        let made = Counter()
        let importer = Importer(library: library, source: card) { TestHasher(value: made.next() % 2 == 0 ? 1 : 2) }
        let project = try library.createProject("P")
        #expect(try await importer.run(importer.review().new, into: project.id) == .complete(failed: ["DSC00001.ARW"]))
        #expect(made.count == 4)
        #expect(try library.photos(in: project.id).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.incoming.path).isEmpty)
    }

    @Test func cancellingKeepsWhatIsThere() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.JPG")
        let project = try library.createProject("P"), importer = importer(), review = try await importer.review()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await importer.run(review.new, into: project.id)
        }
        #expect(try await task.value == .paused(.cancelled))
        #expect(try library.pausedProject() == project.id)
    }

    @Test func deletingAProjectRemovesItsFilesOnly() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.JPG")
        let first = try library.createProject("First"), second = try library.createProject("Second")
        try await importAll(into: first)
        card.files = []
        card.add("100MSDCF/DSC00009.JPG", "A", "2026:12:28 12:00:00")
        try await importAll(into: second)
        #expect(try library.originalsSize(first) > 0)
        let gone = try library.original(#require(library.photos(in: first.id).first?.jpeg))
        let kept = try library.original(#require(library.photos(in: second.id).first?.jpeg))
        try library.delete(first)
        #expect(!FileManager.default.fileExists(atPath: gone.path))
        #expect(FileManager.default.fileExists(atPath: kept.path))
        #expect(try library.projects().map(\.name) == ["Second"])
    }

    @Test func importsFromAFolderWithoutTouchingIt() async throws {
        defer { cleanUp() }
        let folder = root.appendingPathComponent("card/DCIM/100MSDCF"), files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        for jpeg in [true, false] {
            let file = folder.appendingPathComponent(jpeg ? "DSC00001.JPG" : "DSC00001.ARW")
            try photoFile("A6400", "2026:12:28 10:00:00", jpeg: jpeg, body: "\(jpeg)").write(to: file)
            try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1000)], ofItemAtPath: file.path)
        }
        let source = FolderSource(root.appendingPathComponent("card"))
        #expect(try await source.list().map(\.folder) == ["DCIM/100MSDCF", "DCIM/100MSDCF"])
        let importer = Importer(library: library, source: source) { TestHasher() }
        let review = try await importer.review()
        #expect(review.pairs == 1)
        #expect(try await importer.run(review.new, into: library.createProject("P").id) == .complete(failed: []))
        for name in try files.contentsOfDirectory(atPath: folder.path) {
            let date = try files.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.modificationDate] as? Date
            #expect(date == Date(timeIntervalSince1970: 1000))
        }
        try files.removeItem(at: root.appendingPathComponent("card"))
        #expect(try await importer.run(review.new, into: library.createProject("Q").id) == .paused(.disconnected))
    }

    @Test func editsStayWithTheirPhoto() async throws {
        defer { cleanUp() }
        for name in ["DSC00001.JPG", "DSC00001.ARW"] { card.add("100MSDCF/" + name) }
        card.add("100MSDCF/DSC00002.ARW", "DSC-RX100M7A", "2026:12:28 11:00:00")
        let project = try library.createProject("P")
        let edits = Edits(
            exposure: -1.35, warmth: 20, tint: -5, contrast: 12, highlights: -60, shadows: 35, clarity: 15,
            crop: Crop(left: 0.1, top: 0.2, right: 0.3, bottom: 0.05, angle: -2.5, turns: 3, isMirrored: true)
        )
        try await importAll(into: project)
        let raw = try #require(library.photos(in: project.id)[0].raw)
        try library.save(Edits(exposure: 1), ofRAW: raw)
        try library.save(edits, ofRAW: raw)
        // Also after a restart, and the other photo stays unedited.
        #expect(try Library(root: root).photos(in: project.id).map(\.edits) == [edits, Edits()])

        let match = library.preview(ofRAW: raw, matchedTo: nil)
        let old = library.preview(ofRAW: raw, matchedTo: nil, edits: Edits(exposure: 1))
        let new = library.preview(ofRAW: raw, matchedTo: nil, edits: edits)
        try FileManager.default.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        for file in [match, old, new] { try Data().write(to: file) }
        try library.removeEditedPreviews(ofRAW: raw, except: new)
        #expect([match, old, new].map { FileManager.default.fileExists(atPath: $0.path) } == [true, false, true])

        try library.delete(project)
        #expect(try library.projects().isEmpty)
    }

    @Test func knowsWhichPairsStillNeedAMatch() async throws {
        defer { cleanUp() }
        for name in ["DSC00001.JPG", "DSC00001.ARW"] { card.add("100MSDCF/" + name) }
        card.add("100MSDCF/DSC00002.ARW", "DSC-RX100M7A", "2026:12:28 11:00:00")
        let project = try library.createProject("P")
        try await importAll(into: project)
        // The RAW without a JPEG has nothing to match.
        let pair = try #require(library.unmatched(in: project.id).first)
        #expect(try library.unmatched(in: project.id).count == 1)
        let raw = try #require(pair.raw), jpeg = try #require(pair.jpeg)
        let preview = library.preview(ofRAW: raw, matchedTo: jpeg)
        try FileManager.default.createDirectory(at: preview.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: preview)
        #expect(try library.unmatched(in: project.id).count == 1)
        try Data().write(to: library.match(ofRAW: raw, to: jpeg))
        #expect(try library.unmatched(in: project.id).isEmpty)
    }

    @Test func measuresEachPhotoOnce() async throws {
        defer { cleanUp() }
        for name in ["DSC00001.JPG", "DSC00001.ARW"] { card.add("100MSDCF/" + name) }
        card.add("100MSDCF/DSC00002.ARW", "DSC-RX100M7A", "2026:12:28 11:00:00")
        let project = try library.createProject("P")
        try await importAll(into: project)
        #expect(try library.photos(in: project.id).map(\.aspect) == [nil, nil])
        var files: [String] = []
        #expect(try library.measureShapes(in: project.id) { files.append($0.lastPathComponent); return files.count == 1 ? 0.75 : nil })
        #expect(files == ["DSC00001.JPG", "DSC00002.ARW"])
        #expect(try library.photos(in: project.id).map(\.aspect) == [0.75, 1.5])
        #expect(try !library.measureShapes(in: project.id) { _ in 1 })
    }

    @Test func galleryRowsShowWholePhotosAndFillTheWidth() {
        let aspects = [1.5, 1.5, 0.667, 0.667, 1.5, 3, 1.5, 0.667]
        for width in [320.0, 834, 1366] {
            let rows = galleryRows(aspects: aspects, width: width, height: 180, spacing: 2)
            #expect(rows.flatMap { Array($0.photos) } == Array(aspects.indices))
            for row in rows {
                let used = aspects[row.photos].reduce(0, +) * row.height + 2 * Double(row.photos.count - 1)
                #expect(row.height <= 180 && row.height > 60)
                #expect(row == rows.last ? used <= width + 0.001 : abs(used - width) < 0.001)
            }
        }
        #expect(galleryRows(aspects: [], width: 320, height: 180, spacing: 2).isEmpty)
        #expect(galleryRows(aspects: [1.5], width: 0, height: 180, spacing: 2).count == 1)
    }

    @Test func updatesALibraryFromTheFirstVersion() throws {
        defer { cleanUp() }
        let project = try library.createProject("Old")
        try library.database.run("DROP TABLE edits")
        try library.database.run("ALTER TABLE assets DROP COLUMN aspect")
        try library.database.run("PRAGMA user_version = 1")
        let updated = try Library(root: root)
        #expect(try updated.projects().map(\.name) == ["Old"])
        #expect(try updated.photos(in: project.id).isEmpty)
    }

    @Test func keepsEditsFromBeforeTheLightSliders() async throws {
        defer { cleanUp() }
        card.add("100MSDCF/DSC00001.ARW")
        let project = try library.createProject("Old")
        try await importAll(into: project)
        let raw = try #require(library.photos(in: project.id)[0].raw)
        let newer = ["contrast", "highlights", "shadows", "clarity", "cropLeft", "cropTop", "cropRight", "cropBottom", "straighten", "turns", "mirrored"]
        for column in newer { try library.database.run("ALTER TABLE edits DROP COLUMN \(column)") }
        try library.database.run("INSERT INTO edits (assetID, exposure, warmth, tint) VALUES (?, 0.5, 10, -3)", [raw.id])
        try library.database.run("PRAGMA user_version = 3")
        // Temperature and tint had shorter sliders then, so the same look has smaller numbers now.
        #expect(try Library(root: root).photos(in: project.id).map(\.edits) == [Edits(exposure: 0.5, warmth: 1.2, tint: -2)])
    }

    @Test func reopensAndRefusesNewerLibraries() throws {
        defer { cleanUp() }
        let project = try library.createProject("Größe 'quoted'")
        try library.rename(project, to: "Neu")
        #expect(try Library(root: root).projects().map(\.name) == ["Neu"])
        try library.database.run("PRAGMA user_version = 99")
        #expect(throws: DatabaseError.self) { try Library(root: root) }
    }
}
