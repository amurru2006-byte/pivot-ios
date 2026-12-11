import XCTest
@testable import PivotCore

final class GuidedRepairRecipeTests: XCTestCase {
    func testCanonicalOperationCanOnlyDeclareOneIntent() throws {
        let recipe = GuidedRepairRecipe.cancelMistakenAdvance
        XCTAssertEqual(try GuidedRepairRecipe.parse(recipe.canonicalText), recipe)
        XCTAssertEqual(try GuidedRepairRecipe.parse(recipe.canonicalText + "\n"), recipe)
        XCTAssertEqual(try GuidedRepairRecipe.parse(recipe.canonicalText + "\r\n"), recipe)
    }

    func testRejectsFieldsSecretsUnknownVersionsAndEncodedContent() {
        let code = GuidedRepairRecipe.cancelMistakenAdvance.canonicalText
        for rejected in [
            "", "PIVOT-REPAIR/2 cancel-mistaken-advance", "PIVOT-REPAIR/1 rewrite-all",
            code + " record=example", code + " 12", code + "\n" + code,
            code + "\n\n", code + "\u{0000}", code + "\u{200B}",
            " " + code, code.replacingOccurrences(of: " ", with: "  "),
            "{\"op\":\"cancel-mistaken-advance\"}", "```" + code + "```",
            String(repeating: "A", count: GuidedRepairRecipe.maximumInputBytes + 1),
            String(repeating: "💚", count: GuidedRepairRecipe.maximumInputBytes)
        ] {
            XCTAssertThrowsError(try GuidedRepairRecipe.parse(rejected))
        }
    }

    func testUnknownOperationsAndOversizedInputFailClosed() {
        XCTAssertThrowsError(try GuidedRepairRecipe.parse("PIVOT-REPAIR/1 erase")) {
            XCTAssertEqual($0 as? GuidedRepairRecipe.ParseError, .unsupportedOperation)
        }
        XCTAssertThrowsError(try GuidedRepairRecipe.parse(String(repeating: "X", count: 97))) {
            XCTAssertEqual($0 as? GuidedRepairRecipe.ParseError, .tooLong)
        }
    }
}
