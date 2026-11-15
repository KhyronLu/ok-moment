import CoreML
import Foundation

/// Runs Align v4 on the final, normalized 192×192 crop. Crop generation and
/// tracking are deliberately separate: a detector box is not that final crop.
final class FaceAlignmentModel {
    enum Variant { case video, advanced }
    enum Failure: Error { case missingModel, invalidInput, invalidOutput }
    struct Point { let x: Float; let y: Float }
    /// OK Moment 点位. The first 106 points use the released shared layout.
    struct OKMomentLandmarks {
        let points: [Point] // all 282; first 106 are common landmarks
        let faceScore: Float
        let eyeScore: [Float]
        let mouthScore: [Float]
    }
    private let model: MLModel
    private let size: Int

    init(variant: Variant, bundle: Bundle = .main) throws {
        size = variant == .video ? 112 : 192
        let name = variant == .video ? "LumaQAlignVideoV4" : "LumaQAlignAdvancedV4"
        guard let url = bundle.url(forResource:name, withExtension:"mlmodelc") else { throw Failure.missingModel }
        model = try MLModel(contentsOf:url)
    }
    init(compiledModelURL: URL, variant: Variant) throws {
        size = variant == .video ? 112 : 192
        model = try MLModel(contentsOf:compiledModelURL)
    }
    static func area112(_ crop: [Float]) -> [Float] {
        // PyTorch adaptive average pooling used by interpolate(mode="area").
        var output = [Float](repeating:0, count:112*112)
        for y in 0..<112 { for x in 0..<112 {
            let y0 = y * 192 / 112, y1 = ((y+1) * 192 + 111) / 112
            let x0 = x * 192 / 112, x1 = ((x+1) * 192 + 111) / 112
            var sum: Float = 0
            for yy in y0..<y1 { for xx in x0..<x1 { sum += crop[yy * 192 + xx] } }
            output[y * 112 + x] = sum / Float((x1-x0)*(y1-y0))
        } }
        return output
    }
    /// `transform` is the 2×3 crop-to-source affine in row-major order.
    func predict(normalizedCrop: [Float], transform: [Float]) throws -> OKMomentLandmarks {
        guard normalizedCrop.count == 192*192, normalizedCrop.allSatisfy(\.isFinite),
              transform.count == 6, transform.allSatisfy(\.isFinite) else { throw Failure.invalidInput }
        let input = size == 112 ? Self.area112(normalizedCrop) : normalizedCrop
        let tensor = try MLMultiArray(shape:[1,1,NSNumber(value:size),NSNumber(value:size)], dataType:.float32)
        let ptr = tensor.dataPointer.assumingMemoryBound(to:Float.self)
        for i in input.indices { ptr[i] = input[i] }
        let provider = try MLDictionaryFeatureProvider(dictionary:["input":MLFeatureValue(multiArray:tensor)])
        let output = try model.prediction(from:provider)
        func values(_ name: String, _ count: Int) throws -> [Float] {
            guard let arr = output.featureValue(for:name)?.multiArrayValue, arr.count == count else { throw Failure.invalidOutput }
            let result = (0..<count).map { arr[$0].floatValue }
            guard result.allSatisfy(\.isFinite) else { throw Failure.invalidOutput }
            return result
        }
        let raw = try values("result", 564)
        let points = (0..<282).map { i -> Point in
            let x = raw[2*i], y = raw[2*i+1]
            return Point(x:transform[0]*x+transform[1]*y+transform[2],
                         y:transform[3]*x+transform[4]*y+transform[5])
        }
        return try OKMomentLandmarks(points:points, faceScore:values("face_score",1)[0],
                          eyeScore:values("eye_score",4), mouthScore:values("mouth_score",2))
    }
}
