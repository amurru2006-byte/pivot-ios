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
#endif
