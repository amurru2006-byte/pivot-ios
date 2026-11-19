import Foundation

/// Counts stable phases of the selected movement in the lateral camera plane.
/// Thresholds classify movement for counting only.
struct WorkoutRepCounter {
    enum Tracking: Equatable { case reposition, initialPosition, ready, returning }

    private enum Phase { case needsInitialPosition, extended, flexed }
    private var phase = Phase.needsInitialPosition
    let movement: WorkoutCameraExercise
    private var qualifyingSince: Double?
    private var lastTime: Double?
    private(set) var repetitions = 0
    private(set) var tracking = Tracking.reposition

    init(movement: WorkoutCameraExercise = .squat) { self.movement = movement }

    mutating func observe(angle: Double?, at seconds: Double) {
        guard seconds.isFinite else { loseTracking(); return }
        if let lastTime, seconds <= lastTime || seconds - lastTime > 0.45 {
            loseTracking()
        }
        lastTime = seconds
        guard let angle, (0...180).contains(angle) else { loseTracking(); return }

        let qualifies: Bool
        switch phase {
        case .needsInitialPosition:
            qualifies = movement.beginsFlexed ? angle <= movement.flexedThreshold : angle >= 155
        case .flexed: qualifies = angle >= 155
        case .extended: qualifies = angle <= movement.flexedThreshold
        }
        guard qualifies else { qualifyingSince = nil; return }
        let start = qualifyingSince ?? seconds
        qualifyingSince = start
        guard seconds - start >= 0.18 else {
            if phase == .needsInitialPosition { tracking = .initialPosition }
            return
        }
        qualifyingSince = nil
        switch phase {
        case .needsInitialPosition:
            phase = movement.beginsFlexed ? .flexed : .extended
            tracking = .ready
        case .extended:
            phase = .flexed
            tracking = .returning
        case .flexed:
            repetitions += 1
            phase = .extended
            tracking = .ready
        }
    }

    mutating func loseTracking() {
        phase = .needsInitialPosition
        qualifyingSince = nil
        lastTime = nil
        tracking = .reposition
    }
}
