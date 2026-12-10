import Foundation

/// A local pre-workout estimate; work includes preparation and logging, not measured time under tension.
enum TrainingDurationForecast {
    struct Step {
        let key: String
        let fallbackSeconds: Int

        init(key: String, fallbackSeconds: Int) {
            self.key = key
            self.fallbackSeconds = min(10_800, max(1, fallbackSeconds))
        }

        init(exercise: TrainingExercise, sets: [TrainingSet]) {
            self.init(key: TrainingEffortTiming.key(exercise: exercise, sets: sets),
                      fallbackSeconds: TrainingEffortTiming.seed(exercise: exercise, sets: sets))
        }
    }

    /// Indexed by the movement/variant/series key, never by program or workout ID.
    struct Evidence {
        static let empty = Evidence(orderedSamples: [])
        let byKey: [String: [TrainingEffortSample]]

        init(orderedSamples: [TrainingEffortSample]) {
            var buckets: [String: [TrainingEffortSample]] = [:]
            for sample in orderedSamples where sample.isValid && sample.eligibleForLearning {
                // Older data without a recorded interval cannot attest to a comparable sample.
                guard let interval = sample.interval, interval.learningWeight > 0 else { continue }
                buckets[sample.key, default: []].append(sample)
                if buckets[sample.key, default: []].count > 24 { buckets[sample.key]?.removeFirst() }
            }
            byKey = buckets
        }

        init(sessions: [TrainingSession]) {
            let samples = sessions.filter {
                $0.end != nil && $0.durationExcluded != true && $0.wasAbandoned != true && $0.retroactiveRecordedAt == nil
            }.sorted {
                $0.start < $1.start
            }.flatMap { session in
                session.exercises.flatMap { exercise in
                    exercise.sets.compactMap { set -> TrainingEffortSample? in
                        guard set.done, set.skipped != true, set.retroactiveRecordedAt == nil else { return nil }
                        return set.effortTiming
                    }
                }
            }
            self.init(orderedSamples: samples)
        }
    }

    struct WorkingTime: Equatable {
        enum Source: String, Codable { case conservative, recentComparable }
        let seconds: Int
        let lower: Int
        let upper: Int
        let sampleCount: Int
        let source: Source
    }

    struct Estimate: Codable, Equatable {
        let work: Int
        let warmup: Int
        let recovery: Int
        let transitions: Int
        let margin: Int
        let lower: Int
        let upper: Int
        let stepsUsingHistory: Int
        let stepCount: Int
        var total: Int { work + warmup + recovery + transitions + margin }
        var minutes: Int { Self.roundMinutes(total) }
        var lowerMinutes: Int { Self.roundMinutes(lower) }
        var upperMinutes: Int { Self.roundMinutes(upper) }
        private static func roundMinutes(_ seconds: Int) -> Int {
            max(1, seconds / 60 + (seconds % 60 > 0 ? 1 : 0))
        }
        var isValidForSession: Bool {
            [work, warmup, recovery, transitions, margin, lower, upper].allSatisfy { (0...86_400).contains($0) }
                && (1...3_600).contains(stepCount) && (0...stepCount).contains(stepsUsingHistory)
                && lower <= total && total <= upper && total > 0
        }
    }

    static func work(for step: Step, evidence: Evidence) -> WorkingTime {
        let seed = step.fallbackSeconds
        let samples = (evidence.byKey[step.key] ?? []).compactMap { sample -> (Int, Double)? in
            guard let interval = sample.interval, let raw = interval.nominalWorkWindow, raw.isFinite,
                  raw >= Double(max(1, seed / 2)), raw <= Double(seed * 2) else { return nil }
            return (Int(raw.rounded()), interval.learningWeight)
        }.suffix(12).sorted { $0.0 < $1.0 }
        let weight = samples.reduce(0.0) { $0 + $1.1 }
        guard samples.count >= 3, weight >= 2 else {
            return WorkingTime(seconds: seed, lower: max(1, seed * 3 / 4),
                               upper: max(seed + 12, seed * 3 / 2), sampleCount: samples.count,
                               source: .conservative)
        }
        func quantile(_ fraction: Double) -> Int {
            let threshold = weight * fraction
            var cumulative = 0.0
            for (seconds, value) in samples {
                cumulative += value
                if cumulative >= threshold { return seconds }
            }
            return samples.last?.0 ?? seed
        }
        let median = quantile(0.5)
        let spread = max(8, median / 5)
        return WorkingTime(seconds: median, lower: max(1, min(quantile(0.2), median - spread)),
                           upper: max(quantile(0.8), median + spread), sampleCount: samples.count,
                           source: .recentComparable)
    }

    /// Uses the same sequence and recovery rules as the live workout. A movement
    /// change can overlap with the prescribed recovery; reserve only the excess.
    static func planned(session: TrainingSession, evidence: Evidence = .empty,
                        transitionAllowance: Int = 45, margin: Int = 0) -> Estimate? {
        var groups: [(exerciseIndex: Int, step: Step, isWarmup: Bool, recovery: Int)] = []
        for (index, log) in session.exercises.enumerated() where log.skipped != true {
            var counted = Set<UUID>()
            for set in log.sets where set.skipped != true && !counted.contains(set.id) {
                let members = TrainingSequence.members(of: set, in: log).filter { $0.skipped != true }
                let group = members.isEmpty ? [set] : members
                guard let last = group.last else { continue }
                counted.formUnion(group.map(\.id))
                groups.append((index, .init(exercise: log.exercise, sets: group),
                               group.allSatisfy { $0.resolvedKind == .warmup },
                               max(0, TrainingSequence.restSeconds(after: last, in: log))))
            }
        }
        guard !groups.isEmpty else { return nil }

        let allowance = min(3600, max(0, transitionAllowance))
        var recovery = 0
        var transitions = 0
        for (previous, next) in zip(groups, groups.dropFirst()) {
            recovery += previous.recovery
            if previous.exerciseIndex != next.exerciseIndex {
                transitions += max(0, allowance - previous.recovery)
            }
        }
        let warmup = groups.filter(\.isWarmup).map { work(for: $0.step, evidence: evidence) }
        let working = groups.filter { !$0.isWarmup }.map(\.step)
        let baseline = estimate(steps: working, warmup: warmup.reduce(0) { $0 + $1.seconds },
                                recovery: recovery, transitions: transitions, margin: margin, evidence: evidence)
        // The modeled warm-up has the same uncertainty as other estimated work.
        let lowerAdjustment = warmup.reduce(0) { $0 + $1.lower - $1.seconds }
        let upperAdjustment = warmup.reduce(0) { $0 + $1.upper - $1.seconds }
        return Estimate(work: baseline.work, warmup: baseline.warmup, recovery: baseline.recovery,
                        transitions: baseline.transitions, margin: baseline.margin,
                        lower: max(0, baseline.lower + lowerAdjustment), upper: baseline.upper + upperAdjustment,
                        stepsUsingHistory: baseline.stepsUsingHistory + warmup.filter { $0.source == .recentComparable }.count,
                        stepCount: baseline.stepCount + warmup.count)
    }

    static func estimate(steps: [Step], warmup: Int, recovery: Int, transitions: Int, margin: Int,
                         evidence: Evidence = .empty) -> Estimate {
        let estimates = steps.map { work(for: $0, evidence: evidence) }
        let warmup = min(86_400, max(0, warmup))
        let recovery = min(86_400, max(0, recovery))
        let transitions = min(86_400, max(0, transitions))
        let margin = min(86_400, max(0, margin))
        let fixed = warmup + recovery + transitions + margin
        return Estimate(work: estimates.reduce(0) { $0 + $1.seconds }, warmup: warmup, recovery: recovery,
                        transitions: transitions, margin: margin, lower: estimates.reduce(fixed) { $0 + $1.lower },
                        upper: estimates.reduce(fixed) { $0 + $1.upper },
                        stepsUsingHistory: estimates.filter { $0.source == .recentComparable }.count,
                        stepCount: estimates.count)
    }
}
