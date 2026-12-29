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
        // Per piece, channel, band and bin: power of the match, power of the JPEG, number of pixels.
        let bins = Self.bins, levels = Self.levels
        let measured: [SIMD4<Double>] = parallelRows(pieces.count * 3, width: levels * bins) { task, out in
            out.update(repeating: .zero, count: levels * bins)
            let piece = pieces[task / 3], channel = task % 3
            var matched = piece.matched.planes[channel], jpeg = piece.jpeg.planes[channel]
            for level in 0..<levels {
                let band = matched.splitBand(level), jpegBand = jpeg.splitBand(level)
                let power = band.localPower(level).values, jpegLocal = jpegBand.localPower(level).values
                for i in power.indices {
                    let bin = Int(Self.position(power[i]).rounded())
                    out[level * bins + bin] += SIMD4(Double(power[i]), Double(jpegLocal[i]), 1, 0)
                }
            }
        }
        let empty = Array(repeating: Array(repeating: [Double](repeating: 0, count: bins), count: levels), count: 3)
        var matchedPower = empty, jpegPower = empty, counts = empty
        for (i, sums) in measured.enumerated() {
            let channel = i / (levels * bins) % 3, level = i / bins % levels, bin = i % bins
            matchedPower[channel][level][bin] += sums.x
            jpegPower[channel][level][bin] += sums.y
            counts[channel][level][bin] += sums.z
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
            var bands: [(band: [Float], power: [Float], gain: [Float])] = []
            for level in 0..<Self.levels {
                let band = rest.splitBand(level)
                bands.append((band.values, band.localPower(level).values, gains[channel][level]))
            }
            let width = image.width, smooth = rest.values, done = bands
            result.planes[channel].values = parallelRows(image.height, width: width) { row, out in
                out.update(repeating: 0, count: width)
                for (band, power, gain) in done {
                    for x in 0..<width {
                        // Blend between bins: a step would show up as an edge.
                        let i = row * width + x, position = Self.position(power[i])
                        let low = min(Int(position), Self.bins - 2)
                        out[x] += band[i] * (gain[low] + (gain[low + 1] - gain[low]) * (position - Float(low)))
                    }
                }
                for x in 0..<width { out[x] += smooth[row * width + x] }
            }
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
        self.init(width: width, height: height) { rgba[$0] }
    }

    init(width: Int, height: Int, _ value: @Sendable (Int) -> Float) {
        self.width = width
        self.height = height
        func plane(_ make: @Sendable (_ red: Float, _ y: Float, _ blue: Float) -> Float) -> Plane {
            Plane(width: width, height: height, values: parallelRows(height, width: width) { row, out in
                for x in 0..<width {
                    let i = (row * width + x) * 4, r = value(i), b = value(i + 2)
                    out[x] = make(r, Self.red * r + Self.green * value(i + 1) + Self.blue * b, b)
                }
            })
        }
        planes = [plane { _, y, _ in y }, plane { _, y, b in b - y }, plane { r, y, _ in r - y }]
    }

    public var rgba: [Float] { converted { $0 } }

    /// The colors as red, green, blue and an opaque alpha, clamped to 0...1.
    func converted<Element: BitwiseCopyable>(_ make: @Sendable (Float) -> Element) -> [Element] {
        let luma = planes[0].values, blues = planes[1].values, reds = planes[2].values, width = width
        return parallelRows(height, width: width * 4) { row, out in
            for x in 0..<width {
                let i = row * width + x, y = luma[i]
                let b = y + blues[i], r = y + reds[i]
                let g = (y - Self.red * r - Self.blue * b) / Self.green
                out[x * 4] = make(min(max(r, 0), 1))
                out[x * 4 + 1] = make(min(max(g, 0), 1))
                out[x * 4 + 2] = make(min(max(b, 0), 1))
                out[x * 4 + 3] = make(1)
            }
        }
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
        let smooth = smoothed(step: 1 << level), band = minus(smooth)
        self = smooth
        return band
    }

    func minus(_ other: Plane) -> Plane {
        Plane(width: width, height: height, values: parallelRows(height, width: width) { row, out in
            values.withUnsafeBufferPointer { a in other.values.withUnsafeBufferPointer { b in
                let one = a.baseAddress! + row * width, two = b.baseAddress! + row * width
                for x in 0..<width { out[x] = one[x] - two[x] }
            } }
        })
    }

    /// Average power around each pixel, wide enough to bridge small misalignments.
    func localPower(_ level: Int) -> Plane {
        let squares = Plane(width: width, height: height, values: parallelRows(height, width: width) { row, out in
            values.withUnsafeBufferPointer { input in
                let line = input.baseAddress! + row * width
                for x in 0..<width { out[x] = line[x] * line[x] }
            }
        })
        return squares.smoothed(step: 1 << level).smoothed(step: 2 << level)
    }

    /// B-spline blur (1 4 6 4 1) with gaps of `step` pixels. Past the edge, the edge repeats.
    func smoothed(step: Int) -> Plane {
        let across: [Float] = parallelRows(height, width: width) { y, out in
            values.withUnsafeBufferPointer { input in
                let line = input.baseAddress! + y * width
                func blend(_ x: Int, _ low2: Int, _ low: Int, _ high: Int, _ high2: Int) {
                    out[x] = (line[low2] + line[high2] + 4 * (line[low] + line[high]) + 6 * line[x]) / 16
                }
                // Without limits in the middle, so that the compiler can do several pixels at once.
                let inside = min(2 * step, width)..<max(width - 2 * step, min(2 * step, width))
                for x in inside { blend(x, x - 2 * step, x - step, x + step, x + 2 * step) }
                for edge in [0..<inside.lowerBound, inside.upperBound..<width] { for x in edge {
                    blend(x, max(x - 2 * step, 0), max(x - step, 0), min(x + step, width - 1), min(x + 2 * step, width - 1))
                } }
            }
        }
        return Plane(width: width, height: height, values: parallelRows(height, width: width) { y, out in
            across.withUnsafeBufferPointer { input in
                func line(_ y: Int) -> UnsafePointer<Float> { input.baseAddress! + min(max(y, 0), height - 1) * width }
                let up2 = line(y - 2 * step), up = line(y - step), here = line(y), down = line(y + step), down2 = line(y + 2 * step)
                for x in 0..<width { out[x] = (up2[x] + down2[x] + 4 * (up[x] + down[x]) + 6 * here[x]) / 16 }
            }
        })
    }
}
