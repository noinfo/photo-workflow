import Foundation

/// Encoded sRGB (0...1) to CIE Lab, D65.
public func labFromSRGB(_ c: SIMD3<Float>) -> SIMD3<Double> {
    func linear(_ v: Float) -> Double {
        let v = Double(v)
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    func f(_ t: Double) -> Double {
        t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116
    }
    let r = linear(c.x), g = linear(c.y), b = linear(c.z)
    let x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
    let y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
    let z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
    return SIMD3(116 * y - 16, 500 * (x - y), 200 * (y - z))
}

/// CIEDE2000 (Sharma, Wu, Dalal 2005), all weights 1.
public func deltaE00(_ p: SIMD3<Double>, _ q: SIMD3<Double>) -> Double {
    let rad = Double.pi / 180
    let pow25to7 = 6103515625.0
    let meanC = (hypot(p.y, p.z) + hypot(q.y, q.z)) / 2
    let meanC7 = pow(meanC, 7)
    let g = 0.5 * (1 - sqrt(meanC7 / (meanC7 + pow25to7)))
    let a1 = p.y * (1 + g), a2 = q.y * (1 + g)
    let c1 = hypot(a1, p.z), c2 = hypot(a2, q.z)

    func hue(_ a: Double, _ b: Double) -> Double {
        if a == 0 && b == 0 { return 0 }
        let h = atan2(b, a) / rad
        return h < 0 ? h + 360 : h
    }
    let h1 = hue(a1, p.z), h2 = hue(a2, q.z)
    let achromatic = c1 * c2 == 0

    var dh = achromatic ? 0 : h2 - h1
    if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
    let dL = q.x - p.x
    let dC = c2 - c1
    let dH = 2 * sqrt(c1 * c2) * sin(dh / 2 * rad)

    let l = (p.x + q.x) / 2
    let c = (c1 + c2) / 2
    var h = h1 + h2
    if !achromatic {
        if abs(h1 - h2) > 180 { h += h < 360 ? 360 : -360 }
        h /= 2
    }

    let t = 1 - 0.17 * cos((h - 30) * rad) + 0.24 * cos(2 * h * rad)
        + 0.32 * cos((3 * h + 6) * rad) - 0.20 * cos((4 * h - 63) * rad)
    let l50 = (l - 50) * (l - 50)
    let sL = 1 + 0.015 * l50 / sqrt(20 + l50)
    let sC = 1 + 0.045 * c
    let sH = 1 + 0.015 * c * t
    let c7 = pow(c, 7)
    let rT = -2 * sqrt(c7 / (c7 + pow25to7)) * sin(60 * exp(-pow((h - 275) / 25, 2)) * rad)

    let tL = dL / sL, tC = dC / sC, tH = dH / sH
    return sqrt(tL * tL + tC * tC + tH * tH + rT * tC * tH)
}
