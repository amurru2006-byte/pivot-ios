import SwiftUI
import UniformTypeIdentifiers
import UIKit
import UserNotifications

private enum WorkoutSetAppearance: String, CaseIterable, Identifiable {
    case warmup, working, backoff, superset, dropSet, failure, testAttempt
    var id: String { rawValue }
    init(_ set: TrainingSet) {
        if set.reachesFailure { self = .failure; return }
        switch set.resolvedKind {
        case .warmup: self = .warmup
        case .working: self = .working
        case .backoff: self = .backoff
        case .superset: self = .superset
        case .dropSet: self = .dropSet
        case .testAttempt: self = .testAttempt
        }
    }
    var badge: String {
        switch self {
        case .warmup: return "W"
        case .working: return "1"
        case .backoff: return "B"
        case .superset: return "S"
        case .dropSet: return "D"
        case .testAttempt: return "T"
        case .failure: return "F"
        }
    }
    var name: String {
        switch self {
        case .warmup: return "Warm-up"
        case .working: return "Working"
        case .backoff: return "Back-off"
        case .superset: return "Superset"
        case .dropSet: return "Drop set"
        case .testAttempt: return "Tentativo 1RM"
        case .failure: return "Failure"
        }
    }
    var color: Color {
        switch self {
        case .warmup: return Color(red: 0.93, green: 0.66, blue: 0.08)
        case .working: return .gray
        case .backoff: return .purple
        case .superset: return .teal
        case .dropSet: return Color(red: 0.15, green: 0.62, blue: 0.92)
        case .failure: return .red
        case .testAttempt: return .orange
        }
    }
}

private struct WorkoutSetOptionsTarget: Identifiable {
    let id: UUID
}

private struct WorkoutReassignmentTarget: Identifiable {
    let id: UUID
    let sourceID: String
}

struct TrainingView: View {
    @EnvironmentObject var store: PivotStore
    var event: CalendarItem? = nil
    #if DEBUG && targetEnvironment(simulator)
    @State private var testCalendarEvent: CalendarItem?
    #endif
    @State private var importing = false
    @State private var busy = false
    @State private var pendingPlan: TrainingPlan?
    @State private var preview: StudyDocument?
    @State private var message: String?
    @State private var editingPlan: TrainingPlan?
    @State private var newPlan = false
    @State private var showRetroactiveWorkout = false
    @State private var reportDate = Date()
    @State private var reportURL: URL?
    @State private var showingReport = false
    var library: TrainingLibrary { store.data.training ?? TrainingLibrary() }

    #if DEBUG && targetEnvironment(simulator)
    @MainActor private func installReassignmentFixture() async {
        let start = Date().addingTimeInterval(-3600)
        let source = TrainingExercise(id: "qa-move-source", name: "Press QA", sets: 1, reps: "8", restSeconds: 30, coachNotes: "")
        let destination = TrainingExercise(id: "qa-move-target", name: "Row QA", sets: 1, reps: "8", restSeconds: 45, coachNotes: "")
        let day = TrainingDay(id: "qa-move-day", name: "Seduta QA", exercises: [source, destination])
        let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Scheda QA", days: [day]))
        let base = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        var open = base.makeSession(plan: plan, day: day, eventID: nil, now: start)
        open.id = UUID(uuidString: "9029FA01-6A61-4509-9A96-C74F89053631")!
        open.dayName = "Attiva QA"
        open.exercises[0].sets[0].kg = 22.5
        open.exercises[0].sets[0].reps = 8
        open.exercises[0].sets[0].done = true
        open.exercises[0].sets[0].completedAt = start.addingTimeInterval(60)
        open.exercises[0].sets[0].note = "Nota attiva sintetica"
        var closed = base.makeSession(plan: plan, day: day, eventID: nil, now: start.addingTimeInterval(-3600))
        closed.id = UUID(uuidString: "9029FA01-6A61-4509-9A96-C74F89053632")!
        closed.dayName = "Terminata QA"
        closed.end = closed.start.addingTimeInterval(900)
        closed.exercises[0].sets[0].kg = 32.5
        closed.exercises[0].sets[0].reps = 7
        closed.exercises[0].sets[0].done = true
        closed.exercises[0].sets[0].completedAt = closed.start.addingTimeInterval(60)
        closed.exercises[0].sets[0].note = "Nota storica sintetica"
        if ProcessInfo.processInfo.arguments.contains("--training-v9-integration-test") {
            closed.exercises[0].sets.append(.init(number: 2, kg: 39.5, reps: 6, done: true,
                completedAt: closed.start.addingTimeInterval(130), isAdditional: true))
        }
        var library = base
        library.sessions = [open, closed]
        guard (try? library.validate()) != nil, store.change({ $0.training = library }) else { return }
        guard await store.flushWorkoutChanges() else { return }
        message = "Due sessioni QA pronte"
    }

    private func installCalendarLinkFixture() {
        let exercise = TrainingExercise(id: "fixture-link-press", name: "Press test", sets: 2,
                                        reps: "8", restSeconds: 30, coachNotes: "")
        let days = ["a", "b"].map {
            TrainingDay(id: "fixture-link-" + $0, name: "Giornata " + $0.uppercased(), exercises: [exercise])
        }
        let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Scheda calendario test", days: days))
        guard store.change({ $0.training = .init(plans: [plan], activePlanID: plan.id) }) else { return }
        let start = Date(timeIntervalSinceReferenceDate: 820_000_000)
        testCalendarEvent = .init(id: "fixture-training-event", eventIdentifier: "fixture-training-event",
                                  externalIdentifier: nil, calendarIdentifier: "fixture-calendar", calendarTitle: "Test",
                                  title: "Evento palestra test", start: start, end: start.addingTimeInterval(3600),
                                  location: "", notes: "", colorHex: "", isAllDay: false, writable: true, kind: .workout)
    }
    #endif

    private func trainingEvent(for day: TrainingDay) -> CalendarItem? {
        guard let event else { return nil }
        let existing = store.data.records[event.id]?.plannedTraining
        guard case .linked(let link) = TrainingCalendarLink.resolve(event: event, library: library, existing: existing),
              link.dayID == day.id else { return nil }
        return event
    }
    var body: some View {
        PivotScreen {
            PivotHeader(title: "Il tuo allenamento", subtitle: "La scheda del personal, i tuoi carichi, i tuoi progressi.")
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"),
               ProcessInfo.processInfo.arguments.contains("--training-set-reassignment-test") {
                Button("Prepara sessioni QA") { Task { await installReassignmentFixture() } }
                    .accessibilityIdentifier("set-reassignment-qa-fixture")
            }
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"),
               ProcessInfo.processInfo.arguments.contains("--training-calendar-link-test") {
                Button("Prepara evento e scheda TEST") { installCalendarLinkFixture() }
                    .accessibilityIdentifier("calendar-training-fixture")
                if let testCalendarEvent { TrainingCalendarAssociationCard(event: testCalendarEvent) }
            }
            #endif
            if let event {
                TrainingCalendarAssociationCard(event: event)
            }
            if !library.plans.isEmpty { TrainingProgramSelector() }
            if let plan = library.activePlan, !plan.orderedDays.isEmpty {
                Menu {
                    Button("Registra allenamento già svolto") { showRetroactiveWorkout = true }
                        .accessibilityIdentifier("retroactive-workout-menu-item")
                } label: {
                    Label("Altre azioni", systemImage: "ellipsis.circle")
                }
                .buttonStyle(PivotSecondaryButton())
                .disabled(store.locked || store.isRestoring)
                .accessibilityIdentifier("training-more-actions")
            }
            Button { importing = true } label: { Label(busy ? "Leggo la scheda…" : "Importa nuova scheda PDF", systemImage: "square.and.arrow.down") }.buttonStyle(PivotPrimaryButton()).disabled(store.locked || busy)
            NavigationLink { StrengthRanksView() } label: {
                Label("Rank e profilo forza", systemImage: "medal.fill")
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("strength-ranks")
            NavigationLink { TrainingConcernsView() } label: {
                let count = (library.concerns ?? []).filter(\.isActive).count
                Label(count == 0 ? "Dolori e infortuni" : "Dolori e infortuni · \(count) da tenere presenti", systemImage: "heart.text.square")
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("training-concerns")
            if !library.plans.isEmpty || !library.sessions.isEmpty {
                NavigationLink("Aggiorna guide tecniche da patch") { TrainingGuidePatchView() }
                    .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("training-guide-patch")
            }
            if let plan = library.activePlan {
                PivotCard(tint: PivotTheme.accent) {
                    Label(plan.program == nil ? "Scheda legacy attiva · V1" : "Programma attivo · V2", systemImage: "doc.richtext").font(.caption).foregroundStyle(PivotTheme.accent)
                    Text(plan.payload.name).font(.title2.bold())
                    if plan.program != nil { TrainingProgramPanel(plan: plan) }
                    if let phase = plan.payload.phase { Text("Fase scheda: \(phase.label)").font(.subheadline).foregroundStyle(PivotTheme.muted) }
                    if plan.document != nil { Button("Apri PDF originale della scheda") { preview = plan.document }.buttonStyle(PivotSecondaryButton()) }
                    Button("Modifica scheda · indicazioni del coach") { editingPlan = plan }.buttonStyle(PivotSecondaryButton()).disabled(store.locked).accessibilityIdentifier("edit-training-plan")
                    if !(plan.revisions ?? []).isEmpty {
                        Text("\(plan.revisions?.count ?? 0) modifiche salvate nell'app. Il PDF originale non viene riscritto.").font(.caption).foregroundStyle(PivotTheme.muted)
                        NavigationLink("Versioni e ripristino della scheda") { TrainingRevisionsView(planID: plan.id) }
                    }
                }
                ForEach(plan.orderedDays) { day in
                    NavigationLink(value: WorkoutRoute.day(planID: plan.id, dayID: day.id)) {
                        PivotCard {
                            ActionRow(title: day.name, subtitle: "\(day.exercises.count) esercizi · apri il diario", icon: "dumbbell.fill")
                            if let phase = TrainingPhase.resolved(plan: plan.payload, day: day) {
                                Text("Fase: \(phase.label)").font(.caption).foregroundStyle(PivotTheme.muted)
                            }
                            if let budget = day.targetDurationMinutes, let minutes = TrainingProgramBudget.minutes(day) {
                                Text("Stima prudente \(minutes) / target \(budget) min\(minutes > budget ? " · oltre il budget" : "")").font(.caption)
                                    .foregroundStyle(minutes > budget ? PivotTheme.amber : PivotTheme.muted)
                            }
                            Text(day.exercises.map(\.name).joined(separator: " · ")).font(.caption).foregroundStyle(PivotTheme.muted).lineLimit(3)
                        }
                    }.buttonStyle(.plain).disabled(store.locked).accessibilityIdentifier("workout-day-\(day.id)")
                }
            } else {
                EmptyCard(title: "Pronto per la tua scheda", message: "Quando il personal te la manda, condividila qui in chat. La rielaboriamo in un PDF Pivot: importalo e trovi gli esercizi nell'ordine corretto. Non ci sono esercizi o carichi inventati.", icon: "doc.badge.plus")
            }
            ExerciseGalleryView()
            Button("Crea nuova scheda / nuovo obiettivo") { newPlan = true }.buttonStyle(PivotSecondaryButton()).disabled(store.locked || !library.canAddPlan)
            Text("Solo PDF preparati per Pivot. L'importazione mostra un riepilogo da confermare e non cancella gli allenamenti precedenti.").font(.caption).foregroundStyle(PivotTheme.muted)
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--training-program-test") {
                if ProcessInfo.processInfo.arguments.contains("--structured-program-test") {
                    Button("Prepara prescrizioni strutturate TEST") {
                        Task { do { try await TrainingProgramProtectionFixture.installStructured(store); message = "Strutturato pronto" } catch { message = error.localizedDescription } }
                    }.accessibilityIdentifier("structured-program-fixture")
                    Button("Verifica prescrizioni strutturate TEST") {
                        do { message = try TrainingProgramProtectionFixture.structuredSummary(store) } catch { message = "Dati strutturati non validi" }
                    }.accessibilityIdentifier("structured-program-verify")
                }
                if ProcessInfo.processInfo.arguments.contains("--program-protection-test") {
                    Button("Prepara protezione V2 TEST") {
                        Task { do { try await TrainingProgramProtectionFixture.install(store); message = "Protezione pronta" } catch { message = error.localizedDescription } }
                    }.accessibilityIdentifier("program-protection-fixture")
                    Button("Verifica protezione V2 TEST") {
                        Task { do { message = try await TrainingProgramProtectionFixture.verify(store) } catch { message = "Protezione non valida: " + error.localizedDescription } }
                    }.accessibilityIdentifier("program-protection-verify")
                }
                Button("Prepara programma V2 TEST") {
                    Task {
                        do {
                            let url = try TrainingReportPDF.write(program: TrainingProgramFixture.make(), increment: 2.5)
                            pendingPlan = try await store.importTrainingPDF(url)
                        } catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("program-v2-fixture")
                Button("Verifica programma V2 TEST") {
                    Task { do { message = try await TrainingProgramFixture.verify(store) } catch { message = error.localizedDescription } }
                }.accessibilityIdentifier("program-v2-verify")
            }
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--training-forecast-test") {
                Button("Prepara previsioni TEST") {
                    Task { do { try await TrainingForecastFixture.install(); message = "Previsioni pronte" } catch { message = error.localizedDescription } }
                }.accessibilityIdentifier("forecast-fixture")
                Button("Verifica previsioni TEST") {
                    Task { do { message = try await TrainingForecastFixture.verify() } catch { message = "Previsione non valida" } }
                }.accessibilityIdentifier("forecast-verify")
            }
            if ProcessInfo.processInfo.arguments.contains("--training-progression-test") {
                Button("Prepara progressione TEST") {
                    Task {
                        do { try await TrainingRepProgressionFixture.install(); message = "Progressione pronta" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("progression-fixture")
                if let exercise = library.activePlan?.payload.days.first?.exercises.first {
                    NavigationLink { ExerciseStatisticsView(exercise: exercise) } label: { Text("Apri obiettivo TEST") }
                        .accessibilityIdentifier("progression-open")
                }
                Button("Verifica progressione TEST") {
                    Task {
                        do { message = try await TrainingRepProgressionFixture.verify() }
                        catch { message = "Progressione non valida: \(error.localizedDescription)" }
                    }
                }.accessibilityIdentifier("progression-verify")
            }
            if ProcessInfo.processInfo.arguments.contains("--training-phase-test") {
                Button("Prepara fasi TEST") {
                    Task {
                        do { try await TrainingPhaseFixture.install(); message = "Fasi pronte" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("phase-fixture")
                Button("Verifica fasi TEST") {
                    Task {
                        do { message = try await TrainingPhaseFixture.verify() }
                        catch { message = "Fasi non valide: \(error.localizedDescription)" }
                    }
                }.accessibilityIdentifier("phase-verify")
            }
            if ProcessInfo.processInfo.arguments.contains("--training-concern-test") {
                Button("Prepara segnalazioni TEST") {
                    Task {
                        do { try await TrainingConcernFixture.install(); message = "Segnalazioni pronte" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("concern-fixture")
                Button("Verifica segnalazione TEST") {
                    Task {
                        do { message = try await TrainingConcernFixture.verify(kind: ProcessInfo.processInfo.arguments.contains("--reported-injury-test") ? .reportedInjury : .pain, deleted: ProcessInfo.processInfo.arguments.contains("--concern-deletion-test")) }
                        catch { message = "Segnalazione non valida: \(error.localizedDescription)" }
                    }
                }.accessibilityIdentifier("concern-verify")
            }
            if ProcessInfo.processInfo.arguments.contains("--training-history-test") {
                Button("Prepara cronologia TEST") {
                    Task {
                        do { try await TrainingHistoryFixture.install(); message = "Cronologia pronta" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("history-fixture")
                Button("Verifica cronologia TEST") {
                    Task {
                        do { message = try await TrainingHistoryFixture.verify(deleted: ProcessInfo.processInfo.arguments.contains("--history-deletion-test")) }
                        catch { message = "Cronologia non valida: " + error.localizedDescription }
                    }
                }.accessibilityIdentifier("history-verify")
            }
            if ProcessInfo.processInfo.arguments.contains("--recovery-test") {
                Button("Prepara recupero TEST") {
                    Task {
                        do { try await Serie7Fixture.installRecovery(); message = "Recupero pronto" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("recovery-fixture")
            }
            if ProcessInfo.processInfo.arguments.contains("--serie7-test") {
                Button("Prepara Serie 7 TEST") {
                    Task {
                        do { try await Serie7Fixture.install(); message = "Serie 7 pronta" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("serie7-fixture")
                Button("Prepara rank Serie 7 TEST") {
                    Task {
                        do { try await Serie7Fixture.install(withRank: true); message = "Rank Serie 7 pronto" }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("serie7-rank-fixture")
            }
            if ProcessInfo.processInfo.arguments.contains("--workout-controls-test") {
                Button("Verifica controlli allenamento") {
                    Task {
                        do { try await WorkoutControlsFixture.verify(); message = "Controlli allenamento verificati" }
                        catch { message = "Controlli non validi: \(error.localizedDescription)" }
                    }
                }.accessibilityIdentifier("workout-controls-fixture")
            }
            if ProcessInfo.processInfo.arguments.contains("--report-test") {
                Button("Genera report di prova") {
                    do { message = "PDF verificato: \(try TrainingReportFixture.export()) pagine" }
                    catch { message = "PDF non valido: \(error.localizedDescription)" }
                }.accessibilityIdentifier("report-fixture")
            }
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"),
               ProcessInfo.processInfo.arguments.contains("--multimedia-guide-test") {
                Button("Importa PDF guida TEST") {
                    Task {
                        do { pendingPlan = try await store.importTrainingPDF(TrainingGuideTestFixture.pdfURL()) }
                        catch { message = error.localizedDescription }
                    }
                }.accessibilityIdentifier("import-training-guide-fixture")
            }
            if ProcessInfo.processInfo.arguments.contains("--training-test") {
                Button("Importa scheda di prova") { Task { await importTestPDF() } }.accessibilityIdentifier("import-training-fixture")
                if ProcessInfo.processInfo.arguments.contains("--training-ux-test") {
                    Button("Importa la stessa scheda rinominata TEST") {
                        Task { await importTestPDF(fileName: "Rinominata-TEST.pdf") }
                    }.accessibilityIdentifier("import-renamed-training-fixture")
                }
            }
            #endif
            if !library.sessions.isEmpty {
                PivotCard {
                    Text("Riepilogo settimanale per il PT").font(.headline)
                    DatePicker("Settimana contenente", selection: $reportDate, displayedComponents: .date)
                    Text("Esporta solo gli allenamenti svolti da lunedì a domenica, anche se ne hai fatti soltanto uno o due.").font(.caption).foregroundStyle(PivotTheme.muted)
                    Button("Prepara PDF della settimana") {
                        Task {
                            do { reportURL = try await store.trainingWeekExportURL(containing: reportDate); showingReport = true }
                            catch { message = error.localizedDescription }
                        }
                    }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("export-training-week")
                }
                SectionHeading(title: "Ultimi allenamenti")
                ForEach(library.sessions.sorted { $0.start > $1.start }.prefix(20)) { session in
                    NavigationLink(value: WorkoutRoute.session(.init(id: session.id, setID: nil))) {
                        PivotCard { ActionRow(title: session.dayName, subtitle: "\(PivotDate.shortDate(session.start)) · \(session.end == nil ? "in corso" : "terminato")", icon: "clock.arrow.circlepath") }
                    }.buttonStyle(.plain).accessibilityIdentifier("workout-recent-\(session.id.uuidString)")
                }
            }
            if let message { Text(message).font(.subheadline).foregroundStyle(PivotTheme.amber).accessibilityIdentifier("training-message") }
        }.navigationTitle("Palestra")
            .navigationDestination(for: WorkoutRoute.self) { route in
                switch route {
                case .session(let link):
                    if let recorded = library.sessions.first(where: { $0.id == link.id }) {
                        TrainingSessionView(session: recorded, tips: library.tips,
                            event: recorded.calendarEventID.flatMap { store.data.records[$0]?.snapshot },
                            focusSetID: link.setID, historicalEdit: recorded.end != nil)
                    }
                case .day(let planID, let dayID):
                    if let plan = library.activePlan, plan.id == planID,
                       let day = plan.payload.days.first(where: { $0.id == dayID }) {
                        TrainingSessionView(plan: plan, day: day, library: library,
                                            event: trainingEvent(for: day))
                            .id("\(plan.id)-\(plan.selectedWeekID ?? "legacy")-\(day.id)")
                    } else {
                        EmptyCard(title: "Il programma attivo è cambiato", message: "Torna in Palestra e apri una giornata del programma attivo. Gli allenamenti già iniziati restano nello storico.", icon: "arrow.triangle.2.circlepath")
                    }
                case .history(let planID, let dayID, let dayName):
                    TrainingDayHistoryView(planID: planID, dayID: dayID, dayName: dayName)
                }
            }
            .sheet(isPresented: $showingReport) { if let reportURL { TrainingReportPreview(url: reportURL) } }
            .sheet(item: $editingPlan) { plan in
                if let program = plan.program { TrainingProgramEditor(plan: plan, original: program) }
                else { TrainingPlanEditor(plan: plan) }
            }
            .sheet(isPresented: $newPlan) { TrainingPlanEditor() }
            .sheet(isPresented: $showRetroactiveWorkout) {
                if let plan = library.activePlan {
                    NavigationStack {
                        List(plan.orderedDays) { day in
                            NavigationLink(day.name) {
                                RetroactiveWorkoutEditor(session: library.makeSession(plan: plan, day: day, eventID: nil))
                            }
                            .accessibilityIdentifier("retroactive-day-\(day.id)")
                        }
                        .navigationTitle("Allenamento già svolto")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Chiudi") { showRetroactiveWorkout = false }
                            }
                        }
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
                switch result {
                case .success(let url): Task {
                    busy = true; defer { busy = false }
                    do { pendingPlan = try await store.importTrainingPDF(url) }
                    catch { message = error.localizedDescription }
                }
                case .failure(let error): message = error.localizedDescription
                }
            }
            .sheet(item: $preview) { document in
                if let url = try? store.studyPDFURL(document) { StudyPDFPreview(url: url, title: document.name) }
            }
            .sheet(item: $pendingPlan) { plan in
                if plan.program != nil {
                    TrainingIdentityImportReview(source: plan) { pendingPlan = nil }
                } else {
                    TrainingLegacyImportReview(plan: plan) { pendingPlan = nil }
                }
            }
    }
    #if DEBUG && targetEnvironment(simulator)
    private func importTestPDF(fileName: String = "Scheda-TEST.pdf") async {
        do {
            let layoutTest = ProcessInfo.processInfo.arguments.contains("--training-layout-test")
            var exercises = [TrainingExercise(id: "test-exercise", name: layoutTest ? "Bench Press" : "Esercizio test",
                                              sets: layoutTest ? 4 : 1, reps: "8", restSeconds: 60, coachNotes: "Nota test")]
            if layoutTest {
                exercises.append(TrainingExercise(id: "test-squat", name: "Barbell Squat", sets: 4, reps: "6", restSeconds: 120,
                                                  coachNotes: "Dati di prova", catalogID: "Barbell_Squat"))
            }
            if ProcessInfo.processInfo.arguments.contains("--training-extra-sets-test") {
                exercises = [
                    .init(id: "qa-extra-paired", name: "Estensione QA", sets: 1, reps: "8", restSeconds: 60, coachNotes: "", separateSides: true),
                    .init(id: "qa-extra-standard", name: "Spinta QA", sets: 1, reps: "8", restSeconds: 60, coachNotes: ""),
                    .init(id: "qa-extra-timed", name: "Tenuta QA", sets: 1, reps: "30", restSeconds: 60, coachNotes: "", isometric: true)
                ]
            }
            let payload = TrainingPlanPayload(formatVersion: 1, name: "Scheda TEST", days: [TrainingDay(id: "test-a", name: "Giorno test", exercises: exercises)])
            let block = try TrainingPDFFormat.encodedBlock(payload)
            let lines = block.components(separatedBy: "\n")
            let encoded = lines[1]
            var wrapped: [String] = []
            var cursor = encoded.startIndex
            while cursor < encoded.endIndex {
                let to = encoded.index(cursor, offsetBy: 48, limitedBy: encoded.endIndex) ?? encoded.endIndex
                wrapped.append(String(encoded[cursor..<to])); cursor = to
            }
            let text = "Scheda TEST, non personale\n" + lines[0] + "\n" + wrapped.joined(separator: "\n") + "\n" + lines[2]
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800))
            let bytes = renderer.pdfData { context in
                context.beginPage()
                (text as NSString).draw(in: CGRect(x: 25, y: 25, width: 550, height: 750), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: UIColor.black])
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
            try bytes.write(to: url)
            pendingPlan = try await store.importTrainingPDF(url)
        } catch { message = error.localizedDescription }
    }
    #endif
}

private struct RetroactiveWorkoutEditor: View {
    @EnvironmentObject private var store: PivotStore
    @State private var draft: TrainingSession
    @State private var from: Date
    @State private var to: Date
    @State private var selected = Set<UUID>()
    @State private var keyboardVisible = false
    @State private var saving = false
    @State private var saved = false
    @State private var error: String?

    init(session: TrainingSession) {
        var blank = session
        for ei in blank.exercises.indices {
            for si in blank.exercises[ei].sets.indices {
                var set = blank.exercises[ei].sets[si]
                set.kg = nil; set.reps = nil; set.externalLoadKg = nil
                set.leftLoadKg = nil; set.rightLoadKg = nil
                set.leftReps = nil; set.rightReps = nil
                set.durationSeconds = nil; set.leftSeconds = nil; set.rightSeconds = nil
                set.actualRPE = nil; set.actualRIR = nil; set.attemptOutcome = nil; set.toFailure = nil
                blank.exercises[ei].sets[si] = set
            }
        }
        let now = Date()

        _draft = State(initialValue: blank)
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--interaction-test"), args.contains("--retroactive-recording-test") {
            // Fixed-offset synthetic inputs let the UI test exercise form submission
            // and history independently of the system date-picker interaction.
            _from = State(initialValue: now.addingTimeInterval(-86_400))
            _to = State(initialValue: now.addingTimeInterval(-84_600))
        } else {
            _from = State(initialValue: now)
            _to = State(initialValue: now)
        }
        #else
        _from = State(initialValue: now)
        _to = State(initialValue: now)
        #endif
    }

    var body: some View {
        Form {
            Section("Quando l’hai svolto?") {
                DatePicker("Inizio effettivo", selection: $from, in: ...Date())
                    .accessibilityIdentifier("retroactive-workout-start")
                DatePicker("Fine effettiva", selection: $to, in: ...Date())
                    .accessibilityIdentifier("retroactive-workout-end")
                Text("Inserisci gli orari reali. Non partiranno timer e la seduta non influirà sulle stime.")
            }.disabled(saved || saving)
            if let error { Text(error).foregroundStyle(PivotTheme.amber) }
            if saved {
                Text("Allenamento nello storico").accessibilityIdentifier("retroactive-workout-saved")
            } else {
                ForEach(draft.exercises.indices, id: \.self) { ei in
                    Section(draft.exercises[ei].exercise.name) {
                        ForEach(draft.exercises[ei].sets.indices, id: \.self) { si in
                            retroactiveSet(ei, si)
                        }
                    }
                }
                Button("Salva nello storico") { Task { await save() } }
                    .disabled(saving || store.locked || store.isRestoring || selected.isEmpty || from >= to)
                    .accessibilityIdentifier("save-retroactive-workout")
            }
        }
        .navigationTitle(draft.dayName)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if keyboardVisible && !saved {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fine") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .accessibilityIdentifier("retroactive-keyboard-done")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { event in
            keyboardVisible = WorkoutKeyboardDock<EmptyView>.keyboardIsDocked(event)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .interactiveDismissDisabled(saving)
    }

    private func retroactiveSet(_ ei: Int, _ si: Int) -> some View {
        let exercise = draft.exercises[ei].exercise
        let set = draft.exercises[ei].sets[si]
        let selectedBinding = Binding(get: { selected.contains(set.id) }, set: { active in
            if active { selected.insert(set.id) } else { selected.remove(set.id) }
        })
        return VStack(alignment: .leading, spacing: 8) {
            Toggle("Serie \(set.number) svolta", isOn: selectedBinding)
                .accessibilityIdentifier("retroactive-set-\(ei)-\(si)")
            if selected.contains(set.id) {
                if exercise.usesDuration {
                    if exercise.weightedHold == true {
                        DecimalField(title: "Zavorra", unit: "kg", value: $draft.exercises[ei].sets[si].externalLoadKg)
                    }
                    if exercise.separateSides == true {
                        IntegerField(title: "Sinistra · s", value: $draft.exercises[ei].sets[si].leftSeconds)
                        IntegerField(title: "Destra · s", value: $draft.exercises[ei].sets[si].rightSeconds)
                    } else {
                        IntegerField(title: "Durata · s", value: $draft.exercises[ei].sets[si].durationSeconds)
                    }
                } else if !set.usesPairedRepEntry(exercise) {
                    if set.showsStandardLoadField(exercise) {
                        DecimalField(title: "Carico", unit: "kg", value: $draft.exercises[ei].sets[si].kg)
                            .accessibilityIdentifier("retroactive-weight-\(ei)-\(si)")
                    }
                    if set.prescription?.attemptRole == nil {
                        IntegerField(title: "Reps", value: $draft.exercises[ei].sets[si].reps)
                            .accessibilityIdentifier("retroactive-reps-\(ei)-\(si)")
                    }
                }
                TrainingProgramSetEntry(set: $draft.exercises[ei].sets[si], exercise: exercise)
            }
        }.disabled(saving)
    }

    @MainActor private func save() async {
        guard !saved, !saving, !store.locked, !store.isRestoring else { return }
        saving = true
        defer { saving = false }
        do {
            var completed = try TrainingRetroactiveRecording.completed(draft, performedFrom: from, performedTo: to,
                                                                        performedSetIDs: selected)
            completed.prescriptionSnapshot = completed.prescriptionSnapshot?.captured(at: completed.retroactiveRecordedAt ?? completed.updatedAt)
            guard store.saveTraining(completed, tips: [:], event: nil, historicalEdit: true) else {
                error = store.error ?? "La seduta non è stata salvata."
                return
            }
            saved = true
            error = await store.flushWorkoutChanges() ? nil : "L’allenamento è in memoria, ma il salvataggio su disco non è confermato. Tieni Pivot aperto e riprova il salvataggio nelle Impostazioni."
        } catch { self.error = error.localizedDescription }
    }
}


private struct TrainingCalendarAssociationCard: View {
    @EnvironmentObject private var store: PivotStore
    let event: CalendarItem
    @State private var selectedDayID: String?
    @State private var choosingDay = false
    @State private var editingExtraTime = false
    @State private var extraTimeDraft: TrainingCalendarLink.ExtraTime?
    @State private var pendingLink: TrainingCalendarLink?
    @State private var message: String?

    private var library: TrainingLibrary { store.data.training ?? .init() }
    private var record: EventRecord? { store.data.records[event.id] }
    private var selection: TrainingCalendarLink.Resolution {
        TrainingCalendarLink.resolve(event: event, library: library, existing: record?.plannedTraining, selectedDayID: selectedDayID)
    }

    private var selectionNeedsDay: Bool {
        if case .choose = selection { return true }
        return false
    }

    var body: some View {
        PivotCard {
            Label(event.title, systemImage: "calendar").font(.subheadline.weight(.semibold))
            Text(PivotDate.shortDate(event.start) + " · " + event.agendaStart(on: event.start))
                .font(.caption).foregroundStyle(PivotTheme.muted)
            if let plan = library.activePlan {
                if case .choose = selection {
                    Text("Quale allenamento vuoi fare?").accessibilityIdentifier("calendar-training-question")
                }
                if plan.orderedDays.count > 1 && (selectionNeedsDay || choosingDay) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(plan.orderedDays) { day in
                            Button {
                                selectedDayID = day.id
                                choosingDay = false
                            } label: {
                                Label(day.name, systemImage: selectedDayID == day.id ? "checkmark.circle.fill" : "dumbbell")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PivotSecondaryButton())
                            .accessibilityIdentifier("calendar-training-day-\(day.id)")
                        }
                    }
                } else if plan.orderedDays.count > 1 {
                    Button("Cambia giornata") { choosingDay = true }
                        .buttonStyle(PivotSecondaryButton())
                }
                if !choosingDay, case .linked(let link) = selection, let day = plan.orderedDays.first(where: { $0.id == link.dayID }) {
                    Text(plan.payload.name + " · " + day.name)
                        .accessibilityIdentifier("calendar-training-selection")
                    if let week = plan.program?.weeks.first(where: { $0.id == link.weekID }) {
                        Text("Settimana \(week.weekNumber)").font(.caption)
                    }
                    TrainingDurationForecastView(session: library.makeSession(plan: plan, day: day, eventID: event.id), event: event)
                    let rule = EventRule.effective(for: event, data: store.data)
                    Text(rule.travelConfirmed
                         ? "Tragitto confermato: \(rule.travelBeforeMinutes) min andata, \(rule.travelAfterMinutes) min ritorno"
                         : "Tragitto non confermato").font(.caption)
                    let extraTime = extraTimeDraft ?? link.extraTime ?? .init()
                    let proposedLink = link.withExtraTime(extraTime)
                    Text(extraTime.preparationMinutes.map { "Preparazione prima della seduta: \($0) min" }
                         ?? "Preparazione prima della seduta: non impostata").font(.caption)
                    Text(extraTime.bufferMinutes.map { "Margine: \($0) min" }
                         ?? "Margine: non impostato").font(.caption)
                        .accessibilityIdentifier("calendar-training-buffer-summary")
                    Button(editingExtraTime ? "Nascondi impostazioni" : "Imposta preparazione e margine") {
                        editingExtraTime.toggle()
                    }.buttonStyle(PivotSecondaryButton()).disabled(store.locked || store.isRestoring)
                        .accessibilityIdentifier("calendar-training-edit-extras")
                    if editingExtraTime {
                        extraMinutesField("Preparazione", value: extraTime.preparationMinutes) { minutes in
                            var draft = extraTime
                            draft.preparationMinutes = minutes
                            extraTimeDraft = draft
                        }
                        extraMinutesField("Margine", value: extraTime.bufferMinutes) { minutes in
                            var draft = extraTime
                            draft.bufferMinutes = minutes
                            extraTimeDraft = draft
                        }
                    }
                    if record?.plannedTraining == proposedLink {
                        Label("Giornata collegata", systemImage: "checkmark.circle")
                            .accessibilityIdentifier("calendar-training-confirmed")
                    } else {
                        Button(record?.plannedTraining != nil ? "Aggiorna collegamento" : "Collega giornata") {
                            pendingLink = proposedLink
                        }
                            .buttonStyle(PivotSecondaryButton()).disabled(store.locked || store.isRestoring)
                            .accessibilityIdentifier("calendar-training-link")
                    }
                }
            }
            if let message { Text(message).font(.caption).foregroundStyle(PivotTheme.amber) }
        }.alert("Collegare la giornata a questo evento?", isPresented: Binding(
            get: { pendingLink != nil }, set: { if !$0 { pendingLink = nil } }
        )) {
            Button("Annulla", role: .cancel) { pendingLink = nil }
            Button("Conferma collegamento") {
                guard let link = pendingLink else { return }
                let saved = store.change { data in
                    guard let next = TrainingCalendarLink.saving(link, event: event, library: data.training ?? .init(),
                                                                 existing: data.records[event.id], confirmed: true)
                    else { return }
                    data.records[event.id] = next
                }
                message = saved && store.data.records[event.id]?.plannedTraining == link
                    ? nil : "Collegamento non salvato. Ricontrolla programma e settimana."
                if saved && store.data.records[event.id]?.plannedTraining == link {
                    extraTimeDraft = nil
                    editingExtraTime = false
                }
                pendingLink = nil
            }
        } message: {
            Text("Il collegamento resta in Pivot. L’evento nel Calendario non viene modificato.")
        }
    }

    private func extraMinutesField(_ title: String, value: Int?, update: @escaping (Int?) -> Void) -> some View {
        VStack(alignment: .leading) {
            Toggle(title, isOn: Binding(get: { value != nil }, set: { update($0 ? 0 : nil) }))
                .accessibilityIdentifier(title == "Margine" ? "calendar-training-buffer-toggle" : "calendar-training-preparation-toggle")
            if let value {
                Stepper("\(title): \(value) min", value: Binding(get: { value }, set: { update($0) }), in: 0...180)
            }
        }.font(.caption).disabled(store.locked || store.isRestoring)
    }
}

struct TrainingSessionView: View {
    @EnvironmentObject var store: PivotStore
    @EnvironmentObject private var health: HealthService
    @EnvironmentObject var calendar: CalendarService
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: TrainingSession
    @State private var tips: [String: String]
    @State private var message: String?
    @State private var export: URL?
    @State private var sharing = false
    @State private var showingReviewPDF = false
    @State private var reviewPDFBusy = false
    @State private var reviewPDFError: String?
    @State private var showingLocalReview = false
    @State private var hasStarted: Bool
    @State private var selectingExercise = false
    @State private var exerciseSearch = ExerciseSearchState()
    @State private var workoutKeyboardVisible = false
    @State private var replacementID: String?
    @State private var applyToPlan = false
    @State private var revealedSetID: UUID?
    @State private var setOptions: WorkoutSetOptionsTarget?
    @State private var pendingReassignment: WorkoutReassignmentTarget?
    @State private var reassignment: WorkoutReassignmentTarget?
    @State private var reassignmentRefresh: [TrainingExerciseLog]?
    @State private var savingSetOptions = false
    @State private var setOptionsError: String?
    @State private var expandedRecordSetID: UUID?
    @State private var skippingExercise: Int?
    @State private var skipReason = ""
    @State private var controlsFocusID: UUID?
    @State private var finishing = false
    @State private var confirmingAbandonment = false
    @State private var persisted = false
    @State private var removed = false
    @State private var reportingConcern: TrainingConcernEditorTarget?
    @State private var starting = false
    @State private var startTask: Task<Void, Never>?
    var focusSetID: UUID? = nil
    let event: CalendarItem?
    let historicalEdit: Bool
    init(plan: TrainingPlan, day: TrainingDay, library: TrainingLibrary, event: CalendarItem?) {
        self.event = event
        let existing = library.sessions.first { $0.calendarEventID == event?.id && event != nil && TrainingHistory.matches($0, planID: plan.id, dayID: day.id, dayName: day.name, library: library) }
            ?? TrainingHistory.sessions(planID: plan.id, dayID: day.id, dayName: day.name, library: library).first { $0.end == nil && $0.calendarEventID == nil && event == nil }
        historicalEdit = existing?.end != nil
        _session = State(initialValue: Self.markingSetOrigins(existing ?? library.makeSession(plan: plan, day: day, eventID: event?.id)))
        _tips = State(initialValue: library.tips)
        _hasStarted = State(initialValue: existing != nil)
        _persisted = State(initialValue: existing != nil)
    }
    init(session: TrainingSession, tips: [String: String], event: CalendarItem?, focusSetID: UUID? = nil, historicalEdit: Bool = false) {
        _session = State(initialValue: Self.markingSetOrigins(session)); _tips = State(initialValue: tips); self.event = event
        self.historicalEdit = historicalEdit
        _hasStarted = State(initialValue: true)
        _persisted = State(initialValue: true)
        self.focusSetID = focusSetID
    }
    var body: some View {
        ScrollViewReader { proxy in
        PivotScreen(showKeyboardToolbar: false) {
            if removed {
                EmptyCard(title: "Allenamento eliminato", message: "Questa sessione non è più nello storico. Torna alla cronologia o alla scheda con la freccia in alto.", icon: "trash")
                    .accessibilityIdentifier("workout-removed")
            } else {
            PivotHeader(title: session.dayName, subtitle: "Segna solo quello che fai davvero.")
            sessionHeader
            ForEach(session.exercises.indices, id: \.self) { index in
                exerciseCard(index)
            }
            PivotCard {
                if session.programID == nil {
                    Toggle("Aggiorna anche la scheda per le prossime volte", isOn: $applyToPlan)
                }
                Text(applyToPlan && session.programID == nil ? "Il cambio aggiorna anche il giorno corrispondente della scheda, conservando la versione precedente." : "Aggiunte e sostituzioni valgono solo per questo allenamento.").font(.caption).foregroundStyle(PivotTheme.muted)
                Button("Aggiungi esercizio extra") { replacementID = nil; selectingExercise = true }.buttonStyle(PivotSecondaryButton()).disabled(!hasStarted || store.locked).accessibilityIdentifier("add-workout-exercise")
                if !hasStarted { Text("Inizia l'allenamento per aggiungere o sostituire un esercizio; puoi anche modificare la scheda prima di iniziare.").font(.caption).foregroundStyle(PivotTheme.muted) }
            }
            PivotCard { TextField("Note sull'allenamento…", text: $session.notes, axis: .vertical).lineLimit(2...5) }
            Button(session.end == nil ? "Termina e salva allenamento" : "Salva modifiche e apri PDF") {
                Task { await finishAndExport() }
            }.buttonStyle(PivotPrimaryButton()).disabled(store.locked || !hasStarted || finishing)
                .accessibilityIdentifier("finish-workout")
            Text(session.end == nil ? "Salva la seduta e mostra il riepilogo. Il PDF è facoltativo." : "Il PDF viene aggiornato con le correzioni, senza cambiare l’ora di fine.")
                .font(.caption).foregroundStyle(PivotTheme.muted)
            if finishing { ProgressView("Salvo l’allenamento…").accessibilityIdentifier("workout-finalizing") }
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--finalization-test"), session.end != nil {
                Button("Verifica PDF conservato") {
                    Task {
                        do { message = try await WorkoutFinalizationFixture.verify() }
                        catch { message = "PDF finale non valido: \(error.localizedDescription)" }
                    }
                }.accessibilityIdentifier("verify-final-report")
            }
            #endif
            if let message { Text(message).font(.caption).foregroundStyle(PivotTheme.amber) }
            }
        }.navigationTitle("Allenamento")
            .disabled(finishing || starting)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                WorkoutKeyboardDock(showDone: workoutKeyboardVisible && !selectingExercise && setOptions == nil) {
                    if hasStarted && session.end == nil && !removed {
                        let next = TrainingWorkoutContext.next(in: session, focusedSetID: controlsFocusID ?? WorkoutRuntime.focusedSet[session.id])
                        WorkoutRecoveryBar(session: session, next: next,
                            pause: { TrainingRecovery.togglePause(in: &session); save() },
                            reset: { TrainingRecovery.reset(in: &session); save() },
                            adjust: { seconds in TrainingRecovery.adjust(in: &session, by: seconds); save() },
                            advance: {
                                WorkoutRuntime.finishRest(&session)
                                controlsFocusID = next?.set.id
                                WorkoutRuntime.focusedSet[session.id] = next?.set.id
                                save()
                                if let next { withAnimation { proxy.scrollTo(next.set.id, anchor: .center) } }
                            })
                            .disabled(store.locked)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { event in
                guard !selectingExercise, setOptions == nil, reportingConcern == nil else { return }
                let visible = WorkoutKeyboardDock<EmptyView>.keyboardIsDocked(event)
                if workoutKeyboardVisible != visible { workoutKeyboardVisible = visible }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if workoutKeyboardVisible { workoutKeyboardVisible = false }
            }
            .overlay { WorkoutCelebrationOverlay(enabled: !sharing && !selectingExercise && setOptions == nil && skippingExercise == nil && reportingConcern == nil, sessionID: session.id) }
            .sheet(item: $reportingConcern) { target in
                TrainingConcernEditor(target: target, additionalExercises: session.exercises.map(\.exercise))
            }
            .sheet(isPresented: $selectingExercise) {
                ExercisePickerView(search: $exerciseSearch, allowsUnspecifiedTarget: replacementID == nil && !applyToPlan) { exercise in
                    changeExercise(exercise); selectingExercise = false
                }
                    .id(session.id)
            }
            .onChange(of: session.id) { _, _ in exerciseSearch = ExerciseSearchState() }
            .onDisappear {
                startTask?.cancel()
                if reassignment == nil && pendingReassignment == nil { save() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active && reassignment == nil && pendingReassignment == nil { save() }
            }
            .sheet(isPresented: $sharing) { if let export { TrainingReportPreview(url: export) } }
            .sheet(isPresented: $showingLocalReview) {
                NavigationStack {
                    PivotScreen {
                        if let review = localReview {
                            TrainingLocalReviewCard(review: review,
                                sleep: store.data.settings.healthEnabled == true ? session.sleepContext : nil)
                            Button("Prepara PDF per il PT") { Task { await exportFromReview() } }
                                .buttonStyle(PivotSecondaryButton()).disabled(reviewPDFBusy || store.locked || store.isRestoring)
                                .accessibilityIdentifier("workout-export-local-review")
                            if let reviewPDFError { Text(reviewPDFError).font(.caption) }
                        }
                    }
                    .navigationTitle("Riepilogo")
                    .sheet(isPresented: $showingReviewPDF) {
                        if let export { TrainingReportPreview(url: export) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Chiudi") { showingLocalReview = false }
                                .accessibilityIdentifier("workout-close-local-review")
                        }
                    }
                }
            }
            .sheet(item: $setOptions, onDismiss: presentPendingReassignment) { target in
                if let location = setLocation(target.id) {
                    setOptionsSheet(exerciseIndex: location.exercise, setIndex: location.set)
                }
            }
            .sheet(item: $reassignment) { target in reassignmentSheet(target) }
            .onChange(of: session.exercises) { previous, current in
                // The correction already committed through the local store. An
                // observer must not react as if a new live set just completed.
                if let refresh = reassignmentRefresh {
                    reassignmentRefresh = nil
                    if refresh == current { return }
                }
                TrainingRecovery.extendForNewFailure(in: &session, previous: previous)
                if hasStarted { save() }
            }
            .onChange(of: session.notes) { _, _ in if hasStarted { save() } }
            .onChange(of: session.start) { _, _ in if hasStarted { save() } }
            .onChange(of: session.end) { _, _ in if hasStarted { save() } }
            .onChange(of: session.phase) { _, _ in if hasStarted { save() } }
            .onChange(of: session.durationExcluded) { _, _ in if hasStarted { save() } }
            .onChange(of: tips) { _, _ in save() }
            .onChange(of: store.data.updatedAt) { _, _ in
                if let latest = store.data.training?.sessions.first(where: { $0.id == session.id }) {
                    if latest.updatedAt > session.updatedAt { session = Self.markingSetOrigins(latest) }
                } else if persisted { removed = true }
            }
            .alert("Segna non svolto", isPresented: Binding(get: { skippingExercise != nil }, set: { if !$0 { skippingExercise = nil } })) {
                TextField("Motivo (facoltativo)", text: $skipReason)
                Button("Segna non svolto") {
                    if let index = skippingExercise {
                        TrainingCompletion.skipExercise(in: &session, at: index, reason: skipReason)
                        WorkoutRuntime.focusedSet[session.id] = nil
                        controlsFocusID = nil
                        save()
                    }
                    skippingExercise = nil
                }
                Button("Annulla", role: .cancel) { skippingExercise = nil }
            } message: { Text("Le serie già svolte restano registrate. Puoi riprendere l'esercizio quando vuoi.") }
            .alert("Chiudere l’allenamento senza completarlo?", isPresented: $confirmingAbandonment) {
                Button("Chiudi e conserva le serie", role: .destructive) { Task { await abandonWorkout() } }
                Button("Continua allenamento", role: .cancel) {}
            } message: { Text("Le serie registrate restano nello storico. La seduta non verrà usata per stimare i tempi.") }
            .task(id: focusSetID) {
                if let focusSetID {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    proxy.scrollTo(focusSetID, anchor: .center); WorkoutRuntime.focusedSet[session.id] = focusSetID
                    controlsFocusID = focusSetID
                }
            }
        }
    }
    private var sessionHeader: some View {
        PivotCard(tint: PivotTheme.accent) {
            Text(!hasStarted ? "Pronto per iniziare" : session.end != nil ? "Allenamento terminato" : session.isSuspended ? "Allenamento sospeso" : "Allenamento in corso").font(.headline)
            if let name = session.prescriptionSnapshot?.planName ?? session.programName {
                Text("Programma della sessione: " + name).accessibilityIdentifier("session-program-name")
                if let week = session.programWeekNumber { Text("W\(week) · \(session.prescriptionSnapshot?.phase?.label ?? session.phase?.label ?? "fase non dichiarata")") }
            }
            TrainingPhasePicker(phase: $session.phase, title: "Fase di questo allenamento")
                .accessibilityIdentifier("workout-phase")
                .disabled(store.locked || store.isRestoring)
            Text("Solo contesto: non cambia carichi o scheda e non certifica il recupero.").font(.caption).foregroundStyle(PivotTheme.muted)
            NavigationLink(value: WorkoutRoute.history(planID: session.planID, dayID: session.dayID, dayName: session.dayName)) {
                Label("Cronologia di \(session.dayName)", systemImage: "clock.arrow.circlepath")
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("workout-day-history")
            if historicalEdit {
                Text("Stai correggendo un allenamento salvato, non la scheda del personal. Le correzioni sono salvate automaticamente; il PDF si aggiorna premendo Salva modifiche e apri PDF.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if hasStarted {
                ClockField(title: "Inizio", value: Binding(get: { session.start }, set: { if let date = $0 { session.start = date } }), fallback: session.start)
                ClockField(title: "Fine", value: $session.end, fallback: Date())
                    .disabled(session.wasAbandoned == true)
                SavedTrainingDurationView(session: session)
                if session.end != nil, session.wasAbandoned != true {
                    Button("Riapri riepilogo") { showingLocalReview = true }
                        .buttonStyle(PivotSecondaryButton())
                        .accessibilityIdentifier("workout-reopen-local-review")
                }
                if session.interruptions?.isEmpty == false, let effective = TrainingSessionSuspension.effectiveSeconds(session), effective < Double(Int.max) {
                    Text("Tempo effettivo, escluse le interruzioni: " + TrainingEffortTiming.clock(Int(effective)))
                        .font(.caption).accessibilityIdentifier("workout-effective-duration")
                }
                if session.wasAbandoned == true {
                    Text("Allenamento non completato · serie conservate")
                        .font(.caption).accessibilityIdentifier("workout-abandoned-label")
                } else if let recorded = session.retroactiveRecordedAt {
                    Text("Inserito il \(PivotDate.shortDate(recorded)) · escluso dalle stime dei tempi")
                        .font(.caption).accessibilityIdentifier("retroactive-workout-history-label")
                } else if session.end != nil {
                    Toggle("Escludi questa seduta dalle stime", isOn: Binding(get: { session.durationExcluded == true }, set: { session.durationExcluded = $0 }))
                        .font(.caption).accessibilityIdentifier("training-duration-exclude").disabled(store.locked)
                }
            } else {
                TrainingDurationForecastView(session: session, event: event)
                if openWorkoutConflicts.isEmpty {
                    Button(starting ? "Preparo l’allenamento…" : "Inizia allenamento") { startWorkout() }
                        .buttonStyle(PivotPrimaryButton()).disabled(store.locked || starting)
                } else {
                    Text("Hai già un allenamento aperto").font(.headline)
                        .accessibilityIdentifier("open-workout-conflict")
                    Text("Aprilo per riprenderlo, terminarlo o chiuderlo senza completarlo. Le serie già salvate restano nello storico.")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                    ForEach(openWorkoutConflicts) { open in
                        NavigationLink(value: WorkoutRoute.session(.init(id: open.id, setID: nil))) {
                            Label("Apri \(open.dayName) · \(PivotDate.shortDate(open.start))", systemImage: "clock.arrow.circlepath")
                        }
                        .buttonStyle(PivotSecondaryButton())
                        .accessibilityIdentifier("open-existing-workout-\(open.id.uuidString)")
                    }
                }
            }
            if hasStarted && session.end == nil {
                Button(session.isSuspended ? "Riprendi allenamento" : "Sospendi allenamento") {
                    let before = session
                    let resuming = session.isSuspended
                    let changed = resuming ? TrainingSessionSuspension.resume(&session) : TrainingSessionSuspension.suspend(&session)
                    if changed && !save(startLiveActivity: resuming) { session = before }
                }
                .buttonStyle(PivotSecondaryButton()).disabled(store.locked || store.isRestoring || finishing)
                .accessibilityIdentifier("workout-suspension-toggle")
                Button("Termina e salva allenamento") { Task { await finishAndExport() } }
                    .buttonStyle(PivotPrimaryButton()).disabled(store.locked || finishing)
                    .accessibilityIdentifier("finish-workout-top")
                Button("Chiudi senza completare") { confirmingAbandonment = true }
                    .buttonStyle(PivotSecondaryButton()).disabled(store.locked || store.isRestoring || finishing)
                    .accessibilityIdentifier("abandon-workout")
                Text("Il recupero resta visibile in basso. I controlli di blocco schermo partono all’avvio, se Attività live è abilitata su iPhone.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
                Button("Ripristina controlli sulla schermata di blocco") {
                    guard save() else { return }
                    Task {
                        await WorkoutRuntime.update(session, start: true)
                        if !WorkoutRuntime.status.isEmpty { message = WorkoutRuntime.status }
                    }
                }.buttonStyle(PivotSecondaryButton())
            }
        }
    }
    private func exerciseCard(_ index: Int) -> some View {
        let log = session.exercises[index]
        let exercise = log.exercise
        let library = store.data.training ?? TrainingLibrary()
        let canEnterSeries = hasStarted && session.end == nil && !session.isSuspended && log.skipped != true
        let activeSetID = canEnterSeries ? log.sets.first(where: { !$0.isResolved })?.id : nil
        let comparable = canEnterSeries ? TrainingSetEntry.previousSets(for: log, session: session, library: library) : [:]
        let previous = library.previous(exerciseID: exercise.canonicalID, before: session.start, excluding: session.id)
        let hasCompletedSets = log.sets.contains(where: \.done)
        return PivotCard {
            HStack(alignment: .top, spacing: 12) {
                NavigationLink { ExerciseStatisticsView(exercise: exercise, current: hasStarted ? session : nil) } label: {
                    HStack(spacing: 12) {
                    ExerciseThumbnail(exercise: exercise).frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(index + 1). \(exercise.name)").font(.headline)
                        Text("\(exercise.prescriptionSummary) · recupero \(ActivityTiming.duration(exercise.restSeconds))")
                            .font(.caption).foregroundStyle(PivotTheme.muted)
                        Text("Cronologia e progressi").font(.caption.weight(.semibold)).foregroundStyle(PivotTheme.blue)
                    }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workout-exercise-statistics-\(exercise.id)")
                Spacer(minLength: 4)
                Menu {
                    Button("Segnala dolore", systemImage: "heart.text.square") {
                        reportingConcern = .init(kind: .pain, exercise: exercise, sessionID: hasStarted ? session.id : nil)
                    }.disabled(store.locked || store.isRestoring)
                    Button("Segnala infortunio", systemImage: "bandage") {
                        reportingConcern = .init(kind: .reportedInjury, exercise: exercise, sessionID: hasStarted ? session.id : nil)
                    }.disabled(store.locked || store.isRestoring)
                    if session.exercises[index].skipped == true || session.exercises[index].sets.contains(where: { $0.skipped == true }) {
                        Button("Riprendi esercizio", systemImage: "arrow.uturn.backward") {
                            TrainingCompletion.resumeExercise(in: &session, at: index); save()
                        }.disabled(!hasStarted || store.locked)
                    } else {
                        Button(hasCompletedSets ? "Salta serie rimanenti" : "Esercizio non svolto", systemImage: "forward.end") {
                            skipReason = ""; skippingExercise = index
                        }.disabled(!hasStarted || store.locked)
                    }
                    if index > 0 {
                        Button("Sposta in alto", systemImage: "arrow.up") { reorderExercise(at: index, to: index - 1) }
                            .disabled(!hasStarted || store.locked || session.end != nil)
                    }
                    if index < session.exercises.count - 1 {
                        Button("Sposta in basso", systemImage: "arrow.down") { reorderExercise(at: index, to: index + 1) }
                            .disabled(!hasStarted || store.locked || session.end != nil)
                    }
                    Button("Cambia esercizio", systemImage: "arrow.triangle.2.circlepath") {
                        replacementID = exercise.id
                        selectingExercise = true
                    }
                    .disabled(!hasStarted || hasCompletedSets || store.locked)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .background(PivotTheme.raised, in: Circle())
                }
                .accessibilityLabel("Opzioni esercizio")
                .accessibilityIdentifier("exercise-options-\(exercise.id)")
            }
            if !exercise.variantLabel.isEmpty { Text(exercise.variantLabel).font(.caption).foregroundStyle(PivotTheme.muted) }
            if let role = TrainingIdentity.role(exercise), role != .strength {
                Label(role == .warmup ? "Warm-up" : role == .activation ? "Attivazione" : "Mobilità", systemImage: "figure.flexibility")
                    .font(.caption).foregroundStyle(PivotTheme.blue)
                Text("Attività da completare · esclusa da PR, e1RM e tonnellaggio principale.").font(.caption2).foregroundStyle(PivotTheme.muted)
            }
            let concerns = TrainingConcerns.active(for: exercise, in: store.data.training ?? .init())
            if let concern = concerns.first {
                Button { reportingConcern = .init(concern) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("\(concern.kind.label) · \(concern.location)", systemImage: "exclamationmark.triangle")
                            .font(.subheadline.weight(.semibold))
                        Text("Segnalato da te · aggiorna il contesto. Non è un via libera ad aumentare i carichi.").font(.caption)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .foregroundStyle(PivotTheme.amber)
                        .background(PivotTheme.amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).disabled(store.locked || store.isRestoring)
                    .accessibilityIdentifier("concern-warning-\(exercise.id)")
                if concerns.count > 1 {
                    NavigationLink("Altre \(concerns.count - 1) segnalazioni · apri tutte") { TrainingConcernsView() }
                        .font(.caption)
                }
            }
            if hasCompletedSets {
                Text("Hai già registrato delle serie: per conservare ciò che hai fatto, aggiungi il nuovo esercizio come extra.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if let guide = store.data.training?.technicalGuides?.guide(for: exercise) {
                TrainingGuideDisclosure(exercise: exercise, guide: guide)
            } else if let media = ExercisePilotMedia.match(exercise) {
                ExercisePilotMediaDisclosure(media: media)
            }
            let coachNotes = TrainingCoachNotes.visible(exercise)
            if !coachNotes.isEmpty {
                Label(coachNotes, systemImage: "quote.bubble.fill")
                    .font(.caption).foregroundStyle(PivotTheme.accent)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(PivotTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            let intensity = log.sets.compactMap { set in
                set.prescription.flatMap { TrainingIntensityPresentation.target($0, exercise: exercise) }
            }
            if intensity.contains(where: { $0.unit == .rir }) {
                Text(TrainingRecovery.rirHelp).font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if intensity.contains(where: { $0.unit == .rpe }) {
                Text("RPE = sforzo percepito sulla scala indicata dalla scheda.").font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if canEnterSeries, !comparable.isEmpty {
                let prior = log.sets.compactMap { comparable[$0.id] }
                Text("Ultima volta · " + previousPerformanceSummary(prior, exercise: exercise))
                    .font(.caption).foregroundStyle(PivotTheme.blue)
            } else if !canEnterSeries, let previous {
                Text("Ultima volta · " + previousPerformanceSummary(previous.sets.filter(\.done), exercise: previous.exercise))
                    .font(.caption).foregroundStyle(PivotTheme.blue)
            }
            if !hasCompletedSets {
                DisclosureGroup("Impostazioni esercizio") {
                    Toggle("Isometria · registra secondi", isOn: Binding(get: { session.exercises[index].exercise.usesDuration }, set: { session.exercises[index].exercise.isometric = $0 }))
                    if !session.exercises[index].exercise.usesDuration && exercise.separateSides != true {
                        Toggle("Solo corpo libero", isOn: Binding(
                            get: { session.exercises[index].exercise.bodyweightOnly == true },
                            set: { session.exercises[index].exercise.bodyweightOnly = $0 ? true : nil }))
                    }
                    if session.exercises[index].exercise.usesDuration {
                        Toggle("Durata separata per lato", isOn: Binding(get: { session.exercises[index].exercise.separateSides == true }, set: { session.exercises[index].exercise.separateSides = $0 }))
                        Toggle("Zavorra", isOn: Binding(get: { session.exercises[index].exercise.weightedHold == true }, set: { session.exercises[index].exercise.weightedHold = $0 }))
                    }
                }
                .font(.caption.weight(.semibold))
            }
            if exercise.usesDuration {
                Text("Inserisci la durata effettiva. 0 secondi = serie non svolta; per due lati, 0 su entrambi. I secondi non diventano kg né Reps.").font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if session.exercises[index].skipped == true || session.exercises[index].sets.contains(where: { $0.skipped == true }) {
                Label(session.exercises[index].skipped == true ? "Esercizio non svolto" : "Serie non svolte", systemImage: "forward.end.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(PivotTheme.amber)
                if let reason = session.exercises[index].skipReason { Text(reason).font(.caption).foregroundStyle(PivotTheme.muted) }
            }
            workoutSetColumnHeadings(exercise, showsLoad: log.sets.contains { $0.showsStandardLoadField(exercise) })
            VStack(spacing: 6) {
                ForEach(session.exercises[index].sets) { set in
                    if let setIndex = session.exercises[index].sets.firstIndex(where: { $0.id == set.id }) {
                        if let round = TrainingRound.containing(set, in: log) {
                            if round.components.first?.id == set.id {
                                heavySlowRound(round, exerciseIndex: index, exercise: exercise, comparable: comparable)
                            }
                        } else {
                            workoutSetRow(exerciseIndex: index, setIndex: setIndex, exercise: exercise,
                                          target: canEnterSeries ? TrainingSetEntry.target(for: setIndex, in: log) : nil,
                                          previous: comparable[set.id], isActive: activeSetID == set.id)
                        }
                    }
                }
            }
            .disabled(session.exercises[index].skipped == true)
            Menu {
                Button("W · Warm-up") { addWarmup(exerciseIndex: index) }
                    .accessibilityIdentifier("add-warmup-\(exercise.id)")
                Button("Aggiungi serie normale") { addWorkingSet(exerciseIndex: index) }
                    .accessibilityIdentifier("add-working-\(exercise.id)")
                if log.sets.contains(where: { TrainingRound.containing($0, in: log) != nil }) {
                    Button("Aggiungi round completo") { addWorkingSet(exerciseIndex: index, asRound: true) }
                        .accessibilityIdentifier("add-complete-round-\(exercise.id)")
                }
            } label: {
                Label("Aggiungi serie", systemImage: "plus").font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityIdentifier("add-set-\(exercise.id)")
            .disabled(!hasStarted || store.locked || session.exercises[index].skipped == true || session.exercises[index].sets.count >= 60)
            if let tip = TrainingPersonalLibrary.tip(for: exercise, in: library, values: tips), !tip.isEmpty {
                Label(tip, systemImage: "pin.fill").font(.caption).foregroundStyle(PivotTheme.blue)
            }
            DisclosureGroup("Note e promemoria") {
                TextField("Note di questa sessione…", text: $session.exercises[index].notes, axis: .vertical).lineLimit(2...5)
                TextField("Promemoria per le prossime volte…", text: Binding(
                    get: { TrainingPersonalLibrary.tip(for: exercise, in: library, values: tips) ?? "" },
                    set: { tips[exercise.canonicalID] = $0 }
                ), axis: .vertical).lineLimit(2...5)
                    .padding(12).background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                Text("Le note descrivono questa sessione. I promemoria restano salvati per i prossimi allenamenti.").font(.caption).foregroundStyle(PivotTheme.muted)
            }.font(.caption.weight(.semibold))
        }
    }
    private func previousPerformanceSummary(_ sets: [TrainingSet], exercise: TrainingExercise) -> String {
        let details = sets.prefix(4).map { TrainingReports.performance($0, exercise: exercise) }.joined(separator: " · ")
        return sets.count > 4 ? details + " · +\(sets.count - 4) serie" : details
    }
    private func heavySlowRound(_ round: TrainingRound, exerciseIndex: Int, exercise: TrainingExercise,
                                comparable: [UUID: TrainingSet]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Heavy + Slow Drop · Round \(round.number)").font(.headline)
                Spacer()
                Menu {
                    if exercise.separateSides == true {
                        Button("Aggiungi Slow Drop SX") { addSlowDrop(round, side: .left, exerciseIndex: exerciseIndex) }
                        Button("Aggiungi Slow Drop DX") { addSlowDrop(round, side: .right, exerciseIndex: exerciseIndex) }
                    } else { Button("Aggiungi Slow Drop") { addSlowDrop(round, side: nil, exerciseIndex: exerciseIndex) } }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                }.accessibilityLabel("Opzioni round")
                    .disabled(!hasStarted || session.isSuspended || store.locked || round.components.contains(where: \.isResolved))
            }
            ForEach(Array(round.components.enumerated()), id: \.element.id) { position, component in
                let prior = position == 0 ? nil : round.components[position - 1]
                let isDrop = component.resolvedKind == .dropSet
                let beginsSection = prior == nil || (prior?.resolvedKind == .dropSet) != isDrop
                let label = TrainingIntensityPresentation.workoutTarget(component, exercise: exercise)
                if beginsSection {
                    Text(isDrop ? "SLOW DROP" : "HEAVY").font(.caption.bold())
                }
                if let label, beginsSection || prior.flatMap({ TrainingIntensityPresentation.workoutTarget($0, exercise: exercise) }) != label {
                    Text("Previsto · \(label)").font(.caption).foregroundStyle(PivotTheme.muted)
                }
                if let si = session.exercises[exerciseIndex].sets.firstIndex(where: { $0.id == component.id }) {
                    workoutSetRow(exerciseIndex: exerciseIndex, setIndex: si, exercise: exercise,
                        target: nil, previous: comparable[component.id], isActive: false, roundComponent: true)
                }
            }
            Button {
                let result = TrainingRound.complete(in: &session, exerciseIndex: exerciseIndex,
                    setID: round.components[0].id, library: store.data.training)
                guard result != .invalid else { message = "Completa carichi e reps di tutte le componenti prima di confermare il round."; return }
                WorkoutRuntime.focusedSet[session.id] = nil; controlsFocusID = nil; revealedSetID = nil; save()
            } label: { Label(round.completed ? "Riapri round" : "COMPLETA ROUND", systemImage: round.completed ? "checkmark.circle.fill" : "checkmark.circle") }
                .buttonStyle(PivotPrimaryButton()).disabled(!hasStarted || store.locked || session.end != nil || session.isSuspended)
                .accessibilityIdentifier("round-done-\(exercise.id)-\(round.number)")
            Text("Recupero a fine round: " + TrainingEffortTiming.clock(TrainingRecovery.roundSeconds(round.components, exercise: exercise)))
                .font(.caption)
        }.padding(10).background(PivotTheme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }
    private func addSlowDrop(_ round: TrainingRound, side: TrainingSide?, exerciseIndex: Int) {
        do {
            try TrainingSessionAdjustments.addDrop(to: round.components[0].id, side: side, in: &session.exercises[exerciseIndex])
            sessionStructureChanged(); save()
        } catch { message = "Drop non aggiunto: il round è già registrato o non contiene un Heavy del lato scelto." }
    }
    private func workoutSetColumnHeadings(_ exercise: TrainingExercise, showsLoad: Bool) -> some View {
        HStack(spacing: 6) {
            Text("SET").frame(width: 40)
            if showsLoad {
                Text("KG").frame(maxWidth: .infinity)
            }
            if exercise.usesDuration && exercise.separateSides == true {
                Text("SX · S").frame(maxWidth: .infinity)
                Text("DX · S").frame(maxWidth: .infinity)
            } else {
                Text(exercise.usesDuration ? "SECONDI" : "REPS").frame(maxWidth: .infinity)
            }
            Image(systemName: "checkmark").frame(width: 44)
            Color.clear.frame(width: 28, height: 1)
        }
        .font(.caption2.weight(.semibold)).foregroundStyle(PivotTheme.muted)
        .padding(.horizontal, 6).accessibilityHidden(true)
    }
    private func workoutSetRow(exerciseIndex: Int, setIndex: Int, exercise: TrainingExercise,
                               target: TrainingSetEntry.Target?, previous: TrainingSet?, isActive: Bool, roundComponent: Bool = false) -> some View {
        let set = session.exercises[exerciseIndex].sets[setIndex]
        let canRemove = canRemoveSet(exerciseIndex: exerciseIndex, setIndex: setIndex)
        let isRevealed = revealedSetID == set.id
        let record = (store.data.training?.achievements ?? []).last {
            $0.kind == .personalRecord && $0.sessionID == session.id && $0.setID == set.id
                && TrainingRecords.isCurrent($0, library: store.data.training ?? .init())
        }
        let isRecord = record != nil
        return ZStack(alignment: .trailing) {
            if canRemove && isRevealed {
                Button(role: .destructive) {
                    withAnimation(.easeOut(duration: 0.18)) { revealedSetID = nil }
                    removeSet(exerciseIndex: exerciseIndex, setIndex: setIndex)
                } label: {
                    Image(systemName: "trash.fill").foregroundStyle(.white)
                        .frame(width: 72).frame(maxHeight: .infinity)
                }
                .buttonStyle(.plain).contentShape(Rectangle())
                .background(Color.red).zIndex(1).accessibilityLabel("Elimina serie aggiunta")
                .accessibilityIdentifier("delete-set-\(exercise.id)-\(setIndex)")
            }
            VStack(alignment: .leading, spacing: 5) {
                if set.reassignedResultID != nil && !set.isResolved {
                    Text("Risultato spostato · prescrizione invariata")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                        .accessibilityIdentifier("set-reassignment-source-\(exercise.id)-\(setIndex)")
                }
                if set.reassignment != nil && set.done {
                    Text("Risultato riassegnato · " + TrainingReports.performance(set, exercise: exercise))
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                        .accessibilityIdentifier("set-reassignment-result-\(exercise.id)-\(setIndex)")
                }
                if target != nil, let label = TrainingIntensityPresentation.workoutTarget(set, exercise: exercise) {
                    Text("Previsto · \(label)")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                        .accessibilityIdentifier("set-target-\(exercise.id)-\(setIndex)")
                }
                if let prescribedTempo = set.prescription?.tempo, prescribedTempo != exercise.tempo {
                    Text("Tempo della serie · " + prescribedTempo.label)
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                }
                if let instruction = set.prescription?.note, !instruction.isEmpty {
                    Text(instruction).font(.caption).foregroundStyle(PivotTheme.muted)
                }
                if set.prescription?.attemptRole != nil || set.usesPairedRepEntry(exercise) {
                    TrainingProgramSetEntry(set: $session.exercises[exerciseIndex].sets[setIndex], exercise: exercise, showsEffort: false)
                        .disabled(!hasStarted || store.locked || store.isRestoring || set.isResolved || historicalEdit)
                }
                if setIndex == 0, let rule = exercise.progressionRule {
                    let log = session.exercises[exerciseIndex]
                    if let suggestion = rule.suggestion(for: log) {
                        Text(suggestion).font(.caption).foregroundStyle(PivotTheme.blue)
                    } else if rule.requiresEffortConfirmation(for: log) {
                        Text("Hai raggiunto le ripetizioni. Prima di aumentare il carico, conferma quante ripetizioni avevi ancora in riserva.")
                            .font(.caption).foregroundStyle(PivotTheme.muted)
                    }
                }
                setFields(exerciseIndex: exerciseIndex, setIndex: setIndex, exercise: exercise, set: set, showsCompletion: !roundComponent)
                if isActive && !store.locked && !finishing {
                    quickSetEntry(exerciseIndex: exerciseIndex, setIndex: setIndex, target: target, previous: previous)
                }
                if let record {
                    recordDetails(record, set: set, exercise: exercise)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(isRecord ? PivotTheme.amber.opacity(0.15) : set.done ? Color.green.opacity(0.07) : PivotTheme.raised)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 22).onEnded { value in
                guard canRemove, abs(value.translation.width) > abs(value.translation.height) else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    revealedSetID = value.translation.width < -35 ? set.id : nil
                }
            })
            // Move the hit region together with the row, leaving Delete tappable.
            .offset(x: isRevealed ? -72 : 0)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .id(set.id).accessibilityElement(children: .contain)
        .accessibilityIdentifier("set-row-\(exercise.id)-\(setIndex)")
        .accessibilityValue(isRecord ? "Record personale" : "")
    }
    private func setFields(exerciseIndex: Int, setIndex: Int, exercise: TrainingExercise, set: TrainingSet, showsCompletion: Bool = true) -> some View {
        HStack(spacing: 6) {
            setTypeMenu(exerciseIndex: exerciseIndex, setIndex: setIndex)
                .frame(width: 40).disabled(set.prescription != nil)
            if set.showsStandardLoadField(exercise) {
                DecimalField(title: exercise.usesDuration ? "Zavorra" : "Carico", unit: "kg",
                             value: weightBinding(exerciseIndex: exerciseIndex, setIndex: setIndex),
                             identifier: "weight-\(exercise.id)-\(setIndex)", compact: true)
                    .frame(maxWidth: .infinity)
            }
            if exercise.usesDuration {
                if exercise.separateSides == true {
                    IntegerField(title: "Sinistra · s", value: $session.exercises[exerciseIndex].sets[setIndex].leftSeconds,
                                 identifier: "left-\(exercise.id)-\(setIndex)", compact: true).frame(maxWidth: .infinity)
                    IntegerField(title: "Destra · s", value: $session.exercises[exerciseIndex].sets[setIndex].rightSeconds,
                                 identifier: "right-\(exercise.id)-\(setIndex)", compact: true).frame(maxWidth: .infinity)
                } else {
                    IntegerField(title: "Durata · s", value: $session.exercises[exerciseIndex].sets[setIndex].durationSeconds,
                                 identifier: "seconds-\(exercise.id)-\(setIndex)", compact: true).frame(maxWidth: .infinity)
                }
            } else if !set.usesPairedRepEntry(exercise) {
                IntegerField(title: "Reps", value: $session.exercises[exerciseIndex].sets[setIndex].reps,
                             identifier: "reps-\(exercise.id)-\(setIndex)", compact: true).frame(maxWidth: .infinity)
            }
            if showsCompletion { Button {
                toggleSetCompletion(exerciseIndex: exerciseIndex, setIndex: setIndex, exercise: exercise)
            } label: {
                Image(systemName: set.skipped == true ? "forward.end.fill" : "checkmark")
                    .font(.body.weight(.bold))
                    .foregroundStyle(set.done ? Color.white : PivotTheme.muted)
                    .frame(width: 44, height: 48)
                    .background(set.done ? Color.green.opacity(0.75) : PivotTheme.background,
                                in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain).disabled(!hasStarted || store.locked)
            .accessibilityLabel(set.skipped == true ? "Riapri serie \(setIndex + 1) non svolta" : set.done ? "Serie \(setIndex + 1) fatta" : "Conferma serie \(setIndex + 1)")
            .accessibilityValue(set.skipped == true ? "Non svolta" : set.done ? "Fatta" : "Da fare")
            .accessibilityIdentifier("set-done-\(exercise.id)-\(setIndex)") }
            Button {
                setOptionsError = nil
                setOptions = WorkoutSetOptionsTarget(id: set.id)
            } label: {
                Image(systemName: "ellipsis").font(.subheadline.bold())
                    .frame(width: 28, height: 48).foregroundStyle(PivotTheme.muted)
            }
            .buttonStyle(.plain).accessibilityLabel("Opzioni serie \(setIndex + 1)")
            .accessibilityIdentifier("set-options-\(exercise.id)-\(setIndex)")
        }
    }
    @ViewBuilder private func quickSetEntry(exerciseIndex: Int, setIndex: Int,
                                            target: TrainingSetEntry.Target?, previous: TrainingSet?) -> some View {
        if let previous {
            Button("Usa ultima volta") {
                TrainingSetEntry.usePrevious(previous, at: setIndex, in: &session.exercises[exerciseIndex])
            }
            .buttonStyle(.borderless).font(.subheadline).frame(minHeight: 44)
            .accessibilityIdentifier("set-use-previous-\(exerciseIndex)-\(setIndex)")
        }
        if let choices = target?.quickReps, !choices.isEmpty {
            HStack(spacing: 4) {
                ForEach(choices, id: \.self) { count in
                    Button {
                        session.exercises[exerciseIndex].sets[setIndex].reps = count
                    } label: {
                        Text("\(count)").font(.subheadline.monospacedDigit()).frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(count) ripetizioni")
                    .accessibilityAddTraits(session.exercises[exerciseIndex].sets[setIndex].reps == count ? .isSelected : [])
                    .accessibilityIdentifier("set-quick-reps-\(count)")
                }
            }
        }
    }
    @ViewBuilder private func recordDetails(_ record: TrainingAchievement, set: TrainingSet, exercise: TrainingExercise) -> some View {
        Button {
            expandedRecordSetID = expandedRecordSetID == set.id ? nil : set.id
        } label: {
            Label("Record personale", systemImage: "chart.line.uptrend.xyaxis")
                .font(.caption.weight(.semibold)).frame(minHeight: 44)
        }
        .buttonStyle(.plain).foregroundStyle(PivotTheme.amber)
        .accessibilityValue(expandedRecordSetID == set.id ? "Dettaglio aperto" : "Dettaglio chiuso")
        .accessibilityIdentifier("set-record-\(set.id.uuidString)")
        if expandedRecordSetID == set.id {
            Text("Massimale stimato · \(StrengthRankPresentation.kg(record.value))").font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("set-record-estimate")
            if let previous = record.previousValue {
                Text("Precedente · \(StrengthRankPresentation.kg(previous)) · +\(StrengthRankPresentation.kg(record.value - previous))")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
                    .accessibilityIdentifier("set-record-comparison")
            }
            Text("Serie svolta · \(TrainingReports.performance(set, exercise: exercise))")
                .font(.caption).foregroundStyle(PivotTheme.muted)
        }
    }
    private func toggleSetCompletion(exerciseIndex: Int, setIndex: Int, exercise: TrainingExercise, recordedLate: Bool = false) {
        guard !session.isSuspended else { message = "Riprendi l’allenamento prima di registrare una serie."; return }
        if session.end != nil, !session.exercises[exerciseIndex].sets[setIndex].isResolved {
            let previous = session
            guard TrainingRetroactiveRecording.completeMissingSet(in: &session, exerciseIndex: exerciseIndex, setIndex: setIndex) else {
                message = "Completa i risultati della serie prima di salvarla nello storico."
                return
            }
            if !save() { session = previous }
            return
        }
        let outcome = TrainingCompletion.toggle(in: &session, exerciseIndex: exerciseIndex, setIndex: setIndex,
                                                timingLibrary: store.data.training, recordedLate: recordedLate)
        if outcome == .invalid {
            message = exercise.usesDuration ? "Inserisci durata e, se selezionata, zavorra prima di segnare Fatta." : "Inserisci carico e Reps prima di segnare Fatta."
            return
        }
        if outcome == .performed || outcome == .skipped {
            WorkoutRuntime.focusedSet[session.id] = nil
            controlsFocusID = nil
        }
        revealedSetID = nil
        if save(), recordedLate { setOptions = nil }
    }
    private func setLocation(_ id: UUID) -> (exercise: Int, set: Int)? {
        for exerciseIndex in session.exercises.indices {
            if let setIndex = session.exercises[exerciseIndex].sets.firstIndex(where: { $0.id == id }) {
                return (exerciseIndex, setIndex)
            }
        }
        return nil
    }
    private static func markingSetOrigins(_ original: TrainingSession) -> TrainingSession {
        var result = original
        for index in result.exercises.indices {
            result.exercises[index].sets = TrainingSetTemplate.markingOrigins(result.exercises[index].sets,
                                                                            prescribedWorkingSets: result.exercises[index].exercise.sets)
        }
        return result
    }
    private func setOptionsSheet(exerciseIndex: Int, setIndex: Int) -> some View {
        let exercise = session.exercises[exerciseIndex].exercise
        let set = session.exercises[exerciseIndex].sets[setIndex]
        return NavigationStack {
            Form {
                if let setOptionsError {
                    Text(setOptionsError).foregroundStyle(PivotTheme.amber)
                }
                Section("Tipo e intensità") {
                    setTypeMenu(exerciseIndex: exerciseIndex, setIndex: setIndex, expanded: true).disabled(set.prescription != nil)
                    if exercise.separateSides == true, TrainingRound.containing(set, in: session.exercises[exerciseIndex]) != nil {
                        Picker("Lato eseguito", selection: Binding(get: { session.exercises[exerciseIndex].sets[setIndex].actualSide }, set: { side in
                            var current = session.exercises[exerciseIndex].sets[setIndex]
                            current.actualSide = side
                            if current.performedSide == .left { current.rightLoadKg = nil; current.rightReps = nil }
                            if current.performedSide == .right { current.leftLoadKg = nil; current.leftReps = nil }
                            session.exercises[exerciseIndex].sets[setIndex] = current
                            sessionStructureChanged()
                        })) {
                            Text("Come prescritto").tag(TrainingExecutionSide?.none)
                            Text("Sinistra").tag(TrainingExecutionSide?.some(.left))
                            Text("Destra").tag(TrainingExecutionSide?.some(.right))
                            Text("Entrambi").tag(TrainingExecutionSide?.some(.both))
                        }.disabled(!hasStarted || session.isSuspended || set.isResolved || store.locked)
                    }
                    Toggle("Failure · cedimento", isOn: Binding(get: {
                        session.exercises[exerciseIndex].sets[setIndex].reachesFailure
                    }, set: { session.exercises[exerciseIndex].sets[setIndex].toFailure = $0 }))
                    if session.exercises[exerciseIndex].sets[setIndex].resolvedKind == .superset {
                        TextField("Gruppo Superset (es. A)", text: supersetBinding(exerciseIndex: exerciseIndex, setIndex: setIndex))
                            .textInputAutocapitalization(.characters)
                    }
                }
                Section("Sforzo effettivo · opzionale") {
                    TrainingProgramSetEntry(set: $session.exercises[exerciseIndex].sets[setIndex], exercise: exercise,
                                            showsExecution: historicalEdit && !set.isResolved)
                        .disabled(!hasStarted || store.locked || store.isRestoring)
                }
                Section("Recupero · \(TrainingRecovery.normal(set, exercise: exercise)) s") {
                    IntegerField(title: "Secondi · 0 = nessuna pausa",
                                 value: $session.exercises[exerciseIndex].sets[setIndex].restSeconds,
                                 identifier: "rest-\(exercise.id)-\(setIndex)")
                    Button("Usa il recupero della scheda") {
                        session.exercises[exerciseIndex].sets[setIndex].restSeconds = nil
                    }
                    Text(set.prescription?.sequenceGroupID == nil ? "Il timer parte quando segni la serie fatta. Questo valore resta salvato per la prossima volta." : "Il recupero principale parte soltanto dopo l’intero round heavy + drop, seguendo l’ordine prescritto.")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                }
                Section("Nota della serie") {
                    TextField("Aggiungi una nota", text: Binding(
                        get: { session.exercises[exerciseIndex].sets[setIndex].note ?? "" },
                        set: { session.exercises[exerciseIndex].sets[setIndex].note = TrainingSetEntry.note($0) }
                    ), axis: .vertical)
                    .lineLimit(2...4)
                    .accessibilityIdentifier("set-note-editor")
                    .disabled(!hasStarted || store.locked || store.isRestoring)
                }
                if hasStarted && session.end == nil && !exercise.usesDuration && !set.isResolved
                    && session.exercises[exerciseIndex].skipped != true && !store.locked && !store.isRestoring {
                    Section {
                        NavigationLink {
                            WorkoutVoiceGuideView(exercise: exercise.name, setNumber: setIndex + 1, suggestedReps: set.reps)
                        } label: {
                            Label("Guida vocale", systemImage: "speaker.wave.2")
                        }
                        .accessibilityIdentifier("workout-voice-guide")
                        if let movement = WorkoutCameraExercise.matching(exercise) {
                            NavigationLink {
                                WorkoutCameraView(movement: movement, set: set, exercise: exercise) { result, expected, original in
                                    applyCameraResult(result, expected: expected, exercise: original)
                                }
                            } label: {
                                Label("Conta \(movement.title) con fotocamera", systemImage: "camera")
                            }
                            .accessibilityIdentifier("workout-camera")
                        }
                    }
                }
                if set.retroactiveRecordedAt != nil || set.recordedLate == true || (hasStarted && session.end == nil && !set.isResolved
                    && !store.locked && !store.isRestoring && session.exercises[exerciseIndex].skipped != true
                    && TrainingRound.containing(set, in: session.exercises[exerciseIndex]) == nil) {
                    Section("Registrazione") {
                        if let entry = set.retroactiveRecordedAt {
                            Text("Aggiunta allo storico il \(PivotDate.shortDate(entry)) · senza tempo della serie")
                                .accessibilityIdentifier("set-retroactive-recorded")
                        } else if set.recordedLate == true {
                            Text("Registrata in ritardo · esclusa dalle stime dei tempi")
                                .accessibilityIdentifier("set-late-recorded")
                        } else {
                            Button("Segna fatta in ritardo") {
                                toggleSetCompletion(exerciseIndex: exerciseIndex, setIndex: setIndex,
                                                    exercise: exercise, recordedLate: true)
                            }
                            .accessibilityIdentifier("set-record-late")
                            .disabled(!set.canComplete(exercise))
                            Text("Salva la prestazione e l’ora del tocco, senza usare l’intervallo per le stime.")
                                .font(.caption).foregroundStyle(PivotTheme.muted)
                        }
                    }
                }
                if hasStarted && set.done && set.skipped != true {
                    Section("Correggi registrazione") {
                        Button("Sposta in un altro esercizio") {
                            Task { await beginSetReassignment(set.id, sourceID: exercise.id) }
                        }
                        .disabled(store.locked || store.isRestoring || savingSetOptions)
                        .accessibilityIdentifier("set-reassignment-open")
                    }
                }
                Section("Schermata di blocco") {
                    Button("Usa questa serie nei controlli") {
                        guard save() else { return }
                        WorkoutRuntime.focusedSet[session.id] = set.id
                        Task { await WorkoutRuntime.update(session, start: true) }
                        setOptions = nil
                    }
                    .disabled(!hasStarted || session.end != nil || set.isResolved || session.exercises[exerciseIndex].skipped == true)
                }
                Section {
                    Text(set.isAdditional == true ? "Serie aggiunta: puoi eliminarla con uno swipe a sinistra finché non è fatta." : "Serie prevista dalla scheda: resta obbligatoria e non può essere eliminata.")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                }
            }
            .navigationTitle("Serie \(setIndex + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(savingSetOptions)
            .interactiveDismissDisabled(savingSetOptions)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fine") { Task { await finishSetOptions(set.id) } }.disabled(savingSetOptions)
                }
            }
            .pivotForm()
        }
        .presentationDetents([.medium, .large])
    }
    @MainActor private func beginSetReassignment(_ setID: UUID, sourceID: String) async {
        guard hasStarted, setOptions?.id == setID, !savingSetOptions, !store.locked, !store.isRestoring else { return }
        savingSetOptions = true
        setOptionsError = nil
        defer { savingSetOptions = false }
        let stored = store.data.training?.sessions.first { $0.id == session.id }
        if stored != session && !save() {
            setOptionsError = message ?? "Salva le modifiche della serie prima di spostarla."
            return
        }
        guard await store.flushWorkoutChanges() else {
            setOptionsError = "Le modifiche non sono ancora su disco. Riprova il salvataggio prima di spostare la serie."
            return
        }
        guard setOptions?.id == setID else { return }
        pendingReassignment = .init(id: setID, sourceID: sourceID)
        setOptions = nil
    }

    private func reassignmentSheet(_ target: WorkoutReassignmentTarget) -> some View {
        TrainingSetReassignmentSheet(sessionID: session.id, sourceID: target.sourceID, setID: target.id) { saved in
            let refreshed = Self.markingSetOrigins(saved)
            if session.exercises != refreshed.exercises { reassignmentRefresh = refreshed.exercises }
            session = refreshed
        }
    }

    private func presentPendingReassignment() {
        guard let target = pendingReassignment else { return }
        pendingReassignment = nil
        reassignment = target
    }

    @MainActor private func finishSetOptions(_ setID: UUID) async {
        guard setOptions?.id == setID, !savingSetOptions else { return }
        guard hasStarted else { setOptions = nil; return }
        savingSetOptions = true
        setOptionsError = nil
        defer { savingSetOptions = false }
        guard save() else {
            setOptionsError = message ?? "Le modifiche non sono state salvate."
            return
        }
        guard await store.flushWorkoutChanges() else {
            setOptionsError = "Il salvataggio va riprovato. Tieni Pivot aperto."
            return
        }
        if setOptions?.id == setID { setOptions = nil }
    }
    private func applyCameraResult(_ result: WorkoutCameraResult, expected: TrainingSet,
                                   exercise: TrainingExercise) -> Bool {
        let setID = expected.id
        guard hasStarted, !removed, !finishing, !store.locked, !store.isRestoring,
              session.end == nil, setOptions?.id == setID, let index = setLocation(setID) else { return false }
        let log = session.exercises[index.exercise]
        guard log.skipped != true, !log.sets[index.set].isResolved, !log.exercise.usesDuration,
              log.exercise == exercise else { return false }
        return result.apply(to: &session.exercises[index.exercise].sets[index.set], expected: expected)
    }
    private func setTypeMenu(exerciseIndex: Int, setIndex: Int, expanded: Bool = false) -> some View {
        let set = session.exercises[exerciseIndex].sets[setIndex]
        let current = WorkoutSetAppearance(set)
        let workingNumber = session.exercises[exerciseIndex].sets[..<setIndex].filter { $0.resolvedKind == .working }.count + 1
        let badge = current == .working ? String(workingNumber) : current.badge
        return Menu {
            ForEach(WorkoutSetAppearance.allCases.filter { $0 != .failure && $0 != .testAttempt }) { appearance in
                Button {
                    applySetAppearance(appearance, exerciseIndex: exerciseIndex, setIndex: setIndex)
                } label: {
                    HStack {
                        Text("\(appearance.badge) · \(appearance.name)")
                        if appearance == current { Image(systemName: "checkmark") }
                    }
                }
            }
            Divider()
            Button {
                applySetAppearance(.failure, exerciseIndex: exerciseIndex, setIndex: setIndex)
            } label: {
                if set.reachesFailure { Label("F · Failure", systemImage: "checkmark") }
                else { Text("F · Failure") }
            }
        } label: {
            HStack(spacing: 8) {
                Text(badge)
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(current.color)
                    .frame(width: 40, height: 48)
                    .background(current.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                if expanded {
                    Text(set.resolvedKind.label + (set.reachesFailure ? " · Failure" : ""))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(PivotTheme.muted)
                }
            }
        }
        .accessibilityLabel("Serie \(setIndex + 1), \(set.resolvedKind.label)\(set.reachesFailure ? ", Failure" : ""), cambia tipo")
        .accessibilityIdentifier("set-type-\(exerciseIndex)-\(setIndex)")
    }
    private func reorderExercise(at index: Int, to destination: Int) {
        guard hasStarted, session.end == nil, !store.locked, !store.isRestoring,
              session.exercises.indices.contains(index), session.exercises.indices.contains(destination) else { return }
        let previous = session
        session.exercises.swapAt(index, destination)
        sessionStructureChanged()
        if !save() {
            session = previous
            message = store.error ?? "Ordine non salvato. Nessuna serie è stata modificata."
        }
    }

    private func changeExercise(_ exercise: TrainingExercise) {
        let updatePlan = applyToPlan && session.programID == nil
        if replacementID == nil, session.exercises.contains(where: { $0.id == exercise.id }) {
            message = "L’esercizio è già nella seduta. Aggiungi una serie dal suo menu."
            return
        }
        do {
            var updated = session
            var library = store.data.training ?? TrainingLibrary()
            updated = TrainingEdits.preservingCatalogChoices(in: updated, library: library)
            if let id = replacementID { try TrainingEdits.replace(in: &updated, exerciseID: id, with: exercise, library: library) }
            else { try TrainingEdits.add(to: &updated, exercise: exercise, library: library) }
            if updatePlan {
                guard let plan = library.plans.first(where: { $0.id == session.planID }),
                      let day = plan.payload.days.firstIndex(where: { day in session.dayID.map { $0 == day.id } ?? (day.name == session.dayName) }) else { throw TrainingError.invalidPlan }
                var payload = plan.payload
                if let id = replacementID, let index = payload.days[day].exercises.firstIndex(where: { $0.id == id }) { payload.days[day].exercises[index] = exercise }
                else if !payload.days[day].exercises.contains(where: { $0.id == exercise.id }) { payload.days[day].exercises.append(exercise) }
                try TrainingEdits.revise(planID: plan.id, payload: payload, note: "Cambio scelto durante l'allenamento", library: &library)
            }
            updated.updatedAt = Date()
            if let index = library.sessions.firstIndex(where: { $0.id == updated.id }) { library.sessions[index] = updated }
            else { library.sessions.append(updated) }
            try library.validate()
            guard store.change({ $0.training = library }) else {
                message = store.error ?? "Non riesco a salvare la modifica. La seduta precedente è intatta."
                return
            }
            session = updated
            message = updatePlan ? "Esercizio e scheda aggiornati. Storico conservato." : "Esercizio aggiornato solo in questo allenamento."
        } catch { message = "Cambio non applicato: controlla dati, limiti della seduta e serie già registrate. La seduta precedente è intatta." }
    }
    private func applySetAppearance(_ appearance: WorkoutSetAppearance, exerciseIndex: Int, setIndex: Int) {
        guard session.exercises.indices.contains(exerciseIndex),
              session.exercises[exerciseIndex].sets.indices.contains(setIndex) else { return }
        if appearance == .failure {
            session.exercises[exerciseIndex].sets[setIndex].toFailure = !session.exercises[exerciseIndex].sets[setIndex].reachesFailure
        } else {
            let kind: TrainingSetKind
            switch appearance {
            case .warmup: kind = .warmup
            case .working: kind = .working
            case .backoff: kind = .backoff
            case .superset: kind = .superset
            case .dropSet: kind = .dropSet
            case .testAttempt: return
            case .failure: return
            }
            session.exercises[exerciseIndex].sets[setIndex].kind = kind
            if kind == .working { session.exercises[exerciseIndex].sets[setIndex].toFailure = false }
            if kind != .superset { session.exercises[exerciseIndex].sets[setIndex].supersetGroup = nil }
            if kind != .warmup { session.exercises[exerciseIndex].sets[setIndex].loadFraction = nil }
            else { TrainingSetTemplate.rememberWarmupFractions(in: &session.exercises[exerciseIndex].sets) }
        }
        save()
    }
    private func supersetBinding(exerciseIndex: Int, setIndex: Int) -> Binding<String> {
        Binding(get: { session.exercises[exerciseIndex].sets[setIndex].supersetGroup ?? "" }, set: {
            session.exercises[exerciseIndex].sets[setIndex].supersetGroup = String($0.prefix(20))
        })
    }
    private func weightBinding(exerciseIndex: Int, setIndex: Int) -> Binding<Double?> {
        Binding(get: { session.exercises[exerciseIndex].sets[setIndex].kg }, set: { value in
            let kind = session.exercises[exerciseIndex].sets[setIndex].resolvedKind
            session.exercises[exerciseIndex].sets[setIndex].kg = value
            if session.exercises[exerciseIndex].exercise.weightedHold == true {
                session.exercises[exerciseIndex].sets[setIndex].externalLoadKg = value
            }
            if kind == .warmup {
                TrainingSetTemplate.rememberWarmupFractions(in: &session.exercises[exerciseIndex].sets)
            } else if [.working, .superset].contains(kind) {
                let target = TrainingSetTemplate.workingLoad(session.exercises[exerciseIndex].sets)
                let missingFractions = session.exercises[exerciseIndex].sets.contains { $0.resolvedKind == .warmup && $0.kg != nil && $0.loadFraction == nil }
                if missingFractions { TrainingSetTemplate.rememberWarmupFractions(in: &session.exercises[exerciseIndex].sets) }
                TrainingSetTemplate.rescaleWarmups(in: &session.exercises[exerciseIndex].sets, workingLoad: target)
            }
        })
    }
    private func addWarmup(exerciseIndex: Int) {
        var sets = session.exercises[exerciseIndex].sets
        let warmupCount = sets.filter { $0.resolvedKind == .warmup }.count
        let fractions = [0.5, 0.7, 0.85]
        var set = TrainingSet(number: 1, kind: .warmup, loadFraction: fractions[min(warmupCount, fractions.count - 1)], isAdditional: true)
        var candidate = [set]
        TrainingSetTemplate.rescaleWarmups(in: &candidate, workingLoad: TrainingSetTemplate.workingLoad(sets))
        set.kg = candidate[0].kg
        let insertion = sets.firstIndex { $0.resolvedKind != .warmup } ?? sets.endIndex
        sets.insert(set, at: insertion)
        session.exercises[exerciseIndex].sets = TrainingSetTemplate.renumbered(sets)
        sessionStructureChanged(); save()
    }
    private func addWorkingSet(exerciseIndex: Int, asRound: Bool = false) {
        let previous = session
        let maxes = session.trainingMaxSnapshot ?? [:], increment = session.loadIncrementKg ?? 2.5
        do {
            if asRound { try TrainingSessionAdjustments.addRound(in: &session.exercises[exerciseIndex], maxes: maxes, increment: increment) }
            else { try TrainingSessionAdjustments.addWorking(in: &session.exercises[exerciseIndex], maxes: maxes, increment: increment) }
            sessionStructureChanged()
            if !save() {
                session = previous
                message = store.error ?? "Aggiunta non salvata. La seduta precedente è intatta."
            }
        } catch { message = "Aggiunta non riuscita: controlla la struttura e il limite delle serie." }
    }
    private func removeSet(exerciseIndex: Int, setIndex: Int) {
        guard canRemoveSet(exerciseIndex: exerciseIndex, setIndex: setIndex) else { return }
        do { try TrainingSessionAdjustments.remove(at: setIndex, in: &session.exercises[exerciseIndex]) }
        catch { message = "Questa componente non può essere rimossa: il round o la serie sono già registrati."; return }
        sessionStructureChanged(); save()
    }
    private func sessionStructureChanged() {
        controlsFocusID = nil; WorkoutRuntime.focusedSet[session.id] = nil
        session.effortWindow = nil
        if hasStarted {
            TrainingEffortTiming.prepare(in: &session, library: store.data.training, now: Date())
            session.effortWindow?.eligibleForLearning = false
        }
    }
    private func canRemoveSet(exerciseIndex: Int, setIndex: Int) -> Bool {
        guard session.exercises.indices.contains(exerciseIndex),
              session.exercises[exerciseIndex].sets.indices.contains(setIndex) else { return false }
        let log = session.exercises[exerciseIndex]
        return hasStarted && !store.locked && !store.isRestoring && TrainingSessionAdjustments.canRemove(at: setIndex, in: log)
    }
    private var openWorkoutConflicts: [TrainingSession] {
        store.data.training?.openSessions(excluding: session.id) ?? []
    }
    private func startWorkout() {
        guard !hasStarted, !starting, !store.locked, !removed else { return }
        guard openWorkoutConflicts.isEmpty else { return }
        let current = store.data.training ?? .init()
        guard let dayID = session.dayID,
              let fresh = try? TrainingPlanSelection.makeActiveSession(planID: session.planID, dayID: dayID,
                  expectedWeekID: session.programWeekID, eventID: event?.id, library: current) else {
            message = "Il programma attivo è cambiato: torna in Palestra e riapri la giornata. Nessuna sessione avviata."; return
        }
        if session.programID != nil {
            guard fresh.trainingMaxSnapshot == session.trainingMaxSnapshot,
                  fresh.exercises.map(\.exercise) == session.exercises.map(\.exercise),
                  fresh.loadIncrementKg == session.loadIncrementKg, fresh.phase == session.phase,
                  fresh.programName == session.programName,
                  fresh.prescriptionSnapshot?.day == session.prescriptionSnapshot?.day else { message = "Prescrizioni o TM cambiati: riapri la giornata prima di iniziare."; return }
        } else if fresh.exercises.map(\.exercise) != session.exercises.map(\.exercise) {
            message = "La scheda è cambiata: riapri la giornata prima di iniziare."; return
        }
        starting = true
        let library = store.data.training ?? TrainingLibrary(), snapshot = session
        let revision = store.data.updatedAt
        startTask = Task { @MainActor in
            defer { starting = false; startTask = nil }
            let estimate = await Task.detached(priority: .userInitiated) {
                TrainingDurationForecast.planned(session: snapshot, evidence: .init(sessions: library.sessions))
            }.value
            guard !Task.isCancelled, !store.locked, !removed, !hasStarted, openWorkoutConflicts.isEmpty else { return }
            guard revision == store.data.updatedAt else { message = "Lo storico è cambiato: ripremi Inizia allenamento."; return }
            session.start = Date()
            session.sleepContext = health.workoutSleepContext(start: session.start, healthEnabled: store.data.settings.healthEnabled == true)
            session.prescriptionSnapshot = fresh.prescriptionSnapshot?.captured(at: session.start)
            session.durationPrediction = estimate.flatMap { TrainingDurationPrediction.captureForecast($0, session: session, now: session.start) }
            hasStarted = true
            if !save(startLiveActivity: true) { hasStarted = false }
            else if !(await store.flushWorkoutChanges()) {
                message = "La prescrizione è conservata in memoria, ma il salvataggio su disco non è confermato. Tieni Pivot aperto e controlla lo stato di salvataggio."
            }
        }
    }
    @discardableResult private func save(startLiveActivity: Bool = false) -> Bool {
        guard !store.locked, !finishing, !removed else { return false }
        if !hasStarted {
            return store.change { data in
                var library = data.training ?? TrainingLibrary()
                for (key, value) in tips { library.tips[key] = value }
                data.training = library
            }
        }
        if let end = session.end, end < session.start { message = "La fine deve essere successiva all'inizio."; return false }
        guard TrainingDraftValidation.canAutosave(session) else {
            message = "Completa i dati delle serie prima di salvare. L’ultima copia valida resta conservata."
            return false
        }
        session.updatedAt = Date()
        let ok = store.saveTraining(session, tips: tips, event: event, historicalEdit: historicalEdit)
        if ok {
            persisted = true
            message = "Allenamento salvato."
            let snapshot = session
            Task {
                await WorkoutRuntime.scheduleRest(snapshot)
                // Start/end field observers may save a newer copy before this
                // task runs. Never lose the one explicit request to start.
                let latest = startLiveActivity ? store.data.training?.sessions.first(where: { $0.id == snapshot.id }) ?? snapshot : snapshot
                await WorkoutRuntime.update(latest, start: startLiveActivity)
                if startLiveActivity && !WorkoutRuntime.status.isEmpty { message = WorkoutRuntime.status }
            }
        }
        return ok
    }
    @MainActor private func abandonWorkout() async {
        guard hasStarted, !store.locked, !store.isRestoring, !finishing, !removed else { return }
        guard let latest = store.data.training?.sessions.first(where: { $0.id == session.id }),
              latest.end == nil, latest.updatedAt <= session.updatedAt else {
            message = "L’allenamento è cambiato. Riaprilo prima di chiuderlo."
            return
        }
        let closed: TrainingSession
        do { closed = try TrainingFinalization.abandoned(session) }
        catch { message = error.localizedDescription; return }
        finishing = true
        defer { finishing = false }
        guard store.saveTraining(closed, tips: tips, event: nil, historicalEdit: true) else {
            message = store.error ?? "L’allenamento non è stato chiuso."
            return
        }
        session = closed
        controlsFocusID = nil
        WorkoutRuntime.focusedSet[closed.id] = nil
        await WorkoutRuntime.update(closed)
        message = await store.flushWorkoutChanges()
            ? "Allenamento chiuso. Le serie registrate sono nello storico."
            : "Chiusura non confermata su disco. Tieni Pivot aperto e riprova a salvare."
    }

    private var localReview: TrainingLocalReview? {
        TrainingLocalReview.make(session: session, history: store.data.training?.sessions ?? [])
    }

    @MainActor private func exportFromReview() async {
        guard session.end != nil, !reviewPDFBusy, !store.locked, !store.isRestoring else { return }
        reviewPDFBusy = true
        reviewPDFError = nil
        defer { reviewPDFBusy = false }
        do {
            export = try await store.trainingExportURL(session)
            if showingLocalReview { showingReviewPDF = true }
        } catch { reviewPDFError = "Non sono riuscito a preparare il PDF: " + error.localizedDescription }
    }

    private func finishAndExport() async {
        guard hasStarted, !store.locked, !finishing else { return }
        let wasOpen = session.end == nil
        let completed: TrainingSession
        do { completed = try TrainingFinalization.completed(session) }
        catch { message = error.localizedDescription; return }
        finishing = true
        defer { finishing = false }
        guard store.saveTraining(completed, tips: tips, event: event, historicalEdit: historicalEdit) else {
            message = store.error ?? "Allenamento non chiuso: controlla i dati e riprova."
            return
        }
        session = completed
        controlsFocusID = nil; WorkoutRuntime.focusedSet[session.id] = nil
        await WorkoutRuntime.update(completed)
        guard await store.flushWorkoutChanges() else {
            message = "Salvataggio su disco non riuscito. Tieni Pivot aperto e riprova: il PDF non è stato generato."
            return
        }
        let calendarResult = await syncCompletedWorkout()
        if wasOpen {
            message = "Allenamento salvato." + (calendarResult.map { " " + $0 } ?? "")
            showingLocalReview = true
            return
        }
        do {
            export = try await store.trainingExportURL(completed)
            message = "Allenamento salvato. PDF conservato in Pivot." + (calendarResult.map { " " + $0 } ?? "")
            sharing = true
        } catch {
            message = "Allenamento salvato, ma il PDF non è stato creato: \(error.localizedDescription) Premi di nuovo Salva modifiche e apri PDF." + (calendarResult.map { " " + $0 } ?? "")
        }
    }
    private func syncCompletedWorkout() async -> String? {
        guard session.end != nil, session.wasAbandoned != true, let eventID = session.calendarEventID ?? event?.id,
              let record = store.data.records[eventID] else { return nil }
        // The snapshot is replaced only after a successful EventKit write. It
        // therefore also prevents a second Save tap from rewriting stale times.
        let source = record.snapshot
        guard let timing = CalendarSynchronization.actualTiming(for: record, event: source),
              CalendarSynchronization.needsCalendarUpdate(timing, event: source) else { return nil }
        do {
            if let updated = try await calendar.applyActualTimes(for: record, event: source, data: store.data) {
                store.change { data in
                    guard var saved = data.records[eventID] else { return }
                    saved.snapshot = updated; data.records[eventID] = saved
                }
            }
            return "Orari aggiornati nel Calendario."
        } catch {
            return "Il Calendario non è stato modificato: \(error.localizedDescription)"
        }
    }
}
