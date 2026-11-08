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
        try ImagePipeline.shared.jpegData(source: data, recipe: recipe, stack: stack)
    }
}
