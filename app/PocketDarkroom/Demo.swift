#if targetEnvironment(simulator)
import Core
import Ingest
import UIKit

extension AppModel {
    /// Opens the first of three plain photos, for the UI tests. The simulator cannot read a card.
    func openDemo() async {
        guard ProcessInfo.processInfo.arguments.contains("-demo"), let library else { return }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let size = CGSize(width: 600, height: 400)
            for (index, color) in [UIColor.systemRed, .systemGreen, .systemBlue].enumerated() {
                try UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.9) { context in
                    color.setFill()
                    context.fill(CGRect(origin: .zero, size: size))
                }.write(to: folder.appendingPathComponent("demo\(index + 1).jpg"))
            }
            for old in try library.projects() { try library.delete(old) }
            let project = try library.createProject("Demo")
            let importer = Importer(library: library, source: FolderSource(folder)) { SHA256Hasher() }
            _ = try await importer.run(importer.review().new, into: project.id)
            await reload()
            if let first = try library.photos(in: project.id).first {
                path = [.project(project.id), .photo(first.id, project: project.id)]
            }
        } catch {
            self.error = message(error)
        }
    }
}
#endif
