import Core
import Ingest
import Observation
import UIKit

/// Runs file and database work away from the main thread.
func offMain<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await Task.detached(priority: .userInitiated, operation: work).value
}

enum Place: Hashable {
    case project(String)
    case photo(String, project: String)
}

@MainActor @Observable
final class AppModel {
    enum Step {
        case idle
        case scanning(done: Int, total: Int)
        case review(Review, free: Int64)
        case importing(ImportProgress)
        case finished(String, isPaused: Bool)
    }

    private(set) var library: Library?
    private(set) var projects: [Project] = []
    private(set) var step = Step.idle
    private(set) var cards: [CardSource] = []
    /// Goes up whenever photos were added or removed.
    private(set) var revision = 0
    /// How often the app came back to the screen.
    private(set) var returns = 0
    /// Set while photos are matched ahead of time.
    private(set) var matching: (done: Int, total: Int)?
    /// Set while photos are prepared for sharing.
    var preparing: (done: Int, total: Int)?
    var sharedFiles: SharedFiles?
    var path: [Place] = [] {
        didSet {
            // Going back from a photo without tapping Done undoes its latest changes.
            guard path.count < oldValue.count, let before = beforeEditing else { return }
            beforeEditing = nil
            store(before.edits, ofRAW: before.raw)
        }
    }
    var showsImport = false
    var error: String?

    @ObservationIgnored private var watcher: CardWatcher?
    @ObservationIgnored private var source: (any PhotoSource)?
    @ObservationIgnored private var matchWork: Task<Void, Never>?
    @ObservationIgnored var shareWork: Task<Void, Never>?
    /// The photo that is being edited, as it was before. Nil while not editing.
    @ObservationIgnored var beforeEditing: (raw: Asset, edits: Edits)?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var work: Task<Void, Never>?

    var isImporting: Bool { if case .importing = step { true } else { false } }

    func start() async {
        guard library == nil else { return }
        // The demo of the UI tests never touches real projects.
        let folder = ProcessInfo.processInfo.arguments.contains("-demo") ? "Demo" : "PocketDarkroom"
        do {
            library = try await offMain {
                let support = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
                )
                return try Library(root: support.appendingPathComponent(folder, isDirectory: true))
            }
        } catch {
            self.error = "The photo library could not be opened. \(message(error))"
            return
        }
        await removeOldShares()
        await reload()
        #if targetEnvironment(simulator)
        await openDemo()
        #endif
        let watcher = CardWatcher { cards in Task { @MainActor in self.cardsChanged(cards) } }
        self.watcher = watcher
        watcher.start()
    }

    func reload() async {
        guard let library else { return }
        do { projects = try await offMain { try library.projects() } } catch { self.error = message(error) }
        revision += 1
    }

    // MARK: Projects

    func rename(_ project: Project, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let library, !name.isEmpty else { return }
        do { try await offMain { try library.rename(project, to: name) } } catch { self.error = message(error) }
        await reload()
    }

    func delete(_ project: Project) async {
        guard let library, !isImporting else { return }
        // Or the photo in progress would be written into the deleted folder.
        pauseMatching()
        await matchWork?.value
        do { try await offMain { try library.delete(project) } } catch { self.error = message(error) }
        await reload()
    }

    // MARK: Matching

    /// Matches what is not matched yet, so that photos open and edit without waiting. The photo on screen only ever
    /// waits for one other.
    func matchAll(in projectID: String) {
        guard let library, !isImporting else { return }
        pauseMatching()
        matchWork = Task { [previous = matchWork] in
            await previous?.value
            guard let photos = try? await offMain({ try library.unmatched(in: projectID) }) else { return }
            for (index, photo) in photos.enumerated() {
                guard !Task.isCancelled, let raw = photo.raw else { return }
                matching = (index, photos.count)
                // A pair that cannot be matched says so when it is opened.
                _ = try? await Matcher.shared.develop(raw, matchedTo: photo.jpeg, edits: Edits(), in: library)
            }
            if !Task.isCancelled { matching = nil }
        }
    }

    func pauseMatching() {
        matchWork?.cancel()
        matching = nil
    }

    /// The project on screen, if any.
    private var openProject: String? {
        switch path.last {
        case .project(let id), .photo(_, let id): id
        case nil: nil
        }
    }

    func isOnScreen(_ isOnScreen: Bool) {
        let isEven = Matcher.screenChanges.load(ordering: .relaxed).isMultiple(of: 2)
        guard isOnScreen != isEven else { return }
        Matcher.screenChanges.add(1, ordering: .relaxed)
        if !isOnScreen { return pauseMatching() }
        returns += 1
        if let openProject { matchAll(in: openProject) }
    }

    // MARK: Edits

    /// Saves every change right away, so that nothing is lost if the app is closed.
    func save(_ edits: Edits, ofRAW raw: Asset) {
        // The eyedropper may finish after the photo was left.
        guard beforeEditing?.raw == raw else { return }
        store(edits, ofRAW: raw)
    }

    private func store(_ edits: Edits, ofRAW raw: Asset) {
        guard let library else { return }
        // One after the other, so that the last change wins.
        saving = Task { [previous = saving] in
            await previous?.value
            do { try await offMain { try library.save(edits, ofRAW: raw) } } catch { self.error = message(error) }
            revision += 1
        }
    }

    // MARK: Import

    private func cardsChanged(_ new: [CardSource]) {
        let known = cards
        cards = new
        guard let added = new.first(where: { card in !known.contains { $0 === card } }), !isImporting else { return }
        scan(added)
    }

    /// The button, for a card that is already plugged in.
    func openImport() {
        if case .review = step { showsImport = true } else if let card = cards.last { scan(card) } else { showsImport = true }
    }

    func scan(_ source: any PhotoSource) {
        guard let library, !isImporting else { return }
        work?.cancel()
        self.source = source
        step = .scanning(done: 0, total: 0)
        showsImport = true
        work = Task {
            do {
                let importer = Importer(library: library, source: source) { SHA256Hasher() }
                let review = try await importer.review { done, total in
                    DispatchQueue.main.async {
                        if case .scanning = self.step { self.step = .scanning(done: done, total: total) }
                    }
                }
                let free = try await offMain { try freeSpace(library.root) }
                guard !Task.isCancelled else { return }
                step = .review(review, free: free)
            } catch {
                guard !Task.isCancelled else { return }
                step = .finished(
                    error is SourceDisconnected
                        ? "The camera or card was unplugged. Plug it in again to continue."
                        : "The photos could not be read. \(message(error))",
                    isPaused: true
                )
            }
        }
    }

    /// Starts copying into an existing project, or into a new one if `projectID` is nil.
    func runImport(_ review: Review, projectID: String?, newName: String) {
        guard let library, let source, !isImporting else { return }
        pauseMatching()
        step = .importing(ImportProgress())
        showsImport = false
        // Locking the device pauses the copy.
        UIApplication.shared.isIdleTimerDisabled = true
        let background = BackgroundImport(title: "Importing photos") { self.cancel() }
        work = Task {
            var succeeded = false
            do {
                let id = if let projectID { projectID } else { try await offMain { try library.createProject(newName).id } }
                // This leaves an open photo too, but nobody went back.
                beforeEditing = nil
                path = [.project(id)]
                let importer = Importer(library: library, source: source) { SHA256Hasher() }
                let result = try await importer.run(review.new, into: id) { progress in
                    DispatchQueue.main.async {
                        guard case .importing = self.step else { return }
                        self.step = .importing(progress)
                        self.revision += 1
                        background.update(progress)
                    }
                }
                if case .complete = result { succeeded = true }
                step = .finished(text(result, count: review.new.count), isPaused: !succeeded)
            } catch {
                step = .finished("The import stopped. What was copied is safe. \(message(error))", isPaused: true)
            }
            UIApplication.shared.isIdleTimerDisabled = false
            background.end(success: succeeded)
            await reload()
            if let openProject { matchAll(in: openProject) }
        }
    }

    func cancel() { work?.cancel() }

    func closeImport() {
        if !isImporting {
            work?.cancel()
            step = .idle
        }
        showsImport = false
    }

    private func text(_ result: ImportResult, count: Int) -> String {
        switch result {
        case .complete(let failed) where failed.isEmpty:
            "All \(count) files are copied and checked. You can unplug."
        case .complete(let failed):
            "\(count - failed.count) files are copied and checked. These could not be copied: "
                + failed.joined(separator: ", ") + ". Keep the card and try again."
        case .paused(.disconnected):
            "Import paused. Plug the camera or card in again to continue. What was copied is safe."
        case .paused(.cancelled):
            "Import stopped. What was copied is safe. Import again to continue."
        case .paused(.noSpace):
            "Import paused because this device is full. Free up space, then import again to continue."
        }
    }
}

func message(_ error: any Error) -> String {
    (error as? DatabaseError)?.description ?? error.localizedDescription
}

private func freeSpace(_ url: URL) throws -> Int64 {
    try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
}
