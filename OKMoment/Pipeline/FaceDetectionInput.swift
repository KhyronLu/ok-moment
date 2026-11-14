import Foundation

/// Resize opaque, top-to-bottom sRGB RGBA8 to the w001 gray letterbox.
/// The model contract uses a 480-pixel long edge on a 640 square canvas.
enum FaceDetectionInput {
    enum Failure: Error { case invalidImage }

    static func prepare(rgba: [UInt8], width: Int, height: Int) throws -> (pixels: [Float], geometry: FaceDetectionDecode.Geometry) {
        guard width > 0, height > 0,
              width <= Int.max / height / 4, rgba.count == width * height * 4 else { throw Failure.invalidImage }
        guard stride(from: 3, to: rgba.count, by: 4).allSatisfy({ rgba[$0] == 255 }) else { throw Failure.invalidImage }
        let g = FaceDetectionDecode.Geometry(width: width, height: height)
        var canvas = [Float](repeating: 114 / 255, count: 640 * 640)
        for y in 0..<g.resizedHeight {
            let sy = (Double(y) + 0.5) * Double(height) / Double(g.resizedHeight) - 0.5
            let fy = floor(sy), wy = sy - fy
            let y0 = max(0, min(height - 1, Int(fy))), y1 = max(0, min(height - 1, Int(fy) + 1))
            for x in 0..<g.resizedWidth {
                let sx = (Double(x) + 0.5) * Double(width) / Double(g.resizedWidth) - 0.5
                let fx = floor(sx), wx = sx - fx
                let x0 = max(0, min(width - 1, Int(fx))), x1 = max(0, min(width - 1, Int(fx) + 1))
                func channel(_ c: Int) -> Double {
                    let a = Double(rgba[(y0 * width + x0) * 4 + c]) * (1 - wx) + Double(rgba[(y0 * width + x1) * 4 + c]) * wx
                    let b = Double(rgba[(y1 * width + x0) * 4 + c]) * (1 - wx) + Double(rgba[(y1 * width + x1) * 4 + c]) * wx
                    return (a * (1 - wy) + b * wy).rounded()
                }
                let gray = (channel(0) * 0.299 + channel(1) * 0.587 + channel(2) * 0.114).rounded()
                canvas[(y + g.offsetY) * 640 + x + g.offsetX] = Float(gray) / 255
            }
        }
        return (canvas, g)
    }
}
