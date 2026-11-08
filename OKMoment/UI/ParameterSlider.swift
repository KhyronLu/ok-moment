import SwiftUI

enum CameraPalette {
    static let background = Color(red: 0.055, green: 0.059, blue: 0.063)
    static let panel = Color(red: 0.11, green: 0.12, blue: 0.12)
    static let accent = Color(red: 0.94, green: 0.87, blue: 0.69)
}

struct ParameterSlider: View {
    let title: String
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    label
                    control
                }
            } else {
                HStack(spacing: 14) {
                    Text(title).font(.subheadline).frame(minWidth: 30, alignment: .leading)
                    control
                    amount.frame(width: 42, alignment: .trailing)
                }.frame(minHeight: 44)
            }
        }.tint(CameraPalette.accent)
    }

    private var label: some View {
        HStack { Text(title); Spacer(); amount }
    }
    private var amount: some View {
        Text(value, format: .number.precision(.fractionLength(2)))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
    }
    private var control: some View {
        Slider(value: $value, in: range).accessibilityLabel(title)
    }
}
