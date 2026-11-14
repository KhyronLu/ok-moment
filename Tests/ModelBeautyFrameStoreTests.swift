#if os(iOS)
import CoreVideo
import XCTest
@testable import OKMoment

final class ModelBeautyFrameStoreTests: XCTestCase {
    func testBeautyCacheIsDiscardedWhenParametersOrFramesAreInvalidated() throws {
        let store=FrameStore();var pb:CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault,8,8,kCVPixelFormatType_32BGRA,nil,&pb),kCVReturnSuccess)
        var stack=EditStack(recipeId:"neutral",beauty:BeautyParams(smooth:0.4))
        store.update(recipe:.neutral,stack:stack);store.updateFrame(try XCTUnwrap(pb))
        let analysis=ModelBeautyAnalysis(faces:[],texture:nil)
        let epoch = try XCTUnwrap(store.snapshot()).epoch
        store.updateBeauty(analysis,for:stack,epoch:epoch)
        XCTAssertNotNil(store.snapshot()?.beautyAnalysis)
        stack.beauty.smooth=0.8;store.update(recipe:.neutral,stack:stack)
        XCTAssertNil(store.snapshot()?.beautyAnalysis)
        store.updateBeauty(analysis,for:stack,epoch:epoch);store.clear()
        XCTAssertNil(store.snapshot())
        store.updateFrame(try XCTUnwrap(pb));store.updateBeauty(analysis,for:stack,epoch:epoch)
        XCTAssertNil(store.snapshot()?.beautyAnalysis)
    }
}
#endif
