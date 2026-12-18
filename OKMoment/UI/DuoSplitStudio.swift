#if canImport(UIKit)
import SwiftUI

enum DuoStudioTab: String, CaseIterable, Identifiable {
    case filmLab
    case instantRoll
    case aiStudio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .filmLab: return "胶片台"
        case .instantRoll: return "审片台"
        case .aiStudio: return "AI 副屏"
        }
    }

    var systemImage: String {
        switch self {
        case .filmLab: return "film"
        case .instantRoll: return "photo.stack"
        case .aiStudio: return "sparkles"
        }
    }
}

/// Native system bar attached to the status edge. No content column or
/// fixed trailing overlay. The OS owns the side, safe area and compression.
@available(iOS 27.1, *)
struct DuoSystemBar<Content: View>: View {
    @Environment(\.toolbarVerticalEdge) private var edge
    let selected: DuoStudioTab?
    let outerAvailable: Bool
    @Binding var outerEnabled: Bool
    @Binding var barVisible: Bool
    let activate: (DuoStudioTab) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)
                .toolbar {
                    if edge != nil {
                        ToolbarItemGroup(placement: .bottomBar) {
                            ForEach(DuoStudioTab.allCases) { item in
                                Button { activate(item) } label: {
                                    Label(item.title, systemImage: item.systemImage)
                                }
                                .tint(selected == item ? CameraPalette.accent : CameraPalette.textPrimary)
                                .accessibilityAddTraits(selected == item ? .isSelected : [])
                            }
                            if outerAvailable {
                                Button { outerEnabled.toggle() } label: {
                                    Label(outerEnabled ? "关闭外屏" : "开启外屏",
                                          systemImage: outerEnabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
                                }
                                .tint(outerEnabled ? CameraPalette.accent : CameraPalette.textPrimary)
                            }
                        }
                        .axisBehavior(.verticalPreferred)
                    }
                }
                .toolbarVerticalBehavior(.automatic)
                .toolbarVerticalCompressionBehavior(.prefersToolbarItems)
        }
        .onChange(of: edge, initial: true) { _, value in
            barVisible = value != nil
            if value != nil { CameraOrientationPolicy.enableDuoRotation() }
        }
    }
}

/// Functional Left Studio Pane on unfolded iPhone Duo — replaces static placeholder imagery
/// with three genuinely useful live darkroom workflows side-by-side with the viewfinder.
struct DuoLeftStudioPane: View {
    @ObservedObject var model: CaptureModel
    @ObservedObject var camera: CameraController
    @ObservedObject var services: ViewfinderServices
    @ObservedObject var geminiSettings: GeminiSettingsModel
    @Binding var selectedTab: DuoStudioTab
    @Binding var autoAdjustEnabled: Bool
    @Binding var showLiveFilmPreviews: Bool
    let onOpenFullRoll: () -> Void

    @State private var tuningSection = 0
    @State private var previewRecordID: UUID?
    @State private var instantPreviewImage: UIImage?
    @State private var instantOriginalImage: UIImage?
    @State private var comparingOriginal = false
    @State private var confirmsInstantDelete = false

    private var activeReviewRecord: CaptureRecord? {
        if let id = previewRecordID, let found = model.records.first(where: { $0.id == id }) {
            return found
        }
        return model.records.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Pane Header
            HStack(spacing: 8) {
                Menu {
                    Picker("工作区", selection: $selectedTab) {
                        ForEach(DuoStudioTab.allCases) { item in
                            Label(item.title, systemImage: item.systemImage).tag(item)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: selectedTab.systemImage).foregroundStyle(CameraPalette.accent)
                        Text(selectedTab.title)
                        Image(systemName: "chevron.down").font(.caption2).foregroundStyle(CameraPalette.textSecondary)
                    }.font(.system(size: 15, weight: .semibold)).foregroundStyle(CameraPalette.textPrimary)
                }
                Spacer()
                if selectedTab == .filmLab {
                    Button {
                        showLiveFilmPreviews.toggle()
                        CameraHaptics.selection()
                    } label: {
                        Text(showLiveFilmPreviews ? "同景开" : "同景关")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(showLiveFilmPreviews ? CameraPalette.background : CameraPalette.textSecondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(showLiveFilmPreviews ? CameraPalette.accent : CameraPalette.panel, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else if selectedTab == .instantRoll {
                    Button("管理本卷") { onOpenFullRoll() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .overlay(alignment: .bottom) { Rectangle().fill(CameraPalette.hairline).frame(height: 0.5) }

            switch selectedTab {
            case .filmLab:
                filmLabContent
            case .instantRoll:
                instantRollContent
            case .aiStudio:
                GeminiCameraStudioView(
                    model: model,
                    camera: camera,
                    settings: geminiSettings,
                    autoAdjustEnabled: $autoAdjustEnabled,
                    isEmbeddedInDuo: true
                )
            }
        }
        .background(CameraPalette.background)
        .overlay(alignment: .trailing) { Rectangle().fill(CameraPalette.hairline).frame(width: 0.5) }
    }

    // MARK: - Mode 1: Film Lab + Live Precision Sliders

    private var filmLabContent: some View {
        let personal = model.recipes.filter { PersonalRecipeRenderer.handles($0.lutName) }
        let classic = model.recipes.filter { !$0.isOriginal && !PersonalRecipeRenderer.handles($0.lutName) }
        let original = model.recipes.first(where: \.isOriginal)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let original {
                    duoFilmChip(original, fullWidth: true)
                }
                if !personal.isEmpty {
                    Text("我的个人配方")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CameraPalette.textSecondary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(personal) { recipe in duoFilmChip(recipe, fullWidth: false) }
                    }
                }
                if !classic.isEmpty {
                    Text("经典胶片")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CameraPalette.textSecondary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(classic) { recipe in duoFilmChip(recipe, fullWidth: false) }
                    }
                }

                Divider().overlay(CameraPalette.hairline)

                // Live Non-Destructive Precision Tuning right next to viewfinder
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("实时调色")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Spacer()
                        FilmMemoryButton(model: model)
                        if model.hasManualColorEdits {
                            Button("重置") {
                                model.resetAllLiveAdjustments()
                                CameraHaptics.detent()
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CameraPalette.accent)
                        }
                    }

                    if !model.selectedRecipe.isOriginal {
                        ParameterSlider(
                            title: "配方强度",
                            value: Binding(get: { model.stack.recipeStrength }, set: model.setStrength),
                            range: 0...1,
                            neutral: model.selectedRecipe.defaultStrength
                        )
                    }

                    HStack(spacing: 6) {
                        duoTuningTab("胶片质感", index: 0)
                        duoTuningTab("13 项精调", index: 1)
                    }
                    .padding(3)
                    .background(CameraPalette.surface, in: Capsule())

                    if tuningSection == 0 {
                        ParameterSlider(title: "色温倾向", value: liveTweak("warmth"), range: -1...1, neutral: 0)
                        ParameterSlider(title: "胶片颗粒", value: liveTweak("grain"), range: 0...1, neutral: 0)
                        ParameterSlider(title: "暗房褪色", value: liveTweak("fade"), range: 0...1, neutral: 0)
                        FilmFinishControls(binding: liveTweak)
                    } else {
                        ColorAdjustmentControls(
                            stack: model.stack,
                            onChange: model.setPajiAdjustment,
                            onReset: model.resetPajiAdjustments
                        )
                    }
                }
            }
            .padding(14)
        }
        .disabled(model.busy)
    }

    private func duoFilmChip(_ recipe: CameraRecipe, fullWidth: Bool) -> some View {
        let selected = recipe.id == model.selectedRecipe.id
        let border: Color = selected ? CameraPalette.accent : CameraPalette.hairline
        return Button {
            model.select(recipe)
            CameraHaptics.selection()
        } label: {
            Group {
                if fullWidth {
                    HStack(spacing: 8) {
                        Circle().fill(recipe.filmSwatchColor).frame(width: 7, height: 7)
                        Text(recipe.name).font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text(recipe.shortCode).font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(CameraPalette.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        if showLiveFilmPreviews, let img = services.thumbnails[recipe.id] {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 48)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            HStack {
                                Circle().fill(recipe.filmSwatchColor).frame(width: 7, height: 7)
                                Spacer()
                                Text(recipe.shortCode)
                                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                                    .foregroundStyle(CameraPalette.textSecondary)
                            }
                        }
                        Text(recipe.name)
                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(8)
                }
            }
            .foregroundStyle(selected ? CameraPalette.accent : CameraPalette.textPrimary)
            .background(selected ? CameraPalette.accentSoft : CameraPalette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(border, lineWidth: selected ? 1.5 : 0.5))
        }
        .buttonStyle(.plain)
    }

    private func duoTuningTab(_ title: String, index: Int) -> some View {
        let active = tuningSection == index
        return Button {
            tuningSection = index
            CameraHaptics.selection()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? CameraPalette.background : CameraPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(active ? CameraPalette.accent : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func liveTweak(_ key: String) -> Binding<Float> {
        Binding(get: { model.stack.tweaks[key, default: 0] }, set: { model.setTweak(key, $0) })
    }

    // MARK: - Mode 2: Instant Tethered Contact Review

    private var instantRollContent: some View {
        VStack(spacing: 10) {
            if let record = activeReviewRecord, let store = model.store {
                ZStack {
                    CameraPalette.surface
                    if let display = (comparingOriginal ? instantOriginalImage : instantPreviewImage) ?? instantPreviewImage {
                        Image(uiImage: display)
                            .resizable()
                            .scaledToFit()
                            .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 40, pressing: { pressing in
                                comparingOriginal = pressing
                            }, perform: {})
                    } else {
                        ProgressView().tint(CameraPalette.accent)
                    }
                    if comparingOriginal {
                        VStack {
                            Text("原图对照")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(CameraPalette.background)
                                .padding(.horizontal, 9)
                                .frame(height: 22)
                                .background(CameraPalette.accent, in: Capsule())
                                .padding(.top, 10)
                            Spacer()
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(CameraPalette.hairline, lineWidth: 0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task(id: ThumbnailCacheKey.digest(recordID: record.id, recipe: record.recipeSnapshot,
                                                    stack: record.stack, maxDimension: 900)) {
                    instantPreviewImage = nil
                    instantOriginalImage = nil
                    if let thumb = try? await ThumbnailCache.shared.thumbnail(for: record, store: store, maxDimension: 900) {
                        guard !Task.isCancelled else { return }
                        instantPreviewImage = thumb
                    }
                    if let originalData = try? await store.original(for: record) {
                        var unstyled = EditStack(recipeId: "original_srgb_v1", recipeStrength: 1, beauty: .zero, tweaks: [:])
                        if let aspect = record.stack.tweaks["cropAspect"] { unstyled.tweaks["cropAspect"] = aspect }
                        let origRecipe = CameraRecipe(id: "original_srgb_v1", name: "原图", lutName: nil,
                            grain: 0, fade: 0, contrast: 0, warmth: 0, vignette: 0, beauty: .zero, defaultStrength: 1)
                        let original = try? await RenderWorker.shared.preview(originalData, recipe: origRecipe, stack: unstyled, maxDimension: 900)
                        guard !Task.isCancelled else { return }
                        instantOriginalImage = original
                    }
                }

                HStack {
                    HStack(spacing: 5) {
                        Circle().fill(record.recipeSnapshot.filmSwatchColor).frame(width: 6, height: 6)
                        Text(record.recipeSnapshot.name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Text("· 长按对比原图")
                            .font(.system(size: 10))
                            .foregroundStyle(CameraPalette.textSecondary)
                    }
                    Spacer()
                    if previewRecordID != nil {
                        Button("跟随最新") { previewRecordID = nil }
                            .font(.caption2).foregroundStyle(CameraPalette.accent)
                    }
                    Button(role: .destructive) {
                        confirmsInstantDelete = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.red.opacity(0.85))
                            .frame(width: 30, height: 30)
                            .background(CameraPalette.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canMutateRecord(record.id))
                }
                .confirmationDialog("删除这张刚拍的照片？", isPresented: $confirmsInstantDelete, titleVisibility: .visible) {
                    Button("删除", role: .destructive) {
                        Task {
                            _ = await model.deleteRecords([record.id])
                            previewRecordID = nil
                        }
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("只删除 App 内的原图、实况短片与参数，系统相册副本会保留。")
                }

                // Recent filmstrip for instant switching
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.records.prefix(12)) { item in
                            let isCurrent = item.id == record.id
                            Button {
                                previewRecordID = previewRecordID == item.id ? nil : item.id
                                CameraHaptics.selection()
                            } label: {
                                DuoMiniThumb(record: item, store: store)
                                    .frame(width: 48, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(isCurrent ? CameraPalette.accent : CameraPalette.hairline,
                                                    lineWidth: isCurrent ? 1.5 : 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(CameraPalette.accent.opacity(0.75))
                    Text("拍摄后这里会即拍即检")
                        .font(.subheadline)
                        .foregroundStyle(CameraPalette.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
    }
}

private struct DuoMiniThumb: View {
    let record: CaptureRecord
    let store: CaptureStore
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            CameraPalette.panel
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: ThumbnailCacheKey.digest(recordID: record.id, recipe: record.recipeSnapshot, stack: record.stack, maxDimension: 160)) {
            let thumb = try? await ThumbnailCache.shared.thumbnail(for: record, store: store, maxDimension: 160)
            guard !Task.isCancelled else { return }
            image = thumb
        }
    }
}
#endif
