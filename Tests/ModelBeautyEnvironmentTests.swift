import CoreImage
import XCTest
@testable import OKMoment

final class ModelBeautyEnvironmentTests: XCTestCase {
    func testAnalysisWaitsForMatchingModelBeautyResult() throws {
        let image=CIImage(color:CIColor(red:0.4,green:0.5,blue:0.6)).cropped(to:CGRect(x:0,y:0,width:64,height:64))
        let stack=EditStack(recipeId:"neutral",beauty:BeautyParams(smooth:0.5),tweaks:["beauty.modelVersion":1])
        let analyzer=EnvironmentAnalysis()
        XCTAssertThrowsError(try analyzer.analyze(source:image,recipe:.neutral,stack:stack))
        let result=try analyzer.analyze(source:image,recipe:.neutral,stack:stack,
                                        beautyAnalysis:ModelBeautyAnalysis(faces:[],texture:nil))
        XCTAssertGreaterThan(result.rendered.sampleCount,0)
    }
}
