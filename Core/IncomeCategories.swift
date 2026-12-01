import Foundation

struct IncomeCategory: Codable, Equatable, Identifiable {
    var id: String
    var name: String
}
enum IncomeCategorySort: String, Codable, CaseIterable {
    case custom, cash, hours, hourlyRate
    var label: String {
        switch self { case .custom: return "Personalizzato"; case .cash: return "Incassato"; case .hours: return "Ore lavorate"; case .hourlyRate: return "Rendimento €/ora" }
    }
}
struct IncomeCategoryPreferences: Codable, Equatable {
    var customOrder: [String] = []
    var selectedIDs: [String]? = nil
    var sort: IncomeCategorySort = .custom
    var descending = true
}
enum IncomeCategories {
    static let builtins: [IncomeCategory] = IncomeActivityKind.allCases.map { .init(id: $0.rawValue, name: $0.label) }
    static func all(_ data: AppData) -> [IncomeCategory] {
        (builtins + (data.incomeCategories ?? [])).map { .init(id: $0.id, name: data.incomeCategoryNames?[$0.id] ?? $0.name) }
    }
    static func key(_ entry: IncomeEntry) -> String { entry.categoryID ?? entry.activityKind.rawValue }
    static func key(_ receipt: Payment, data: AppData) -> String {
        receipt.categoryID ?? data.income.first(where: { $0.id == receipt.incomeID }).map(key) ?? IncomeActivityKind.other.rawValue
    }
    static func validate(_ data: AppData) throws {
        let list = all(data), ids = Set(list.map(\.id)), preferences = data.incomeCategoryPreferences ?? .init()
        guard ids.count == list.count, list.count <= 200,
              (data.incomeCategoryNames ?? [:]).allSatisfy({ ids.contains($0.key) && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.value.count <= 80 }),
              list.allSatisfy({ !$0.id.isEmpty && $0.id.count <= 100 && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.name.count <= 80 }),
              data.income.allSatisfy({ ids.contains(key($0)) }),
              data.payments.allSatisfy({ $0.categoryID.map(ids.contains) ?? true }),
              Set(preferences.customOrder).count == preferences.customOrder.count,
              preferences.customOrder.allSatisfy(ids.contains),
              preferences.selectedIDs.map({ Set($0).count == $0.count && $0.allSatisfy(ids.contains) }) ?? true else { throw IncomeSettlement.Failure.invalid }
    }
    struct Row: Identifiable {
        var category: IncomeCategory
        var cashCents: Int
        var minutes: Int
        var maturedCents: Int
        var outstandingCents: Int
        var advanceCents: Int
        var hasCompleteHours: Bool
        var id: String { category.id }
        var hourlyEuros: Double? { hasCompleteHours && minutes > 0 ? Double(maturedCents) * 0.6 / Double(minutes) : nil }
    }
    static func contains(_ date: Date, period: IncomeAnalytics.Period) -> Bool {
        switch period {
        case .all: return true
        case .year(let y): return PivotDate.calendar.component(.year, from: date) == y
        case .month(let y, let m): return PivotDate.calendar.component(.year, from: date) == y && PivotDate.calendar.component(.month, from: date) == m
        }
    }
    static func rows(_ data: AppData, period: IncomeAnalytics.Period, now: Date = Date()) -> [Row] {
        let preferences = data.incomeCategoryPreferences ?? .init()
        let rows = all(data).map { category -> Row in
            let entries = data.income.filter { key($0) == category.id }
            let performed = entries.filter { $0.date <= now && contains($0.date, period: period) }
            let receipts = data.payments.filter { key($0, data: data) == category.id }
            let cash = (try? IncomeAnalytics.total(receipts, period: period)) ?? 0
            let performanceIDs = Set(performed.map(\.id))
            let tips = data.payments.filter { $0.receiptKind == .tip && performanceIDs.contains($0.incomeID) }
            let credit = receipts.filter { $0.receiptKind == .advance }.map { (try? IncomeSettlement.unused($0, data: data)) ?? 0 }.reduce(0,+)
            return Row(category: category, cashCents: cash, minutes: performed.filter(\.hasDuration).map(\.minutes).reduce(0,+),
                       maturedCents: performed.map(\.amountCents).reduce(0,+) + tips.map(\.amountCents).reduce(0,+),
                       outstandingCents: entries.map(\.outstandingCents).reduce(0,+), advanceCents: credit,
                       hasCompleteHours: !performed.isEmpty && performed.allSatisfy { $0.hasDuration && $0.minutes > 0 })
        }
        let order = preferences.customOrder + all(data).map(\.id).filter { !preferences.customOrder.contains($0) }
        return rows.sorted { a,b in
            if preferences.sort == .custom { return (order.firstIndex(of:a.id) ?? 999) < (order.firstIndex(of:b.id) ?? 999) }
            let x: Double?, y: Double?
            switch preferences.sort {
            case .cash: x=Double(a.cashCents); y=Double(b.cashCents)
            case .hours: x=Double(a.minutes); y=Double(b.minutes)
            case .hourlyRate: x=a.hourlyEuros; y=b.hourlyEuros
            case .custom: x=nil; y=nil
            }
            if x == nil || y == nil { return x != nil && y == nil }
            if x == y { return (order.firstIndex(of:a.id) ?? 999) < (order.firstIndex(of:b.id) ?? 999) }
            return preferences.descending ? x! > y! : x! < y!
        }
    }
}
