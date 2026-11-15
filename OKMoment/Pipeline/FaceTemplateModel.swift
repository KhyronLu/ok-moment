import CoreML
import Foundation

/// Published Video Template v3/w001, full paired-input FP32 graph. Callers own
/// crop/roll preparation, exemplar history, SiamRPN decoding and reset policy.
/// Cache the prepared 63² exemplar pixels, not the teacher's convolution4 tensor.
final class FaceTemplateModel {
    enum Failure: Error { case missingModel, invalidInput, invalidOutput }

    struct PreparedInput: Sendable {
        /// NCHW [1,1,63,63], row-major top-left-origin GRAY8 values in [0,255].
        let exemplar: [Float]
        /// NCHW [1,1,95,95], same value and orientation contract as the exemplar.
        let search: [Float]
    }

    struct Prediction: Sendable {
        /// CHW [20,9,9]: five-anchor groups tx, ty, tw, th, 81 cells per anchor.
        let boxDeltasCHW: [Float]
        /// CHW [10,9,9]: all five background anchors, then five foreground anchors.
        let anchorLogitsCHW: [Float]
        /// 20 orientation logits. Decoding and confidence gating are caller-owned.
        let directionLogits: [Float]
        let searchTop: [Float]       // [8,2,12]
        let searchBottom: [Float]    // [8,1,12]
        let searchLeft: [Float]      // [8,9,2]
        let searchRight: [Float]     // [8,9,1]

        var rawHeads: [String: [Float]] {
            ["convolution16": boxDeltasCHW, "convolution18": anchorLogitsCHW,
             "innerproduct2": directionLogits, "slice0_0": searchTop,
             "slice0_2": searchBottom, "slice1_0": searchLeft, "slice1_2": searchRight]
        }
    }

    static let outputShapes: [String: [Int]] = [
        "convolution16": [1,20,9,9], "convolution18": [1,10,9,9],
        "innerproduct2": [1,20,1,1], "slice0_0": [1,8,2,12],
        "slice0_2": [1,8,1,12], "slice1_0": [1,8,9,2], "slice1_2": [1,8,9,1]
    ]

    private let model: MLModel

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "OKMomentTemplateVideoV3", withExtension: "mlmodelc") else {
            throw Failure.missingModel
        }
        model = try MLModel(contentsOf: url)
    }

    init(compiledModelURL: URL) throws { model = try MLModel(contentsOf: compiledModelURL) }

    /// Preparation here only changes dtype; source-bound crop/rotation remains
    /// outside the network. Internal /255 is already part of the released graph.
    static func prepare(exemplarGray: [UInt8], searchGray: [UInt8]) throws -> PreparedInput {
        guard exemplarGray.count == 63*63, searchGray.count == 95*95 else { throw Failure.invalidInput }
        return PreparedInput(exemplar: exemplarGray.map(Float.init), search: searchGray.map(Float.init))
    }

    static func validate(_ input: PreparedInput) throws {
        guard input.exemplar.count == 63*63, input.search.count == 95*95,
              input.exemplar.allSatisfy({ $0.isFinite && (0...255).contains($0) }),
              input.search.allSatisfy({ $0.isFinite && (0...255).contains($0) }) else { throw Failure.invalidInput }
    }

    func predict(prepared: PreparedInput) throws -> Prediction {
        try Self.validate(prepared)
        func tensor(_ values: [Float], size: Int) throws -> MLFeatureValue {
            let array = try MLMultiArray(shape: [1,1,NSNumber(value: size),NSNumber(value: size)], dataType: .float32)
            let pointer = array.dataPointer.assumingMemoryBound(to: Float.self)
            for i in values.indices { pointer[i] = values[i] }
            return MLFeatureValue(multiArray: array)
        }
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "data_0": tensor(prepared.exemplar, size: 63), "data_1": tensor(prepared.search, size: 95)])
        let output = try model.prediction(from: input)
        func values(_ name: String) throws -> [Float] {
            guard let array = output.featureValue(for: name)?.multiArrayValue,
                  array.dataType == .float32, array.shape.map(\.intValue) == Self.outputShapes[name] else {
                throw Failure.invalidOutput
            }
            // Scalar indexing honors Core ML output strides; never assume CHW
            // tensors are contiguous in the backing allocation.
            let result = (0..<array.count).map { array[$0].floatValue }
            guard result.allSatisfy(\.isFinite) else { throw Failure.invalidOutput }
            return result
        }
        return try Prediction(boxDeltasCHW: values("convolution16"), anchorLogitsCHW: values("convolution18"),
            directionLogits: values("innerproduct2"), searchTop: values("slice0_0"), searchBottom: values("slice0_2"),
            searchLeft: values("slice1_0"), searchRight: values("slice1_2"))
    }
}
