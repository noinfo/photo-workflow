/// How much stronger detail is in the camera JPEG than in the matched RAW, in two sizes.
/// Measured on lightness only. It brings back sharpness, not color, and only roughly follows
/// the camera: its sharpening and DRO also depend on the content.
public struct DetailGain: Sendable {
    /// Edges and fine texture.
    public let fine: Float
    /// Local contrast over a few pixels.
    public let medium: Float

    /// Blur sizes in pixels, for a frame of 3000 pixels on the long edge.
    static let fineSigma: Float = 1.5, mediumSigma: Float = 10

    init(matched: Plane, jpeg: Plane) {
        let scale = Float(max(jpeg.width, jpeg.height)) / 3000
        func strengths(_ plane: Plane) -> (fine: Double, medium: Double) {
            let small = plane.blurred(sigma: Self.fineSigma * scale)
            let large = small.blurred(sigma: Self.mediumSigma * scale)
            func power(_ a: Plane, _ b: Plane) -> Double {
                var sum = 0.0
                for i in a.values.indices { sum += Double((a.values[i] - b.values[i]) * (a.values[i] - b.values[i])) }
                return sum
            }
            return (power(plane, small), power(small, large))
        }
        let m = strengths(matched), j = strengths(jpeg)
        // Never softens, and stops at triple so noise cannot blow up.
        func gain(_ jpeg: Double, _ matched: Double) -> Float {
            matched > 0 ? min(max(Float((jpeg / matched).squareRoot()), 1), 3) : 1
        }
        fine = gain(j.fine, m.fine)
        medium = gain(j.medium, m.medium)
    }

    /// Adds the missing detail to a matched image of any size.
    public func apply(to image: PixelImage) -> PixelImage {
        let scale = Float(max(image.width, image.height)) / 3000
        let luma = image.lumaPlane(applying: nil)
        let small = luma.blurred(sigma: Self.fineSigma * scale)
        let large = small.blurred(sigma: Self.mediumSigma * scale)
        var rgba = image.rgba
        for i in luma.values.indices {
            let change = (fine - 1) * (luma.values[i] - small.values[i])
                + (medium - 1) * (small.values[i] - large.values[i])
            for c in 0..<3 {
                let value = Float(rgba[i * 4 + c]) + change * 255
                rgba[i * 4 + c] = UInt8(min(max(value, 0), 255).rounded())
            }
        }
        return PixelImage(width: image.width, height: image.height, rgba: rgba)
    }
}

struct Plane {
    let width: Int
    let height: Int
    var values: [Float]

    /// Three box blurs, close to a Gaussian. Pixels past the edge repeat the edge.
    func blurred(sigma: Float) -> Plane {
        let radius = max(1, Int((((4 * sigma * sigma + 1).squareRoot() - 1) / 2).rounded()))
        var a = values, b = values
        for _ in 0..<3 {
            box(a, &b, count: width, step: 1, lines: height, lineStep: width, radius: radius)
            box(b, &a, count: height, step: width, lines: width, lineStep: 1, radius: radius)
        }
        return Plane(width: width, height: height, values: a)
    }

    private func box(
        _ input: [Float], _ output: inout [Float],
        count: Int, step: Int, lines: Int, lineStep: Int, radius: Int
    ) {
        let side = Float(2 * radius + 1)
        for line in 0..<lines {
            let start = line * lineStep
            func at(_ i: Int) -> Float { input[start + min(max(i, 0), count - 1) * step] }
            var sum: Float = 0
            for i in -radius...radius { sum += at(i) }
            for i in 0..<count {
                output[start + i * step] = sum / side
                sum += at(i + radius + 1) - at(i - radius)
            }
        }
    }
}

extension PixelImage {
    func lumaPlane(applying lut: LUT3D?) -> Plane {
        var values: [Float] = []
        values.reserveCapacity(width * height)
        for y in 0..<height { for x in 0..<width {
            let c = color(x, y)
            values.append(luma(lut?.apply(c) ?? c))
        } }
        return Plane(width: width, height: height, values: values)
    }
}
