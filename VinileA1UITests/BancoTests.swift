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
        let wishlistScreenshot = XCTAttachment(screenshot: app.screenshot())
        wishlistScreenshot.name = "Wishlist"; wishlistScreenshot.lifetime = .keepAlways; add(wishlistScreenshot)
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

    func testSearchDistinguishesTwoPressings() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Midnight Blue\n")
        let mono = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BLP 4123")).firstMatch
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(mono.waitForExistence(timeout: 10))
        XCTAssertTrue(stereo.exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Ricerca due stampe"; screenshot.lifetime = .keepAlways; add(screenshot)
        stereo.tap()
        XCTAssertTrue(app.staticTexts["BST 84123"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Confronta le versioni"].exists)
        let addButton = app.buttons["Aggiungi alla collezione"].firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 8))
        let detailScreenshot = XCTAttachment(screenshot: app.screenshot())
        detailScreenshot.name = "Azioni della stampa"; detailScreenshot.lifetime = .keepAlways; add(detailScreenshot)
        addButton.tap()
        XCTAssertTrue(app.navigationBars["Aggiungi copia"].waitForExistence(timeout: 8))
        let folderScreenshot = XCTAttachment(screenshot: app.screenshot())
        folderScreenshot.name = "Scelta cartella"; folderScreenshot.lifetime = .keepAlways; add(folderScreenshot)
        app.buttons["Aggiungi alla collezione"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Copia aggiunta"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Senza categoria"].exists)
        let confirmation = XCTAttachment(screenshot: app.screenshot())
        confirmation.name = "Conferma copia"; confirmation.lifetime = .keepAlways; add(confirmation)
        app.buttons["Cerca un altro disco"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 8))
        let recentScreenshot = XCTAttachment(screenshot: app.screenshot())
        recentScreenshot.name = "Ricerche recenti"; recentScreenshot.lifetime = .keepAlways; add(recentScreenshot)
    }

    func testDuoClosedReturnsToSearchResults() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        guard navigation.waitForExistence(timeout: 10) else { throw XCTSkip("Richiede la barra laterale del Duo") }
        navigation.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10))
        stereo.tap()
        let back = app.buttons["Ai risultati"]
        guard back.waitForExistence(timeout: 5) else { throw XCTSkip("Richiede il display Duo chiuso") }
        back.tap()
        XCTAssertTrue(stereo.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Midnight Blue")
    }

    func testDuoClosedReturnsFromComparedEdition() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-versions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        guard navigation.waitForExistence(timeout: 10) else { throw XCTSkip("Richiede la barra laterale del Duo") }
        if app.frame.width >= 600 { throw XCTSkip("Richiede il display Duo chiuso") }
        navigation.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
        let compare = app.buttons["Confronta le versioni"]
        XCTAssertTrue(compare.waitForExistence(timeout: 8)); compare.tap()
        let cd = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "7243 4 95335 2 3")).firstMatch
        XCTAssertTrue(cd.waitForExistence(timeout: 8))
        let listBack = app.buttons["Ai risultati"]
        XCTAssertTrue(listBack.waitForExistence(timeout: 5)); listBack.tap()
        XCTAssertTrue(stereo.waitForExistence(timeout: 8)); stereo.tap()
        XCTAssertTrue(compare.waitForExistence(timeout: 8)); compare.tap()
        XCTAssertTrue(cd.waitForExistence(timeout: 8)); cd.tap()
        let back = app.buttons["Ai risultati"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(stereo.waitForExistence(timeout: 8))
        XCTAssertEqual(field.value as? String, "Midnight Blue")
    }

    func testDuoOpenEditingQueryClearsComparedVersions() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-versions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        guard navigation.waitForExistence(timeout: 10), app.frame.width >= 600 else { throw XCTSkip("Richiede il display Duo aperto") }
        navigation.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
        let compare = app.buttons["Confronta le versioni"]
        XCTAssertTrue(compare.waitForExistence(timeout: 8)); compare.tap()
        let cd = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "7243 4 95335 2 3")).firstMatch
        XCTAssertTrue(cd.waitForExistence(timeout: 8))
        field.tap(); field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 13) + "Blur")
        XCTAssertEqual(field.value as? String, "Blur")
        XCTAssertFalse(cd.exists)
        XCTAssertTrue(app.staticTexts["Seleziona un’edizione"].waitForExistence(timeout: 8))
    }

    func testDuoOpenChoosingAnotherResultReplacesComparedEdition() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-versions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        guard navigation.waitForExistence(timeout: 10), app.frame.width >= 600 else { throw XCTSkip("Richiede il display Duo aperto") }
        navigation.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
        let compare = app.buttons["Confronta le versioni"]
        XCTAssertTrue(compare.waitForExistence(timeout: 8)); compare.tap()
        let cd = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "7243 4 95335 2 3")).firstMatch
        XCTAssertTrue(cd.waitForExistence(timeout: 8)); cd.tap()
        XCTAssertTrue(app.staticTexts["Blue Note · 7243 4 95335 2 3"].waitForExistence(timeout: 8))
        let mono = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BLP 4123")).firstMatch
        XCTAssertTrue(mono.waitForExistence(timeout: 8)); mono.tap()
        XCTAssertTrue(app.staticTexts["Blue Note · BLP 4123"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Blue Note · 7243 4 95335 2 3"].exists)
    }

    func testSearchShowsWishlistConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10))
        stereo.tap()
        let wish = app.buttons["Aggiungi alla wishlist"]
        XCTAssertTrue(wish.waitForExistence(timeout: 8))
        wish.tap()
        XCTAssertTrue(app.staticTexts["Aggiunto alla wishlist"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["BST 84123"].exists)
        app.buttons["Cerca un altro disco"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
    }

    func testUncertainCopyRequiresCheckingBeforeConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-copy-timeout", "--ui-test-reset-copy-timeout", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
        let add = app.buttons["Aggiungi alla collezione"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8)); add.tap()
        XCTAssertTrue(app.navigationBars["Aggiungi copia"].waitForExistence(timeout: 8))
        app.buttons["Aggiungi alla collezione"].firstMatch.tap()
        let check = app.buttons["Verifica le copie"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Aggiungi alla collezione"].firstMatch.isHittable)
        check.tap()
        let confirm = app.buttons["Conferma la copia"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "12345")).firstMatch.exists)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Copia aggiunta"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["BST 84123"].exists)
    }

    func testUncertainCopySurvivesAppRelaunch() {
        let app = XCUIApplication()
        let fixtureArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-copy-timeout", "--reset-language", "-AppleLanguages", "(it)"]
        app.launchArguments = fixtureArguments + ["--ui-test-reset-copy-timeout"]
        app.launch()

        func openCopySheet() {
            let navigation = app.buttons["side-nav-Cerca"]
            if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 12)); field.tap(); field.typeText("Midnight Blue\n")
            let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
            XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
            let add = app.buttons["Aggiungi alla collezione"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 8)); add.tap()
            XCTAssertTrue(app.navigationBars["Aggiungi copia"].waitForExistence(timeout: 8))
        }

        openCopySheet()
        app.buttons["Aggiungi alla collezione"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Verifica le copie"].waitForExistence(timeout: 8))
        app.terminate()
        app.launchArguments = fixtureArguments
        app.launch()
        openCopySheet()
        let check = app.buttons["Verifica le copie"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Aggiungi alla collezione"].firstMatch.isHittable)
        check.tap()
        let confirm = app.buttons["Conferma la copia"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8)); confirm.tap()
        XCTAssertTrue(app.staticTexts["Copia aggiunta"].waitForExistence(timeout: 8))
    }

    func testLateWishlistReadDoesNotUndoNewWish() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-wants-race", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
        let wish = app.buttons["Aggiungi alla wishlist"]
        XCTAssertTrue(wish.waitForExistence(timeout: 8)); wish.tap()
        XCTAssertTrue(app.staticTexts["Aggiunto alla wishlist"].waitForExistence(timeout: 8))
        app.buttons["Chiudi"].tap()
        XCTAssertTrue(app.staticTexts["In wishlist"].waitForExistence(timeout: 8))
        // The fixture's first, empty snapshot arrives after the addition.
        Thread.sleep(forTimeInterval: 26)
        XCTAssertTrue(app.staticTexts["In wishlist"].exists)
        XCTAssertFalse(wish.isEnabled)
    }

    func testChangingQueryDiscardsLateSearchResults() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-race", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Slow\n")
        XCTAssertTrue(app.staticTexts["Ricerca su Discogs"].waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "Fast\n")
        XCTAssertTrue(app.staticTexts["Fast Album"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 9)
        XCTAssertTrue(app.staticTexts["Fast Album"].exists)
        XCTAssertFalse(app.staticTexts["Slow Album"].exists)
        field.tap(); field.typeText("X")
        XCTAssertFalse(app.staticTexts["Fast Album"].exists)
    }

    func testSearchRetriesTheFailedPageWithoutDuplicateEditions() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-pages", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Midnight Blue\n")
        XCTAssertTrue(app.staticTexts["Prima stampa"].waitForExistence(timeout: 10))
        app.buttons["Carica altri risultati"].tap()
        let retry = app.buttons["Riprova"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Prima stampa"].exists)
        retry.tap()
        XCTAssertTrue(app.staticTexts["Seconda stampa"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Prima stampa").count, 1)
        XCTAssertEqual(app.staticTexts.matching(identifier: "Seconda stampa").count, 1)
        XCTAssertFalse(app.buttons["Carica altri risultati"].exists)
    }

    func testVersionDetailKeepsTheChosenArtistAndFormat() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-versions", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        field.tap(); field.typeText("Midnight Blue\n")
        let stereo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(stereo.waitForExistence(timeout: 10)); stereo.tap()
        let compare = app.buttons["Confronta le versioni"]
        XCTAssertTrue(compare.waitForExistence(timeout: 8)); compare.tap()
        let cd = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "7243 4 95335 2 3")).firstMatch
        XCTAssertTrue(cd.waitForExistence(timeout: 8))
        XCTAssertTrue(cd.label.contains("CD, Album"))
        cd.tap()
        XCTAssertTrue(app.staticTexts["Kenny Burrell"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "CD, Album")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Chitlins Con Carne"].exists)
    }

    func testReleaseWithoutMasterRemainsActionable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-versions", "--ui-test-no-master", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12)); field.tap(); field.typeText("Midnight Blue\n")
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10)); result.tap()
        XCTAssertTrue(app.staticTexts["Chitlins Con Carne"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Confronta le versioni"].exists)
        XCTAssertTrue(app.buttons["Aggiungi alla collezione"].exists)
        XCTAssertTrue(app.buttons["Aggiungi alla wishlist"].exists)
    }

    func testReleaseMasterOverridesEmptySearchMaster() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-search-editions", "--ui-test-versions", "--ui-test-master-zero", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Cerca"]
        if navigation.exists { navigation.tap() } else { app.buttons.matching(identifier: "Cerca").element(boundBy: 1).tap() }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12)); field.tap(); field.typeText("Midnight Blue\n")
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "BST 84123")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10)); result.tap()
        XCTAssertTrue(app.staticTexts["Chitlins Con Carne"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Confronta le versioni"].exists)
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
