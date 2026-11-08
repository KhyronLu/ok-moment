import SwiftUI

/// One parameter strip and one slider, shared by live capture and non-destructive review.
struct ColorAdjustmentControls: View {
    let stack: EditStack
    let onChange: (PajiAdjustment, Float) -> Void
    let onReset: () -> Void
    @State private var selected: PajiAdjustment = .exposure

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PajiAdjustment.allCases, id: \.rawValue) { field in
                        Button { selected = field } label: {
                            HStack(spacing: 4) {
                                Text(field.label).font(.caption.weight(.medium))
                                if isAdjusted(field) {
                                    Circle().frame(width: 4, height: 4).accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .foregroundStyle(selected == field ? CameraPalette.background : .white)
                            .background(selected == field ? CameraPalette.accent : CameraPalette.panel,
                                        in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(field.label)
                        .accessibilityValue(displayText(for: field))
                        .accessibilityAddTraits(selected == field ? .isSelected : [])
                    }
                }
            }
            HStack {
                Text(selected.label).font(.subheadline)
                Spacer(minLength: 8)
                Text(displayText(for: selected))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button("清空调色", action: onReset)
                    .font(.caption).frame(minHeight: 44).padding(.leading, 8)
                    .disabled(!PajiAdjustment.allCases.contains(where: isAdjusted))
                    .accessibilityHint("只还原这 13 项调色，保留相机风格与其他参数")
            }
            Slider(value: displayedValue, in: selected.isSpatial ? 0...100 : -100...100, step: 1)
                .accessibilityLabel(selected.label)
                .accessibilityValue(displayText(for: selected))
                .tint(CameraPalette.accent)
        }
    }

    private func normalizedValue(for field: PajiAdjustment) -> Float {
        guard let value = stack.tweaks["paji13." + field.rawValue], value.isFinite else { return field.neutral }
        return min(1, max(0, value))
    }

    private func isAdjusted(_ field: PajiAdjustment) -> Bool {
        abs(normalizedValue(for: field) - field.neutral) > 0.0001
    }

    private func displayText(for field: PajiAdjustment) -> String {
        let normalized = normalizedValue(for: field)
        let value = Int((field.isSpatial ? normalized * 100 : normalized * 200 - 100).rounded())
        return value > 0 && !field.isSpatial ? "+\(value)" : "\(value)"
    }

    private var displayedValue: Binding<Float> {
        Binding(get: {
            let value = normalizedValue(for: selected)
            return selected.isSpatial ? value * 100 : value * 200 - 100
        }, set: { value in
            onChange(selected, selected.isSpatial ? value / 100 : (value + 100) / 200)
        })
    }
}
