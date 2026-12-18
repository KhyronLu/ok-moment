#if canImport(UIKit)
import SwiftUI

/// Shared Keychain-backed Gemini API Key & model preference controller.
@MainActor
final class GeminiSettingsModel: ObservableObject {
    @Published var hasKey = false
    @Published var maskedKey = ""
    @Published var keyDraft = ""
    @Published var showingKeyEditor = false
    @AppStorage("okmoment.geminiModel") var modelRaw = GeminiModelOption.flashLiteLatest.rawValue

    var selectedModel: GeminiModelOption {
        get { GeminiModelOption(rawValue: modelRaw) ?? .flashLiteLatest }
        set { modelRaw = newValue.rawValue; objectWillChange.send() }
    }

    init() { reload() }

    func reload() {
        if let key = GeminiKeychainStore.loadKey() {
            hasKey = true
            maskedKey = GeminiKeychainStore.maskedPreview(key)
        } else {
            hasKey = false
            maskedKey = ""
        }
    }

    func saveDraft() {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = GeminiKeychainStore.saveKey(trimmed)
        keyDraft = ""
        showingKeyEditor = false
        reload()
    }

    func clearKey() {
        GeminiKeychainStore.clearKey()
        keyDraft = ""
        reload()
    }

    func currentAPIKey() -> String? {
        GeminiKeychainStore.loadKey()
    }
}

/// Reusable darkroom Gemini key configuration bar (Keychain only, zero file/git storage).
struct GeminiKeyConfigBanner: View {
    @ObservedObject var settings: GeminiSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: settings.hasKey ? "key.fill" : "key")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(settings.hasKey ? CameraPalette.accent : CameraPalette.textSecondary)
                Text(settings.hasKey ? "Gemini Key · \(settings.maskedKey)" : "未配置 Gemini API Key")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(CameraPalette.textPrimary)
                Spacer()
                Menu {
                    ForEach(GeminiModelOption.allCases) { option in
                        Button {
                            settings.selectedModel = option
                            CameraHaptics.selection()
                        } label: {
                            if settings.selectedModel == option {
                                Label(option.label, systemImage: "checkmark")
                            } else {
                                Text(option.label)
                            }
                        }
                    }
                } label: {
                    Text(settings.selectedModel.shortLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(CameraPalette.accentSoft, in: Capsule())
                }

                Button(settings.showingKeyEditor ? "收起" : (settings.hasKey ? "更换" : "配置")) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        settings.showingKeyEditor.toggle()
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CameraPalette.accent)
            }

            if settings.showingKeyEditor || !settings.hasKey {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        SecureField("粘贴 Google AI Studio API Key", text: $settings.keyDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 12).monospaced())
                            .padding(.horizontal, 10)
                            .frame(height: 36)
                            .background(CameraPalette.background, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(CameraPalette.hairline, lineWidth: 0.5))

                        Button("保存") {
                            settings.saveDraft()
                            CameraHaptics.detent()
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CameraPalette.background)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(settings.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? CameraPalette.panel : CameraPalette.accent, in: RoundedRectangle(cornerRadius: 8))
                        .disabled(settings.keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    HStack {
                        Text("仅保存在本机 iOS 钥匙串，不上传仓库。")
                            .font(.system(size: 10))
                            .foregroundStyle(CameraPalette.textSecondary)
                        Spacer()
                        if settings.hasKey {
                            Button("清除 Key", role: .destructive) {
                                settings.clearKey()
                            }
                            .font(.system(size: 10, weight: .medium))
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.hairline, lineWidth: 0.5))
    }
}

/// Live Camera AI Panel:
/// 1) 拍前构图与光线教练 (on-demand single-frame Gemini multimodal analysis)
/// 2) 一句话 AI 调色师 (natural language -> non-destructive live recipe + EditStack)
struct GeminiCameraStudioView: View {
    @ObservedObject var model: CaptureModel
    @ObservedObject var camera: CameraController
    @ObservedObject var settings: GeminiSettingsModel
    @Binding var autoAdjustEnabled: Bool
    var isEmbeddedInDuo: Bool = false
    var onDismiss: (() -> Void)? = nil

    @State private var mode = 0 // 0 = 构图教练, 1 = 一句话调色
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var coachResult: GeminiCoachResult?
    @State private var colorLooks: [GeminiLookSuggestion] = []
    @State private var promptText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !isEmbeddedInDuo {
                    HStack {
                        HStack(spacing: 7) {
                            Image(systemName: "sparkles").foregroundStyle(CameraPalette.accent)
                            Text("Gemini 拍摄助手")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        Spacer()
                        if let onDismiss {
                            Button("完成") { onDismiss() }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CameraPalette.accent)
                        }
                    }
                }

                GeminiKeyConfigBanner(settings: settings)

                // Mode Switcher
                HStack(spacing: 6) {
                    modePill("拍前构图教练", index: 0)
                    modePill("AI 胶片调色", index: 1)
                }
                .padding(3)
                .background(CameraPalette.surface, in: Capsule())
                .overlay(Capsule().stroke(CameraPalette.hairline, lineWidth: 0.5))

                if mode == 0 {
                    coachSection
                } else {
                    coloristSection
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(Color.red.opacity(0.9))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                if model.aiLookUndo != nil {
                    Button {
                        if model.undoAILook() { CameraHaptics.detent() }
                    } label: {
                        Label("撤销刚应用的 AI 方案", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CameraPalette.accent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(CameraPalette.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }

                // Local on-device auto-adjust toggle remains cleanly accessible
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地环境自动建议")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CameraPalette.textPrimary)
                        Text("离线低功耗统计，画面稳定后轻提示")
                            .font(.system(size: 11))
                            .foregroundStyle(CameraPalette.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: $autoAdjustEnabled).labelsHidden()
                }
                .padding(12)
                .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.hairline, lineWidth: 0.5))
            }
            .padding(isEmbeddedInDuo ? 14 : 20)
        }
        .background(CameraPalette.background)
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
    }

    private var coachSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Task { await runCoach() }
            } label: {
                HStack(spacing: 8) {
                    if loading {
                        ProgressView().tint(CameraPalette.background)
                    } else {
                        Image(systemName: "viewfinder")
                    }
                    Text(loading ? "正在观察取景画面…" : "分析当前取景构图与光线")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(CameraPalette.background)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(CameraPalette.accent, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(loading || !settings.hasKey)
            .opacity(settings.hasKey ? 1 : 0.45)

            if let coach = coachResult {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(coach.moodTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CameraPalette.accent)
                        Spacer()
                        if let focal = coach.suggestedFocal {
                            Text("建议 \(focal)")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(CameraPalette.background)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(CameraPalette.accent, in: Capsule())
                        }
                        if let ev = coach.suggestedEV, abs(ev) >= 0.05 {
                            Text(String(format: "%+.1f EV", ev))
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(CameraPalette.textPrimary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(CameraPalette.panel, in: Capsule())
                        }
                    }

                    Label {
                        Text(coach.framingTip)
                            .font(.system(size: 13))
                            .foregroundStyle(CameraPalette.textPrimary)
                    } icon: {
                        Image(systemName: "crop").foregroundStyle(CameraPalette.accent)
                    }

                    Label {
                        Text(coach.lightingNote)
                            .font(.system(size: 13))
                            .foregroundStyle(CameraPalette.textSecondary)
                    } icon: {
                        Image(systemName: "sun.max").foregroundStyle(CameraPalette.accent)
                    }

                    if let look = coach.recommendedLook {
                        Divider().overlay(CameraPalette.hairline)
                        lookCard(look, actionTitle: "应用推荐配方") {
                            if model.applyAILook(look) {
                                if let ev = coach.suggestedEV, !model.isDemo {
                                    camera.setExposureBias(ev)
                                }
                                CameraHaptics.detent()
                            }
                        }
                    }
                }
                .padding(14)
                .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(CameraPalette.accent.opacity(0.32), lineWidth: 0.5))
            }
        }
    }

    private var coloristSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Quick style prompt chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(GeminiFilmAdvisor.quickColorPrompts, id: \.self) { chip in
                        Button {
                            promptText = chip
                            Task { await runLiveColorist() }
                        } label: {
                            Text(chip)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(CameraPalette.textPrimary)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(CameraPalette.panel, in: Capsule())
                                .overlay(Capsule().stroke(CameraPalette.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .disabled(loading || !settings.hasKey)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("输入想要的氛围，或留空让 AI 自由挑风格", text: $promptText)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CameraPalette.hairline, lineWidth: 0.5))

                Button {
                    Task { await runLiveColorist() }
                } label: {
                    Group {
                        if loading {
                            ProgressView().tint(CameraPalette.background)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                    .foregroundStyle(CameraPalette.background)
                    .frame(width: 40, height: 40)
                    .background(CameraPalette.accent, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(loading || !settings.hasKey)
                .opacity(settings.hasKey ? 1 : 0.45)
            }

            ForEach(colorLooks) { look in
                lookCard(look, actionTitle: "套用到取景") {
                    if model.applyAILook(look) { CameraHaptics.detent() }
                }
            }
        }
    }

    private func lookCard(_ look: GeminiLookSuggestion, actionTitle: String, onApply: @escaping () -> Void) -> some View {
        let recipe = model.recipes.first(where: { $0.id == look.recipeId })
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let recipe {
                    Circle().fill(recipe.filmSwatchColor).frame(width: 7, height: 7)
                }
                Text(look.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CameraPalette.textPrimary)
                if let recipe {
                    Text(recipe.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CameraPalette.accent)
                }
                Spacer()
                Button(actionTitle, action: onApply)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CameraPalette.background)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(CameraPalette.accent, in: Capsule())
            }
            Text(look.rationale)
                .font(.caption)
                .foregroundStyle(CameraPalette.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(look.summaryChips, id: \.self) { chip in
                        Text(chip)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(CameraPalette.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(CameraPalette.panel, in: Capsule())
                    }
                }
            }
        }
        .padding(12)
        .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.hairline, lineWidth: 0.5))
    }

    private func modePill(_ title: String, index: Int) -> some View {
        let selected = mode == index
        return Button {
            mode = index
            CameraHaptics.selection()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? CameraPalette.background : CameraPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(selected ? CameraPalette.accent : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func captureCurrentJPEG() -> Data? {
        if model.isDemo, let img = model.demoImage {
            return GeminiFilmAdvisor.prepareJPEG(from: img)
        }
        if let frame = model.frames.snapshot() {
            return GeminiFilmAdvisor.prepareJPEG(from: frame.pixelBuffer)
        }
        return nil
    }

    private func runCoach() async {
        guard let key = settings.currentAPIKey() else {
            errorMessage = GeminiAdvisorError.missingAPIKey.errorDescription
            return
        }
        guard let jpeg = captureCurrentJPEG() else {
            errorMessage = GeminiAdvisorError.invalidImage.errorDescription
            return
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            let focals = camera.availableZoomOptions.map(\.title)
            coachResult = try await GeminiFilmAdvisor.analyzeForCoaching(
                jpegData: jpeg,
                recipes: model.recipes,
                currentRecipe: model.selectedRecipe,
                availableFocals: focals,
                apiKey: key,
                model: settings.selectedModel
            )
            CameraHaptics.detent()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runLiveColorist() async {
        guard let key = settings.currentAPIKey() else {
            errorMessage = GeminiAdvisorError.missingAPIKey.errorDescription
            return
        }
        guard let jpeg = captureCurrentJPEG() else {
            errorMessage = GeminiAdvisorError.invalidImage.errorDescription
            return
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            colorLooks = try await GeminiFilmAdvisor.suggestColorLooks(
                jpegData: jpeg,
                recipes: model.recipes,
                currentRecipe: model.selectedRecipe,
                userPrompt: promptText,
                lockRecipeToCurrent: false,
                apiKey: key,
                model: settings.selectedModel
            )
            CameraHaptics.detent()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Post-capture Roll AI Colorist Sheet: generates non-destructive `EditStack` deltas
/// for an existing photo while strictly preserving `recipeSnapshot`, `capturedStack`, and `original.img`.
struct GeminiRollColoristSheet: View {
    @ObservedObject var photoModel: CameraRollPhotoModel
    @StateObject private var settings = GeminiSettingsModel()
    let canMutate: Bool
    let onDismiss: () -> Void

    @State private var promptText = ""
    @State private var loading = false
    @State private var looks: [GeminiLookSuggestion] = []
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "sparkles").foregroundStyle(CameraPalette.accent)
                        Text("AI 胶片调色师")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Spacer()
                    if photoModel.hasEditsFromCapture {
                        Button("还原拍摄") {
                            photoModel.restoreCapturedStack()
                            CameraHaptics.detent()
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(CameraPalette.textSecondary)
                        .padding(.trailing, 8)
                    }
                    Button("完成") { onDismiss() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CameraPalette.accent)
                }

                GeminiKeyConfigBanner(settings: settings)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(GeminiFilmAdvisor.quickColorPrompts, id: \.self) { chip in
                            Button {
                                promptText = chip
                                Task { await generateLooks() }
                            } label: {
                                Text(chip)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(CameraPalette.textPrimary)
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                    .background(CameraPalette.panel, in: Capsule())
                                    .overlay(Capsule().stroke(CameraPalette.hairline, lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                            .disabled(loading || !settings.hasKey || !canMutate)
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("描述想要的色调，或留空自动给 3 套方案", text: $promptText)
                        .font(.system(size: 13))
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(CameraPalette.hairline, lineWidth: 0.5))

                    Button {
                        Task { await generateLooks() }
                    } label: {
                        Group {
                            if loading {
                                ProgressView().tint(CameraPalette.background)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                        }
                        .foregroundStyle(CameraPalette.background)
                        .frame(width: 40, height: 40)
                        .background(CameraPalette.accent, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .disabled(loading || !settings.hasKey || !canMutate)
                    .opacity(settings.hasKey && canMutate ? 1 : 0.45)
                }

                if !canMutate {
                    Text("照片正在导出相册，完成后即可应用 AI 调色。")
                        .font(.caption)
                        .foregroundStyle(CameraPalette.textSecondary)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(Color.red.opacity(0.9))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                ForEach(looks) { look in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(look.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CameraPalette.textPrimary)
                            Spacer()
                            Button("试看并应用") {
                                photoModel.applyAILook(look)
                                CameraHaptics.detent()
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CameraPalette.background)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(CameraPalette.accent, in: Capsule())
                            .disabled(!canMutate)
                        }
                        Text(look.rationale)
                            .font(.caption)
                            .foregroundStyle(CameraPalette.textSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(look.summaryChips, id: \.self) { chip in
                                    Text(chip)
                                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                                        .foregroundStyle(CameraPalette.textSecondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(CameraPalette.panel, in: Capsule())
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(CameraPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(CameraPalette.hairline, lineWidth: 0.5))
                }
            }
            .padding(20)
        }
        .presentationDetents([.height(440), .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .large))
        .presentationBackground(CameraPalette.background)
        .preferredColorScheme(.dark)
        .tint(CameraPalette.accent)
    }

    private func generateLooks() async {
        guard let key = settings.currentAPIKey() else {
            errorMessage = GeminiAdvisorError.missingAPIKey.errorDescription
            return
        }
        guard let sourceImage = photoModel.image,
              let jpeg = GeminiFilmAdvisor.prepareJPEG(from: sourceImage) else {
            errorMessage = GeminiAdvisorError.invalidImage.errorDescription
            return
        }
        loading = true
        errorMessage = nil
        defer { loading = false }
        do {
            looks = try await GeminiFilmAdvisor.suggestColorLooks(
                jpegData: jpeg,
                recipes: [photoModel.record.recipeSnapshot],
                currentRecipe: photoModel.record.recipeSnapshot,
                userPrompt: promptText,
                lockRecipeToCurrent: true,
                apiKey: key,
                model: settings.selectedModel
            )
            CameraHaptics.detent()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif
