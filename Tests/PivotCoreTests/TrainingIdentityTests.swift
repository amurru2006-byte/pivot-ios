import XCTest
@testable import PivotCore

final class TrainingIdentityTests: XCTestCase {
    private func exercise(_ name: String, id: String = "pdf-row") -> TrainingExercise {
        .init(id: id, name: name, sets: 1, reps: "5", restSeconds: 90, coachNotes: "Nota originale")
    }
    private func history() -> TrainingLibrary {
        var set = TrainingSet(number: 1, kg: 70, reps: 5, done: true, restSeconds: 90, actualRestSeconds: 104,
                              completedAt: Date(timeIntervalSince1970: 1796036400), note: "Nota serie")
        set.actualRPE = 8
        let canonical = TrainingExerciseLog(exercise: exercise("Barbell Squat", id: "existing-squat"), sets: [set])
        let previous = TrainingSession(planID: UUID(), dayName: "Storico TEST", calendarEventID: nil,
            start: Date(timeIntervalSince1970: 1795950000), end: Date(timeIntervalSince1970: 1795953600), exercises: [canonical])
        let aliases = ["High Bar Squat", "Paused Conventional Deadlift", "Single-Leg Leg Extension - Heavy + Slow Drop", "Calf Raise", "Weighted Plank"]
        let session = TrainingSession(planID: UUID(), dayName: "30 novembre TEST", calendarEventID: "synthetic-event",
            start: Date(timeIntervalSince1970: 1796036400), end: Date(timeIntervalSince1970: 1796040000),
            exercises: aliases.enumerated().map { .init(exercise: exercise($0.element, id: "row-\($0.offset)"), sets: [set], notes: "Nota log") }, notes: "Nota seduta")
        return .init(sessions: [previous, session], tips: ["existing-squat": "Promemoria"])
    }
    private func bytes(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys; return try encoder.encode(value)
    }
    func testHighBarImportUsesExistingSquatIdentity() {
        let match = TrainingIdentity.match(exercise("High Bar Squat"), library: history())
        XCTAssertEqual(match.target.canonicalID, "existing-squat")
        XCTAssertEqual(match.target.name, "Barbell Squat"); XCTAssertEqual(match.target.variant?.barPosition, "highBar")
        XCTAssertEqual(match.target.id, "pdf-row")
    }
    func testPausedHighBarPreservesIdentityWithoutInventingSeconds() {
        let target = TrainingIdentity.match(exercise("Paused High Bar Squat"), library: history()).target
        XCTAssertEqual(target.canonicalID, "existing-squat"); XCTAssertEqual(target.variant?.pauseEnabled, true)
        XCTAssertNil(target.variant?.pauseSeconds); XCTAssertEqual(target.variant?.barPosition, "highBar")
    }
    func testPausedBenchAndConventionalDeadliftKeepCanonicalMovements() {
        for pair in [("Paused Bench Press", "Bench Press"), ("Paused Conventional Deadlift", "Deadlift")] {
            let target = TrainingIdentity.match(exercise(pair.0), library: .init()).target
            XCTAssertEqual(target.name, pair.1); XCTAssertEqual(target.variant?.pauseEnabled, true)
        }
        XCTAssertEqual(TrainingIdentity.match(exercise("Paused Conventional Deadlift"), library: .init()).target.variant?.stance, "conventional")
    }
    func testUnilateralLegExtensionAndSlowDropShareIdentity() {
        let a = TrainingIdentity.match(exercise("Single-Leg Leg Extension"), library: .init()).target
        let b = TrainingIdentity.match(exercise("Single-Leg Leg Extension - Heavy + Slow Drop"), library: .init()).target
        XCTAssertEqual(a.canonicalID, b.canonicalID); XCTAssertEqual(a.name, "Leg Extensions")
        XCTAssertEqual(b.variant?.laterality, "unilateral"); XCTAssertNil(b.variant?.tempo)
    }
    func testMigrationPreservesEverySetAndSessionField() throws {
        let before = history(), expected = before.sessions[1]
        let after = try TrainingIdentity.migrating(expected, library: before, confirmed: true)
        XCTAssertEqual(after.sessions.count, before.sessions.count)
        XCTAssertEqual(after.sessions[0], before.sessions[0]); XCTAssertEqual(after.tips, before.tips)
        var restored = after.sessions[1]
        for ei in restored.exercises.indices {
            XCTAssertEqual(try bytes(restored.exercises[ei].sets), try bytes(expected.exercises[ei].sets))
            restored.exercises[ei].exercise = expected.exercises[ei].exercise
        }
        XCTAssertEqual(restored, expected)
        XCTAssertEqual(after.sessions[1].exercises[0].exercise.canonicalID, "existing-squat")
    }
    func testMigrationIsIdempotentAndRejectsStaleOrUnconfirmedRequests() throws {
        let before = history(), first = try TrainingIdentity.migrating(before.sessions[1], library: before, confirmed: true)
        let second = try TrainingIdentity.migrating(first.sessions[1], library: first, confirmed: true)
        XCTAssertEqual(try bytes(first), try bytes(second))
        XCTAssertThrowsError(try TrainingIdentity.migrating(before.sessions[1], library: first, confirmed: true))
        XCTAssertThrowsError(try TrainingIdentity.migrating(before.sessions[1], library: before, confirmed: false))
    }
    func testAliasCaseAndWhitespaceNormalization() {
        let target = TrainingIdentity.match(exercise("  pAuSeD  High\tBar  SQUAT\n"), library: history()).target
        XCTAssertEqual(target.name, "Barbell Squat"); XCTAssertEqual(target.canonicalID, "existing-squat")
        let scapular = TrainingExerciseLog(exercise: exercise("Scapular Push-Up", id: "old-scapula"), sets: [.init(number: 1)])
        var saved = history(); saved.sessions[0].exercises.append(scapular)
        let matched = TrainingIdentity.match(exercise("Scapula Push Ups"), library: saved).target
        XCTAssertEqual(matched.canonicalID, "old-scapula"); XCTAssertEqual(matched.name, "Scapular Push-Up")
    }
    func testAmbiguousExistingIdentitiesAreNotMerged() {
        var library = history()
        library.sessions[0].exercises.append(.init(exercise: exercise("Barbell Squat", id: "another-squat"), sets: [.init(number: 1)]))
        let result = TrainingIdentity.match(exercise("High Bar Squat"), library: library)
        XCTAssertTrue(result.ambiguous); XCTAssertEqual(result.target.name, "High Bar Squat")
        XCTAssertNil(result.target.exerciseID)
    }
    func testExplicitMatchingWinsAndDifferentMovementsStayDistinct() {
        let original = exercise("Nome PDF libero")
        let result = TrainingIdentity.match(original, library: history(), overrideID: "existing-squat")
        XCTAssertEqual(result.target.name, "Barbell Squat")
        var declared = exercise("Nome sconosciuto nel PDF"); declared.exerciseID = "bench_press"
        XCTAssertEqual(TrainingIdentity.match(declared, library: .init()).target.name, "Bench Press")
        declared.name = "Paused Conventional Deadlift"
        let byID = TrainingIdentity.match(declared, library: .init()).target
        XCTAssertEqual(byID.name, "Bench Press"); XCTAssertNil(byID.variant?.stance)
        let rowA = TrainingIdentity.match(exercise("Chest-Supported Row", id: "import-a"), library: .init()).target
        let rowB = TrainingIdentity.match(exercise("Chest-Supported Row", id: "import-b"), library: .init()).target
        XCTAssertEqual(rowA.canonicalID, rowB.canonicalID)
        var italian = history()
        italian.sessions[0].exercises[0].exercise.name = "Panca piana con bilanciere"
        italian.sessions[0].exercises[0].exercise.catalogID = "Barbell_Bench_Press_-_Medium_Grip"
        XCTAssertEqual(TrainingIdentity.match(exercise("Paused Bench Press"), library: italian).target.canonicalID, "existing-squat")
        var catalogSelection = exercise("Panca piana con bilanciere", id: "catalog:bench")
        catalogSelection.catalogID = "Barbell_Bench_Press_-_Medium_Grip"
        XCTAssertEqual(TrainingIdentity.match(catalogSelection, library: italian).target.canonicalID, "existing-squat")
        var inconsistent = exercise("Ankle Rocks"); inconsistent.exerciseID = "existing-squat"
        let byExistingID = TrainingIdentity.match(inconsistent, library: history()).target
        XCTAssertEqual(byExistingID.name, "Barbell Squat"); XCTAssertFalse(byExistingID.excludesStrengthMetrics)
        inconsistent.name = "Paused Conventional Deadlift"
        let noWrongVariant = TrainingIdentity.match(inconsistent, library: history()).target
        XCTAssertNil(noWrongVariant.variant?.stance); XCTAssertNil(noWrongVariant.variant?.pauseEnabled)
        for name in ["Lat Machine", "Assisted Pull Up", "Romanian Deadlift"] {
            let original = exercise(name, id: name)
            XCTAssertEqual(TrainingIdentity.match(original, library: history()).target, original)
        }
    }
    func testVariantsRemainVisibleWhileProgressAggregatesCanonicalHistory() throws {
        let before = history(), after = try TrainingIdentity.migrating(before.sessions[1], library: before, confirmed: true)
        let target = after.sessions[1].exercises[0].exercise
        XCTAssertTrue(target.variantLabel.contains("High Bar"))
        let progress = ExerciseProgress.calculate(exerciseID: target.id, library: after, exercise: target)
        XCTAssertEqual(progress.performances.count, 2)
        XCTAssertEqual(progress.performances.reduce(0) { $0 + $1.sets.count }, 2)
    }
    func testWarmupMobilityActivationNeverProduceStrengthMetrics() {
        for entry in TrainingIdentity.entries where entry.role != nil {
            let e = TrainingIdentity.match(exercise(entry.name), library: .init()).target
            let set = TrainingSet(number: 1, kg: 100, reps: 5, done: true)
            XCTAssertTrue(e.excludesStrengthMetrics); XCTAssertNil(TrainingRecords.maximum(set, exercise: e))
            let session = TrainingSession(planID: UUID(), dayName: "Warm-up", calendarEventID: nil,
                start: Date(), end: Date(), exercises: [.init(exercise: e, sets: [set])])
            let progress = ExerciseProgress.calculate(exerciseID: e.canonicalID, library: .init(sessions: [session]), exercise: e)
            XCTAssertEqual(progress.performances.first?.volume, 0); XCTAssertNil(progress.estimatedMax)
            XCTAssertTrue(TrainingSet(number: 1, reps: 8).canComplete(e))
        }
    }
    func testIdentityVariantExternalLoadRoundTripAndLegacyDecode() throws {
        var e = exercise("Plank"); e.exerciseID = "old-plank"
        e.variant = .init(barPosition: nil, pauseEnabled: true, pauseSeconds: 1, pausePosition: "bottom", laterality: "unilateral", grip: "neutral", tempo: .init(eccentricSeconds: 3), externalLoadKg: 10)
        XCTAssertEqual(try JSONDecoder().decode(TrainingExercise.self, from: bytes(e)), e)
        var set = TrainingSet(number: 1, done: true, durationSeconds: 30); set.externalLoadKg = 10
        e.isometric = true; e.weightedHold = true
        XCTAssertTrue(set.canComplete(e)); XCTAssertTrue(TrainingReports.performance(set, exercise: e).contains("10"))
        let legacy = exercise("Legacy")
        XCTAssertEqual(try JSONDecoder().decode(TrainingExercise.self, from: bytes(legacy)), legacy)
    }
    func testV2NormalizesAliasesWithoutChangingPrescriptionsOrHistory() throws {
        var e = exercise("Paused High Bar Squat"); e.prescribedSets = [.init(targetReps: 5, targetLoadKg: 60)]
        e.variant = .init(pauseEnabled: true, pauseSeconds: 1, pausePosition: "bottom")
        let program = TrainingProgram(name: "TEST", trainingMaxes: [:], weeks: [.init(id: "w1", weekNumber: 1, name: "W1", phase: .strength,
            days: [.init(id: "d1", name: "Day", exercises: [e])])])
        let library = history(), before = try bytes(library)
        let normalized = try TrainingIdentity.normalizedProgram(program, library: library)
        let result = normalized.weeks[0].days[0].exercises[0]
        XCTAssertEqual(result.canonicalID, "existing-squat"); XCTAssertEqual(result.prescribedSets, e.prescribedSets)
        XCTAssertEqual(result.movementPauseSeconds, 1)
        XCTAssertEqual(try bytes(library), before)
        XCTAssertEqual(try TrainingPDFFormatV2.parse(TrainingPDFFormatV2.encodedBlock(normalized)), normalized)
    }
}
