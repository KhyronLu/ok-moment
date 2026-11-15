import Foundation

/// Consumer-facing calibration around the recovered operator. Its native
/// geometry stays unchanged; new capture versions can preserve chin curvature.
enum FaceShapeSafety {
    static func limitingChinSharpening(_ mesh: PajiThinFaceGeometry.Mesh,
                                      maximumReductionDegrees: Float = 5) -> PajiThinFaceGeometry.Mesh {
        guard maximumReductionDegrees.isFinite, maximumReductionDegrees >= 0,
              mesh.sourceContour.count == 33, mesh.targetContour.count == 33 else { return identity(mesh) }
        let spans = [1, 2, 3, 4]
        let source = mesh.sourceContour, target = mesh.targetContour
        let constraints = spans.compactMap { span in angle(source, span: span).map { (span, $0) } }
        // A collapsed far-side point must not toggle the entire operator. Use
        // the remaining meaningful chin spans; reject wholly degenerate input.
        guard constraints.count >= 2 else { return identity(mesh) }
        func acceptable(_ fraction: Float) -> Bool {
            let contour = zip(source, target).map { $0 + ($1-$0)*fraction }
            return constraints.allSatisfy { span, original in
                guard let current = angle(contour, span: span) else { return false }
                return current >= original-maximumReductionDegrees
            }
        }
        if acceptable(1) { return mesh }
        // Only the four chin triplets are evaluated in this search. Rebuild the
        // complete mesh once, without another model pass, disk read or GPU pass.
        var low: Float = 0, high: Float = 1
        for _ in 0..<12 {
            let middle = (low+high)*0.5
            if acceptable(middle) { low = middle } else { high = middle }
        }
        return scaled(mesh, fraction: low)
    }

    static func angle(_ contour: [SIMD2<Float>], span: Int) -> Float? {
        guard contour.count == 33, (1...4).contains(span) else { return nil }
        let a = contour[16-span]-contour[16], b = contour[16+span]-contour[16]
        let aa = Double(a.x)*Double(a.x)+Double(a.y)*Double(a.y)
        let bb = Double(b.x)*Double(b.x)+Double(b.y)*Double(b.y)
        guard aa.isFinite, bb.isFinite, aa > 1e-10, bb > 1e-10 else { return nil }
        let dot = Double(a.x)*Double(b.x)+Double(a.y)*Double(b.y)
        let cosine = min(1, max(-1, dot/sqrt(aa*bb)))
        return Float(acos(cosine)*180/Double.pi)
    }

    private static func identity(_ mesh: PajiThinFaceGeometry.Mesh) -> PajiThinFaceGeometry.Mesh {
        .init(vertices: mesh.vertices.map {
            .init(sourcePixel: $0.sourcePixel, targetPixel: $0.sourcePixel, weight: $0.weight)
        }, sourceContour: mesh.sourceContour, targetContour: mesh.sourceContour,
           faceWidth: mesh.faceWidth, imageSize: mesh.imageSize)
    }

    private static func scaled(_ mesh: PajiThinFaceGeometry.Mesh, fraction: Float) -> PajiThinFaceGeometry.Mesh {
        .init(vertices: mesh.vertices.map {
            .init(sourcePixel: $0.sourcePixel, targetPixel: $0.sourcePixel+($0.targetPixel-$0.sourcePixel)*fraction,
                  weight: $0.weight)
        }, sourceContour: mesh.sourceContour,
           targetContour: zip(mesh.sourceContour,mesh.targetContour).map { $0+($1-$0)*fraction },
           faceWidth: mesh.faceWidth, imageSize: mesh.imageSize)
    }
}
