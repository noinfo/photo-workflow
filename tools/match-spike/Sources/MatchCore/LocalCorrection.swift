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

    /// `shift` says where jpeg(x, y) is found in `matched`: at (x + dx, y + dy).
    public init(matched: FloatImage, jpeg: FloatImage, shift: (dx: Int, dy: Int) = (0, 0)) {
        precondition(matched.width == jpeg.width && matched.height == jpeg.height)
        let scale = min(1, Double(Self.mapEdge) / Double(max(matched.width, matched.height)))
        let w = max(1, Int((Double(matched.width) * scale).rounded()))
        let h = max(1, Int((Double(matched.height) * scale).rounded()))
        width = w
        height = h
        let guide = matched.reduced(width: w, height: h, dx: 0, dy: 0)
        let camera = jpeg.reduced(width: w, height: h, dx: -shift.dx, dy: -shift.dy)
        let count = w * h

        func average(_ value: (Int) -> Float) -> [Float] {
            boxAverage((0..<count).map(value), width: w, height: h, radius: Self.radius)
        }
        let mean = (0..<3).map { c in average { guide[$0][c] } }
        // Covariance of the guide: 00 01 02 11 12 22.
        let pairs = [(0, 0), (0, 1), (0, 2), (1, 1), (1, 2), (2, 2)]
        let products = pairs.map { a, b in average { guide[$0][a] * guide[$0][b] } }
        var result = [SIMD4<Float>](repeating: .zero, count: count * 3)
        for plane in 0..<3 {
            let target = average { camera[$0][plane] - guide[$0][plane] }
            let cross = (0..<3).map { c in average { (camera[$0][plane] - guide[$0][plane]) * guide[$0][c] } }
            var raw = [[Float]](repeating: [Float](repeating: 0, count: count), count: 4)
            for i in 0..<count {
                let m = SIMD3(mean[0][i], mean[1][i], mean[2][i])
                func cov(_ k: Int) -> Float { products[k][i] - m[pairs[k].0] * m[pairs[k].1] }
                let row0 = SIMD3(cov(0) + Self.calm, cov(1), cov(2))
                let row1 = SIMD3(cov(1), cov(3) + Self.calm, cov(4))
                let row2 = SIMD3(cov(2), cov(4), cov(5) + Self.calm)
                let right = SIMD3(cross[0][i], cross[1][i], cross[2][i]) - m * target[i]
                let a = solve(row0, row1, row2, right)
                raw[0][i] = a.x; raw[1][i] = a.y; raw[2][i] = a.z
                raw[3][i] = target[i] - (a * m).sum()
            }
            let smooth = raw.map { boxAverage($0, width: w, height: h, radius: Self.radius) }
            for i in 0..<count {
                result[i * 3 + plane] = SIMD4(smooth[0][i], smooth[1][i], smooth[2][i], smooth[3][i])
            }
        }
        coefficients = result
    }

    public func apply(to image: FloatImage) -> FloatImage {
        var out = image
        let stepX = Float(width) / Float(image.width), stepY = Float(height) / Float(image.height)
        for y in 0..<image.height {
            let v = min(max((Float(y) + 0.5) * stepY - 0.5, 0), Float(height - 1))
            let y0 = Int(v), y1 = min(y0 + 1, height - 1), fy = v - Float(y0)
            for x in 0..<image.width {
                let u = min(max((Float(x) + 0.5) * stepX - 0.5, 0), Float(width - 1))
                let x0 = Int(u), x1 = min(x0 + 1, width - 1), fx = u - Float(x0)
                let i = y * image.width + x
                let color = SIMD4(image.planes[0].values[i], image.planes[1].values[i], image.planes[2].values[i], 1)
                for plane in 0..<3 {
                    let a = coefficients[(y0 * width + x0) * 3 + plane], b = coefficients[(y0 * width + x1) * 3 + plane]
                    let c = coefficients[(y1 * width + x0) * 3 + plane], d = coefficients[(y1 * width + x1) * 3 + plane]
                    let top = a + (b - a) * fx, bottom = c + (d - c) * fx
                    out.planes[plane].values[i] += ((top + (bottom - top) * fy) * color).sum()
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

private func boxAverage(_ values: [Float], width: Int, height: Int, radius: Int) -> [Float] {
    func pass(_ input: [Float], count: Int, step: Int, lines: Int, lineStep: Int) -> [Float] {
        var output = input
        for line in 0..<lines {
            let start = line * lineStep
            for i in 0..<count {
                let low = max(0, i - radius), high = min(count - 1, i + radius)
                var sum: Float = 0
                for k in low...high { sum += input[start + k * step] }
                output[start + i * step] = sum / Float(high - low + 1)
            }
        }
        return output
    }
    return pass(
        pass(values, count: width, step: 1, lines: height, lineStep: width),
        count: height, step: width, lines: width, lineStep: 1
    )
}

extension FloatImage {
    /// A small version for comparing colors. Plain averages: sharper scaling filters overshoot next
    /// to bright details and invent dark spots.
    func averaged(width w: Int, height h: Int, dx: Int = 0, dy: Int = 0) -> PixelImage {
        var small = FloatImage(width: w, height: h, rgba: [Float](repeating: 0, count: w * h * 4))
        for (i, color) in reduced(width: w, height: h, dx: dx, dy: dy).enumerated() {
            for plane in 0..<3 { small.planes[plane].values[i] = color[plane] }
        }
        return PixelImage(width: w, height: h, rgba: small.rgba.map { UInt8(($0 * 255).rounded()) })
    }

    /// Averages down to a smaller size, reading from (x + dx, y + dy). Past the edge, the edge repeats.
    func reduced(width w: Int, height h: Int, dx: Int, dy: Int) -> [SIMD3<Float>] {
        var out = [SIMD3<Float>](repeating: .zero, count: w * h)
        for row in 0..<h { for column in 0..<w {
            let ys = (row * height / h)..<((row + 1) * height / h), xs = (column * width / w)..<((column + 1) * width / w)
            var sum = SIMD3<Float>.zero
            for y in ys { for x in xs {
                let i = min(max(y + dy, 0), height - 1) * width + min(max(x + dx, 0), width - 1)
                sum += SIMD3(planes[0].values[i], planes[1].values[i], planes[2].values[i])
            } }
            out[row * w + column] = sum / Float(ys.count * xs.count)
        } }
        return out
    }
}
