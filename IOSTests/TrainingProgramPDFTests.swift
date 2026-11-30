import XCTest
import UIKit
import PDFKit

/// Only generated, synthetic PDFs in the standalone simulator test target.
final class TrainingProgramPDFTests: XCTestCase {
    private func program() -> TrainingProgram {
        .init(name: "Programma PDF TEST", trainingMaxes: ["bench": 100], weeks: (1...12).map { week in
            .init(id: "w\(week)", weekNumber: week, name: "W\(week)", phase: week == 11 ? .taper : week == 12 ? .test : .strength,
                  days: (1...5).map { day in
                      .init(id: "w\(week)d\(day)", name: "Giorno \(day)", exercises: [
                        .init(id: "bench", name: "Panca TEST", sets: 1, reps: "5", restSeconds: 120, coachNotes: "",
                              prescribedSets: [.init(targetReps: 5, targetPercentOfTrainingMax: 75, targetRIR: 2)],
                              trainingMaxKey: "bench", movementPauseSeconds: 1, movementPausePosition: "petto")
                      ])
                  })
        })
    }
    @MainActor func testGeneratedMultiPagePDFRoundTripsEveryV2Property() throws {
        let original = program(), block = try TrainingPDFFormatV2.encodedBlock(original)
        let data = TrainingReportPDF.render(program: original, increment: 2.5, block: block)
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(pdf.pageCount, 2)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertEqual(try TrainingPDFFormatV2.parse(text), original)
        XCTAssertEqual(try TrainingPDFImport.parse(text).program, original)
    }
    @MainActor func testLegacyReportRemainsReadableAndDoesNotAcquireV2Markers() throws {
        let ex = TrainingExercise(id: "legacy", name: "Plank TEST", sets: 1, reps: "30", restSeconds: 30, coachNotes: "", isometric: true)
        let session = TrainingSession(planID: UUID(), dayName: "Legacy TEST", calendarEventID: nil,
                                      start: Date(), exercises: [.init(exercise: ex, sets: [.init(number: 1, done: true, durationSeconds: 30)])])
        let text = try XCTUnwrap(PDFDocument(data: TrainingReportPDF.render(sessions: [session], library: .init(), title: "TEST"))?.string)
        XCTAssertTrue(text.contains("Plank TEST")); XCTAssertTrue(text.contains("30 s"))
        XCTAssertFalse(text.contains(TrainingPDFFormatV2.begin))
    }
    @MainActor func testSessionPDFContainsPrescriptionEffortPauseAndWeekSnapshot() throws {
        var program = program()
        for wi in program.weeks.indices { for di in program.weeks[wi].days.indices {
            program.weeks[wi].days[di].exercises[0].name = "Bench Press"
            program.weeks[wi].days[di].exercises[0].exerciseID = "bench_press"
            program.weeks[wi].days[di].exercises[0].variant = .init(pauseEnabled: true, pauseSeconds: 1, pausePosition: "chest", grip: "medium")
        } }
        let plan = try program.plan()
        var session = TrainingLibrary().makeSession(plan: plan, day: plan.payload.days[0], eventID: nil)
        session.exercises[0].sets[0].kg = 77.5; session.exercises[0].sets[0].reps = 5
        session.exercises[0].sets[0].actualRIR = 1; session.exercises[0].sets[0].done = true
        let text = try XCTUnwrap(PDFDocument(data: TrainingReportPDF.render(sessions: [session], library: .init(), title: "TEST"))?.string)
        for value in ["Bench Press", "Variante:", "Paused", "medium", "75%", "75 kg", "petto", "RIR", "W1", "77,5"] {
            if value == "77,5" { XCTAssertTrue(text.contains(value) || text.contains("77.5")) }
            else { XCTAssertTrue(text.contains(value), "Missing \(value)") }
        }
    }
}
