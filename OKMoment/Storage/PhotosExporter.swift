import Foundation
import Photos

enum PhotosExporter {
    /// Saving requires only add access; the app never reads the user's photo library.
    static func save(_ data: Data, format: PhotoExportFormat = .jpeg, pairedMovie: URL? = nil) async throws {
        guard !data.isEmpty else { throw PhotosExportError.emptyImage }
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard status == .authorized || status == .limited else {
            throw PhotosExportError.permissionDenied
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.uniformTypeIdentifier = format.uniformTypeIdentifier
                let filename = "OKMoment-\(UUID().uuidString)"
                options.originalFilename = "\(filename).\(format.fileExtension)"
                request.addResource(with: .photo, data: data, options: options)
                if let pairedMovie {
                    let movieOptions = PHAssetResourceCreationOptions()
                    movieOptions.originalFilename = "\(filename).mov"
                    request.addResource(with: .pairedVideo, fileURL: pairedMovie, options: movieOptions)
                }
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: PhotosExportError.saveFailed)
                }
            }
        }
    }
}

enum PhotosExportError: LocalizedError {
    case emptyImage
    case permissionDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .emptyImage: "成片数据为空，无法导出。"
        case .permissionDenied: "照片已保存在 App 内。请到系统设置允许 OK Moment 添加照片，再从本卷导出。"
        case .saveFailed: "未能写入系统相册。原图与参数仍保存在 App 内，请稍后重试导出。"
        }
    }
}
