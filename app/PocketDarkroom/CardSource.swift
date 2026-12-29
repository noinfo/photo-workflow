import Core
import Foundation
@preconcurrency import ImageCaptureCore
import Ingest

/// Watches for cameras and card readers. The system answers on threads of its own choice, so everything here is
/// behind a lock and nothing assumes the main thread.
final class CardWatcher: NSObject, @unchecked Sendable {
    private let browser = ICDeviceBrowser()
    private let lock = NSLock()
    private var cards: [CardSource] = []
    /// Called with every card that is ready to be read, whenever that changes.
    private let changed: @Sendable ([CardSource]) -> Void

    init(changed: @escaping @Sendable ([CardSource]) -> Void) {
        self.changed = changed
        super.init()
        browser.delegate = self
    }

    /// Asks for permission the first time.
    func start() {
        // The simulator has no camera support, and crashes on this call.
        #if !targetEnvironment(simulator)
        browser.requestContentsAuthorization { @Sendable [self] _ in
            // Searching after a refusal does no harm, it just finds nothing.
            DispatchQueue.main.async { self.browser.start() }
        }
        #endif
    }

    private func update(_ change: (inout [CardSource]) -> Void) {
        let ready = lock.withLock {
            change(&cards)
            return cards.filter(\.isReady)
        }
        changed(ready)
    }

    private func card(_ device: ICDevice) -> CardSource? {
        lock.withLock { cards.first { $0.device === device } }
    }

    private func remove(_ device: ICDevice) {
        guard let card = card(device) else { return }
        card.disconnect()
        update { $0.removeAll { $0 === card } }
    }
}

extension CardWatcher: ICDeviceBrowserDelegate {
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        update { $0.append(CardSource(camera)) }
        camera.delegate = self
        camera.requestOpenSession()
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) { remove(device) }
}

extension CardWatcher: ICCameraDeviceDelegate {
    func didRemove(_ device: ICDevice) { remove(device) }

    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        card(device)?.catalogIsComplete()
        update { _ in }
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {}
    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {}
    func device(_ device: ICDevice, didEncounterError error: (any Error)?) {}
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDevice(
        _ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: (any Error)?
    ) {}
    func cameraDevice(
        _ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem,
        error: (any Error)?
    ) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}

/// One camera or card, as a source of photos.
final class CardSource: PhotoSource, @unchecked Sendable {
    let device: ICCameraDevice
    private let lock = NSLock()
    private var files: [String: ICCameraFile] = [:]
    private var catalogComplete = false
    private var isGone = false
    /// Everyone who waits for an answer. The system may never answer once the card is gone.
    private var waiting: [UUID: @Sendable () -> Void] = [:]
    private var readsInPieces = false
    private var download: (id: String, url: URL)?

    init(_ device: ICCameraDevice) { self.device = device }

    deinit { if let download { try? FileManager.default.removeItem(at: download.url.deletingLastPathComponent()) } }

    var isReady: Bool { lock.withLock { catalogComplete && !isGone } }

    func catalogIsComplete() { lock.withLock { catalogComplete = true } }

    func disconnect() {
        let waiting = lock.withLock {
            isGone = true
            defer { self.waiting = [:] }
            return self.waiting
        }
        for stop in waiting.values { stop() }
    }

    // MARK: Listing

    func list() async throws -> [SourceFile] {
        let all = allFiles()
        lock.withLock { files = all }
        let list = all.map { id, file in
            SourceFile(id: id, name: file.name ?? "", folder: (id as NSString).deletingLastPathComponent,
                       size: Int64(file.fileSize))
        }.sorted { $0.id < $1.id }
        try await checkReading(list.filter { $0.kind != nil && $0.size > 1 }.min { $0.size < $1.size })
        return list
    }

    /// The catalog lists a RAW both on its own and attached to its JPEG, so files are collected by their path.
    private func allFiles() -> [String: ICCameraFile] {
        func path(_ item: ICCameraItem) -> String {
            (item.parentFolder.map { path($0) + "/" } ?? "") + (item.name ?? "")
        }
        func walk(_ items: [ICCameraItem]) -> [ICCameraFile] {
            items.flatMap { item -> [ICCameraFile] in
                if let folder = item as? ICCameraFolder { return walk(folder.contents ?? []) }
                return (item as? ICCameraFile).map { [$0] } ?? []
            }
        }
        let listed = (device.mediaFiles ?? []).compactMap { $0 as? ICCameraFile } + walk(device.contents ?? [])
        let attached = listed.flatMap { file in
            (file.sidecarFiles ?? []).compactMap { $0 as? ICCameraFile } + (file.pairedRawImage.map { [$0] } ?? [])
        }
        return Dictionary((listed + attached).map { (path($0), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Reading in pieces saves reading every file twice, but some system versions returned wrong data for it.
    /// So one small photo is fetched both ways, and the pieces are only used if they agree.
    private func checkReading(_ sample: SourceFile?) async throws {
        guard let sample else { return }
        do {
            let whole = try Data(contentsOf: try await downloaded(sample))
            let half = Int(sample.size / 2)
            let first = try await piece(of: sample, at: 0, length: half)
            let second = try await piece(of: sample, at: Int64(half), length: Int(sample.size) - half)
            lock.withLock { readsInPieces = first + second == whole }
        } catch let error as SourceDisconnected {
            throw error
        } catch {
            lock.withLock { readsInPieces = false }
        }
    }

    // MARK: Reading

    func header(of file: SourceFile) async throws -> PhotoHeader {
        if lock.withLock({ readsInPieces }) {
            return PhotoHeader(try await piece(of: file, at: 0, length: Int(min(file.size, Int64(PhotoHeader.length)))))
        }
        let item = try cameraFile(file)
        return try await answer { done in
            item.requestMetadataDictionary(options: nil) { @Sendable metadata, error in
                let tiff = metadata?["{TIFF}"] as? [String: Any], exif = metadata?["{Exif}"] as? [String: Any]
                done(error.map { .failure($0) } ?? .success(PhotoHeader(
                    cameraModel: tiff?["Model"] as? String, exifDate: exif?["DateTimeOriginal"] as? String
                )))
            }
        }
    }

    func read(_ file: SourceFile, at offset: Int64, length: Int) async throws -> Data {
        if lock.withLock({ readsInPieces }) { return try await piece(of: file, at: offset, length: length) }
        let input = try FileHandle(forReadingFrom: try await downloaded(file))
        defer { try? input.close() }
        try input.seek(toOffset: UInt64(offset))
        return try input.read(upToCount: length) ?? Data()
    }

    private func cameraFile(_ file: SourceFile) throws -> ICCameraFile {
        guard let item = lock.withLock({ files[file.id] }) else { throw CocoaError(.fileNoSuchFile) }
        return item
    }

    private func piece(of file: SourceFile, at offset: Int64, length: Int) async throws -> Data {
        let item = try cameraFile(file)
        return try await answer { done in
            item.requestReadData(atOffset: off_t(offset), length: off_t(length)) { @Sendable data, error in
                done(error.map { .failure($0) } ?? .success(data ?? Data()))
            }
        }
    }

    /// Keeps only the latest file, because files are read one after the other.
    private func downloaded(_ file: SourceFile) async throws -> URL {
        if let download = lock.withLock({ download }), download.id == file.id { return download.url }
        let item = try cameraFile(file)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let name: String = try await answer { done in
                _ = item.requestDownload(options: [.downloadsDirectoryURL: folder]) { @Sendable name, error in
                    done(error.map { .failure($0) } ?? .success(name ?? file.name))
                }
            }
            let url = folder.appendingPathComponent(name)
            let old = lock.withLock {
                defer { download = (file.id, url) }
                return download
            }
            if let old { try? FileManager.default.removeItem(at: old.url.deletingLastPathComponent()) }
            return url
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// Waits for the system's answer, or for the card to be unplugged.
    private func answer<T: Sendable>(
        _ start: (@escaping @Sendable (Result<T, any Error>) -> Void) -> Void
    ) async throws -> T {
        let id = UUID()
        do {
            return try await withCheckedThrowingContinuation { continuation in
                let once = Once(continuation)
                let isGone = lock.withLock {
                    if !self.isGone { waiting[id] = { once.resume(.failure(SourceDisconnected())) } }
                    return self.isGone
                }
                if isGone { return once.resume(.failure(SourceDisconnected())) }
                start { result in
                    self.lock.withLock { self.waiting[id] = nil }
                    once.resume(result)
                }
            }
        } catch let error as SourceDisconnected {
            throw error
        } catch {
            // Unplugging shows up as an ordinary read error first, and as unplugging a moment later.
            try await Task.sleep(for: .seconds(2))
            throw lock.withLock { isGone } ? SourceDisconnected() : error
        }
    }
}

private final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, any Error>?

    init(_ continuation: CheckedContinuation<T, any Error>) { self.continuation = continuation }

    func resume(_ result: Result<T, any Error>) {
        let continuation = lock.withLock {
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
    }
}
