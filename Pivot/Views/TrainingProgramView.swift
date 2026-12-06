import SwiftUI

struct TrainingProgramSelector: View {
    @EnvironmentObject private var store: PivotStore
    @State private var activating = false
    @State private var message: String?
    private var library: TrainingLibrary { store.data.training ?? .init() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            plans(title: "PROGRAMMI MULTI-SETTIMANA / V2", values: library.plans.filter { $0.program != nil })
            plans(title: "SCHEDE LEGACY / V1", values: library.plans.filter { $0.program == nil })
            if let message { Text(message).foregroundStyle(PivotTheme.amber) }
        }.disabled(activating || store.locked || store.isRestoring)
    }
    private func plans(title: String, values: [TrainingPlan]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !values.isEmpty { Text(title).font(.caption.bold()).foregroundStyle(PivotTheme.muted) }
            ForEach(values) { plan in
                PivotCard {
                    Text((library.activePlanID == plan.id ? "Attivo: " : "") + (plan.program?.name ?? plan.payload.name)).font(.headline)
                    Text(library.activePlanID == plan.id ? "ATTIVO" : "IMPORTATO · NON ATTIVO")
                        .foregroundStyle(library.activePlanID == plan.id ? PivotTheme.accent : PivotTheme.amber)
                        .accessibilityIdentifier("program-state-\(plan.id)")
                    if let program = plan.program,
                       let week = program.weeks.first(where: { $0.id == plan.selectedWeekID }) {
                        Text("W\(week.weekNumber) / \(program.weeks.count) · \(week.phase.label)").font(.caption)
                    }
                    if library.activePlanID != plan.id {
                        Text("Le nuove sessioni useranno questo programma solo dopo l’attivazione. Lo storico e le sedute in corso restano intatti.").font(.caption)
                        Button(plan.program == nil ? "Usa questa scheda" : "Usa questo programma") {
                            activating = true
                            Task { @MainActor in
                                defer { activating = false }
                                do {
                                    try await store.activateTrainingPlan(plan.id)
                                    message = "Programma attivo salvato: " + (plan.program?.name ?? plan.payload.name)
                                } catch { message = "Attivazione su disco non confermata: controlla lo stato di salvataggio prima di chiudere Pivot." }
                            }
                        }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("activate-program-\(plan.id)")
                    }
                }
            }
        }
    }
}

struct TrainingIdentityImportReview: View {
    @EnvironmentObject private var store: PivotStore
    let source: TrainingPlan
    let finished: () -> Void
    @State private var overrides: [String: String] = [:]
    @State private var message: String?
    private var library: TrainingLibrary { store.data.training ?? .init() }
    private var candidates: [TrainingExercise] {
        var seen = Set<String>()
        return TrainingIdentity.allExercises(library).filter { seen.insert($0.canonicalID).inserted }
    }
    private var program: TrainingProgram? {
        guard let source = source.program else { return nil }
        return try? TrainingIdentity.normalizedProgram(source, library: library, overrides: overrides)
    }
    var body: some View {
        NavigationStack {
            Form {
                if let original = source.program {
                    Section("Programma") {
                        Text(original.name).font(.headline)
                        Text("L’importazione salva il programma. Per attivarlo premi poi Usa questo programma in Palestra; le sessioni precedenti restano intatte.").font(.caption)
                        Text("\(original.weeks.count) settimane · \(original.weeks.reduce(0) { $0 + $1.days.count }) sedute")
                        ForEach(original.trainingMaxes.keys.sorted(), id: \.self) { key in
                            Text("TM iniziale \(key): \(original.trainingMaxes[key]!.formatted()) kg")
                        }
                    }
                    Section("Identità e storico") {
                        Text("Controlla le corrispondenze. Le varianti restano separate dal movimento; nessuna sessione viene modificata durante l’import.")
                        ForEach(TrainingIdentity.review(original, library: library)) { match in
                            VStack(alignment: .leading) {
                                Text(displayedMatch(match).summary)
                                Picker("Correggi abbinamento", selection: Binding(get: { overrides[match.occurrenceID] ?? "" }, set: { value in
                                    overrides[match.occurrenceID] = value.isEmpty ? nil : value
                                })) {
                                    Text("Corrispondenza proposta").tag("")
                                    Text("Mantieni distinto").tag("source:" + match.occurrenceID)
                                    ForEach(candidates, id: \.canonicalID) { candidate in
                                        Text(candidate.name + " · " + candidate.canonicalID).tag(candidate.canonicalID)
                                    }
                                }
                            }
                        }
                    }
                    if let program {
                        NavigationLink("Rivedi tutte le settimane, varianti e prescrizioni") { TrainingProgramReview(program: program) }
                        if let guides = source.pendingGuideChanges {
                            Text("\(guides.guides.count) guide tecniche · \(guides.assets?.count ?? 0) media incorporati").font(.caption)
                        }
                        Button(source.pendingGuideChanges == nil ? "Conferma e importa programma V2" : "Conferma e importa programma e guide") { install(program) }
                            .disabled(store.locked || store.isRestoring)
                    } else { Text("Corrispondenze o prescrizioni non valide: correggi prima di importare.") }
                }
                if let message { Text(message).foregroundStyle(PivotTheme.amber) }
                Button("Annulla", role: .cancel) { finished() }
            }.navigationTitle("Conferma identità V2")
        }
    }
    private func displayedMatch(_ match: TrainingIdentity.Match) -> TrainingIdentity.Match {
        guard let id = overrides[match.occurrenceID], let original = source.program?.weeks.flatMap(\.days).flatMap(\.exercises)
            .first(where: { $0.id == match.occurrenceID && $0.name == match.sourceName }) else { return match }
        return TrainingIdentity.match(original, library: library, overrideID: id)
    }
    private func install(_ shown: TrainingProgram) {
        do {
            guard let current = program, current == shown else { throw TrainingError.invalidPlan }
            var plan = source; plan.program = shown
            if let updates = source.pendingGuideChanges, let original = source.program {
                plan.pendingGuideChanges = try TrainingGuideImport.remap(updates, from: original, to: shown)
            }
            guard let week = shown.weeks.first(where: { $0.id == plan.selectedWeekID }) else { throw TrainingError.invalidPlan }
            plan.payload = shown.projection(week)
            try store.installTrainingPlan(plan, activate: false); finished()
        } catch { message = "Nessun import eseguito: " + error.localizedDescription }
    }
}

struct TrainingIdentityMigrationView: View {
    @EnvironmentObject private var store: PivotStore
    let expected: TrainingSession
    @State private var confirm = false
    @State private var message: String?
    @State private var busy = false
    private var library: TrainingLibrary { store.data.training ?? .init() }
    var body: some View {
        Form {
            Text("Seduta del \(PivotDate.shortDate(expected.start)) · \(PivotDate.time(expected.start))")
            Text("Solo i collegamenti dei movimenti e i metadata della variante. Serie, kg, reps, durate, recuperi, note e orari restano identici. Non vengono create copie.")
            ForEach(expected.exercises) { log in
                Text(TrainingIdentity.match(log.exercise, library: library).summary)
            }
            Button("Ricollega questa seduta allo storico canonico") { confirm = true }
                .disabled(busy || expected.end == nil || store.locked || store.isRestoring)
            if let message { Text(message).foregroundStyle(PivotTheme.amber) }
        }.navigationTitle("Ricollega identità")
            .confirmationDialog("Confermi le corrispondenze mostrate?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Confermo il ricollegamento") {
                    do {
                        let copy = try TrainingIdentity.migrating(expected, library: library, confirmed: true)
                        guard store.change({ $0.training = copy }) else { throw TrainingError.invalidPlan }
                        busy = true
                        Task {
                            let saved = await store.flushWorkoutChanges(); busy = false
                            message = saved ? "Ricollegamento salvato; serie e dati originali conservati." : "Salvataggio non confermato: controlla lo stato del backup."
                        }
                    } catch { message = "Nessuna modifica: la seduta è cambiata o contiene un abbinamento ambiguo." }
                }
                Button("Annulla", role: .cancel) { }
            }
    }
}

private struct TrainingVariantEditor: View {
    @Binding var exercise: TrainingExercise
    private func text(_ key: WritableKeyPath<TrainingVariant, String?>) -> Binding<String> {
        Binding(get: { exercise.variant?[keyPath: key] ?? "" }, set: { value in
            var variant = exercise.variant ?? .init(); variant[keyPath: key] = value.isEmpty ? nil : value; exercise.variant = variant
        })
    }
    var body: some View {
        DisclosureGroup("Variante e sezione") {
            Picker("Sezione", selection: $exercise.activityRole) {
                Text("Non specificata").tag(TrainingActivityRole?.none)
                ForEach(TrainingActivityRole.allCases, id: \.self) { Text($0.rawValue).tag(TrainingActivityRole?.some($0)) }
            }
            TextField("Posizione bilanciere (es. highBar)", text: text(\.barPosition))
            TextField("Stance (es. conventional)", text: text(\.stance))
            TextField("Presa", text: text(\.grip))
            TextField("Indicazioni di esecuzione", text: text(\.executionNotes), axis: .vertical)
            Text("Pausa, tempo e lati si impostano nei campi strutturati qui sotto; non cambiano il nome o l’identità.").font(.caption)
        }
    }
}

struct TrainingProgramPanel: View {
    @EnvironmentObject private var store: PivotStore
    let plan: TrainingPlan
    @State private var editing = false
    @State private var message: String?
    @State private var exportURL: URL?
    @State private var showingExport = false
    var body: some View {
        if let program = plan.program {
            VStack(alignment: .leading, spacing: 10) {
                Text("Programma · \(program.weeks.count) settimane").font(.headline)
                if let week = program.weeks.first(where: { $0.id == plan.selectedWeekID }) {
                    Text("Settimana corrente: W\(week.weekNumber) / \(program.weeks.count)").accessibilityIdentifier("active-program-week")
                }
                DecimalField(title: "Passo di carico percentuali", unit: "kg", value: Binding(get: { store.data.training?.loadIncrementKg ?? 2.5 }, set: { value in
                    guard let value, TrainingLoad.rounded(0, increment: value) != nil else { return }
                    _ = store.change { data in
                        var library = data.training ?? .init(); library.loadIncrementKg = value; data.training = library
                    }
                }), identifier: "program-load-increment")
                ForEach(program.blocks ?? []) { block in Text("\(block.name) · \(block.weekIDs.count) settimane").font(.caption) }
                Picker("Settimana", selection: Binding(get: { plan.selectedWeekID ?? program.weeks[0].id }, set: { id in
                    do {
                        var library = store.data.training ?? .init()
                        try TrainingProgramEdits.selectWeek(planID: plan.id, weekID: id, library: &library)
                        _ = store.change { $0.training = library }
                    } catch { message = error.localizedDescription }
                })) {
                    ForEach(program.weeks) { week in Text("W\(week.weekNumber) · \(week.name) · \(week.phase.label)").tag(week.id) }
                }.accessibilityIdentifier("training-program-week")
                Button("Modifica settimane e prescrizioni") { editing = true }.disabled(store.locked)
                NavigationLink("Aggiorna prescrizioni da patch") { TrainingProgramPatchView(planID: plan.id) }
                    .accessibilityIdentifier("training-program-open-patch")
                NavigationLink("Riepilogo completo del programma") { TrainingProgramReview(program: program) }
                Button("Esporta PDF programma V2") {
                    do {
                        exportURL = try TrainingReportPDF.write(program: program, increment: store.data.training?.loadIncrementKg ?? 2.5)
                        showingExport = true
                    } catch { message = error.localizedDescription }
                }
                ForEach(program.checkpointAfterWeeks ?? [], id: \.self) { week in
                    NavigationLink("Checkpoint TM dopo W\(week)") { TrainingCheckpointView(planID: plan.id, program: program, afterWeek: week) }
                }
                if let message { Text(message).foregroundStyle(PivotTheme.amber) }
            }.sheet(isPresented: $editing) { TrainingProgramEditor(plan: plan, original: program) }
                .sheet(isPresented: $showingExport) { if let exportURL { TrainingReportPreview(url: exportURL) } }
        }
    }
}

struct TrainingProgramReview: View {
    @EnvironmentObject private var store: PivotStore
    let program: TrainingProgram
    var body: some View {
        let lines = TrainingPrescriptionText.review(program, increment: store.data.training?.loadIncrementKg ?? 2.5)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(lines.enumerated()), id: \.offset) { line in Text(line.element).font(.subheadline).textSelection(.enabled) }
            }.padding()
        }.navigationTitle(program.name)
    }
}

struct TrainingCheckpointView: View {
    @EnvironmentObject private var store: PivotStore
    let planID: UUID
    let program: TrainingProgram
    let afterWeek: Int
    @State private var values: [String: Double] = [:]
    @State private var confirm = false
    @State private var message: String?
    private var library: TrainingLibrary { store.data.training ?? .init() }
    var body: some View {
        Form {
            Section("Checkpoint dopo W\(afterWeek)") {
                Text("I Training Max cambiano soltanto con la tua conferma. Le settimane già iniziate e le sessioni concluse restano invariate.")
                DecimalField(title: "Passo di carico", unit: "kg", value: Binding(get: { library.loadIncrementKg ?? 2.5 }, set: { value in
                    guard let value, TrainingLoad.rounded(0, increment: value) != nil else { return }
                    _ = store.change { data in
                        var training = data.training ?? .init(); training.loadIncrementKg = value; data.training = training
                    }
                }), identifier: "training-load-increment")
            }
            ForEach(program.currentTrainingMaxes.keys.sorted(), id: \.self) { key in
                checkpointSection(key)
            }
            if let message { Text(message).foregroundStyle(PivotTheme.amber) }
            Button("Rivedi e conferma i nuovi TM") { confirm = true }
                .disabled(store.locked || values.isEmpty || values == program.currentTrainingMaxes)
        }.navigationTitle("Training Max")
            .onAppear { values = program.currentTrainingMaxes }
            .confirmationDialog("Applicare questi TM soltanto alle settimane future non iniziate?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Confermo i Training Max mostrati") {
                    do {
                        var copy = library
                        try TrainingProgramEdits.updateTrainingMaxes(planID: planID, expected: program, afterWeek: afterWeek,
                                                                   values: values, confirmed: true, library: &copy)
                        if store.change({ $0.training = copy }) { message = "TM aggiornati; storico e settimane iniziate conservati." }
                    } catch { message = "Nessuna modifica: controlla i valori o riapri il checkpoint perché il programma potrebbe essere cambiato." }
                }
                Button("Annulla", role: .cancel) { }
            }
    }
    private func checkpointSection(_ key: String) -> some View {
        let observations = TrainingCheckpoint.observations(key: key, planID: planID, afterWeek: afterWeek, library: library)
        let current = program.currentTrainingMaxes[key] ?? 0
        let recent = observations.prefix(12).compactMap(\.estimatedMax).max()
        let proposed = TrainingCheckpoint.proposal(observations: observations, current: current, increment: library.loadIncrementKg ?? 2.5)
        return Section(key) {
            Text("TM attuale: \(current.formatted()) kg")
            Text(recent.map { "e1RM recente: \($0.formatted()) kg · stima da serie registrate" } ?? "e1RM recente non disponibile")
            if let proposed { Text("Proposta prudente da valutare: \(proposed.formatted()) kg. Non applicata.") }
            DecimalField(title: "Nuovo TM da confermare", unit: "kg", value: Binding(get: { values[key] }, set: { if let value = $0 { values[key] = value } }), identifier: "tm-\(key)")
            ForEach(Array(observations.prefix(12))) { observation in
                Text("\(PivotDate.shortDate(observation.date)) · W\(observation.weekNumber ?? 0) · \(observation.set.kg?.formatted() ?? "—") kg × \(observation.set.reps ?? 0) · RPE \(observation.set.actualRPE?.formatted() ?? "—") / RIR \(observation.set.actualRIR?.formatted() ?? "—")")
                    .font(.caption)
            }
        }
    }
}

struct TrainingProgramEditor: View {
    @EnvironmentObject private var store: PivotStore
    @Environment(\.dismiss) private var dismiss
    let plan: TrainingPlan
    let original: TrainingProgram
    @State private var program: TrainingProgram
    @State private var weekIndex = 0
    @State private var message: String?
    init(plan: TrainingPlan, original: TrainingProgram) {
        self.plan = plan; self.original = original; _program = State(initialValue: original)
        _weekIndex = State(initialValue: original.weeks.firstIndex(where: { $0.id == plan.selectedWeekID }) ?? 0)
    }
    private var library: TrainingLibrary { store.data.training ?? .init() }
    private var knownExercises: [TrainingExercise] {
        var seen = Set<String>()
        return (program.weeks + original.weeks).flatMap(\.days).flatMap(\.exercises).filter { seen.insert($0.id).inserted }
    }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Nome programma", text: $program.name).accessibilityIdentifier("program-editor-name")
                Text("Identità dei movimenti e versioni restano stabili. I Training Max si modificano nei checkpoint, con conferma.").font(.caption)
                Picker("Settimana da modificare", selection: $weekIndex) {
                    ForEach(program.weeks.indices, id: \.self) { index in Text("W\(program.weeks[index].weekNumber)").tag(index) }
                }
                Text("Sono protette solo le giornate già iniziate. Le altre giornate, anche della settimana corrente, restano modificabili.").font(.caption)
                TrainingWeekEditor(week: $program.weeks[weekIndex], knownExercises: knownExercises,
                    planID: plan.id, protectionWeek: original.weeks[weekIndex], library: library)
                if let message { Text(message).foregroundStyle(PivotTheme.amber) }
            }.navigationTitle("Programma multi-settimana")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Salva") {
                        do {
                            var library = store.data.training ?? .init()
                            try TrainingProgramEdits.revise(planID: plan.id, expected: original, program: program, library: &library)
                            if store.change({ $0.training = library }) { dismiss() }
                        } catch { message = "Controlla prescrizioni e collegamenti. Le giornate iniziate e i TM sono protetti; una giornata potrebbe essere stata avviata mentre modificavi il programma." }
                    }.disabled(store.locked) }
                }
        }
    }
}

private struct TrainingWeekEditor: View {
    @EnvironmentObject private var store: PivotStore
    @Binding var week: TrainingWeek
    let knownExercises: [TrainingExercise]
    let planID: UUID
    let protectionWeek: TrainingWeek
    let library: TrainingLibrary
    private var protectedDays: Set<String> { TrainingProgramProtection.dayIDs(planID: planID, week: protectionWeek, library: library) }
    @State private var addingToDay: Int?
    @State private var exerciseSearch = ExerciseSearchState()
    @State private var message: String?
    var body: some View {
        Section("Settimana") {
            TextField("Nome", text: $week.name)
            Picker("Fase", selection: $week.phase) { ForEach(TrainingPhase.allCases) { Text($0.label).tag($0) } }
                .disabled(protectionWeek.days.contains { protectedDays.contains($0.id) && $0.phase == nil })
            if !protectedDays.isEmpty { Text("La fase ereditata dalle giornate protette resta fissa. Puoi scegliere una fase specifica per ogni giornata futura.").font(.caption) }
            TextField("Note della settimana", text: Binding(get: { week.notes ?? "" }, set: { week.notes = $0.isEmpty ? nil : $0 }), axis: .vertical)
        }
        ForEach(week.days.indices, id: \.self) { day in
            Section {
                Text(TrainingProgramProtection.label(planID: planID, week: protectionWeek, dayID: week.days[day].id, library: library))
                    .foregroundStyle(protectedDays.contains(week.days[day].id) ? PivotTheme.amber : PivotTheme.accent)
                    .accessibilityIdentifier("program-day-status-\(week.days[day].id)")
                if protectedDays.contains(week.days[day].id) {
                    DisclosureGroup("Visualizza prescrizione protetta") {
                        ForEach(week.days[day].exercises) { exercise in
                            Text(exercise.name + " · " + exercise.variantLabel).font(.headline)
                            Text(exercise.coachNotes)
                            ForEach(exercise.prescribedSets ?? []) { set in
                                Text(TrainingPrescriptionText.label(set, exercise: exercise,
                                    loadKg: TrainingLoad.resolve(set, exercise: exercise,
                                        maxes: protectionWeek.trainingMaxes ?? library.plans.first(where: { $0.id == planID })?.program?.trainingMaxes ?? [:],
                                        increment: library.loadIncrementKg ?? 2.5))).font(.caption)
                            }
                        }
                    }
                }
                Group {
                TextField("Giornata", text: $week.days[day].name)
                    .accessibilityIdentifier("program-day-name-\(week.days[day].id)")
                TrainingPhasePicker(phase: $week.days[day].phase, title: "Fase della giornata", inheritanceLabel: "Usa fase settimana")
                IntegerField(title: "Budget durata (min)", value: $week.days[day].targetDurationMinutes, identifier: "budget-\(day)")
                Text((TrainingProgramBudget.minutes(week.days[day]).map { "Stima prudente: \($0) min" } ?? "Durata non stimabile: completa reps o durata") + "; nessun esercizio viene eliminato.").font(.caption)
                ForEach(week.days[day].exercises.indices, id: \.self) { exercise in
                    TrainingProgramExerciseEditor(exercise: $week.days[day].exercises[exercise])
                    Button("Rimuovi \(week.days[day].exercises[exercise].name) da questa giornata", role: .destructive) {
                        week.days[day].exercises.remove(at: exercise)
                    }
                }
                Button("Aggiungi esercizio") { addingToDay = day }
                if week.days.count > 1 { Button("Rimuovi giornata", role: .destructive) { week.days.remove(at: day) } }
                }.disabled(protectedDays.contains(week.days[day].id))
            } header: { Text(week.days[day].name) }
        }
        Button("Aggiungi giornata") { week.days.append(.init(id: UUID().uuidString, name: "Nuova giornata", exercises: [])) }
            .disabled(week.days.count >= 14)
            .sheet(isPresented: Binding(get: { addingToDay != nil }, set: { if !$0 { addingToDay = nil } })) {
                exerciseSelectionSheet
            }
        if let message { Text(message).foregroundStyle(PivotTheme.amber) }
    }
    private var exerciseSelectionSheet: some View {
        NavigationStack {
            List {
                Section("Stesso movimento, stesso storico") {
                    ForEach(knownExercises) { exercise in
                        Button(exercise.name + " · " + exercise.id) { add(exercise) }
                    }
                }
                NavigationLink("Cerca un altro esercizio nel catalogo") {
                    ExercisePickerView(search: $exerciseSearch, onSelect: addFromCatalog)
                }
            }.navigationTitle("Identità del movimento")
        }
    }
    private func addFromCatalog(_ selected: TrainingExercise) {
        let existing = knownExercises.filter { $0.catalogID != nil && $0.catalogID == selected.catalogID }
        if existing.count > 1 {
            message = "Più varianti già presenti: scegli il movimento dal programma per mantenere l'identità corretta."
            addingToDay = nil
        } else {
            add(existing.first ?? selected)
        }
    }
    private func add(_ selected: TrainingExercise) {
        guard let day = addingToDay, week.days.indices.contains(day), !protectedDays.contains(week.days[day].id) else { addingToDay = nil; return }
        let match = TrainingIdentity.match(selected, library: store.data.training ?? .init())
        guard !match.ambiguous else { message = "Identità ambigua: scegli il movimento già presente nel programma."; addingToDay = nil; return }
        var row = TrainingProgramEdits.newOccurrence(of: match.target)
        row.exerciseID = match.target.canonicalID
        if week.days[day].exercises.contains(where: { $0.id == row.id }) { row.id = UUID().uuidString }
        week.days[day].exercises.append(row); addingToDay = nil
    }
}

private struct TrainingProgramExerciseEditor: View {
    @Binding var exercise: TrainingExercise
    var body: some View {
        DisclosureGroup(exercise.name) {
            Text(exercise.name + " · ID " + exercise.id).font(.caption)
            TrainingVariantEditor(exercise: $exercise)
            TextField("Chiave Training Max", text: Binding(get: { exercise.trainingMaxKey ?? "" }, set: { exercise.trainingMaxKey = $0.isEmpty ? nil : $0 }))
            TextField("Indicazioni del coach", text: $exercise.coachNotes, axis: .vertical)
            DecimalField(title: "Pausa del movimento", unit: "s", value: $exercise.movementPauseSeconds)
            TextField("Posizione della pausa", text: Binding(get: { exercise.movementPausePosition ?? "" }, set: { exercise.movementPausePosition = $0.isEmpty ? nil : $0 }))
            TrainingTempoEditor(tempo: $exercise.tempo)
            Toggle("Isometria", isOn: Binding(get: { exercise.usesDuration }, set: { exercise.isometric = $0 }))
            Toggle("Lati separati", isOn: Binding(get: { exercise.separateSides == true }, set: { exercise.separateSides = $0 }))
            ForEach(Array((exercise.prescribedSets ?? []).enumerated()), id: \.element.id) { row in
                NavigationLink("S\(row.offset + 1) · \(row.element.kind.label)") {
                    TrainingPrescriptionEditor(value: Binding(get: { exercise.prescribedSets![row.offset] }, set: { exercise.prescribedSets![row.offset] = $0 }),
                                               allSets: exercise.prescribedSets ?? [])
                }
            }
            Button("Aggiungi serie") {
                exercise.prescribedSets = (exercise.prescribedSets ?? []) + [.init()]
                exercise.sets = exercise.prescribedSets!.count
            }.disabled(exercise.sets >= 30)
            if exercise.sets > 1 {
                Button("Rimuovi ultima serie", role: .destructive) { exercise.prescribedSets?.removeLast(); exercise.sets = exercise.prescribedSets!.count }
            }
            Button("Aggiungi round Heavy + Slow Drop") {
                let number = ((exercise.prescribedSets ?? []).compactMap(\.roundNumber).max() ?? 0) + 1
                exercise.prescribedSets = (exercise.prescribedSets ?? []) + TrainingRound.prescriptions(number: number, unilateral: exercise.separateSides == true)
                exercise.sets = exercise.prescribedSets!.count
            }.disabled(exercise.sets + (exercise.separateSides == true ? 4 : 2) > 30)
            Text("I kg dei nuovi round restano da prescrivere o calibrare. Heavy RIR1, Slow Drop10–15, eccentrica3s e recupero finale150s sono valori iniziali modificabili.").font(.caption)
            TrainingProgressionRuleEditor(rule: $exercise.progressionRule)
        }
    }
}

private struct TrainingProgressionRuleEditor: View {
    @Binding var rule: TrainingProgressionRule?
    var body: some View {
        Toggle("Double progression", isOn: Binding(get: { rule != nil }, set: { rule = $0 ? .init(repMin: 6, repMax: 8, targetRIR: 1, targetRIRMax: 2, loadIncrement: 2.5) : nil }))
        if rule != nil {
            Stepper("Reps min: \(rule!.repMin)", value: Binding(get: { rule!.repMin }, set: { rule!.repMin = $0 }), in: 1...100)
            Stepper("Reps max: \(rule!.repMax)", value: Binding(get: { rule!.repMax }, set: { rule!.repMax = $0 }), in: 1...100)
            DecimalField(title: "RIR min", unit: "", value: Binding(get: { rule?.targetRIR }, set: { if let v = $0 { rule?.targetRIR = v } }))
            DecimalField(title: "RIR max", unit: "", value: Binding(get: { rule?.targetRIRMax }, set: { rule?.targetRIRMax = $0 }))
            DecimalField(title: "Incremento da valutare", unit: "kg", value: Binding(get: { rule?.loadIncrement }, set: { if let v = $0 { rule?.loadIncrement = v } }))
        }
    }
}

private struct TrainingPrescriptionEditor: View {
    @Binding var value: TrainingSetPrescription
    let allSets: [TrainingSetPrescription]
    var body: some View {
        Form {
            Picker("Tipo", selection: $value.kind) { ForEach(TrainingSetKind.allCases) { Text($0.label).tag($0) } }
                .onChange(of: value.kind) { _, kind in
                    if kind != .dropSet { value.dropSetParentSetID = nil }
                    if kind != .testAttempt { value.attemptRole = nil }
                }
            IntegerField(title: "Reps min / esatte", value: $value.targetReps)
            IntegerField(title: "Reps max (opzionale)", value: $value.targetRepMax)
            IntegerField(title: "Secondi isometria", value: $value.targetDurationSeconds)
            DecimalField(title: "Carico fisso", unit: "kg", value: $value.targetLoadKg)
            DecimalField(title: "Percentuale TM (75 = 75%)", unit: "%", value: $value.targetPercentOfTrainingMax)
            Text("Carico fisso e percentuale sono alternativi; lascia vuoti entrambi per un carico non prescritto.").font(.caption)
            DecimalField(title: "RPE target", unit: "", value: $value.targetRPE)
            DecimalField(title: "RIR target (alternativo a RPE)", unit: "", value: $value.targetRIR)
            DecimalField(title: "RIR massimo del range (opzionale)", unit: "", value: $value.targetRIRMax)
            DecimalField(title: "RPE massimo del range (opzionale)", unit: "", value: $value.targetRPEMax)
            IntegerField(title: "Recupero dopo serie / round", value: $value.restSeconds)
            IntegerField(title: "Recupero a cedimento (opzionale)", value: $value.failureRestSeconds)
            TextField("Istruzione tecnica di questa serie (opzionale)", text: Binding(get: { value.note ?? "" }, set: { value.note = $0.isEmpty ? nil : $0 }), axis: .vertical)
            Text(TrainingRecovery.rirHelp + "\n" + TrainingRecovery.rpeHelp).font(.caption)
            DecimalField(title: "Pausa nel movimento", unit: "s", value: $value.movementPauseSeconds)
            TextField("Posizione della pausa", text: Binding(get: { value.movementPausePosition ?? "" }, set: { value.movementPausePosition = $0.isEmpty ? nil : $0 }))
            TrainingTempoEditor(tempo: $value.tempo)
            Picker("Lato", selection: $value.side) {
                Text("Entrambi / bilaterale").tag(TrainingSide?.none)
                Text("Sinistra").tag(TrainingSide?.some(.left)); Text("Destra").tag(TrainingSide?.some(.right))
            }
            Picker("Tentativo test", selection: $value.attemptRole) {
                Text("Non è un tentativo").tag(TrainingAttemptRole?.none)
                ForEach(TrainingAttemptRole.allCases, id: \.self) { Text($0.rawValue).tag(TrainingAttemptRole?.some($0)) }
            }
            Section("Sequenza heavy / drop") {
                Toggle("Cambio carico prima di questa serie", isOn: Binding(get: { value.loadChangeBefore == true }, set: { value.loadChangeBefore = $0 }))
                Picker("Serie principale", selection: $value.dropSetParentSetID) {
                    Text("Nessuna").tag(UUID?.none)
                    ForEach(allSets.filter { $0.id != value.id && $0.kind != .dropSet }) { row in
                        Text("S\((allSets.firstIndex(where: { $0.id == row.id }) ?? 0) + 1)").tag(UUID?.some(row.id))
                    }
                }
                Picker("Gruppo round", selection: $value.sequenceGroupID) {
                    Text("Nessuno").tag(UUID?.none)
                    ForEach(Array(Set(allSets.compactMap(\.sequenceGroupID))).sorted(by: { $0.uuidString < $1.uuidString }), id: \.self) { Text($0.uuidString).tag(UUID?.some($0)) }
                }
                Button("Crea nuovo gruppo round") { value.sequenceGroupID = UUID(); value.roundNumber = 1; value.sequenceOrder = 1 }
                IntegerField(title: "Round", value: $value.roundNumber)
                IntegerField(title: "Ordine nel round", value: $value.sequenceOrder)
                Text("Assegna lo stesso gruppo e round alle serie collegate, con ordini consecutivi. Il salvataggio controlla parent e ordine.").font(.caption)
            }
        }.navigationTitle("Prescrizione della serie")
    }
}

private struct TrainingTempoEditor: View {
    @Binding var tempo: TrainingTempo?
    var body: some View {
        Toggle("Tempo strutturato", isOn: Binding(get: { tempo != nil }, set: { tempo = $0 ? .init(eccentricSeconds: nil, pauseBottomSeconds: nil, concentricSeconds: nil, pauseTopSeconds: nil) : nil }))
        if tempo != nil {
            DecimalField(title: "Eccentrica", unit: "s", value: Binding(get: { tempo?.eccentricSeconds }, set: { tempo?.eccentricSeconds = $0 }))
            DecimalField(title: "Pausa in basso", unit: "s", value: Binding(get: { tempo?.pauseBottomSeconds }, set: { tempo?.pauseBottomSeconds = $0 }))
            Toggle("Concentrica esplosiva · X", isOn: Binding(get: { tempo?.concentricExplosive == true }, set: {
                tempo?.concentricExplosive = $0; if $0 { tempo?.concentricSeconds = nil }
            }))
            DecimalField(title: "Concentrica (vuoto = non indicata)", unit: "s", value: Binding(get: { tempo?.concentricSeconds }, set: { tempo?.concentricSeconds = $0 }))
                .disabled(tempo?.concentricExplosive == true)
            DecimalField(title: "Pausa in alto", unit: "s", value: Binding(get: { tempo?.pauseTopSeconds }, set: { tempo?.pauseTopSeconds = $0 }))
            Text(tempo!.label)
        }
    }
}

struct TrainingProgramSetEntry: View {
    @Binding var set: TrainingSet
    let exercise: TrainingExercise
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if exercise.separateSides == true && !exercise.usesDuration && set.prescription != nil {
                if set.performedSide != .right { side(.left) }
                if set.performedSide != .left { side(.right) }
                if set.performedSide == nil {
                    HStack {
                        Button("Copia SX → DX") { set.rightLoadKg = set.leftLoadKg; set.rightReps = set.leftReps }
                        Button("Copia DX → SX") { set.leftLoadKg = set.rightLoadKg; set.leftReps = set.rightReps }
                    }.buttonStyle(.borderless)
                }
                Text("Carichi per lato, mai sommati.").font(.caption)
            }
            HStack {
                DecimalField(title: "RPE effettivo", unit: "", value: Binding(get: { set.actualRPE }, set: { set.actualRPE = $0; if $0 != nil { set.actualRIR = nil } }))
                DecimalField(title: "oppure RIR", unit: "", value: Binding(get: { set.actualRIR }, set: { set.actualRIR = $0; if $0 != nil { set.actualRPE = nil } }))
            }
            if set.prescription?.sequenceGroupID != nil {
                Toggle("Cedimento", isOn: Binding(get: { set.reachesFailure }, set: { set.toFailure = $0 }))
            }
            if let warning = TrainingRecovery.message(set, exercise: exercise) { Text(warning).font(.caption).foregroundStyle(PivotTheme.amber) }
            if let role = set.prescription?.attemptRole {
                Picker("\(role.rawValue) · esito", selection: $set.attemptOutcome) {
                    Text("Da confermare").tag(TrainingAttemptOutcome?.none)
                    Text("Riuscito").tag(TrainingAttemptOutcome?.some(.success))
                    Text("Fallito").tag(TrainingAttemptOutcome?.some(.failed))
                    if role == .thirdAttempt { Text("Non effettuato").tag(TrainingAttemptOutcome?.some(.notAttempted)) }
                }.onChange(of: set.attemptOutcome) { _, result in
                    if result == .success { set.reps = 1 }
                    else if result == .failed { set.reps = 0 }
                    else { set.reps = nil }
                }
                Text("Conferma manualmente il carico del tentativo. Nessun PR viene prescritto.").font(.caption)
            }
        }
    }
    private func side(_ side: TrainingSide) -> some View {
        HStack {
            Text(side == .left ? "SX" : "DX")
            DecimalField(title: "Carico", unit: "kg", value: Binding(get: { side == .left ? set.leftLoadKg : set.rightLoadKg }, set: {
                if side == .left { set.leftLoadKg = $0 } else { set.rightLoadKg = $0 }
            }), identifier: "side-load-" + (set.prescription?.id.uuidString ?? set.id.uuidString) + "-" + side.rawValue)
            IntegerField(title: "Reps", value: Binding(get: { side == .left ? set.leftReps : set.rightReps }, set: {
                if side == .left { set.leftReps = $0 } else { set.rightReps = $0 }
            }), identifier: "side-reps-" + (set.prescription?.id.uuidString ?? set.id.uuidString) + "-" + side.rawValue)
        }
    }
}
