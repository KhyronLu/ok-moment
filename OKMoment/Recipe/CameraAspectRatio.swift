import CoreGraphics
import Foundation

/// Portrait framing aspect ratios mapped directly onto `EditStack.tweaks["cropAspect"]`.
/// Keeping the framing ratio inside `cropAspect` guarantees live preview, review, and export match.
enum CameraAspectRatio: String, CaseIterable, Identifiable, Codable, Sendable {
    case fourThree = "4:3"
    case threeTwo = "3:2"
    case square = "1:1"
    case sixteenNine = "16:9"

    var id: String { rawValue }
    var label: String { rawValue }

    /// Portrait width / height ratio used by `ImagePipeline.centerCrop` and the viewfinder stage.
    var portraitRatio: CGFloat {
        switch self {
        case .fourThree: return 3.0 / 4.0
        case .threeTwo: return 2.0 / 3.0
        case .square: return 1.0
        case .sixteenNine: return 9.0 / 16.0
        }
    }

    var next: CameraAspectRatio {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .fourThree }
        return all[(index + 1) % all.count]
    }

    func fittedSize(in bounds: CGSize, landscape: Bool = false) -> CGSize {
        guard bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0 else { return .zero }
        let ratio = landscape ? 1 / portraitRatio : portraitRatio
        if bounds.width / bounds.height > ratio {
            return CGSize(width: floor(bounds.height * ratio), height: floor(bounds.height))
        } else {
            return CGSize(width: floor(bounds.width), height: floor(bounds.width / ratio))
        }
    }
}

enum CameraFlashMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case auto
    case on

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "关"
        case .auto: return "自动"
        case .on: return "开"
        }
    }

    var systemImage: String {
        switch self {
        case .off: return "bolt.slash"
        case .auto: return "bolt.badge.automatic"
        case .on: return "bolt.fill"
        }
    }

    var next: CameraFlashMode {
        switch self {
        case .off: return .auto
        case .auto: return .on
        case .on: return .off
        }
    }
}

enum CameraTimerMode: Int, CaseIterable, Identifiable, Codable, Sendable {
    case off = 0
    case three = 3
    case ten = 10

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off: return "关"
        case .three: return "3秒"
        case .ten: return "10秒"
        }
    }

    var shortBadge: String? {
        switch self {
        case .off: return nil
        case .three: return "3s"
        case .ten: return "10s"
        }
    }

    var next: CameraTimerMode {
        switch self {
        case .off: return .three
        case .three: return .ten
        case .ten: return .off
        }
    }
}

enum CameraWorkspace: Equatable {
    case portrait, landscape, studio, waistPortrait, waistLandscape

    init(size: CGSize, waist: Bool) {
        let horizontal = size.width > size.height
        if waist { self = horizontal ? .waistLandscape : .waistPortrait }
        else if !horizontal { self = .portrait }
        else if size.width >= 700 && size.height >= 480 { self = .studio }
        else { self = .landscape }
    }

    var horizontal: Bool { self == .landscape || self == .studio || self == .waistLandscape }
}

/// A unipolar intensity always fills from its lower bound, even if reset is 100%.
enum RulerScale {
    static func illuminated(value: Float, range: ClosedRange<Float>) -> ClosedRange<Float> {
        let start = range.contains(0) ? Float.zero : range.lowerBound
        let end = min(range.upperBound, max(range.lowerBound, value))
        return min(start, end)...max(start, end)
    }
}
