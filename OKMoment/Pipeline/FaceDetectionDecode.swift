import Foundation

/// YOLOv7-lite-t w001 raw-head decoder. Coordinates are continuous source pixels.
/// This type does not run a model or imply that face landmarks are reliable.
enum FaceDetectionDecode {
    struct Geometry {
        let width: Int
        let height: Int
        let resizedWidth: Int
        let resizedHeight: Int
        let offsetX: Int
        let offsetY: Int

        init(width: Int, height: Int) {
            precondition(width > 0 && height > 0)
            self.width = width; self.height = height
            let scale = 480.0 / Double(max(width, height))
            resizedWidth = max(1, Int((Double(width) * scale).rounded(.toNearestOrEven)))
            resizedHeight = max(1, Int((Double(height) * scale).rounded(.toNearestOrEven)))
            offsetX = (640 - resizedWidth) / 2; offsetY = (640 - resizedHeight) / 2
        }
        var scaleX: Float { Float(resizedWidth) / Float(width) }
        var scaleY: Float { Float(resizedHeight) / Float(height) }
    }
    struct Point: Equatable { let x: Float; let y: Float; let score: Float }
    struct Face: Equatable {
        let x1: Float; let y1: Float; let x2: Float; let y2: Float
        let score: Float; let points: [Point]
    }
    struct Head {
        let side: Int
        /// Contiguous [3, side, side, 21], matching the released raw output.
        let values: [Float]
    }
    enum DecodeError: Error { case invalidHead, nonFinite }

    static func decode(_ heads: [Head], geometry g: Geometry,
                       threshold: Float = 0.25, nmsIoU: Float = 0.45) throws -> [Face] {
        let sizes = [80, 40, 20], strides: [Float] = [8, 16, 32]
        let anchors: [[(Float, Float)]] = [[(4, 5), (6, 8), (10, 12)],
            [(15, 19), (23, 30), (39, 52)], [(72, 97), (123, 164), (209, 297)]]
        guard heads.count == 3, threshold.isFinite, nmsIoU.isFinite,
              (0...1).contains(threshold), (0...1).contains(nmsIoU) else { throw DecodeError.invalidHead }
        var candidates: [Face] = []
        func sigmoid(_ x: Float) -> Float { 1 / (1 + exp(-x)) }
        func clamp(_ x: Float, _ maximum: Int) -> Float { min(Float(maximum), max(0, x)) }
        for level in 0..<3 {
            let head = heads[level], side = sizes[level], stride = strides[level]
            guard head.side == side, head.values.count == 3 * side * side * 21 else { throw DecodeError.invalidHead }
            guard head.values.allSatisfy(\.isFinite) else { throw DecodeError.nonFinite }
            for a in 0..<3 { for y in 0..<side { for x in 0..<side {
                let i = ((a * side + y) * side + x) * 21
                let v = head.values
                let score = sigmoid(v[i+4]) * sigmoid(v[i+5])
                guard score >= threshold else { continue }
                let cx = (2 * sigmoid(v[i]) - 0.5 + Float(x)) * stride
                let cy = (2 * sigmoid(v[i+1]) - 0.5 + Float(y)) * stride
                let w = pow(2 * sigmoid(v[i+2]), 2) * anchors[level][a].0
                let h = pow(2 * sigmoid(v[i+3]), 2) * anchors[level][a].1
                let x1 = clamp((cx - w / 2 - Float(g.offsetX)) / g.scaleX, g.width)
                let y1 = clamp((cy - h / 2 - Float(g.offsetY)) / g.scaleY, g.height)
                let x2 = clamp((cx + w / 2 - Float(g.offsetX)) / g.scaleX, g.width)
                let y2 = clamp((cy + h / 2 - Float(g.offsetY)) / g.scaleY, g.height)
                guard x2 > x1, y2 > y1 else { continue }
                let points = (0..<5).map { k -> Point in
                    let j = i + 6 + k * 3
                    return Point(x: ((2 * v[j] - 0.5 + Float(x)) * stride - Float(g.offsetX)) / g.scaleX,
                                 y: ((2 * v[j+1] - 0.5 + Float(y)) * stride - Float(g.offsetY)) / g.scaleY,
                                 score: sigmoid(v[j+2]))
                }
                candidates.append(Face(x1: x1, y1: y1, x2: x2, y2: y2, score: score, points: points))
            } } }
        }
        candidates.sort { $0.score > $1.score }
        var kept: [Face] = []
        for face in candidates {
            let overlaps = kept.contains { other in
                let intersection = max(0, min(face.x2, other.x2) - max(face.x1, other.x1)) *
                    max(0, min(face.y2, other.y2) - max(face.y1, other.y1))
                let area1 = (face.x2 - face.x1) * (face.y2 - face.y1)
                let area2 = (other.x2 - other.x1) * (other.y2 - other.y1)
                return intersection / (area1 + area2 - intersection) > nmsIoU
            }
            if !overlaps { kept.append(face) }
        }
        return kept
    }
}
