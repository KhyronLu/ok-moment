import CoreImage
import CoreVideo
import SwiftUI

/// Non-publishing runtime container so high-frequency 20Hz HorizonLevelMonitor
/// and ViewfinderServices updates never invalidate the root CameraScreen or top bar.
@MainActor
private final class CameraScreenRuntime: ObservableObject {
    let services: ViewfinderServices
    let levelMonitor = HorizonLevelMonitor()
    let poseDirector = PoseDirectorMonitor()

    init(recipes: [CameraRecipe]) {
        self.services = ViewfinderServices(recipes: recipes)
    }
}

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var model: CaptureModel
    @StateObject private var runtime: CameraScreenRuntime
    @StateObject private var geminiSettings = GeminiSettingsModel()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("okmoment.autoAdjustEnabled") private var autoAdjustEnabled = true
    @AppStorage("okmoment.smartLiveCover") private var smartLiveCover = true
    @AppStorage("okmoment.poseDirectorEnabled") private var poseDirectorEnabled = false
    @AppStorage("okmoment.histogram") private var showHistogram = false
    @AppStorage("okmoment.waistMode") private var automaticWaist = true
    @State private var hasSystemBar = false
    @State private var partiallyOpen = false
    @State private var hingeAvailable = false
    @AppStorage("okmoment.aspectRatio") private var aspectRatioRaw = CameraAspectRatio.fourThree.rawValue
    @AppStorage("okmoment.showGrid") private var showGrid = true
    @AppStorage("okmoment.showHorizonLevel") private var showHorizonLevel = true
    @AppStorage("okmoment.timerSeconds") private var timerSeconds = CameraTimerMode.off.rawValue
    @AppStorage("okmoment.beautyRemovedResetV1") private var beautyRemovedResetV1 = false

    private var services: ViewfinderServices { runtime.services }
    private var levelMonitor: HorizonLevelMonitor { runtime.levelMonitor }
    private var poseDirector: PoseDirectorMonitor { runtime.poseDirector }

    @State private var showingRoll = false
    @State private var showingSettings = false
    @State private var showingFilmPicker = false
    @State private var showingTuning = false
    @State private var showingAssistant = false
    @AppStorage("okmoment.showFilmThumbnails") private var showFilmThumbnails = false
    @State private var adjustmentSection = 0
    @State private var outerPreviewEnabled = false
    @State private var outerPreviewAvailable = false
    @State private var duoTab: DuoStudioTab = .filmLab
    @State private var isStudioLandscape = false

    @State private var focusPoint: CGPoint?
    @State private var focusGeneration = 0
    @State private var exposureStart: Float?
    @State private var isAdjustingEV = false
    @State private var isLongPressing = false
    @State private var isPinching = false

    @State private var countdownRemaining: Int?
    @State private var countdownTask: Task<Void, Never>?
    @State private var shutterFlash = false
    @State private var shutterPressed = false
    @State private var isZoomWheelExpanded = false
    @State private var previewSize = CGSize.zero

    private var isDemoZoomWheel: Bool {
        #if DEBUG
        return model.isDemo && ProcessInfo.processInfo.arguments.contains("--demo-zoom-wheel")
        #else
        return false
        #endif
    }

    init() {
        let capture = CaptureModel()
        _model = StateObject(wrappedValue: capture)
        _runtime = StateObject(wrappedValue: CameraScreenRuntime(recipes: capture.recipes))
    }

    private var aspectRatio: CameraAspectRatio {
        CameraAspectRatio(rawValue: aspectRatioRaw) ?? .fourThree
    }

    private var timerMode: CameraTimerMode {
        CameraTimerMode(rawValue: timerSeconds) ?? .off
    }

    private var isViewfinderActive: Bool {
        !showingRoll && !showingSettings && scenePhase == .active
    }

    private func demoFlag(_ name: String) -> Bool {
        #if DEBUG
        return model.isDemo && ProcessInfo.processInfo.arguments.contains(name)
        #else
        return false
        #endif
    }
    private var metering: Bool { showHistogram || demoFlag("--demo-histogram") }
    private var waist: Bool { (partiallyOpen && automaticWaist) || demoFlag("--demo-waist") }

    private var shutterDisabled: Bool {
        model.busy || camera.configuringLive || model.store == nil || model.recipes.isEmpty ||
            (!model.isDemo && (!camera.isRunning || !camera.isOrientationReady || camera.isSwitchingZoom || CameraController.usesNativePreview))
    }

    private func activateDuoItem(_ item: DuoStudioTab) {
        CameraHaptics.selection()
        if isStudioLandscape { duoTab = item; return }
        switch item {
        case .filmLab: showingTuning = true
        case .instantRoll: showingRoll = true
        case .aiStudio: showingAssistant = true
        }
    }

    private var activeDuoItem: DuoStudioTab? {
        if isStudioLandscape { return duoTab }
        if showingRoll { return .instantRoll }
        if showingAssistant { return .aiStudio }
        if showingTuning || showingFilmPicker { return .filmLab }
        return nil
    }

    private var cameraWorkspace: some View {
        GeometryReader { rootGeo in
            let layout = CameraWorkspace(size: rootGeo.size, waist: waist)
            Group {
                switch layout {
                case .waistPortrait, .waistLandscape:
                    waistView(rootGeo.size, insets: rootGeo.safeAreaInsets)
                case .studio:
                    HStack(spacing: 0) {
                        DuoLeftStudioPane(model: model, camera: camera, services: services,
                            geminiSettings: geminiSettings, selectedTab: $duoTab,
                            autoAdjustEnabled: $autoAdjustEnabled, showLiveFilmPreviews: $showFilmThumbnails,
                            onOpenFullRoll: { showingRoll = true })
                        .frame(width: min(344, max(274, rootGeo.size.width * 0.35)))
                        cameraColumn(landscape: true)
                    }
                case .landscape:
                    cameraColumn(landscape: true)
                case .portrait:
                    cameraColumn(landscape: false)
                }
            }
            .frame(width: rootGeo.size.width, height: rootGeo.size.height)
            .onChange(of: layout, initial: true) { _, value in
                levelMonitor.setLandscape(value.horizontal)
                updateStudioState(value == .studio)
            }
        }
    }

    private func cameraColumn(landscape: Bool) -> some View {
        VStack(spacing: 0) {
            topUtilityBar
            viewfinderStage(landscape: landscape)
            shutterDeck.frame(maxWidth: 560)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var body: some View {
        Group {
            if #available(iOS 27.1, *) {
                DuoSystemBar(selected: activeDuoItem, outerAvailable: outerPreviewAvailable,
                    outerEnabled: $outerPreviewEnabled, barVisible: $hasSystemBar,
                    activate: activateDuoItem) { cameraWorkspace }
            } else { cameraWorkspace }
        }
        .observeCameraHinge { available, partial in
            if available { CameraOrientationPolicy.enableDuoRotation() }
            hingeAvailable = available
            partiallyOpen = partial
        }
        .background(CameraPalette.background.ignoresSafeArea())
        .foregroundStyle(CameraPalette.textPrimary)
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
        .duoOuterCameraPreview(
            isEnabled: $outerPreviewEnabled,
            isAvailable: $outerPreviewAvailable,
            frames: model.frames,
            poseDirector: poseDirector,
            isActive: camera.isRunning && camera.isOrientationReady && isViewfinderActive,
            isDemo: model.isDemo,
            demoImage: model.demoImage,
            recipeShortCode: model.selectedRecipe.shortCode,
            recipeSwatch: model.selectedRecipe.filmSwatchColor,
            countdownRemaining: countdownRemaining,
            shutterFlash: shutterFlash
        )
        .task {
            #if DEBUG
            // Hosted unit tests inject their own stores and frames. Never request camera
            // permission or start recovering real exports from the test host's root view.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
            #endif
            if !beautyRemovedResetV1 {
                model.clearBeautyOverrideForCameraFocus()
                beautyRemovedResetV1 = true
            }
            camera.onFrame = { [frames = model.frames, services, poseDirector = runtime.poseDirector, levelMonitor = runtime.levelMonitor] buffer in
                frames.updateFrame(buffer)
                if let frame = frames.snapshot() {
                    services.submit(pixelBuffer: buffer, recipe: frame.recipe, stack: frame.stack)
                }
                poseDirector.submit(pixelBuffer: buffer, downwardPitchDegrees: levelMonitor.currentDownwardPitchDegrees)
            }
            poseDirector.onAutoShutter = {
                guard !shutterDisabled, countdownRemaining == nil else { return }
                fireCaptureNow()
            }
            camera.onPhysicalLensChange = { [frames = model.frames] in frames.beginLensTransition() }
            camera.onFramesInvalidated = { [frames = model.frames] in frames.clear() }
            services.onQualityChange = { [frames = model.frames] quality in
                frames.setQuality(quality)
            }
            model.smartLiveCoverEnabled = smartLiveCover
            services.updateContext(recipe: model.selectedRecipe, stack: model.stack)
            services.setAutoAdjustEnabled(autoAdjustEnabled)
            services.setHistogramEnabled(metering)
            if demoFlag("--demo-strength") { model.setStrength(0.37) }
            if demoFlag("--demo-tuning") { showingTuning = true }
            if demoFlag("--demo-pose") { poseDirectorEnabled = true }
            if demoFlag("--demo-settings") { showingSettings = true }
            syncThumbnailDemand()
            updateActivity()
            refreshDemo()
            await model.loadRecords()
        }
        .onDisappear {
            cancelCountdown()
            camera.stop()
            model.frames.clear()
            services.setActive(false)
            levelMonitor.stop()
            poseDirector.update(enabled: false, active: false)
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: smartLiveCover) { _, enabled in model.smartLiveCoverEnabled = enabled }
        .onChange(of: poseDirectorEnabled) { _, enabled in
            poseDirector.update(enabled: enabled, active: isViewfinderActive && !model.isDemo)
            levelMonitor.update(enabled: showHorizonLevel || enabled, active: isViewfinderActive && !model.isDemo)
        }
        .onChange(of: scenePhase) { _, _ in updateActivity() }
        .onChange(of: showingRoll) { _, presented in
            if presented { cancelCountdown() }
            updateActivity()
            if !presented { Task { await model.loadRecords() } }
        }
        .onChange(of: showingSettings) { _, presented in
            if presented { cancelCountdown() }
            updateActivity()
        }
        .onChange(of: model.stack) { _, _ in
            services.updateContext(recipe: model.selectedRecipe, stack: model.stack)
            refreshDemo()
        }
        .onChange(of: metering) { _, enabled in
            services.setHistogramEnabled(enabled)
            refreshDemo()
        }
        .onChange(of: autoAdjustEnabled) { _, enabled in
            services.setAutoAdjustEnabled(enabled)
        }
        .onChange(of: showingFilmPicker) { _, _ in syncThumbnailDemand() }
        .onChange(of: showFilmThumbnails) { _, _ in syncThumbnailDemand() }
        .onChange(of: duoTab) { _, _ in syncThumbnailDemand() }
        .onChange(of: showHorizonLevel) { _, _ in
            levelMonitor.update(enabled: showHorizonLevel || poseDirectorEnabled, active: isViewfinderActive && !model.isDemo)
        }
        .task(id: model.isDemo && isViewfinderActive && (autoAdjustEnabled || metering)) {
            guard model.isDemo, isViewfinderActive, autoAdjustEnabled || metering else { return }
            while !Task.isCancelled {
                refreshDemo()
                do { try await Task.sleep(for: .milliseconds(700)) } catch { break }
            }
        }
        .fullScreenCover(isPresented: $showingRoll) {
            CameraRollScreen(capture: model, onClose: { showingRoll = false })
        }
        .fullScreenCover(isPresented: $showingSettings) {
            CameraSettingsScreen(
                capture: model,
                poseDirector: poseDirector,
                geminiSettings: geminiSettings,
                poseDirectorEnabled: $poseDirectorEnabled,
                smartLiveCover: $smartLiveCover,
                aspectRatioRaw: $aspectRatioRaw,
                showGrid: $showGrid,
                showHorizonLevel: $showHorizonLevel,
                showHistogram: $showHistogram,
                autoAdjustEnabled: $autoAdjustEnabled,
                showFilmThumbnails: $showFilmThumbnails,
                outerPreviewEnabled: $outerPreviewEnabled,
                automaticWaist: $automaticWaist,
                outerPreviewAvailable: outerPreviewAvailable,
                hingeAvailable: hingeAvailable,
                recordCount: model.records.count,
                onOpenAssistant: { activateDuoItem(.aiStudio) },
                onOpenRoll: { showingRoll = true },
                onClose: { showingSettings = false }
            )
        }
        .sheet(isPresented: $showingFilmPicker) { filmSheet }
        .sheet(isPresented: $showingTuning) { tuningSheet }
        .sheet(isPresented: $showingAssistant) { assistantSheet }
        .alert("暂时无法完成", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("好") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private func updateStudioState(_ studio: Bool) {
        guard isStudioLandscape != studio else { return }
        isStudioLandscape = studio
        if studio && (showingTuning || showingFilmPicker) {
            duoTab = .filmLab
            showingTuning = false
            showingFilmPicker = false
        }
        syncThumbnailDemand()
    }

    private func syncThumbnailDemand() {
        let needsLiveThumbs = showFilmThumbnails && (showingFilmPicker || (isStudioLandscape && duoTab == .filmLab))
        services.setThumbnailsEnabled(needsLiveThumbs)
        if needsLiveThumbs { refreshDemo() }
    }

    // MARK: - Top Utility Strip

    private func waistView(_ size: CGSize, insets: EdgeInsets) -> some View {
        let across = size.width > size.height
        // Split at the physical center, accounting for the asymmetric status bar inset.
        let splitX = (size.width + insets.trailing - insets.leading) / 2
        let splitY = (size.height + insets.bottom - insets.top) / 2
        let layout = across ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            viewfinderStage(landscape: across)
                .frame(width: across ? splitX : size.width, height: across ? size.height : splitY)
            VStack(spacing: 4) {
                topUtilityBar
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("腰平取景", systemImage: "viewfinder").font(.caption)
                                .foregroundStyle(CameraPalette.textSecondary)
                            Text(model.selectedRecipe.name).font(.headline).lineLimit(1)
                            Spacer()
                            FilmMemoryButton(model: model)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                                 count: !across && size.width >= 620 ? 8 : 4), spacing: 6) {
                            ForEach(model.recipes) { recipe in
                                Button { model.select(recipe) } label: {
                                    HStack(spacing: 6) {
                                        Circle().fill(recipe.filmSwatchColor).frame(width: 8, height: 8)
                                        Text(recipe.shortCode).font(.caption.monospaced()).lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(
                                        recipe == model.selectedRecipe ? CameraPalette.accent : .clear))
                                }
                                .accessibilityLabel(recipe.name)
                            }
                        }
                        if !model.selectedRecipe.isOriginal {
                            ParameterSlider(title: "配方强度", value: Binding(get: { model.stack.recipeStrength },
                                set: model.setStrength), range: 0...1, neutral: model.selectedRecipe.defaultStrength)
                        }
                        if across { FilmStyleStrip(binding: liveTweak) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                }
                shutterDeck
            }
            .frame(width: across ? size.width - splitX : size.width, height: across ? size.height : size.height - splitY)
        }
    }

    private var topUtilityBar: some View {
        HStack(spacing: 10) {
            // Left: Editorial Rangefinder Wordmark + Machined Aspect Ratio Pill
            HStack(spacing: 10) {
                Text("OK")
                    .font(.system(size: 17, weight: .semibold, design: .serif))
                    .tracking(1.0)
                    .foregroundStyle(CameraPalette.accent)

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 0.75, height: 13)

                Button {
                    aspectRatioRaw = aspectRatio.next.rawValue
                    CameraHaptics.selection()
                } label: {
                    Text(aspectRatio.label)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .tracking(0.3)
                        .foregroundStyle(CameraPalette.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(CameraPalette.surface, in: Capsule())
                        .overlay(Capsule().stroke(CameraPalette.bevelStroke, lineWidth: 0.6))
                        .contentShape(Capsule())
                }
                .buttonStyle(TactileControlButtonStyle())
                .accessibilityLabel("画幅比例 \(aspectRatio.label)")
            }

            Spacer(minLength: 8)

            // Right: Smoked Anodized Control Instrument Tray (Live Photo, Flash, Timer, Gemini, More)
            HStack(spacing: 2) {
                // Live Photo quick toggle right beside Flash & Gemini on all devices
                let liveSupported = camera.supportsLive || model.isDemo
                Button {
                    guard !model.isDemo else {
                        CameraHaptics.selection()
                        return
                    }
                    CameraHaptics.selection()
                    camera.setLiveEnabled(!camera.liveEnabled)
                } label: {
                    ZStack {
                        Image(systemName: camera.liveEnabled ? "livephoto" : "livephoto.slash")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(camera.liveEnabled ? CameraPalette.accent : CameraPalette.textSecondary)
                            .symbolEffect(.pulse, isActive: camera.configuringLive)
                    }
                    .frame(width: 38, height: 34)
                    .background(camera.liveEnabled ? CameraPalette.accentSoft : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(TactileControlButtonStyle())
                .disabled(!liveSupported || model.busy || camera.configuringLive)
                .opacity(liveSupported ? 1 : 0.32)
                .accessibilityLabel(camera.liveEnabled ? "关闭实况照片" : "开启实况照片")

                // Flash toggle
                Button {
                    camera.cycleFlashMode()
                    CameraHaptics.selection()
                } label: {
                    Image(systemName: camera.flashMode.systemImage)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(camera.flashMode == .off ? CameraPalette.textSecondary : CameraPalette.accent)
                        .frame(width: 36, height: 34)
                        .background(camera.flashMode != .off ? CameraPalette.accentSoft : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(TactileControlButtonStyle())
                .disabled(!camera.supportsFlash && !model.isDemo)
                .opacity((camera.supportsFlash || model.isDemo) ? 1 : 0.32)
                .accessibilityLabel("闪光灯：\(camera.flashMode.label)")

                // Timer toggle
                Button {
                    timerSeconds = timerMode.next.rawValue
                    CameraHaptics.selection()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "timer")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(timerMode == .off ? CameraPalette.textSecondary : CameraPalette.accent)
                        if let badge = timerMode.shortBadge {
                            Text(badge)
                                .font(.system(size: 7.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(CameraPalette.background)
                                .padding(.horizontal, 3)
                                .padding(.vertical, 1)
                                .background(CameraPalette.accent, in: Capsule())
                                .offset(x: 6, y: -5)
                        }
                    }
                    .frame(width: 36, height: 34)
                    .background(timerMode != .off ? CameraPalette.accentSoft : Color.clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(TactileControlButtonStyle())
                .accessibilityLabel("倒计时：\(timerMode.label)")

                // Pose Director quick toggle switch (works on 18 Pro + Duo main & outer screens)
                Button {
                    poseDirectorEnabled.toggle()
                    CameraHaptics.selection()
                } label: {
                    Image(systemName: poseDirectorEnabled ? "figure.stand.line.dotted.figure.stand" : "figure.stand")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(poseDirectorEnabled ? CameraPalette.accent : CameraPalette.textSecondary)
                        .frame(width: 36, height: 34)
                        .background(poseDirectorEnabled ? CameraPalette.accentSoft : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(TactileControlButtonStyle())
                .accessibilityLabel(poseDirectorEnabled ? "关闭 AI 摆姿引导" : "开启 AI 摆姿引导")

                if outerPreviewAvailable && !hasSystemBar {
                    Button {
                        outerPreviewEnabled.toggle()
                        CameraHaptics.selection()
                    } label: {
                        Image(systemName: outerPreviewEnabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(outerPreviewEnabled ? CameraPalette.accent : CameraPalette.textSecondary)
                            .frame(width: 36, height: 34)
                            .background(outerPreviewEnabled ? CameraPalette.accentSoft : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(TactileControlButtonStyle())
                    .accessibilityLabel(outerPreviewEnabled ? "关闭外屏双显预览" : "开启外屏双显预览")
                }

                if !hasSystemBar {
                    Button {
                        activateDuoItem(.aiStudio)
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(geminiSettings.hasKey ? CameraPalette.accent : CameraPalette.textSecondary)
                            .frame(width: 36, height: 34)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(TactileControlButtonStyle())
                    .accessibilityLabel("Gemini 拍摄助手与灵感")
                }

                // Subtle hairline divider inside the instrument tray before overflow menu
                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 0.5, height: 16)
                    .padding(.horizontal, 1)

                Button {
                    showingSettings = true
                    CameraHaptics.selection()
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(CameraPalette.textPrimary.opacity(0.85))
                        .frame(width: 36, height: 34)
                        .contentShape(Capsule())
                }
                .buttonStyle(TactileControlButtonStyle())
                .accessibilityLabel("相机与取景设置")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(CameraPalette.surface.opacity(0.95), in: Capsule())
            .overlay(Capsule().stroke(CameraPalette.bevelStroke, lineWidth: 0.6))
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }

    // MARK: - Framed Viewfinder Stage

    private func viewfinderStage(landscape: Bool) -> some View {
        GeometryReader { container in
            let available = CGSize(width: max(1, container.size.width - 12), height: max(1, container.size.height - 8))
            let stageSize = aspectRatio.fittedSize(in: available, landscape: landscape)

            ZStack {
                CameraPalette.background

                ZStack {
                    Color(white: 0.05)

                    if model.isDemo, let image = model.demoImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: stageSize.width, height: stageSize.height)
                            .clipped()
                    } else if CameraController.usesNativePreview {
                        NativeCameraPreview(session: camera.session, isRunning: camera.isRunning)
                            .frame(width: stageSize.width, height: stageSize.height)
                    } else {
                        FilteredCameraPreview(
                            frames: model.frames,
                            session: camera.session,
                            isRunning: camera.isRunning,
                            isActive: camera.isRunning && camera.isOrientationReady && isViewfinderActive,
                            onConnectionAngle: { source, angle in camera.setConnectionAngle(from: source, angle: angle) },
                            onPreviewFrame: { [services] id in services.recordPreviewFrame(id: id) }
                        )
                        .frame(width: stageSize.width, height: stageSize.height)
                    }

                    if isViewfinderActive && (model.isDemo || (camera.isRunning && camera.isOrientationReady)) {
                        FramingImage(reference: model.framing, size: stageSize)
                    }

                    // Framing overlays (isolated leaf view keeps 20Hz motion off root CameraScreen)
                    if showGrid {
                        RuleOfThirdsGrid()
                            .allowsHitTesting(false)
                    }
                    HorizonLevelOverlay(monitor: levelMonitor, enabled: showHorizonLevel)
                        .allowsHitTesting(false)

                    // Optical shutter blink
                    if shutterFlash {
                        Color.black.opacity(0.82)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }

                    // Touch & pinch gesture surface mapped 1:1 to visible stageSize
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(focusAndExposureGesture(size: stageSize))
                        .simultaneousGesture(longPressLockGesture(size: stageSize))
                        .simultaneousGesture(pinchZoomGesture)

                    // AI Pose Director silhouette & template bar (dormant when toggle is OFF)
                    PoseDirectorViewfinderOverlay(
                        monitor: poseDirector,
                        isZoomWheelOpen: isZoomWheelExpanded || isDemoZoomWheel
                    )

                    // Focus reticle + EV meter
                    if let point = focusPoint {
                        focusReticle(at: point, in: stageSize)
                    }

                    // Countdown numeral overlay
                    if let remaining = countdownRemaining {
                        Text("\(remaining)")
                            .font(.system(size: 76, weight: .light, design: .serif).monospacedDigit())
                            .foregroundStyle(CameraPalette.accent)
                            .frame(width: 124, height: 124)
                            .background(.black.opacity(0.55), in: Circle())
                            .overlay(Circle().stroke(CameraPalette.accent.opacity(0.6), lineWidth: 1))
                            .allowsHitTesting(false)
                    }

                    // Floating frame chrome (AE/AF lock badge, pinch readout, auto-adjust, fixed-host zoom dial)
                    ZStack(alignment: .bottom) {
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                if camera.liveEnabled {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(CameraPalette.accent)
                                            .frame(width: 5, height: 5)
                                            .shadow(color: CameraPalette.accent.opacity(0.75), radius: 3)
                                        Text(camera.liveAudio ? "LIVE" : "LIVE · 静音")
                                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                                            .tracking(0.8)
                                            .foregroundStyle(CameraPalette.accent)
                                    }
                                    .padding(.horizontal, 9)
                                    .frame(height: 22)
                                    .background(CameraPalette.background.opacity(0.66), in: Capsule())
                                    .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.36), lineWidth: 0.5))
                                    .allowsHitTesting(false)
                                }
                                if camera.isFocusExposureLocked {
                                    Button {
                                        camera.unlockFocusExposure()
                                        focusPoint = nil
                                        CameraHaptics.selection()
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "lock.fill").font(.system(size: 9))
                                            Text("AE/AF 锁定").font(.system(size: 10.5, weight: .semibold))
                                        }
                                        .foregroundStyle(CameraPalette.background)
                                        .padding(.horizontal, 10)
                                        .frame(height: 23)
                                        .background(CameraPalette.accent, in: Capsule())
                                    }
                                    .buttonStyle(TactileControlButtonStyle())
                                }
                                Spacer(minLength: 0)
                                LiveHistogramOverlay(services: services, enabled: metering, hidden: isPinching)
                                if isPinching {
                                    Text(String(format: "%.1f×", Double(camera.currentDisplayZoomFactor)))
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(CameraPalette.accent)
                                        .padding(.horizontal, 10)
                                        .frame(height: 24)
                                        .background(CameraPalette.surface.opacity(0.88), in: Capsule())
                                        .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.45), lineWidth: 0.5))
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 10)

                            if !isZoomWheelExpanded && !isDemoZoomWheel && countdownRemaining == nil {
                                FramingControls(reference: model.framing)
                            }

                            Spacer(minLength: 0)

                            AdjustmentPromptOverlay(services: services, model: model, enabled: autoAdjustEnabled && !poseDirectorEnabled)
                                .padding(.bottom, (!camera.availableZoomOptions.isEmpty && !model.isDemo) ? 54 : 10)
                                .opacity((isZoomWheelExpanded || isDemoZoomWheel) ? 0 : 1)
                                .allowsHitTesting(!(isZoomWheelExpanded || isDemoZoomWheel))
                        }

                        if !camera.availableZoomOptions.isEmpty && !model.isDemo {
                            ZoomDialControl(
                                camera: camera,
                                disabled: model.busy || camera.isSwitchingZoom,
                                isWheelExpanded: $isZoomWheelExpanded
                            )
                        } else if isDemoZoomWheel {
                            CurvedArcZoomWheel(
                                currentFactor: 1.4,
                                range: 0.5...10.0,
                                majorStops: [0.5, 1, 2, 4, 8],
                                wideNominalMM: 24,
                                activeLensLabel: "主摄"
                            )
                            .frame(height: 156)
                            .allowsHitTesting(false)
                        }
                    }

                    // Permission / error overlay
                    if let message = camera.message, !model.isDemo {
                        VStack(spacing: 14) {
                            Image(systemName: "camera.aperture")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(CameraPalette.accent)
                            Text(message)
                                .font(.subheadline)
                                .foregroundStyle(CameraPalette.textPrimary)
                                .multilineTextAlignment(.center)
                            if camera.permissionDenied {
                                Button("前往设置") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        UIApplication.shared.open(url)
                                    }
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CameraPalette.background)
                                .padding(.horizontal, 18)
                                .frame(height: 36)
                                .background(CameraPalette.accent, in: Capsule())
                            } else {
                                Button("重试") { camera.start() }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CameraPalette.background)
                                    .padding(.horizontal, 18)
                                    .frame(height: 36)
                                    .background(CameraPalette.accent, in: Capsule())
                            }
                        }
                        .padding(24)
                        .background(CameraPalette.surface.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(CameraPalette.hairline, lineWidth: 0.5))
                        .padding(24)
                    }
                }
                .frame(width: stageSize.width, height: stageSize.height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(CameraPalette.bevelStroke, lineWidth: 0.65)
                )
                .overlay(ViewfinderCornerMarks().allowsHitTesting(false))
                .animation(.easeInOut(duration: 0.2), value: aspectRatio)
            }
            .frame(width: container.size.width, height: container.size.height)
            .onAppear { updatePreviewSize(stageSize) }
            .onChange(of: stageSize) { _, size in updatePreviewSize(size) }
        }
    }

    private func focusReticle(at point: CGPoint, in size: CGSize) -> some View {
        let locked = camera.isFocusExposureLocked
        let color: Color = locked ? CameraPalette.accent : Color.white.opacity(0.92)
        return ZStack {
            RoundedRectangle(cornerRadius: 2)
                .stroke(color, lineWidth: locked ? 1.5 : 1)
                .frame(width: locked ? 64 : 56, height: locked ? 64 : 56)
                .position(point)
            if isAdjustingEV {
                let showLeft = point.x > size.width - 74
                let offsetX = showLeft ? point.x - 46 : point.x + 46
                VStack(spacing: 4) {
                    Image(systemName: "sun.max.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(CameraPalette.accent)
                    Text(String(format: "%+.1f", camera.exposureBias))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CameraPalette.accent)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(CameraPalette.surface.opacity(0.84), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CameraPalette.accent.opacity(0.45), lineWidth: 0.5))
                .position(x: min(size.width - 30, max(30, offsetX)), y: min(size.height - 30, max(30, point.y)))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Mechanical Single-Row Shutter Deck

    private var shutterDeck: some View {
        let bezelColors: [Color] = (countdownRemaining != nil || camera.liveEnabled)
            ? [CameraPalette.accent, CameraPalette.accent.opacity(0.62)]
            : [Color.white.opacity(0.95), Color.white.opacity(0.54)]

        return VStack(spacing: 8) {
            ZStack {
                // Strictly pixel-dead-center machined optical shutter (DEC-016 & BUG-007).
                Button {
                    handleShutterTap()
                } label: {
                    ZStack {
                        // Subtle recessed machined housing shadow
                        Circle()
                            .fill(CameraPalette.surface)
                            .frame(width: 76, height: 76)

                        // Outer brushed metallic / champagne-brass bezel ring
                        Circle()
                            .stroke(
                                LinearGradient(colors: bezelColors, startPoint: .top, endPoint: .bottom),
                                lineWidth: 2.5
                            )
                            .frame(width: 74, height: 74)

                        if countdownRemaining != nil {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(CameraPalette.accent)
                                .frame(width: 24, height: 24)
                        } else {
                            // Tactile ivory shutter plunger with top-lit specular sheen
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [Color.white, Color(white: 0.90)],
                                        center: UnitPoint(x: 0.5, y: 0.28),
                                        startRadius: 2,
                                        endRadius: 34
                                    )
                                )
                                .frame(width: 60, height: 60)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
                                )
                                .scaleEffect(shutterPressed ? 0.88 : 1.0)
                                .animation(.spring(response: 0.22, dampingFraction: 0.72), value: shutterPressed)

                            if model.busy {
                                ProgressView().tint(CameraPalette.background)
                            }
                        }
                    }
                    .frame(width: 80, height: 80)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(countdownRemaining != nil ? "取消倒计时" : "拍照")
                .disabled(countdownRemaining == nil && shutterDisabled)

                HStack(spacing: 0) {
                    // Left: Film Slide Roll Entry
                    Button {
                        showingRoll = true
                        CameraHaptics.selection()
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            Group {
                                if let latest = model.lastImage {
                                    Image(uiImage: latest)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    ZStack {
                                        CameraPalette.surface
                                        Image(systemName: "photo.stack")
                                            .font(.system(size: 17, weight: .light))
                                            .foregroundStyle(CameraPalette.textSecondary)
                                    }
                                }
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(CameraPalette.bevelStroke, lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.45), radius: 6, y: 2)

                            if !model.records.isEmpty {
                                Text("\(model.records.count)")
                                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                                    .foregroundStyle(CameraPalette.background)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(CameraPalette.accent, in: Capsule())
                                    .overlay(Capsule().stroke(CameraPalette.background, lineWidth: 1))
                                    .offset(x: 4, y: 4)
                            }
                        }
                    }
                    .buttonStyle(TactileControlButtonStyle(pressedScale: 0.92))
                    .accessibilityLabel("打开本卷与修图，共 \(model.records.count) 张")

                    Spacer(minLength: 0)

                    // Right: Anodized Film Stock Pill + Precision Tuning Dial
                    HStack(spacing: 8) {
                        Button {
                            showingFilmPicker = true
                            CameraHaptics.selection()
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(model.selectedRecipe.filmSwatchColor)
                                    .frame(width: 6.5, height: 6.5)
                                    .shadow(color: model.selectedRecipe.filmSwatchColor.opacity(0.65), radius: 3)
                                Text(model.selectedRecipe.shortCode)
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .tracking(0.5)
                                    .foregroundStyle(model.selectedRecipe.isOriginal ? CameraPalette.textPrimary : CameraPalette.accent)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 11)
                            .frame(height: 38)
                            .background(CameraPalette.surface, in: Capsule())
                            .overlay(
                                Capsule().stroke(
                                    model.selectedRecipe.isOriginal
                                        ? AnyShapeStyle(CameraPalette.bevelStroke)
                                        : AnyShapeStyle(LinearGradient(colors: [CameraPalette.accent.opacity(0.75), CameraPalette.accent.opacity(0.28)], startPoint: .top, endPoint: .bottom)),
                                    lineWidth: model.selectedRecipe.isOriginal ? 0.6 : 0.9
                                )
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(TactileControlButtonStyle(pressedScale: 0.93))
                        .disabled(model.busy)
                        .accessibilityLabel("选择胶片滤镜，当前 \(model.selectedRecipe.name)")

                        Button {
                            showingTuning = true
                            CameraHaptics.selection()
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 15.5, weight: .medium))
                                    .foregroundStyle(model.hasManualColorEdits ? CameraPalette.accent : CameraPalette.textPrimary)
                                    .frame(width: 38, height: 38)
                                    .background(CameraPalette.surface, in: Circle())
                                    .overlay(
                                        Circle().stroke(
                                            model.hasManualColorEdits
                                                ? AnyShapeStyle(CameraPalette.accent.opacity(0.72))
                                                : AnyShapeStyle(CameraPalette.bevelStroke),
                                            lineWidth: model.hasManualColorEdits ? 0.9 : 0.6
                                        )
                                    )
                                    .contentShape(Circle())
                                if model.hasManualColorEdits {
                                    Circle()
                                        .fill(CameraPalette.accent)
                                        .frame(width: 6, height: 6)
                                        .overlay(Circle().stroke(CameraPalette.background, lineWidth: 1))
                                        .offset(x: -1, y: 1)
                                }
                            }
                        }
                        .buttonStyle(TactileControlButtonStyle(pressedScale: 0.90))
                        .accessibilityLabel("配方强度与调色")
                    }
                }
            }
            .padding(.horizontal, 18)

            // Calm editorial darkroom readout
            Button {
                showingFilmPicker = true
                CameraHaptics.selection()
            } label: {
                HStack(spacing: 5) {
                    Text(footerStatusText)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .tracking(0.35)
                    if !hasTransientAlert {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 7.5, weight: .semibold))
                            .opacity(0.55)
                    }
                }
                .foregroundStyle(hasTransientAlert ? CameraPalette.accent : CameraPalette.textSecondary)
                .lineLimit(1)
                .frame(height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(TactileControlButtonStyle(pressedScale: 0.96))
        }
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    // MARK: - Dedicated Undimmed Film Selector Sheet

    private var filmSheet: some View {
        FilmSelectorSheetContent(
            model: model,
            services: services,
            showFilmThumbnails: $showFilmThumbnails,
            onDismiss: { showingFilmPicker = false }
        )
        .presentationDetents([.height(448), .large])
        // Keep the live viewfinder completely undimmed so film tones can be judged directly.
        .presentationBackgroundInteraction(.enabled(upThrough: .large))
        .presentationBackground(CameraPalette.background)
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
    }

    private var hasTransientAlert: Bool {
        camera.focusExposureError != nil || camera.zoomError != nil || !model.status.isEmpty
    }

    private var footerStatusText: String {
        if let err = camera.focusExposureError { return err }
        if let err = camera.zoomError { return err }
        if !model.status.isEmpty { return model.status }
        if model.selectedRecipe.isOriginal { return "原图 · 可自由调色" }
        return "\(model.selectedRecipe.name) · \(Int((model.stack.recipeStrength * 100).rounded()))%"
    }

    // MARK: - Undimmed Pure-Black Tuning Sheet (Zero Beauty Controls, BUG-008 Preserved)

    private var tuningSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(model.selectedRecipe.filmSwatchColor)
                        .frame(width: 8, height: 8)
                    Text(model.selectedRecipe.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(CameraPalette.textPrimary)
                    Spacer()
                    FilmMemoryButton(model: model)
                    if model.hasManualColorEdits {
                        Button("重置") {
                            model.resetAllLiveAdjustments()
                            CameraHaptics.detent()
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CameraPalette.textSecondary)
                        .padding(.trailing, 8)
                    }
                    Button("完成") { showingTuning = false }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                }

                if model.selectedRecipe.isOriginal {
                    Text("原图模式不叠加胶片滤镜，仍可进行风格与 13 项调色。")
                        .font(.caption)
                        .foregroundStyle(CameraPalette.textSecondary)
                } else {
                    ParameterSlider(
                        title: "配方强度",
                        value: Binding(get: { model.stack.recipeStrength }, set: model.setStrength),
                        range: 0...1,
                        neutral: model.selectedRecipe.defaultStrength
                    )
                }

                // Custom darkroom segmented pill switcher
                HStack(spacing: 6) {
                    tuningTabButton("胶片质感", index: 0)
                    tuningTabButton("13 项精调", index: 1)
                }
                .padding(3)
                .background(CameraPalette.surface, in: Capsule())
                .overlay(Capsule().stroke(CameraPalette.hairline, lineWidth: 0.5))

                if adjustmentSection == 0 {
                    FilmStyleStrip(binding: liveTweak)
                } else {
                    ColorAdjustmentControls(
                        stack: model.stack,
                        onChange: model.setPajiAdjustment,
                        onReset: model.resetPajiAdjustments
                    )
                }

                Text("双击刻度尺恢复默认值")
                    .font(.system(size: 11))
                    .foregroundStyle(CameraPalette.textSecondary.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 24)
        }
        .presentationDetents([.height(350), .large])
        // Keep the live viewfinder completely undimmed while judging film tones (BUG-008).
        .presentationBackgroundInteraction(.enabled(upThrough: .large))
        .presentationBackground(CameraPalette.background)
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
    }

    private func tuningTabButton(_ title: String, index: Int) -> some View {
        let selected = adjustmentSection == index
        return Button {
            adjustmentSection = index
            CameraHaptics.selection()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? CameraPalette.background : CameraPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(selected ? CameraPalette.accent : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Gemini Composer Coach & Live AI Colorist Sheet

    private var assistantSheet: some View {
        GeminiCameraStudioView(
            model: model,
            camera: camera,
            settings: geminiSettings,
            autoAdjustEnabled: $autoAdjustEnabled,
            isEmbeddedInDuo: false,
            onDismiss: { showingAssistant = false }
        )
        .presentationDetents([.height(500), .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .large))
        .presentationBackground(CameraPalette.background)
    }

    // MARK: - Gestures & Capture Flow

    private func focusAndExposureGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !isPinching else { return }
                if exposureStart == nil {
                    focusGeneration += 1
                    exposureStart = camera.exposureBias
                    isAdjustingEV = false
                    focusPoint = value.startLocation
                    if !model.isDemo, !isLongPressing, let frame = model.frames.snapshot() {
                        camera.focus(
                            at: value.startLocation,
                            previewSize: size,
                            bufferSize: CGSize(width: CVPixelBufferGetWidth(frame.pixelBuffer),
                                               height: CVPixelBufferGetHeight(frame.pixelBuffer))
                        )
                    }
                }
                if abs(value.translation.height) > 8 {
                    isAdjustingEV = true
                    camera.setExposureBias((exposureStart ?? 0) - Float(value.translation.height / 100))
                }
            }
            .onEnded { _ in
                exposureStart = nil
                isAdjustingEV = false
                isLongPressing = false
                if !camera.isFocusExposureLocked {
                    scheduleFocusDismiss()
                }
            }
    }

    private func longPressLockGesture(size: CGSize) -> some Gesture {
        LongPressGesture(minimumDuration: 0.45, maximumDistance: 12)
            .onEnded { _ in
                guard !isPinching, !isAdjustingEV, let point = focusPoint else { return }
                isLongPressing = true
                if !model.isDemo, let frame = model.frames.snapshot() {
                    camera.lockFocusExposure(
                        at: point,
                        previewSize: size,
                        bufferSize: CGSize(width: CVPixelBufferGetWidth(frame.pixelBuffer),
                                           height: CVPixelBufferGetHeight(frame.pixelBuffer))
                    )
                    CameraHaptics.lock()
                }
            }
    }

    private var pinchZoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                guard !model.isDemo else { return }
                if !isPinching {
                    isPinching = true
                    camera.beginPinchZoom()
                }
                camera.updatePinchZoom(scale: scale)
            }
            .onEnded { _ in
                if isPinching {
                    isPinching = false
                    camera.endPinchZoom()
                }
            }
    }

    private func scheduleFocusDismiss() {
        focusGeneration += 1
        let generation = focusGeneration
        Task {
            try? await Task.sleep(for: .seconds(2))
            if generation == focusGeneration && !camera.isFocusExposureLocked {
                focusPoint = nil
            }
        }
    }

    private func handleShutterTap() {
        if countdownRemaining != nil {
            cancelCountdown()
            CameraHaptics.selection()
            return
        }
        guard !shutterDisabled else { return }
        if timerMode == .off {
            fireCaptureNow()
        } else {
            startCountdown(seconds: timerMode.rawValue)
        }
    }

    private func startCountdown(seconds: Int) {
        cancelCountdown()
        countdownRemaining = seconds
        CameraHaptics.timerTick()
        countdownTask = Task { @MainActor in
            var remaining = seconds
            while remaining > 1 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard !Task.isCancelled else { return }
                remaining -= 1
                countdownRemaining = remaining
                CameraHaptics.timerTick()
            }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled else { return }
            countdownRemaining = nil
            countdownTask = nil
            fireCaptureNow()
        }
    }

    private func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdownRemaining = nil
    }

    private func fireCaptureNow() {
        CameraHaptics.shutter()
        withAnimation(.easeOut(duration: 0.08)) {
            shutterPressed = true
            shutterFlash = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeInOut(duration: 0.14)) {
                shutterPressed = false
                shutterFlash = false
            }
        }
        model.capture(using: camera)
    }

    private func liveTweak(_ key: String) -> Binding<Float> {
        Binding(get: { model.stack.tweaks[key, default: 0] }, set: { model.setTweak(key, $0) })
    }

    private func updatePreviewSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        previewSize = size
        model.setAspect(size)
        services.setCropAspect(Float(size.width / max(1, size.height)))
        refreshDemo()
    }

    private func refreshDemo() {
        if model.isDemo, let image = CIImage(data: SampleScene.data()) {
            services.setDemoImage(image, recipe: model.selectedRecipe, stack: model.stack)
        }
    }

    private func updateActivity() {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        #endif
        let active = isViewfinderActive
        UIApplication.shared.isIdleTimerDisabled = active && !model.isDemo
        if !active {
            focusGeneration += 1
            focusPoint = nil
            exposureStart = nil
            isAdjustingEV = false
            isPinching = false
        }
        services.setActive(active)
        levelMonitor.update(enabled: showHorizonLevel || poseDirectorEnabled, active: active && !model.isDemo)
        poseDirector.update(enabled: poseDirectorEnabled, active: active && !model.isDemo)
        if active {
            CameraHaptics.prepare()
            refreshDemo()
        }
        if active && !model.isDemo { camera.start() }
        else { camera.stop(); model.frames.clear() }
    }
}

// MARK: - Isolated Leaf Overlays (Prevent High-Frequency Root CameraScreen Re-Renders)

private struct HorizonLevelOverlay: View {
    @ObservedObject var monitor: HorizonLevelMonitor
    let enabled: Bool

    var body: some View {
        if enabled && monitor.isAvailable {
            HorizonLevelIndicator(rollRadians: monitor.rollRadians, isLevel: monitor.isLevel)
        }
    }
}

private struct LiveHistogramOverlay: View {
    @ObservedObject var services: ViewfinderServices
    let enabled: Bool
    let hidden: Bool

    var body: some View {
        if enabled && !hidden, let stats = services.histogram {
            LiveHistogram(stats: stats, rawEnvironment: services.rawEnvironmentHistogram)
        }
    }
}

private struct AdjustmentPromptOverlay: View {
    @ObservedObject var services: ViewfinderServices
    @ObservedObject var model: CaptureModel
    let enabled: Bool

    var body: some View {
        VStack(spacing: 6) {
            if let proposal = services.adjustment, enabled {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(CameraPalette.accent)
                            .frame(width: 5.5, height: 5.5)
                        Text(proposal.delta.reason)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CameraPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        Button("应用") {
                            if model.applyAutoAdjustment(proposal) {
                                services.appliedAdjustment()
                                CameraHaptics.detent()
                            }
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(CameraPalette.background)
                        .padding(.horizontal, 10)
                        .frame(height: 25)
                        .background(CameraPalette.accent, in: Capsule())
                        .disabled(model.busy || !proposal.delta.hasMeaningfulChange(to: model.stack))
                        .accessibilityLabel("应用十三项建议")

                        Button {
                            services.dismissAdjustment()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(CameraPalette.textSecondary)
                                .frame(width: 26, height: 26)
                                .contentShape(Circle())
                        }
                        .accessibilityLabel("不用本次调整")
                    }

                    if let candidate = proposal.recipeSuggestion {
                        Button {
                            if model.applyAutoAdjustment(proposal, includeRecipe: true) {
                                services.appliedAdjustment()
                                CameraHaptics.detent()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(candidate.recipe.filmSwatchColor).frame(width: 5, height: 5)
                                Text("切换至 \(candidate.recipe.name) 并一起应用")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(CameraPalette.accent)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(CameraPalette.accentSoft, in: Capsule())
                        }
                        .disabled(model.busy)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(CameraPalette.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(CameraPalette.accent.opacity(0.30), lineWidth: 0.6))
                .padding(.horizontal, 14)
                .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                    if abs(value.translation.width) > 32 { services.dismissAdjustment() }
                })
            }

            if model.adjustmentUndo != nil {
                Button {
                    if model.undoAutoAdjustment() { CameraHaptics.detent() }
                } label: {
                    Label("撤销本次调整", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CameraPalette.accent)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                }
                .background(CameraPalette.surface.opacity(0.92), in: Capsule())
                .overlay(Capsule().stroke(CameraPalette.accent.opacity(0.35), lineWidth: 0.6))
                .disabled(model.busy)
            }
        }
        .buttonStyle(TactileControlButtonStyle(pressedScale: 0.94))
    }
}

private struct FilmSelectorSheetContent: View {
    @ObservedObject var model: CaptureModel
    @ObservedObject var services: ViewfinderServices
    @Binding var showFilmThumbnails: Bool
    let onDismiss: () -> Void

    var body: some View {
        let originalRecipe = model.recipes.first(where: \.isOriginal)
        let personalRecipes = model.recipes.filter { PersonalRecipeRenderer.handles($0.lutName) }
        let classicRecipes = model.recipes.filter { !$0.isOriginal && !PersonalRecipeRenderer.handles($0.lutName) }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("胶片库")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Text("FILM STOCKS")
                            .font(.system(size: 9, weight: .semibold).monospacedDigit())
                            .tracking(1.4)
                            .foregroundStyle(CameraPalette.textSecondary)
                    }
                    Spacer()
                    Button {
                        showFilmThumbnails.toggle()
                        CameraHaptics.selection()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: showFilmThumbnails ? "photo.fill" : "photo")
                                .font(.system(size: 11))
                            Text("同景预览")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(showFilmThumbnails ? CameraPalette.background : CameraPalette.textSecondary)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(showFilmThumbnails ? CameraPalette.accent : CameraPalette.surface, in: Capsule())
                        .overlay(Capsule().stroke(showFilmThumbnails ? Color.clear : CameraPalette.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(TactileControlButtonStyle(pressedScale: 0.93))
                    .accessibilityLabel(showFilmThumbnails ? "关闭实时同景预览" : "开启实时同景预览")

                    Button("完成") { onDismiss() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                }

                if let original = originalRecipe {
                    filmOriginalRow(original)
                }

                if !personalRecipes.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("我的个人配方")
                            .font(.system(size: 11.5, weight: .semibold))
                            .tracking(0.4)
                            .foregroundStyle(CameraPalette.textSecondary)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                            GridItem(.flexible(), spacing: 10),
                                            GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(personalRecipes) { recipe in
                                filmCard(recipe)
                            }
                        }
                    }
                }

                if !classicRecipes.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("经典胶片风格")
                            .font(.system(size: 11.5, weight: .semibold))
                            .tracking(0.4)
                            .foregroundStyle(CameraPalette.textSecondary)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10),
                                            GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(classicRecipes) { recipe in
                                filmCard(recipe)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 24)
        }
    }

    private func filmOriginalRow(_ recipe: CameraRecipe) -> some View {
        let selected = recipe.id == model.selectedRecipe.id
        return Button {
            model.select(recipe)
            CameraHaptics.selection()
        } label: {
            HStack(spacing: 12) {
                if showFilmThumbnails, let thumb = services.thumbnails[recipe.id] {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 46, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(CameraPalette.panel)
                            .frame(width: 46, height: 34)
                        Circle()
                            .fill(recipe.filmSwatchColor)
                            .frame(width: 9, height: 9)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selected ? CameraPalette.accent : CameraPalette.textPrimary)
                    Text("不叠加胶片滤镜，保留纯净原色")
                        .font(.system(size: 11))
                        .foregroundStyle(CameraPalette.textSecondary)
                }
                Spacer()
                Text(recipe.shortCode)
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .tracking(0.5)
                    .foregroundStyle(selected ? CameraPalette.background : CameraPalette.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(selected ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
            }
            .padding(12)
            .background(selected ? CameraPalette.accentSoft : CameraPalette.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(selected ? CameraPalette.accent : CameraPalette.hairline, lineWidth: selected ? 1.25 : 0.6))
        }
        .buttonStyle(TactileControlButtonStyle(pressedScale: 0.97))
        .accessibilityLabel("\(recipe.name)配方")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func filmCard(_ recipe: CameraRecipe) -> some View {
        let selected = recipe.id == model.selectedRecipe.id
        let titleColor: Color = selected ? CameraPalette.accent : CameraPalette.textPrimary
        return Button {
            model.select(recipe)
            CameraHaptics.selection()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .bottomLeading) {
                    if showFilmThumbnails, let thumb = services.thumbnails[recipe.id] {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 64)
                            .frame(maxWidth: .infinity)
                            .clipped()
                    } else {
                        ZStack(alignment: .top) {
                            LinearGradient(
                                colors: [recipe.filmSwatchColor.opacity(0.28), CameraPalette.panel],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            // 35mm emulsion stripe
                            Rectangle()
                                .fill(recipe.filmSwatchColor.opacity(0.85))
                                .frame(height: 2.5)
                        }
                        .frame(height: 54)
                    }
                    Text(recipe.shortCode)
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .tracking(0.6)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 4))
                        .padding(6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(recipe.name)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 2)
            }
            .padding(8)
            .background(selected ? CameraPalette.accentSoft : CameraPalette.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(selected ? CameraPalette.accent : CameraPalette.hairline, lineWidth: selected ? 1.25 : 0.6))
        }
        .buttonStyle(TactileControlButtonStyle(pressedScale: 0.96))
        .accessibilityLabel("\(recipe.name)配方")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Darkroom Viewfinder Overlays

private struct RuleOfThirdsGrid: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for i in 1...2 {
                let x = size.width * CGFloat(i) / 3
                let y = size.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(path, with: .color(.white.opacity(0.18)), lineWidth: 0.5)
        }
    }
}

private struct HorizonLevelIndicator: View {
    let rollRadians: Double
    let isLevel: Bool

    var body: some View {
        let color: Color = isLevel ? CameraPalette.accent : Color.white.opacity(0.68)
        ZStack {
            // Fixed outer reference ticks
            HStack(spacing: 52) {
                Rectangle().fill(color.opacity(0.65)).frame(width: 10, height: 1)
                Rectangle().fill(color.opacity(0.65)).frame(width: 10, height: 1)
            }
            // Live horizon bar counter-rotated to stay parallel to real horizon
            Rectangle()
                .fill(color)
                .frame(width: isLevel ? 44 : 38, height: isLevel ? 1.5 : 1)
                .rotationEffect(.radians(-rollRadians))
                .animation(.easeOut(duration: 0.08), value: rollRadians)
        }
    }
}

private struct ViewfinderCornerMarks: View {
    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 10
            let len: CGFloat = 8
            let right = size.width - inset
            let bottom = size.height - inset
            var path = Path()
            path.move(to: CGPoint(x: inset, y: inset + len))
            path.addLine(to: CGPoint(x: inset, y: inset))
            path.addLine(to: CGPoint(x: inset + len, y: inset))

            path.move(to: CGPoint(x: right - len, y: inset))
            path.addLine(to: CGPoint(x: right, y: inset))
            path.addLine(to: CGPoint(x: right, y: inset + len))

            path.move(to: CGPoint(x: inset, y: bottom - len))
            path.addLine(to: CGPoint(x: inset, y: bottom))
            path.addLine(to: CGPoint(x: inset + len, y: bottom))

            path.move(to: CGPoint(x: right - len, y: bottom))
            path.addLine(to: CGPoint(x: right, y: bottom))
            path.addLine(to: CGPoint(x: right, y: bottom - len))

            context.stroke(path, with: .color(CameraPalette.accent.opacity(0.32)), lineWidth: 0.75)
        }
    }
}

private extension View {
    @ViewBuilder func observeCameraHinge(_ action: @escaping (Bool, Bool) -> Void) -> some View {
        if #available(iOS 27.1, *) {
            onHingeChange { _, context in action(context.hinge != nil, context.hinge?.status == .partiallyOpen) }
        } else { self }
    }
}

private struct LiveHistogram: View {
    let stats: EnvironmentStatistics
    var rawEnvironment: EnvironmentStatistics? = nil

    var body: some View {
        let diagnosis = HighlightClippingDiagnosis.diagnose(rendered: stats, environment: rawEnvironment)
        let warning = diagnosis.cause != .none
        let warningColor: Color = diagnosis.cause == .filmHighlightPush ? CameraPalette.accent : Color.orange
        VStack(alignment: .trailing, spacing: 3) {
            Canvas { context, size in
                // Subtle exposure zone reference hairlines (25% / 50% / 75%)
                var grid = Path()
                for frac in [0.25, 0.5, 0.75] {
                    let gx = size.width * frac
                    grid.move(to: CGPoint(x: gx, y: 0))
                    grid.addLine(to: CGPoint(x: gx, y: size.height))
                }
                context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 0.5)

                let bins = stats.luminanceHistogram
                let peak = max(0.0001, bins.max() ?? 0)
                let step = size.width / CGFloat(max(1, bins.count))
                for (i, value) in bins.enumerated() {
                    let height = size.height * CGFloat(sqrt(value / peak))
                    let bar = CGRect(x: CGFloat(i) * step, y: size.height - height, width: max(0.8, step), height: height)
                    let color: Color = warning && i == bins.count - 1 ? warningColor : CameraPalette.textPrimary.opacity(0.84)
                    context.fill(Path(bar), with: .color(color))
                }
            }
            .frame(width: 102, height: 32)
            HStack(spacing: 4) {
                Circle()
                    .fill(warning ? warningColor : CameraPalette.accent.opacity(0.7))
                    .frame(width: 4, height: 4)
                Text(diagnosis.label)
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(warning ? warningColor : CameraPalette.textPrimary.opacity(0.85))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(CameraPalette.background.opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CameraPalette.bevelStroke, lineWidth: 0.5))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("调色后亮度直方图，\(diagnosis.label)")
    }
}
