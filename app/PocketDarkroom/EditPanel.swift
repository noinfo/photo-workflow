import Core
import SwiftUI

/// The sliders below a photo.
struct EditPanel: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Binding var edits: Edits
    /// While the user looks for a white or gray spot in the photo.
    @Binding var isPicking: Bool
    /// The shape of the crop while cropping, otherwise nil.
    @Binding var cropShape: CropShape?
    /// Width divided by height of the whole photo.
    let photoAspect: Double
    /// Called when a slider is let go, not while it moves.
    let save: (Edits) -> Void

    var body: some View {
        VStack(spacing: 8) {
            // Two columns where there is room, otherwise a list to scroll, so that the photo stays large.
            if let shape = cropShape {
                CropPanel(crop: $edits.crop, shape: Binding { shape } set: { cropShape = $0 }, photoAspect: photoAspect) {
                    save(edits)
                }
            } else if width == .regular || height == .compact {
                HStack(spacing: 40) {
                    light
                    color
                }
            } else {
                ScrollView {
                    light
                    color
                }
                .frame(height: 230)
            }
            HStack(spacing: 40) {
                Button("Reset") {
                    edits = withoutVisible
                    if cropShape != nil { cropShape = .original }
                    save(withoutVisible)
                }
                .disabled(edits == withoutVisible)
                Toggle("Crop", systemImage: "crop", isOn: Binding { cropShape != nil } set: {
                    isPicking = false
                    cropShape = $0 ? CropShape(edits.crop, photo: photoAspect) : nil
                })
                .toggleStyle(.button)
            }
        }
        .frame(maxWidth: 1100)
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    /// Reset leaves alone what is not on screen: the crop, or everything else while cropping.
    private var withoutVisible: Edits {
        var rest = cropShape == nil ? Edits() : edits
        rest.crop = cropShape == nil ? edits.crop : Crop()
        return rest
    }

    private var light: some View {
        VStack(spacing: 8) {
            row("Exposure", $edits.exposure, 3, step: 0.05, .number.precision(.fractionLength(2)))
            row("Highlights", $edits.highlights)
            row("Shadows", $edits.shadows)
            row("Contrast", $edits.contrast)
        }
    }

    private var color: some View {
        VStack(spacing: 8) {
            Toggle("Pick a white or gray spot", systemImage: "eyedropper", isOn: $isPicking)
                .toggleStyle(.button)
                .frame(height: 44)
            row("Temperature", $edits.warmth)
            row("Tint", $edits.tint)
            row("Clarity", $edits.clarity)
        }
    }

    private func row(
        _ name: String, _ value: Binding<Double>, _ limit: Double = 100, step: Double = 1,
        _ format: FloatingPointFormatStyle<Double> = .number.precision(.fractionLength(0))
    ) -> some View {
        SliderRow(name: name, value: value, limit: limit, step: step, format: format) { if !$0 { save(edits) } }
    }
}

/// A slider with its name and value. A double tap on the name sets it back to zero.
struct SliderRow: View {
    let name: String
    @Binding var value: Double
    let limit: Double
    let step: Double
    let format: FloatingPointFormatStyle<Double>
    /// Called with true when the slider is taken and with false when it is let go.
    let isMoving: (Bool) -> Void

    var body: some View {
        HStack {
            Text(name)
                .frame(width: 110, height: 44, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture(count: 2) {
                    isMoving(true)
                    value = 0
                    isMoving(false)
                }
            // Rounded here, because a slider with steps of its own draws a mark for each.
            Slider(value: Binding { value } set: { value = ($0 / step).rounded() * step }, in: -limit...limit) {
                Text(name)
            } onEditingChanged: { isMoving($0) }
            Text(value, format: format.sign(strategy: .always(includingZero: false)))
                .monospacedDigit()
                .frame(width: 55, alignment: .trailing)
        }
    }
}
