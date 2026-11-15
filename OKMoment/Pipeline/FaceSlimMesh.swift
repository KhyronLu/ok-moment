import Foundation

/// Samples the face outline in a basis aligned to the eyes. Each row contains
/// a fixed center and two independently moving jaw vertices. Outside the jaw
/// we fade to fixed background vertices.
struct FaceSlimMesh {
    struct Row {
        let left: CGFloat
        let center: CGFloat
        let right: CGFloat
        let gain: CGFloat
    }

    let axis: CGPoint
    let chin: CGPoint
    let top: CGFloat
    let step: CGFloat
    let padding: CGFloat
    let width: CGFloat
    let rows: [Row]
    let mouth: CGPoint
    let profile: CGFloat

    static func make(boundary: [CGPoint], chin: CGPoint, eyes: (CGPoint, CGPoint),
                     mouth: CGPoint? = nil) -> FaceSlimMesh? {
        let span = hypot(eyes.1.x - eyes.0.x, eyes.1.y - eyes.0.y)
        guard span > 4, boundary.count >= 3 else { return nil }
        let axis = CGPoint(x: (eyes.1.x-eyes.0.x)/span, y: (eyes.1.y-eyes.0.y)/span)
        func local(_ p: CGPoint) -> CGPoint {
            let x = p.x-chin.x, y = p.y-chin.y
            return CGPoint(x: x*axis.x+y*axis.y, y: x*axis.y-y*axis.x)
        }
        let outline = boundary.map(local)
        let eye = local(CGPoint(x: (eyes.0.x+eyes.1.x)/2, y: (eyes.0.y+eyes.1.y)/2))
        let height = -eye.y
        guard height > 6, let x0 = outline.map(\.x).min(), let x1 = outline.map(\.x).max(),
              x1-x0 > 8 else { return nil }
        let width = x1-x0
        let edges = zip(outline, Array(outline.dropFirst()) + [outline[0]])
        func limits(at y: CGFloat) -> (CGFloat, CGFloat)? {
            let intersections = edges.compactMap { a, b -> CGFloat? in
                guard (a.y > y) != (b.y > y) else { return nil }
                return a.x + (b.x-a.x)*(y-a.y)/(b.y-a.y)
            }
            guard let left = intersections.min(), let right = intersections.max(), right-left > 2 else { return nil }
            return (left, right)
        }
        let lips = mouth.map(local) ?? .zero
        var profile: CGFloat = 0
        if mouth != nil, let (left, right) = limits(at: lips.y) {
            // The lips project toward the far edge as the head turns. The
            // longer span follows the visible cheek back toward the ear.
            let asymmetry = (2*lips.x-left-right)/(right-left)
            let weight = min(1, max(0, (abs(asymmetry)-0.16)/0.42))
            profile = weight*weight*(3-2*weight) * (asymmetry < 0 ? -1 : 1)
        }
        let top = -0.68 * height
        let step = height * 0.155
        let gains: [CGFloat] = [0, 0.38, 0.88, 0.94, 0.57]
        var rows: [Row] = []
        for (index, gain) in gains.enumerated() {
            let y = top + CGFloat(index)*step
            guard let (left, right) = limits(at: y) else { return nil }
            let center = min(right, max(left, eye.x * min(1, -y/height)))
            rows.append(Row(left: left, center: center, right: right, gain: gain))
        }
        guard let last = rows.last else { return nil }
        rows.append(Row(left: last.left, center: last.center, right: last.right, gain: 0))
        return FaceSlimMesh(axis: axis, chin: chin, top: top, step: step, padding: width*0.18,
                            width: width, rows: rows, mouth: lips, profile: profile)
    }
}
