import XCTest
@testable import PivotCore

final class WorkoutCameraTests: XCTestCase {
    private func feed(_ angle: Double?, from time: Double, into counter: inout WorkoutRepCounter) {
        for tick in 0...2 { counter.observe(angle: angle, at: time + Double(tick) * 0.1) }
    }

    private func frame(_ angle: Double, aspect: Double = 0.75, people: Int = 1,
                       confidence: Double = 0.9, offset: Double = 0) -> WorkoutPoseFrame {
        let radians = angle * .pi / 180
        let points = [
            WorkoutPosePoint(x: 0.5 + 0.18 * sin(radians) / aspect + offset,
                             y: 0.5 - 0.18 * cos(radians), confidence: confidence),
            WorkoutPosePoint(x: 0.5 + offset, y: 0.5, confidence: confidence),
            WorkoutPosePoint(x: 0.5 + offset, y: 0.25, confidence: confidence)
        ]
        return WorkoutPoseFrame(people: people, aspectRatio: aspect, left: points, right: [])
    }

    @discardableResult private func feed(_ frame: WorkoutPoseFrame?, from time: Double,
                                         into tracker: inout WorkoutPoseTracker) -> WorkoutPoseTracker.Sample {
        var last = tracker.observe(frame, at: time)
        for tick in 1...2 { last = tracker.observe(frame, at: time + Double(tick) * 0.1) }
        return last
    }

    func testDeadliftCountsTheFirstPullAndRequiresAnotherLoweredPosition() {
        var counter = WorkoutRepCounter(movement: .deadlift)
        feed(100, from: 0, into: &counter)
        feed(165, from: 0.3, into: &counter)
        feed(165, from: 0.6, into: &counter)
        XCTAssertEqual(counter.repetitions, 1)
        feed(100, from: 0.9, into: &counter)
        feed(165, from: 1.2, into: &counter)
        XCTAssertEqual(counter.repetitions, 2)
    }

    func testRomanianDeadliftAndBenchRequireTheirOwnStartingPositionAndRange() {
        var rdl = WorkoutRepCounter(movement: .romanianDeadlift)
        feed(100, from: 0, into: &rdl)
        feed(165, from: 0.3, into: &rdl)
        XCTAssertEqual(rdl.repetitions, 0)
        feed(100, from: 0.6, into: &rdl)
        feed(165, from: 0.9, into: &rdl)
        XCTAssertEqual(rdl.repetitions, 1)
        var bench = WorkoutRepCounter(movement: .benchPress)
        feed(165, from: 0, into: &bench)
        feed(115, from: 0.3, into: &bench)
        feed(165, from: 0.6, into: &bench)
        XCTAssertEqual(bench.repetitions, 0)
        feed(95, from: 0.9, into: &bench)
        feed(165, from: 1.2, into: &bench)
        XCTAssertEqual(bench.repetitions, 1)
    }

    func testMissingAndMultiplePeopleDiscardPartialCyclesButKeepCompletedReps() {
        var tracker = WorkoutPoseTracker(movement: .squat)
        feed(frame(165), from: 0, into: &tracker)
        feed(frame(100), from: 0.3, into: &tracker)
        XCTAssertEqual(feed(frame(165), from: 0.6, into: &tracker).repetitions, 1)
        feed(frame(100), from: 0.9, into: &tracker)
        XCTAssertEqual(tracker.observe(frame(100, people: 2), at: 1.2).issue, .multiplePeople)
        XCTAssertEqual(feed(frame(165), from: 1.3, into: &tracker).repetitions, 1)
        feed(frame(100), from: 1.6, into: &tracker)
        XCTAssertEqual(tracker.observe(nil, at: 1.9).issue, .noPerson)
        XCTAssertEqual(feed(frame(165), from: 2, into: &tracker).repetitions, 1)
    }

    func testAspectRatioIsAppliedBeforeComputingJointAngles() {
        for aspect in [0.5, 1, 2] {
            var tracker = WorkoutPoseTracker(movement: .squat)
            let top = feed(frame(165, aspect: aspect), from: 0, into: &tracker)
            XCTAssertEqual(top.tracking, .ready)
            XCTAssertEqual(top.aspectRatio, aspect)
            XCTAssertEqual(top.points.count, 3)
            feed(frame(100, aspect: aspect), from: 0.3, into: &tracker)
            XCTAssertEqual(feed(frame(165, aspect: aspect), from: 0.6, into: &tracker).repetitions, 1)
        }
    }

    func testConfidenceAndFrameEdgesPreventCountingUncertainJoints() {
        var tracker = WorkoutPoseTracker(movement: .squat)
        feed(frame(165), from: 0, into: &tracker)
        XCTAssertEqual(tracker.observe(frame(100, confidence: 0.1), at: 0.3).issue, .uncertain)
        XCTAssertEqual(feed(frame(165), from: 0.4, into: &tracker).repetitions, 0)
        let clipped = WorkoutPoseFrame(people: 1, aspectRatio: 0.75, left: [
            .init(x: 1, y: 0.5, confidence: 0.9),
            .init(x: 0.5, y: 0.5, confidence: 0.9),
            .init(x: 0.5, y: 0.25, confidence: 0.9)
        ], right: [])
        XCTAssertEqual(tracker.observe(clipped, at: 0.7).issue, .outsideFrame)
    }

    func testChangingVisibleSideRequiresAnewStartingPosition() {
        var tracker = WorkoutPoseTracker(movement: .squat)
        feed(frame(165), from: 0, into: &tracker)
        feed(frame(100), from: 0.3, into: &tracker)
        let rightOnly = WorkoutPoseFrame(people: 1, aspectRatio: 0.75, left: [], right: frame(165).left)
        XCTAssertEqual(tracker.observe(rightOnly, at: 0.6).issue, .uncertain)
        XCTAssertEqual(feed(rightOnly, from: 0.7, into: &tracker).repetitions, 0)
    }

    func testLongGapsAndCameraMovementRequireReacquisition() {
        var tracker = WorkoutPoseTracker(movement: .squat)
        feed(frame(165), from: 0, into: &tracker)
        feed(frame(100), from: 0.3, into: &tracker)
        XCTAssertEqual(feed(frame(165), from: 1.1, into: &tracker).repetitions, 0)
        XCTAssertEqual(tracker.observe(frame(165, offset: 0.34), at: 1.4).issue, .moved)
        XCTAssertEqual(tracker.interrupt().tracking, .reposition)
    }

    func testMalformedSamplesNeverCreateARepetitionOrExposeDrawingPoints() {
        var tracker = WorkoutPoseTracker(movement: .squat)
        feed(frame(165), from: 0, into: &tracker)
        let invalidRatio = WorkoutPoseFrame(people: 1, aspectRatio: .nan, left: frame(100).left, right: [])
        XCTAssertEqual(tracker.observe(invalidRatio, at: 0.3).issue, .uncertain)
        XCTAssertEqual(tracker.observe(frame(100, confidence: .nan), at: 0.4).points, [])
        let tiny = WorkoutPoseFrame(people: 1, aspectRatio: 0.75, left: [
            .init(x: 0.5, y: 0.51, confidence: 0.9),
            .init(x: 0.5, y: 0.5, confidence: 0.9),
            .init(x: 0.5, y: 0.49, confidence: 0.9)
        ], right: [])
        XCTAssertEqual(tracker.observe(tiny, at: 0.5).issue, .uncertain)
        XCTAssertEqual(tracker.observe(frame(165), at: .nan).issue, .interrupted)
        XCTAssertEqual(feed(frame(165), from: 0.6, into: &tracker).repetitions, 0)
    }

    func testResultChangesOnlyConfirmedFieldsAndPreservesExistingSetMetadata() {
        var set = TrainingSet(number: 1, kg: 60, reps: 5, note: "Nota sintetica")
        let original = set
        XCTAssertTrue(WorkoutCameraResult(repetitions: 8).apply(to: &set, expected: original))
        var expected = original
        expected.reps = 8
        XCTAssertEqual(set, expected)
        XCTAssertTrue(WorkoutCameraResult(repetitions: 8, toFailure: true).apply(to: &set, expected: expected))
        XCTAssertEqual(set.toFailure, true)
        XCTAssertFalse(set.done)
    }

    func testResultRejectsChangedCompletedAndSkippedSetsWithoutOverwritingThem() {
        let original = TrainingSet(number: 1, kg: 60, reps: 5)
        let result = WorkoutCameraResult(repetitions: 8)
        for change in ["weight", "repetitions", "note", "done", "skipped"] {
            var current = original
            switch change {
            case "weight": current.kg = 65
            case "repetitions": current.reps = 6
            case "note": current.note = "Modifica"
            case "done": current.done = true
            default: current.skipped = true
            }
            let before = current
            XCTAssertFalse(result.apply(to: &current, expected: original))
            XCTAssertEqual(current, before)
        }
        var current = original
        XCTAssertFalse(WorkoutCameraResult(repetitions: 0).apply(to: &current, expected: original))
        XCTAssertFalse(WorkoutCameraResult(repetitions: 1000).apply(to: &current, expected: original))
        XCTAssertEqual(current, original)
    }

    func testExerciseMatchingKeepsUnrelatedVariantsOutOfTheCameraMode() {
        var exercise = TrainingExercise(id: "sintetico", name: "Panca piana", sets: 3, reps: "8", restSeconds: 90, coachNotes: "")
        XCTAssertEqual(WorkoutCameraExercise.matching(exercise), .benchPress)
        exercise.name = "RDL"
        XCTAssertEqual(WorkoutCameraExercise.matching(exercise), .romanianDeadlift)
        exercise.name = "Stacco da terra"
        XCTAssertEqual(WorkoutCameraExercise.matching(exercise), .deadlift)
        exercise.name = "Panca inclinata"
        XCTAssertNil(WorkoutCameraExercise.matching(exercise))
        exercise.name = "Bulgarian Split Squat"
        XCTAssertNil(WorkoutCameraExercise.matching(exercise))
        exercise.name = "Nome personalizzato"
        exercise.catalogID = "exercise-bench-press"
        XCTAssertEqual(WorkoutCameraExercise.matching(exercise), .benchPress)
    }
}
