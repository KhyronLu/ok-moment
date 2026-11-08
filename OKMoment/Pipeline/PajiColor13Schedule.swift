import Foundation

/// CPU scheduling mirrors the frozen Python reference (Double geometry, Float weights).
enum PajiColor13Error: LocalizedError {
    case rendererUnavailable(String), unsupportedSize, allocationFailed
    var errorDescription: String? {
        switch self {
        case .rendererUnavailable(let reason): return "13 项调色无法渲染：\(reason)"
        case .unsupportedSize: return "这张图的尺寸不支持当前 13 项调色，请保留原图并重试。"
        case .allocationFailed: return "13 项调色所需显存不足，请稍后重试。"
        }
    }
}

struct PajiColor13Schedule {
    struct Step {
        let mode: Int
        let size: SIMD2<Int>
        let values: [String: [Float]]
    }
    let factors: SIMD2<Int>
    let downs: [(axis: Int, factor: Int)]
    let pad: Int
    let radius: Int
    let weights: [[Float]]
    let sampleLimit: Int
    let passes: [Step]

    static func local(width: Int, height: Int) throws -> Self {
        let sigma = [Double(width) / 31 * 0.4, Double(height) / 31 * 0.4]
        var variance = sigma.map { $0 * $0 }, factors = SIMD2<Int>(1, 1)
        var downs: [(axis: Int, factor: Int)] = []
        for (factor, constant) in [(4, 9.9225), (2, 3.0625)] {
            for axis in 0..<2 {
                while (variance[axis] - constant) / Double(factor * factor) >= 0.35809962195673 {
                    variance[axis] = (variance[axis] - constant) / Double(factor * factor)
                    factors[axis] *= factor
                    downs.append((axis, factor))
                }
            }
        }
        let residual = (0..<2).map { variance[$0] - (factors[$0] > 1 ? 0.35809862195673 : 0) }
        guard !downs.isEmpty, residual.allSatisfy({ max(1, ceil(max($0, 0) / 11.11111111111111)) == 1 }) else {
            throw PajiColor13Error.unsupportedSize
        }
        let radius = Int(ceil(Double(max(width, height)) / 31 * 4 / 3)) + 2
        let factor = max(factors.x, factors.y)
        let pad = Int(ceil((32 + 8 * sigma.max()! + Double(radius)) / Double(factor))) * factor
        var origin = SIMD2<Int>(-pad, -pad), size = SIMD2<Int>(width + 2 * pad, height + 2 * pad)
        var passes: [Step] = []
        for (axis, factor) in downs {
            var targetOrigin = origin, target = size, direction = [Float](repeating: 0, count: 2), scale: [Float] = [1, 1]
            targetOrigin[axis] = Int(floor(Double(origin[axis]) / Double(factor)))
            target[axis] = Int(ceil(Double(origin[axis] + size[axis]) / Double(factor))) - targetOrigin[axis]
            direction[axis] = 1; scale[axis] = Float(factor)
            passes.append(Step(mode: factor == 4 ? 4 : 2, size: target,
                values: ["direction": direction, "factors": scale, "inputOrigin": floats(origin),
                         "inputSize": floats(size), "outputOrigin": floats(targetOrigin)]))
            origin = targetOrigin; size = target
        }
        let weights = try residual.map(localWeights)
        for axis in 0..<2 {
            var direction: [Float] = [0, 0]; direction[axis] = 1
            passes.append(Step(mode: 1, size: size, values: ["direction": direction,
                "inputOrigin": floats(origin), "inputSize": floats(size), "outputOrigin": floats(origin),
                "weights": weights[axis]]))
        }
        passes.append(Step(mode: 3, size: SIMD2(width + 2 * radius, height + 2 * radius), values: [
            "factors": floats(factors), "inputOrigin": floats(origin), "inputSize": floats(size),
            "outputOrigin": [Float(-radius), Float(-radius)]]))
        return Self(factors: factors, downs: downs, pad: pad, radius: radius, weights: weights,
                    sampleLimit: max(16, min(32, Int(ceil(sqrt(Double(width) * Double(height) / 691200) * 16)))), passes: passes)
    }

    static func clarity(width: Int, height: Int) throws -> Self {
        let sigma = [Double(width) / 120 * 0.4, Double(height) / 120 * 0.4]
        let radius = Int(ceil(Double(max(width, height)) / 120 * 4 / 3)) + 2
        var variance = sigma.map { $0 * $0 }, factors = SIMD2<Int>(1, 1)
        var downs: [(axis: Int, factor: Int)] = []
        if sigma.max()! >= 3 {
            for (factor, constant) in [(4, 9.9225), (2, 3.0625)] {
                for axis in 0..<2 {
                    while (variance[axis] - constant) * (1 / Double(factor * factor)) >= 0.35809962195673 {
                        variance[axis] = (variance[axis] - constant) * (1 / Double(factor * factor))
                        factors[axis] *= factor; downs.append((axis, factor))
                    }
                }
            }
        }
        let residual = (0..<2).map { variance[$0] - (factors[$0] > 1 ? 0.35809862195673 : 0) }
        guard residual.allSatisfy({ $0.isFinite && $0 > 0 && max(1, ceil($0 / 11.11111111111111)) == 1 }) else {
            throw PajiColor13Error.unsupportedSize
        }
        let weights = try (0..<2).map { axis -> [Float] in
            if factors[axis] > 1 { return try densityWeights(residual[axis]) }
            let d = sqrt(residual[axis]) * sqrt(2.0)
            return try tail((0..<10).map { Float(0.5 * (erf((Double($0) + 0.5) / d) - erf((Double($0) - 0.5) / d))) }, threshold: 0.001500000013038516)
        }
        let factor = max(factors.x, factors.y)
        let pad = Int(ceil((32 + 8 * sigma.max()! + Double(radius)) / Double(factor))) * factor
        return Self(factors: factors, downs: downs, pad: pad, radius: radius, weights: weights, sampleLimit: 0, passes: [])
    }

    static func floats(_ value: SIMD2<Int>) -> [Float] { [Float(value.x), Float(value.y)] }
    static func densityWeights(_ variance: Double) throws -> [Float] {
        guard variance > 0 else { throw PajiColor13Error.unsupportedSize }
        let sigma = sqrt(variance)
        if sigma < 0.570644 {
            let side = max(0, fma(sigma, 0.14, sigma * (sigma * 0.33)) - 0.036442)
            return [Float(fma(side, -2, 1)), Float(side)] + Array(repeating: 0, count: 8)
        }
        return try tail((0..<10).map { Float(exp(-Double($0 * $0) / (2 * variance)) / (sigma * 2.5066282746310002)) }, threshold: 0.003000000026077032)
    }

    private static func localWeights(_ variance: Double) throws -> [Float] {
        let sigma = sqrt(variance)
        if sigma < 0.570644 {
            let side = max(0, fma(sigma, 0.14, sigma * (sigma * 0.33)) - 0.036442)
            return [Float(fma(side, -2, 1)), Float(side)] + Array(repeating: 0, count: 8)
        }
        var weights = (0..<10).map { Float(exp(-Double($0 * $0) / (sigma * (sigma + sigma))) / (sigma * 2.5066282746310002)) }
        var sum: Float = 0
        for i in stride(from: 9, through: 1, by: -1) {
            sum += weights[i]
            if Double(sum) >= 0.003000000026077032 {
                var value = sum
                if i == 4 || i == 6 {
                    value = fmaf(weights[0], -0.5, 0.5)
                    for j in 1..<i { value -= weights[j] }
                }
                weights[i] = value
                for j in (i + 1)..<10 { weights[j] = 0 }
                return weights
            }
        }
        throw PajiColor13Error.unsupportedSize
    }

    private static func tail(_ values: [Float], threshold: Double) throws -> [Float] {
        var values = values, sum: Float = 0
        for i in stride(from: 9, through: 1, by: -1) {
            sum += values[i]
            if Double(sum) >= threshold {
                values[i] = sum
                for j in (i + 1)..<10 { values[j] = 0 }
                return values
            }
        }
        throw PajiColor13Error.unsupportedSize
    }
}
