/// The warmth and tint, both from -100 to 100 in whole steps, for which `cast` gets closest to zero.
///
/// Tried out on the finished photo instead of calculated from the RAW, because the camera's look on top has a
/// color of its own. `cast` is how far a spot is from gray, toward red and toward blue, or nil if it is burned out.
func neutralBalance(
    from start: SIMD2<Double>, cast: (SIMD2<Double>) throws -> SIMD2<Double>?
) rethrows -> (place: SIMD2<Double>, cast: Double)? {
    guard let first = try cast(start) else { return nil }
    var best = try refined(start, first, cast)
    if best.cast > neutralEnough {
        // Far from gray a look can be so flat that the way does not show. So look around on the whole range.
        var nearest: (place: SIMD2<Double>, value: SIMD2<Double>)?
        for warmth in stride(from: -100.0, through: 100, by: 20) { for tint in [-50.0, 0, 50] {
            let place = SIMD2(warmth, tint)
            guard let value = try cast(place), length(value) < nearest.map({ length($0.value) }) ?? .infinity else { continue }
            nearest = (place, value)
        } }
        if let nearest {
            let other = try refined(nearest.place, nearest.value, cast)
            if other.cast < best.cast { best = other }
        }
    }
    return (best.place.rounded(.toNearestOrAwayFromZero), best.cast)
}

/// About two steps of 8 bits, which nobody sees.
let neutralEnough = 0.01

private func length(_ value: SIMD2<Double>) -> Double { (value * value).sum().squareRoot() }

/// Newton's method: a small move of each slider shows where to go. It settles after three or four rounds.
private func refined(
    _ start: SIMD2<Double>, _ value: SIMD2<Double>, _ cast: (SIMD2<Double>) throws -> SIMD2<Double>?
) rethrows -> (place: SIMD2<Double>, cast: Double) {
    let limit = SIMD2(repeating: 100.0)
    var place = start, now = value
    for _ in 0..<6 where length(now) > 0.001 {
        let step = SIMD2(place.x > 0 ? -5.0 : 5, place.y > 0 ? -5.0 : 5)
        guard let warmer = try cast(place + SIMD2(step.x, 0)), let tinted = try cast(place + SIMD2(0, step.y)) else { break }
        let byWarmth = (warmer - now) / step.x, byTint = (tinted - now) / step.y
        let determinant = byWarmth.x * byTint.y - byTint.x * byWarmth.y
        // A spot that is black does not react.
        guard abs(determinant) > 1e-10 else { break }
        var move = SIMD2(byTint.x * now.y - byTint.y * now.x, byWarmth.y * now.x - byWarmth.x * now.y) / determinant
        move.clamp(lowerBound: -limit / 2, upperBound: limit / 2)
        // A move that makes it worse went too far.
        var isBetter = false
        for _ in 0..<4 where !isBetter {
            let next = (place + move).clamped(lowerBound: -limit, upperBound: limit)
            if let value = try cast(next), length(value) < length(now) { (place, now, isBetter) = (next, value, true) }
            move /= 2
        }
        if !isBetter { break }
    }
    return (place, length(now))
}
