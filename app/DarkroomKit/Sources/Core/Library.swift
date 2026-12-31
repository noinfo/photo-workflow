import Foundation

public struct Project: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public let createdAt: Date
    public let photoCount: Int
}

public enum FileKind: String, Sendable { case raw, jpeg }

/// One original file.
public struct Asset: Hashable, Sendable {
    public let id: String
    public let projectID: String
    public let batchID: String
    public let kind: FileKind
    public let fileName: String
    /// The folder on the card, such as 100MSDCF.
    public let folder: String
    public let fileSize: Int64
    public let contentHash: String
    /// The time on the camera's clock, stored as if it were UTC, so it shows the same in every time zone.
    public let captureDate: Date?
    public let cameraModel: String?

    public init(
        id: String = UUID().uuidString, projectID: String, batchID: String, kind: FileKind, fileName: String,
        folder: String, fileSize: Int64, contentHash: String, captureDate: Date?, cameraModel: String?
    ) {
        self.id = id
        self.projectID = projectID
        self.batchID = batchID
        self.kind = kind
        self.fileName = fileName
        self.folder = folder
        self.fileSize = fileSize
        self.contentHash = contentHash
        self.captureDate = captureDate
        self.cameraModel = cameraModel
    }
}

public enum Confidence: String, Sendable { case exact, manual, ambiguous, unpaired }

/// What the user changed on top of the match. All zero is the match alone.
public struct Edits: Hashable, Sendable {
    /// In stops.
    public var exposure = 0.0
    /// From -100 to 100, toward blue or yellow.
    public var warmth = 0.0
    /// From -100 to 100, toward green or magenta.
    public var tint = 0.0
    /// These also go from -100 to 100, toward darker (or flatter) and toward brighter (or stronger).
    public var contrast = 0.0
    public var highlights = 0.0
    public var shadows = 0.0
    public var clarity = 0.0
    public var crop = Crop()

    public init(
        exposure: Double = 0, warmth: Double = 0, tint: Double = 0,
        contrast: Double = 0, highlights: Double = 0, shadows: Double = 0, clarity: Double = 0, crop: Crop = Crop()
    ) {
        self.exposure = exposure
        self.warmth = warmth
        self.tint = tint
        self.contrast = contrast
        self.highlights = highlights
        self.shadows = shadows
        self.clarity = clarity
        self.crop = crop
    }

    /// In the order of the database columns.
    var values: [Double] { [exposure, warmth, tint, contrast, highlights, shadows, clarity] + crop.values }
}

/// What the user sees as one photo: a RAW, a JPEG, or both.
public struct Photo: Identifiable, Hashable, Sendable {
    public let id: String
    public let raw: Asset?
    public let jpeg: Asset?
    public let confidence: Confidence
    public let edits: Edits
    /// Width divided by height as the camera was held, nil until measured.
    public let fullAspect: Double?

    /// The same after cropping.
    public var aspect: Double? { fullAspect.map { edits.crop.aspect(photo: $0) } }

    public var captureDate: Date? { jpeg?.captureDate ?? raw?.captureDate }
    public var name: String { stem((jpeg ?? raw)?.fileName ?? "") }
}

/// The file name without its type, in lowercase, so DSC01234.ARW and dsc01234.jpg agree.
public func stem(_ fileName: String) -> String {
    (fileName as NSString).deletingPathExtension.lowercased()
}

/// The database and the folder with the originals.
public final class Library: Sendable {
    public let root: URL
    let database: Database

    public init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        database = try Database(root.appendingPathComponent("pocketdarkroom.sqlite"))
        try migrate()
        // Left over from an import that was cut off. Finished photos are never in here.
        try? FileManager.default.removeItem(at: incoming)
        try database.run("UPDATE import_batches SET status = 'paused' WHERE status = 'importing'")
    }

    /// One entry per version. Never change an entry that has shipped, add a new one.
    static let migrations = [
        """
        CREATE TABLE projects (id TEXT PRIMARY KEY, name TEXT NOT NULL, createdAt REAL NOT NULL);
        CREATE TABLE import_batches (
            id TEXT PRIMARY KEY, projectID TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
            status TEXT NOT NULL, startedAt REAL NOT NULL
        );
        CREATE TABLE assets (
            id TEXT PRIMARY KEY, projectID TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
            batchID TEXT NOT NULL REFERENCES import_batches(id), kind TEXT NOT NULL, fileName TEXT NOT NULL,
            stem TEXT NOT NULL, folder TEXT NOT NULL, fileSize INTEGER NOT NULL, contentHash TEXT NOT NULL UNIQUE,
            captureDate REAL, cameraModel TEXT
        );
        CREATE INDEX assets_stem ON assets(stem);
        CREATE TABLE pairs (
            id TEXT PRIMARY KEY, projectID TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
            rawAssetID TEXT UNIQUE REFERENCES assets(id), jpegAssetID TEXT UNIQUE REFERENCES assets(id),
            confidence TEXT NOT NULL, CHECK (rawAssetID IS NOT NULL OR jpegAssetID IS NOT NULL)
        );
        CREATE INDEX pairs_project ON pairs(projectID)
        """,
        """
        CREATE TABLE edits (
            assetID TEXT PRIMARY KEY REFERENCES assets(id) ON DELETE CASCADE,
            exposure REAL NOT NULL, warmth REAL NOT NULL, tint REAL NOT NULL
        )
        """,
        "ALTER TABLE assets ADD COLUMN aspect REAL",
        """
        ALTER TABLE edits ADD COLUMN contrast REAL NOT NULL DEFAULT 0;
        ALTER TABLE edits ADD COLUMN highlights REAL NOT NULL DEFAULT 0;
        ALTER TABLE edits ADD COLUMN shadows REAL NOT NULL DEFAULT 0
        """,
        "ALTER TABLE edits ADD COLUMN clarity REAL NOT NULL DEFAULT 0",
        // These sliders now reach further. Edits from before keep their look.
        """
        UPDATE edits SET warmth = warmth * 0.2, tint = tint / 1.5,
            clarity = clarity * CASE WHEN clarity > 0 THEN 0.8 / 1.3 ELSE 0.8 END
        """,
        // And temperature once more, from 300 to 500 mired.
        "UPDATE edits SET warmth = warmth * 0.6",
        ["cropLeft", "cropTop", "cropRight", "cropBottom", "straighten", "turns", "mirrored"]
            .map { "ALTER TABLE edits ADD COLUMN \($0) REAL NOT NULL DEFAULT 0" }.joined(separator: ";"),
    ]

    private func migrate() throws {
        let version = Int(try database.rows("PRAGMA user_version") { $0.int(0) }.first ?? 0)
        guard version <= Self.migrations.count else {
            throw DatabaseError(description: "This library was made by a newer version of the app.")
        }
        for (index, migration) in Self.migrations.enumerated().dropFirst(version) {
            try database.transaction {
                for statement in migration.split(separator: ";") { try database.run(String(statement)) }
                try database.run("PRAGMA user_version = \(index + 1)")
            }
        }
    }

    // MARK: Files

    public var incoming: URL { root.appendingPathComponent("Incoming", isDirectory: true) }

    private func folder(ofProject id: String) -> URL {
        root.appendingPathComponent("Projects", isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }

    /// Each original has its own folder, so it keeps its name even if the camera used that name before.
    public func original(_ asset: Asset) -> URL {
        folder(ofProject: asset.projectID).appendingPathComponent("Originals", isDirectory: true)
            .appendingPathComponent(asset.id, isDirectory: true).appendingPathComponent(asset.fileName)
    }

    public func thumbnail(_ asset: Asset) -> URL {
        folder(ofProject: asset.projectID).appendingPathComponent("Thumbnails", isDirectory: true)
            .appendingPathComponent(asset.id + "-640.jpg")
    }

    /// The developed RAW. Named after both files, so a JPEG that arrives later gives a new one. Raise the number
    /// at the end when the match gets better, or the one after "v" when a slider works differently, or old results stay.
    public func preview(ofRAW raw: Asset, matchedTo jpeg: Asset?, edits: Edits = Edits()) -> URL {
        let edited = edits == Edits() ? "" : "-edit_v5" + edits.values.map { "_\($0)" }.joined()
        return folder(ofProject: raw.projectID).appendingPathComponent("Proxies", isDirectory: true)
            .appendingPathComponent("\(raw.id)-\(jpeg?.id ?? "none")-2\(edited).jpg")
    }

    /// What the match needs to be put on an edited photo, next to its preview.
    public func match(ofRAW raw: Asset, to jpeg: Asset) -> URL {
        preview(ofRAW: raw, matchedTo: jpeg).deletingPathExtension().appendingPathExtension("match")
    }

    /// Pairs whose match is not finished yet, or was made by an older version.
    public func unmatched(in projectID: String) throws -> [Photo] {
        try photos(in: projectID).filter { photo in
            guard let raw = photo.raw, let jpeg = photo.jpeg else { return false }
            return ![preview(ofRAW: raw, matchedTo: jpeg), match(ofRAW: raw, to: jpeg)]
                .allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
        }
    }

    /// Clears the previews of earlier edits, or they pile up with every change.
    public func removeEditedPreviews(ofRAW raw: Asset, except kept: URL) throws {
        let folder = kept.deletingLastPathComponent()
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path)
        where name.hasPrefix(raw.id) && name.contains("-edit_") && name != kept.lastPathComponent {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    // MARK: Projects

    public func projects() throws -> [Project] {
        try database.rows("""
            SELECT id, name, createdAt, (SELECT COUNT(*) FROM pairs WHERE projectID = projects.id)
            FROM projects ORDER BY createdAt DESC
            """) {
            Project(id: $0.text(0)!, name: $0.text(1)!, createdAt: $0.date(2)!, photoCount: Int($0.int(3)))
        }
    }

    public func createProject(_ name: String) throws -> Project {
        let project = Project(id: UUID().uuidString, name: name, createdAt: Date(), photoCount: 0)
        try database.run("INSERT INTO projects VALUES (?, ?, ?)", [project.id, name, project.createdAt])
        return project
    }

    public func rename(_ project: Project, to name: String) throws {
        try database.run("UPDATE projects SET name = ? WHERE id = ?", [name, project.id])
    }

    public func originalsSize(_ project: Project) throws -> Int64 {
        try database.rows("SELECT TOTAL(fileSize) FROM assets WHERE projectID = ?", [project.id]) { $0.int(0) }.first ?? 0
    }

    /// Deletes the app's copies of the photos. The database goes first: files without an entry only waste
    /// space, entries without files would be lost photos.
    public func delete(_ project: Project) throws {
        try database.transaction {
            try database.run("DELETE FROM pairs WHERE projectID = ?", [project.id])
            try database.run("DELETE FROM assets WHERE projectID = ?", [project.id])
            try database.run("DELETE FROM projects WHERE id = ?", [project.id])
        }
        let folder = folder(ofProject: project.id)
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    // MARK: Photos

    private static let assetColumns = ["id", "projectID", "batchID", "kind", "fileName", "folder", "fileSize",
                                       "contentHash", "captureDate", "cameraModel"]

    private static func columns(_ table: String) -> String {
        assetColumns.map { table + "." + $0 }.joined(separator: ", ")
    }

    private static func asset(_ row: Database.Row, _ start: Int) -> Asset? {
        guard let id = row.text(start), let kind = row.text(start + 3).flatMap(FileKind.init) else { return nil }
        return Asset(
            id: id, projectID: row.text(start + 1)!, batchID: row.text(start + 2)!, kind: kind,
            fileName: row.text(start + 4)!, folder: row.text(start + 5)!, fileSize: row.int(start + 6),
            contentHash: row.text(start + 7)!, captureDate: row.date(start + 8), cameraModel: row.text(start + 9)
        )
    }

    private func photos(where condition: String, _ values: [Any?]) throws -> [Photo] {
        let offset = 2 + Self.assetColumns.count, edits = offset + Self.assetColumns.count
        return try database.rows("""
            SELECT pairs.id, pairs.confidence, \(Self.columns("raw")), \(Self.columns("jpeg")),
                edits.exposure, edits.warmth, edits.tint, edits.contrast, edits.highlights, edits.shadows, edits.clarity,
                edits.cropLeft, edits.cropTop, edits.cropRight, edits.cropBottom, edits.straighten, edits.turns, edits.mirrored,
                COALESCE(jpeg.aspect, raw.aspect, 0) FROM pairs
            LEFT JOIN assets raw ON raw.id = pairs.rawAssetID LEFT JOIN assets jpeg ON jpeg.id = pairs.jpegAssetID
            LEFT JOIN edits ON edits.assetID = pairs.rawAssetID
            WHERE \(condition)
            ORDER BY COALESCE(jpeg.captureDate, raw.captureDate), COALESCE(jpeg.stem, raw.stem)
            """, values) {
            Photo(id: $0.text(0)!, raw: Self.asset($0, 2), jpeg: Self.asset($0, offset),
                  confidence: Confidence(rawValue: $0.text(1)!) ?? .unpaired,
                  // Without an entry these read as zero, which is no edit.
                  edits: Edits(
                      exposure: $0.double(edits), warmth: $0.double(edits + 1), tint: $0.double(edits + 2),
                      contrast: $0.double(edits + 3), highlights: $0.double(edits + 4), shadows: $0.double(edits + 5),
                      clarity: $0.double(edits + 6), crop: Crop(
                          left: $0.double(edits + 7), top: $0.double(edits + 8), right: $0.double(edits + 9),
                          bottom: $0.double(edits + 10), angle: $0.double(edits + 11), turns: Int($0.double(edits + 12)),
                          isMirrored: $0.double(edits + 13) > 0
                      )
                  ),
                  fullAspect: $0.double(edits + 14) > 0 ? $0.double(edits + 14) : nil)
        }
    }

    public func photos(in projectID: String) throws -> [Photo] {
        try photos(where: "pairs.projectID = ?", [projectID])
    }

    public func save(_ edits: Edits, ofRAW raw: Asset) throws {
        try database.run("""
            INSERT OR REPLACE INTO edits (
                assetID, exposure, warmth, tint, contrast, highlights, shadows, clarity,
                cropLeft, cropTop, cropRight, cropBottom, straighten, turns, mirrored
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """, [raw.id] + edits.values)
    }

    /// Asks `measure` for the shape of each photo that has none yet, and remembers it. False if nothing was missing.
    public func measureShapes(in projectID: String, _ measure: (URL) -> Double?) throws -> Bool {
        let assets = try photos(in: projectID).filter { $0.fullAspect == nil }.compactMap { $0.jpeg ?? $0.raw }
        // The usual shape for a file that cannot be read, so that it is not tried again and again.
        let shapes = assets.map { ($0.id, measure(original($0)) ?? 1.5) }
        try database.transaction {
            for (id, aspect) in shapes { try database.run("UPDATE assets SET aspect = ? WHERE id = ?", [aspect, id]) }
        }
        return !assets.isEmpty
    }

    /// Photos without a partner that share this file name, in any project.
    public func singles(named stem: String) throws -> [Photo] {
        try photos(where: "(raw.stem = ? AND jpeg.id IS NULL) OR (jpeg.stem = ? AND raw.id IS NULL)", [stem, stem])
    }

    /// The quick check before copying. Without camera and time it says no, and the full hash decides later.
    public func isImported(name: String, size: Int64, captureDate: Date?, cameraModel: String?) throws -> Bool {
        guard let captureDate, let cameraModel else { return false }
        return try !database.rows("""
            SELECT 1 FROM assets WHERE stem = ? AND LOWER(fileName) = LOWER(?) AND fileSize = ? AND captureDate = ?
            AND cameraModel = ? LIMIT 1
            """, [stem(name), name, size, captureDate, cameraModel]) { _ in true }.isEmpty
    }

    public func hasContent(_ hash: String) throws -> Bool {
        try !database.rows("SELECT 1 FROM assets WHERE contentHash = ?", [hash]) { _ in true }.isEmpty
    }

    // MARK: Imports

    public func startBatch(in projectID: String) throws -> String {
        let id = UUID().uuidString
        try database.run("INSERT INTO import_batches VALUES (?, ?, 'importing', ?)", [id, projectID, Date()])
        return id
    }

    public func endBatch(_ id: String, complete: Bool) throws {
        try database.run("UPDATE import_batches SET status = ? WHERE id = ?", [complete ? "complete" : "paused", id])
    }

    /// The project of the latest import, if that import was cut off.
    public func pausedProject() throws -> String? {
        try database.rows("SELECT projectID, status FROM import_batches ORDER BY startedAt DESC LIMIT 1") {
            $0.text(1) == "paused" ? $0.text(0) : nil
        }.first ?? nil
    }

    /// Records a file that is already in its place, and joins it with its partner if there is exactly one.
    public func add(_ asset: Asset) throws {
        try database.transaction {
            try database.run(
                "INSERT INTO assets (\(Self.assetColumns.joined(separator: ", ")), stem) VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                [asset.id, asset.projectID, asset.batchID, asset.kind.rawValue, asset.fileName, asset.folder,
                 asset.fileSize, asset.contentHash, asset.captureDate, asset.cameraModel, stem(asset.fileName)]
            )
            let partners = try singles(named: stem(asset.fileName)).filter { photo in
                guard let other = photo.raw ?? photo.jpeg else { return false }
                return other.projectID == asset.projectID && belongTogether(asset, other)
            }
            let column = asset.kind == .raw ? "rawAssetID" : "jpegAssetID"
            if partners.count == 1 {
                try database.run("UPDATE pairs SET \(column) = ?, confidence = 'exact' WHERE id = ?", [asset.id, partners[0].id])
            } else {
                try database.run(
                    "INSERT INTO pairs (id, projectID, \(column), confidence) VALUES (?, ?, ?, 'unpaired')",
                    [UUID().uuidString, asset.projectID, asset.id]
                )
            }
        }
    }

    /// Marks photos whose partner is unclear. Only makes sense when all files are there: in the middle of an
    /// import, a missing partner may just not have arrived yet.
    public func markAmbiguous(in projectID: String) throws {
        let singles = try photos(in: projectID).filter { ($0.raw == nil) != ($0.jpeg == nil) }
        let raws = singles.compactMap { photo in photo.raw.map { (photo, $0) } }
        let jpegs = singles.compactMap { photo in photo.jpeg.map { (photo, $0) } }
        var unclear: Set<String> = []
        for (rawPhoto, raw) in raws { for (jpegPhoto, jpeg) in jpegs where mightBelongTogether(raw, jpeg) {
            unclear.insert(rawPhoto.id)
            unclear.insert(jpegPhoto.id)
        } }
        try database.transaction {
            for photo in singles {
                let confidence: Confidence = unclear.contains(photo.id) ? .ambiguous : .unpaired
                try database.run("UPDATE pairs SET confidence = ? WHERE id = ?", [confidence.rawValue, photo.id])
            }
        }
    }
}
