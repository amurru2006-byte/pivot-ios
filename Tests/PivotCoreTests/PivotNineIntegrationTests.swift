import Foundation
import XCTest
@testable import PivotCore

final class PivotNineIntegrationTests: XCTestCase {
    func testTwoMovesRebuildLocalReviewAndHistoryAfterReload() throws {
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let end = start.addingTimeInterval(400)
        let correctedAt = end.addingTimeInterval(60)
        var source = TrainingExercise(id: "qa-integrated-source", name: "Press QA", sets: 2,
            reps: "8", restSeconds: 30, coachNotes: "Synthetic only")
        source.prescribedSets = [.init(targetReps: 8, restSeconds: 30), .init(targetReps: 8, restSeconds: 30)]
        let target = TrainingExercise(id: "qa-integrated-destination", name: "Row QA", sets: 1,
            reps: "8", restSeconds: 45, coachNotes: "Synthetic only")
        let marker = "fixture-local-move-private-note"
        let day = TrainingDay(id: "qa-integrated-day", name: "QA", exercises: [source])
        let program = TrainingProgram(name: "QA", trainingMaxes: [:], weeks: [
            .init(id: "week", weekNumber: 1, name: "QA", phase: .strength, days: [day])
        ])
        let plan = try program.plan()
        var library = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        var session = library.makeSession(plan: plan, day: day, eventID: nil, now: start)
        let snapshot = try XCTUnwrap(session.prescriptionSnapshot)
        XCTAssertEqual(session.exercises[0].sets.count, 2)
        for i in session.exercises[0].sets.indices {
            session.exercises[0].sets[i].kg = 43.5 + Double(i) * 2
            session.exercises[0].sets[i].reps = 8
            session.exercises[0].sets[i].done = true
            session.exercises[0].sets[i].note = marker
            session.exercises[0].sets[i].completedAt = start.addingTimeInterval(Double(i + 1) * 70)
        }
        let previous = try XCTUnwrap(session.exercises[0].sets[0].completedAt)
        let secondTime = try XCTUnwrap(session.exercises[0].sets[1].completedAt)
        session.exercises[0].sets[1].effortTiming = .init(key: "qa", estimatedSeconds: 20,
            observedSeconds: 40, lateSeconds: 20, eligibleForLearning: true,
            interval: .init(previousConfirmation: previous, nominalRecovery: 30,
                scheduledDeadline: previous.addingTimeInterval(30), completedAt: secondTime,
                estimatedWork: 20, earlyReadyAt: nil, exclusions: []))
        session.end = end
        let results = session.exercises[0].sets
        library.sessions = [session]
        try library.validate()
        var data = AppData()
        data.training = library
        let oldReview = try XCTUnwrap(TrainingLocalReview.make(session: session, history: [session]))
        XCTAssertEqual(oldReview.targets.quantity.map(\.outcome), [.within, .within])
        XCTAssertEqual(oldReview.timing.samples.map(\.setID), [results[1].id])

        let first = try TrainingSetReassignment.preview(in: session, sourceID: source.id,
            setID: results[0].id, destination: .add(target), now: correctedAt)
        let once = try TrainingSetReassignment.applying(first, confirmed: true, to: data)
        let afterOne = try XCTUnwrap(once.training?.sessions.first)
        let second = try TrainingSetReassignment.preview(in: afterOne, sourceID: source.id,
            setID: results[1].id, destination: .existing(target.id), now: correctedAt.addingTimeInterval(1))
        let twice = try TrainingSetReassignment.applying(second, confirmed: true, to: once)
        let reopened = try BackupCodec.decode(BackupCodec.encodeCompact(twice))
        let reopenedLibrary = try XCTUnwrap(reopened.training)
        let repaired = try XCTUnwrap(reopenedLibrary.sessions.first)
        XCTAssertEqual(reopenedLibrary.sessions.count, 1)
        XCTAssertEqual(repaired.prescriptionSnapshot, snapshot)
        XCTAssertEqual(reopenedLibrary.plans.first?.program, plan.program)
        XCTAssertEqual(repaired.exercises.map(\.id), [source.id, target.id])
        XCTAssertEqual(repaired.exercises[0].sets.map(\.prescription), results.map(\.prescription))
        XCTAssertEqual(repaired.exercises[0].sets.compactMap(\.reassignedResultID), results.map(\.id))
        let moved = repaired.exercises[1].sets
        XCTAssertEqual(moved.map(\.id), results.map(\.id))
        XCTAssertEqual(moved.map(\.kg), results.map(\.kg))
        XCTAssertEqual(moved.map(\.reps), results.map(\.reps))
        XCTAssertEqual(moved.map(\.completedAt), results.map(\.completedAt))
        XCTAssertTrue(moved.allSatisfy { $0.done && $0.isAdditional == true && $0.prescription == nil })
        XCTAssertEqual(moved[1].effortTiming?.interval?.completedAt, secondTime)
        XCTAssertEqual(moved[1].effortTiming?.eligibleForLearning, false)
        XCTAssertNil(reopenedLibrary.previous(exerciseID: source.canonicalID, before: correctedAt))
        XCTAssertEqual(reopenedLibrary.previous(exerciseID: target.canonicalID, before: correctedAt)?.sets.map(\.id), results.map(\.id))
        let progress = ExerciseProgress.calculate(exerciseID: target.canonicalID, library: reopenedLibrary)
        XCTAssertEqual(progress.bestLoad, 45.5)
        XCTAssertEqual(progress.bestVolume, 712)
        XCTAssertNil(ExerciseProgress.calculate(exerciseID: source.canonicalID, library: reopenedLibrary).bestLoad)

        let review = try XCTUnwrap(TrainingLocalReview.make(session: repaired, history: reopenedLibrary.sessions))
        XCTAssertEqual(review.completedSets, 2)
        XCTAssertEqual(review.targets.quantity.map(\.outcome), [.unknown, .unknown])
        XCTAssertEqual(review.targets.quantity.map(\.setID), repaired.exercises[0].sets.map(\.id))
        XCTAssertTrue(review.timing.samples.isEmpty)
        XCTAssertEqual(review.timing.excluded, 1)

        let request = try CoachV8Snapshot.make(message: "Organizza il pomeriggio", events: [], data: reopened,
            now: correctedAt, purpose: "conversation")
        let body = String(decoding: request.encodedRequest, as: UTF8.self)
        for local in [marker, repaired.id.uuidString, source.id, target.id] {
            XCTAssertFalse(body.contains(local))
        }
    }
}
