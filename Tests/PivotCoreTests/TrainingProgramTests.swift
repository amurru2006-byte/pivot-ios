import XCTest
@testable import PivotCore

final class TrainingProgramTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func bench(_ percent: Double = 75) -> TrainingExercise {
        .init(id: "bench-stable", name: "Panca TEST", sets: 1, reps: "5", restSeconds: 120, coachNotes: "",
              prescribedSets: [.init(targetReps: 5, targetPercentOfTrainingMax: percent, targetRPE: 8)],
              trainingMaxKey: "bench_press", movementPauseSeconds: 1, movementPausePosition: "petto")
    }
    private func program() -> TrainingProgram {
        let phases: [TrainingPhase] = [.accumulation, .accumulation, .accumulation, .deload, .strength, .strength,
                                      .strength, .deload, .peak, .peak, .taper, .test]
        return .init(name: "12 settimane TEST", trainingMaxes: ["squat": 85, "bench_press": 100, "deadlift": 110],
                     weeks: phases.enumerated().map { index, phase in
                         TrainingWeek(id: "w\(index + 1)", weekNumber: index + 1, name: "W\(index + 1)", phase: phase,
                                      days: (1...(phase == .taper || phase == .test ? 3 : 5)).map { day in
                                          TrainingDay(id: "w\(index + 1)d\(day)", name: "Giorno \(day)", exercises: [bench()], targetDurationMinutes: 90)
                                      })
                     }, checkpointAfterWeeks: [3, 7])
    }
    private func library(_ program: TrainingProgram) throws -> TrainingLibrary {
        let plan = try program.plan()
        return .init(plans: [plan], activePlanID: plan.id)
    }
    private func session(_ library: TrainingLibrary, week: Int) -> TrainingSession {
        var plan = library.plans[0]
        let program = plan.program!, w = program.weeks[week - 1]
        plan.selectedWeekID = w.id; plan.payload = program.projection(w)
        return library.makeSession(plan: plan, day: w.days[0], eventID: nil, now: now)
    }
    private func json(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return try encoder.encode(value)
    }
    private func roundExercise() -> TrainingExercise {
        let group = UUID(), heavyRight = UUID(), heavyLeft = UUID()
        return .init(id: "row-stable", name: "Rematore TEST", sets: 4, reps: "8", restSeconds: 120, coachNotes: "",
                     separateSides: true, prescribedSets: [
                        .init(id: heavyRight, targetReps: 8, targetLoadKg: 30, sequenceGroupID: group, roundNumber: 1, sequenceOrder: 1, side: .right),
                        .init(id: heavyLeft, targetReps: 8, targetLoadKg: 30, sequenceGroupID: group, roundNumber: 1, sequenceOrder: 2, side: .left),
                        .init(kind: .dropSet, targetReps: 8, targetLoadKg: 20, tempo: .init(eccentricSeconds: 3, pauseBottomSeconds: 1, concentricSeconds: nil, pauseTopSeconds: 0, concentricExplosive: true),
                              dropSetParentSetID: heavyLeft, sequenceGroupID: group, roundNumber: 1, sequenceOrder: 3, side: .left),
                        .init(kind: .dropSet, targetReps: 8, targetLoadKg: 20, dropSetParentSetID: heavyRight, sequenceGroupID: group, roundNumber: 1, sequenceOrder: 4, side: .right)
                     ])
    }

    func testV1ImportAndEncodedBlockAreUnchanged() throws {
        let payload = TrainingPlanPayload(formatVersion: 1, name: "Legacy", days: [.init(id: "old", name: "Squat", exercises: [
            .init(id: "old-squat", name: "Squat", sets: 3, reps: "5", restSeconds: 120, coachNotes: "Indicazione legacy")
        ])])
        let block = try TrainingPDFFormat.encodedBlock(payload)
        XCTAssertEqual(try TrainingPDFFormat.parse(block), payload)
        XCTAssertEqual(try TrainingPDFImport.parse(block).payload, payload)
        XCTAssertNil(try TrainingPDFImport.parse(block).program)
        XCTAssertEqual(TrainingPDFFormat.begin, "PIVOT-WORKOUT-V1")
        XCTAssertThrowsError(try TrainingPDFFormat.parse(TrainingPDFFormatV2.encodedBlock(program())))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: json(payload)) as? [String: Any])
        var days = try XCTUnwrap(object["days"] as? [[String: Any]])
        var exercises = try XCTUnwrap(days[0]["exercises"] as? [[String: Any]])
        exercises[0]["prescribedSets"] = "unknown V1 key: deliberately not a V2 array"
        days[0]["exercises"] = exercises; object["days"] = days
        let unknownKeys = "PIVOT-WORKOUT-V1\n" + (try JSONSerialization.data(withJSONObject: object)).base64EncodedString() + "\nEND-PIVOT-WORKOUT"
        XCTAssertEqual(try TrainingPDFFormat.parse(unknownKeys), payload)
    }

    func testCompleteV2ImportContainsTwelveWeeksAndVariableDays() throws {
        let expected = program(), block = try TrainingPDFFormatV2.encodedBlock(expected)
        let parsed = try TrainingPDFImport.parse("PDF sintetico\n" + block)
        XCTAssertEqual(parsed.program, expected)
        XCTAssertEqual(parsed.program?.weeks.count, 12)
        XCTAssertEqual(parsed.program?.weeks[0].days.count, 5)
        XCTAssertEqual(parsed.program?.weeks[10].days.count, 3)
        XCTAssertEqual(parsed.program?.weeks[11].days.count, 3)
        XCTAssertEqual(parsed.payload, expected.projection(expected.weeks[0]))
    }

    func testRoundTripProgramAndLibraryEncodeDecode() throws {
        let original = try library(program())
        let decoded = try JSONDecoder().decode(TrainingLibrary.self, from: json(original))
        try decoded.validate()
        XCTAssertEqual(decoded.plans[0].program, original.plans[0].program)
        XCTAssertEqual(try TrainingPDFFormatV2.parse(TrainingPDFFormatV2.encodedBlock(program())).weeks.count, 12)
    }

    func testTrainingMaxRoundingAndNoPrescribedLoad() {
        XCTAssertEqual(TrainingLoad.rounded(2000, increment: 96), 1920)
        XCTAssertNil(TrainingLoad.rounded(2001, increment: 2.5))
        let p = TrainingSetPrescription(targetReps: 5, targetPercentOfTrainingMax: 77)
        XCTAssertEqual(TrainingLoad.resolve(p, exercise: bench(), maxes: ["bench_press": 100], increment: 2.5), 77.5)
        XCTAssertEqual(TrainingLoad.rounded(76.25, increment: 2.5), 77.5)
        XCTAssertEqual(TrainingLoad.rounded(77, increment: 1), 77)
        XCTAssertEqual(TrainingLoad.resolve(.init(targetPercentOfTrainingMax: 75), exercise: bench(), maxes: ["bench_press": 85], increment: 2.5), 65)
        XCTAssertNil(TrainingLoad.rounded(77, increment: 0))
        XCTAssertNil(TrainingLoad.resolve(.init(), exercise: bench(), maxes: [:], increment: 2.5))
    }

    func testPrescribedSetSnapshotsDoNotReuseLastWeekActualWeight() throws {
        var lib = try library(program())
        var old = session(lib, week: 1); old.end = now.addingTimeInterval(300)
        old.exercises[0].sets[0].kg = 150; old.exercises[0].sets[0].reps = 5; old.exercises[0].sets[0].done = true
        lib.sessions = [old]
        let next = session(lib, week: 2)
        XCTAssertEqual(next.exercises[0].sets[0].kg, 75)
        XCTAssertNil(next.exercises[0].sets[0].reps)
        XCTAssertEqual(next.trainingMaxSnapshot?["bench_press"], 100)
        XCTAssertNotEqual(next.exercises[0].sets[0].id, old.exercises[0].sets[0].id)
        XCTAssertEqual(next.exercises[0].exercise.id, old.exercises[0].exercise.id)
    }

    func testCheckpointOnlyRecalculatesUnstartedFutureWeeksAndPreservesHistoryBytes() throws {
        let original = program(); var lib = try library(original)
        var completed = session(lib, week: 2); completed.end = now.addingTimeInterval(300)
        let started = session(lib, week: 5)
        lib.sessions = [completed, started]
        let bytes = try json(lib.sessions), beforeW2 = session(lib, week: 2), beforeW5 = session(lib, week: 5)
        try TrainingProgramEdits.updateTrainingMaxes(planID: lib.plans[0].id, expected: original, afterWeek: 3,
                                                   values: ["squat": 90, "bench_press": 110, "deadlift": 115], confirmed: true, library: &lib, now: now)
        XCTAssertEqual(try json(lib.sessions), bytes)
        XCTAssertEqual(session(lib, week: 2).exercises[0].sets[0].kg, beforeW2.exercises[0].sets[0].kg)
        XCTAssertEqual(session(lib, week: 5).exercises[0].sets[0].kg, beforeW5.exercises[0].sets[0].kg)
        XCTAssertEqual(session(lib, week: 4).exercises[0].sets[0].kg, 82.5)
        XCTAssertEqual(lib.plans[0].program?.trainingMaxes["bench_press"], 100)
        XCTAssertEqual(lib.plans[0].program?.trainingMaxRevisions?.first?.previous["bench_press"], 100)
        XCTAssertEqual(lib.plans[0].revisions?.first?.program, original)
        XCTAssertFalse(lib.plans[0].program!.trainingMaxRevisions![0].changedWeekIDs.contains("w5"))
        try lib.validate()
    }

    func testCheckpointRejectsNoConfirmationAndStaleProgramAtomically() throws {
        let original = program(); var lib = try library(original), other = original
        let before = try json(lib)
        XCTAssertThrowsError(try TrainingProgramEdits.updateTrainingMaxes(planID: lib.plans[0].id, expected: original,
            afterWeek: 3, values: ["squat": 90, "bench_press": 110, "deadlift": 115], confirmed: false, library: &lib))
        other.name = "Stale"
        XCTAssertThrowsError(try TrainingProgramEdits.updateTrainingMaxes(planID: lib.plans[0].id, expected: other,
            afterWeek: 3, values: original.trainingMaxes, confirmed: true, library: &lib))
        XCTAssertEqual(try json(lib), before)
    }

    func testInvalidCheckpointAndTrainingMaxAreRejectedAtomically() throws {
        let firstSession = UUID()
        let repeated = (1...3).map { number in
            TrainingCheckpointObservation(sessionID: firstSession, date: now, weekNumber: 3,
                                          set: .init(number: number), estimatedMax: 120)
        }
        XCTAssertNil(TrainingCheckpoint.proposal(observations: repeated, current: 100, increment: 2.5))
        let independent = repeated.enumerated().map { index, observation in
            TrainingCheckpointObservation(sessionID: UUID(), date: now.addingTimeInterval(Double(index)), weekNumber: 3,
                                          set: observation.set, estimatedMax: 120)
        }
        XCTAssertEqual(TrainingCheckpoint.proposal(observations: independent, current: 100, increment: 2.5), 105)
        XCTAssertNil(TrainingCheckpoint.proposal(observations: independent, current: 100, increment: 10))
        let original = program(); var lib = try library(original)
        let before = try json(lib)
        for week in [0, 4, 13] {
            XCTAssertThrowsError(try TrainingProgramEdits.updateTrainingMaxes(planID: lib.plans[0].id, expected: original,
                afterWeek: week, values: ["squat": 90, "bench_press": 110, "deadlift": 115], confirmed: true, library: &lib))
        }
        XCTAssertThrowsError(try TrainingProgramEdits.updateTrainingMaxes(planID: lib.plans[0].id, expected: original,
            afterWeek: 3, values: ["squat": 0, "bench_press": 110, "deadlift": 115], confirmed: true, library: &lib))
        XCTAssertEqual(try json(lib), before)
    }

    func testDropRoundRequiresOrderAndStartsRestOnlyAfterBothHeavyAndBothDrops() throws {
        let ex = roundExercise()
        XCTAssertTrue(TrainingPrescriptionValidation.sets(ex.prescribedSets!, exercise: ex, maxes: [:]))
        var p = program(); p.weeks[0].days[0].exercises = [ex]
        let lib = try library(p); var s = session(lib, week: 1)
        for i in s.exercises[0].sets.indices {
            if s.exercises[0].sets[i].prescription?.side == .left { s.exercises[0].sets[i].leftReps = 8 }
            else { s.exercises[0].sets[i].rightReps = 8 }
        }
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 2, now: now), .invalid)
        for i in 0..<3 {
            XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: i, now: now), .performed)
            XCTAssertNil(s.rest)
        }
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 3, now: now), .performed)
        XCTAssertEqual(s.rest?.plannedSeconds, 120)
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 0), .reopened)
        XCTAssertNil(s.rest)
    }

    func testInvalidDropParentsAndDuplicateOrdersAreRejected() {
        var ex = roundExercise()
        ex.prescribedSets![2].dropSetParentSetID = UUID()
        XCTAssertFalse(TrainingPrescriptionValidation.sets(ex.prescribedSets!, exercise: ex, maxes: [:]))
        ex = roundExercise(); ex.prescribedSets![2].sequenceOrder = 2
        XCTAssertFalse(TrainingPrescriptionValidation.sets(ex.prescribedSets!, exercise: ex, maxes: [:]))
        ex = roundExercise(); ex.prescribedSets![2].roundNumber = 2
        XCTAssertFalse(TrainingPrescriptionValidation.sets(ex.prescribedSets!, exercise: ex, maxes: [:]))
    }

    func testDynamicUnilateralRequiresBothSidesAndNeverAddsTheirLoads() {
        var ex = bench(); ex.separateSides = true
        var set = TrainingSet(number: 1, prescription: ex.prescribedSets![0], leftLoadKg: 20, leftReps: 8, rightLoadKg: 22.5)
        XCTAssertFalse(set.canComplete(ex)); set.rightReps = 7
        XCTAssertTrue(set.canComplete(ex)); set.done = true
        let text = TrainingReports.performance(set, exercise: ex)
        XCTAssertTrue(text.contains("Sx")); XCTAssertTrue(text.contains("Dx")); XCTAssertNil(set.kg)
        XCTAssertNil(TrainingRecords.maximum(set, exercise: ex))
        set.rightReps = nil
        XCTAssertFalse(set.canComplete(ex))
    }

    func testLegacyIsometriesAndLegacyDynamicEntryRemainSupported() throws {
        let ex = TrainingExercise(id: "hold", name: "Side Plank", sets: 1, reps: "30", restSeconds: 30, coachNotes: "", isometric: true, separateSides: true)
        let set = TrainingSet(number: 1, leftSeconds: 30, rightSeconds: 25)
        XCTAssertTrue(set.canComplete(ex)); XCTAssertEqual(set.holdTotal, 55)
        var dynamic = ex; dynamic.name = "Row"; dynamic.isometric = false
        XCTAssertTrue(TrainingSet(number: 1, kg: 10, reps: 8).canComplete(dynamic))
        XCTAssertNotNil(TrainingRecords.maximum(.init(number: 1, kg: 10, reps: 8, done: true), exercise: dynamic))
        XCTAssertEqual(try JSONDecoder().decode(TrainingSet.self, from: json(set)), set)
    }

    func testDeloadTaperTestAndContextDoNotInventLoads() throws {
        let p = program(); let lib = try library(p)
        XCTAssertEqual(session(lib, week: 4).phase, .deload)
        XCTAssertEqual(session(lib, week: 11).phase, .taper)
        XCTAssertEqual(session(lib, week: 12).phase, .test)
        XCTAssertEqual(session(lib, week: 4).exercises[0].sets[0].kg, 75) // phase does not invent a percentage reduction
        XCTAssertEqual(Set(p.weeks.flatMap(\.days).flatMap(\.exercises).map(\.id)), ["bench-stable"])
    }

    func testAttemptLoadsNeedManualConfirmationAndFailedAttemptsAreNotRecords() throws {
        var p = program(), ex = bench()
        ex.sets = 4
        ex.prescribedSets = [.init(kind: .warmup, targetReps: 5, targetLoadKg: 40),
                             .init(kind: .testAttempt, targetReps: 1, targetLoadKg: 85, attemptRole: .opener),
                             .init(kind: .testAttempt, targetReps: 1, targetLoadKg: 95, attemptRole: .secondAttempt),
                             .init(kind: .testAttempt, targetReps: 1, attemptRole: .thirdAttempt)]
        p.weeks[11].days[0].exercises = [ex]
        let lib = try library(p); var s = session(lib, week: 12)
        XCTAssertNil(s.exercises[0].sets[1].kg)
        XCTAssertEqual(s.exercises[0].sets[1].prescribedLoadKg, 85)
        s.exercises[0].sets[1].kg = 85; s.exercises[0].sets[1].reps = 1
        s.exercises[0].sets[1].attemptOutcome = .success
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 1), .performed)
        s.exercises[0].sets[2].kg = 95; s.exercises[0].sets[2].reps = 0; s.exercises[0].sets[2].attemptOutcome = .failed
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 2), .performed)
        XCTAssertNil(TrainingRecords.maximum(s.exercises[0].sets[2], exercise: ex))
        s.exercises[0].sets[3].attemptOutcome = .notAttempted
        XCTAssertEqual(TrainingCompletion.toggle(in: &s, exerciseIndex: 0, setIndex: 3), .skipped)
        XCTAssertTrue(s.exercises[0].sets[3].skipped == true)
    }

    func testRPEAndRIRAreOptionalMutuallyExclusiveAndBounded() {
        XCTAssertTrue(TrainingPrescriptionValidation.effort(rpe: nil, rir: nil))
        XCTAssertTrue(TrainingPrescriptionValidation.effort(rpe: 8.5, rir: nil))
        XCTAssertFalse(TrainingPrescriptionValidation.effort(rpe: 8, rir: 2))
        XCTAssertFalse(TrainingPrescriptionValidation.effort(rpe: .nan, rir: nil))
        XCTAssertFalse(TrainingPrescriptionValidation.effort(rpe: nil, rir: -1))
        XCTAssertFalse(TrainingSetPrescription(targetReps: 5, targetLoadKg: 70, targetPercentOfTrainingMax: 75).isValid)
    }

    func testPausedMovementAndTempoAreDistinctFromRest() {
        let ex = bench(), p = TrainingSetPrescription(targetReps: 8, restSeconds: 120,
            tempo: .init(eccentricSeconds: 3, pauseBottomSeconds: 1, concentricSeconds: nil, pauseTopSeconds: 0, concentricExplosive: true))
        XCTAssertEqual(p.tempo?.label, "3-1-X-0")
        XCTAssertEqual(TrainingTempo(eccentricSeconds: 3, pauseBottomSeconds: 1, concentricSeconds: nil, pauseTopSeconds: 0).label, "3-1-—-0")
        let label = TrainingPrescriptionText.label(p, exercise: ex, loadKg: nil)
        XCTAssertTrue(label.contains("petto")); XCTAssertTrue(label.contains("120 s")); XCTAssertTrue(label.contains("3-1-X-0"))
    }

    func testDoubleProgressionRequiresAllSetsAndEffortAndDoesNotMutateWeights() {
        var ex = bench(); ex.prescribedSets = [.init(targetReps: 6, targetRepMax: 8)]
        let rule = TrainingProgressionRule(repMin: 6, repMax: 8, targetRIR: 1, targetRIRMax: 2, loadIncrement: 2.5)
        var log = TrainingExerciseLog(exercise: ex, sets: [.init(number: 1, kg: 50, reps: 8, done: true, kind: .working, actualRIR: 1)])
        XCTAssertNotNil(rule.suggestion(for: log)); XCTAssertEqual(log.sets[0].kg, 50)
        log.sets[0].actualRIR = nil; XCTAssertNil(rule.suggestion(for: log))
        log.sets[0].actualRIR = 0; XCTAssertNil(rule.suggestion(for: log))
        log.sets[0].actualRIR = 2; log.sets[0].reps = 7; XCTAssertNil(rule.suggestion(for: log))
    }

    func testEditorProtectsStartedWeeksAndSessionSnapshots() throws {
        let original = program(); var lib = try library(original)
        lib.sessions = [session(lib, week: 1)]
        let before = try json(lib.sessions)
        var edited = original; edited.weeks[0].days[0].exercises[0].restSeconds = 180
        XCTAssertThrowsError(try TrainingProgramEdits.revise(planID: lib.plans[0].id, expected: original, program: edited, library: &lib))
        edited = original; edited.weeks[1].days[0].exercises[0].restSeconds = 180
        try TrainingProgramEdits.revise(planID: lib.plans[0].id, expected: original, program: edited, library: &lib)
        XCTAssertEqual(try json(lib.sessions), before)
        XCTAssertThrowsError(try TrainingEdits.revise(planID: lib.plans[0].id, payload: lib.plans[0].payload, note: "Legacy editor", library: &lib))
    }

    func testImportDoesNotMutateExistingLibraryOrHistory() throws {
        var lib = try library(program()); lib.sessions = [session(lib, week: 1)]
        let before = try json(lib)
        _ = try TrainingPDFImport.parse(TrainingPDFFormatV2.encodedBlock(program()))
        XCTAssertEqual(try json(lib), before)
    }

    func testWholeAppBackupKeepsFinancialDataAndSessionHistoryAfterCheckpoint() throws {
        let original = program(), client = Client(name: "Cliente sintetico", rateCents: 2500)
        var data = AppData()
        data.clients = [client]
        let income = IncomeEntry(clientID: client.id, clientName: client.name, date: now, minutes: 60, amountCents: 2500, paidCents: 1000)
        data.income = [income]
        data.payments = [.init(incomeID: income.id, clientName: client.name, date: now, amountCents: 1000)]
        var lib = try library(original); lib.sessions = [session(lib, week: 1)]
        data.training = lib
        let financial = try json(data.income), payments = try json(data.payments), sessions = try json(lib.sessions)
        try TrainingProgramEdits.updateTrainingMaxes(planID: lib.plans[0].id, expected: original, afterWeek: 3,
            values: ["squat": 90, "bench_press": 105, "deadlift": 115], confirmed: true, library: &lib, now: now)
        data.training = lib
        let restored = try JSONDecoder().decode(AppData.self, from: json(data))
        XCTAssertEqual(try json(restored.income), financial)
        XCTAssertEqual(try json(restored.payments), payments)
        XCTAssertEqual(try json(restored.training!.sessions), sessions)
        XCTAssertEqual(restored.clients, data.clients)
        try restored.training!.validate()
    }

    func testValidationRejectsDuplicateIDsUnorderedWeeksAndInvalidValues() throws {
        var p = program(); p.weeks.swapAt(0, 1); XCTAssertThrowsError(try p.validate())
        p = program(); p.weeks[1].id = p.weeks[0].id; XCTAssertThrowsError(try p.validate())
        p = program(); p.weeks[0].days[1].id = p.weeks[0].days[0].id; XCTAssertThrowsError(try p.validate())
        p = program(); p.trainingMaxes["squat"] = -1; XCTAssertThrowsError(try p.validate())
        p = program(); p.weeks[0].days[0].exercises[0].prescribedSets![0].targetPercentOfTrainingMax = 151; XCTAssertThrowsError(try p.validate())
        p = program(); p.weeks[0].days[0].exercises[0].prescribedSets![0].trainingMaxKey = "missing"; XCTAssertThrowsError(try p.validate())
        p = program(); p.weeks[0].days[0].exercises[0].prescribedSets![0].restSeconds = 3601; XCTAssertThrowsError(try p.validate())
    }

    func testV2RejectsUnsupportedVersionMixedAndDuplicateMarkers() throws {
        let block = try TrainingPDFFormatV2.encodedBlock(program())
        XCTAssertThrowsError(try TrainingPDFImport.parse("PIVOT-WORKOUT-V1\n" + block))
        XCTAssertThrowsError(try TrainingPDFFormatV2.parse(block + block))
        var p = program(); p.formatVersion = 3
        let raw = "PIVOT-WORKOUT-V2\n" + (try json(p)).base64EncodedString() + "\nEND-PIVOT-WORKOUT"
        XCTAssertThrowsError(try TrainingPDFFormatV2.parse(raw))
    }

    func testBudgetWarnsWithoutRemovingExercisesAndIncludesWarmups() throws {
        var day = program().weeks[0].days[0]
        day.targetDurationMinutes = 1; let before = day
        XCTAssertGreaterThan(try XCTUnwrap(TrainingProgramBudget.minutes(day)), 1)
        XCTAssertEqual(day, before)
        let original = try XCTUnwrap(TrainingProgramBudget.minutes(day))
        day.exercises[0].prescribedSets!.append(.init(kind: .warmup, targetReps: 10, restSeconds: 120)); day.exercises[0].sets = 2
        XCTAssertGreaterThan(try XCTUnwrap(TrainingProgramBudget.minutes(day)), original)
        day.exercises[0].prescribedSets![0].targetReps = nil
        XCTAssertNil(TrainingProgramBudget.minutes(day))
    }

    func testBlocksValidateAndRoundTripWithoutDuplicatingExerciseIdentity() throws {
        var p = program(); p.blocks = [.init(id: "a", name: "Accumulo", weekIDs: ["w1", "w2", "w3"])]
        try p.validate()
        XCTAssertEqual(try TrainingPDFFormatV2.parse(TrainingPDFFormatV2.encodedBlock(p)), p)
        p.blocks![0].weekIDs = ["w3", "w1"]
        XCTAssertThrowsError(try p.validate()) // reject descending ranges without trapping
        let old = bench(), occurrence = TrainingProgramEdits.newOccurrence(of: old)
        XCTAssertEqual(occurrence.id, old.id); XCTAssertEqual(occurrence.catalogID, old.catalogID)
        XCTAssertNotEqual(occurrence.prescribedSets?.first?.id, old.prescribedSets?.first?.id)
        XCTAssertNil(occurrence.prescribedSets?.first?.targetLoadKg)
        XCTAssertNil(occurrence.prescribedSets?.first?.targetPercentOfTrainingMax)
    }

    func testReviewIncludesEveryWeekPhasesTargetsAndCalculatedLoads() throws {
        let lines = TrainingPrescriptionText.review(program(), increment: 2.5).joined(separator: "\n")
        for value in ["12 settimane", "W12", "TM iniziale", "75%", "75 kg", "RPE 8", "petto", "120 s", "Taper", "Test 1RM"] {
            XCTAssertTrue(lines.contains(value), "Missing \(value)")
        }
    }
}
