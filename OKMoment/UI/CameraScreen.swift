import CoreImage
import CoreVideo
import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var model: CaptureModel
    @StateObject private var services: ViewfinderServices
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("okmoment.autoAdjustEnabled") private var autoAdjustEnabled = true
    @AppStorage("okmoment.mirrorFrontPreview") private var frontPreviewMirrored = true
    @AppStorage("okmoment.frontPhotoFollowsPreview") private var frontPhotoFollowsPreview = true
    @State private var tab = 0
    @State private var showingBeauty = false
    @State private var showingInspiration = false
    @State private var adjustmentSection = 0
    @State private var focusPoint: CGPoint?
    @State private var focusGeneration = 0
    @State private var exposureStart: Float?
    @State private var previewSize = CGSize.zero

    init() {
        let capture = CaptureModel()
        _model = StateObject(wrappedValue: capture)
        _services = StateObject(wrappedValue: ViewfinderServices(recipes: capture.recipes))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if tab == 0 {
                viewfinder
                shutterRow
            } else { CameraRollScreen(capture: model) }
            bottomBar
        }
        .background(.black).foregroundStyle(.white)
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
            updateActivity()
            refreshDemo()
            await model.loadRecords()
        }
        .onDisappear { camera.stop(); model.frames.clear(); services.setActive(false); UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: scenePhase) { _, _ in updateActivity() }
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
        .sheet(isPresented: $showingBeauty) { beautySheet }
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
        HStack {
            Text("OK Moment").font(.system(size: 25, weight: .medium, design: .serif))
            Spacer()
            if tab == 0 && !model.isDemo && camera.canSwitchCamera {
                Button { camera.switchCamera() } label: {
                    Image(systemName: "camera.rotate")
                        .font(.system(size: 20)).frame(width: 44, height: 44)
                }
                .accessibilityLabel(camera.position == .back ? "切换到前置摄像头" : "切换到后置摄像头")
                .disabled(model.busy || camera.isSwitchingCamera || camera.isSwitchingZoom ||
                          !camera.isRunning || (!camera.isOrientationReady && !CameraController.usesNativePreview))
            }
            Button { showingInspiration = true } label: {
                Image(systemName: "sparkles").font(.system(size: 20)).frame(width: 40, height: 44)
            }.accessibilityLabel("灵感，即将开放")
            Menu {
                Button("本卷", systemImage: "square.grid.2x2") { tab = 1 }
                Toggle("自动调整", isOn: $autoAdjustEnabled)
                if camera.canSwitchCamera && !model.isDemo {
                    Toggle("前摄镜像取景", isOn: $frontPreviewMirrored)
                        .disabled(model.busy || camera.isSwitchingCamera)
                    Toggle("前摄成片跟随取景", isOn: $frontPhotoFollowsPreview)
                        .disabled(model.busy || camera.isSwitchingCamera)
                }
            } label: { Image(systemName: "line.3.horizontal").font(.system(size: 21)).frame(width: 36, height: 44) }
                .accessibilityLabel("菜单")
        }.buttonStyle(.plain).padding(.horizontal, 20).frame(height: 56)
    }

    private var viewfinder: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.07)
                if model.isDemo, let image = model.demoImage {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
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
                    if exposureStart != nil {
                        Text(String(format: "%+.1f EV", camera.exposureBias)).font(.caption.monospacedDigit())
                            .padding(6).background(.black.opacity(0.5), in: Capsule())
                            .position(x: min(geometry.size.width - 42, max(42, point.x)), y: max(18, point.y - 44))
                            .allowsHitTesting(false)
                    }
                }
                VStack {
                    if !camera.availableZoomOptions.isEmpty && !model.isDemo { zoomControls.padding(.top, 10) }
                    Spacer(minLength: 0)
                    adjustmentPrompt
                    filmStrip.padding(.top, 18).padding(.bottom, 10)
                        .background(LinearGradient(colors: [.clear, .black.opacity(0.58)], startPoint: .top, endPoint: .bottom))
                }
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

    private var filmStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(model.recipes) { recipe in
                    let selected = recipe.id == model.selectedRecipe.id
                    Button { model.select(recipe) } label: {
                        VStack(spacing: 5) {
                            Group {
                                if let image = services.thumbnails[recipe.id] { Image(uiImage: image).resizable().scaledToFill() }
                                else { Rectangle().fill(.white.opacity(0.12)) }
                            }.frame(height: 64).clipped().clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? .white : .white.opacity(0.15), lineWidth: selected ? 2 : 0.5))
                            Text(recipe.name).font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1)
                            Circle().fill(selected ? .white : .clear).frame(width: 4, height: 4)
                        }.frame(width: max(76, min(112, (previewSize.width - 64) / 5)))
                    }.buttonStyle(.plain).accessibilityLabel("\(recipe.name)配方")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal, 16)
        }.disabled(model.busy)
    }

    private var shutterRow: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                Button { showingBeauty = true } label: {
                    VStack(spacing: 4) {
                        Text("\(model.selectedRecipe.name) · 瘦脸 \(Int((model.stack.beauty.slimFace * 100).rounded()))")
                            .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        Text("磨皮 · 提亮 · 瘦脸").font(.system(size: 9)).foregroundStyle(.white.opacity(0.55))
                    }.padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 46)
                        .background(.white.opacity(0.09), in: Capsule())
                }.accessibilityLabel("拍照状态与强度")
                Button { model.capture(using: camera, followsFrontPreview: frontPhotoFollowsPreview) } label: {
                    ZStack {
                        Circle().stroke(.white, lineWidth: 3).frame(width: 76, height: 76)
                        Circle().stroke(.white.opacity(0.4), lineWidth: 1).frame(width: 64, height: 64)
                        if model.busy { ProgressView().tint(.white) }
                    }.frame(width: 82, height: 82)
                        .contentShape(Circle()) // Include the empty center in the shutter's touch target.
                }.accessibilityLabel("拍照")
                    .disabled(model.busy || model.store == nil || model.recipes.isEmpty || (!model.isDemo && (!camera.isRunning || !camera.isOrientationReady || camera.isSwitchingCamera || camera.isSwitchingZoom || CameraController.usesNativePreview)))
                Button { showingInspiration = true } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "sparkles").font(.system(size: 21))
                        Text("Inspiration").font(.system(size: 10))
                    }.frame(maxWidth: .infinity).frame(height: 54)
                }.accessibilityLabel("灵感，即将开放")
            }.buttonStyle(.plain)
            Text(camera.cameraSwitchError ?? camera.focusExposureError ?? camera.zoomError ?? model.status)
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1).frame(height: 14)
        }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 2)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton("拍照", index: 0)
            Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 18)
            tabButton("修图", index: 1)
        }.frame(height: 54).overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5) }
    }
    private func tabButton(_ title: String, index: Int) -> some View {
        Button { tab = index } label: { Text(title).font(.system(size: 15, weight: tab == index ? .semibold : .regular))
            .foregroundStyle(.white.opacity(tab == index ? 1 : 0.4)).frame(maxWidth: .infinity).frame(height: 54) }
            .buttonStyle(.plain).accessibilityAddTraits(tab == index ? .isSelected : [])
    }
    private var beautySheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(model.selectedRecipe.name).font(.headline)
                    Spacer()
                    Button("完成") { showingBeauty = false }.font(.subheadline)
                }
                if model.selectedRecipe.isOriginal {
                    Text("无滤镜，可继续手动调色").font(.caption).foregroundStyle(.secondary)
                } else {
                    ParameterSlider(title: "配方强度", value: Binding(get: { model.stack.recipeStrength }, set: model.setStrength))
                }
                Picker("调节分类", selection: $adjustmentSection) {
                    Text("风格").tag(0)
                    Text("13项调色").tag(1)
                    Text("美颜").tag(2)
                }.pickerStyle(.segmented)
                if adjustmentSection == 0 {
                    ParameterSlider(title: "风格色温", value: liveTweak("warmth"), range: -1...1)
                    ParameterSlider(title: "颗粒", value: liveTweak("grain"))
                    ParameterSlider(title: "褪色", value: liveTweak("fade"))
                } else if adjustmentSection == 1 {
                    ColorAdjustmentControls(stack: model.stack, onChange: model.setPajiAdjustment,
                        onReset: model.resetPajiAdjustments)
                } else {
                    ParameterSlider(title:"磨皮",value:Binding(get:{ model.stack.beauty.smooth },set:model.setSmooth))
                    ParameterSlider(title:"提亮",value:Binding(get:{ model.stack.beauty.brighten },set:model.setBrighten))
                    ParameterSlider(title:"瘦脸",value:Binding(get:{ model.stack.beauty.slimFace },set:model.setSlimFace))
                    Text("OK Moment 点位")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding(24)
        }.presentationDetents([.height(460), .large])
            // Keep the live image undimmed while judging color/strength. The
            // standard modal backdrop otherwise changes its apparent tones.
            .presentationBackgroundInteraction(.enabled(upThrough: .large))
            .presentationBackground(.black)
            .preferredColorScheme(.dark).tint(.white)
    }
    private func liveTweak(_ key: String) -> Binding<Float> {
        Binding(get: { model.stack.tweaks[key, default: 0] }, set: { model.setTweak(key, $0) })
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
                        .background(camera.selectedZoomID == option.id ? .white.opacity(0.32) : .black.opacity(0.4), in: Capsule())
                }.buttonStyle(.plain)
            }
        }.disabled(model.busy || camera.isSwitchingZoom || camera.isSwitchingCamera)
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
