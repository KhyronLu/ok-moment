import SwiftUI

enum CameraPalette {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.041)   // #09090B obsidian darkroom
    static let surface = Color(red: 0.075, green: 0.076, blue: 0.086)      // #131316 smoked anodized
    static let panel = Color(red: 0.114, green: 0.115, blue: 0.128)        // #1D1D21 machined slate
    static let hairline = Color.white.opacity(0.11)
    static let hairlineBright = Color.white.opacity(0.20)
    static let accent = Color(red: 0.910, green: 0.830, blue: 0.635)       // #E8D4A2 warm champagne brass
    static let accentSoft = Color(red: 0.910, green: 0.830, blue: 0.635).opacity(0.16)
    static let textPrimary = Color(white: 0.96)
    static let textSecondary = Color(white: 0.56)

    /// Subtle top-lit metallic bezel gradient mimicking machined camera hardware.
    static let bevelStroke = LinearGradient(
        colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// Zero-latency tactile button style with subtle mechanical micro-press scale
/// so top-bar and deck buttons give instantaneous physical confirmation.
struct TactileControlButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

extension CameraRecipe {
    /// Short darkroom film stock code for badges and contact-sheet labels.
    var shortCode: String {
        switch id {
        case "original_srgb_v1": return "ORIG"
        case "colorstyle_20261110_recipes_trial1_fuji_nc_recipe": return "MY NC"
        case "colorstyle_20261110_recipes_trial1_ricoh_neg_recipe": return "MY NEG"
        case "colorstyle_20261110_recipes_trial1_ricoh_posi_recipe": return "MY POS"
        case "colorstyle_20261108_fuji_nc": return "NC"
        case "colorstyle_20261108_fuji_cc": return "CC"
        case "colorstyle_20261108_ricoh_neg": return "NEG"
        case "colorstyle_20261108_ricoh_posi": return "POS"
        default: return String(name.prefix(4)).uppercased()
        }
    }

    var filmSwatchColor: Color {
        switch id {
        case "original_srgb_v1": return Color(white: 0.85)
        case "colorstyle_20261110_recipes_trial1_fuji_nc_recipe": return Color(red: 0.45, green: 0.72, blue: 0.64)
        case "colorstyle_20261110_recipes_trial1_ricoh_neg_recipe": return Color(red: 0.49, green: 0.62, blue: 0.78)
        case "colorstyle_20261110_recipes_trial1_ricoh_posi_recipe": return Color(red: 0.87, green: 0.69, blue: 0.42)
        case "colorstyle_20261108_fuji_nc": return Color(red: 0.36, green: 0.60, blue: 0.54)
        case "colorstyle_20261108_fuji_cc": return Color(red: 0.54, green: 0.64, blue: 0.70)
        case "colorstyle_20261108_ricoh_neg": return Color(red: 0.50, green: 0.55, blue: 0.68)
        case "colorstyle_20261108_ricoh_posi": return Color(red: 0.78, green: 0.57, blue: 0.38)
        default: return CameraPalette.accent
        }
    }
}

/// Custom tactile ruler slider inspired by physical camera dials.
/// Supports double-tap reset to neutral, soft haptic zero detent, and VoiceOver adjustments.
struct PrecisionRulerSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    var neutral: Float
    var step: Float?
    var accessibilityTitle: String
    var accessibilityValueText: String

    @State private var isDragging = false
    @State private var lastCrossedNeutral = false

    private let tickCount = 25

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let span = max(0.0001, range.upperBound - range.lowerBound)
            let clamped = min(range.upperBound, max(range.lowerBound, value))
            let progress = CGFloat((clamped - range.lowerBound) / span)
            let neutralProgress = CGFloat((min(range.upperBound, max(range.lowerBound, neutral)) - range.lowerBound) / span)
            let thumbX = progress * width
            let neutralX = neutralProgress * width
            let active = RulerScale.illuminated(value: clamped, range: range)
            let activeStart = CGFloat((active.lowerBound - range.lowerBound) / span) * width
            let activeWidth = CGFloat((active.upperBound - active.lowerBound) / span) * width

            ZStack(alignment: .leading) {
                // Fine engraved scale ticks
                HStack(spacing: 0) {
                    ForEach(0..<tickCount, id: \.self) { index in
                        let isMajor = index == 0 || index == tickCount - 1 || index == tickCount / 2
                        let isQuarter = index % 6 == 0
                        let tick = range.lowerBound + span * Float(index) / Float(tickCount - 1)
                        let lit = active.contains(tick) && activeWidth > 0
                        Rectangle()
                            .fill(lit ? CameraPalette.accent.opacity(isMajor ? 0.85 : 0.5)
                                : Color.white.opacity(isMajor ? 0.32 : isQuarter ? 0.2 : 0.1))
                            .frame(width: 1, height: isMajor ? 10 : (isQuarter ? 7 : 4))
                        if index < tickCount - 1 {
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(height: 12)

                // Base track hairline
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 2)

                // Strength fills from the left. Only signed adjustments radiate from zero.
                Capsule()
                    .fill(CameraPalette.accent)
                    .frame(width: activeWidth, height: 2.5)
                    .offset(x: activeStart)

                // Subtle neutral anchor dot when bipolar
                if range.lowerBound < 0 && range.upperBound > 0 {
                    Circle()
                        .fill(Color.white.opacity(0.55))
                        .frame(width: 4, height: 4)
                        .offset(x: neutralX - 2)
                }

                // Precision needle thumb
                Capsule()
                    .fill(isDragging ? CameraPalette.accent : Color.white)
                    .frame(width: isDragging ? 4 : 3, height: isDragging ? 22 : 17)
                    .shadow(color: .black.opacity(0.65), radius: 2, y: 1)
                    .offset(x: max(0, min(width - (isDragging ? 4 : 3), thumbX - (isDragging ? 2 : 1.5))))
                    .animation(.easeOut(duration: 0.12), value: isDragging)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            lastCrossedNeutral = abs(value - neutral) < span * 0.015
                        }
                        let fraction = Float(max(0, min(1, gesture.location.x / width)))
                        var next = range.lowerBound + fraction * span
                        // Soft magnetic detent near neutral on bipolar scales
                        if range.lowerBound < 0 && range.upperBound > 0 && abs(next - neutral) < span * 0.018 {
                            next = neutral
                        }
                        if let step, step > 0 {
                            next = (next / step).rounded() * step
                        }
                        next = min(range.upperBound, max(range.lowerBound, next))
                        let nearNeutral = abs(next - neutral) < span * 0.008
                        if nearNeutral && !lastCrossedNeutral {
                            #if canImport(UIKit)
                            CameraHaptics.detent()
                            #endif
                        }
                        lastCrossedNeutral = nearNeutral
                        if next != value { value = next }
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .onTapGesture(count: 2) {
                value = neutral
                #if canImport(UIKit)
                CameraHaptics.detent()
                #endif
            }
        }
        .frame(height: 36)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(accessibilityValueText)
        .accessibilityAdjustableAction { direction in
            let span = range.upperBound - range.lowerBound
            let increment = step ?? (span * 0.05)
            switch direction {
            case .increment:
                value = min(range.upperBound, value + increment)
            case .decrement:
                value = max(range.lowerBound, value - increment)
            @unknown default:
                break
            }
        }
    }
}

struct ParameterSlider: View {
    let title: String
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    var neutral: Float? = nil
    var displayText: ((Float) -> String)? = nil
    @Environment(\.dynamicTypeSize) private var textSize

    private var resolvedNeutral: Float {
        if let neutral { return neutral }
        return range.lowerBound < 0 && range.upperBound > 0 ? 0 : range.lowerBound
    }

    private var formattedAmount: String {
        if let displayText { return displayText(value) }
        if range.lowerBound < 0 && range.upperBound > 0 {
            let pct = Int((value * 100).rounded())
            return pct > 0 ? "+\(pct)" : "\(pct)"
        }
        return "\(Int((value * 100).rounded()))%"
    }

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    label
                    control
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    label
                    control
                }
            }
        }
    }

    private var label: some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(CameraPalette.textPrimary)
            Spacer()
            Text(formattedAmount)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(abs(value - resolvedNeutral) > 0.005 ? CameraPalette.accent : CameraPalette.textSecondary)
        }
    }

    private var control: some View {
        PrecisionRulerSlider(
            value: $value,
            range: range,
            neutral: resolvedNeutral,
            step: nil,
            accessibilityTitle: title,
            accessibilityValueText: formattedAmount
        )
    }
}
