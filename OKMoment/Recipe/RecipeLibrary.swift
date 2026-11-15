import Foundation

enum RecipeLibrary {
    static func load(bundle: Bundle = .main) throws -> [CameraRecipe] {
        guard let url = bundle.url(forResource: "cameras", withExtension: "json") else {
            throw RecipeError.invalid("缺少 cameras.json")
        }
        let recipes = try decode(Data(contentsOf: url))
        // Missing or altered shipped styles must surface as a configuration error,
        // not masquerade as a successfully selected, unfiltered camera.
        let cache = bundle == ColorStyleLUTCache.resourceBundle
            ? ColorStyleLUTCache.shared : ColorStyleLUTCache(bundle: bundle)
        for recipe in recipes where ColorStyleLUTCache.handles(recipe.lutName) {
            _ = try cache.load(name: recipe.lutName!)
        }
        if recipes.contains(where: { PersonalRecipeRenderer.handles($0.lutName) }) {
            // Compile immutable spatial kernels once; actual frame dimensions
            // and quality are validated at render time, never with a fake size.
            try PersonalRecipeRenderer.prewarm()
        }
        return recipes
    }
    static func decode(_ data: Data) throws -> [CameraRecipe] {
        let recipes = try JSONDecoder().decode([CameraRecipe].self, from: data)
        guard !recipes.isEmpty, Set(recipes.map(\.id)).count == recipes.count else {
            throw RecipeError.invalid("相机列表为空或 ID 重复")
        }
        for recipe in recipes {
            let unit = [recipe.grain, recipe.fade, recipe.vignette, recipe.defaultStrength,
                        recipe.beauty.smooth, recipe.beauty.slimFace, recipe.beauty.brighten,
                        recipe.beauty.thinFace, recipe.beauty.headFrame]
            guard !recipe.id.isEmpty, !recipe.name.isEmpty,
                  unit.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
                  [recipe.contrast, recipe.warmth].allSatisfy({ $0.isFinite && (-1...1).contains($0) }) else {
                throw RecipeError.invalid("\(recipe.id) 参数超出范围")
            }
        }
        return recipes
    }
}

enum RecipeError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let reason): return "相机配置无法加载：\(reason)" }
    }
}
