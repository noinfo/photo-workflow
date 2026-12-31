import Core
import SwiftUI

/// Finished files for the share sheet.
struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

extension AppModel {
    private nonisolated static let shareFolder = FileManager.default.temporaryDirectory.appendingPathComponent("Share", isDirectory: true)

    /// Copies from earlier shares. Not removed right after sharing, because the other app may still be reading them.
    func removeOldShares() async {
        _ = try? await offMain { try FileManager.default.removeItem(at: Self.shareFolder) }
    }

    /// Edited photos go out as edited, all others as the camera made them.
    func share(_ photos: [Photo], fullSize: Bool) {
        guard let library, preparing == nil, !photos.isEmpty else { return }
        preparing = (0, photos.count)
        shareWork = Task {
            defer { preparing = nil }
            do {
                let folder = Self.shareFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var urls: [URL] = []
                for photo in photos {
                    try Task.checkCancellation()
                    guard let original = photo.jpeg ?? photo.raw else { continue }
                    var source = library.original(original)
                    if let raw = photo.raw, photo.jpeg == nil || photo.edits != Edits() {
                        if fullSize {
                            source = folder.appendingPathComponent("full.tmp")
                            try await Matcher.shared.export(raw, matchedTo: photo.jpeg, edits: photo.edits, to: source, in: library)
                        } else {
                            source = try await Matcher.shared.develop(raw, matchedTo: photo.jpeg, edits: photo.edits, in: library)
                        }
                    }
                    // Two cards can both hold a DSC00001.
                    let name = photo.name.uppercased(), isTaken = urls.contains { $0.lastPathComponent == name + ".jpg" }
                    let target = folder.appendingPathComponent(name + (isTaken ? "-\(urls.count + 1)" : "") + ".jpg")
                    try await offMain { [source] in
                        try writeShareCopy(
                            of: source, original: library.original(original), to: target,
                            longEdge: fullSize ? 100_000 : 2048, quality: fullSize ? 0.95 : 0.9
                        )
                    }
                    // The unfinished full size file takes several MB for each photo.
                    if fullSize, source.lastPathComponent == "full.tmp" { try? FileManager.default.removeItem(at: source) }
                    urls.append(target)
                    preparing = (urls.count, photos.count)
                }
                sharedFiles = SharedFiles(urls: urls)
            } catch is CancellationError {
            } catch {
                self.error = "The photos could not be prepared for sharing. \(message(error))"
            }
        }
    }
}

/// Asks for the size, then prepares the photos.
struct ShareMenu: View {
    @Environment(AppModel.self) private var model
    let title: String
    let photos: () -> [Photo]

    var body: some View {
        Menu(title, systemImage: "square.and.arrow.up") {
            Button("2048 pixels") { model.share(photos(), fullSize: false) }
            Button("Full size") { model.share(photos(), fullSize: true) }
        }
        .disabled(model.preparing != nil)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let files: SharedFiles

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files.urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
