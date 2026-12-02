import XCTest

final class TrainingStructuredProgrammingInteractionTests: XCTestCase {
    override func tearDown() { attachFailureDiagnostics(name); super.tearDown() }
    private func reveal(_ element: XCUIElement, _ app: XCUIApplication) {
        scrollControlIntoView(element, in: app, maxSwipes: 24)
        XCTAssertTrue(element.isHittable, app.debugDescription)
        if app.navigationBars["Allenamento"].exists {
            let bar = app.descendants(matching: .any)["workout-recovery-bar"].firstMatch
            if bar.exists, bar.frame.intersects(app.frame) {
                XCTAssertLessThanOrEqual(element.frame.maxY, bar.frame.minY - 8, app.debugDescription)
            }
        }
    }
    private func prepare() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--interaction-test", "--training-program-test", "--structured-program-test"]
        app.launchEnvironment["PIVOT_QA_PROGRAM_ID"] = UUID().uuidString; app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        let fixture = app.buttons["structured-program-fixture"]; reveal(fixture, app); fixture.tap()
        let ready = app.staticTexts["Strutturato pronto"]; reveal(ready, app)
        XCTAssertTrue(ready.waitForExistence(timeout: 12))
        return app
    }
    private func start(_ app: XCUIApplication) {
        let day = app.buttons["workout-day-structured-w1-day"]; reveal(day, app); day.tap()
        let begin = app.buttons["Inizia allenamento"]; reveal(begin, app); begin.tap()
        XCTAssertTrue(app.staticTexts["Allenamento in corso"].waitForExistence(timeout: 12))
    }
    private func enter(_ value: String, _ field: XCUIElement, _ app: XCUIApplication, doneID: String = "pivot-keyboard-done") {
        reveal(field, app); XCTAssertTrue(field.isEnabled); XCTAssertTrue(app.frame.contains(field.frame))
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old == "—" ? 0 : old.count) + value)
        let typed = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: field)
        wait(for: [typed], timeout: 8); XCTAssertEqual(field.value as? String, value)
        let done = app.buttons[doneID]; XCTAssertTrue(done.waitForExistence(timeout: 8)); done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
    }
    private func reopenAndCheck(_ app: XCUIApplication, contains expected: [String]) {
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Palestra"].waitForExistence(timeout: 15)); app.tabBars.buttons["Palestra"].tap()
        let verify = app.buttons["structured-program-verify"]; reveal(verify, app); verify.tap()
        for fragment in expected + ["Promemoria conservato", "V2 attivo"] {
            let result = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 12), app.debugDescription)
        }
    }
    func testHeavySlowRoundHasOneConfirmationAndPersistsFourComponents() {
        let app = prepare(); start(app)
        for (number, side) in [(110, "right"), (111, "left"), (112, "left"), (113, "right")] {
            let id = String(format: "00000000-0000-0000-0000-%012d", number)
            enter("10", app.textFields["side-reps-\(id)-\(side)"], app)
        }
        for index in 0..<4 { XCTAssertFalse(app.buttons["set-done-round-row-\(index)"].exists) }
        XCTAssertFalse(app.staticTexts["workout-rest-countdown"].exists)
        let complete = app.buttons["round-done-round-row-1"]; reveal(complete, app); complete.tap()
        XCTAssertTrue(app.staticTexts["workout-rest-countdown"].waitForExistence(timeout: 8))
        reopenAndCheck(app, contains: ["Round componenti fatte 4", "Recupero 150", "Snapshot W1 29"])
    }
    func testPrescribedKgPrefillsAndActualOverrideKeepsTargetAfterRelaunch() {
        let app = prepare(); start(app)
        let weight = app.textFields["weight-load-row-0"]; reveal(weight, app)
        XCTAssertEqual(Double((weight.value as? String ?? "").replacingOccurrences(of: ",", with: ".")), 29)
        enter("25", weight, app); enter("10", app.textFields["reps-load-row-0"], app)
        let complete = app.buttons["set-done-load-row-0"]; reveal(complete, app); complete.tap()
        reopenAndCheck(app, contains: ["KG 25 / target 29", "Snapshot W1 29"])
    }
    func testPatchRequiresPreviewAndConfirmationAndKeepsStartedW1Snapshot() {
        let app = prepare(); start(app)
        app.navigationBars["Allenamento"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Palestra"].waitForExistence(timeout: 12))
        let open = app.buttons["training-program-open-patch"]
        scrollControlIntoView(open, in: app)
        open.tap()
        XCTAssertTrue(app.navigationBars["Patch del programma"].waitForExistence(timeout: 12))
        let program = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "programID: ")).firstMatch
        let version = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "baseProgramVersion: ")).firstMatch
        XCTAssertTrue(program.waitForExistence(timeout: 8)); XCTAssertTrue(version.exists)
        let id = String(program.label.dropFirst("programID: ".count)), base = String(version.label.dropFirst("baseProgramVersion: ".count))
        let json = "{\"formatVersion\":1,\"programID\":\"\(id)\",\"baseProgramVersion\":\"\(base)\",\"changes\":[{\"weekNumber\":2,\"dayID\":\"structured-w2-day\",\"exerciseID\":\"leg_extensions\",\"occurrenceID\":\"load-row\",\"changes\":{\"targetLoadKg\":59}}]}"
        XCTAssertFalse(app.buttons["program-patch-apply"].exists)
        enter(json, app.textViews["program-patch-text"], app, doneID: "program-patch-keyboard-done")
        let preview = app.buttons["program-patch-preview"]; reveal(preview, app); preview.tap()
        let change = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "→")).firstMatch
        reveal(change, app); XCTAssertTrue(change.label.contains("59 kg")); XCTAssertTrue(change.label.contains("29 kg"))
        let apply = app.buttons["program-patch-apply"]; reveal(apply, app); apply.tap()
        let status = app.staticTexts["program-patch-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 12)); XCTAssertTrue(status.label.contains("Patch salvata"))
        reopenAndCheck(app, contains: ["W2 59", "Snapshot W1 29"])
    }
    func testRemovingPrescribedWarmupAndAddingExtraKeepsOriginalSnapshot() {
        let app = prepare(); start(app)
        let row = app.otherElements["set-row-squat-row-0"]; reveal(row, app)
        let leftSwipeStart = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25))
        let leftSwipeEnd = row.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.25))
        leftSwipeStart.press(forDuration: 0.05, thenDragTo: leftSwipeEnd)
        let remove = app.buttons["delete-set-squat-row-0"]; XCTAssertTrue(remove.waitForExistence(timeout: 8)); remove.tap()
        let add = app.buttons["add-set-squat-row"]; reveal(add, app); add.tap()
        let warm = app.buttons["add-warmup-squat-row"]; XCTAssertTrue(warm.waitForExistence(timeout: 8)); warm.tap()
        reopenAndCheck(app, contains: ["Warm-up omessi 1 / extra 1", "Snapshot W1 29"])
    }
}
