import Foundation

/// CPU geometry recovered in the user's paji-thin-face 1.0.1 package.
/// Input and output are source-image pixels with a top-left origin. Three
/// consecutive vertices form a triangle. This does not implement the packed
/// RGBA8 lookup passes, tracking, or establish native App pixel equivalence.
/// `naturalJaw` is a separately selected OK Moment contour adaptation; the
/// recovered default and its Float32 arithmetic remain unchanged.
enum PajiThinFaceGeometry {
    enum ContourMode: Sendable {
        /// Unmodified recovered Paji contour, retained for captured V8–V10.
        case recovered
        /// OK Moment adaptation: fixed proportional jaw-width contraction in
        /// the projected face frame, without claiming a 3D face reconstruction.
        case naturalJaw
    }
    struct Vertex: Sendable {
        let sourcePixel: SIMD2<Float>
        let targetPixel: SIMD2<Float>
        /// Original face_weights vertex input; not a direct image alpha.
        let weight: Float
    }
    struct Mesh: Sendable {
        let vertices: [Vertex]
        let sourceContour: [SIMD2<Float>]
        let targetContour: [SIMD2<Float>]
        let faceWidth: Float
        let imageSize: CGSize
    }
    private typealias V = SIMD2<Float>
    private struct State {
        var points: [V]
        let axis: V
        let normal: V
        let width: Float
        let outer: [V]
    }
    private struct Topology: Decodable { let triangles: [[Int]] }
    // The live renderer rebuilds geometry as strength/landmarks change, but
    // never repeats disk access or topology decoding on that path.
    static var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }
    private static let mainTopology: [[Int]]? = loadTopology(in: resourceBundle)

    private static func loadTopology(in bundle: Bundle) -> [[Int]]? {
        guard let url = bundle.url(forResource: "paji_thin_face_topology", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let topology = try? JSONDecoder().decode(Topology.self, from: data) else { return nil }
        return topology.triangles
    }

    /// SDK record50c is degrees; mesh state slot 1 clamps it after /30.
    static func yawClamp(sdkYawDegrees: Float) -> Float { min(1, max(-1, sdkYawDegrees/30)) }

    static func make(points282: [CGPoint], yaw: CGFloat, strength: Float, size: CGSize,
                     contourMode: ContourMode = .recovered, bundle: Bundle = resourceBundle) -> Mesh? {
        let topology = bundle.bundleURL == resourceBundle.bundleURL ? mainTopology : loadTopology(in: bundle)
        guard let topology else { return nil }
        return make(points282: points282, yaw: yaw, strength: strength, size: size,
                    contourMode: contourMode, triangles: topology)
    }

    /// Explicit topology is useful for independent CPU golden tests.
    static func make(points282: [CGPoint], yaw: CGFloat, strength: Float, size: CGSize,
                     contourMode: ContourMode = .recovered, triangles: [[Int]]) -> Mesh? {
        guard strength.isFinite, (0...1).contains(strength), yaw.isFinite, (-1...1).contains(yaw),
              size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              triangles.count == 400, triangles.allSatisfy({ $0.count == 3 && $0.allSatisfy { (0..<397).contains($0) } }),
              let points = prepared68(points282: points282),
              let state = sourceState(points, yaw: Float(yaw)),
              let source = sourceCage(state) else { return nil }
        var target = source
        switch contourMode {
        case .recovered:
            guard thinContour(state, &target, thin: strength*0.25) else { return nil }
        case .naturalJaw:
            naturalJawContour(state, &target, strength: strength)
        }
        neutralNose(&target)
        // Zero narrow/forehead/chin/short-face coefficients retain these
        // original assignments and their Float32 rounding boundaries.
        target[107] = mix(target[101], 0.2999999761581421, target[0], 0.7000000238418579)
        target[109] = mix(target[103], 0.2999999761581421, target[16], 0.7000000238418579)
        target[111] = (target[101]+target[102])*0.5
        target[113] = (target[103]+target[102])*0.5
        refineInner(&target)
        propagate(state, &target)
        var vertices: [Vertex] = []
        vertices.reserveCapacity(1200)
        for row in triangles {
            for index in row {
                guard finite(source[index]), finite(target[index]) else { return nil }
                let full = [100,104,108,110,112].contains(index) || (250...282).contains(index)
                let weight: Float = full ? 1 : index < 300 ? 0.3 : 0.9
                vertices.append(Vertex(sourcePixel: source[index], targetPixel: target[index], weight: weight))
            }
        }
        return Mesh(vertices: vertices, sourceContour: state.outer, targetContour: Array(target[200...232]),
                    faceWidth: state.width, imageSize: size)
    }

    /// Exact SDK282→106+extra134 packing, then the recovered nonstandard 68
    /// point construction. No padded or inferred landmark coordinates.
    static func prepared68(points282: [CGPoint]) -> [SIMD2<Float>]? {
        guard points282.count == 282, points282.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let all = points282.map { V(Float($0.x), Float($0.y)) }
        guard all.allSatisfy(finite) else { return nil }
        let p = Array(all.prefix(106))
        let extraIndices = Array(171..<193)+Array(195..<217)+Array(256..<282)+Array(106..<170)
        let e = extraIndices.map { all[$0] }
        guard let contour = contour17(p), let unit = unit(p[32]-p[0]) else { return nil }
        func brow(_ base: Int, _ near: Int, _ far: Int) -> V? {
            let a = e[base]-e[near], b = e[base]-e[far], denominator = dot(b,unit)
            guard denominator != 0 else { return nil }
            return b*Float(dot(a,unit)/denominator)
        }
        guard let leftOffset = brow(44,47,52), let rightOffset = brow(57,60,65) else { return nil }
        let left = e[47]+leftOffset, right = e[60]+rightOffset
        var out = [V](repeating: .zero, count: 68)
        out.replaceSubrange(0..<17, with: contour)
        out[17] = left; out[18] = (e[47]+left)*0.5; out[19] = e[47]
        out[20] = (e[48]+e[49])*0.5; out[21] = e[50]; out[22] = e[63]
        out[23] = (e[62]+e[61])*0.5; out[24] = e[60]; out[25] = (e[60]+right)*0.5; out[26] = right
        out.replaceSubrange(27..<36, with: p[43..<52])
        for (destination, source) in [(31,47),(32,48),(34,50),(35,51)] {
            out[destination] = components { Float(fma(0.9,Double(p[source][$0]),Double(p[49][$0])*0.1)) }
        }
        out[36] = e[11]; out[39] = e[10]; out[42] = e[32]; out[45] = e[33]
        for (destination, once, twice) in [(37,14,15),(38,19,18),(40,7,6),(41,2,3),(43,41,40),(44,36,37),(46,24,25),(47,29,28)] {
            out[destination] = components { fm(e[twice][$0],2,e[once][$0])/3 }
        }
        out.replaceSubrange(48..<68, with: p[84..<104])
        return out.allSatisfy(finite) ? out : nil
    }

    private static func contour17(_ p: [V]) -> [V]? {
        guard let axis = unit(p[32]-p[0]) else { return nil }
        let normal = V(axis.y,-axis.x), width = Float(sqrt(dot(p[32]-p[0],p[32]-p[0])))
        var left = [components { fm(normal[$0],width,p[0][$0]) }]+Array(p[0...16])
        var right = [components { fm(normal[$0],width,p[32][$0]) }]+Array(p[16...32].reversed())
        func cut(_ curve: inout [V], anchor: V) {
            for i in 1..<18 {
                let a = Float(dot(anchor-curve[i-1],normal)), b = Float(dot(anchor-curve[i],normal))
                if a < 0 && b >= 0 {
                    let before = abs(b)/(abs(a)+abs(b)), after = Float(1)-before
                    let intersection = components { fm(curve[i-1][$0],before,curve[i][$0]*after) }
                    for j in 0..<i { curve[j] = intersection }
                }
            }
        }
        func arc(_ curve: [V]) -> [V]? {
            var cumulative: [Float] = [0]
            for i in 1..<18 {
                let d = curve[i]-curve[i-1], length = Float(sqrt(Double(fm(d.x,d.x,d.y*d.y))))
                cumulative.append(cumulative.last!+length)
            }
            var out = [curve[0]]
            for i in 1..<8 {
                let target = (cumulative[17]*Float(i))*0.125
                var result: V?
                for segment in 1..<18 {
                    let a = cumulative[segment-1]-target, b = cumulative[segment]-target
                    if a < 0 && b > 0 {
                        let before = b/(abs(a)+b), after = Float(1)-before
                        result = components { fm(curve[segment-1][$0],before,curve[segment][$0]*after) }
                        break
                    }
                }
                guard let result else { return nil }; out.append(result)
            }
            return out
        }
        cut(&left,anchor:p[52]); cut(&right,anchor:p[61])
        guard let a = arc(left), let b = arc(right) else { return nil }
        return a+[p[16]]+b.reversed()
    }

    private static func densify(_ p: [V]) -> [V]? {
        var out = [V](repeating: .zero,count:33)
        for i in 0..<17 { out[2*i] = p[i] }
        for i in 0..<14 {
            let base = p[i]
            guard let u = unit(p[i+3]-base) else { return nil }
            let normal = V(u.y,-u.x), near = p[i+1]-base, far = p[i+2]-base
            let cross = Float(fma(dot(far,normal),9,fma(dot(near,normal),9,0))*0.0625)
            let along = Float((dot(near,u)+dot(far,u))*0.5)
            out[2*i+3] = components { fm(cross,normal[$0],fm(along,u[$0],base[$0])) }
        }
        for (destination,start,end,middle) in [(1,0,2,1),(31,16,14,15)] {
            let base = p[start]
            guard let u = unit(p[end]-base) else { return nil }
            let normal = V(u.y,-u.x), delta = p[middle]-base
            let cross = Float(dot(delta,normal)*6*0.125), along = Float(dot(delta,u)*0.5)
            out[destination] = components { fm(cross,normal[$0],fm(along,u[$0],base[$0])) }
        }
        return out
    }

    private static func sourceState(_ source: [V], yaw: Float) -> State? {
        guard let axis0 = unit(source[16]-source[0]) else { return nil }
        let normal = V(axis0.y,-axis0.x)
        var p = source
        let own: Float = yaw <= 0 ? yaw+1 : 1-yaw
        let other: Float = yaw <= 0 ? -yaw : yaw
        let direction = yaw <= 0 ? 1 : -1
        for index in [32,33,34] { p[index] = components { fm(source[index][$0],own,other*source[index+direction][$0]) } }
        let padding = Float(min(dot(p[36]-p[0],axis0),dot(p[16]-p[45],axis0))*0.3)
        for j in 0..<2 {
            p[0][j] = fm(-axis0[j],padding,p[0][j])
            let delta = Double(axis0[j]*padding)
            for (index,factor) in [(1,-0.667),(2,-0.333),(14,0.333),(15,0.667)] {
                p[index][j] = Float(fma(delta,factor,Double(p[index][j])))
            }
            p[16][j] = fm(axis0[j],padding,p[16][j])
        }
        let difference = p[16]-p[0], width = Float(sqrt(dot(difference,difference)))
        guard let axis = unit(difference), width > 0, let contour = densify(Array(p.prefix(17))) else { return nil }
        let radius = Float(Double(width)*0.02)
        var outer = [V](repeating: .zero,count:33)
        outer[0] = components { fm(-radius,axis[$0],contour[0][$0]) }
        for i in 0..<31 {
            guard let tangent = unit(contour[i]-contour[i+2]) else { return nil }
            let n = V(tangent.y,-tangent.x)
            outer[i+1] = components { fm(radius,n[$0],contour[i+1][$0]) }
        }
        outer[32] = components { fm(radius,axis[$0],contour[32][$0]) }
        for (index,near,far) in [(36,41,40),(39,41,40),(42,47,46),(45,47,46)] {
            let distance = Float(max(dot(p[index]-p[near],normal),dot(p[index]-p[far],normal)))
            p[index] = components { fm(-normal[$0],distance,p[index][$0]) }
        }
        return State(points:p,axis:axis,normal:normal,width:width,outer:outer)
    }

    private static func sourceCage(_ s: State) -> [V]? {
        var c = [V](repeating: V(.nan,.nan),count:397)
        c.replaceSubrange(0..<68,with:s.points); c.replaceSubrange(200..<233,with:s.outer)
        for (index,weight) in [(120,0.25),(121,0.5),(122,0.75)] { c[index] = mix(c[216],weight,c[33],1-weight) }
        for (start,center,left,right) in [(130,120,208,224),(140,121,210,222),(150,122,212,220)] {
            for (offset,weight) in [0.25,0.5,0.75].enumerated() {
                c[start+offset] = mix(c[center],weight,c[left],1-weight)
                c[start+offset+3] = mix(c[right],weight,c[center],1-weight)
            }
        }
        for (start,corner,innerCenter,outer) in [(160,36,131,[200,202,204,206]),(165,45,134,[232,230,228,226])] {
            for (offset,weight) in [0.0,0.25,0.5,0.75].enumerated() {
                let inner = mix(c[innerCenter],weight,c[corner],1-weight)
                c[start+offset] = mix(inner,0.5,c[outer[offset]],0.5)
            }
        }
        c[116] = mix(c[27],0.8,c[39],0.2); c[117] = mix(c[27],0.8,c[42],0.2)
        c[118] = mix(c[30],0.5,c[204],0.5); c[119] = mix(c[30],0.5,c[228],0.5)
        let center = c[16]*0.5+c[0]*0.5
        for i in 0..<33 {
            let origin = c[200+i]
            guard let u = unit(origin-center) else { return nil }
            c[250+i] = components { fm(u[$0],s.width,origin[$0]) }
            c[300+i] = components { Float(fma(Double(u[$0]*s.width),0.5,Double(origin[$0]))) }
        }
        for i in 0..<32 {
            c[333+i] = mean4(c[300+i],c[250+i],c[250+i+1],c[300+i+1])
            c[365+i] = mean4(c[200+i],c[300+i],c[300+i+1],c[200+i+1])
        }
        let step = s.normal*s.width, midpoint = (c[2]+c[14])*0.5
        let raw = components { fm(step[$0],0.9,midpoint[$0]) }
        c[102] = c[27]+s.normal*Float(dot(raw-c[27],s.normal))
        let leftDistance = Double(Float(dot(c[102]-c[0],s.axis)))
        let rightDistance = Double(Float(-Float(dot(c[102]-c[16],s.axis))))
        let height = Float(dot(c[102]-c[16],s.normal))
        func local(_ base: V, _ horizontal: Double, _ vertical: Double) -> V {
            components { Float(fma(vertical,Double(s.normal[$0]),fma(horizontal,Double(s.axis[$0]),Double(base[$0])))) }
        }
        c[101] = local(c[0],leftDistance*0.14,Double(height)*0.86)
        c[103] = local(c[16],rightDistance * -0.14,Double(height)*0.86)
        c[107] = mix(c[101],0.2999999761581421,c[0],0.7000000238418579)
        c[109] = mix(c[103],0.2999999761581421,c[16],0.7000000238418579)
        c[111] = (c[102]+c[101])*0.5; c[113] = (c[102]+c[103])*0.5
        c[110] = components { fm(step[$0],0.4,c[102][$0]) }
        c[90] = local(c[101],leftDistance*0.17200000256299972,Double(height) * -0.5160000205039978)
        c[91] = local(c[111],leftDistance*0.08600000128149986,Double(height) * -0.5580000221729279)
        let negativeHeight = height * -0.6
        c[92] = components { fm(negativeHeight,s.normal[$0],c[102][$0]) }
        c[93] = local(c[113],rightDistance * -0.08600000128149986,Double(height) * -0.5580000221729279)
        c[94] = local(c[103],rightDistance * -0.17200000256299972,Double(height) * -0.5160000205039978)
        c[108] = components { fm(step[$0],0.4,fm(-s.width,s.axis[$0],c[101][$0])) }
        c[112] = components { fm(step[$0],0.4,fm(s.width,s.axis[$0],c[103][$0])) }
        c[100] = mix(c[250],0.5,c[108],0.5); c[104] = mix(c[282],0.5,c[112],0.5)
        return c
    }

    private static func thinContour(_ s: State, _ c: inout [V], thin: Float) -> Bool {
        let left = Float(dot(c[27]-c[200],s.axis)), right = Float(dot(c[232]-c[27],s.axis))
        let denominator = left+right
        guard denominator != 0 else { return false }
        func falloff(_ distance: Float) -> Float {
            let value = ((distance/denominator)+Float(-0.6))/Float(0.29999995)
            return Float(fma(Double(min(1,max(0,value))),-0.5,1))
        }
        let leftScale: Float = right < left ? falloff(left) : 1
        let rightScale: Float = right < left ? 1 : falloff(right)
        let amount = fm(Float(1-min(Double(thin)*4,1)),2,1)
        let kernel: [Float] = [0,0.03,0.07,-0.03,-0.13,-0.15,-0.09,0,0,0,0,0,0,0,0,0]
        let weights = kernel.map { fm($0,amount,1) }
        for (isLeft,scale) in [(true,leftScale),(false,rightScale)] {
            let endpoint = isLeft ? 200 : 232, eye = isLeft ? 36 : 45
            let delta = isLeft ? c[eye]-c[endpoint] : c[endpoint]-c[eye]
            let bound = Float(min(dot(delta,s.axis)*0.4,Double(s.width)*0.07))
            let anchor = components { fm(isLeft ? bound : -bound,s.axis[$0],c[endpoint][$0]) }
            guard let tangent = unit(c[216]-anchor) else { return false }
            let normal = V(tangent.y,-tangent.x), complement = Float(1)-scale
            guard let blended = unit(components({ fm(scale,normal[$0],complement*s.axis[$0]) })) else { return false }
            for i in 0..<16 {
                let index = isLeft ? 200+i : 232-i
                let projected = blended*Float(dot(c[216]-c[index],normal))
                c[index] = components { fm((thin*projected[$0])*weights[i],scale,c[index][$0]) }
            }
        }
        return true
    }

    private static func naturalJawContour(_ s: State, _ c: inout [V], strength: Float) {
        // s.axis follows the left-to-right face-width endpoints. Unlike the
        // recovered chin-to-side anchor normals, its deformation scale does
        // not depend on the chin's projected vertical distance from the sides.
        let chin = c[216], amount = Float(0.08)*strength
        for i in 3..<30 {
            let distance = min(i,32-i)
            let t = min(Float(1),Float(distance-2)/3)
            let zone = t*t*t*(t*(6*t-15)+10)
            let index = 200+i
            let contraction = Float(dot(c[index]-chin,s.axis))*amount*zone
            c[index] -= s.axis*contraction
        }
    }

    private static func neutralNose(_ c: inout [V]) {
        guard let axis = unit(c[228]-c[204]) else { return }
        for (index,contour) in [(118,204),(119,228)] {
            let target = index == 118 ? components { fm(1,c[contour][$0],c[30][$0])*0.5 }
                                     : components { fm(1,c[30][$0],c[contour][$0])*0.5 }
            c[index] += axis*Float(dot(target-c[index],axis))
        }
    }
    private static func refineInner(_ c: inout [V]) {
        let oldLeft = c[131], oldRight = c[134]
        for (start,center,left,right) in [(130,120,208,224),(140,121,210,222),(150,122,212,220)] {
            for (offset,weight) in [0.25,0.5,0.75].enumerated() {
                let a = mix(c[center],weight,c[left],1-weight)
                let b = mix(c[right],weight,c[center],1-weight)
                for (index,target,influence) in [(start+offset,a,Float(1-weight)),(start+offset+3,b,Float(weight))] {
                    c[index] = components { fm(target[$0]-c[index][$0],influence,c[index][$0]) }
                }
            }
        }
        for (start,corner,original,outer) in [(160,36,oldLeft,[200,202,204,206]),(165,45,oldRight,[232,230,228,226])] {
            for (offset,weight) in [0.0,0.25,0.5,0.75].enumerated() {
                let inner = mix(original,weight,c[corner],1-weight), target = mix(inner,0.5,c[outer[offset]],0.5)
                c[start+offset] = components { fm(target[$0]-c[start+offset][$0],0.75,c[start+offset][$0]) }
            }
        }
    }
    private static func propagate(_ s: State, _ c: inout [V]) {
        let difference = (0..<33).map { c[200+$0]-s.outer[$0] }
        var midpoint: [V] = [], smooth = [V](repeating: .zero,count:33)
        for i in 0..<32 { midpoint.append(components { Float((Double(difference[i][$0])*0.5+Double(difference[i+1][$0])*0.5)*0.75) }) }
        smooth[0] = difference[0]*0.5; smooth[32] = difference[32]*0.5
        for i in 0..<31 { smooth[i+1] = components { Float((Double(midpoint[i][$0])*0.5+Double(midpoint[i+1][$0])*0.5)*0.667) } }
        for i in 0..<33 { c[300+i] += smooth[i] }
        for i in 0..<32 {
            c[365+i] += midpoint[i]
            c[333+i] = components { c[333+i][$0]+Float((Double(smooth[i][$0])*0.5+Double(smooth[i+1][$0])*0.5)*0.5) }
        }
    }
    private static func finite(_ v: V) -> Bool { v.x.isFinite && v.y.isFinite }
    private static func components(_ body: (Int) -> Float) -> V { V(body(0),body(1)) }
    private static func fm(_ a: Float, _ b: Float, _ c: Float) -> Float { fmaf(a,b,c) }
    private static func dot(_ a: V, _ b: V) -> Double { Double(a.x)*Double(b.x)+Double(a.y)*Double(b.y) }
    private static func unit(_ v: V) -> V? {
        let length = sqrt(dot(v,v))
        guard length > Double.ulpOfOne, length.isFinite else { return nil }
        return v*Float(1/length)
    }
    private static func mix(_ a: V, _ wa: Double, _ b: V, _ wb: Double) -> V {
        components { Float(fma(Double(b[$0]),wb,Double(a[$0])*wa)) }
    }
    private static func mean4(_ a: V, _ b: V, _ c: V, _ d: V) -> V {
        components { Float(fma(Double(d[$0]),0.25,fma(Double(c[$0]),0.25,fma(Double(b[$0]),0.25,Double(a[$0])*0.25)))) }
    }
}
