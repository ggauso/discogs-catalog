import XCTest

final class BancoTests: XCTestCase {
    func testBrowsingAndOpeningTheSelectedEdition() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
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
    func testLanguageFollowsSystemAndPersistsOverride() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.buttons["Open edition"].waitForExistence(timeout: 15))
        app.buttons["Next cover"].tap()
        XCTAssertTrue(app.buttons["The African Beat"].waitForExistence(timeout: 5))
        app.buttons["Profile"].tap()
        let profile = XCTAttachment(screenshot: app.screenshot())
        profile.name = "Profile English"; profile.lifetime = .keepAlways
        add(profile)
        app.buttons["languagePicker"].tap()
        XCTAssertTrue(app.staticTexts["System · English"].waitForExistence(timeout: 5))
        let languages = XCTAttachment(screenshot: app.screenshot())
        languages.name = "Language sheet"; languages.lifetime = .keepAlways
        add(languages)
        app.buttons["language-option-it"].tap()
        XCTAssertTrue(app.buttons["Collezione"].waitForExistence(timeout: 5))
        app.buttons["Collezione"].tap()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["The African Beat"].exists)
        app.terminate()
        app.launchArguments = ["--ui-test-banco", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 15))
        app.buttons["Profilo"].tap()
        app.buttons["languagePicker"].tap()
        app.buttons["language-option-system"].tap()
        XCTAssertTrue(app.buttons["Collection"].waitForExistence(timeout: 5))
    }
    func testUnsupportedSystemLanguageFallsBackToEnglish() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(fr, it)"]
        app.launch()
        XCTAssertTrue(app.buttons["Open edition"].waitForExistence(timeout: 15))
        app.buttons["Profile"].tap()
        app.buttons["languagePicker"].tap()
        XCTAssertTrue(app.staticTexts["System · English"].waitForExistence(timeout: 5))
    }
}
