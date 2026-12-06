import SwiftUI

struct ExercisePickerView: View {
    @EnvironmentObject private var store: PivotStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var search: ExerciseSearchState
    let onSelect: (TrainingExercise) -> Void
    @State private var discovery: ExerciseDiscovery?
    @State private var equipmentOptions: [String] = []
    @State private var catalogCount = 0
    @State private var browseError = false
    @State private var customName = ""
    @State private var scrollReset = 0

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                if let discovery {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                Color.clear.frame(height: 1).id("exercise-search-top")
                                shortcuts
                                filterControls
                                activeFilters
                                if browseError { Text("Catalogo offline non disponibile.").foregroundStyle(PivotTheme.amber) }
                                if search.showsResults { results(discovery.results(search)) }
                                else { families }
                                customExercise
                            }.padding(.horizontal, 16).padding(.bottom, 24)
                        }
                        .scrollPosition(id: Binding(get: { search.anchor }, set: { value in
                            if let value { search.anchor = value }
                        }), anchor: .top)
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: scrollReset) { _, _ in proxy.scrollTo("exercise-search-top", anchor: .top) }
                    }
                } else {
                    ProgressView("Carico il catalogo…").frame(maxHeight: .infinity)
                }
            }
            .background(PivotTheme.background)
            .navigationTitle("Aggiungi esercizio")
            .navigationBarTitleDisplayMode(.inline)
            .pivotKeyboardToolbar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } } }
            .task { await loadCatalog() }
        }
    }

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField("Cerca esercizio, variante o attrezzo", text: Binding(get: { search.query }, set: { query in
                change { $0.query = query }
            }))
            .accessibilityIdentifier("exercise-search-query")
            if !search.query.isEmpty {
                Button { change { $0.query = "" } } label: { Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel("Cancella testo ricerca")
            }
        }
        .padding(.horizontal, 12).frame(minHeight: 48)
        .background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var shortcuts: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            Button { change { $0.equipment = $0.equipment == "body only" ? nil : "body only" } } label: {
                Label("Corpo libero", systemImage: "figure.strengthtraining.traditional")
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("exercise-search-bodyweight")
            Menu {
                Button("Tutti gli attrezzi") { change { $0.equipment = nil } }
                ForEach(equipmentOptions, id: \.self) { option in
                    Button(equipmentLabel(option)) { change { $0.equipment = option } }
                }
            } label: {
                Label("Per attrezzo", systemImage: "dumbbell").frame(maxWidth: .infinity, minHeight: 44)
                    .background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 12))
            }.accessibilityIdentifier("exercise-search-equipment")
        }
    }

    private var filterControls: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            Menu {
                Button("Qualsiasi posizione") { change { $0.position = nil } }
                ForEach(ExercisePosition.allCases, id: \.self) { value in
                    Button(value.rawValue) { change { $0.position = value } }
                }
            } label: {
                Label("Posizione", systemImage: "figure.stand").frame(minHeight: 44)
            }.accessibilityIdentifier("exercise-search-position")
            Menu {
                Button("Qualsiasi transizione") { change { $0.transition = nil } }
                ForEach(ExerciseTransition.allCases, id: \.self) { value in
                    Button(value.rawValue) { change { $0.transition = value } }
                }
            } label: {
                Label("Transizione", systemImage: "arrow.up.right").frame(minHeight: 44)
            }.accessibilityIdentifier("exercise-search-transition")
        }.foregroundStyle(PivotTheme.accent)
    }

    @ViewBuilder private var activeFilters: some View {
        if search.hasFilters || search.showsResults {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                if let family = search.family { filterChip(family.rawValue, filter: .family, id: "family") }
                if let equipment = search.equipment { filterChip(equipmentLabel(equipment), filter: .equipment, id: "equipment") }
                if let position = search.position { filterChip(position.rawValue, filter: .position, id: "position") }
                if let transition = search.transition { filterChip(transition.rawValue, filter: .transition, id: "transition") }
                Button("Azzera ricerca") { change { $0 = ExerciseSearchState() } }
                    .frame(minHeight: 44).accessibilityIdentifier("exercise-search-reset")
            }
        }
    }

    private func filterChip(_ label: String, filter: ExerciseSearchState.Filter, id: String) -> some View {
        Button { change { $0.clear(filter) } } label: {
            HStack(spacing: 8) {
                Text(label)
                Image(systemName: "xmark").font(.caption).accessibilityHidden(true)
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 10).background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
            .accessibilityLabel("Rimuovi filtro \(label)")
            .accessibilityIdentifier("exercise-search-remove-" + id)
    }

    private var families: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Famiglie").font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(ExerciseFamily.allCases, id: \.self) { family in
                    Button { change { $0.family = family } } label: {
                        Text(family.rawValue).font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                            .padding(.horizontal, 12)
                            .background(PivotTheme.surface, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).accessibilityIdentifier("exercise-search-family-" + family.rawValue)
                }
            }
            Button("Tutto il catalogo · \(catalogCount)") { change { $0.showsAll = true } }
                .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("exercise-search-all")
        }
    }

    @ViewBuilder private func results(_ groups: [ExerciseDiscovery.Group]) -> some View {
        if groups.isEmpty {
            Text("Nessun esercizio con questi filtri.").foregroundStyle(PivotTheme.muted)
            let query = ExerciseDiscovery.searchKey(search.query)
            if (query.contains("get up") || query.contains("turco")) && (query.contains("paus") || query.contains("ginocchio")) {
                getUpPauseNote
                Button("Vedi gli stili del Turkish get-up") { change { $0.query = "Turkish get-up" } }
            }
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(groups) { group in
                    if let first = group.choices.first {
                        resultCard(group, first: first).id(group.id)
                    }
                }
            }.scrollTargetLayout()
        }
    }

    private func resultCard(_ group: ExerciseDiscovery.Group, first: ExerciseDiscovery.Item) -> some View {
        NavigationLink {
            if group.choices.count == 1 { setup(first.exercise) }
            else {
                PivotScreen {
                    ForEach(group.choices) { choice in
                        NavigationLink { setup(choice.exercise) } label: { card(choice, title: choice.title, subtitle: choice.detail) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("exercise-search-choice-" + choice.exercise.canonicalID)
                    }
                    if group.title == "Turkish get-up" { getUpPauseNote }
                }.navigationTitle(group.title)
            }
        } label: {
            if group.choices.count == 1 { card(first, title: first.title, subtitle: first.detail) }
            else {
                groupCard(group)
            }
        }.buttonStyle(.plain)
            .accessibilityIdentifier("exercise-search-result-" + (group.choices.count == 1 ? first.exercise.canonicalID : group.title))
    }

    private func card(_ item: ExerciseDiscovery.Item?, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ExercisePilotThumbnail(media: item.flatMap { ExercisePilotMedia.match($0.exercise) }, height: 122)
            Text(title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(PivotTheme.muted) }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(PivotTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func groupCard(_ group: ExerciseDiscovery.Group) -> some View {
        let previews = group.choices.reduce(into: [ExerciseDiscovery.Item]()) { items, choice in
            if !items.contains(where: { $0.title == choice.title }) { items.append(choice) }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ForEach(Array(previews.prefix(2))) { preview in
                    ExercisePilotThumbnail(media: ExercisePilotMedia.match(preview.exercise), height: 122)
                }
            }
            Text(group.title).font(.headline)
            Text("\(group.choices.count) opzioni").font(.caption).foregroundStyle(PivotTheme.muted)
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(PivotTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private var getUpPauseNote: some View {
        Text("Pausa sul ginocchio da definire: serve indicare lo stile e la fase della prescrizione.")
            .font(.subheadline).foregroundStyle(PivotTheme.muted)
    }

    private var customExercise: some View {
        DisclosureGroup("Crea esercizio personale") {
            TextField("Nome dell'esercizio", text: $customName).accessibilityIdentifier("custom-exercise-name")
            NavigationLink("Imposta esercizio") {
                setup(TrainingExercise(id: "custom:\(UUID().uuidString)", name: customName.trimmingCharacters(in: .whitespacesAndNewlines),
                                       sets: 1, reps: "Da concordare", restSeconds: 0, coachNotes: ""))
            }.disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.frame(minHeight: 44)
    }

    private func setup(_ exercise: TrainingExercise) -> some View {
        ExerciseSetupView(exercise: exercise) { selected in onSelect(selected) }
    }

    private func equipmentLabel(_ key: String) -> String { ExerciseCatalog.equipmentNames[key] ?? key }

    private func change(_ update: (inout ExerciseSearchState) -> Void) {
        var value = search
        update(&value)
        value.anchor = nil
        search = value
        scrollReset += 1
    }

    private func loadCatalog() async {
        guard discovery == nil else { return }
        let library = store.data.training ?? TrainingLibrary()
        let entries: [CatalogExercise]
        do { entries = try await ExerciseCatalogLoader.shared.entries() }
        catch { entries = []; browseError = true }
        guard !Task.isCancelled else { return }
        catalogCount = entries.count
        equipmentOptions = Set(entries.compactMap(\.equipment)).sorted { equipmentLabel($0) < equipmentLabel($1) }
        let index = await Task.detached(priority: .userInitiated) {
            ExerciseDiscovery(catalog: entries, known: TrainingIdentity.allExercises(library))
        }.value
        if !Task.isCancelled { discovery = index }
    }
}
