/// Where each point of the JPEG is found in the RAW: a shift plus a radial stretch.
///
/// The camera straightens lens distortion in its JPEG. Apple's decoder does not do so for every
/// lens, and then the two show different things toward the edges. Coordinates are measured from
/// the center, in units of half the long edge, so one alignment works at every size.
public struct Alignment: Sendable {
    /// Shift x, shift y, and stretch by 1, r², r⁴.
    var terms: [Double] = [0, 0, 0, 0, 0]
    /// Average correlation of the matched blocks, 1 is perfect, 0 if nothing could be compared.
    public internal(set) var score = 0.0

    func offset(_ u: SIMD2<Double>) -> SIMD2<Double> {
        let r2 = (u * u).sum()
        return SIMD2(terms[0], terms[1]) + u * (terms[2] + r2 * (terms[3] + r2 * terms[4]))
    }

    /// Largest displacement in the frame, as a fraction of the long edge.
    public func largestOffset(width: Int, height: Int) -> Double {
        let long = Double(max(width, height)), x = Double(width) / long, y = Double(height) / long
        let points = [SIMD2(x, y), SIMD2(-x, y), SIMD2(x, -y), SIMD2(-x, -y), SIMD2(x, 0), SIMD2(-x, 0), SIMD2(0, y), SIMD2(0, -y)]
        return points.map { let d = offset($0); return (d * d).sum().squareRoot() }.max()! / 2
    }

    init() {}

    /// Coarse to fine: match blocks of texture, fit the five terms, repeat at a larger size.
    public init(raw: PixelImage, jpeg: PixelImage) {
        let long = max(jpeg.width, jpeg.height)
        // Long edge, block size, search range. The first level finds up to 5% of the long edge.
        for (edge, block, range) in [(300, 28, 15), (1200, 64, 5), (3000, 64, 3)] {
            let scale = min(1, Double(edge) / Double(long))
            let w = Int((Double(jpeg.width) * scale).rounded()), h = Int((Double(jpeg.height) * scale).rounded())
            guard min(w, h) >= 2 * (block + 2 * range) else { continue }
            let camera = jpeg.texture(width: w, height: h)
            let moved = warped(raw.texture(width: w, height: h))
            var points: [(u: SIMD2<Double>, offset: SIMD2<Double>, score: Double)] = []
            let half = Double(max(w, h)) / 2, columns = 14, rows = max(2, 14 * h / w)
            for row in 0..<rows { for column in 0..<columns {
                let x = range + (w - 2 * range - block) * column / (columns - 1)
                let y = range + (h - 2 * range - block) * row / (rows - 1)
                let u = (SIMD2(Double(x), Double(y)) + Double(block) / 2 - SIMD2(Double(w), Double(h)) / 2) / half
                // Past the end of the RAW only its repeated edge is left, which misleads the search.
                let source = u + offset(u), reach = Double(block) / 2 / half
                guard abs(source.x) + reach <= Double(w) / 2 / half, abs(source.y) + reach <= Double(h) / 2 / half,
                      let found = bestOffset(of: camera, in: moved, x: x, y: y, block: block, range: range)
                else { continue }
                points.append((u, offset(u) + found.offset / half, found.score))
            } }
            guard points.count >= 12 else { continue }
            fit(points, tolerance: 1 / half)
            score = points.map { $0.score }.reduce(0, +) / Double(points.count)
            if edge >= long { break }
        }
    }

    /// Weighted least squares, repeated so that wrong block matches lose their say.
    private mutating func fit(_ points: [(u: SIMD2<Double>, offset: SIMD2<Double>, score: Double)], tolerance: Double) {
        var weights = points.map { $0.score }
        for _ in 0..<8 {
            var m = Array(repeating: [Double](repeating: 0, count: 6), count: 5)
            for (p, w) in zip(points, weights) {
                let r2 = (p.u * p.u).sum()
                for axis in 0..<2 {
                    let u = p.u[axis]
                    let row = [axis == 0 ? 1 : 0, axis == 1 ? 1 : 0, u, u * r2, u * r2 * r2, p.offset[axis]]
                    for a in 0..<5 { for b in 0..<6 { m[a][b] += w * row[a] * row[b] } }
                }
            }
            // Just enough to keep the stretch calm when all blocks sit in one part of the frame.
            for a in 0..<5 { m[a][a] += 1e-6 * Double(points.count) }
            for p in 0..<5 {
                let pivot = m[p][p]
                for k in 0..<6 { m[p][k] /= pivot }
                for a in 0..<5 where a != p {
                    let factor = m[a][p]
                    for k in 0..<6 { m[a][k] -= factor * m[p][k] }
                }
            }
            terms = m.map { $0[5] }
            weights = points.map { p in
                let d = (offset(p.u) - p.offset) / tolerance
                return p.score / (1 + (d * d).sum())
            }
        }
    }

    /// Moves the RAW so that it lies on the JPEG.
    func warped(_ plane: Plane) -> Plane {
        let w = plane.width, h = plane.height
        guard largestOffset(width: w, height: h) * Double(max(w, h)) > 0.25 else { return plane }
        var out = plane
        let half = Double(max(w, h)) / 2, centerX = Double(w - 1) / 2, centerY = Double(h - 1) / 2
        // Catmull-Rom, which keeps more sharpness than a linear blend.
        func weights(_ t: Float) -> SIMD4<Float> {
            let t2 = t * t, t3 = t2 * t
            return SIMD4(-t3 + 2 * t2 - t, 3 * t3 - 5 * t2 + 2, -3 * t3 + 4 * t2 + t, t3 - t2) / 2
        }
        plane.values.withUnsafeBufferPointer { input in
            out.values.withUnsafeMutableBufferPointer { output in
                for y in 0..<h { for x in 0..<w {
                    let u = SIMD2(Double(x) - centerX, Double(y) - centerY) / half
                    let d = offset(u) * half
                    let px = Double(x) + d.x, py = Double(y) + d.y
                    let fx = px.rounded(.down), fy = py.rounded(.down)
                    let wx = weights(Float(px - fx)), wy = weights(Float(py - fy))
                    var sum: Float = 0
                    for j in 0..<4 {
                        let row = min(max(Int(fy) + j - 1, 0), h - 1) * w
                        var line = SIMD4<Float>.zero
                        for i in 0..<4 { line[i] = input[row + min(max(Int(fx) + i - 1, 0), w - 1)] }
                        sum += (line * wx).sum() * wy[j]
                    }
                    output[y * w + x] = sum
                } }
            }
        }
        return out
    }

    public func warped(_ image: FloatImage) -> FloatImage {
        var out = image
        for i in 0..<3 { out.planes[i] = warped(image.planes[i]) }
        return out
    }

    func warped(_ image: PixelImage) -> PixelImage {
        guard largestOffset(width: image.width, height: image.height) * Double(max(image.width, image.height)) > 0.25 else {
            return image
        }
        return PixelImage(warped(FloatImage(image)))
    }
}

/// Finds a block of the JPEG in the RAW, to a fraction of a pixel. Nil without clear texture.
private func bestOffset(
    of camera: Plane, in raw: Plane, x: Int, y: Int, block: Int, range: Int
) -> (offset: SIMD2<Double>, score: Double)? {
    let side = 2 * range + 1
    var scores = [Float](repeating: 0, count: side * side)
    var power: Float = 0
    for j in 0..<block { for i in 0..<block {
        let v = camera.values[(y + j) * camera.width + x + i]
        power += v * v
    } }
    // Less than about one 8-bit level of texture is only noise.
    guard power / Float(block * block) > 1.5e-5 else { return nil }
    camera.values.withUnsafeBufferPointer { a in raw.values.withUnsafeBufferPointer { b in
        for dy in -range...range { for dx in -range...range {
            var dot: Float = 0, other: Float = 0
            for j in 0..<block {
                let p = (y + j) * camera.width + x, q = (y + j + dy) * raw.width + x + dx
                for i in 0..<block {
                    dot += a[p + i] * b[q + i]
                    other += b[q + i] * b[q + i]
                }
            }
            scores[(dy + range) * side + dx + range] = other > 0 ? dot / (power * other).squareRoot() : 0
        } }
    } }
    let best = scores.indices.max { scores[$0] < scores[$1] }!
    let column = best % side, row = best / side
    guard scores[best] > 0.6, (1..<(side - 1)).contains(column), (1..<(side - 1)).contains(row) else { return nil }
    func peak(_ low: Float, _ mid: Float, _ high: Float) -> Double {
        let curve = low - 2 * mid + high
        return curve < 0 ? Double((low - high) / (2 * curve)) : 0
    }
    let subX = peak(scores[best - 1], scores[best], scores[best + 1])
    let subY = peak(scores[best - side], scores[best], scores[best + side])
    return (SIMD2(Double(column - range) + subX, Double(row - range) + subY), Double(scores[best]))
}

extension PixelImage {
    /// Lightness without its slow changes, scaled down: only what blocks can be recognized by.
    func texture(width w: Int, height h: Int) -> Plane {
        var small = Plane(width: w, height: h, values: [Float](repeating: 0, count: w * h))
        for row in 0..<h { for column in 0..<w {
            let ys = (row * height / h)..<((row + 1) * height / h), xs = (column * width / w)..<((column + 1) * width / w)
            var sum: Float = 0
            for y in ys { for x in xs { sum += luma(color(x, y)) } }
            small.values[row * w + column] = sum / Float(ys.count * xs.count)
        } }
        let slow = small.smoothed(step: 1).smoothed(step: 2).smoothed(step: 4)
        for i in small.values.indices { small.values[i] -= slow.values[i] }
        return small
    }

    init(_ image: FloatImage) {
        self.init(width: image.width, height: image.height, rgba: image.rgba.map { UInt8(($0 * 255).rounded()) })
    }
}

extension FloatImage {
    init(_ image: PixelImage) {
        self.init(width: image.width, height: image.height, rgba: image.rgba.map { Float($0) / 255 })
    }
}
