#if canImport(UIKit)
import UIKit

@MainActor
enum CameraHaptics {
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private static let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)

    static func prepare() {
        selectionGenerator.prepare()
        lightImpact.prepare()
        mediumImpact.prepare()
    }

    static func shutter() {
        mediumImpact.impactOccurred(intensity: 0.85)
    }

    static func selection() {
        selectionGenerator.selectionChanged()
    }

    static func detent() {
        lightImpact.impactOccurred(intensity: 0.55)
    }

    static func lock() {
        rigidImpact.impactOccurred(intensity: 0.75)
    }

    static func levelSnap() {
        lightImpact.impactOccurred(intensity: 0.45)
    }

    static func timerTick() {
        lightImpact.impactOccurred(intensity: 0.6)
    }
}
#endif
