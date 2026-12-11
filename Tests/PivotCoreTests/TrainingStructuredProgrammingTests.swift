import XCTest
@testable import PivotCore

final class TrainingStructuredProgrammingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private enum Fixture: Equatable { case ordinary, squat, round }
    private func program(_ fixture: Fixture = .ordinary) -> TrainingProgram {
        .init(name: "Strutturato TEST", trainingMaxes: ["bench": 100], weeks: (1...12).map { w in
            var rows = [TrainingSetPrescription(targetReps: 10, targetLoadKg: 29, targetRIR: 1, targetRIRMax: 2, restSeconds: 90, failureRestSeconds: 120)]
            if fixture == .squat { rows = [.init(kind: .warmup, targetReps: 8, targetLoadKg: 20, restSeconds: 60), .init(targetReps: 5, targetLoadKg: 60, restSeconds: 180)] }
            if fixture == .round {
                rows = TrainingRound.prescriptions(number: 1, unilateral: true)
                for i in rows.indices { rows[i].targetLoadKg = rows[i].kind == .dropSet ? 20 : 36 }
            }
            let e = TrainingExercise(id: "row", name: fixture == .squat ? "Barbell Squat" : "Leg Extensions", sets: rows.count,
                reps: "10", restSeconds: fixture == .squat ? 180 : 90, coachNotes: "", separateSides: fixture == .round ? true : nil,
                prescribedSets: rows, trainingMaxKey: "bench", exerciseID: fixture == .squat ? "barbell_squat" : "leg_extensions")
            return TrainingWeek(id: "w\(w)", weekNumber: w, name: "W\(w)", phase: .strength,
                days: [.init(id: "w\(w)-day", name: "Seduta", exercises: [e])])
        })
    }
    private func library(_ p: TrainingProgram) throws -> TrainingLibrary {
        let plan = try p.plan(); return TrainingLibrary(plans: [plan], activePlanID: plan.id)
    }
    private func session(_ lib: TrainingLibrary) throws -> TrainingSession {
        try TrainingPlanSelection.makeActiveSession(planID: lib.activePlanID!, dayID: lib.activePlan!.payload.days[0].id,
            expectedWeekID: lib.activePlan!.selectedWeekID, eventID: nil, library: lib, now: now)
    }
    private func fill(_ value: inout TrainingSession) {
        for i in value.exercises[0].sets.indices {
            if value.exercises[0].exercise.separateSides == true {
                if value.exercises[0].sets[i].performedSide != .right { value.exercises[0].sets[i].leftReps = 10 }
                if value.exercises[0].sets[i].performedSide != .left { value.exercises[0].sets[i].rightReps = 10 }
            } else { value.exercises[0].sets[i].reps = 10 }
        }
    }
    func testAdditionalRoundAndWorkingSetKeepTargetsAndNoCompletedData() throws {
        var lib = try library(program(.round))
        var s = try session(lib)
        let before = s.prescriptionSnapshot, original = s.exercises[0].sets
        try TrainingSessionAdjustments.addRound(in: &s.exercises[0], maxes: s.trainingMaxSnapshot ?? [:], increment: 2.5)
        let extras = Array(s.exercises[0].sets.dropFirst(original.count))
        XCTAssertEqual(extras.map(\.performedSide), [.right, .left, .left, .right])
        XCTAssertEqual(extras.map { $0.prescription?.targetLoadKg }, [36, 36, 20, 20])
        XCTAssertEqual(Set(extras.map(\.id)).intersection(original.map(\.id)).count, 0)
        XCTAssertTrue(extras.allSatisfy { !$0.isResolved && $0.actualRIR == nil && $0.completedAt == nil && !$0.reachesFailure })
        XCTAssertNotNil(TrainingRound.containing(extras[0], in: s.exercises[0]))
        try TrainingSessionAdjustments.addWorking(in: &s.exercises[0], maxes: s.trainingMaxSnapshot ?? [:], increment: 2.5)
        let plain = try XCTUnwrap(s.exercises[0].sets.last)
        XCTAssertNil(plain.prescription?.sequenceGroupID)
        XCTAssertTrue(plain.usesPairedRepEntry(s.exercises[0].exercise))
        XCTAssertEqual(plain.leftLoadKg, 36)
        XCTAssertEqual(plain.prescription?.targetReps, 10)
        XCTAssertNil(plain.rightReps)
        XCTAssertFalse(plain.done)
        XCTAssertEqual(s.prescriptionSnapshot, before)
        lib.sessions = [s]
        try lib.validate()
    }

    func testAdditionalLegacySeriesKeepModeAndRecoveryWithoutInheritingCompletion() throws {
        for mode in ["paired", "standard", "timed"] {
            let move = TrainingExercise(id: "qa-extra-\(mode)", name: "Esercizio QA", sets: 1, reps: "8", restSeconds: 60,
                coachNotes: "", isometric: mode == "timed", separateSides: mode == "paired")
            var previous = TrainingSet(number: 1, kind: .working, restSeconds: 75)
            previous.done = true; previous.completedAt = now; previous.actualRIR = 1
            previous.toFailure = true; previous.note = "Synthetic prior note"
            switch mode {
            case "paired":
                previous.leftReps = 8; previous.rightReps = 7; previous.leftLoadKg = 10; previous.rightLoadKg = 11
            case "timed": previous.durationSeconds = 25
            default: previous.kg = 14; previous.reps = 8
            }
            var log = TrainingExerciseLog(exercise: move, sets: [previous])
            try TrainingSessionAdjustments.addWorking(in: &log, maxes: [:], increment: 2.5)
            let extra = try XCTUnwrap(log.sets.last)
            XCTAssertNotEqual(extra.id, previous.id)
            XCTAssertNil(extra.prescription)
            XCTAssertEqual(extra.isAdditional, true)
            XCTAssertEqual(extra.restSeconds, 75)
            XCTAssertFalse(extra.isResolved)
            XCTAssertNil(extra.completedAt)
            XCTAssertNil(extra.actualRIR)
            XCTAssertNil(extra.note)
            XCTAssertFalse(extra.reachesFailure)
            XCTAssertEqual(extra.usesPairedRepEntry(move), mode == "paired")
            XCTAssertEqual(extra.leftReps, previous.leftReps)
            XCTAssertEqual(extra.rightReps, previous.rightReps)
            XCTAssertEqual(extra.leftLoadKg, previous.leftLoadKg)
            XCTAssertEqual(extra.rightLoadKg, previous.rightLoadKg)
            XCTAssertEqual(extra.durationSeconds, previous.durationSeconds)
            XCTAssertEqual(extra.kg, previous.kg)
            XCTAssertEqual(extra.reps, previous.reps)
            XCTAssertEqual(log.sets[0], previous)
        }
    }

    func testLegacyCombinedAdditionalResultsRemainReadableAndValid() throws {
        var lib = try library(program(.round))
        var s = try session(lib)
        let old = TrainingSet(number: 5, kg: 22, reps: 6, done: true, isAdditional: true)
        XCTAssertFalse(old.usesPairedRepEntry(s.exercises[0].exercise))
        XCTAssertTrue(old.canComplete(s.exercises[0].exercise))
        s.exercises[0].sets.append(old)
        lib.sessions = [s]
        try lib.validate()
    }

    func testExtraMovementInStructuredSessionDoesNotRevisePlan() throws {
        var lib = try library(program())
        var s = try session(lib)
        let plan = lib.activePlan, snapshot = s.prescriptionSnapshot
        let extra = TrainingExercise(id: "single-leg-extra", name: "Single-leg Press", sets: 2,
            reps: "8", restSeconds: 75, coachNotes: "", separateSides: true, exerciseID: "single_leg_press")
        var selected = extra
        selected.prescribedSets = [.init(targetReps: 8), .init(targetReps: 8)]
        // Before the fix a catalog choice with its own prescription appended
        // generic rows but retained prescription metadata, failing validation.
        var old = s
        old.exercises.append(.init(exercise: selected, sets: TrainingSetTemplate.next(previous: nil, prescribedWorkingSets: 2)))
        var oldLibrary = lib; oldLibrary.sessions = [old]
        XCTAssertThrowsError(try oldLibrary.validate())
        try TrainingEdits.add(to: &s, exercise: selected, library: lib)
        XCTAssertEqual(s.exercises.last?.exercise.canonicalID, extra.canonicalID)
        XCTAssertEqual(s.exercises.last?.exercise.separateSides, true)
        XCTAssertEqual(s.prescriptionSnapshot, snapshot)
        XCTAssertEqual(lib.activePlan?.payload, plan?.payload)
        lib.sessions = [s]
        try lib.validate()
    }

    private func bytes(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return try encoder.encode(value)
    }
    private func patch(_ p: TrainingProgram, week: Int = 2, fields: [String: TrainingPatchValue] = ["targetLoadKg": .number(59)]) throws -> TrainingProgramPatch {
        .init(programID: p.id, baseProgramVersion: try TrainingProgramPatch.version(of: p),
              changes: [.init(weekNumber: week, dayID: "w\(week)-day", exerciseID: "leg_extensions", changes: fields)])
    }
    func testWarmup60AndWorking180StartDistinctTimers() throws {
        let lib = try library(program(.squat)); var s = try session(lib); fill(&s)
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 0, now: now), .performed)
        XCTAssertEqual(s.rest?.plannedSeconds, 60)
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 1, now: now.addingTimeInterval(80)), .performed)
        XCTAssertEqual(s.rest?.plannedSeconds, 180); XCTAssertEqual(s.exercises[0].sets[0].actualRestSeconds, 80)
    }
    func testNormal90AndExplicitFailure120DoNotRewritePrescription() throws {
        let lib = try library(program()); var normal = try session(lib), failed = try session(lib); fill(&normal); fill(&failed)
        failed.exercises[0].sets[0].toFailure = true
        _ = TrainingCompletion.toggle(in: &normal, exerciseIndex: 0, setIndex: 0, now: now)
        _ = TrainingCompletion.toggle(in: &failed, exerciseIndex: 0, setIndex: 0, now: now)
        XCTAssertEqual(normal.rest?.plannedSeconds, 90); XCTAssertEqual(failed.rest?.plannedSeconds, 120)
        XCTAssertEqual(failed.prescriptionSnapshot, normal.prescriptionSnapshot)
        XCTAssertEqual(failed.exercises[0].sets[0].prescription?.restSeconds, 90)
        XCTAssertEqual(failed.exercises[0].sets[0].appliedRestSeconds, 120)
    }
    func testUnexpectedBigThreeFailureExtendsAndWarnsWithoutChangingNextLoad() throws {
        let lib = try library(program(.squat)); var s = try session(lib); fill(&s)
        s.exercises[0].sets[1].toFailure = true
        let before = s.exercises[0].sets.map(\.prescribedLoadKg)
        _ = TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 1, now: now)
        XCTAssertEqual(s.rest?.plannedSeconds, 240)
        XCTAssertTrue(TrainingRecovery.message(s.exercises[0].sets[1], exercise: s.exercises[0].exercise)!.contains("Valuta di ridurre"))
        XCTAssertEqual(s.exercises[0].sets.map(\.prescribedLoadKg), before)
    }
    func testActualEffortOnlySuggestsRecoveryUnlessFailureIsMarked() throws {
        let lib = try library(program()); var s = try session(lib); fill(&s)
        s.exercises[0].sets[0].prescription?.targetRIR = 2
        s.exercises[0].sets[0].actualRIR = 0
        let set = s.exercises[0].sets[0], e = s.exercises[0].exercise
        XCTAssertNotNil(TrainingRecovery.message(set, exercise: e)); XCTAssertEqual(TrainingRecovery.seconds(set, exercise: e), 90)
        XCTAssertEqual(set.kg, 29); XCTAssertFalse(set.reachesFailure)
        var effort = set
        effort.prescription?.targetRIR = nil; effort.prescription?.targetRIRMax = nil
        effort.prescription?.targetRPE = 6; effort.prescription?.targetRPEMax = 8
        effort.actualRIR = nil; effort.actualRPE = 7
        XCTAssertNil(TrainingRecovery.message(effort, exercise: e))
        effort.actualRPE = 9
        XCTAssertNotNil(TrainingRecovery.message(effort, exercise: e))
        XCTAssertEqual(TrainingRecovery.seconds(effort, exercise: e), 90)
    }
    func testOneRoundActionSavesEveryComponentAndStarts150OnlyAtEnd() throws {
        var lib = try library(program(.round)); var s = try session(lib); fill(&s)
        TrainingEffortTiming.prepare(in: &s, library: nil, now: now.addingTimeInterval(-120))
        let before = s.prescriptionSnapshot, ids = s.exercises[0].sets.map(\.id)
        XCTAssertNil(s.rest); XCTAssertEqual(TrainingRound.complete(in: &s, exerciseIndex: 0, setID: ids[0], now: now), .performed)
        XCTAssertEqual(s.rest?.plannedSeconds, 150); XCTAssertEqual(s.exercises[0].sets.filter(\.done).count, 4)
        XCTAssertEqual(s.exercises[0].sets.map(\.id), ids); XCTAssertEqual(s.prescriptionSnapshot, before)
        XCTAssertNotNil(s.exercises[0].sets.last?.effortTiming)
        XCTAssertNil(s.exercises[0].sets.first?.effortTiming)
        lib.sessions = [s]; try lib.validate()
        let restored = try JSONDecoder().decode(TrainingLibrary.self, from: bytes(lib))
        XCTAssertEqual(restored.sessions[0].exercises[0].sets, s.exercises[0].sets)
    }
    func testInvalidRoundCompletionIsAtomicAndStartsNoTimer() throws {
        let lib = try library(program(.round)); var s = try session(lib); fill(&s); s.exercises[0].sets[3].rightReps = nil
        let before = s, id = s.exercises[0].sets[0].id
        XCTAssertEqual(TrainingRound.complete(in: &s, exerciseIndex: 0, setID: id, now: now), .invalid)
        XCTAssertEqual(s, before); XCTAssertNil(s.rest)
    }
    func testExistingComponentSequencingStillHasNoRestBetweenHeavyAndDrop() throws {
        let lib = try library(program(.round)); var s = try session(lib); fill(&s)
        for i in 0..<4 {
            XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: i, now: now), .performed)
            if i < 3 { XCTAssertNil(s.rest) } else { XCTAssertEqual(s.rest?.plannedSeconds, 150) }
        }
    }
    func testExtraDropsAndOmittedDropStayActualOnlyAndRoundTrip() throws {
        var lib = try library(program(.round)); var s = try session(lib); let original = lib.activePlan!.program!
        let first = s.exercises[0].sets[0].id
        try TrainingSessionAdjustments.addDrop(to: first, side: .right, in: &s.exercises[0])
        XCTAssertEqual(s.exercises[0].sets.count, 5)
        try TrainingSessionAdjustments.remove(at: 2, in: &s.exercises[0])
        XCTAssertEqual(s.exercises[0].omittedPrescriptionIDs?.count, 1)
        XCTAssertEqual(s.prescriptionSnapshot?.day.exercises[0].prescribedSets?.count, 4)
        lib.sessions = [s]; try lib.validate()
        XCTAssertEqual(lib.activePlan!.program, original)
        XCTAssertEqual(try JSONDecoder().decode(TrainingSession.self, from: bytes(s)), s)
    }
    func testPrescribedWarmupCanBeRemovedAndExtraWarmupDoesNotEditProgram() throws {
        var lib = try library(program(.squat)); var s = try session(lib); let original = try bytes(lib.plans[0].program!)
        try TrainingSessionAdjustments.remove(at: 0, in: &s.exercises[0])
        s.exercises[0].sets.insert(.init(number: 1, kg: 15, reps: 8, kind: .warmup, isAdditional: true), at: 0)
        s.exercises[0].sets = TrainingSetTemplate.renumbered(s.exercises[0].sets)
        lib.sessions = [s]; try lib.validate()
        XCTAssertEqual(try bytes(lib.plans[0].program!), original); XCTAssertEqual(s.prescriptionSnapshot?.day.exercises[0].prescribedSets?.first?.targetLoadKg, 20)
    }
    func testLoad29IsPrefilledAndActual25NeverOverwritesTargetOrSnapshot() throws {
        let lib = try library(program()); var s = try session(lib)
        XCTAssertEqual(s.exercises[0].sets[0].kg, 29)
        s.exercises[0].sets[0].kg = 25; fill(&s)
        _ = TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 0, now: now)
        XCTAssertEqual(s.exercises[0].sets[0].kg, 25); XCTAssertEqual(s.exercises[0].sets[0].prescribedLoadKg, 29)
        XCTAssertEqual(s.prescriptionSnapshot?.day.exercises[0].prescribedSets?.first?.targetLoadKg, 29)
        var tampered = s, check = lib
        tampered.exercises[0].sets[0].prescription?.targetLoadKg = 25
        tampered.exercises[0].sets[0].prescribedLoadKg = 25
        tampered.exercises[0].exercise.prescribedSets![0].targetLoadKg = 25
        check.sessions = [tampered]; XCTAssertThrowsError(try check.validate())
    }
    func testUnprescribedLoadUsesCanonicalHistoryAcrossVariants() throws {
        var p = program(); for w in p.weeks.indices { p.weeks[w].days[0].exercises[0].prescribedSets![0].targetLoadKg = nil }
        var lib = try library(p); var old = try session(lib)
        old.exercises[0].exercise.variant = .init(grip: "older variant")
        old.exercises[0].sets[0].kg = 41; old.exercises[0].sets[0].reps = 12; old.exercises[0].sets[0].done = true
        old.end = now; old.start = now.addingTimeInterval(-3600); lib.sessions = [old]
        let next = try session(lib)
        XCTAssertEqual(next.exercises[0].sets[0].kg, 41); XCTAssertNil(next.exercises[0].sets[0].prescribedLoadKg)
        XCTAssertEqual(next.exercises[0].exercise.canonicalID, old.exercises[0].exercise.canonicalID)
    }
    func testPercentPrescriptionAlwaysWinsOverPreviousActualLoad() throws {
        var p = program(); for w in p.weeks.indices {
            p.weeks[w].days[0].exercises[0].prescribedSets![0].targetLoadKg = nil
            p.weeks[w].days[0].exercises[0].prescribedSets![0].targetPercentOfTrainingMax = 75
        }
        var lib = try library(p); var old = try session(lib); old.start = now.addingTimeInterval(-3600); old.end = now
        old.exercises[0].sets[0].kg = 40; old.exercises[0].sets[0].reps = 10; old.exercises[0].sets[0].done = true; lib.sessions = [old]
        XCTAssertEqual(try session(lib).exercises[0].sets[0].kg, 75)
    }
    func testUnilateralPrefillFindsEachSideWithoutAddingLoads() throws {
        var p = program(.round)
        for w in p.weeks.indices { for i in p.weeks[w].days[0].exercises[0].prescribedSets!.indices {
            p.weeks[w].days[0].exercises[0].prescribedSets![i].targetLoadKg = nil
        } }
        var lib = try library(p); var old = try session(lib); fill(&old)
        for i in old.exercises[0].sets.indices {
            if old.exercises[0].sets[i].performedSide == .left { old.exercises[0].sets[i].leftLoadKg = 35 }
            else { old.exercises[0].sets[i].rightLoadKg = 37 }
            old.exercises[0].sets[i].done = true
        }
        old.start = now.addingTimeInterval(-3600); old.end = now; lib.sessions = [old]
        let next = try session(lib)
        XCTAssertEqual(next.exercises[0].sets[0].rightLoadKg, 37)
        XCTAssertEqual(next.exercises[0].sets[1].leftLoadKg, 35)
        XCTAssertNil(next.exercises[0].sets[0].kg); XCTAssertNil(next.exercises[0].sets[1].kg)
        XCTAssertNil(next.exercises[0].sets[0].leftLoadKg)
    }
    func testMissingTargetAndHistoryLeavesCalibrationBlank() throws {
        var p = program(); p.weeks[0].days[0].exercises[0].prescribedSets![0].targetLoadKg = nil
        XCTAssertNil(try session(library(p)).exercises[0].sets[0].kg)
    }
    func testNewProgramImportKeepsPersonalTipsByteIdenticalAcrossVariants() throws {
        var lib = try library(program()); lib.tips = ["leg_extensions": "Sedile 4, mio promemoria", "other": "intatto"]
        let before = try bytes(lib.tips); var imported = program(.round)
        imported = try TrainingIdentity.normalizedProgram(imported, library: lib)
        try TrainingPlanSelection.install(imported.plan(), activate: false, library: &lib)
        XCTAssertEqual(try bytes(lib.tips), before)
        XCTAssertEqual(imported.weeks[0].days[0].exercises[0].canonicalID, "leg_extensions")
    }
    func testOnlyVerifiedCoachRedundancyIsRemovedAndTechnicalNotesSurvive() throws {
        var e = program().weeks[0].days[0].exercises[0]
        e.coachNotes = "Base 29 kg. RIR 1-2."
        XCTAssertEqual(TrainingCoachNotes.visible(e), "")
        e.coachNotes = "Mantieni il bilanciere vicino alle gambe. Non lasciare salire il bacino."
        XCTAssertEqual(TrainingCoachNotes.visible(e), e.coachNotes)
        e.coachNotes = "Base 31 kg."
        XCTAssertEqual(TrainingCoachNotes.visible(e), e.coachNotes)
    }
    func testTricepPushdownAliasesPreserveExistingIDAndNeverMergeOverhead() throws {
        let known = TrainingExercise(id: "historical-rope", name: "Tricep Pushdown", sets: 1, reps: "10", restSeconds: 90, coachNotes: "")
        let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Old", days: [.init(id: "old", name: "Old", exercises: [known])]), document: nil)
        let lib = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        var imported = known; imported.id = "new"; imported.name = "Cable Tricep Pushdown (Rope)"
        XCTAssertEqual(TrainingIdentity.match(imported, library: lib).target.canonicalID, "historical-rope")
        XCTAssertNil(TrainingIdentity.entry(named: "French Press")); XCTAssertNil(TrainingIdentity.entry(named: "EZ-Bar Overhead Triceps Extension"))
    }
    func testPatchW2PreservesCompletedW1HistoryTipsAndStableIDs() throws {
        let p = program(); var lib = try library(p); var old = try session(lib); fill(&old)
        _ = TrainingCompletion.toggle(in: &old, exerciseIndex: 0, setIndex: 0, now: now); old.end = now.addingTimeInterval(60)
        lib.sessions = [old]; lib.tips = ["leg_extensions": "Sedile 4"]
        let history = try bytes(lib.sessions), tips = try bytes(lib.tips), day = p.weeks[0].days[0]
        let update = try patch(p), shown = try update.preview(planID: lib.activePlanID!, library: lib)
        try update.apply(planID: lib.activePlanID!, expected: shown, confirmed: true, library: &lib, now: now)
        XCTAssertEqual(lib.activePlan!.program!.weeks[0].days[0], day)
        XCTAssertEqual(lib.activePlan!.program!.weeks[1].days[0].exercises[0].prescribedSets![0].targetLoadKg, 59)
        XCTAssertEqual(try bytes(lib.sessions), history); XCTAssertEqual(try bytes(lib.tips), tips)
        XCTAssertEqual(lib.activePlan!.program!.weeks[1].days[0].exercises[0].canonicalID, "leg_extensions")
        XCTAssertEqual(lib.activePlan!.revisions?.last?.program, p)
    }
    func testPatchRejectsStartedDayButAcceptsUnstartedFutureWeek() throws {
        let p = program(); var lib = try library(p); lib.sessions = [try session(lib)]
        XCTAssertThrowsError(try patch(p, week: 1).preview(planID: lib.activePlanID!, library: lib))
        XCTAssertNoThrow(try patch(p).preview(planID: lib.activePlanID!, library: lib))
    }
    func testPatchWithLaterInvalidChangeCannotPartiallyModifyFutureProgram() throws {
        let p = program(); var lib = try library(p); lib.sessions = [try session(lib)]
        let before = try bytes(lib)
        var update = try patch(p)
        update.changes.append(.init(weekNumber: 1, dayID: "w1-day", exerciseID: "leg_extensions", changes: ["targetLoadKg": .number(42)]))
        XCTAssertThrowsError(try update.preview(planID: lib.activePlanID!, library: lib))
        XCTAssertEqual(try bytes(lib), before)
    }
    func testPatchRechecksSessionsAfterReviewAndRejectsStaleBase() throws {
        let p = program(); var lib = try library(p); let update = try patch(p), shown = try update.preview(planID: lib.activePlanID!, library: lib)
        try TrainingProgramEdits.selectWeek(planID: lib.activePlanID!, weekID: "w2", library: &lib); lib.sessions = [try session(lib)]
        let before = try bytes(lib)
        XCTAssertThrowsError(try update.apply(planID: lib.activePlanID!, expected: shown, confirmed: true, library: &lib))
        XCTAssertEqual(try bytes(lib), before)
        var stale = update; stale.baseProgramVersion = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try stale.preview(planID: lib.activePlanID!, library: lib))
    }
    func testPatchRequiresConfirmationAndCannotBeReplayed() throws {
        let p = program(); var lib = try library(p); let update = try patch(p), shown = try update.preview(planID: lib.activePlanID!, library: lib)
        XCTAssertThrowsError(try update.apply(planID: lib.activePlanID!, expected: shown, confirmed: false, library: &lib))
        try update.apply(planID: lib.activePlanID!, expected: shown, confirmed: true, library: &lib)
        XCTAssertThrowsError(try update.apply(planID: lib.activePlanID!, expected: shown, confirmed: true, library: &lib))
    }
    func testPatchStrictFieldsDuplicateKeysVersionsRangesAndAmbiguity() throws {
        let p = program(), base = try patch(p); let json = String(decoding: try bytes(base), as: UTF8.self)
        XCTAssertThrowsError(try TrainingProgramPatch.parse(json.replacingOccurrences(of: "\"formatVersion\":1", with: "\"formatVersion\":1,\"formatVersion\":1")))
        XCTAssertThrowsError(try TrainingProgramPatch.parse(json.replacingOccurrences(of: "\"formatVersion\":1", with: "\"formatVersion\":2")))
        XCTAssertThrowsError(try TrainingProgramPatch.parse(json.replacingOccurrences(of: "\"targetLoadKg\"", with: "\"unexpected\"")))
        let lib = try library(p)
        XCTAssertThrowsError(try patch(p, fields: ["restSeconds": .number(-1)]).preview(planID: lib.activePlanID!, library: lib))
        var ambiguous = p, clone = p.weeks[1].days[0].exercises[0]; clone.id = "second-row"
        clone.prescribedSets![0].id = UUID(); ambiguous.weeks[1].days[0].exercises.append(clone)
        let other = try library(ambiguous)
        XCTAssertThrowsError(try patch(ambiguous).preview(planID: other.activePlanID!, library: other))
    }
    func testPatchBase64RoundTripAndExplicitNullForAlternativeLoad() throws {
        var p = program(); p.weeks[1].days[0].exercises[0].prescribedSets![0].targetLoadKg = nil
        p.weeks[1].days[0].exercises[0].prescribedSets![0].targetPercentOfTrainingMax = 75
        let update = try patch(p, fields: ["targetLoadKg": .number(59), "targetPercentOfTrainingMax": .null])
        XCTAssertEqual(try TrainingProgramPatch.parse(update.encodedBlock()), update)
        let lib = try library(p), shown = try update.preview(planID: lib.activePlanID!, library: lib)
        let changed = shown.proposed.weeks[1].days[0].exercises[0].prescribedSets![0]
        XCTAssertEqual(changed.targetLoadKg, 59); XCTAssertNil(changed.targetPercentOfTrainingMax)
    }
    func testPrescribedWorkingSetCannotBeOmittedOrTargetRemoved() throws {
        var lib = try library(program()); var s = try session(lib)
        XCTAssertThrowsError(try TrainingSessionAdjustments.remove(at: 0, in: &s.exercises[0]))
        s.exercises[0].omittedPrescriptionIDs = [s.exercises[0].sets[0].prescription!.id]
        lib.sessions = [s]; XCTAssertThrowsError(try lib.validate())
    }
    func testActualSideDoesNotOverwritePrescribedSide() throws {
        var lib = try library(program(.round)); var s = try session(lib)
        let target = s.exercises[0].sets[0].prescription!
        s.exercises[0].sets[0].actualSide = .left
        s.exercises[0].sets[0].rightLoadKg = nil; s.exercises[0].sets[0].leftLoadKg = 35; s.exercises[0].sets[0].leftReps = 10
        XCTAssertTrue(s.exercises[0].sets[0].canComplete(s.exercises[0].exercise))
        XCTAssertEqual(target.side, .right); XCTAssertEqual(s.exercises[0].sets[0].prescription, target)
        lib.sessions = [s]; try lib.validate()
    }
    func testManualRestAndFailureAfterCompletionKeepOriginalActualStart() throws {
        let lib = try library(program()); var s = try session(lib); fill(&s)
        _ = TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 0, now: now)
        let before = s.exercises; s.exercises[0].sets[0].toFailure = true
        TrainingRecovery.extendForNewFailure(in: &s, previous: before, now: now.addingTimeInterval(10))
        XCTAssertEqual(s.rest?.plannedSeconds, 120); XCTAssertEqual(s.rest?.startedAt, now)
        TrainingRecovery.adjust(in: &s, by: -30, now: now.addingTimeInterval(15)); XCTAssertEqual(s.rest?.startedAt, now)
        TrainingCompletion.finishRest(in: &s, now: now.addingTimeInterval(100))
        XCTAssertEqual(s.exercises[0].sets[0].actualRestSeconds, 100)
    }
    func testEffortRangesFailureRecoveryAndLegacyNilRoundTrip() throws {
        let p = program(), restored = try JSONDecoder().decode(TrainingProgram.self, from: bytes(p))
        XCTAssertEqual(restored, p); XCTAssertEqual(restored.weeks[0].days[0].exercises[0].prescribedSets![0].targetRIRMax, 2)
        var bad = p; bad.weeks[0].days[0].exercises[0].prescribedSets![0].targetRIRMax = 0
        XCTAssertThrowsError(try bad.validate())
        let old = Data("{\"id\":\"\(UUID().uuidString)\",\"kind\":\"working\",\"targetReps\":5}".utf8)
        let set = try JSONDecoder().decode(TrainingSetPrescription.self, from: old)
        XCTAssertNil(set.failureRestSeconds); XCTAssertNil(set.targetRIRMax); XCTAssertTrue(set.isValid)
    }
}
