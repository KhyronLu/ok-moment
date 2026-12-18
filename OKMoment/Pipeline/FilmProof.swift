import Foundation

/// A proof is a separate still print, never a replacement for the roll's recipe or edit stack.
/// Freeze the actual LUT version for delayed exports, even if the bundled catalog changes.
struct FilmProof: Codable, Equatable {
    enum Exposure: String, Codable, CaseIterable {
        case single, silk, trails

        var title: String {
            switch self {
            case .single: "定格"
            case .silk: "丝绢"
            case .trails: "光轨"
            }
        }
    }

    let recipe: CameraRecipe
    let exposure: Exposure

    static func stocks(for record: CaptureRecord, library: [CameraRecipe]) -> [CameraRecipe] {
        [record.recipeSnapshot] + library.filter { $0.id != record.recipeSnapshot.id }
    }

    func stack(from current: EditStack) -> EditStack {
        var result = current
        if result.recipeId != recipe.id {
            result.recipeId = recipe.id
            result.recipeStrength = recipe.defaultStrength
        }
        return result
    }

    /// Preview and restored export resolve the same ungraded pixels. Never silently replace
    /// a selected motion effect (or unavailable custom key frame) with the shutter still.
    static func source(for record: CaptureRecord, stack: EditStack, store: CaptureStore,
                       exposure: Exposure, maxDimension: Int) async throws -> Data {
        if exposure != .single {
            let movie = try await store.movie(for: record)
            return try await SlowShutter.composite(movie: movie, exposure: exposure, maxDimension: maxDimension)
        }
        if record.isLive, let time = LivePhotoKeyFrame.time(in: stack) {
            let movie = try await store.movie(for: record)
            guard let data = try await LivePhotoRenderer.extractFrameJPEG(from: movie, at: time) else {
                throw LivePhotoRenderer.Failure.processing
            }
            return data
        }
        return try await store.original(for: record)
    }
}
