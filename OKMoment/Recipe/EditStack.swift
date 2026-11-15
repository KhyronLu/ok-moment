import Foundation

struct EditStack: Codable, Equatable {
    static let currentModelBeautyVersion: Float = 11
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
        case 5: return 5
        case 6: return 6
        case 7: return 7
        case 8: return 8
        case 9: return 9
        case 10: return 10
        case 11: return 11
        default: return nil
        }
    }

    var usesContourBeauty: Bool { (modelBeautyVersion ?? 0) >= 3 }

    var capturedTouliangTone: Data? {
        get {
            let channels = ["r", "g", "b"].compactMap { tweaks["beauty.touliang.\($0)"] }
            guard channels.count == 3, channels.allSatisfy({ $0.isFinite && (0...255).contains($0) }) else { return nil }
            return Data(channels.map { UInt8($0.rounded()) } + [255])
        }
        set {
            let channels = newValue.map(Array.init) ?? []
            for (index, name) in ["r", "g", "b"].enumerated() {
                tweaks["beauty.touliang.\(name)"] = channels.count == 4 ? Float(channels[index]) : nil
            }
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
