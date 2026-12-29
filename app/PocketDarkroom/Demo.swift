#if targetEnvironment(simulator)
import Core
import UIKit

extension AppModel {
    /// Opens a photo in the middle of a project with many finished pairs, for the UI tests. The simulator cannot
    /// read a card.
    func openDemo() async {
        guard ProcessInfo.processInfo.arguments.contains("-demo"), let library else { return }
        do {
            for old in try library.projects() { try library.delete(old) }
            let project = try library.createProject("Demo"), batch = try library.startBatch(in: project.id)
            for index in 1...60 {
                let hue = CGFloat(index) / 60
                func asset(_ kind: FileKind, _ name: String) -> Asset {
                    Asset(projectID: project.id, batchID: batch, kind: kind, fileName: name, folder: "100MSDCF", fileSize: 1,
                          contentHash: name, captureDate: Date(timeIntervalSince1970: Double(index) * 60), cameraModel: "Demo")
                }
                let name = String(format: "demo%02d", index)
                let jpeg = asset(.jpeg, name + ".jpg"), raw = asset(.raw, name + ".arw")
                // The RAW itself is missing, because its finished preview is all the app needs.
                try picture(hue, brightness: 0.6, at: library.original(jpeg))
                try picture(hue, brightness: 0.9, at: library.preview(ofRAW: raw, matchedTo: jpeg))
                try Data().write(to: library.match(ofRAW: raw, to: jpeg))
                try library.add(jpeg)
                try library.add(raw)
            }
            try library.endBatch(batch, complete: true)
            await reload()
            let photo = try library.photos(in: project.id)[29]
            path = [.project(project.id), .photo(photo.id, project: project.id)]
        } catch {
            self.error = message(error)
        }
    }

    private func picture(_ hue: CGFloat, brightness: CGFloat, at url: URL) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 2048, height: 1365)
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            UIColor(hue: hue, saturation: 0.8, brightness: brightness, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
}
#endif
