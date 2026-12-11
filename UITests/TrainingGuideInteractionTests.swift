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

    private func revealGuideControl(_ control: XCUIElement, in app: XCUIApplication) {
        let screen = app.frame
        let navigation = app.navigationBars["Allenamento"]
        let recovery = app.descendants(matching: .any)["workout-recovery-bar"].firstMatch
        // A whole-screen swipe can jump over the entire image between the
        // navigation and recovery bars. Use measured drags, then apply the
        // normal visibility and hittability guard before interacting.
        for _ in 0..<15 {
            let frame = control.frame
            let top = navigation.frame.maxY + 12
            let bottom = (recovery.exists ? recovery.frame.minY : screen.maxY - 34) - 12
            guard !frame.isEmpty, frame.height < bottom - top,
                  top.isFinite, bottom.isFinite else { break }
            if frame.minY >= top && frame.maxY <= bottom { break }
            let center = (top + bottom) / 2
            let limit = min(115, (bottom - top) / 3)
            let distance = max(-limit, min(limit, center - frame.midY))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: (center - screen.minY) / screen.height))
            start.press(forDuration: 0.08, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
                        withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        scrollControlIntoView(control, in: app)
    }

    func testLiveV3WorkoutAddsCatalogExerciseWithoutInventingTarget() {
        let app = launchV3ExtraWorkoutFixture()
        let day = app.buttons["workout-day-w1d1"]
        XCTAssertFalse(day.exists, "The synthetic V3 must be freshly imported for this part")
        tapV3(app.buttons["import-training-guide-fixture"], in: app)
        let review = app.navigationBars["Conferma identità V2"]
        XCTAssertTrue(review.waitForExistence(timeout: 20))
        tapV3(app.buttons["Conferma e importa programma e guide"], in: app)
        tapV3(app.buttons["Usa questo programma"], in: app)
        let activate = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(activate.waitForExistence(timeout: 8)); activate.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 18)); tapV3(day, in: app)
        tapV3(app.buttons["Inizia allenamento"], in: app)
        tapV3(app.buttons["add-workout-exercise"], in: app)
        let query = app.textFields["exercise-search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 20))
        query.tap()
        query.typeText("push up")
        let keyboardDone = app.buttons["pivot-keyboard-done"]
        if keyboardDone.isHittable { keyboardDone.tap() }
        tapV3(app.buttons["exercise-search-result-Piegamenti"], in: app)
        tapV3(app.buttons["exercise-search-choice-catalog:Incline_Push-Up"], in: app)
        XCTAssertTrue(app.staticTexts["exercise-target-help"].exists)
        tapV3(app.buttons["Usa questo esercizio"], in: app)
        XCTAssertTrue(app.navigationBars["Aggiungi esercizio"].waitForNonExistence(timeout: 16))
        assertV3ExtraAndOriginal(in: app)
    }

    // CI runs this in a separate xcodebuild after shutting down and booting
    // the simulator. No import/start button is tapped here: all state must
    // come from the completed first journey's durable test store.
    func testV3ExtraSurvivesFreshAppAndSimulatorLaunch() {
        let app = launchV3ExtraWorkoutFixture()
        let day = app.buttons["workout-day-w1d1"]
        XCTAssertTrue(day.waitForExistence(timeout: 20)); tapV3(day, in: app)
        assertV3ExtraAndOriginal(in: app)
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].exists)
        XCTAssertFalse(app.buttons["Inizia allenamento"].exists)
    }

    private func launchV3ExtraWorkoutFixture() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--interaction-test", "--multimedia-guide-test"]
        // Dedicated store for these two steps, on the same freshly provisioned
        // ephemeral CI simulator. Other guide tests retain randomized stores.
        app.launchEnvironment["PIVOT_QA_GUIDE_ID"] = "D1EB2E15-5BA9-4012-A8E9-D3F87C110873"
        app.launch()
        let gym = app.tabBars.buttons["Palestra"]
        XCTAssertTrue(gym.waitForExistence(timeout: 20)); gym.tap()
        return app
    }

    private func tapV3(_ element: XCUIElement, in app: XCUIApplication) {
        if !element.isHittable { scrollControlIntoView(element, in: app) }
        XCTAssertTrue(element.isHittable); element.tap()
    }

    private func assertV3ExtraAndOriginal(in app: XCUIApplication) {
        let extra = app.buttons["exercise-options-catalog:Incline_Push-Up"]
        if !extra.exists { scrollControlIntoView(extra, in: app) }
        XCTAssertTrue(extra.exists)
        XCTAssertTrue(app.buttons["exercise-options-squat"].exists)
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
        let activate = app.buttons["Usa questo programma"]
        XCTAssertTrue(activate.waitForExistence(timeout: 15))
        scrollControlIntoView(activate, in: app); activate.tap()
        let activation = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(activation.waitForExistence(timeout: 8)); activation.tap()
        XCTAssertTrue(review.waitForNonExistence(timeout: 15))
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
        revealGuideControl(guide, in: app); guide.tap()
        XCTAssertTrue(objective.waitForExistence(timeout: 8))
        let duringGuide = countdown.label
        let tick = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", duringGuide), object: countdown)
        XCTAssertEqual(XCTWaiter.wait(for: [tick], timeout: 5), .completed, "Recovery must continue while the guide is open")
        XCTAssertTrue(countdown.exists)
        let zoom = app.buttons["exercise-guide-zoom"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 8)); revealGuideControl(zoom, in: app); zoom.tap()
        let demonstration = app.navigationBars["Dimostrazione"]
        XCTAssertTrue(demonstration.waitForExistence(timeout: 5))
        demonstration.buttons["Aumenta zoom"].tap()
        demonstration.buttons["Chiudi"].tap()
        XCTAssertTrue(demonstration.waitForNonExistence(timeout: 8))
        let next = app.buttons["exercise-guide-next"]; revealGuideControl(next, in: app); next.tap()
        let gif = app.buttons["exercise-guide-gif"]
        XCTAssertTrue(gif.waitForExistence(timeout: 8)); revealGuideControl(gif, in: app); gif.tap()
        let playing = expectation(for: NSPredicate(format: "label == %@", "Pausa GIF"), evaluatedWith: gif)
        wait(for: [playing], timeout: 8)
        revealGuideControl(gif, in: app); gif.tap()
        let paused = expectation(for: NSPredicate(format: "label == %@", "Riproduci GIF"), evaluatedWith: gif)
        wait(for: [paused], timeout: 8)
        revealGuideControl(guide, in: app); guide.tap()
        XCTAssertFalse(objective.exists)
        XCTAssertTrue(app.buttons["set-done-squat-0"].exists)
        XCTAssertTrue(app.buttons["finish-workout-top"].exists)

        app.terminate(); app.launch(); XCTAssertTrue(gym.waitForExistence(timeout: 15)); gym.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 10)); scrollControlIntoView(day, in: app); day.tap()
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 10))
        revealGuideControl(guide, in: app); guide.tap()
        XCTAssertTrue(objective.waitForExistence(timeout: 8))
        XCTAssertTrue(zoom.waitForExistence(timeout: 8))
    }
}
