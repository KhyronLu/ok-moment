import SwiftUI

struct RecipeStrip: View {
    let recipes: [CameraRecipe]
    let selectedID: String
    let select: (CameraRecipe) -> Void
    @State private var thumbnails: [String: UIImage] = [:]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(recipes) { recipe in
                    Button { select(recipe) } label: {
                        VStack(spacing: 7) {
                            Group {
                                if let image = thumbnails[recipe.id] {
                                    Image(uiImage: image).resizable().scaledToFill()
                                } else { Rectangle().fill(.gray.opacity(0.4)) }
                            }
                            .frame(width: 60, height: 68).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(selectedID == recipe.id ? Color.accentColor : .clear, lineWidth: 2))
                            Text(recipe.name).font(.caption.weight(selectedID == recipe.id ? .bold : .regular))
                                .foregroundStyle(selectedID == recipe.id ? Color.accentColor : .white)
                        }
                    }.buttonStyle(.plain)
                    .accessibilityLabel("\(recipe.name)相机")
                    .accessibilityAddTraits(selectedID == recipe.id ? .isSelected : [])
                }
            }.padding(.horizontal, 24).padding(.vertical, 4)
        }
        .task {
            let sample = SampleScene.data()
            for recipe in recipes {
                let stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: recipe.beauty)
                let image = await Task.detached(priority: .utility) {
                    try? ImagePipeline.shared.preview(source: sample, recipe: recipe, stack: stack, maxDimension: 180)
                }.value
                guard !Task.isCancelled else { return }
                thumbnails[recipe.id] = image
            }
        }
    }
}
