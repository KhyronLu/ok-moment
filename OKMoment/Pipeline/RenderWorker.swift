import UIKit

/// Serial work away from the main actor; the live renderer has its own Metal command queue.
actor RenderWorker {
    static let shared = RenderWorker()
    func preview(_ data: Data, recipe: CameraRecipe, stack: EditStack, maxDimension: CGFloat = 1400) throws -> UIImage {
        try Task.checkCancellation()
        let image = try ImagePipeline.shared.preview(source: data, recipe: recipe, stack: stack, maxDimension: maxDimension)
        try Task.checkCancellation()
        return image
    }
    func jpeg(_ data: Data, recipe: CameraRecipe, stack: EditStack) throws -> Data {
        try encoded(data, recipe: recipe, stack: stack, format: .jpeg)
    }
    func encoded(_ data: Data, recipe: CameraRecipe, stack: EditStack,
                 format: PhotoExportFormat = .jpeg) throws -> Data {
        try Task.checkCancellation()
        let output = try ImagePipeline.shared.encodedData(source: data, recipe: recipe, stack: stack, format: format)
        try Task.checkCancellation()
        return output
    }
}
