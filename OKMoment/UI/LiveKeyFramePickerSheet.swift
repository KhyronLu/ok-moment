#if canImport(UIKit)
import SwiftUI
import UIKit

/// Darkroom Live Photo Smart Key-Frame Picker.
/// Runs on-device Vision eye-openness / expression / sharpness scoring across `original.mov`
/// and lets the user scrub a real filmstrip to choose any cover frame non-destructively.
struct LiveKeyFramePickerSheet: View {
    let record: CaptureRecord
    let store: CaptureStore
    let onCommit: (Double?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var thumbnails: [(time: Double, image: UIImage)] = []
    @State private var recommendation: LiveKeyFrameRecommendation?
    @State private var selectedTime: Double?
    @State private var previewImage: UIImage?
    @State private var loadingFilmstrip = true
    @State private var analyzingAI = true
    @State private var loadingFrame = false
    @State private var errorMessage: String?
    @State private var movieURL: URL?
    @State private var originalData: Data?
    @State private var previewTask: Task<Void, Never>?

    private var duration: Double {
        max(0.1, recommendation?.durationSeconds ?? (thumbnails.last?.time ?? 1.5))
    }

    private var currentSliderTime: Double {
        selectedTime ?? recommendation?.shutterTimeSeconds ?? (duration * 0.5)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Live graded preview of the chosen key frame
                ZStack {
                    CameraPalette.background
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    } else if let errorMessage {
                        ContentUnavailableView("无法读取实况帧", systemImage: "livephoto.slash", description: Text(errorMessage))
                    } else {
                        ProgressView("正在解析实况画面…")
                            .tint(CameraPalette.accent)
                    }

                    if loadingFrame {
                        VStack {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .tint(CameraPalette.accent)
                                    .padding(8)
                                    .background(CameraPalette.surface.opacity(0.86), in: Circle())
                                    .padding(18)
                            }
                            Spacer()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Darkroom AI Best-Frame Banner + V2 Telemetry + 35mm Filmstrip Scrubber
                VStack(spacing: 12) {
                    aiRecommendationBanner

                    if let activeCandidate = nearestEvaluatedCandidate {
                        v2TelemetryStrip(for: activeCandidate)
                    }

                    filmstripScrubber

                    // Bottom action bar: Original 12MP vs. Smart Best vs. Save Cover
                    HStack(spacing: 10) {
                        Button {
                            selectedTime = nil
                            CameraHaptics.selection()
                            refreshPreview(for: nil)
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(selectedTime == nil ? CameraPalette.background : Color.white.opacity(0.75))
                                    .frame(width: 5, height: 5)
                                Text("原快门帧 12MP")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(selectedTime == nil ? CameraPalette.background : CameraPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(selectedTime == nil ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
                            .overlay(Capsule().stroke(CameraPalette.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)

                        if let rec = recommendation, rec.improvedOverShutter, let bestTime = rec.recommendedTimeSeconds {
                            let isAtBest = selectedTime.map { abs($0 - bestTime) < 0.04 } ?? false
                            Button {
                                selectedTime = bestTime
                                CameraHaptics.detent()
                                refreshPreview(for: bestTime)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text("智能最佳帧")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(isAtBest ? CameraPalette.background : CameraPalette.accent)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(isAtBest ? CameraPalette.accent : CameraPalette.accentSoft, in: Capsule())
                                .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.45), lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer(minLength: 4)

                        Button {
                            CameraHaptics.detent()
                            onCommit(selectedTime)
                            dismiss()
                        } label: {
                            Text("设为封面")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CameraPalette.background)
                                .padding(.horizontal, 18)
                                .frame(height: 36)
                                .background(CameraPalette.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(previewImage == nil)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 20)
                .background(CameraPalette.surface)
                .overlay(alignment: .top) {
                    Rectangle().fill(CameraPalette.hairline).frame(height: 0.5)
                }
            }
            .background(CameraPalette.background.ignoresSafeArea())
            .navigationTitle("实况封面优选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(CameraPalette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(CameraPalette.textSecondary)
                }
                ToolbarItem(placement: .primaryAction) {
                    if let rec = recommendation {
                        Button {
                            selectedTime = rec.improvedOverShutter ? rec.recommendedTimeSeconds : nil
                            CameraHaptics.detent()
                            refreshPreview(for: selectedTime)
                        } label: {
                            Label("重新优选", systemImage: "wand.and.stars")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CameraPalette.accent)
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
        .task { await loadInitialData() }
        .onDisappear { previewTask?.cancel() }
    }

    private var nearestEvaluatedCandidate: LiveKeyFrameCandidate? {
        guard let candidates = recommendation?.candidates, !candidates.isEmpty else { return nil }
        if selectedTime == nil {
            return candidates.first(where: \.isOriginalShutter)
                ?? candidates.min(by: { abs($0.displayTimeSeconds - currentSliderTime) < abs($1.displayTimeSeconds - currentSliderTime) })
        }
        return candidates
            .filter { !$0.isOriginalShutter }
            .min(by: { abs($0.displayTimeSeconds - currentSliderTime) < abs($1.displayTimeSeconds - currentSliderTime) })
    }

    private func v2TelemetryStrip(for candidate: LiveKeyFrameCandidate) -> some View {
        HStack(spacing: 6) {
            if candidate.isDetectedBlink {
                telemetryBadge(icon: "eye.slash.fill", text: "检测到闭眼", tone: .warning)
            } else if let face = candidate.face, face.faceCount > 0 {
                telemetryBadge(icon: "eye.fill",
                               text: "眼神 \(Int((min(1, candidate.relativeEyeOpenness) * 100).rounded()))%",
                               tone: candidate.relativeEyeOpenness >= 0.88 ? .good : .neutral)
                telemetryBadge(icon: "face.smiling",
                               text: "神态 \(Int((face.mouthNaturalness * 100).rounded()))%",
                               tone: face.mouthNaturalness >= 0.82 ? .good : .neutral)
            }

            if candidate.pose?.handFaceOcclusion == true {
                telemetryBadge(icon: "hand.raised.slash.fill", text: "手部遮挡", tone: .warning)
            } else if candidate.isDetectedAwkwardMotion {
                telemetryBadge(icon: "figure.walk.motion", text: "动作摆动中", tone: .warning)
            } else {
                telemetryBadge(icon: "figure.stand",
                               text: candidate.isActionApex
                                   ? "定格点 \(Int((candidate.motionComposureScore * 100).rounded()))%"
                                   : "姿态稳 \(Int((candidate.motionComposureScore * 100).rounded()))%",
                               tone: candidate.isActionApex ? .good : .neutral)
            }
            Spacer(minLength: 0)
        }
    }

    private enum TelemetryTone { case good, neutral, warning }

    private func telemetryBadge(icon: String, text: String, tone: TelemetryTone) -> some View {
        let fg: Color = switch tone {
        case .good: CameraPalette.accent
        case .neutral: CameraPalette.textPrimary.opacity(0.85)
        case .warning: Color.orange
        }
        let bg: Color = switch tone {
        case .good: CameraPalette.accentSoft
        case .neutral: CameraPalette.panel
        case .warning: Color.orange.opacity(0.16)
        }
        return HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 9.5, weight: .semibold))
            Text(text).font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 8)
        .frame(height: 23)
        .background(bg, in: Capsule())
        .overlay(Capsule().stroke(fg.opacity(0.28), lineWidth: 0.5))
    }

    private var aiRecommendationBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: analyzingAI ? "sparkles" : (recommendation?.improvedOverShutter == true ? "wand.and.stars" : "checkmark.seal"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(CameraPalette.accent)
                .frame(width: 28, height: 28)
                .background(CameraPalette.accentSoft, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                if analyzingAI {
                    Text("端侧 V2 正在分析眼神、姿态与动作定格点…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CameraPalette.textPrimary)
                    Text("结合人体骨骼与帧间速度谷值，自动避开闭眼与怪动作")
                        .font(.system(size: 10.5))
                        .foregroundStyle(CameraPalette.textSecondary)
                } else if let rec = recommendation {
                    Text(rec.reason)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(CameraPalette.textPrimary)
                    Text(selectedTime == nil
                         ? String(format: "当前：原快门 12MP 高清帧 · %.2fs", rec.shutterTimeSeconds)
                         : String(format: "当前：实况定格帧 · %.2fs / %.2fs", currentSliderTime, duration))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(CameraPalette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.hairline, lineWidth: 0.5))
    }

    private var filmstripScrubber: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fraction = CGFloat(min(1, max(0, currentSliderTime / duration)))
                let thumbX = max(10, min(width - 10, fraction * width))

                ZStack(alignment: .leading) {
                    // 35mm Filmstrip strip
                    HStack(spacing: 1) {
                        if thumbnails.isEmpty {
                            ForEach(0..<10, id: \.self) { _ in
                                Rectangle()
                                    .fill(CameraPalette.panel)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        } else {
                            ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, item in
                                Image(uiImage: item.image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipped()
                            }
                        }
                    }
                    .frame(height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.18), lineWidth: 0.5))

                    // Original shutter timestamp dot (silver)
                    if let shutter = recommendation?.shutterTimeSeconds {
                        let sx = max(6, min(width - 6, CGFloat(shutter / duration) * width))
                        Circle()
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 6, height: 6)
                            .shadow(color: .black.opacity(0.7), radius: 2)
                            .position(x: sx, y: 6)
                            .allowsHitTesting(false)
                    }

                    // Smart Best-Frame star marker (warm brass)
                    if let rec = recommendation, rec.improvedOverShutter, let best = rec.recommendedTimeSeconds {
                        let bx = max(8, min(width - 8, CGFloat(best / duration) * width))
                        Image(systemName: "star.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(CameraPalette.accent)
                            .shadow(color: .black.opacity(0.85), radius: 2)
                            .position(x: bx, y: 46)
                            .allowsHitTesting(false)
                    }

                    // Tactile darkroom frame selector frame
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(CameraPalette.accent, lineWidth: 2)
                        .background(CameraPalette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                        .frame(width: 20, height: 58)
                        .shadow(color: .black.opacity(0.6), radius: 4)
                        .position(x: thumbX, y: 26)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let t = Double(max(0, min(1, value.location.x / width))) * duration
                            // Soft magnetic snap to AI recommended frame or original shutter
                            if let rec = recommendation, rec.improvedOverShutter, let best = rec.recommendedTimeSeconds,
                               abs(t - best) < duration * 0.035 {
                                if selectedTime != best { CameraHaptics.detent() }
                                selectedTime = best
                                refreshPreview(for: best)
                            } else if let shutter = recommendation?.shutterTimeSeconds, abs(t - shutter) < duration * 0.03 {
                                if selectedTime != nil { CameraHaptics.selection() }
                                selectedTime = nil
                                refreshPreview(for: nil)
                            } else {
                                selectedTime = t
                                refreshPreview(for: t)
                            }
                        }
                )
            }
            .frame(height: 60)

            HStack {
                HStack(spacing: 4) {
                    Circle().fill(Color.white.opacity(0.85)).frame(width: 5, height: 5)
                    Text("原快门")
                }
                if recommendation?.improvedOverShutter == true {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill").font(.system(size: 7)).foregroundStyle(CameraPalette.accent)
                        Text("智能优选")
                    }
                    .padding(.leading, 8)
                }
                Spacer()
                Text("左右滑动挑选任意瞬间")
            }
            .font(.system(size: 10))
            .foregroundStyle(CameraPalette.textSecondary)
        }
    }

    private func loadInitialData() async {
        selectedTime = LivePhotoKeyFrame.time(in: record.stack)
        do {
            let still = try await store.original(for: record)
            let movie = try await store.movie(for: record)
            originalData = still
            movieURL = movie

            refreshPreview(for: selectedTime)

            async let stripTask = LiveKeyFrameSelector.filmstripThumbnails(from: movie, count: 12, maxDimension: 140)
            async let recTask = LiveKeyFrameSelector.selectBestFrame(stillData: still, movieURL: movie)

            if let strip = try? await stripTask {
                thumbnails = strip.map { ($0.time, UIImage(cgImage: $0.image)) }
                loadingFilmstrip = false
            }
            let rec = try await recTask
            recommendation = rec
            analyzingAI = false
            // If no custom frame was saved yet and AI found a strictly better frame, pre-highlight it!
            if selectedTime == nil, rec.improvedOverShutter, let best = rec.recommendedTimeSeconds {
                selectedTime = best
                refreshPreview(for: best)
            }
        } catch {
            analyzingAI = false
            loadingFilmstrip = false
            errorMessage = error.localizedDescription
        }
    }

    private func refreshPreview(for keyTime: Double?) {
        previewTask?.cancel()
        guard let originalData, let movieURL else { return }
        let recipe = record.recipeSnapshot
        let stack = LivePhotoKeyFrame.applying(keyTime, to: record.stack)
        loadingFrame = true
        previewTask = Task {
            do {
                let sourceData: Data
                if let keyTime, let extracted = try await LivePhotoRenderer.extractFrameJPEG(from: movieURL, at: keyTime) {
                    sourceData = extracted
                } else {
                    sourceData = originalData
                }
                try Task.checkCancellation()
                let rendered = try await RenderWorker.shared.preview(sourceData, recipe: recipe, stack: stack, maxDimension: 1200)
                try Task.checkCancellation()
                previewImage = rendered
                loadingFrame = false
            } catch is CancellationError {
                // Superseded by newer scrub timestamp.
            } catch {
                loadingFrame = false
            }
        }
    }
}
#endif
