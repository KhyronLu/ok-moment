import CoreImage
import Foundation
import XCTest
@testable import OKMoment

/// Seven PNGs copied byte-for-byte from ColorStyleKit 2026.11.10-recipes-trial.1:
/// spatial_input and three recipes × preview/full. No package script is executed.
/// Numerical parity is not a claim about camera reproduction or iPhone performance.
final class PersonalRecipeTests: XCTestCase {
    private let styles = ["fuji_nc_recipe", "ricoh_neg_recipe", "ricoh_posi_recipe"]

    func testThreeCompleteRecipesMatchSixSpatialGoldenPNGs() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input")
        XCTAssertEqual(source.extent.size, CGSize(width: 321, height: 183))
        for style in styles {
            for full in [false, true] {
                let output = try PersonalRecipeRenderer.apply(to: source, name: resource(style), strength: 1,
                    quality: full ? .full : .preview)
                XCTAssertEqual(output.extent, source.extent)
                let actual = try pixels(output, pipeline: pipeline)
                let expected = try pixels(fixtureImage("\(style)_\(full ? "full" : "preview")"), pipeline: pipeline)
                assertWithinOne(actual, expected, label: "\(style) \(full ? "full" : "preview")")
            }
        }
    }

    func testZeroStrengthIsIdentityAndHalfStrengthMixesCompleteEffect() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input")
        let original = try pixels(source, pipeline: pipeline)
        for style in styles {
            for full in [false, true] {
                let zero = try PersonalRecipeRenderer.apply(to: source, name: resource(style), strength: 0,
                    quality: full ? .full : .preview)
                assertWithinOne(try pixels(zero, pipeline: pipeline), original, label: "\(style) zero")
                let golden = try pixels(fixtureImage("\(style)_\(full ? "full" : "preview")"), pipeline: pipeline)
                let expected = zip(original, golden).map { UInt8((Int($0) + Int($1) + 1) / 2) }
                let half = try PersonalRecipeRenderer.apply(to: source, name: resource(style), strength: 0.5,
                    quality: full ? .full : .preview)
                assertWithinOne(try pixels(half, pipeline: pipeline), expected,
                    label: "\(style) half must include spatial effects in the encoded-sRGB mix")
            }
        }
    }

    func testDownstreamCropAndNonzeroOriginKeepFullImageSpatialContext() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input")
        let crop = CGRect(x: 31, y: 23, width: 227, height: 119)
        let offset = CGAffineTransform(translationX: 17, y: -29)
        for style in styles {
            let whole = try PersonalRecipeRenderer.apply(to: source, name: resource(style), strength: 1, quality: .full)
            let fullBitmap = try XCTUnwrap(pipeline.context.createCGImage(whole, from: whole.extent,
                format: .RGBA8, colorSpace: pipeline.colorSpace))
            // Materializing first is independent of the lazy graph's downstream ROI request.
            let expected = try pixels(CIImage(cgImage: fullBitmap).cropped(to: crop), pipeline: pipeline)
            let shifted = try PersonalRecipeRenderer.apply(to: source.transformed(by: offset),
                name: resource(style), strength: 1, quality: .full)
            XCTAssertEqual(shifted.extent, source.extent.applying(offset))
            let requested = shifted.transformed(by: offset.inverted()).cropped(to: crop)
            assertWithinOne(try pixels(requested, pipeline: pipeline), expected,
                label: "\(style) crop must not change shade center, blur borders or neighborhood statistics")
        }
    }

    func testPreviewAndFullRetainTheirDifferentDetailCoefficients() throws {
        let pipeline = ImagePipeline()
        let source = try fixtureImage("input")
        for style in styles {
            let preview = try PersonalRecipeRenderer.apply(to: source, name: resource(style), strength: 1, quality: .preview)
            let full = try PersonalRecipeRenderer.apply(to: source, name: resource(style), strength: 1, quality: .full)
            XCTAssertNotEqual(try pixels(preview, pipeline: pipeline), try pixels(full, pipeline: pipeline), style)
        }
    }

    func testConcurrentAndDeferredRendersDoNotReuseAnotherRecipesTextures() throws {
        let source = try fixtureImage("input")
        let cases = styles.flatMap { style in [false, true].map { (style, $0) } }
        let group = DispatchGroup(), lock = NSLock()
        var outputs = [[UInt8]?](repeating: nil, count: cases.count)
        var failures: [String] = []
        for (index, item) in cases.enumerated() {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { group.leave() }
                do {
                    let pipeline = ImagePipeline()
                    let deferred = try PersonalRecipeRenderer.apply(to: source, name: self.resource(item.0),
                        strength: 1, quality: item.1 ? .full : .preview)
                    // Render a different image before evaluating the first lazy node.
                    let other = try PersonalRecipeRenderer.apply(to: source,
                        name: self.resource(cases[(index + 1) % cases.count].0), strength: 0.25, quality: .preview)
                    _ = try self.pixels(other, pipeline: pipeline)
                    let actual = try self.pixels(deferred, pipeline: pipeline)
                    lock.lock(); outputs[index] = actual; lock.unlock()
                } catch {
                    lock.lock(); failures.append(error.localizedDescription); lock.unlock()
                }
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 30), .success, "Concurrent renders did not finish")
        lock.lock(); let completed = outputs, errors = failures; lock.unlock()
        XCTAssertTrue(errors.isEmpty, errors.joined(separator: "\n"))
        let pipeline = ImagePipeline()
        for (index, item) in cases.enumerated() {
            let actual = try XCTUnwrap(completed[index])
            let golden = try pixels(fixtureImage("\(item.0)_\(item.1 ? "full" : "preview")"), pipeline: pipeline)
            assertWithinOne(actual, golden, label: "concurrent \(item)")
        }
    }

    func testInvalidStrengthOrMissingRecipeFailsExplicitly() throws {
        let source = try fixtureImage("input")
        XCTAssertThrowsError(try PersonalRecipeRenderer.apply(to: source, name: resource(styles[0]),
            strength: .nan, quality: .preview))
        XCTAssertThrowsError(try PersonalRecipeRenderer.apply(to: source,
            name: resource("missing_recipe"), strength: 1, quality: .full))
    }

    private func resource(_ style: String) -> String {
        "colorstyle_20261110_recipes_trial1_\(style).rgba32f"
    }

    private func fixtureImage(_ name: String) throws -> CIImage {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "personal_recipe_" + name, withExtension: "png"))
        return try XCTUnwrap(CIImage(contentsOf: url, options: [.applyOrientationProperty: true]))
    }

    private func pixels(_ image: CIImage, pipeline: ImagePipeline) throws -> [UInt8] {
        guard image.extent.width > 0, image.extent.height > 0,
              let cg = pipeline.context.createCGImage(image, from: image.extent,
                format: .RGBA8, colorSpace: pipeline.colorSpace),
              let data = cg.dataProvider?.data, let base = CFDataGetBytePtr(data) else {
            throw PipelineError.renderFailed
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(cg.width * cg.height * 4)
        for y in 0..<cg.height {
            bytes.append(contentsOf: UnsafeBufferPointer(start: base + y * cg.bytesPerRow, count: cg.width * 4))
        }
        guard stride(from: 3, to: bytes.count, by: 4).allSatisfy({ bytes[$0] == 255 }) else {
            throw PipelineError.renderFailed
        }
        return bytes
    }

    private func assertWithinOne(_ actual: [UInt8], _ expected: [UInt8], label: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, label, file: file, line: line)
        guard actual.count == expected.count else { return }
        let maximum = zip(actual, expected).map { abs(Int($0) - Int($1)) }.max() ?? 0
        print("PersonalRecipe \(label): max component error = \(maximum)")
        XCTAssertLessThanOrEqual(maximum, 1, label, file: file, line: line)
    }
}
