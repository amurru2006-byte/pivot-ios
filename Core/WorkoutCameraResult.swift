import Foundation

struct WorkoutCameraResult {
    var repetitions: Int
    var toFailure: Bool?

    func apply(to set: inout TrainingSet, expected: TrainingSet) -> Bool {
        guard (1...999).contains(repetitions), set == expected, !set.isResolved else { return false }
        set.reps = repetitions
        if let toFailure { set.toFailure = toFailure }
        return true
    }
}
