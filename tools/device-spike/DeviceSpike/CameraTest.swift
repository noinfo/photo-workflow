import Combine
import Foundation
import ImageCaptureCore

/// Tests 9 to 11 of plan/05 §11: can a plugged-in camera or card be read without picking a folder?
/// Logs every callback, because which ones arrive is the result.
final class CameraTest: NSObject, ObservableObject {
    @Published private(set) var files: [ICCameraFile] = []
    @Published private(set) var isFetching = false

    private let log = Log.shared
    private let browser = ICDeviceBrowser()
    private var devices: [ICDevice] = []
    private var queue: [ICCameraFile] = []
    private var fetchedBytes: Int64 = 0
    private var started = Date()
    /// Tells answers of an interrupted run from those of the current one.
    private var run = 0

    func start() {
        browser.delegate = self
        log.add("Camera access so far: \(browser.contentsAuthorizationStatus)")
        // Since iOS 18, developers report a refusal here without any question to the user.
        // Searching anyway shows whether that matters.
        browser.requestContentsAuthorization { status in
            Log.shared.add("Camera access after asking: \(status)")
            DispatchQueue.main.async {
                self.browser.start()
                Log.shared.add("Searching for cameras and cards")
            }
        }
    }

    func fetch(_ limit: Int) {
        guard !isFetching else { return }
        queue = Array(files.filter { isPhoto($0.name ?? "") }.prefix(limit))
        fetchedBytes = 0
        started = Date()
        run += 1
        isFetching = true
        log.add("Fetching \(queue.count) files")
        fetchNext()
    }

    private func fetchNext() {
        guard let file = queue.first else {
            log.add("Fetch done: " + speed(bytes: fetchedBytes, seconds: Date().timeIntervalSince(started)))
            isFetching = false
            return
        }
        queue.removeFirst()
        let name = file.name ?? "unnamed"
        let folder = Log.photos.appendingPathComponent(file.parentFolder?.name ?? "no folder", isDirectory: true)
        let expected = Int64(file.fileSize)
        if size(of: folder.appendingPathComponent(name)) == expected {
            log.add("\(name): already here, skipped")
            // Not directly, so that many skipped files do not pile up on the stack.
            DispatchQueue.main.async { self.fetchNext() }
            return
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            stopFetching("Could not create the folder", error)
            return
        }
        let current = run, begin = Date()
        _ = file.requestDownload(options: [.downloadsDirectoryURL: folder, .overwrite: true]) { saved, error in
            DispatchQueue.main.async {
                guard current == self.run, self.isFetching else {
                    Log.shared.add("\(name): late answer after the fetch had ended, error: \(String(describing: error))")
                    return
                }
                if let error {
                    self.stopFetching("\(name) failed", error)
                    return
                }
                let actual = size(of: folder.appendingPathComponent(saved ?? name)) ?? 0
                self.fetchedBytes += actual
                let match = actual == expected ? "" : ", SIZE DIFFERS: \(actual) instead of \(expected) bytes"
                Log.shared.add("\(name): " + speed(bytes: actual, seconds: Date().timeIntervalSince(begin)) + match)
                self.fetchNext()
            }
        }
    }

    private func stopFetching(_ reason: String, _ error: Error? = nil) {
        if let error { log.add(reason, error) } else { log.add(reason) }
        log.add("Fetch stopped with \(queue.count) files left. Fetch again to resume.")
        queue = []
        isFetching = false
    }

    /// The catalog can hide RAW files behind their JPEG, so look everywhere.
    private func allFiles(of camera: ICCameraDevice) -> [ICCameraFile] {
        func walk(_ items: [ICCameraItem]) -> [ICCameraFile] {
            items.flatMap { item -> [ICCameraFile] in
                if let folder = item as? ICCameraFolder { return walk(folder.contents ?? []) }
                return (item as? ICCameraFile).map { [$0] } ?? []
            }
        }
        let listed = (camera.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
        let walked = walk(camera.contents ?? [])
        let hidden = (listed + walked).flatMap { file -> [ICCameraFile] in
            let sidecars = (file.sidecarFiles ?? []).compactMap { $0 as? ICCameraFile }
            return sidecars + (file.pairedRawImage.map { [$0] } ?? [])
        }
        log.add("Media list: " + countByType(listed.map { $0.name ?? "" }))
        log.add("Folders: " + countByType(walked.map { $0.name ?? "" }))
        log.add("Attached to other files: " + countByType(Set(hidden).map { $0.name ?? "" }))
        func path(_ file: ICCameraFile) -> String { (file.parentFolder?.name ?? "") + "/" + (file.name ?? "") }
        let unique = Dictionary((listed + walked + hidden).map { (path($0), $0) }, uniquingKeysWith: { first, _ in first })
        return unique.sorted { $0.key < $1.key }.map(\.value)
    }
}

extension CameraTest: ICDeviceBrowserDelegate {
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        log.add("Found \(device.name ?? "a device without name"), kind \(device.productKind ?? "?"), "
            + "connection \(device.transportType ?? "?"), USB \(device.usbVendorID):\(device.usbProductID)")
        devices.append(device)
        device.delegate = self
        device.requestOpenSession()
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        removed(device)
    }
}

extension CameraTest: ICCameraDeviceDelegate {
    private func removed(_ device: ICDevice) {
        // Both delegates report it.
        guard let index = devices.firstIndex(of: device) else { return }
        devices.remove(at: index)
        log.add("\(device.name ?? "Device") was unplugged")
        files = []
        if isFetching { stopFetching("Unplugged during the fetch") }
    }

    func didRemove(_ device: ICDevice) { removed(device) }

    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {
        if let error { log.add("Opening failed", error) } else { log.add("Opened, reading the list of files") }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {
        if let error { log.add("Closed", error) } else { log.add("Closed") }
    }

    func device(_ device: ICDevice, didEncounterError error: (any Error)?) {
        if let error { log.add("Device error", error) }
    }

    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        log.add("List of files is complete")
        files = allFiles(of: device)
    }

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
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) { log.add("Device unlocked") }
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) { log.add("Device locked") }
}
