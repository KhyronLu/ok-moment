#if canImport(UIKit)
import XCTest
import CoreImage
import UIKit
@testable import OKMoment

@MainActor
final class ViewfinderServicesTests: XCTestCase {
    func testDemoProducesOriginalAndFourSameFrameLooksWithoutInventedRecommendation() async throws {
        let recipes = try RecipeLibrary.load()
        XCTAssertEqual(Set(recipes.map(\.id)), Set([
            "original_srgb_v1",
            "colorstyle_20261108_fuji_nc", "colorstyle_20261108_fuji_cc",
            "colorstyle_20261108_ricoh_neg", "colorstyle_20261108_ricoh_posi"
        ]))
        let service = ViewfinderServices(recipes: recipes)
        defer { service.setActive(false) }
        service.setActive(true)
        service.setCropAspect(3 / 4)
        let input = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: CGRect(x: 7, y: 13, width: 320, height: 240))
        service.setDemoImage(input, beauty: .zero)
        for _ in 0..<200 where service.thumbnails.count != recipes.count {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(Set(service.thumbnails.keys), Set(recipes.map(\.id)))
        XCTAssertEqual(service.thumbnails.count, 5)
        XCTAssertNil(service.recommendation)
        for image in service.thumbnails.values {
            let cg = try XCTUnwrap(image.cgImage)
            XCTAssertEqual(cg.width, 96)
            XCTAssertEqual(cg.height, 128)
            XCTAssertEqual(image.imageOrientation, .up)
        }
        let first = try XCTUnwrap(service.thumbnails["colorstyle_20261108_fuji_nc"]?.pngData())
        let last = try XCTUnwrap(service.thumbnails["colorstyle_20261108_ricoh_posi"]?.pngData())
        XCTAssertNotEqual(first, last)
        let original = try XCTUnwrap(service.thumbnails["original_srgb_v1"]?.cgImage)
        // Beauty is explicitly zero for this no-LUT comparison. Personal beauty
        // remains independent and is not disabled when Original is selected.
        // The input is spatially constant, so a one-pixel unstyled reference
        // checks the entire original thumbnail without duplicating crop/scale code.
        let reference = try XCTUnwrap(ImagePipeline.shared.context.createCGImage(
            input, from: CGRect(x: 7, y: 13, width: 1, height: 1),
            format: .RGBA8, colorSpace: ImagePipeline.shared.colorSpace))
        let referenceBytes = try XCTUnwrap(reference.dataProvider?.data) as Data
        let originalBytes = try XCTUnwrap(original.dataProvider?.data) as Data
        XCTAssertEqual(original.bitsPerPixel, 32)
        var maximumDifference = 0
        for y in 0..<original.height {
            for x in 0..<original.width {
                for channel in 0..<4 {
                    let offset = y * original.bytesPerRow + x * 4 + channel
                    maximumDifference = max(maximumDifference,
                        abs(Int(originalBytes[offset]) - Int(referenceBytes[channel])))
                }
            }
        }
        XCTAssertLessThanOrEqual(maximumDifference, 1, "Original must show this frame without a LUT")
        XCTAssertNotEqual(try XCTUnwrap(service.thumbnails["original_srgb_v1"]?.pngData()), first)
        service.setDemoImage(input, beauty: BeautyParams(brighten: 0.5))
        service.setActive(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(service.thumbnails.isEmpty, "An in-flight job cannot republish after suspension")
        XCTAssertNil(service.recommendation)
    }
}
#endif
