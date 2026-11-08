import SwiftUI

struct CameraScreen: View {
    @StateObject private var camera = CameraController()
    var body: some View {
        NativeCameraPreview(session: camera.session)
            .ignoresSafeArea()
            .overlay { if let message = camera.message { Text(message).padding().background(.ultraThinMaterial) } }
            .task { camera.start() }
            .onDisappear { camera.stop() }
    }
}
