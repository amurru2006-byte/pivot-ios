import Foundation

/// The original V1 wire schema. Unknown future keys keep being ignored, even
/// though the persisted TrainingExercise model now knows about V2 properties.
struct TrainingLegacyPayload: Decodable {
    var formatVersion: Int
    var name: String
    var days: [Day]
    var phase: TrainingPhase?
    struct Day: Decodable {
        var id: String
        var name: String
        var exercises: [Exercise]
        var phase: TrainingPhase?
    }
    struct Exercise: Decodable {
        var id: String
        var name: String
        var sets: Int
        var reps: String
        var restSeconds: Int
        var coachNotes: String
        var catalogID: String?
        var isometric: Bool?
        var separateSides: Bool?
        var weightedHold: Bool?
    }
    var payload: TrainingPlanPayload {
        .init(formatVersion: formatVersion, name: name, days: days.map { day in
            .init(id: day.id, name: day.name, exercises: day.exercises.map { exercise in
                .init(id: exercise.id, name: exercise.name, sets: exercise.sets, reps: exercise.reps,
                      restSeconds: exercise.restSeconds, coachNotes: exercise.coachNotes, catalogID: exercise.catalogID,
                      isometric: exercise.isometric, separateSides: exercise.separateSides, weightedHold: exercise.weightedHold)
            }, phase: day.phase)
        }, phase: phase)
    }
}
