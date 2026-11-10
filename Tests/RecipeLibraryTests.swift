import XCTest
@testable import OKMoment

final class RecipeLibraryTests: XCTestCase {
    func testHomeAddsVersionedPersonalRecipesAndKeepsOriginalFourUnchanged() throws {
        let recipes = try RecipeLibrary.load(bundle: ColorStyleLUTCache.resourceBundle)
        let names = ["原图", "我的富士 NC", "我的理光负片", "我的理光正片", "富士 NC", "富士 CC", "理光负片", "理光正片"]
        let personalIDs = ["fuji_nc_recipe", "ricoh_neg_recipe", "ricoh_posi_recipe"].map { "colorstyle_20261110_recipes_trial1_" + $0 }
        let ids = ["fuji_nc", "fuji_cc", "ricoh_neg", "ricoh_posi"].map { "colorstyle_20261108_" + $0 }
        XCTAssertEqual(recipes.map(\.id), ["original_srgb_v1"] + personalIDs + ids)
        XCTAssertEqual(recipes.map(\.name), names)
        let original = try XCTUnwrap(recipes.first)
        XCTAssertNil(original.lutName, "Original is the no-LUT option, not a fifth color filter")
        XCTAssertFalse(ColorStyleLUTCache.handles(original.lutName))
        XCTAssertEqual(recipes.filter { $0.lutName != nil }.count, 7)
        for recipe in recipes.dropFirst() {
            XCTAssertEqual(recipe.lutName, recipe.id + ".rgba32f")
        }
        for recipe in recipes {
            XCTAssertEqual(recipe.defaultStrength, 1)
            XCTAssertEqual(recipe.beauty, .zero)
            XCTAssertEqual([recipe.grain, recipe.fade, recipe.contrast, recipe.warmth, recipe.vignette], [0, 0, 0, 0, 0])
        }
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
