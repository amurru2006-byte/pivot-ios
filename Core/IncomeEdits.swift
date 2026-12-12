import Foundation

struct IncomeEdit: Codable, Identifiable {
    var id = UUID()
    var incomeID: UUID
    var paymentID: UUID?
    var previousCents: Int
    var correctedCents: Int
    var editedAt: Date
}

enum IncomeEdits {
    enum Failure: Error { case missing, invalidAmount, belowReceived, inconsistentReceipts }

    // Changing the compensation never invents a receipt/refund or changes the
    // original lesson/calendar occurrence. Corrections keep a local audit trail.
    static func compensation(incomeID: UUID, cents: Int, now: Date = Date(), data: inout AppData) throws {
        var next = data
        try changeCompensation(incomeID: incomeID, cents: cents, now: now, data: &next)
        if let clientID = next.income.first(where: { $0.id == incomeID })?.clientID { try IncomeSettlement.applyAvailable(clientID: clientID, at: now, data: &next) }
        _ = try BackupCodec.decode(BackupCodec.encodeCompact(next)); data = next
    }
    private static func changeCompensation(incomeID: UUID, cents: Int, now: Date, data: inout AppData) throws {
        guard let index = data.income.firstIndex(where: { $0.id == incomeID }) else { throw Failure.missing }
        guard (0...100_000_000).contains(cents) else { throw Failure.invalidAmount }
        guard cents >= data.income[index].paidCents else { throw Failure.belowReceived }
        let previous = data.income[index].amountCents
        guard previous != cents else { return }
        data.income[index].amountCents = cents
        data.incomeEdits = (data.incomeEdits ?? []) + [IncomeEdit(incomeID: incomeID, previousCents: previous, correctedCents: cents, editedAt: now)]
    }

    // Correct just the selected receipt at its actual receipt date; other
    // receipts, annual opening balances and future lessons remain untouched.
    static func receipt(paymentID: UUID, cents: Int, now: Date = Date(), data: inout AppData) throws {
        var next = data
        try changeReceipt(paymentID: paymentID, cents: cents, now: now, data: &next)
        if let payment = next.payments.first(where: { $0.id == paymentID }), let clientID = next.income.first(where: { $0.id == payment.incomeID })?.clientID { try IncomeSettlement.applyAvailable(clientID: clientID, at: now, data: &next) }
        _ = try BackupCodec.decode(BackupCodec.encodeCompact(next)); data = next
    }
    // An amount never received is not a refund. Keep the correction in the
    // audit trail, then reapply only valid credit for the same client.
    static func cancelMistakenAdvance(paymentID: UUID, expectedCents: Int,
                                      now: Date = Date(), data: inout AppData) throws {
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalidAmount }
        var next = data
        guard let payment = next.payments.first(where: { $0.id == paymentID }),
              payment.receiptKind == .advance, payment.amountCents == expectedCents,
              let source = next.income.first(where: { $0.id == payment.incomeID }) else { throw Failure.missing }
        try IncomeSettlement.validate(next)
        let uses = (next.incomeAdvanceUses ?? []).filter { $0.paymentID == paymentID }
        for use in uses {
            guard let index = next.income.firstIndex(where: { $0.id == use.incomeID }),
                  next.income[index].clientID == source.clientID,
                  next.income[index].paidCents >= use.cents else { throw Failure.inconsistentReceipts }
            next.income[index].paidCents -= use.cents
        }
        next.incomeAdvanceUses = next.incomeAdvanceUses?.filter { $0.paymentID != paymentID }
        next.payments.removeAll { $0.id == paymentID }
        next.incomeEdits = (next.incomeEdits ?? []) + [.init(
            incomeID: payment.incomeID, paymentID: paymentID,
            previousCents: payment.amountCents, correctedCents: 0, editedAt: now
        )]
        try IncomeSettlement.applyAvailable(clientID: source.clientID, at: now, data: &next)
        _ = try BackupCodec.decode(BackupCodec.encodeCompact(next))
        data = next
    }

    /// Replace the selected lesson's entire set of mistakenly recorded cash receipts
    /// with its own contact's existing credit. Never change other lessons or create cash.
    @discardableResult
    static func replaceMistakenDirectReceipts(incomeID: UUID, paymentIDs: Set<UUID>,
                                              now: Date = Date(), data: inout AppData) throws -> Int {
        guard now.timeIntervalSinceReferenceDate.isFinite,
              let lesson = data.income.first(where: { $0.id == incomeID }),
              lesson.date <= now, lesson.amountCents > 0, lesson.outstandingCents == 0
        else { throw Failure.invalidAmount }
        var next = data
        try IncomeSettlement.validate(next)
        let receipts = next.payments.filter { $0.incomeID == incomeID && $0.receiptKind == .compensation }
        guard !receipts.isEmpty, Set(receipts.map(\.id)) == paymentIDs,
              receipts.allSatisfy({ receipt in
                  receipt.amountCents > 0 && receipt.excludedFromBudget != true
                      && (receipt.date.map { $0 <= now } ?? false)
              }) else { throw Failure.inconsistentReceipts }
        let amount = try IncomeSettlement.sum(receipts.map(\.amountCents))
        let eligibleSourceIDs = Set(next.income.filter { $0.clientID == lesson.clientID }.map(\.id))
        let advances = next.payments.filter {
            $0.receiptKind == .advance && eligibleSourceIDs.contains($0.incomeID)
                && ($0.date.map { $0 <= now } ?? false)
        }.sorted {
            let lhs = $0.date ?? .distantFuture, rhs = $1.date ?? .distantFuture
            return lhs == rhs ? $0.id.uuidString < $1.id.uuidString : lhs < rhs
        }
        var remaining = amount, newUses: [IncomeAdvanceUse] = []
        for advance in advances where remaining > 0 {
            let used = min(remaining, try IncomeSettlement.unused(advance, data: next))
            if used > 0 {
                newUses.append(.init(paymentID: advance.id, incomeID: incomeID, cents: used, date: now))
                remaining -= used
            }
        }
        guard remaining == 0 else { throw Failure.belowReceived }
        next.payments.removeAll { paymentIDs.contains($0.id) }
        next.incomeAdvanceUses = (next.incomeAdvanceUses ?? []) + newUses
        next.incomeEdits = (next.incomeEdits ?? []) + receipts.map {
            .init(incomeID: incomeID, paymentID: $0.id, previousCents: $0.amountCents,
                  correctedCents: 0, editedAt: now)
        }
        _ = try BackupCodec.decode(BackupCodec.encodeCompact(next))
        data = next
        return amount
    }

    private static func changeReceipt(paymentID: UUID, cents: Int, now: Date, data: inout AppData) throws {
        guard let p = data.payments.firstIndex(where: { $0.id == paymentID }),
              let i = data.income.firstIndex(where: { $0.id == data.payments[p].incomeID }) else { throw Failure.missing }
        guard (1...100_000_000).contains(cents) else { throw Failure.invalidAmount }
        let payment = data.payments[p]
        if payment.receiptKind != .compensation {
            if payment.receiptKind == .advance {
                let used = data.incomeAdvanceUses?.filter { $0.paymentID == payment.id }.map(\.cents).reduce(0,+) ?? 0
                guard cents >= used else { throw Failure.belowReceived }
            }
            let previous = payment.amountCents
            guard previous != cents else { return }
            data.payments[p].amountCents = cents
            data.incomeEdits = (data.incomeEdits ?? []) + [.init(incomeID: payment.incomeID, paymentID: paymentID, previousCents: previous, correctedCents: cents, editedAt: now)]
            return
        }
        let linked = data.payments.filter { $0.incomeID == data.income[i].id && $0.receiptKind == .compensation }.reduce(0) { $0 + $1.amountCents }
            + IncomeSettlement.applied(incomeID: data.income[i].id, data: data)
        guard linked == data.income[i].paidCents else { throw Failure.inconsistentReceipts }
        let correctedTotal = linked - data.payments[p].amountCents + cents
        guard correctedTotal <= data.income[i].amountCents else { throw Failure.belowReceived }
        let previous = data.payments[p].amountCents
        guard previous != cents else { return }
        data.payments[p].amountCents = cents; data.income[i].paidCents = correctedTotal
        data.incomeEdits = (data.incomeEdits ?? []) + [IncomeEdit(incomeID: data.income[i].id, paymentID: paymentID,
                                                              previousCents: previous, correctedCents: cents, editedAt: now)]
    }
}
