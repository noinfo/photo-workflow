import Combine
import Foundation

/// Tests 7, 10 and 12 of plan/05 §11: the folder picker, a bookmark after unplugging, and whether copies are exact.
final class FolderTest: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var hasBookmark = UserDefaults.standard.data(forKey: "card") != nil

    private let log = Log.shared

    func remember(_ folder: URL) {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        do {
            UserDefaults.standard.set(try folder.bookmarkData(), forKey: "card")
            hasBookmark = true
            log.add("Picked \(folder.lastPathComponent), bookmark saved")
        } catch {
            log.add("Picked \(folder.lastPathComponent), but no bookmark", error)
        }
    }

    /// Always through the bookmark, so every run also tests it.
    private func withCard(_ title: String, _ work: @escaping (URL) throws -> Void) {
        guard !isBusy, let bookmark = UserDefaults.standard.data(forKey: "card") else { return }
        isBusy = true
        log.add(title)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                var isStale = false
                let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
                let access = folder.startAccessingSecurityScopedResource()
                defer { if access { folder.stopAccessingSecurityScopedResource() } }
                self.log.add("Bookmark opened, outdated: \(isStale), access: \(access)")
                try work(folder)
            } catch {
                self.log.add("Stopped", error)
            }
            DispatchQueue.main.async { self.isBusy = false }
        }
    }

    func list() {
        withCard("Listing the picked folder") { folder in
            self.log.add("Found " + countByType(try filesBelow(folder).map(\.lastPathComponent)))
        }
    }

    func copy(_ limit: Int) {
        withCard("Copying from the picked folder") { folder in
            let photos = try filesBelow(folder).filter { isPhoto($0.lastPathComponent) }.prefix(limit)
            let started = Date()
            var bytes: Int64 = 0, skipped = 0
            for (index, photo) in photos.enumerated() {
                let result = try copyPhoto(photo, into: Log.photos)
                if result.copied { bytes += result.bytes } else { skipped += 1 }
                if (index + 1) % 10 == 0 { self.log.add("\(index + 1) of \(photos.count)") }
            }
            self.log.add("Copy done, \(skipped) were already here: "
                + speed(bytes: bytes, seconds: Date().timeIntervalSince(started)))
        }
    }

    func compareCopies() {
        withCard("Comparing the copies with the picked folder") { folder in
            let result = try compare(copies: Log.photos, card: folder)
            self.log.add("\(result.identical) identical, \(result.different.count) different, "
                + "\(result.missing) not in the picked folder")
            for name in result.different.prefix(10) { self.log.add("Different: \(name)") }
        }
    }
}
