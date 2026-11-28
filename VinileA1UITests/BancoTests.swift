import XCTest

final class BancoTests: XCTestCase {
    private func navigationButton(_ app: XCUIApplication, section: String, label: String) -> XCUIElement {
        let sidebar = app.buttons["side-nav-\(section)"]
        return sidebar.exists ? sidebar : app.buttons[label]
    }

    func testDuoSidebarChangesSectionsAtDisplayEdge() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let window = app.windows.firstMatch
        let search = app.buttons["side-nav-Cerca"]
        guard window.frame.width >= 430 && window.frame.height < 750 else {
            throw XCTSkip("Richiede una configurazione con navigazione laterale")
        }
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let origin = window.coordinate(withNormalizedOffset: .zero)
        // Measure from the display edge so moving both the button and its hit area fails the test.
        func touch(_ section: String, row: Int, horizontalOffset: CGFloat = 0) {
            let button = app.buttons["side-nav-\(section)"]
            let x = window.frame.width - 39
            let y = window.frame.height - 40 - 28 - CGFloat(3 - row) * 64
            XCTAssertEqual(button.frame.midX, window.frame.minX + x, accuracy: 1)
            XCTAssertEqual(button.frame.midY, window.frame.minY + y, accuracy: 1)
            origin.withOffset(CGVector(dx: x + horizontalOffset, dy: y)).tap()
        }
        touch("Cerca", row: 1)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 8))
        touch("Wishlist", row: 2, horizontalOffset: 32)
        XCTAssertTrue(app.staticTexts["The African Beat"].firstMatch.waitForExistence(timeout: 8))
        touch("Profilo", row: 3, horizontalOffset: -32)
        XCTAssertTrue(app.buttons["languagePicker"].waitForExistence(timeout: 8))
        touch("Collezione", row: 0)
        XCTAssertTrue(app.buttons["Blue Lights (Volume 1)"].waitForExistence(timeout: 8))
    }

    func testAppCanSaveAndReadKeychainCredentials() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-keychain"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Keychain round-trip succeeded"].waitForExistence(timeout: 10))
    }

    func testLoginRemainsUsableWithLargeEnglishText() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-login", "--reset-language", "-AppleLanguages", "(en)",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Your jukebox"].waitForExistence(timeout: 10))
        let signIn = app.buttons["Sign in with Discogs"]
        if !signIn.isHittable { app.swipeUp() }
        XCTAssertTrue(signIn.isHittable)
        app.swipeUp()
        XCTAssertTrue(app.links["Create a Discogs account"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.links["Reset password"].exists)
    }
    func testLoginDemoSwipesBetweenTwoRecords() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-login", "--ui-test-demo-fixture", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let demo = app.otherElements["Banco dimostrativo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 12))
        let first = demo.value as? String
        XCTAssertNotNil(first)
        let start = demo.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.40))
        let end = demo.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.40))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertNotEqual(demo.value as? String, first)
    }
    func testLoginDemoRotationKeepsSelectedRecord() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-login", "--ui-test-demo-fixture", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let demo = app.otherElements["Banco dimostrativo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 12))
        let before = demo.value as? String
        let start = demo.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.86))
        let end = demo.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.86))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertEqual(demo.value as? String, before)
        let rotated = XCTAttachment(screenshot: app.screenshot())
        rotated.name = "Banco accesso ruotato"; rotated.lifetime = .keepAlways
        add(rotated)
    }
    func testLoginDemoKeyOpensSelectedEditionAndReturns() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-login", "--ui-test-demo-fixture", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let demo = app.otherElements["Banco dimostrativo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 12))
        demo.coordinate(withNormalizedOffset: CGVector(dx: 0.71, dy: 0.72)).tap()
        XCTAssertEqual(demo.value as? String, "Roots & Herbs")
        demo.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.40)).tap()
        XCTAssertTrue(app.staticTexts["Roots & Herbs"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Edizione Discogs"].exists)
        app.buttons["Chiudi"].tap()
        XCTAssertEqual(demo.value as? String, "Roots & Herbs")
    }
    func testWishlistOpensTheSelectedEdition() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let wishlist = app.buttons["side-nav-Wishlist"]
        if wishlist.exists { wishlist.tap() } else { app.buttons["Wishlist"].tap() }
        let title = app.staticTexts["The African Beat"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        title.tap()
        XCTAssertTrue(app.staticTexts["Scaletta"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["The African Beat"].exists)
    }

    func testCatalogSearchKeepsTheChosenEdition() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap()
        field.typeText("The African Beat\n")
        let result = app.staticTexts["The African Beat"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(app.staticTexts["Scaletta"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["The African Beat"].exists)
    }

    func testBrowsingAndOpeningTheSelectedEdition() {
        let app = XCUIApplication()
        app.launchArguments += ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Jukebox"].waitForExistence(timeout: 12))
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
        navigationButton(app, section: "Profilo", label: "Profile").tap()
        let profile = XCTAttachment(screenshot: app.screenshot())
        profile.name = "Profile English"; profile.lifetime = .keepAlways
        add(profile)
        app.buttons["languagePicker"].tap()
        XCTAssertTrue(app.staticTexts["System · English"].waitForExistence(timeout: 5))
        let languages = XCTAttachment(screenshot: app.screenshot())
        languages.name = "Language sheet"; languages.lifetime = .keepAlways
        add(languages)
        app.buttons["language-option-it"].tap()
        let collection = navigationButton(app, section: "Collezione", label: "Collezione")
        XCTAssertTrue(collection.waitForExistence(timeout: 5))
        collection.tap()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["The African Beat"].exists)
        app.terminate()
        app.launchArguments = ["--ui-test-banco", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 15))
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        app.buttons["languagePicker"].tap()
        app.buttons["language-option-system"].tap()
        XCTAssertTrue(navigationButton(app, section: "Collezione", label: "Collection").waitForExistence(timeout: 5))
    }
    func testUnsupportedSystemLanguageFallsBackToEnglish() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(fr, it)"]
        app.launch()
        XCTAssertTrue(app.buttons["Open edition"].waitForExistence(timeout: 15))
        navigationButton(app, section: "Profilo", label: "Profile").tap()
        app.buttons["languagePicker"].tap()
        XCTAssertTrue(app.staticTexts["System · English"].waitForExistence(timeout: 5))
    }
}
