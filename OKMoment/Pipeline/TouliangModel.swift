import CoreML
import Foundation

/// Model tensor I/O only; the output requires TouliangRaster composition.
final class TouliangModel {
    enum Failure: Error { case missingModel, invalidTensor, invalidOutput }
    private let model: MLModel
    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "LumaQTouliangV1", withExtension:"mlmodelc") else { throw Failure.missingModel }
        model = try MLModel(contentsOf:url)
    }
    init(compiledModelURL: URL) throws { model = try MLModel(contentsOf:compiledModelURL) }
    func predict(_ input: [Float]) throws -> [Float] {
        guard input.count == 3 * 384 * 288, input.allSatisfy(\.isFinite) else { throw Failure.invalidTensor }
        let tensor = try MLMultiArray(shape:[1,3,384,288], dataType:.float32)
        let p = tensor.dataPointer.assumingMemoryBound(to:Float.self)
        for i in input.indices { p[i] = input[i] }
        let features = try MLDictionaryFeatureProvider(dictionary:["input_0":MLFeatureValue(multiArray:tensor)])
        let prediction = try model.prediction(from:features)
        guard let output = prediction.featureValue(for:"output_0")?.multiArrayValue,
              output.shape.map(\.intValue) == [1,3,384,288], output.dataType == .float32 else { throw Failure.invalidOutput }
        let stride = output.strides.map(\.intValue), values = output.dataPointer.assumingMemoryBound(to:Float.self)
        var result = [Float](); result.reserveCapacity(3 * 384 * 288)
        for c in 0..<3 { for y in 0..<384 { for x in 0..<288 {
            result.append(values[c * stride[1] + y * stride[2] + x * stride[3]])
        } } }
        guard result.allSatisfy(\.isFinite) else { throw Failure.invalidOutput }
        return result
    }
}
