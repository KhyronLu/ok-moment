#if canImport(UIKit)
import UIKit
import XCTest
@testable import OKMoment

/// Model transactions use the real atomic CaptureStore. Only image rendering,
/// measurement and the Photos boundary are injected; their pixels have separate tests.
@MainActor
final class AutoAdjustmentRollTests: XCTestCase {
    func testAnalysisIsReadOnlyApplyPreservesCaptureAndUndoRestoresMissingKeys() async throws {
        let fixture = try await fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        var changes: [CaptureRecord] = []
        let model = CameraRollPhotoModel(record: fixture.record, store: fixture.store,
            changed: { changes.append($0) }, operations: operations(store: fixture.store))
        await model.load()
        await model.analyze()
        XCTAssertNotNil(model.proposal)
        XCTAssertFalse(model.canUndo)
        var saved = try await fixture.store.records()
        XCTAssertEqual(saved, [fixture.record], "Analysis alone must never write")
        XCTAssertTrue(changes.isEmpty)

        let applied = await model.applyAdjustment()
        XCTAssertTrue(applied)
        XCTAssertNotEqual(model.record.stack, fixture.record.stack)
        XCTAssertTrue(model.canUndo)
        XCTAssertNil(model.proposal)
        XCTAssertEqual(changes, [model.record])
        saved = try await fixture.store.records()
        XCTAssertEqual(saved, [model.record])
        XCTAssertEqual(model.record.capturedStack, fixture.record.capturedStack)
        XCTAssertEqual(model.record.recipeSnapshot, fixture.record.recipeSnapshot)
        XCTAssertEqual(model.record.originalFileName, fixture.record.originalFileName)
        let original = try await fixture.store.original(for: model.record)
        XCTAssertEqual(original, fixture.original)
        XCTAssertEqual(model.record.stack.recipeId, fixture.record.stack.recipeId)
        XCTAssertEqual(model.record.stack.recipeStrength, fixture.record.stack.recipeStrength)
        XCTAssertEqual(model.record.stack.beauty, fixture.record.stack.beauty)
        XCTAssertEqual(model.record.stack.tweaks.filter { !$0.key.hasPrefix("paji13.") },
                       fixture.record.stack.tweaks.filter { !$0.key.hasPrefix("paji13.") })

        let undone = await model.undoAdjustment()
        XCTAssertTrue(undone)
        XCTAssertEqual(model.record, fixture.record)
        XCTAssertNil(model.record.stack.tweaks["paji13.exposure"], "Undo must restore absent keys, not a synthetic neutral")
        XCTAssertFalse(model.canUndo)
        let secondUndo = await model.undoAdjustment()
        XCTAssertFalse(secondUndo)
        XCTAssertEqual(changes.count, 2)
        saved = try await fixture.store.records()
        XCTAssertEqual(saved, [fixture.record])
    }

    func testFailedApplyAndUndoPreserveStateForRetryAndRespectPendingExport() async throws {
        let fixture = try await fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let writes = WriteProbe()
        var allowed = false
        var ops = operations(store: fixture.store)
        ops.write = { record in
            try await writes.attempt()
            try await fixture.store.update(record)
        }
        let model = CameraRollPhotoModel(record: fixture.record, store: fixture.store,
                                         canMutate: { allowed }, operations: ops)
        await model.load(); await model.analyze()
        let proposal = try XCTUnwrap(model.proposal)
        let blocked = await model.applyAdjustment()
        XCTAssertFalse(blocked)
        var count = await writes.count
        XCTAssertEqual(count, 0)
        XCTAssertEqual(model.proposal, proposal)
        allowed = true
        await writes.failNext()
        let failed = await model.applyAdjustment()
        XCTAssertFalse(failed)
        XCTAssertEqual(model.record, fixture.record)
        XCTAssertEqual(model.proposal, proposal)
        XCTAssertFalse(model.canUndo)
        var saved = try await fixture.store.records()
        XCTAssertEqual(saved, [fixture.record])
        let retry = await model.applyAdjustment()
        XCTAssertTrue(retry)
        let applied = model.record

        allowed = false
        let blockedUndo = await model.undoAdjustment()
        XCTAssertFalse(blockedUndo)
        XCTAssertTrue(model.canUndo)
        allowed = true
        await writes.failNext()
        let failedUndo = await model.undoAdjustment()
        XCTAssertFalse(failedUndo)
        XCTAssertEqual(model.record, applied)
        XCTAssertTrue(model.canUndo)
        saved = try await fixture.store.records()
        XCTAssertEqual(saved, [applied])
        let retriedUndo = await model.undoAdjustment()
        XCTAssertTrue(retriedUndo)
        count = await writes.count
        XCTAssertEqual(count, 4)
        XCTAssertEqual(model.record, fixture.record)
    }

    func testExportUsesAcceptedCurrentStackAndDecliningDoesNotWrite() async throws {
        let fixture = try await fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let export = ExportProbe()
        var ops = operations(store: fixture.store)
        ops.encode = { data, recipe, stack, format in
            await export.encoded(data: data, recipe: recipe, stack: stack, format: format)
            return Data([9, 8, 7])
        }
        ops.savePhoto = { data, format in await export.saved(data: data, format: format) }
        let model = CameraRollPhotoModel(record: fixture.record, store: fixture.store, operations: ops)
        await model.load(); await model.analyze()
        model.dismissAdjustment()
        XCTAssertNil(model.proposal)
        let declined = try await fixture.store.records()
        XCTAssertEqual(declined, [fixture.record])
        await model.analyze()
        let applied = await model.applyAdjustment()
        XCTAssertTrue(applied)
        await model.export(.heif)
        let call = await export.encoding
        XCTAssertEqual(call?.data, fixture.original)
        XCTAssertEqual(call?.recipe, fixture.record.recipeSnapshot)
        XCTAssertEqual(call?.stack, model.record.stack)
        XCTAssertEqual(call?.format, .heif)
        let output = await export.output
        XCTAssertEqual(output?.data, Data([9, 8, 7]))
        XCTAssertEqual(output?.format, .heif)
    }

    func testLateAnalysisCannotPublishAfterDisableCloseOrDelete() async throws {
        for action in ["disable", "close", "delete"] {
            let fixture = try await fixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let gate = AsyncGate()
            let entered = expectation(description: "analysis entered: \(action)")
            let statistics = try darkStatistics()
            var ops = operations(store: fixture.store)
            ops.analyze = { _, _, _ in
                entered.fulfill()
                await gate.wait() // Deliberately ignore cancellation until released.
                return (statistics, statistics)
            }
            let model = CameraRollPhotoModel(record: fixture.record, store: fixture.store, operations: ops)
            await model.load()
            let pending = Task { await model.analyze() }
            await fulfillment(of: [entered], timeout: 2)
            XCTAssertTrue(model.analyzing)
            XCTAssertFalse(model.busy, "Analysis must not prevent leaving or deleting")
            switch action {
            case "disable": model.setAutomaticAdjustmentEnabled(false)
            case "close": model.close()
            default:
                let deleted = await model.delete()
                XCTAssertTrue(deleted)
            }
            await gate.release()
            await pending.value
            XCTAssertNil(model.proposal)
            XCTAssertFalse(model.analyzing)
            let applied = await model.applyAdjustment()
            XCTAssertFalse(applied)
            await model.analyze() // Terminal/disabled requests must not re-enter the gate.
            let saved = try await fixture.store.records()
            XCTAssertEqual(saved, action == "delete" ? [] : [fixture.record])
            if action != "disable" { XCTAssertNil(model.image) }
        }
    }

    func testAtomicSaveExcludesOtherActionsAndClosingCannotPublishLatePreview() async throws {
        let fixture = try await fixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let gate = AsyncGate()
        let entered = expectation(description: "atomic write entered")
        let export = ExportProbe()
        var changes: [CaptureRecord] = []
        var ops = operations(store: fixture.store)
        ops.write = { record in
            entered.fulfill()
            await gate.wait()
            try await fixture.store.update(record)
        }
        ops.encode = { data, recipe, stack, format in
            await export.encoded(data: data, recipe: recipe, stack: stack, format: format)
            return data
        }
        let model = CameraRollPhotoModel(record: fixture.record, store: fixture.store,
            changed: { changes.append($0) }, operations: ops)
        await model.load(); await model.analyze()
        let pending = Task { await model.applyAdjustment() }
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertTrue(model.saving)
        let deleted = await model.delete()
        let undone = await model.undoAdjustment()
        XCTAssertFalse(deleted)
        XCTAssertFalse(undone)
        await model.export(.jpeg)
        let encoding = await export.encoding
        XCTAssertNil(encoding)
        XCTAssertTrue(changes.isEmpty)
        model.close()
        await gate.release()
        let succeeded = await pending.value
        XCTAssertTrue(succeeded, "An already accepted atomic save completes, even after forced dismissal")
        XCTAssertEqual(changes.count, 1)
        let saved = try await fixture.store.records()
        XCTAssertEqual(saved, changes)
        XCTAssertNil(model.image)
        XCTAssertNil(model.proposal)
        await model.load()
        XCTAssertNil(model.image)
    }

    private struct Fixture {
        let root: URL
        let store: CaptureStore
        let record: CaptureRecord
        let original = Data([1, 2, 3, 5, 8])
    }
    private func fixture() async throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try CaptureStore(root: root)
        let recipe = CameraRecipe.neutral
        let stack = EditStack(recipeId: recipe.id, recipeStrength: 0.63,
            beauty: BeautyParams(smooth: 0.1, slimFace: 0.2, brighten: 0.03),
            tweaks: ["cropAspect": 0.75, "grain": 0.08, "warmth": -0.1,
                     "paji13.sharpness": 0.08])
        let created = try await store.save(original: Data([1, 2, 3, 5, 8]), stack: stack, recipe: recipe)
        // The roll opens persisted records. CaptureStore's existing ISO8601 JSON
        // uses whole seconds, while save() returns the original subsecond Date.
        // Read the actual baseline instead of weakening record equality checks.
        let persisted = try await store.records()
        let record = try XCTUnwrap(persisted.first { $0.id == created.id })
        return Fixture(root: root, store: store, record: record)
    }
    private func darkStatistics() throws -> EnvironmentStatistics {
        let rgba: [UInt8] = (0..<(32 * 32)).flatMap { _ -> [UInt8] in [30, 30, 30, 255] }
        return try XCTUnwrap(EnvironmentStatistics.measure(rgba: rgba, width: 32, height: 32, rowBytes: 128))
    }
    private func operations(store: CaptureStore) -> CameraRollPhotoModel.Operations {
        CameraRollPhotoModel.Operations(
            analyze: { _, _, _ in
                let rgba: [UInt8] = (0..<(32 * 32)).flatMap { _ -> [UInt8] in [30, 30, 30, 255] }
                let stats = try XCTUnwrap(EnvironmentStatistics.measure(rgba: rgba, width: 32, height: 32, rowBytes: 128))
                return (stats, stats)
            }, write: { try await store.update($0) }, preview: { _, _, _ in UIImage() },
            encode: { data, _, _, _ in data }, savePhoto: { _, _ in })
    }
}

private actor AsyncGate {
    private var open = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        if open { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func release() { open = true; continuation?.resume(); continuation = nil }
}
private actor WriteProbe {
    private(set) var count = 0
    private var shouldFail = false
    func failNext() { shouldFail = true }
    func attempt() throws {
        count += 1
        if shouldFail { shouldFail = false; throw CocoaError(.fileWriteNoPermission) }
    }
}
private actor ExportProbe {
    struct Encoding { let data: Data; let recipe: CameraRecipe; let stack: EditStack; let format: PhotoExportFormat }
    struct Output { let data: Data; let format: PhotoExportFormat }
    private(set) var encoding: Encoding?
    private(set) var output: Output?
    func encoded(data: Data, recipe: CameraRecipe, stack: EditStack, format: PhotoExportFormat) {
        encoding = Encoding(data: data, recipe: recipe, stack: stack, format: format)
    }
    func saved(data: Data, format: PhotoExportFormat) { output = Output(data: data, format: format) }
}
#endif
