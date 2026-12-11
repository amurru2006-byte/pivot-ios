import Foundation

/// Facts computed from saved local data. The result never edits a prescription,
/// uses a remote provider, or infers a cause for a performance change.
struct TrainingLocalReview: Equatable {
    struct RepComparison: Equatable, Identifiable {
        let id: String
        let name: String
        let previousSessionID: UUID
        let setsCompared: Int
        let previousReps: Int
        let currentReps: Int
    }

    let completedSets: Int
    let skippedSets: Int
    let unloggedSets: Int
    let setsWithRecordedRIR: Int
    let lateOrRetroactiveSets: Int
    let hasInterruption: Bool
    let repComparisons: [RepComparison]

    static func make(session: TrainingSession, history: [TrainingSession]) -> Self? {
        guard let end = session.end, end >= session.start, session.wasAbandoned != true else { return nil }
        let rows = session.exercises.flatMap { log in
            log.sets.filter { $0.resolvedKind != .warmup }.map { (log, $0) }
        }
        let completed = rows.filter { log, set in log.skipped != true && set.done && set.canComplete(log.exercise) }
        let skipped = rows.filter { log, set in log.skipped == true || set.skipped == true }.count
        let earlier = history.filter { item in
            guard item.id != session.id, let finished = item.end else { return false }
            return finished > item.start && finished <= session.start && item.wasAbandoned != true
        }.sorted { lhs, rhs in
            if lhs.start == rhs.start { return lhs.id.uuidString < rhs.id.uuidString }
            return lhs.start > rhs.start
        }
        let repetitions = session.exercises.compactMap { log -> RepComparison? in
            guard let current = records(log) else { return nil }
            for prior in earlier {
                let matches = prior.exercises.filter { comparable($0.exercise, log.exercise) }
                guard matches.count == 1, let previous = records(matches[0]), previous.count == current.count,
                      zip(previous, current).allSatisfy({ pair in pair.0.kind == pair.1.kind && pair.0.load == pair.1.load }) else { continue }
                return .init(id: log.id, name: log.exercise.name, previousSessionID: prior.id,
                             setsCompared: current.count, previousReps: previous.reduce(0) { $0 + $1.reps },
                             currentReps: current.reduce(0) { $0 + $1.reps })
            }
            return nil
        }
        return .init(completedSets: completed.count, skippedSets: skipped,
                     unloggedSets: rows.count - completed.count - skipped,
                     setsWithRecordedRIR: completed.filter { $0.1.actualRIR.map { $0.isFinite && $0 >= 0 } ?? false }.count,
                     lateOrRetroactiveSets: completed.filter { $0.1.recordedLate == true || $0.1.retroactiveRecordedAt != nil }.count,
                     hasInterruption: session.interruptions?.isEmpty == false,
                     repComparisons: repetitions)
    }

    private struct RepRecord {
        let kind: TrainingSetKind
        let load: Double
        let reps: Int
    }

    /// Start narrow: ordinary bilateral loaded sets only. Do not compare
    /// an unknown load with bodyweight or combine measured sides into a total.
    private static func records(_ log: TrainingExerciseLog) -> [RepRecord]? {
        guard log.skipped != true, !log.exercise.usesDuration, !log.exercise.excludesStrengthMetrics,
              log.exercise.separateSides != true, log.exercise.bodyweightOnly != true else { return nil }
        let working = log.sets.filter { $0.resolvedKind != .warmup }
        guard !working.isEmpty, working.count <= 60 else { return nil }
        let samples = working.compactMap { set -> RepRecord? in
            guard set.done, set.skipped != true, set.isAdditional != true, set.supersetGroup == nil,
                  set.resolvedKind == .working, !set.reachesFailure, set.canComplete(log.exercise),
                  let load = set.externalLoadKg ?? set.kg, load.isFinite, load > 0,
                  let reps = set.reps, (1...1000).contains(reps) else { return nil }
            return .init(kind: set.resolvedKind, load: load, reps: reps)
        }
        return samples.count == working.count ? samples : nil
    }

    private static func comparable(_ lhs: TrainingExercise, _ rhs: TrainingExercise) -> Bool {
        lhs.canonicalID == rhs.canonicalID && lhs.variant == rhs.variant && lhs.tempo == rhs.tempo
            && lhs.movementPauseSeconds == rhs.movementPauseSeconds
            && lhs.movementPausePosition == rhs.movementPausePosition
    }
}
