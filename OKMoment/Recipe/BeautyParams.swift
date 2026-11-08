import Foundation

struct BeautyParams: Codable, Equatable {
    var smooth: Float = 0
    var slimFace: Float = 0 // V0 placeholder: persisted, no face geometry deformation.
    var brighten: Float = 0

    static let zero = BeautyParams()
}
