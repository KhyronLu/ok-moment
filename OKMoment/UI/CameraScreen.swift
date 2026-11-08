import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    @State private var frames = FrameStore()
    var body: some View {
        FilteredCameraPreview(frames: frames)
            .ignoresSafeArea()
            .overlay { if let message = camera.message { Text(message).padding().background(.ultraThinMaterial) } }
            .task {
                frames.update(recipe: .neutral, stack: EditStack(recipeId: "neutral"))
                camera.onFrame = { [frames] buffer in frames.updateFrame(buffer) }
                camera.start()
            }
            .onDisappear { camera.stop() }
    }
}
