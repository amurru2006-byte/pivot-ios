import Foundation

/// A recipe names an operation but cannot identify records, set amounts,
/// change fields or contain executable content. Parsing never accesses AppData.
enum GuidedRepairRecipe: Equatable {
    case cancelMistakenAdvance
    case replaceMistakenCashWithAdvance

    static let maximumInputBytes = 96
    private static let version = "PIVOT-REPAIR/1"

    var canonicalText: String {
        switch self {
        case .cancelMistakenAdvance: return Self.version + " cancel-mistaken-advance"
        case .replaceMistakenCashWithAdvance: return Self.version + " replace-mistaken-cash-with-advance"
        }
    }

    enum ParseError: Error, Equatable { case tooLong, invalidFormat, unsupportedOperation }

    static func parse(_ text: String) throws -> Self {
        guard text.utf8.prefix(maximumInputBytes + 1).count <= maximumInputBytes else { throw ParseError.tooLong }
        // Clipboard text may contain one final line ending. No other whitespace,
        // control sequences, Markdown, URL or encoded record data are interpreted.
        var line = text[...]
        if line.last == "\n" || line.last == "\r\n" { line.removeLast() }
        guard line.utf8.allSatisfy({ (0x20...0x7e).contains($0) }) else { throw ParseError.invalidFormat }
        let fields = line.split(separator: " ", omittingEmptySubsequences: false)
        guard fields.count == 2, fields[0] == version else { throw ParseError.invalidFormat }
        switch fields[1] {
        case "cancel-mistaken-advance": return .cancelMistakenAdvance
        case "replace-mistaken-cash-with-advance": return .replaceMistakenCashWithAdvance
        default: throw ParseError.unsupportedOperation
        }
    }
}
