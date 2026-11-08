import SwiftUI

struct ReviewScreen: View {
    @StateObject private var editor: ReviewModel
    @ObservedObject var capture: CaptureModel
    @Environment(\.dismiss) private var dismiss
    @State private var closing = false

    init(record: CaptureRecord, store: CaptureStore, capture: CaptureModel) {
        _editor = StateObject(wrappedValue: ReviewModel(record: record, store: store, changed: capture.recordChanged))
        self.capture = capture
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 20) {
                        ZStack {
                            Color.black
                            if let image = editor.image {
                                Image(uiImage: image).resizable().scaledToFit()
                            } else { ProgressView("读取原图…") }
                        }
                        .frame(height: max(220, geometry.size.height * 0.47))
                        .overlay(alignment: .topTrailing) {
                            if editor.rendering { ProgressView().padding(12).background(.ultraThinMaterial, in: Capsule()).padding(12) }
                        }
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("修改的是参数，原图始终保留").font(.subheadline.weight(.medium))
                                Text("每次都从原图重新生成成片；滑杆不会覆盖原图。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            ParameterSlider(title: "相机强度", value: Binding(
                                get: { editor.record.stack.recipeStrength }, set: editor.setStrength))
                            ParameterSlider(title: "额外颗粒", value: tweak("grain"))
                            ParameterSlider(title: "色温", value: tweak("warmth"), range: -1...1)
                            ParameterSlider(title: "额外褪色", value: tweak("fade"))
                            Button("恢复拍摄时参数", systemImage: "arrow.uturn.backward") { editor.restore() }
                                .disabled(editor.record.stack == editor.record.capturedStack)
                            Text(editor.saveStatus).font(.caption).foregroundStyle(.secondary)
                            Button {
                                Task { await editor.export() }
                            } label: {
                                HStack {
                                    if editor.exporting || capture.busy { ProgressView() }
                                    Text(capture.busy ? "首次成片正在导出…" : "导出当前成片到相册")
                                }.frame(maxWidth: .infinity).padding(.vertical, 7)
                            }.buttonStyle(.borderedProminent)
                                .disabled(editor.image == nil || editor.exporting || capture.busy)
                        }.padding(.horizontal, 24)
                            .disabled(editor.exporting || closing)
                    }.padding(.bottom, 28)
                }
            }
            .navigationTitle(editor.record.recipeSnapshot.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        closing = true
                        Task {
                            if await editor.flush() { dismiss() }
                            closing = false
                        }
                    }.disabled(closing || editor.exporting || capture.busy)
                }
            }
        }
        .interactiveDismissDisabled()
        .task { await editor.load() }
        .onDisappear { editor.cancelRendering() }
        .alert("提示", isPresented: Binding(get: {
            editor.errorMessage != nil || capture.errorMessage != nil
        }, set: { if !$0 { editor.errorMessage = nil; capture.errorMessage = nil } })) {
            Button("知道了", role: .cancel) { editor.errorMessage = nil; capture.errorMessage = nil }
        } message: { Text(editor.errorMessage ?? capture.errorMessage ?? "") }
    }

    private func tweak(_ key: String) -> Binding<Float> {
        Binding(get: { editor.record.stack.tweaks[key] ?? 0 }, set: { editor.setTweak(key, $0) })
    }
}
