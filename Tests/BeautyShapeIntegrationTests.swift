import CoreImage
import Foundation
import XCTest
@testable import OKMoment

final class BeautyShapeIntegrationTests: XCTestCase {
    private struct Samples: Decodable {
        struct Sample: Decodable { let width: CGFloat, height: CGFloat; let points282: [[CGFloat]] }
        let cases: [Sample]
    }
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private lazy var context = CIContext(options: [.workingColorSpace: color, .outputColorSpace: color])

    private func sample() throws -> (ModelBeautyAnalysis, CGFloat) {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: Self.self)
        #endif
        let url = try XCTUnwrap(bundle.url(forResource: "paji_thin_face_cpu_golden", withExtension: "json"))
        let input = try JSONDecoder().decode(Samples.self, from: Data(contentsOf: url)).cases[0]
        let points = input.points282.map { CGPoint(x: $0[0]/input.width, y: $0[1]/input.height) }
        let outline = [2,6,10,13,16,19,22,26,30,71,68,67,64].map { points[$0] }
        let contour = try XCTUnwrap(ModelBeautyAnalysis.Face.Contour(boundary: outline, jawLeft: points[10],
            jawRight: points[22], mouth: CGPoint(x: 0.5, y: 0.53)))
        let shape = ModelBeautyAnalysis.Face.ShapeGeometry(points282: points, sdkYawDegrees: 0, sdkRollDegrees: 0)
        let face = ModelBeautyAnalysis.Face(left: points[4], right: points[28], chin: points[16],
            leftEye: CGPoint(x: 0.35, y: 0.28), rightEye: CGPoint(x: 0.65, y: 0.28), contour: contour, shape: shape)
        return (.init(faces: [face], texture: nil), points[16].y)
    }

    private func input() -> CIImage {
        var bytes = [UInt8](repeating: 255, count: 96*128*4)
        for y in 0..<128 { for x in 0..<96 {
            let i = (y*96+x)*4
            bytes[i] = UInt8(x*2); bytes[i+1] = UInt8(y*2)
            bytes[i+2] = (x/5+y/7).isMultiple(of: 2) ? 50 : 210
        } }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: 96*4, size: CGSize(width: 96, height: 128),
                       format: .RGBA8, colorSpace: color)
    }
    private func pixels(_ image: CIImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 96*128*4)
        context.render(image, toBitmap: &bytes, rowBytes: 96*4, bounds: CGRect(x: 0,y: 0,width: 96,height: 128),
                       format: .RGBA8, colorSpace: color)
        return bytes
    }

    func testOldBeautyJSONDefaultsNewFeaturesToZero() throws {
        let json = Data(#"{"smooth":0.2,"slimFace":0.6,"brighten":0.4}"#.utf8)
        let old = try JSONDecoder().decode(BeautyParams.self, from: json)
        XCTAssertEqual(old, .init(smooth: 0.2, slimFace: 0.6, brighten: 0.4))
        XCTAssertEqual(old.thinFace, 0); XCTAssertEqual(old.headFrame, 0)
    }

    func testNewShapesRenderIndependentlyInLiveAndFullPipelineWithNeckFixed() throws {
        let (analysis, chinY) = try sample(), source = input(), unchanged = pixels(source)
        let pipeline = ImagePipeline()
        let amounts: [BeautyParams] = [.init(thinFace: 1), .init(headFrame: 1), .init(thinFace: 0.7, headFrame: 0.8)]
        for version in [8, 9, 10, 11] {
            var results: [[UInt8]] = []
            for beauty in amounts {
                let stack = EditStack(recipeId: CameraRecipe.neutral.id, recipeStrength: 0, beauty: beauty,
                                     tweaks: ["beauty.modelVersion": Float(version)])
                XCTAssertTrue(ModelBeautyRenderer.supports(beauty, version: version))
                let live = pixels(pipeline.process(source, recipe: .neutral, stack: stack, quality: .preview, beautyAnalysis: analysis))
                let full = pixels(pipeline.process(source, recipe: .neutral, stack: stack, quality: .full, beautyAnalysis: analysis))
                XCTAssertEqual(live, full, "Same source geometry and settings must render consistently")
                XCTAssertNotEqual(live, unchanged, "Both independent controls must reach the renderer")
                // V10 deliberately lets the upper neck follow the narrowed
                // face, and pins the lower neck instead of the whole chin plane.
                let anchor = version >= 10 ? chinY+max(0.3*96*0.6,(chinY-0.28)*128*0.35)/128 : chinY
                let start = Int(ceil(anchor*128))*96*4
                XCTAssertLessThan(start, unchanged.count)
                XCTAssertEqual(Array(live[start...]), Array(unchanged[start...]), "The lower neck must remain geometrically fixed")
                results.append(live)
            }
            XCTAssertNotEqual(results[0], results[1], "Head-frame and thin-face are different operators")
        }
    }

    func testShapeParametersSaveWithoutMutatingOriginalOrCapturedSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try CaptureStore(root: root)
        let original = Data([0x4f,0x4b,0x38])
        let stack = EditStack(recipeId: "neutral", beauty: .init(thinFace: 0.65, headFrame: 0.4),
                              tweaks: ["beauty.modelVersion": 8])
        var record = try await store.save(original: original, stack: stack, recipe: .neutral)
        record.stack.beauty.thinFace = 0.1
        record.stack.beauty.headFrame = 0.85
        try await store.update(record)
        let records = try await store.records()
        let saved = try XCTUnwrap(records.first)
        XCTAssertEqual(saved.capturedStack, stack)
        XCTAssertEqual(saved.stack.beauty.headFrame, 0.85)
        XCTAssertEqual(saved.stack.beauty.thinFace, 0.1)
        let bytes = try await store.original(for: saved)
        XCTAssertEqual(bytes, original)
    }

    func testLiveTransitionsKeepFullShapeAndPoseTogether() throws {
        let (old, _) = try sample()
        let face = try XCTUnwrap(old.faces.first)
        let shape = try XCTUnwrap(face.shape)
        func shift(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x+0.002, y: point.y) }
        let moved = ModelBeautyAnalysis.Face(left: shift(face.left), right: shift(face.right), chin: shift(face.chin),
            leftEye: shift(face.leftEye), rightEye: shift(face.rightEye), contour: face.contour,
            shape: .init(points282: shape.points282.map(shift), sdkYawDegrees: 6, sdkRollDegrees: 2))
        let current = ModelBeautyAnalysis(faces: [moved], texture: nil)
        let middle = try XCTUnwrap(current.transitioning(from: old, fraction: 0.5).faces.first?.shape)
        XCTAssertEqual(middle.points282.count, 282)
        XCTAssertEqual(middle.points282[100].x, shape.points282[100].x+0.001, accuracy: 1e-7)
        XCTAssertEqual(middle.sdkYawDegrees, 3); XCTAssertEqual(middle.sdkRollDegrees, 1)
        let filtered = try XCTUnwrap(current.stabilizingLiveGeometry(previous: old, interval: 0.2,
            slimStrength: 1).faces.first?.shape)
        XCTAssertGreaterThan(filtered.sdkYawDegrees, 0)
        XCTAssertLessThan(filtered.sdkYawDegrees, 6)
        let fraction = (filtered.points282[100].x-shape.points282[100].x)/0.002
        XCTAssertEqual(Double(filtered.sdkYawDegrees)/6, fraction, accuracy: 1e-6)
        let retained = current.configured(faces: true, texture: false).usingCapturedTone(Data(repeating: 128, count: 4))
        XCTAssertEqual(retained.faces.first?.shape?.points282, moved.shape?.points282)
        let fading = try XCTUnwrap(ModelBeautyAnalysis(faces: [], texture: nil)
            .transitioning(from: current, fraction: 0.5).faces.first)
        XCTAssertEqual(fading.gain, 0.5)
        XCTAssertEqual(fading.shape?.sdkYawDegrees, 6)
    }
}
