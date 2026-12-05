import XCTest

final class TrainingGuideInteractionTests: XCTestCase {
    override func tearDown() {
        attachFailureDiagnostics("multimedia-workout-guide")
        super.tearDown()
    }

    private func enter(_ value: String, in field: XCUIElement, app: XCUIApplication) {
        scrollControlIntoView(field, in: app)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        field.typeText(value)
        let typed = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: field)
        wait(for: [typed], timeout: 8)
        // The keyboard moves the recovery bar up to the field's baseline.
        // Dismiss it before revealing the next field with the viewport guard.
        let done = app.buttons["pivot-keyboard-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 8)); done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
    }

    func testImportedGuideDisplaysOfflineAndDoesNotInterruptWorkout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--interaction-test", "--multimedia-guide-test"]
        app.launchEnvironment["PIVOT_QA_GUIDE_ID"] = UUID().uuidString
        app.launch()
        let gym = app.tabBars.buttons["Palestra"]
        XCTAssertTrue(gym.waitForExistence(timeout: 20)); gym.tap()
        let day = app.buttons["workout-day-w1d1"]
        XCTAssertFalse(day.exists)
        let importButton = app.buttons["import-training-guide-fixture"]
        scrollControlIntoView(importButton, in: app); importButton.tap()
        let review = app.navigationBars["Conferma identità V2"]
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        // Form only exposes rows near its viewport. Wait for the sheet, then
        // bring the media summary and confirmation into the hierarchy.
        let mediaSummary = app.staticTexts["1 guide tecniche · 2 media incorporati"]
        scrollControlIntoView(mediaSummary, in: app)
        XCTAssertTrue(mediaSummary.exists)
        let confirm = app.buttons["Conferma e importa programma e guide"]
        scrollControlIntoView(confirm, in: app); confirm.tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 15))
        let activate = app.buttons["Usa questo programma"]
        scrollControlIntoView(activate, in: app); activate.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 10)); scrollControlIntoView(day, in: app); day.tap()
        let start = app.buttons["Inizia allenamento"]
        if start.exists { scrollControlIntoView(start, in: app); start.tap() }
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 12))

        enter("20", in: app.textFields["weight-squat-0"], app: app)
        // The PDF prescribes five reps, but completing the set still requires
        // the actual reps to be recorded.
        enter("5", in: app.textFields["reps-squat-0"], app: app)
        let done = app.buttons["set-done-squat-0"]
        scrollControlIntoView(done, in: app); done.tap()
        let permission = app.alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            for label in ["Allow", "Consenti"] where permission.buttons[label].exists { permission.buttons[label].tap(); break }
        }
        let countdown = app.staticTexts["workout-rest-countdown"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 8))
        let objective = app.staticTexts["Ripetere lo squat con un movimento controllato."]
        XCTAssertFalse(objective.exists)
        let guide = app.buttons["exercise-guide-squat"]
        scrollControlIntoView(guide, in: app); guide.tap()
        XCTAssertTrue(objective.waitForExistence(timeout: 8))
        let duringGuide = countdown.label
        let tick = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", duringGuide), object: countdown)
        XCTAssertEqual(XCTWaiter.wait(for: [tick], timeout: 5), .completed, "Recovery must continue while the guide is open")
        XCTAssertTrue(countdown.exists)
        let zoom = app.buttons["exercise-guide-zoom"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 8)); scrollControlIntoView(zoom, in: app); zoom.tap()
        let demonstration = app.navigationBars["Dimostrazione"]
        XCTAssertTrue(demonstration.waitForExistence(timeout: 5))
        demonstration.buttons["Aumenta zoom"].tap()
        demonstration.buttons["Chiudi"].tap()
        XCTAssertTrue(demonstration.waitForNonExistence(timeout: 8))
        let next = app.buttons["exercise-guide-next"]; scrollControlIntoView(next, in: app); next.tap()
        let gif = app.buttons["exercise-guide-gif"]
        XCTAssertTrue(gif.waitForExistence(timeout: 8)); scrollControlIntoView(gif, in: app); gif.tap()
        let playing = expectation(for: NSPredicate(format: "label == %@", "Pausa GIF"), evaluatedWith: gif)
        wait(for: [playing], timeout: 8)
        scrollControlIntoView(gif, in: app); gif.tap()
        let paused = expectation(for: NSPredicate(format: "label == %@", "Riproduci GIF"), evaluatedWith: gif)
        wait(for: [paused], timeout: 8)
        scrollControlIntoView(guide, in: app); guide.tap()
        XCTAssertFalse(objective.exists)
        XCTAssertTrue(app.buttons["set-done-squat-0"].exists)
        XCTAssertTrue(app.buttons["finish-workout-top"].exists)

        app.terminate(); app.launch(); XCTAssertTrue(gym.waitForExistence(timeout: 15)); gym.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 10)); scrollControlIntoView(day, in: app); day.tap()
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 10))
        scrollControlIntoView(guide, in: app); guide.tap()
        XCTAssertTrue(objective.waitForExistence(timeout: 8))
        XCTAssertTrue(zoom.waitForExistence(timeout: 8))
    }
}
