import XCTest
@testable import OKMoment

final class RecipeLibraryTests: XCTestCase {
    func testHomeRecipesAndMonochromeLUTAreBundled() throws {
        let bundle = ColorStyleLUTCache.resourceBundle
        let recipes = try RecipeLibrary.load(bundle: bundle)
        XCTAssertEqual(recipes.map(\.id), ["portra", "ccd", "gr", "chrome", "mono"])
        XCTAssertEqual(recipes.map(\.name), ["Portra", "CCD", "GR", "Chrome", "Mono"])
        let lut = try XCTUnwrap(bundle.url(forResource: "ok_mono_v1", withExtension: "cube"))
        XCTAssertTrue(try String(contentsOf: lut).contains("LUT_3D_SIZE 32"))
    }

    func testValidJSONPreservesRecipeAndIndependentBeautyDefaults() throws {
        let expected = recipe()
        let decoded = try RecipeLibrary.decode(JSONEncoder().encode([expected]))
        XCTAssertEqual(decoded, [expected])
        XCTAssertEqual(decoded[0].beauty.smooth, 0.15)
        XCTAssertEqual(decoded[0].defaultStrength, 0.65)
    }

    func testEmptyListAndDuplicateIDsAreRejected() throws {
        XCTAssertThrowsError(try RecipeLibrary.decode(Data("[]".utf8)))
        let duplicate = try JSONEncoder().encode([recipe(), recipe()])
        XCTAssertThrowsError(try RecipeLibrary.decode(duplicate))
    }

    func testOutOfRangeColorAndBeautyParametersAreRejected() throws {
        var outOfRangeGrain = recipe()
        outOfRangeGrain.grain = 1.1
        var outOfRangeWarmth = recipe()
        outOfRangeWarmth.warmth = -1.1
        var outOfRangeBeauty = recipe()
        outOfRangeBeauty.beauty.smooth = -0.1
        for invalid in [outOfRangeGrain, outOfRangeWarmth, outOfRangeBeauty] {
            let data = try JSONEncoder().encode([invalid])
            XCTAssertThrowsError(try RecipeLibrary.decode(data))
        }
    }

    func testMalformedJSONAndMissingRequiredParametersAreRejected() {
        XCTAssertThrowsError(try RecipeLibrary.decode(Data("not json".utf8)))
        XCTAssertThrowsError(try RecipeLibrary.decode(Data("[{\"id\":\"incomplete\"}]".utf8)))
    }

    private func recipe() -> CameraRecipe {
        CameraRecipe(id: "nichi_magazine", name: "日杂", lutName: nil,
                     grain: 0.08, fade: 0.15, contrast: -0.1, warmth: 0.25, vignette: 0.1,
                     beauty: BeautyParams(smooth: 0.15, slimFace: 0, brighten: 0), defaultStrength: 0.65)
    }
}
