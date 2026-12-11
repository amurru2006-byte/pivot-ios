import SwiftUI
import UIKit

private struct OnlineCoachReview: Identifiable {
    let snapshot: CoachV8Snapshot
    let originalMessage: String
    var rewrite: CoachRewriteDraft? = nil
    var id: String { snapshot.request.requestID }
}

struct CoachView: View {
    var contextEventID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: PivotStore
    @EnvironmentObject private var calendar: CalendarService
    @EnvironmentObject private var coachModel: LocalCoachService
    @EnvironmentObject private var agenda: AgendaService
    @State private var input = ""
    @State private var historyDay = Date()
    @State private var deleteHistory = false
    @State private var message: String?
    @State private var applyingID: UUID?
    @State private var isPlanning = false
    @State private var turnTask: Task<Void, Never>?
    @State private var turnGeneration = 0
    @State private var responseRecord: EventRecord?
    @State private var returnHomeAfterResponse = false
    @StateObject private var dictation = DictationService()
    @StateObject private var onlineCoach = OnlineCoachService()
    @State private var useLocal = false
    @State private var calendarScope: CoachCalendarScope = .today
    @State private var onlineReview: OnlineCoachReview?
    @State private var approvedReviewAwaitingDismissal: OnlineCoachReview?
    @State private var lastAuthorizedRequest: CoachV8Request?
    @State private var showOnlineData = false
    @State private var calendarDraft: CoachSavedCalendarDraft?
    #if DEBUG && targetEnvironment(simulator)
    @State private var mutationAudit: String?
    #endif
    @State private var reuseText: String?
    @State private var confirmReuse = false
    @FocusState private var composerFocused: Bool
    @State private var originalDictation: String?
    @Environment(\.scenePhase) private var scenePhase
    @State private var dictationComposer = DictationTextComposer()
    private var reviews: [WorkoutReview] { (store.data.workoutReviews ?? []).filter { !$0.dismissed && !$0.resolved } }
    private var contextEvent: CalendarItem? { agenda.planned.first { $0.id == contextEventID } }
    private var state: CoachState { store.data.coachState }
    private var todayMessages: [CoachMessage] { state.messages.filter { $0.dayKey == PivotDate.key(historyDay) } }
    private var missed: [CalendarItem] {
        Array(agenda.planned.filter {
            !$0.isAllDay && $0.occurs(on: Date()) && $0.end <= Date() && (store.data.records[$0.id]?.status ?? .pending) != .completed
                && (store.data.records[$0.id]?.status ?? .pending) != .partial
        }.suffix(4))
    }

    var body: some View {
        PivotScreen {
            PivotHeader(title: "Parla con Pivot", subtitle: "Racconta cosa è cambiato. Decidi tu cosa applicare.")
            onlineStatusCard
            NavigationLink { CoachDocumentsView() } label: {
                Label("Foto e documenti", systemImage: "paperclip").frame(maxWidth: .infinity)
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-documents")
            let agendaReport = CoachAgendaSignals.report(events: calendar.events, data: store.data, now: Date(), calendarAccess: calendar.hasAccess)
            if !agendaReport.signals.isEmpty || agendaReport.coverage != .observedToday {
                PivotCard(tint: PivotTheme.amber) {
                    Label("Da valutare nell’agenda", systemImage: "calendar.badge.exclamationmark").font(.headline)
                    Text(agendaReport.disclosure).font(.caption).foregroundStyle(PivotTheme.muted)
                        .accessibilityIdentifier("coach-agenda-coverage")
                    if let count = agendaReport.countDisclosure { Text(count).font(.caption).accessibilityIdentifier("coach-agenda-signal-count") }
                    Text("Nessun impegno è dedotto saltato e nessuna modifica è stata applicata.").font(.caption)
                    ForEach(agendaReport.signals) { signal in
                        Text(signal.explanation).font(.subheadline)
                        Button("Discuti questa situazione") {
                            guard CoachAgendaSignals.isCurrent(signal, events: calendar.events, data: store.data, now: Date(), calendarAccess: calendar.hasAccess) else {
                                message = "L’agenda è cambiata. Controlla le osservazioni aggiornate prima di discuterne."; return
                            }
                            input = signal.prompt; composerFocused = true
                        }
                            .frame(minHeight: 44).disabled(isPlanning || store.locked)
                    }
                }
            }
            NavigationLink { PersonalForecastView() } label: {
                Label("Previsioni personali", systemImage: "sparkles").frame(maxWidth: .infinity)
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-predictions")
            NavigationLink { CoachMemoriesView() } label: {
                Label("Preferenze di Pivot", systemImage: "brain.head.profile").frame(maxWidth: .infinity)
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-memories")
            NavigationLink { CalendarMutationHistoryView() } label: {
                Label("Storico modifiche al Calendario", systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity)
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-calendar-history")
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--conversation-continuity-test") {
                Text(isPlanning || store.isSaving ? "Salvataggio conversazione in corso" : "Conversazione salvata")
                    .accessibilityIdentifier("coach-persistence-status")
            }
            if ProcessInfo.processInfo.arguments.contains("--interaction-test"), ProcessInfo.processInfo.arguments.contains("--calendar-mutations-test"),
               UUID(uuidString: ProcessInfo.processInfo.environment["PIVOT_QA_COACH_ACTION_ID"] ?? "") != nil {
                Button("Verifica dati QA") {
                    mutationAudit = "\(calendar.events.count) eventi · \(store.data.income.count) attività · \(store.data.payments.count) incassi · \(store.data.payments.reduce(0) { $0 + $1.amountCents }) ricevuti · \(store.data.income.reduce(0) { $0 + $1.outstandingCents }) da incassare · \((store.data.calendarActionArchive ?? []).filter { $0.status == .restorationPrepared }.count) ripristini incompleti · " + calendar.events.map(\.title).sorted().joined(separator: ", ")
                }.accessibilityIdentifier("calendar-mutation-audit")
                Button("Simula modifica esterna QA") {
                    Task { await calendar.toggleExternalMutationFixture(); mutationAudit = "Modifica esterna QA simulata" }
                }.accessibilityIdentifier("calendar-external-change-audit")
                Button("Verifica protezione ripristino QA") {
                    let identity = store.data.installationID, revision = store.data.updatedAt
                    guard store.beginCalendarMutation() else { mutationAudit = "Interblocco QA non acquisito"; return }
                    Task {
                        await store.restore(URL(fileURLWithPath: "/pivot-synthetic-nonexistent-backup"))
                        let blocked = store.calendarMutationInProgress && !store.isRestoring
                            && store.data.installationID == identity && store.data.updatedAt == revision
                            && store.error == "Attendi la conclusione della modifica al Calendario prima di ripristinare un backup."
                        store.error = nil; store.endCalendarMutation()
                        mutationAudit = blocked ? "Ripristino QA bloccato prima della lettura; dati invariati" : "Protezione ripristino QA fallita"
                    }
                }.accessibilityIdentifier("calendar-restore-interlock-audit")
                if let mutationAudit { Text(mutationAudit).accessibilityIdentifier("calendar-mutation-audit-result") }
                if ProcessInfo.processInfo.arguments.contains("--linked-travel-test") {
                    Button("Prepara proposta viaggio QA") { prepareLinkedTravelFixture() }
                        .accessibilityIdentifier("linked-travel-prepare-qa")
                    Text("\((store.data.calendarActivityLinks ?? []).count) collegamenti · " + linkedTravelFixtureStatus)
                        .accessibilityIdentifier("linked-travel-audit")
                }
            }
            #endif
            if store.data.actualWorkoutDraft != nil { WorkoutChatCard() }
            ForEach(reviews) { review in
                PivotCard(tint: PivotTheme.blue) {
                    Label("È l’allenamento del giorno?", systemImage: "figure.strengthtraining.traditional").font(.headline)
                    Text("Da Salute: \(PivotDate.shortDate(review.workout.start)) · \(PivotDate.time(review.workout.start))–\(PivotDate.time(review.workout.end)) · \(ActivityTiming.duration(review.workout.durationSeconds))").font(.subheadline)
                    Text("Il tipo indica una sessione strutturata; non deduco automaticamente lo sforzo o la colazione.").font(.caption).foregroundStyle(PivotTheme.muted)
                    ForEach(agenda.planned.filter { review.eventIDs.contains($0.id) }) { event in
                        Button("Sì, è ‘\(event.title)’") { prepareActual(event, workout: review.workout, start: review.workout.start) }.buttonStyle(PivotPrimaryButton()).disabled(store.data.actualWorkoutDraft != nil)
                    }
                    Button("No, è un’altra attività") {
                        store.change { data in
                            if let index = data.workoutReviews?.firstIndex(where: { $0.id == review.id }) { data.workoutReviews?[index].dismissed = true }
                            var coach = data.coachState; coach.messages.append(.init(dayKey: PivotDate.key(Date()), role: .user, text: "L’attività Salute delle \(PivotDate.time(review.workout.start)) non è l’allenamento programmato.", healthDerived: true)); data.coachState = coach
                        }
                    }.buttonStyle(PivotSecondaryButton())
                }
            }
            let missingCardio = WorkoutContext.missingCardioInPlanned(events: agenda.planned, data: store.data, now: Date())
            if !missingCardio.isEmpty {
                PivotCard {
                    Label("Cardio da chiarire", systemImage: "figure.walk").font(.headline)
                    Text("Il cardio previsto non risulta completato. Lo hai fatto senza Apple Watch, vuoi recuperarlo o è saltato? Una camminata breve non lo sostituisce automaticamente.").font(.subheadline)
                    ForEach(missingCardio) { event in
                        Button(event.title + " · segna l’esito") { responseRecord = store.record(for: event) }.buttonStyle(PivotSecondaryButton())
                    }
                }
            }
            if let event = contextEvent {
                PivotCard(tint: Color(calendarItem: event)) {
                    Label(event.kind.label, systemImage: event.kind.icon).foregroundStyle(Color.readableCalendar(event)).font(.caption)
                    Text(event.end <= Date() ? "Com’è andata ‘\(event.title)’?" : event.title).font(.headline)
                    Text(event.timeSummary).font(.caption).foregroundStyle(PivotTheme.muted)
                    if event.end <= Date() {
                        HStack {
                            ForEach([Completion.completed, .partial, .skipped], id: \.self) { outcome in
                                Button(outcome.label) { var value = store.record(for: event); value.status = outcome; responseRecord = value }
                                    .buttonStyle(PivotSecondaryButton())
                            }
                        }
                    }
                    Button { responseRecord = store.record(for: event) } label: { Label("Apri i dettagli dell’attività", systemImage: "slider.horizontal.3") }.buttonStyle(PivotSecondaryButton())
                }
            }

            if !state.pendingCalendarChanges.isEmpty { pendingSection }

            if !missed.isEmpty && contextEventID == nil {
                DisclosureGroup("Attività da recuperare · \(missed.count)") {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeading(title: "Da recuperare?")
                    ForEach(missed) { event in
                        Button { send("Voglio recuperare \(event.title)", targetID: event.id) } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Label(event.title, systemImage: event.kind.icon).lineLimit(2)
                                    Text(event.timeSummary).font(.caption)
                                }
                                Spacer(); Image(systemName: "arrow.up.right.circle.fill")
                            }
                        }.buttonStyle(PivotSecondaryButton())
                    }
                }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "Conversazione")
                DisclosureGroup(DisplayDate.label(historyDay, format: "d MMMM")) { DaySelector(day: $historyDay) }.font(.caption).foregroundStyle(PivotTheme.muted)
                if todayMessages.isEmpty {
                    Text("Puoi scrivere o dettare: “Sono andato in palestra alle 5:50 AM oggi”. Ti chiederò gli orari che mancano prima di cambiare qualcosa.").font(.subheadline).foregroundStyle(PivotTheme.muted)
                } else {
                    ForEach(todayMessages) { item in bubble(item) }
                }
                if !todayMessages.isEmpty {
                    Button("Elimina la conversazione di questo giorno", role: .destructive) { deleteHistory = true }.font(.caption)
                }
            }

            if !state.options.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading(title: "Soluzioni verificate")
                    ForEach(state.options) { option in optionCard(option) }
                }
            }

            PivotCard {
                if let id = state.focusedCalendarDraftID,
                   let focused = state.calendarDrafts?.first(where: { $0.id == id && CoachConversationFocus.eligible($0, state: state, dayKey: PivotDate.key(Date())) }) {
                    Label("Stai continuando: " + (focused.draft.title.isEmpty ? "Nuovo impegno" : focused.draft.title), systemImage: "text.bubble")
                        .font(.subheadline).accessibilityIdentifier("coach-focused-draft")
                    Button("Nuovo argomento") { clearDraftFocus() }.frame(minHeight: 44)
                        .disabled(isPlanning).accessibilityIdentifier("coach-clear-draft-focus")
                }
                TextField(dictation.isListening ? "Ti ascolto…" : "Scrivi o detta cosa è cambiato…", text: $input, axis: .vertical)
                    .focused($composerFocused)
                    .accessibilityIdentifier("coach-message-input")
                    .lineLimit(2...6).padding(12).background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 14))
                if let id = state.focusedPlanningSessionID,
                   let plan = state.planningSessions?.first(where: { $0.id == id }) {
                    Label("Piano in corso: " + plan.sourceTitles, systemImage: "calendar.badge.clock")
                        .font(.subheadline).accessibilityIdentifier("coach-focused-planning")
                    Button("Nuovo argomento") { clearDraftFocus() }.frame(minHeight: 44)
                        .disabled(isPlanning).accessibilityIdentifier("coach-clear-planning-focus")
                }
                HStack {
                    Button {
                        if dictation.isListening { finishDictation() }
                        else {
                            dictationComposer.begin(currentText: input)
                            Task { await dictation.start(contextualPhrases: dictationContext) }
                        }
                    } label: { Label(dictation.isListening ? "Termina" : "Detta", systemImage: dictation.isListening ? "stop.circle.fill" : "mic.fill") }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-dictation")
                    Button { dictation.stop(); send(input) } label: { Label("Invia", systemImage: "arrow.up") }
                    .accessibilityIdentifier("coach-send")
                    .buttonStyle(PivotPrimaryButton()).disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.locked || coachModel.isGenerating || isPlanning)
                }
                if isPlanning { ProgressView("Controllo il programma…").accessibilityIdentifier("coach-planning-progress") }
                if onlineCoach.canUseConversation && !useLocal {
                    Button("Riordina testo") { startRewrite() }
                        .disabled(isPlanning || dictation.isListening || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("coach-rewrite")
                }
                if let originalDictation {
                    Button("Ripristina testo originale") { input = originalDictation; self.originalDictation = nil }
                        .disabled(isPlanning || dictation.isListening)
                        .accessibilityIdentifier("coach-rewrite-undo")
                }
                if dictation.isListening { Text("Dettatura attiva · continua anche dopo una pausa; controlla il testo prima di inviare").font(.caption).foregroundStyle(PivotTheme.accent) }
                if let status = dictation.message { Text(status).font(.caption).foregroundStyle(PivotTheme.amber) }
                if coachModel.isGenerating {
                    HStack {
                        ProgressView()
                        Text("L’AI locale valuta le soluzioni verificate…").font(.caption)
                        Spacer()
                        Button("Interrompi") { coachModel.stop() }.font(.caption)
                    }
                }
            }
            if let message { Label(message, systemImage: "info.circle.fill").font(.subheadline).foregroundStyle(PivotTheme.amber) }
            DisclosureGroup("Modello locale e sicurezza") {
                modelCard
                Text("Le proposte restano locali. Il Calendario cambia solo dopo la tua conferma finale.").font(.caption).foregroundStyle(PivotTheme.muted)
            }.font(.subheadline)
        }
        .navigationTitle("Coach")
        .onChange(of: dictation.transcript) { _, value in if !value.isEmpty { input = dictationComposer.apply(transcript: value, to: input) } }
        .onChange(of: scenePhase) { _, phase in
            // Permission dialogs temporarily make the scene inactive. Let the
            // request finish; actual backgrounding or leaving still cancels it.
            if phase == .background || (phase == .inactive && dictation.isListening) { dictation.stop() }
            if phase == .background { cancelTurn() }
        }
        .onAppear { onlineCoach.reload() }
        .onChange(of: state.memories) { _, _ in
            store.onlineConversationPermission.revoke(); cancelTurn(); lastAuthorizedRequest = nil
        }
        .onChange(of: calendarScope) { _, _ in
            // The earlier permission covered a narrower dataset. Even a
            // conversation-level opt-in cannot silently authorize a wider one.
            store.onlineConversationPermission.revoke(); cancelTurn(); lastAuthorizedRequest = nil
        }
        .onChange(of: store.isRestoring) { _, restoring in
            if restoring { cancelTurn(); lastAuthorizedRequest = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: OnlineCoachService.settingsChanged)) { _ in
            store.onlineConversationPermission.revoke(); cancelTurn(); onlineCoach.reload()
        }
        .onDisappear { dictation.stop(); coachModel.pauseAndUnload(); cancelTurn() }
        .toolbar { Button { Task { await calendar.refresh(settings: store.data.settings) } } label: { Image(systemName: "arrow.clockwise") } }
        .sheet(item: $responseRecord, onDismiss: {
            if returnHomeAfterResponse { returnHomeAfterResponse = false; dismiss() }
        }) { record in
            NavigationStack { EventDetailView(event: record.snapshot, initial: record, rule: store.rule(for: record.snapshot), onSaved: { returnHomeAfterResponse = true }) }.presentationDragIndicator(.visible)
        }
        .sheet(item: $onlineReview, onDismiss: sendApprovedReviewAfterDismissal) { review in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Autorizza questa conversazione").font(.headline)
                        Text("Questo messaggio, il suo eventuale riordino e i successivi messaggi online di oggi useranno le categorie di dati indicate sotto, senza chiedere conferma ogni volta. Vale finché Pivot resta in esecuzione; puoi interrompere gli invii diretti dal Coach. Le modifiche al calendario richiedono sempre una conferma separata.")
                            .font(.subheadline)
                        CoachCloudDisclosure(request: review.snapshot.request, localDocumentContextExcluded: review.snapshot.localDocumentContextExcluded)
                        Button("Autorizza conversazione e invia") { sendReviewed(review) }
                            .buttonStyle(PivotPrimaryButton()).accessibilityIdentifier("coach-online-approve")
                        Button("Annulla e modifica") { onlineReview = nil }
                            .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-online-review-cancel")
                    }.padding()
                }.navigationTitle("Prima dell’invio")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { onlineReview = nil } } }
            }.interactiveDismissDisabled(false)
        }
        .sheet(isPresented: $showOnlineData) {
            NavigationStack {
                ScrollView {
                    if let request = lastAuthorizedRequest {
                        CoachCloudDisclosure(request: request).padding()
                    } else {
                        Text("Nessuna richiesta autorizzata in questa schermata. Il primo invio ti mostrerà il messaggio e i dati inclusi.").padding()
                    }
                }.navigationTitle("Ultima richiesta autorizzata")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Chiudi") { showOnlineData = false } } }
            }
        }
        .sheet(item: $calendarDraft) { savedDraft in
            CoachCalendarDraftView(draft: savedDraft.draft, savedDraftID: savedDraft.id, initialCalendarID: savedDraft.calendarID,
                sourceMessage: state.messages.first(where: { $0.id == savedDraft.userMessageID })?.text ?? "",
                initialOptions: savedDraft.creationOptions ?? .init(), initialNeedsVerification: savedDraft.creationNeedsVerification == true) { event, existing in
                let text = existing ? "Questo impegno era già presente: non ne ho creata un'altra copia." : "Impegno creato nel Calendario: \(event.title)."
                let saved = store.change { data in
                    _ = CoachDraftStore.markCreated(id: savedDraft.id, eventID: event.id, calendarID: event.calendarIdentifier, data: &data)
                    data.coachState.messages.append(.init(dayKey: PivotDate.key(Date()), role: .coach, text: text, onlineHistoryEligible: false))
                }
                message = saved ? text : text + " Non riesco ancora a salvare il resoconto in Pivot."
                calendarDraft = nil
            }
        }
        .confirmationDialog("Eliminare questa conversazione? Anche il resoconto non la includerà più.", isPresented: $deleteHistory, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                let key = PivotDate.key(historyDay)
                store.change { data in
                    var coach = data.coachState
                    if coach.calendarDrafts?.contains(where: { $0.id == coach.focusedCalendarDraftID && $0.dayKey == key }) == true {
                        coach.focusedCalendarDraftID = nil; coach.omitPreviousDraft = true
                    }
                    coach.planningSessions?.removeAll { $0.dayKey == key }
                    if let id = coach.focusedPlanningSessionID, coach.planningSessions?.contains(where: { $0.id == id }) != true { coach.focusedPlanningSessionID = nil }
                    coach.messages.removeAll { $0.dayKey == key }; coach.calendarDrafts?.removeAll { $0.dayKey == key }; coach.calendarBatches?.removeAll { $0.dayKey == key }; data.coachState = coach
                }
                if key == PivotDate.key(Date()) { store.onlineConversationPermission.revoke() }
            }
        }
        .confirmationDialog("Hai già del testo da inviare. Come vuoi riutilizzare il messaggio?", isPresented: $confirmReuse, titleVisibility: .visible) {
            Button("Sostituisci il testo") { if let reuseText { input = reuseText; originalDictation = nil; composerFocused = true }; reuseText = nil }
            Button("Aggiungi in fondo") { if let reuseText { input += "\n" + reuseText; originalDictation = nil; composerFocused = true }; reuseText = nil }
            Button("Annulla", role: .cancel) { reuseText = nil }
        }
    }
    #if DEBUG && targetEnvironment(simulator)
    private var linkedTravelFixtureStatus: String {
        guard let link = store.data.calendarActivityLinks?.first,
              let activity = calendar.events.first(where: { CalendarSnapshotMatch.identity(link.activity, $0) }),
              let travel = calendar.events.first(where: { CalendarSnapshotMatch.identity(link.travel, $0) }) else { return "da verificare" }
        return CalendarSnapshotMatch.revision(link.activity, activity) && CalendarSnapshotMatch.revision(link.travel, travel)
            && CalendarSnapshotMatch.instant(activity.start, travel.end) ? "sincronizzato" : "da verificare"
    }
    private func prepareLinkedTravelFixture() {
        guard ProcessInfo.processInfo.arguments.contains("--linked-travel-test"),
              let main = calendar.events.first(where: { $0.eventIdentifier == "mutation-qa-1" }),
              let trip = calendar.events.first(where: { $0.eventIdentifier == "mutation-qa-2" }) else { return }
        var options = CalendarCreationOptions(); options.location = main.location
        options.travel = .init(minutes: 20, origin: "Partenza QA")
        let id = UUID(uuidString: "AAAA0000-0000-0000-0000-000000000002")!
        var next = store.data
        guard CalendarActivityLinks.capture(id: id, receipt: .init(activity: main, travel: trip), options: options, data: &next, now: Date()) else { return }
        if ProcessInfo.processInfo.arguments.contains("--planning-logistics-test") {
            _ = store.change { $0.calendarActivityLinks = next.calendarActivityLinks }
            return
        }
        let message = CoachMessage(dayKey: PivotDate.key(Date()), role: .coach, text: "Proposta viaggio QA")
        var after = main; after.start = after.start.addingTimeInterval(7200); after.end = after.end.addingTimeInterval(7200)
        let action = CoachCalendarMutation(kind: .update, source: main, after: after)
        let batch = CoachCalendarBatch(messageID: message.id, dayKey: message.dayKey, createdAt: Date(), actions: [action])
        next.coachState.messages.append(message)
        var batches = next.coachState.calendarBatches ?? []; batches.append(batch); next.coachState.calendarBatches = batches
        _ = store.change { $0 = next }
    }
    #endif

    private var onlineStatusCard: some View {
        PivotCard(tint: PivotTheme.blue) {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--calendar-travel-test") {
                Text("\(calendar.events.count) eventi · \(calendar.events.filter { $0.title == "Spostamento" }.count) spostamenti · \(store.data.income.count) incassi")
                    .font(.caption).accessibilityIdentifier("creation-events-audit")
            }
            #endif
            Label(onlineCoach.canUseConversation && !useLocal ? "AI online" : "Base locale", systemImage: onlineCoach.canUseConversation && !useLocal ? "network" : "iphone")
                .font(.headline).accessibilityIdentifier("coach-online-mode")
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("--online-coach-review-test") ||
               ProcessInfo.processInfo.arguments.contains("--online-coach-privacy-locked-test") {
                Text("Richieste sintetiche: \(onlineCoach.interactionRequestCount)")
                    .accessibilityIdentifier("coach-online-fixture-requests")
            }
            #endif
            if onlineCoach.canUseConversation && !useLocal {
                Text("Chat, bozze, modifiche e cancellazioni da confermare. Per recuperare fino a tre attività puoi discutere giorni e fascia: l’AI interpreta la richiesta, Pivot confronta gli spazi reali. I viaggi collegati richiedono una verifica separata.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
                Picker("Contesto calendario", selection: $calendarScope) {
                    ForEach(CoachCalendarScope.allCases) { scope in Text(scope.label).tag(scope) }
                }.pickerStyle(.menu).accessibilityIdentifier("coach-calendar-scope")
                Button("Dati inviati") { showOnlineData = true }
                    .accessibilityIdentifier("coach-online-data")
                if store.onlineConversationPermission.allows(dayKey: PivotDate.key(Date())) {
                    Text("Invii diretti autorizzati per questa conversazione.").font(.caption).foregroundStyle(PivotTheme.accent)
                        .accessibilityIdentifier("coach-online-conversation-authorized")
                    Button("Interrompi invii diretti") { store.onlineConversationPermission.revoke(); cancelTurn() }
                        .accessibilityIdentifier("coach-online-revoke")
                }
            }
            if onlineCoach.canUseConversation, let failure = onlineCoach.failure {
                Text(failure.errorDescription ?? "AI online non disponibile").font(.subheadline)
                    .accessibilityIdentifier("coach-online-error")
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if let label = failure.timingLabel(at: context.date) {
                        Text(label).font(.subheadline.monospacedDigit()).accessibilityIdentifier("coach-online-countdown")
                    }
                }
                if let retryAt = failure.retryAt, retryAt > Date() {
                    Text("Orario per riprovare: " + DisplayDate.label(retryAt, format: "d MMM · HH:mm"))
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                    Button("Avvisami quando posso riprovare") { Task { await onlineCoach.notifyWhenRetryIsPossible() } }
                        .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-online-notify")
                }
            }
            if onlineCoach.canUseConversation {
                Button(useLocal ? "Usa AI online" : "Continua con la base locale") {
                    store.onlineConversationPermission.revoke(); useLocal.toggle(); cancelTurn()
                }
                    .buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-online-local-toggle")
                Text("La base locale usa le regole di pianificazione disponibili; non ha la stessa comprensione della conversazione online.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            } else {
                Text(OnlineCoachService.localOnlyExplanation)
                    .font(.caption).foregroundStyle(PivotTheme.muted)
                    .accessibilityIdentifier("coach-cloud-local-only")
            }
            NavigationLink { OnlineCoachSettingsView() } label: { Label("AI online e privacy", systemImage: "lock.shield") }
                .accessibilityIdentifier("coach-online-settings")
            if let status = onlineCoach.configurationMessage { Text(status).font(.caption).foregroundStyle(PivotTheme.muted) }
        }
    }

    private var dictationContext: [String] {
        var values = ["Pivot", "palestra", "allenamento", "sonno", "sveglia", "calendario", "università", "ripetizioni"]
        values.append(contentsOf: store.data.clients.map(\.name))
        values.append(contentsOf: calendar.choices.map(\.title))
        values.append(contentsOf: agenda.planned.filter { abs($0.start.timeIntervalSinceNow) < 14 * 86_400 }.map(\.title))
        var seen = Set<String>()
        return values.compactMap { value in
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { return nil }
            return clean
        }.prefix(100).map { $0 }
    }

    private var pendingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: "Da applicare al Calendario", detail: "\(state.pendingCalendarChanges.count)")
            ForEach(state.pendingCalendarChanges) { change in
                PivotCard(tint: PivotTheme.amber) {
                    Label(change.move.source.title, systemImage: "calendar.badge.clock").font(.headline).foregroundStyle(PivotTheme.amber)
                    Text("Prima: \(PivotDate.shortDate(change.move.source.start)) · \(PivotDate.time(change.move.source.start))–\(PivotDate.time(change.move.source.end))")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                    Text("Dopo: \(PivotDate.shortDate(change.move.proposedStart)) · \(PivotDate.time(change.move.proposedStart))–\(PivotDate.time(change.move.proposedEnd))")
                        .font(.subheadline.weight(.semibold))
                    if let conflict = change.conflictMessage { Text(conflict).font(.caption).foregroundStyle(Color.red) }
                    Button { Task { await apply(change) } } label: {
                        Label(applyingID == change.id ? "Applicazione…" : "Conferma nel Calendario", systemImage: "checkmark.circle.fill")
                    }.buttonStyle(PivotPrimaryButton(color: PivotTheme.amber)).disabled(applyingID != nil || !change.move.source.writable)
                    Button("Lascia solo in Pivot") { discard(change) }.buttonStyle(PivotSecondaryButton()).disabled(applyingID != nil)
                }
            }
        }
    }

    private var modelCard: some View {
        PivotCard(tint: PivotTheme.blue) {
            switch coachModel.status {
            case .ready:
                Label("Modello locale attivo", systemImage: "cpu.fill").font(.headline).foregroundStyle(PivotTheme.blue)
                Text("Qwen3 0,6B può consigliare una delle soluzioni verificate. Non può inventare orari né applicare modifiche. Se la risposta non supera i controlli, resta il pianificatore sicuro.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
                Button(coachModel.isGenerating ? "Modello impegnato…" : "Test su questo iPhone") { Task { await coachModel.testOnDevice() } }
                    .buttonStyle(PivotSecondaryButton()).disabled(coachModel.isGenerating)
            case .downloading(let progress):
                Label("Download e caricamento del modello", systemImage: "arrow.down.circle.fill").font(.headline)
                ProgressView(value: progress)
                Text(progress == 0 ? "Download in corso: tieni Pivot aperto. La percentuale si aggiorna al termine del trasferimento." : "Verifica di integrità e caricamento…").font(.caption).foregroundStyle(PivotTheme.muted)
            case .failed(let error):
                Label("Modello locale non disponibile", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(PivotTheme.amber)
                Text(error).font(.caption).foregroundStyle(PivotTheme.muted)
                Button("Riprova") { Task { await coachModel.load() } }.buttonStyle(PivotSecondaryButton())
            case .notLoaded:
                Label("Suggerimenti AI opzionali", systemImage: "cpu").font(.headline).foregroundStyle(PivotTheme.blue)
                Text(coachModel.hasDownloadedModel ? "Il modello è già scaricato. Attivalo quando vuoi un suggerimento AI; la memoria viene liberata quando lasci questa schermata." : "Scarica una volta Qwen3 0,6B (397 MB). Il file viene verificato e resta sul telefono. Senza modello, il Coach funziona con le regole verificate.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
                Button(coachModel.hasDownloadedModel ? "Attiva AI già scaricata" : "Scarica e attiva") { Task { await coachModel.load() } }.buttonStyle(PivotSecondaryButton())
            case .unavailable:
                Label("Modalità sicura attiva", systemImage: "checkmark.shield.fill").font(.headline)
                Text("Questa build usa il motore deterministico; nessuna funzione di pianificazione è bloccata.").font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if let report = coachModel.performanceReport { Text(report).font(.caption).foregroundStyle(PivotTheme.muted) }
        }
    }

    private func bubble(_ item: CoachMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
        HStack {
            if item.role == .user { Spacer(minLength: 42) }
            Text(item.text).font(.subheadline).padding(13)
                .accessibilityIdentifier(item.role == .user ? "coach-user-message" : "coach-assistant-message")
                .background(item.role == .user ? PivotTheme.accent.opacity(0.18) : PivotTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                .frame(maxWidth: 560, alignment: item.role == .user ? .trailing : .leading)
                .contextMenu {
                    Button { UIPasteboard.general.setItems([["public.utf8-plain-text": item.text]], options: [.localOnly: true]) } label: { Label("Copia", systemImage: "doc.on.doc") }
                    if item.role == .user {
                        Button {
                            if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { input = item.text; originalDictation = nil; composerFocused = true }
                            else { reuseText = item.text; confirmReuse = true }
                        } label: { Label("Modifica e riutilizza", systemImage: "square.and.pencil") }
                        .disabled(isPlanning || dictation.isListening || store.locked)
                    }
                }
            if item.role != .user { Spacer(minLength: 42) }
        }
        if let saved = state.calendarDrafts?.first(where: { $0.messageID == item.id }) {
            CoachDraftCard(saved: saved) { calendarDraft = saved }
            if CoachConversationFocus.eligible(saved, state: state, dayKey: PivotDate.key(Date())) {
                Button("Continua questa bozza in chat") {
                    if store.change({ $0.coachState.focusedCalendarDraftID = saved.id; $0.coachState.focusedPlanningSessionID = nil; $0.coachState.omitPreviousDraft = false; $0.coachState.contextStartedAt = nil }) { composerFocused = true }
                }.frame(minHeight: 44).disabled(isPlanning || store.locked)
                    .accessibilityIdentifier("coach-continue-draft-" + saved.id.uuidString)
            }
        }
        if let plan = state.planningSessions?.first(where: { $0.messageID == item.id }) {
            NavigationLink { CoachPlanningSessionView(sessionID: plan.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Piano di recupero", systemImage: "calendar.badge.clock").font(.headline)
                    Text(plan.sourceTitles).font(.subheadline)
                    Text(plan.status == .draft ? "Controlla giorni, durate e alternative" : "Apri il riepilogo").font(.caption)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-planning-card")
            if plan.isActive(at: Date()) {
                Button("Continua questo piano in chat") {
                    store.change { $0.coachState.focusedPlanningSessionID = plan.id; $0.coachState.focusedCalendarDraftID = nil; $0.coachState.contextStartedAt = nil }
                    composerFocused = true
                }.frame(minHeight: 44).disabled(isPlanning || store.locked).accessibilityIdentifier("coach-continue-planning")
            }
        }
        if let recovery = item.recoveryRequest {
            NavigationLink { RecoveryForecastView(initialRequest: recovery) } label: {
                Label("Organizza il recupero", systemImage: "calendar.badge.clock")
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-recovery-request-" + item.id.uuidString)
        }
        if let batch = state.calendarBatches?.first(where: { $0.messageID == item.id }) {
            NavigationLink { CoachCalendarBatchView(batchID: batch.id) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Modifiche proposte · \(batch.actions.count)", systemImage: "calendar.badge.exclamationmark").font(.headline)
                    Text(batch.status == .pending ? "Apri l’anteprima e scegli cosa confermare" : "Apri il riepilogo delle modifiche").font(.caption)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(PivotSecondaryButton()).accessibilityIdentifier("coach-calendar-batch-" + batch.id.uuidString)
        }
        }
    }

    private func optionCard(_ option: CoachOption) -> some View {
        PivotCard(tint: PivotTheme.blue) {
            Label(option.title, systemImage: "sparkles").font(.headline).foregroundStyle(PivotTheme.blue)
            Text(option.explanation).font(.subheadline)
            Text(option.consequences).font(.caption).foregroundStyle(PivotTheme.muted)
            Button("Applica solo in Pivot") { accept(option) }.buttonStyle(PivotPrimaryButton())
            Button("Scarta proposta") { reject(option) }.buttonStyle(PivotSecondaryButton())
        }
    }

    private func send(_ text: String, targetID: String? = nil) {
        guard !isPlanning else { return }
        turnGeneration += 1
        let generation = turnGeneration
        isPlanning = true
        turnTask = Task {
            await sendInBackground(text, targetID: targetID)
            guard generation == turnGeneration else { return }
            isPlanning = false; turnTask = nil
        }
    }
    private func clearDraftFocus() {
        store.change {
            $0.coachState.focusedCalendarDraftID = nil; $0.coachState.omitPreviousDraft = true
            $0.coachState.focusedPlanningSessionID = nil
            $0.coachState.contextStartedAt = Date()
        }
    }
    private func finishDictation() {
        dictation.stop()
        input = dictationComposer.apply(transcript: dictation.transcript, to: input)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--dictation-pause-test") { return }
        #endif
        startRewrite()
    }

    private func startRewrite() {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isPlanning, !dictation.isListening, !store.locked else { return }
        guard onlineCoach.canUseConversation, !useLocal else {
            message = "Il dettato è conservato. Per riordinarlo con l'AI serve il collegamento online."; return
        }
        turnGeneration += 1
        let generation = turnGeneration
        isPlanning = true; message = nil
        turnTask = Task {
            await sendOnline(clean, now: Date(), purpose: "rewrite")
            guard generation == turnGeneration else { return }
            isPlanning = false; turnTask = nil
        }
    }

    private func cancelTurn() {
        turnGeneration += 1
        turnTask?.cancel(); turnTask = nil; isPlanning = false
        onlineCoach.cancel()
        onlineReview = nil
        approvedReviewAwaitingDismissal = nil
    }

    private func sendReviewed(_ review: OnlineCoachReview) {
        guard !isPlanning, !store.locked, !store.isRestoring, !useLocal, onlineCoach.canUseConversation else { return }
        // The provider (especially an on-device/test response) may finish before
        // the consent sheet closes. Presenting its event editor during that
        // transition can lose the presentation even though the draft is saved.
        // Await the actual dismissal callback, not a guessed animation delay.
        approvedReviewAwaitingDismissal = review
        onlineReview = nil
    }
    private func sendApprovedReviewAfterDismissal() {
        guard let review = approvedReviewAwaitingDismissal else { return }
        approvedReviewAwaitingDismissal = nil
        guard scenePhase == .active, !isPlanning, !store.locked, !store.isRestoring, !useLocal, onlineCoach.canUseConversation else { return }
        store.onlineConversationPermission.authorize(dayKey: review.snapshot.request.dayKey)
        store.onlineConversationPermission.authorizePlanningSources(review.snapshot.additionalPlanningSourceIDs, dayKey: review.snapshot.request.dayKey)
        turnGeneration += 1
        let generation = turnGeneration
        isPlanning = true
        turnTask = Task {
            await sendOnline(review.originalMessage, now: review.snapshot.request.now, approved: review.snapshot,
                             purpose: review.snapshot.request.purpose ?? "conversation", rewrite: review.rewrite)
            guard generation == turnGeneration else { return }
            isPlanning = false; turnTask = nil
        }
    }
    private func sendInBackground(_ text: String, targetID: String?) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !store.locked, !coachModel.isGenerating, !Task.isCancelled else { return }
        let now = Date()
        historyDay = now
        let parsedRecovery = CoachRecoveryRequest.parse(clean, now: now)
        let refinedRecovery = parsedRecovery == nil ? CoachRecoveryRequest.followUp(clean, messages: store.data.coachState.messages, now: now) : nil
        let pastSource = parsedRecovery?.sourceDay.map { $0 < PivotDate.calendar.startOfDay(for: now) } ?? false
        if (!onlineCoach.canUseConversation || useLocal || pastSource), targetID == nil, contextEventID == nil, let recovery = parsedRecovery ?? refinedRecovery {
            await calendar.refresh(settings: store.data.settings)
            guard !Task.isCancelled, !store.locked, !store.isRestoring else { return }
            // A follow-up retains the explicit original target (or the missing
            // target). It must not resolve a new activity from a date-only reply.
            let request = refinedRecovery != nil ? recovery : recovery.resolving(text: clean, events: calendar.events, data: store.data, now: now)
            let introduction = refinedRecovery == nil ? "Apri il recupero: confermiamo attività, giorno, durata e tragitti, poi confronto gli spazi fino a 7 giorni."
                : "Ho aggiornato giorno e preferenze della richiesta precedente. Apri il recupero per controllare l’attività e le alternative; i giorni esclusi restano esclusi anche ampliando la ricerca."
            let reply = CoachMessage(dayKey: PivotDate.key(now), role: .coach,
                text: introduction + " Nessun evento è stato spostato e questa ricerca non usa l’AI online.",
                recoveryRequest: request)
            if store.change({ data in
                data.coachState.messages.append(.init(dayKey: PivotDate.key(now), role: .user, text: clean))
                data.coachState.messages.append(reply)
            }) {
                input = ""; message = nil
                if !(await store.flushPendingWrites()) { message = "Richiesta in memoria, ma il salvataggio su disco non è ancora riuscito." }
            } else { message = "Non riesco a salvare la richiesta. Il testo resta qui." }
            return
        }
        if let start = WorkoutContext.statedStart(clean, now: now) {
            let candidates = agenda.effective.filter { $0.kind == .workout && CardioKind.suggested($0.title) == nil && $0.occurs(on: start) }
            if candidates.count == 1, let event = candidates.first, store.data.actualWorkoutDraft == nil {
                prepareActual(event, workout: nil, start: start)
                store.change { data in var coach = data.coachState; coach.messages.append(.init(dayKey: PivotDate.key(now), role: .user, text: clean)); data.coachState = coach }
                input = ""; return
            }
            message = "Ci sono più allenamenti, nessun evento palestra oppure una conferma già aperta. Completa la proposta o apri l’attività precisa: non ne scelgo una a caso."
            return
        }
        if onlineCoach.canUseConversation && !useLocal && targetID == nil && contextEventID == nil {
            await sendOnline(clean, now: now)
            return
        }
        var verified: CoachTurnResult?
        let target = targetID ?? contextEventID
        let started = ProcessInfo.processInfo.systemUptime
        for _ in 0..<3 {
            let snapshot = store.data, events = calendar.events, version = store.data.updatedAt
            let result = await Task.detached(priority: .userInitiated) {
                CoachPlanner.respond(message: clean, events: events, data: snapshot, now: now, targetID: target)
            }.value
            guard !store.locked, !store.isRestoring, !Task.isCancelled else { return }
            if version == store.data.updatedAt && events == calendar.events { verified = result; break }
        }
        store.diagnostics.record("Pianificatore Coach", seconds: ProcessInfo.processInfo.systemUptime - started)
        guard let result = verified else { message = "Il programma sta cambiando. Riprova fra un momento: nessuna proposta precedente è stata applicata."; return }
        let context = contextForModel(now: now)
        let coachReplyID = UUID()
        guard store.change({ data in
            var coach = data.coachState
            coach.messages.append(.init(dayKey: PivotDate.key(now), role: .user, text: clean, createdAt: now))
            coach.messages.append(.init(id: coachReplyID, dayKey: PivotDate.key(now), role: .coach, text: result.reply, createdAt: now))
            coach.options = result.options
            data.coachState = coach
        }) else { message = "Messaggio non salvato. Riprova."; return }
        guard await store.flushPendingWrites() else {
            message = "La conversazione è ancora in memoria, ma non è salvata su disco. Tieni Pivot aperto e riprova il salvataggio nelle Impostazioni."
            return
        }
        guard !Task.isCancelled else { return }
        if coachModel.isReady {
            Task {
                guard let comment = await coachModel.comment(userMessage: clean, verified: result, context: context) else { return }
                // Calendar edits or an accepted/discarded option invalidate a delayed suggestion.
                guard result.options.allSatisfy({ CoachPlanner.validate($0, events: calendar.events, data: store.data, now: Date()) == nil }) else { return }
                store.change { data in
                    var coach = data.coachState
                    guard coach.messages.contains(where: { $0.id == coachReplyID }),
                          result.options.allSatisfy({ option in coach.options.contains(where: { $0.id == option.id }) }) else { return }
                    coach.messages.append(.init(dayKey: PivotDate.key(now), role: .coach, text: "Suggerimento AI locale (scelta da valutare):\n" + comment))
                    data.coachState = coach
                }
            }
        }
        input = ""
        message = result.options.isEmpty ? "Nessuna modifica è stata preparata." : nil
    }

    private func sendOnline(_ clean: String, now: Date, approved: CoachV8Snapshot? = nil,
                            purpose: String = "conversation", rewrite: CoachRewriteDraft? = nil) async {
        do {
            try Task.checkCancellation()
            guard onlineCoach.canUseConversation, !useLocal, !store.locked, !store.isRestoring else { throw CoachV8Error.staleContext }
            var authorizedSnapshot = approved
            var rewriteDraft = rewrite
            if let approved {
                await calendar.refresh(settings: store.data.settings)
                try Task.checkCancellation()
                guard approved.isCurrent(events: calendar.events, data: store.data, now: Date()) else { throw CoachV8Error.staleContext }
            } else {
                // No provider request is made while preparing the on-device review.
                // A known quota failure also avoids an unnecessary calendar refresh.
                if let failure = onlineCoach.failure, let seconds = failure.remaining(at: Date()), seconds > 0 { throw failure }
                await calendar.refresh(settings: store.data.settings)
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--online-coach-preflight-test") {
                    // A slow UI runner must not turn an unfinished preflight
                    // into a provider error. Only cancellation releases it.
                    while !Task.isCancelled { try await Task.sleep(nanoseconds: 1_000_000_000) }
                    try Task.checkCancellation()
                }
                #endif
                try Task.checkCancellation()
                let snapshotData = store.data, events = calendar.events, scope = calendarScope
                let preparedRewrite = purpose == "rewrite" ? CoachRewriteDraft(original: clean, events: events, data: snapshotData) : nil
                let outbound = preparedRewrite?.message ?? clean
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try CoachV8Snapshot.make(message: outbound, events: events, data: snapshotData, now: now, purpose: purpose,
                        protocolVersion: 4, calendarScope: scope)
                }.value
                rewriteDraft = preparedRewrite
                try Task.checkCancellation()
                guard snapshot.isCurrent(events: calendar.events, data: store.data, now: Date()) else { throw CoachV8Error.staleContext }
                if store.onlineConversationPermission.allowsPlanningSources(snapshot.additionalPlanningSourceIDs, dayKey: snapshot.request.dayKey) {
                    authorizedSnapshot = snapshot
                } else {
                    onlineReview = .init(snapshot: snapshot, originalMessage: clean, rewrite: preparedRewrite)
                    return
                }
            }
            guard let snapshot = authorizedSnapshot,
                  !store.locked, !store.isRestoring,
                  store.onlineConversationPermission.allowsPlanningSources(snapshot.additionalPlanningSourceIDs, dayKey: snapshot.request.dayKey) else { throw CoachV8Error.staleContext }
            // First message: exact reviewed bytes. Following messages: the same
            // bounded data policy, authorized for this conversation, freshly checked.
            lastAuthorizedRequest = snapshot.request
            let response = try await onlineCoach.ask(snapshot)
            guard !store.locked, !store.isRestoring, !Task.isCancelled else { return }
            if purpose == "rewrite" {
                guard response.mode == .rewrite, let rewriteDraft, let rewritten = response.rewrittenMessage else { throw CoachV8Error.invalidResponse }
                let restored = try rewriteDraft.restore(rewritten)
                guard input.trimmingCharacters(in: .whitespacesAndNewlines) == clean else {
                    message = "Hai modificato il testo durante il riordino: non l'ho sovrascritto. Puoi riprovare."; return
                }
                originalDictation = clean; input = restored
                message = "Testo riordinato. Controllalo prima di premere Invia."
                return
            }
            let currentData = store.data, currentEvents = calendar.events, currentTime = Date()
            let result = try await Task.detached(priority: .userInitiated) {
                if response.mode == .recover {
                    return CoachTurnResult(reply: "Ho preparato i vincoli del recupero. Apri il piano: Pivot confronterà gli spazi reali dopo la conferma di durate e tragitti. Nessun evento è stato spostato.", options: [])
                }
                return try CoachV8Planner.preview(response, snapshot: snapshot, events: currentEvents, data: currentData, now: currentTime)
            }.value
            try Task.checkCancellation()
            guard snapshot.isCurrent(events: calendar.events, data: store.data, now: Date()) else { throw CoachV8Error.staleContext }
            let replyMessage = CoachMessage(dayKey: PivotDate.key(now), role: .coach, text: result.reply, onlineHistoryEligible: response.mode != .plan && response.mode != .actions && response.mode != .recover)
            let userMessage = CoachMessage(dayKey: PivotDate.key(now), role: .user, text: clean, createdAt: now, onlineHistoryEligible: true)
            let savedPlanning: CoachPlanningSession?
            if response.mode == .recover {
                savedPlanning = try CoachPlanningSession.make(response, snapshot: snapshot, messageID: replyMessage.id,
                    userMessageID: userMessage.id, access: .init(calendar: calendar.hasAccess, online: onlineCoach.canUseConversation && !useLocal),
                    events: currentEvents, data: currentData, now: currentTime)
            } else { savedPlanning = nil }
            var savedDraft: CoachSavedCalendarDraft?
            if var draft = response.draft, [.create, .clarify, .actions].contains(response.mode) {
                for (index, client) in store.data.clients.enumerated() {
                    let alias = "[contatto \(index + 1)]"
                    draft.title = draft.title.replacingOccurrences(of: alias, with: client.name)
                    draft.notes = draft.notes.replacingOccurrences(of: alias, with: client.name)
                    draft.calendarHint = draft.calendarHint?.replacingOccurrences(of: alias, with: client.name)
                }
                draft = CoachConversationFocus.continuing(draft, parent: snapshot.focusedDraft)
                savedDraft = CoachSavedCalendarDraft(messageID: replyMessage.id, userMessageID: userMessage.id, dayKey: replyMessage.dayKey, draft: draft)
                // Keep a single, stable draft when explicitly continuing it.
                // A distinct title, pending write or new activity keeps a new ID.
                if let parent = snapshot.focusedDraft,
                   EventCoalescer.normalized(draft.title) == EventCoalescer.normalized(parent.draft.title) {
                    savedDraft?.id = parent.id
                    savedDraft?.createdAt = parent.createdAt
                    if draft.calendarHint == parent.draft.calendarHint { savedDraft?.calendarID = parent.calendarID }
                    // Keep local options only while their activity times match.
                    if draft.start == parent.draft.start && draft.end == parent.draft.end { savedDraft?.creationOptions = parent.creationOptions }
                }
            }
            let savedBatch: CoachCalendarBatch?
            if response.mode == .actions {
                savedBatch = try CoachCalendarBatch.make(response.actions ?? [], sources: snapshot.sources,
                    messageID: replyMessage.id, now: currentTime, data: currentData, calendarScope: snapshot.calendarScope)
            } else { savedBatch = nil }
            var saveFailure: String?
            guard store.change({ data in
                var coach = data.coachState
                coach.messages.append(userMessage)
                // Plan validation may mention a private local event title. Only
                // provider conversation/clarification prose is safe for history.
                coach.messages.append(replyMessage)
                if let savedPlanning {
                    do { try CoachPlanningStore.save(savedPlanning, in: &coach) }
                    catch { saveFailure = error.localizedDescription; return }
                } else if response.mode != .clarify {
                    coach.focusedPlanningSessionID = nil
                }
                if let savedDraft {
                    var drafts = coach.calendarDrafts ?? []
                    drafts.removeAll { $0.id == savedDraft.id }; drafts.append(savedDraft); coach.calendarDrafts = drafts
                    coach.focusedCalendarDraftID = savedDraft.id; coach.focusedPlanningSessionID = nil; coach.omitPreviousDraft = false
                }
                if let savedBatch { var batches = coach.calendarBatches ?? []; batches.append(savedBatch); coach.calendarBatches = batches }
                coach.options = result.options
                data.coachState = coach
            }) else { message = "Non riesco a salvare la conversazione. Il messaggio resta qui."; return }
            if let saveFailure { message = saveFailure; return }
            guard await store.flushPendingWrites() else {
                message = "La conversazione è ancora in memoria, ma non è salvata su disco. Tieni Pivot aperto e riprova il salvataggio nelle Impostazioni."
                return
            }
            try Task.checkCancellation()
            if input.trimmingCharacters(in: .whitespacesAndNewlines) == clean { input = ""; originalDictation = nil }
            if let savedDraft, response.mode == .create { calendarDraft = savedDraft }
            message = savedPlanning != nil ? "Apri il piano di recupero per verificare le alternative." : response.mode == .create ? "Bozza pronta: controllala prima di creare l'impegno." :
                (savedBatch != nil ? "Apri le modifiche proposte per controllarle e confermarle." : result.options.isEmpty && savedDraft == nil ? "Nessuna modifica è stata preparata." : nil)
        } catch let failure as CoachPlanningSession.Failure {
            message = failure.errorDescription
        } catch let failure as CoachPlanningSelection.Failure {
            message = failure.localizedDescription
        } catch let failure as CoachOnlineFailure {
            guard !Task.isCancelled else { return }
            // Keep the composer intact; retries are manual and never queued invisibly.
            message = failure.errorDescription
        } catch let problem as CoachV8Error {
            guard !Task.isCancelled else { return }
            message = problem.errorDescription
        } catch {
            guard !Task.isCancelled else { return }
            message = "L'AI online non è disponibile. Il messaggio resta qui; puoi continuare con la base locale."
        }
    }

    private func prepareActual(_ event: CalendarItem, workout: HealthWorkoutSummary?, start: Date) {
        guard store.data.actualWorkoutDraft == nil else { return }
        let check = store.data.checkIns[PivotDate.key(start)]
        let context = agenda.effective
        let draft = ActualWorkoutDraft(source: event, health: workout, start: start, end: workout?.end,
            wake: check?.wakeTime.flatMap { $0 <= start ? $0 : nil }, bedtime: check?.sleep?.bedtime,
            breakfastDone: nil, breakfastStart: nil, breakfastEnd: nil, contextEvents: context.filter { $0.kind == .routine || $0.kind == .meal },
            healthDerived: workout != nil || check?.sleep?.importedFromHealth == true || check?.healthWakeTime != nil ? true : nil)
        store.change { data in
            data.actualWorkoutDraft = draft
            var coach = data.coachState; coach.messages.append(.init(dayKey: PivotDate.key(Date()), role: .coach,
                text: "Prima di aggiornare ‘\(event.title)’ alle \(PivotDate.time(start)), conferma fine dell’allenamento, sveglia reale, sonno e colazione nel riquadro. Nessun dato mancante sarà inventato.", healthDerived: draft.healthDerived)); data.coachState = coach
        }
    }
    private func accept(_ option: CoachOption) {
        guard !store.locked else { return }
        let now = Date()
        var failure: String?
        let saved = store.change { data in failure = CoachPlanner.accept(option, events: calendar.events, data: &data, now: now) }
        message = saved ? (failure ?? "Modifica applicata in Pivot. Il Calendario non è ancora cambiato.") : "Modifica non salvata. Riprova."
    }

    private func reject(_ option: CoachOption) {
        store.change { data in
            var coach = data.coachState
            coach.options.removeAll { $0.id == option.id }
            coach.messages.append(.init(dayKey: PivotDate.key(Date()), role: .system, text: "Proposta scartata: \(option.title)."))
            data.coachState = coach
        }
    }

    private func apply(_ change: PendingCalendarChange) async {
        guard !store.locked, !store.isRestoring, applyingID == nil else { return }
        applyingID = change.id
        defer { applyingID = nil }
        guard await store.flushPendingWrites() else { message = "Prima di aggiornare il Calendario completa il salvataggio nelle Impostazioni."; return }
        await calendar.refresh(settings: store.data.settings)
        do {
            let option = CoachOption(title: change.optionTitle, explanation: "", consequences: "", moves: [change.move])
            if let problem = CoachPlanner.validate(option, events: calendar.events, data: store.data, now: Date()) {
                throw NSError(domain: "PivotCoach", code: 1, userInfo: [NSLocalizedDescriptionKey: problem])
            }
            try await calendar.apply(change.move, data: store.data)
            guard store.change({ data in
                if let index = data.moves.firstIndex(where: { $0.id == change.move.id }) { data.moves[index].syncedToCalendar = true }
                var coach = data.coachState
                coach.pendingCalendarChanges.removeAll { $0.id == change.id }
                coach.messages.append(.init(dayKey: PivotDate.key(Date()), role: .system, text: "Calendario aggiornato: \(change.move.source.title)."))
                data.coachState = coach
            }) else {
                message = "Il Calendario è stato modificato, ma il salvataggio locale non è riuscito. Aggiorna prima di riprovare."; return
            }
            await calendar.refresh(settings: store.data.settings)
            message = "Calendario aggiornato. È stata modificata soltanto questa occorrenza."
        } catch {
            let text = error.localizedDescription
            store.change { data in
                var coach = data.coachState
                if let index = coach.pendingCalendarChanges.firstIndex(where: { $0.id == change.id }) { coach.pendingCalendarChanges[index].conflictMessage = text }
                data.coachState = coach
            }
            message = text
        }
    }

    private func discard(_ change: PendingCalendarChange) {
        store.change { data in
            var coach = data.coachState
            coach.pendingCalendarChanges.removeAll { $0.id == change.id }
            data.coachState = coach
        }
        message = "La modifica resta in Pivot e non verrà inviata al Calendario."
    }

    private func contextForModel(now: Date) -> String {
        let agenda = self.agenda.planned.filter { $0.occurs(on: now) }.prefix(8).map {
            "\(PivotDate.time($0.start))–\(PivotDate.time($0.end)) \(String($0.title.prefix(120))) [\(store.data.records[$0.id]?.status.label ?? "da compilare")]"
        }.joined(separator: "\n")
        let recent = state.messages.filter { $0.dayKey == PivotDate.key(now) }.suffix(4).map {
            "\($0.role.rawValue): \(String($0.text.prefix(350)))"
        }.joined(separator: "\n")
        let memory = state.memories.filter { $0.isActive(at: now) }.suffix(6).map { String($0.text.prefix(250)) }.joined(separator: "; ")
        let check = store.data.checkIns[PivotDate.key(now)]
        return "Ora: \(PivotDate.time(now)). Energia: \(check?.energyMorning.map(String.init) ?? "non indicata").\nAgenda:\n\(agenda)\nPreferenze dichiarate: \(memory)\nConversazione recente:\n\(recent)"
    }
}
