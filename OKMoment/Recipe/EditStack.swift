import Foundation

struct EditStack: Codable, Equatable {
    var recipeId: String
    var recipeStrength: Float = 0.65
    var beauty: BeautyParams = .zero
    var tweaks: [String: Float] = [:]

    /// Existing photographs retain the rendering version saved at capture time.
    var modelBeautyVersion: Int? {
        switch tweaks["beauty.modelVersion"] {
        case 1: return 1
        case 2: return 2
        default: return nil
        }
    }

    // Future extension only: Intent → EditStack.delta. No Agent UI in V0.
}

struct CaptureRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var originalFileName: String
    var stack: EditStack
    var createdAt: Date
    var capturedStack: EditStack
    var recipeSnapshot: CameraRecipe
}
