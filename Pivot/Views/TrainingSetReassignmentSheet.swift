import SwiftUI

/// The caller opens this after its pending workout edits are saved and replaces
/// its in-memory copy in onApplied. The sheet never writes to the calendar.
struct TrainingSetReassignmentSheet: View {
    @EnvironmentObject private var store: PivotStore
    @Environment(\.dismiss) private var dismiss
    let sessionID: UUID
    let sourceID: String
    let setID: UUID
    let onApplied: (TrainingSession) -> Void

    @State private var destinationID: String?
    @State private var addedDestination: TrainingExercise?
    @State private var preparingNewDestination = false
    @State private var search = ExerciseSearchState()
    @State private var leftLoad = ""
    @State private var rightLoad = ""
    @State private var leftReps = ""
    @State private var rightReps = ""
    @State private var leftTime = ""
    @State private var rightTime = ""
    @State private var preview: TrainingSetReassignment.Preview?
    @State private var applied = false
    @State private var flushing = false
    @State private var message: String?

    private var session: TrainingSession? {
        store.data.training?.sessions.first { $0.id == sessionID }
    }

    private var source: TrainingExerciseLog? {
        session?.exercises.first { $0.id == sourceID }
    }

    private var set: TrainingSet? {
        source?.sets.first { $0.id == setID }
    }

    private var destination: TrainingExercise? {
        addedDestination ?? session?.exercises.first { $0.id == destinationID }?.exercise
    }

    private var guardMessage: String? {
        guard let session, let source, let set, set.done else { return "La prestazione non è più disponibile." }
        if session.end == nil && (session.rest?.setID == set.id || session.rest?.exerciseID == sourceID) {
            return "Concludi il recupero legato a questo esercizio prima di spostare la serie."
        }
        if session.end == nil && (set.prescription?.sequenceGroupID != nil || TrainingSequence.members(of: set, in: source).count > 1) {
            return "Concludi la seduta prima di spostare un componente del round."
        }
        if set.resolvedKind == .testAttempt || set.attemptOutcome != nil || set.prescription?.attemptRole != nil {
            return "Un tentativo strutturato va corretto senza separarlo dalla sequenza."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if applied {
                    Section {
                        Text("Spostamento applicato nello storico locale.")
                        if !flushing {
                            Button("Riprova salvataggio") { Task { await flush() } }
                                .accessibilityIdentifier("set-reassignment-retry")
                        }
                    }
                } else if let preview {
                    previewSection(preview)
                } else if let guardMessage {
                    Section { Text(guardMessage).foregroundStyle(PivotTheme.amber) }
                } else if let source, let set {
                    Section("Serie registrata") {
                        Text(source.exercise.name)
                        Text(TrainingReports.performance(set, exercise: source.exercise))
                    }
                    destinationSection
                    if let exercise = destination, exercise.separateSides == true,
                       exercise.usesDuration == source.exercise.usesDuration {
                        sideFields(exercise: exercise, set: set)
                    }
                    Section {
                        Button("Mostra anteprima") { makePreview() }
                            .disabled(destination == nil || store.locked || store.isRestoring)
                            .accessibilityIdentifier("set-reassignment-preview")
                    }
                }
                if let message {
                    Section { Text(message).foregroundStyle(PivotTheme.amber).accessibilityIdentifier("set-reassignment-error") }
                }
                if flushing { Section { ProgressView("Salvataggio…") } }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Sposta serie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(applied ? "Chiudi" : "Annulla") { dismiss() }.disabled(flushing)
                }
            }
            .interactiveDismissDisabled(flushing)
            .sheet(isPresented: $preparingNewDestination) {
                ExercisePickerView(search: $search) { selected in
                    select(nil, newExercise: selected)
                    preparingNewDestination = false
                }
            }
        }
    }

    private var destinationSection: some View {
        Section("Esercizio corretto") {
            ForEach((session?.exercises ?? []).filter { $0.id != sourceID && $0.skipped != true }) { log in
                Button {
                    select(log.id, newExercise: nil)
                } label: {
                    HStack {
                        Text(log.exercise.name)
                        if !log.exercise.variantLabel.isEmpty { Text(log.exercise.variantLabel).foregroundStyle(.secondary) }
                        Spacer()
                        if destinationID == log.id { Image(systemName: "checkmark.circle.fill") }
                    }
                }
                .disabled(log.exercise.usesDuration != source?.exercise.usesDuration)
                .accessibilityIdentifier("set-reassignment-existing-\(log.id)")
            }
            Button("Aggiungi esercizio alla seduta") { preparingNewDestination = true }
                .accessibilityIdentifier("set-reassignment-new")
            if let addedDestination {
                Label(addedDestination.name, systemImage: "checkmark.circle.fill")
            }
        }
    }

    private func sideFields(exercise: TrainingExercise, set: TrainingSet) -> some View {
        Section("Dettaglio facoltativo per lato") {
            Text("Compila solo i valori che conosci. I campi vuoti non vengono stimati.")
                .font(.caption).foregroundStyle(.secondary)
            if exercise.usesDuration {
                numberField("Secondi SX", value: $leftTime, locked: set.leftSeconds.map(String.init), decimal: false)
                numberField("Secondi DX", value: $rightTime, locked: set.rightSeconds.map(String.init), decimal: false)
            } else {
                numberField("Kg SX", value: $leftLoad, locked: set.leftLoadKg.map { $0.formatted() }, decimal: true)
                numberField("Reps SX", value: $leftReps, locked: set.leftReps.map(String.init), decimal: false)
                numberField("Kg DX", value: $rightLoad, locked: set.rightLoadKg.map { $0.formatted() }, decimal: true)
                numberField("Reps DX", value: $rightReps, locked: set.rightReps.map(String.init), decimal: false)
            }
        }
    }

    @ViewBuilder private func numberField(_ title: String, value: Binding<String>, locked: String?, decimal: Bool) -> some View {
        if let locked { LabeledContent(title, value: locked) }
        else { TextField(title, text: value).keyboardType(decimal ? .decimalPad : .numberPad) }
    }

    private func previewSection(_ preview: TrainingSetReassignment.Preview) -> some View {
        Section("Anteprima") {
            LabeledContent("Da", value: preview.sourceName)
            LabeledContent("A", value: preview.destinationName)
            Text(preview.resultLabel).accessibilityIdentifier("set-reassignment-preview-result")
            if preview.sidesStillUnknown { Text("Il lato rimane non registrato.") }
            if preview.preservedPrescribedSlot {
                Text("La prescrizione di origine resta invariata; il risultato non viene duplicato.")
            }
            Button("Conferma spostamento") { apply(preview) }
                .disabled(store.locked || store.isRestoring)
                .accessibilityIdentifier("set-reassignment-confirm")
            Button("Indietro") { self.preview = nil; message = nil }
        }
    }

    private func select(_ id: String?, newExercise: TrainingExercise?) {
        destinationID = id
        addedDestination = newExercise
        leftLoad = ""; rightLoad = ""; leftReps = ""; rightReps = ""
        leftTime = ""; rightTime = ""; preview = nil; message = nil
    }

    private func parse<Value>(_ field: String, as type: Value.Type, parse: (String) -> Value?) throws -> Value? {
        let trimmed = field.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let value = parse(trimmed) else { throw TrainingSetReassignment.CorrectionError.invalidEntry }
        return value
    }

    private func makePreview() {
        guard let session, let destination, let set else { return }
        let choice: TrainingSetReassignment.Destination = addedDestination == nil ? .existing(destination.id) : .add(destination)
        do {
            var entry: TrainingSetReassignment.SideEntry?
            if destination.separateSides == true {
                if destination.usesDuration {
                    let left = try parse(leftTime, as: Int.self, parse: Int.init)
                    let right = try parse(rightTime, as: Int.self, parse: Int.init)
                    if left != nil || right != nil { entry = .init(leftSeconds: left, rightSeconds: right) }
                } else {
                    let load: (String) -> Double? = { Double($0.replacingOccurrences(of: ",", with: ".")) }
                    let lhsLoad = try parse(leftLoad, as: Double.self, parse: load)
                    let rhsLoad = try parse(rightLoad, as: Double.self, parse: load)
                    let lhsReps = try parse(leftReps, as: Int.self, parse: Int.init)
                    let rhsReps = try parse(rightReps, as: Int.self, parse: Int.init)
                    if lhsLoad != nil || rhsLoad != nil || lhsReps != nil || rhsReps != nil {
                        // Allow an unset field on a side only if an actual value
                        // already exists for it in the source.
                        entry = .init(leftLoadKg: lhsLoad ?? set.leftLoadKg, leftReps: lhsReps ?? set.leftReps,
                                      rightLoadKg: rhsLoad ?? set.rightLoadKg, rightReps: rhsReps ?? set.rightReps)
                    }
                }
            }
            preview = try TrainingSetReassignment.preview(in: session, sourceID: sourceID, setID: setID,
                                                            destination: choice, sides: entry)
            message = nil
        } catch { message = error.localizedDescription }
    }

    @MainActor private func apply(_ preview: TrainingSetReassignment.Preview) {
        do {
            let next = try TrainingSetReassignment.applying(preview, confirmed: true, to: store.data)
            guard let changed = next.training?.sessions.first(where: { $0.id == sessionID }),
                  store.change({ $0 = next }) else {
                message = store.error ?? "Lo spostamento non è stato salvato."
                return
            }
            applied = true
            message = nil
            onApplied(changed)
            Task { await flush() }
        } catch let error as TrainingSetReassignment.CorrectionError {
            self.preview = nil
            message = error.localizedDescription
        } catch {
            message = "La correzione non è stata salvata. I dati precedenti sono conservati."
        }
    }

    @MainActor private func flush() async {
        guard !flushing else { return }
        flushing = true
        let persisted = await store.flushWorkoutChanges()
        flushing = false
        if persisted { dismiss() }
        else { message = "Riprova a salvare prima di chiudere Pivot." }
    }
}
