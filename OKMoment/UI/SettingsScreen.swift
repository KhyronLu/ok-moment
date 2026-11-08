import SwiftUI

struct SettingsScreen: View {
    @ObservedObject var preferences: PreferenceStore
    let recipes: [CameraRecipe]
    let defaultBeauty: BeautyParams
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var beautyExpanded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("下次打开，还是你喜欢的样子。")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
                    VStack(alignment: .leading, spacing: 16) {
                        Text("常用相机").font(.subheadline.weight(.medium)).padding(.horizontal, 18)
                        RecipeStrip(recipes: recipes,
                            selectedID: preferences.lastRecipeID ?? recipes.first?.id ?? "") { recipe in
                                preferences.lastRecipeID = recipe.id
                            }
                        Text("自动记住上次选用的相机").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18)
                    }.padding(.vertical, 18).background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 20))
                    VStack(alignment: .leading, spacing: 12) {
                        DisclosureGroup(isExpanded: $beautyExpanded) {
                            VStack(spacing: 16) {
                                Toggle("使用个人常用值", isOn: Binding(
                                    get: { preferences.beauty != nil },
                                    set: { preferences.beauty = $0 ? defaultBeauty : nil }))
                                if preferences.beauty != nil {
                                    ParameterSlider(title: "磨皮", value: beauty(\.smooth))
                                    ParameterSlider(title: "提亮", value: beauty(\.brighten))
                                    ParameterSlider(title: "瘦脸", value: beauty(\.slimFace))
                                    Text("磨皮为全图轻量降噪；瘦脸仅记录，暂不改变脸型。")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }.padding(.top, 18)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "slider.horizontal.3").foregroundStyle(CameraPalette.accent)
                                Text("我的美颜").foregroundStyle(.primary)
                                Spacer()
                                Text(preferences.beauty == nil ? "跟随相机" : "个人常用")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.frame(minHeight: 30)
                        }.padding(18).background(CameraPalette.panel, in: RoundedRectangle(cornerRadius: 20))
                        Text("只影响之后的拍摄").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18)
                    }
                    VStack(spacing: 8) {
                        Button("清空偏好", role: .destructive) { confirmClear = true }.frame(minHeight: 44)
                        Text("已拍照片与参数不受影响").font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.top, 40)
                }.padding(.horizontal, 20).padding(.bottom, 30)
            }.scrollBounceBehavior(.basedOnSize)
                .background(CameraPalette.background)
                .navigationTitle("我的拍照偏好")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(CameraPalette.background, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
        }.tint(CameraPalette.accent)
        .confirmationDialog("清空偏好并恢复默认值？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空偏好", role: .destructive) { preferences.clear() }
            Button("取消", role: .cancel) { }
        } message: { Text("已拍照片与参数不受影响。") }
        .alert("偏好未保存", isPresented: Binding(get: { preferences.errorMessage != nil },
            set: { if !$0 { preferences.dismissError() } })) {
            Button("知道了", role: .cancel) { preferences.dismissError() }
        } message: { Text(preferences.errorMessage ?? "") }
    }

    private func beauty(_ key: WritableKeyPath<BeautyParams, Float>) -> Binding<Float> {
        Binding(get: { (preferences.beauty ?? defaultBeauty)[keyPath: key] }, set: { value in
            var parameters = preferences.beauty ?? defaultBeauty
            parameters[keyPath: key] = value
            preferences.beauty = parameters
        })
    }
}
