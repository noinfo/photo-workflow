#if canImport(CoreGraphics)
import CoreGraphics
import CoreImage

extension Crop {
    /// The size of the result in pixels, and where each of its points is in a photo of this size. `part` of the result
    /// goes from 0 to 1, from the top left. Both images count y from the bottom.
    fileprivate func placed(
        _ size: CGSize, part: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), largestWidth: Double = .infinity
    ) -> (size: CGSize, back: CGAffineTransform) {
        let photo = Double(size.width / size.height), isUpright = turns.isMultiple(of: 2)
        let fullWidth = Double(isUpright ? size.width : size.height) * width * Double(part.width)
        let fullHeight = Double(isUpright ? size.height : size.width) * height * Double(part.height)
        let scale = min(1, largestWidth / fullWidth)
        let new = CGSize(width: max(1, (fullWidth * scale).rounded()), height: max(1, (fullHeight * scale).rounded()))
        func place(_ x: Double, _ y: Double) -> CGPoint {
            let spot = CGPoint(x: Double(part.minX) + x * Double(part.width), y: Double(part.minY) + (1 - y) * Double(part.height))
            let point = photoPoint(spot, photo: photo)
            return CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height)
        }
        let start = place(0, 0), right = place(1, 0), up = place(0, 1)
        return (new, CGAffineTransform(
            a: (right.x - start.x) / new.width, b: (right.y - start.y) / new.width,
            c: (up.x - start.x) / new.height, d: (up.y - start.y) / new.height, tx: start.x, ty: start.y
        ))
    }
}

extension CIImage {
    /// Only a part of the cropped photo, and not larger than it is needed. For an image that starts at zero.
    public func part(_ part: CGRect, of crop: Crop, largestWidth: Double) -> CIImage {
        let (new, back) = crop.placed(extent.size, part: part, largestWidth: largestWidth)
        // Endless first, or the outermost pixels would fade into black.
        return clampedToExtent().transformed(by: back.inverted(), highQualityDownsample: true)
            .cropped(to: CGRect(origin: .zero, size: new))
    }
}

extension CGImage {
    /// The image mirrored, turned, straightened and cropped. Nil if there is no memory left for it.
    /// `quality` only matters with straightening.
    public func cropped(_ crop: Crop, quality: CGInterpolationQuality = .high) -> CGImage? {
        guard crop != Crop() else { return self }
        let size = CGSize(width: width, height: height), (new, back) = crop.placed(size)
        let space = colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: Int(new.width), height: Int(new.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.concatenate(back.inverted())
        // Without straightening, pixels only move.
        context.interpolationQuality = .none
        let whole = CGRect(origin: .zero, size: size)
        // Slightly larger underneath, or a corner that touches the border would fade into black.
        if crop.angle != 0 {
            context.draw(self, in: whole.insetBy(dx: -2, dy: -2))
            context.interpolationQuality = quality
        }
        context.draw(self, in: whole)
        return context.makeImage()
    }
}
#endif
