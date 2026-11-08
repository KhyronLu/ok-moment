import XCTest
#if canImport(UIKit)
import UIKit
#endif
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

    func testDeletingLastCaptureRemovesOriginalAndCannotBeRevivedByAnOldUpdate() async throws {
        let store = try CaptureStore(root: temporaryRoot)
        let saved = try await store.save(original: Data([1, 2, 3]), stack: stack(), recipe: recipe())
        let folder = temporaryRoot.appendingPathComponent("Captures/\(saved.id.uuidString)")
        try await store.delete(id: saved.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        let reopened = try CaptureStore(root: temporaryRoot)
        let records = try await reopened.records()
        XCTAssertTrue(records.isEmpty)

        do {
            try await store.update(saved)
            XCTFail("An obsolete render task must not recreate a deleted capture")
        } catch {
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        }
        do {
            _ = try await reopened.original(for: saved)
            XCTFail("A deleted original must no longer be readable")
        } catch { /* Expected: both original and JSON are gone. */ }
        let afterObsoleteUpdate = try await reopened.records()
        XCTAssertTrue(afterObsoleteUpdate.isEmpty)
    }

    @MainActor
    func testDeletingOneCapturePreservesOtherOriginalSnapshotsAndPreferences() async throws {
        let store = try CaptureStore(root: temporaryRoot)
        let removed = try await store.save(original: Data([1]), stack: stack(), recipe: recipe())
        let retainedBytes = Data([3, 5, 8, 13])
        let retained = try await store.save(original: retainedBytes, stack: stack(), recipe: recipe())
        let preferences = PreferenceStore(root: temporaryRoot)
        preferences.lastRecipeID = "warm_film"
        preferences.beauty = BeautyParams(smooth: 0.2, slimFace: 0, brighten: 0.1)
        let preferencesFolder = temporaryRoot.appendingPathComponent("Preferences")
        let recipeBytes = try Data(contentsOf: preferencesFolder.appendingPathComponent("recipe-preference.json"))
        let beautyBytes = try Data(contentsOf: preferencesFolder.appendingPathComponent("beauty-preference.json"))

        try await store.delete(id: removed.id)
        let reopened = try CaptureStore(root: temporaryRoot)
        let records = try await reopened.records()
        XCTAssertEqual(records.map(\.id), [retained.id])
        let loaded = try XCTUnwrap(records.first)
        XCTAssertEqual(loaded.stack, retained.stack)
        XCTAssertEqual(loaded.capturedStack, retained.capturedStack)
        XCTAssertEqual(loaded.recipeSnapshot, retained.recipeSnapshot)
        let original = try await reopened.original(for: loaded)
        XCTAssertEqual(original, retainedBytes)
        XCTAssertEqual(try Data(contentsOf: preferencesFolder.appendingPathComponent("recipe-preference.json")), recipeBytes)
        XCTAssertEqual(try Data(contentsOf: preferencesFolder.appendingPathComponent("beauty-preference.json")), beautyBytes)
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

    #if canImport(UIKit)
    @MainActor
    func testReviewDeletingDuringRapidEditsDrainsTasksAndBecomesTerminal() async throws {
        let store = try CaptureStore(root: temporaryRoot)
        let saved = try await store.save(original: reviewOriginalPNG(), stack: stack(), recipe: recipe())
        var changes: [CaptureRecord] = []
        let model = ReviewModel(record: saved, store: store) { changes.append($0) }
        await model.load()
        XCTAssertNil(model.errorMessage)
        for index in 1...12 {
            model.setStrength(Float(index) / 15)
            model.setTweak("warmth", Float(index) / 20)
            // Let successive tasks begin before cancelling them with the next edit.
            await Task.yield()
        }

        let didDelete = await model.delete()
        XCTAssertTrue(didDelete)
        XCTAssertFalse(model.deleting)
        XCTAssertFalse(model.rendering)
        XCTAssertNil(model.image)
        let afterDelete = try await store.records()
        XCTAssertTrue(afterDelete.isEmpty)

        let terminalStack = model.record.stack
        let callbackCount = changes.count
        model.setStrength(0.99)
        model.setTweak("grain", 0.9)
        model.restore()
        await model.load()
        let didFlushAfterDelete = await model.flush()
        await model.export()
        // Exceed the render debounce to expose any task incorrectly left running.
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(didFlushAfterDelete)
        XCTAssertEqual(model.record.stack, terminalStack)
        XCTAssertEqual(changes.count, callbackCount)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.image)
        XCTAssertFalse(model.rendering)
        XCTAssertFalse(model.exporting)
        let reopened = try CaptureStore(root: temporaryRoot)
        let afterTerminalActions = try await reopened.records()
        XCTAssertTrue(afterTerminalActions.isEmpty)
    }

    @MainActor
    func testReviewFlushAfterRapidEditsPersistsLatestStackWithoutLateOverwrite() async throws {
        let store = try CaptureStore(root: temporaryRoot)
        let original = reviewOriginalPNG()
        let saved = try await store.save(original: original, stack: stack(), recipe: recipe())
        var changes: [CaptureRecord] = []
        let model = ReviewModel(record: saved, store: store) { changes.append($0) }
        await model.load()
        for index in 1...12 {
            model.setStrength(Float(index) / 15)
            model.setTweak("warmth", Float(index) / 20)
            model.setTweak("fade", Float(index) / 30)
            await Task.yield()
        }
        let expected = model.record.stack
        let didFlush = await model.flush()
        XCTAssertTrue(didFlush)
        XCTAssertEqual(changes.last?.stack, expected)
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.rendering)
        // A cancelled predecessor must not overwrite the flushed stack afterward.
        try await Task.sleep(for: .milliseconds(150))
        let reopened = try CaptureStore(root: temporaryRoot)
        let records = try await reopened.records()
        let loaded = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(loaded.stack, expected)
        XCTAssertEqual(loaded.capturedStack, saved.capturedStack)
        XCTAssertEqual(loaded.recipeSnapshot, saved.recipeSnapshot)
        let loadedOriginal = try await reopened.original(for: loaded)
        XCTAssertEqual(loadedOriginal, original)
        XCTAssertEqual(changes.last?.stack, expected)
    }

    @MainActor
    private func reviewOriginalPNG() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 12), format: format).pngData { context in
            UIColor(red: 0.7, green: 0.25, blue: 0.15, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 12))
            UIColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 6, width: 8, height: 6))
        }
    }
    #endif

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
