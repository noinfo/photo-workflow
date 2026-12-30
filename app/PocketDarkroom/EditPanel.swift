import Core
import SwiftUI

/// The sliders below a photo.
struct EditPanel: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Binding var edits: Edits
    /// Called when a slider is let go, not while it moves.
    let save: (Edits) -> Void

    var body: some View {
        VStack(spacing: 8) {
            // Two columns where there is room, so that the photo stays large.
            let columns = width == .regular || height == .compact
            let layout = columns ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(spacing: 8))
            layout {
                VStack(spacing: 8) {
                    row("Exposure", $edits.exposure, 3, step: 0.05, .number.precision(.fractionLength(2)))
                    row("Highlights", $edits.highlights)
                    row("Shadows", $edits.shadows)
                }
                VStack(spacing: 8) {
                    row("Contrast", $edits.contrast)
                    row("Temperature", $edits.warmth)
                    row("Tint", $edits.tint)
                }
            }
            Button("Reset") {
                edits = Edits()
                save(Edits())
            }
            .disabled(edits == Edits())
        }
        .frame(maxWidth: 1100)
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func row(
        _ name: String, _ value: Binding<Double>, _ limit: Double = 100, step: Double = 1,
        _ format: FloatingPointFormatStyle<Double> = .number.precision(.fractionLength(0))
    ) -> some View {
        HStack {
            Text(name)
                .frame(width: 110, height: 44, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture(count: 2) {
                    value.wrappedValue = 0
                    save(edits)
                }
            // Rounded here, because a slider with steps of its own draws a mark for each.
            Slider(value: Binding { value.wrappedValue } set: { value.wrappedValue = ($0 / step).rounded() * step }, in: -limit...limit) {
                Text(name)
            } onEditingChanged: { isMoving in
                if !isMoving { save(edits) }
            }
            Text(value.wrappedValue, format: format.sign(strategy: .always(includingZero: false)))
                .monospacedDigit()
                .frame(width: 55, alignment: .trailing)
        }
    }
}
