/// One spot where the finished match and the camera differ, as average colors of a small area.
public struct ColorSpot: Sendable {
    /// Center, as fractions of the width and height from the top left.
    public let x: Double, y: Double
    public let raw: SIMD3<Float>, matched: SIMD3<Float>, camera: SIMD3<Float>
    public let error: Double
}

/// Compares the finished image with the camera JPEG, both scaled down to a few hundred pixels:
/// the overall error and the largest differences, apart from each other.
public func finalCheck(
    raw: PixelImage, matched: PixelImage, camera: PixelImage, spots count: Int = 3
) -> (error: ColorError, spots: [ColorSpot]) {
    let width = camera.width, height = camera.height
    let errors = (0..<(width * height)).map { i in
        deltaE00(labFromP3(matched.color(i % width, i / width)), labFromP3(camera.color(i % width, i / width)))
    }
    var chosen: [(x: Int, y: Int)] = []
    // The outermost pixels mix with whatever the scaling put past the edge.
    let order = errors.indices.filter { (2..<(width - 2)).contains($0 % width) && (2..<(height - 2)).contains($0 / width) }
    for i in order.sorted(by: { errors[$0] > errors[$1] }) where chosen.count < count {
        let x = i % width, y = i / width
        if chosen.allSatisfy({ max(abs($0.x - x), abs($0.y - y)) > width / 20 }) { chosen.append((x, y)) }
    }
    return (ColorError(errors), chosen.map { x, y in
        ColorSpot(
            x: (Double(x) + 0.5) / Double(width), y: (Double(y) + 0.5) / Double(height),
            raw: raw.color(x, y), matched: matched.color(x, y), camera: camera.color(x, y), error: errors[y * width + x]
        )
    })
}
