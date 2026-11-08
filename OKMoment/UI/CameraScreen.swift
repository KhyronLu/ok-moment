import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @State private var frames = FrameStore()
    @State private var recipes: [CameraRecipe] = []
    @State private var selectedID = ""
    @State private var error: String?
    var body: some View {
        ZStack(alignment: .bottom) {
            FilteredCameraPreview(frames: frames).ignoresSafeArea()
            RecipeStrip(recipes: recipes, selectedID: selectedID, select: select)
                .padding(.bottom, 90).background(.black.opacity(0.35))
        }
            .overlay(alignment: .top) {
                if let text = error ?? camera.message { Text(text).padding().background(.ultraThinMaterial) }
            }
            .task {
                do { recipes = try RecipeLibrary.load(); if let first = recipes.first { select(first) } }
                catch { self.error = error.localizedDescription }
                camera.onFrame = { [frames] buffer in frames.updateFrame(buffer) }
                camera.start()
            }
            .onDisappear { camera.stop() }
    }
    private func select(_ recipe: CameraRecipe) {
        selectedID = recipe.id
        frames.update(recipe: recipe, stack: EditStack(recipeId: recipe.id,
            recipeStrength: recipe.defaultStrength, beauty: recipe.beauty))
    }
}
