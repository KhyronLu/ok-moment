import SwiftUI

/// One parameter strip and one precision dial ruler, shared by live capture and non-destructive roll editing.
struct ColorAdjustmentControls: View {
    let stack: EditStack
    let onChange: (PajiAdjustment, Float) -> Void
    let onReset: () -> Void
    @State private var selected: PajiAdjustment = .exposure

    private var hasAnyAdjustment: Bool {
        PajiAdjustment.allCases.contains(where: isAdjusted)
    }

    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(PajiAdjustment.allCases, id: \.rawValue) { field in
                        let active = selected == field
                        let modified = isAdjusted(field)
                        Button {
                            selected = field
                            #if canImport(UIKit)
                            CameraHaptics.selection()
                            #endif
                        } label: {
                            HStack(spacing: 5) {
                                Text(field.label)
                                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                                if modified {
                                    Circle()
                                        .fill(active ? CameraPalette.background : CameraPalette.accent)
                                        .frame(width: 4, height: 4)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 13)
                            .frame(minHeight: 34)
                            .foregroundStyle(active ? CameraPalette.background : CameraPalette.textPrimary)
                            .background(active ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
                            .overlay(
                                Capsule().stroke(active ? Color.clear : CameraPalette.hairline, lineWidth: 0.5)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(field.label)
                        .accessibilityValue(displayText(for: field))
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }

            VStack(spacing: 4) {
                HStack(alignment: .center) {
                    Text(selected.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CameraPalette.textPrimary)
                    Text(displayText(for: selected))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isAdjusted(selected) ? CameraPalette.accent : CameraPalette.textSecondary)
                        .padding(.leading, 4)
                    Spacer(minLength: 8)
                    Button("清空调色") {
                        onReset()
                        #if canImport(UIKit)
                        CameraHaptics.detent()
                        #endif
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(hasAnyAdjustment ? CameraPalette.accent : CameraPalette.textSecondary.opacity(0.45))
                    .frame(minHeight: 32)
                    .disabled(!hasAnyAdjustment)
                    .accessibilityHint("只还原这 13 项调色，保留相机风格与其他参数")
                }

                PrecisionRulerSlider(
                    value: displayedValue,
                    range: selected.isSpatial ? 0...100 : -100...100,
                    neutral: 0,
                    step: 1,
                    accessibilityTitle: selected.label,
                    accessibilityValueText: displayText(for: selected)
                )
            }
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

struct FilmFinishControls: View {
    let binding: (String) -> Binding<Float>
    var body: some View {
        ForEach(FilmFinish.allCases, id: \.rawValue) { effect in
            ParameterSlider(title: effect.title, value: binding(effect.key), range: 0...1, neutral: 0)
        }
        DarkroomFrameSelector(value: binding(DarkroomFrameStyle.key))
    }
}

struct DarkroomFrameSelector: View {
    @Binding var value: Float

    private var activeStyle: DarkroomFrameStyle {
        DarkroomFrameStyle.from(tweaks: [DarkroomFrameStyle.key: value])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("暗房冲印相框")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(CameraPalette.textPrimary)
                Spacer()
                Text(activeStyle.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(activeStyle == .none ? CameraPalette.textSecondary : CameraPalette.accent)
            }
            HStack(spacing: 6) {
                ForEach(DarkroomFrameStyle.allCases, id: \.rawValue) { style in
                    let selected = activeStyle == style
                    Button {
                        value = style.encodedValue
                        #if canImport(UIKit)
                        CameraHaptics.selection()
                        #endif
                    } label: {
                        HStack(spacing: 5) {
                            if style == .galleryWhite {
                                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.95)).frame(width: 9, height: 9)
                            } else if style == .obsidianBlack {
                                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.12))
                                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.45), lineWidth: 0.6))
                                    .frame(width: 9, height: 9)
                            }
                            Text(style.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .foregroundStyle(selected ? CameraPalette.background : CameraPalette.textPrimary)
                        .background(selected ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
                        .overlay(Capsule().stroke(selected ? Color.clear : CameraPalette.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

struct FilmMemoryButton: View {
    @ObservedObject var model: CaptureModel
    @State private var saved: EditStack?
    var body: some View {
        Button {
            model.rememberFilm()
            if model.errorMessage == nil { saved = model.stack }
        } label: {
            Label(saved == model.stack ? "已记住" : "记住", systemImage: saved == model.stack ? "checkmark" : "bookmark")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CameraPalette.accent)
        }
        .accessibilityHint("只保存当前胶片的强度与调色，重置会清除记忆")
        .onChange(of: model.stack) { _, _ in saved = nil }
        .disabled(model.busy)
    }
}

/// A single active ruler keeps the lower sheet shallow enough to judge the live image.
struct FilmStyleStrip: View {
    let binding: (String) -> Binding<Float>
    @State private var selected = FilmFinish.black.key
    private var names: [String: String] {
        var result = ["warmth": "色温倾向", "grain": "胶片颗粒", "fade": "暗房褪色"]
        for effect in FilmFinish.allCases { result[effect.key] = effect.title }
        return result
    }

    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(FilmFinish.allCases.map(\.key) + ["warmth", "grain", "fade"], id: \.self) { key in
                        let active = selected == key
                        Button {
                            selected = key
                            CameraHaptics.selection()
                        } label: {
                            HStack(spacing: 5) {
                                Text(names[key] ?? "").font(.system(size: 12, weight: .medium))
                                if abs(binding(key).wrappedValue) > 0.005 { Circle().frame(width: 4, height: 4) }
                            }
                            .padding(.horizontal, 13).frame(minHeight: 34)
                            .foregroundStyle(active ? CameraPalette.background : CameraPalette.textPrimary)
                            .background(active ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }
            ParameterSlider(title: names[selected] ?? "", value: binding(selected),
                            range: selected == "warmth" ? -1...1 : 0...1, neutral: 0)
                .id(selected)
            DarkroomFrameSelector(value: binding(DarkroomFrameStyle.key))
        }
    }
}
