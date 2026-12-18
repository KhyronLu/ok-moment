#if canImport(CoreMotion) && canImport(UIKit)
import CoreMotion
import Foundation
import os

/// Low-power horizon level monitor (20 Hz) for framing alignment.
/// Automatically pauses when hidden or backgrounded and safely no-ops on simulators.
@MainActor
final class HorizonLevelMonitor: ObservableObject {
    @Published private(set) var rollRadians: Double = 0
    @Published private(set) var isLevel = false
    @Published private(set) var isAvailable = false
    nonisolated private let pitchLock = OSAllocatedUnfairLock<Double>(initialState: 0)
    /// Thread-safe read from `videoQueue`; positive when rear lens tilts downward toward the floor (degrees).
    nonisolated var currentDownwardPitchDegrees: Double { pitchLock.withLock { $0 } }

    private let manager = CMMotionManager()
    private var enabled = false
    private var active = false
    private var landscape = false
    func setLandscape(_ value: Bool) {
        if landscape != value { landscape = value; hasSample = false }
    }
    private var smoothedRoll: Double = 0
    private var hasSample = false
    private let levelThresholdRadians = 1.2 * .pi / 180.0
    private let releaseThresholdRadians = 2.0 * .pi / 180.0

    func update(enabled: Bool, active: Bool) {
        self.enabled = enabled
        self.active = active
        if enabled && active {
            startIfNeeded()
        } else {
            stop()
        }
    }

    private func startIfNeeded() {
        guard manager.isDeviceMotionAvailable else {
            isAvailable = false
            return
        }
        isAvailable = true
        guard !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 20.0
        hasSample = false
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let g = motion.gravity
            // Positive g.z means screen faces up / rear lens tilts down toward ground.
            let pitch = asin(max(-1, min(1, g.z))) * 180.0 / .pi
            self.pitchLock.withLock { $0 = pitch }
            // Ignore near-flat (tabletop / overhead) orientation where portrait roll is undefined.
            guard hypot(g.x, g.y) > 0.35 else {
                self.rollRadians = 0
                self.isLevel = false
                return
            }
            let angle = atan2(g.x, -g.y)
            let raw = self.landscape ? angle - (angle < 0 ? -.pi / 2 : .pi / 2) : angle
            guard raw.isFinite else { return }
            if !self.hasSample {
                self.smoothedRoll = raw
                self.hasSample = true
            } else {
                self.smoothedRoll = self.smoothedRoll * 0.72 + raw * 0.28
            }
            let clamped = max(-.pi / 4, min(.pi / 4, self.smoothedRoll))
            if abs(clamped - self.rollRadians) > 0.003 {
                self.rollRadians = clamped
            }
            let wasLevel = self.isLevel
            let nowLevel = wasLevel
                ? abs(clamped) <= self.releaseThresholdRadians
                : abs(clamped) <= self.levelThresholdRadians
            if nowLevel != wasLevel {
                self.isLevel = nowLevel
                if nowLevel { CameraHaptics.levelSnap() }
            }
        }
    }

    func stop() {
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
        hasSample = false
        rollRadians = 0
        isLevel = false
    }

    deinit {
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
    }
}
#endif
