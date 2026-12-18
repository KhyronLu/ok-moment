#if canImport(UIKit)
import SwiftUI

/// Logarithmic zoom math shared by the curved arc zoom wheel and unit tests.
/// Equal horizontal/angular travel maps to equal perceptual magnification
/// (0.5× -> 1× == 1× -> 2× == 2× -> 4× == 4× -> 8×).
enum ZoomDialMath {
    static func progress(for factor: CGFloat, in range: ClosedRange<CGFloat>) -> CGFloat {
        guard factor.isFinite, range.lowerBound > 0, range.upperBound > range.lowerBound else { return 0 }
        let clamped = min(range.upperBound, max(range.lowerBound, factor))
        let lo = log2(Double(range.lowerBound))
        let hi = log2(Double(range.upperBound))
        return CGFloat((log2(Double(clamped)) - lo) / (hi - lo))
    }

    static func factor(forProgress progress: CGFloat, in range: ClosedRange<CGFloat>) -> CGFloat {
        guard progress.isFinite, range.lowerBound > 0, range.upperBound >= range.lowerBound else { return 1 }
        let t = min(1, max(0, Double(progress)))
        let lo = log2(Double(range.lowerBound))
        let hi = log2(Double(range.upperBound))
        return CGFloat(pow(2.0, lo + t * (hi - lo)))
    }

    /// Computes a new zoom factor when rotating the curved arc wheel horizontally.
    /// Dragging left (negative translation) rotates the dial counter-clockwise -> zooms IN,
    /// matching Apple Camera's physical lens-ring feel.
    static func factorByRotating(startFactor: CGFloat, horizontalDelta: CGFloat,
                                 pointsPerOctave: CGFloat = 100,
                                 range: ClosedRange<CGFloat>) -> CGFloat {
        guard startFactor.isFinite, horizontalDelta.isFinite, pointsPerOctave > 0,
              startFactor > 0, range.lowerBound > 0, range.upperBound >= range.lowerBound else {
            return min(range.upperBound, max(range.lowerBound, 1))
        }
        let octavesDelta = Double(-horizontalDelta / pointsPerOctave)
        let target = CGFloat(Double(startFactor) * pow(2.0, octavesDelta))
        guard target.isFinite else { return range.upperBound }
        return min(range.upperBound, max(range.lowerBound, target))
    }

    /// Magnetic detent around optical lens switch-over stops prevents repeated
    /// boundary chatter (e.g. 3.97× <-> 4.03×) while dragging across a physical lens switch.
    static func snappedFactor(_ raw: CGFloat, stops: [CGFloat], thresholdLog2: Double = 0.038) -> (value: CGFloat, snappedStop: CGFloat?) {
        guard raw.isFinite, raw > 0 else { return (1, nil) }
        let targetLog = log2(Double(raw))
        var bestStop: CGFloat?
        var bestDistance = thresholdLog2
        for stop in stops where stop.isFinite && stop > 0 {
            let d = abs(targetLog - log2(Double(stop)))
            if d < bestDistance {
                bestDistance = d
                bestStop = stop
            }
        }
        if let bestStop { return (bestStop, bestStop) }
        return (raw, nil)
    }

    /// Formats magnification cleanly (e.g. 0.5×, 1×, 1.4×, 4×, 8×).
    static func formatFactor(_ factor: CGFloat) -> String {
        guard factor.isFinite, factor > 0 else { return "1×" }
        let roundedInt = factor.rounded()
        if factor >= 1 && abs(factor - roundedInt) < 0.045 {
            return "\(Int(roundedInt))×"
        }
        return String(format: "%.1f×", Double(factor))
    }

    /// Chooses which compact preset pill displays a custom continuous zoom factor (e.g. 1.4×).
    static func owningPresetID(for factor: CGFloat, in presets: [CameraZoomOption]) -> String? {
        guard factor.isFinite, !presets.isEmpty else { return nil }
        let sorted = presets.sorted { $0.displayFactor < $1.displayFactor }
        var owner = sorted.first
        for option in sorted where factor + 0.045 >= option.displayFactor {
            owner = option
        }
        return owner?.id
    }

    /// Clean, non-crowded major stops rendered around the curved arc dial (e.g. 0.5, 1, 2, 4, 8).
    /// Excludes 35mm/50mm digital main-cam crops so arc labels never collide with 1× / 2×.
    static func arcMajorStops(range: ClosedRange<CGFloat>, presets: [CameraZoomOption]) -> [CGFloat] {
        var stops: [CGFloat] = []
        for option in presets where option.id != "wide35" && option.id != "wide50" {
            let f = option.displayFactor
            if f >= range.lowerBound - 0.02 && f <= range.upperBound + 0.02 {
                stops.append(f)
            }
        }
        let landmarks: [CGFloat] = [1, 2, 4, 8]
        for mark in landmarks where mark >= range.lowerBound - 0.02 && mark <= range.upperBound + 0.02 {
            let markLog = log2(Double(mark))
            let tooClose = stops.contains { abs(log2(Double($0)) - markLog) < 0.35 }
            if !tooClose { stops.append(mark) }
        }
        return stops.sorted()
    }
}

/// Apple-inspired curved Arc Zoom Dial:
/// - Tap any focal preset pill (`0.5×`, `1×/35mm/50mm`, `2×`, `4×`) for smooth native AVFoundation ramp.
/// - Press and drag horizontally on the pill cluster to reveal the curved semi-circular darkroom dial
///   with magnification + equivalent mm labels and optical-stop magnetic detents.
/// - Uses a single stable, non-unmounting container with fixed height for the DragGesture so expanding
///   the arc NEVER cancels the active drag or fires an unintended tap back to 1× on finger lift.
struct ZoomDialControl: View {
    @ObservedObject var camera: CameraController
    let disabled: Bool
    @Binding var isWheelExpanded: Bool
    var initialExpanded: Bool = false

    @State private var isDragging = false
    @State private var dragStartFactor: CGFloat?
    @State private var dialDisplayFactor: CGFloat = 1
    @State private var lastDetentStop: CGFloat?
    @State private var lastDragEndTime: Date = .distantPast
    @State private var collapseTask: Task<Void, Never>?

    private var visiblePresets: [CameraZoomOption] {
        let main = camera.availableZoomOptions.first(where: { $0.id == camera.selectedZoomID && $0.isMainCamera })
            ?? camera.availableZoomOptions.first(where: \.isMainCamera)
        return camera.availableZoomOptions.filter { !$0.isMainCamera || $0.id == main?.id }
    }

    private var effectiveRange: ClosedRange<CGFloat> {
        let lo = min(camera.displayZoomRange.lowerBound, visiblePresets.map(\.displayFactor).min() ?? 1)
        let hi = max(camera.displayZoomRange.upperBound, visiblePresets.map(\.displayFactor).max() ?? 2)
        return max(0.25, lo)...max(max(0.25, lo) + 0.01, hi)
    }

    private var arcStops: [CGFloat] {
        ZoomDialMath.arcMajorStops(range: effectiveRange, presets: visiblePresets)
    }

    private var activeDisplayFactor: CGFloat {
        (isWheelExpanded || isDragging) ? dialDisplayFactor : camera.currentDisplayZoomFactor
    }

    private var activeCustomOwnerID: String? {
        guard camera.selectedZoomID.isEmpty else { return nil }
        return ZoomDialMath.owningPresetID(for: camera.currentDisplayZoomFactor, in: visiblePresets)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 1. Always-mounted compact preset pill cluster (NEVER unmounted mid-drag!)
            //    Touches outside this pill capsule pass through to the viewfinder focus surface.
            HStack(spacing: 4) {
                ForEach(visiblePresets) { option in
                    presetPill(option)
                }
            }
            .padding(3)
            .background(CameraPalette.surface.opacity(0.86), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.5))
            .padding(.bottom, 10)
            .opacity(isWheelExpanded ? 0 : 1)

            // 2. Curved Apple-style Arc Zoom Wheel overlays cleanly when expanded
            if isWheelExpanded {
                CurvedArcZoomWheel(
                    currentFactor: activeDisplayFactor,
                    range: effectiveRange,
                    majorStops: arcStops,
                    wideNominalMM: camera.wideNominalFocalMM ?? 24,
                    activeLensLabel: camera.activeLensLabel
                )
                .frame(height: 156)
                .contentShape(CurvedArcDomeShape())
                .onTapGesture {
                    // Absorb stray taps on the open dial without passing through or resetting zoom.
                    scheduleCollapse()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
        }
        // Fixed height guarantees the gesture host never shifts frame or unmounts when expanding.
        .frame(maxWidth: .infinity, minHeight: 156, maxHeight: 156, alignment: .bottom)
        .coordinateSpace(name: "zoomDialStage")
        .highPriorityGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named("zoomDialStage"))
                .onChanged { value in
                    guard !disabled else { return }
                    updateDrag(translationWidth: value.translation.width)
                }
                .onEnded { value in
                    guard isDragging else { return }
                    if !disabled { updateDrag(translationWidth: value.translation.width) }
                    endDrag()
                }
        )
        .disabled(disabled)
        .animation(.easeOut(duration: 0.16), value: isWheelExpanded)
        .onAppear {
            if initialExpanded && !isWheelExpanded {
                dialDisplayFactor = max(effectiveRange.lowerBound, min(effectiveRange.upperBound, camera.currentDisplayZoomFactor))
                isWheelExpanded = true
            }
        }
        .onDisappear { collapseTask?.cancel() }
    }

    private func presetPill(_ option: CameraZoomOption) -> some View {
        let exactSelected = camera.selectedZoomID == option.id
        let customOwner = activeCustomOwnerID == option.id
        let highlighted = exactSelected || customOwner
        let labelText = customOwner ? ZoomDialMath.formatFactor(camera.currentDisplayZoomFactor) : option.title
        let fg: Color = highlighted ? CameraPalette.background : CameraPalette.textPrimary
        let bg: Color = highlighted ? CameraPalette.accent : Color.clear

        return Text(labelText)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(fg)
            .padding(.horizontal, 9)
            .frame(minWidth: 34)
            .frame(height: 28)
            .background(bg, in: Capsule())
            .contentShape(Capsule())
            .onTapGesture {
                guard !disabled, !isDragging, !isWheelExpanded,
                      Date().timeIntervalSince(lastDragEndTime) > 0.25 else { return }
                collapseTask?.cancel()
                if option.isMainCamera {
                    // Only cycle 1× -> 35mm -> 50mm -> 1× when already on an exact main-camera preset.
                    // If sitting at a custom zoom (e.g. 1.4×), tapping returns cleanly to 1× wide.
                    if exactSelected, let next = camera.nextMainCameraZoomOption() {
                        camera.selectZoom(next)
                    } else if let wide = camera.availableZoomOptions.first(where: { $0.id == "wide" }) {
                        camera.selectZoom(wide)
                    }
                } else {
                    camera.selectZoom(option)
                }
                CameraHaptics.selection()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(labelText) 焦段")
            .accessibilityAddTraits(highlighted ? [.isButton, .isSelected] : .isButton)
    }

    private func updateDrag(translationWidth: CGFloat) {
        collapseTask?.cancel()
        if !isDragging {
            isDragging = true
            let current = isWheelExpanded ? dialDisplayFactor : camera.currentDisplayZoomFactor
            let clampedStart = min(effectiveRange.upperBound, max(effectiveRange.lowerBound, current))
            dragStartFactor = clampedStart
            dialDisplayFactor = clampedStart
            if !isWheelExpanded {
                isWheelExpanded = true
                CameraHaptics.selection()
            }
        }
        let start = dragStartFactor ?? camera.currentDisplayZoomFactor
        let rawFactor = ZoomDialMath.factorByRotating(
            startFactor: start,
            horizontalDelta: translationWidth,
            pointsPerOctave: 100,
            range: effectiveRange
        )
        let (snapped, hitStop) = ZoomDialMath.snappedFactor(rawFactor, stops: arcStops)
        if let hitStop, lastDetentStop != hitStop {
            lastDetentStop = hitStop
            CameraHaptics.detent()
        } else if hitStop == nil {
            lastDetentStop = nil
        }
        dialDisplayFactor = snapped
        camera.setContinuousDisplayZoom(snapped)
    }

    private func endDrag() {
        let finalFactor = dialDisplayFactor
        isDragging = false
        dragStartFactor = nil
        lastDragEndTime = Date()
        // Latch the exact final factor on hardware so it can never drift or revert.
        camera.setContinuousDisplayZoom(finalFactor)
        scheduleCollapse()
    }

    private func scheduleCollapse() {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled, !isDragging else { return }
            isWheelExpanded = false
        }
    }
}

/// Exact dome hit-test shape so touches outside the curved arc fall through to viewfinder focus.
struct CurvedArcDomeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = max(230, rect.width * 0.64)
        let center = CGPoint(x: rect.midX, y: radius + 12)
        let domeRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        return Path(ellipseIn: domeRect).intersection(Path(rect))
    }
}

/// Semi-circular Apple-style curved Arc Zoom Wheel drawn with crisp radial ticks,
/// curved magnification + equivalent mm focal labels, and a fixed 12-o'clock brass pointer.
struct CurvedArcZoomWheel: View {
    let currentFactor: CGFloat
    let range: ClosedRange<CGFloat>
    let majorStops: [CGFloat]
    let wideNominalMM: CGFloat
    let activeLensLabel: String

    private let degreesPerOctave: Double = 26.5
    private let visibleHalfAngleDeg: Double = 52.0

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let radius = max(230, w * 0.64)
            let center = CGPoint(x: w / 2, y: radius + 12)
            let currentLog = log2(Double(max(0.25, currentFactor)))
            let minLog = log2(Double(range.lowerBound))
            let maxLog = log2(Double(range.upperBound))

            ZStack {
                Canvas { context, _ in
                    // 1. Translucent curved darkroom dome backdrop with subtle bottom depth
                    let domeRect = CGRect(x: center.x - radius, y: center.y - radius,
                                          width: radius * 2, height: radius * 2)
                    let domePath = Path(ellipseIn: domeRect)
                    context.fill(
                        domePath,
                        with: .linearGradient(
                            Gradient(colors: [.black.opacity(0.60), .black.opacity(0.76)]),
                            startPoint: CGPoint(x: w / 2, y: 12),
                            endPoint: CGPoint(x: w / 2, y: h)
                        )
                    )
                    context.stroke(domePath, with: .color(.white.opacity(0.20)), lineWidth: 0.75)

                    // 2. Fine radial ticks every 0.1 octave across the valid zoom range
                    let minStep = Int(floor(minLog * 10))
                    let maxStep = Int(ceil(maxLog * 10))
                    for step in minStep...maxStep {
                        let stepLog = Double(step) / 10.0
                        guard stepLog >= minLog - 0.001 && stepLog <= maxLog + 0.001 else { continue }
                        let deltaDeg = (stepLog - currentLog) * degreesPerOctave
                        guard abs(deltaDeg) <= visibleHalfAngleDeg else { continue }
                        let rad = (deltaDeg - 90.0) * .pi / 180.0
                        let edgeFade = max(0.06, 1.0 - pow(abs(deltaDeg) / visibleHalfAngleDeg, 1.4))
                        let isHalfOctave = step % 5 == 0
                        let tickLen: CGFloat = isHalfOctave ? 14 : 9
                        let outerR = radius - 5
                        let innerR = outerR - tickLen
                        var path = Path()
                        path.move(to: CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR))
                        path.addLine(to: CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR))
                        context.stroke(path,
                                       with: .color(.white.opacity(edgeFade * (isHalfOctave ? 0.65 : 0.34))),
                                       lineWidth: isHalfOctave ? 1.1 : 0.8)
                    }

                    // 3. Major optical stops with taller ticks + smoothly rotating curved labels
                    for stop in majorStops {
                        let stopLog = log2(Double(stop))
                        let deltaDeg = (stopLog - currentLog) * degreesPerOctave
                        guard abs(deltaDeg) <= visibleHalfAngleDeg else { continue }
                        let rad = (deltaDeg - 90.0) * .pi / 180.0
                        let edgeFade = max(0.10, 1.0 - pow(abs(deltaDeg) / visibleHalfAngleDeg, 1.35))
                        let isNearCenter = abs(deltaDeg) < 1.8

                        let outerR = radius - 4
                        let innerR = outerR - 18
                        var tick = Path()
                        tick.move(to: CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR))
                        tick.addLine(to: CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR))
                        context.stroke(tick,
                                       with: .color(isNearCenter ? CameraPalette.accent : .white.opacity(edgeFade * 0.92)),
                                       lineWidth: 1.6)

                        // Smooth fade behind fixed 12-o'clock brass readout so numerals never collide or pop
                        let magAvoid = min(1.0, max(0.0, (abs(deltaDeg) - 7.5) / 5.5))
                        let magAlpha = edgeFade * magAvoid
                        if magAlpha > 0.03 {
                            let labelR = radius - 38
                            let labelPt = CGPoint(x: center.x + cos(rad) * labelR, y: center.y + sin(rad) * labelR)
                            let textStr = stop >= 1 && abs(stop - stop.rounded()) < 0.05
                                ? "\(Int(stop.rounded()))"
                                : String(format: "%.1f", Double(stop))
                            let magText = Text(textStr)
                                .font(.system(size: 13.5, weight: .semibold).monospacedDigit())
                                .foregroundColor(.white.opacity(magAlpha * 0.92))

                            var magCtx = context
                            magCtx.translateBy(x: labelPt.x, y: labelPt.y)
                            magCtx.rotate(by: .degrees(deltaDeg))
                            magCtx.draw(magText, at: .zero, anchor: .center)
                        }

                        // Equivalent MM labels sit cleanly along an inner arc with wider spacing & zero overlap
                        let mmAvoid = min(1.0, max(0.0, (abs(deltaDeg) - 5.0) / 5.5))
                        let mmAlpha = edgeFade * mmAvoid
                        if mmAlpha > 0.03 {
                            let mmR = radius - 58
                            let mmPt = CGPoint(x: center.x + cos(rad) * mmR, y: center.y + sin(rad) * mmR)
                            let mmVal = Int((wideNominalMM * stop).rounded())
                            let mmText = Text("\(mmVal)MM")
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundColor(.white.opacity(mmAlpha * 0.54))

                            var mmCtx = context
                            mmCtx.translateBy(x: mmPt.x, y: mmPt.y)
                            mmCtx.rotate(by: .degrees(deltaDeg))
                            mmCtx.draw(mmText, at: .zero, anchor: .center)
                        }
                    }

                    // 4. Fixed 12-o'clock brass downward pointer triangle right at the outer rim
                    var pointer = Path()
                    let tipY: CGFloat = 26
                    pointer.move(to: CGPoint(x: w / 2, y: tipY))
                    pointer.addLine(to: CGPoint(x: w / 2 - 4.5, y: tipY - 8.5))
                    pointer.addLine(to: CGPoint(x: w / 2 + 4.5, y: tipY - 8.5))
                    pointer.closeSubpath()
                    context.fill(pointer, with: .color(CameraPalette.accent))
                }

                // Live fixed center brass readout aligned on the magnification band (clean, never touches MM labels)
                Text(ZoomDialMath.formatFactor(currentFactor))
                    .font(.system(size: 17.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(CameraPalette.accent)
                    .position(x: w / 2, y: 50)
                    .allowsHitTesting(false)

                // Darkroom equivalent focal length + active physical lens badge in the clean lower dome belly
                HStack(spacing: 5) {
                    Text("\(Int((wideNominalMM * currentFactor).rounded()))MM")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.86))
                    Text("·")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.42))
                    Text(activeLensLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                }
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(.white.opacity(0.10), in: Capsule())
                .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.32), lineWidth: 0.5))
                .position(x: w / 2, y: h - 24)
                .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }
}
#endif
