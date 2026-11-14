import Foundation

struct BeautyParams: Codable, Equatable {
    var smooth: Float = 0
    var slimFace: Float = 0
    var brighten: Float = 0

    static let zero = BeautyParams()
}
