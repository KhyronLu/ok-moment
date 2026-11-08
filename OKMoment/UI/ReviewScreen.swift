import SwiftUI

struct ReviewScreen: View {
    @StateObject private var editor: ReviewModel
    @ObservedObject var capture: CaptureModel
    @Environment(\.dismiss) private var dismiss
    @State private var closing = false
    @State private var confirmDelete = false
    @State private var showsColorAdjustments = false

    init(record: CaptureRecord, store: CaptureStore, capture: CaptureModel) {
        _editor = StateObject(wrappedValue: ReviewModel(record: record, store: store, changed: capture.recordChanged))
        self.capture = capture
    }

    private var locked: Bool { editor.exporting || editor.deleting || closing || capture.busy }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 12) {
                        ZStack {
                            Color.black
                            if let image = editor.image {
                                Image(uiImage: image).resizable().scaledToFit()
                            } else { ProgressView("读取原图…") }
                        }
                        .frame(height: max(230, geometry.size.height * 0.49))
                        .overlay(alignment: .topTrailing) {
                            if editor.rendering {
                                ProgressView().padding(10).background(.ultraThinMaterial, in: Capsule()).padding(10)
                            }
                        }
                        VStack(spacing: 4) {
                            HStack(alignment: .top) {
                                Text("参数可回改 · 原图保留")
                                Spacer(minLength: 8)
                                Text(editor.rendering ? "实时更新中…" : editor.saveStatus)
                                    .multilineTextAlignment(.trailing)
                            }.font(.caption2).foregroundStyle(.secondary).padding(.bottom, 8)
                            HStack(spacing: 6) {
                                adjustmentTab("风格", color: false)
                                adjustmentTab("调色", color: true)
                                Spacer()
                            }.padding(.bottom, 8)
                            if showsColorAdjustments {
                                ColorAdjustmentControls(stack: editor.record.stack,
                                    onChange: editor.setPajiAdjustment,
                                    onReset: editor.resetPajiAdjustments)
                            } else {
                                ParameterSlider(title: "强度", value: Binding(
                                    get: { editor.record.stack.recipeStrength }, set: editor.setStrength))
                                ParameterSlider(title: "风格色温", value: tweak("warmth"), range: -1...1)
                                ParameterSlider(title: "颗粒", value: tweak("grain"))
                                ParameterSlider(title: "褪色", value: tweak("fade"))
                            }
                            Button("恢复拍摄时参数", systemImage: "arrow.uturn.backward") { editor.restore() }
                                .font(.footnote).foregroundStyle(.secondary).frame(minHeight: 44)
                                .disabled(editor.record.stack == editor.record.capturedStack)
                            Button { Task { await editor.export() } } label: {
                                HStack(spacing: 8) {
                                    if editor.exporting || capture.busy { ProgressView().tint(CameraPalette.background) }
                                    Text(capture.busy ? "正在导出…" : "导出到相册")
                                        .font(.body.weight(.semibold))
                                }
                                .foregroundStyle(CameraPalette.background)
                                .frame(maxWidth: .infinity).frame(minHeight: 50)
                                .background(CameraPalette.accent, in: RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(.plain).disabled(editor.image == nil)
                        }.disabled(locked)
                    }.padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 20)
                }.scrollBounceBehavior(.basedOnSize)
            }
            .background(CameraPalette.background)
            .navigationTitle(editor.record.recipeSnapshot.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(CameraPalette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { confirmDelete = true } label: {
                        Image(systemName: "trash").frame(width: 44, height: 44)
                    }.tint(.white).accessibilityLabel("删除照片").disabled(locked)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        closing = true
                        Task {
                            if await editor.flush() { dismiss() }
                            closing = false
                        }
                    }.fontWeight(.semibold).disabled(locked)
                }
            }
        }
        .tint(CameraPalette.accent)
        .interactiveDismissDisabled()
        .task { await editor.load() }
        .onDisappear { editor.cancelRendering() }
        .alert("删除这张照片？", isPresented: $confirmDelete) {
            Button("删除本机记录", role: .destructive) {
                guard !locked else { return }
                closing = true
                Task {
                    if await editor.delete() {
                        capture.recordDeleted(editor.record.id)
                        await capture.loadRecords()
                        dismiss()
                    }
                    closing = false
                }
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("将删除 App 内的原图和参数，无法恢复。已导出到系统相册的照片会保留。")
        }
        .alert("提示", isPresented: Binding(get: {
            editor.errorMessage != nil || capture.errorMessage != nil
        }, set: { if !$0 { editor.errorMessage = nil; capture.errorMessage = nil } })) {
            Button("知道了", role: .cancel) { editor.errorMessage = nil; capture.errorMessage = nil }
        } message: { Text(editor.errorMessage ?? capture.errorMessage ?? "") }
    }

    private func tweak(_ key: String) -> Binding<Float> {
        Binding(get: { editor.record.stack.tweaks[key] ?? 0 }, set: { editor.setTweak(key, $0) })
    }

    private func adjustmentTab(_ title: String, color: Bool) -> some View {
        Button { showsColorAdjustments = color } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18).frame(minHeight: 44)
                .foregroundStyle(showsColorAdjustments == color ? CameraPalette.background : .white)
                .background(showsColorAdjustments == color ? CameraPalette.accent : CameraPalette.panel,
                            in: Capsule())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(showsColorAdjustments == color ? .isSelected : [])
    }
}
