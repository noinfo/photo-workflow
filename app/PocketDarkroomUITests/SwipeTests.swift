import XCTest

final class SwipeTests: XCTestCase {
    @MainActor func testSwipingShowsTheNextPhoto() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssert(app.navigationBars["DEMO1"].waitForExistence(timeout: 60), app.debugDescription)
        app.swipeLeft()
        XCTAssert(app.navigationBars["DEMO2"].waitForExistence(timeout: 10), app.debugDescription)
        app.swipeRight()
        XCTAssert(app.navigationBars["DEMO1"].waitForExistence(timeout: 10), app.debugDescription)
    }
}
