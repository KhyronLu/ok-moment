import Foundation

struct CameraRecipe: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var lutName: String?
    var grain: Float
    var fade: Float
    var contrast: Float
    var warmth: Float
    var vignette: Float
    var beauty: BeautyParams
    var defaultStrength: Float

    /// Versioned display-domain original; old neutral/saved recipes keep their decoding behavior.
    var isOriginal: Bool { id == "original_srgb_v1" }

    static let neutral = CameraRecipe(id: "neutral", name: "原色", lutName: nil,
        grain: 0, fade: 0, contrast: 0, warmth: 0, vignette: 0,
        beauty: .zero, defaultStrength: 0.65)
}
