import Foundation

/// Everything the match does beyond the color cube, as one factor per pixel and channel.
///
/// The detail and local steps are measured on the unedited photo. Running them again on an edited
/// one shifts colors: 2 stops down, white windows turned pink and cyan. What they changed on the
/// unedited photo, as a factor in linear light, carries over to other exposures and white balances.
public struct GainMap: Sendable {
    let width: Int, height: Int
    let gains: [SIMD3<Float>]

    /// Keeps the factor calm near black, where a tiny difference is a huge ratio.
    private static let floor: Float = 0.004

    /// `cube` is the unedited photo after the color cube, `finished` after all steps.
    public init(cube: FloatImage, finished: FloatImage) {
        precondition(cube.width == finished.width && cube.height == finished.height)
        width = cube.width
        height = cube.height
        let before = cube.rgba, after = finished.rgba
        let width = width
        gains = parallelRows(height, width: width) { row, out in
            for x in 0..<width {
                let i = row * width + x
                out[x] = (linear(after, i) + Self.floor) / (linear(before, i) + Self.floor)
            }
        }
    }

    private init(width: Int, height: Int, gains: [SIMD3<Float>]) {
        (self.width, self.height, self.gains) = (width, height, gains)
    }

    /// `y` counts from the top.
    func cropped(x: Int, y: Int, width: Int, height: Int) -> GainMap {
        let gains = (y..<(y + height)).flatMap { row in self.gains[(row * self.width + x)..<(row * self.width + x + width)] }
        return GainMap(width: width, height: height, gains: gains)
    }

    /// `cube` is the edited photo after the same color cube, at the same size.
    public func apply(to cube: FloatImage) -> FloatImage {
        precondition(cube.width == width && cube.height == height)
        let rgba = cube.rgba, width = width, gains = gains
        return FloatImage(width: width, height: height, rgba: parallelRows(height, width: width * 4) { row, out in
            for x in 0..<width {
                let i = row * width + x
                let color = (linear(rgba, i) + Self.floor) * gains[i] - Self.floor
                for channel in 0..<3 { out[x * 4 + channel] = encoded(color[channel]) }
                out[x * 4 + 3] = 1
            }
        })
    }
}

private func linear(_ rgba: [Float], _ i: Int) -> SIMD3<Float> {
    func decode(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    return SIMD3(decode(rgba[i * 4]), decode(rgba[i * 4 + 1]), decode(rgba[i * 4 + 2]))
}

private func encoded(_ v: Float) -> Float {
    let v = min(max(v, 0), 1)
    return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
}

/// Of the areas that are white in the unedited RAW, the share that shows differences again when
/// developed 2 stops darker. Nil if hardly anything is white.
/// 0 means the decoder cut the highlights before it changed the exposure.
func recoveredHighlights(neutral: PixelImage, darker: PixelImage) -> Double? {
    precondition(neutral.width == darker.width && neutral.height == darker.height)
    func brightness(_ x: Int, _ y: Int) -> Float { darker.luma(darker.color(x, y)) }
    var white: [Float] = []
    for y in 0..<neutral.height { for x in 0..<neutral.width where neutral.color(x, y).min() >= 0.995 {
        white.append(brightness(x, y))
    } }
    guard white.count * 1000 >= neutral.width * neutral.height else { return nil }
    white.sort()
    // The brightest of them is where the sensor itself was full.
    let full = white[white.count * 99 / 100]
    return Double(white.count { $0 < full - 0.02 }) / Double(white.count)
}
