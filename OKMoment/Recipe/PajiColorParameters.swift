// Ported from Paji-Color13-iOS-20261108; retain Float32/FMA coefficient boundaries.
import Foundation

/// Parameter and CPU coefficient layer only. The GPU renderer is implemented by the host app.
enum PajiAdjustment: String, CaseIterable, Codable, Sendable {
    case exposure, brilliance, highlights, shadows, contrast, brightness
    case blackPoint, saturation, vibrance, warmth, tint, sharpness, clarity

    var isSpatial: Bool { self == .sharpness || self == .clarity }
    var neutral: Float { isSpatial ? 0 : 0.5 }
    var label: String {
        switch self {
        case .exposure: return "曝光"
        case .brilliance: return "鲜明"
        case .highlights: return "高光"
        case .shadows: return "阴影"
        case .contrast: return "对比度"
        case .brightness: return "亮度"
        case .blackPoint: return "黑点"
        case .saturation: return "饱和度"
        case .vibrance: return "自然饱和度"
        case .warmth: return "色温"
        case .tint: return "色调"
        case .sharpness: return "锐度"
        case .clarity: return "清晰度"
        }
    }
}

enum PajiAdjustmentError: Error {
    case unknownField(String), invalidValue(String), invalidDimensions
}

struct PajiAdjustments: Codable, Equatable, Sendable {
    private var storage: [String: Float]

    init() { storage = [:] }

    /// Namespaced additions preserve all legacy tweak meanings and old captures.
    init(tweaks: [String: Float]) throws {
        var values: [String: Double] = [:]
        for (key, value) in tweaks where key.hasPrefix("paji13.") {
            values[String(key.dropFirst(7))] = Double(value)
        }
        try self.init(normalized: values)
    }

    /// Canonical JSON contract: p in 0...1; omitted colors = 0.5, spatial items = 0.
    init(normalized values: [String: Double]) throws {
        storage = [:]
        for (name, p) in values {
            guard let field = PajiAdjustment(rawValue: name) else { throw PajiAdjustmentError.unknownField(name) }
            try setNormalized(field, p)
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        try self.init(normalized: container.decode([String: Double].self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storage)
    }

    subscript(_ field: PajiAdjustment) -> Float { storage[field.rawValue] ?? field.neutral }

    mutating func setNormalized(_ field: PajiAdjustment, _ p: Double) throws {
        guard p.isFinite && (0...1).contains(p) else { throw PajiAdjustmentError.invalidValue(field.rawValue) }
        storage[field.rawValue] = Float(p)
    }

    /// New app UI convention; this does not reproduce rounding of the original app's slider label.
    mutating func setUI(_ field: PajiAdjustment, percent: Double) throws {
        let minimum = field.isSpatial ? 0.0 : -100.0
        guard percent.isFinite && percent >= minimum && percent <= 100 else {
            throw PajiAdjustmentError.invalidValue(field.rawValue)
        }
        try setNormalized(field, field.isSpatial ? percent / 100 : (percent + 100) / 200)
    }

    var normalized: [String: Float] {
        Dictionary(uniqueKeysWithValues: PajiAdjustment.allCases.map { ($0.rawValue, self[$0]) })
    }
    var colorsAreNeutral: Bool { PajiAdjustment.allCases.filter { !$0.isSpatial }.allSatisfy { self[$0] == 0.5 } }
    var isNeutral: Bool { colorsAreNeutral && self[.sharpness] == 0 && self[.clarity] == 0 }
    var needsLocalLight: Bool { self[.brilliance] != 0.5 || self[.shadows] > 0.5 }
    func colorUniform(_ field: PajiAdjustment) -> Float {
        precondition(!field.isSpatial, "Spatial fields use their own mappings")
        return fmaf(self[field], 2, -1)
    }
    var definition: Float { self[.clarity] * 2 }

    func coefficients(width: Int, height: Int) throws -> PajiColorCoefficients {
        guard width > 0 && height > 0 else { throw PajiAdjustmentError.invalidDimensions }
        let exposure = colorUniform(.exposure), black = colorUniform(.blackPoint)
        let denominator: Float = exp2f(-2 * exposure) + black / -20
        let gain: Float = 1 / denominator
        let offset: Float = (gain * black) / 20
        let q = colorUniform(.highlights), z = colorUniform(.shadows)
        let term = expf((q * q) / -0.75)
        let h = q > 0 ? fmaf(term, -0.45, 1.45) : fmaf(term, 0.45, 0.55)
        let distance: Float = max(abs(q) - 0.6, 0)
        let highlight: [Float] = [h, fmaf(distance, 2, 0.2), fmaf(h, -3, 4), fmaf(powf(h, 4), -3, 4)]
        let soft: Float = max(1 - powf(abs(z) / Float(0.3), Float(1.6)), 0)
        let scale = Float(sqrt(Double(width) * Double(height) / 1555200.0))
        let radii = [Float(1), 2, 4].map { max(1, Int(floor(fmaf(scale, $0, 0.5)))) }
        let t = 1.0 - 4.0 * Double(self[.sharpness])
        let amount = Float((1.0 - copysign(log10(1.0 + 9.0 * abs(t)), t)) / 3.0)
        return PajiColorCoefficients(exposureFactors: [gain, offset], highlightFactors: highlight,
                                 shadowSoftening: soft, sharpRadii: radii,
                                 sharpPadding: self[.sharpness] > 0 ? radii.reduce(1, +) : 0,
                                 sharpAmount: amount, definition: definition)
    }
}

/// CPU values, NOT a Metal uniform-buffer ABI. Define aligned MSL/Swift structs in the renderer.
struct PajiColorCoefficients: Sendable {
    let exposureFactors: [Float]
    let highlightFactors: [Float]
    let shadowSoftening: Float
    let sharpRadii: [Int]
    let sharpPadding: Int
    let sharpAmount: Float
    let definition: Float
}
