import Foundation

enum TrainingRPEScale: String, Codable { case repetitionsInReserve }

enum TrainingIntensityPresentation {
    enum Unit: String { case rir = "RIR", rpe = "RPE" }

    struct Target: Equatable {
        let unit: Unit
        let lower: Double
        let upper: Double?
        var label: String {
            let value = upper.flatMap { $0 == lower ? nil : $0 }.map { "\(lower.formatted())–\($0.formatted())" } ?? lower.formatted()
            return "\(unit.rawValue) \(value)"
        }
    }

    static func target(_ p: TrainingSetPrescription, exercise: TrainingExercise) -> Target? {
        guard TrainingIdentity.role(exercise) != .mobility else { return nil }
        let repetitions = !exercise.usesDuration && p.targetDurationSeconds == nil && p.targetReps != nil
        if let lower = p.targetRIR, repetitions {
            return .init(unit: .rir, lower: lower, upper: p.targetRIRMax)
        }
        guard let rpe = p.targetRPE else { return nil }
        // Convert only the part of the reps-based scale with a meaningful
        // linear interpretation; an unmarked or non-rep RPE stays as authored.
        if repetitions, p.rpeScale == .repetitionsInReserve,
           (6...10).contains(rpe), (rpe...10).contains(p.targetRPEMax ?? rpe) {
            return .init(unit: .rir, lower: 10 - (p.targetRPEMax ?? rpe),
                         upper: p.targetRPEMax == nil ? nil : 10 - rpe)
        }
        return .init(unit: .rpe, lower: rpe, upper: p.targetRPEMax)
    }

    static func workoutTarget(_ set: TrainingSet, exercise: TrainingExercise) -> String? {
        guard let p = set.prescription else { return nil }
        var values: [String] = []
        if let load = set.prescribedLoadKg { values.append("\(load.formatted()) kg") }
        if let reps = p.targetReps {
            if let high = p.targetRepMax, high != reps { values.append("\(reps)–\(high) reps") }
            else { values.append("\(reps) reps") }
        }
        if let seconds = p.targetDurationSeconds { values.append("\(seconds) s") }
        if let intensity = target(p, exercise: exercise) { values.append(intensity.label) }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }
}
