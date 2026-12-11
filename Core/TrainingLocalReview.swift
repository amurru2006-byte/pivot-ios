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
        /// Oldest first, includes the reviewed workout. Only distinct sessions,
        /// comparable loads, variant, effort context and complete set shape.
        let observations: [Observation]

        struct Observation: Equatable {
            let sessionID: UUID
            let start: Date
            let reps: Int
        }

        enum Trend: Equatable { case insufficient, rising, falling, stable, variable }

        var trend: Trend {
            guard observations.count >= 3, let first = observations.first, let last = observations.last,
                  last.start.timeIntervalSince(first.start) >= 7 * 86_400 else { return .insufficient }
            let changes = zip(observations, observations.dropFirst()).map { $0.1.reps - $0.0.reps }
            if changes.allSatisfy({ $0 == 0 }) { return .stable }
            if changes.allSatisfy({ $0 >= 0 }) { return .rising }
            if changes.allSatisfy({ $0 <= 0 }) { return .falling }
            return .variable
        }
    }

    struct TimingEvidence: Equatable {
        struct Sample: Equatable {
            let setID: UUID
            let plannedRecoverySeconds: Int
            let confirmationIntervalSeconds: Int
        }
        let samples: [Sample]
        let excluded: Int

        var summary: String {
            guard let first = samples.first else { return "Nessun intervallo tra conferme utilizzabile." }
            let values = samples.map(\.confirmationIntervalSeconds)
            let planned = samples.map(\.plannedRecoverySeconds)
            func span(_ values: [Int], fallback: Int) -> String {
                let low = values.min() ?? fallback
                let high = values.max() ?? fallback
                return low == high ? "\(low) s" : "\(low)–\(high) s"
            }
            return "Campioni: \(samples.count) · tra conferme: \(span(values, fallback: first.confirmationIntervalSeconds)) · recupero previsto negli stessi intervalli: \(span(planned, fallback: first.plannedRecoverySeconds))."
        }
    }

    struct TargetEvidence: Equatable {
        enum Outcome: Equatable { case within, below, above, skipped, unknown }

        struct Result: Equatable {
            let setID: UUID
            let outcome: Outcome
        }

        let quantity: [Result]
        let effort: [Result]

        var quantitySummary: String {
            guard !quantity.isEmpty else { return "Nessun target semplice di ripetizioni o durata da confrontare." }
            return "Ripetizioni e durata · " + Self.summary(quantity)
        }

        var effortSummary: String? {
            guard !effort.isEmpty else { return nil }
            return "RIR prescritto · " + Self.summary(effort)
        }

        private static func summary(_ results: [Result]) -> String {
            let within = results.filter { $0.outcome == .within }.count
            let below = results.filter { $0.outcome == .below }.count
            let above = results.filter { $0.outcome == .above }.count
            let skipped = results.filter { $0.outcome == .skipped }.count
            let unknown = results.filter { $0.outcome == .unknown }.count
            return "\(within) nel target · \(below) sotto · \(above) sopra · \(skipped) saltate · \(unknown) non valutabili"
        }
    }

    let targets: TargetEvidence
    let timing: TimingEvidence
    let completedSets: Int
    let skippedSets: Int
    let unloggedSets: Int
    let setsWithRecordedRIR: Int
    let lateOrRetroactiveSets: Int
    let hasInterruption: Bool
    let isRetroactive: Bool
    let repComparisons: [RepComparison]

    static func make(session: TrainingSession, history: [TrainingSession]) -> Self? {
        guard let end = session.end, end >= session.start, session.wasAbandoned != true else { return nil }
        let rows = session.exercises.flatMap { log in
            log.sets.filter { $0.resolvedKind != .warmup }.map { (log, $0) }
        }
        let completed = rows.filter { log, set in log.skipped != true && set.done && set.canComplete(log.exercise) }
        let skipped = rows.filter { log, set in log.skipped == true || set.skipped == true }.count
        let earlier = comparableHistory(history, before: session)
        var repetitions: [RepComparison] = []
        if eligibleForComparison(session) {
            for log in session.exercises {
                // Duplicate canonical movements with the same variant in one
                // session are ambiguous, even if their row IDs differ.
                guard session.exercises.filter({ comparable($0.exercise, log.exercise) }).count == 1,
                      let current = records(log) else { continue }
                let observations = earlier.lazy.compactMap { prior -> RepComparison.Observation? in
                    let matches = prior.exercises.filter { comparable($0.exercise, log.exercise) }
                    guard matches.count == 1, let previous = records(matches[0]), previous.count == current.count,
                          zip(previous, current).allSatisfy({ pair in
                              pair.0.load == pair.1.load && pair.0.prescription == pair.1.prescription
                          }) else { return nil }
                    return .init(sessionID: prior.id, start: prior.start, reps: previous.reduce(0) { $0 + $1.reps })
                }.prefix(7)
                guard let latest = observations.first else { continue }
                let total = current.reduce(0) { $0 + $1.reps }
                let ordered = Array(observations.reversed()) + [.init(sessionID: session.id, start: session.start, reps: total)]
                repetitions.append(.init(id: log.id, name: log.exercise.name, previousSessionID: latest.sessionID,
                    setsCompared: current.count, previousReps: latest.reps, currentReps: total, observations: ordered))
            }
        }
        return .init(targets: targetEvidence(for: rows), timing: timingEvidence(for: session, completed: completed),
                     completedSets: completed.count, skippedSets: skipped,
                     unloggedSets: rows.count - completed.count - skipped,
                     setsWithRecordedRIR: completed.filter { $0.1.actualRIR.map { $0.isFinite && $0 >= 0 } ?? false }.count,
                     lateOrRetroactiveSets: completed.filter { $0.1.recordedLate == true || $0.1.retroactiveRecordedAt != nil }.count,
                     hasInterruption: session.interruptions?.isEmpty == false,
                     isRetroactive: session.retroactiveRecordedAt != nil, repComparisons: repetitions)
    }

    /// Compare only original, ordinary scalar targets stored on the row.
    /// No parsing of free text, guesses about missing measurements or merging of sides.
    private static func targetEvidence(for rows: [(TrainingExerciseLog, TrainingSet)]) -> TargetEvidence {
        var quantity: [TargetEvidence.Result] = []
        var effort: [TargetEvidence.Result] = []
        func outcome(_ actual: Double?, low: Double, high: Double, skipped: Bool) -> TargetEvidence.Outcome {
            if skipped { return .skipped }
            guard let actual, actual.isFinite else { return .unknown }
            return actual < low ? .below : actual > high ? .above : .within
        }
        for (log, set) in rows {
            guard set.isAdditional != true, let target = set.prescription, target.isValid,
                  set.resolvedKind == .working, target.kind == .working, log.exercise.separateSides != true,
                  target.side == nil, target.sequenceGroupID == nil, set.supersetGroup == nil else { continue }
            let skipped = log.skipped == true || set.skipped == true
            let recorded = !skipped && set.done && set.canComplete(log.exercise)
            let range: ClosedRange<Int>?
            let actual: Int?
            if log.exercise.usesDuration {
                range = target.targetDurationSeconds.map { $0...$0 }
                actual = recorded ? set.durationSeconds : nil
            } else {
                range = target.targetReps.map { $0...(target.targetRepMax ?? $0) }
                actual = recorded ? set.reps : nil
            }
            if let range {
                quantity.append(.init(setID: set.id, outcome: outcome(actual.map(Double.init),
                    low: Double(range.lowerBound), high: Double(range.upperBound), skipped: skipped)))
            }
            if !log.exercise.usesDuration, let low = target.targetRIR {
                let actual = recorded ? set.actualRIR.flatMap { (0...10).contains($0) ? $0 : nil } : nil
                effort.append(.init(setID: set.id, outcome: outcome(actual,
                    low: low, high: target.targetRIRMax ?? low, skipped: skipped)))
            }
        }
        return .init(quantity: quantity, effort: effort)
    }

    private static func timingEvidence(for session: TrainingSession,
                                       completed: [(TrainingExerciseLog, TrainingSet)]) -> TimingEvidence {
        var samples: [TimingEvidence.Sample] = []
        var excluded = 0
        let validSession = eligibleForComparison(session) && session.durationExcluded != true
        let end = session.end ?? session.start
        let byConfirmation = Dictionary(grouping: completed.compactMap { log, set in
            set.completedAt.map { (date: $0, log: log, set: set) }
        }, by: { $0.date })
        for (log, set) in completed {
            // Existing records without a full pair of boundaries are not samples.
            guard let timing = set.effortTiming else { continue }
            guard validSession, timing.isValid, timing.eligibleForLearning,
                  set.recordedLate != true, set.retroactiveRecordedAt == nil,
                  let interval = timing.interval, interval.exclusions.isEmpty,
                  interval.earlyReadyAt == nil, interval.recoveryChanges?.isEmpty != false,
                  interval.previousConfirmation >= session.start, interval.completedAt <= end,
                  interval.completedAt == set.completedAt,
                  byConfirmation[interval.previousConfirmation]?.contains(where: {
                      $0.log.id == log.id && $0.set.id != set.id
                          && $0.set.recordedLate != true && $0.set.retroactiveRecordedAt == nil
                  }) == true else { excluded += 1; continue }
            let elapsed = interval.completedAt.timeIntervalSince(interval.previousConfirmation)
            guard (1...172800).contains(elapsed) else { excluded += 1; continue }
            samples.append(.init(setID: set.id, plannedRecoverySeconds: interval.nominalRecovery,
                                 confirmationIntervalSeconds: Int(elapsed.rounded(.down))))
        }
        return .init(samples: samples, excluded: excluded)
    }

    enum LocalQuestion: String, CaseIterable, Identifiable {
        case evidence, effort, comparability
        var id: String { rawValue }
        var title: String {
            switch self {
            case .evidence: "Su quali dati si basa?"
            case .effort: "Cosa so sullo sforzo?"
            case .comparability: "Posso confrontarla con le altre sedute?"
            }
        }
    }

    /// Fixed local questions read typed evidence only. No user text, prepared
    /// request, history write, retry or dependency on a transport.
    func answer(_ question: LocalQuestion) -> String {
        switch question {
        case .evidence:
            return "\(completedSets) serie registrate, \(skippedSets) saltate e \(unloggedSets) non registrate. Il riscaldamento non è incluso."
        case .effort:
            guard setsWithRecordedRIR > 0 else {
                return "Non è stato registrato un RIR effettivo. Non si può dedurre lo sforzo dal solo carico."
            }
            return "RIR registrato in \(setsWithRecordedRIR) di \(completedSets) serie. Le altre serie non confermano un livello di sforzo."
        case .comparability:
            let trendCount = repComparisons.filter { $0.trend != .insufficient }.count
            return "\(repComparisons.count) esercizi confrontabili a pari carico, variante e prescrizione; \(trendCount) con dati sufficienti per descrivere una tendenza. Le differenze non ne dimostrano la causa."
        }
    }

    private static func comparableHistory(_ sessions: [TrainingSession], before session: TrainingSession) -> [TrainingSession] {
        let groups = Dictionary(grouping: sessions.filter { $0.id != session.id }, by: \.id)
        return groups.values.compactMap { copies -> TrainingSession? in
            guard let first = copies.first, copies.allSatisfy({ $0 == first }), let end = first.end,
                  eligibleForComparison(first), end > first.start, end <= session.start,
                  (0...42 * 86_400).contains(session.start.timeIntervalSince(first.start)) else { return nil }
            return first
        }.sorted { lhs, rhs in
            if lhs.start == rhs.start { return lhs.id.uuidString < rhs.id.uuidString }
            return lhs.start > rhs.start
        }
    }

    private static func eligibleForComparison(_ session: TrainingSession) -> Bool {
        guard let end = session.end, end > session.start,
              session.start.timeIntervalSinceReferenceDate.isFinite,
              end.timeIntervalSinceReferenceDate.isFinite,
              session.wasAbandoned != true, session.retroactiveRecordedAt == nil else { return false }
        return session.interruptions?.isEmpty ?? true
    }

    private struct RepRecord {
        let load: Double
        let reps: Int
        let prescription: TrainingSetPrescription?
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
                  set.recordedLate != true, set.retroactiveRecordedAt == nil,
                  let load = set.externalLoadKg ?? set.kg, load.isFinite, load > 0,
                  let reps = set.reps, (1...1000).contains(reps) else { return nil }
            var target = set.prescription
            // Import-generated IDs do not define comparable prescriptions.
            // Compare explicit prescribed rep/effort/tempo and set structure, not lineage.
            if target != nil { target?.id = Self.comparisonPrescriptionID }
            return .init(load: load, reps: reps, prescription: target)
        }
        return samples.count == working.count ? samples : nil
    }

    private static let comparisonPrescriptionID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    private static func comparable(_ lhs: TrainingExercise, _ rhs: TrainingExercise) -> Bool {
        lhs.canonicalID == rhs.canonicalID && lhs.variant == rhs.variant && lhs.tempo == rhs.tempo
            && lhs.reps == rhs.reps && lhs.restSeconds == rhs.restSeconds
            && lhs.movementPauseSeconds == rhs.movementPauseSeconds
            && lhs.movementPausePosition == rhs.movementPausePosition
    }
}
