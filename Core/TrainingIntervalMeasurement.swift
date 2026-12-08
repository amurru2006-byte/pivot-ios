import Foundation

/// Local, observed boundaries. Preparation includes setup, execution and logging;
/// neither the nominal deadline nor an early ready signal measures lift onset.
struct TrainingIntervalMeasurement: Codable, Equatable {
    enum Exclusion: String, Codable, Equatable {
        case retrospective, lateLog, sessionInterruption, recoveryEdited, recoveryPaused, recoveryReset, recoveryChanged, transition, incompatibleRound
    }

    struct Phases: Equatable {
        let recovery: TimeInterval
        let preparationExecutionAndLogging: TimeInterval
        let estimatedOverrun: TimeInterval
    }

    let previousConfirmation: Date
    let nominalRecovery: Int
    let scheduledDeadline: Date
    let completedAt: Date
    let estimatedWork: Int
    let earlyReadyAt: Date?
    let exclusions: [Exclusion]

    var isValid: Bool {
        [previousConfirmation, scheduledDeadline, completedAt].allSatisfy {
            $0.timeIntervalSinceReferenceDate.isFinite
        } && (0...3600).contains(nominalRecovery)
          && (1...172800).contains(estimatedWork)
          && scheduledDeadline >= previousConfirmation
          && completedAt >= previousConfirmation
          && (earlyReadyAt.map {
              $0.timeIntervalSinceReferenceDate.isFinite && $0 >= previousConfirmation &&
              $0 <= completedAt && $0 < scheduledDeadline
          } ?? true)
    }

    var nominalWorkWindow: TimeInterval? {
        guard isValid else { return nil }
        return max(0, completedAt.timeIntervalSince(scheduledDeadline))
    }

    var earlyWorkWindow: TimeInterval? {
        guard isValid, let earlyReadyAt else { return nil }
        return completedAt.timeIntervalSince(earlyReadyAt)
    }

    var phases: Phases? {
        guard let work = nominalWorkWindow else { return nil }
        return Phases(
            recovery: min(completedAt, scheduledDeadline).timeIntervalSince(previousConfirmation),
            preparationExecutionAndLogging: min(work, Double(estimatedWork)),
            estimatedOverrun: max(0, work - Double(estimatedWork))
        )
    }

    /// Statistical contribution only, not a confidence probability.
    /// No post-deadline measurement means no sample to train, even if a lift was logged.
    var learningWeight: Double {
        guard exclusions.isEmpty, let work = nominalWorkWindow, work > 0 else { return 0 }
        guard let earlyReadyAt else { return 1 }
        let early = scheduledDeadline.timeIntervalSince(earlyReadyAt)
        if early <= 15 { return 0.7 }
        if early <= 30 { return 0.3 }
        return 0
    }
}
