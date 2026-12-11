import XCTest

final class TrainingUXInteractionTests: XCTestCase {
    override func tearDown() {
        attachFailureDiagnostics(name)
        super.tearDown()
    }

    private func startGym(layout: Bool = false, extraArguments: [String] = [], fixtureID: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--interaction-test", "--training-test", "--training-ux-test"] + extraArguments
        app.launchEnvironment["PIVOT_QA_TRAINING_ID"] = fixtureID ?? UUID().uuidString
        if layout { app.launchArguments.append("--training-layout-test") }
        app.launch()
        let gym = app.tabBars.buttons["Palestra"]
        XCTAssertTrue(gym.waitForExistence(timeout: 20))
        gym.tap()
        let screen = app.navigationBars["Palestra"]
        if !screen.waitForExistence(timeout: 12) {
            // Confirm the tab switch before searching fixtures. A cold
            // launch may leave the very first tap on the Home screen.
            XCTAssertTrue(gym.isHittable)
            gym.tap()
        }
        XCTAssertTrue(screen.waitForExistence(timeout: 15))
        return app
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        if !element.isHittable { scrollControlIntoView(element, in: app) }
        XCTAssertTrue(element.isHittable)
        element.tap()
    }

    private func screenshot(_ label: String, app: XCUIApplication) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = label
        image.lifetime = .keepAlways
        add(image)
    }

    private func openImport(in app: XCUIApplication, renamed: Bool = false) {
        tap(app.buttons[renamed ? "import-renamed-training-fixture" : "import-training-fixture"], in: app)
        XCTAssertTrue(app.navigationBars["Importazione"].waitForExistence(timeout: 15))
    }

    private func saveImport(in app: XCUIApplication) {
        tap(app.buttons["training-import-save"], in: app)
        let saved = app.staticTexts["training-import-saved-status"]
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        XCTAssertEqual(saved.label, "Salvato · non attivo")
    }

    private func activate(in app: XCUIApplication) {
        tap(app.buttons["Usa questa scheda"], in: app)
        let confirm = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Importazione"].waitForNonExistence(timeout: 15))
    }

    func testLiveRecordedSetMoveRequiresConfirmationAndDoesNotDuplicate() {
        let app = startGym(extraArguments: ["--training-set-reassignment-test"])
        tap(app.buttons["set-reassignment-qa-fixture"], in: app)
        tap(app.buttons["workout-recent-9029FA01-6A61-4509-9A96-C74F89053631"], in: app)
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].exists)

        previewSetMove(in: app, expectedLoad: "22.5", expectedReps: "8 Reps")
        app.navigationBars["Sposta serie"].buttons["Annulla"].tap()
        XCTAssertTrue(app.navigationBars["Sposta serie"].waitForNonExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["set-reassignment-source-qa-move-source-0"].exists)
        XCTAssertEqual(app.buttons["set-done-qa-move-source-0"].value as? String, "Fatta")

        previewSetMove(in: app, expectedLoad: "22.5", expectedReps: "8 Reps")
        confirmSetMove(in: app)
        assertMovedSet(in: app, expectedLoad: "22.5", expectedReps: "8 Reps")
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].exists)
    }

    func testClosedRecordedSetMovePersistsWithoutDuplicatingResult() {
        let app = launchReassignmentHistoryFixture()
        tap(app.buttons["set-reassignment-qa-fixture"], in: app)
        openReassignmentHistoryWorkout(in: app)
        previewSetMove(in: app, expectedLoad: "32.5", expectedReps: "7 Reps")
        confirmSetMove(in: app)
        assertMovedSet(in: app, expectedLoad: "32.5", expectedReps: "7 Reps")
    }

    // The focused job runs this exact case in a fresh xcodebuild after a
    // simulator shutdown. Never reseed or re-apply the correction here.
    func testClosedRecordedSetMoveSurvivesFreshAppAndSimulatorLaunch() {
        let app = launchReassignmentHistoryFixture()
        openReassignmentHistoryWorkout(in: app)
        assertMovedSet(in: app, expectedLoad: "32.5", expectedReps: "7 Reps")
    }

    private func launchReassignmentHistoryFixture() -> XCUIApplication {
        startGym(extraArguments: ["--training-set-reassignment-test"], fixtureID: "7213BD53-106B-4A5C-B161-C0025B8E48C1")
    }

    private func openReassignmentHistoryWorkout(in app: XCUIApplication) {
        let closedRow = app.buttons["workout-recent-9029FA01-6A61-4509-9A96-C74F89053632"]
        tap(closedRow, in: app)
        XCTAssertTrue(app.staticTexts["Allenamento terminato"].exists)
    }

    private func previewSetMove(in app: XCUIApplication, sourceOrdinal: Int = 0, expectedLoad: String, expectedReps: String) {
        // The real set-options item opens the real correction modal only
        // after the options modal finishes dismissal.
        tap(app.buttons["set-options-qa-move-source-\(sourceOrdinal)"], in: app)
        tap(app.buttons["set-reassignment-open"], in: app)
        XCTAssertTrue(app.navigationBars["Sposta serie"].waitForExistence(timeout: 20))
        tap(app.buttons["set-reassignment-existing-qa-move-target"], in: app)
        tap(app.buttons["set-reassignment-preview"], in: app)
        let preview = app.staticTexts["set-reassignment-preview-result"]
        XCTAssertTrue(preview.waitForExistence(timeout: 12))
        XCTAssertTrue(preview.label.replacingOccurrences(of: ",", with: ".").contains(expectedLoad))
        XCTAssertTrue(preview.label.contains(expectedReps))
    }

    private func confirmSetMove(in app: XCUIApplication) {
        tap(app.buttons["set-reassignment-confirm"], in: app)
        XCTAssertTrue(app.navigationBars["Sposta serie"].waitForNonExistence(timeout: 20))
    }

    private func assertMovedSet(in app: XCUIApplication, expectedLoad: String, expectedReps: String) {
        let origin = app.staticTexts["set-reassignment-source-qa-move-source-0"]
        scrollControlIntoView(origin, in: app)
        XCTAssertTrue(origin.exists)
        XCTAssertEqual(app.buttons["set-done-qa-move-source-0"].value as? String, "Da fare")
        let moved = app.staticTexts["set-reassignment-result-qa-move-target-1"]
        scrollControlIntoView(moved, in: app)
        XCTAssertTrue(moved.exists)
        XCTAssertTrue(moved.label.replacingOccurrences(of: ",", with: ".").contains(expectedLoad))
        XCTAssertTrue(moved.label.contains(expectedReps))
        XCTAssertEqual(app.buttons["set-done-qa-move-target-1"].value as? String, "Fatta")
        XCTAssertFalse(app.buttons["set-options-qa-move-target-2"].exists)
    }

    func testV9TwoMovedResultsAppearOnceInReopenedLocalReview() {
        let arguments = ["--training-set-reassignment-test", "--training-v9-integration-test"]
        let storeID = UUID().uuidString
        let app = startGym(extraArguments: arguments, fixtureID: storeID)
        tap(app.buttons["set-reassignment-qa-fixture"], in: app)
        openReassignmentHistoryWorkout(in: app)
        previewSetMove(in: app, expectedLoad: "32.5", expectedReps: "7 Reps")
        confirmSetMove(in: app)
        previewSetMove(in: app, sourceOrdinal: 1, expectedLoad: "39.5", expectedReps: "6 Reps")
        confirmSetMove(in: app)

        app.terminate()
        let reopened = startGym(extraArguments: arguments, fixtureID: storeID)
        openReassignmentHistoryWorkout(in: reopened)
        for (index, load, reps) in [(1, "32.5", "7 Reps"), (2, "39.5", "6 Reps")] {
            let result = reopened.staticTexts["set-reassignment-result-qa-move-target-\(index)"]
            scrollControlIntoView(result, in: reopened)
            XCTAssertTrue(result.exists)
            XCTAssertTrue(result.label.replacingOccurrences(of: ",", with: ".").contains(load))
            XCTAssertTrue(result.label.contains(reps))
        }
        XCTAssertFalse(reopened.buttons["set-options-qa-move-target-3"].exists)
        let back = reopened.navigationBars["Allenamento"].buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 12))
        back.tap()
        openReassignmentHistoryWorkout(in: reopened)
        tap(reopened.buttons["workout-reopen-local-review"], in: reopened)
        let facts = reopened.staticTexts["workout-local-review-counts"]
        XCTAssertTrue(facts.waitForExistence(timeout: 20))
        XCTAssertTrue(facts.label.contains("Serie registrate: 2"))
        XCTAssertTrue(reopened.staticTexts["workout-local-target-quantity"].label.contains("Nessun target semplice"))
    }

    func testCalendarWorkoutAsksForDayAndRequiresLocalConfirmation() {
        let app = startGym(extraArguments: ["--training-calendar-link-test"])
        tap(app.buttons["calendar-training-fixture"], in: app)
        let question = app.staticTexts["calendar-training-question"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        let choice = app.buttons["calendar-training-day-fixture-link-b"]
        XCTAssertTrue(choice.waitForExistence(timeout: 8))
        tap(choice, in: app)
        let selection = app.staticTexts["calendar-training-selection"]
        XCTAssertTrue(selection.waitForExistence(timeout: 12))
        XCTAssertTrue(selection.label.contains("Giornata B"))

        let link = app.buttons["calendar-training-link"]
        let confirmed = app.descendants(matching: .any)["calendar-training-confirmed"].firstMatch
        tap(link, in: app)
        let cancel = app.alerts.buttons["Annulla"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 8))
        cancel.tap()
        XCTAssertFalse(confirmed.exists)
        tap(link, in: app)
        let confirm = app.alerts.buttons["Conferma collegamento"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        XCTAssertTrue(confirmed.waitForExistence(timeout: 15))

        let summary = app.staticTexts["calendar-training-buffer-summary"]
        XCTAssertEqual(summary.label, "Margine: non impostato")
        let extras = app.buttons["calendar-training-edit-extras"]
        tap(extras, in: app)
        let margin = app.switches["calendar-training-buffer-toggle"]
        XCTAssertTrue(margin.waitForExistence(timeout: 12))
        tap(margin, in: app)
        XCTAssertEqual(summary.label, "Margine: 0 min")
        XCTAssertFalse(confirmed.exists)
        // The visible draft is not the saved link until the explicit alert is accepted.
        tap(link, in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 12))
        confirm.tap()
        XCTAssertTrue(confirmed.waitForExistence(timeout: 15))
        XCTAssertEqual(summary.label, "Margine: 0 min")
        XCTAssertTrue(margin.waitForNonExistence(timeout: 8))
    }

    func testNewWorkoutShowsAndFreezesAnExerciseBasedForecast() {
        let app = startGym(extraArguments: ["--training-program-test", "--structured-program-test"])
        tap(app.buttons["structured-program-fixture"], in: app)
        XCTAssertTrue(app.staticTexts["Strutturato pronto"].waitForExistence(timeout: 20))
        tap(app.buttons["workout-day-structured-w1-day"], in: app)
        let estimate = app.staticTexts["training-duration-prediction"]
        scrollControlIntoView(estimate, in: app)
        XCTAssertTrue(estimate.waitForExistence(timeout: 20))
        let prefix = "Durata prevista · "
        XCTAssertTrue(estimate.label.hasPrefix(prefix))
        let minutes = String(estimate.label.dropFirst(prefix.count))
        XCTAssertTrue(minutes.hasSuffix(" min"))
        let band = app.staticTexts["training-duration-band"]
        XCTAssertTrue(band.waitForExistence(timeout: 8))
        XCTAssertTrue(band.label.contains("0 di"))
        screenshot("palestra-previsione-senza-storico", app: app)

        tap(app.buttons["Inizia allenamento"], in: app)
        let savedHeading = "Previsione all’avvio · " + minutes
        let savedText = app.staticTexts.matching(NSPredicate(format: "label == %@", savedHeading)).firstMatch
        XCTAssertTrue(savedText.waitForExistence(timeout: 30))
        XCTAssertTrue(estimate.waitForNonExistence(timeout: 8))
    }

    func testImportCancellationExplicitActivationRenamedReuseAndArchive() {
        let app = startGym()
        let gallery = app.buttons["exercise-gallery-toggle"]
        tap(gallery, in: app)
        XCTAssertEqual(gallery.value as? String, "0 esercizi · Aperta")
        tap(gallery, in: app)
        openImport(in: app)
        tap(app.buttons["Annulla"], in: app)
        XCTAssertTrue(app.navigationBars["Importazione"].waitForNonExistence(timeout: 8))
        XCTAssertEqual(gallery.value as? String, "0 esercizi · Chiusa")
        XCTAssertFalse(app.buttons["training-plan-selector"].exists)

        openImport(in: app)
        saveImport(in: app)
        screenshot("palestra-import-saved-not-active", app: app)
        activate(in: app)
        XCTAssertTrue(app.buttons["workout-day-test-a"].waitForExistence(timeout: 8))
        XCTAssertEqual(gallery.value as? String, "1 esercizio · Chiusa")
        XCTAssertFalse(app.textFields["exercise-gallery-search"].exists)
        tap(gallery, in: app)
        let search = app.textFields["exercise-gallery-search"]
        tap(search, in: app); app.typeText("esercizio test")
        app.buttons["pivot-keyboard-done"].tap()
        XCTAssertTrue(app.buttons["exercise-statistics-test-exercise"].exists)
        screenshot("palestra-gallery-search", app: app)
        tap(gallery, in: app)
        XCTAssertFalse(app.textFields["exercise-gallery-search"].exists)

        openImport(in: app, renamed: true)
        XCTAssertTrue(app.buttons["training-import-reuse"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["training-import-update"].exists)
        XCTAssertTrue(app.buttons["training-import-distinct"].exists)
        screenshot("palestra-import-duplicate", app: app)
        tap(app.buttons["training-import-reuse"], in: app)
        XCTAssertTrue(app.staticTexts["Salvato · attivo"].waitForExistence(timeout: 15))
        tap(app.buttons["Chiudi"], in: app)

        let selector = app.buttons["training-plan-selector"]
        tap(selector, in: app)
        XCTAssertTrue(app.staticTexts["Attivo"].exists)
        tap(app.buttons["Archivia scheda"], in: app)
        let confirmArchive = app.alerts.buttons["Archivia"]
        XCTAssertTrue(confirmArchive.waitForExistence(timeout: 8))
        confirmArchive.tap()
        XCTAssertTrue(app.staticTexts["Archiviati"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["workout-day-test-a"].exists)
        XCTAssertEqual(gallery.value as? String, "1 esercizio · Chiusa")
        screenshot("palestra-archive-menu", app: app)
    }

    func testKeyboardTimerOrderAndTransparentAreaPassesThrough() {
        let app = startGym(layout: true)
        openImport(in: app); saveImport(in: app); activate(in: app)
        tap(app.buttons["workout-day-test-a"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        let kg = app.textFields["weight-test-exercise-0"]
        let reps = app.textFields["reps-test-exercise-0"]
        let keyboard = app.keyboards.firstMatch
        let fine = app.buttons["pivot-keyboard-done"]
        let timer = app.descendants(matching: .any)["workout-recovery-bar"].firstMatch
        let collapse = app.buttons["workout-rest-collapse"]
        let expand = app.buttons["workout-rest-expand"]

        tap(kg, in: app)
        XCTAssertTrue(keyboard.waitForExistence(timeout: 12))
        XCTAssertTrue(fine.waitForExistence(timeout: 8))
        app.typeText("20")
        assertDock(fine: fine, timer: timer, keyboard: keyboard)
        screenshot("palestra-keyboard-timer-expanded", app: app)
        collapse.tap()
        XCTAssertTrue(expand.waitForExistence(timeout: 8))
        assertDock(fine: fine, timer: timer, keyboard: keyboard)
        screenshot("palestra-keyboard-timer-compact", app: app)

        // Move the real reps field behind the transparent left side next to Fine.
        // An app-relative tap proves the button's row does not swallow that touch.
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<8 {
            let offset = fine.frame.midY - reps.frame.midY
            if reps.exists && abs(offset) < 14 { break }
            let y = (app.navigationBars["Allenamento"].frame.maxY + fine.frame.minY) / 2
            let start = origin.withOffset(CGVector(dx: 30, dy: y - app.frame.minY))
            let distance = min(90, max(-90, offset))
            start.press(forDuration: 0.06, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)))
        }
        XCTAssertTrue(reps.exists)
        let frame = reps.frame
        XCTAssertTrue((fine.frame.minY + 2...fine.frame.maxY - 2).contains(frame.midY), "Reps: \(frame), Fine: \(fine.frame)")
        XCTAssertLessThan(frame.midX, fine.frame.minX)
        origin.withOffset(CGVector(dx: frame.midX - app.frame.minX, dy: frame.midY - app.frame.minY)).tap()
        XCTAssertTrue(keyboard.exists)
        app.typeText("6")
        XCTAssertEqual(reps.value as? String, "6")
        XCTAssertEqual(kg.value as? String, "20")
        fine.tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        XCTAssertTrue(fine.waitForNonExistence(timeout: 8))
        XCTAssertTrue(expand.isHittable); expand.tap()
        XCTAssertTrue(collapse.waitForExistence(timeout: 8))

        tap(app.buttons["set-done-test-exercise-0"], in: app)
        let permission = app.alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            for title in ["Allow", "Consenti"] where permission.buttons[title].exists {
                permission.buttons[title].tap()
                break
            }
        }
        XCTAssertTrue(app.staticTexts["workout-rest-countdown"].waitForExistence(timeout: 8))
        screenshot("palestra-timer-running-keyboard-closed", app: app)
        // Keep enough time for simulator accessibility events before ending the
        // live countdown. The model tests cover the original deadline and edits.
        let extendRecovery = app.buttons["+30 s"]
        XCTAssertTrue(extendRecovery.waitForExistence(timeout: 8))
        extendRecovery.tap()
        let next = app.buttons["workout-next-set"]
        XCTAssertTrue(next.isHittable)
        next.tap()
        XCTAssertTrue(app.staticTexts["workout-nominal-countdown"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["workout-effort-delay"].exists)
        screenshot("palestra-early-ready-nominal-clock", app: app)
    }


    func testLateSetAndSuspendedWorkoutKeepTheRecordedPerformance() {
        let app = startGym(layout: true)
        openImport(in: app); saveImport(in: app); activate(in: app)
        tap(app.buttons["workout-day-test-a"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        let kg = app.textFields["weight-test-exercise-0"]
        let reps = app.textFields["reps-test-exercise-0"]
        let keyboard = app.keyboards.firstMatch
        let keyboardDone = app.buttons["pivot-keyboard-done"]
        // Navigate each field with the keyboard closed. The separate dock test
        // covers reaching the reps field while the timer and keyboard overlap.
        for (field, value) in [(kg, "20"), (reps, "6")] {
            tap(field, in: app)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 12))
            XCTAssertTrue(keyboardDone.waitForExistence(timeout: 8))
            app.typeText(value)
            XCTAssertEqual(field.value as? String, value)
            keyboardDone.tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        }
        XCTAssertEqual(kg.value as? String, "20")
        XCTAssertEqual(reps.value as? String, "6")
        let options = app.buttons["set-options-test-exercise-0"]
        tap(options, in: app)
        tap(app.buttons["set-record-late"], in: app)
        let permission = app.alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            for title in ["Allow", "Consenti"] where permission.buttons[title].exists {
                permission.buttons[title].tap()
                break
            }
        }
        XCTAssertTrue(app.navigationBars["Serie 1"].waitForNonExistence(timeout: 10))
        // The expanded recovery bar covers the suspension button at the
        // topmost scroll position on a compact simulator. Use its real
        // collapse control before returning to the workout header.
        let collapse = app.buttons["workout-rest-collapse"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 10))
        collapse.tap()
        XCTAssertTrue(app.buttons["workout-rest-expand"].waitForExistence(timeout: 8))
        let suspension = app.buttons["workout-suspension-toggle"]
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<5 {
            if suspension.isHittable { break }
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.30))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.62))
            start.press(forDuration: 0.06, thenDragTo: end)
        }
        XCTAssertTrue(suspension.isHittable); suspension.tap()
        XCTAssertTrue(app.staticTexts["Allenamento sospeso"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["workout-effective-duration"].exists)
        screenshot("palestra-suspended-workout", app: app)
        XCTAssertEqual(suspension.label, "Riprendi allenamento")
        suspension.tap()
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 8))
        tap(options, in: app)
        XCTAssertTrue(app.navigationBars["Serie 1"].waitForExistence(timeout: 12))
        let marker = app.staticTexts["set-late-recorded"]
        let sheet = app.collectionViews.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 8))
        // SwiftUI's Form does not expose cells below this half-height sheet
        // until they are scrolled into the accessibility tree.
        for _ in 0..<4 {
            if marker.exists && marker.isHittable { break }
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.82))
            let end = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.24))
            start.press(forDuration: 0.06, thenDragTo: end)
        }
        XCTAssertTrue(marker.exists && marker.isHittable, "The completed set must retain its late-registration marker after resuming.")
        screenshot("palestra-late-set-recorded", app: app)
        app.navigationBars["Serie 1"].buttons["Fine"].tap()
        XCTAssertTrue(app.navigationBars["Serie 1"].waitForNonExistence(timeout: 10))
        XCTAssertEqual(kg.value as? String, "20")
        XCTAssertEqual(reps.value as? String, "6")
    }


    func testSavedWorkoutShowsLocalReviewInsteadOfAutomaticPDF() {
        let app = startGym(layout: true)
        openImport(in: app); saveImport(in: app); activate(in: app)
        tap(app.buttons["workout-day-test-a"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        let finish = app.buttons["finish-workout-top"]
        tap(finish, in: app)
        let title = app.staticTexts["workout-local-review"]
        XCTAssertTrue(title.waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["workout-local-review-counts"].label.contains("Serie registrate: 0"))
        XCTAssertTrue(app.staticTexts["workout-local-sleep-unavailable"].exists)
        XCTAssertEqual(app.staticTexts["workout-local-target-quantity"].label,
                       "Nessun target semplice di ripetizioni o durata da confrontare.")
        XCTAssertFalse(app.staticTexts["workout-local-target-rir"].exists)
        XCTAssertEqual(app.staticTexts["workout-local-timing"].label, "Nessun intervallo tra conferme utilizzabile.")
        XCTAssertFalse(app.staticTexts["workout-local-answer"].exists)
        tap(app.buttons["workout-local-question-effort"], in: app)
        XCTAssertTrue(app.staticTexts["workout-local-answer"].label.contains("Non è stato registrato un RIR"))
        let close = app.buttons["workout-close-local-review"]
        XCTAssertTrue(close.waitForExistence(timeout: 12))
        close.tap()
        let reopen = app.buttons["workout-reopen-local-review"]
        tap(reopen, in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        let report = app.navigationBars["Report per il PT"]
        XCTAssertFalse(report.exists)
        tap(app.buttons["workout-export-local-review"], in: app)
        XCTAssertTrue(report.waitForExistence(timeout: 30))
    }

    func testCompactWorkoutPDFContent() {
        let app = startGym(extraArguments: ["--report-test"])
        tap(app.buttons["report-fixture"], in: app)
        let result = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "PDF verificato:")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 25))
    }

    func testClosingUnfinishedWorkoutKeepsResultsAndAllowsNewSession() {
        let app = startGym(layout: true)
        openImport(in: app); saveImport(in: app); activate(in: app)
        let day = app.buttons["workout-day-test-a"]
        tap(day, in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        let kg = app.textFields["weight-test-exercise-0"]
        let reps = app.textFields["reps-test-exercise-0"]
        let keyboard = app.keyboards.firstMatch
        for (field, value) in [(kg, "20"), (reps, "6")] {
            tap(field, in: app)
            // CI can lose the initial focus event while the live screen
            // settles. Retry only the tap if no keyboard has appeared;
            // this still requires real input and the complete session flow.
            if !keyboard.waitForExistence(timeout: 8) {
                XCTAssertTrue(field.isHittable)
                field.tap()
            }
            XCTAssertTrue(keyboard.waitForExistence(timeout: 12))
            app.typeText(value)
            let fine = app.buttons["pivot-keyboard-done"]
            XCTAssertTrue(fine.waitForExistence(timeout: 8))
            fine.tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        }
        let done = app.buttons["set-done-test-exercise-0"]
        tap(done, in: app)
        let permission = app.alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            for title in ["Allow", "Consenti"] where permission.buttons[title].exists {
                permission.buttons[title].tap()
                break
            }
        }
        let collapse = app.buttons["workout-rest-collapse"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 10))
        if collapse.isHittable { collapse.tap() }
        let close = app.buttons["abandon-workout"]
        tap(close, in: app)
        let keepWorking = app.alerts.buttons["Continua allenamento"]
        XCTAssertTrue(keepWorking.waitForExistence(timeout: 8))
        keepWorking.tap()
        XCTAssertTrue(close.exists)
        tap(close, in: app)
        let confirm = app.alerts.buttons["Chiudi e conserva le serie"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["workout-abandoned-label"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any)["workout-recovery-bar"].firstMatch.waitForNonExistence(timeout: 8))
        screenshot("palestra-closed-unfinished", app: app)

        tap(app.buttons["workout-day-history"], in: app)
        let stored = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-open-")).firstMatch
        XCTAssertTrue(stored.waitForExistence(timeout: 10))
        tap(stored, in: app)
        XCTAssertTrue(app.staticTexts["workout-abandoned-label"].waitForExistence(timeout: 10))
        scrollControlIntoView(kg, in: app)
        // The reopened history formats saved loads as "20,0" in Italian.
        let savedWeight = (kg.value as? String)?.replacingOccurrences(of: ",", with: ".")
        XCTAssertEqual(savedWeight.flatMap { Double($0) }, 20)
        scrollControlIntoView(reps, in: app)
        XCTAssertEqual(reps.value as? String, "6")
        for _ in 0..<4 {
            if day.exists { break }
            let back = app.navigationBars.firstMatch.buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            back.tap()
        }
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        tap(day, in: app)
        XCTAssertFalse(app.staticTexts["open-workout-conflict"].exists)
        tap(app.buttons["Inizia allenamento"], in: app)
        XCTAssertTrue(app.buttons["workout-suspension-toggle"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["workout-abandoned-label"].exists)
    }


    func testRetroactiveWorkoutPreservesResultsWithoutStartingATimer() {
        let app = startGym(layout: true, extraArguments: ["--retroactive-recording-test"])
        openImport(in: app); saveImport(in: app); activate(in: app)
        let timer = app.descendants(matching: .any)["workout-recovery-bar"].firstMatch
        tap(app.buttons["training-more-actions"], in: app)
        let entry = app.buttons["retroactive-workout-menu-item"]
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        let dayPicker = app.buttons["retroactive-day-test-a"]
        XCTAssertTrue(dayPicker.waitForExistence(timeout: 10))
        XCTAssertTrue(dayPicker.isHittable)
        dayPicker.tap()
        let form = app.collectionViews.firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 10))
        // The global helper uses the tab bar as an occlusion boundary. For
        // controls in a sheet, use the sheet's own scrollable form instead.
        func tapForm(_ control: XCUIElement) {
            for _ in 0..<4 {
                if control.exists && control.isHittable { break }
                let from = form.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.63))
                let to = form.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.31))
                from.press(forDuration: 0.05, thenDragTo: to)
            }
            XCTAssertTrue(control.isHittable)
            control.tap()
        }
        let select = app.switches["retroactive-set-0-0"]
        XCTAssertTrue(select.waitForExistence(timeout: 10))
        XCTAssertFalse(timer.exists)
        // SwiftUI exposes the label and the actual switch as nested
        // controls. Tapping the center of the outer row doesn't toggle it.
        let thumb = select.switches.firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 8))
        tapForm(thumb)
        XCTAssertEqual(select.value as? String, "1")
        let kg = app.textFields["retroactive-weight-0-0"]
        let reps = app.textFields["retroactive-reps-0-0"]
        let keyboard = app.keyboards.firstMatch
        for (field, value) in [(kg, "20"), (reps, "6")] {
            tapForm(field)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
            app.typeText(value)
            let done = app.buttons["retroactive-keyboard-done"]
            XCTAssertTrue(done.waitForExistence(timeout: 10))
            XCTAssertTrue(done.isHittable)
            done.tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 10))
        }
        let save = app.buttons["save-retroactive-workout"]
        tapForm(save)
        XCTAssertTrue(app.staticTexts["retroactive-workout-saved"].waitForExistence(timeout: 14))
        XCTAssertFalse(timer.exists)
        screenshot("palestra-retroactive-saved", app: app)

        let title = app.navigationBars["Giorno test"]
        let close = app.buttons["Chiudi"]
        if !close.exists || !close.isHittable {
            let back = title.buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            back.tap()
        }
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
        tap(app.buttons["workout-day-test-a"], in: app)
        XCTAssertTrue(app.buttons["Inizia allenamento"].exists)
        XCTAssertFalse(app.staticTexts["open-workout-conflict"].exists)
        tap(app.buttons["workout-day-history"], in: app)
        let savedRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-open-"))
        XCTAssertTrue(savedRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(savedRows.count, 1)
        tap(savedRows.firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["retroactive-workout-history-label"].waitForExistence(timeout: 10))
        XCTAssertFalse(timer.exists)
        let savedKg = app.textFields["weight-test-exercise-0"]
        let savedReps = app.textFields["reps-test-exercise-0"]
        scrollControlIntoView(savedKg, in: app)
        let number = (savedKg.value as? String)?.replacingOccurrences(of: ",", with: ".")
        XCTAssertEqual(number.flatMap { Double($0) }, 20)
        scrollControlIntoView(savedReps, in: app)
        XCTAssertEqual(savedReps.value as? String, "6")
        screenshot("palestra-retroactive-history", app: app)

        // Add one missing set directly to the existing closed workout.
        // This must not create another session or modify the first result.
        let missingKg = app.textFields["weight-test-exercise-1"]
        let missingReps = app.textFields["reps-test-exercise-1"]
        for (field, value) in [(missingKg, "25"), (missingReps, "5")] {
            tap(field, in: app)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
            let fine = app.buttons["pivot-keyboard-done"]
            XCTAssertTrue(fine.waitForExistence(timeout: 8))
            app.typeText(value)
            fine.tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        }
        let add = app.buttons["set-done-test-exercise-1"]
        tap(add, in: app)
        XCTAssertEqual(add.value as? String, "Fatta")
        XCTAssertFalse(timer.exists)
        tap(app.buttons["set-options-test-exercise-1"], in: app)
        let optionsBar = app.navigationBars["Serie 2"]
        XCTAssertTrue(optionsBar.waitForExistence(timeout: 8))
        let marker = app.staticTexts["set-retroactive-recorded"]
        let sheet = app.collectionViews.firstMatch
        for _ in 0..<4 {
            if marker.exists && marker.isHittable { break }
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.82))
            let end = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.24))
            start.press(forDuration: 0.06, thenDragTo: end)
        }
        XCTAssertTrue(marker.exists && marker.isHittable)
        screenshot("palestra-retroactive-missing-set", app: app)
        optionsBar.buttons["Fine"].tap()
        XCTAssertTrue(optionsBar.waitForNonExistence(timeout: 10))
        XCTAssertFalse(timer.exists)
        scrollControlIntoView(savedReps, in: app)
        XCTAssertEqual(savedReps.value as? String, "6")
        app.navigationBars["Allenamento"].buttons.firstMatch.tap()
        XCTAssertTrue(savedRows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(savedRows.count, 1)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "2 serie svolte")).firstMatch.exists)
    }


    func testHeavySlowDropHasOneConfirmationAndStartsRecoveryAfterTheRound() {
        let app = openStructuredWorkout()
        let complete = app.buttons["round-done-round-row-1"]
        let countdown = app.staticTexts["workout-rest-countdown"]
        let fine = app.buttons["pivot-keyboard-done"]
        let sides = ["right", "left", "left", "right"]
        let repIDs = sides.enumerated().map { index, side in
            "side-reps-00000000-0000-0000-0000-000000000\(110 + index)-\(side)"
        }
        let reps = repIDs.map { app.textFields[$0] }
        scrollControlIntoView(reps[0], in: app)
        let actualOrder = app.textFields.matching(NSPredicate(format: "identifier IN %@", repIDs)).allElementsBoundByIndex.map(\.identifier)
        XCTAssertEqual(actualOrder, repIDs)
        XCTAssertTrue(app.staticTexts["HEAVY"].exists)
        XCTAssertTrue(app.staticTexts["SLOW DROP"].exists)
        XCTAssertFalse(countdown.exists)

        // Loads are already provisioned by this synthetic program. Enter all
        // four actual repetition values, without repeatedly scrolling to kg.
        for (index, field) in reps.enumerated() {
            if !field.isHittable { scrollControlIntoView(field, in: app) }
            XCTAssertTrue(field.isHittable)
            field.tap()
            field.typeText(index < 2 ? "10" : "12")
            XCTAssertTrue(fine.waitForExistence(timeout: 8))
            fine.tap()
        }
        XCTAssertFalse(countdown.exists)
        let individual = (0..<4).map { "set-done-round-row-\($0)" }
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier IN %@", individual)).count, 0)
        XCTAssertEqual(app.buttons.matching(identifier: "round-done-round-row-1").count, 1)
        tap(complete, in: app)
        let permission = app.alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            for title in ["Allow", "Consenti"] where permission.buttons[title].exists {
                permission.buttons[title].tap()
                break
            }
        }
        XCTAssertTrue(countdown.waitForExistence(timeout: 10))
        XCTAssertEqual(complete.label, "Riapri round")
    }

    func testAddedHeavySlowRoundHasOneConfirmationAndNoInternalTimer() {
        let app = openStructuredWorkout()
        tap(app.buttons["add-set-round-row"], in: app)
        let addRound = app.buttons["add-complete-round-round-row"]
        XCTAssertTrue(addRound.waitForExistence(timeout: 12))
        addRound.tap()
        let nextRound = app.buttons["round-done-round-row-2"]
        XCTAssertTrue(nextRound.waitForExistence(timeout: 16))
        XCTAssertEqual(app.buttons.matching(identifier: "round-done-round-row-2").count, 1)
        let individual = (4..<8).map { "set-done-round-row-\($0)" }
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier IN %@", individual)).count, 0)
        XCTAssertFalse(app.staticTexts["workout-rest-countdown"].exists)
    }

    private func openStructuredWorkout() -> XCUIApplication {
        let app = startGym(extraArguments: ["--training-program-test", "--structured-program-test"])
        tap(app.buttons["structured-program-fixture"], in: app)
        XCTAssertTrue(app.staticTexts["Strutturato pronto"].waitForExistence(timeout: 12))
        tap(app.buttons["workout-day-structured-w1-day"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        return app
    }

    func testWorkoutFieldsAdaptToBodyweightAndTimedHolds() {
        let app = startGym()
        openImport(in: app); saveImport(in: app); activate(in: app)
        tap(app.buttons["workout-day-test-a"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        let kg = app.textFields["weight-test-exercise-0"]
        let reps = app.textFields["reps-test-exercise-0"]
        let duration = app.textFields["seconds-test-exercise-0"]
        scrollControlIntoView(reps, in: app)
        XCTAssertTrue(kg.exists)
        XCTAssertFalse(duration.exists)
        tap(app.buttons["Impostazioni esercizio"].firstMatch, in: app)

        func enable(_ label: String) {
            let outer = app.switches[label].firstMatch
            scrollControlIntoView(outer, in: app)
            XCTAssertTrue(outer.isHittable)
            XCTAssertEqual(outer.value as? String, "0")
            let isOn = NSPredicate(format: "value == %@", "1")
            // Target the visible switch thumb, not the accessibility row or label.
            let thumb = outer.coordinate(withNormalizedOffset: CGVector(dx: 0.87, dy: 0.5))
            thumb.tap()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isOn, object: outer)], timeout: 4) != .completed,
               outer.value as? String == "0" {
                thumb.tap()
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isOn, object: outer)], timeout: 6), .completed, label)
        }

        enable("Solo corpo libero")
        scrollControlIntoView(reps, in: app)
        XCTAssertTrue(kg.waitForNonExistence(timeout: 8))
        XCTAssertTrue(reps.exists)
        enable("Isometria · registra secondi")
        scrollControlIntoView(duration, in: app)
        XCTAssertTrue(reps.waitForNonExistence(timeout: 8))
        XCTAssertTrue(duration.exists)
        XCTAssertFalse(kg.exists)
        enable("Zavorra")
        scrollControlIntoView(duration, in: app)
        XCTAssertTrue(duration.exists)
        XCTAssertTrue(kg.exists)
        XCTAssertTrue(kg.label.contains("Zavorra"))
        screenshot("palestra-adaptive-weighted-hold", app: app)
    }

    func testPrescribedRIRDoesNotRequireRecordingActualEffort() {
        let app = startGym(extraArguments: ["--training-program-test", "--structured-program-test"])
        tap(app.buttons["structured-program-fixture"], in: app)
        XCTAssertTrue(app.staticTexts["Strutturato pronto"].waitForExistence(timeout: 12))
        tap(app.buttons["workout-day-structured-w1-day"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        let target = app.staticTexts["set-target-load-row-0"]
        scrollControlIntoView(target, in: app)
        XCTAssertTrue(target.label.contains("RIR 1–2"))
        XCTAssertFalse(app.staticTexts["RPE effettivo"].exists)
        XCTAssertFalse(app.staticTexts["oppure RIR"].exists)
        let kg = app.textFields["weight-load-row-0"]
        let reps = app.textFields["reps-load-row-0"]
        let fine = app.buttons["pivot-keyboard-done"]
        let keyboard = app.keyboards.firstMatch
        for (field, value) in [(kg, "29"), (reps, "10")] {
            scrollControlIntoView(field, in: app)
            let previous = field.value as? String ?? ""
            let numeric = previous.replacingOccurrences(of: ",", with: ".")
            if Double(numeric) == Double(value) { continue }
            tap(field, in: app)
            XCTAssertTrue(keyboard.waitForExistence(timeout: 10))
            if Double(numeric) != nil {
                app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
            }
            app.typeText(value)
            XCTAssertTrue(fine.waitForExistence(timeout: 8))
            fine.tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 8))
        }
        let done = app.buttons["set-done-load-row-0"]
        tap(done, in: app)
        let permission = app.alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            for title in ["Allow", "Consenti"] where permission.buttons[title].exists {
                permission.buttons[title].tap()
                break
            }
        }
        XCTAssertEqual(done.value as? String, "Fatta")
        screenshot("palestra-rir-target-actual-effort-optional", app: app)
    }


    func testSecondDayDoesNotStartBeforeClosingTheExistingSession() {
        let app = startGym(extraArguments: ["--training-program-test"])
        tap(app.buttons["program-v2-fixture"], in: app)
        let review = app.navigationBars["Conferma identità V2"]
        XCTAssertTrue(review.waitForExistence(timeout: 20))
        tap(app.buttons["Conferma e importa programma V2"], in: app)
        tap(app.buttons["Usa questo programma"], in: app)
        let activation = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(activation.waitForExistence(timeout: 8))
        activation.tap()
        // The slow simulator can retain the old sheet snapshot past the
        // transition. Verify that the activated program's days are exposed.
        let first = app.buttons["workout-day-fixture-w1d1"]
        let second = app.buttons["workout-day-fixture-w1d2"]
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        XCTAssertTrue(second.exists)
        let start = app.buttons["Inizia allenamento"]
        let suspend = app.buttons["workout-suspension-toggle"]
        let conflict = app.staticTexts["open-workout-conflict"]
        func goBack() {
            let back = app.navigationBars["Allenamento"].buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 8))
            back.tap()
        }
        tap(first, in: app)
        tap(start, in: app)
        XCTAssertTrue(suspend.waitForExistence(timeout: 12))
        tap(suspend, in: app)
        XCTAssertTrue(app.staticTexts["Allenamento sospeso"].waitForExistence(timeout: 8))
        goBack()
        tap(second, in: app)
        XCTAssertTrue(conflict.waitForExistence(timeout: 10))
        XCTAssertFalse(start.exists)
        let existing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "open-existing-workout-")).firstMatch
        XCTAssertTrue(existing.waitForExistence(timeout: 8))
        screenshot("palestra-other-day-conflict", app: app)
        tap(existing, in: app)
        XCTAssertTrue(app.staticTexts["Allenamento sospeso"].waitForExistence(timeout: 10))
        tap(suspend, in: app)
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 8))
        tap(app.buttons["abandon-workout"], in: app)
        let close = app.alerts.buttons["Chiudi e conserva le serie"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
        XCTAssertTrue(app.staticTexts["workout-abandoned-label"].waitForExistence(timeout: 12))
        goBack()
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        XCTAssertFalse(conflict.exists)
        tap(start, in: app)
        XCTAssertTrue(suspend.waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["workout-abandoned-label"].exists)
    }

    private func additionalWorkingSetRow(_ id: String) -> (XCUIApplication, XCUIElement) {
        let app = startGym(extraArguments: ["--training-extra-sets-test"])
        openImport(in: app); saveImport(in: app); activate(in: app)
        tap(app.buttons["workout-day-test-a"], in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 12))

        tap(app.buttons["add-set-\(id)"], in: app)
        let command = app.buttons["add-working-\(id)"]
        XCTAssertTrue(command.waitForExistence(timeout: 12))
        command.tap()
        let addDone = app.buttons["set-done-\(id)-1"]
        if !addDone.exists { scrollControlIntoView(addDone, in: app) }
        XCTAssertTrue(addDone.waitForExistence(timeout: 12))
        XCTAssertEqual(addDone.value as? String, "Da fare")
        return (app, app.descendants(matching: .any)["set-row-\(id)-1"].firstMatch)
    }

    func testAdditionalUnilateralSeriesUsesMovementFields() {
        let (_, paired) = additionalWorkingSetRow("qa-extra-paired")
        XCTAssertTrue(paired.exists)
        for side in ["left", "right"] {
            let repetition = NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "side-reps-", "-\(side)")
            let load = NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "side-load-", "-\(side)")
            XCTAssertEqual(paired.textFields.matching(repetition).count, 1)
            XCTAssertEqual(paired.textFields.matching(load).count, 1)
        }
        XCTAssertFalse(paired.textFields["reps-qa-extra-paired-1"].exists)
        XCTAssertFalse(paired.staticTexts["set-target-qa-extra-paired-1"].exists)
    }

    func testAdditionalBilateralSeriesUsesMovementFields() {
        let (_, standard) = additionalWorkingSetRow("qa-extra-standard")
        XCTAssertTrue(standard.textFields["weight-qa-extra-standard-1"].exists)
        XCTAssertTrue(standard.textFields["reps-qa-extra-standard-1"].exists)
        XCTAssertFalse(standard.textFields["seconds-qa-extra-standard-1"].exists)
    }

    func testAdditionalTimedSeriesUsesMovementFields() {
        let (app, timed) = additionalWorkingSetRow("qa-extra-timed")
        XCTAssertTrue(timed.textFields["seconds-qa-extra-timed-1"].exists)
        XCTAssertFalse(timed.textFields["weight-qa-extra-timed-1"].exists)
        XCTAssertFalse(timed.textFields["reps-qa-extra-timed-1"].exists)
        XCTAssertFalse(app.staticTexts["workout-rest-countdown"].exists)
    }

    func testLiveV1WorkoutAddsCatalogExercise() {
        let app = startGym()
        openImport(in: app); saveImport(in: app); activate(in: app)
        assertLiveCatalogExerciseAddition(in: app, dayID: "test-a", originalID: "test-exercise")
    }

    func testLiveV2WorkoutAddsCatalogExercise() {
        let app = startGym(extraArguments: ["--training-program-test"])
        tap(app.buttons["program-v2-fixture"], in: app)
        XCTAssertTrue(app.navigationBars["Conferma identità V2"].waitForExistence(timeout: 20))
        tap(app.buttons["Conferma e importa programma V2"], in: app)
        tap(app.buttons["Usa questo programma"], in: app)
        let activation = app.alerts.buttons["Conferma attivazione"]
        XCTAssertTrue(activation.waitForExistence(timeout: 8)); activation.tap()
        assertLiveCatalogExerciseAddition(in: app, dayID: "fixture-w1d1", originalID: "fixture-bench-stable")
    }

    private func assertLiveCatalogExerciseAddition(in app: XCUIApplication, dayID: String, originalID: String) {
        let day = app.buttons["workout-day-\(dayID)"]
        XCTAssertTrue(day.waitForExistence(timeout: 30)); tap(day, in: app)
        tap(app.buttons["Inizia allenamento"], in: app)
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 12))

        let original = app.buttons["exercise-options-\(originalID)"]
        let extra = app.buttons["exercise-options-catalog:Incline_Push-Up"]
        XCTAssertTrue(original.exists)
        XCTAssertFalse(extra.exists)
        tap(app.buttons["add-workout-exercise"], in: app)
        let query = app.textFields["exercise-search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 20))
        query.tap()
        query.typeText("push up")
        let keyboardDone = app.buttons["pivot-keyboard-done"]
        if keyboardDone.isHittable { keyboardDone.tap() }
        tap(app.buttons["exercise-search-result-Piegamenti"], in: app)
        tap(app.buttons["exercise-search-choice-catalog:Incline_Push-Up"], in: app)
        tap(app.buttons["Usa questo esercizio"], in: app)
        XCTAssertTrue(app.navigationBars["Aggiungi esercizio"].waitForNonExistence(timeout: 20))
        if !extra.exists { scrollControlIntoView(extra, in: app) }
        XCTAssertEqual(app.buttons.matching(identifier: "exercise-options-catalog:Incline_Push-Up").count, 1)
        XCTAssertTrue(original.exists)
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].exists)
    }

    private func assertDock(fine: XCUIElement, timer: XCUIElement, keyboard: XCUIElement,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(fine.isHittable, file: file, line: line)
        XCTAssertTrue(timer.exists, file: file, line: line)
        XCTAssertLessThanOrEqual(fine.frame.maxY, timer.frame.minY + 3, file: file, line: line)
        XCTAssertLessThanOrEqual(timer.frame.maxY, keyboard.frame.minY + 3, file: file, line: line)
    }
}
