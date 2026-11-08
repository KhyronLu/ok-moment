import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @StateObject private var model = CaptureModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingHistory = false
    @State private var showingSettings = false

    var body: some View {
        GeometryReader { geometry in
            let previewSize = CGSize(width: geometry.size.width,
                height: geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom)
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("OK MOMENT").font(.system(.caption, design: .monospaced).weight(.semibold)).tracking(3)
                            Text(model.selectedRecipe.name).font(.title2.weight(.medium))
                        }
                        Spacer()
                        Text(model.isDemo ? "演示样片" : "实时成片")
                            .font(.caption).padding(.horizontal, 12).padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule())
                        Button { showingSettings = true } label: {
                            Image(systemName: "slider.horizontal.3").font(.title3)
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel("我的偏好").disabled(model.busy)
                    }.padding(.horizontal, 24).padding(.top, 16)
                    Spacer()
                    if let message = camera.message, !model.isDemo {
                        VStack(spacing: 12) {
                            Image(systemName: "camera.fill").font(.title)
                            Text(message).multilineTextAlignment(.center)
                            if camera.permissionDenied {
                                Button("前往设置允许相机") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                                }.buttonStyle(.borderedProminent)
                            } else { Button("重试") { camera.start() }.buttonStyle(.bordered) }
                        }.padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24)).padding(24)
                        Spacer()
                    }
                    RecipeStrip(recipes: model.recipes, selectedID: model.selectedRecipe.id, select: model.select)
                        .disabled(model.busy)
                    HStack {
                        Button {
                            showingHistory = true
                        } label: {
                            Group {
                                if let image = model.lastImage { Image(uiImage: image).resizable().scaledToFill() }
                                else { Image(systemName: "photo.on.rectangle").font(.title2).frame(maxWidth: .infinity, maxHeight: .infinity).background(.white.opacity(0.12)) }
                            }.frame(width: 48, height: 58).clipped().clipShape(RoundedRectangle(cornerRadius: 9))
                        }.accessibilityLabel("本机拍摄记录").disabled(model.busy)
                        Spacer()
                        Button { model.capture(using: camera) } label: {
                            ZStack {
                                Circle().stroke(.white, lineWidth: 3).frame(width: 80, height: 80)
                                Circle().fill(.white).frame(width: 66, height: 66)
                                if model.busy { ProgressView().tint(.black) }
                            }
                        }.disabled(model.busy || model.store == nil || model.recipes.isEmpty || (!camera.isRunning && !model.isDemo))
                            .opacity(camera.isRunning || model.isDemo ? 1 : 0.4)
                            .accessibilityLabel(model.isDemo ? "试拍演示样片" : "拍照")
                        Spacer()
                        Text("1×").font(.callout.monospaced()).frame(width: 48, height: 58)
                    }.padding(.horizontal, 36).padding(.top, 18)
                    Text(model.status).font(.caption2).foregroundStyle(.white.opacity(0.7))
                        .padding(.top, 14).padding(.bottom, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    ZStack {
                        Color.black
                        if model.isDemo, let image = model.demoImage {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: previewSize.width, height: previewSize.height).clipped()
                        } else {
                            FilteredCameraPreview(frames: model.frames,
                                isActive: camera.isRunning && scenePhase == .active && model.reviewing == nil
                                    && !showingHistory && !showingSettings)
                        }
                        LinearGradient(colors: [.black.opacity(0.5), .clear, .clear, .black.opacity(0.85)],
                            startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
                    }.ignoresSafeArea()
                }
            .onAppear { model.setAspect(previewSize) }
            .onChange(of: previewSize) { _, size in model.setAspect(size) }
        }
        .tint(Color(red: 0.93, green: 0.83, blue: 0.52))
        .task {
            camera.onFrame = { [frames = model.frames] buffer in frames.updateFrame(buffer) }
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
        .sheet(isPresented: $showingSettings) {
            SettingsScreen(preferences: model.preferences, recipes: model.recipes, defaultBeauty: model.selectedRecipe.beauty)
        }
        .sheet(item: $model.reviewing) { record in
            if let store = model.store { ReviewScreen(record: record, store: store, capture: model) }
        }
        .alert("提示", isPresented: Binding(get: { model.errorMessage != nil && model.reviewing == nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("知道了", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}
