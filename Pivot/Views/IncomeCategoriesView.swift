import SwiftUI

struct IncomeExcessFields: View {
    let received: Int
    let due: Int
    @Binding var choice: IncomeExcessChoice?
    var body: some View {
        if received > due {
            Text("Differenza: \(Money.display(received - due))").font(.subheadline)
            Picker("Come registrarla", selection: $choice) {
                Text("Scegli mancia o anticipo").tag(nil as IncomeExcessChoice?)
                ForEach(IncomeExcessChoice.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }.pickerStyle(.menu).accessibilityIdentifier("income-excess-choice")
            Text(choice == .tip ? "La mancia è extra e non salda altri arretrati." : "L’anticipo compensa il dovuto dello stesso cliente. Non verrà contato due volte.")
                .font(.caption).foregroundStyle(PivotTheme.muted)
        }
    }
}
struct IncomeCategoryPicker: View {
    @EnvironmentObject var store: PivotStore
    @Binding var selection: String?
    var body: some View {
        Picker("Categoria", selection: $selection) {
            Text("Dal tipo di attività").tag(nil as String?)
            ForEach(IncomeCategories.all(store.data)) { Text($0.name).tag(Optional($0.id)) }
        }.accessibilityIdentifier("income-category-picker")
    }
}

struct IncomeCategoriesView: View {
    @EnvironmentObject var store: PivotStore
    @State private var period = "year"
    @State private var year = PivotDate.calendar.component(.year, from: Date())
    @State private var month = PivotDate.calendar.component(.month, from: Date())
    @State private var name = ""
    @State private var editing: IncomeCategory?
    @State private var renamed = ""
    private var preferences: IncomeCategoryPreferences { store.data.incomeCategoryPreferences ?? .init() }
    private var interval: IncomeAnalytics.Period { period == "all" ? .all : period == "month" ? .month(year: year, month: month) : .year(year) }
    private var rows: [IncomeCategories.Row] { IncomeCategories.rows(store.data, period: interval) }
    private var selected: [IncomeCategories.Row] { rows.filter { preferences.selectedIDs?.contains($0.id) ?? true } }
    private var years: [Int] { Array(Set([PivotDate.calendar.component(.year, from: Date())] + store.data.payments.compactMap(\.year) + store.data.income.map { PivotDate.calendar.component(.year, from: $0.date) })).sorted(by: >) }
    var body: some View {
        List {
            Section("Periodo e ordinamento") {
                Picker("Periodo", selection: $period) { Text("Mese").tag("month"); Text("Anno").tag("year"); Text("Tutto").tag("all") }
                if period != "all" { Picker("Anno", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } } }
                if period == "month" { Picker("Mese", selection: $month) { ForEach(1...12, id: \.self) { Text(String($0)).tag($0) } } }
                Picker("Ordina per", selection: Binding(get: { preferences.sort }, set: { value in change { $0.sort = value } })) {
                    ForEach(IncomeCategorySort.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.menu).accessibilityIdentifier("income-category-sort")
                if preferences.sort != .custom { Toggle("Decrescente", isOn: Binding(get: { preferences.descending }, set: { value in change { $0.descending = value } })) }
                Text("L’ordine personalizzato resta salvato quando scegli un altro ordinamento.").font(.caption)
            }
            Section("Totale delle categorie selezionate") {
                LabeledContent("Incassato", value: Money.display(selected.map(\.cashCents).reduce(0,+))).accessibilityIdentifier("income-category-total")
                LabeledContent("Ore registrate", value: String(format: "%.2f h", Double(selected.map(\.minutes).reduce(0,+)) / 60))
                LabeledContent("Da ricevere · saldo attuale", value: Money.display(selected.map(\.outstandingCents).reduce(0,+))).foregroundStyle(PivotTheme.amber)
                LabeledContent("Anticipi disponibili · saldo attuale", value: Money.display(selected.map(\.advanceCents).reduce(0,+))).foregroundStyle(PivotTheme.blue)
                Text("Il rendimento usa compensi maturati e mance delle attività nel periodo, con ore registrate. Gli anticipi ancora inutilizzati non lo aumentano. I totali iniziali privi di categoria restano nel riepilogo generale.").font(.caption)
            }
            Section("Categorie · seleziona più voci") {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(row.category.name, isOn: Binding(get: { preferences.selectedIDs?.contains(row.id) ?? true }, set: { enabled in
                            change { p in var ids = Set(p.selectedIDs ?? IncomeCategories.all(store.data).map(\.id)); if enabled { ids.insert(row.id) } else { ids.remove(row.id) }; p.selectedIDs = ids.sorted() }
                        })).accessibilityIdentifier("income-category-" + row.id)
                        Text("\(Money.display(row.cashCents)) · \(String(format: "%.2f", Double(row.minutes) / 60)) h · \(row.hourlyEuros.map { String(format: "%.2f €/h", $0) } ?? "€/h non calcolabile")").font(.caption)
                        Button("Rinomina") { editing = row.category; renamed = row.category.name }.font(.caption)
                    }
                }.onMove { offsets, destination in
                    guard preferences.sort == .custom else { return }
                    var ids = rows.map(\.id); ids.move(fromOffsets: offsets, toOffset: destination); change { $0.customOrder = ids }
                }.moveDisabled(preferences.sort != .custom)
            }
            Section("Nuova categoria") {
                TextField("Nome categoria", text: $name).accessibilityIdentifier("income-category-name")
                Button("Crea categoria") {
                    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty, value.count <= 80 else { return }
                    if store.change({ $0.incomeCategories = ($0.incomeCategories ?? []) + [.init(id: UUID().uuidString, name: value)] }) { name = "" }
                }.disabled(store.locked || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.navigationTitle("Categorie e guadagni")
            .scrollDismissesKeyboard(.interactively)
            .pivotKeyboardToolbar()
            .toolbar { if preferences.sort == .custom { EditButton() } }
            .disabled(store.locked)
            .alert("Rinomina categoria", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                TextField("Nome", text: $renamed)
                Button("Annulla", role: .cancel) { editing = nil }
                Button("Salva") {
                    guard let item = editing, !renamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, renamed.count <= 80 else { return }
                    store.change { data in
                        var overrides = data.incomeCategoryNames ?? [:]; overrides[item.id] = renamed.trimmingCharacters(in: .whitespacesAndNewlines); data.incomeCategoryNames = overrides
                    }; editing = nil
                }
            }
    }
    private func change(_ body: (inout IncomeCategoryPreferences) -> Void) {
        store.change { data in var p = data.incomeCategoryPreferences ?? .init(); body(&p); data.incomeCategoryPreferences = p }
    }
}
