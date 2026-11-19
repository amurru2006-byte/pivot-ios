import Foundation

enum WorkoutCameraExercise: String, CaseIterable {
    case squat, benchPress, romanianDeadlift, deadlift

    var title: String {
        switch self {
        case .squat: "Squat"
        case .benchPress: "Panca piana"
        case .romanianDeadlift: "RDL"
        case .deadlift: "Stacco da terra"
        }
    }

    var initialPosition: String {
        switch self {
        case .squat, .romanianDeadlift: "Inizia in piedi."
        case .benchPress: "Inizia con le braccia distese."
        case .deadlift: "Inizia nella posizione di partenza dello stacco."
        }
    }

    var framing: String {
        switch self {
        case .squat: "Riprenditi di lato, con anca, ginocchio e caviglia visibili."
        case .benchPress: "Riprenditi di lato, con spalla, gomito e polso visibili per tutta la ripetizione."
        case .romanianDeadlift, .deadlift: "Riprenditi di lato, con spalla, anca e ginocchio visibili per tutta la ripetizione."
        }
    }

    var flexedThreshold: Double {
        switch self {
        case .squat: 120
        case .benchPress: 105
        case .romanianDeadlift, .deadlift: 115
        }
    }

    var beginsFlexed: Bool { self == .deadlift }

    static func matching(_ exercise: TrainingExercise) -> Self? {
        let catalog: [String: Self] = [
            "exercise-squat": .squat, "exercise-bench-press": .benchPress,
            "exercise-romanian-deadlift": .romanianDeadlift, "exercise-deadlift": .deadlift
        ]
        if let id = exercise.catalogID, let movement = catalog[id] { return movement }
        let name = EventCoalescer.normalized(exercise.name)
        let aliases: [String: Self] = [
            "squat": .squat, "back squat": .squat, "squat con bilanciere": .squat,
            "bench press": .benchPress, "barbell bench press": .benchPress,
            "panca piana": .benchPress, "panca piana bilanciere": .benchPress,
            "panca piana con bilanciere": .benchPress,
            "rdl": .romanianDeadlift, "romanian deadlift": .romanianDeadlift,
            "stacco rumeno": .romanianDeadlift, "stacchi rumeni": .romanianDeadlift,
            "deadlift": .deadlift, "stacco da terra": .deadlift,
            "stacco da terra con bilanciere": .deadlift
        ]
        return aliases[name]
    }
}
