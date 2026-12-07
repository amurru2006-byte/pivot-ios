import XCTest

final class TrainingProgramProtectionInteractionTests: XCTestCase {
    override func tearDown() { attachFailureDiagnostics(name); super.tearDown() }
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        for _ in 0..<24 {
            if element.isHittable { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: up ? -150 : 150)))
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }
    private func prepare() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--interaction-test", "--training-program-test", "--program-protection-test"]
        app.launchEnvironment["PIVOT_QA_PROGRAM_ID"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        let setup = app.buttons["program-protection-fixture"]; reveal(setup, in: app); setup.tap()
        reveal(app.staticTexts["Protezione pronta"], in: app)
        XCTAssertTrue(app.staticTexts["Protezione pronta"].waitForExistence(timeout: 12))
        let selector = app.buttons["training-plan-selector"]; reveal(selector, in: app, up: false); selector.tap()
        let activate = app.buttons["Usa questo programma"]; reveal(activate, in: app); activate.tap()
        let activation = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(activation.waitForExistence(timeout: 8)); activation.tap()
        // The program selector is above the active program card. After
        // confirmation, scroll toward that card instead of back to the top.
        reveal(app.staticTexts["Programma attivo · V2"], in: app)
        XCTAssertTrue(app.staticTexts["Programma attivo · V2"].waitForExistence(timeout: 8))
        return app
    }
    func testPartiallyCompletedWeekKeepsFutureDayEditableAndPersistsEdit() {
        let app = prepare()
        let edit = app.buttons["Modifica settimane e prescrizioni"]; reveal(edit, in: app, up: false); edit.tap()
        XCTAssertTrue(app.navigationBars["Programma multi-settimana"].waitForExistence(timeout: 8))
        let monday = app.textFields["program-day-name-fixture-w1d1"]
        reveal(monday, in: app); XCTAssertFalse(monday.isEnabled)
        let tuesday = app.textFields["program-day-name-fixture-w1d2"]
        reveal(tuesday, in: app); XCTAssertFalse(tuesday.isEnabled)
        let wednesday = app.textFields["program-day-name-fixture-w1d3"]
        reveal(wednesday, in: app); XCTAssertTrue(wednesday.isEnabled)
        wednesday.tap()
        wednesday.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Giornata 3".count) + "Mercoledì calibrato TEST")
        // The focused TextField can expose a truncated accessibility value.
        // The section header displays the same edited binding in full.
        let nameHeader = app.staticTexts["Mercoledì calibrato TEST"]
        XCTAssertTrue(nameHeader.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertEqual(nameHeader.label, "Mercoledì calibrato TEST")
        app.navigationBars["Programma multi-settimana"].buttons["Salva"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        XCTAssertTrue(app.staticTexts["Settimana corrente: W1 / 12"].waitForExistence(timeout: 8))
        let changed = app.buttons["workout-day-fixture-w1d3"]; reveal(changed, in: app)
        XCTAssertTrue(changed.label.contains("Mercoledì calibrato TEST"))
        let check = app.buttons["program-protection-verify"]; reveal(check, in: app); check.tap()
        XCTAssertTrue(app.staticTexts["V2 attivo · W1 · 2 giornate protette · legacy e report conservati"].waitForExistence(timeout: 12))
    }
    func testExplicitV2ActivationSurvivesRelaunchAndNewSessionShowsV2() {
        let app = prepare()
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        XCTAssertTrue(app.staticTexts["Programma attivo · V2"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Settimana corrente: W1 / 12"].exists)
        let day = app.buttons["workout-day-fixture-w1d3"]; reveal(day, in: app); day.tap()
        XCTAssertTrue(app.staticTexts["Programma della sessione: Ufficiale protezione TEST"].waitForExistence(timeout: 8))
        let start = app.buttons["Inizia allenamento"]; reveal(start, in: app); start.tap()
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["Programma della sessione: Fallback conservato TEST"].exists)
    }
}
