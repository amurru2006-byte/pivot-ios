#if DEBUG && targetEnvironment(simulator)
import Foundation
import PDFKit

enum TrainingProgramProtectionFixture {
    @MainActor static func install(_ store: PivotStore) async throws {
        var program = TrainingProgramFixture.make(); program.name = "Ufficiale protezione TEST"
        let plan = try program.plan()
        let legacy = TrainingPlan(payload: .init(formatVersion: 1, name: "Fallback conservato TEST", days: [
            .init(id: "old-day", name: "Giornata legacy", exercises: [.init(id: "old-plank", name: "Plank", sets: 1, reps: "30", restSeconds: 30, coachNotes: "Legacy", isometric: true)])
        ]), document: nil)
        var library = TrainingLibrary(plans: [legacy, plan], activePlanID: plan.id)
        let now = Date()
        for day in plan.payload.days.prefix(2) {
            var session = try TrainingPlanSelection.makeActiveSession(planID: plan.id, dayID: day.id, expectedWeekID: plan.selectedWeekID,
                eventID: nil, library: library, now: now.addingTimeInterval(-3600))
            session.exercises[0].sets[0].reps = 5; session.exercises[0].sets[0].done = true
            session.end = session.start.addingTimeInterval(300)
            library.sessions.append(session)
        }
        var old = library.makeSession(plan: legacy, day: legacy.payload.days[0], eventID: nil, now: now.addingTimeInterval(-86400))
        old.exercises[0].sets[0].durationSeconds = 30; old.exercises[0].sets[0].done = true
        old.end = old.start.addingTimeInterval(60); library.sessions.append(old)
        try TrainingPlanSelection.activate(planID: legacy.id, confirmed: true, library: &library)
        try library.validate()
        guard store.change({ $0.training = library }), await store.flushWorkoutChanges() else { throw TrainingError.invalidPlan }
    }
    @MainActor static func verify(_ store: PivotStore) async throws -> String {
        guard let library = store.data.training, let plan = library.activePlan, let program = plan.program,
              program.name == "Ufficiale protezione TEST", plan.selectedWeekID == "fixture-w1",
              library.sessions.count == 3, library.plans.count == 2,
              library.plans.contains(where: { $0.program == nil && $0.payload.name == "Fallback conservato TEST" }),
              let old = library.sessions.first(where: { $0.programID == nil }), old.exercises[0].sets[0].durationSeconds == 30,
              library.sessions.filter({ $0.programID != nil }).allSatisfy({ session in
                  session.prescriptionSnapshot?.day.name == session.dayName && session.exercises[0].sets[0].kg == 75
                    && session.exercises[0].sets[0].reps == 5 && session.exercises[0].sets[0].done
              }) else { throw TrainingError.invalidPlan }
        let fresh = try TrainingPlanSelection.makeActiveSession(planID: plan.id, dayID: "fixture-w1d3", expectedWeekID: "fixture-w1", eventID: nil, library: library)
        let text = PDFDocument(data: TrainingReportPDF.render(sessions: [fresh], library: library, title: "TEST"))?.string ?? ""
        guard text.contains("Ufficiale protezione TEST"), text.contains("W1"), text.contains("75%"),
              !text.contains("Fallback conservato TEST") else { throw TrainingError.invalidPlan }
        try library.validate()
        guard await store.flushWorkoutChanges() else { throw TrainingError.invalidPlan }
        return "V2 attivo · W1 · 2 giornate protette · legacy e report conservati"
    }
}

extension TrainingProgramProtectionFixture {
    static func structuredID(_ value: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))! }
    @MainActor static func installStructured(_ store: PivotStore) async throws {
        let program = TrainingProgram(name: "Strutturato UI TEST", trainingMaxes: ["bench": 100], weeks: (1...12).map { w in
            let warm = TrainingSetPrescription(id: structuredID(w * 100 + 1), kind: .warmup, targetReps: 8, targetLoadKg: 20, restSeconds: 60)
            let work = TrainingSetPrescription(id: structuredID(w * 100 + 2), targetReps: 5, targetLoadKg: 60, restSeconds: 180)
            var round = TrainingRound.prescriptions(number: 1, unilateral: true)
            let ids = Dictionary(uniqueKeysWithValues: round.enumerated().map { ($0.element.id, structuredID(w * 100 + $0.offset + 10)) })
            for i in round.indices {
                let old = round[i].id; round[i].id = ids[old]!
                if let parent = round[i].dropSetParentSetID { round[i].dropSetParentSetID = ids[parent]! }
                round[i].targetLoadKg = round[i].kind == .dropSet ? 20 : 36
            }
            let normal = TrainingSetPrescription(id: structuredID(w * 100 + 20), targetReps: 10, targetLoadKg: 29, targetRIR: 1, targetRIRMax: 2, restSeconds: 90, failureRestSeconds: 120)
            return TrainingWeek(id: "structured-w\(w)", weekNumber: w, name: "W\(w)", phase: .strength,
                days: [.init(id: "structured-w\(w)-day", name: "Strutturato W\(w)", exercises: [
                    .init(id: "squat-row", name: "Barbell Squat", sets: 2, reps: "5", restSeconds: 180, coachNotes: "", prescribedSets: [warm, work], exerciseID: "barbell_squat"),
                    .init(id: "round-row", name: "Leg Extensions", sets: 4, reps: "10", restSeconds: 120, coachNotes: "", separateSides: true, prescribedSets: round, exerciseID: "leg_extensions"),
                    .init(id: "load-row", name: "Leg Extensions", sets: 1, reps: "10", restSeconds: 90, coachNotes: "Base 29 kg. RIR 1-2.", prescribedSets: [normal], exerciseID: "leg_extensions")
                ])])
        })
        let plan = try program.plan()
        let library = TrainingLibrary(plans: [plan], activePlanID: plan.id, tips: ["leg_extensions": "Sedile 4 TEST"])
        try library.validate()
        guard store.change({ $0.training = library }), await store.flushWorkoutChanges() else { throw TrainingError.invalidPlan }
    }
    @MainActor static func structuredSummary(_ store: PivotStore) throws -> String {
        guard let library = store.data.training, let program = library.activePlan?.program, program.name == "Strutturato UI TEST" else { throw TrainingError.invalidPlan }
        try library.validate()
        let latest = library.sessions.sorted { $0.start > $1.start }.first
        let round = latest?.exercises.first { $0.id == "round-row" }
        let load = latest?.exercises.first { $0.id == "load-row" }?.sets.first
        let squat = latest?.exercises.first { $0.id == "squat-row" }
        func kg(_ value: Double?) -> String { value.map { String(Int($0)) } ?? "—" }
        let w2 = program.weeks[1].days[0].exercises.first { $0.id == "load-row" }!.prescribedSets![0]
        let original = latest?.prescriptionSnapshot?.day.exercises.first { $0.id == "load-row" }?.prescribedSets?.first?.targetLoadKg
        return "V2 attivo · Round componenti fatte \(round?.sets.filter(\.done).count ?? 0) · KG \(kg(load?.kg)) / target \(kg(load?.prescribedLoadKg)) · W2 \(kg(w2.targetLoadKg)) · Snapshot W1 \(kg(original)) · Recupero \(latest?.rest?.plannedSeconds ?? 0) · Warm-up omessi \(squat?.omittedPrescriptionIDs?.count ?? 0) / extra \(squat?.sets.filter { $0.resolvedKind == .warmup && $0.isAdditional == true }.count ?? 0) · Promemoria \(library.tips["leg_extensions"] == "Sedile 4 TEST" ? "conservato" : "MANCANTE")"
    }
}
#endif
