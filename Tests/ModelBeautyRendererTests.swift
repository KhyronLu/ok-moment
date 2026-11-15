import CoreImage
import XCTest
@testable import OKMoment

final class ModelBeautyRendererTests: XCTestCase {
    private let context = CIContext(options:[.workingColorSpace:CGColorSpace(name:CGColorSpace.sRGB)!,
                                              .outputColorSpace:CGColorSpace(name:CGColorSpace.sRGB)!])
    private let color = CGColorSpace(name:CGColorSpace.sRGB)!
    private func pixels(_ image: CIImage) -> [UInt8] {
        var bytes = [UInt8](repeating:0,count:64*64*4)
        context.render(image,toBitmap:&bytes,rowBytes:64*4,bounds:CGRect(x:0,y:0,width:64,height:64),format:.RGBA8,colorSpace:color)
        return bytes
    }
    func testFaceSmoothingMatchesNearbyFacesButNotLargeMoves() {
        func face(_ x:CGFloat) -> ModelBeautyAnalysis.Face {
            .init(left:CGPoint(x:x,y:0.5),right:CGPoint(x:x+0.2,y:0.5),chin:CGPoint(x:x+0.1,y:0.8),
                  leftEye:CGPoint(x:x+0.06,y:0.35),rightEye:CGPoint(x:x+0.14,y:0.35))
        }
        let previous=ModelBeautyAnalysis(faces:[face(0.2)],texture:nil)
        let nearby=ModelBeautyAnalysis(faces:[face(0.21)],texture:nil).stabilized(previous:previous)
        XCTAssertEqual(nearby.faces[0].left.x,0.207,accuracy:0.00001)
        let far=ModelBeautyAnalysis(faces:[face(0.6)],texture:nil).stabilized(previous:previous)
        XCTAssertEqual(far.faces[0].left.x,0.6,accuracy:0.00001)
    }
    func testBeautyOperationsAndLegacyVersionBoundary() {
        var bytes = [UInt8](repeating:255,count:64*64*4)
        for y in 0..<64 { for x in 0..<64 {
            let i=(y*64+x)*4; let v: UInt8 = (x+y)%2 == 0 ? 80 : 180
            bytes[i]=v;bytes[i+1]=UInt8(x*3);bytes[i+2]=UInt8(y*3)
        } }
        let image = CIImage(bitmapData:Data(bytes),bytesPerRow:64*4,size:CGSize(width:64,height:64),format:.RGBA8,colorSpace:color)
        let face = ModelBeautyAnalysis.Face(left:CGPoint(x:0.25,y:0.55),right:CGPoint(x:0.75,y:0.55),
            chin:CGPoint(x:0.5,y:0.8),leftEye:CGPoint(x:0.38,y:0.35),rightEye:CGPoint(x:0.62,y:0.35))
        let analysis = ModelBeautyAnalysis(faces:[face],texture:Data(repeating:220,count:288*384*4))
        let neutral = pixels(image)
        let values = [BeautyParams(smooth:1,slimFace:0,brighten:0),
                      BeautyParams(smooth:0,slimFace:1,brighten:0),
                      BeautyParams(smooth:0,slimFace:0,brighten:1)]
        for beauty in values {
            XCTAssertTrue(ModelBeautyRenderer.supports(beauty))
            XCTAssertNotEqual(pixels(ModelBeautyRenderer.apply(image,beauty:beauty,analysis:analysis)),neutral)
        }
        let noFace = ModelBeautyAnalysis(faces:[],texture:nil)
        XCTAssertEqual(pixels(ModelBeautyRenderer.apply(image,beauty:values[0],analysis:noFace)),neutral)
        XCTAssertEqual(pixels(ModelBeautyRenderer.apply(image,beauty:values[1],analysis:noFace)),neutral)
        XCTAssertEqual(pixels(ModelBeautyRenderer.apply(image,beauty:.zero,analysis:analysis)),neutral)
        let pipeline=ImagePipeline()
        var old=EditStack(recipeId:"neutral",recipeStrength:0,
                          beauty:BeautyParams(smooth:0.2,slimFace:0.5,brighten:0.2))
        let legacy=pixels(pipeline.process(image,recipe:.neutral,stack:old))
        XCTAssertEqual(pixels(pipeline.process(image,recipe:.neutral,stack:old,beautyAnalysis:analysis)),legacy)
        old.tweaks["beauty.modelVersion"]=1
        XCTAssertNotEqual(pixels(pipeline.process(image,recipe:.neutral,stack:old,beautyAnalysis:analysis)),legacy)
    }

    func testTouliangGPUCompositeMatchesRGBAReference() throws {
        var source=[UInt8](repeating:255,count:64*64*4)
        for y in 0..<64 { for x in 0..<64 { let i=(y*64+x)*4
            source[i]=UInt8(x*4);source[i+1]=UInt8(y*4);source[i+2]=UInt8((x+y)*2)
        } }
        let n=288*384
        var raw=[Float](repeating:0,count:3*n), packed=[UInt8](repeating:255,count:4*n)
        for y in 0..<384 { for x in 0..<288 { let i=y*288+x
            for c in 0..<3 { let v=UInt8((x+y+c*31)%256);packed[4*i+c]=v;raw[c*n+i]=Float(v)/255 }
        } }
        let input=try TouliangRaster.Image(width:64,height:64,rgba:source)
        let expected=try TouliangRaster.compose(input,texture:raw,strength:0.7).rgba
        let image=CIImage(bitmapData:Data(source),bytesPerRow:64*4,size:CGSize(width:64,height:64),format:.RGBA8,colorSpace:color)
        let analysis=ModelBeautyAnalysis(faces:[],texture:Data(packed))
        let actual=pixels(ModelBeautyRenderer.apply(image,beauty:BeautyParams(smooth:0,slimFace:0,brighten:0.7),analysis:analysis))
        let maxError=zip(actual,expected).map { abs(Int($0)-Int($1)) }.max() ?? 0
        XCTAssertLessThanOrEqual(maxError,2,"GPU soft-light differs from the RGBA8 reference")
    }

    func testVersionTwoBrightnessDoesNotCarrySpatialDetailFromOldFrame() {
        let n = 288*384
        var a = [UInt8](repeating:255,count:n*4), b = a
        for y in 0..<384 { for x in 0..<288 {
            let i=(y*288+x)*4
            let first: UInt8 = x < 144 ? 110 : 210
            let second: UInt8 = x < 144 ? 210 : 110
            for c in 0..<3 { a[i+c]=first; b[i+c]=second }
        } }
        let image=CIImage(color:CIColor(red:0.5,green:0.5,blue:0.5)).cropped(to:CGRect(x:0,y:0,width:64,height:64))
        let beauty=BeautyParams(brighten:1)
        let first=ModelBeautyAnalysis(faces:[],texture:Data(a)), second=ModelBeautyAnalysis(faces:[],texture:Data(b))
        let v1a=pixels(ModelBeautyRenderer.apply(image,beauty:beauty,analysis:first))
        let v1b=pixels(ModelBeautyRenderer.apply(image,beauty:beauty,analysis:second))
        XCTAssertNotEqual(v1a,v1b)
        let v2a=pixels(ModelBeautyRenderer.apply(image,beauty:beauty,analysis:first,version:2))
        let v2b=pixels(ModelBeautyRenderer.apply(image,beauty:beauty,analysis:second,version:2))
        XCTAssertEqual(v2a,v2b,"Equal global predictions must not imprint an old frame's structure")
        XCTAssertNotEqual(v2a,pixels(image),"The model still affects brightness")
    }

    func testVersionTwoSmoothsSkinAndTargetsLowerJaw() {
        let face=ModelBeautyAnalysis.Face(left:CGPoint(x:0.2,y:0.48),right:CGPoint(x:0.8,y:0.48),
            chin:CGPoint(x:0.5,y:0.86),leftEye:CGPoint(x:0.38,y:0.3),rightEye:CGPoint(x:0.62,y:0.3))
        let analysis=ModelBeautyAnalysis(faces:[face],texture:nil)
        XCTAssertTrue(ModelBeautyRenderer.supports(BeautyParams(smooth:1,slimFace:1),version:2))
        var bytes=[UInt8](repeating:255,count:64*64*4)
        for y in 0..<64 { for x in 0..<64 {
            let i=(y*64+x)*4, v=UInt8(112 + ((x+y)%2)*20)
            bytes[i]=v;bytes[i+1]=v;bytes[i+2]=v
        } }
        let texture=CIImage(bitmapData:Data(bytes),bytesPerRow:64*4,size:CGSize(width:64,height:64),format:.RGBA8,colorSpace:color)
        let smoothed=pixels(ModelBeautyRenderer.apply(texture,beauty:BeautyParams(smooth:1),analysis:analysis,version:2))
        let unchanged=pixels(texture)
        let changes=stride(from:0,to:unchanged.count,by:4).filter { abs(Int(unchanged[$0])-Int(smoothed[$0])) >= 2 }.count
        XCTAssertGreaterThan(changes,50,"Skin-scale texture must visibly change")

        for y in 0..<64 { for x in 0..<64 {
            let i=(y*64+x)*4; bytes[i]=UInt8(x*4);bytes[i+1]=UInt8(x*4);bytes[i+2]=UInt8(x*4)
        } }
        let gradient=CIImage(bitmapData:Data(bytes),bytesPerRow:64*4,size:CGSize(width:64,height:64),format:.RGBA8,colorSpace:color)
        let before=pixels(gradient), after=pixels(ModelBeautyRenderer.apply(gradient,beauty:BeautyParams(slimFace:1),analysis:analysis,version:2))
        XCTAssertEqual(before[0],after[0],"Background must remain unchanged")
        XCTAssertGreaterThan(zip(before,after).filter { abs(Int($0.0)-Int($0.1)) >= 2 }.count,10)
    }

    func testProfileContourProtectsBackgroundAndOnlyMovesVisibleJaw() throws {
        let outline = [
            CGPoint(x: 0.20, y: 0.22), CGPoint(x: 0.27, y: 0.67),
            CGPoint(x: 0.29, y: 0.82), CGPoint(x: 0.65, y: 0.70),
            CGPoint(x: 0.77, y: 0.52), CGPoint(x: 0.70, y: 0.17)
        ]
        let contour = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(boundary: outline,
            jawLeft: outline[1], jawRight: outline[3], mouth: CGPoint(x: 0.32, y: 0.64)))
        let face = ModelBeautyAnalysis.Face(left: CGPoint(x: 0.2, y: 0.53), right: outline[4],
            chin: outline[2], leftEye: CGPoint(x: 0.30, y: 0.34), rightEye: CGPoint(x: 0.53, y: 0.32),
            contour: contour)
        let analysis = ModelBeautyAnalysis(faces: [face], texture: Data(repeating: 170, count: 288*384*4))
        XCTAssertTrue(ModelBeautyRenderer.supports(BeautyParams(smooth: 1, slimFace: 1, brighten: 1), version: 3))
        var texture = [UInt8](repeating: 255, count: 64*64*4)
        for y in 0..<64 {
            for x in 0..<64 {
                let shade = UInt8(119 + ((x+y)%2)*24)
                let i = (y*64+x)*4
                texture[i] = shade; texture[i+1] = shade; texture[i+2] = shade
            }
        }
        func image(_ bytes: [UInt8]) -> CIImage {
            CIImage(bitmapData: Data(bytes), bytesPerRow: 64*4,
                    size: CGSize(width: 64, height: 64), format: .RGBA8, colorSpace: color)
        }
        func index(_ x: Int, _ y: Int) -> Int { (y*64+x)*4 }
        let textured = image(texture)
        let before = pixels(textured)
        let smoothed = pixels(ModelBeautyRenderer.apply(textured, beauty: BeautyParams(smooth: 1), analysis: analysis, version: 3))
        for (x,y) in [(7,29),(59,33),(20,54),(38,49)] {
            XCTAssertEqual(smoothed[index(x,y)], before[index(x,y)], "Background or lower silhouette changed")
        }
        XCTAssertGreaterThan((27...34).flatMap { y in (26...35).map { index($0,y) } }
            .filter { before[$0] != smoothed[$0] }.count, 40)

        for i in stride(from: 0, to: texture.count, by: 4) {
            let shade = UInt8((i/4 % 64)*4)
            texture[i] = shade; texture[i+1] = shade; texture[i+2] = shade
        }
        let gradient = image(texture)
        let warped = pixels(ModelBeautyRenderer.apply(gradient, beauty: BeautyParams(slimFace: 1), analysis: analysis, version: 3))
        // Inverse sampling reads farther outward to move the visible jaw inward.
        XCTAssertGreaterThan(Int(warped[index(41,44)]), Int(texture[index(41,44)]) + 3)
        XCTAssertLessThanOrEqual(abs(Int(warped[index(17,42)]) - Int(texture[index(17,42)])), 2)
        XCTAssertEqual(warped[index(59,43)], texture[index(59,43)])
        XCTAssertGreaterThan(pixels(ModelBeautyRenderer.apply(gradient, beauty: BeautyParams(brighten: 1),
                                                               analysis: analysis, version: 3))[index(25,20)], texture[index(25,20)])

        var recipe = CameraRecipe.neutral
        recipe.lutName = "colorstyle_20261110_recipes_trial1_fuji_nc_recipe.rgba32f"
        let pipeline = ImagePipeline()
        let plain = EditStack(recipeId: recipe.id, recipeStrength: 1, tweaks: ["beauty.modelVersion": 3])
        var withBeauty = plain
        withBeauty.beauty.smooth = 0.8
        withBeauty.tweaks["cropAspect"] = 0.86
        var withCrop = plain
        withCrop.tweaks = withBeauty.tweaks
        let styled = pixels(pipeline.process(textured, recipe: recipe, stack: withCrop, quality: .full))
        let styledSmooth = pixels(pipeline.process(textured, recipe: recipe, stack: withBeauty, quality: .full,
                                                   beautyAnalysis: analysis))
        for p in [index(15, 6), index(49, 57)] {
            XCTAssertLessThanOrEqual(abs(Int(styledSmooth[p]) - Int(styled[p])), 1)
        }
        XCTAssertGreaterThan((26...34).flatMap { y in (26...35).map { index($0,y) } }
            .filter { styled[$0] != styledSmooth[$0] }.count, 10)

        XCTAssertTrue(ModelBeautyRenderer.supports(BeautyParams(smooth: 1, slimFace: 1), version: 4))
        let detailed = pixels(ModelBeautyRenderer.apply(textured, beauty: BeautyParams(smooth: 1),
                                                         analysis: analysis, version: 4))
        XCTAssertEqual(detailed[index(7, 29)], before[index(7, 29)])
        func contrast(_ data: [UInt8], row: Int) -> Int {
            abs(Int(data[index(32, row)]) - Int(data[index(33, row)]))
        }
        XCTAssertGreaterThan(contrast(detailed, row: 35), contrast(smoothed, row: 35))
        let meshWarped = pixels(ModelBeautyRenderer.apply(gradient, beauty: BeautyParams(slimFace: 1),
                                                           analysis: analysis, version: 4))
        XCTAssertEqual(meshWarped[index(33, 19)], texture[index(33, 19)], "The eyes should remain stationary")
        XCTAssertEqual(meshWarped[index(61, 42)], texture[index(61, 42)], "The exterior anchors the scene")
        XCTAssertTrue((36...52).flatMap { y in (34...47).map { index($0,y) } }
            .contains { Int(meshWarped[$0])-Int(texture[$0]) >= 2 }, "The visible jaw should move inward")

        let profile = pixels(ModelBeautyRenderer.apply(gradient, beauty: BeautyParams(slimFace: 1),
                                                       analysis: analysis, version: 5))
        XCTAssertEqual(profile[index(33, 19)], texture[index(33, 19)])
        XCTAssertEqual(profile[index(23, 41)], texture[index(23, 41)], "The profile must protect the mouth")
        XCTAssertLessThanOrEqual(abs(Int(profile[index(17, 42)]) - Int(texture[index(17, 42)])), 1)
        XCTAssertTrue((44...48).flatMap { y in (34...47).map { index($0,y) } }
            .contains { Int(profile[$0])-Int(texture[$0]) >= 2 }, "The visible lower jaw should still move inward")
    }

    func testCloseFaceLeavesEntireFrameIntactWhenJawIsClipped() throws {
        let points = [CGPoint(x: -0.14, y: 0.08), CGPoint(x: -0.02, y: 0.58),
                      CGPoint(x: 0.38, y: 1.03), CGPoint(x: 0.89, y: 0.78), CGPoint(x: 0.95, y: 0.08)]
        let contour = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(boundary: points,
            jawLeft: points[1], jawRight: points[3], mouth: CGPoint(x: 0.43, y: 0.68)))
        let face = ModelBeautyAnalysis.Face(left: points[0], right: points[4], chin: points[2],
            leftEye: CGPoint(x: 0.17, y: 0.31), rightEye: CGPoint(x: 0.71, y: 0.32), contour: contour)
        let analysis = ModelBeautyAnalysis(faces: [face], texture: nil)
        var pixels: [UInt8] = []
        for i in 0..<4096 {
            pixels.append(UInt8((i % 64)*4))
            pixels.append(UInt8((i / 64)*4))
            pixels.append(i.isMultiple(of: 2) ? 200 : 57)
            pixels.append(255)
        }
        let image = CIImage(bitmapData: Data(pixels), bytesPerRow: 64*4,
            size: CGSize(width: 64, height: 64), format: .RGBA8, colorSpace: color)
        XCTAssertEqual(self.pixels(ModelBeautyRenderer.apply(image, beauty: .init(smooth: 1, slimFace: 1),
                                                             analysis: analysis, version: 6)), self.pixels(image))
    }

    func testLiveAnalysisBlendsLandmarkAndToneChangesAndEasesAFalseMiss() {
        func detected(x: CGFloat, channel: UInt8) -> ModelBeautyAnalysis {
            let face = ModelBeautyAnalysis.Face(left: CGPoint(x: x, y: 0.45), right: CGPoint(x: x+0.4, y: 0.45),
                chin: CGPoint(x: x+0.2, y: 0.8), leftEye: CGPoint(x: x+0.1, y: 0.3), rightEye: CGPoint(x: x+0.3, y: 0.3))
            return ModelBeautyAnalysis(faces: [face], texture: Data(repeating: channel, count: 288*384*4))
        }
        let old = detected(x: 0.2, channel: 128)
        let next = detected(x: 0.3, channel: 148)
        let half = next.transitioning(from: old, fraction: 0.5)
        XCTAssertEqual(half.faces.first?.left.x ?? 0, 0.25, accuracy: 1e-6)
        XCTAssertEqual(half.averageTexture?.first, 138)
        let missed = next.withoutFaces().transitioning(from: next, fraction: 0.5)
        XCTAssertEqual(missed.faces.first?.gain, 0.5)
        XCTAssertTrue(next.withoutFaces().transitioning(from: next, fraction: 1).faces.isEmpty)
    }

    func testMaximumSlimLiveFilterReducesRenderedJawJitterAndPreservesContour() throws {
        func analysis(jitter: CGFloat) throws -> ModelBeautyAnalysis {
            let boundary = [CGPoint(x: 0.20+jitter, y: 0.20), CGPoint(x: 0.21+jitter, y: 0.48),
                CGPoint(x: 0.27+jitter, y: 0.68), CGPoint(x: 0.40+jitter, y: 0.81),
                CGPoint(x: 0.50, y: 0.85), CGPoint(x: 0.60-jitter, y: 0.81),
                CGPoint(x: 0.73-jitter, y: 0.68), CGPoint(x: 0.79-jitter, y: 0.48),
                CGPoint(x: 0.80-jitter, y: 0.20)]
            let contour = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(boundary: boundary,
                jawLeft: boundary[2], jawRight: boundary[6], mouth: CGPoint(x: 0.5, y: 0.65)))
            return .init(faces: [.init(left: boundary[1], right: boundary[7], chin: boundary[4],
                leftEye: CGPoint(x: 0.38, y: 0.32), rightEye: CGPoint(x: 0.62, y: 0.32), contour: contour)], texture: nil)
        }
        var bytes = [UInt8](repeating: 255, count: 64*64*4)
        for y in 0..<64 { for x in 0..<64 {
            let shade: UInt8 = (x/2+y/3).isMultiple(of: 2) ? 60 : 200
            let i = (y*64+x)*4
            bytes[i] = shade; bytes[i+1] = shade; bytes[i+2] = shade
        } }
        let image = CIImage(bitmapData: Data(bytes), bytesPerRow: 64*4, size: CGSize(width: 64, height: 64),
                            format: .RGBA8, colorSpace: color)
        func render(_ sample: ModelBeautyAnalysis) -> [UInt8] {
            pixels(ModelBeautyRenderer.apply(image, beauty: .init(slimFace: 1), analysis: sample, version: 7))
        }
        var stable = try analysis(jitter: 0)
        var lastRaw = render(stable), lastFiltered = lastRaw
        var rawChange = 0, filteredChange = 0
        for frame in 0..<16 {
            let raw = try analysis(jitter: frame.isMultiple(of: 2) ? 0.012 : -0.012)
            stable = raw.stabilizingLiveGeometry(previous: stable, interval: 0.2, slimStrength: 1)
            let filteredContour = try XCTUnwrap(stable.faces.first?.contour)
            let rebuilt = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(boundary: filteredContour.boundary,
                jawLeft: filteredContour.jawLeft, jawRight: filteredContour.jawRight,
                mouth: filteredContour.mouth, jawBoundary: filteredContour.jawBoundary))
            XCTAssertEqual(filteredContour.mask, rebuilt.mask, "The skin mask must follow the stabilized outline")
            let rawPixels = render(raw), filteredPixels = render(stable)
            rawChange += zip(lastRaw, rawPixels).reduce(0) { $0 + abs(Int($1.0)-Int($1.1)) }
            filteredChange += zip(lastFiltered, filteredPixels).reduce(0) { $0 + abs(Int($1.0)-Int($1.1)) }
            lastRaw = rawPixels; lastFiltered = filteredPixels
        }
        XCTAssertGreaterThan(rawChange, 100)
        XCTAssertLessThan(Double(filteredChange), Double(rawChange)*0.55,
                          "100% slimming must damp noisy detections before building the deformation mesh")
    }

    func testLiveGeometryFollowsDeliberateMovementAndDoesNotBlendNewSubjects() throws {
        func analysis(_ x: CGFloat) -> ModelBeautyAnalysis {
            .init(faces: [.init(left: CGPoint(x: x, y: 0.45), right: CGPoint(x: x+0.4, y: 0.45),
                chin: CGPoint(x: x+0.2, y: 0.8), leftEye: CGPoint(x: x+0.1, y: 0.3),
                rightEye: CGPoint(x: x+0.3, y: 0.3))], texture: nil)
        }
        let old = analysis(0.2)
        let moving = analysis(0.3).stabilizingLiveGeometry(previous: old, interval: 0.2, slimStrength: 1)
        XCTAssertGreaterThan(try XCTUnwrap(moving.faces.first).left.x, 0.295,
                             "Strong stabilization must still follow deliberate head motion")
        let another = analysis(0.6).stabilizingLiveGeometry(previous: old, interval: 0.2, slimStrength: 1)
        XCTAssertEqual(another.faces.first?.left.x, 0.6, "A new subject must not inherit the previous face's position")
    }

    func testVersionEightKeepsNeckBelowRotatedChinFixedAtMaximumSlim() throws {
        var bytes = [UInt8](repeating: 255, count: 64*64*4)
        for y in 0..<64 { for x in 0..<64 {
            let i = (y*64+x)*4
            bytes[i] = UInt8(x*4); bytes[i+1] = (x/2).isMultiple(of: 2) ? 40 : 210
            bytes[i+2] = UInt8(y*4)
        } }
        let image = CIImage(bitmapData: Data(bytes), bytesPerRow: 64*4, size: CGSize(width: 64, height: 64),
                            format: .RGBA8, colorSpace: color)
        let original = pixels(image)
        var legacyNeckChanges = 0
        for angle in [-0.15, 0, 0.15] {
            let chin = CGPoint(x: 0.5, y: 0.82)
            func rotate(_ p: CGPoint) -> CGPoint {
                let x = p.x-chin.x, y = p.y-chin.y
                return CGPoint(x: chin.x+x*cos(angle)-y*sin(angle), y: chin.y+x*sin(angle)+y*cos(angle))
            }
            let boundary = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.21, y: 0.48),
                CGPoint(x: 0.27, y: 0.67), CGPoint(x: 0.4, y: 0.78), chin,
                CGPoint(x: 0.6, y: 0.78), CGPoint(x: 0.73, y: 0.67),
                CGPoint(x: 0.79, y: 0.48), CGPoint(x: 0.8, y: 0.2)].map(rotate)
            let contour = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(boundary: boundary,
                jawLeft: boundary[2], jawRight: boundary[6], mouth: rotate(CGPoint(x: 0.5, y: 0.65))))
            let le = rotate(CGPoint(x: 0.38, y: 0.3)), re = rotate(CGPoint(x: 0.62, y: 0.3))
            let analysis = ModelBeautyAnalysis(faces: [.init(left: boundary[1], right: boundary[7],
                chin: chin, leftEye: le, rightEye: re, contour: contour)], texture: nil)
            let old = pixels(ModelBeautyRenderer.apply(image, beauty: .init(slimFace: 1), analysis: analysis, version: 7))
            let guarded = pixels(ModelBeautyRenderer.apply(image, beauty: .init(slimFace: 1), analysis: analysis, version: 8))
            let axis = CGPoint(x: cos(angle), y: -sin(angle))
            for y in 0..<64 { for x in 0..<64 {
                let dx = CGFloat(x)+0.5-chin.x*64, dy = 64-(CGFloat(y)+0.5)-(1-chin.y)*64
                let localY = dx*axis.y-dy*axis.x
                let i = (y*64+x)*4
                if localY > 0 {
                    if old[i] != original[i] || old[i+1] != original[i+1] { legacyNeckChanges += 1 }
                    XCTAssertEqual(Array(guarded[i..<i+4]), Array(original[i..<i+4]),
                                   "The neck below the rotated chin must not be warped")
                }
            } }
            XCTAssertNotEqual(guarded, original, "The lower jaw must still narrow")
        }
        XCTAssertGreaterThan(legacyNeckChanges, 0, "This fixture must expose the previous neck deformation")
    }

    func testCapturedTouliangToneReplaysTheVisiblePreviewStrength() throws {
        let tone = Data([174, 162, 168, 255])
        let source = CIImage(color: CIColor(red: 0.36, green: 0.30, blue: 0.24))
            .cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
        let recipe = CameraRecipe.neutral
        var stack = EditStack(recipeId: recipe.id, beauty: .init(brighten: 0.8), tweaks: ["beauty.modelVersion": 7])
        stack.capturedTouliangTone = tone
        let decoded = try JSONDecoder().decode(EditStack.self, from: JSONEncoder().encode(stack))
        XCTAssertEqual(decoded.capturedTouliangTone, tone)
        let pipeline = ImagePipeline()
        let fromPhoto = try XCTUnwrap(pipeline.analyzeBeauty(source, recipe: recipe, stack: decoded, quality: .full))
        let fromPreview = ModelBeautyAnalysis(faces: [], texture: nil).usingCapturedTone(tone)
        let captured = pixels(pipeline.process(source, recipe: recipe, stack: decoded, quality: .full, beautyAnalysis: fromPhoto))
        let visible = pixels(pipeline.process(source, recipe: recipe, stack: stack, beautyAnalysis: fromPreview))
        XCTAssertEqual(captured, visible)
        XCTAssertGreaterThan(captured[0], pixels(source)[0])
    }
}
