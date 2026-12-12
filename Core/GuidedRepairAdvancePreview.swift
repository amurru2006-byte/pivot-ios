import Foundation

/// Local preview only. Nothing here is an import format or persisted separately.
struct GuidedRepairAdvancePreview {
    enum Failure: Error { case changed, missing }
    struct AffectedLesson: Identifiable, Equatable {
        let id: UUID
        let date: Date
        let beforeOutstanding: Int
        let afterOutstanding: Int
        let beforeFromAdvance: Int
        let afterFromAdvance: Int
    }
    private struct LedgerSnapshot: Encodable {
        let income: [IncomeEntry]
        let payments: [Payment]
        let uses: [IncomeAdvanceUse]?
        let edits: [IncomeEdit]?
    }

    let receiptID: UUID
    let amount: Int
    let clientName: String
    let receiptDate: Date?
    let cashBefore: Int
    let cashAfter: Int
    let creditBefore: Int
    let creditAfter: Int
    let affectedLessons: [AffectedLesson]
    let directReceipts: [Payment]?
    private let snapshot: Data
    private let date: Date

    private static func snapshot(_ data: AppData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(LedgerSnapshot(income: data.income, payments: data.payments,
                                                uses: data.incomeAdvanceUses, edits: data.incomeEdits))
    }

    static func prepare(receiptID: UUID, data: AppData, at date: Date = Date()) throws -> Self {
        guard let receipt = data.payments.first(where: { $0.id == receiptID && $0.receiptKind == .advance }),
              let source = data.income.first(where: { $0.id == receipt.incomeID }) else { throw Failure.missing }
        var projected = data
        try IncomeEdits.cancelMistakenAdvance(paymentID: receiptID, expectedCents: receipt.amountCents,
                                             now: date, data: &projected)
        return try make(source: source, receiptID: receiptID, amount: receipt.amountCents,
                        dateOfReceipt: receipt.date, directReceipts: nil, before: data, projected: projected, at: date)
    }

    static func prepareDirect(incomeID: UUID, data: AppData, at date: Date = Date()) throws -> Self {
        guard let lesson = data.income.first(where: { $0.id == incomeID }) else { throw Failure.missing }
        let receipts = data.payments.filter { $0.incomeID == incomeID && $0.receiptKind == .compensation }
        var projected = data
        let amount = try IncomeEdits.replaceMistakenDirectReceipts(incomeID: incomeID,
                            paymentIDs: Set(receipts.map(\.id)), now: date, data: &projected)
        return try make(source: lesson, receiptID: incomeID, amount: amount,
                        dateOfReceipt: lesson.date, directReceipts: receipts, before: data, projected: projected, at: date)
    }

    private static func make(source: IncomeEntry, receiptID: UUID, amount: Int, dateOfReceipt: Date?,
                             directReceipts: [Payment]?, before data: AppData, projected: AppData,
                             at date: Date) throws -> Self {
        let clientEntries = data.income.filter { $0.clientID == source.clientID }
        let clientEntryIDs = Set(clientEntries.map(\.id))
        let projectedByID = Dictionary(projected.income.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let beforeUses = Dictionary(grouping: data.incomeAdvanceUses ?? [], by: \.incomeID)
        let afterUses = Dictionary(grouping: projected.incomeAdvanceUses ?? [], by: \.incomeID)
        let affected = clientEntries.compactMap { before -> AffectedLesson? in
            guard let after = projectedByID[before.id] else { return nil }
            let prior = beforeUses[before.id] ?? []
            let later = afterUses[before.id] ?? []
            guard before.outstandingCents != after.outstandingCents || prior != later else { return nil }
            return AffectedLesson(id: before.id, date: before.date,
                                  beforeOutstanding: before.outstandingCents, afterOutstanding: after.outstandingCents,
                                  beforeFromAdvance: prior.reduce(0) { $0 + $1.cents },
                                  afterFromAdvance: later.reduce(0) { $0 + $1.cents })
        }.sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
        func cash(_ entries: [Payment]) throws -> Int {
            try IncomeSettlement.sum(entries.filter { clientEntryIDs.contains($0.incomeID) }.map(\.amountCents))
        }

        return Self(receiptID: receiptID, amount: amount, clientName: source.clientName,
                    receiptDate: dateOfReceipt, cashBefore: try cash(data.payments), cashAfter: try cash(projected.payments),
                    creditBefore: IncomeSettlement.available(clientID: source.clientID, data: data, at: date),
                    creditAfter: IncomeSettlement.available(clientID: source.clientID, data: projected, at: date),
                    affectedLessons: affected, directReceipts: directReceipts, snapshot: try snapshot(data), date: date)
    }

    /// Re-run the proven transaction on current data. Never install a preview
    /// copy or overwrite unrelated updates made while the user was reviewing.
    func apply(to current: inout AppData) throws {
        guard try Self.snapshot(current) == snapshot else { throw Failure.changed }
        if let directReceipts {
            _ = try IncomeEdits.replaceMistakenDirectReceipts(incomeID: receiptID,
                                      paymentIDs: Set(directReceipts.map(\.id)), now: date, data: &current)
        } else {
            try IncomeEdits.cancelMistakenAdvance(paymentID: receiptID, expectedCents: amount,
                                                 now: date, data: &current)
        }
    }
}
