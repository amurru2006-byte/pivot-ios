import XCTest
@testable import PivotCore

final class TrainingProgramProtectionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func program() -> TrainingProgram {
        .init(name: "Ufficiale V2 TEST", trainingMaxes: ["bench": 100], weeks: (1...12).map { week in
            .init(id: "w\(week)", weekNumber: week, name: "W\(week)", phase: week == 11 ? .taper : week == 12 ? .test : .strength,
                days: ["Lunedì", "Martedì", "Mercoledì", "Venerdì", "Sabato"].enumerated().map { index, name in
                    .init(id: "w\(week)d\(index)", name: name, exercises: [
                        .init(id: "bench-row", name: "Bench Press", sets: 1, reps: "5", restSeconds: 120, coachNotes: "Nota originale",
                            prescribedSets: [.init(targetReps: 5, targetPercentOfTrainingMax: 75, targetRIR: 2, restSeconds: 120)],
                            trainingMaxKey: "bench", tempo: .init(eccentricSeconds: 3, pauseBottomSeconds: 1, concentricSeconds: nil, pauseTopSeconds: 0, concentricExplosive: true),
                            movementPauseSeconds: 1, movementPausePosition: "petto", exerciseID: "bench_press", variant: .init(grip: "medium"))
                    ], targetDurationMinutes: 90)
                }, notes: "Contesto originale")
        }, checkpointAfterWeeks: [3, 7])
    }
    private func legacy() -> TrainingPlan {
        .init(payload: .init(formatVersion: 1, name: "Fallback V1 TEST", days: [
            .init(id: "legacy-day", name: "Legacy", exercises: [.init(id: "legacy", name: "Plank", sets: 1, reps: "30", restSeconds: 30, coachNotes: "Legacy", isometric: true)])
        ]), document: nil)
    }
    private func library() throws -> TrainingLibrary {
        let plan = try TrainingPDFImport.parse(TrainingPDFFormatV2.encodedBlock(program()))
        var library = TrainingLibrary()
        try TrainingPlanSelection.install(plan, activate: false, library: &library)
        try TrainingPlanSelection.activate(planID: plan.id, confirmed: true, library: &library)
        return library
    }
    private func begin(_ day: Int, library: inout TrainingLibrary, completed: Bool = false) throws {
        var session = try TrainingPlanSelection.makeActiveSession(planID: library.activePlanID!, dayID: "w1d\(day)", expectedWeekID: "w1", eventID: nil, library: library, now: now.addingTimeInterval(Double(day) * 86400))
        if completed {
            session.exercises[0].sets[0].reps = 5; session.exercises[0].sets[0].done = true
            session.exercises[0].sets[0].actualRIR = 1; session.exercises[0].sets[0].note = "Eseguita"
            session.end = session.start.addingTimeInterval(300)
        }
        library.sessions.append(session); try library.validate()
    }
    private func bytes(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return try encoder.encode(value)
    }

    func testACompletedMondayProtectsOnlyMonday() throws {
        var lib = try library(); try begin(0, library: &lib, completed: true)
        let p = lib.activePlan!.program!, week = p.weeks[0]
        XCTAssertEqual(TrainingProgramProtection.dayIDs(planID: lib.activePlanID!, week: week, library: lib), ["w1d0"])
        for day in week.days.dropFirst() {
            var edited = p; let index = edited.weeks[0].days.firstIndex(where: { $0.id == day.id })!
            edited.weeks[0].days[index].exercises[0].restSeconds = 150
            var copy = lib
            XCTAssertNoThrow(try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: p, program: edited, library: &copy))
        }
        XCTAssertTrue(TrainingProgramProtection.label(planID: lib.activePlanID!, week: week, dayID: "w1d0", library: lib).contains("COMPLETATO"))
    }
    func testBWednesdayChangesAfterTwoCompletedDaysWithoutRewritingHistory() throws {
        var lib = try library(); try begin(0, library: &lib, completed: true); try begin(1, library: &lib, completed: true)
        let before = try bytes(lib.sessions), original = lib.activePlan!.program!
        var edited = original
        edited.weeks[0].days[2].exercises[0].prescribedSets![0].targetPercentOfTrainingMax = nil
        edited.weeks[0].days[2].exercises[0].prescribedSets![0].targetLoadKg = 59
        edited.weeks[0].days[2].exercises[0].prescribedSets![0].targetReps = 8
        edited.weeks[0].days[2].exercises[0].prescribedSets![0].targetRIR = 1
        edited.weeks[0].days[2].exercises[0].prescribedSets![0].restSeconds = 90
        edited.weeks[0].days[2].exercises[0].coachNotes = "Calibrazione confermata"
        edited.weeks[0].days[2].exercises[0].variant?.grip = "close"
        try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: edited, library: &lib)
        let next = try TrainingPlanSelection.makeActiveSession(planID: lib.activePlanID!, dayID: "w1d2", expectedWeekID: "w1", eventID: nil, library: lib, now: now)
        XCTAssertEqual(next.exercises[0].sets[0].prescribedLoadKg, 59)
        XCTAssertEqual(next.exercises[0].sets[0].prescription?.targetReps, 8)
        XCTAssertEqual(next.exercises[0].exercise.variant?.grip, "close")
        XCTAssertEqual(next.exercises[0].exercise.canonicalID, "bench_press")
        XCTAssertEqual(try bytes(lib.sessions), before)
        XCTAssertEqual(lib.activePlan!.program!.weeks[0].days.prefix(2), original.weeks[0].days.prefix(2))
    }
    func testCFutureWeeksImmediatelyEditableWhileW1InProgress() throws {
        var lib = try library(); try begin(0, library: &lib)
        let original = lib.activePlan!.program!; var edited = original
        for index in 1..<12 { edited.weeks[index].days[0].exercises[0].coachNotes = "Modifica futura W\(index + 1)" }
        try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: edited, library: &lib)
        XCTAssertEqual(lib.activePlan!.program, edited)
        XCTAssertTrue(TrainingProgramProtection.label(planID: lib.activePlanID!, week: original.weeks[0], dayID: "w1d0", library: lib).contains("IN CORSO"))
    }
    func testDActiveV2AndSelectedWeekSurviveFullBackupRoundTrip() throws {
        var lib = try library(); let old = legacy()
        try TrainingPlanSelection.install(old, activate: false, library: &lib)
        try TrainingProgramEdits.selectWeek(planID: lib.activePlanID!, weekID: "w3", library: &lib)
        var data = AppData.empty; data.training = lib
        let restored = try BackupCodec.decode(BackupCodec.encode(data))
        XCTAssertEqual(restored.training?.activePlanID, lib.activePlanID)
        XCTAssertEqual(restored.training?.activePlan?.selectedWeekID, "w3")
        XCTAssertEqual(restored.training?.activePlan?.program?.name, "Ufficiale V2 TEST")
        XCTAssertEqual(restored.training?.plans.count, 2)
    }
    func testENewSessionAndTextReportUseV2PrescriptionAndContext() throws {
        var lib = TrainingLibrary(); let old = legacy(), plan = try program().plan()
        try TrainingPlanSelection.install(old, activate: true, library: &lib)
        try TrainingPlanSelection.install(plan, activate: false, library: &lib)
        XCTAssertEqual(lib.activePlanID, old.id)
        try TrainingPlanSelection.activate(planID: plan.id, confirmed: true, library: &lib)
        let session = try TrainingPlanSelection.makeActiveSession(planID: plan.id, dayID: "w1d0", expectedWeekID: "w1", eventID: nil, library: lib, now: now)
        XCTAssertEqual(session.programName, "Ufficiale V2 TEST")
        XCTAssertEqual(session.programWeekNumber, 1); XCTAssertEqual(session.phase, .strength)
        XCTAssertEqual(session.exercises[0].sets[0].prescribedLoadKg, 75)
        XCTAssertEqual(session.prescriptionSnapshot?.day, plan.payload.days[0])
        let report = TrainingExport.text(session, library: lib)
        XCTAssertTrue(report.contains("Ufficiale V2 TEST")); XCTAssertTrue(report.contains("W1"))
        XCTAssertFalse(report.contains("Fallback V1 TEST"))
    }
    func testFActivationPreservesLegacyHistoryBytesAndDoesNotRelinkIt() throws {
        let old = legacy(); var lib = TrainingLibrary(plans: [old], activePlanID: old.id)
        var session = lib.makeSession(plan: old, day: old.payload.days[0], eventID: nil, now: now)
        session.exercises[0].sets[0].durationSeconds = 30; session.exercises[0].sets[0].done = true
        session.end = now.addingTimeInterval(60); lib.sessions = [session]
        let before = try bytes(lib.sessions), plan = try program().plan()
        try TrainingPlanSelection.install(plan, activate: false, library: &lib)
        try TrainingPlanSelection.activate(planID: plan.id, confirmed: true, library: &lib)
        XCTAssertEqual(try bytes(lib.sessions), before); XCTAssertNil(lib.sessions[0].programID)
        try lib.validate()
    }
    func testStaleLegacyPreviewCannotStartAfterV2Activation() throws {
        var lib = try library(); let old = legacy()
        try TrainingPlanSelection.install(old, activate: false, library: &lib)
        XCTAssertThrowsError(try TrainingPlanSelection.makeActiveSession(planID: old.id, dayID: old.payload.days[0].id,
            expectedWeekID: nil, eventID: nil, library: lib))
        XCTAssertTrue(lib.sessions.isEmpty)
    }
    func testInvalidV2SelectionNeverFallsBackToLegacyTemplate() throws {
        var lib = try library()
        lib.plans[0].selectedWeekID = "missing"
        XCTAssertThrowsError(try TrainingPlanSelection.makeActiveSession(planID: lib.plans[0].id, dayID: "w1d0",
            expectedWeekID: "missing", eventID: nil, library: lib))
        lib = try library()
        XCTAssertThrowsError(try TrainingPlanSelection.makeActiveSession(planID: lib.activePlanID!, dayID: "legacy-day", expectedWeekID: "w1", eventID: nil, library: lib))
    }
    func testSnapshotRoundTripPreservesAllPrescriptionFieldsAndResults() throws {
        var lib = try library(); try begin(0, library: &lib, completed: true)
        let original = lib.sessions[0], snapshot = try XCTUnwrap(original.prescriptionSnapshot)
        var edited = lib.activePlan!.program!; edited.name = "Nome successivo"; edited.weeks[0].notes = "Note successive"
        try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: lib.activePlan!.program!, program: edited, library: &lib)
        let restored = try JSONDecoder().decode(TrainingLibrary.self, from: bytes(lib))
        XCTAssertEqual(restored.sessions[0], original)
        XCTAssertEqual(restored.sessions[0].prescriptionSnapshot, snapshot)
        XCTAssertEqual(snapshot.trainingMaxes, ["bench": 100]); XCTAssertEqual(snapshot.capturedAt, original.start)
        XCTAssertEqual(snapshot.weekNotes, "Contesto originale")
        XCTAssertEqual(snapshot.day.exercises[0].tempo?.label, "3-1-X-0")
        XCTAssertEqual(snapshot.day.exercises[0].movementPausePosition, "petto")
        try restored.validate()
    }
    func testSnapshotCorruptionIsRejectedRatherThanReconstructed() throws {
        var lib = try library(); try begin(0, library: &lib)
        lib.sessions[0].dayID = "wrong-day"
        XCTAssertThrowsError(try lib.validate())
    }
    func testNewlyStartedDayRejectsStaleEditorAtomically() throws {
        var lib = try library(); let original = lib.activePlan!.program!
        var edited = original; edited.weeks[0].days[2].exercises[0].restSeconds = 200
        try begin(2, library: &lib)
        let before = try bytes(lib)
        XCTAssertThrowsError(try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: edited, library: &lib))
        XCTAssertEqual(try bytes(lib), before)
    }
    func testProtectedDayCannotBeRemovedOrHaveInheritedPhaseChanged() throws {
        var lib = try library(); try begin(0, library: &lib)
        let original = lib.activePlan!.program!
        var removed = original; removed.weeks[0].days.removeFirst()
        XCTAssertThrowsError(try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: removed, library: &lib))
        var phase = original; phase.weeks[0].phase = .deload
        XCTAssertThrowsError(try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: phase, library: &lib))
        phase = original; phase.weeks[0].days[1].phase = .deload
        XCTAssertNoThrow(try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: phase, library: &lib))
    }
    func testActivationRequiresConfirmationAndKeepsExistingSelectionOnFailure() throws {
        var lib = try library(); let before = try bytes(lib)
        XCTAssertThrowsError(try TrainingPlanSelection.activate(planID: UUID(), confirmed: true, library: &lib))
        XCTAssertThrowsError(try TrainingPlanSelection.activate(planID: lib.activePlanID!, confirmed: false, library: &lib))
        XCTAssertEqual(try bytes(lib), before)
    }
    func testOlderSessionsWithoutSnapshotStayUnchangedOnReadAndProgramEdit() throws {
        var lib = try library(); try begin(0, library: &lib, completed: true)
        lib.sessions[0].prescriptionSnapshot = nil
        let before = try bytes(lib.sessions), original = lib.activePlan!.program!
        var edited = original; edited.weeks[0].days[4].exercises[0].coachNotes = "Futuro"
        try TrainingProgramEdits.revise(planID: lib.activePlanID!, expected: original, program: edited, library: &lib)
        let restored = try JSONDecoder().decode(TrainingLibrary.self, from: bytes(lib))
        XCTAssertNil(restored.sessions[0].prescriptionSnapshot)
        XCTAssertEqual(try bytes(restored.sessions), before)
        try restored.validate()
    }
    func testSnapshotKeepsUnilateralHeavyDropSequenceAndWarmupWithSameCanonicalID() throws {
        var program = program()
        let parent = UUID(), group = UUID()
        let exercise = TrainingExercise(id: "leg-row", name: "Leg Extensions", sets: 3, reps: "8", restSeconds: 120,
            coachNotes: "Slow Drop originale", separateSides: true, prescribedSets: [
                .init(kind: .warmup, targetReps: 10, targetLoadKg: 10, restSeconds: 60),
                .init(id: parent, targetReps: 8, targetLoadKg: 30, targetRIR: 1, sequenceGroupID: group, roundNumber: 1, sequenceOrder: 1, side: .left),
                .init(kind: .dropSet, targetReps: 8, targetLoadKg: 20, restSeconds: 120,
                    tempo: .init(eccentricSeconds: 3, pauseBottomSeconds: 1, concentricSeconds: nil, pauseTopSeconds: 0, concentricExplosive: true),
                    dropSetParentSetID: parent, sequenceGroupID: group, roundNumber: 1, sequenceOrder: 2, side: .left)
            ], exerciseID: "leg_extensions")
        program.weeks[0].days[0].exercises = [exercise]
        let plan = try program.plan(); var lib = TrainingLibrary(plans: [plan], activePlanID: plan.id)
        let session = try TrainingPlanSelection.makeActiveSession(planID: plan.id, dayID: "w1d0", expectedWeekID: "w1", eventID: nil, library: lib, now: now)
        lib.sessions = [session]
        var edited = program; edited.weeks[0].days[1].exercises[0].coachNotes = "Futuro"
        try TrainingProgramEdits.revise(planID: plan.id, expected: program, program: edited, library: &lib)
        let restored = try JSONDecoder().decode(TrainingLibrary.self, from: bytes(lib))
        XCTAssertEqual(restored.sessions[0].prescriptionSnapshot?.day.exercises, [exercise])
        XCTAssertEqual(restored.sessions[0].exercises[0].sets[2].prescription?.dropSetParentSetID, parent)
        XCTAssertEqual(restored.sessions[0].exercises[0].sets[1].leftLoadKg, 30)
        XCTAssertNil(restored.sessions[0].exercises[0].sets[1].rightLoadKg)
        XCTAssertEqual(restored.sessions[0].exercises[0].exercise.canonicalID, "leg_extensions")
        try restored.validate()
    }
}
