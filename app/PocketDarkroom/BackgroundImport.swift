import BackgroundTasks
import Foundation
import Ingest

/// Asks the system to let an import go on in the background, with its progress on the Lock Screen. The import never
/// waits for this: if the system says no or stops it, the import pauses with the app and can be resumed.
@MainActor
final class BackgroundImport {
    private var task: BGContinuedProcessingTask?
    private var latest = ImportProgress()
    private var hasEnded = false
    private let title: String

    /// `cancel` is called when the user stops the import from the Lock Screen, or the system does.
    init(title: String, cancel: @escaping @MainActor @Sendable () -> Void) {
        self.title = title
        // Each identifier can be registered only once, so every import gets its own.
        let id = "\(Bundle.main.bundleIdentifier ?? "").import.\(UUID().uuidString)"
        let isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            guard let self, let task = task as? BGContinuedProcessingTask, !self.hasEnded else {
                return task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { @Sendable in Task { @MainActor in cancel() } }
            self.task = task
            self.update(self.latest)
        }
        guard isRegistered else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: "Copying")
        request.strategy = .fail
        try? BGTaskScheduler.shared.submit(request)
    }

    func update(_ progress: ImportProgress) {
        latest = progress
        guard let task else { return }
        task.progress.totalUnitCount = Int64(progress.jpegTotal + progress.rawTotal)
        task.progress.completedUnitCount = Int64(progress.jpegs + progress.raws)
        task.updateTitle(title, subtitle: progress.text)
    }

    func end(success: Bool) {
        hasEnded = true
        task?.setTaskCompleted(success: success)
        task = nil
    }
}

extension ImportProgress {
    var text: String {
        jpegs < jpegTotal
            ? "Photos ready to view \(jpegs)/\(jpegTotal)" : "RAWs \(raws)/\(rawTotal) · keep the camera connected"
    }
}
