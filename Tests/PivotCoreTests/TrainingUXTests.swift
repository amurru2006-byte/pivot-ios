import XCTest
@testable import PivotCore

final class TrainingUXTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func bench(_ row: String, canonical: String? = "bench_press", pause: Bool = false) -> TrainingExercise {
        .init(id: row, name: "Bench Press", sets: 1, reps: "5", restSeconds: 120, coachNotes: "",
              catalogID: "Barbell_Bench_Press_-_Medium_Grip", exerciseID: canonical,
              variant: pause ? .init(pauseEnabled: true, pauseSeconds: 1) : nil)
    }

    private func bytes(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    func testRenamedV1MatchesByContentAndSaveDoesNotActivate() throws {
        let payload = TrainingPlanPayload(formatVersion: 1, name: "Scheda TEST", days: [
            .init(id: "giorno", name: "Giorno", exercises: [bench("bench-row")])
        ])
        let block = try TrainingPDFFormat.encodedBlock(payload)
        var first = try TrainingPDFImport.parse(block)
        first.document = .init(name: "Prima.pdf", byteCount: 123)
        first.pendingPDFData = Data(repeating: 3, count: 123)
        first.importFingerprint = try TrainingImportSelection.fingerprint(first)
        var lib = TrainingLibrary()
        XCTAssertTrue(TrainingPersonalLibrary.movements(in: lib).isEmpty)
        XCTAssertEqual(try TrainingImportSelection.save(first, decision: .distinct, library: &lib), first.id)
        XCTAssertNil(lib.activePlan)
        XCTAssertNil(lib.plans.first?.pendingPDFData)

        var renamed = try TrainingPDFImport.parse(block)
        renamed.document = .init(name: "Rinominata.pdf", byteCount: 999)
        let matches = TrainingImportSelection.matches(renamed, library: lib)
        XCTAssertEqual(matches.map(\.id), [first.id])
        XCTAssertTrue(matches.first?.sameContent == true)
        XCTAssertEqual(try TrainingImportSelection.save(renamed, decision: .useExisting(first.id), library: &lib), first.id)
        XCTAssertEqual(lib.plans.count, 1)
        XCTAssertEqual(lib.plans.first?.document?.name, "Prima.pdf")
        XCTAssertThrowsError(try TrainingPlanSelection.activate(planID: first.id, confirmed: false, library: &lib))
        XCTAssertNil(lib.activePlan)
        try TrainingPlanSelection.activate(planID: first.id, confirmed: true, library: &lib)
        XCTAssertEqual(lib.activePlanID, first.id)
    }

    func testV2UpdateProtectsStartedDayAndKeepsSessionSnapshotAndNotes() throws {
        var entry = bench("bench-row")
        entry.prescribedSets = [.init(targetReps: 5, targetLoadKg: 50, restSeconds: 120)]
        var future = entry
        future.prescribedSets = [.init(targetReps: 5, targetLoadKg: 55, restSeconds: 120)]
        var program = TrainingProgram(name: "Programma TEST", trainingMaxes: [:], weeks: [
            .init(id: "w1", weekNumber: 1, name: "W1", phase: .strength, days: [
                .init(id: "d1", name: "Iniziata", exercises: [entry]),
                .init(id: "d2", name: "Futura", exercises: [future])
            ])
        ])
        let initial = try TrainingPDFImport.parse(TrainingPDFFormatV2.encodedBlock(program))
        var lib = TrainingLibrary(tips: ["bench_press": "Promemoria TEST"])
        try TrainingPlanSelection.install(initial, activate: true, library: &lib)
        let session = try TrainingPlanSelection.makeActiveSession(planID: initial.id, dayID: "d1",
            expectedWeekID: "w1", eventID: nil, library: lib, now: now)
        lib.sessions = [session]
        let history = try bytes(lib.sessions)

        program.weeks[0].days[0].exercises[0].prescribedSets?[0].targetLoadKg = 63
        program.weeks[0].days[1].exercises[0].prescribedSets?[0].targetLoadKg = 65
        let revised = try TrainingPDFImport.parse(TrainingPDFFormatV2.encodedBlock(program))
        XCTAssertEqual(TrainingImportSelection.matches(revised, library: lib).map(\.id), [initial.id])
        XCTAssertEqual(try TrainingImportSelection.save(revised, decision: .update(initial.id), library: &lib), initial.id)
        let updated = try XCTUnwrap(lib.activePlan?.program)
        XCTAssertEqual(updated.weeks[0].days[0].exercises[0].prescribedSets?[0].targetLoadKg, 50)
        XCTAssertEqual(updated.weeks[0].days[1].exercises[0].prescribedSets?[0].targetLoadKg, 65)
        XCTAssertEqual(try bytes(lib.sessions), history)
        XCTAssertEqual(lib.tips, ["bench_press": "Promemoria TEST"])
    }

    func testDistinctProgramAndArchivePreserveHistoryAndCanBeReactivated() throws {
        let blockURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Docs/WorkoutV3/example-payload.txt")
        let source = try TrainingPDFImport.parse(String(contentsOf: blockURL, encoding: .utf8))
        let program = try XCTUnwrap(source.program)
        let guideChanges = try XCTUnwrap(source.pendingGuideChanges)
        var lib = TrainingLibrary()
        _ = try TrainingImportSelection.save(source, decision: .distinct, library: &lib)
        lib.technicalGuides = try guideChanges.validate(known: TrainingIdentity.allExercises(lib), existing: nil, fullDecode: true)
        try TrainingPlanSelection.activate(planID: source.id, weekID: program.weeks[0].id, confirmed: true, library: &lib)
        let day = try XCTUnwrap(program.weeks[0].days.first)
        let session = try TrainingPlanSelection.makeActiveSession(planID: source.id, dayID: day.id,
            expectedWeekID: program.weeks[0].id, eventID: nil, library: lib, now: now)
        lib.sessions = [session]
        let history = try bytes(lib.sessions), guides = lib.technicalGuides
        var distinct = source
        distinct.id = UUID()
        _ = try TrainingImportSelection.save(distinct, decision: .distinct, library: &lib)
        XCTAssertNotEqual(lib.plans[0].program?.id, lib.plans[1].program?.id)
        XCTAssertEqual(lib.activePlanID, source.id)
        try TrainingPlanSelection.archive(planID: source.id, confirmed: true, library: &lib, now: now)
        XCTAssertNil(lib.activePlan)
        let restored = try JSONDecoder().decode(TrainingLibrary.self, from: bytes(lib))
        XCTAssertEqual(restored.plans.first?.archivedAt, now)
        XCTAssertEqual(try bytes(restored.sessions), history)
        XCTAssertEqual(restored.technicalGuides, guides)
        try TrainingPlanSelection.activate(planID: source.id, confirmed: true, library: &lib)
        XCTAssertNil(lib.activePlan?.archivedAt)
        XCTAssertEqual(lib.activePlanID, source.id)
    }

    func testCanonicalAggregationKeepsBothVariantsAndDoesNotMergeAmbiguousHistoricalKeys() throws {
        let standard = bench("plain")
        let paused = bench("paused", pause: true)
        let ambiguous = bench("catalog:Barbell_Bench_Press_-_Medium_Grip", canonical: nil)
        let logs = [standard, paused, ambiguous].enumerated().map { index, exercise in
            TrainingExerciseLog(exercise: exercise, sets: [.init(number: 1, kg: [40, 45, 99][index], reps: 1, done: true)])
        }
        let session = TrainingSession(planID: UUID(), dayName: "TEST", calendarEventID: nil, start: now, end: now, exercises: logs)
        var lib = TrainingLibrary(sessions: [session], tips: [standard.id: "Promemoria TEST"])
        let original = try bytes(lib.sessions)
        let movements = TrainingPersonalLibrary.movements(in: lib)
        XCTAssertEqual(Set(movements.map(\.id)), [standard.canonicalID, ambiguous.canonicalID])
        XCTAssertEqual(movements.first { $0.id == standard.canonicalID }?.occurrences.count, 2)
        XCTAssertTrue(movements.allSatisfy(\.ambiguous))
        let progress = ExerciseProgress.calculate(exerciseID: standard.canonicalID, library: lib, exercise: paused)
        XCTAssertEqual(progress.bestLoad, 45)
        XCTAssertEqual(progress.performances.first?.segments.map { $0.exercise.id }, ["plain", "paused"])
        XCTAssertEqual(TrainingRecords.previousMaximum(exercise: standard, library: lib, through: now), 45)
        XCTAssertEqual(lib.previous(exerciseID: standard.canonicalID, before: now)?.exercise.canonicalID, standard.canonicalID)
        XCTAssertEqual(TrainingPersonalLibrary.tip(for: paused, in: lib), "Promemoria TEST")
        XCTAssertNil(TrainingPersonalLibrary.tip(for: ambiguous, in: lib))
        try TrainingPersonalLibrary.associate(paused, catalogID: "paused-demo-fixture", library: &lib)
        XCTAssertEqual(TrainingPersonalLibrary.catalogID(for: paused, in: lib), "paused-demo-fixture")
        XCTAssertEqual(TrainingPersonalLibrary.catalogID(for: standard, in: lib), standard.catalogID)
        XCTAssertEqual(try bytes(lib.sessions), original)
    }

    func testGuideThumbnailPrefersStaticAndRequiresRelevantVariant() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try TrainingPDFImport.parse(String(contentsOf: root.appendingPathComponent("Docs/WorkoutV3/example-payload.txt"), encoding: .utf8))
        let changes = try XCTUnwrap(source.pendingGuideChanges)
        let movement = try XCTUnwrap(source.orderedDays.first?.exercises.first)
        let library = try changes.validate(known: [movement], existing: nil, fullDecode: true)
        XCTAssertEqual(TrainingPersonalLibrary.guidePreviewAssets(for: movement, in: library).map(\.kind), [.png, .gif])
        var paused = movement
        paused.movementPauseSeconds = 1
        XCTAssertTrue(TrainingPersonalLibrary.guidePreviewAssets(for: paused, in: library).isEmpty)
        var variantGuide = try XCTUnwrap(changes.guides.first)
        variantGuide.key.variant = .init(paused: true)
        let matching = try TrainingGuideChanges(guides: [variantGuide]).validate(known: [paused], existing: library, fullDecode: true)
        XCTAssertEqual(TrainingPersonalLibrary.guidePreviewAssets(for: paused, in: matching).first?.kind, .png)
    }
}
