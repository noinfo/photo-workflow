/// A cube of encoded output colors. Red varies fastest, as Core Image expects.
public struct LUT3D: Sendable {
    public let size: Int
    public var values: [SIMD3<Float>]

    func index(_ r: Int, _ g: Int, _ b: Int) -> Int { r + size * (g + size * b) }

    /// Trilinear lookup.
    public func apply(_ color: SIMD3<Float>) -> SIMD3<Float> {
        let p = color.clamped(lowerBound: .zero, upperBound: .one) * Float(size - 1)
        let r = min(Int(p.x), size - 2), g = min(Int(p.y), size - 2), b = min(Int(p.z), size - 2)
        let f = p - SIMD3(Float(r), Float(g), Float(b))
        func alongRed(_ g: Int, _ b: Int) -> SIMD3<Float> {
            let i = index(r, g, b)
            return values[i] + (values[i + 1] - values[i]) * f.x
        }
        let low = alongRed(g, b), lowG = alongRed(g + 1, b)
        let high = alongRed(g, b + 1), highG = alongRed(g + 1, b + 1)
        let front = low + (lowG - low) * f.y
        let back = high + (highG - high) * f.y
        return front + (back - front) * f.z
    }
}

/// Fits a cube to weighted color pairs: a global affine transform first, then the leftover
/// error per cell. Every cell is also pulled toward the average of its neighbors, however many
/// samples it has. A jagged cube would turn invisible noise into blotches, because similar
/// pixels would land in cells with different colors. Cells far from any sample end up at the
/// affine result, so black-and-white looks stay neutral there too.
/// Returns the cube and the fraction of cells that had samples of their own.
public func fitLUT(
    raw: [SIMD3<Float>], jpeg: [SIMD3<Float>], weights: [Float], size: Int = 33, sweeps: Int = 60
) -> (lut: LUT3D, coverage: Double) {
    precondition(raw.count == jpeg.count && raw.count == weights.count && !raw.isEmpty)
    let affine = fitAffine(raw: raw, jpeg: jpeg, weights: weights)
    var lut = LUT3D(size: size, values: Array(repeating: .zero, count: size * size * size))
    var sums = lut.values
    var totals = [Float](repeating: 0, count: sums.count)
    var sampled = [Bool](repeating: false, count: sums.count)
    let scale = Float(size - 1)

    for (k, color) in raw.enumerated() {
        let p = color * scale
        let r = min(Int(p.x), size - 2), g = min(Int(p.y), size - 2), b = min(Int(p.z), size - 2)
        let f = p - SIMD3(Float(r), Float(g), Float(b))
        let error = jpeg[k] - affine(color)
        sampled[lut.index(Int(p.x.rounded()), Int(p.y.rounded()), Int(p.z.rounded()))] = true
        // Shared between the eight surrounding cells, the way the lookup reads them back.
        for corner in 0..<8 {
            let dr = corner & 1, dg = corner >> 1 & 1, db = corner >> 2
            let wr = dr == 1 ? f.x : 1 - f.x, wg = dg == 1 ? f.y : 1 - f.y, wb = db == 1 ? f.z : 1 - f.z
            let w = wr * wg * wb * weights[k]
            let i = lut.index(r + dr, g + dg, b + db)
            sums[i] += error * w
            totals[i] += w
        }
    }

    let occupied = totals.count { $0 > 0 }
    let typical = totals.reduce(0, +) / Float(occupied)
    // Neighbors count as much as a typical cell, and no cell counts more than twice that.
    let pull = typical, cap = 2 * typical, towardAffine = 0.01 * typical
    for i in totals.indices where totals[i] > cap {
        sums[i] *= cap / totals[i]
        totals[i] = cap
    }
    var residual = [SIMD3<Float>](repeating: .zero, count: sums.count)
    let plane = size * size
    for _ in 0..<sweeps {
        for b in 0..<size { for g in 0..<size { for r in 0..<size {
            let i = lut.index(r, g, b)
            var around = SIMD3<Float>.zero, n: Float = 0
            if r > 0 { around += residual[i - 1]; n += 1 }
            if r < size - 1 { around += residual[i + 1]; n += 1 }
            if g > 0 { around += residual[i - size]; n += 1 }
            if g < size - 1 { around += residual[i + size]; n += 1 }
            if b > 0 { around += residual[i - plane]; n += 1 }
            if b < size - 1 { around += residual[i + plane]; n += 1 }
            residual[i] = (sums[i] + around * (pull / n)) / (totals[i] + pull + towardAffine)
        } } }
    }

    for b in 0..<size { for g in 0..<size { for r in 0..<size {
        let i = lut.index(r, g, b)
        let node = SIMD3(Float(r), Float(g), Float(b)) / scale
        lut.values[i] = (affine(node) + residual[i]).clamped(lowerBound: .zero, upperBound: .one)
    } } }
    return (lut, Double(sampled.count { $0 }) / Double(sampled.count))
}

/// Least squares for jpeg = M * (r, g, b, 1), pulled very slightly toward identity
/// so that scenes with few colors still have a unique answer.
private func fitAffine(
    raw: [SIMD3<Float>], jpeg: [SIMD3<Float>], weights: [Float]
) -> (SIMD3<Float>) -> SIMD3<Float> {
    // Rows of the augmented system [XtX | XtY]: 4 unknowns, 3 output channels.
    var m = Array(repeating: [Double](repeating: 0, count: 7), count: 4)
    for (k, r) in raw.enumerated() {
        let w = Double(weights[k]), j = jpeg[k]
        let x = [Double(r.x), Double(r.y), Double(r.z), 1]
        for a in 0..<4 {
            for b in 0..<4 { m[a][b] += w * x[a] * x[b] }
            for c in 0..<3 { m[a][4 + c] += w * x[a] * Double(j[c]) }
        }
    }
    let ridge = 1e-4 * m[3][3]  // m[3][3] is the total weight
    for a in 0..<4 {
        m[a][a] += ridge
        if a < 3 { m[a][4 + a] += ridge }
    }
    // Gauss-Jordan; the ridge keeps every pivot positive.
    for p in 0..<4 {
        let pivot = m[p][p]
        for k in 0..<7 { m[p][k] /= pivot }
        for a in 0..<4 where a != p {
            let factor = m[a][p]
            for k in 0..<7 { m[a][k] -= factor * m[p][k] }
        }
    }
    let columns = m.map { SIMD3(Float($0[4]), Float($0[5]), Float($0[6])) }
    return { c in columns[0] * c.x + columns[1] * c.y + columns[2] * c.z + columns[3] }
}
