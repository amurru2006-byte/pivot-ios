import SwiftUI

struct TrainingProgramSelector: View {
    @EnvironmentObject private var store: PivotStore
    @State private var expanded = false
    @State private var archiveTarget: TrainingPlan?
    @State private var message: String?
    @State private var busy = false
    private var library: TrainingLibrary { store.data.training ?? .init() }

    var body: some View {
        PivotCard {
            Button { expanded.toggle() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Schede e programmi").font(.headline)
                        Text(library.activePlan?.payload.name ?? "Nessun programma attivo").font(.subheadline)
                        if let plan = library.activePlan, let program = plan.program,
                           let week = program.weeks.first(where: { $0.id == plan.selectedWeekID }) {
                            Text("Settimana W\(week.weekNumber) / \(program.weeks.count) · \(week.phase.label)")
                                .font(.caption).foregroundStyle(PivotTheme.muted)
                        }
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").accessibilityHidden(true)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(expanded ? "Aperto" : "Chiuso")
                .accessibilityIdentifier("training-plan-selector")
            if expanded {
                if let active = library.activePlan { section("Attivo", [active]) }
                section("Inattivi", library.plans.filter { $0.archivedAt == nil && $0.id != library.activePlanID })
                section("Archiviati", library.plans.filter { $0.archivedAt != nil })
            }
            if let message { Text(message).font(.caption).foregroundStyle(PivotTheme.amber) }
        }
        .disabled(busy || store.locked || store.isRestoring)
        .alert("Archivia scheda", isPresented: Binding(get: { archiveTarget != nil }, set: { if !$0 { archiveTarget = nil } }),
               presenting: archiveTarget) { plan in
            Button("Archivia") { archive(plan) }
            Button("Annulla", role: .cancel) {}
        } message: { plan in
            Text("\(plan.payload.name) resterà recuperabile negli archivi. Storico, guide e sedute rimangono disponibili.")
        }
    }

    @ViewBuilder private func section(_ title: String, _ plans: [TrainingPlan]) -> some View {
        if !plans.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.caption.bold()).foregroundStyle(PivotTheme.muted)
                ForEach(plans) { plan in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(plan.payload.name).font(.headline)
                        Text(plan.program == nil ? "Scheda PDF V1" : "Programma multi-settimana")
                            .font(.caption).foregroundStyle(PivotTheme.muted)
                        if plan.id != library.activePlanID { TrainingPlanActivation(plan: plan).id(plan.id) }
                        if plan.archivedAt == nil {
                            Button("Archivia scheda") { archiveTarget = plan }
                                .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("archive-program-\(plan.id)")
                        }
                    }.padding(.vertical, 4)
                }
            }.padding(.top, 12)
        }
    }

    private func archive(_ plan: TrainingPlan) {
        busy = true
        Task {
            defer { busy = false }
            do { try await store.archiveTrainingPlan(plan.id); message = "Scheda archiviata." }
            catch { message = "Archiviazione non confermata: " + error.localizedDescription }
        }
    }
}

private struct TrainingPlanActivation: View {
    @EnvironmentObject private var store: PivotStore
    let plan: TrainingPlan
    var finished: () -> Void = {}
    @State private var weekID: String?
    @State private var confirming = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        if let program = plan.program {
            Picker("Settimana da attivare", selection: Binding(
                get: { weekID ?? plan.selectedWeekID }, set: { weekID = $0 }
            )) {
                ForEach(program.weeks) { week in
                    Text("W\(week.weekNumber) · \(week.name)").tag(Optional(week.id))
                }
            }.accessibilityIdentifier("program-activation-week")
        }
        Button(plan.program == nil ? "Usa questa scheda" : "Usa questo programma") { confirming = true }
            .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("activate-program-\(plan.id)")
            .disabled(busy || store.locked || store.isRestoring)
            .alert("Attiva \(plan.payload.name)?", isPresented: $confirming) {
                Button("Conferma attivazione") { activate() }
                Button("Annulla", role: .cancel) {}
            } message: {
                Text("La scelta vale per le nuove sedute. Le sessioni già registrate restano consultabili.")
            }
        if let message { Text(message).foregroundStyle(PivotTheme.amber) }
    }

    private func activate() {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.activateTrainingPlan(plan.id, weekID: weekID ?? plan.selectedWeekID)
                finished()
            } catch { message = "Attivazione non confermata: " + error.localizedDescription }
        }
    }
}

struct TrainingImportActions: View {
    @EnvironmentObject private var store: PivotStore
    let source: TrainingPlan
    let saveLabel: String
    let prepared: () throws -> TrainingPlan
    let finished: () -> Void
    @State private var confirmation: TrainingImportSelection.Decision?
    @State private var savedID: UUID?
    @State private var message: String?
    @State private var busy = false
    private var library: TrainingLibrary { store.data.training ?? .init() }

    var body: some View {
        Section("Salvataggio e attivazione") {
            if let savedID, let plan = library.plans.first(where: { $0.id == savedID }) {
                Text(plan.payload.name).font(.headline)
                Text(library.activePlanID == plan.id ? "Salvato · attivo" : "Salvato · non attivo")
                    .accessibilityIdentifier("training-import-saved-status")
                TrainingPlanActivation(plan: plan, finished: finished)
                Button("Chiudi", action: finished)
            } else {
                let matches = TrainingImportSelection.matches(source, library: library)
                if matches.isEmpty {
                    Button(saveLabel) { save(.distinct) }.accessibilityIdentifier("training-import-save")
                        .disabled(!library.canAddPlan)
                } else {
                    Text("Una scheda corrisponde al contenuto importato, indipendentemente dal nome del PDF.")
                    ForEach(matches) { match in
                        Text(match.plan.payload.name + (match.sameContent ? " · stesso contenuto" : " · stesso programma"))
                            .font(.headline)
                        Button("Usa esistente") { save(.useExisting(match.id)) }
                            .accessibilityIdentifier("training-import-reuse")
                        Button("Aggiorna") { confirmation = .update(match.id) }
                            .accessibilityIdentifier("training-import-update")
                    }
                    Button("Importa come distinto") { confirmation = .distinct }
                        .accessibilityIdentifier("training-import-distinct").disabled(!library.canAddPlan)
                }
                Button("Annulla", role: .cancel, action: finished)
            }
            if let message { Text(message).foregroundStyle(PivotTheme.amber) }
        }
        .disabled(busy || store.locked || store.isRestoring)
        .confirmationDialog("Conferma salvataggio", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), titleVisibility: .visible, presenting: confirmation) { action in
            Button(action == .distinct ? "Conferma importazione distinta" : "Conferma aggiornamento") { save(action) }
            Button("Annulla", role: .cancel) {}
        } message: { action in
            Text(action == .distinct ? "Crea una scheda separata. Le guide già associate ai movimenti rimangono disponibili."
                : "Le prescrizioni protette restano come sono. L’attivazione rimane una scelta separata.")
        }
    }

    private func save(_ decision: TrainingImportSelection.Decision) {
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                let plan: TrainingPlan
                if case .useExisting = decision { plan = source } else { plan = try prepared() }
                savedID = try await store.saveTrainingImport(plan, decision: decision)
            } catch { message = "Salvataggio non confermato: " + error.localizedDescription }
        }
    }
}

struct TrainingLegacyImportReview: View {
    let plan: TrainingPlan
    let finished: () -> Void
    var body: some View {
        NavigationStack {
            PivotScreen {
                PivotHeader(title: "Conferma la scheda", subtitle: plan.payload.name)
                ForEach(plan.orderedDays) { day in
                    PivotCard {
                        Text(day.name).font(.headline)
                        ForEach(day.exercises) { exercise in
                            Text("\(exercise.name) · \(exercise.sets) × \(exercise.reps) · recupero \(ActivityTiming.duration(exercise.restSeconds))")
                                .font(.subheadline)
                        }
                    }
                }
                TrainingImportActions(source: plan, saveLabel: "Conferma e importa scheda V1", prepared: { plan }, finished: finished)
            }.navigationTitle("Importazione")
        }
    }
}
