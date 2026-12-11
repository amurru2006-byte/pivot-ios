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

    func testReviewOnlyAppearsOnFinishedNonAbandonedSessions() {
        var value = session(at: 100, reps: 8)
        value.end = nil
        XCTAssertNil(TrainingLocalReview.make(session: value, history: []))
        value.end = value.start.addingTimeInterval(30)
        value.wasAbandoned = true
        XCTAssertNil(TrainingLocalReview.make(session: value, history: []))
    }
}
