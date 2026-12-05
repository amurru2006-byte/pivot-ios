import XCTest
@testable import PivotCore

final class TrainingGuideTests: XCTestCase {
    private func sample() throws -> TrainingPlan {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Docs/WorkoutV3/example-payload.txt"), encoding: .utf8)
        return try TrainingPDFImport.parse(text)
    }

    private func data(_ plan: TrainingPlan) throws -> (TrainingGuideChanges, TrainingProgram, TrainingExercise) {
        let program = try XCTUnwrap(plan.program)
        let exercise = try XCTUnwrap(program.weeks.first?.days.first?.exercises.first)
        return (try XCTUnwrap(plan.pendingGuideChanges), program, exercise)
    }

    private func directory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func testV3ImageAndAnimatedGIFImportDedupAndStoredBytesAreNotEagerlyDecoded() throws {
        let plan = try sample()
        let (incoming, _, exercise) = try data(plan)
        var changes = incoming
        XCTAssertEqual(exercise.canonicalID, "barbell_squat")
        XCTAssertEqual(Set((changes.assets ?? []).map(\.kind)), Set([TrainingGuideMediaKind.png, .gif]))
        let base = try guideLibrary(changes, exercise)
        XCTAssertEqual(base.guide(for: exercise)?.media?.count, 2)
        XCTAssertEqual(base.guide(for: exercise)?.objective, "Ripetere lo squat con un movimento controllato.")
        var variant = try XCTUnwrap(changes.guides.first)
        variant.key.variant = .init(paused: true)
        variant.objective = "Variante personalizzata"
        changes.guides.append(variant)
        var paused = exercise; paused.movementPauseSeconds = 1
        let merged = try changes.validate(known: [exercise, paused], existing: nil, fullDecode: true)
        XCTAssertEqual(merged.guides.count, 2); XCTAssertEqual(merged.assets.count, 2)

        let folder = try directory()
        try TrainingGuideFiles.stage(changes.assets ?? [], in: folder)
        try TrainingGuideFiles.stage(changes.assets ?? [], in: folder)
        let fileFolder = TrainingGuideFiles.url(for: try XCTUnwrap(changes.assets?.first?.id), in: folder).deletingLastPathComponent()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fileFolder.path).count, 2)
        var app = AppData(); app.training = .init(technicalGuides: merged)
        let live = try BackupCodec.encodeCompact(app)
        XCTAssertFalse(String(decoding: live, as: UTF8.self).contains("trainingGuideMedia"))
        XCTAssertNil(try BackupCodec.decode(live).trainingGuideMedia)
        XCTAssertEqual(try BackupCodec.decode(live).training?.technicalGuides, merged)
        for item in changes.assets ?? [] { XCTAssertEqual(try TrainingGuideFiles.read(item.asset, in: folder), item.bytes) }
    }

    private func guideLibrary(_ changes: TrainingGuideChanges, _ exercise: TrainingExercise) throws -> TrainingGuideLibrary {
        try changes.validate(known: [exercise], existing: nil, fullDecode: true)
    }

    func testCanonicalGuidesAndVariantReplacementPreserveTheGeneralGuide() throws {
        let (changes, _, original) = try data(sample())
        let exercise = original
        var paused = original; paused.id = "paused-squat"; paused.movementPausePosition = "in buca"
        var guide = try XCTUnwrap(changes.guides.first)
        guide.key.variant = .init(pausePosition: "In Buca")
        guide.objective = "Mantieni il fermo in buca"; guide.startingPosition = nil
        let updated = TrainingGuideChanges(guides: changes.guides + [guide], assets: changes.assets)
        let result = try updated.validate(known: [exercise, paused], existing: nil, fullDecode: true)
        XCTAssertEqual(result.guide(for: exercise)?.objective, changes.guides.first?.objective)
        XCTAssertEqual(result.guide(for: paused)?.objective, guide.objective)
        XCTAssertNil(result.guide(for: paused)?.startingPosition)
        XCTAssertNotNil(result.guide(for: exercise)?.startingPosition)
        XCTAssertEqual(result.general(for: paused), result.guide(for: exercise))
        XCTAssertEqual(paused.canonicalID, exercise.canonicalID)
        var unrelated = paused; unrelated.exerciseID = "unrelated"
        XCTAssertNil(result.guide(for: unrelated))
    }

    func testPatchPreservesProgramSnapshotActualsNotesAndSupportsDeduplicatedBackupRestore() throws {
        var plan = try sample()
        let (changes, program, exercise) = try data(plan)
        plan.pendingGuideChanges = nil
        var library = TrainingLibrary(plans: [plan], activePlanID: plan.id, tips: [exercise.canonicalID: "Promemoria personale"])
        library.technicalGuides = try changes.validate(known: [exercise], existing: nil, fullDecode: true)
        var session = try TrainingPlanSelection.makeActiveSession(planID: plan.id, dayID: plan.orderedDays[0].id,
            expectedWeekID: plan.selectedWeekID, eventID: nil, library: library)
        session.exercises[0].sets[0].kg = 22.5
        session.exercises[0].sets[0].reps = 5
        session.exercises[0].sets[0].done = true
        session.end = session.start.addingTimeInterval(60)
        library.sessions = [session]
        let previousNotes = library.tips
        var replacement = try XCTUnwrap(changes.guides.first)
        replacement.objective = "Obiettivo solo guida"
        let block = try TrainingGuideImport.block(TrainingGuidePatch(changes: .init(guides: [replacement])),
                                                   begin: TrainingGuideImport.patch, end: TrainingGuideImport.patchEnd)
        let patch = try TrainingGuideImport.parsePatch(block)
        library.technicalGuides = try patch.validate(known: TrainingIdentity.allExercises(library),
            existing: library.technicalGuides, fullDecode: true)
        XCTAssertEqual(library.plans.first?.program, program)
        XCTAssertEqual(library.tips, previousNotes)
        XCTAssertEqual(library.sessions.first?.exercises.first?.sets.first?.kg, 22.5)
        XCTAssertEqual(library.sessions.first?.prescriptionSnapshot?.day, session.prescriptionSnapshot?.day)
        XCTAssertEqual(library.technicalGuides?.guide(for: exercise)?.objective, "Obiettivo solo guida")
        try library.validate()

        let originalDir = try directory(), restoredDir = try directory()
        try TrainingGuideFiles.stage(changes.assets ?? [], in: originalDir)
        var app = AppData(); app.training = library
        let backup = try StudyFiles.completeBackup(app, directory: originalDir)
        XCTAssertEqual(backup.trainingGuideMedia?.count, 2)
        let imported = try BackupCodec.decode(BackupCodec.encode(backup))
        let restored = try StudyFiles.installBackup(imported, directory: restoredDir)
        XCTAssertNil(restored.trainingGuideMedia)
        XCTAssertEqual(restored.training?.technicalGuides, library.technicalGuides)
        for item in changes.assets ?? [] { XCTAssertEqual(try TrainingGuideFiles.read(item.asset, in: restoredDir), item.bytes) }
        var missing = imported; missing.trainingGuideMedia = nil
        XCTAssertThrowsError(try StudyFiles.installBackup(missing, directory: restoredDir))
    }

    func testRejectsCorruptMismatchedOversizeAndDanglingMedia() throws {
        let (changes, _, exercise) = try data(sample())
        let first = try XCTUnwrap(changes.assets?.first)
        var corrupt = first
        corrupt.bytes = Data("invalid media, correct digest".utf8)
        corrupt.id = CoachDocumentSource.digest(corrupt.bytes)
        XCTAssertFalse(corrupt.asset.verified(corrupt.bytes, decode: true))
        var mismatched = first; mismatched.kind = first.kind == .gif ? .png : .gif
        XCTAssertFalse(mismatched.asset.verified(mismatched.bytes, decode: true))
        let oversized = Data(repeating: 0, count: TrainingGuideMediaKind.png.maximumBytes + 1)
        XCTAssertFalse(TrainingGuideAssetImport(id: CoachDocumentSource.digest(oversized), kind: .png, bytes: oversized)
            .asset.verified(oversized, decode: true))
        XCTAssertThrowsError(try TrainingGuideChanges(guides: changes.guides).validate(known: [exercise], existing: nil, fullDecode: true))
        var invalid = changes; invalid.assets?.append(first)
        XCTAssertThrowsError(try invalid.validate(known: [exercise], existing: nil, fullDecode: true))
    }

    func testV1AndV2LegacyStillImportAndRejectUnrecognizedMultimediaFields() throws {
        let plan = try sample()
        let (_, program, exercise) = try data(plan)
        let v1 = try TrainingPDFFormat.encodedBlock(plan.payload)
        let v2 = try TrainingPDFFormatV2.encodedBlock(program)
        XCTAssertNil(try TrainingPDFImport.parse(v1).program)
        XCTAssertNil(try TrainingPDFImport.parse(v2).pendingGuideChanges)
        XCTAssertEqual(try TrainingPDFImport.parse(v2).program, program)
        let decoder = JSONEncoder()
        var value = try XCTUnwrap(JSONSerialization.jsonObject(with: decoder.encode(program)) as? [String: Any])
        value["demoImages"] = [exercise.id]
        let invalid = "PIVOT-WORKOUT-V2\n" + (try JSONSerialization.data(withJSONObject: value)).base64EncodedString() + "\nEND-PIVOT-WORKOUT"
        XCTAssertThrowsError(try TrainingPDFImport.parse(invalid))
        XCTAssertThrowsError(try TrainingPDFImport.parse(v2.replacingOccurrences(of: "PIVOT-WORKOUT-V2", with: "PIVOT-WORKOUT-V4")))
    }
}
