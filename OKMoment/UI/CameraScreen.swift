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
                    Text(model.isDemo ? "OK MOMENT · 演示" : "OK MOMENT")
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
                    VStack(spacing: 22) {
                        RecipeStrip(recipes: model.recipes, selectedID: model.selectedRecipe.id, select: model.select)
                            .disabled(model.busy)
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
                                .disabled(model.busy || model.store == nil || model.recipes.isEmpty || (!camera.isRunning && !model.isDemo))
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
                        } else {
                            FilteredCameraPreview(frames: model.frames,
                                isActive: camera.isRunning && scenePhase == .active && model.reviewing == nil
                                    && !showingHistory && !showingSettings)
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
        .fullScreenCover(isPresented: $showingSettings) {
            SettingsScreen(preferences: model.preferences, recipes: model.recipes, defaultBeauty: model.selectedRecipe.beauty)
        }
        .fullScreenCover(item: $model.reviewing) { record in
            if let store = model.store { ReviewScreen(record: record, store: store, capture: model) }
        }
        .alert("提示", isPresented: Binding(get: { model.errorMessage != nil && model.reviewing == nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("知道了", role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}
