import XCTest

final class CameraLayoutUITests: XCTestCase {
    func testControlPaddingReceivesRealTouches() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.khyronlu.okmoment")
        app.launchArguments = ["--demo"]
        app.launch()
        let shutter = app.buttons["camera.shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 20))
        let initial = shutter.frame
        // Touch the label padding, rather than using AX activation of text.
        func edgeTap(_ element: XCUIElement) {
            XCTAssertTrue(element.isHittable)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        }
        edgeTap(app.buttons["打开滤镜"])
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 4))
        edgeTap(app.buttons["调色"])
        XCTAssertTrue(app.buttons["曝光"].exists)
        edgeTap(app.buttons["阴影"])
        let slider = app.descendants(matching: .any).matching(identifier: "camera.parameterSlider").firstMatch
        XCTAssertEqual(slider.label, "阴影")
        edgeTap(app.buttons["美颜"])
        edgeTap(app.buttons["头包脸"])
        XCTAssertEqual(slider.label, "头包脸")
        let before = slider.value as? String
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.5)))
        XCTAssertNotEqual(slider.value as? String, before)
        edgeTap(app.buttons["取消"])
        XCTAssertFalse(app.buttons["完成"].exists)
        edgeTap(app.buttons["打开美颜"])
        edgeTap(app.buttons["完成"])
        XCTAssertFalse(app.buttons["完成"].exists)
        XCTAssertEqual(shutter.frame, initial)
        edgeTap(app.buttons["修图，打开本卷"])
        XCTAssertTrue(app.buttons["返回拍照"].waitForExistence(timeout: 5))
        app.buttons["返回拍照"].tap()
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
    }

    func testFixedPreviewAndInlineAdjustments() throws {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.khyronlu.okmoment")
        app.launchArguments = ["--demo"]
        app.launch()
        let shutter = app.buttons["camera.shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 20))
        let initial = shutter.frame
        let preview = app.images["实时相机预览"]
        let initialPreview = preview.frame
        let sections = ["filters", "color", "beauty"]
        let categoryFrames = sections.map { app.buttons["camera.section."+$0].frame }
        func checkDock() {
            for (index, section) in sections.enumerated() {
                let frame = app.buttons["camera.section."+section].frame
                XCTAssertEqual(frame, categoryFrames[index], "Categories must stay fixed in the black dock")
                XCTAssertGreaterThanOrEqual(frame.minY, initialPreview.maxY)
                XCTAssertLessThan(frame.maxY, initial.minY)
            }
        }
        checkDock()
        capture("01-home", app)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label ENDSWITH '配方'")).firstMatch.exists)
        app.buttons["打开滤镜"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 4))
        XCTAssertEqual(shutter.frame, initial, "Opening adjustments must leave the shutter fixed")
        checkDock()
        capture("02-filters", app)
        app.buttons["调色"].tap()
        XCTAssertTrue(app.buttons["曝光"].exists)
        checkDock()
        let slider = app.descendants(matching: .any).matching(identifier: "camera.parameterSlider").firstMatch
        XCTAssertTrue(slider.exists)
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.5)))
        XCTAssertEqual(shutter.frame, initial)
        XCTAssertEqual(preview.frame, initialPreview)
        capture("03-color", app)
        app.buttons["美颜"].tap()
        XCTAssertTrue(app.buttons["瘦脸"].exists)
        checkDock()
        app.buttons["削脸"].tap()
        XCTAssertEqual(slider.label, "削脸")
        app.buttons["头包脸"].tap()
        XCTAssertEqual(slider.label, "头包脸")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
        XCTAssertEqual(shutter.frame, initial)
        XCTAssertEqual(preview.frame, initialPreview)
        capture("04-beauty", app)
        app.buttons["取消"].tap()
        XCTAssertFalse(app.buttons["完成"].exists)
        XCTAssertEqual(shutter.frame, initial)
        XCTAssertEqual(preview.frame, initialPreview)
        capture("05-cancelled", app)
        app.buttons["拍照状态与美颜"].tap()
        app.buttons["削脸"].tap()
        XCTAssertTrue(slider.exists)
        app.buttons["完成"].tap()
        XCTAssertFalse(app.buttons["完成"].exists)
        XCTAssertEqual(shutter.frame, initial)
        XCTAssertEqual(preview.frame, initialPreview)
        app.buttons["修图，打开本卷"].tap()
        XCTAssertTrue(app.buttons["返回拍照"].waitForExistence(timeout: 5))
        capture("06-roll", app)
        app.buttons["返回拍照"].tap()
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCTAssertEqual(shutter.frame, initial)
        XCTAssertEqual(preview.frame, initialPreview)
        // Photographing while the strip is open must remain available.
        app.buttons["拍照状态与美颜"].tap()
        shutter.tap()
        XCTAssertTrue(app.staticTexts["已存入本卷"].waitForExistence(timeout: 15) ||
                      app.staticTexts["已保存到本卷与相册"].waitForExistence(timeout: 10))
        capture("07-shot-with-adjustments", app)
        app.buttons["完成"].tap()
        app.buttons["最近照片，打开本卷"].tap()
        XCTAssertTrue(app.navigationBars["照片"].waitForExistence(timeout: 15) ||
                      app.images["拍摄成片"].waitForExistence(timeout: 15))
        capture("08-latest-photo", app)
    }

    func testAdjustmentLabelsDoNotFocusTheCameraBehindThem() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.khyronlu.okmoment")
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.buttons["camera.shutter"].waitForExistence(timeout: 20))
        let preview = app.images["实时相机预览"]
        let focus = app.descendants(matching: .any).matching(identifier:"camera.focusIndicator").firstMatch
        preview.coordinate(withNormalizedOffset: CGVector(dx:0.5,dy:0.3)).tap()
        XCTAssertTrue(focus.waitForExistence(timeout: 1), "A genuine preview tap must focus")
        let cleared = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:focus)
        XCTAssertEqual(XCTWaiter.wait(for:[cleared],timeout:4),.completed)
        app.buttons["打开美颜"].tap()
        let title = app.staticTexts["瘦脸"].firstMatch
        XCTAssertTrue(title.exists)
        title.tap()
        XCTAssertFalse(focus.exists, "Parameter labels must not send focus taps to the viewfinder")
        app.buttons["完成"].tap()
        XCTAssertFalse(focus.exists)
    }

    private func capture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
