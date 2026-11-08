import SwiftUI

struct RecipeStrip: View {
    let recipes: [CameraRecipe]
    let selectedID: String
    let select: (CameraRecipe) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(recipes) { recipe in
                        let selected = selectedID == recipe.id
                        Button { select(recipe) } label: {
                            Text(recipe.name)
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? CameraPalette.background : .white.opacity(0.75))
                                .padding(.horizontal, 24).frame(minHeight: 44)
                                .background(selected ? CameraPalette.accent : .white.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain).id(recipe.id)
                        .accessibilityLabel("\(recipe.name)相机")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }.padding(.horizontal, 18)
            }
            .onAppear { proxy.scrollTo(selectedID, anchor: .center) }
            .onChange(of: selectedID) { _, id in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}
