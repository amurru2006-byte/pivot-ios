import Foundation
import SwiftUI
import PDFKit
import UIKit

@MainActor
final class PivotStore: ObservableObject {
    // Memory-only: a new process/day requires an initial cloud explanation.
    @Published var onlineConversationPermission = CoachConversationPermission()
    @Published private(set) var data = AppData()
    @Published var error: String?
    @Published private(set) var locked = false
    @Published private(set) var isRestoring = false
    // Main-actor interlock: restoring another database must not replace the
    // durable originals while an external Calendar write is awaiting its ack.
    @Published private(set) var calendarMutationInProgress = false
    @Published private(set) var isLoading = !PreviewMode.enabled
    @Published private(set) var isSaving = false
    @Published private(set) var saveStatus = "Dati salvati"
    let diagnostics = PerformanceDiagnostics()
    @Published private(set) var backupStatus = "Backup esterno non configurato"
    @Published private(set) var lastExternalBackup: Date?
    @Published private(set) var backupPasswordConfigured = false
    @Published private(set) var isConfiguringBackupPassword = false
    @Published private(set) var isExportingBackup = false
    @Published private(set) var isImportingCoachDocument = false
    private let directory: URL
    private let file: URL
    private let documentsDirectory: URL
    private var deletedTrainingIDs = Set<UUID>()
    #if DEBUG && targetEnvironment(simulator)
    private var reportFailureInjected = false
    #endif
    private let persistence: FilePersistence
    private lazy var writer = CoalescingWriter<AppData>(write: { [persistence, diagnostics] snapshot in
        let started = ProcessInfo.processInfo.systemUptime
        try await persistence.save(snapshot)
        diagnostics.record("Scrittura dati", seconds: ProcessInfo.processInfo.systemUptime - started)
    }, onResult: { [weak self] pending, error in
        guard let self else { return }
        self.isSaving = pending
        if let error {
            self.saveStatus = "Salvataggio da riprovare"
            self.error = "I dati aggiornati sono ancora in memoria: il salvataggio su disco non è riuscito. Tieni Pivot aperto e premi Riprova nelle Impostazioni. Dettaglio: \(error.localizedDescription)"
        } else {
            self.saveStatus = pending ? "Salvataggio in corso…" : "Dati salvati"
            if !pending { self.writeExternal(self.data) }
        }
    })
    private let backupQueue = DispatchQueue(label: "app.pivot.external-backup", qos: .utility)
    private var pendingExternalBackup: AppData?
    private var externalBackupRunning = false
    private let bookmarkKey = "pivot.externalBackupFolder.v1"
    private let lastBackupKey = "pivot.lastExternalBackup.v1"
    private var backgroundSaveID: UIBackgroundTaskIdentifier = .invalid

    init() {
        var storageName = "Pivot"
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_DOCUMENT_ID"] ?? "") {
            storageName = "PivotDocumentQA-" + id.uuidString
        }
        if ProcessInfo.processInfo.arguments.contains("--online-coach-action-test") { storageName = "PivotCoachActionTests" }
        if ProcessInfo.processInfo.arguments.contains("--online-coach-action-test"),
           let value = ProcessInfo.processInfo.environment["PIVOT_QA_COACH_ACTION_ID"], let id = UUID(uuidString: value) {
            storageName = "PivotCoachActionQA-" + id.uuidString
        }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--history-test"),
           let value = ProcessInfo.processInfo.environment["PIVOT_QA_HISTORY_ID"], let id = UUID(uuidString: value) { storageName = "PivotHistoryQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--savings-test"),
           let value = ProcessInfo.processInfo.environment["PIVOT_QA_SAVINGS_ID"], let id = UUID(uuidString: value) { storageName = "PivotSavingsQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--backup-privacy-test"),
           let value = ProcessInfo.processInfo.environment["PIVOT_QA_BACKUP_ID"], let id = UUID(uuidString: value) { storageName = "PivotBackupQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--student-recognition-test") { storageName = "PivotStudentTests" }
        if ProcessInfo.processInfo.arguments.contains("--payment-schedule-test") { storageName = "PivotPaymentTests" }
        if ProcessInfo.processInfo.arguments.contains("--autofill-test") { storageName = "PivotAutofillTests" }
        if ProcessInfo.processInfo.arguments.contains("--training-edit-test") { storageName = "PivotTrainingEditTests" }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--training-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_TRAINING_ID"] ?? "") {
            storageName = "PivotTrainingQA-" + id.uuidString
        }
        if ProcessInfo.processInfo.arguments.contains("--workout-controls-test") { storageName = "PivotWorkoutControlsTests" }
        if ProcessInfo.processInfo.arguments.contains("--training-history-test") { storageName = "PivotTrainingHistoryTests" }
        if ProcessInfo.processInfo.arguments.contains("--training-concern-test") { storageName = "PivotTrainingConcernTests" }
        if ProcessInfo.processInfo.arguments.contains("--training-phase-test") { storageName = "PivotTrainingPhaseTests" }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--training-program-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_PROGRAM_ID"] ?? "") {
            storageName = "PivotTrainingProgramQA-" + id.uuidString
        }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--recovery-forecast-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_RECOVERY_ID"] ?? "") { storageName = "PivotRecoveryQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--training-forecast-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_FORECAST_ID"] ?? "") { storageName = "PivotForecastQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"),
           ProcessInfo.processInfo.arguments.contains("--multimedia-guide-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_GUIDE_ID"] ?? "") {
            storageName = "PivotTrainingGuideQA-" + id.uuidString
        }
        if ProcessInfo.processInfo.arguments.contains("--training-progression-test") { storageName = "PivotTrainingProgressionTests" }
        if ProcessInfo.processInfo.arguments.contains("--report-test") { storageName = "PivotTrainingReportTests" }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--financial-corrections-test"),
           let value = ProcessInfo.processInfo.environment["PIVOT_QA_FINANCE_ID"], let id = UUID(uuidString: value) { storageName = "PivotFinanceQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--rest-alarm-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_REST_ID"] ?? "") { storageName = "PivotRestAlarmQA-" + id.uuidString }
        if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--effort-income-test"),
           let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_EFFORT_ID"] ?? "") { storageName = "PivotEffortIncomeQA-" + id.uuidString }
        if HealthService.isHealthInteractionFixtureEnabled {
            let id = UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_HEALTH_ID"] ?? "") ?? UUID()
            storageName = "PivotHealthQA-" + id.uuidString
        }
        #endif
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(storageName, isDirectory: true)
        file = directory.appendingPathComponent("pivot-data.json")
        documentsDirectory = directory.appendingPathComponent("StudyPDFs", isDirectory: true)
        persistence = FilePersistence(directory: directory)
        lastExternalBackup = UserDefaults.standard.object(forKey: lastBackupKey) as? Date
        if UserDefaults.standard.data(forKey: bookmarkKey) != nil {
            backupStatus = "Cartella configurata; verifica della copia alla prossima modifica"
        }
        guard !PreviewMode.enabled else { return }
        Task {
            let started = ProcessInfo.processInfo.systemUptime
            do { data = try await persistence.load() }
            catch {
                locked = true
                self.error = "Non riesco a leggere lo storico. Non lo sovrascriverò. Ripristina un backup valido. Dettaglio: \(error.localizedDescription)"
            }
            isLoading = false
            refreshBackupProtection()
            if !locked, var library = data.training, TrainingIsometry.migrate(&library) {
                change { $0.training = library }
            }
            diagnostics.record("Caricamento storico", seconds: ProcessInfo.processInfo.systemUptime - started)
            if !locked { applyInitialSettings() }
            #if DEBUG && targetEnvironment(simulator)
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--effort-income-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_EFFORT_ID"] ?? "") != nil, data.clients.isEmpty {
                change { data in
                    let client = Client(id: UUID(uuidString: "88888888-8888-4888-8888-888888888881")!, name: "Cliente Anticipi QA", rateCents: 1500)
                    data.clients = [client]
                    data.income = [IncomeEntry(id: UUID(uuidString: "88888888-8888-4888-8888-888888888882")!, clientID: client.id, clientName: client.name, date: Date().addingTimeInterval(-100), minutes: 60, amountCents: 1500)]
                    if ProcessInfo.processInfo.arguments.contains("--mistaken-advance-test") {
                        let stamp = Date()
                        let source = UUID(uuidString: "72700000-0000-4000-8000-000000000001")!
                        let lesson = UUID(uuidString: "72700000-0000-4000-8000-000000000002")!
                        let otherID = UUID(uuidString: "72700000-0000-4000-8000-000000000003")!
                        let other = Client(name: "Altro Contatto QA", rateCents: 3300)
                        data.clients.append(other)
                        data.income = [
                            .init(id: source, clientID: client.id, clientName: client.name, date: stamp.addingTimeInterval(-8),
                                  minutes: 60, amountCents: 1600, paidCents: 1600),
                            .init(id: lesson, clientID: client.id, clientName: client.name, date: stamp.addingTimeInterval(-1),
                                  minutes: 60, amountCents: 1800),
                            .init(id: otherID, clientID: other.id, clientName: other.name, date: stamp.addingTimeInterval(-2),
                                  minutes: 60, amountCents: 3300, paidCents: 3300)
                        ]
                        data.payments = [
                            .init(id: UUID(uuidString: "72700000-0000-4000-8000-000000000011")!,
                                  incomeID: source, clientName: client.name, date: stamp.addingTimeInterval(-7), amountCents: 1600),
                            .init(id: UUID(uuidString: "72700000-0000-4000-8000-000000000012")!,
                                  incomeID: source, clientName: client.name, date: stamp.addingTimeInterval(-6), amountCents: 500, kind: .advance),
                            .init(id: UUID(uuidString: "72700000-0000-4000-8000-000000000013")!,
                                  incomeID: source, clientName: client.name, date: stamp.addingTimeInterval(-3), amountCents: 2150, kind: .advance),
                            .init(id: UUID(uuidString: "72700000-0000-4000-8000-000000000014")!,
                                  incomeID: otherID, clientName: other.name, date: stamp.addingTimeInterval(-2), amountCents: 3300)
                        ]
                        if ProcessInfo.processInfo.arguments.contains("--direct-credit-repair-test") {
                            data.income[1].paidCents = 1800
                            data.payments.append(.init(
                                id: UUID(uuidString: "72700000-0000-4000-8000-000000000015")!,
                                incomeID: lesson, clientName: client.name, date: stamp.addingTimeInterval(-1), amountCents: 700))
                            data.payments.append(.init(
                                id: UUID(uuidString: "72700000-0000-4000-8000-000000000016")!,
                                incomeID: lesson, clientName: client.name, date: stamp.addingTimeInterval(-1), amountCents: 1100))
                        }
                        try? IncomeSettlement.applyAvailable(clientID: client.id, at: stamp, data: &data)
                    }
                    if ProcessInfo.processInfo.arguments.contains("--tip-debt-test") {
                        data.income.append(IncomeEntry(clientID: client.id, clientName: client.name, date: Date().addingTimeInterval(-86400), minutes: 60, amountCents: 1500))
                    }
                }
            }
            if !locked, HealthService.isHealthInteractionFixtureEnabled {
                change { $0.settings.healthEnabled = true }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"),
               ProcessInfo.processInfo.arguments.contains("--saved-travel-editor-test"),
               ProcessInfo.processInfo.arguments.contains("--coach-calendar-create-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_COACH_ACTION_ID"] ?? "") != nil,
               data.coachState.calendarDrafts?.isEmpty != false {
                change { data in
                    let day = PivotDate.key(Date()), start = Date().addingTimeInterval(3600)
                    let reply = CoachMessage(dayKey: day, role: .coach, text: "Bozza sintetica da verificare")
                    let draft = CoachCalendarDraft(title: "Impegno di prova", start: start, end: start.addingTimeInterval(3600),
                        calendarHint: "Personale test", notes: "", endEstimated: false)
                    data.coachState.messages.append(reply)
                    data.coachState.calendarDrafts = [.init(messageID: reply.id, dayKey: day, draft: draft, calendarID: "create-fixture")]
                }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--rest-alarm-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_REST_ID"] ?? "") != nil, data.training == nil {
                let exercise = TrainingExercise(id: "rest-alarm-qa", name: "Esercizio audio QA", sets: 1, reps: "6", restSeconds: 900, coachNotes: "")
                let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Audio QA", days: [.init(id: "audio-qa", name: "Audio QA", exercises: [exercise])]))
                var session = TrainingLibrary().makeSession(plan: plan, day: plan.payload.days[0], eventID: nil)
                session.rest = .init(exerciseID: exercise.id, setID: session.exercises[0].sets[0].id, seconds: 900)
                change { $0.training = TrainingLibrary(plans: [plan], activePlanID: plan.id, sessions: [session]) }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--recovery-forecast-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_RECOVERY_ID"] ?? "") != nil, data.rules["recovery-qa"] == nil {
                change { $0.rules["recovery-qa"] = .init(flexibility: .movable, minimumMinutes: 60, travelConfirmed: true) }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--planning-conversation-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_COACH_ACTION_ID"] ?? "") != nil,
               data.rules["mutation-qa-1"] == nil {
                change { data in
                    for index in 1...2 { data.rules["mutation-qa-\(index)"] = .init(flexibility: .movable, minimumMinutes: 60, travelConfirmed: true) }
                }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--history-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_HISTORY_ID"] ?? "") != nil, data.clients.isEmpty {
                change { data in
                    data.clients = [Client(name: "Contatto A Test", rateCents: 1200), Client(name: "Contatto B Test", rateCents: 1800)]
                    data.ledger = .init(openingCents: [String(PivotDate.calendar.component(.year, from: Date())): 2500])
                }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"),
               ProcessInfo.processInfo.arguments.contains("--planning-duration-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_COACH_ACTION_ID"] ?? "") != nil, data.training == nil {
                let now = Date()
                let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Scheda durata QA", days: [
                    .init(id: "duration-ui-day-qa", name: "Giorno durata QA", exercises: [
                        .init(id: "duration-ui-exercise-qa", name: "Esercizio durata QA", sets: 1, reps: "6", restSeconds: 60, coachNotes: "")])]))
                var library = TrainingLibrary(plans: [plan])
                for (index, minutes) in [60, 75, 90].enumerated() {
                    var sample = library.makeSession(plan: plan, day: plan.payload.days[0], eventID: nil,
                        now: now.addingTimeInterval(-Double(index + 1) * 86400))
                    sample.end = sample.start.addingTimeInterval(Double(minutes) * 60)
                    sample.exercises[0].sets[0].kg = 20; sample.exercises[0].sets[0].reps = 6; sample.exercises[0].sets[0].done = true
                    library.sessions.append(sample)
                }
                change { $0.training = library }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--calendar-mutations-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_COACH_ACTION_ID"] ?? "") != nil, data.clients.isEmpty {
                change { data in
                    let client = Client(name: "Contatto mutazioni QA", rateCents: 1000)
                    let income = IncomeEntry(clientID: client.id, clientName: client.name, date: Date(), minutes: 60,
                        amountCents: 1000, paidCents: 500, calendarEventID: "mutation-qa-1")
                    data.clients = [client]; data.income = [income]
                    data.payments = [.init(incomeID: income.id, clientName: client.name, date: Date(), amountCents: 500)]
                    data.ledger = .init(); data.savingsBudget = .init(openingFundsCents: 0)
                }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--savings-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_SAVINGS_ID"] ?? "") != nil,
               data.savingsBudget == nil, data.clients.isEmpty, data.payments.isEmpty, data.ledger?.openingCents.isEmpty != false {
                change { $0.ledger = .init(openingCents: [String(PivotDate.calendar.component(.year, from: Date())): 35_000]) }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--savings-evidence-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_SAVINGS_ID"] ?? "") != nil, data.clients.isEmpty {
                change { data in
                    let client = Client(name: "Cliente ricorrente QA", rateCents: 10_000)
                    data.clients = [client]
                    var budget = SavingsBudget(openingFundsCents: 35_000)
                    let monday = StudentPayments.week(containing: Date()).start
                    for offset in -16 ... -1 {
                        let date = PivotDate.calendar.date(byAdding: .weekOfYear, value: offset, to: monday)!.addingTimeInterval(3600)
                        let entry = IncomeEntry(clientID: client.id, clientName: client.name, date: date,
                            minutes: 60, amountCents: 10_000, paidCents: 10_000)
                        data.income.append(entry)
                        data.payments.append(.init(incomeID: entry.id, clientName: client.name, date: date, amountCents: 10_000))
                        budget.expenses.append(.init(amountCents: 2000, date: date, description: "Spese aggregate QA"))
                    }
                    data.savingsBudget = budget
                }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--financial-corrections-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_FINANCE_ID"] ?? "") != nil, data.clients.isEmpty {
                let client = Client(id: UUID(uuidString: "55555555-5555-4555-8555-555555555551")!, name: "Marta Test", rateCents: 1500)
                let duplicate = Client(id: UUID(uuidString: "55555555-5555-4555-8555-555555555552")!, name: "Marta Test", rateCents: 0)
                let entry = IncomeEntry(id: UUID(uuidString: "55555555-5555-4555-8555-555555555553")!, clientID: duplicate.id, clientName: duplicate.name,
                                        date: Date(), minutes: 60, amountCents: 2000, paidCents: 1500)
                change { data in
                    data.clients = [client, duplicate]; data.income = [entry]
                    data.payments = [Payment(id: UUID(uuidString: "55555555-5555-4555-8555-555555555554")!, incomeID: entry.id, clientName: entry.clientName, date: entry.date, amountCents: 1500)]
                    if ProcessInfo.processInfo.arguments.contains("--contact-activity-test") {
                        let date = PivotDate.calendar.date(byAdding: .day, value: -90, to: Date())!
                        data.clients[0].name = "Contatto Attivo QA"
                        data.clients[1].name = "Contatto Inattivo QA"
                        data.income[0].clientName = data.clients[1].name; data.income[0].date = date
                        data.payments[0].clientName = data.clients[1].name; data.payments[0].date = date
                    }
                    if ProcessInfo.processInfo.arguments.contains("--receipts-list-test") {
                        for offset in 1...6 {
                            let other = IncomeEntry(clientID: client.id, clientName: client.name, date: Date().addingTimeInterval(Double(-offset * 60)), minutes: 0, amountCents: 100, paidCents: 100)
                            data.income.append(other)
                            data.payments.append(Payment(incomeID: other.id, clientName: client.name, date: other.date, amountCents: 100))
                        }
                    }
                }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--student-recognition-test"), data.clients.isEmpty {
                change { $0.clients = [Client(name: "Giulia Rossi", rateCents: 1800)] }
            }
            if !locked, ProcessInfo.processInfo.arguments.contains("--payment-schedule-test"), data.clients.isEmpty {
                let client = Client(id: UUID(uuidString: "44444444-4444-4444-8444-444444444444")!, name: "Giulia Rossi", rateCents: 1800, paymentCadence: .weekly)
                let monday = StudentPayments.week(containing: Date()).start.addingTimeInterval(17 * 3600)
                change { data in
                    data.clients = [client]
                    data.income = [IncomeEntry(clientID: client.id, clientName: client.name, date: monday, minutes: 60, amountCents: 1800, calendarEventID: "payment-test-0")]
                    let event = CalendarItem(id: "payment-test-0", eventIdentifier: "payment-test-0", calendarIdentifier: "interaction", calendarTitle: "Lavoro", title: "Ripetizioni con Giulia Rossi", start: monday.addingTimeInterval(-3600), end: monday, location: "", notes: "", colorHex: "#7EE6CD", isAllDay: false, writable: false, kind: .tutoring)
                    var record = EventRecord(id: event.id, snapshot: event)
                    record.status = .completed; record.tutoringAnswered = true; record.incomeID = data.income[0].id
                    data.records[event.id] = record
                }
            }
            #endif
        }
    }

    private func applyInitialSettings() {
        var next = data
        if !locked {
            if data.settings.notificationPolicyVersion == nil {
                next.settings.notificationPolicyVersion = 1; next.settings.repeatMissedNotifications = false
            }
            let cents = Bundle.main.object(forInfoDictionaryKey: "PivotInitialIncomeCents") as? Int
            let year = Bundle.main.object(forInfoDictionaryKey: "PivotInitialIncomeYear") as? Int
            var ledger = data.ledger ?? AnnualLedger()
            let missingOpening = year.map { ledger.openingCents[String($0)] == nil } ?? false
            if let cents, let year, missingOpening, cents >= 0, (1900...9999).contains(year) {
                ledger.setOpeningTotal(cents, year: year, payments: data.payments)
            }
            if data.ledger == nil || missingOpening { next.ledger = ledger }
            if data.settings.notificationPolicyVersion == nil || data.ledger == nil || missingOpening { change { $0 = next } }
        }
    }

    @discardableResult
    func change(_ edit: (inout AppData) -> Void) -> Bool {
        guard !locked && !isRestoring && !isLoading else { error = "Attendi il caricamento o il ripristino prima di modificare lo storico."; return false }
        var next = data
        edit(&next)
        next.updatedAt = Date()
        data = next
        isSaving = true; saveStatus = "Salvataggio in corso…"
        writer.enqueue(next)
        return true
    }

    @discardableResult func flushPendingWrites() async -> Bool {
        let started = ProcessInfo.processInfo.systemUptime
        let ok = await writer.flush()
        diagnostics.record("Salvataggio", seconds: ProcessInfo.processInfo.systemUptime - started)
        return ok
    }

    func saveBeforeBackground() {
        guard !isLoading, backgroundSaveID == .invalid else { return }
        backgroundSaveID = UIApplication.shared.beginBackgroundTask(withName: "Salva Pivot") { [weak self] in self?.endBackgroundSave() }
        Task {
            _ = await flushPendingWrites()
            endBackgroundSave()
        }
    }
    private func endBackgroundSave() {
        guard backgroundSaveID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundSaveID)
        backgroundSaveID = .invalid
    }

    func refreshBackupProtection() {
        backupPasswordConfigured = !isLoading && BackupPasswordVault.configured(for: data.installationID)
        if !backupPasswordConfigured { backupStatus = "Imposta una password per creare copie esterne cifrate. Le copie precedenti restano intatte." }
    }

    func configureBackupPassword(_ password: String, confirmation: String) async -> Bool {
        guard !locked, !isLoading, !isRestoring, !isConfiguringBackupPassword, !isExportingBackup, !externalBackupRunning else {
            backupStatus = "Attendi il completamento del salvataggio o del ripristino prima di impostare la password."
            return false
        }
        isConfiguringBackupPassword = true
        defer { isConfiguringBackupPassword = false; startNextExternalBackup() }
        let installationID = data.installationID
        do {
            let protection = try await Task.detached(priority: .userInitiated) {
                let key = try EncryptedBackup.prepare(password: password, confirmation: confirmation)
                let probe = Data("Pivot backup verification".utf8)
                guard try EncryptedBackup.open(EncryptedBackup.seal(probe, using: key), using: key) == probe else {
                    throw EncryptedBackupError.unavailable
                }
                return key
            }.value
            try Task.checkCancellation()
            guard !locked, !isRestoring, data.installationID == installationID else { throw EncryptedBackupError.unavailable }
            try BackupPasswordVault.save(protection, for: installationID)
            backupPasswordConfigured = true
            backupStatus = "Protezione configurata. Le nuove copie saranno cifrate; conserva la password per il ripristino."
            writeExternal(data)
            return true
        } catch is CancellationError { return false }
        catch { backupStatus = error.localizedDescription; return false }
    }

    func selectBackupFolder(_ url: URL) {
        guard !isLoading, !isRestoring else { return }
        guard !locked else { error = "Prima ripristina un backup valido. Il file originale è protetto."; return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            try Self.validateExternalFolder(url)
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
            writeExternal(data)
        } catch { self.error = "Cartella di backup non configurata: \(error.localizedDescription)" }
    }

    func backupNow() {
        guard !isLoading, !isRestoring else { return }
        guard !locked else { error = "Prima ripristina un backup valido. Il file originale è protetto."; return }
        writeExternal(data)
    }

    private func writeExternal(_ snapshot: AppData) {
        guard UserDefaults.standard.data(forKey: bookmarkKey) != nil else { return }
        guard backupPasswordConfigured else {
            backupStatus = "Copia esterna sospesa: imposta la password del backup. Nessuna copia in chiaro viene creata."
            return
        }
        pendingExternalBackup = snapshot
        backupStatus = "Aggiornamento della copia esterna…"
        startNextExternalBackup()
    }
    private func startNextExternalBackup() {
        guard !externalBackupRunning, !isConfiguringBackupPassword, let snapshot = pendingExternalBackup,
              let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        pendingExternalBackup = nil
        externalBackupRunning = true
        // A slow cloud folder retains at most the in-flight and latest snapshots,
        // not a growing queue of complete historical states/PDF exports.
        let pdfDirectory = documentsDirectory
        backupQueue.async { [weak self] in
            let result = Self.performExternalBackup(snapshot, bookmark: bookmark, documents: pdfDirectory)
            DispatchQueue.main.async {
                guard let self else { return }
                self.externalBackupRunning = false
                if UserDefaults.standard.data(forKey: self.bookmarkKey) == bookmark {
                    if let updatedBookmark = result.bookmark { UserDefaults.standard.set(updatedBookmark, forKey: self.bookmarkKey) }
                    if let date = result.date {
                        self.lastExternalBackup = date
                        UserDefaults.standard.set(date, forKey: self.lastBackupKey)
                    }
                    self.backupStatus = self.pendingExternalBackup == nil ? result.status : "Aggiornamento della copia esterna…"
                }
                self.startNextExternalBackup()
            }
        }
    }
    private struct BackupResult {
        var status: String
        var date: Date? = nil
        var bookmark: Data? = nil
    }
    private nonisolated static func performExternalBackup(_ snapshot: AppData, bookmark: Data, documents: URL) -> BackupResult {
        do {
            let protection = try BackupPasswordVault.load(for: snapshot.installationID)
            let clear = try BackupCodec.encode(StudyFiles.completeBackup(HealthImport.exportData(snapshot, allowHealth: false), directory: documents))
            _ = try BackupCodec.decode(clear)
            let bytes = try EncryptedBackup.seal(clear, using: protection)
            guard try EncryptedBackup.open(bytes, using: protection) == clear else { throw EncryptedBackupError.unavailable }
            var stale = false
            let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            try validateExternalFolder(folder)
            let refreshedBookmark = stale ? try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) : nil
            let stem = "Backup Pivot-" + protection.identifier
            let destination = folder.appendingPathComponent(stem + ".pivotbackup")
            if FileManager.default.fileExists(atPath: destination.path) {
                let previous = try EncryptedBackup.read(destination)
                if let priorClear = try? EncryptedBackup.open(previous, using: protection), (try? BackupCodec.decode(priorClear)) != nil {
                    try previous.write(to: folder.appendingPathComponent(stem + " precedente.pivotbackup"), options: .atomic)
                } else {
                    // Preserve an unreadable existing archive for recovery.
                    // Never overwrite it merely because the new snapshot is valid.
                    throw EncryptedBackupError.authenticationFailed
                }
            }
            try bytes.write(to: destination, options: .atomic)
            _ = try BackupCodec.decode(EncryptedBackup.open(EncryptedBackup.read(destination), using: protection))
            return BackupResult(status: "Copia cifrata scritta e verificata. La sincronizzazione iCloud è gestita da iOS.", date: Date(), bookmark: refreshedBookmark)
        } catch {
            return BackupResult(status: "ATTENZIONE: copia esterna non aggiornata. \(error.localizedDescription)")
        }
    }

    private nonisolated static func validateExternalFolder(_ url: URL) throws {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let container = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().standardizedFileURL.path
        guard path != container && !path.hasPrefix(container + "/") else {
            throw NSError(domain: "PivotBackup", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Scegli una cartella in iCloud Drive o esterna a Pivot. La cartella interna sparirebbe cancellando l'app."])
        }
    }

    func exportURL() async throws -> URL {
        guard !isLoading, !isRestoring, !isConfiguringBackupPassword, !isExportingBackup, !isImportingCoachDocument else { throw EncryptedBackupError.unavailable }
        isExportingBackup = true
        defer { isExportingBackup = false }
        guard await flushPendingWrites() else { throw BackupError.invalidData }
        let snapshot = data, pdfDirectory = documentsDirectory, isLocked = locked
        return try await Task.detached(priority: .utility) {
            // A corrupted local file must not bypass the privacy filter. Recovery
            // of that original is a separate explicit operation, never a backup.
            guard !isLocked else { throw BackupError.invalidData }
            let protection = try BackupPasswordVault.load(for: snapshot.installationID)
            let clear = try BackupCodec.encode(StudyFiles.completeBackup(HealthImport.exportData(snapshot, allowHealth: false), directory: pdfDirectory))
            _ = try BackupCodec.decode(clear)
            let bytes = try EncryptedBackup.seal(clear, using: protection)
            guard try EncryptedBackup.open(bytes, using: protection) == clear else { throw EncryptedBackupError.unavailable }
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("Backup Pivot.pivotbackup")
            try bytes.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return destination
        }.value
    }

    func beginCalendarMutation() -> Bool {
        guard !locked, !isLoading, !isRestoring, !calendarMutationInProgress else { return false }
        calendarMutationInProgress = true
        return true
    }
    func endCalendarMutation() { calendarMutationInProgress = false }

    func restore(_ url: URL, password: String? = nil) async {
        guard !calendarMutationInProgress else {
            error = "Attendi la conclusione della modifica al Calendario prima di ripristinare un backup."
            return
        }
        guard !isImportingCoachDocument else {
            error = "Attendi il salvataggio del documento prima di ripristinare un backup."
            return
        }
        guard !isRestoring, !isLoading, !isConfiguringBackupPassword, !isExportingBackup else { return }
        // A restored backup can contain a different set of opt-in preferences.
        // Never reuse this session's conversation approval for those contents.
        onlineConversationPermission.revoke()
        isRestoring = true
        defer { isRestoring = false }
        guard await flushPendingWrites() else { return }
        let pdfDirectory = documentsDirectory
        do {
            var restored = try await Task.detached(priority: .utility) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let decoded = try EncryptedBackup.decoded(EncryptedBackup.read(url), password: password)
                for bytes in (decoded.studyPDFs ?? [:]).values {
                    guard let pdf = PDFDocument(data: bytes), pdf.pageCount > 0, !pdf.isLocked else { throw StudyFileError.invalidBackup }
                }
                return try StudyFiles.installBackup(decoded, directory: pdfDirectory)
            }.value
            if var library = restored.training, TrainingIsometry.migrate(&library) {
                try library.validate(); restored.training = library
            }
            // A backup can carry a future rest deadline and an old opt-in.
            // Merely reopening/autosaving that workout must not arm a new
            // device alarm. Its cue volume survives; activation does not.
            restored.settings.workoutRestAudio = restored.settings.workoutRestAudio?.requiringDeviceActivation
            if var budget = restored.savingsBudget {
                for index in budget.goals.indices {
                    budget.goals[index].weeklyPlan = budget.goals[index].weeklyPlan?.requiringDeviceActivation
                }
                restored.savingsBudget = budget
            }
            try await WorkoutRestAlarmService.shared.cancelAll()
            try await persistence.save(restored, restoring: true)
            data = restored
            await NotificationService.clearWeeklyReminders()
            deletedTrainingIDs.removeAll()
            locked = false
            error = nil
            refreshBackupProtection()
            writeExternal(restored)
        } catch { self.error = "Ripristino non eseguito: \(error.localizedDescription)" }
    }

    /// The immutable file is synchronized before its metadata enters a writer
    /// snapshot. Revalidate current data after detached work, preserving edits
    /// made elsewhere while import was running. A repair changes only file ID.
    func importCoachDocument(_ prepared: CoachDocumentReader.Prepared) async throws -> CoachDocumentSource {
        guard !locked, !isLoading, !isRestoring, !isImportingCoachDocument,
              !isExportingBackup, !isConfiguringBackupPassword else { throw CoachDocumentStorage.Failure.busy }
        isImportingCoachDocument = true
        defer { isImportingCoachDocument = false }
        let directory = documentsDirectory
        try await Task.detached(priority: .utility) {
            try CoachDocumentStorage.validate(prepared.source, bytes: prepared.bytes)
        }.value
        try Task.checkCancellation()
        let matches = (data.coachDocuments ?? []).filter { $0.sha256 == prepared.source.sha256 }
        guard matches.count <= 1 else { throw CoachDocumentLibrary.ImportFailure.duplicate }
        let existing = matches.first
        var source = prepared.source
        if let existing {
            guard existing.document.byteCount == prepared.bytes.count,
                  existing.pageCount == prepared.source.pageCount else { throw CoachDocumentLibrary.ImportFailure.changed }
            let healthy = await Task.detached(priority: .utility) {
                (try? CoachDocumentStorage.verifiedBytes(existing, directory: directory)) != nil
            }.value
            try Task.checkCancellation()
            guard data.coachDocuments?.first(where: { $0.id == existing.id }) == existing else {
                throw CoachDocumentLibrary.ImportFailure.changed
            }
            if healthy {
                guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
                return existing
            }
            source = existing
            source.document.id = UUID()
        }
        var preflight = data
        try CoachDocumentLibrary.register(source, replacing: existing, data: &preflight)
        let immutableSource = source
        try await Task.detached(priority: .utility) {
            try CoachDocumentStorage.writeNew(immutableSource, bytes: prepared.bytes, directory: directory)
        }.value
        try Task.checkCancellation()
        var current = data
        try CoachDocumentLibrary.register(source, replacing: existing, data: &current)
        guard change({ $0.coachDocuments = current.coachDocuments }) else { throw CoachDocumentStorage.Failure.busy }
        // Once referenced, never delete or roll back on cancellation/save error.
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
        return source
    }

    /// Viewer receives verified immutable bytes, not a URL which can change
    /// between validation and PDFKit opening it.
    func coachDocumentBytes(_ id: UUID) async throws -> Data {
        guard !locked, !isLoading, !isRestoring,
              let source = data.coachDocuments?.first(where: { $0.id == id }) else { throw CoachDocumentStorage.Failure.busy }
        let directory = documentsDirectory
        let bytes = try await Task.detached(priority: .utility) {
            try CoachDocumentStorage.verifiedBytes(source, directory: directory)
        }.value
        guard !locked, !isRestoring, data.coachDocuments?.first(where: { $0.id == id }) == source else {
            throw CoachDocumentStorage.Failure.changed
        }
        return bytes
    }

    func coachDocumentPages(_ id: UUID, numbers: [Int], forceOCR: Bool = false) async throws -> [CoachDocumentPage] {
        guard let source = data.coachDocuments?.first(where: { $0.id == id }) else { throw CoachDocumentStorage.Failure.changed }
        let bytes = try await coachDocumentBytes(id)
        let pages = try await Task.detached(priority: .utility) {
            try CoachDocumentReader.pages(source, bytes: bytes, numbers: numbers, forceOCR: forceOCR)
        }.value
        guard !locked, !isRestoring, data.coachDocuments?.first(where: { $0.id == id }) == source else {
            throw CoachDocumentStorage.Failure.changed
        }
        return pages
    }

    func saveCoachDocumentReading(_ packet: CoachDocumentPacket, review: CoachDocumentEventResponse.Review) async throws -> UUID {
        guard !locked, !isLoading, !isRestoring else { throw CoachDocumentStorage.Failure.busy }
        var current = data
        let id = try CoachDocumentReviewStore.save(packet: packet, review: review, data: &current)
        guard change({ $0.coachDocumentReviews = current.coachDocumentReviews }) else { throw CoachDocumentStorage.Failure.busy }
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
        guard !isRestoring, data.coachDocumentReviews?.contains(where: { $0.id == id }) == true else { throw CoachDocumentReviewStore.Failure.stale }
        return id
    }

    func updateCoachDocumentProposal(batch: CoachDocumentReviewBatch, event: CoachDocumentEventProposal) async throws {
        guard !locked, !isLoading, !isRestoring else { throw CoachDocumentStorage.Failure.busy }
        var current = data
        try CoachDocumentReviewStore.update(batchID: batch.id, expected: batch, event: event, data: &current)
        guard change({ $0.coachDocumentReviews = current.coachDocumentReviews }) else { throw CoachDocumentStorage.Failure.busy }
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
    }

    func stageCoachDocumentProposals(_ expected: CoachDocumentReviewBatch, selected: [UUID]) async throws -> [UUID] {
        guard !locked, !isLoading, !isRestoring,
              data.coachDocumentReviews?.first(where: { $0.id == expected.id }) == expected,
              expected.packet.isCurrent(in: data.coachDocuments ?? []) else { throw CoachDocumentReviewStore.Failure.stale }
        // Do not trust retained OCR alone. Hash/page-count verify the originals
        // again before staging; a restore/edit during these awaits is rejected.
        for source in expected.packet.sources {
            _ = try await coachDocumentBytes(source.id)
            try Task.checkCancellation()
        }
        guard !locked, !isRestoring else { throw CoachDocumentReviewStore.Failure.stale }
        var current = data
        let ids = try CoachDocumentReviewStore.stage(batchID: expected.id, expected: expected, selected: selected, data: &current)
        guard change({ $0.coach = current.coach; $0.coachDocumentReviews = current.coachDocumentReviews }) else {
            throw CoachDocumentStorage.Failure.busy
        }
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
        return ids
    }

    func rereadCoachDocumentReview(_ expected: CoachDocumentReviewBatch) async throws -> UUID {
        guard !locked, !isLoading, !isRestoring,
              data.coachDocumentReviews?.first(where: { $0.id == expected.id }) == expected else { throw CoachDocumentReviewStore.Failure.stale }
        var sources = [CoachDocumentSource](), pages = [CoachDocumentPage]()
        for old in expected.packet.sources {
            guard let current = data.coachDocuments?.first(where: { $0.id == old.id }) else { throw CoachDocumentReviewStore.Failure.stale }
            sources.append(current)
            let numbers = expected.packet.pages.filter { $0.sourceID == old.id }.map(\.number)
            pages += try await coachDocumentPages(current.id, numbers: numbers)
        }
        guard data.coachDocumentReviews?.first(where: { $0.id == expected.id }) == expected else { throw CoachDocumentReviewStore.Failure.stale }
        let packet = CoachDocumentPacket(createdAt: Date(), instruction: expected.packet.instruction, sources: sources, pages: pages)
        return try await saveCoachDocumentReading(packet, review: CoachDocumentLocalProposals.analyze(packet))
    }

    func prepareCoachDocumentExchange(_ expected: CoachDocumentReviewBatch) async throws -> CoachDocumentExchange.Preview {
        guard !locked, !isLoading, !isRestoring,
              data.coachDocumentReviews?.first(where: { $0.id == expected.id }) == expected else { throw CoachDocumentReviewStore.Failure.stale }
        for source in expected.packet.sources { _ = try await coachDocumentBytes(source.id); try Task.checkCancellation() }
        var current = data
        _ = try CoachDocumentExchange.begin(expected: expected, data: &current)
        guard change({ $0.coachDocumentReviews = current.coachDocumentReviews }) else { throw CoachDocumentStorage.Failure.busy }
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
        return try await loadCoachDocumentExchange(expected.id)
    }

    func loadCoachDocumentExchange(_ id: UUID) async throws -> CoachDocumentExchange.Preview {
        guard !locked, !isLoading, !isRestoring,
              let expected = data.coachDocumentReviews?.first(where: { $0.id == id }), expected.exchange != nil else {
            throw CoachDocumentReviewStore.Failure.stale
        }
        for source in expected.packet.sources { _ = try await coachDocumentBytes(source.id); try Task.checkCancellation() }
        let text = try CoachDocumentExchange.requestText(batch: expected, sources: data.coachDocuments ?? [])
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
        guard !locked, !isRestoring, data.coachDocumentReviews?.first(where: { $0.id == id }) == expected else {
            throw CoachDocumentReviewStore.Failure.stale
        }
        return .init(batch: expected, text: text)
    }

    func receiveCoachDocumentReply(_ bytes: Data, expected: CoachDocumentReviewBatch) async throws -> UUID {
        guard bytes.count <= 64_000, !locked, !isLoading, !isRestoring,
              data.coachDocumentReviews?.first(where: { $0.id == expected.id }) == expected else { throw CoachDocumentReviewStore.Failure.stale }
        for source in expected.packet.sources { _ = try await coachDocumentBytes(source.id); try Task.checkCancellation() }
        var current = data
        let id = try CoachDocumentExchange.receive(bytes, expected: expected, data: &current)
        guard change({ $0.coachDocumentReviews = current.coachDocumentReviews }) else { throw CoachDocumentStorage.Failure.busy }
        guard await flushPendingWrites() else { throw CoachDocumentStorage.Failure.notSaved }
        guard !isRestoring, data.coachDocumentReviews?.contains(where: { $0.id == id }) == true else { throw CoachDocumentReviewStore.Failure.stale }
        return id
    }

    func importStudyPDF(_ url: URL) async throws -> StudyDocument {
        guard !locked && !isRestoring else { throw BackupError.invalidData }
        let destinationDirectory = documentsDirectory
        return try await Task.detached(priority: .utility) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > StudyFiles.maximumBytes { throw StudyFileError.tooLarge }
            let bytes = try Data(contentsOf: url)
            try StudyFiles.validate(bytes)
            guard let pdf = PDFDocument(data: bytes), pdf.pageCount > 0, !pdf.isLocked else { throw StudyFileError.invalidPDF }
            let document = StudyDocument(name: url.lastPathComponent, byteCount: bytes.count)
            try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
            try bytes.write(to: StudyFiles.url(for: document.id, directory: destinationDirectory), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return document
        }.value
    }
    func studyPDFURL(_ document: StudyDocument) throws -> URL {
        let url = StudyFiles.url(for: document.id, directory: documentsDirectory)
        guard FileManager.default.fileExists(atPath: url.path) else { throw StudyFileError.missingFile }
        return url
    }

    func importTrainingPDF(_ url: URL) async throws -> TrainingPlan {
        guard !locked && !isRestoring else { throw BackupError.invalidData }
        return try await Task.detached(priority: .utility) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > StudyFiles.maximumBytes { throw StudyFileError.tooLarge }
            let bytes = try Data(contentsOf: url)
            try StudyFiles.validate(bytes)
            guard let pdf = PDFDocument(data: bytes), !pdf.isLocked, (1...500).contains(pdf.pageCount) else { throw StudyFileError.invalidPDF }
            var plan = try TrainingPDFImport.parse(pdf.string ?? "")
            guard plan.program != nil || pdf.pageCount <= 100 else { throw StudyFileError.invalidPDF }
            let document = StudyDocument(name: url.lastPathComponent, byteCount: bytes.count)
            plan.document = document
            plan.importFingerprint = try TrainingImportSelection.fingerprint(plan)
            plan.pendingPDFData = bytes
            return plan
        }.value
    }

    func installTrainingPlan(_ plan: TrainingPlan, activate: Bool = true) throws {
        var library = data.training ?? TrainingLibrary()
        guard library.canAddPlan else { throw TrainingError.invalidPlan }
        guard StudyFiles.documents(in: data).reduce(0, { $0 + $1.byteCount }) + (plan.document?.byteCount ?? 0) <= StudyFiles.maximumLibraryBytes else { throw StudyFileError.libraryFull }
        let changes = plan.pendingGuideChanges
        var installed = plan
        installed.pendingGuideChanges = nil
        _ = try changes.map { updates in
            guard let program = installed.program else { throw TrainingGuideError.invalid }
            library.technicalGuides = try updates.validate(known: TrainingGuideImport.exercises(program),
                existing: library.technicalGuides, fullDecode: false)
        }
        try TrainingPlanSelection.install(installed, activate: activate, library: &library)
        try TrainingGuideFiles.stage(changes?.assets ?? [], in: documentsDirectory)
        guard change({ $0.training = library }) else { throw BackupError.invalidData }
    }

    func saveTrainingImport(_ plan: TrainingPlan, decision: TrainingImportSelection.Decision) async throws -> UUID {
        guard !locked, !isRestoring, !isLoading else { throw BackupError.invalidData }
        var library = data.training ?? TrainingLibrary()
        let id = try TrainingImportSelection.save(plan, decision: decision, library: &library)
        if case .useExisting = decision { return id }
        guard let document = plan.document, let bytes = plan.pendingPDFData, document.byteCount == bytes.count else {
            throw TrainingError.invalidPlan
        }
        var candidate = data
        candidate.training = library
        guard StudyFiles.documents(in: candidate).reduce(0, { $0 + $1.byteCount }) <= StudyFiles.maximumLibraryBytes else {
            throw StudyFileError.libraryFull
        }
        var changes = plan.pendingGuideChanges
        if case .distinct = decision, var updates = changes {
            let existing = Set((library.technicalGuides?.guides ?? []).map(\.id))
            updates.guides.removeAll { existing.contains($0.id) }
            updates.remove = nil
            let references = Set(updates.guides.flatMap { ($0.media ?? []).map(\.assetID) })
            updates.assets = updates.assets?.filter { references.contains($0.id) }
            changes = updates.guides.isEmpty ? nil : updates
        }
        if let changes {
            library.technicalGuides = try changes.validate(known: TrainingIdentity.allExercises(library),
                existing: library.technicalGuides, fullDecode: false)
        }
        try library.validate()
        try TrainingGuideFiles.stage(changes?.assets ?? [], in: documentsDirectory)
        try FileManager.default.createDirectory(at: documentsDirectory, withIntermediateDirectories: true)
        try bytes.write(to: StudyFiles.url(for: document.id, directory: documentsDirectory),
                        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        guard change({ $0.training = library }), await flushWorkoutChanges() else { throw BackupError.invalidData }
        return id
    }

    func guideMedia(_ asset: TrainingGuideAsset) async throws -> Data {
        guard !locked, !isRestoring, data.training?.technicalGuides?.assets[asset.id] == asset else {
            throw TrainingGuideError.missingMedia
        }
        let directory = documentsDirectory
        return try await Task.detached(priority: .utility) { try TrainingGuideFiles.read(asset, in: directory) }.value
    }

    func applyTrainingGuidePatch(_ changes: TrainingGuideChanges, expected: TrainingGuideLibrary?) async throws -> Bool {
        guard !locked, !isRestoring, !isLoading else { throw BackupError.invalidData }
        var library = data.training ?? .init()
        guard library.technicalGuides == expected else { throw TrainingGuideError.invalid }
        library.technicalGuides = try changes.validate(known: TrainingIdentity.allExercises(library),
            existing: expected, fullDecode: false)
        try library.validate()
        try TrainingGuideFiles.stage(changes.assets ?? [], in: documentsDirectory)
        guard change({ $0.training = library }) else { throw BackupError.invalidData }
        return await flushWorkoutChanges()
    }

    func activateTrainingPlan(_ planID: UUID, weekID: String? = nil) async throws {
        guard !locked, !isRestoring, !isLoading else { throw BackupError.invalidData }
        var library = data.training ?? TrainingLibrary()
        try TrainingPlanSelection.activate(planID: planID, weekID: weekID, confirmed: true, library: &library)
        guard change({ $0.training = library }), await flushWorkoutChanges() else { throw BackupError.invalidData }
    }

    func archiveTrainingPlan(_ planID: UUID) async throws {
        guard !locked, !isRestoring, !isLoading else { throw BackupError.invalidData }
        var library = data.training ?? TrainingLibrary()
        try TrainingPlanSelection.archive(planID: planID, confirmed: true, library: &library)
        guard change({ $0.training = library }), await flushWorkoutChanges() else { throw BackupError.invalidData }
    }

    @discardableResult func saveTraining(_ session: TrainingSession, tips: [String: String], event: CalendarItem?, historicalEdit: Bool = false) -> Bool {
        guard !deletedTrainingIDs.contains(session.id) else { error = "Questo allenamento è stato eliminato. Le modifiche non sono state salvate."; return false }
        var library = data.training ?? TrainingLibrary()
        var session = session
        for index in session.exercises.indices {
            TrainingSetTemplate.rememberWarmupFractions(in: &session.exercises[index].sets)
        }
        let previous = library.sessions.first { $0.id == session.id }
        if let captured = previous?.prescriptionSnapshot, session.prescriptionSnapshot != captured {
            error = "La prescrizione originale della sessione è protetta. Riapri l’allenamento senza riscrivere lo snapshot."
            return false
        }
        if let previous, session.sleepContext != previous.sleepContext {
            error = "Il contesto Salute all’avvio della seduta non può essere riscritto."
            return false
        }
        let correctingHistory = historicalEdit || previous?.end != nil
        let earned = correctingHistory ? [] : TrainingRecords.newAchievements(session: session, previous: previous, library: library, profile: data.strengthProfile)
        if !earned.isEmpty { library.achievements = TrainingRecords.retainingHistory((library.achievements ?? []) + earned) }
        if let index = library.sessions.firstIndex(where: { $0.id == session.id }) { library.sessions[index] = session }
        else { library.sessions.append(session) }
        if correctingHistory { library.achievements = TrainingRecords.reconciled(library: library, profile: data.strengthProfile) }
        for (key, value) in tips { library.tips[key] = value }
        do { try library.validate() }
        catch { self.error = "Controlla carichi e ripetizioni prima di salvare. I dati precedenti sono conservati."; return false }
        return change { data in
            data.training = library
            // An abandoned workout keeps its link for reference, but must not update event timing.
            // A history opened from another event must never inherit that event.
            if session.wasAbandoned != true, let eventID = session.calendarEventID,
               let event = data.records[eventID]?.snapshot ?? (event?.id == eventID ? event : nil) {
                let existing = data.records[event.id]
                let record = existing ?? EventRecord(id: event.id, snapshot: event)
                data.records[event.id] = TrainingTiming.merging(session, previous: existing == nil ? nil : previous, into: record)
            }
        }
    }

    func flushWorkoutChanges() async -> Bool { await writer.flush() }

    func saveTrainingConcern(_ concern: TrainingConcern, expected: TrainingConcern?) async throws -> (concern: TrainingConcern, persisted: Bool) {
        guard !locked, !isLoading, !isRestoring else { throw TrainingConcerns.ConcernError.unavailable }
        let saved = try TrainingConcerns.saving(concern, expected: expected, in: data.training ?? .init())
        guard change({ $0.training = saved.library }) else { throw TrainingConcerns.ConcernError.unavailable }
        return (saved.concern, await flushWorkoutChanges())
    }

    func deleteTrainingConcern(_ expected: TrainingConcern) async throws -> Bool {
        guard !locked, !isLoading, !isRestoring else { throw TrainingConcerns.ConcernError.unavailable }
        let library = try TrainingConcerns.removing(expected, from: data.training ?? .init())
        guard change({ $0.training = library }) else { throw TrainingConcerns.ConcernError.unavailable }
        return await flushWorkoutChanges()
    }

    func deleteTraining(_ expected: TrainingSession) async throws -> String {
        guard !locked, !isLoading, !isRestoring else { throw TrainingHistory.HistoryError.unavailable }
        let next = try TrainingHistory.removing(expected, from: data)
        guard change({ $0 = next }) else { throw BackupError.invalidData }
        deletedTrainingIDs.insert(expected.id)
        await WorkoutRuntime.stop(sessionID: expected.id)
        guard await flushWorkoutChanges() else {
            return "Allenamento rimosso in memoria, ma il salvataggio su disco va riprovato nelle Impostazioni. Tieni Pivot aperto."
        }
        let report = TrainingReportFiles.url(for: expected.id, directory: directory.appendingPathComponent("TrainingReports", isDirectory: true))
        do {
            if FileManager.default.fileExists(atPath: report.path) { try FileManager.default.removeItem(at: report) }
        } catch {
            return "Allenamento eliminato. Non sono riuscito a rimuovere la vecchia copia PDF interna; le copie già condivise restano comunque fuori da Pivot."
        }
        return "Allenamento eliminato. Progressi e rank aggiornati; evento nel Calendario conservato. Le copie PDF già condivise non vengono cancellate."
    }

    func trainingExportURL(_ session: TrainingSession) async throws -> URL {
        guard !locked, !isRestoring else { throw BackupError.invalidData }
        let library = data.training ?? TrainingLibrary()
        guard let saved = library.sessions.first(where: { $0.id == session.id }), saved.end != nil else { throw TrainingReportPDF.ExportError.unfinished }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--report-failure-test"), !reportFailureInjected {
            reportFailureInjected = true
            throw CocoaError(.fileWriteOutOfSpace)
        }
        #endif
        // Reports are derived from the saved session, not a stale view copy.
        // They stay on disk across launches and can be regenerated from backup.
        let destination = TrainingReportFiles.url(for: saved.id, directory: directory.appendingPathComponent("TrainingReports", isDirectory: true))
        return try TrainingReportPDF.write(sessions: [saved], library: library, title: "Diario allenamento", destination: destination)
    }
    func trainingWeekExportURL(containing date: Date) async throws -> URL {
        let library = data.training ?? TrainingLibrary()
        let interval = TrainingReports.week(containing: date)
        let sessions = TrainingReports.performed(in: interval, library: library)
        guard !sessions.isEmpty else { throw TrainingReportPDF.ExportError.empty }
        return try TrainingReportPDF.write(sessions: sessions, library: library, title: "Riepilogo settimanale", interval: interval)
    }

    func incomeExcelURL(year: Int) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Registro-Pivot-\(year).xlsx")
        let snapshot = data
        return try await Task.detached(priority: .utility) {
            try LedgerExcel.make(data: snapshot, year: year).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return url
        }.value
    }

    func record(for event: CalendarItem) -> EventRecord {
        data.records[event.id] ?? EventRecord(id: event.id, snapshot: event)
    }
    func rule(for event: CalendarItem) -> EventRule { EventRule.effective(for: event, data: data) }
    func saveRecord(_ record: EventRecord) {
        var updated = record
        updated.updatedAt = Date()
        change { $0.records[updated.id] = updated }
    }
}
