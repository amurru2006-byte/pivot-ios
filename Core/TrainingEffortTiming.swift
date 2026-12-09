import Foundation

struct TrainingEffortSample: Codable, Equatable {
    var key: String
    var estimatedSeconds: Int
    var observedSeconds: Int
    var lateSeconds: Int
    var eligibleForLearning: Bool
    var interval: TrainingIntervalMeasurement? = nil
    var isValid: Bool {
        !key.isEmpty && key.count <= 2000 && (1...172800).contains(estimatedSeconds)
            && (0...172800).contains(observedSeconds) && lateSeconds == max(0, observedSeconds - estimatedSeconds)
            && (interval?.isValid ?? true)
    }
}
struct TrainingEffortWindow: Codable, Equatable {
    var targetSetID: UUID
    var readyAt: Date
    var estimatedSeconds: Int
    var key: String
    var eligibleForLearning: Bool
    var previousConfirmation: Date? = nil
    var nominalRecovery: Int? = nil
    var earlyReadyAt: Date? = nil
    var interrupted: Bool? = nil
    var followsTransition: Bool? = nil
    var originalReadyAt: Date? = nil
    var recoveryChanges: [TrainingIntervalMeasurement.RecoveryChange]? = nil
    var lateAt: Date { readyAt.addingTimeInterval(Double(estimatedSeconds)) }
    func lateSeconds(at date: Date) -> Int { max(0, Int(date.timeIntervalSince(lateAt))) }
    var isValid: Bool { readyAt.timeIntervalSinceReferenceDate.isFinite && (1...172800).contains(estimatedSeconds) && !key.isEmpty && key.count <= 2000 }
}

/// A timing allowance, not a sensor measurement of execution or distraction.
/// Only explicit new completion windows train it; old history is never inferred.
enum TrainingEffortTiming {
    static func clock(_ seconds: Int) -> String { String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60) }
    static func reps(_ set: TrainingSet, exercise: TrainingExercise) -> Int {
        if let value = set.reps, value > 0 { return value }
        return set.prescription?.targetReps ?? exercise.reps.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first ?? 8
    }
    static func key(exercise: TrainingExercise, sets: [TrainingSet]) -> String {
        let shape = sets.map { "\($0.resolvedKind.rawValue):\(reps($0, exercise: exercise)):\($0.durationSeconds ?? $0.prescription?.targetDurationSeconds ?? 0):\($0.performedSide?.rawValue ?? "both"):\($0.prescription?.tempo?.label ?? ""):\($0.prescription?.movementPauseSeconds ?? 0)" }.joined(separator: "|")
        return CoachDocumentSource.digest(Data((exercise.canonicalID + "|" + exercise.variantLabel + "|" + shape).utf8))
    }
    static func seed(exercise: TrainingExercise, sets: [TrainingSet]) -> Int {
        let name = EventCoalescer.normalized(exercise.name)
        let setup: Double = name.contains("bench") || name.contains("panca") ? 45 : name.contains("squat") || name.contains("deadlift") ? 40 : 25
        var effort = 0.0
        for set in sets {
            if exercise.usesDuration {
                if exercise.separateSides == true {
                    let left: Int = set.leftSeconds ?? set.durationSeconds ?? 30
                    let right: Int = set.rightSeconds ?? set.durationSeconds ?? 30
                    effort += Double(left + right + 10)
                } else {
                    let duration: Int = set.durationSeconds ?? set.prescription?.targetDurationSeconds ?? 30
                    effort += Double(duration)
                }
            } else {
                var reps = Self.reps(set, exercise: exercise)
                if exercise.separateSides == true && set.performedSide == nil { reps = (set.leftReps ?? reps) + (set.rightReps ?? reps) }
                let tempo = set.prescription?.tempo ?? exercise.tempo
                var seconds: Double = tempo?.eccentricSeconds ?? 2.0
                seconds += tempo?.pauseBottomSeconds ?? 0.0
                seconds += tempo?.concentricSeconds ?? 1.5
                seconds += tempo?.pauseTopSeconds ?? 0.0
                let movementPause: Double = set.prescription?.movementPauseSeconds ?? exercise.movementPauseSeconds ?? 0.0
                seconds += movementPause
                effort += Double(max(1, reps)) * max(1, seconds)
            }
            if set.prescription?.loadChangeBefore == true { effort += 15 }
        }
        // Includes returning safely from the lift, reaching the phone and logging.
        return min(172800, max(15, Int(ceil(setup + effort + 8 + Double(max(0, sets.count - 1)) * 3))))
    }
    static func estimate(key: String, seed: Int, library: TrainingLibrary?) -> Int {
        let samples = (library?.sessions ?? []).filter { $0.durationExcluded != true }.sorted { $0.start < $1.start }.flatMap(\.exercises).flatMap(\.sets)
            .filter { $0.done && $0.skipped != true }.compactMap(\.effortTiming)
            .filter { $0.key == key && $0.eligibleForLearning && $0.isValid }
            .compactMap { sample -> (seconds: Int, weight: Double)? in
                let weight = sample.interval?.learningWeight ?? 1
                guard weight > 0, sample.observedSeconds >= max(10, seed * 2 / 5),
                      sample.observedSeconds <= min(seed * 135 / 100, seed + 20) else { return nil }
                return (sample.observedSeconds, weight)
            }
        guard samples.count >= 3 else { return seed }
        let values = samples.suffix(12).sorted { $0.seconds < $1.seconds }
        let half = values.reduce(0.0) { $0 + $1.weight } / 2
        var accumulated = 0.0
        var median = seed
        for (index, item) in values.enumerated() {
            accumulated += item.weight
            if abs(accumulated - half) < 0.000001 && index + 1 < values.count {
                median = (item.seconds + values[index + 1].seconds) / 2
                break
            }
            if accumulated > half { median = item.seconds; break }
        }
        return max(seed * 70 / 100, min(seed * 110 / 100, median))
    }
    static func prepare(in session: inout TrainingSession, library: TrainingLibrary?, now: Date,
                        previousOccurrenceID: String? = nil) {
        guard session.end == nil, let next = TrainingWorkoutContext.next(in: session, focusedSetID: nil) else { session.effortWindow = nil; return }
        guard let log = session.exercises.first(where: { $0.exercise.id == next.exercise.id }) else { return }
        let members = TrainingSequence.members(of: next.set, in: log)
        let group = members.isEmpty ? [next.set] : members
        guard let last = group.last else { return }
        if session.effortWindow?.targetSetID == last.id { return }
        let key = Self.key(exercise: next.exercise, sets: group)
        let seconds = estimate(key: key, seed: seed(exercise: next.exercise, sets: group), library: library)
        session.effortWindow = .init(targetSetID: last.id, readyAt: session.rest?.deadline ?? now,
                                    estimatedSeconds: seconds, key: key, eligibleForLearning: true,
                                    previousConfirmation: previousOccurrenceID.map { _ in now },
                                    nominalRecovery: previousOccurrenceID.map { _ in session.rest?.plannedSeconds ?? 0 },
                                    followsTransition: previousOccurrenceID.map { $0 != next.exercise.id },
                                    originalReadyAt: previousOccurrenceID.map { _ in session.rest?.deadline ?? now })
    }
    static func completed(setID: UUID, session: TrainingSession, now: Date, recordedLate: Bool = false) -> TrainingEffortSample? {
        guard let window = session.effortWindow, window.targetSetID == setID, window.isValid,
              now >= (window.previousConfirmation ?? window.readyAt),
              now.timeIntervalSince(window.readyAt) <= 172800 else { return nil }
        let seconds = Int(max(0, now.timeIntervalSince(window.readyAt)))
        let log = session.exercises.first { $0.sets.contains { $0.id == setID } }
        let current = log.flatMap { value in value.sets.first(where: { $0.id == setID }).map { key(exercise: value.exercise, sets: TrainingSequence.members(of: $0, in: value)) } }
        var exclusions: [TrainingIntervalMeasurement.Exclusion] = []
        if recordedLate { exclusions.append(.lateLog) }
        if window.interrupted == true { exclusions.append(.sessionInterruption) }
        if window.followsTransition == true { exclusions.append(.transition) }
        let changes = window.recoveryChanges ?? []
        if changes.contains(where: { $0.kind == .edited || $0.kind == .extendedAfterFailure }) { exclusions.append(.recoveryEdited) }
        if changes.contains(where: { $0.kind == .paused || $0.kind == .resumed }) { exclusions.append(.recoveryPaused) }
        if changes.contains(where: { $0.kind == .reset }) { exclusions.append(.recoveryReset) }
        if !window.eligibleForLearning && changes.isEmpty { exclusions.append(.recoveryChanged) }
        if current != window.key { exclusions.append(.incompatibleRound) }
        var interval: TrainingIntervalMeasurement?
        if let prior = window.previousConfirmation, let recovery = window.nominalRecovery {
            let value = TrainingIntervalMeasurement(previousConfirmation: prior, nominalRecovery: recovery,
                scheduledDeadline: window.readyAt, completedAt: now, estimatedWork: window.estimatedSeconds,
                earlyReadyAt: window.earlyReadyAt.flatMap { $0 <= now && $0 < window.readyAt ? $0 : nil }, exclusions: exclusions,
                originalScheduledDeadline: window.originalReadyAt, recoveryChanges: window.recoveryChanges)
            if value.isValid { interval = value }
        }
        return .init(key: window.key, estimatedSeconds: window.estimatedSeconds, observedSeconds: seconds,
                     lateSeconds: max(0, seconds - window.estimatedSeconds),
                     eligibleForLearning: exclusions.isEmpty && (interval?.learningWeight ?? 1) > 0,
                     interval: interval)
    }
    // Closing a countdown is a ready signal, not the start of the lift or a change to the deadline.
    static func recordEarlyReady(in session: inout TrainingSession, now: Date) {
        guard session.rest != nil, var window = session.effortWindow,
              window.isValid, now < window.readyAt else { return }
        guard let prior = window.previousConfirmation, now >= prior else {
            session.effortWindow?.eligibleForLearning = false
            return
        }
        window.earlyReadyAt = min(window.earlyReadyAt ?? now, now)
        session.effortWindow = window
    }
    static func restChanged(in session: inout TrainingSession, kind: TrainingIntervalMeasurement.RecoveryChange.Kind? = nil,
                            now: Date = Date(), explicitDelta: Int = 0) {
        guard var window = session.effortWindow else { return }
        window.eligibleForLearning = false
        if let kind, let rest = session.rest {
            window.originalReadyAt = window.originalReadyAt ?? window.readyAt
            window.recoveryChanges = (window.recoveryChanges ?? []) + [
                .init(kind: kind, occurredAt: now, timerDeadline: rest.deadline, plannedRecovery: rest.plannedSeconds)
            ]
            if kind == .edited || kind == .extendedAfterFailure {
                let revised = window.readyAt.addingTimeInterval(Double(explicitDelta))
                window.readyAt = max(window.previousConfirmation ?? revised, revised)
            }
        }
        session.effortWindow = window
    }
}
