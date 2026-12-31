import Foundation

/// How a photo is mirrored, turned, straightened and cropped, in this order. All zero is the whole photo.
///
/// The insets are parts of the width and height of the turned photo. Straightening turns the photo around its
/// center behind them, so an inset of zero only stays inside the photo while `angle` is zero.
public struct Crop: Hashable, Sendable {
    public var left = 0.0, top = 0.0, right = 0.0, bottom = 0.0
    /// Clockwise, in degrees from -15 to 15.
    public var angle = 0.0
    /// Clockwise quarter turns, from 0 to 3.
    public var turns = 0
    public var isMirrored = false

    public init(
        left: Double = 0, top: Double = 0, right: Double = 0, bottom: Double = 0,
        angle: Double = 0, turns: Int = 0, isMirrored: Bool = false
    ) {
        (self.left, self.top, self.right, self.bottom) = (left, top, right, bottom)
        (self.angle, self.turns, self.isMirrored) = (angle, turns, isMirrored)
    }

    /// In the order of the database columns.
    var values: [Double] { [left, top, right, bottom, angle, Double(turns), isMirrored ? 1 : 0] }

    public var width: Double { 1 - left - right }
    public var height: Double { 1 - top - bottom }

    /// Width divided by height of the turned photo. `photo` is that of the photo itself, here and below.
    public func turnedAspect(photo: Double) -> Double { turns.isMultiple(of: 2) ? photo : 1 / photo }

    /// Width divided by height of the result.
    public func aspect(photo: Double) -> Double { turnedAspect(photo: photo) * width / height }

    /// Where a point of the result is in the photo. Both go from 0 to 1, from the top left.
    public func photoPoint(_ point: CGPoint, photo: Double) -> CGPoint {
        var (u, v) = turnedPoint(Double(point.x), Double(point.y), photo: photo)
        for _ in 0..<turns { (u, v) = (v, 1 - u) }
        return CGPoint(x: isMirrored ? 1 - u : u, y: v)
    }

    /// The same in the turned photo.
    private func turnedPoint(_ x: Double, _ y: Double, photo: Double) -> (Double, Double) {
        let aspect = turnedAspect(photo: photo), turn = angle * .pi / 180
        let x = (left + x * width - 0.5) * aspect, y = top + y * height - 0.5
        return ((x * cos(turn) + y * sin(turn)) / aspect + 0.5, y * cos(turn) - x * sin(turn) + 0.5)
    }

    /// How far the farthest corner is from the center of the photo, where 1 is just inside.
    private func reach(photo: Double) -> Double {
        [(0.0, 0.0), (1, 0), (0, 1), (1, 1)].map {
            let (u, v) = turnedPoint($0.0, $0.1, photo: photo)
            return 2 * max(abs(u - 0.5), abs(v - 0.5))
        }.max()!
    }

    // MARK: Changes

    public mutating func turn() {
        (left, top, right, bottom) = (bottom, left, top, right)
        turns = (turns + 1) % 4
    }

    /// Left and right change places in the result.
    public mutating func mirror() {
        swap(&left, &right)
        angle = -angle
        turns = (4 - turns) % 4
        isMirrored.toggle()
    }

    /// Turns the photo behind the crop, which shrinks toward the center until no empty corner shows.
    public func straightened(_ angle: Double, photo: Double) -> Crop {
        var crop = self
        crop.angle = angle
        let scale = min(1, 1 / crop.reach(photo: photo))
        func inset(_ value: Double) -> Double { 0.5 - scale * (0.5 - value) }
        (crop.left, crop.top, crop.right, crop.bottom) = (inset(left), inset(top), inset(right), inset(bottom))
        return crop
    }

    /// Where straightening starts from. A crop that is as large as its shape and angle allow stays the largest, so it
    /// grows again when the angle gets smaller.
    public func beforeStraightening(photo: Double) -> Crop {
        let aspect = aspect(photo: photo), largest = shaped(aspect, photo: photo)
        let isLargest = zip(values, largest.values).allSatisfy { abs($0 - $1) < 1e-6 }
        var crop = self
        if isLargest { crop.angle = 0 }
        return isLargest ? crop.shaped(aspect, photo: photo) : self
    }

    /// The largest crop of this shape around the center. `aspect` is width divided by height.
    public func shaped(_ aspect: Double, photo: Double) -> Crop {
        let relative = aspect / turnedAspect(photo: photo)
        let x = max(0, 1 - relative) / 2, y = max(0, 1 - 1 / relative) / 2
        return Crop(left: x, top: y, right: x, bottom: y, turns: turns, isMirrored: isMirrored)
            .straightened(angle, photo: photo)
    }

    /// Moves an edge or a corner, or the whole crop if both are 0. `horizontal` is -1 for left and 1 for right,
    /// `vertical` -1 for the top and 1 for the bottom. `x` and `y` are parts of the turned photo's size.
    public func dragged(
        horizontal: Int, vertical: Int, x: Double, y: Double, keepsShape: Bool, photo: Double
    ) -> Crop {
        if horizontal == 0, vertical == 0 {
            // One after the other, so that the crop slides along the border of the photo.
            var wide = self
            (wide.left, wide.right) = (left + x, right - x)
            var crop = toward(wide, photo: photo), tall = crop
            (tall.top, tall.bottom) = (top + y, bottom - y)
            crop = crop.toward(tall, photo: photo)
            return crop
        }
        let smallest = 0.1, x = Double(horizontal) * x, y = Double(vertical) * y
        if keepsShape {
            let sides = Double(abs(horizontal) + abs(vertical))
            let growth = max((x / width + y / height) / sides, smallest / min(width, height) - 1)
            // The opposite side stays where it is, or both sides move if neither is held.
            var target = self
            let wider = width * growth, taller = height * growth
            target.left -= wider * Double(1 - horizontal) / 2
            target.right -= wider * Double(1 + horizontal) / 2
            target.top -= taller * Double(1 - vertical) / 2
            target.bottom -= taller * Double(1 + vertical) / 2
            return toward(target, photo: photo)
        }
        var wide = self
        let wider = max(x, smallest - width), taller = max(y, smallest - height)
        if horizontal < 0 { wide.left -= wider } else if horizontal > 0 { wide.right -= wider }
        let crop = toward(wide, photo: photo)
        var tall = crop
        if vertical < 0 { tall.top -= taller } else if vertical > 0 { tall.bottom -= taller }
        return crop.toward(tall, photo: photo)
    }

    /// As far toward `target` as the photo reaches.
    private func toward(_ target: Crop, photo: Double) -> Crop {
        func at(_ part: Double) -> Crop {
            var crop = self
            crop.left += (target.left - left) * part
            crop.top += (target.top - top) * part
            crop.right += (target.right - right) * part
            crop.bottom += (target.bottom - bottom) * part
            return crop
        }
        // A little more than 1, because a crop right at the border must still be able to move along it.
        func fits(_ part: Double) -> Bool { at(part).reach(photo: photo) <= 1 + 1e-9 }
        if fits(1) { return at(1) }
        var inside = 0.0, outside = 1.0
        for _ in 0..<30 {
            let middle = (inside + outside) / 2
            if fits(middle) { inside = middle } else { outside = middle }
        }
        return at(inside)
    }
}

/// The shapes to choose from. All but `free` stay as they are while the crop is dragged.
public enum CropShape: String, CaseIterable, Sendable {
    case free = "Free", original = "Original", square = "1:1", fourFive = "4:5", threeTwo = "3:2", sixteenNine = "16:9"

    /// The longer side divided by the shorter one, nil for a free shape.
    private func ratio(photo: Double) -> Double? {
        switch self {
        case .free: nil
        case .original: max(photo, 1 / photo)
        case .square: 1
        case .fourFive: 5 / 4
        case .threeTwo: 3 / 2
        case .sixteenNine: 16 / 9
        }
    }

    /// The shape that a saved crop has.
    public init(_ crop: Crop, photo: Double) {
        let aspect = crop.aspect(photo: photo), ratio = max(aspect, 1 / aspect)
        self = Self.allCases.first { shape in shape.ratio(photo: photo).map { abs(ratio / $0 - 1) < 0.003 } ?? false } ?? .free
    }

    /// The largest crop of this shape, upright if `crop` is.
    public func applied(to crop: Crop, photo: Double) -> Crop {
        guard let ratio = ratio(photo: photo) else { return crop }
        // A square has no direction, so there the photo decides.
        let aspect = crop.aspect(photo: photo), direction = abs(aspect - 1) < 0.003 ? crop.turnedAspect(photo: photo) : aspect
        return crop.shaped(direction < 1 ? 1 / ratio : ratio, photo: photo)
    }
}
