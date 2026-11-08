import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var model = CaptureModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingHistory = false
    @State private var showingSettings = false
    @State private var adjustment: LiveAdjustment = .strength
    @State private var showsColorAdjustments = false
    private var nativeDiagnosticPreview: Bool {
        // Optional native reference; normal launches use filtered portrait buffers.
        CameraController.usesNativePreview
    }

    var body: some View {
        GeometryReader { geometry in
            let previewSize = CGSize(width: geometry.size.width,
                height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom)
                VStack(spacing: 0) {
                    Text(model.isDemo ? "OK MOMENT · 演示" : (nativeDiagnosticPreview ? "阶段 1 · 原生预览" : "OK MOMENT"))
                        .font(.system(.caption2, design: .monospaced).weight(.medium))
                        .tracking(3).padding(.top, 6)
                    Spacer()
                    if let message = camera.message, !model.isDemo {
                        VStack(spacing: 12) {
                            Image(systemName: "camera.fill").font(.title)
                            Text(message).font(.subheadline).multilineTextAlignment(.center)
                            if camera.permissionDenied {
                                Button("前往设置") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                                }.buttonStyle(.borderedProminent)
                            } else { Button("重试") { camera.start() }.buttonStyle(.bordered) }
                        }.padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24)).padding(24)
                        Spacer()
                    }
                    if !model.isDemo, !camera.availableZoomOptions.isEmpty {
                        zoomControls.padding(.bottom, 12)
                    }
                    VStack(spacing: 12) {
                        RecipeStrip(recipes: model.recipes, selectedID: model.selectedRecipe.id, select: model.select)
                            .disabled(model.busy || (nativeDiagnosticPreview && !model.isDemo))
                        VStack(spacing: 4) {
                            HStack(spacing: 6) {
                                adjustmentTab("风格", color: false)
                                adjustmentTab("调色", color: true)
                                Spacer()
                            }.padding(.horizontal, 23)
                            if showsColorAdjustments {
                                ColorAdjustmentControls(stack: model.stack,
                                    onChange: model.setPajiAdjustment,
                                    onReset: model.resetPajiAdjustments)
                                    .padding(.horizontal, 23)
                            } else { liveAdjustments }
                        }.disabled(model.busy || model.recipes.isEmpty || (nativeDiagnosticPreview && !model.isDemo))
                        HStack {
                            Button {
                                if let latest = model.records.first { model.reviewing = latest }
                                else { showingHistory = true }
                            } label: {
                                Group {
                                    if let image = model.lastImage { Image(uiImage: image).resizable().scaledToFill() }
                                    else { Image(systemName: "photo.on.rectangle").font(.title2).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.1)) }
                                }.frame(width: 46, height: 52).clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.3), lineWidth: 1))
                            }.buttonStyle(.plain)
                                .accessibilityLabel("最近照片")
                                .accessibilityHint("轻点回看，长按查看全部照片")
                                .accessibilityAction(named: "全部照片") { showingHistory = true }
                                .contextMenu { Button("全部照片", systemImage: "photo.stack") { showingHistory = true } }
                                .disabled(model.busy)
                            Spacer()
                            Button { model.capture(using: camera) } label: {
                                ZStack {
                                    Circle().stroke(.white, lineWidth: 2).frame(width: 80, height: 80)
                                    Circle().fill(.white).frame(width: 66, height: 66)
                                    if model.busy { ProgressView().tint(.black) }
                                }
                            }.buttonStyle(.plain)
                                .disabled(model.busy || model.store == nil || model.recipes.isEmpty
                                    || ((!camera.isRunning || !camera.isOrientationReady || nativeDiagnosticPreview || camera.isSwitchingZoom) && !model.isDemo))
                                .opacity(camera.isRunning || model.isDemo ? 1 : 0.4)
                                .accessibilityLabel(model.isDemo ? "试拍演示样片" : "拍照")
                            Spacer()
                            Button { showingSettings = true } label: {
                                Image(systemName: "gearshape").font(.system(size: 23))
                                    .frame(width: 46, height: 52)
                            }.buttonStyle(.plain).accessibilityLabel("我的拍照偏好").disabled(model.busy)
                        }.padding(.horizontal, 23)
                    }.padding(.vertical, 18)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30))
                        .overlay(RoundedRectangle(cornerRadius: 30).stroke(.white.opacity(0.07), lineWidth: 1))
                        .padding(.horizontal, 14).padding(.bottom, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    ZStack {
                        Color.black
                        if model.isDemo, let image = model.demoImage {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: previewSize.width, height: previewSize.height).clipped()
                        } else if nativeDiagnosticPreview {
                            NativeCameraPreview(session: camera.session, isRunning: camera.isRunning)
                        } else {
                            FilteredCameraPreview(frames: model.frames, session: camera.session,
                                isRunning: camera.isRunning,
                                isActive: camera.isRunning && camera.isOrientationReady
                                    && scenePhase == .active && model.reviewing == nil
                                    && !showingHistory && !showingSettings,
                                onConnectionAngle: { source, angle in camera.setConnectionAngle(from: source, angle: angle) })
                        }
                        LinearGradient(colors: [.black.opacity(0.32), .clear, .clear, .black.opacity(0.25)],
                            startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
                    }.ignoresSafeArea()
                }
            .onAppear { model.setAspect(previewSize) }
            .onChange(of: previewSize) { _, size in model.setAspect(size) }
        }
        .foregroundStyle(.white)
        .tint(CameraPalette.accent)
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--orientation-diagnostics") {
                print("OK_PREVIEW_MODE native=\(nativeDiagnosticPreview) demo=\(model.isDemo)")
                fflush(stdout)
            }
            #endif
            camera.onFrame = { [frames = model.frames] buffer in frames.updateFrame(buffer) }
            camera.onFramesInvalidated = { [frames = model.frames] in frames.clear() }
            if !model.isDemo { camera.start() }
            await model.loadRecords()
        }
        .onDisappear { camera.stop(); model.frames.clear() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && model.reviewing == nil && !showingHistory && !showingSettings && !model.isDemo { camera.start() }
            else if phase != .active { camera.stop() }
        }
        .onChange(of: model.reviewing?.id) { _, id in
            if id != nil { camera.stop() }
            else {
                if scenePhase == .active && !model.isDemo { camera.start() }
                Task { await model.loadRecords() }
            }
        }
        .onChange(of: showingHistory) { _, showing in
            if showing { camera.stop() }
            else {
                if scenePhase == .active && !model.isDemo { camera.start() }
                Task { await model.loadRecords() }
            }
        }
        .sheet(isPresented: $showingHistory) { HistoryScreen(capture: model) }
        .onChange(of: showingSettings) { _, showing in
            if showing { camera.stop() }
            else {
                model.applyPreferences()
                if scenePhase == .active && !model.isDemo { camera.start() }
            }
        }
        .fullScreenCover(isPresented: $showingSettings) {
            SettingsScreen(preferences: model.preferences, recipes: model.recipes, defaultBeauty: model.selectedRecipe.beauty)
        }
        .fullScreenCover(item: $model.reviewing) { record in
            if let store = model.store { ReviewScreen(record: record, store: store, capture: model) }
        }
        .alert("提示", isPresented: Binding(get: { model.errorMessage != nil && model.reviewing == nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("知道了", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .alert("镜头切换失败", isPresented: Binding(get: { camera.zoomError != nil },
            set: { if !$0 { camera.clearZoomError() } })) {
            Button("知道了", role: .cancel) { camera.clearZoomError() }
        } message: { Text(camera.zoomError ?? "") }
    }

    private var zoomControls: some View {
        HStack(spacing: 8) {
            ForEach(displayedZoomOptions) { option in
                let selected = camera.selectedZoomID == option.id
                Button {
                    if option.isMainCamera, let next = camera.nextMainCameraZoomOption() { camera.selectZoom(next) }
                    else { camera.selectZoom(option) }
                } label: {
                    Text(option.title)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, option.isMainCamera ? 6 : 0)
                        .foregroundStyle(selected ? CameraPalette.accent : .white)
                        .background(selected ? Color.white.opacity(0.16) : Color.clear, in: Capsule())
                }.buttonStyle(.plain)
                    .accessibilityLabel(option.isUltraWide ? "超广角，\(option.title)" : "\(option.title)倍率")
                    .accessibilityHint(option.isMainCamera && camera.mainCameraZoomOptions.count > 1
                        ? "轻点切换下一个主摄裁切档位" : "")
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
        .disabled(model.busy || !camera.isRunning || camera.isSwitchingZoom)
    }

    private var displayedZoomOptions: [CameraZoomOption] {
        let main = camera.mainCameraZoomOptions.first(where: { $0.id == camera.selectedZoomID })
            ?? camera.mainCameraZoomOptions.first
        return camera.availableZoomOptions.compactMap { option in
            if option.id == "wide" { return main }
            return option.isMainCamera ? nil : option
        }
    }

    private var liveAdjustments: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(LiveAdjustment.allCases) { item in
                    Button { adjustment = item } label: {
                        Text(item.rawValue).font(.caption.weight(adjustment == item ? .semibold : .regular))
                            .frame(maxWidth: .infinity).frame(minHeight: 32)
                            .background(adjustment == item ? Color.white.opacity(0.13) : Color.clear, in: Capsule())
                    }.buttonStyle(.plain)
                        .foregroundStyle(adjustment == item ? CameraPalette.accent : .white.opacity(0.65))
                        .accessibilityLabel("调整\(item.rawValue)")
                        .accessibilityAddTraits(adjustment == item ? .isSelected : [])
                }
            }
            ParameterSlider(title: adjustment.rawValue, value: liveValue, range: adjustment.range)
                .accessibilityHint("拖动时实时更新取景效果")
        }.padding(.horizontal, 23)
    }

    private func adjustmentTab(_ title: String, color: Bool) -> some View {
        Button { showsColorAdjustments = color } label: {
            Text(title).font(.caption.weight(.semibold))
                .padding(.horizontal, 16).frame(minHeight: 44)
                .foregroundStyle(showsColorAdjustments == color ? CameraPalette.accent : .white.opacity(0.6))
                .background(showsColorAdjustments == color ? Color.white.opacity(0.1) : .clear, in: Capsule())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(showsColorAdjustments == color ? .isSelected : [])
    }

    private var liveValue: Binding<Float> {
        Binding {
            if let key = adjustment.key { return model.stack.tweaks[key] ?? 0 }
            return model.stack.recipeStrength
        } set: { value in
            if let key = adjustment.key { model.setTweak(key, value) }
            else { model.setStrength(value) }
        }
    }
}

private enum LiveAdjustment: String, CaseIterable, Identifiable {
    case strength = "强度", warmth = "色温", grain = "颗粒", fade = "褪色"
    var id: String { rawValue }
    var range: ClosedRange<Float> { self == .warmth ? -1...1 : 0...1 }
    var key: String? {
        switch self {
        case .strength: nil
        case .warmth: "warmth"
        case .grain: "grain"
        case .fade: "fade"
        }
    }
}
