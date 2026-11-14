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
}
