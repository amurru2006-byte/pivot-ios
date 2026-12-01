import XCTest
import PDFKit

final class TrainingProgramSnapshotPDFTests: XCTestCase {
    @MainActor func testReportKeepsOriginalV2ContextAndPrescriptionAfterFutureProgramEdit() throws {
        let exercise = TrainingExercise(id: "bench", name: "Bench Press", sets: 1, reps: "5", restSeconds: 120,
            coachNotes: "NOTA ORIGINALE TEST", prescribedSets: [.init(targetReps: 5, targetPercentOfTrainingMax: 75, targetRIR: 2)],
            trainingMaxKey: "bench", movementPauseSeconds: 1, movementPausePosition: "petto")
        let program = TrainingProgram(name: "UFFICIALE V2 TEST", trainingMaxes: ["bench": 100], weeks: [
            .init(id: "w1", weekNumber: 1, name: "W1", phase: .strength, days: [
                .init(id: "mon", name: "Lunedì", exercises: [exercise]),
                .init(id: "wed", name: "Mercoledì", exercises: [{ var e = exercise; e.prescribedSets = [.init(targetReps: 8, targetLoadKg: 59)]; return e }()])
            ], notes: "SETTIMANA ORIGINALE TEST")
        ])
        let plan = try program.plan()
        var library = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        var session = try TrainingPlanSelection.makeActiveSession(planID: plan.id, dayID: "mon", expectedWeekID: "w1", eventID: nil, library: library)
        session.exercises[0].sets[0].reps = 5; session.exercises[0].sets[0].done = true
        session.end = session.start.addingTimeInterval(300); library.sessions = [session]
        var edited = program; edited.name = "NOME SUCCESSIVO TEST"; edited.weeks[0].notes = "NOTE FUTURE TEST"
        edited.weeks[0].days[1].exercises[0].coachNotes = "CALIBRAZIONE FUTURA TEST"
        try TrainingProgramEdits.revise(planID: plan.id, expected: program, program: edited, library: &library)
        let restored = try JSONDecoder().decode(TrainingLibrary.self, from: JSONEncoder().encode(library))
        let text = try XCTUnwrap(PDFDocument(data: TrainingReportPDF.render(sessions: restored.sessions, library: restored, title: "TEST"))?.string)
        for expected in ["UFFICIALE V2 TEST", "W1", "75%", "75 kg", "RIR", "petto", "NOTA ORIGINALE TEST", "SETTIMANA ORIGINALE TEST"] {
            XCTAssertTrue(text.contains(expected), "Missing \(expected)")
        }
        for forbidden in ["NOME SUCCESSIVO TEST", "NOTE FUTURE TEST", "CALIBRAZIONE FUTURA TEST", "Fallback"] { XCTAssertFalse(text.contains(forbidden)) }
        XCTAssertEqual(restored.sessions[0], session)
    }
}
