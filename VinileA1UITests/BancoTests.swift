import XCTest

final class BancoTests: XCTestCase {
    func testBrowsingInTheCabinetAndLoadingTheSameEdition() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Vinile A1"].waitForExistence(timeout: 12))
        let first = app.buttons["Blue Lights (Volume 1)"]
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        let cabinet = XCTAttachment(screenshot: app.screenshot())
        cabinet.name = "Banco copertine"; cabinet.lifetime = .keepAlways
        add(cabinet)
        // Portrait iPhone: drag across the left sleeve, then tap a physical preset.
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        point(0.42,0.38).press(forDuration: 0.12, thenDragTo: point(0.18,0.38))
        XCTAssertTrue(app.buttons["The African Beat"].waitForExistence(timeout: 4))
        point(0.28,0.48).tap()
        XCTAssertTrue(first.waitForExistence(timeout: 4))
        app.buttons["Carica disco"].tap()
        XCTAssertTrue(app.staticTexts["Sul piatto"].waitForExistence(timeout: 4))
        let onPlatter = XCTAttachment(screenshot: app.screenshot())
        onPlatter.name = "Banco sul piatto"; onPlatter.lifetime = .keepAlways
        add(onPlatter)
        app.buttons["Torna alle copertine"].tap()
        XCTAssertTrue(first.exists)
        app.buttons["Copertina precedente"].tap()
        XCTAssertTrue(app.staticTexts["300 di 300"].exists)
    }
}
