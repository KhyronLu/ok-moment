import Foundation

struct EditStack: Codable, Equatable {
    var recipeId: String
    var recipeStrength: Float = 0.65
    var beauty: BeautyParams = .zero
    var tweaks: [String: Float] = [:]

    // Future extension only: Intent → EditStack.delta. No Agent UI in V0.
}

enum FilmFinish: String, CaseIterable {
    case black, gold, halo, silver
    var key: String { "film.v1." + rawValue }
    var title: String {
        switch self {
        case .black: "黑柔"
        case .gold: "金柔"
        case .halo: "高光光晕"
        case .silver: "感光颗粒"
        }
    }
    static let styleKeys = ["warmth", "grain", "fade"] + allCases.map(\.key) + [DarkroomFrameStyle.key]
}

/// Non-destructive gallery print border stored inside `EditStack.tweaks` (`0...1`),
/// keeping `original.img`, `original.mov`, `capturedStack`, and output dimensions intact.
enum DarkroomFrameStyle: String, CaseIterable, Equatable, Sendable {
    case none
    case galleryWhite
    case obsidianBlack

    static let key = "frame.v1.style"

    var encodedValue: Float {
        switch self {
        case .none: return 0
        case .galleryWhite: return 0.5
        case .obsidianBlack: return 1.0
        }
    }

    static func from(tweaks: [String: Float]) -> Self {
        guard let v = tweaks[key], v.isFinite else { return .none }
        if v >= 0.75 { return .obsidianBlack }
        if v >= 0.25 { return .galleryWhite }
        return .none
    }

    var title: String {
        switch self {
        case .none: return "无框"
        case .galleryWhite: return "留白相纸"
        case .obsidianBlack: return "暗房黑边"
        }
    }
}

struct CaptureRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var originalFileName: String
    var stack: EditStack
    var createdAt: Date
    var capturedStack: EditStack
    var recipeSnapshot: CameraRecipe
    // Omitted on all legacy stills. The only allowed filename is original.mov.
    var pairedMovieName: String? = nil
    var isLive: Bool { pairedMovieName == "original.mov" }
}
