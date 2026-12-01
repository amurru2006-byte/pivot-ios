import Foundation

enum IncomeReceiptKind: String, Codable { case compensation, tip, advance }
enum IncomeExcessChoice: String, Codable, CaseIterable {
    case tip, advance
    var label: String { self == .tip ? "Mancia aggiuntiva" : "Anticipo" }
}
struct IncomeAdvanceUse: Codable, Equatable, Identifiable {
    var id = UUID()
    var paymentID: UUID
    var incomeID: UUID
    var cents: Int
    var date: Date
}

/// Payments are cash received once. Credit applications settle a service but
/// never manufacture another Payment. All mutations validate a copy first.
enum IncomeSettlement {
    enum Failure: LocalizedError {
        case invalid, chooseExcess, changed, inconsistent
        var errorDescription: String? {
            switch self {
            case .chooseExcess: return "Scegli se la differenza è una mancia o un anticipo."
            case .changed: return "Il saldo è cambiato: controlla di nuovo prima di confermare."
            default: return "Controlla importo e saldo. Nessun movimento è stato modificato."
            }
        }
    }
    static func sum(_ values: [Int]) throws -> Int {
        var total = 0
        for value in values {
            let (next, overflow) = total.addingReportingOverflow(value)
            guard value >= 0, !overflow else { throw Failure.invalid }; total = next
        }
        return total
    }
    static func unused(_ payment: Payment, data: AppData) throws -> Int {
        guard payment.receiptKind == .advance else { return 0 }
        let used = try sum((data.incomeAdvanceUses ?? []).filter { $0.paymentID == payment.id }.map(\.cents))
        guard used <= payment.amountCents else { throw Failure.inconsistent }
        return payment.amountCents - used
    }
    static func available(clientID: UUID, data: AppData, at date: Date = Date()) -> Int {
        let ids = Set(data.income.filter { $0.clientID == clientID }.map(\.id))
        return (try? sum(data.payments.filter { ids.contains($0.incomeID) && $0.receiptKind == .advance && ($0.date ?? .distantFuture) <= date }
            .map { try unused($0, data: data) })) ?? 0
    }
    static func applied(incomeID: UUID, data: AppData) -> Int {
        (try? sum((data.incomeAdvanceUses ?? []).filter { $0.incomeID == incomeID }.map(\.cents))) ?? 0
    }
    static func cashNeeded(for entry: IncomeEntry, data: AppData, at date: Date = Date()) -> Int {
        var next = data
        try? applyAvailable(clientID: entry.clientID, at: date, data: &next)
        return next.income.first(where: { $0.id == entry.id })?.outstandingCents ?? entry.outstandingCents
    }
    /// Oldest debt first, same person only. The caller owns a local copy.
    static func applyAvailable(clientID: UUID, at date: Date, data: inout AppData) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalid }
        let entryIDs = data.income.filter { $0.clientID == clientID && $0.outstandingCents > 0 && $0.date <= date }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }.map(\.id)
        let sourceIDs = Set(data.income.filter { $0.clientID == clientID }.map(\.id))
        let receipts = data.payments.filter { $0.receiptKind == .advance && sourceIDs.contains($0.incomeID) && ($0.date ?? .distantFuture) <= date }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        for receipt in receipts {
            var balance = try unused(receipt, data: data)
            for id in entryIDs where balance > 0 {
                guard let i = data.income.firstIndex(where: { $0.id == id }) else { throw Failure.changed }
                let value = min(balance, data.income[i].outstandingCents)
                if value > 0 {
                    data.income[i].paidCents += value; balance -= value
                    data.incomeAdvanceUses = (data.incomeAdvanceUses ?? []) + [.init(paymentID: receipt.id, incomeID: id, cents: value, date: date)]
                }
            }
        }
    }
    @discardableResult
    static func collect(incomeID: UUID, cents: Int, date: Date, excess: IncomeExcessChoice? = nil,
                        expectedPaidCents: Int? = nil, data: inout AppData) throws -> Int {
        guard (0...100_000_000).contains(cents), date.timeIntervalSinceReferenceDate.isFinite,
              let original = data.income.first(where: { $0.id == incomeID }),
              expectedPaidCents.map({ $0 == original.paidCents }) ?? true else { throw Failure.changed }
        var next = data
        try applyAvailable(clientID: original.clientID, at: date, data: &next)
        guard let i = next.income.firstIndex(where: { $0.id == incomeID }) else { throw Failure.changed }
        let remaining = next.income[i].outstandingCents
        let extra = max(0, cents - remaining)
        guard extra == 0 || excess != nil else { throw Failure.chooseExcess }
        let ordinary = min(cents, remaining)
        if ordinary > 0 {
            next.income[i].paidCents += ordinary
            next.payments.append(.init(incomeID: incomeID, clientName: original.clientName, date: date, amountCents: ordinary,
                                       categoryID: original.categoryID))
        }
        if extra > 0, let excess {
            next.payments.append(.init(incomeID: incomeID, clientName: original.clientName, date: date, amountCents: extra,
                                       kind: excess == .tip ? .tip : .advance, categoryID: original.categoryID))
            if excess == .advance { try applyAvailable(clientID: original.clientID, at: date, data: &next) }
        }
        _ = try BackupCodec.decode(BackupCodec.encodeCompact(next))
        data = next; return extra
    }
    static func validate(_ data: AppData) throws {
        _ = try sum(data.payments.map(\.amountCents))
        _ = try sum(data.income.map(\.minutes))
        _ = try sum(data.income.map(\.amountCents) + data.payments.filter { $0.receiptKind == .tip }.map(\.amountCents))
        let uses = data.incomeAdvanceUses ?? []
        guard Set(uses.map(\.id)).count == uses.count else { throw Failure.invalid }
        let entries = Dictionary(data.income.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let payments = Dictionary(data.payments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var used: [UUID: Int] = [:], applied: [UUID: Int] = [:]
        for use in uses {
            guard (1...100_000_000).contains(use.cents), use.date.timeIntervalSinceReferenceDate.isFinite,
                  let payment = payments[use.paymentID], payment.receiptKind == .advance,
                  let source = entries[payment.incomeID], let target = entries[use.incomeID],
                  source.clientID == target.clientID, let received = payment.date,
                  use.date >= received, use.date >= target.date else { throw Failure.invalid }
            used[use.paymentID] = try sum([used[use.paymentID, default: 0], use.cents])
            applied[use.incomeID] = try sum([applied[use.incomeID, default: 0], use.cents])
        }
        var cash: [UUID: Int] = [:]
        for payment in data.payments {
            if payment.receiptKind == .compensation {
                cash[payment.incomeID] = try sum([cash[payment.incomeID, default: 0], payment.amountCents])
            } else {
                guard payment.date != nil, payment.excludedFromBudget != true else { throw Failure.invalid }
            }
            guard used[payment.id, default: 0] <= (payment.receiptKind == .advance ? payment.amountCents : 0) else { throw Failure.invalid }
        }
        for entry in data.income {
            guard try sum([cash[entry.id, default: 0], applied[entry.id, default: 0]]) == entry.paidCents else { throw Failure.inconsistent }
        }
        try IncomeCategories.validate(data)
    }
}
