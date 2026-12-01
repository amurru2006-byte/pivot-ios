import XCTest

final class RecoveryIncomeInteractionTests: XCTestCase {
    override func tearDown() { attachFailureDiagnostics(name); super.tearDown() }
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app=XCUIApplication();app.launchArguments=["--interaction-test","--effort-income-test"] + extra
        app.launchEnvironment["PIVOT_QA_EFFORT_ID"]=UUID().uuidString;app.launch()
        XCTAssertTrue(app.tabBars.buttons["Entrate"].waitForExistence(timeout:15));app.tabBars.buttons["Entrate"].tap();return app
    }
    private func receive(_ value: String, kind: String, app: XCUIApplication) {
        let entry=app.buttons["income-entry-88888888-8888-4888-8888-888888888882"]
        scrollControlIntoView(entry,in:app);entry.tap()
        let field=app.textFields["income-payment-amount"];scrollControlIntoView(field,in:app);field.tap();field.typeText(value)
        let picker=app.buttons["income-excess-choice"];scrollControlIntoView(picker,in:app);picker.tap();app.buttons[kind].tap()
        let save=app.buttons["Registra importo"];scrollControlIntoView(save,in:app);save.tap()
        XCTAssertTrue(app.staticTexts["Pagamento registrato."].waitForExistence(timeout:8))
        app.navigationBars.buttons.element(boundBy:0).tap()
    }
    func testAdvanceThenReducedCashSettlesNextLessonAndSurvivesRelaunch() {
        let app=launch();receive("20",kind:"Anticipo",app:app)
        let advance=app.staticTexts["income-advance-total"];scrollControlIntoView(advance,in:app);XCTAssertTrue(advance.label.contains("5,00"))
        let add=app.buttons["Registra attività"];scrollControlIntoView(add,in:app);add.tap()
        let paid=app.switches["income-manual-has-receipt"];scrollControlIntoView(paid,in:app);tapVisibleSwitchOnce(paid,to:true,in:app,touchCurrentKnob:true)
        let amount=app.textFields["income-manual-received"];scrollControlIntoView(amount,in:app);amount.tap();amount.typeText("10")
        let save=app.buttons["income-manual-save"];scrollControlIntoView(save,in:app);save.tap()
        XCTAssertTrue(app.navigationBars["Entrate"].waitForExistence(timeout:10))
        app.terminate();app.launch();XCTAssertTrue(app.tabBars.buttons["Entrate"].waitForExistence(timeout:15));app.tabBars.buttons["Entrate"].tap()
        let total=app.staticTexts["income-summary-total"];scrollControlIntoView(total,in:app);XCTAssertTrue(total.label.contains("30,00"))
        XCTAssertTrue(app.staticTexts["income-advance-total"].label.contains("0,00"))
        XCTAssertTrue(app.staticTexts["income-outstanding-total"].label.contains("0,00"))
    }
    func testTipAddsCashWithoutPayingTheOlderLesson() {
        let app=launch(["--tip-debt-test"]);receive("20",kind:"Mancia aggiuntiva",app:app)
        let total=app.staticTexts["income-summary-total"];scrollControlIntoView(total,in:app);XCTAssertTrue(total.label.contains("20,00"))
        XCTAssertTrue(app.staticTexts["income-advance-total"].label.contains("0,00"))
        XCTAssertTrue(app.staticTexts["income-outstanding-total"].label.contains("15,00"))
    }
    func testCustomCategoryAndSortSelectionPersistWithoutRenamingContacts() {
        let app=launch();let open=app.buttons["income-categories-open"];scrollControlIntoView(open,in:app);open.tap()
        let field=app.textFields["income-category-name"];scrollControlIntoView(field,in:app);field.tap();field.typeText("Secondo lavoro QA")
        app.buttons["Crea categoria"].tap();XCTAssertTrue(app.switches["Secondo lavoro QA"].waitForExistence(timeout:8))
        let order=app.buttons["income-category-sort"];scrollControlIntoView(order,in:app);order.tap();app.buttons["Rendimento €/ora"].tap()
        app.terminate();app.launch();XCTAssertTrue(app.tabBars.buttons["Entrate"].waitForExistence(timeout:15));app.tabBars.buttons["Entrate"].tap()
        scrollControlIntoView(open,in:app);open.tap();XCTAssertTrue(order.waitForExistence(timeout:8));XCTAssertTrue(order.label.contains("Rendimento"))
        XCTAssertTrue(app.switches["Secondo lavoro QA"].exists)
    }
    func testSharedWidgetViewTransitionsAtZeroAndOnlyCountsDelayAfterAllowance() {
        continueAfterFailure=false
        let app=XCUIApplication();app.launchArguments=["--preview","--screen=workout-widget","--effort-preview-test"];app.launch()
        XCTAssertTrue(app.staticTexts["Recupero · Bench Press Timing QA"].waitForExistence(timeout:10))
        XCTAssertFalse(app.staticTexts["live-effort-delay"].exists)
        XCTAssertTrue(app.buttons["Conferma serie"].waitForExistence(timeout:22))
        XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"live-effort-delay").firstMatch.waitForExistence(timeout:10))
        let image=XCTAttachment(screenshot:app.screenshot());image.name="effort-widget-shared-view-synthetic";image.lifetime = .keepAlways;add(image)
    }
}
