import SwiftUI
import Charts
import UIKit

actor ExerciseCatalogLoader {
    static let shared = ExerciseCatalogLoader()
    private var cached: [CatalogExercise]?
    func entries() throws -> [CatalogExercise] {
        if let cached { return cached }
        guard let url = Bundle.main.url(forResource: "exercises", withExtension: "json") else { throw TrainingError.invalidPlan }
        let entries = try ExerciseCatalog.load(from: url); cached = entries; return entries
    }
}

actor WorkoutGuideCatalogLoader {
    static let shared = WorkoutGuideCatalogLoader()
    private var cached: [WorkoutGuideExercise]?
    func entries() throws -> [WorkoutGuideExercise] {
        if let cached { return cached }
        guard let url = Bundle.main.url(forResource: "workout-guide", withExtension: "json") else { throw TrainingError.invalidPlan }
        let entries = try WorkoutGuideCatalog.load(from: url); cached = entries; return entries
    }
}

enum ExerciseMuscleGroup: String, CaseIterable, Identifiable {
    case all, chest, back, shoulders, arms, legs, core, unresolved
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "Tutti"; case .chest: "Petto"; case .back: "Schiena"; case .shoulders: "Spalle"
        case .arms: "Braccia"; case .legs: "Gambe"; case .core: "Core"; case .unresolved: "Da associare"
        }
    }
    func matches(_ entry: CatalogExercise?) -> Bool {
        guard self != .all else { return true }
        guard let entry else { return self == .unresolved }
        let muscles = Set(entry.primaryMuscles)
        switch self {
        case .chest: return muscles.contains("chest")
        case .back: return !muscles.isDisjoint(with: ["lats", "middle back", "lower back", "traps"])
        case .shoulders: return muscles.contains("shoulders")
        case .arms: return !muscles.isDisjoint(with: ["biceps", "triceps", "forearms"])
        case .legs: return !muscles.isDisjoint(with: ["quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors"])
        case .core: return muscles.contains("abdominals")
        case .unresolved: return false
        case .all: return true
        }
    }
}

struct ExerciseGroupBar: View {
    @Binding var selection: ExerciseMuscleGroup
    var includeUnresolved = true
    var identifier = "exercise-group-bar"
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ExerciseMuscleGroup.allCases.filter { includeUnresolved || $0 != .unresolved }) { group in
                    Button(group.label) { selection = group }
                        .font(.caption.weight(.semibold)).padding(.horizontal, 13).padding(.vertical, 8)
                        .foregroundStyle(selection == group ? Color.black : PivotTheme.text)
                        .background(selection == group ? PivotTheme.accent : PivotTheme.raised, in: Capsule())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(identifier + "-" + group.rawValue)
                }
            }
        }.accessibilityLabel("Filtra per gruppo muscolare principale").accessibilityIdentifier(identifier)
    }
}

struct ExerciseThumbnail: View {
    @EnvironmentObject private var store: PivotStore
    let exercise: TrainingExercise
    @State private var guideFrame: UIImage?
    @State private var photoURL: URL?
    @State private var lookupFinished = false

    private var library: TrainingLibrary { store.data.training ?? .init() }
    private var displayedExercise: TrainingExercise { TrainingEdits.withSavedCatalog(exercise, library: library) }
    private var previews: [TrainingGuideAsset] {
        TrainingPersonalLibrary.guidePreviewAssets(for: exercise, in: library.technicalGuides)
    }
    private var thumbnailIdentity: String {
        [exercise.id, exercise.canonicalID, exercise.name, TrainingCatalogChoice.Key(exercise).variant,
         displayedExercise.catalogID ?? "", previews.map(\.id).joined(separator: ",")].joined(separator: "|")
    }

    var body: some View {
        thumbnailContent.clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityHidden(true)
            .task(id: thumbnailIdentity) { await loadThumbnail() }
    }

    @ViewBuilder private var thumbnailContent: some View {
        if let guideFrame {
            Image(uiImage: guideFrame).resizable().scaledToFit().background(PivotTheme.raised)
        } else if !lookupFinished && !previews.isEmpty {
            fallback
        } else if let media = ExercisePilotMedia.match(displayedExercise), let asset = media.assetName(frame: 1) {
            Image(asset).resizable().scaledToFit().background(PivotTheme.raised)
        } else if !ExercisePilotMedia.isPilot(displayedExercise),
                  TrainingCatalogChoice.Key(exercise).variant.isEmpty,
                  ExerciseCatalog.hasBenchIllustration(displayedExercise) {
            Image("ExerciseBenchPress").resizable().scaledToFit().background(.white)
        } else if let photoURL {
            AsyncImage(url: photoURL) { phase in
                if case .success(let image) = phase { image.resizable().scaledToFit() }
                else { fallback }
            }.background(.white)
        } else {
            fallback
        }
    }

    private func loadThumbnail() async {
        guideFrame = nil
        photoURL = nil
        lookupFinished = false
        for asset in previews {
            if let bytes = try? await store.guideMedia(asset),
               let decoder = try? TrainingGuideFrames(bytes, gif: asset.kind == .gif),
               let frame = try? await decoder.frame(0) {
                guard !Task.isCancelled else { return }
                guideFrame = UIImage(cgImage: frame.0)
                lookupFinished = true
                return
            }
            if Task.isCancelled { return }
        }
        let resolved = displayedExercise
        let key = TrainingCatalogChoice.Key(exercise)
        let explicit = library.catalogChoices?.contains { $0.key == key } == true
        if !ExercisePilotMedia.isPilot(resolved), key.variant.isEmpty || explicit,
           let entries = try? await ExerciseCatalogLoader.shared.entries(), !Task.isCancelled {
            photoURL = ExerciseCatalog.match(resolved, in: entries)?.photoURL
        }
        if !Task.isCancelled { lookupFinished = true }
    }

    private var fallback: some View {
        ZStack {
            PivotTheme.raised
            Image(systemName: "figure.strengthtraining.traditional")
                .resizable().scaledToFit().padding(24).foregroundStyle(PivotTheme.blue)
        }
    }
}

struct ExerciseGalleryView: View {
    @EnvironmentObject private var store: PivotStore
    @State private var expanded = false
    @State private var group: ExerciseMuscleGroup = .all
    @State private var query = ""
    private var count: Int {
        Set(TrainingIdentity.allExercises(store.data.training ?? .init()).map(\.canonicalID)).count
    }
    private var countLabel: String { count == 1 ? "1 esercizio" : "\(count) esercizi" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { expanded.toggle() } label: {
                HStack {
                    SectionHeading(title: "I tuoi esercizi", detail: countLabel)
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").accessibilityHidden(true)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("I tuoi esercizi")
            .accessibilityValue(countLabel + (expanded ? " · Aperta" : " · Chiusa"))
            .accessibilityIdentifier("exercise-gallery-toggle")
            if expanded { ExerciseGalleryContents(group: $group, query: $query) }
        }
    }
}

private struct ExerciseGalleryContents: View {
    @EnvironmentObject private var store: PivotStore
    @Binding var group: ExerciseMuscleGroup
    @Binding var query: String
    @State private var movements: [TrainingPersonalLibrary.Movement] = []
    @State private var catalog: [String: CatalogExercise] = [:]
    @State private var ready = false

    private var visible: [TrainingPersonalLibrary.Movement] {
        let term = TrainingIdentity.normalized(query)
        return movements.filter {
            group.matches(catalog[$0.id]) && (term.isEmpty || $0.searchText.contains(term))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ExerciseGroupBar(selection: $group)
            TextField("Cerca nei tuoi esercizi", text: $query)
                .textFieldStyle(.roundedBorder).accessibilityIdentifier("exercise-gallery-search")
            if ready && visible.isEmpty {
                Text("Nessun esercizio corrispondente").foregroundStyle(PivotTheme.muted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 12) {
                ForEach(visible) { movement in
                    card(movement)
                }
            }
        }.task(id: store.data.updatedAt) {
            let library = store.data.training ?? TrainingLibrary()
            let entries = (try? await ExerciseCatalogLoader.shared.entries()) ?? []
            let result = await Task.detached(priority: .utility) {
                let movements = TrainingPersonalLibrary.movements(in: library)
                let matched = movements.compactMap { movement in
                    let exercise = TrainingEdits.withSavedCatalog(movement.exercise, library: library)
                    return ExerciseCatalog.match(exercise, in: entries).map { (movement.id, $0) }
                }
                return (movements, Dictionary(uniqueKeysWithValues: matched))
            }.value
            guard !Task.isCancelled else { return }
            movements = result.0
            catalog = result.1
            ready = true
        }
    }

    private func card(_ movement: TrainingPersonalLibrary.Movement) -> some View {
        let exercise = movement.exercise
        return VStack(alignment: .leading, spacing: 9) {
            NavigationLink { ExerciseStatisticsView(exercise: exercise, variants: movement.occurrences) } label: {
                VStack(alignment: .leading, spacing: 9) {
                    ExerciseThumbnail(exercise: exercise).frame(height: 110)
                    Text(exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(PivotTheme.text)
                    if movement.ambiguous {
                        Text("Identità da verificare · " + movement.id).font(.caption).foregroundStyle(PivotTheme.amber)
                    }
                    Text("Storico e statistiche").font(.caption).foregroundStyle(PivotTheme.muted)
                }
            }.buttonStyle(.plain).accessibilityIdentifier("exercise-statistics-\(exercise.id)")
            if ready && catalog[movement.id] == nil { ExerciseImageAssignmentButton(exercise: exercise) }
        }.padding(10).background(PivotTheme.surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct ExerciseImageAssignmentButton: View {
    @EnvironmentObject private var store: PivotStore
    let exercise: TrainingExercise
    @State private var choosing = false
    @State private var message: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button("Scegli tu l'immagine") { choosing = true }
                .font(.caption.weight(.bold)).foregroundStyle(.red)
                .accessibilityIdentifier("choose-exercise-image-\(exercise.id)")
            if let message { Text(message).font(.caption2).foregroundStyle(PivotTheme.amber) }
        }.sheet(isPresented: $choosing) {
            ExerciseImagePickerView(exercise: exercise) { entry in
                do {
                    var library = store.data.training ?? TrainingLibrary()
                    try TrainingPersonalLibrary.associate(exercise, catalogID: entry.id, library: &library)
                    if store.change({ $0.training = library }) { message = "Immagine associata." }
                } catch { message = "Non sono riuscito ad associare l'immagine." }
                choosing = false
            }
        }
    }
}

struct ExerciseImagePickerView: View {
    @Environment(\.dismiss) private var dismiss
    let exercise: TrainingExercise
    let onSelect: (CatalogExercise) -> Void
    @State private var entries: [CatalogExercise] = []
    @State private var query = ""
    @State private var group: ExerciseMuscleGroup = .all
    @State private var showAll = false
    @State private var visibleLimit = 100
    @State private var error: String?
    private var suggestions: [CatalogExercise] { ExerciseCatalog.suggestions(for: exercise, in: entries) }
    private var filtered: [CatalogExercise] {
        let search = EventCoalescer.normalized(query)
        return entries.filter { entry in
            group.matches(entry) && (search.isEmpty || EventCoalescer.normalized(entry.name + " " + entry.displayName + " " + entry.muscleSummary + " " + entry.equipmentLabel).contains(search))
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Scegli soltanto la variante che corrisponde davvero all'esercizio. Cambia l'immagine e i muscoli mostrati, non il nome, la scheda o lo storico.").font(.caption)
                } header: { Text(exercise.name) }
                if !suggestions.isEmpty {
                    Section("Varianti suggerite") {
                        ForEach(suggestions) { entry in catalogRow(entry) }
                    }
                }
                if !showAll {
                    Section {
                        Button("Non c'è? Cerca in tutto il catalogo") { showAll = true }
                    }
                } else {
                    Section("Gruppo muscolare principale") { ExerciseGroupBar(selection: $group, includeUnresolved: false, identifier: "image-picker-group-bar") }
                    Section("Catalogo completo · \(filtered.count) risultati") {
                        ForEach(Array(filtered.prefix(visibleLimit))) { entry in catalogRow(entry) }
                        if filtered.count > visibleLimit { Button("Mostra altri esercizi") { visibleLimit += 100 } }
                    }
                }
                if let error { Text(error).foregroundStyle(PivotTheme.amber) }
            }.navigationTitle("Scegli immagine")
                .searchable(text: $query, prompt: "Nome, muscolo o attrezzo")
                .onChange(of: query) { _, value in if !value.isEmpty { showAll = true } }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } } }
                .task {
                    do { entries = try await ExerciseCatalogLoader.shared.entries() }
                    catch { self.error = "Catalogo non disponibile." }
                }
        }
    }
    private func catalogRow(_ entry: CatalogExercise) -> some View {
        Button { onSelect(entry) } label: {
            HStack(spacing: 12) {
                AsyncImage(url: entry.photoURL) { phase in
                    if case .success(let image) = phase { image.resizable().scaledToFit() }
                    else { Image(systemName: "photo").foregroundStyle(PivotTheme.blue) }
                }.frame(width: 68, height: 68).background(.white, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.displayName).foregroundStyle(PivotTheme.text)
                    if entry.displayName != entry.name { Text(entry.name).font(.caption2).foregroundStyle(PivotTheme.muted) }
                    Text("Principale: \(entry.muscleSummary) · \(entry.equipmentLabel)").font(.caption).foregroundStyle(PivotTheme.blue)
                }
            }
        }.buttonStyle(.plain).accessibilityIdentifier("catalog-image-\(entry.id)")
    }
}

struct ExerciseStatisticsView: View {
    @EnvironmentObject private var store: PivotStore
    let exercise: TrainingExercise
    var current: TrainingSession? = nil
    var variants: [TrainingExercise] = []
    @State private var selectedVariant: TrainingCatalogChoice.Key?
    @State private var progress = ExerciseProgress(performances: [])
    @State private var repProgression: TrainingRepProgression?
    @State private var catalogEntry: CatalogExercise?
    @State private var catalogReady = false
    private var availableVariants: [TrainingExercise] {
        var seen = Set<TrainingCatalogChoice.Key>()
        return ([exercise] + variants).filter { seen.insert(TrainingCatalogChoice.Key($0)).inserted }
    }
    private var selectedExercise: TrainingExercise {
        availableVariants.first { TrainingCatalogChoice.Key($0) == selectedVariant } ?? exercise
    }
    private var displayedExercise: TrainingExercise {
        TrainingEdits.withSavedCatalog(selectedExercise, library: store.data.training ?? TrainingLibrary())
    }
    var body: some View {
        PivotScreen {
            PivotHeader(title: exercise.name, subtitle: "Solo serie fatte · stesso esercizio e stesso identificativo.")
            if let repProgression { TrainingRepProgressionCard(exercise: exercise, result: repProgression) }
            if availableVariants.count > 1 {
                Picker("Variante per guida e immagine", selection: Binding(
                    get: { selectedVariant ?? TrainingCatalogChoice.Key(exercise) }, set: { selectedVariant = $0 }
                )) {
                    ForEach(Array(availableVariants.enumerated()), id: \.offset) { _, variant in
                        Text(variant.variantLabel.isEmpty ? variant.name : variant.variantLabel)
                            .tag(TrainingCatalogChoice.Key(variant))
                    }
                }
            }
            ExerciseThumbnail(exercise: selectedExercise).frame(maxWidth: .infinity).frame(height: 210)
            if catalogReady && catalogEntry == nil { ExerciseImageAssignmentButton(exercise: selectedExercise) }
            if let entry = catalogEntry {
                PivotCard {
                    Text("Principali: \(entry.muscleSummary)").font(.subheadline.weight(.semibold))
                    if !entry.secondaryMuscles.isEmpty { Text("Secondari: \(entry.secondarySummary)").font(.caption).foregroundStyle(PivotTheme.muted) }
                    Text(entry.equipmentLabel).font(.caption).foregroundStyle(PivotTheme.blue)
                    if !ExercisePilotMedia.isPilot(displayedExercise), TrainingCatalogChoice.Key(selectedExercise).variant.isEmpty, let url = entry.photoURL {
                        Link("Apri foto dimostrativa online", destination: url).font(.subheadline)
                    }
                }
            } else if ExerciseCatalog.hasBenchIllustration(selectedExercise) {
                Text("Principali: pettorali · secondari: deltoide anteriore e tricipiti.").font(.caption).foregroundStyle(PivotTheme.muted)
            }
            Text("Le aree evidenziate indicano i gruppi coinvolti, non misurano la tua attivazione. La tecnica e gli adattamenti si verificano con il coach. Le foto dimostrative della 7.3 vengono caricate da GitHub senza inviare il tuo storico.").font(.caption).foregroundStyle(PivotTheme.muted)
            ExerciseTechniqueCard(exercise: displayedExercise, catalog: catalogEntry)
            if exercise.separateSides == true && !exercise.usesDuration && exercise.prescribedSets != nil {
                Text("Carichi sempre per lato. Il miglior carico è il massimo di un singolo lato, mai SX + DX. Il volume somma soltanto il lavoro kg·ripetizioni dei due lati; non viene stimato un 1RM bilaterale.").font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if !selectedExercise.coachNotes.isEmpty {
                PivotCard { Text("Indicazioni del PT").font(.headline); Text(selectedExercise.coachNotes).font(.subheadline) }
            }
            if let guide = store.data.training?.technicalGuides?.guide(for: selectedExercise) {
                TrainingGuideDisclosure(exercise: selectedExercise, guide: guide).id(guide.key)
            }
            if let tip = TrainingPersonalLibrary.tip(for: exercise, in: store.data.training ?? .init()), !tip.isEmpty {
                PivotCard { Text("Promemoria personali").font(.headline); Text(tip).font(.subheadline) }
            }
            if progress.performances.isEmpty {
                EmptyCard(title: "Il tuo storico parte da qui", message: "Carichi proposti e serie non fatte non entrano nelle statistiche.", icon: "chart.xyaxis.line")
            } else {
                if displayedExercise.usesDuration {
                    HStack {
                        MetricTile(title: "Migliore tenuta", value: progress.bestHold.map { "\($0) s" } ?? "—", icon: "timer")
                        MetricTile(title: "Allenamenti", value: "\(progress.performances.count)", icon: "calendar")
                    }
                    PivotCard {
                        Text("Durate registrate").font(.headline)
                        Chart(Array(progress.performances.suffix(30))) { point in
                            LineMark(x: .value("Data", point.date), y: .value("Secondi", point.bestHold))
                            PointMark(x: .value("Data", point.date), y: .value("Secondi", point.bestHold))
                        }.foregroundStyle(PivotTheme.accent).frame(height: 180)
                        Text("Migliore tenuta per lato o centrale. Nessuna stima di massimale o volume kg × Reps per le isometrie.").font(.caption).foregroundStyle(PivotTheme.muted)
                    }
                } else {
                HStack {
                    MetricTile(title: "Miglior carico", value: kg(progress.bestLoad), icon: "dumbbell.fill")
                    MetricTile(title: "Massimale stimato", value: kg(progress.estimatedMax), icon: "chart.line.uptrend.xyaxis", color: PivotTheme.blue)
                }
                HStack {
                    MetricTile(title: "Miglior volume", value: progress.bestVolume.map { "\($0.formatted(.number.precision(.fractionLength(0)))) kg·rep" } ?? "—", icon: "sum")
                    MetricTile(title: "Allenamenti", value: "\(progress.performances.count)", icon: "calendar")
                }
                PivotCard {
                    Text("Carichi registrati").font(.headline)
                    Chart(Array(progress.performances.suffix(30))) { point in
                        LineMark(x: .value("Data", point.date), y: .value("Carico kg", point.bestLoad)).foregroundStyle(PivotTheme.accent)
                        PointMark(x: .value("Data", point.date), y: .value("Carico kg", point.bestLoad)).foregroundStyle(PivotTheme.accent)
                    }.frame(height: 180)
                    Text("Miglior carico registrato di ogni allenamento, incluse le serie di riscaldamento · fino agli ultimi 30. I tipi di serie possono differire: il grafico non deduce uno stallo o una regola di aumento.").font(.caption).foregroundStyle(PivotTheme.muted)
                }
                Text("Stima Epley: kg × (1 + ripetizioni/30), solo serie da 1 a 10 ripetizioni; a 1 ripetizione mostro il carico fatto. Riscaldamenti, serie non svolte e carichi di assistenza sono esclusi dai massimali e dai PR. È un riferimento teorico, soprattutto se non eri vicino al cedimento: non è un carico da provare. Volume = somma di kg × ripetizioni, secondo il carico che inserisci (per manubri usa sempre la stessa convenzione).").font(.caption).foregroundStyle(PivotTheme.muted)
                }
                SectionHeading(title: "Cronologia recente")
                Text("La fase è il contesto dichiarato di quella sessione: un carico più basso in scarico o rientro non dimostra da solo una perdita di forza.").font(.caption).foregroundStyle(PivotTheme.muted)
                ForEach(Array(progress.performances.reversed().prefix(12))) { point in
                    PivotCard {
                        Text(DisplayDate.label(point.date, format: "d MMM yyyy") + (point.finished ? "" : " · in corso")).font(.headline)
                        Text("Fase: \(point.phase?.label ?? "non dichiarata")").font(.caption).foregroundStyle(PivotTheme.muted)
                        ForEach(point.segments) { segment in
                            if !segment.exercise.variantLabel.isEmpty {
                                Text(segment.exercise.variantLabel).font(.caption).foregroundStyle(PivotTheme.muted)
                            }
                            Text(segment.sets.map { TrainingReports.performance($0, exercise: segment.exercise) }.joined(separator: " · "))
                                .font(.subheadline)
                        }
                        if displayedExercise.usesDuration { Text("Tenuta totale \(point.totalHold) s").font(.caption).foregroundStyle(PivotTheme.blue) }
                        else { Text("Volume \(point.volume.formatted()) kg·rep · stima \(kg(point.estimatedMax))").font(.caption).foregroundStyle(PivotTheme.blue) }
                    }
                }
            }
        }.navigationTitle("Progressi")
            .task(id: "\(exercise.id)|\(TrainingCatalogChoice.Key(selectedExercise).variant)|\(store.data.updatedAt.timeIntervalSince1970)|\(current?.updatedAt.timeIntervalSince1970 ?? 0)") {
                let library = store.data.training ?? TrainingLibrary(), current = current, exercise = exercise
                let result = await Task.detached(priority: .utility) {
                    (ExerciseProgress.calculate(exerciseID: exercise.id, library: library, current: current, exercise: exercise),
                     TrainingRepProgression.calculate(exercise: exercise, library: library, current: current))
                }.value
                guard !Task.isCancelled else { return }; progress = result.0; repProgression = result.1
                if let entries = try? await ExerciseCatalogLoader.shared.entries() {
                    catalogEntry = ExerciseCatalog.match(displayedExercise, in: entries)
                }
                catalogReady = true
            }
    }
    private func kg(_ value: Double?) -> String { value.map { "\($0.formatted(.number.precision(.fractionLength(1)))) kg" } ?? "—" }
}

struct ExerciseSetupView: View {
    @State var exercise: TrainingExercise
    var allowsUnspecifiedTarget = false
    let onSelect: (TrainingExercise) -> Void
    private var targetMissing: Bool {
        exercise.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || exercise.reps == "Da concordare"
    }
    var body: some View {
        PivotScreen {
            if let media = ExercisePilotMedia.match(exercise) { ExercisePilotMediaCard(media: media) }
            NavigationLink("Muscoli e statistiche") { ExerciseStatisticsView(exercise: exercise) }
            PivotCard {
                Text(exercise.name).font(.headline)
                if !exercise.variantLabel.isEmpty { Text(exercise.variantLabel).font(.subheadline) }
                if exercise.canonicalID == "bench_press", TrainingGuideVariant(paused: true).matches(exercise) {
                    TextField("Posizione del fermo", text: Binding(get: {
                        exercise.movementPausePosition ?? exercise.variant?.pausePosition ?? ""
                    }, set: { value in
                        let position = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        exercise.movementPausePosition = position.isEmpty ? nil : position
                        exercise.variant?.pausePosition = exercise.movementPausePosition
                    }))
                    DecimalField(title: "Durata del fermo", unit: "s", value: $exercise.movementPauseSeconds)
                }
                Stepper("Serie: \(exercise.sets)", value: $exercise.sets, in: 1...30)
                TextField("Ripetizioni / indicazioni del coach", text: Binding(get: { exercise.reps == "Da concordare" ? "" : exercise.reps }, set: { exercise.reps = $0 })).accessibilityIdentifier("exercise-repetitions")
                if targetMissing {
                    Text(allowsUnspecifiedTarget
                        ? "Obiettivo facoltativo: aggiungi l’esercizio e registra le prestazioni durante la seduta."
                        : "Indica ripetizioni, durata o istruzioni prima di aggiungere l’esercizio alla scheda.")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                        .accessibilityIdentifier("exercise-target-help")
                }
                Stepper("Recupero: \(exercise.restSeconds) sec", value: $exercise.restSeconds, in: 0...3600, step: 15)
                Text("0 secondi = recupero non indicato; non è un consiglio di allenarti senza pausa.").font(.caption).foregroundStyle(PivotTheme.muted)
                TextField("Note del coach", text: $exercise.coachNotes, axis: .vertical)
            }
            Button("Usa questo esercizio") {
                var selected = exercise
                if targetMissing && allowsUnspecifiedTarget { selected.reps = "Da concordare" }
                onSelect(selected)
            }.buttonStyle(PivotPrimaryButton())
                .disabled((targetMissing && !allowsUnspecifiedTarget)
                    || (exercise.movementPausePosition?.count ?? 0) > 200
                    || (exercise.movementPauseSeconds.map { !$0.isFinite || !(0...60).contains($0) } ?? false))
        }.navigationTitle("Imposta esercizio")
    }
}
