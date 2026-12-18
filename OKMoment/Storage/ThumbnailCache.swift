import CryptoKit
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Content-addressed thumbnail key & local cache for the camera roll.
/// Keyed by record ID + canonical recipe/stack digest so non-destructive edits
/// automatically invalidate stale thumbnails without rewriting original captures.
enum ThumbnailCacheKey {
    static func digest(recordID: UUID, recipe: CameraRecipe, stack: EditStack, maxDimension: Int) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        struct Payload: Encodable {
            let id: UUID
            let recipe: CameraRecipe
            let stack: EditStack
            let maxDimension: Int
        }
        let data = (try? encoder.encode(Payload(id: recordID, recipe: recipe, stack: stack, maxDimension: maxDimension)))
            ?? Data(recordID.uuidString.utf8)
        let hash = SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
        return "\(recordID.uuidString)-\(hash)"
    }
}

#if canImport(UIKit)
actor ThumbnailCache {
    static let shared = ThumbnailCache()

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL?

    init(directory: URL? = nil) {
        memory.countLimit = 180
        if let directory {
            self.directory = directory
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } else if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let folder = caches.appendingPathComponent("OKMomentThumbnails", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            self.directory = folder
        } else {
            self.directory = nil
        }
    }

    func thumbnail(for record: CaptureRecord, store: CaptureStore, maxDimension: Int = 360) async throws -> UIImage {
        let key = ThumbnailCacheKey.digest(recordID: record.id, recipe: record.recipeSnapshot,
                                           stack: record.stack, maxDimension: maxDimension)
        if let cached = memory.object(forKey: key as NSString) {
            return cached
        }
        if let url = fileURL(for: key), let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            memory.setObject(image, forKey: key as NSString)
            return image
        }
        let sourceData: Data
        if record.isLive, let keySeconds = LivePhotoKeyFrame.time(in: record.stack),
           let movieURL = try? await store.movie(for: record),
           let frameData = try? await LivePhotoRenderer.extractFrameJPEG(from: movieURL, at: keySeconds) {
            sourceData = frameData
        } else {
            sourceData = try await store.original(for: record)
        }
        try Task.checkCancellation()
        let rendered = try await RenderWorker.shared.preview(sourceData, recipe: record.recipeSnapshot,
                                                             stack: record.stack, maxDimension: CGFloat(maxDimension))
        try Task.checkCancellation()
        storeImage(rendered, key: key, recordID: record.id)
        return rendered
    }

    func remove(for recordID: UUID) {
        guard let directory,
              let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        let prefix = recordID.uuidString + "-"
        for url in entries where url.lastPathComponent.hasPrefix(prefix) {
            memory.removeObject(forKey: url.deletingPathExtension().lastPathComponent as NSString)
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func fileURL(for key: String) -> URL? {
        directory?.appendingPathComponent("\(key).jpg")
    }

    private func storeImage(_ image: UIImage, key: String, recordID: UUID) {
        memory.setObject(image, forKey: key as NSString)
        guard let directory else { return }
        let prefix = recordID.uuidString + "-"
        let keepName = "\(key).jpg"
        // Clean obsolete stack hashes for the same capture so edits don't accumulate stale files.
        if let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for url in entries where url.lastPathComponent.hasPrefix(prefix) && url.lastPathComponent != keepName {
                try? FileManager.default.removeItem(at: url)
            }
        }
        if let data = image.jpegData(compressionQuality: 0.86) {
            try? data.write(to: directory.appendingPathComponent(keepName), options: .atomic)
        }
    }
}
#endif
