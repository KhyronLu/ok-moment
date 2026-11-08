import XCTest
@testable import OKMoment

final class StorageTests: XCTestCase {
    private var temporaryRoot: URL!

    override func setUpWithError() throws {
        temporaryRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporaryRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let temporaryRoot { try FileManager.default.removeItem(at: temporaryRoot) }
    }

    func testCaptureSurvivesRelaunchAndEditsPreserveOriginalState() async throws {
        let store = try CaptureStore(root: temporaryRoot)
        let original = Data([0x01, 0x05, 0x17, 0x22])
        let saved = try await store.save(original: original, stack: stack(), recipe: recipe())
        var edited = saved
        edited.stack.recipeStrength = 0.15
        edited.stack.tweaks["warmth"] = -0.3
        // The store must reject changes to the capture-time baseline even when a caller
        // accidentally passes a mutable record carrying a changed baseline.
        edited.capturedStack = edited.stack
        edited.originalFileName = "other.img"
        try await store.update(edited)

        let reopened = try CaptureStore(root: temporaryRoot)
        let records = try await reopened.records()
        let loaded = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(loaded.id, saved.id)
        XCTAssertEqual(loaded.stack, edited.stack)
        XCTAssertEqual(loaded.capturedStack, saved.capturedStack)
        XCTAssertEqual(loaded.recipeSnapshot, saved.recipeSnapshot)
        XCTAssertEqual(loaded.originalFileName, "original.img")
        let loadedOriginal = try await reopened.original(for: loaded)
        XCTAssertEqual(loadedOriginal, original)

        var restored = loaded
        restored.stack = restored.capturedStack
        try await reopened.update(restored)
        let restoredRecords = try await reopened.records()
        XCTAssertEqual(restoredRecords.first?.stack, saved.stack)
    }

    func testCorruptRecordDoesNotHideHealthyCaptures() async throws {
        let store = try CaptureStore(root: temporaryRoot)
        let saved = try await store.save(original: Data([1]), stack: stack(), recipe: recipe())
        let damaged = temporaryRoot.appendingPathComponent("Captures/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: damaged, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: damaged.appendingPathComponent("capture.json"))

        let records = try await store.records()
        let warnings = await store.loadWarnings()
        XCTAssertEqual(records.map(\.id), [saved.id])
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.path))
    }

    @MainActor
    func testPreferencesPersistSeparatelyAndClear() throws {
        let preferences = PreferenceStore(root: temporaryRoot)
        preferences.lastRecipeID = "warm_film"
        let recipeURL = temporaryRoot.appendingPathComponent("Preferences/recipe-preference.json")
        let recipeBytes = try Data(contentsOf: recipeURL)
        let personalBeauty = BeautyParams(smooth: 0.2, slimFace: 0, brighten: 0.1)
        preferences.beauty = personalBeauty
        XCTAssertEqual(try Data(contentsOf: recipeURL), recipeBytes)

        let reopened = PreferenceStore(root: temporaryRoot)
        XCTAssertEqual(reopened.lastRecipeID, "warm_film")
        XCTAssertEqual(reopened.beauty, personalBeauty)
        XCTAssertNil(reopened.errorMessage)
        reopened.clear()
        let cleared = PreferenceStore(root: temporaryRoot)
        XCTAssertNil(cleared.lastRecipeID)
        XCTAssertNil(cleared.beauty)
        XCTAssertNil(cleared.errorMessage)
    }

    @MainActor
    func testPreferenceWriteFailureIsVisibleAndRollsBackValue() throws {
        let preferences = PreferenceStore(root: temporaryRoot)
        preferences.lastRecipeID = "nichi_magazine"
        let directory = temporaryRoot.appendingPathComponent("Preferences")
        try FileManager.default.removeItem(at: directory)
        try Data([1]).write(to: directory)
        preferences.lastRecipeID = "warm_film"
        XCTAssertEqual(preferences.lastRecipeID, "nichi_magazine")
        XCTAssertNotNil(preferences.errorMessage)
    }

    private func recipe() -> CameraRecipe {
        CameraRecipe(
            id: "nichi_magazine", name: "日杂", lutName: nil,
            grain: 0.08, fade: 0.15, contrast: -0.1, warmth: 0.25, vignette: 0.1,
            beauty: BeautyParams(smooth: 0.15, slimFace: 0, brighten: 0), defaultStrength: 0.65
        )
    }

    private func stack() -> EditStack {
        EditStack(
            recipeId: "nichi_magazine", recipeStrength: 0.65,
            beauty: BeautyParams(smooth: 0.15, slimFace: 0, brighten: 0), tweaks: [:]
        )
    }
}
