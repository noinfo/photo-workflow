import Foundation

/// Brings the detail and noise of a matched image to the level of the camera JPEG.
///
/// Both are split into bands, from single pixels to about 16. Per band the strengths are
/// compared separately for calm and busy areas, because the camera smooths skin and sharpens
/// texture. Averages stay as they are, so the color match is not touched.
public struct DetailTransfer: Sendable {
    static let levels = 4, bins = 16
    /// Gain per channel (lightness, two color channels), band, and activity bin.
    let gains: [[[Float]]]

    /// Detail strength of the camera relative to the match, in busy areas, finest two bands.
    public let detail: Double
    /// Color noise of the match relative to the camera, in calm areas, before correction.
    public let colorNoise: Double

    /// Pairs of same-sized pieces of the matched image and the JPEG, at full resolution.
    public init(pieces: [(matched: FloatImage, jpeg: FloatImage)]) {
        let empty = Array(repeating: Array(repeating: [Double](repeating: 0, count: Self.bins), count: Self.levels), count: 3)
        var matchedPower = empty, jpegPower = empty, counts = empty
        for piece in pieces {
            for channel in 0..<3 {
                var matched = piece.matched.planes[channel], jpeg = piece.jpeg.planes[channel]
                for level in 0..<Self.levels {
                    let band = matched.splitBand(level), jpegBand = jpeg.splitBand(level)
                    let power = band.localPower(level), jpegLocal = jpegBand.localPower(level)
                    for i in power.values.indices {
                        let bin = Int(Self.position(power.values[i]).rounded())
                        matchedPower[channel][level][bin] += Double(power.values[i])
                        jpegPower[channel][level][bin] += Double(jpegLocal.values[i])
                        counts[channel][level][bin] += 1
                    }
                }
            }
        }
        gains = (0..<3).map { channel in
            // Color only gets calmer or slightly stronger; lightness may need real sharpening.
            let limits: ClosedRange<Double> = channel == 0 ? 0.3...4 : 0.2...1.5
            return (0..<Self.levels).map { level in
                let measured: [Float?] = (0..<Self.bins).map { bin in
                    let own = matchedPower[channel][level][bin]
                    guard counts[channel][level][bin] >= 500, own > 0 else { return nil }
                    let gain = (jpegPower[channel][level][bin] / own).squareRoot()
                    return Float(min(max(gain, limits.lowerBound), limits.upperBound))
                }
                // Bins without enough pixels take the nearest measured one.
                return (0..<Self.bins).map { bin in
                    let nearest = measured.indices.filter { measured[$0] != nil }.min { abs($0 - bin) < abs($1 - bin) }
                    return nearest.flatMap { measured[$0] } ?? 1
                }
            }
        }
        func ratio(_ a: [[[Double]]], _ b: [[[Double]]], channels: ClosedRange<Int>, levels: ClosedRange<Int>, bins: Range<Int>) -> Double {
            var top = 0.0, bottom = 0.0
            for c in channels { for l in levels { for i in bins { top += a[c][l][i]; bottom += b[c][l][i] } } }
            return bottom > 0 ? (top / bottom).squareRoot() : 1
        }
        detail = ratio(jpegPower, matchedPower, channels: 0...0, levels: 0...1, bins: 8..<Self.bins)
        colorNoise = ratio(matchedPower, jpegPower, channels: 1...2, levels: 1...3, bins: 0..<8)
    }

    public func apply(to image: FloatImage) -> FloatImage {
        var result = image
        for channel in 0..<3 {
            var rest = image.planes[channel]
            var sum = [Float](repeating: 0, count: rest.values.count)
            for level in 0..<Self.levels {
                let band = rest.splitBand(level), power = band.localPower(level)
                let gain = gains[channel][level]
                for i in sum.indices {
                    // Blend between bins: a step would show up as an edge.
                    let position = Self.position(power.values[i])
                    let low = min(Int(position), Self.bins - 2)
                    sum[i] += band.values[i] * (gain[low] + (gain[low + 1] - gain[low]) * (position - Float(low)))
                }
            }
            for i in sum.indices { sum[i] += rest.values[i] }
            result.planes[channel].values = sum
        }
        return result
    }

    /// Two bins per doubling, from a quarter of an 8-bit level to about 45 levels.
    private static func position(_ power: Float) -> Float {
        let levels = power.squareRoot() * 255
        guard levels > 0.25 else { return 0 }
        return min(2 * log2(levels / 0.25), Float(bins - 1))
    }
}

/// Lightness and two color-difference planes, encoded, unclamped.
public struct FloatImage: Sendable {
    public let width: Int
    public let height: Int
    var planes: [Plane]

    static let red: Float = 0.229, green: Float = 0.692, blue: Float = 0.079

    public init(width: Int, height: Int, rgba: [Float]) {
        precondition(rgba.count == width * height * 4)
        self.width = width
        self.height = height
        var luma = [Float](repeating: 0, count: width * height), b = luma, r = luma
        for i in luma.indices {
            let y = Self.red * rgba[i * 4] + Self.green * rgba[i * 4 + 1] + Self.blue * rgba[i * 4 + 2]
            luma[i] = y
            b[i] = rgba[i * 4 + 2] - y
            r[i] = rgba[i * 4] - y
        }
        planes = [luma, b, r].map { Plane(width: width, height: height, values: $0) }
    }

    public var rgba: [Float] {
        var out = [Float](repeating: 1, count: width * height * 4)
        for i in 0..<(width * height) {
            let y = planes[0].values[i]
            let b = y + planes[1].values[i], r = y + planes[2].values[i]
            let g = (y - Self.red * r - Self.blue * b) / Self.green
            out[i * 4] = min(max(r, 0), 1)
            out[i * 4 + 1] = min(max(g, 0), 1)
            out[i * 4 + 2] = min(max(b, 0), 1)
        }
        return out
    }

    public func cropped(x: Int, y: Int, width: Int, height: Int) -> FloatImage {
        var copy = FloatImage(width: width, height: height, rgba: [Float](repeating: 0, count: width * height * 4))
        for channel in 0..<3 { for row in 0..<height {
            let start = (y + row) * self.width + x
            copy.planes[channel].values.replaceSubrange(
                (row * width)..<((row + 1) * width), with: planes[channel].values[start..<(start + width)]
            )
        } }
        return copy
    }
}

struct Plane: Sendable {
    let width: Int
    let height: Int
    var values: [Float]

    /// Takes the band of this level out of the plane; what stays is smoother.
    mutating func splitBand(_ level: Int) -> Plane {
        let smooth = smoothed(step: 1 << level)
        var band = self
        for i in band.values.indices { band.values[i] -= smooth.values[i] }
        self = smooth
        return band
    }

    /// Average power around each pixel, wide enough to bridge small misalignments.
    func localPower(_ level: Int) -> Plane {
        var squares = self
        for i in squares.values.indices { squares.values[i] *= squares.values[i] }
        return squares.smoothed(step: 1 << level).smoothed(step: 2 << level)
    }

    /// B-spline blur (1 4 6 4 1) with gaps of `step` pixels. Past the edge, the edge repeats.
    func smoothed(step: Int) -> Plane {
        let count = width * height
        var across = [Float](repeating: 0, count: count), out = across
        values.withUnsafeBufferPointer { input in
            across.withUnsafeMutableBufferPointer { across in
                for y in 0..<height {
                    let row = y * width
                    for x in 0..<width {
                        let a = input[row + max(x - 2 * step, 0)] + input[row + min(x + 2 * step, width - 1)]
                        let b = input[row + max(x - step, 0)] + input[row + min(x + step, width - 1)]
                        across[row + x] = (a + 4 * b + 6 * input[row + x]) / 16
                    }
                }
            }
        }
        across.withUnsafeBufferPointer { input in
            out.withUnsafeMutableBufferPointer { out in
                for y in 0..<height {
                    let row = y * width
                    let up2 = max(y - 2 * step, 0) * width, up = max(y - step, 0) * width
                    let down = min(y + step, height - 1) * width, down2 = min(y + 2 * step, height - 1) * width
                    for x in 0..<width {
                        let a = input[up2 + x] + input[down2 + x], b = input[up + x] + input[down + x]
                        out[row + x] = (a + 4 * b + 6 * input[row + x]) / 16
                    }
                }
            }
        }
        return Plane(width: width, height: height, values: out)
    }
}
