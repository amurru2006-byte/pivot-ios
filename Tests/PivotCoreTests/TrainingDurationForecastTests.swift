import Foundation
import XCTest
@testable import PivotCore

final class TrainingDurationForecastTests: XCTestCase {
    private func sample(_ key: String, _ seconds: Int, exclusions: [TrainingIntervalMeasurement.Exclusion] = [],
                        early: Int? = nil, withInterval: Bool = true) -> TrainingEffortSample {
        let start = Date(timeIntervalSinceReferenceDate: 10_000)
        let deadline = start.addingTimeInterval(90)
        return .init(key: key, estimatedSeconds: 60, observedSeconds: seconds,
                     lateSeconds: max(0, seconds - 60), eligibleForLearning: true,
                     interval: withInterval ? .init(previousConfirmation: start, nominalRecovery: 90,
                         scheduledDeadline: deadline, completedAt: deadline.addingTimeInterval(Double(seconds)),
                         estimatedWork: 60, earlyReadyAt: early.map { deadline.addingTimeInterval(-Double($0)) },
                         exclusions: exclusions) : nil)
    }

    func testNewProgramGetsAUsefulRangeAndCountsEachDurationOnce() throws {
        let result = TrainingDurationForecast.estimate(
            steps: [.init(key: "panca", fallbackSeconds: 60), .init(key: "tirata", fallbackSeconds: 40)],
            warmup: 100, recovery: 90, transitions: 20, margin: 30)
        XCTAssertEqual(result.work, 100)
        XCTAssertEqual(result.total, 340)
        XCTAssertEqual(result.stepsUsingHistory, 0)
        XCTAssertLessThan(result.lower, result.total)
        XCTAssertGreaterThan(result.upper, result.total)
        XCTAssertEqual(try JSONDecoder().decode(TrainingDurationForecast.Estimate.self,
                     from: JSONEncoder().encode(result)), result)
    }

    func testComparableMovementReusesObservationsAndKeepsVariantsSeparate() {
        let evidence = TrainingDurationForecast.Evidence(orderedSamples:
            [sample("panca", 72), sample("panca", 68), sample("panca", 70), sample("panca", 600)])
        let ordinary = TrainingDurationForecast.work(for: .init(key: "panca", fallbackSeconds: 60), evidence: evidence)
        let paused = TrainingDurationForecast.work(for: .init(key: "panca-pausa", fallbackSeconds: 80), evidence: evidence)
        XCTAssertEqual(ordinary.seconds, 70)
        XCTAssertEqual(ordinary.sampleCount, 3)
        XCTAssertEqual(ordinary.source, .recentComparable)
        XCTAssertEqual(paused.seconds, 80)
        XCTAssertEqual(paused.source, .conservative)
    }

    func testLateInterruptedTransitionAndLegacySamplesDoNotTrain() {
        let evidence = TrainingDurationForecast.Evidence(orderedSamples:
            [sample("panca", 72), sample("panca", 70, exclusions: [.lateLog]),
             sample("panca", 80, exclusions: [.sessionInterruption]),
             sample("panca", 84, exclusions: [.transition]), sample("panca", 70, withInterval: false)])
        let result = TrainingDurationForecast.work(for: .init(key: "panca", fallbackSeconds: 60), evidence: evidence)
        XCTAssertEqual(result.sampleCount, 1)
        XCTAssertEqual(result.seconds, 60)
        XCTAssertEqual(result.source, .conservative)
    }

    func testEarlySignalsUseNominalWindowAndWeakerWeight() {
        let evidence = TrainingDurationForecast.Evidence(orderedSamples:
            [sample("panca", 68), sample("panca", 70, early: 10), sample("panca", 69, early: 25),
             sample("panca", 90, early: 35)])
        let result = TrainingDurationForecast.work(for: .init(key: "panca", fallbackSeconds: 60), evidence: evidence)
        XCTAssertEqual(result.sampleCount, 3)
        XCTAssertEqual(result.seconds, 68)
        XCTAssertEqual(result.source, .recentComparable)
    }

    func testPlannedWorkoutDoesNotCountFinalRestOrOverlapTransition() throws {
        let first = TrainingExercise(id: "first", name: "Press", sets: 2, reps: "8", restSeconds: 30, coachNotes: "")
        let second = TrainingExercise(id: "second", name: "Row", sets: 1, reps: "8", restSeconds: 90, coachNotes: "")
        let day = TrainingDay(id: "day", name: "Test", exercises: [first, second])
        let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Test", days: [day]))
        let session = TrainingLibrary().makeSession(plan: plan, day: day, eventID: nil)
        let estimate = try XCTUnwrap(TrainingDurationForecast.planned(session: session, transitionAllowance: 45, margin: 20))
        XCTAssertEqual(estimate.stepCount, 3)
        XCTAssertEqual(estimate.recovery, 60)
        XCTAssertEqual(estimate.transitions, 15)
        XCTAssertEqual(estimate.margin, 20)
        XCTAssertEqual(estimate.total, estimate.work + 95)
    }

    func testSnapshotPreservesUntrainedRangeWithoutChangingLegacyHistory() throws {
        let exercise = TrainingExercise(id: "first", name: "Press", sets: 2, reps: "8", restSeconds: 30, coachNotes: "")
        let day = TrainingDay(id: "day", name: "Test", exercises: [exercise])
        let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Test", days: [day]))
        let now = Date(timeIntervalSinceReferenceDate: 10_000)
        var session = TrainingLibrary().makeSession(plan: plan, day: day, eventID: nil, now: now)
        let estimate = try XCTUnwrap(TrainingDurationForecast.planned(session: session))
        let prediction = try XCTUnwrap(TrainingDurationPrediction.captureForecast(estimate, session: session, now: now))
        XCTAssertEqual(prediction.exerciseForecast, estimate)
        XCTAssertEqual(prediction.expectedMinutes, estimate.minutes)
        XCTAssertTrue(prediction.sampleIDs.isEmpty)
        let stored = try JSONDecoder().decode(TrainingDurationPrediction.self, from: JSONEncoder().encode(prediction))
        XCTAssertEqual(stored, prediction)
        session.end = now.addingTimeInterval(600)
        XCTAssertNil(stored.actualMinutes(for: session))
        XCTAssertNil(TrainingDurationPrediction.captureForecast(estimate, session: session, now: now))
    }
}
