import XCTest
@testable import PivotCore

final class ExerciseDiscoveryTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func catalog() throws -> [CatalogExercise] {
        try ExerciseCatalog.load(from: root.appendingPathComponent("Pivot/Resources/exercises.json"))
    }

    func testFullCatalogAndRareUnclassifiedRowsRemainSearchable() throws {
        let rows = try catalog()
        var rare = try XCTUnwrap(rows.last)
        rare.id = "Rare_QA"; rare.name = "Movimento raro QA"; rare.equipment = nil
        rare.primaryMuscles = []; rare.secondaryMuscles = []; rare.category = "other"
        let index = ExerciseDiscovery(catalog: rows + [rare], known: [])
        let catalogKeys = Set(index.results(.init(showsAll: true)).flatMap(\.choices).compactMap { $0.exercise.catalogID })
        XCTAssertEqual(catalogKeys, Set((rows + [rare]).map(\.id)))
        XCTAssertEqual(index.results(.init(query: "movimento raro qa")).flatMap(\.choices).map { $0.exercise.canonicalID },
                       ["catalog:Rare_QA"])
    }

    func testSpecificAliasesAndAmbiguousMachineNamesKeepTheirIdentities() throws {
        let index = ExerciseDiscovery(catalog: try catalog(), known: [])
        let paused = index.results(.init(query: "panca con fermo")).flatMap(\.choices)
        XCTAssertEqual(paused.map { $0.exercise.canonicalID }, ["bench_press"])
        XCTAssertEqual(paused.first?.exercise.variant?.pauseEnabled, true)
        XCTAssertNil(paused.first?.exercise.movementPauseSeconds)
        XCTAssertNil(paused.first?.exercise.variant?.pausePosition)
        let bench = try XCTUnwrap(index.results(.init(query: "panca piana")).first { $0.title == "Panca piana" })
        XCTAssertEqual(Set(bench.choices.map { $0.exercise.canonicalID }),
                       ["bench_press", "catalog:Barbell_Bench_Press_-_Medium_Grip"])
        let chest = try XCTUnwrap(index.results(.init(equipment: "machine", query: "chest press")).first { $0.title == "Chest press" })
        XCTAssertEqual(Set(chest.choices.map { $0.exercise.canonicalID }),
                       ["catalog:Leverage_Chest_Press", "catalog:Machine_Bench_Press"])
        let incline = index.results(.init(equipment: "body only", query: "piegamenti mani rialzate")).flatMap(\.choices)
        XCTAssertEqual(incline.map { $0.exercise.canonicalID }, ["catalog:Incline_Push-Up"])
        XCTAssertEqual(incline.first?.detail, "Corpo libero · rialzo")
    }

    func testGetUpHasSeveralPathsWithoutDuplicateIdentity() throws {
        let index = ExerciseDiscovery(catalog: try catalog(), known: [])
        let queries: [ExerciseSearchState] = [
            .init(position: .floor, query: "turkish get-up"),
            .init(position: .standing, query: "turkish get-up"),
            .init(transition: .floorToStanding, query: "turkish get-up"),
            .init(family: .fullBody, equipment: "kettlebells", position: .floor, transition: .floorToStanding, query: "turkish get-up")
        ]
        let expected = ["catalog:Kettlebell_Turkish_Get-Up_Lunge_style", "catalog:Kettlebell_Turkish_Get-Up_Squat_style"]
        for filter in queries {
            let result = index.results(filter).flatMap(\.choices).map { $0.exercise.canonicalID }
            XCTAssertEqual(result.sorted(), expected)
        }
        XCTAssertTrue(index.results(.init(query: "turkish get up pausa ginocchio")).isEmpty)
    }

    func testSavedPrescriptionAndOtherSearchFiltersStayIntact() throws {
        var saved = TrainingExercise(id: "old-bench-row", name: "Bench Press", sets: 4, reps: "6",
                                     restSeconds: 115, coachNotes: "Indicazione precedente",
                                     catalogID: "Barbell_Bench_Press_-_Medium_Grip", exerciseID: "existing-bench")
        saved.variant = .init(pauseEnabled: true, pauseSeconds: 2, pausePosition: "al petto")
        let original = saved
        let index = ExerciseDiscovery(catalog: try catalog(), known: [saved])
        var state = ExerciseSearchState(family: .push, equipment: "barbell", position: .bench, query: "con fermo", anchor: "group:Panca piana", scrollOffset: 180)
        let returned = index.results(state).flatMap(\.choices).first { $0.exercise.canonicalID == "existing-bench" }
        XCTAssertEqual(returned?.exercise, original)
        state.clear(.position)
        XCTAssertEqual(state.family, .push)
        XCTAssertEqual(state.equipment, "barbell")
        XCTAssertEqual(state.query, "con fermo")
        XCTAssertNil(state.position)
        XCTAssertNil(state.anchor)
        XCTAssertNil(state.scrollOffset)
        XCTAssertFalse(ExerciseSearchState().showsResults)
        XCTAssertEqual(saved, original)
    }

    func testPilotMediaRequiresExactIdentityAndVariant() throws {
        let index = ExerciseDiscovery(catalog: try catalog(), known: [])
        let items = index.items
        func exercise(_ key: String) throws -> TrainingExercise {
            try XCTUnwrap(items.first { $0.exercise.canonicalID == key }?.exercise)
        }
        let classic = try exercise("catalog:Pushups")
        XCTAssertEqual(ExercisePilotMedia.match(classic), .pushUp)
        XCTAssertEqual(ExercisePilotMedia.match(try exercise("catalog:Incline_Push-Up")), .inclinePushUp)
        XCTAssertEqual(ExercisePilotMedia.match(try exercise("catalog:Machine_Shoulder_Military_Press")), .machineShoulderPress)
        XCTAssertNil(ExercisePilotMedia.match(try exercise("catalog:Leverage_Shoulder_Press")))
        XCTAssertNil(ExercisePilotMedia.match(try exercise("catalog:Machine_Bench_Press")))
        var conflicting = classic; conflicting.exerciseID = "legacy-custom-push-up"
        XCTAssertNil(ExercisePilotMedia.match(conflicting))
        var bench = try exercise("catalog:Barbell_Bench_Press_-_Medium_Grip")
        XCTAssertEqual(ExercisePilotMedia.match(bench), .flatBench)
        bench.movementPausePosition = "al petto"
        XCTAssertNil(ExercisePilotMedia.match(bench))
        bench.movementPausePosition = nil
        bench.prescribedSets = [.init(kind: .working, targetReps: 5, movementPauseSeconds: 1)]
        XCTAssertNil(ExercisePilotMedia.match(bench))
        let manifest = try WorkoutGuideCatalog.load(from: root.appendingPathComponent("Pivot/Resources/workout-guide.json"))
        XCTAssertEqual(ExercisePilotMedia.pushUp.source(in: manifest)?.slug, "push-up")
        XCTAssertEqual(ExercisePilotMedia.inclinePushUp.source(in: manifest)?.slug, "incline-push-up")
        XCTAssertEqual(ExercisePilotMedia.machineShoulderPress.source(in: manifest)?.equipment, "Machine")
        XCTAssertNil(ExercisePilotMedia.pushUp.assetName(frame: 3))
    }
}
