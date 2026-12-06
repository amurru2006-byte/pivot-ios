/// Explicit allowlist for catalog illustrations. A shared thumbnail cannot
/// make two prescription identities interchangeable.
enum ExercisePilotMedia: Equatable {
    case flatBench, pushUp, inclinePushUp, machineShoulderPress

    var slug: String? {
        switch self {
        case .flatBench: nil
        case .pushUp: "push-up"
        case .inclinePushUp: "incline-push-up"
        case .machineShoulderPress: "machine-shoulder-press"
        }
    }

    var frames: [Int] {
        switch self {
        case .flatBench, .pushUp: [1]
        case .inclinePushUp, .machineShoulderPress: [1, 2, 3]
        }
    }

    func assetName(frame: Int) -> String? {
        guard frames.contains(frame) else { return nil }
        return slug.map { "Pilot-\($0)-\(frame)" } ?? "ExerciseBenchPress"
    }

    func source(in catalog: [WorkoutGuideExercise]) -> WorkoutGuideExercise? {
        guard let slug else { return nil }
        let expectedEquipment = self == .machineShoulderPress ? "Machine" : "Bodyweight"
        return catalog.first { $0.id == "exercise-" + slug && $0.slug == slug && $0.equipment == expectedEquipment }
    }

    static func match(_ exercise: TrainingExercise) -> Self? {
        let variant = exercise.variant
        guard !TrainingGuideVariant(paused: true).matches(exercise),
              exercise.prescribedSets?.contains(where: { $0.movementPauseSeconds != nil || $0.movementPausePosition != nil }) != true,
              exercise.separateSides != true, exercise.weightedHold != true,
              [variant?.barPosition, variant?.grip, variant?.stance, variant?.laterality, variant?.executionNotes].allSatisfy({ $0 == nil }),
              variant?.externalLoadKg == nil, variant?.tempo == nil, exercise.tempo == nil else { return nil }
        switch exercise.canonicalID {
        case "bench_press", "catalog:Barbell_Bench_Press_-_Medium_Grip":
            guard exercise.catalogID == nil || exercise.catalogID == "Barbell_Bench_Press_-_Medium_Grip" else { return nil }
            return .flatBench
        case "catalog:Pushups" where exercise.catalogID == nil || exercise.catalogID == "Pushups":
            return .pushUp
        case "catalog:Incline_Push-Up" where exercise.catalogID == nil || exercise.catalogID == "Incline_Push-Up":
            return .inclinePushUp
        case "catalog:Machine_Shoulder_Military_Press" where exercise.catalogID == nil || exercise.catalogID == "Machine_Shoulder_Military_Press":
            return .machineShoulderPress
        default: return nil
        }
    }

    /// Old catalog associations may supply a photograph for another exercise
    /// with the same name. The pilot always uses the exact mapping above.
    static func isPilot(_ exercise: TrainingExercise) -> Bool {
        let ids = [
            "Barbell_Bench_Press_-_Medium_Grip", "Pushups", "Incline_Push-Up", "Machine_Bench_Press",
            "Leverage_Chest_Press", "Machine_Shoulder_Military_Press", "Leverage_Shoulder_Press",
            "Kettlebell_Turkish_Get-Up_Lunge_style", "Kettlebell_Turkish_Get-Up_Squat_style"
        ]
        return exercise.canonicalID == "bench_press" || ids.contains { exercise.catalogID == $0 || exercise.canonicalID == "catalog:" + $0 }
            || TrainingIdentity.entry(named: exercise.name)?.key == "bench_press" || ExerciseCatalog.hasBenchIllustration(exercise)
    }
}
