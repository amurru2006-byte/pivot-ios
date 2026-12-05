import XCTest

final class TrainingGuideInteractionTests: XCTestCase {
    override func tearDown() {
        attachFailureDiagnostics("multimedia-workout-guide")
        super.tearDown()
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
        // A retry can reuse an already-activated fixture; normal first run imports the real PDF.
        if !day.exists {
            let importButton = app.buttons["import-training-guide-fixture"]; scrollControlIntoView(importButton, in: app); importButton.tap()
            let confirm = app.buttons["Conferma e importa programma e guide"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 15)); scrollControlIntoView(confirm, in: app); confirm.tap()
            let activate = app.buttons["Usa questo programma"]
            XCTAssertTrue(activate.waitForExistence(timeout: 10)); scrollControlIntoView(activate, in: app); activate.tap()
        }
        XCTAssertTrue(day.waitForExistence(timeout: 10)); scrollControlIntoView(day, in: app); day.tap()
        let start = app.buttons["Inizia allenamento"]
        if start.exists { scrollControlIntoView(start, in: app); start.tap() }
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 12))

        let weight = app.textFields["weight-squat-0"]
        scrollControlIntoView(weight, in: app); weight.tap(); weight.typeText("20")
        if app.buttons["Fine"].exists { app.buttons["Fine"].tap() }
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
        let guide = app.buttons["Guida all’esecuzione"]
        scrollControlIntoView(guide, in: app); guide.tap()
        XCTAssertTrue(objective.waitForExistence(timeout: 8))
        let duringGuide = countdown.label
        let tick = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", duringGuide), object: countdown)
        XCTAssertEqual(XCTWaiter.wait(for: [tick], timeout: 5), .completed, "Recovery must continue while the guide is open")
        XCTAssertTrue(countdown.exists)
        let zoom = app.buttons["exercise-guide-zoom"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 8)); scrollControlIntoView(zoom, in: app); zoom.tap()
        XCTAssertTrue(app.navigationBars["Dimostrazione"].waitForExistence(timeout: 5))
        app.buttons["Aumenta zoom"].tap()
        app.buttons["Chiudi"].tap()
        let next = app.buttons["exercise-guide-next"]; scrollControlIntoView(next, in: app); next.tap()
        let gif = app.buttons["exercise-guide-gif"]
        XCTAssertTrue(gif.waitForExistence(timeout: 8)); scrollControlIntoView(gif, in: app); gif.tap()
        XCTAssertEqual(gif.label, "Pausa GIF"); gif.tap()
        XCTAssertEqual(gif.label, "Riproduci GIF")
        for _ in 0..<8 { if guide.isHittable { break }; app.swipeDown() }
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
