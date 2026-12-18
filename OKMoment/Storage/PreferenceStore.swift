import Combine
import Foundation

/// A nil beauty override means "use this recipe's beauty defaults".
/// slimFace is persisted for future compatibility; V0 performs no face deformation.
@MainActor
final class PreferenceStore: ObservableObject {
    @Published var lastRecipeID: String? {
        didSet {
            guard !restoring else { return }
            do {
                try write(RecipePreference(lastRecipeID: lastRecipeID), name: "recipe-preference.json")
            } catch {
                restoring = true
                lastRecipeID = oldValue
                restoring = false
                errorMessage = "相机偏好未能保存：\(error.localizedDescription)"
            }
        }
    }
    @Published var beauty: BeautyParams? {
        didSet {
            guard !restoring else { return }
            do {
                try write(BeautyPreference(beauty: beauty), name: "beauty-preference.json")
            } catch {
                restoring = true
                beauty = oldValue
                restoring = false
                errorMessage = "美颜偏好未能保存：\(error.localizedDescription)"
            }
        }
    }
    @Published private(set) var errorMessage: String?

    private var grades: [String: FilmGrade] = [:]
    private var root: URL?
    private var restoring = false
    private let encoder = JSONEncoder()

    init(root: URL? = nil) {
        lastRecipeID = nil
        beauty = nil
        do {
            let base = try root ?? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("OKMoment", isDirectory: true)
            let folder = base.appendingPathComponent("Preferences", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.root = folder
            var errors: [String] = []
            do {
                lastRecipeID = try read(RecipePreference.self, name: "recipe-preference.json")?.lastRecipeID
            } catch { errors.append("相机偏好读取失败：\(error.localizedDescription)") }
            do {
                beauty = try read(BeautyPreference.self, name: "beauty-preference.json")?.beauty
            } catch { errors.append("美颜偏好读取失败：\(error.localizedDescription)") }
            do { grades = try read([String: FilmGrade].self, name: "film-grades-v1.json") ?? [:] }
            catch { errors.append("胶片记忆读取失败：\(error.localizedDescription)") }
            errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        } catch {
            errorMessage = "无法打开本地偏好目录：\(error.localizedDescription)"
        }
    }

    func liveStack(_ recipe: CameraRecipe, beauty: BeautyParams) -> EditStack {
        var result = EditStack(recipeId: recipe.id, recipeStrength: recipe.defaultStrength, beauty: beauty)
        if let grade = grades[recipe.id], grade.lutName == recipe.lutName {
            result.recipeStrength = min(1, max(0, grade.strength))
            result.tweaks = FilmGrade.validated(grade.tweaks)
        }
        return result
    }

    @discardableResult
    func remember(_ stack: EditStack?, for recipe: CameraRecipe) -> Bool {
        guard stack == nil || stack?.recipeId == recipe.id else { return false }
        var next = grades
        next[recipe.id] = stack.map { FilmGrade(lutName: recipe.lutName, strength: $0.recipeStrength,
                                              tweaks: FilmGrade.validated($0.tweaks)) }
        return saveGrades(next)
    }

    private func saveGrades(_ next: [String: FilmGrade]) -> Bool {
        do {
            try write(next, name: "film-grades-v1.json")
            grades = next
            return true
        } catch {
            errorMessage = "胶片记忆未能保存：\(error.localizedDescription)"
            return false
        }
    }

    func clear() {
        // Keep each memory value in sync with its own file even if only one write succeeds.
        errorMessage = nil
        _ = saveGrades([:])
        lastRecipeID = nil
        beauty = nil
    }

    func dismissError() { errorMessage = nil }

    private func write<T: Encodable>(_ value: T, name: String) throws {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        try encoder.encode(value).write(to: root.appendingPathComponent(name), options: .atomic)
    }

    private func read<T: Decodable>(_ type: T.Type, name: String) throws -> T? {
        guard let root else { throw CocoaError(.fileNoSuchFile) }
        let url = root.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}

private struct FilmGrade: Codable {
    let lutName: String?
    let strength: Float
    let tweaks: [String: Float]

    static func validated(_ tweaks: [String: Float]) -> [String: Float] {
        let allowed = Set(FilmFinish.styleKeys + PajiAdjustment.allCases.map { "paji13." + $0.rawValue })
        return tweaks.filter { key, value in
            allowed.contains(key) && value.isFinite && value <= 1 && value >= (key == "warmth" ? -1 : 0)
        }
    }
}

private struct RecipePreference: Codable {
    let lastRecipeID: String?
}

private struct BeautyPreference: Codable {
    let beauty: BeautyParams?
}
