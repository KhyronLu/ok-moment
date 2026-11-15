import Foundation

/// Static reconstruction of Build45's Toubaolian 122-point cage and its
/// background/weight meshes. Native constants, adjacency and atlas coordinates
/// are supplied by PajiHeadFrameScale. No fitted ellipse or image history is
/// substituted for the recovered geometry. Arithmetic is a numerical port,
/// not a claim of ARM instruction-level equivalence.
enum PajiHeadFrameGeometry {
    struct Mesh {
        /// Native vector slots. 0 is unused; 1=atlas UV (654 pairs), 2=pixel
        /// cage (122 pairs), 3=scale (122 pairs), 4/5=pixel X/Q (24 pairs),
        /// 6=background clip positions, 7=background UV (576 pairs each),
        /// 8=weight clip positions (792 pairs), 9=weights (792 scalars).
        let vectors: [[Float]]
        let rotation: SIMD2<Float>
    }

    /// Points and size must be in the SAME image plane. This stage does not
    /// mirror, rotate, crop or infer an EXIF orientation. The renderer owns
    /// conversion from the detector's top-left image coordinates to its image.
    static func make(points106: [CGPoint], size: CGSize, sdkYawDegrees: Float,
                     sdkRollDegrees: Float, strength: Float) -> Mesh? {
        guard points106.count == 106, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0,
              sdkYawDegrees.isFinite, sdkRollDegrees.isFinite, strength.isFinite,
              points106.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let width = Float(size.width), height = Float(size.height)
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        let original = points106.map { SIMD2<Double>(Double($0.x), Double($0.y)) }
        let mesh = cage(original, width: Double(width), height: Double(height),
                        yaw: Double(sdkYawDegrees)).map { SIMD2<Float>(Float($0.x), Float($0.y)) }
        guard mesh.count == 122, mesh.allSatisfy(finite) else { return nil }
        do {
            let scales = try PajiHeadFrameScale.compute(mesh122: mesh, rollDegrees: sdkRollDegrees)
            let delta = try PajiHeadFrameScale.control24Displacements(
                scales24: Array(scales.prefix(24)), rollDegrees: sdkRollDegrees,
                nativeIntensity: strength)
            let x = Array(mesh.prefix(24)), q = zip(mesh, delta).map(+)
            let background = backgroundMesh(x: x, q: q, width: width, height: height)
            let weight = weightMesh(x: x, q: q, width: width, height: height)
            let uv = PajiHeadFrameScale.drawTriangleIndices.map {
                PajiHeadFrameScale.canonical122[$0] / 2000
            }
            let vectors = [[], flatten(uv), flatten(mesh), flatten(scales), flatten(x),
                           flatten(q), flatten(background.position), flatten(background.uv),
                           flatten(weight.position), weight.values]
            guard vectors.map(\.count) == [0,1308,244,244,48,48,1152,1152,1584,792],
                  vectors.allSatisfy({ $0.allSatisfy(\.isFinite) }) else { return nil }
            return Mesh(vectors: vectors,
                        rotation: try PajiHeadFrameScale.rotation(rollDegrees: sdkRollDegrees))
        } catch { return nil }
    }

    private static func cage(_ p: [SIMD2<Double>], width: Double,
                             height: Double, yaw: Double) -> [SIMD2<Double>] {
        let normalized = p.map { SIMD2($0.x/width, 1-$0.y/height) }
        let asymmetry = abs(length(normalized[45]-normalized[4])
                            - length(normalized[45]-normalized[28]))
        let e = (normalized[77]-normalized[74])*0.25
        let positive = yaw > 0
        let alpha = positive ? -Double(Float(0.534)) : Double(Float(0.534))
        let beta = Double(Float(0.294))
        let magnitude = abs(yaw)*Double(Float(0.01745329238474369))*10*asymmetry
        let correction = SIMD2(alpha*e.x-beta*e.y, beta*e.x+alpha*e.y)*magnitude
        let dp = SIMD2(correction.x*width, -correction.y*height)
        var corrected = p
        for index in positive ? 0..<16 : 17..<33 { corrected[index] += dp }
        var center11 = SIMD2<Double>.zero
        for index in Array(45...51)+Array(80...83) { center11 += corrected[index] }
        center11 *= Double(Float(1.0/11.0))
        let f = 2+Double(Float(0.1))*min(abs(yaw)/30, 1)
        let g = Double(Float(1.1))+Double(Float(0.1))*min(abs(yaw)/30, 1)
        let a = center11+(corrected[66]-center11)*(positive ? 2 : f)
        let b = center11+(corrected[69]-center11)*(positive ? f : 2)
        let eHead = center11+((corrected[37]+corrected[38])*0.5-center11)*f
        let left = center11+((a+corrected[0])*0.5-center11)*Double(Float(1.1))
        let right = center11+((b+corrected[32])*0.5-center11)*g
        let seven = [(corrected[32]+right)*0.5, (b+right)*0.5, (b+eHead)*0.5,
                     eHead, (a+eHead)*0.5, (a+left)*0.5, (corrected[0]+left)*0.5]
        let inner = stride(from: 0, through: 32, by: 2).map { corrected[$0] }+seven
        var mean = SIMD2<Double>.zero
        for point in corrected.prefix(33) { mean += point }
        mean /= 33
        let center = corrected[43]+(mean-corrected[43])*(0.5*min(abs(yaw)/60, 1))
        let radius = corrected.prefix(33).map { length($0-center) }.max() ?? 0
        let outer = inner.map { point -> SIMD2<Double> in
            let delta = point-center, square = delta.x*delta.x+delta.y*delta.y
            let unit = square < Double(Float(1e-8)) ? SIMD2<Double>.zero : delta/sqrt(square)
            return point+unit*(2*radius)
        }
        // The native 74-point tail uses original landmarks, not the temporary
        // yaw-corrected contour. Terms are the recovered affine expressions.
        let tail = tailCoefficients.map { terms -> SIMD2<Double> in
            var value = SIMD2<Double>.zero
            for term in terms { value += p[term.0]*term.1 }
            return value
        }
        return inner+outer+tail
    }

    private static func backgroundMesh(x: [SIMD2<Float>], q: [SIMD2<Float>],
                                       width: Float, height: Float)
        -> (position: [SIMD2<Float>], uv: [SIMD2<Float>]) {
        let edge = boundaryRing(x, width: width, height: height)
        var positions = [q], source = [x]
        for t: Float in [0.25, 0.5, 0.75] {
            let ring = zip(q, edge).map { $0+($1-$0)*t }
            positions.append(ring)
            source.append(zip(ring, zip(x,q)).map { $0+($1.0-$1.1)*(1-t) })
        }
        positions.append(edge); source.append(edge)
        let wh = SIMD2(width,height)
        var vertices: [SIMD2<Float>] = [], uv: [SIMD2<Float>] = []
        for r in 0..<4 {
            for j in 0..<24 {
                let k = (j+1)%24
                for (row,index) in [(r,j),(r,k),(r+1,j),(r+1,j),(r,k),(r+1,k)] {
                    vertices.append(clip(positions[row][index], wh: wh))
                    uv.append(source[row][index]/wh)
                }
            }
        }
        return (vertices,uv)
    }

    private static func boundaryRing(_ x: [SIMD2<Float>], width: Float,
                                     height: Float) -> [SIMD2<Float>] {
        var center = SIMD2<Float>.zero
        for point in x { center += point }
        center /= 24
        let high = SIMD2(width-1,height-1)
        return x.map { point in
            let d = point-center
            if abs(d.x) < 1e-6 && abs(d.y) < 1e-6 { return center }
            func extend() -> SIMD2<Float> {
                let square = d.x*d.x+d.y*d.y
                return point+(square < 1e-8 ? .zero : d/sqrt(square))
            }
            if point.x < 0 || point.y < 0 || point.x > high.x || point.y > high.y { return extend() }
            var best = Float.infinity, result: SIMD2<Float>?
            for axis in 0..<2 where abs(d[axis]) > 1e-6 {
                for t in [(0-center[axis])/d[axis], (high[axis]-center[axis])/d[axis]] {
                    let p = d*t+center
                    if t > 0 && t < best && p.x >= -0.5 && p.y >= -0.5
                        && p.x <= high.x+0.5 && p.y <= high.y+0.5 {
                        best = t; result = p
                    }
                }
            }
            guard let p = result else { return extend() }
            return SIMD2(max(0,min(high.x,p.x)),max(0,min(high.y,p.y)))
        }
    }

    private static func weightMesh(x: [SIMD2<Float>], q: [SIMD2<Float>],
                                   width: Float, height: Float)
        -> (position: [SIMD2<Float>], values: [Float]) {
        var center = SIMD2<Float>.zero
        for point in x { center += point }
        center /= 24
        let minimum: Float = 0.07
        var rings = [q], ringWeights: [Float] = [1]
        for i in 1...5 {
            rings.append(zip(q,x).map { $0+(($1-$0)*0.5)*Float(i) })
            let delta = (1-sqrt(Float(i)/5))*(1-minimum)
            ringWeights.append(minimum+delta*delta)
        }
        let wh = SIMD2(width,height)
        var positions: [SIMD2<Float>] = [], weights: [Float] = []
        for j in 0..<24 {
            for p in [q[j],q[(j+1)%24],center] { positions.append(clip(p,wh: wh)); weights.append(1) }
        }
        for r in 0..<5 {
            for j in 0..<24 {
                let k = (j+1)%24
                for (row,index) in [(r,j),(r,k),(r+1,j),(r+1,j),(r,k),(r+1,k)] {
                    positions.append(clip(rings[row][index],wh: wh)); weights.append(ringWeights[row])
                }
            }
        }
        return (positions,weights)
    }

    private static func clip(_ point: SIMD2<Float>, wh: SIMD2<Float>) -> SIMD2<Float> {
        let divided = point/wh
        return SIMD2(Float(Double(divided.x)*2-1),Float(Double(divided.y)*2-1))
    }
    private static func finite(_ point: SIMD2<Float>) -> Bool { point.x.isFinite && point.y.isFinite }
    private static func flatten(_ points: [SIMD2<Float>]) -> [Float] { points.flatMap { [$0.x,$0.y] } }
    private static func length(_ point: SIMD2<Double>) -> Double { sqrt(point.x*point.x+point.y*point.y) }

    // Source mesh-tail-coefficients.json SHA-256 0f314a89508c11d23885f11259b6e309e96b90aad17bb89e0690e154ba6f7f82
    private static let tailCoefficients: [[(Int, Double)]] = [
        [(33, 1.0)], // 48
        [(34, 1.0)], // 49
        [(35, 1.0)], // 50
        [(36, 1.0)], // 51
        [(37, 1.0)], // 52
        [(64, 1.0)], // 53
        [(65, 1.0)], // 54
        [(66, 1.0)], // 55
        [(67, 1.0)], // 56
        [(34, 1.699999988079071), (64, -0.699999988079071)], // 57
        [(35, 1.800000011920929), (65, -0.800000011920929)], // 58
        [(36, 1.899999976158142), (66, -0.8999999761581421)], // 59
        [(37, 2.0), (67, -1.0)], // 60
        [(38, 1.0)], // 61
        [(39, 1.0)], // 62
        [(40, 1.0)], // 63
        [(41, 1.0)], // 64
        [(42, 1.0)], // 65
        [(68, 1.0)], // 66
        [(69, 1.0)], // 67
        [(70, 1.0)], // 68
        [(71, 1.0)], // 69
        [(38, 2.0), (68, -1.0)], // 70
        [(39, 1.899999976158142), (69, -0.8999999761581421)], // 71
        [(40, 1.800000011920929), (70, -0.800000011920929)], // 72
        [(41, 1.699999988079071), (71, -0.699999988079071)], // 73
        [(67, 0.5), (68, 0.5)], // 74
        [(52, 1.0)], // 75
        [(53, 1.0)], // 76
        [(54, 1.0)], // 77
        [(55, 1.0)], // 78
        [(56, 1.0)], // 79
        [(57, 1.0)], // 80
        [(72, 1.0)], // 81
        [(73, 1.0)], // 82
        [(74, 1.0)], // 83
        [(52, 2.0), (74, -1.0)], // 84
        [(58, 1.0)], // 85
        [(59, 1.0)], // 86
        [(60, 1.0)], // 87
        [(61, 1.0)], // 88
        [(62, 1.0)], // 89
        [(63, 1.0)], // 90
        [(75, 1.0)], // 91
        [(76, 1.0)], // 92
        [(77, 1.0)], // 93
        [(61, 2.0), (77, -1.0)], // 94
        [(43, 1.0)], // 95
        [(43, 0.5), (80, 0.5)], // 96
        [(80, 1.0)], // 97
        [(47, 0.5), (82, 0.5)], // 98
        [(49, 1.0)], // 99
        [(51, 0.5), (83, 0.5)], // 100
        [(81, 1.0)], // 101
        [(43, 0.5), (81, 0.5)], // 102
        [(46, 1.0)], // 103
        [(84, 1.0)], // 104
        [(86, 1.0)], // 105
        [(88, 1.0)], // 106
        [(90, 1.0)], // 107
        [(92, 1.0)], // 108
        [(93, 1.0)], // 109
        [(94, 1.0)], // 110
        [(84, 1.699999988079071), (97, -0.3499999940395355), (103, -0.3499999940395355)], // 111
        [(95, 2.100000023841858), (103, -1.100000023841858)], // 112
        [(94, 1.899999976158142), (102, -0.8999999761581421)], // 113
        [(93, 2.0), (102, -1.0)], // 114
        [(92, 1.899999976158142), (102, -0.8999999761581421)], // 115
        [(91, 2.100000023841858), (101, -1.100000023841858)], // 116
        [(90, 1.699999988079071), (99, -0.3499999940395355), (101, -0.3499999940395355)], // 117
        [(52, 0.6600000262260437), (74, -0.33000001311302185), (84, 0.6699999868869781)], // 118
        [(52, 1.3200000524520874), (74, -0.6600000262260437), (84, 0.3399999737739563)], // 119
        [(61, 0.6600000262260437), (77, -0.33000001311302185), (90, 0.6699999868869781)], // 120
        [(61, 1.3200000524520874), (77, -0.6600000262260437), (90, 0.3399999737739563)], // 121
    ]
}
