#if canImport(CoreGraphics)
import CoreGraphics

extension CGImage {
    /// The image mirrored, turned, straightened and cropped. Nil if there is no memory left for it.
    ///
    /// Not with Core Image: on iPadOS 27.2 the app crashed while it developed a photo, as soon as Core Image was used
    /// for the crop as well.
    public func cropped(_ crop: Crop) -> CGImage? {
        guard crop != Crop() else { return self }
        let size = CGSize(width: width, height: height), photo = Double(width) / Double(height)
        let isUpright = crop.turns.isMultiple(of: 2)
        let newWidth = max(1, (Double(isUpright ? width : height) * crop.width).rounded())
        let newHeight = max(1, (Double(isUpright ? height : width) * crop.height).rounded())
        // From the result back to the photo. Core Graphics counts y from the bottom.
        func place(_ x: Double, _ y: Double) -> CGPoint {
            let point = crop.photoPoint(CGPoint(x: x, y: 1 - y), photo: photo)
            return CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height)
        }
        let start = place(0, 0), right = place(1, 0), up = place(0, 1)
        let back = CGAffineTransform(
            a: (right.x - start.x) / newWidth, b: (right.y - start.y) / newWidth,
            c: (up.x - start.x) / newHeight, d: (up.y - start.y) / newHeight, tx: start.x, ty: start.y
        )
        let space = colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: Int(newWidth), height: Int(newHeight), bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.concatenate(back.inverted())
        // Without straightening, pixels only move.
        context.interpolationQuality = crop.angle == 0 ? .none : .high
        let whole = CGRect(origin: .zero, size: size)
        // Slightly larger underneath, or a corner that touches the border would fade into black.
        if crop.angle != 0 { context.draw(self, in: whole.insetBy(dx: -2, dy: -2)) }
        context.draw(self, in: whole)
        return context.makeImage()
    }
}
#endif
