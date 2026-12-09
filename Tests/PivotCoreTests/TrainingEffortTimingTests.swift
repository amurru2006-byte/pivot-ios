import XCTest
@testable import PivotCore

final class TrainingEffortTimingTests: XCTestCase {
    private let now=Date(timeIntervalSince1970:1_700_000_000)
    private func session() -> TrainingSession {
        let e=TrainingExercise(id:"bench-qa",name:"Bench Press",sets:2,reps:"3",restSeconds:90,coachNotes:"")
        return .init(planID:UUID(),dayName:"Timing QA",start:now,exercises:[.init(exercise:e,sets:[.init(number:1,kg:50,reps:3),.init(number:2,kg:50,reps:3)])])
    }
    func testAllowanceIncludesPreparationExecutionAndPhoneWithoutEarlyRed() throws {
        var s=session();TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:0,now:now)
        let window=try XCTUnwrap(s.effortWindow)
        XCTAssertEqual(window.readyAt,now.addingTimeInterval(90));XCTAssertGreaterThan(window.estimatedSeconds,45)
        XCTAssertEqual(window.lateSeconds(at:window.lateAt.addingTimeInterval(-1)),0)
        XCTAssertEqual(window.lateSeconds(at:window.lateAt.addingTimeInterval(7)),7)
    }
    func testCompletionFreezesDelayAndClearsWindowWithoutStartButton() throws {
        var s=session();TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:0,now:now)
        let window=try XCTUnwrap(s.effortWindow)
        TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:1,now:window.lateAt.addingTimeInterval(12))
        XCTAssertEqual(s.exercises[0].sets[1].effortTiming?.lateSeconds,12);XCTAssertNil(s.effortWindow)
        XCTAssertEqual(s.exercises[0].sets[1].effortTiming?.estimatedSeconds,window.estimatedSeconds)
    }
    func testResetMovesActualCountdownWithoutMovingNominalClock() throws {
        var value = session()
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 0, now: now), .performed)
        let previous = try XCTUnwrap(value.effortWindow)
        let resetAt = now.addingTimeInterval(10)
        TrainingRecovery.reset(in: &value, now: resetAt)
        XCTAssertFalse(value.effortWindow?.eligibleForLearning ?? true)
        XCTAssertEqual(value.effortWindow?.readyAt, previous.readyAt)
        XCTAssertEqual(value.rest?.deadline, previous.readyAt.addingTimeInterval(10))
        XCTAssertEqual(value.effortWindow?.recoveryChanges?.last?.occurredAt, resetAt)
        XCTAssertEqual(value.effortWindow?.recoveryChanges?.last?.kind, .reset)
    }
    func testLearningUsesConsistentSamplesAndRejectsTenMinuteOutlier() throws {
        var library=TrainingLibrary()
        for duration in [55,57,56,600] {
            var s=session();s.exercises[0].sets[0].done=true
            s.exercises[0].sets[0].effortTiming = .init(key:"qa",estimatedSeconds:60,observedSeconds:duration,lateSeconds:max(0,duration-60),eligibleForLearning:true)
            library.sessions.append(s)
        }
        XCTAssertEqual(TrainingEffortTiming.estimate(key:"qa",seed:60,library:library),56)
        XCTAssertEqual(TrainingEffortTiming.estimate(key:"other",seed:60,library:library),60)
    }
    func testRepsTempoAndVariantAreDistinctLearningContexts() {
        let s=session(),e=s.exercises[0].exercise;var a=s.exercises[0].sets[0],b=a;b.reps=8
        XCTAssertNotEqual(TrainingEffortTiming.key(exercise:e,sets:[a]),TrainingEffortTiming.key(exercise:e,sets:[b]))
        XCTAssertGreaterThan(TrainingEffortTiming.seed(exercise:e,sets:[b]),TrainingEffortTiming.seed(exercise:e,sets:[a]))
        a.reps=0;XCTAssertEqual(TrainingEffortTiming.reps(a,exercise:e),3)
    }
    func testHeavyDropRoundKeepsSingleWindowAndRestStartsAfterLastMember() throws {
        var s=session();let group=UUID();let p=TrainingSetPrescription(targetReps:3,sequenceGroupID:group,roundNumber:1,sequenceOrder:1)
        let d=TrainingSetPrescription(kind:.dropSet,targetReps:3,dropSetParentSetID:p.id,sequenceGroupID:group,roundNumber:1,sequenceOrder:2)
        s.exercises[0].sets[0].prescription=p;s.exercises[0].sets[1].prescription=d;s.exercises[0].sets[1].kind = .dropSet
        TrainingEffortTiming.prepare(in:&s,library:nil,now:now);let window=try XCTUnwrap(s.effortWindow)
        TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:0,now:now.addingTimeInterval(10))
        XCTAssertNil(s.rest);XCTAssertEqual(s.effortWindow,window)
        TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:1,now:window.lateAt.addingTimeInterval(4))
        XCTAssertNotNil(s.rest);XCTAssertEqual(s.exercises[0].sets[1].effortTiming?.lateSeconds,4)
    }
    func testLegacyHistoryStaysUntimedAndNewWindowRoundTrips() throws {
        var s=session();var data=AppData();data.training = TrainingLibrary(sessions:[s])
        let old=try BackupCodec.decode(BackupCodec.encode(data));XCTAssertNil(old.training?.sessions[0].effortWindow)
        TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:0,now:now);data.training?.sessions=[s]
        let result=try BackupCodec.decode(BackupCodec.encode(data));XCTAssertEqual(result.training?.sessions[0].effortWindow,s.effortWindow)
    }
    func testMinuteSecondFormattingAndReopenDoNotKeepOldSample() throws {
        XCTAssertEqual(TrainingEffortTiming.clock(90),"01:30");XCTAssertEqual(TrainingEffortTiming.clock(3600),"60:00")
        var s=session();TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:0,now:now)
        let window=try XCTUnwrap(s.effortWindow);TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:1,now:window.lateAt)
        TrainingCompletion.toggle(in:&s,exerciseIndex:0,setIndex:1,now:window.lateAt.addingTimeInterval(1))
        XCTAssertNil(s.exercises[0].sets[1].effortTiming)
    }

    func testExplicitLateLogKeepsPerformanceAndTapButDoesNotLearnFromInterval() throws {
        var ordinary = session()
        TrainingCompletion.toggle(in: &ordinary, exerciseIndex: 0, setIndex: 0, now: now)
        let target = try XCTUnwrap(ordinary.effortWindow)
        let tap = target.lateAt.addingTimeInterval(10)
        var late = ordinary
        XCTAssertEqual(TrainingCompletion.toggle(in: &ordinary, exerciseIndex: 0, setIndex: 1, now: tap), .performed)
        XCTAssertEqual(TrainingCompletion.toggle(in: &late, exerciseIndex: 0, setIndex: 1, now: tap, recordedLate: true), .performed)
        let ordinarySet = ordinary.exercises[0].sets[1]
        let lateSet = late.exercises[0].sets[1]
        XCTAssertEqual(lateSet.kg, ordinarySet.kg)
        XCTAssertEqual(lateSet.reps, ordinarySet.reps)
        XCTAssertEqual(lateSet.completedAt, tap)
        XCTAssertEqual(lateSet.recordedLate, true)
        XCTAssertNil(ordinarySet.recordedLate)
        XCTAssertNil(late.exercises[0].sets[0].actualRestSeconds)
        let ordinaryTiming = try XCTUnwrap(ordinarySet.effortTiming)
        let lateTiming = try XCTUnwrap(lateSet.effortTiming)
        XCTAssertTrue(ordinaryTiming.eligibleForLearning)
        XCTAssertFalse(lateTiming.eligibleForLearning)
        XCTAssertEqual(ordinaryTiming.lateSeconds, lateTiming.lateSeconds)
        XCTAssertEqual(lateTiming.interval?.completedAt, tap)
        XCTAssertEqual(lateTiming.interval?.exclusions, [.lateLog])
        XCTAssertEqual(lateTiming.interval?.learningWeight, 0)
        var data = AppData()
        data.training = TrainingLibrary(sessions: [late])
        let decoded = try BackupCodec.decode(BackupCodec.encode(data))
        XCTAssertEqual(decoded.training?.sessions.first?.exercises.first?.sets.last, lateSet)
    }

    func testEarlyReadyDoesNotBringForwardRedAndPreservesBothWindows() throws {
        var value = session()
        TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 0, now: now)
        let before = try XCTUnwrap(value.effortWindow)
        let ready = before.readyAt.addingTimeInterval(-15)
        TrainingEffortTiming.recordEarlyReady(in: &value, now: ready)
        TrainingCompletion.finishRest(in: &value, now: ready)
        XCTAssertNil(value.rest)
        XCTAssertEqual(value.effortWindow?.earlyReadyAt, ready)
        XCTAssertEqual(value.effortWindow?.lateAt, before.lateAt)
        XCTAssertEqual(value.effortWindow?.lateSeconds(at: before.lateAt.addingTimeInterval(-1)), 0)
        let confirm = before.lateAt.addingTimeInterval(10)
        TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 1, now: confirm)
        let effort = try XCTUnwrap(value.exercises[0].sets[1].effortTiming)
        XCTAssertEqual(effort.lateSeconds, 10)
        XCTAssertEqual(effort.interval?.learningWeight, 0.7)
        XCTAssertEqual(effort.interval?.nominalWorkWindow, Double(before.estimatedSeconds + 10))
        XCTAssertEqual(effort.interval?.earlyWorkWindow, Double(before.estimatedSeconds + 25))
    }

    func testEarlyButEligibleSamplesContributeLessToTimingEstimate() {
        var library = TrainingLibrary()
        for (index, seconds) in [55, 65, 70].enumerated() {
            let start = now.addingTimeInterval(Double(index * 500))
            let due = start.addingTimeInterval(60)
            let interval = TrainingIntervalMeasurement(previousConfirmation: start, nominalRecovery: 60,
                scheduledDeadline: due, completedAt: due.addingTimeInterval(Double(seconds)),
                estimatedWork: 60, earlyReadyAt: index == 0 ? nil : due.addingTimeInterval(-20), exclusions: [])
            var value = session()
            value.start = start
            value.exercises[0].sets[0].done = true
            value.exercises[0].sets[0].effortTiming = .init(key: "qa", estimatedSeconds: 60,
                observedSeconds: seconds, lateSeconds: max(0, seconds - 60), eligibleForLearning: true, interval: interval)
            library.sessions.append(value)
        }
        XCTAssertEqual(TrainingEffortTiming.estimate(key: "qa", seed: 60, library: library), 55)
    }

    func testSuspensionPreservesWorkAndExcludesAffectedIntervalOnly() throws {
        var value = session()
        TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 0, now: now)
        let due = try XCTUnwrap(value.effortWindow?.readyAt)
        let pause = now.addingTimeInterval(30)
        XCTAssertTrue(TrainingSessionSuspension.suspend(&value, now: pause))
        XCTAssertFalse(TrainingSessionSuspension.suspend(&value, now: pause))
        XCTAssertNil(value.rest)
        XCTAssertTrue(value.exercises[0].sets[0].done)
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 1, now: pause), .invalid)
        let restored = try JSONDecoder().decode(TrainingSession.self, from: JSONEncoder().encode(value))
        XCTAssertTrue(restored.isSuspended)
        XCTAssertEqual(TrainingSessionSuspension.effectiveSeconds(restored, at: pause.addingTimeInterval(120)), 30)
        let resume = pause.addingTimeInterval(180)
        XCTAssertTrue(TrainingSessionSuspension.resume(&value, now: resume))
        XCTAssertEqual(value.effortWindow?.readyAt, due)
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 1, now: resume.addingTimeInterval(60)), .performed)
        XCTAssertEqual(value.exercises[0].sets[1].effortTiming?.interval?.exclusions, [.sessionInterruption])
        XCTAssertEqual(value.exercises[0].sets[1].effortTiming?.eligibleForLearning, false)
        XCTAssertEqual(TrainingSessionSuspension.effectiveSeconds(value, at: resume.addingTimeInterval(60)), 90)
    }

    func testFinishingSuspendedWorkoutClosesInterruptionAtRealEnd() throws {
        var value = session()
        let pause = now.addingTimeInterval(25)
        XCTAssertTrue(TrainingSessionSuspension.suspend(&value, now: pause))
        XCTAssertFalse(TrainingSessionSuspension.resume(&value, now: now))
        let end = pause.addingTimeInterval(75)
        let done = try TrainingFinalization.completed(value, now: end)
        XCTAssertEqual(done.end, end)
        XCTAssertEqual(done.interruptions?.last?.endedAt, end)
        XCTAssertFalse(done.isSuspended)
        XCTAssertEqual(TrainingSessionSuspension.effectiveSeconds(done), 25)
    }
    func testStartingAnotherWorkoutFindsOpenSessionsIncludingSuspendedWithoutMutatingHistory() throws {
        var current = session()
        current.id = UUID()
        var open = session()
        open.id = UUID()
        open.start = current.start.addingTimeInterval(-120)
        var suspended = session()
        suspended.id = UUID()
        suspended.start = current.start.addingTimeInterval(-60)
        XCTAssertTrue(TrainingSessionSuspension.suspend(&suspended, now: current.start))
        var closed = session()
        closed.id = UUID()
        closed.end = current.start
        var library = TrainingLibrary()
        library.sessions = [closed, open, current, suspended]
        XCTAssertEqual(library.openSessions(excluding: current.id).map(\.id), [suspended.id, open.id])
        XCTAssertEqual(library.sessions, [closed, open, current, suspended])
    }

    func testRetroactiveWorkoutKeepsResultsWithoutInventingSetTimesOrLearningSamples() throws {
        let draft = session()
        let first = draft.exercises[0].sets[0].id
        let actualStart = now.addingTimeInterval(-3600)
        let actualEnd = now.addingTimeInterval(-1200)
        let history = try TrainingRetroactiveRecording.completed(draft, performedFrom: actualStart,
            performedTo: actualEnd, performedSetIDs: [first], recordedAt: now)
        XCTAssertEqual(history.start, actualStart)
        XCTAssertEqual(history.end, actualEnd)
        XCTAssertEqual(history.retroactiveRecordedAt, now)
        XCTAssertEqual(history.durationExcluded, true)
        XCTAssertNil(history.rest)
        XCTAssertNil(history.effortWindow)
        XCTAssertTrue(history.exercises[0].sets[0].done)
        XCTAssertEqual(history.exercises[0].sets[0].kg, 50)
        XCTAssertEqual(history.exercises[0].sets[0].reps, 3)
        XCTAssertNil(history.exercises[0].sets[0].completedAt)
        XCTAssertNil(history.exercises[0].sets[0].actualRestSeconds)
        XCTAssertNil(history.exercises[0].sets[0].effortTiming)
        XCTAssertFalse(history.exercises[0].sets[1].done)
        XCTAssertEqual(try JSONDecoder().decode(TrainingSession.self, from: JSONEncoder().encode(history)), history)
    }

    func testRetroactiveWorkoutRejectsInventedTimesOrAnExistingLiveSession() throws {
        var draft = session()
        let first = draft.exercises[0].sets[0].id
        let actualStart = now.addingTimeInterval(-3600)
        XCTAssertThrowsError(try TrainingRetroactiveRecording.completed(draft, performedFrom: actualStart,
            performedTo: now.addingTimeInterval(1), performedSetIDs: [first], recordedAt: now))
        XCTAssertThrowsError(try TrainingRetroactiveRecording.completed(draft, performedFrom: actualStart,
            performedTo: now, performedSetIDs: [UUID()], recordedAt: now))
        XCTAssertEqual(TrainingCompletion.toggle(in: &draft, exerciseIndex: 0, setIndex: 0, now: now), .performed)
        XCTAssertThrowsError(try TrainingRetroactiveRecording.completed(draft, performedFrom: actualStart,
            performedTo: now, performedSetIDs: [first], recordedAt: now))
    }

    func testAddingOneMissingHistoricalSetDoesNotAlterExistingTimesOrStartTimer() throws {
        var value = session()
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 0, now: now), .performed)
        value = try TrainingFinalization.completed(value, now: now.addingTimeInterval(90))
        let previous = value.exercises[0].sets[0]
        let end = value.end
        let actualWindow = value.effortWindow
        let recorded = now.addingTimeInterval(3600)
        XCTAssertTrue(TrainingRetroactiveRecording.completeMissingSet(in: &value, exerciseIndex: 0, setIndex: 1, recordedAt: recorded))
        let late = value.exercises[0].sets[1]
        XCTAssertTrue(late.done)
        XCTAssertEqual(late.retroactiveRecordedAt, recorded)
        XCTAssertNil(late.completedAt)
        XCTAssertNil(late.effortTiming)
        XCTAssertNil(late.actualRestSeconds)
        XCTAssertNil(value.rest)
        XCTAssertEqual(value.effortWindow, actualWindow)
        XCTAssertEqual(value.end, end)
        XCTAssertEqual(value.exercises[0].sets[0], previous)
        XCTAssertFalse(TrainingRetroactiveRecording.completeMissingSet(in: &value, exerciseIndex: 0, setIndex: 1, recordedAt: recorded))
    }

    func testIntensityConvertsOnlyExplicitRepScaleAndKeepsRangesInOrder() {
        let lift = session().exercises[0].exercise
        var p = TrainingSetPrescription(targetReps: 8, targetRPE: 7, targetRPEMax: 8)
        XCTAssertEqual(TrainingIntensityPresentation.target(p, exercise: lift), .init(unit: .rpe, lower: 7, upper: 8))
        p.rpeScale = .repetitionsInReserve
        XCTAssertEqual(TrainingIntensityPresentation.target(p, exercise: lift), .init(unit: .rir, lower: 2, upper: 3))
        XCTAssertEqual(p.targetRPE, 7)
        p.targetRPEMax = nil
        XCTAssertEqual(TrainingIntensityPresentation.target(p, exercise: lift), .init(unit: .rir, lower: 3, upper: nil))
        var timed = lift
        timed.isometric = true
        p.targetReps = nil
        p.targetDurationSeconds = 45
        XCTAssertEqual(TrainingIntensityPresentation.target(p, exercise: timed), .init(unit: .rpe, lower: 7, upper: nil))
        var mobility = lift
        mobility.activityRole = .mobility
        XCTAssertNil(TrainingIntensityPresentation.target(p, exercise: mobility))
    }

    func testLoadFieldsSeparateBodyweightFromExplicitZeroAndUnknownLoad() {
        var exercise = session().exercises[0].exercise
        let absent = TrainingSet(number: 1, reps: 8)
        let zero = TrainingSet(number: 1, kg: 0, reps: 8)
        XCTAssertTrue(absent.showsStandardLoadField(exercise))
        XCTAssertFalse(absent.canComplete(exercise))
        XCTAssertTrue(zero.canComplete(exercise))
        exercise.bodyweightOnly = true
        XCTAssertFalse(absent.showsStandardLoadField(exercise))
        XCTAssertTrue(absent.canComplete(exercise))
        XCTAssertNil(absent.kg)
        XCTAssertTrue(zero.showsStandardLoadField(exercise))
        XCTAssertEqual(zero.kg, 0)
        exercise.isometric = true
        XCTAssertFalse(absent.showsStandardLoadField(exercise))
        exercise.weightedHold = true
        XCTAssertTrue(absent.showsStandardLoadField(exercise))
    }

    func testMissingRIRAsksForConfirmationWithoutPromotingALoad() {
        var log = session().exercises[0]
        log.sets[0].done = true
        log.sets[1].done = true
        let rule = TrainingProgressionRule(repMin: 2, repMax: 3, targetRIR: 2, targetRIRMax: 3, loadIncrement: 2.5)
        XCTAssertTrue(rule.requiresEffortConfirmation(for: log))
        XCTAssertNil(rule.suggestion(for: log))
        log.sets[0].actualRIR = 0
        XCTAssertFalse(rule.requiresEffortConfirmation(for: log))
        log.sets[0].actualRIR = 2
        log.sets[1].actualRIR = 3
        XCTAssertNotNil(rule.suggestion(for: log))
    }

    func testRoundCompletionStartsOnlyOneRestAndAnchorsTheNextInterval() throws {
        var value = session()
        let prescriptions = TrainingRound.prescriptions(number: 1, unilateral: false)
        let components = prescriptions.enumerated().map { index, p in
            TrainingSet(number: index + 1, kg: 40, reps: 10, kind: p.kind, prescription: p)
        }
        let next = TrainingSet(number: 3, kg: 30, reps: 10)
        value.exercises[0].sets = components + [next]
        XCTAssertNil(value.rest)
        XCTAssertEqual(TrainingRound.complete(in: &value, exerciseIndex: 0, setID: components[0].id, now: now), .performed)
        XCTAssertEqual(value.rest?.setID, components.last?.id)
        XCTAssertEqual(value.exercises[0].sets[0].appliedRestSeconds, 0)
        XCTAssertEqual(value.exercises[0].sets[1].appliedRestSeconds, 150)
        XCTAssertEqual(value.effortWindow?.previousConfirmation, now)
        XCTAssertEqual(value.effortWindow?.nominalRecovery, 150)
        let window = try XCTUnwrap(value.effortWindow)
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 2, now: window.lateAt), .performed)
        let measured = try XCTUnwrap(value.exercises[0].sets[2].effortTiming?.interval)
        XCTAssertEqual(measured.previousConfirmation, now)
    }

    func testRoundComponentOrderFollowsPrescriptionNotStorageOrSide() throws {
        let prescriptions = TrainingRound.prescriptions(number: 1, unilateral: true)
        let initial = prescriptions.enumerated().map { index, p in
            TrainingSet(number: index + 1, kind: p.kind, prescription: p)
        }
        var log = session().exercises[0]
        log.sets = Array(initial.reversed())
        let ordered = try XCTUnwrap(TrainingRound.containing(initial[0], in: log))
        XCTAssertEqual(ordered.components.map(\.id), initial.map(\.id))
        XCTAssertEqual(ordered.components.map(\.performedSide), [.right, .left, .left, .right])
    }

    func testAbandonmentPreservesPerformanceClosesPauseAndDoesNotInventRecovery() throws {
        var value = session()
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 0, now: now), .performed)
        XCTAssertNotNil(value.rest)
        let active = try TrainingFinalization.abandoned(value, now: now.addingTimeInterval(10))
        XCTAssertEqual(active.exercises, value.exercises)
        XCTAssertNil(active.rest)
        XCTAssertNil(active.effortWindow)
        XCTAssertTrue(TrainingSessionSuspension.suspend(&value, now: now.addingTimeInterval(15)))
        let end = now.addingTimeInterval(60)
        let closed = try TrainingFinalization.abandoned(value, now: end)
        XCTAssertEqual(closed.id, value.id)
        XCTAssertEqual(closed.end, end)
        XCTAssertEqual(closed.interruptions?.last?.endedAt, end)
        XCTAssertEqual(closed.exercises, value.exercises)
        XCTAssertEqual(closed.durationExcluded, true)
        XCTAssertEqual(closed.wasAbandoned, true)
        XCTAssertTrue(TrainingLibrary(sessions: [closed]).openSessions(excluding: UUID()).isEmpty)
        let bytes = try JSONEncoder().encode(closed)
        XCTAssertEqual(try JSONDecoder().decode(TrainingSession.self, from: bytes), closed)
        XCTAssertThrowsError(try TrainingFinalization.abandoned(closed, now: end))
    }

    func testRecoveryChangesPreserveOriginalScheduleAndExcludeOnlyAfterRealEvents() throws {
        var value = session()
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 0, now: now), .performed)
        let original = try XCTUnwrap(value.effortWindow?.readyAt)
        TrainingRecovery.togglePause(in: &value, now: now.addingTimeInterval(10))
        TrainingRecovery.togglePause(in: &value, now: now.addingTimeInterval(20))
        TrainingRecovery.reset(in: &value, now: now.addingTimeInterval(30))
        XCTAssertEqual(value.effortWindow?.readyAt, original)
        TrainingRecovery.adjust(in: &value, by: 15, now: now.addingTimeInterval(40))
        let revised = original.addingTimeInterval(15)
        XCTAssertEqual(value.effortWindow?.readyAt, revised)
        XCTAssertEqual(TrainingCompletion.toggle(in: &value, exerciseIndex: 0, setIndex: 1, now: revised.addingTimeInterval(80)), .performed)
        let interval = try XCTUnwrap(value.exercises[0].sets[1].effortTiming?.interval)
        XCTAssertEqual(interval.originalScheduledDeadline, original)
        XCTAssertEqual(interval.scheduledDeadline, revised)
        XCTAssertEqual(interval.nominalRecovery, 90)
        XCTAssertEqual(interval.recoveryChanges?.map(\.kind), [.paused, .resumed, .reset, .edited])
        XCTAssertEqual(interval.exclusions, [.recoveryEdited, .recoveryPaused, .recoveryReset])
        XCTAssertEqual(interval.learningWeight, 0)
    }

}
