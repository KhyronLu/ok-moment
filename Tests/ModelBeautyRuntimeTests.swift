#if os(iOS)
import CoreImage
import XCTest
@testable import OKMoment

final class ModelBeautyRuntimeTests: XCTestCase {
    func testBundledModelsAnalyzeAndRender() throws {
        let color = CGColorSpace(name:CGColorSpace.sRGB)!
        let width=320,height=240
        var bytes=[UInt8](repeating:255,count:width*height*4)
        for y in 0..<height { for x in 0..<width {
            let i=(y*width+x)*4; bytes[i]=UInt8(x%256);bytes[i+1]=UInt8(y%256);bytes[i+2]=120
        } }
        let image=CIImage(bitmapData:Data(bytes),bytesPerRow:width*4,size:CGSize(width:width,height:height),format:.RGBA8,colorSpace:color)
        let beauty=BeautyParams(smooth:0.5,slimFace:0.5,brighten:0.5)
        XCTAssertTrue(ModelBeautyRenderer.supports(beauty))
        let start=ProcessInfo.processInfo.systemUptime
        let analysis=try ModelBeautyAnalyzer.shared.analyze(image,beauty:beauty,preview:true)
        print("OK_MODEL_BEAUTY_ANALYSIS_SECONDS=\(ProcessInfo.processInfo.systemUptime-start)")
        XCTAssertEqual(analysis.texture?.count,288*384*4)
        let output=ModelBeautyRenderer.apply(image,beauty:beauty,analysis:analysis)
        let context=CIContext()
        XCTAssertNotNil(context.createCGImage(output,from:output.extent))
        let jpeg=try XCTUnwrap(context.jpegRepresentation(of:image,colorSpace:color))
        for version:Float in [1,2,3,4,5,6,7,8,9,10,11] {
            let stack=EditStack(recipeId:"neutral",beauty:beauty,tweaks:["beauty.modelVersion":version])
            let stats=try EnvironmentAnalysis.analyze(data:jpeg,recipe:.neutral,stack:stack)
            XCTAssertGreaterThan(stats.rendered.sampleCount,0)
            let encoded=try ImagePipeline.shared.jpegData(source:jpeg,recipe:.neutral,stack:stack)
            XCTAssertFalse(encoded.isEmpty)
        }
    }
}
#endif
