import Foundation

/// A conservative single-pass initial crop around the detected box. This is
/// not the model card's Template-driven multi-pass tracking frontend.
enum FaceAlignmentInput {
    struct Crop { let tensor: [Float]; let transform: [Float] }
    static func prepare(gray: [UInt8], width: Int, height: Int,
                        face: FaceDetectionDecode.Face) -> Crop? {
        guard width > 1, height > 1, gray.count == width * height else { return nil }
        let boxWidth = face.x2 - face.x1, boxHeight = face.y2 - face.y1
        guard boxWidth >= 20, boxHeight >= 20 else { return nil }
        let side = max(boxWidth, boxHeight) * 1.2
        let step = side / 192
        let left = (face.x1 + face.x2 - side) / 2
        let top = (face.y1 + face.y2 - side) / 2
        let matrix: [Float] = [step, 0, left, 0, step, top]
        var patch = [Float](repeating:127, count:192*192)
        for y in 0..<192 { for x in 0..<192 {
            let sx = Float(x) * step + left, sy = Float(y) * step + top
            let ix = Int(sx.rounded(.towardZero)), iy = Int(sy.rounded(.towardZero))
            guard ix >= 0, iy >= 0, ix + 1 < width, iy + 1 < height else { continue }
            let dx = sx - Float(ix), dy = sy - Float(iy)
            let v00 = Float(gray[iy*width+ix]), v10 = Float(gray[iy*width+ix+1])
            let v01 = Float(gray[(iy+1)*width+ix]), v11 = Float(gray[(iy+1)*width+ix+1])
            let value = (1-dx)*(1-dy)*v00 + dx*(1-dy)*v10 + (1-dx)*dy*v01 + dx*dy*v11
            patch[y*192+x] = max(0, min(255, value.rounded(.towardZero)))
        } }
        let mean = patch.reduce(0,+) / Float(patch.count)
        let squared = patch.reduce(Float(0)) { $0 + ($1-mean)*($1-mean) }
        let std = sqrt(squared / Float(patch.count-1)) + 0.000001
        guard std.isFinite, std > 0 else { return nil }
        return Crop(tensor: patch.map { ($0-mean)/std }, transform:matrix)
    }
}
