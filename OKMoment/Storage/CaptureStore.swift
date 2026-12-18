import Foundation

/// Each capture is committed as one directory. The original bytes and recipe snapshot
/// never change; editing replaces only the parameter stack in capture.json.
actor CaptureStore {
    private let root: URL
    private let files = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var warnings: [String] = []

    init(root: URL? = nil) throws {
        let base = try root ?? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("OKMoment", isDirectory: true)
        self.root = base.appendingPathComponent("Captures", isDirectory: true)
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try files.createDirectory(at: self.root, withIntermediateDirectories: true)
    }

    func records() throws -> [CaptureRecord] {
        warnings.removeAll()
        let folders = try files.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        )
        var result: [CaptureRecord] = []
        for folder in folders {
            guard UUID(uuidString: folder.lastPathComponent) != nil else { continue }
            do {
                let record = try readRecord(in: folder)
                guard folder.lastPathComponent == record.id.uuidString,
                      record.originalFileName == "original.img",
                      files.fileExists(atPath: folder.appendingPathComponent(record.originalFileName).path)
                else { throw CaptureStoreError.invalidRecord }
                result.append(record)
            } catch {
                warnings.append("有一条拍摄记录无法读取，已保留原文件：\(folder.lastPathComponent)。\(error.localizedDescription)")
            }
        }
        return result.sorted { $0.createdAt > $1.createdAt }
    }

    func loadWarnings() -> [String] { warnings }

    func save(original: Data, stack: EditStack, recipe: CameraRecipe,
              movie: URL? = nil, queueExport: Bool = false) throws -> CaptureRecord {
        guard !original.isEmpty else { throw CaptureStoreError.emptyOriginal }
        let record = CaptureRecord(
            id: UUID(), originalFileName: "original.img", stack: stack, createdAt: Date(),
            capturedStack: stack, recipeSnapshot: recipe, pairedMovieName: movie == nil ? nil : "original.mov"
        )
        let staging = root.appendingPathComponent(".pending-\(record.id.uuidString)", isDirectory: true)
        let destination = directory(for: record.id)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            // .img deliberately preserves AVFoundation's original JPEG / HEIF bytes.
            try original.write(to: staging.appendingPathComponent(record.originalFileName), options: .atomic)
            if let movie {
                guard (try movie.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
                    throw CaptureStoreError.missingMovie
                }
                try files.copyItem(at: movie, to: staging.appendingPathComponent("original.mov"))
            }
            if queueExport {
                try encoder.encode(ExportJob(record: record, format: .jpeg, live: record.isLive))
                    .write(to: staging.appendingPathComponent("export.json"), options: .atomic)
            }
            try encoder.encode(record).write(to: staging.appendingPathComponent("capture.json"), options: .atomic)
            try files.moveItem(at: staging, to: destination)
            return record
        } catch {
            try? files.removeItem(at: staging)
            throw error
        }
    }

    func update(_ record: CaptureRecord) throws {
        let folder = directory(for: record.id)
        var persisted = try readRecord(in: folder)
        guard persisted.id == record.id else { throw CaptureStoreError.invalidRecord }
        persisted.stack = record.stack
        try encoder.encode(persisted).write(to: folder.appendingPathComponent("capture.json"), options: .atomic)
    }

    /// Deletes only this App-owned capture directory. Photos exports and preferences
    /// are separate resources and are deliberately not touched.
    func delete(id: UUID) throws {
        let folder = directory(for: id)
        guard files.fileExists(atPath: folder.path) else { return }
        try files.removeItem(at: folder)
    }

    func original(for record: CaptureRecord) throws -> Data {
        let folder = directory(for: record.id)
        let persisted = try readRecord(in: folder)
        guard persisted.id == record.id, persisted.originalFileName == "original.img" else {
            throw CaptureStoreError.invalidRecord
        }
        return try Data(contentsOf: folder.appendingPathComponent(persisted.originalFileName), options: .mappedIfSafe)
    }

    func movie(for record: CaptureRecord) throws -> URL {
        let url = directory(for: record.id).appendingPathComponent("original.mov")
        guard record.isLive, files.fileExists(atPath: url.path) else { throw CaptureStoreError.missingMovie }
        return url
    }

    func exportJobs(for records: [CaptureRecord]) -> [ExportJob] {
        records.compactMap { record in
            do { return try exportJob(for: record.id) }
            catch { warnings.append("有一项导出任务无法恢复，可在本卷重新导出。"); return nil }
        }
    }

    func exportJob(for id: UUID) throws -> ExportJob? {
        let url = directory(for: id).appendingPathComponent("export.json")
        guard files.fileExists(atPath: url.path) else { return nil }
        let job = try decoder.decode(ExportJob.self, from: Data(contentsOf: url))
        guard job.id == id else { throw CaptureStoreError.invalidRecord }
        return job
    }

    func setExport(_ job: ExportJob) throws {
        let url = directory(for: job.id).appendingPathComponent("export.json")
        try encoder.encode(job).write(to: url, options: .atomic)
    }

    func finishExport(_ id: UUID) throws {
        let url = directory(for: id).appendingPathComponent("export.json")
        if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
    }

    private func directory(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func readRecord(in folder: URL) throws -> CaptureRecord {
        try decoder.decode(CaptureRecord.self, from: Data(contentsOf: folder.appendingPathComponent("capture.json")))
    }
}

struct ExportJob: Codable, Equatable {
    enum Phase: String, Codable { case queued, writing, retry }
    let id: UUID
    let stack: EditStack
    let format: PhotoExportFormat
    let live: Bool
    let proof: FilmProof?
    var phase: Phase = .queued
    init(record: CaptureRecord, format: PhotoExportFormat, live: Bool, proof: FilmProof? = nil) {
        id = record.id
        self.proof = proof
        stack = proof?.stack(from: record.stack) ?? record.stack
        self.format = format
        self.live = live
    }
}

enum CaptureStoreError: LocalizedError {
    case missingMovie
    case emptyOriginal
    case invalidRecord

    var errorDescription: String? {
        switch self {
        case .missingMovie: "实况短片不可用，仍可导出静态照片。"
        case .emptyOriginal: "没有收到照片数据，请重新拍摄。"
        case .invalidRecord: "拍摄记录或原图不完整。"
        }
    }
}
