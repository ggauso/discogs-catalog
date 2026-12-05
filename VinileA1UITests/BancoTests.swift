import XCTest

final class BancoTests: XCTestCase {
    func testLateRevokedSearchCannotSignOutNewAccount() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-account-switch", "--ui-test-account-read-race"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Letture isolate"].waitForExistence(timeout: 20))
    }

    func testRevokedSessionDuringCopyFieldsReturnsToLogin() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked-fields", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 15))
        app.buttons["Apri edizione"].tap()
        XCTAssertTrue(app.buttons["Note della copia"].waitForExistence(timeout: 10))
        app.buttons["Note della copia"].tap()
        XCTAssertTrue(app.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testRevokedSessionDuringSearchReturnsToLogin() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked-search", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let searchTab = app.tabBars.buttons["Cerca"]
        XCTAssertTrue(searchTab.waitForExistence(timeout: 15))
        searchTab.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Midnight Blue\n")
        XCTAssertTrue(app.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testRevokedWriteSignsOutDuringWishlistAddition() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked-write", "--ui-test-revoked-add-want", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let searchTab = app.tabBars.buttons["Cerca"]
        XCTAssertTrue(searchTab.waitForExistence(timeout: 15))
        searchTab.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap(); field.typeText("Midnight Blue\n")
        let result = app.staticTexts["Kenny Burrell - Midnight Blue"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        let add = app.buttons["Aggiungi alla wishlist"]
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        add.tap()
        XCTAssertTrue(app.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testRevokedWriteSignsOutDuringCopyRemoval() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked-write", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 15))
        app.buttons["Apri edizione"].tap()
        app.buttons["Rimuovi questa copia"].tap()
        app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testRevokedWriteSignsOutDuringWishlistRemoval() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked-write", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        navigationButton(app, section: "Wishlist", label: "Wishlist").tap()
        let title = app.staticTexts["Midnight Blue"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        title.tap()
        app.buttons["Rimuovi dalla wishlist"].tap()
        app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testProfileCountsResumeAfterInterruptedSecondPage() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-profile-pages", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        let incompleteCount = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Collezione' AND label CONTAINS '—'" )).firstMatch
        XCTAssertTrue(incompleteCount.waitForExistence(timeout: 10))
        let wishlistCount = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Wishlist' AND label CONTAINS '2 edizioni'" )).firstMatch
        XCTAssertTrue(wishlistCount.waitForExistence(timeout: 10))
        let resume = app.buttons["Riprendi sincronizzazione"]
        for _ in 0..<4 where !resume.isHittable { app.swipeUp() }
        XCTAssertTrue(resume.isHittable)
        resume.tap()
        let completedCount = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Collezione' AND label CONTAINS '3 copie'" )).firstMatch
        XCTAssertTrue(completedCount.waitForExistence(timeout: 10))
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        app.buttons["Mostra tutti i dischi"].tap()
        let lastCopy = app.buttons["collection-copy-103"]
        XCTAssertTrue(lastCopy.waitForExistence(timeout: 10))
        lastCopy.tap()
        app.buttons["Apri edizione"].tap()
        XCTAssertTrue(app.buttons["Note della copia"].waitForExistence(timeout: 8))
    }

    func testCorruptKeychainCredentialsOfferNewLogin() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-keychain-corrupt", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Accesso salvato non valido. Accedi di nuovo con Discogs."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testKeychainReadFailureOffersRetryWithoutNewLogin() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-keychain-read-fails", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let message = app.staticTexts["Impossibile leggere l’accesso su questo iPhone. Riprova."]
        XCTAssertTrue(message.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Accedi con Discogs"].exists)
        app.buttons["Riprova"].tap()
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Accedi con Discogs"].exists)
    }

    func testKeychainFailureKeepsAccountForSignOutAndSwitch() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-keychain-remove-fails", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture"].waitForExistence(timeout: 10))
        let logout = app.buttons["Esci da questo iPhone"]
        for _ in 0..<4 where !logout.isHittable { app.swipeUp() }
        logout.tap()
        app.alerts.buttons["Esci"].tap()
        XCTAssertTrue(app.alerts["Uscita non completata"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["@fixture"].exists)
        app.buttons["Cambia account"].tap()
        app.alerts.buttons["Cambia account"].tap()
        XCTAssertTrue(app.alerts["Uscita non completata"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["@fixture"].exists)
    }

    func testAccountSwitchKeepsConcurrentWritesIsolated() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-account-switch", "--ui-test-account-write-race"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Scritture isolate"].waitForExistence(timeout: 20))
    }

    func testCancelledAuthorizationAfterAccountSwitchReturnsToSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-switch-cancel", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture"].waitForExistence(timeout: 10))
        let change = app.buttons["Cambia account"]
        for _ in 0..<4 where !change.isHittable { app.swipeUp() }
        XCTAssertTrue(change.isHittable)
        change.tap()
        app.alerts.buttons["Cambia account"].tap()
        XCTAssertTrue(app.staticTexts["Accesso annullato. Riprova con Discogs."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Riprova con Discogs"].exists)
        XCTAssertFalse(app.staticTexts["@fixture"].exists)
    }

    func testSystemAppearanceFollowsDarkSystem() {
        assertSystemAppearance(expected: "1")
    }

    func testSystemAppearanceFollowsLightSystem() {
        assertSystemAppearance(expected: "0")
    }

    private func assertSystemAppearance(expected: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)", "-appAppearance", "system"]
        app.launch()
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        let theme = app.switches["Tema scuro"]
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        XCTAssertEqual(theme.value as? String, expected)
    }

    func testAppearanceChangeKeepsDiscogsSearch() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        navigationButton(app, section: "Cerca", label: "Cerca").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Midnight Blue\n")
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Midnight Blue'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        profile.tap()
        let appearance = app.switches["Tema scuro"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        let initiallyDark = appearance.value as? String == "1"
        appearance.tap()
        navigationButton(app, section: "Cerca", label: "Cerca").tap()
        XCTAssertEqual(field.value as? String, "Midnight Blue")
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        profile.tap()
        app.switches["Tema scuro"].tap()
        XCTAssertEqual(app.switches["Tema scuro"].value as? String, initiallyDark ? "1" : "0")
    }

    func testAppearanceChangeKeepsSelectedCopyAndItsNotes() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let all = app.buttons["Mostra tutti i dischi"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        all.tap()
        XCTAssertTrue(app.buttons["collection-copy-102"].waitForExistence(timeout: 10))
        app.buttons["collection-copy-102"].tap()
        XCTAssertTrue(app.staticTexts["A2"].waitForExistence(timeout: 8))

        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        profile.tap()
        let appearance = app.switches["Tema scuro"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        let initiallyDark = appearance.value as? String == "1"
        appearance.tap()
        XCTAssertEqual(appearance.value as? String, initiallyDark ? "0" : "1")
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        XCTAssertTrue(app.staticTexts["A2"].waitForExistence(timeout: 8))
        app.buttons["Apri edizione"].tap()
        XCTAssertTrue(app.buttons["Note della copia"].waitForExistence(timeout: 8))
        app.buttons["Note della copia"].tap()
        XCTAssertTrue(app.staticTexts["Seconda copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Studio"].exists)
        app.buttons["Torna all’edizione"].tap()
        app.buttons["Alla collezione"].tap()
        XCTAssertTrue(app.staticTexts["A2"].waitForExistence(timeout: 8))
        profile.tap()
        app.switches["Tema scuro"].tap()
        XCTAssertEqual(app.switches["Tema scuro"].value as? String, initiallyDark ? "1" : "0")
    }

    func testDarkAppearanceAcrossSearchWishlistAndListeningForm() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        let dark = app.switches["Tema scuro"]
        XCTAssertTrue(dark.waitForExistence(timeout: 10))
        let initiallyDark = dark.value as? String == "1"
        if !initiallyDark { dark.tap() }

        navigationButton(app, section: "Cerca", label: "Cerca").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap(); field.typeText("Midnight Blue\n")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Midnight Blue'")).firstMatch.waitForExistence(timeout: 10))
        let search = XCTAttachment(screenshot: app.screenshot())
        search.name = "Ricerca scura"; search.lifetime = .keepAlways; add(search)

        navigationButton(app, section: "Wishlist", label: "Wishlist").tap()
        XCTAssertTrue(app.staticTexts["Midnight Blue"].firstMatch.waitForExistence(timeout: 10))
        let wishlist = XCTAttachment(screenshot: app.screenshot())
        wishlist.name = "Wishlist scura"; wishlist.lifetime = .keepAlways; add(wishlist)

        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 10))
        app.buttons["Apri edizione"].tap()
        let connect = app.buttons["Collega album o playlist"]
        for _ in 0..<4 where !connect.isHittable { app.swipeUp() }
        XCTAssertTrue(connect.isHittable)
        connect.tap()
        XCTAssertTrue(app.navigationBars["Collega ascolto"].waitForExistence(timeout: 10))
        let form = XCTAttachment(screenshot: app.screenshot())
        form.name = "Collega ascolto scuro"; form.lifetime = .keepAlways; add(form)
        let linkField = app.textFields["Incolla il link condiviso"]
        XCTAssertTrue(linkField.waitForExistence(timeout: 5))
        linkField.tap(); linkField.typeText("https://open.spotify.com/album/example")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Spotify'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Chiudi"].tap()
        if app.buttons["side-nav-Profilo"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.29)).tap()
        } else {
            app.navigationBars.buttons.firstMatch.tap()
        }
        profile.tap()
        if !initiallyDark { app.switches["Tema scuro"].tap() }
    }

    func testLateProfileResponseCannotReplaceNewAccount() {
        assertLateProfileResponseIsIgnored(argument: "--ui-test-late-profile")
    }

    func testLateRevocationCannotSignOutNewAccount() {
        assertLateProfileResponseIsIgnored(argument: "--ui-test-late-revocation")
    }

    private func assertLateProfileResponseIsIgnored(argument: String) {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-account-switch", argument, "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture"].waitForExistence(timeout: 10))
        let change = app.buttons["Cambia account"]
        for _ in 0..<4 where !change.isHittable { app.swipeUp() }
        change.tap()
        app.alerts.buttons["Cambia account"].tap()
        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture_b"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["fixture-profile--778-late-false"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["fixture-profile--778-late-true"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.staticTexts["@fixture_b"].exists)
        XCTAssertFalse(app.staticTexts["@fixture"].exists)
    }

    func testAccountSwitchIsolatesCollectionRecentsPreferencesAndLinks() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-account-switch", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture"].waitForExistence(timeout: 10))
        let theme = app.switches["Tema scuro"]
        XCTAssertTrue(theme.waitForExistence(timeout: 10))
        let originalTheme = theme.value as? String
        theme.tap()
        let switchedTheme = theme.value as? String
        XCTAssertNotEqual(switchedTheme, originalTheme)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Servizio musicale'")).firstMatch.tap()
        app.buttons["Spotify"].tap()

        navigationButton(app, section: "Cerca", label: "Cerca").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap(); search.typeText("Midnight Blue\n")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Midnight Blue'")).firstMatch.waitForExistence(timeout: 10))
        profile.tap()
        let change = app.buttons["Cambia account"]
        for _ in 0..<4 where !change.isHittable { app.swipeUp() }
        change.tap()
        app.alerts.buttons["Cambia account"].tap()
        XCTAssertTrue(app.staticTexts["Nessun disco in collezione"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Midnight Blue"].exists)

        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture_b"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Chiedi ogni volta"].exists)
        XCTAssertEqual(app.switches["Tema scuro"].value as? String, switchedTheme)
        navigationButton(app, section: "Cerca", label: "Cerca").tap()
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Midnight Blue"].exists)
        search.tap(); search.typeText("Midnight Blue\n")
        let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Midnight Blue'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        let connect = app.buttons["Collega album o playlist"]
        for _ in 0..<4 where !connect.isHittable { app.swipeUp() }
        XCTAssertTrue(connect.isHittable)
        XCTAssertFalse(app.links["Apri in Spotify"].exists)
        app.buttons["BackButton"].tap()
        profile.tap()
        for _ in 0..<4 where !change.isHittable { app.swipeUp() }
        change.tap()
        app.alerts.buttons["Cambia account"].tap()
        XCTAssertTrue(app.buttons["Apri edizione"].waitForExistence(timeout: 15))
        profile.tap()
        XCTAssertTrue(app.staticTexts["@fixture"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Spotify"].exists)
        XCTAssertEqual(app.switches["Tema scuro"].value as? String, switchedTheme)
        app.switches["Tema scuro"].tap()
        XCTAssertEqual(app.switches["Tema scuro"].value as? String, originalTheme)
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        app.buttons["Apri edizione"].tap()
        let spotify = app.links["Apri in Spotify"]
        for _ in 0..<4 where !spotify.isHittable { app.swipeUp() }
        XCTAssertTrue(spotify.isHittable)
    }

    func testProfileAccessibilityLabels() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        XCTAssertTrue(app.switches["Tema scuro"].waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion])
    }

    func testPreferredServiceKeepsTheOtherListeningLink() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-listening-links", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Servizio musicale'")).firstMatch.tap()
        app.buttons["Spotify"].tap()
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        let open = app.buttons["Apri edizione"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let spotify = app.links["Apri in Spotify"]
        for _ in 0..<4 where !spotify.isHittable { app.swipeUp() }
        XCTAssertTrue(spotify.isHittable)
        XCTAssertFalse(app.links["Apri in Apple Music"].exists)
        app.buttons["Altri servizi"].tap()
        XCTAssertTrue(app.buttons["Apri in Apple Music"].waitForExistence(timeout: 5))
    }

    func testRevokedRestorationReportsKeychainRemovalFailure() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked", "--ui-test-keychain-remove-fails", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Impossibile rimuovere l’accesso da questo iPhone. Riprova."].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Riprova"].exists)
        XCTAssertFalse(app.staticTexts["@fixture"].exists)
    }

    func testRestorationDistinguishesOfflineFromRevoked() {
        let offline = XCUIApplication()
        offline.launchArguments = ["--ui-test-removals", "--ui-test-offline-restore", "--reset-language", "-AppleLanguages", "(it)"]
        offline.launch()
        XCTAssertTrue(offline.staticTexts["Connessione assente. Controlla la rete e riprova."].waitForExistence(timeout: 15))
        offline.buttons["Riprova"].tap()
        XCTAssertTrue(offline.buttons["Mostra tutti i dischi"].waitForExistence(timeout: 15))
        offline.terminate()

        let revoked = XCUIApplication()
        revoked.launchArguments = ["--ui-test-removals", "--ui-test-revoked", "--reset-language", "-AppleLanguages", "(it)"]
        revoked.launch()
        XCTAssertTrue(revoked.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertTrue(revoked.buttons["Accedi con Discogs"].exists)
        XCTAssertFalse(revoked.staticTexts["@fixture"].exists)
    }

    func testRevokedSessionClearsPrivateViews() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-revoked-wants", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        if profile.waitForExistence(timeout: 5) { profile.tap() }
        XCTAssertTrue(app.staticTexts["Autorizzazione Discogs revocata. Ricollega l’account."].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["@fixture"].exists)
        XCTAssertTrue(app.buttons["Accedi con Discogs"].exists)
    }

    func testProfilePreferencesAreIsolatedBetweenFixtures() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-profile-switch", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        XCTAssertTrue(app.staticTexts["@solco_77"].waitForExistence(timeout: 10))
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Servizio musicale'")).firstMatch.tap()
        app.buttons["Spotify"].tap()
        let change = app.buttons["Cambia account"]
        for _ in 0..<3 where !change.isHittable { app.swipeUp() }
        change.tap()
        XCTAssertTrue(app.staticTexts["@lato_b"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Chiedi ogni volta"].exists)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Servizio musicale'")).firstMatch.tap()
        app.buttons["Apple Music"].tap()
        for _ in 0..<3 where !change.isHittable { app.swipeUp() }
        change.tap()
        XCTAssertTrue(app.staticTexts["@solco_77"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Spotify"].exists)
    }

    func testProfileSwitchCancellationAndSignOutWithFixture() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        XCTAssertTrue(navigationButton(app, section: "Profilo", label: "Profilo").waitForExistence(timeout: 15))
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        XCTAssertTrue(app.staticTexts["@fixture"].waitForExistence(timeout: 10))
        let change = app.buttons["Cambia account"]
        for _ in 0..<5 where !change.isHittable { app.swipeUp() }
        XCTAssertTrue(change.isHittable)
        change.tap()
        XCTAssertTrue(app.alerts["Cambiare account?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Annulla"].tap()
        XCTAssertTrue(app.staticTexts["@fixture"].exists)
        let signOut = app.buttons["Esci da questo iPhone"]
        for _ in 0..<3 where !signOut.isHittable { app.swipeUp() }
        XCTAssertTrue(signOut.isHittable)
        signOut.tap()
        app.alerts.buttons["Esci"].tap()
        XCTAssertTrue(app.buttons["Accedi con Discogs"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["@fixture"].exists)
    }

    func testProfileServiceAndAppearancePersist() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        XCTAssertTrue(app.staticTexts["@solco_77"].waitForExistence(timeout: 10))
        if app.switches["Tema scuro"].value as? String == "1" { app.switches["Tema scuro"].tap() }
        let light = XCTAttachment(screenshot: app.screenshot())
        light.name = "Profilo chiaro"; light.lifetime = .keepAlways; add(light)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Servizio musicale'")).firstMatch.tap()
        app.buttons["Spotify"].tap()
        XCTAssertTrue(app.staticTexts["Spotify"].waitForExistence(timeout: 5))
        let dark = app.switches["Tema scuro"]
        if dark.value as? String != "1" { dark.tap() }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Profilo scuro"; screenshot.lifetime = .keepAlways; add(screenshot)
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        let edition = app.buttons["Apri edizione"]
        XCTAssertTrue(edition.waitForExistence(timeout: 10))
        edition.tap()
        XCTAssertTrue(app.staticTexts["Blue Lights (Volume 1)"].firstMatch.waitForExistence(timeout: 10))
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "Edizione scura"; detail.lifetime = .keepAlways; add(detail)
        if app.buttons["side-nav-Profilo"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.29)).tap()
        } else if app.navigationBars.buttons.firstMatch.exists {
            app.navigationBars.buttons.firstMatch.tap()
        }
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        if !app.staticTexts["@solco_77"].waitForExistence(timeout: 3) {
            navigationButton(app, section: "Profilo", label: "Profilo").tap()
        }
        XCTAssertTrue(app.staticTexts["@solco_77"].waitForExistence(timeout: 5))
        let signOut = app.buttons["Esci da questo iPhone"]
        for _ in 0..<3 where !signOut.isHittable { app.swipeUp() }
        XCTAssertTrue(signOut.isHittable)
        app.terminate()
        app.launch()
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        XCTAssertTrue(app.staticTexts["Spotify"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["Tema scuro"].value as? String, "1")
        app.switches["Tema scuro"].tap()
    }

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
    func testSplashShowsOnlyAnAccessibleLoadingDisc() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-splash", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.otherElements["Ripristino della sessione"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Vinile A1"].exists)
        XCTAssertFalse(app.staticTexts["Ripristino della sessione"].exists)
    }

    func testRemoveOnlySecondCopyWithDifferentNotes() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["2 copie"].waitForExistence(timeout: 15))
        app.buttons["Copertina successiva"].tap()
        app.buttons["Apri edizione"].tap()
        let notes = app.buttons["Note della copia"]
        XCTAssertTrue(notes.waitForExistence(timeout: 8))
        notes.tap()
        XCTAssertTrue(app.staticTexts["Seconda copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Studio"].exists)
        app.buttons["Torna all’edizione"].tap()
        app.buttons["Rimuovi questa copia"].tap()
        let confirm = app.alerts["Rimuovere questa copia dalla collezione?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertTrue(confirm.buttons["Annulla"].isHittable)
        confirm.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.staticTexts["1 copia"].waitForExistence(timeout: 10))
        app.buttons["Apri edizione"].tap()
        app.buttons["Note della copia"].tap()
        XCTAssertTrue(app.staticTexts["Prima copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Casa"].exists)
        app.buttons["Torna all’edizione"].tap()
        app.buttons["Rimuovi questa copia"].tap()
        app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.staticTexts["Nessun disco in collezione"].waitForExistence(timeout: 10))
    }

    func testWishlistRemovalUsesCenteredAlertAndCanBeCancelled() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(en)"]
        app.launch()
        let wishlist = navigationButton(app, section: "Wishlist", label: "Wishlist")
        XCTAssertTrue(wishlist.waitForExistence(timeout: 15))
        wishlist.tap()
        let edition = app.staticTexts["Midnight Blue"].firstMatch
        XCTAssertTrue(edition.waitForExistence(timeout: 10))
        edition.tap()
        let remove = app.buttons["Remove from wishlist"]
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        let detail = app.scrollViews.containing(.button, identifier: "Remove from wishlist").firstMatch
        for _ in 0..<4 where !remove.isHittable { detail.swipeUp() }
        XCTAssertTrue(remove.isHittable)
        remove.tap()
        let alert = app.alerts["Remove this edition from the wishlist?"]
        let presented = alert.waitForExistence(timeout: 5)
        capture(app, name: "Conferma rimozione wishlist")
        guard presented else {
            XCTFail("The removal confirmation must use a system alert")
            return
        }
        XCTAssertEqual(alert.frame.midY, app.windows.firstMatch.frame.midY, accuracy: 32)
        XCTAssertTrue(alert.buttons["Remove"].isHittable)
        XCTAssertTrue(alert.buttons["Cancel"].isHittable)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(remove.isHittable)
        XCTAssertFalse(alert.exists)
        XCTAssertTrue(edition.exists)

        // The fixture rejects the first DELETE. Seeing that error proves Cancel
        // did not send a request.
        remove.tap()
        alert.buttons["Remove"].tap()
        XCTAssertTrue(app.alerts["Removal not confirmed"].waitForExistence(timeout: 8))
    }

    func testFailedWishlistRemovalCanBeRetriedWithoutChangingCopies() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["2 copie"].waitForExistence(timeout: 15))
        navigationButton(app, section: "Wishlist", label: "Wishlist").tap()
        let title = app.staticTexts["Midnight Blue"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        app.buttons["Rimuovi dalla wishlist"].tap()
        app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.alerts["Rimozione non confermata"].waitForExistence(timeout: 8))
        app.alerts.buttons["OK"].tap()
        app.buttons["Rimuovi dalla wishlist"].tap()
        app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.staticTexts["La wishlist è vuota"].waitForExistence(timeout: 10))
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        XCTAssertTrue(app.staticTexts["2 copie"].waitForExistence(timeout: 8))
    }

    func testAddingThenRetryingWishlistRemovalDoesNotDuplicateCopy() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-add-then-remove", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Nessun disco in collezione"].waitForExistence(timeout: 15))
        navigationButton(app, section: "Cerca", label: "Cerca").tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap(); field.typeText("Midnight Blue\n")
        let result = app.staticTexts["Kenny Burrell - Midnight Blue"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        result.tap()
        let add = app.buttons["Aggiungi alla collezione"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8)); add.tap()
        XCTAssertTrue(app.navigationBars["Aggiungi copia"].waitForExistence(timeout: 8))
        let confirmAdd = app.buttons["Aggiungi alla collezione"].firstMatch
        XCTAssertTrue(confirmAdd.waitForExistence(timeout: 8)); confirmAdd.tap()
        XCTAssertTrue(app.staticTexts["Copia aggiunta"].waitForExistence(timeout: 10))
        app.buttons["Cerca un altro disco"].tap()
        navigationButton(app, section: "Wishlist", label: "Wishlist").tap()
        let want = app.staticTexts["Midnight Blue"].firstMatch
        XCTAssertTrue(want.waitForExistence(timeout: 8)); want.tap()
        app.buttons["Rimuovi dalla wishlist"].tap(); app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.alerts["Rimozione non confermata"].waitForExistence(timeout: 8))
        app.alerts.buttons["OK"].tap()
        app.buttons["Rimuovi dalla wishlist"].tap(); app.buttons["Rimuovi"].tap()
        XCTAssertTrue(app.staticTexts["La wishlist è vuota"].waitForExistence(timeout: 10))
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        XCTAssertTrue(app.staticTexts["1 copia"].waitForExistence(timeout: 8))
    }

    func testCollectionListAndDetailHierarchy() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let all = app.buttons["Mostra tutti i dischi"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Ultimi dischi aggiunti"].exists)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Jukebox comandi"; home.lifetime = .keepAlways; add(home)
        all.tap()
        XCTAssertTrue(app.navigationBars["Tutta la collezione"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["collection-copy-101"].exists)
        XCTAssertTrue(app.buttons["collection-copy-102"].exists)
        let list = XCTAttachment(screenshot: app.screenshot())
        list.name = "Lista collezione"; list.lifetime = .keepAlways; add(list)
        app.buttons["collection-copy-102"].tap()
        app.buttons["Apri edizione"].tap()
        XCTAssertTrue(app.buttons["Note della copia"].waitForExistence(timeout: 8))
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "Dettaglio copia"; detail.lifetime = .keepAlways; add(detail)
        app.buttons["Note della copia"].tap()
        XCTAssertTrue(app.staticTexts["Seconda copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Studio"].exists)
        app.buttons["Torna all’edizione"].tap()
        app.buttons["Alla collezione"].tap()
        XCTAssertTrue(app.staticTexts["A2"].waitForExistence(timeout: 8))
    }

    func testDuoOpenCollectionListAndDetailHierarchy() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let all = app.buttons["Mostra tutti i dischi"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        let window = app.windows.firstMatch.frame
        guard min(window.width, window.height) >= 600 else { throw XCTSkip("Richiede il display Duo aperto") }
        XCTAssertTrue(app.buttons["Ultimi dischi aggiunti"].exists)
        let left = app.descendants(matching: .any)["duo-banco-panel"]
        let right = app.descendants(matching: .any)["duo-detail-panel"]
        XCTAssertTrue(left.waitForExistence(timeout: 8))
        XCTAssertTrue(right.exists)
        assertDuoSplit(window: window, primary: left, detail: right, profile: app.buttons["side-nav-Profilo"])
        XCTAssertTrue(app.staticTexts["Jukebox"].firstMatch.isHittable)
        XCTAssertTrue(app.staticTexts["Edizione in collezione"].isHittable)
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Duo aperto Jukebox"; home.lifetime = .keepAlways; add(home)
        if !all.isHittable { left.swipeUp() }
        all.tap()
        XCTAssertTrue(app.buttons["collection-copy-102"].waitForExistence(timeout: 8))
        let list = XCTAttachment(screenshot: app.screenshot())
        list.name = "Duo aperto lista"; list.lifetime = .keepAlways; add(list)
        app.buttons["collection-copy-102"].tap()
        XCTAssertTrue(app.staticTexts["A2"].waitForExistence(timeout: 8))
        let note = app.buttons["Note della copia"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        if !note.isHittable { left.swipeUp() }
        XCTAssertTrue(note.isHittable)
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "Duo aperto dettaglio"; detail.lifetime = .keepAlways; add(detail)
        note.tap()
        XCTAssertTrue(app.staticTexts["Seconda copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Studio"].exists)
        let notesPanel = app.descendants(matching: .any)["copy-notes-panel"]
        XCTAssertTrue(notesPanel.exists)
        assertDuoSplit(window: window, primary: left, detail: right, profile: app.buttons["side-nav-Profilo"])
        XCTAssertTrue(app.staticTexts["Jukebox"].firstMatch.exists)
        app.buttons["Chiudi"].tap()
        app.buttons["side-nav-Cerca"].tap()
        let searchPanel = app.descendants(matching: .any)["search-list-panel"]
        XCTAssertTrue(searchPanel.waitForExistence(timeout: 8))
        assertDuoPrimaryEdge(searchPanel, window: window)
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 8))
        XCTAssertLessThan(searchPanel.frame.maxX - searchField.frame.maxX, 48, "La ricerca utilizza la larghezza disponibile")
        app.buttons["side-nav-Wishlist"].tap()
        let wishlistPanel = app.descendants(matching: .any)["wishlist-list-panel"]
        XCTAssertTrue(wishlistPanel.waitForExistence(timeout: 8))
        assertDuoPrimaryEdge(wishlistPanel, window: window)
    }

    func testDuoOpenLargeTextKeepsActionsReachable() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-long-title", "--reset-language", "-AppleLanguages", "(it)",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        let all = app.buttons["Mostra tutti i dischi"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        guard app.frame.width >= 600 else { throw XCTSkip("Richiede il display Duo aperto") }
        let left = app.descendants(matching: .any)["duo-banco-panel"]
        XCTAssertTrue(app.staticTexts["Wham! Bang! Pow! Let's Rock Out!"].exists)
        for _ in 0..<3 where !all.isHittable { left.swipeUp() }
        XCTAssertTrue(all.isHittable)
        let note = app.buttons["Note della copia"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 8))
        if !note.isHittable { left.swipeUp() }
        XCTAssertTrue(note.isHittable)
        note.tap()
        XCTAssertTrue(app.staticTexts["Prima copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Chiudi"].isHittable)
    }

    func testFullCollectionListAndWishlistRemovalAreDiscoverable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let all = app.buttons["Mostra tutti i dischi"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        all.tap()
        XCTAssertTrue(app.navigationBars["Tutta la collezione"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The African Beat"].exists)
        app.buttons["Chiudi"].tap()
        let wishlist = app.buttons["side-nav-Wishlist"]
        if wishlist.exists { wishlist.tap() } else { app.buttons["Wishlist"].tap() }
        let title = app.staticTexts["The African Beat"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        let remove = app.buttons["Rimuovi dalla wishlist"]
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        remove.tap()
        XCTAssertTrue(app.buttons["Rimuovi"].waitForExistence(timeout: 5))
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

    func testDuoClosedReturnsToWishlist() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let navigation = app.buttons["side-nav-Wishlist"]
        guard navigation.waitForExistence(timeout: 10), app.frame.width < 600 else {
            throw XCTSkip("Richiede il display Duo chiuso")
        }
        navigation.tap()
        let title = app.staticTexts["The African Beat"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        let back = app.buttons["Alla wishlist"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(app.navigationBars["Wishlist"].waitForExistence(timeout: 8))
        XCTAssertTrue(title.isHittable)
        title.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 8))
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
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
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
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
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

    func testJukeboxModelPreservesSelectionAndPersistsByAccount() {
        let app = XCUIApplication()
        let arguments = ["--ui-test-banco", "--ui-test-profile-switch", "--ui-test-collection-view", "--reset-language", "-AppleLanguages", "(it)"]
        app.launchArguments = arguments + ["--reset-collection-view"]
        app.launch()

        let next = app.buttons["Copertina successiva"]
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        let selected = app.buttons["The African Beat"]
        XCTAssertTrue(selected.waitForExistence(timeout: 8))

        for model in ["console", "sintonico"] {
            navigationButton(app, section: "Profilo", label: "Profilo").tap()
            app.buttons["collection-view-picker"].tap()
            let option = app.buttons["collection-view-\(model)"]
            XCTAssertTrue(option.waitForExistence(timeout: 8))
            option.tap()
            navigationButton(app, section: "Collezione", label: "Collezione").tap()
            XCTAssertTrue(app.staticTexts[model.capitalized].waitForExistence(timeout: 8))
            XCTAssertTrue(selected.exists)
            capture(app, name: model)
        }

        app.terminate()
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.staticTexts["Sintonico"].waitForExistence(timeout: 12))
        navigationButton(app, section: "Profilo", label: "Profilo").tap()
        let switchAccount = app.buttons["Cambia account"]
        if !switchAccount.isHittable { app.swipeUp() }
        switchAccount.tap()
        XCTAssertTrue(app.staticTexts["@lato_b"].waitForExistence(timeout: 8))
        app.buttons["collection-view-picker"].tap()
        XCTAssertTrue(app.buttons["collection-view-banco"].isSelected)
        capture(app, name: "Scelta vista collezione")
        app.buttons["Chiudi"].tap()
        switchAccount.tap()
        XCTAssertTrue(app.staticTexts["@solco_77"].waitForExistence(timeout: 8))
        app.buttons["collection-view-picker"].tap()
        XCTAssertTrue(app.buttons["collection-view-sintonico"].isSelected)
        app.buttons["collection-view-banco"].tap()
    }

    func testDiscogsShowsCollectionEstimateAndEditionPrices() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-market-values", "--reset-collection-view",
                               "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 12))
        profile.tap()
        let median = app.staticTexts["collection-value-median"]
        XCTAssertTrue(median.waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["collection-value-minimum"].label, "€24.00")
        XCTAssertEqual(median.label, "€48.00")
        XCTAssertEqual(app.staticTexts["collection-value-maximum"].label, "€76.00")
        capture(app, name: "Stima collezione Discogs")

        navigationButton(app, section: "Collezione", label: "Collezione").tap()
        openFixtureEdition(app)
        let lowest = app.staticTexts["edition-market-lowest"]
        XCTAssertTrue(lowest.waitForExistence(timeout: 8))
        XCTAssertTrue(lowest.label.contains("24,50"))
        XCTAssertTrue(app.links["edition-sales-history"].exists)
        let condition = app.buttons["edition-price-condition"]
        if !condition.isHittable { scrollFixtureEditionUp(app) }
        condition.tap()
        app.buttons["Near Mint (NM or M-)"].tap()
        let estimate = app.staticTexts["edition-suggested-price"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 8))
        XCTAssertTrue(estimate.label.contains("38,00"))
        capture(app, name: "Annunci e stima per condizioni")
        condition.tap()
        app.buttons["Very Good (VG)"].tap()
        XCTAssertTrue(app.staticTexts["edition-suggestion-no-grade"].waitForExistence(timeout: 8))
        XCTAssertTrue(lowest.label.contains("24,50"))
    }

    func testSpotifyAlbumCandidateRequiresConfirmationToReplaceLink() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-versions", "--ui-test-listening-links",
                               "--ui-test-spotify-catalog", "--reset-collection-view", "--reset-language",
                               "-AppleLanguages", "(it)"]
        app.launch()
        openFixtureEdition(app)
        let edit = app.buttons["Modifica collegamento"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        if !edit.isHittable { scrollFixtureEditionUp(app) }
        edit.tap()
        let search = app.buttons["spotify-search-albums"]
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        let candidate = app.buttons["spotify-candidate-FixtureSpotifyDeluxe"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 8))
        candidate.tap()
        XCTAssertTrue(app.staticTexts["spotify-variant-different"].waitForExistence(timeout: 8))
        capture(app, name: "Confronto scaletta Spotify")
        app.buttons["spotify-connect-album"].tap()
        let confirm = app.alerts["Sostituire il collegamento Spotify?"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.buttons["Sostituisci"].tap()
        XCTAssertTrue(app.links["spotify-linked-fixture-deluxe"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.links["Apri in Apple Music"].exists)
    }

    private func openFixtureEdition(_ app: XCUIApplication) {
        let detail = app.descendants(matching: .any)["duo-detail-panel"]
        let open = app.buttons["Apri edizione"]
        if !detail.exists {
            XCTAssertTrue(open.waitForExistence(timeout: 12))
            open.tap()
        }
    }

    private func scrollFixtureEditionUp(_ app: XCUIApplication) {
        let detail = app.descendants(matching: .any)["duo-detail-panel"]
        if detail.exists { detail.swipeUp() } else { app.swipeUp() }
    }

    func testShelfSwipeAndEditionReturnToTheSameCover() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-collection-view", "--reset-collection-view",
                               "--reset-language", "-AppleLanguages", "(it)", "-appAppearance", "light"]
        app.launch()
        chooseShelf(app)
        let cover = app.buttons["shelf-current-cover"]
        let fan = app.buttons["shelf-fan-toggle"]
        let spines = app.descendants(matching: .any)["shelf-spines"]
        let position = app.staticTexts["shelf-position"]
        XCTAssertTrue(spines.waitForExistence(timeout: 12))
        XCTAssertFalse(cover.exists)
        capture(app, name: "Scaffale dorsi chiuso")
        openShelfFanIfNeeded(app)
        XCTAssertEqual(cover.label, "Blue Lights (Volume 1)")
        capture(app, name: "Scaffale chiaro")
        cover.swipeLeft()
        XCTAssertTrue(cover.waitForExistence(timeout: 8))
        XCTAssertNotEqual(cover.label, "Blue Lights (Volume 1)")
        XCTAssertFalse(app.buttons["Alla collezione"].exists)
        let selection = cover.label
        let selectedPosition = position.label
        fan.tap()
        XCTAssertTrue(spines.waitForExistence(timeout: 8))
        XCTAssertFalse(cover.exists)
        XCTAssertEqual(position.label, selectedPosition)
        openShelfFanIfNeeded(app)
        XCTAssertEqual(cover.label, selection)
        cover.tap()
        let detail = app.descendants(matching: .any)["duo-detail-panel"]
        if detail.exists {
            XCTAssertTrue(detail.staticTexts[selection].firstMatch.waitForExistence(timeout: 8))
        } else {
            let back = app.buttons["Alla collezione"]
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts[selection].waitForExistence(timeout: 8))
            back.tap()
        }
        XCTAssertTrue(cover.waitForExistence(timeout: 8))
        XCTAssertEqual(cover.label, selection)
    }

    func testShelfSpinesRotatePastTheCollectionBoundary() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-collection-view", "--reset-collection-view",
                               "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        chooseShelf(app)
        let position = app.staticTexts["shelf-position"]
        XCTAssertTrue(position.waitForExistence(timeout: 10))
        XCTAssertEqual(position.label, "Copia 1 di 300")
        let spines = app.descendants(matching: .any)["shelf-spines"]
        let cover = app.buttons["shelf-current-cover"]
        XCTAssertTrue(spines.isHittable)
        XCTAssertFalse(cover.exists)
        capture(app, name: "Dorsi prima della rotazione")
        let start = spines.coordinate(withNormalizedOffset: CGVector(dx: 0.32, dy: 0.5))
        let end = spines.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: end)
        let selected = position.label
        let number = selected.split(separator: " ").dropFirst().first.flatMap { Int($0) }
        XCTAssertTrue((280...300).contains(number ?? 0), selected)
        XCTAssertTrue(spines.exists)
        XCTAssertFalse(cover.exists)
        capture(app, name: "Dorsi dopo la rotazione")
        spines.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(position.label, selected)
        XCTAssertTrue(cover.waitForExistence(timeout: 8))
    }

    func testShelfPinchOpensAndClosesTheFan() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-collection-view", "--reset-collection-view",
                               "--reset-language", "-AppleLanguages", "(it)"]
        app.launch()
        chooseShelf(app)
        let shelf = app.descendants(matching: .any)["shelf-scene"]
        let spines = app.descendants(matching: .any)["shelf-spines"]
        let cover = app.buttons["shelf-current-cover"]
        XCTAssertTrue(spines.waitForExistence(timeout: 10))
        spines.pinch(withScale: 1.5, velocity: 1)
        XCTAssertTrue(cover.waitForExistence(timeout: 8))
        let position = app.staticTexts["shelf-position"]
        let selected = position.label
        shelf.pinch(withScale: 0.6, velocity: -1)
        XCTAssertTrue(spines.waitForExistence(timeout: 8))
        XCTAssertFalse(cover.exists)
        XCTAssertEqual(position.label, selected)
    }

    func testClassicIPhoneKeepsPortraitWhenRotated() throws {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-banco", "--ui-test-collection-view"]
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 12))
        guard !app.buttons["side-nav-Cerca"].exists else { throw XCTSkip("Richiede un iPhone classico") }
        XCTAssertLessThan(window.frame.width, window.frame.height)
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = window.frame
            return frame.width > frame.height
        }, object: nil)
        landscape.isInverted = true
        wait(for: [landscape], timeout: 3)
    }

    func testShelfKeepsTheSecondCopyAndItsListeningLink() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-removals", "--ui-test-listening-links", "--ui-test-collection-view",
                               "--reset-collection-view", "--reset-language", "-AppleLanguages", "(it)",
                               "-appAppearance", "dark"]
        app.launch()
        chooseShelf(app)
        let primary = app.descendants(matching: .any)["duo-banco-panel"]
        let all = app.buttons["Mostra tutti i dischi"]
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        if !all.isHittable {
            if primary.exists { primary.swipeUp() }
            else { app.swipeUp() }
        }
        all.tap()
        let second = app.buttons["collection-copy-102"]
        XCTAssertTrue(second.waitForExistence(timeout: 8))
        second.tap()
        openShelfFanIfNeeded(app)
        capture(app, name: "Scaffale scuro con copertina mancante")
        let detail = app.descendants(matching: .any)["duo-detail-panel"]
        let duoOpen = detail.exists
        if duoOpen {
            assertDuoSplit(window: app.windows.firstMatch.frame, primary: primary, detail: detail,
                           profile: app.buttons["side-nav-Profilo"])
            XCTAssertFalse(app.tabBars.firstMatch.isHittable)
        } else {
            app.buttons["Apri edizione"].tap()
        }
        let notes = app.buttons["Note della copia"].firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 8))
        if duoOpen && !notes.isHittable { primary.swipeUp() }
        notes.tap()
        XCTAssertTrue(app.staticTexts["Seconda copia"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Studio"].exists)
        if duoOpen { app.buttons["Chiudi"].tap() }
        else { app.buttons["Torna all’edizione"].tap() }
        let spotify = app.links["Apri in Spotify"]
        XCTAssertTrue(spotify.waitForExistence(timeout: 8))
        if !duoOpen { app.buttons["Alla collezione"].tap() }
        let position = app.staticTexts["shelf-position"]
        XCTAssertTrue(position.waitForExistence(timeout: 8))
        XCTAssertEqual(position.label, "Copia 2 di 2")
        openShelfFanIfNeeded(app)
        let stage = app.descendants(matching: .any)["shelf-scene"]
        if !stage.isHittable {
            if duoOpen { primary.swipeDown() }
            else { app.swipeDown() }
        }
        let start = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.38, dy: 0.50))
        let end = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.50))
        start.press(forDuration: 0.06, thenDragTo: end)
        XCTAssertEqual(position.label, "Copia 1 di 2")
    }

    private func openShelfFanIfNeeded(_ app: XCUIApplication) {
        let cover = app.buttons["shelf-current-cover"]
        if !cover.exists {
            let fan = app.buttons["shelf-fan-toggle"]
            XCTAssertTrue(fan.waitForExistence(timeout: 8))
            if !fan.isHittable {
                let primary = app.descendants(matching: .any)["duo-banco-panel"]
                if primary.exists { primary.swipeDown() }
                else { app.swipeDown() }
            }
            fan.tap()
        }
        XCTAssertTrue(cover.waitForExistence(timeout: 8))
    }

    private func assertDuoPrimaryEdge(_ primary: XCUIElement, window: CGRect,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let portrait = window.height > window.width
        XCTAssertEqual(portrait ? primary.frame.maxY : primary.frame.maxX,
                       portrait ? window.midY : window.midX, accuracy: 2, file: file, line: line)
    }

    private func assertDuoSplit(window: CGRect, primary: XCUIElement, detail: XCUIElement, profile: XCUIElement,
                                file: StaticString = #filePath, line: UInt = #line) {
        assertDuoPrimaryEdge(primary, window: window, file: file, line: line)
        if window.height > window.width {
            XCTAssertEqual(detail.frame.minY, window.midY, accuracy: 2, file: file, line: line)
            XCTAssertGreaterThan(profile.frame.minY, window.midY, file: file, line: line)
        } else {
            XCTAssertEqual(detail.frame.minX, window.midX, accuracy: 2, file: file, line: line)
        }
        XCTAssertGreaterThan(profile.frame.minX, window.midX, file: file, line: line)
    }

    private func chooseShelf(_ app: XCUIApplication) {
        let profile = navigationButton(app, section: "Profilo", label: "Profilo")
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
        let picker = app.buttons["collection-view-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        picker.tap()
        let shelf = app.buttons["collection-view-scaffale"]
        XCTAssertTrue(shelf.waitForExistence(timeout: 8))
        shelf.tap()
        navigationButton(app, section: "Collezione", label: "Collezione").tap()
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
