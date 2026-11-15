import Foundation

/// Touches use UIKit's top-left origin. Device points of interest use 0...1 in
/// the unrotated picture (AVCaptureVideoPreviewLayer.h), independently of output
/// rotation. This only maps a point; it never transforms preview/image pixels.
enum FocusExposureGeometry {
    static func devicePoint(at point: CGPoint, previewSize: CGSize, bufferSize: CGSize,
                            connectionAngle: CGFloat, mirrored: Bool = false) -> CGPoint? {
        guard point.x.isFinite, point.y.isFinite,
              previewSize.width.isFinite, previewSize.height.isFinite,
              bufferSize.width.isFinite, bufferSize.height.isFinite,
              previewSize.width > 0, previewSize.height > 0,
              bufferSize.width > 0, bufferSize.height > 0,
              point.x >= 0, point.x <= previewSize.width,
              point.y >= 0, point.y <= previewSize.height,
              connectionAngle.isFinite else { return nil }

        // Buffer dimensions already include the connection's rotation. Undo the
        // centered aspect-fill crop before undoing that rotation in point space.
        let scale = max(previewSize.width / bufferSize.width, previewSize.height / bufferSize.height)
        let width = bufferSize.width * scale, height = bufferSize.height * scale
        guard scale.isFinite, scale > 0, width.isFinite, height.isFinite,
              width > 0, height > 0 else { return nil }
        let displayX = (point.x + (width - previewSize.width) / 2) / width
        let u = mirrored ? 1 - displayX : displayX
        let v = (point.y + (height - previewSize.height) / 2) / height
        let angle = (connectionAngle.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360)
        let quarterTurns = (angle / 90).rounded()
        // Do not approximate arbitrary-angle output/cropping as a quarter turn.
        guard abs(angle - quarterTurns * 90) < 0.000001 else { return nil }
        let sensor: CGPoint
        switch Int(quarterTurns) % 4 {
        case 0: sensor = CGPoint(x: u, y: v)
        case 1: sensor = CGPoint(x: v, y: 1 - u)
        case 2: sensor = CGPoint(x: 1 - u, y: 1 - v)
        default: sensor = CGPoint(x: 1 - v, y: u)
        }
        return CGPoint(x: min(1, max(0, sensor.x)), y: min(1, max(0, sensor.y)))
    }

    static func exposureBias(_ value: Float, minimum: Float, maximum: Float) -> Float? {
        guard value.isFinite, minimum.isFinite, maximum.isFinite, minimum <= maximum else { return nil }
        return min(maximum, max(minimum, value))
    }
}
