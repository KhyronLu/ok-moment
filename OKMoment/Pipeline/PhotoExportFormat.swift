import Foundation

/// Encoding choice only; this is not part of a capture's persistent edit stack.
/// Keep it independent of Photos/UIKit so the shared pipeline is testable on macOS.
enum PhotoExportFormat: String, CaseIterable, Identifiable, Sendable, Codable {
    case jpeg
    case heif

    var id: String { rawValue }
    var title: String { self == .jpeg ? "JPEG" : "HEIF" }
    var fileExtension: String { self == .jpeg ? "jpg" : "heic" }
    // CI's HEIF encoder stores a HEVC image in the HEIF container (HEIC).
    var uniformTypeIdentifier: String { self == .jpeg ? "public.jpeg" : "public.heic" }
}
