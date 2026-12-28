import Combine
import Foundation

/// Everything the tests find out, on screen and in log.txt, so a crash or a locked screen loses nothing.
final class Log: ObservableObject {
    static let shared = Log()
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let photos = documents.appendingPathComponent("Fetched", isDirectory: true)
    static let file = documents.appendingPathComponent("log.txt")

    @Published private(set) var lines: [String] = []

    /// From any thread.
    func add(_ text: String) {
        let time = Date().formatted(.dateTime.hour().minute().second())
        DispatchQueue.main.async {
            let line = time + "  " + text
            self.lines.append(line)
            let data = Data((line + "\n").utf8)
            if let handle = try? FileHandle(forWritingTo: Log.file) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: Log.file)
            }
        }
    }

    func add(_ text: String, _ error: Error) {
        let error = error as NSError
        add("\(text): \(error.localizedDescription) (\(error.domain) \(error.code))")
    }
}
