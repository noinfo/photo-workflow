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
let wanted = URL(fileURLWithPath: arguments.dropFirst().first ?? "match-results", isDirectory: true)
guard input.standardizedFileURL.resolvingSymlinksInPath() != wanted.standardizedFileURL.resolvingSymlinksInPath() else {
    print("The results folder must not be the photo folder.")
    exit(2)
}

// Earlier results are never overwritten.
let output = unusedFolder(wanted)

func write(_ image: CIImage, _ name: String, _ context: CIContext) throws {
    try context.writeJPEGRepresentation(
        of: image, to: output.appending(path: name), colorSpace: sRGB,
        options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.95]
    )
}

func sideBySide(_ images: [CIImage]) -> CIImage {
    var row = CIImage.empty()
    for image in images {
        let x = row.extent.isEmpty ? 0 : row.extent.maxX
        row = image.transformed(by: .init(translationX: x, y: 0)).composited(over: row)
    }
    return row
}

func hex(_ color: SIMD3<Float>) -> String {
    "#" + (0..<3).map { String(format: "%02X", Int((color[$0] * 255).rounded())) }.joined()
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
    var rows: [String] = [], spotRows: [String] = [], means: [Double] = [], failures = 0
    for name in names {
        autoreleasepool {
            do {
                let start = ContinuousClock.now
                let (raw, decoder) = try neutralRAW(raws[name]!)
                let jpeg = try cameraJPEG(jpegs[name]!)
                let result = try match(raw: raw, jpeg: jpeg, context: context)
                let seconds = (ContinuousClock.now - start) / .seconds(1)

                let (matched, detail, check) = try checkedMatch(result, raw: raw, jpeg: jpeg, context: context)
                try write(matched, "\(name)-matched.jpg", context)
                // Left to right: RAW without match, matched RAW, camera JPEG.
                let height = 1200
                let width = Int((jpeg.extent.width / jpeg.extent.height * CGFloat(height)).rounded())
                try write(sideBySide([raw, matched, jpeg].map {
                    resized($0, width: width, height: height)
                }), "\(name)-compare.jpg", context)
                // The same at 100%, from the center, to judge detail.
                let fullWidth = Int(jpeg.extent.width), fullHeight = Int(jpeg.extent.height)
                let side = min(1000, fullWidth, fullHeight)
                let center = CGRect(x: (fullWidth - side) / 2, y: (fullHeight - side) / 2, width: side, height: side)
                try write(sideBySide([raw, matched, jpeg].map {
                    let crop = resized($0, width: fullWidth, height: fullHeight).cropped(to: center)
                    return crop.transformed(by: .init(translationX: -center.minX, y: -center.minY))
                }), "\(name)-detail.jpg", context)

                // Top: edits on top of the match. Bottom: the same edits without it.
                let editHeight = 700
                let editWidth = Int((jpeg.extent.width / jpeg.extent.height * CGFloat(editHeight)).rounded())
                let (edits, recovered) = try editTests(
                    result, finished: matched, raw: raws[name]!, width: editWidth, height: editHeight, context: context
                )
                let top = sideBySide(edits.map { $0.matched })
                let bottom = sideBySide(edits.map { $0.plain })
                let sheet = top.transformed(by: .init(translationX: 0, y: CGFloat(editHeight))).composited(over: bottom)
                try write(sheet, "\(name)-edits.jpg", context)

                means.append(result.error.mean)
                var shadows = "none"
                if let dark = result.shadows {
                    let sign = dark.lightness >= 0 ? "+" : ""
                    shadows = text(dark.error.mean) + " (L " + sign + text(dark.lightness, 1) + ")"
                }
                let colorSpace = (jpeg.colorSpace?.name as String?) ?? "none"
                var cells: [String] = [name, result.quality]
                cells += [text(result.error.mean), text(result.error.p95), text(result.errorBefore.mean)]
                cells += [text(result.errorWithoutTexture.mean), text(result.errorWithoutTexture.p95)]
                cells += [shadows, text(result.localLightness, 1)]
                cells += [text(detail.detail, 1) + "x", text(detail.colorNoise, 1) + "x"]
                cells += [text(check.error.mean), text(check.error.p95)]
                cells += [text(result.coverage * 100, 1) + "%", text(result.usable * 100, 0) + "%"]
                let moved = result.alignment.largestOffset(width: Int(jpeg.extent.width), height: Int(jpeg.extent.height))
                cells += [text(result.alignment.score, 3), text(moved * 100, 2) + "%", text(seconds, 1), colorSpace, decoder]
                cells += [recovered.map { text($0 * 100, 0) + "%" } ?? "no white", ""]
                rows.append("| " + cells.joined(separator: " | ") + " |")
                for spot in check.spots {
                    var spotCells: [String] = [name, text(spot.error, 1)]
                    spotCells += [text(spot.x * 100, 0) + "% right, " + text(spot.y * 100, 0) + "% down"]
                    spotCells += [hex(spot.raw), hex(spot.matched), hex(spot.camera)]
                    spotRows.append("| " + spotCells.joined(separator: " | ") + " |")
                }
                print("\(name): \(result.quality), mean \(text(result.error.mean)), p95 \(text(result.error.p95)), \(text(seconds, 1)) s")
            } catch {
                failures += 1
                rows.append("| \(name) | Failed: \(error) |" + String(repeating: " |", count: 20))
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
    "No texture" covers the whole frame by comparing small averaged tiles, so it shows wrong color in detailed
    and clipped areas too, and mostly ignores sharpening and noise. "Shadows" is the same for dark tiles, with
    how much too light (+) or dark (-) they are. "Uneven L" is how far brightness is off by area; the camera's
    DRO shows up here. "Detail" is how much more fine detail the JPEG had, and "Color noise" how much more color noise
    the match had in calm areas; both are corrected in the images.
    All of these judge the color match alone. "Moved" is how far the RAW had
    to be moved at most to lie on the JPEG, as part of the long edge: above about 0.2% it is lens correction by the
    camera that Apple's decoder did not do. "Finished" is the image you see, after a local correction that
    follows the JPEG, so it is no independent test of the method. "Highlights back" is how much of the white areas
    shows detail again 2 stops darker; 0% means it was lost before the edit. Seconds cover decoding and fitting. Fill in the last column after looking at the compare images (left to right: RAW without match, matched RAW, camera JPEG).
    The detail images show the center at 100%. The edits images test further developing, left to right: 2 stops and
    1 stop darker, unedited, 1 stop and 2 stops brighter, cooler, warmer. Top row with the match, bottom row without.

    | Photo | Quality | Mean | p95 | Before | No texture | No texture p95 | Shadows | Uneven L | Detail | Color noise | Finished | Finished p95 | Coverage | Usable | Alignment | Moved | Seconds | JPEG color space | RAW decoder | Highlights back | By eye |
    |---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
    \(rows.joined(separator: "\n"))

    ## Largest color differences

    The three small spots per photo where the finished image is furthest off (Display P3 values).

    | Photo | Difference | Where | RAW | Matched | Camera JPEG |
    |---|---|---|---|---|---|
    \(spotRows.joined(separator: "\n"))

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
