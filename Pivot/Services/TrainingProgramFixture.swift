#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Synthetic UI fixture; never compiled into a device build.
enum TrainingProgramFixture {
    static func make() -> TrainingProgram {
        .init(name: "Programma V2 TEST", trainingMaxes: ["bench": 100], weeks: (1...12).map { week in
            .init(id: "fixture-w\(week)", weekNumber: week, name: "Settimana \(week)",
                  phase: week == 4 || week == 8 ? .deload : week == 11 ? .taper : week == 12 ? .test : .strength,
                  days: (1...(week >= 11 ? 3 : 5)).map { day in
                      .init(id: "fixture-w\(week)d\(day)", name: "Giornata \(day)", exercises: [
                        .init(id: "fixture-bench-stable", name: "Paused Bench Press", sets: 1, reps: "5", restSeconds: 120, coachNotes: "",
                              prescribedSets: [.init(targetReps: 5, targetPercentOfTrainingMax: 75, targetRIR: 2)],
                              trainingMaxKey: "bench", movementPauseSeconds: 1, movementPausePosition: "petto")
                      ], targetDurationMinutes: 90)
                  })
        }, checkpointAfterWeeks: [3, 7])
    }
    @MainActor static func verify(_ store: PivotStore) async throws -> String {
        guard let library = store.data.training, let program = library.activePlan?.program,
              program.name == "Programma V2 TEST", program.weeks.count == 12,
              program.weeks[10].days.count == 3, program.currentTrainingMaxes["bench"] == 100,
              program.weeks[0].days[0].exercises[0].name == "Bench Press",
              program.weeks[0].days[0].exercises[0].canonicalID == "bench_press",
              program.weeks[0].days[0].exercises[0].variant?.pauseEnabled == true,
              library.sessions.isEmpty else { throw TrainingError.invalidPlan }
        try library.validate()
        guard await store.flushWorkoutChanges() else { throw TrainingError.invalidPlan }
        return "V2 conservata · TM 100 · 0 sessioni"
    }
}
#endif
