import XCTest

final class BancoTests: XCTestCase {
    func testBrowsingAndOpeningTheSelectedEdition() {
        let app = XCUIApplication()
        app.launchArguments.append("--ui-test-banco")
        app.launch()
        XCTAssertTrue(app.staticTexts["Vinile A1"].waitForExistence(timeout: 12))
        let first = app.buttons["Blue Lights (Volume 1)"]
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        let cabinet = XCTAttachment(screenshot: app.screenshot())
        cabinet.name = "Banco copertine"; cabinet.lifetime = .keepAlways
        add(cabinet)
        app.buttons["Copertina successiva"].tap()
        XCTAssertTrue(app.buttons["The African Beat"].waitForExistence(timeout: 4))
        app.buttons["Copertina precedente"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        app.buttons["Apri edizione"].tap()
        XCTAssertTrue(app.staticTexts["Scaletta"].waitForExistence(timeout: 4))
        app.buttons["Alla collezione"].tap()
        XCTAssertTrue(first.exists)
        app.buttons["Copertina precedente"].tap()
        XCTAssertFalse(first.exists)
    }
}
