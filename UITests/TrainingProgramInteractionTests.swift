import XCTest

final class TrainingProgramInteractionTests: XCTestCase {
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        for _ in 0..<24 {
            if element.isHittable { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: up ? -150 : 150)))
        }
        XCTAssertTrue(element.isHittable, app.debugDescription)
    }
    private func prepare(_ app: XCUIApplication) {
        continueAfterFailure = false
        app.launchArguments = ["--interaction-test", "--training-program-test"]
        app.launchEnvironment["PIVOT_QA_PROGRAM_ID"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        let fixture = app.buttons["program-v2-fixture"]
        reveal(fixture, in: app); fixture.tap()
        XCTAssertTrue(app.navigationBars["Conferma identità V2"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["12 settimane · 56 sedute"].waitForExistence(timeout: 8))
        let match = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Paused Bench Press → Bench Press")).firstMatch
        reveal(match, in: app); XCTAssertTrue(match.exists)
        let review = app.buttons["Rivedi tutte le settimane, varianti e prescrizioni"]
        reveal(review, in: app); review.tap()
        XCTAssertTrue(app.navigationBars["Programma V2 TEST"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["12 settimane · 56 sedute"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["TM iniziale bench: 100 kg"].waitForExistence(timeout: 8))
        app.navigationBars["Programma V2 TEST"].buttons.element(boundBy: 0).tap()
        let confirm = app.buttons["Conferma e importa programma V2"]; reveal(confirm, in: app); confirm.tap()
        XCTAssertTrue(app.staticTexts["Programma V2 TEST"].waitForExistence(timeout: 8))
        let activate = app.buttons["Usa questo programma"]; reveal(activate, in: app); activate.tap()
        let activation = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(activation.waitForExistence(timeout: 8)); activation.tap()
        XCTAssertTrue(app.navigationBars["Conferma identità V2"].waitForNonExistence(timeout: 15))
        reveal(app.staticTexts["Programma attivo · V2"], in: app, up: false)
        XCTAssertTrue(app.staticTexts["Programma attivo · V2"].waitForExistence(timeout: 8))
    }
    private func verify(_ app: XCUIApplication) {
        let check = app.buttons["program-v2-verify"]; reveal(check, in: app); check.tap()
        reveal(app.staticTexts["V2 conservata · TM 100 · 0 sessioni"], in: app)
        XCTAssertTrue(app.staticTexts["V2 conservata · TM 100 · 0 sessioni"].waitForExistence(timeout: 8))
    }
    func testV2ReviewConfirmationPersistsWithoutStartingASession() {
        let app = XCUIApplication(); prepare(app); verify(app)
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        verify(app)
    }
    func testOpeningCheckpointDoesNotChangeTMOrCreateSession() {
        let app = XCUIApplication(); prepare(app)
        let checkpoint = app.buttons["Checkpoint TM dopo W3"]
        reveal(checkpoint, in: app, up: false); checkpoint.tap()
        XCTAssertTrue(app.navigationBars["Training Max"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["e1RM recente non disponibile"].exists)
        let confirm = app.buttons["Rivedi e conferma i nuovi TM"]
        reveal(confirm, in: app); XCTAssertFalse(confirm.isEnabled)
        app.navigationBars["Training Max"].buttons.element(boundBy: 0).tap()
        verify(app)
    }
}
