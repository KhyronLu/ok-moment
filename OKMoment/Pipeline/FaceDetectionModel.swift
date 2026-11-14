import CoreML
import Foundation

/// Loads the frozen Core ML raw-head model. Image preparation remains a separate,
/// explicitly validated step; this interface only accepts an already prepared tensor.
final class FaceDetectionModel {
    enum Failure: Error { case missingModel, invalidInput, invalidOutput(String) }
    private let model: MLModel

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "LumaQDetectRawV1", withExtension: "mlmodelc") else {
            throw Failure.missingModel
        }
        model = try MLModel(contentsOf: url)
    }

    init(compiledModelURL: URL) throws { model = try MLModel(contentsOf: compiledModelURL) }

    func predict(prepared: MLMultiArray, geometry: FaceDetectionDecode.Geometry) throws -> [FaceDetectionDecode.Face] {
        guard prepared.shape.map(\.intValue) == [1, 1, 640, 640], prepared.dataType == .float32 else {
            throw Failure.invalidInput
        }
        let input = try MLDictionaryFeatureProvider(dictionary: ["images": MLFeatureValue(multiArray: prepared)])
        let result = try model.prediction(from: input)
        let heads = try zip(["p3", "p4", "p5"], [80, 40, 20]).map { name, side -> FaceDetectionDecode.Head in
            guard let array = result.featureValue(for: name)?.multiArrayValue,
                  array.shape.map(\.intValue) == [1, 3, side, side, 21],
                  array.dataType == .float32 else { throw Failure.invalidOutput(name) }
            // Respect Core ML strides rather than assuming physical contiguity.
            var values = [Float](); values.reserveCapacity(3 * side * side * 21)
            let stride = array.strides.map(\.intValue)
            let ptr = array.dataPointer.assumingMemoryBound(to: Float.self)
            for a in 0..<3 { for y in 0..<side { for x in 0..<side { for c in 0..<21 {
                values.append(ptr[a * stride[1] + y * stride[2] + x * stride[3] + c * stride[4]])
            } } } }
            return FaceDetectionDecode.Head(side: side, values: values)
        }
        return try FaceDetectionDecode.decode(heads, geometry: geometry)
    }
}
