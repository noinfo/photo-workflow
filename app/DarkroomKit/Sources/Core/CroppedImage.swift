#if canImport(CoreImage)
import CoreImage

extension CIImage {
    /// The image, which starts at zero, mirrored, turned, straightened and cropped.
    public func cropped(_ crop: Crop) -> CIImage {
        guard crop != Crop() else { return self }
        let size = extent.size, photo = Double(size.width / size.height), isUpright = crop.turns.isMultiple(of: 2)
        let width = (Double(isUpright ? size.width : size.height) * crop.width).rounded()
        let height = (Double(isUpright ? size.height : size.width) * crop.height).rounded()
        // From the result back to the photo. Core Image counts y from the bottom.
        func place(_ x: Double, _ y: Double) -> CGPoint {
            let point = crop.photoPoint(CGPoint(x: x, y: 1 - y), photo: photo)
            return CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height)
        }
        let start = place(0, 0), right = place(1, 0), up = place(0, 1)
        let back = CGAffineTransform(
            a: (right.x - start.x) / width, b: (right.y - start.y) / width,
            c: (up.x - start.x) / height, d: (up.y - start.y) / height, tx: start.x, ty: start.y
        )
        // Endless first, or the outermost pixels would fade into black.
        return clampedToExtent().transformed(by: back.inverted()).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }
}
#endif
