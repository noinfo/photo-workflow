import Core
import SwiftUI

/// The sliders below a photo.
struct EditPanel: View {
    @Binding var edits: Edits
    /// Called when a slider is let go, not while it moves.
    let save: (Edits) -> Void

    var body: some View {
        VStack(spacing: 8) {
            row("Exposure", $edits.exposure, 3, step: 0.05, .number.precision(.fractionLength(2)))
            row("Temperature", $edits.warmth, 100, step: 1, .number.precision(.fractionLength(0)))
            row("Tint", $edits.tint, 100, step: 1, .number.precision(.fractionLength(0)))
            Button("Reset") {
                edits = Edits()
                save(Edits())
            }
            .disabled(edits == Edits())
        }
        .frame(maxWidth: 600)
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func row(
        _ name: String, _ value: Binding<Double>, _ limit: Double, step: Double, _ format: FloatingPointFormatStyle<Double>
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
