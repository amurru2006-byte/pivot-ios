import XCTest

final class GuidedRepairInteractionTests: XCTestCase {
    override func tearDown() {
        attachFailureDiagnostics(name)
        super.tearDown()
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        scrollControlIntoView(element, in: app)
        XCTAssertTrue(element.isHittable)
        element.tap()
    }

    func testSettingsValidatesPreviewAndRequiresExplicitCorrection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let mistaken = "72700000-0000-4000-8000-000000000013"
        let genuine = "72700000-0000-4000-8000-000000000012"
        app.launchArguments = ["--interaction-test", "--effort-income-test", "--mistaken-advance-test"]
        app.launchEnvironment["PIVOT_QA_EFFORT_ID"] = UUID().uuidString
        app.launch()
        let settings = app.tabBars.buttons["Impostazioni"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        tap(app.buttons["settings-guided-repair"], in: app)

        let code = app.textFields["guided-repair-input"]
        let verify = app.buttons["guided-repair-verify"]
        let confirm = app.buttons["guided-repair-confirm"]
        func verifyText(_ text: String) {
            tap(code, in: app)
            // UI automation can deliver only a prefix on a slow runner.
            // Resume from the field's observed value and still require an exact match.
            var observed = ""
            for _ in 0..<18 {
                if observed == text { break }
                let chunk = String(text.dropFirst(observed.count).prefix(4))
                code.typeText(chunk)
                let oldLength = observed.count
                let progressed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    guard let next = code.value as? String, text.hasPrefix(next),
                          next.count > oldLength else { return false }
                    return true
                }, object: code)
                if XCTWaiter.wait(for: [progressed], timeout: 3) == .completed,
                   let next = code.value as? String {
                    XCTAssertTrue(text.hasPrefix(next))
                    observed = next
                } else if let next = code.value as? String, next != code.placeholderValue {
                    XCTAssertTrue(text.hasPrefix(next))
                    if text.hasPrefix(next) { observed = next }
                }
            }
            XCTAssertEqual(code.value as? String, text)
            XCTAssertTrue(verify.isEnabled)
            code.typeText("\n")
        }
        XCTAssertTrue(code.waitForExistence(timeout: 12))
        XCTAssertFalse(verify.isEnabled)
        verifyText("x")
        XCTAssertTrue(app.staticTexts["guided-repair-invalid"].waitForExistence(timeout: 15))
        XCTAssertFalse(confirm.exists)
        verifyText("PIVOT-REPAIR/1 cancel-mistaken-advance")
        XCTAssertTrue(app.staticTexts["guided-repair-reviewed"].waitForExistence(timeout: 15))
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(verify.isEnabled)

        let receipt = app.buttons["guided-repair-receipt-" + mistaken]
        func checkPreview() {
            tap(receipt, in: app)
            let cash = app.staticTexts["guided-repair-cash"]
            XCTAssertTrue(cash.waitForExistence(timeout: 15))
            XCTAssertEqual(String(cash.label.filter(\.isNumber)), "42502100")
            let credit = app.staticTexts["guided-repair-credit"]
            XCTAssertTrue(credit.exists)
            XCTAssertEqual(String(credit.label.filter(\.isNumber)), "850000")
            XCTAssertTrue(app.descendants(matching: .any)["guided-repair-affected-72700000-0000-4000-8000-000000000002"].firstMatch.exists)
        }
        checkPreview()
        tap(app.buttons["guided-repair-discard"], in: app)
        XCTAssertFalse(confirm.exists)
        checkPreview()
        tap(confirm, in: app)
        XCTAssertTrue(app.staticTexts["guided-repair-feedback"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["guided-repair-feedback"].label.contains("Correzione applicata"))
        XCTAssertFalse(receipt.exists)
        XCTAssertTrue(app.buttons["guided-repair-receipt-" + genuine].exists)

        let income = app.tabBars.buttons["Entrate"]
        XCTAssertTrue(income.waitForExistence(timeout: 15))
        income.tap()
        let total = app.staticTexts["income-summary-total"]
        if !total.waitForExistence(timeout: 12) { income.tap() }
        XCTAssertTrue(total.waitForExistence(timeout: 15))
        XCTAssertEqual(String(total.label.filter(\.isNumber)), "5400")
        XCTAssertEqual(String(app.staticTexts["income-advance-total"].label.filter(\.isNumber)), "000")
        XCTAssertEqual(String(app.staticTexts["income-outstanding-total"].label.filter(\.isNumber)), "1300")
    }
}
