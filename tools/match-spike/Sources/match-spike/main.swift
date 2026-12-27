#if canImport(CoreImage)
import CoreImage
import Foundation
import MatchCore

let arguments = CommandLine.arguments.dropFirst()
guard let folder = arguments.first, arguments.count <= 2, !folder.hasPrefix("-") else {
    print("Usage: match-spike <folder with RAW+JPEG pairs> [results folder, default match-results]")
    exit(2)
}
let input = URL(fileURLWithPath: folder, isDirectory: true)
let output = URL(fileURLWithPath: arguments.dropFirst().first ?? "match-results", isDirectory: true)
guard input.standardizedFileURL.resolvingSymlinksInPath() != output.standardizedFileURL.resolvingSymlinksInPath() else {
    print("The results folder must not be the photo folder.")
    exit(2)
}

func write(_ image: CIImage, _ name: String, _ context: CIContext) throws {
    try context.writeJPEGRepresentation(
        of: image, to: output.appending(path: name), colorSpace: sRGB,
        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95]
    )
}

func text(_ value: Double, _ digits: Int = 2) -> String { String(format: "%.\(digits)f", value) }

do {
    let files = try FileManager.default.contentsOfDirectory(at: input, includingPropertiesForKeys: nil)
    func byName(_ extensions: Set<String>) -> [String: URL] {
        Dictionary(
            files.filter { extensions.contains($0.pathExtension.lowercased()) && !$0.lastPathComponent.hasPrefix(".") }
                .map { ($0.deletingPathExtension().lastPathComponent.uppercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }
    let raws = byName(["arw"]), jpegs = byName(["jpg", "jpeg"])
    let names = raws.keys.filter { jpegs[$0] != nil }.sorted()
    guard !names.isEmpty else {
        print("No RAW+JPEG pairs with matching names in \(input.path)")
        exit(1)
    }
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

    let context = CIContext()
    var rows: [String] = [], means: [Double] = [], failures = 0
    for name in names {
        autoreleasepool {
            do {
                let start = ContinuousClock.now
                let (raw, decoder) = try neutralRAW(raws[name]!)
                let jpeg = try cameraJPEG(jpegs[name]!)
                let result = try match(raw: raw, jpeg: jpeg, context: context)
                let seconds = (ContinuousClock.now - start) / .seconds(1)

                let matched = applying(result.lut, to: raw)
                try write(matched, "\(name)-matched.jpg", context)
                // Left to right: RAW without match, matched RAW, camera JPEG.
                let height = 1200
                let width = Int((jpeg.extent.width / jpeg.extent.height * CGFloat(height)).rounded())
                let row = [raw, matched, jpeg].enumerated().map { i, image in
                    resized(image, width: width, height: height)
                        .transformed(by: .init(translationX: CGFloat(i * width), y: 0))
                }
                try write(row[0].composited(over: row[1]).composited(over: row[2]), "\(name)-compare.jpg", context)

                means.append(result.error.mean)
                rows.append("| " + [
                    name, result.quality, text(result.error.mean), text(result.error.p95),
                    text(result.errorBefore.mean), text(result.errorWholeFrame.mean),
                    text(result.errorWithoutTexture.mean), text(result.errorWithoutTexture.p95),
                    text(result.coverage * 100, 1) + "%", text(result.usable * 100, 0) + "%",
                    text(result.alignment, 3), text(seconds, 1),
                    (jpeg.colorSpace?.name as String?) ?? "none", decoder, "",
                ].joined(separator: " | ") + " |")
                print("\(name): \(result.quality), mean \(text(result.error.mean)), p95 \(text(result.error.p95)), \(text(seconds, 1)) s")
            } catch {
                failures += 1
                rows.append("| \(name) | Failed: \(error) |" + String(repeating: " |", count: 13))
                print("\(name): failed, \(error)")
            }
        }
    }

    // Failed pairs count against the gate.
    let passing = means.count { $0 < 3 }
    let share = Double(passing) / Double(names.count)
    let summary = "\(passing) of \(names.count) pairs have a mean color difference below 3 "
        + "(\(text(share * 100, 0))%, the plan asks for at least 70%). \(failures) failed. "
        + "\(raws.count - names.count) RAW and \(jpegs.count - names.count) JPEG files had no partner."
    let report = """
    # Match report

    \(summary)

    Mean and p95 are CIEDE2000 on held-out smooth, unclipped areas. "Before" is the same without the match.
    "Whole frame" includes edges and clipped areas. "No texture" also covers the whole frame, but compares
    small averaged tiles, so it shows wrong color and mostly ignores sharpening and noise. Seconds cover decoding and fitting. Fill in the last
    column after looking at the compare images (left to right: RAW without match, matched RAW, camera JPEG).

    | Photo | Quality | Mean | p95 | Before | Whole frame | No texture | No texture p95 | Coverage | Usable | Alignment | Seconds | JPEG color space | RAW decoder | By eye |
    |---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
    \(rows.joined(separator: "\n"))

    """
    try report.write(to: output.appending(path: "report.md"), atomically: true, encoding: .utf8)
    print("\n\(summary)\nReport and images: \(output.path)")
} catch {
    print("Stopped: \(error)")
    exit(1)
}
#else
print("match-spike needs macOS: it uses Apple's RAW decoder.")
#endif
