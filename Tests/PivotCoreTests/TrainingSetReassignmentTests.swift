import Foundation
import XCTest
@testable import PivotCore

final class TrainingSetReassignmentTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
    var end: Date { start.addingTimeInterval(600) }
    var now: Date { end.addingTimeInterval(60) }

    private func movement(_ name: String, unilateral: Bool = false, duration: Bool = false) -> TrainingExercise {
        .init(id: name, name: name, sets: 1, reps: duration ? "30 s" : "8", restSeconds: 30, coachNotes: "",
              isometric: duration ? true : nil, separateSides: unilateral ? true : nil)
    }

    private func observed(_ from: Date, until to: Date) -> TrainingEffortSample {
        .init(key: "qa", estimatedSeconds: 20, observedSeconds: 40, lateSeconds: 20, eligibleForLearning: true,
              interval: .init(previousConfirmation: from, nominalRecovery: 30, scheduledDeadline: from.addingTimeInterval(30),
                              completedAt: to, estimatedWork: 20, earlyReadyAt: nil, exclusions: []))
    }

    private func fixture(ended: Bool = true, unilateralTarget: Bool = false) -> (AppData, TrainingSession, TrainingSet) {
        let performedAt = start.addingTimeInterval(70)
        let saved = TrainingSet(number: 1, kg: 22.5, reps: 8, done: true, toFailure: true, actualRestSeconds: 29,
                                appliedRestSeconds: 30, effortTiming: observed(start, until: performedAt), completedAt: performedAt,
                                isAdditional: false, note: "Nota sintetica", actualRIR: 2)
        let subsequent = TrainingSet(number: 1, kg: 10, reps: 4, done: true,
                                     effortTiming: observed(performedAt, until: performedAt.addingTimeInterval(70)),
                                     completedAt: performedAt.addingTimeInterval(70))
        let session = TrainingSession(planID: UUID(), dayName: "QA", calendarEventID: nil, start: start, end: ended ? end : nil,
                                      exercises: [.init(exercise: movement("source"), sets: [saved]),
                                                  .init(exercise: movement("target", unilateral: unilateralTarget), sets: [.init(number: 1)]),
                                                  .init(exercise: movement("following"), sets: [subsequent])], updatedAt: end)
        var data = AppData()
        data.training = .init(sessions: [session]); data.updatedAt = end
        return (data, session, saved)
    }

    func testAtomicHistoryMovePreservesActualsAndExcludesOnlyUnreliableTime() throws {
        let (data, session, old) = fixture()
        let preview = try TrainingSetReassignment.preview(in: session, sourceID: "source", setID: old.id,
                                                         destination: .existing("target"), now: now)
        XCTAssertEqual(preview.sourceName, "source")
        XCTAssertEqual(preview.destinationName, "target")
        XCTAssertTrue(preview.preservedPrescribedSlot)
        XCTAssertEqual(try TrainingSetReassignment.applying(preview, confirmed: false, to: data).training?.sessions, [session])
        let updated = try TrainingSetReassignment.applying(preview, confirmed: true, to: data)
        let library = try XCTUnwrap(updated.training)
        let result = try XCTUnwrap(library.sessions.first)
        let moved = try XCTUnwrap(result.exercises[1].sets.last)
        XCTAssertEqual(result.start, session.start); XCTAssertEqual(result.end, session.end)
        XCTAssertEqual(result.exercises[0].sets[0].id, preview.sourcePlaceholderID)
        XCTAssertFalse(result.exercises[0].sets[0].done)
        XCTAssertNil(result.exercises[0].sets[0].kg); XCTAssertNil(result.exercises[0].sets[0].completedAt)
        XCTAssertEqual(result.exercises[0].sets[0].reassignedResultID, old.id)
        XCTAssertEqual(moved.id, old.id); XCTAssertEqual(moved.reps, old.reps); XCTAssertEqual(moved.kg, old.kg)
        XCTAssertEqual(moved.actualRIR, old.actualRIR); XCTAssertEqual(moved.actualRPE, old.actualRPE)
        XCTAssertEqual(moved.completedAt, old.completedAt); XCTAssertEqual(moved.note, old.note)
        XCTAssertEqual(moved.actualRestSeconds, old.actualRestSeconds); XCTAssertEqual(moved.appliedRestSeconds, old.appliedRestSeconds)
        XCTAssertTrue(moved.done); XCTAssertTrue(moved.reachesFailure)
        XCTAssertEqual(moved.effortTiming?.interval?.completedAt, old.effortTiming?.interval?.completedAt)
        XCTAssertEqual(moved.effortTiming?.eligibleForLearning, false)
        XCTAssertEqual(moved.effortTiming?.interval?.learningWeight, 0)
        XCTAssertEqual(result.exercises[2].sets[0].effortTiming?.interval?.learningWeight, 0)
        XCTAssertEqual(result.exercises.flatMap(\.sets).filter { $0.id == old.id }.count, 1)
        XCTAssertEqual(TrainingHistory.performedSets(result), TrainingHistory.performedSets(session))
        XCTAssertNil(ExerciseProgress.calculate(exerciseID: "source", library: library).bestLoad)
        XCTAssertEqual(ExerciseProgress.calculate(exerciseID: "target", library: library).bestVolume, 180)
        XCTAssertNotNil(ExerciseProgress.calculate(exerciseID: "target", library: library).estimatedMax)
        XCTAssertThrowsError(try TrainingSetReassignment.applying(preview, confirmed: true, to: updated))
    }

    func testUnknownSideIsNotInventedAndManualSideUpdatesStatisticsWithoutDoubleCounting() throws {
        let (data, session, old) = fixture(unilateralTarget: true)
        let aggregate = try TrainingSetReassignment.preview(in: session, sourceID: "source", setID: old.id,
                                                            destination: .existing("target"), now: now)
        XCTAssertTrue(aggregate.sidesStillUnknown)
        let first = try XCTUnwrap(try TrainingSetReassignment.applying(aggregate, confirmed: true, to: data).training)
        let moved = try XCTUnwrap(first.sessions.first?.exercises[1].sets.last)
        XCTAssertNil(moved.leftReps); XCTAssertNil(moved.rightReps)
        XCTAssertNil(moved.performedSide); XCTAssertEqual(moved.reps, old.reps)
        XCTAssertEqual(ExerciseProgress.calculate(exerciseID: "target", library: first).bestVolume, 0)
        let manual = try TrainingSetReassignment.preview(in: session, sourceID: "source", setID: old.id,
                                                         destination: .existing("target"), sides: .init(leftLoadKg: 20, leftReps: 6), now: now)
        XCTAssertFalse(manual.sidesStillUnknown)
        let library = try XCTUnwrap(try TrainingSetReassignment.applying(manual, confirmed: true, to: data).training)
        let detailed = try XCTUnwrap(library.sessions.first?.exercises[1].sets.last)
        XCTAssertEqual(detailed.performedSide, .left); XCTAssertNil(detailed.rightReps)
        XCTAssertEqual(detailed.kg, old.kg); XCTAssertEqual(detailed.reps, old.reps)
        let progress = ExerciseProgress.calculate(exerciseID: "target", library: library)
        XCTAssertEqual(progress.bestVolume, 120); XCTAssertEqual(progress.bestLoad, 20)
        XCTAssertThrowsError(try TrainingSetReassignment.preview(in: session, sourceID: "source", setID: old.id,
                                                                 destination: .existing("target"), sides: .init(leftReps: 7), now: now))
    }

    func testActiveCanAddNewOccurrenceButCannotSilentlyCancelAffectedRecovery() throws {
        let (data, session, old) = fixture(ended: false)
        let fresh = movement("added")
        let preview = try TrainingSetReassignment.preview(in: session, sourceID: "source", setID: old.id,
                                                         destination: .add(fresh), now: now)
        let moved = try XCTUnwrap(try TrainingSetReassignment.applying(preview, confirmed: true, to: data).training?.sessions.first)
        XCTAssertNil(moved.end); XCTAssertNil(moved.rest); XCTAssertNil(moved.effortWindow)
        XCTAssertEqual(moved.exercises.last?.exercise.canonicalID, fresh.canonicalID)
        XCTAssertEqual(moved.exercises.last?.sets.map(\.id), [old.id])
        var timer = session
        timer.rest = .init(exerciseID: "source", setID: old.id, seconds: 30, now: now)
        XCTAssertThrowsError(try TrainingSetReassignment.preview(in: timer, sourceID: "source", setID: old.id,
                                                                 destination: .add(fresh), now: now))
        XCTAssertThrowsError(try TrainingSetReassignment.preview(in: session, sourceID: "source", setID: old.id,
                                                                 destination: .add(movement("hold", duration: true)), now: now))
    }

    func testTimedMovePreservesAggregateButUsesExplicitSideDurationOnlyOnce() throws {
        var data = AppData()
        let old = TrainingSet(number: 1, done: true, durationSeconds: 30, completedAt: end)
        let session = TrainingSession(planID: UUID(), dayName: "QA", calendarEventID: nil, start: start, end: end,
                                      exercises: [.init(exercise: movement("hold-old", duration: true), sets: [old]),
                                                  .init(exercise: movement("hold-target", unilateral: true, duration: true), sets: [.init(number: 1)])])
        data.training = .init(sessions: [session])
        let unknown = try TrainingSetReassignment.preview(in: session, sourceID: "hold-old", setID: old.id,
                                                         destination: .existing("hold-target"), now: now)
        XCTAssertTrue(unknown.sidesStillUnknown)
        XCTAssertTrue(unknown.resultLabel.contains("30 s"))
        let detailed = try TrainingSetReassignment.preview(in: session, sourceID: "hold-old", setID: old.id,
                                                           destination: .existing("hold-target"),
                                                           sides: .init(leftSeconds: 12, rightSeconds: 18), now: now)
        let moved = try XCTUnwrap(try TrainingSetReassignment.applying(detailed, confirmed: true, to: data).training)
        XCTAssertEqual(moved.sessions[0].exercises[1].sets.last?.durationSeconds, 30)
        XCTAssertEqual(ExerciseProgress.calculate(exerciseID: "hold-target", library: moved).bestHold, 18)
        XCTAssertEqual(moved.sessions[0].exercises[1].sets.last?.holdTotal, 30)
        XCTAssertThrowsError(try TrainingSetReassignment.preview(in: session, sourceID: "hold-old", setID: old.id,
                                                                 destination: .existing("hold-target"),
                                                                 sides: .init(leftSeconds: 100_000), now: now))
    }

    func testStructuredClosedRoundKeepsOriginalSequenceAndEncryptedRestore() throws {
        var source = movement("structured", unilateral: true)
        source.prescribedSets = TrainingRound.prescriptions(number: 1, unilateral: true)
        source.sets = 4
        var target = movement("actual", unilateral: true)
        target.prescribedSets = [.init(targetReps: 8, restSeconds: 45)]
        let day = TrainingDay(id: "qa-day", name: "QA", exercises: [source, target])
        let program = TrainingProgram(name: "QA", trainingMaxes: [:], weeks: [
            .init(id: "week", weekNumber: 1, name: "QA", phase: .strength, days: [day])
        ])
        let plan = try program.plan()
        var data = AppData()
        var library = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        var session = library.makeSession(plan: plan, day: day, eventID: nil, now: start)
        let originalSnapshot = try XCTUnwrap(session.prescriptionSnapshot)
        for i in session.exercises[0].sets.indices {
            if session.exercises[0].sets[i].prescription?.side == .right {
                session.exercises[0].sets[i].rightLoadKg = 15
                session.exercises[0].sets[i].rightReps = 8
            } else {
                session.exercises[0].sets[i].leftLoadKg = 15
                session.exercises[0].sets[i].leftReps = 8
            }
            session.exercises[0].sets[i].done = true
            session.exercises[0].sets[i].completedAt = end
        }
        let old = session.exercises[0].sets[0]
        XCTAssertThrowsError(try TrainingSetReassignment.preview(in: session, sourceID: source.id, setID: old.id,
                                                                 destination: .existing(target.id), now: now))
        session.end = end
        library.sessions = [session]; data.training = library
        try library.validate()
        let preview = try TrainingSetReassignment.preview(in: session, sourceID: source.id, setID: old.id,
                                                         destination: .existing(target.id), now: now)
        let result = try TrainingSetReassignment.applying(preview, confirmed: true, to: data)
        let current = try XCTUnwrap(result.training?.sessions.first)
        XCTAssertEqual(current.prescriptionSnapshot, originalSnapshot)
        XCTAssertEqual(current.exercises[0].sets.map(\.prescription), session.exercises[0].sets.map(\.prescription))
        XCTAssertEqual(current.exercises[0].sets.map(\.done), [false, true, true, true])
        let moved = try XCTUnwrap(current.exercises[1].sets.last)
        XCTAssertEqual(moved.id, old.id); XCTAssertEqual(moved.performedSide, .right)
        XCTAssertEqual(moved.reassignment?.originalPrescriptionID, old.prescription?.id)
        XCTAssertNil(moved.prescription)
        XCTAssertEqual(result.training?.plans.first?.program, program)

        let password = "Synthetic backup test only"
        let key = try EncryptedBackup.prepare(password: password, confirmation: password)
        let sealed = try EncryptedBackup.seal(BackupCodec.encodeCompact(result), using: key)
        XCTAssertThrowsError(try EncryptedBackup.decoded(sealed, password: "Wrong synthetic password"))
        let restored = try EncryptedBackup.decoded(sealed, password: password)
        XCTAssertEqual(restored.training?.sessions, [current])
    }
}
