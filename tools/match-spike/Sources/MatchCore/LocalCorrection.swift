/// The last step: a small map of what one color cube for the whole photo cannot do.
///
/// The camera can render two things with the same RAW color differently, for example an orange
/// print next to skin, or a leaf in the shade. The cube has to pick one. Per small area, this
/// fits the leftover difference to the JPEG as an affine function of the matched color (a guided
/// filter), so neighbors of different color get different corrections without halos.
/// It needs the camera JPEG of the same photo, like the detail step.
public struct LocalCorrection: Sendable {
    let width: Int, height: Int
    /// Per map cell and output plane: three factors and an offset.
    let coefficients: [SIMD4<Float>]

    static let mapEdge = 600, radius = 3
    /// Lower follows the JPEG closer, higher is calmer. In squared units of the 0...1 range.
    static let calm: Float = 1e-4

    /// Both images have to be aligned.
    public init(matched: FloatImage, jpeg: FloatImage) {
        precondition(matched.width == jpeg.width && matched.height == jpeg.height)
        let scale = min(1, Double(Self.mapEdge) / Double(max(matched.width, matched.height)))
        let w = max(1, Int((Double(matched.width) * scale).rounded()))
        let h = max(1, Int((Double(matched.height) * scale).rounded()))
        width = w
        height = h
        let guide = matched.reduced(width: w, height: h)
        let camera = jpeg.reduced(width: w, height: h)
        let count = w * h

        func average(_ value: @Sendable (Int) -> Float) -> [Float] {
            boxAverage(parallelRows(h, width: w) { y, out in for x in 0..<w { out[x] = value(y * w + x) } }, width: w, height: h, radius: Self.radius)
        }
        let mean = (0..<3).map { c in average { guide[$0][c] } }
        // Covariance of the guide: 00 01 02 11 12 22.
        let pairs = [(0, 0), (0, 1), (0, 2), (1, 1), (1, 2), (2, 2)]
        let products = pairs.map { a, b in average { guide[$0][a] * guide[$0][b] } }
        var result = [SIMD4<Float>](repeating: .zero, count: count * 3)
        for plane in 0..<3 {
            let target = average { camera[$0][plane] - guide[$0][plane] }
            let cross = (0..<3).map { c in average { (camera[$0][plane] - guide[$0][plane]) * guide[$0][c] } }
            let raw: [SIMD4<Float>] = parallelRows(h, width: w) { y, out in for x in 0..<w {
                let i = y * w + x, m = SIMD3(mean[0][i], mean[1][i], mean[2][i])
                func cov(_ k: Int) -> Float { products[k][i] - m[pairs[k].0] * m[pairs[k].1] }
                let row0 = SIMD3(cov(0) + Self.calm, cov(1), cov(2))
                let row1 = SIMD3(cov(1), cov(3) + Self.calm, cov(4))
                let row2 = SIMD3(cov(2), cov(4), cov(5) + Self.calm)
                let right = SIMD3(cross[0][i], cross[1][i], cross[2][i]) - m * target[i]
                let a = solve(row0, row1, row2, right)
                out[x] = SIMD4(a, target[i] - (a * m).sum())
            } }
            let smooth = boxAverage(raw, width: w, height: h, radius: Self.radius)
            for i in 0..<count {
                result[i * 3 + plane] = smooth[i]
            }
        }
        coefficients = result
    }

    public func apply(to image: FloatImage) -> FloatImage {
        let stepX = Float(width) / Float(image.width), stepY = Float(height) / Float(image.height)
        var out = image
        for plane in 0..<3 {
            out.planes[plane].values = parallelRows(image.height, width: image.width) { y, line in
                let v = min(max((Float(y) + 0.5) * stepY - 0.5, 0), Float(height - 1))
                let y0 = Int(v), y1 = min(y0 + 1, height - 1), fy = v - Float(y0)
                for x in 0..<image.width {
                    let u = min(max((Float(x) + 0.5) * stepX - 0.5, 0), Float(width - 1))
                    let x0 = Int(u), x1 = min(x0 + 1, width - 1), fx = u - Float(x0)
                    let i = y * image.width + x
                    let color = SIMD4(image.planes[0].values[i], image.planes[1].values[i], image.planes[2].values[i], 1)
                    let a = coefficients[(y0 * width + x0) * 3 + plane], b = coefficients[(y0 * width + x1) * 3 + plane]
                    let c = coefficients[(y1 * width + x0) * 3 + plane], d = coefficients[(y1 * width + x1) * 3 + plane]
                    let top = a + (b - a) * fx, bottom = c + (d - c) * fx
                    line[x] = image.planes[plane].values[i] + ((top + (bottom - top) * fy) * color).sum()
                }
            }
        }
        return out
    }
}

/// Solves a symmetric, positive definite 3x3 system by Cramer's rule.
private func solve(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ r: SIMD3<Float>) -> SIMD3<Float> {
    func cross(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(p.y * q.z - p.z * q.y, p.z * q.x - p.x * q.z, p.x * q.y - p.y * q.x)
    }
    // For a symmetric matrix, rows and columns are the same.
    let bc = cross(b, c), ca = cross(c, a), ab = cross(a, b)
    return (bc * r.x + ca * r.y + ab * r.z) / (a * bc).sum()
}

/// Something that can be averaged: one value, or several side by side.
private protocol Averageable: BitwiseCopyable, Sendable {
    static var zero: Self { get }
    static func + (a: Self, b: Self) -> Self
    static func / (a: Self, b: Float) -> Self
}
extension Float: Averageable {}
extension SIMD4<Float>: Averageable {}

private func boxAverage<T: Averageable>(_ values: [T], width: Int, height: Int, radius: Int) -> [T] {
    let across: [T] = parallelRows(height, width: width) { y, out in
        for x in 0..<width {
            let low = max(0, x - radius), high = min(width - 1, x + radius)
            var sum = T.zero
            for k in low...high { sum = sum + values[y * width + k] }
            out[x] = sum / Float(high - low + 1)
        }
    }
    return parallelRows(height, width: width) { y, out in
        let low = max(0, y - radius), high = min(height - 1, y + radius)
        for x in 0..<width {
            var sum = T.zero
            for k in low...high { sum = sum + across[k * width + x] }
            out[x] = sum / Float(high - low + 1)
        }
    }
}

extension FloatImage {
    /// A small version for comparing colors. Plain averages: sharper scaling filters overshoot next
    /// to bright details and invent dark spots.
    func averaged(width w: Int, height h: Int) -> PixelImage {
        var small = FloatImage(width: w, height: h, rgba: [Float](repeating: 0, count: w * h * 4))
        for (i, color) in reduced(width: w, height: h).enumerated() {
            for plane in 0..<3 { small.planes[plane].values[i] = color[plane] }
        }
        return PixelImage(small)
    }

    /// Averages down to a smaller size.
    func reduced(width w: Int, height h: Int) -> [SIMD3<Float>] {
        parallelRows(h, width: w) { row, out in
            let ys = (row * height / h)..<((row + 1) * height / h)
            for column in 0..<w {
                let xs = (column * width / w)..<((column + 1) * width / w)
                var sum = SIMD3<Float>.zero
                for y in ys { for x in xs {
                    let i = y * width + x
                    sum += SIMD3(planes[0].values[i], planes[1].values[i], planes[2].values[i])
                } }
                out[column] = sum / Float(ys.count * xs.count)
            }
        }
    }
}
