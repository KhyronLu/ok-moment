import Foundation

/// RGBA8 reference preparation and soft-light composition for Touliang w001.
/// Row zero is the top row. These CPU utilities are not yet wired to the camera.
enum TouliangRaster {
    enum Failure: Error { case invalidImage, invalidTexture }
    struct Image {
        let width: Int
        let height: Int
        let rgba: [UInt8]
        init(width: Int, height: Int, rgba: [UInt8]) throws {
            guard width > 0, height > 0, width <= Int.max / height / 4,
                  rgba.count == width * height * 4 else { throw Failure.invalidImage }
            self.width = width; self.height = height; self.rgba = rgba
        }
    }

    private static func byte(_ v: Float) -> UInt8 {
        UInt8((max(0, min(1, v)) * 255).rounded(.toNearestOrEven))
    }
    private static func sample(_ image: Image, x: Float, y: Float, channel: Int) -> Float {
        let px = min(Float(image.width - 1), max(0, x))
        let py = min(Float(image.height - 1), max(0, y))
        let x0 = Int(px), y0 = Int(py), x1 = min(x0 + 1, image.width - 1), y1 = min(y0 + 1, image.height - 1)
        let dx = px - Float(x0), dy = py - Float(y0)
        func read(_ xx: Int, _ yy: Int) -> Float { Float(image.rgba[(yy * image.width + xx) * 4 + channel]) / 255 }
        return (read(x0,y0) * (1-dx) + read(x1,y0) * dx) * (1-dy) +
               (read(x0,y1) * (1-dx) + read(x1,y1) * dx) * dy
    }
    private static func resize(_ image: Image, width: Int, height: Int) throws -> Image {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height { for x in 0..<width {
            let sx = (Float(x) + 0.5) * Float(image.width) / Float(width) - 0.5
            let sy = (Float(y) + 0.5) * Float(image.height) / Float(height) - 0.5
            for c in 0..<4 { out[(y * width + x) * 4 + c] = byte(sample(image, x:sx, y:sy, channel:c)) }
        } }
        return try Image(width: width, height: height, rgba: out)
    }
    private static func blur(_ image: Image) throws -> Image {
        var out = [UInt8](repeating: 0, count: image.rgba.count)
        for y in 0..<image.height { for x in 0..<image.width { for c in 0..<4 {
            var sum: Float = 0
            for dy in -1...1 { for dx in -1...1 {
                let xx = max(0, min(image.width - 1, x + dx)), yy = max(0, min(image.height - 1, y + dy))
                sum += Float(image.rgba[(yy * image.width + xx) * 4 + c]) / 255
            } }
            out[(y * image.width + x) * 4 + c] = byte(sum / 9)
        } } }
        return try Image(width:image.width, height:image.height, rgba:out)
    }

    /// Reference: resize 576×768, 3×3 blur, resize 288×384, upload RGB NCHW.
    static func prepare(_ source: Image) throws -> [Float] {
        let large = try resize(source, width:576, height:768)
        let small = try resize(blur(large), width:288, height:384)
        let count = 288 * 384
        var tensor = [Float](repeating:0, count:3 * count)
        for i in 0..<count { for c in 0..<3 { tensor[c * count + i] = Float(small.rgba[i * 4 + c]) * (1 / 255) } }
        return tensor
    }

    /// `texture` is raw NCHW t102, not final RGB. Pack to RGBA8 before sampling.
    static func compose(_ source: Image, texture: [Float], strength: Float) throws -> Image {
        let count = 288 * 384
        guard texture.count == 3 * count, texture.allSatisfy(\.isFinite), strength.isFinite, (0...1).contains(strength) else { throw Failure.invalidTexture }
        var tex = [UInt8](repeating:0, count:count * 4)
        for i in 0..<count { for c in 0..<3 { tex[i * 4 + c] = byte(texture[c * count + i]) } }
        let image = try Image(width:288, height:384, rgba:tex)
        var out = source.rgba
        for y in 0..<source.height { for x in 0..<source.width {
            let sx = (Float(x) + 0.5) * 288 / Float(source.width) - 0.5
            let sy = (Float(y) + 0.5) * 384 / Float(source.height) - 0.5
            let i = (y * source.width + x) * 4
            for c in 0..<3 {
                let a = Float(source.rgba[i + c]) / 255, b = sample(image, x:sx, y:sy, channel:c)
                let blend: Float = b < 0.5 ? 2*a*b + a*a*(1-2*b) : sqrt(a)*(2*b-1) + 2*a*(1-b)
                out[i+c] = byte(a * (1-strength) + min(1,max(0,blend)) * strength)
            }
        } }
        return try Image(width:source.width, height:source.height, rgba:out)
    }
}
