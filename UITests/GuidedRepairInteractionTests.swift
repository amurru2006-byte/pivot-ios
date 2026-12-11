import XCTest

final class GuidedRepairInteractionTests: XCTestCase {
    func testSettingsValidatesRecipeAndCannotWriteBeforeTheMutationIsWired() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--interaction-test", "--backup-privacy-test"]
        app.launchEnvironment["PIVOT_QA_BACKUP_ID"] = UUID().uuidString
        app.launchEnvironment["PIVOT_QA_KEYCHAIN_ID"] = UUID().uuidString
        app.launch()
        let settings = app.tabBars.buttons["Impostazioni"]
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let shortcut = app.buttons["settings-guided-repair"]
        scrollControlIntoView(shortcut, in: app)
        XCTAssertTrue(shortcut.isHittable)
        shortcut.tap()

        let code = app.textFields["guided-repair-input"]
        let verify = app.buttons["guided-repair-verify"]
        XCTAssertTrue(code.waitForExistence(timeout: 12))
        XCTAssertFalse(verify.isEnabled)
        code.tap()
        code.typeText("full-restore")
        XCTAssertEqual(code.value as? String, "full-restore")
        XCTAssertTrue(verify.isEnabled)
        code.typeText("\n")
        XCTAssertTrue(app.staticTexts["guided-repair-invalid"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["guided-repair-reviewed"].exists)
        code.tap()
        code.typeText("PIVOT-REPAIR/1 cancel-mistaken-advance")
        XCTAssertEqual(code.value as? String, "PIVOT-REPAIR/1 cancel-mistaken-advance")
        XCTAssertTrue(verify.isEnabled)
        code.typeText("\n")
        XCTAssertTrue(app.staticTexts["guided-repair-reviewed"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["guided-repair-preview-only"].exists)
        XCTAssertFalse(app.buttons["Applica correzione"].exists)
        XCTAssertFalse(verify.isEnabled)
    }
}
