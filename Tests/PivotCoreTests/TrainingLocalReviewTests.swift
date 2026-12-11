import XCTest
@testable import PivotCore

final class TrainingLocalReviewTests: XCTestCase {
    private func session(at start: TimeInterval, reps: Int, load: Double = 20) -> TrainingSession {
        let exercise = TrainingExercise(id: "synthetic-row", name: "Movimento test", sets: 1,
                                        reps: "8", restSeconds: 60, coachNotes: "", exerciseID: "synthetic-canonical")
        let begin = Date(timeIntervalSince1970: start)
        return .init(planID: UUID(), dayName: "Test", calendarEventID: nil, start: begin, end: begin.addingTimeInterval(30),
                     exercises: [.init(exercise: exercise, sets: [.init(number: 1, kg: load, reps: reps, done: true)])])
    }

    func testReviewComparesEqualLoadsAcrossPlansWithoutInferringEffort() throws {
        let now = session(at: 100, reps: 8)
        let before = session(at: 1, reps: 6)
        let newerDifferentLoad = session(at: 40, reps: 5, load: 30)
        let review = try XCTUnwrap(TrainingLocalReview.make(session: now, history: [now, newerDifferentLoad, before]))
        XCTAssertEqual(review.completedSets, 1)
        XCTAssertEqual(review.unloggedSets, 0)
        XCTAssertEqual(review.setsWithRecordedRIR, 0)
        let comparison = try XCTUnwrap(review.repComparisons.first)
        XCTAssertEqual(comparison.previousSessionID, before.id)
        XCTAssertEqual(comparison.previousReps, 6)
        XCTAssertEqual(comparison.currentReps, 8)
    }

    func testReviewKeepsUnloggedAndLateDataSeparateAndIgnoresIncompatibleMovement() throws {
        var now = session(at: 100, reps: 8)
        now.exercises[0].sets[0].recordedLate = true
        now.exercises[0].sets[0].actualRIR = 0
        now.exercises[0].sets.append(.init(number: 2))
        now.exercises[0].sets.append(.init(number: 3, skipped: true))
        var before = session(at: 1, reps: 6)
        before.exercises[0].exercise.movementPauseSeconds = 2
        let review = try XCTUnwrap(TrainingLocalReview.make(session: now, history: [before]))
        XCTAssertEqual(review.completedSets, 1)
        XCTAssertEqual(review.skippedSets, 1)
        XCTAssertEqual(review.unloggedSets, 1)
        XCTAssertEqual(review.setsWithRecordedRIR, 1)
        XCTAssertEqual(review.lateOrRetroactiveSets, 1)
        XCTAssertTrue(review.repComparisons.isEmpty)
    }

    func testTrendUsesOnlyDistinctComparableSessionsAcrossAtLeastAWeek() throws {
        let week: TimeInterval = 7 * 86_400
        let first = session(at: week, reps: 6)
        let middle = session(at: 2 * week, reps: 7)
        let now = session(at: 3 * week, reps: 8)
        var differentTarget = session(at: 2.5 * week, reps: 14)
        differentTarget.exercises[0].exercise.reps = "12"
        var late = session(at: 2.8 * week, reps: 3)
        late.exercises[0].sets[0].recordedLate = true
        let review = try XCTUnwrap(TrainingLocalReview.make(session: now, history: [late, now, first, first, differentTarget, middle]))
        let row = try XCTUnwrap(review.repComparisons.first)
        XCTAssertEqual(row.observations.map(\.sessionID), [first.id, middle.id, now.id])
        XCTAssertEqual(row.trend, .rising)
        var corrected = middle
        corrected.exercises[0].sets[0].reps = 10
        let restored = try XCTUnwrap(TrainingLocalReview.make(session: now, history: [middle, corrected, first]))
        XCTAssertEqual(restored.repComparisons.first?.observations.count, 2)
        XCTAssertEqual(restored.repComparisons.first?.trend, .insufficient)
    }

    func testInsufficientWindowAndMixedDirectionDoNotClaimProgress() throws {
        let week: TimeInterval = 7 * 86_400
        let first = session(at: week, reps: 7)
        let middle = session(at: 2 * week, reps: 9)
        let latest = session(at: 3 * week, reps: 8)
        let weekly = try XCTUnwrap(TrainingLocalReview.make(session: latest, history: [first, middle]))
        XCTAssertEqual(weekly.repComparisons.first?.trend, .variable)
        let short = try XCTUnwrap(TrainingLocalReview.make(session: session(at: 1000, reps: 9),
            history: [session(at: 1, reps: 7), session(at: 100, reps: 8)]))
        XCTAssertEqual(short.repComparisons.first?.trend, .insufficient)
        var retro = latest
        retro.retroactiveRecordedAt = latest.end
        let recorded = try XCTUnwrap(TrainingLocalReview.make(session: retro, history: [first, middle]))
        XCTAssertTrue(recorded.isRetroactive)
        XCTAssertEqual(recorded.completedSets, 1)
        XCTAssertTrue(recorded.repComparisons.isEmpty)
    }

    func testTimingPairsRealConfirmationsAndKeepsPlannedRecoverySeparate() throws {
        var workout = timedSession()
        let review = try XCTUnwrap(TrainingLocalReview.make(session: workout, history: []))
        XCTAssertEqual(review.timing.samples, [.init(setID: workout.exercises[0].sets[1].id,
                                                      plannedRecoverySeconds: 30, confirmationIntervalSeconds: 50)])
        XCTAssertEqual(review.timing.excluded, 0)
        workout.exercises[0].sets[0].effortTiming = .init(key: "legacy", estimatedSeconds: 25, observedSeconds: 20,
                                                         lateSeconds: 0, eligibleForLearning: true)
        let legacy = try XCTUnwrap(TrainingLocalReview.make(session: workout, history: []))
        XCTAssertEqual(legacy.timing.samples.count, 1)
        XCTAssertEqual(legacy.timing.excluded, 1)
    }

    func testTimingExcludesInvalidatedLateAndInterruptedSamples() throws {
        var workout = timedSession()
        let baseline = workout
        let alterations: [(inout TrainingSession) -> Void] = [
            { $0.retroactiveRecordedAt = $0.end },
            { $0.durationExcluded = true },
            { $0.exercises[0].sets[1].recordedLate = true },
            { $0.exercises[0].sets[0].completedAt = nil },
            { $0.exercises[0].sets[1].effortTiming?.eligibleForLearning = false },
            { $0.exercises[0].sets[1].effortTiming?.interval = nil }
        ]
        for alter in alterations {
            workout = baseline
            alter(&workout)
            let review = try XCTUnwrap(TrainingLocalReview.make(session: workout, history: []))
            XCTAssertTrue(review.timing.samples.isEmpty)
            XCTAssertEqual(review.timing.excluded, 1)
            XCTAssertEqual(review.completedSets, 2)
        }
    }

    func testReviewComparesExplicitRepRangesAndDoesNotAssumeMissingRIR() throws {
        var workout = session(at: 100, reps: 6)
        let plan = TrainingSetPrescription(targetReps: 8, targetRepMax: 10, targetRIR: 1, targetRIRMax: 2)
        var below = workout.exercises[0].sets[0]
        below.prescription = plan
        var within = TrainingSet(number: 2, kg: 20, reps: 8, done: true, prescription: plan)
        within.actualRIR = 0
        var above = TrainingSet(number: 3, kg: 20, reps: 11, done: true, prescription: plan)
        above.actualRIR = 2
        let unlogged = TrainingSet(number: 4, kg: 20, reps: 8, prescription: plan)
        let skipped = TrainingSet(number: 5, skipped: true, prescription: plan)
        let extra = TrainingSet(number: 6, kg: 20, reps: 8, done: true, isAdditional: true, prescription: plan)
        workout.exercises[0].sets = [below, within, above, unlogged, skipped, extra]

        let evidence = try XCTUnwrap(TrainingLocalReview.make(session: workout, history: [])).targets
        XCTAssertEqual(evidence.quantity.map(\.setID), [below, within, above, unlogged, skipped].map(\.id))
        XCTAssertEqual(evidence.quantity.map(\.outcome), [.below, .within, .above, .unknown, .skipped])
        XCTAssertEqual(evidence.effort.map(\.outcome), [.unknown, .below, .within, .unknown, .skipped])
    }

    func testReviewComparesHoldTargetsWithoutRIRConversionOrSummingSides() throws {
        var workout = session(at: 100, reps: 8)
        workout.exercises[0].exercise.isometric = true
        let prescription = TrainingSetPrescription(targetDurationSeconds: 30, targetRPE: 7)
        var actual = TrainingSet(number: 1, done: true, durationSeconds: 28, prescription: prescription)
        actual.actualRIR = 2
        var invalid = actual
        invalid.id = UUID()
        invalid.durationSeconds = nil
        workout.exercises[0].sets = [actual, invalid]

        let scalar = try XCTUnwrap(TrainingLocalReview.make(session: workout, history: [])).targets
        XCTAssertEqual(scalar.quantity.map(\.outcome), [.below, .unknown])
        XCTAssertTrue(scalar.effort.isEmpty)

        workout.exercises[0].exercise.separateSides = true
        workout.exercises[0].sets[0].leftSeconds = 15
        workout.exercises[0].sets[0].rightSeconds = 15
        let paired = try XCTUnwrap(TrainingLocalReview.make(session: workout, history: [])).targets
        XCTAssertTrue(paired.quantity.isEmpty)
    }

    private func timedSession() -> TrainingSession {
        var workout = session(at: 100, reps: 8)
        let prior = workout.start.addingTimeInterval(10)
        let later = prior.addingTimeInterval(50)
        workout.end = later.addingTimeInterval(1)
        workout.exercises[0].sets[0].completedAt = prior
        var next = TrainingSet(number: 2, kg: 20, reps: 8, done: true)
        next.completedAt = later
        next.effortTiming = .init(key: "synthetic", estimatedSeconds: 25, observedSeconds: 20,
                                 lateSeconds: 0, eligibleForLearning: true,
                                 interval: .init(previousConfirmation: prior, nominalRecovery: 30,
                                                 scheduledDeadline: prior.addingTimeInterval(30), completedAt: later,
                                                 estimatedWork: 25, earlyReadyAt: nil, exclusions: []))
        workout.exercises[0].sets.append(next)
        return workout
    }

    func testReviewOnlyAppearsOnFinishedNonAbandonedSessions() {
        var value = session(at: 100, reps: 8)
        value.end = nil
        XCTAssertNil(TrainingLocalReview.make(session: value, history: []))
        value.end = value.start.addingTimeInterval(30)
        value.wasAbandoned = true
        XCTAssertNil(TrainingLocalReview.make(session: value, history: []))
    }
}
