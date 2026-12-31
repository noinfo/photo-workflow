import XCTest

@MainActor
final class SwipeTests: XCTestCase {
    private func openPhoto30(_ orientation: UIDeviceOrientation) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        expect(30, app, wait: 90)
        return app
    }

    private func expect(_ number: Int, _ app: XCUIApplication, wait: Double = 10, line: UInt = #line) {
        XCTAssert(app.navigationBars["DEMO\(number)"].waitForExistence(timeout: wait), app.debugDescription, line: line)
    }

    /// As a finger does it: across half the screen, not a flick.
    private func drag(_ app: XCUIApplication, from: Double, to: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5)).press(
            forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.5)),
            withVelocity: 600, thenHoldForDuration: 0
        )
    }

    private func swipeAround(_ orientation: UIDeviceOrientation) {
        let app = openPhoto30(orientation)
        app.swipeLeft()
        expect(31, app)
        drag(app, from: 0.8, to: 0.2)
        expect(32, app)
        drag(app, from: 0.2, to: 0.8)
        expect(31, app)
        // Comparing must not leave anything behind that stops the next swipe.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1)
        drag(app, from: 0.8, to: 0.2)
        expect(32, app)
        // Zoomed in, a drag moves the photo and not the page.
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.doubleTap()
        drag(app, from: 0.7, to: 0.4)
        XCTAssertFalse(app.navigationBars["DEMO33"].waitForExistence(timeout: 3), app.debugDescription)
        middle.doubleTap()
        drag(app, from: 0.8, to: 0.2)
        expect(33, app)
    }

    func testSharingSelectedPhotos() {
        let app = openPhoto30(.portrait)
        app.navigationBars["DEMO30"].buttons.firstMatch.tap()
        app.buttons["Select"].tap()
        for number in ["02", "03"] {
            let tile = app.buttons["demo\(number), RAW and JPEG"]
            XCTAssert(tile.waitForExistence(timeout: 10), app.debugDescription)
            tile.tap()
        }
        app.buttons["Share 2"].tap()
        app.buttons["Full size"].tap()
        let sheet = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN %@", ["ActivityListView", "UIActivityContentView"])
        ).firstMatch
        XCTAssert(sheet.waitForExistence(timeout: 30), app.debugDescription)
    }

    func testSwipingUpright() { swipeAround(.portrait) }
    func testSwipingSideways() { swipeAround(.landscapeLeft) }
}
