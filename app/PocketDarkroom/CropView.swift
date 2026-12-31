import Core
import SwiftUI

/// Lines over the photo that help with the composition. Never part of the finished photo.
enum CropGuide: String, CaseIterable {
    case none = "None", thirds = "Rule of thirds", spiral = "Fibonacci spiral"
}

/// The whole photo with a crop to drag: its corners, its edges, or all of it.
struct CropView: View {
    let image: UIImage
    @Binding var crop: Crop
    let keepsShape: Bool
    /// Width divided by height of the whole photo.
    let photoAspect: Double
    let save: () -> Void
    @AppStorage("cropGuide") private var guide = CropGuide.thirds
    @AppStorage("spiralTurn") private var spiralTurn = 0
    @State private var held: Held?

    private struct Held {
        let start: Crop
        /// As in `Crop.dragged`. Nil if the finger came down beside the crop.
        let grip: (horizontal: Int, vertical: Int)?
    }

    var body: some View {
        GeometryReader { area in
            let photo = photoFrame(in: area.size), rect = cropFrame(in: photo), isUpright = crop.turns.isMultiple(of: 2)
            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: isUpright ? photo.width : photo.height, height: isUpright ? photo.height : photo.width)
                    .scaleEffect(x: crop.isMirrored ? -1 : 1)
                    .rotationEffect(.degrees(Double(crop.turns) * 90 + crop.angle))
                    .position(x: photo.midX, y: photo.midY)
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: area.size))
                    path.addRect(rect)
                }
                .fill(.black.opacity(0.6), style: FillStyle(eoFill: true))
                lines(in: rect).stroke(.white.opacity(0.7), lineWidth: 1)
                Path(rect).stroke(.white, lineWidth: 1)
                corners(of: rect).stroke(.white, lineWidth: 4)
            }
            .contentShape(.rect)
            // Before the gesture that goes back, or a drag to the right could leave the photo.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag($0, photo, rect) }
                    .onEnded { _ in
                        let hasChanged = held?.start != crop
                        held = nil
                        if hasChanged { save() }
                    }
            )
        }
        .background(Color(.systemBackground))
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Crop")
    }

    private func drag(_ value: DragGesture.Value, _ photo: CGRect, _ rect: CGRect) {
        let held = held ?? Held(start: crop, grip: grip(at: value.startLocation, rect))
        self.held = held
        guard let grip = held.grip else { return }
        crop = held.start.dragged(
            horizontal: grip.horizontal, vertical: grip.vertical,
            x: value.translation.width / photo.width, y: value.translation.height / photo.height,
            keepsShape: keepsShape, photo: photoAspect
        )
    }

    private func grip(at point: CGPoint, _ rect: CGRect) -> (horizontal: Int, vertical: Int)? {
        let reach: CGFloat = 30
        guard rect.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        // At most a third of the crop, so that a small one can still be moved.
        func side(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Int {
            let near = min(reach, (high - low) / 3)
            return value < low + near ? -1 : value > high - near ? 1 : 0
        }
        return (side(point.x, rect.minX, rect.maxX), side(point.y, rect.minY, rect.maxY))
    }

    /// Where the turned photo is, before straightening.
    private func photoFrame(in size: CGSize) -> CGRect {
        let margin: CGFloat = 24, aspect = CGFloat(crop.turnedAspect(photo: photoAspect))
        let width = max(1, min(size.width - 2 * margin, (size.height - 2 * margin) * aspect)), height = width / aspect
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private func cropFrame(in photo: CGRect) -> CGRect {
        CGRect(
            x: photo.minX + crop.left * photo.width, y: photo.minY + crop.top * photo.height,
            width: crop.width * photo.width, height: crop.height * photo.height
        )
    }

    private func corners(of rect: CGRect) -> Path {
        Path { path in
            let length = min(22, rect.width / 3, rect.height / 3)
            for (x, inX) in [(rect.minX, length), (rect.maxX, -length)] {
                for (y, inY) in [(rect.minY, length), (rect.maxY, -length)] {
                    path.move(to: CGPoint(x: x + inX, y: y))
                    path.addLine(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x, y: y + inY))
                }
            }
        }
    }

    private func lines(in rect: CGRect) -> Path {
        switch guide {
        case .none: Path()
        case .thirds:
            Path { path in
                for part in [1 / 3.0, 2 / 3.0] {
                    path.move(to: CGPoint(x: rect.minX + part * rect.width, y: rect.minY))
                    path.addLine(to: CGPoint(x: rect.minX + part * rect.width, y: rect.maxY))
                    path.move(to: CGPoint(x: rect.minX, y: rect.minY + part * rect.height))
                    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + part * rect.height))
                }
            }
        case .spiral: spiral(in: rect)
        }
    }

    /// Quarter circles through ever smaller squares of a golden rectangle, stretched to the crop.
    private func spiral(in rect: CGRect) -> Path {
        let golden = (1 + 5.0.squareRoot()) / 2
        func place(_ x: Double, _ y: Double) -> CGPoint {
            var (u, v) = (x / golden, y)
            if spiralTurn & 1 != 0 { u = 1 - u }
            if spiralTurn & 2 != 0 { v = 1 - v }
            if spiralTurn & 4 != 0 { (u, v) = (v, u) }
            return CGPoint(x: rect.minX + u * rect.width, y: rect.minY + v * rect.height)
        }
        return Path { path in
            // The start and the center of each arc turn by a quarter from square to square.
            var center = (x: 1.0, y: 1.0), from = (x: -1.0, y: 0.0), radius = 1.0
            path.move(to: place(0, 1))
            for _ in 0..<9 {
                let to = (x: -from.y, y: from.x), bend = 0.5523 * radius
                func at(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> CGPoint {
                    place(center.x + a.x * radius + b.x * bend, center.y + a.y * radius + b.y * bend)
                }
                path.addCurve(to: at(to, (0, 0)), control1: at(from, to), control2: at(to, from))
                let next = radius / golden
                center = (center.x + to.x * (radius - next), center.y + to.y * (radius - next))
                radius = next
                from = to
            }
        }
    }
}

private struct CaptionedIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon.frame(height: 22)
            configuration.title.font(.caption).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// The controls for the crop.
struct CropPanel: View {
    @Binding var crop: Crop
    @Binding var shape: CropShape
    let photoAspect: Double
    let save: () -> Void
    @AppStorage("cropGuide") private var guide = CropGuide.thirds
    @AppStorage("spiralTurn") private var spiralTurn = 0
    /// Where the slider started from, or the crop would only ever get smaller.
    @State private var beforeStraightening: Crop?

    var body: some View {
        VStack(spacing: 8) {
            Picker("Shape", selection: Binding { shape } set: { new in
                shape = new
                change { $0 = new.applied(to: $0, photo: photoAspect) }
            }) {
                ForEach(CropShape.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            HStack {
                button("Turn", "rotate.right") { $0.turn() }
                button("Mirror", "arrow.left.and.right.righttriangle.left.righttriangle.right") { $0.mirror() }
                button("Swap sides", "rectangle.portrait.rotate") {
                    $0 = $0.shaped(1 / $0.aspect(photo: photoAspect), photo: photoAspect)
                }
                Menu {
                    Picker("Guide lines", selection: $guide) {
                        ForEach(CropGuide.allCases, id: \.self) { Text($0.rawValue) }
                    }
                } label: {
                    Label("Guides", systemImage: "grid").frame(maxWidth: .infinity, minHeight: 44)
                }
                if guide == .spiral {
                    Button { spiralTurn = (spiralTurn + 1) % 8 } label: {
                        Label("Turn spiral", systemImage: "hurricane").frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .labelStyle(CaptionedIcon())
            SliderRow(
                name: "Straighten",
                value: Binding { crop.angle } set: {
                    crop = (beforeStraightening ?? crop).straightened($0, photo: photoAspect)
                },
                limit: 15, step: 0.1, format: .number.precision(.fractionLength(1))
            ) { isMoving in
                beforeStraightening = isMoving ? crop.beforeStraightening(photo: photoAspect) : nil
                if !isMoving { save() }
            }
        }
        .frame(maxWidth: 700)
    }

    private func change(_ change: (inout Crop) -> Void) {
        change(&crop)
        save()
    }

    private func button(_ name: String, _ symbol: String, _ action: @escaping (inout Crop) -> Void) -> some View {
        Button { change(action) } label: {
            Label(name, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 44)
        }
    }
}
