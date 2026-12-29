/// One line of the gallery. All its photos have the same height.
public struct GalleryRow: Hashable, Sendable {
    public let photos: Range<Int>
    public let height: Double
}

/// Fills lines of `width` with whole photos, each line at most `height` tall. Only the last line may end early.
public func galleryRows(aspects: [Double], width: Double, height: Double, spacing: Double) -> [GalleryRow] {
    var rows: [GalleryRow] = [], start = 0, sum = 0.0
    for (index, aspect) in aspects.enumerated() {
        sum += aspect
        let fitting = (width - spacing * Double(index - start)) / sum
        guard fitting <= height else { continue }
        // Never negative, whatever the window size.
        rows.append(GalleryRow(photos: start..<(index + 1), height: max(fitting, 1)))
        start = index + 1
        sum = 0
    }
    if start < aspects.count { rows.append(GalleryRow(photos: start..<aspects.count, height: height)) }
    return rows
}
