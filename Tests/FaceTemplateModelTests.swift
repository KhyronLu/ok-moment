import XCTest
@testable import OKMoment

final class FaceTemplateModelTests: XCTestCase {
    private func ramp(_ size: Int) -> [UInt8] {
        (0..<size*size).map { UInt8((($0%size)*3+($0/size)*5)%256) }
    }

    #if os(iOS) || OKMOMENT_TEMPLATE_MODEL_TESTING
    private func model() throws -> FaceTemplateModel {
        if let path = ProcessInfo.processInfo.environment["OKMOMENT_TEMPLATE_MODEL_TEST_PATH"] {
            return try FaceTemplateModel(compiledModelURL: URL(fileURLWithPath: path))
        }
        return try FaceTemplateModel()
    }
    #endif

    func testPreparedGrayRetainsRawRangeAndRowOrder() throws {
        let exemplar = ramp(63), search = ramp(95)
        let input = try FaceTemplateModel.prepare(exemplarGray: exemplar, searchGray: search)
        XCTAssertEqual(input.exemplar, exemplar.map(Float.init))
        XCTAssertEqual(input.search, search.map(Float.init))
        XCTAssertEqual(input.exemplar.max(), 255)
        try FaceTemplateModel.validate(input)
    }

    func testPreparedInputRejectsWrongShapesNonfiniteAndOutOfRange() throws {
        XCTAssertThrowsError(try FaceTemplateModel.prepare(exemplarGray: [], searchGray: ramp(95)))
        let correct = try FaceTemplateModel.prepare(exemplarGray: ramp(63), searchGray: ramp(95))
        for invalid in [Float.nan, -Float.infinity, -1, 256] {
            var exemplar = correct.exemplar; exemplar[20] = invalid
            XCTAssertThrowsError(try FaceTemplateModel.validate(.init(exemplar: exemplar, search: correct.search)))
            var search = correct.search; search[100] = invalid
            XCTAssertThrowsError(try FaceTemplateModel.validate(.init(exemplar: correct.exemplar, search: search)))
        }
        XCTAssertThrowsError(try FaceTemplateModel.validate(.init(exemplar: correct.search, search: correct.exemplar)))
    }

    #if os(iOS) || OKMOMENT_TEMPLATE_MODEL_TESTING
    func testFullPairedGraphMatchesReleasedEMARampReferenceInAllSevenHeads() throws {
        let result = try model().predict(prepared: FaceTemplateModel.prepare(exemplarGray: ramp(63), searchGray: ramp(95)))
        let golden: [String: [(Int, Float)]] = [
            "convolution16": [(0,0.268683374),(40,0.046870083),(810,-0.232280686),(1619,-0.294135660)],
            "convolution18": [(0,1.509388328),(40,3.901028633),(405,-0.269262612),(809,0.347758770)],
            "innerproduct2": [(0,1.775453448),(8,-1.936820626),(10,-2.750488520),(19,5.270142078)],
            "slice0_0": [(0,0.443425894),(40,0.337110877),(96,1.030382633),(191,0.766971529)],
            "slice0_2": [(0,0.110432625),(40,0.826698780),(48,1.321210623),(95,1.001867294)],
            "slice1_0": [(0,0.725769877),(40,0.716366053),(72,0.326673865),(143,0.456369668)],
            "slice1_2": [(0,0),(8,0.689253569),(36,0.467354864),(71,0.787786186)]
        ]
        XCTAssertEqual(Set(result.rawHeads.keys), Set(FaceTemplateModel.outputShapes.keys))
        for (name, shape) in FaceTemplateModel.outputShapes {
            let values = try XCTUnwrap(result.rawHeads[name])
            XCTAssertEqual(values.count, shape.reduce(1,*), name)
            XCTAssertTrue(values.allSatisfy(\.isFinite), name)
            for (index, reference) in golden[name]! {
                XCTAssertEqual(values[index], reference, accuracy: 0.0002, "\(name)[\(index)]")
            }
        }
    }

    func testDirectionUsesExemplarAndRegressionUsesBothInputs() throws {
        let network = try model()
        let flat63 = [UInt8](repeating: 127, count: 63*63), flat95 = [UInt8](repeating: 127, count: 95*95)
        let baseline = try network.predict(prepared: FaceTemplateModel.prepare(exemplarGray: flat63, searchGray: flat95))
        let changedSearch = try network.predict(prepared: FaceTemplateModel.prepare(exemplarGray: flat63, searchGray: ramp(95)))
        let changedExemplar = try network.predict(prepared: FaceTemplateModel.prepare(exemplarGray: ramp(63), searchGray: flat95))
        for (a,b) in zip(baseline.directionLogits, changedSearch.directionLogits) {
            XCTAssertEqual(a,b,accuracy:0.00002)
        }
        XCTAssertNotEqual(baseline.directionLogits, changedExemplar.directionLogits)
        XCTAssertNotEqual(baseline.boxDeltasCHW, changedSearch.boxDeltasCHW)
        XCTAssertNotEqual(baseline.boxDeltasCHW, changedExemplar.boxDeltasCHW)
    }
    #endif
}
