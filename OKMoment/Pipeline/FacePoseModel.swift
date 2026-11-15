import CoreML
import Foundation

/// Published FP32 Q1 Pose network. Input points are the shared 106-point layout
/// in source-image pixels, with the source's orientation and aspect preserved.
/// Callers must not z-score them or independently normalize x/width and y/height.
final class FacePoseModel {
    enum Failure: Error { case missingModel, invalidLandmarks, degenerateLandmarks, invalidInput, invalidOutput }

    struct PreparedInput {
        let tensor: [Float]
        /// x' = a*x+b*y+tx; y' = -b*x+a*y+ty.
        let similarity: [Float]
    }

    struct Prediction {
        /// Network axis order, before the SDK's reorder/sign and fit-roll correction.
        let rawRadians: [Float]
        let sdkYawDegrees: Float    // SDK record50c
        let sdkPitchDegrees: Float  // SDK record510
        let sdkRollDegrees: Float   // SDK record514
        let passthroughPrefix: [Float]
        let passthroughSuffix: [Float]
    }

    private let model: MLModel

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "OKMomentPoseV2", withExtension: "mlmodelc") else {
            throw Failure.missingModel
        }
        model = try MLModel(contentsOf: url)
    }

    init(compiledModelURL: URL) throws { model = try MLModel(contentsOf: compiledModelURL) }

    /// Solves the documented four-parameter least-squares similarity in Double,
    /// then reproduces the frontend's separate Float operations. It is a portable
    /// numerical implementation, not a claim of bit parity with Eigen JacobiSVD.
    static func prepare(points: [CGPoint]) throws -> PreparedInput {
        guard points.count == 106 else { throw Failure.invalidLandmarks }
        let input = points.map { (Float($0.x), Float($0.y)) }
        guard input.allSatisfy({ $0.0.isFinite && $0.1.isFinite }) else { throw Failure.invalidLandmarks }
        let n = Double(input.count)
        let px = input.reduce(0.0) { $0 + Double($1.0) } / n
        let py = input.reduce(0.0) { $0 + Double($1.1) } / n
        let qx = templateValues.enumerated().filter { $0.offset.isMultiple(of: 2) }.reduce(0.0) { $0 + Double($1.element) } / n
        let qy = templateValues.enumerated().filter { !$0.offset.isMultiple(of: 2) }.reduce(0.0) { $0 + Double($1.element) } / n
        var denominator = 0.0, numeratorA = 0.0, numeratorB = 0.0
        for i in input.indices {
            let x = Double(input[i].0)-px, y = Double(input[i].1)-py
            let u = Double(templateValues[2*i])-qx, v = Double(templateValues[2*i+1])-qy
            denominator += x*x+y*y
            numeratorA += x*u+y*v
            numeratorB += y*u-x*v
        }
        guard denominator.isFinite, denominator > Double.leastNormalMagnitude else {
            throw Failure.degenerateLandmarks
        }
        let a = numeratorA/denominator, b = numeratorB/denominator
        let coefficients = [Float(a), Float(b), Float(qx-a*px-b*py), Float(qy+b*px-a*py)]
        guard coefficients.allSatisfy(\.isFinite), coefficients[0] != 0 || coefficients[1] != 0 else {
            throw Failure.degenerateLandmarks
        }
        let tensor = input.flatMap { x, y in
            [coefficients[2] + (x*coefficients[0]+y*coefficients[1]),
             coefficients[3] + (x*(-coefficients[1])+y*coefficients[0])]
        }
        guard tensor.allSatisfy(\.isFinite) else { throw Failure.invalidInput }
        return PreparedInput(tensor: tensor, similarity: coefficients)
    }

    static func sdkDegrees(rawRadians: [Float], similarity: [Float]) throws -> [Float] {
        guard rawRadians.count == 3, similarity.count == 4,
              rawRadians.allSatisfy(\.isFinite), similarity.allSatisfy(\.isFinite) else { throw Failure.invalidOutput }
        let a = similarity[0], b = similarity[1]
        let length = sqrt(a*a+b*b)
        guard length.isFinite, length > 0 else { throw Failure.degenerateLandmarks }
        let cosine = a/length
        guard (-1...1).contains(cosine) else { throw Failure.invalidOutput }
        let angle = acos(cosine)
        let fitRoll = b <= 0 ? -angle : angle
        // Preserve the recovered producer's float constant and operation order.
        let pi = Float(bitPattern: 0x40490FDA)
        return [rawRadians[1], rawRadians[0], rawRadians[2]+fitRoll].map { ($0 * -180)/pi }
    }

    func predict(points: [CGPoint]) throws -> Prediction { try predict(prepared: Self.prepare(points: points)) }

    func predict(prepared: PreparedInput) throws -> Prediction {
        guard prepared.tensor.count == 212, prepared.tensor.allSatisfy(\.isFinite),
              prepared.similarity.count == 4, prepared.similarity.allSatisfy(\.isFinite) else { throw Failure.invalidInput }
        let input = try MLMultiArray(shape: [1,212,1,1], dataType: .float32)
        let pointer = input.dataPointer.assumingMemoryBound(to: Float.self)
        for i in prepared.tensor.indices { pointer[i] = prepared.tensor[i] }
        let features = try MLDictionaryFeatureProvider(dictionary: ["input_0": MLFeatureValue(multiArray: input)])
        let output = try model.prediction(from: features)
        func values(_ name: String, count: Int) throws -> [Float] {
            guard let array = output.featureValue(for: name)?.multiArrayValue, array.count == count else { throw Failure.invalidOutput }
            let values = (0..<count).map { array[$0].floatValue }
            guard values.allSatisfy(\.isFinite) else { throw Failure.invalidOutput }
            return values
        }
        let raw = try values("output_2", count: 3)
        let degrees = try Self.sdkDegrees(rawRadians: raw, similarity: prepared.similarity)
        return try Prediction(rawRadians: raw, sdkYawDegrees: degrees[0], sdkPitchDegrees: degrees[1], sdkRollDegrees: degrees[2],
                              passthroughPrefix: values("output_0", count: 66), passthroughSuffix: values("output_1", count: 44))
    }

    static let meanPose: [CGPoint] = stride(from: 0, to: templateValues.count, by: 2).map {
        CGPoint(x: CGFloat(templateValues[$0]), y: CGFloat(templateValues[$0+1]))
    }

    // Published mean-pose.json SHA256 bf17dad98e8eaef2c8674ec0490e0c43debd2b53e66bb7908a4767a76823c96d.
    private static let templateValues: [Float] = [
        -0.889302, -0.474736,
        -0.889223, -0.35329,
        -0.886854, -0.231901,
        -0.877098, -0.110685,
        -0.85815, 0.009904,
        -0.831833, 0.129367,
        -0.79883, 0.247085,
        -0.756389, 0.361494,
        -0.701108, 0.470258,
        -0.63295, 0.571773,
        -0.555042, 0.666237,
        -0.470713, 0.754759,
        -0.380108, 0.836483,
        -0.279226, 0.906532,
        -0.166669, 0.958776,
        -0.045714, 0.990119,
        0.07919, 1.0,
        0.203686, 0.9878,
        0.323031, 0.95243,
        0.431628, 0.893658,
        0.525442, 0.815576,
        0.606996, 0.725832,
        0.681735, 0.629731,
        0.749762, 0.528192,
        0.808129, 0.420743,
        0.854632, 0.307916,
        0.889546, 0.191011,
        0.915685, 0.071666,
        0.934501, -0.049079,
        0.944616, -0.170748,
        0.944651, -0.292665,
        0.937363, -0.414165,
        0.92767, -0.535288,
        -0.732166, -0.760067,
        -0.606981, -0.931724,
        -0.468533, -0.971808,
        -0.322727, -0.967582,
        -0.181682, -0.937665,
        0.184174, -0.951975,
        0.332985, -0.986672,
        0.477703, -1.0,
        0.619533, -0.971547,
        0.750286, -0.815311,
        0.02595, -0.618127,
        0.034058, -0.489282,
        0.041692, -0.360458,
        0.048887, -0.23169,
        -0.20743, -0.015883,
        -0.082969, 0.000243,
        0.047446, -0.006412,
        0.177768, -0.006988,
        0.300588, -0.03431,
        -0.59284, -0.559745,
        -0.506757, -0.607483,
        -0.307236, -0.615409,
        -0.227748, -0.561312,
        -0.316739, -0.528606,
        -0.506594, -0.525027,
        0.256367, -0.577,
        0.332736, -0.638573,
        0.535097, -0.643318,
        0.624521, -0.599104,
        0.539101, -0.558077,
        0.348188, -0.553489,
        -0.602298, -0.811134,
        -0.46462, -0.845119,
        -0.319481, -0.848358,
        -0.17884, -0.838389,
        0.186618, -0.849905,
        0.335961, -0.866352,
        0.480719, -0.871176,
        0.621996, -0.848797,
        -0.407308, -0.62624,
        -0.411788, -0.514847,
        -0.409629, -0.567333,
        0.433224, -0.656328,
        0.444102, -0.543676,
        0.439167, -0.596195,
        -0.100902, -0.589721,
        0.141161, -0.597565,
        -0.178747, -0.244067,
        0.248313, -0.261481,
        -0.245508, -0.133349,
        0.323972, -0.155704,
        -0.311401, 0.351202,
        -0.214307, 0.263855,
        -0.094332, 0.193127,
        0.043589, 0.192721,
        0.181236, 0.181409,
        0.306886, 0.240488,
        0.410182, 0.318572,
        0.322814, 0.427531,
        0.207676, 0.508802,
        0.063316, 0.537162,
        -0.082681, 0.516425,
        -0.206869, 0.444967,
        -0.256211, 0.349025,
        -0.109053, 0.311402,
        0.050199, 0.303942,
        0.209964, 0.299963,
        0.360429, 0.320872,
        0.216798, 0.35758,
        0.057715, 0.381236,
        -0.105009, 0.368444,
        -0.409629, -0.567333,
        0.439167, -0.596195,
    ]
}
