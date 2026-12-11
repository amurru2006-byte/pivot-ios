import XCTest

final class IncomeAdvanceCancellationInteractionTests: XCTestCase {
    private let cash = "72700000-0000-4000-8000-000000000011"
    private let genuine = "72700000-0000-4000-8000-000000000012"
    private let mistaken = "72700000-0000-4000-8000-000000000013"
    private let other = "72700000-0000-4000-8000-000000000014"
    private let affected = "72700000-0000-4000-8000-000000000002"

    override func tearDown() {
        attachFailureDiagnostics(name)
        super.tearDown()
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        scrollControlIntoView(element, in: app)
        XCTAssertTrue(element.isHittable)
        element.tap()
    }

    private func launchIncome(_ app: XCUIApplication) {
        app.launch()
        let tab = app.tabBars.buttons["Entrate"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()
        let screen = app.navigationBars["Entrate"]
        if !screen.waitForExistence(timeout: 12) { tab.tap() }
        XCTAssertTrue(screen.waitForExistence(timeout: 20))
    }

    private func assertMoney(_ app: XCUIApplication, _ id: String, _ cents: String) {
        let value = app.staticTexts[id]
        XCTAssertTrue(value.waitForExistence(timeout: 15))
        XCTAssertEqual(String(value.label.filter(\.isNumber)), cents)
    }

    func testMistakenAdvanceRequiresConfirmationAndPreservesRealReceipts() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--interaction-test", "--effort-income-test", "--mistaken-advance-test"]
        app.launchEnvironment["PIVOT_QA_EFFORT_ID"] = UUID().uuidString
        launchIncome(app)
        assertMoney(app, "income-summary-total", "7550")
        assertMoney(app, "income-advance-total", "850")
        assertMoney(app, "income-outstanding-total", "000")

        tap(app.buttons["receipt-detail-" + mistaken], in: app)
        XCTAssertTrue(app.navigationBars["Pagamento"].waitForExistence(timeout: 15))
        let wrongEdit = app.buttons["income-edit-receipt-" + mistaken]
        tap(wrongEdit, in: app)
        let cancelAdvance = app.buttons["income-void-mistaken-advance"]
        tap(cancelAdvance, in: app)
        let keep = app.buttons["Non modificare"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 12))
        keep.tap()
        XCTAssertTrue(cancelAdvance.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Importo attuale:")).firstMatch.exists)

        tap(cancelAdvance, in: app)
        let confirm = app.buttons["Conferma annullamento"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 12))
        confirm.tap()
        XCTAssertTrue(cancelAdvance.waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.navigationBars["Pagamento"].waitForExistence(timeout: 15))
        XCTAssertFalse(wrongEdit.exists)
        XCTAssertTrue(app.buttons["income-edit-receipt-" + cash].exists)
        XCTAssertTrue(app.buttons["income-edit-receipt-" + genuine].exists)

        app.terminate()
        launchIncome(app)
        assertMoney(app, "income-summary-total", "5400")
        assertMoney(app, "income-advance-total", "000")
        assertMoney(app, "income-outstanding-total", "1300")
        let otherReceipt = app.buttons["receipt-detail-" + other]
        scrollControlIntoView(otherReceipt, in: app)
        XCTAssertTrue(otherReceipt.isHittable)
        XCTAssertFalse(app.buttons["receipt-detail-" + mistaken].exists)
        let unpaidLesson = app.buttons["income-entry-" + affected]
        scrollControlIntoView(unpaidLesson, in: app)
        XCTAssertTrue(unpaidLesson.isHittable)
    }
}
