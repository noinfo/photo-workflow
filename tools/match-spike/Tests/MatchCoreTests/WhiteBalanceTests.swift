import Foundation
import Testing
@testable import MatchCore

@Test func findsTheNeutralBalance() {
    // Curved, and each slider also moves the other color, as in a real photo.
    func cast(_ place: SIMD2<Double>) -> SIMD2<Double> {
        let u = (place - SIMD2(34, -21)) / 100
        return SIMD2(0.3 * u.x + 0.1 * u.y + 0.05 * u.x * u.x, -0.4 * u.x + 0.12 * u.y - 0.05 * u.x * u.y)
    }
    for start in [SIMD2(0.0, 0), SIMD2(-100, 100), SIMD2(80, -80)] {
        #expect(neutralBalance(from: start, cast: cast)?.place == SIMD2(34, -21))
    }
}

@Test func leavesASpotWithoutColorAlone() {
    #expect(neutralBalance(from: SIMD2(12, 3)) { _ in SIMD2(0.1, 0.1) }?.place == SIMD2(12, 3))
    #expect(neutralBalance(from: SIMD2(12, 3)) { _ in .zero }?.place == SIMD2(12, 3))
}

@Test func staysOnTheSliders() {
    let far = neutralBalance(from: .zero) { SIMD2(0.001 * $0.x - 0.5, 0.001 * $0.y + 0.5) }
    #expect(far?.place == SIMD2(100, -100))
}

/// On an iPad the search worked from an edited photo, but not from an unedited one in the same warm light.
@Test func findsTheBalanceWhereALookIsFlat() {
    func cast(_ place: SIMD2<Double>) -> SIMD2<Double>? {
        let u = (place - SIMD2(-61, -8)) / 100
        return SIMD2(0.3 * tanh(8 * (u.x + 0.2 * u.y)), 0.2 * tanh(6 * (u.y - 0.5 * u.x)))
    }
    for start in [SIMD2(0.0, 0), SIMD2(-55, -9), SIMD2(90, 60)] {
        #expect(neutralBalance(from: start, cast: cast)?.place == SIMD2(-61, -8))
    }
}
