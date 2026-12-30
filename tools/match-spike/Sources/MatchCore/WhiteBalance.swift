/// The warmth and tint, both from -100 to 100 in whole steps, for which `cast` gets closest to zero.
///
/// Tried out on the finished photo instead of calculated from the RAW, because the camera's look on top has a
/// color of its own. `cast` is how far a spot is from gray, toward red and toward blue.
func neutralBalance(from start: SIMD2<Double>, cast: (SIMD2<Double>) throws -> SIMD2<Double>) rethrows -> SIMD2<Double> {
    let limit = SIMD2(repeating: 100.0)
    func size(_ value: SIMD2<Double>) -> Double { (value * value).sum() }
    var place = start, now = try cast(start), best = (place: start, size: size(now))
    // Newton's method: a small move of each slider shows where to go. It settles after three or four rounds.
    for _ in 0..<6 where size(now) > 1e-6 {
        let step = SIMD2(place.x > 0 ? -5.0 : 5, place.y > 0 ? -5.0 : 5)
        let byWarmth = try (cast(place + SIMD2(step.x, 0)) - now) / step.x
        let byTint = try (cast(place + SIMD2(0, step.y)) - now) / step.y
        let determinant = byWarmth.x * byTint.y - byTint.x * byWarmth.y
        // A spot that is burned out or black does not react.
        guard abs(determinant) > 1e-10 else { break }
        let move = SIMD2(byTint.x * now.y - byTint.y * now.x, byWarmth.y * now.x - byWarmth.x * now.y) / determinant
        place = (place + move.clamped(lowerBound: -limit / 2, upperBound: limit / 2)).clamped(lowerBound: -limit, upperBound: limit)
        now = try cast(place)
        if size(now) < best.size { best = (place, size(now)) }
    }
    return best.place.rounded(.toNearestOrAwayFromZero)
}
