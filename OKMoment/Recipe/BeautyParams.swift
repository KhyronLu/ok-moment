import Foundation

struct BeautyParams: Codable, Equatable {
    var smooth: Float = 0
    var slimFace: Float = 0
    var brighten: Float = 0
    var thinFace: Float = 0
    var headFrame: Float = 0

    var needsFaceGeometry: Bool { smooth > 0 || slimFace > 0 || thinFace > 0 || headFrame > 0 }

    init(smooth: Float = 0, slimFace: Float = 0, brighten: Float = 0,
         thinFace: Float = 0, headFrame: Float = 0) {
        self.smooth = smooth; self.slimFace = slimFace; self.brighten = brighten
        self.thinFace = thinFace; self.headFrame = headFrame
    }

    private enum CodingKeys: String, CodingKey { case smooth, slimFace, brighten, thinFace, headFrame }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        smooth = try values.decodeIfPresent(Float.self, forKey: .smooth) ?? 0
        slimFace = try values.decodeIfPresent(Float.self, forKey: .slimFace) ?? 0
        brighten = try values.decodeIfPresent(Float.self, forKey: .brighten) ?? 0
        thinFace = try values.decodeIfPresent(Float.self, forKey: .thinFace) ?? 0
        headFrame = try values.decodeIfPresent(Float.self, forKey: .headFrame) ?? 0
    }

    static let zero = BeautyParams()
}
