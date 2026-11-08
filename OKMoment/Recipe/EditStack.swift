import Foundation

struct EditStack: Codable, Equatable {
    var recipeId: String
    var recipeStrength: Float = 0.65
    var beauty: BeautyParams = .zero
    var tweaks: [String: Float] = [:]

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
