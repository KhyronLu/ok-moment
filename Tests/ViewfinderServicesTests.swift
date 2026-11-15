#if canImport(UIKit)
import XCTest
import CoreImage
import UIKit
import Combine
@testable import OKMoment

@MainActor
final class ViewfinderServicesTests: XCTestCase {
    func testDemoProducesOriginalAndSevenSameFrameLooksWithoutAutomaticallyEditingStack() async throws {
        let recipes = try RecipeLibrary.load()
        XCTAssertEqual(Set(recipes.map(\.id)), Set([
            "original_srgb_v1",
            "colorstyle_20261110_recipes_trial1_fuji_nc_recipe",
            "colorstyle_20261110_recipes_trial1_ricoh_neg_recipe",
            "colorstyle_20261110_recipes_trial1_ricoh_posi_recipe",
            "colorstyle_20261108_fuji_nc", "colorstyle_20261108_fuji_cc",
            "colorstyle_20261108_ricoh_neg", "colorstyle_20261108_ricoh_posi"
        ]))
        let service = ViewfinderServices(recipes: recipes)
        defer { service.setActive(false) }
        service.setActive(true)
        service.setCropAspect(3 / 4)
        let input = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: CGRect(x: 7, y: 13, width: 320, height: 240))
        let recipe = try XCTUnwrap(recipes.first)
        var stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: .zero)
        service.updateContext(recipe: recipe, stack: stack)
        service.setDemoImage(input, recipe: recipe, stack: stack)
        for _ in 0..<200 where service.thumbnails.count != recipes.count {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(Set(service.thumbnails.keys), Set(recipes.map(\.id)))
        XCTAssertEqual(service.thumbnails.count, 8)
        XCTAssertNil(service.adjustment)
        for image in service.thumbnails.values {
            let cg = try XCTUnwrap(image.cgImage)
            XCTAssertEqual(cg.width, 96)
            XCTAssertEqual(cg.height, 128)
            XCTAssertEqual(image.imageOrientation, .up)
        }
        let first = try XCTUnwrap(service.thumbnails["colorstyle_20261108_fuji_nc"]?.pngData())
        let last = try XCTUnwrap(service.thumbnails["colorstyle_20261108_ricoh_posi"]?.pngData())
        XCTAssertNotEqual(first, last)
        let original = try XCTUnwrap(service.thumbnails["original_srgb_v1"]?.cgImage)
        // Beauty is explicitly zero for this no-LUT comparison. Personal beauty
        // remains independent and is not disabled when Original is selected.
        // The input is spatially constant, so a one-pixel unstyled reference
        // checks the entire original thumbnail without duplicating crop/scale code.
        let reference = try XCTUnwrap(ImagePipeline.shared.context.createCGImage(
            input, from: CGRect(x: 7, y: 13, width: 1, height: 1),
            format: .RGBA8, colorSpace: ImagePipeline.shared.colorSpace))
        let referenceBytes = try XCTUnwrap(reference.dataProvider?.data) as Data
        // Thumbnail textures use BGRA, while this reference is RGBA. Compare
        // rendered color channels rather than their different bitmap layouts.
        var originalBytes = [UInt8](repeating: 0, count: original.width*original.height*4)
        ImagePipeline.shared.context.render(CIImage(cgImage: original), toBitmap: &originalBytes,
            rowBytes: original.width*4, bounds: CGRect(x: 0, y: 0, width: original.width, height: original.height),
            format: .RGBA8, colorSpace: ImagePipeline.shared.colorSpace)
        XCTAssertEqual(original.bitsPerPixel, 32)
        var maximumDifference = 0
        for y in 0..<original.height {
            for x in 0..<original.width {
                for channel in 0..<4 {
                    let offset = (y * original.width + x) * 4 + channel
                    maximumDifference = max(maximumDifference,
                        abs(Int(originalBytes[offset]) - Int(referenceBytes[channel])))
                }
            }
        }
        XCTAssertLessThanOrEqual(maximumDifference, 1, "Original must show this frame without a LUT")
        XCTAssertNotEqual(try XCTUnwrap(service.thumbnails["original_srgb_v1"]?.pngData()), first)
        stack.beauty.brighten = 0.5
        service.updateContext(recipe: recipe, stack: stack)
        service.setDemoImage(input, recipe: recipe, stack: stack)
        service.setActive(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(service.thumbnails.isEmpty, "An in-flight job cannot republish after suspension")
        XCTAssertNil(service.adjustment)
    }

    func testDisabledAnalysisRejectsInFlightResult() async throws {
        try await verifyLateResultRejected { service, _, _ in service.setAutoAdjustEnabled(false) }
    }

    func testBackgroundAnalysisRejectsInFlightResult() async throws {
        try await verifyLateResultRejected { service, _, _ in service.setActive(false) }
    }

    func testChangedStackRejectsInFlightResult() async throws {
        try await verifyLateResultRejected { service, recipe, stack in
            var changed = stack
            changed.tweaks["paji13.exposure"] = 0.7
            service.updateContext(recipe: recipe, stack: changed)
        }
    }

    private func verifyLateResultRejected(
        transition: (ViewfinderServices, CameraRecipe, EditStack) -> Void
    ) async throws {
        let recipe = try XCTUnwrap(RecipeLibrary.load().first)
        let stack = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength)
        let entered = expectation(description: "analysis entered its independent queue")
        let finished = expectation(description: "analysis computation returned")
        let release = DispatchSemaphore(value: 0)
        let pixel: [UInt8] = [18, 18, 18, 255]
        let rgba = Array(repeating: pixel, count: 64 * 64).flatMap { $0 }
        let statistics = try XCTUnwrap(EnvironmentStatistics.measure(rgba: rgba, width: 64, height: 64, rowBytes: 256))
        let service = ViewfinderServices(recipes: [recipe]) { _, _, _, _ in
            entered.fulfill()
            guard release.wait(timeout: .now() + 5) == .success else { throw CancellationError() }
            finished.fulfill()
            return (statistics, statistics)
        }
        defer { service.setActive(false); release.signal() }
        service.updateContext(recipe: recipe, stack: stack)
        service.setActive(true)
        let input = CIImage(color: CIColor(red: 0.07, green: 0.07, blue: 0.07))
            .cropped(to: CGRect(x: 0, y: 0, width: 192, height: 144))
        service.setDemoImage(input, recipe: recipe, stack: stack)
        await fulfillment(of: [entered], timeout: 3)
        transition(service, recipe, stack)
        var latePublications = 0
        // Even publishing nil would reveal that an obsolete completion reached the engine.
        let subscription = service.$adjustment.dropFirst().sink { _ in latePublications += 1 }
        release.signal()
        await fulfillment(of: [finished], timeout: 3)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(latePublications, 0)
        XCTAssertNil(service.adjustment)
        withExtendedLifetime(subscription) {}
    }

    func testEnvironmentFingerprintDoesNotChangeWithRecipeOrManualAdjustment() throws {
        let recipes = try RecipeLibrary.load()
        let original = try XCTUnwrap(recipes.first(where: \.isOriginal))
        let styled = try XCTUnwrap(recipes.first(where: { !$0.isOriginal }))
        let source = CIImage(color: CIColor(red: 0.22, green: 0.35, blue: 0.48))
            .cropped(to: CGRect(x: 11, y: 7, width: 800, height: 600))
        let analysis = EnvironmentAnalysis()
        let first = try analysis.analyze(source: source, recipe: original,
            stack: EditStack(recipeId: original.id, recipeStrength: 1))
        let second = try analysis.analyze(source: source, recipe: styled,
            stack: EditStack(recipeId: styled.id, recipeStrength: 1, tweaks: ["exposure": 0.8]))
        XCTAssertEqual(first.environment, second.environment)
        XCTAssertNotEqual(first.rendered, second.rendered)
        XCTAssertThrowsError(try EnvironmentAnalysis.analyze(data: Data([0, 1, 2]), recipe: original,
            stack: EditStack(recipeId: original.id)))
    }

}
#endif
