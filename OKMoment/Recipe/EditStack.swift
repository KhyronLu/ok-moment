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
        case 3: return 3
        case 4: return 4
        default: return nil
        }
    }

    var usesContourBeauty: Bool { (modelBeautyVersion ?? 0) >= 3 }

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
