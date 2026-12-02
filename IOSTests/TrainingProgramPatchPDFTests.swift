import XCTest
import PDFKit
import UIKit

final class TrainingProgramPatchPDFTests: XCTestCase {
    @MainActor func testPatchBase64BlockSurvivesActualPDFRendering() throws {
        let exercise = TrainingExercise(id: "lat", name: "Lat Machine", sets: 1, reps: "10", restSeconds: 90, coachNotes: "",
            prescribedSets: [.init(targetReps: 10, targetLoadKg: 50)], exerciseID: "lat-machine")
        let program = TrainingProgram(name: "PATCH PDF TEST", trainingMaxes: [:], weeks: [
            .init(id: "w1", weekNumber: 1, name: "W1", phase: .strength, days: [.init(id: "w1d1", name: "Giorno", exercises: [exercise])])
        ])
        let patch = TrainingProgramPatch(programID: program.id, baseProgramVersion: try TrainingProgramPatch.version(of: program),
            changes: [.init(weekNumber: 1, dayID: "w1d1", exerciseID: "lat-machine", changes: ["targetLoadKg": .number(59)])])
        let block = try patch.encodedBlock(), source = block.components(separatedBy: "\n")
        let encoded = Array(source[1]), lines = stride(from: 0, to: encoded.count, by: 70).map { String(encoded[$0..<min($0 + 70, encoded.count)]) }
        let rendered = ([source[0]] + lines + [source[2]]).joined(separator: "\n")
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            context.beginPage()
            (rendered as NSString).draw(in: CGRect(x: 30, y: 30, width: 535, height: 782), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 9, weight: .regular)])
        }
        let text = try XCTUnwrap(PDFDocument(data: pdf)?.string)
        XCTAssertEqual(try TrainingProgramPatch.parse(text), patch)
        let plan = try program.plan(), library = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        XCTAssertEqual(try patch.preview(planID: plan.id, library: library).proposed.weeks[0].days[0].exercises[0].prescribedSets![0].targetLoadKg, 59)
        XCTAssertTrue(library.sessions.isEmpty)
    }
}
