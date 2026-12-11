#if DEBUG && targetEnvironment(simulator)
import Foundation
import PDFKit
enum TrainingReportFixture {
    static func export() throws -> Int {
        let date = ISO8601DateFormatter().date(from: "2026-10-07T20:00:00+02:00")!
        let bench = TrainingExercise(id: "fixture-bench", name: "Panca piana con bilanciere", sets: 3, reps: "4-6", restSeconds: 120, coachNotes: "Presa e impostazione concordate con il PT.")
        var plank = TrainingExercise(id: "fixture-plank", name: "Copenhagen Plank", sets: 3, reps: "15-30 s per lato", restSeconds: 60, coachNotes: "Registra separatamente sinistra e destra.")
        plank.isometric = true; plank.separateSides = true
        var timedSet = TrainingSet(number: 1, kg: 40, reps: 8, done: true, kind: .warmup, restSeconds: 45, actualRestSeconds: 51)
        timedSet.appliedRestSeconds = 45
        timedSet.completedAt = date.addingTimeInterval(72)
        timedSet.effortTiming = .init(key: "qa", estimatedSeconds: 20, observedSeconds: 27, lateSeconds: 7, eligibleForLearning: true,
            interval: .init(previousConfirmation: date, nominalRecovery: 45, scheduledDeadline: date.addingTimeInterval(45),
                            completedAt: date.addingTimeInterval(72), estimatedWork: 20, earlyReadyAt: nil, exclusions: []))
        let logs = [
            TrainingExerciseLog(exercise: bench, sets: [
                timedSet,
                .init(number: 2, kg: 70, reps: 5, done: true, kind: .working, toFailure: false, actualRestSeconds: 123),
                .init(number: 3, kg: 70, reps: 4, done: true, kind: .superset, toFailure: true, supersetGroup: "A", restSeconds: 0),
                .init(number: 4, kg: 60, reps: 6, done: true, kind: .backoff),
                .init(number: 5, kg: 40, reps: 10, done: false, kind: .dropSet)
            ], notes: "Regolazioni macchina: sedile 4, appoggio 2."),
            TrainingExerciseLog(exercise: plank, sets: [
                .init(number: 1, done: true, leftSeconds: 25, rightSeconds: 25, restSeconds: 40, actualRestSeconds: 43, legacyKG: 25, legacyReps: 2),
                .init(number: 2, done: true, leftSeconds: 30, rightSeconds: 28),
                .init(number: 3, done: false, leftSeconds: 0, rightSeconds: 0, skipped: true)
            ]),
            TrainingExerciseLog(exercise: .init(id: "fixture-skipped", name: "Esercizio non svolto", sets: 2, reps: "8", restSeconds: 90, coachNotes: ""),
                                sets: [.init(number: 1), .init(number: 2)], skipped: true, skipReason: "Mancanza di tempo")
        ]
        var session = TrainingSession(planID: UUID(), dayName: "Squat / esempio sintetico", calendarEventID: nil, start: date, end: date.addingTimeInterval(4200), exercises: logs, notes: "Esempio di controllo qualità: non contiene dati personali.")
        session.phase = .loading
        session.sleepContext = .init(nightEndedAt: date.addingTimeInterval(-3600), readAt: date.addingTimeInterval(-300), workoutStartedAt: date,
                                     sleepSeconds: 21111, interruptionSeconds: nil, sources: ["PRIVATE-SLEEP-TEST"])
        let first = session
        session.id = UUID(); session.start = date.addingTimeInterval(86400); session.end = session.start.addingTimeInterval(4500); session.dayName = "Bench / esempio sintetico"
        session.phase = .deload
        let report = TrainingConcern(area: "PRIVATE-AREA-TEST", notes: "PRIVATE-SYMPTOM-TEST", professionalGuidance: "PRIVATE-GUIDANCE-TEST", exercises: [.init(bench)])
        let library = TrainingLibrary(sessions: [first, session], tips: [bench.id: String(repeating: "Promemoria di prova: posizione, controllo e regolazioni. ", count: 35)], concerns: [report])
        let data = TrainingReportPDF.render(sessions: [first, session], library: library, title: "Riepilogo settimanale", interval: TrainingReports.week(containing: date))
        guard let document = PDFDocument(data: data), document.pageCount >= 2, let text = document.string,
              text.contains("2 allenamenti svolti"), text.contains("Sx 25 s"), text.contains("Recupero previsto"),
              text.contains("NON SVOLTA"), text.contains("Mancanza di tempo"), text.contains("cedimento"), text.contains("sedile 4"),
              text.contains("Fase dichiarata: Carico"), text.contains("Fase dichiarata: Scarico"),
              text.contains("Previsto 45 s"), text.contains("Timer 45 s"), text.contains("Timer rilevato 51 s"),
              text.contains("Tra conferme 72 s"), text.contains("Campione regolare"),
              !text.contains("PRIVATE-SLEEP-TEST"), !text.contains("Promemoria di prova"),
              !text.contains(first.id.uuidString), !text.contains("RPE effettivo"),
              !text.contains(report.area), !text.contains(report.notes), !text.contains(report.professionalGuidance),
              !text.contains("PERSONAL-NAME-TEST") else { throw TrainingError.invalidPlan }
        // Vary note lengths to move a tall first row across page boundaries.
        // Headers must never be stranded alone, even with multiline intensity.
        let stress = (0..<40).map { length -> TrainingSession in
            let ex = TrainingExercise(id: "stress", name: "Panca · controllo paginazione", sets: 1, reps: "6", restSeconds: 60,
                                      coachNotes: String(repeating: "Nota sintetica per spostare la tabella e controllare le pagine. ", count: length))
            return .init(planID: UUID(), dayName: "Stress \(length)", calendarEventID: nil, start: date, end: date.addingTimeInterval(100),
                         exercises: [.init(exercise: ex, sets: [.init(number: 1, kg: 70, reps: 6, done: true, kind: .superset, toFailure: true,
                                                                     supersetGroup: String(repeating: "W", count: 20), isAdditional: true)])],
                         phase: TrainingPhase.allCases[length % TrainingPhase.allCases.count])
        }
        let stressPDF = TrainingReportPDF.render(sessions: stress, library: .init(), title: "Controllo sintetico")
        guard let stressDocument = PDFDocument(data: stressPDF) else { throw TrainingError.invalidPlan }
        for index in 0..<stressDocument.pageCount {
            let text = stressDocument.page(at: index)?.string ?? ""
            if text.contains("TIPO / INTENSITÀ") && !text.contains("FATTA") { throw TrainingError.invalidPlan }
        }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try data.write(to: folder.appendingPathComponent("Pivot-QA-report.pdf"), options: .atomic)
        return document.pageCount
    }
}
#endif
