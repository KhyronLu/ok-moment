import SwiftUI

struct SettingsScreen: View {
    @ObservedObject var preferences: PreferenceStore
    let recipes: [CameraRecipe]
    let defaultBeauty: BeautyParams
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section("相机") {
                    LabeledContent("上次选用", value: recipes.first(where: { $0.id == preferences.lastRecipeID })?.name ?? "默认相机")
                }
                Section {
                    Toggle("使用个人常用值", isOn: Binding(
                        get: { preferences.beauty != nil },
                        set: { preferences.beauty = $0 ? defaultBeauty : nil }))
                    if preferences.beauty != nil {
                        ParameterSlider(title: "轻量磨皮", value: beauty(\.smooth))
                        ParameterSlider(title: "提亮", value: beauty(\.brighten))
                        ParameterSlider(title: "瘦脸（仅记录）", value: beauty(\.slimFace))
                    }
                } header: { Text("我的美颜偏好") } footer: {
                    Text("启用后覆盖相机自带的美颜值，仅影响之后的拍摄。V0 磨皮使用轻量全图降噪；瘦脸只保存数值，暂不改变脸型。")
                }
                Section {
                    Button("清空所有偏好", role: .destructive) { confirmClear = true }
                } footer: {
                    Text("清空上次相机和个人美颜值。原图、拍摄记录及已保存的参数不受影响。")
                }
                Section("本地存储") {
                    Text("原图与参数保存在 App 内；成片按你的操作写入系统相册。没有账号或云端上传。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的偏好")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("清空偏好并恢复相机默认值？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空偏好", role: .destructive) { preferences.clear() }
            }
            .alert("偏好未保存", isPresented: Binding(get: { preferences.errorMessage != nil },
                set: { if !$0 { preferences.dismissError() } })) {
                Button("知道了", role: .cancel) { preferences.dismissError() }
            } message: { Text(preferences.errorMessage ?? "") }
        }
    }

    private func beauty(_ key: WritableKeyPath<BeautyParams, Float>) -> Binding<Float> {
        Binding(get: { (preferences.beauty ?? defaultBeauty)[keyPath: key] }, set: { value in
            var parameters = preferences.beauty ?? defaultBeauty
            parameters[keyPath: key] = value
            preferences.beauty = parameters
        })
    }
}
