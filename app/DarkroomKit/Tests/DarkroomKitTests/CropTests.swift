import Core
import Foundation
import Testing

private let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)]

private func expectInside(_ crop: Crop, _ photo: Double, line: Int = #line) {
    let place = SourceLocation(fileID: #fileID, filePath: #filePath, line: line, column: 1)
    #expect(crop.width > 0.05 && crop.height > 0.05, sourceLocation: place)
    for corner in corners {
        let point = crop.photoPoint(corner, photo: photo)
        #expect((-1e-6...1 + 1e-6).contains(point.x) && (-1e-6...1 + 1e-6).contains(point.y), "\(crop) at \(point)", sourceLocation: place)
    }
}

private func expectEqual(_ a: CGPoint, _ b: CGPoint, line: Int = #line) {
    let place = SourceLocation(fileID: #fileID, filePath: #filePath, line: line, column: 1)
    #expect(abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9, "\(a), not \(b)", sourceLocation: place)
}

@Test func turnsAndMirrorsTheWholePhoto() {
    var crop = Crop()
    crop.turn()
    // After a clockwise turn the photo's lower left corner is at the upper left.
    expectEqual(crop.photoPoint(.zero, photo: 1.5), CGPoint(x: 0, y: 1))
    #expect(abs(crop.aspect(photo: 1.5) - 1 / 1.5) < 1e-12)
    crop.mirror()
    expectEqual(crop.photoPoint(.zero, photo: 1.5), CGPoint(x: 0, y: 0))
}

/// Whatever is in the crop must stay in it, only turned or mirrored.
@Test func turningAndMirroringKeepWhatIsInTheCrop() {
    let start = Crop(left: 0.2, top: 0.3, right: 0.35, bottom: 0.2, angle: 7, turns: 1, isMirrored: true)
    var turned = start, mirrored = start
    turned.turn()
    mirrored.mirror()
    for point in corners + [CGPoint(x: 0.3, y: 0.8)] {
        let x = point.x, y = point.y, before = start.photoPoint(point, photo: 1.5)
        expectEqual(turned.photoPoint(CGPoint(x: 1 - y, y: x), photo: 1.5), before)
        expectEqual(mirrored.photoPoint(CGPoint(x: 1 - x, y: y), photo: 1.5), before)
    }
    mirrored.mirror()
    for _ in 0..<3 { turned.turn() }
    for crop in [mirrored, turned] { for point in corners {
        expectEqual(crop.photoPoint(point, photo: 1.5), start.photoPoint(point, photo: 1.5))
    } }
}

/// A positive angle turns the photo clockwise: what was left of the center moves up.
@Test func straightensClockwise() {
    let crop = Crop().straightened(10, photo: 1.5)
    #expect(crop.photoPoint(CGPoint(x: 0, y: 0.5), photo: 1.5).y > 0.5)
    #expect(abs(crop.aspect(photo: 1.5) - 1.5) < 1e-9)
    // No smaller than needed.
    let reach = corners.map { crop.photoPoint($0, photo: 1.5) }.map { max(abs($0.x - 0.5), abs($0.y - 0.5)) }.max()!
    #expect(abs(reach - 0.5) < 1e-9)
    #expect(Crop(left: 0.2).straightened(0, photo: 1.5) == Crop(left: 0.2))
}

@Test func growsAgainWhenTheAngleGetsSmaller() {
    let start = Crop(turns: 1).straightened(8, photo: 1.5).beforeStraightening(photo: 1.5)
    #expect(start.straightened(0, photo: 1.5) == Crop(turns: 1))
    let own = Crop(left: 0.3, top: 0.2, right: 0.2, bottom: 0.3, angle: 3)
    #expect(own.beforeStraightening(photo: 1.5) == own)
}

@Test func findsAndAppliesShapes() {
    #expect(CropShape(Crop(), photo: 1.5) == .original)
    #expect(CropShape(Crop(left: 0.4), photo: 1.5) == .free)
    for shape in CropShape.allCases where shape != .free && shape != .threeTwo {
        for start in [Crop(), Crop(angle: 5, turns: 1)] {
            let crop = shape.applied(to: start, photo: 1.5)
            #expect(CropShape(crop, photo: 1.5) == shape)
            #expect(shape == .square || (crop.aspect(photo: 1.5) < 1) == (start.turns == 1))
            // From a square back to the direction of the photo.
            let square = CropShape.square.applied(to: crop, photo: 1.5)
            #expect(shape == .square || (shape.applied(to: square, photo: 1.5).aspect(photo: 1.5) < 1) == (start.turns == 1))
        }
    }
}

@Test func neverShowsAnEmptyCorner() {
    for photo: Double in [1.5, 1 / 1.5, 1.78] { for turns in 0..<4 { for angle: Double in [-15, -4, 0, 0.5, 15] {
        for aspect: Double in [1, 0.8, 1.25, 1.5, 16 / 9, 9 / 16] {
            let crop = Crop(turns: turns).straightened(angle, photo: photo).shaped(aspect, photo: photo)
            expectInside(crop, photo)
            #expect(abs(crop.aspect(photo: photo) - aspect) < 1e-9)
            for horizontal in -1...1 { for vertical in -1...1 { for (x, y) in [(0.4, 0.3), (-0.5, 0.1), (2.0, -2.0), (-0.05, -0.9)] {
                let moved = crop.dragged(horizontal: horizontal, vertical: vertical, x: x, y: y, keepsShape: true, photo: photo)
                expectInside(moved, photo)
                #expect(abs(moved.aspect(photo: photo) - aspect) < 1e-6)
                expectInside(crop.dragged(
                    horizontal: horizontal, vertical: vertical, x: x, y: y, keepsShape: false, photo: photo
                ), photo)
            } } }
        }
    } } }
}

@Test func dragsWhatIsHeld() {
    let crop = Crop(left: 0.2, top: 0.2, right: 0.2, bottom: 0.2)
    func drag(_ horizontal: Int, _ vertical: Int, _ x: Double, _ y: Double, keepsShape: Bool = false) -> [Double] {
        let crop = crop.dragged(horizontal: horizontal, vertical: vertical, x: x, y: y, keepsShape: keepsShape, photo: 1.5)
        return [crop.left, crop.top, crop.right, crop.bottom].map { ($0 * 1000).rounded() / 1000 }
    }
    #expect(drag(0, 0, 0.1, -0.1) == [0.3, 0.1, 0.1, 0.3])
    // Stopped at the right border, but still moving down.
    #expect(drag(0, 0, 0.5, 0.1) == [0.4, 0.3, 0, 0.1])
    #expect(drag(-1, 0, 0.1, 0.1) == [0.3, 0.2, 0.2, 0.2])
    #expect(drag(1, 1, 0.1, 0.05) == [0.2, 0.2, 0.1, 0.15])
    #expect(drag(1, 1, 0.06, 0.06, keepsShape: true) == [0.2, 0.2, 0.14, 0.14])
    #expect(drag(1, 0, 0.12, 0, keepsShape: true) == [0.2, 0.14, 0.08, 0.14])
    // Never turned inside out.
    #expect(drag(1, 0, -3, 0) == [0.2, 0.2, 0.7, 0.2])
}
