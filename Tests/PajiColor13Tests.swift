import CoreImage
import Foundation
import ImageIO
import XCTest
@testable import OKMoment

/// Synthetic GPU regressions use the documented cross-backend precision bounds;
/// PAJI_REQUIRE_EXACT=1 retains the original byte-exact audit. CPU coefficients,
/// neutral output and restoring the same stack always require exact equality.
/// These are not newly captured iPhone ground truth or an fps benchmark.
final class PajiColor13Tests: XCTestCase {
    private struct CoefficientVector: Decodable {
        let values: [String: Double]
        let width: Int, height: Int
        let uniformBits: [String: UInt32]
        let exposureBits: [UInt32], highlightBits: [UInt32]
        let shadowBits: UInt32, sharpAmountBits: UInt32, definitionBits: UInt32
        let sharpRadii: [Int], sharpPadding: Int
    }

    func testAllSeventyTwoIndependentCPUFloat32CoefficientVectorsMatchBitForBit() throws {
        let vectors = try JSONDecoder().decode([CoefficientVector].self,
                                               from: fixtureData("vectors.json"))
        XCTAssertEqual(vectors.count, 72)
        for (index, vector) in vectors.enumerated() {
            let parameters = try PajiAdjustments(normalized: vector.values)
            let coefficients = try parameters.coefficients(width: vector.width, height: vector.height)
            let label = "vector \(index), \(vector.width)x\(vector.height), \(vector.values)"
            for (name, expectedBits) in vector.uniformBits {
                let field = try XCTUnwrap(PajiAdjustment(rawValue: name))
                XCTAssertEqual(parameters.colorUniform(field).bitPattern, expectedBits,
                               "\(label), \(name) uniform")
            }
            XCTAssertEqual(coefficients.exposureFactors.map(\.bitPattern), vector.exposureBits,
                           "\(label), exposure factors")
            XCTAssertEqual(coefficients.highlightFactors.map(\.bitPattern), vector.highlightBits,
                           "\(label), highlight factors")
            XCTAssertEqual(coefficients.shadowSoftening.bitPattern, vector.shadowBits,
                           "\(label), shadow softening")
            XCTAssertEqual(coefficients.sharpAmount.bitPattern, vector.sharpAmountBits,
                           "\(label), sharpness amount")
            XCTAssertEqual(coefficients.definition.bitPattern, vector.definitionBits,
                           "\(label), clarity definition")
            XCTAssertEqual(coefficients.sharpRadii, vector.sharpRadii, "\(label), sharpness radii")
            XCTAssertEqual(coefficients.sharpPadding, vector.sharpPadding, "\(label), sharpness padding")
        }
    }

    private struct Case: Decodable {
        let id: String
        let input: String
        let expected: String
        let values: [String: Double]
        let boundary: String
    }

    private struct Raster {
        let width: Int
        let height: Int
        let rgba: [UInt8]

        var image: CIImage {
            CIImage(bitmapData: Data(rgba), bytesPerRow: width * 4,
                    size: CGSize(width: width, height: height), format: .RGBA8,
                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
    }

    func testGoldenManifestCoversAllThirteenEndpointsAndCombinations() throws {
        let cases = try cases()
        XCTAssertEqual(cases.count, 30)
        XCTAssertEqual(Set(cases.map(\.id)).count, 30)
        XCTAssertTrue(cases.allSatisfy { $0.boundary == "core" })
        let fields = ["exposure", "brilliance", "highlights", "shadows", "contrast",
                      "brightness", "blackPoint", "saturation", "vibrance", "warmth",
                      "tint", "sharpness", "clarity"]
        for field in fields {
            for endpoint in [0.0, 1.0] {
                XCTAssertEqual(cases.filter { $0.values == [field: endpoint] }.count, 1,
                               "Missing or duplicated endpoint: \(field)=\(endpoint)")
            }
        }
        XCTAssertEqual(cases.filter { $0.values.isEmpty }.count, 1)
        XCTAssertEqual(cases.filter { $0.values.count == 13 }.count, 1)
        XCTAssertEqual(cases.filter { $0.values.count == 11 }.count, 1)
        XCTAssertEqual(cases.filter { $0.values.count == 2 }.count, 1)
    }

    func testNeutralReturnsIdenticalEncodedSRGBRGBA8() throws {
        try compareGoldenCases(cases().filter { $0.values.isEmpty })
    }

    func testEveryControlEndpointMatchesDocumentedGPUPrecision() throws {
        try compareGoldenCases(cases().filter { $0.values.count == 1 })
    }

    func testColorsElevenAllThirteenAndSpatialCombinationMatchDocumentedGPUPrecision() throws {
        try compareGoldenCases(cases().filter { $0.values.count > 1 })
    }

    func testNormalizedParametersRejectInvalidFieldsAndValues() throws {
        for invalid: [String: Double] in [["typo": 0.5], ["exposure": -0.01],
                                          ["clarity": 1.01], ["tint": .nan],
                                          ["brightness": .infinity]] {
            XCTAssertThrowsError(try PajiAdjustments(normalized: invalid))
        }
        XCTAssertThrowsError(try PajiAdjustments(tweaks: ["paji13.typo": 0.5]))
        XCTAssertThrowsError(try PajiAdjustments(tweaks: ["paji13.exposure": 2]))
        // Other EditStack namespaces are owned by crop/recipe effects, not Paji.
        XCTAssertNoThrow(try PajiAdjustments(tweaks: ["cropAspect": 0.75]))
    }

    func testSavedThirteenParameterEditSurvivesRelaunchAndRestoresOriginalPixels() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PajiColor13Tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let baselineCase = try XCTUnwrap(cases().first { $0.values.count == 13 })
        let originalData = try fixtureData("input.png")
        let input = try raster("input.png")
        let baseline = stack(baselineCase.values)
        let store = try CaptureStore(root: directory)
        let saved = try await store.save(original: originalData, stack: baseline, recipe: .neutral)
        let pipeline = ImagePipeline()
        let before = try render(pipeline.process(input.image, recipe: saved.recipeSnapshot,
                                                  stack: saved.stack), pipeline: pipeline, size: input)
        let expected = try raster(baselineCase.expected)
        assertGolden(before, expected.rgba, source: input, caseID: baselineCase.id,
                     label: "ImagePipeline all13 capture")

        var edited = saved
        edited.stack = stack(["exposure": 1, "tint": 0.2, "sharpness": 0.6])
        try await store.update(edited)
        let changed = try render(pipeline.process(input.image, recipe: edited.recipeSnapshot,
                                                   stack: edited.stack), pipeline: pipeline, size: input)
        XCTAssertNotEqual(changed, before, "A new stack must recompute from the fixed original")

        let reopened = try CaptureStore(root: directory)
        let records = try await reopened.records()
        var restored = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(restored.stack, edited.stack)
        XCTAssertEqual(restored.capturedStack, baseline)
        XCTAssertEqual(restored.recipeSnapshot, saved.recipeSnapshot)
        let originalAfterEdit = try await reopened.original(for: restored)
        XCTAssertEqual(originalAfterEdit, originalData)
        restored.stack = restored.capturedStack
        try await reopened.update(restored)
        let afterRestore = try render(pipeline.process(input.image, recipe: restored.recipeSnapshot,
                                                        stack: restored.stack), pipeline: pipeline, size: input)
        assertExact(afterRestore, before, source: input, label: "restore capturedStack")
        let finalStore = try CaptureStore(root: directory)
        let finalRecords = try await finalStore.records()
        XCTAssertEqual(finalRecords.first?.stack, baseline)
        let finalOriginal = try await finalStore.original(for: restored)
        XCTAssertEqual(finalOriginal, originalData)
    }

    private func compareGoldenCases(_ selected: [Case]) throws {
        XCTAssertFalse(selected.isEmpty)
        let pipeline = ImagePipeline()
        for item in selected {
            let input = try raster(item.input)
            let expected = try raster(item.expected)
            XCTAssertEqual(input.width, expected.width)
            XCTAssertEqual(input.height, expected.height)
            let parameters = try PajiAdjustments(normalized: item.values)
            let image = try PajiColor13Renderer.apply(to: input.image, parameters: parameters)
            let actual = try render(image, pipeline: pipeline, size: input)
            assertGolden(actual, expected.rgba, source: input, caseID: item.id, label: item.id)
        }
    }

    private func stack(_ values: [String: Double]) -> EditStack {
        EditStack(recipeId: CameraRecipe.neutral.id, recipeStrength: 0, beauty: .zero,
                  tweaks: Dictionary(uniqueKeysWithValues: values.map { ("paji13." + $0.key, Float($0.value)) }))
    }

    private func cases() throws -> [Case] {
        try JSONDecoder().decode([Case].self, from: fixtureData("cases.json"))
    }

    private func fixtureData(_ name: String) throws -> Data {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let basename = URL(fileURLWithPath: name).lastPathComponent
        let url = try XCTUnwrap(bundle.url(forResource: "paji13_" + basename, withExtension: nil))
        return try Data(contentsOf: url)
    }

    private func raster(_ name: String) throws -> Raster {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(try fixtureData(name) as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        // Read decoded PNG samples directly, without CGContext color conversion,
        // premultiplication or a vertical transform. The contract requires opaque RGBA8.
        XCTAssertEqual(image.bitsPerComponent, 8)
        XCTAssertEqual(image.bitsPerPixel, 32)
        // iOS ImageIO may optimize an entirely opaque RGBA PNG to RGBX
        // (noneSkipLast). The channel order is unchanged; independently require
        // every stored fourth byte to remain 255 below, without synthesizing alpha.
        let format = "alphaInfo=\(image.alphaInfo.rawValue), bitmapInfo=\(image.bitmapInfo.rawValue), rowBytes=\(image.bytesPerRow)"
        if name == "input.png" { print("PajiColor13 decoded PNG: \(format)") }
        XCTAssertTrue(image.alphaInfo == .last || image.alphaInfo == .premultipliedLast
                      || image.alphaInfo == .noneSkipLast, "Unsupported PNG channel layout: \(format)")
        XCTAssertTrue(image.bitmapInfo.intersection(.byteOrderMask).isEmpty
                      || image.bitmapInfo.intersection(.byteOrderMask) == .byteOrder32Big)
        let data = try XCTUnwrap(image.dataProvider?.data)
        let pointer = try XCTUnwrap(CFDataGetBytePtr(data))
        var rgba = [UInt8]()
        rgba.reserveCapacity(image.width * image.height * 4)
        for row in 0..<image.height {
            rgba.append(contentsOf: UnsafeBufferPointer(start: pointer + row * image.bytesPerRow,
                                                        count: image.width * 4))
        }
        XCTAssertTrue(stride(from: 3, to: rgba.count, by: 4).allSatisfy { rgba[$0] == 255 })
        return Raster(width: image.width, height: image.height, rgba: rgba)
    }

    private func render(_ image: CIImage, pipeline: ImagePipeline, size: Raster) throws -> [UInt8] {
        let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        XCTAssertEqual(image.extent, bounds)
        var rgba = [UInt8](repeating: 0, count: size.width * size.height * 4)
        rgba.withUnsafeMutableBytes {
            pipeline.context.render(image, toBitmap: $0.baseAddress!, rowBytes: size.width * 4,
                                    bounds: bounds, format: .RGBA8, colorSpace: pipeline.colorSpace)
        }
        return rgba
    }

    private func assertExact(_ actual: [UInt8], _ expected: [UInt8], source: Raster,
                             label: String, file: StaticString = #filePath, line: UInt = #line) {
        assertComparison(actual, expected, source: source, label: label, precision: nil,
                         file: file, line: line)
    }

    private struct GPUPrecision {
        let maximum: Int
        let rgbMAE: Double
        let minimumExactPixelFraction: Double
    }

    private func assertGolden(_ actual: [UInt8], _ expected: [UInt8], source: Raster,
                              caseID: String, label: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        // Evidence: docs/color13/precision-audit-macos.json, copied from the
        // three-way package / fresh GLES / production Metal audit. Fresh GLES
        // itself differs from the shipped all13 PNG by up to 14 code values.
        // This explicitly approved bound is not a claim of byte equivalence.
        // Keep the fixture unchanged and the strict audit available on every run.
        let fields = ["exposure", "brilliance", "highlights", "shadows", "contrast",
                      "brightness", "blackPoint", "saturation", "vibrance", "warmth",
                      "tint", "sharpness", "clarity"]
        let knownCases = Set(fields.flatMap { field in
            ["synthetic-\(field)-0", "synthetic-\(field)-1"]
        } + ["synthetic-neutral", "synthetic-colors11", "synthetic-spatial-both", "synthetic-all13"])
        guard knownCases.contains(caseID), source.width == 385, source.height == 257 else {
            XCTFail("No documented GPU precision bound for \(caseID) at \(source.width)x\(source.height)",
                    file: file, line: line)
            return
        }
        let strict = ProcessInfo.processInfo.environment["PAJI_REQUIRE_EXACT"] == "1"
        let neutral = ["synthetic-neutral", "synthetic-sharpness-0", "synthetic-clarity-0"].contains(caseID)
        let precision: GPUPrecision? = strict || neutral ? nil : GPUPrecision(
            maximum: caseID == "synthetic-all13" ? 14 : 1,
            rgbMAE: 0.001,
            minimumExactPixelFraction: caseID == "synthetic-all13" ? 0.998 : 0.9997)
        assertComparison(actual, expected, source: source, label: label, precision: precision,
                         file: file, line: line)
    }

    private func assertComparison(_ actual: [UInt8], _ expected: [UInt8], source: Raster,
                                  label: String, precision: GPUPrecision?,
                                  file: StaticString, line: UInt) {
        guard actual.count == expected.count else {
            XCTFail("\(label): byte count \(actual.count) != \(expected.count)", file: file, line: line)
            return
        }
        var maximum = 0, totalRGB = 0, alphaDifferences = 0, differingPixels = Set<Int>()
        var first: Int?, worst = 0
        for index in actual.indices {
            let delta = abs(Int(actual[index]) - Int(expected[index]))
            if index % 4 != 3 { totalRGB += delta }
            else if delta != 0 { alphaDifferences += 1 }
            if delta > 0 { first = first ?? index; differingPixels.insert(index / 4) }
            if delta > maximum { maximum = delta; worst = index }
        }
        func describe(_ index: Int) -> String {
            let pixel = index / 4, base = pixel * 4
            return "(x=\(pixel % source.width),y=\(pixel / source.width),channel=\(index % 4),input=\(Array(source.rgba[base..<base+4])),actual=\(Array(actual[base..<base+4])),expected=\(Array(expected[base..<base+4])))"
        }
        let mae = Double(totalRGB) / Double(source.width * source.height * 3)
        let exactPixelFraction = 1 - Double(differingPixels.count) / Double(source.width * source.height)
        let diagnostic = "\(label): max=\(maximum) RGB_MAE=\(mae) differingPixels=\(differingPixels.count)/\(source.width * source.height)"
            + " exactPixelFraction=\(exactPixelFraction) alphaDifferences=\(alphaDifferences) mode=\(precision == nil ? "strict" : "documented GPU precision")"
            + (first.map { " first=\(describe($0)) worst=\(describe(worst))" } ?? " exact")
        print("PajiColor13 \(diagnostic)")
        XCTAssertEqual(alphaDifferences, 0, diagnostic, file: file, line: line)
        if let precision {
            XCTAssertLessThanOrEqual(maximum, precision.maximum, diagnostic, file: file, line: line)
            XCTAssertLessThanOrEqual(mae, precision.rgbMAE, diagnostic, file: file, line: line)
            XCTAssertGreaterThanOrEqual(exactPixelFraction, precision.minimumExactPixelFraction,
                                        diagnostic, file: file, line: line)
        } else {
            XCTAssertEqual(maximum, 0, diagnostic, file: file, line: line)
        }
    }
}
