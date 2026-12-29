import Combine
import CoreImage
import Foundation
import MatchCore

/// Is the match fast enough here? The plan asks for less than 4 s to fit one 24 MP pair (plan/09 §3).
final class MatchTest: ObservableObject {
    @Published private(set) var isBusy = false

    private let log = Log.shared

    func measure(_ limit: Int) {
        guard !isBusy else { return }
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            self.run(limit)
            DispatchQueue.main.async { self.isBusy = false }
        }
    }

    private func run(_ limit: Int) {
        let pairs = photoPairs((try? filesBelow(Log.photos)) ?? []).prefix(limit)
        guard !pairs.isEmpty else {
            log.add("No RAW+JPEG pairs yet. Fetch or copy some first.")
            return
        }
        let context = CIContext()
        var fits: [Double] = []
        for pair in pairs {
            autoreleasepool {
                do {
                    let clock = ContinuousClock()
                    let start = clock.now
                    let (raw, decoder) = try neutralRAW(pair.raw)
                    let jpeg = try cameraJPEG(pair.jpeg)
                    let result = try match(raw: raw, jpeg: jpeg, context: context)
                    let fitted = clock.now
                    // Preview size. The full size needs about 1 GB until the last steps run on the GPU.
                    let scale = min(1, 2048 / max(jpeg.extent.width, jpeg.extent.height))
                    let small = resized(
                        jpeg, width: Int((jpeg.extent.width * scale).rounded()),
                        height: Int((jpeg.extent.height * scale).rounded())
                    )
                    _ = try matchedImage(result.fit, raw: raw, jpeg: small, context: context)
                    let fit = (fitted - start) / .seconds(1), preview = (clock.now - fitted) / .seconds(1)
                    fits.append(fit)
                    log.add(pair.raw.lastPathComponent + String(
                        format: ": decode and fit %.1f s, preview %.1f s, mean difference %.2f, decoder ",
                        fit, preview, result.error.mean
                    ) + decoder)
                } catch {
                    log.add("\(pair.raw.lastPathComponent) failed: \(error)")
                }
            }
        }
        guard let slowest = fits.max() else { return }
        log.add(String(
            format: "Fit: %.1f s on average, %.1f s at most, over %d pairs. Heat: %d of 3",
            fits.reduce(0, +) / Double(fits.count), slowest, fits.count, ProcessInfo.processInfo.thermalState.rawValue
        ))
    }
}
