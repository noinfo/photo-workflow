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

/// Fits a cube to weighted color pairs: a global affine transform first, then the average
/// leftover error per cell, spread into neighboring empty cells. Cells far from any
/// sample keep the affine result, so black-and-white looks stay neutral there too.
/// Returns the cube and the fraction of cells that had samples of their own.
public func fitLUT(
    raw: [SIMD3<Float>], jpeg: [SIMD3<Float>], weights: [Float], size: Int = 33, fillRounds: Int = 8
) -> (lut: LUT3D, coverage: Double) {
    precondition(raw.count == jpeg.count && raw.count == weights.count && !raw.isEmpty)
    let affine = fitAffine(raw: raw, jpeg: jpeg, weights: weights)
    var lut = LUT3D(size: size, values: Array(repeating: .zero, count: size * size * size))
    var residual = lut.values
    var totals = [Float](repeating: 0, count: residual.count)
    let scale = Float(size - 1)

    for (k, r) in raw.enumerated() {
        let n = (r * scale).rounded(.toNearestOrAwayFromZero)
        let i = lut.index(Int(n.x), Int(n.y), Int(n.z))
        residual[i] += (jpeg[k] - affine(r)) * weights[k]
        totals[i] += weights[k]
    }
    var known = totals.map { $0 > 0 }
    for i in residual.indices where known[i] { residual[i] /= totals[i] }
    let coverage = Double(known.count { $0 }) / Double(known.count)

    for _ in 0..<fillRounds {
        let before = residual, wasKnown = known
        for b in 0..<size { for g in 0..<size { for r in 0..<size {
            let i = lut.index(r, g, b)
            if wasKnown[i] { continue }
            var sum = SIMD3<Float>.zero, n: Float = 0
            for bb in max(0, b - 1)...min(size - 1, b + 1) {
                for gg in max(0, g - 1)...min(size - 1, g + 1) {
                    for rr in max(0, r - 1)...min(size - 1, r + 1) {
                        let k = lut.index(rr, gg, bb)
                        if wasKnown[k] { sum += before[k]; n += 1 }
                    }
                }
            }
            if n > 0 { residual[i] = sum / n; known[i] = true }
        } } }
    }

    for b in 0..<size { for g in 0..<size { for r in 0..<size {
        let i = lut.index(r, g, b)
        let node = SIMD3(Float(r), Float(g), Float(b)) / scale
        lut.values[i] = (affine(node) + residual[i]).clamped(lowerBound: .zero, upperBound: .one)
    } } }
    return (lut, coverage)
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
