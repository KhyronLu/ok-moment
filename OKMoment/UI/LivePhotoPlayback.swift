import PhotosUI
import SwiftUI

/// Native playback from local resources only. Photos library access is not required.
struct LivePhotoPlayback: View {
    let record: CaptureRecord
    let store: CaptureStore
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PHLivePhoto?
    @State private var errorText: String?
    @State private var requestID: PHLivePhotoRequestID?
    @State private var files: [URL] = []
    @State private var playCount = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let photo {
                    Player(photo: photo, playCount: playCount)
                } else if let errorText {
                    ContentUnavailableView("无法播放实况", systemImage: "livephoto.slash", description: Text(errorText))
                } else {
                    ProgressView("正在生成实况预览…")
                }
            }
            .navigationTitle("实况照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("重播") { playCount += 1 }.disabled(photo == nil)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            do {
                let data = try await store.original(for: record)
                let pair = try await LivePhotoRenderer.render(original: data, movie: store.movie(for: record),
                                                               recipe: record.recipeSnapshot, stack: record.stack)
                let still = pair.movie.deletingPathExtension().appendingPathExtension("jpg")
                do {
                    try Task.checkCancellation()
                    try pair.photo.write(to: still, options: .atomic)
                } catch { pair.remove(); throw error }
                files = [still, pair.movie]
                requestID = PHLivePhoto.request(withResourceFileURLs: files, placeholderImage: nil,
                    targetSize: CGSize(width: 1280, height: 1280), contentMode: .aspectFit) { result, info in
                    guard info[PHLivePhotoInfoIsDegradedKey] as? Bool != true,
                          info[PHLivePhotoInfoCancelledKey] as? Bool != true else { return }
                    let message = (info[PHLivePhotoInfoErrorKey] as? Error)?.localizedDescription
                    Task { @MainActor in
                        if let result { photo = result }
                        else { errorText = message ?? LivePhotoRenderer.Failure.invalidPair.localizedDescription }
                    }
                }
            } catch is CancellationError { }
            catch { errorText = error.localizedDescription }
        }
        .onDisappear {
            if let requestID { PHLivePhoto.cancelRequest(withRequestID: requestID) }
            files.forEach { try? FileManager.default.removeItem(at: $0) }
            files.removeAll()
        }
    }

    private struct Player: UIViewRepresentable {
        let photo: PHLivePhoto
        let playCount: Int
        func makeUIView(context: Context) -> PHLivePhotoView {
            let view = PHLivePhotoView()
            view.contentMode = .scaleAspectFit
            view.livePhoto = photo
            view.tag = -1
            return view
        }
        func updateUIView(_ view: PHLivePhotoView, context: Context) {
            guard view.tag != playCount else { return }
            view.tag = playCount
            DispatchQueue.main.async { view.startPlayback(with: .full) }
        }
        static func dismantleUIView(_ view: PHLivePhotoView, coordinator: ()) {
            view.stopPlayback()
            view.livePhoto = nil
        }
    }
}
