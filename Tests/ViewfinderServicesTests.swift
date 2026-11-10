#if canImport(UIKit)
import XCTest
import CoreImage
import UIKit
@testable import OKMoment

@MainActor
final class ViewfinderServicesTests: XCTestCase {
    func testDemoProducesFiveSameFrameLooksWithoutInventedRecommendation() async throws {
        let recipes = ["portra", "ccd", "gr", "chrome", "mono"].enumerated().map { index, id in
            var recipe = CameraRecipe.neutral
            recipe.id = id; recipe.name = id; recipe.warmth = Float(index) * 0.2
            recipe.defaultStrength = 1
            return recipe
        }
        let service = ViewfinderServices(recipes: recipes)
        service.setActive(true)
        service.setCropAspect(3 / 4)
        let input = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6))
            .cropped(to: CGRect(x: 7, y: 13, width: 320, height: 240))
        service.setDemoImage(input, beauty: .zero)
        for _ in 0..<200 where service.thumbnails.count != 5 {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(Set(service.thumbnails.keys), Set(recipes.map(\.id)))
        XCTAssertNil(service.recommendation)
        for image in service.thumbnails.values {
            let cg = try XCTUnwrap(image.cgImage)
            XCTAssertEqual(cg.width, 96)
            XCTAssertEqual(cg.height, 128)
            XCTAssertEqual(image.imageOrientation, .up)
        }
        let first = try XCTUnwrap(service.thumbnails["portra"]?.pngData())
        let last = try XCTUnwrap(service.thumbnails["mono"]?.pngData())
        XCTAssertNotEqual(first, last)
        service.setDemoImage(input, beauty: BeautyParams(brighten: 0.5))
        service.setActive(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(service.thumbnails.isEmpty, "An in-flight job cannot republish after suspension")
        XCTAssertNil(service.recommendation)
    }
}
#endif
