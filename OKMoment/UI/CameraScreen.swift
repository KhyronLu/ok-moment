import CoreImage
import CoreVideo
import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var model: CaptureModel
    @StateObject private var services: ViewfinderServices
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("okmoment.autoAdjustEnabled") private var autoAdjustEnabled = true
    @AppStorage("okmoment.mirrorFrontPreview") private var frontPreviewMirrored = true
    @AppStorage("okmoment.frontPhotoFollowsPreview") private var frontPhotoFollowsPreview = true
    @State private var tab = 0
    @State private var adjustmentSection: CameraAdjustmentSection?
    @State private var rollStartsAtLatest = false
    @State private var showingInspiration = false
    @State private var focusPoint: CGPoint?
    @State private var focusGeneration = 0
    @State private var exposureStart: Float?
    @State private var previewSize = CGSize.zero
    @Namespace private var adjustmentSelection

    init() {
        let capture = CaptureModel()
        _model = StateObject(wrappedValue: capture)
        _services = StateObject(wrappedValue: ViewfinderServices(recipes: capture.recipes))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if tab == 0 {
                VStack(spacing: 0) {
                    viewfinder
                    shutterRow
                }.transition(.opacity)
            } else {
                CameraRollScreen(capture: model, initialRecord: rollStartsAtLatest ? model.records.first : nil)
                    .transition(.opacity)
            }
        }
        .animation(interfaceAnimation, value: tab)
        .sensoryFeedback(.selection, trigger: adjustmentSection != nil) { _, expanded in expanded }
        .background(CameraChrome.background).foregroundStyle(CameraChrome.ink)
        .preferredColorScheme(.dark).tint(.white)
        .task {
            camera.onFrame = { [frames = model.frames, services] buffer in
                frames.updateFrame(buffer)
                if let frame = frames.snapshot() { services.submit(pixelBuffer: buffer, recipe: frame.recipe, stack: frame.stack,beautyAnalysis:frame.beautyAnalysis) }
            }
            camera.onFramesInvalidated = { [frames = model.frames] in frames.clear() }
            camera.setFrontPreviewMirrored(frontPreviewMirrored)
            services.updateContext(recipe: model.selectedRecipe, stack: model.stack)
            services.setAutoAdjustEnabled(autoAdjustEnabled)
            services.setThumbnailsEnabled(false)
            updateActivity()
            refreshDemo()
            await model.loadRecords()
        }
        .onDisappear { model.cancelAdjustments(); camera.stop(); model.frames.clear(); services.setActive(false); UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelAdjustments() }
            updateActivity()
        }
        .onChange(of: tab) { _, _ in
            updateActivity()
            if tab == 1 { Task { await model.loadRecords() } }
        }
        .onChange(of: model.stack) { _, _ in
            services.updateContext(recipe: model.selectedRecipe, stack: model.stack)
            refreshDemo()
        }
        .onChange(of: autoAdjustEnabled) { _, enabled in services.setAutoAdjustEnabled(enabled) }
        .onChange(of: frontPreviewMirrored) { _, enabled in
            focusGeneration += 1
            focusPoint = nil
            exposureStart = nil
            camera.setFrontPreviewMirrored(enabled)
        }
        .onChange(of: camera.isSwitchingCamera) { _, switching in
            if switching {
                focusGeneration += 1
                focusPoint = nil
                exposureStart = nil
                services.setActive(false)
            } else if tab == 0 && scenePhase == .active {
                services.setActive(true)
            }
        }
        .task(id: model.isDemo && tab == 0 && scenePhase == .active && autoAdjustEnabled) {
            guard model.isDemo, tab == 0, scenePhase == .active, autoAdjustEnabled else { return }
            // Re-measure the actual fixed demo image; never synthesize a suggestion.
            while !Task.isCancelled {
                refreshDemo()
                do { try await Task.sleep(for: .milliseconds(700)) } catch { break }
            }
        }
        .sheet(isPresented: $showingInspiration) {
            VStack(spacing: 16) {
                Image(systemName: "sparkles").font(.largeTitle)
                Text("Inspiration").font(.title2)
                Text("即将开放").foregroundStyle(.secondary)
                Button("返回拍照") { showingInspiration = false }.padding(.top)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .presentationDetents([.height(260)]).preferredColorScheme(.dark)
        }
        .alert("暂时无法完成", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("好") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private var header: some View {
        HStack(spacing: 0) {
            if tab == 1 {
                Button { tab = 0 } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .light))
                        .frame(width: 32, height: 44, alignment: .leading)
                }.accessibilityLabel("返回拍照")
            }
            Text("OK Moment").font(.system(size: 27, weight: .regular, design: .serif))
                .tracking(-0.8)
            Spacer(minLength: 12)
            Button { showingInspiration = true } label: {
                Image(systemName: "sparkle").font(.system(size: 17, weight: .light))
                    .frame(width: 40, height: 44)
            }.accessibilityLabel("灵感，即将开放")
            Menu {
                Button("本卷", systemImage: "square.grid.2x2") { openRoll(latest: false) }
                if tab == 0 {
                    Button("调色", systemImage: "slider.horizontal.3") { beginAdjustments(.color) }
                }
                Toggle("自动调整", isOn: $autoAdjustEnabled)
                if camera.canSwitchCamera && !model.isDemo {
                    Toggle("前摄镜像取景", isOn: $frontPreviewMirrored)
                        .disabled(model.busy || camera.isSwitchingCamera)
                    Toggle("前摄成片跟随取景", isOn: $frontPhotoFollowsPreview)
                        .disabled(model.busy || camera.isSwitchingCamera)
                }
            } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 18, weight: .light))
                    .frame(width: 34, height: 44)
            }.accessibilityLabel("菜单")
        }
        .buttonStyle(.plain).padding(.horizontal, 20).frame(height: 56)
    }

    private var viewfinder: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.07)
                if model.isDemo, let image = model.demoImage {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        .accessibilityLabel("实时相机预览")
                } else if CameraController.usesNativePreview {
                    NativeCameraPreview(session: camera.session, isRunning: camera.isRunning && !camera.isSwitchingCamera,
                                        frontPreviewMirrored: frontPreviewMirrored)
                        .id(camera.position.rawValue)
                } else {
                    FilteredCameraPreview(frames: model.frames, session: camera.session,
                        isRunning: camera.isRunning && !camera.isSwitchingCamera,
                        isActive: camera.isRunning && camera.isOrientationReady && !camera.isSwitchingCamera &&
                            tab == 0 && scenePhase == .active,
                        onConnectionAngle: { [position = camera.position] source, angle in
                            camera.setConnectionAngle(from: source, angle: angle, position: position)
                        },
                        onPreviewFrame: { [services] id in services.recordPreviewFrame(id: id) })
                        .id(camera.position.rawValue)
                }
                Color.clear.contentShape(Rectangle()).gesture(focusGesture(size: geometry.size))
                if let point = focusPoint {
                    RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.9), lineWidth: 1)
                        .frame(width: 58, height: 58).position(point).allowsHitTesting(false)
                        .accessibilityElement().accessibilityLabel("对焦位置")
                        .accessibilityIdentifier("camera.focusIndicator")
                    if exposureStart != nil {
                        Text(String(format: "%+.1f EV", camera.exposureBias)).font(.caption.monospacedDigit())
                            .padding(6).background(.black.opacity(0.5), in: Capsule())
                            .position(x: min(geometry.size.width - 42, max(42, point.x)), y: max(18, point.y - 44))
                            .allowsHitTesting(false)
                    }
                }
                VStack {
                    Spacer(minLength: 0)
                    if let section = adjustmentSection {
                        CameraAdjustmentBar(model: model, section: section,
                            cancel: cancelAdjustments, finish: finishAdjustments)
                            .transition(adjustmentTransition)
                    } else {
                        VStack(spacing: 0) {
                            adjustmentPrompt
                        }
                        .padding(.bottom, 8).padding(.top, 8)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.35)],
                                                   startPoint: .top, endPoint: .bottom))
                        .transition(adjustmentTransition)
                    }
                    if !model.isDemo {
                        bottomCameraControls.padding(.horizontal, 18).padding(.bottom, 4)
                    }
                }
                .animation(interfaceAnimation, value: adjustmentSection != nil)
                if let message = camera.message, !model.isDemo {
                    VStack(spacing: 14) {
                        Image(systemName: "camera").font(.title)
                        Text(message).font(.subheadline).multilineTextAlignment(.center)
                        if camera.permissionDenied {
                            Button("前往设置") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                        } else { Button("重试") { camera.start() } }
                    }.padding(22).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 16)).padding(24)
                }
            }.clipped()
            .onAppear { updatePreviewSize(geometry.size) }
            .onChange(of: geometry.size) { _, size in updatePreviewSize(size) }
        }
    }

    private var adjustmentCategories: some View {
        CameraGlassGroup {
            HStack(spacing: 10) {
                ForEach(CameraAdjustmentSection.allCases, id: \.self) { section in
                    Button { beginAdjustments(section) } label: {
                        Text(section.rawValue).font(.system(size: 15))
                            .foregroundStyle(CameraChrome.ink.opacity(adjustmentSection == nil || adjustmentSection == section ? 1 : 0.5))
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .cameraGlass(in: Capsule(), emphasized: adjustmentSection == section)
                            .overlay(alignment: .bottom) {
                                if adjustmentSection == section {
                                    Capsule().fill(CameraChrome.ink).frame(width: 25, height: 1.5)
                                        .matchedGeometryEffect(id: "section", in: adjustmentSelection)
                                        .padding(.bottom, 5)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(CameraPressStyle())
                    .accessibilityLabel(adjustmentSection == nil ? "打开\(section.rawValue)" : section.rawValue)
                    .accessibilityIdentifier("camera.section.\(section)")
                    .accessibilityAddTraits(adjustmentSection == section ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 2)
        .animation(interfaceAnimation, value: adjustmentSection)
        .disabled(model.busy)
    }

    private var shutterRow: some View {
        VStack(spacing: 0) {
            adjustmentCategories.padding(.bottom, 6)
            CameraGlassGroup {
                ZStack {
                    HStack {
                        Button { openRoll(latest: true) } label: {
                            Group {
                                if let image = model.lastImage { Image(uiImage: image).resizable().scaledToFill() }
                                else { Image(systemName: "photo").font(.system(size: 20, weight: .ultraLight)) }
                            }
                            .frame(width: 46, height: 46).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .cameraGlass(in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(CameraChrome.ink.opacity(0.3), lineWidth: 0.5))
                            .frame(width: 64, height: 80)
                        }.accessibilityLabel("最近照片，打开本卷")
                        Spacer()
                        Button { openRoll(latest: false) } label: {
                            VStack(spacing: 7) {
                                Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .light))
                                Text("修图").font(.system(size: 11))
                            }.frame(width: 64, height: 80).contentShape(Rectangle())
                        }.accessibilityLabel("修图，打开本卷")
                    }
                    Button { model.capture(using: camera, followsFrontPreview: frontPhotoFollowsPreview) } label: {
                        ZStack {
                            Circle().strokeBorder(CameraChrome.ink, lineWidth: 1.5)
                            Circle().fill(CameraChrome.ink).padding(7)
                            if model.busy { ProgressView().tint(CameraChrome.background) }
                        }
                        .frame(width: 74, height: 74)
                        .cameraGlass(in: Circle())
                        .contentShape(Circle())
                    }
                    .accessibilityLabel("拍照")
                    .accessibilityIdentifier("camera.shutter")
                    .disabled(model.busy || model.store == nil || model.recipes.isEmpty ||
                              (!model.isDemo && (!camera.isRunning || !camera.isOrientationReady ||
                               camera.isSwitchingCamera || camera.isSwitchingZoom || CameraController.usesNativePreview)))
                }.frame(height: 86)
            }
            ZStack {
                if let error = camera.cameraSwitchError ?? camera.focusExposureError ?? camera.zoomError {
                    Text(error).font(.system(size: 10)).lineLimit(1)
                } else if adjustmentSection == nil {
                    Button { beginAdjustments(.beauty) } label: {
                        Text("\(model.selectedRecipe.name) · 瘦脸 \(Int((model.stack.beauty.slimFace*100).rounded()))")
                            .font(.system(size: 11)).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 26)
                    }.accessibilityLabel("拍照状态与美颜")
                }
            }
            .frame(height: 26)
            .foregroundStyle(CameraChrome.ink.opacity(0.55))
        }
        .buttonStyle(CameraPressStyle())
        .padding(.horizontal, 18).padding(.top, 7).padding(.bottom, 1)
        .background(CameraChrome.background)
        .overlay(alignment: .top) {
            if !model.status.isEmpty {
                Text(model.status).font(.system(size: 9)).foregroundStyle(CameraChrome.ink.opacity(0.6))
                    .lineLimit(1).offset(y: -13).allowsHitTesting(false)
            }
        }
    }

    private func beginAdjustments(_ section: CameraAdjustmentSection) {
        guard model.beginAdjustments() else { return }
        adjustmentSection = section
    }

    private func cancelAdjustments() {
        model.cancelAdjustments()
        adjustmentSection = nil
    }

    private func finishAdjustments() {
        if model.finishAdjustments() { adjustmentSection = nil }
    }

    private func openRoll(latest: Bool) {
        cancelAdjustments()
        rollStartsAtLatest = latest
        tab = 1
    }

    private var bottomCameraControls: some View {
        Group {
            if camera.position == .front {
                // The front camera has no rear lens presets. Use the center of
                // this same row instead of leaving their space empty.
                if camera.canSwitchCamera { cameraSwitchButton(showPosition: true) }
            } else {
                ZStack {
                    if !camera.availableZoomOptions.isEmpty { zoomControls }
                    if camera.canSwitchCamera {
                        HStack {
                            Spacer()
                            cameraSwitchButton(showPosition: false)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: 36)
        .accessibilityIdentifier("camera.lensControls")
    }

    private func cameraSwitchButton(showPosition: Bool) -> some View {
        Button { camera.switchCamera() } label: {
            HStack(spacing: 7) {
                if showPosition { Text("前置").font(.system(size: 12)) }
                Image(systemName: "camera.rotate").font(.system(size: 17, weight: .light))
            }
            .padding(.horizontal, 10).frame(minWidth: 44).frame(height: 36).contentShape(Rectangle())
        }
        .buttonStyle(CameraPressStyle())
        .accessibilityLabel(camera.position == .back ? "切换到前置摄像头" : "切换到后置摄像头")
        .accessibilityIdentifier("camera.flip")
        .disabled(model.busy || camera.isSwitchingCamera || camera.isSwitchingZoom ||
                  !camera.isRunning || !camera.isOrientationReady)
    }

    private var zoomControls: some View {
        let main = camera.availableZoomOptions.first(where: { $0.id == camera.selectedZoomID && $0.isMainCamera })
            ?? camera.availableZoomOptions.first(where: \.isMainCamera)
        let options = camera.availableZoomOptions.filter { !$0.isMainCamera || $0.id == main?.id }
        return HStack(spacing: 8) {
            ForEach(options) { option in
                Button {
                    if option.isMainCamera, let next = camera.nextMainCameraZoomOption() { camera.selectZoom(next) }
                    else { camera.selectZoom(option) }
                } label: {
                    Text(option.title).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).frame(height: 30)
                        .foregroundStyle(CameraChrome.ink.opacity(camera.selectedZoomID == option.id ? 1 : 0.5))
                        .background(CameraChrome.ink.opacity(camera.selectedZoomID == option.id ? 0.12 : 0), in: Capsule())
                        .frame(height: 36).contentShape(Rectangle())
                }.buttonStyle(CameraPressStyle())
            }
        }.disabled(model.busy || camera.isSwitchingZoom || camera.isSwitchingCamera)
    }

    private var interfaceAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }

    private var adjustmentTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14))
    }
    private func focusGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if exposureStart == nil {
                    focusGeneration += 1
                    exposureStart = camera.exposureBias
                    focusPoint = value.startLocation
                    if !model.isDemo, let frame = model.frames.snapshot() {
                        camera.focus(at: value.startLocation, previewSize: size,
                            bufferSize: CGSize(width: CVPixelBufferGetWidth(frame.pixelBuffer), height: CVPixelBufferGetHeight(frame.pixelBuffer)))
                    }
                }
                if abs(value.translation.height) > 6 {
                    camera.setExposureBias((exposureStart ?? 0) - Float(value.translation.height / 100))
                }
            }.onEnded { _ in
                exposureStart = nil
                focusGeneration += 1
                let generation = focusGeneration
                Task { try? await Task.sleep(for: .seconds(2)); if generation == focusGeneration { focusPoint = nil } }
            }
    }
    private func updatePreviewSize(_ size: CGSize) {
        previewSize = size
        model.setAspect(size)
        services.setCropAspect(Float(size.width / max(1, size.height)))
        refreshDemo()
    }
    private func refreshDemo() {
        if model.isDemo, let image = CIImage(data: SampleScene.data()) { services.setDemoImage(image, recipe: model.selectedRecipe, stack: model.stack) }
    }
    private func updateActivity() {
        let active = tab == 0 && scenePhase == .active
        UIApplication.shared.isIdleTimerDisabled = active && !model.isDemo
        if !active { focusGeneration += 1; focusPoint = nil; exposureStart = nil }
        services.setActive(active && !camera.isSwitchingCamera)
        if active { refreshDemo() }
        if active && !model.isDemo { camera.start() }
        else { camera.stop(); model.frames.clear() }
    }
    private var adjustmentPrompt: some View {
        VStack(spacing: 4) {
            if let proposal = services.adjustment, autoAdjustEnabled {
                VStack(spacing: 5) {
                    HStack(spacing: 8) {
                        Text("\(proposal.delta.reason) · 已准备调整")
                            .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        Button("应用") {
                            if model.applyAutoAdjustment(proposal) { services.appliedAdjustment() }
                        }.font(.system(size: 12, weight: .semibold)).frame(minHeight: 36)
                            .disabled(model.busy || !proposal.delta.hasMeaningfulChange(to: model.stack))
                            .accessibilityLabel("应用十三项建议")
                        Button { services.dismissAdjustment() } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                                .frame(width: 32, height: 36)
                        }.accessibilityLabel("不用本次调整")
                    }
                    if let candidate = proposal.recipeSuggestion {
                        Button {
                            if model.applyAutoAdjustment(proposal, includeRecipe: true) { services.appliedAdjustment() }
                        } label: {
                            Text("\(candidate.recipe.name) · 配方一起应用")
                                .font(.system(size: 12, weight: .medium)).frame(minHeight: 34)
                        }.disabled(model.busy)
                    }
                }.padding(.leading, 12).padding(.trailing, 4)
                    .foregroundStyle(.black).background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal, 20).padding(.bottom, 6)
                    .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
                        if abs(value.translation.width) > 32 { services.dismissAdjustment() }
                    })
            }
            if model.adjustmentUndo != nil {
                Button { _ = model.undoAutoAdjustment() } label: {
                    Label("撤销本次调整", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .medium)).padding(.horizontal, 14).frame(minHeight: 36)
                }.foregroundStyle(.black).background(.white.opacity(0.9), in: Capsule())
                    .disabled(model.busy).padding(.bottom, 6)
            }
        }.buttonStyle(.plain)
    }
}
