import Foundation

/// A prescription and an actual timer are separate. Resolving a recovery never
/// edits a set's target, recorded performance, or a future workout.
enum TrainingRecovery {
    static let rirHelp = "RIR = ripetizioni che avresti ancora potuto eseguire con buona tecnica."
    static let rpeHelp = "RPE = percezione dello sforzo su scala 1–10; RPE 10 = nessuna ripetizione ulteriore possibile."

    static func normal(_ set: TrainingSet, exercise: TrainingExercise) -> Int {
        set.restSeconds ?? set.prescription?.restSeconds ?? exercise.restSeconds
    }
    static func isBigThree(_ exercise: TrainingExercise) -> Bool {
        let entry = TrainingIdentity.entry(named: exercise.name)
        return ["barbell_squat", "bench_press", "deadlift"].contains(entry?.key ?? exercise.canonicalID)
    }
    static func seconds(_ set: TrainingSet, exercise: TrainingExercise) -> Int {
        let base = normal(set, exercise: exercise)
        guard set.reachesFailure else { return base }
        if isBigThree(exercise) { return min(3600, max(base + 60, set.prescription?.failureRestSeconds ?? 0)) }
        // Explicit session overrides remain authoritative; a running timer can
        // always be shortened, extended or skipped using the normal controls.
        if let failure = set.prescription?.failureRestSeconds { return max(base, failure) }
        return min(3600, base + (isBigThree(exercise) ? 60 : 30))
    }
    static func message(_ set: TrainingSet, exercise: TrainingExercise) -> String? {
        if set.reachesFailure {
            return isBigThree(exercise)
                ? "Serie arrivata a cedimento. Recupero esteso. Valuta di ridurre il carico nella serie successiva."
                : "Serie arrivata a cedimento. Recupero esteso; puoi modificare il timer."
        }
        let p = set.prescription
        let rirExcess = p?.targetRIR.map { target in set.actualRIR.map { $0 + 1 <= target } ?? false } ?? false
        let rpeExcess = (p?.targetRPEMax ?? p?.targetRPE).map { target in set.actualRPE.map { $0 >= target + 1 } ?? false } ?? false
        return rirExcess || rpeExcess ? "Sforzo superiore al target. Recupero consigliato più lungo." : nil
    }
    static func roundSeconds(_ members: [TrainingSet], exercise: TrainingExercise) -> Int {
        guard let last = members.max(by: { ($0.prescription?.sequenceOrder ?? 0) < ($1.prescription?.sequenceOrder ?? 0) }) else { return 0 }
        let base = normal(last, exercise: exercise)
        return members.filter(\.reachesFailure).reduce(base) { max($0, seconds($1, exercise: exercise)) }
    }
    static func togglePause(in session: inout TrainingSession, now: Date = Date()) {
        guard session.rest != nil else { return }
        session.rest?.togglePause(now: now)
        TrainingEffortTiming.restChanged(in: &session, kind: session.rest?.deadline == nil ? .paused : .resumed, now: now)
    }

    static func reset(in session: inout TrainingSession, now: Date = Date()) {
        guard session.rest != nil else { return }
        session.rest?.resetCountdown(now: now)
        TrainingEffortTiming.restChanged(in: &session, kind: .reset, now: now)
    }

    static func adjust(in session: inout TrainingSession, by seconds: Int, now: Date = Date(),
                       cause: TrainingIntervalMeasurement.RecoveryChange.Kind = .edited) {
        guard session.end == nil, var rest = session.rest, seconds != 0 else { return }
        let originalPlanned = rest.plannedSeconds
        let remaining = max(0, min(3600, rest.remaining(at: now) + seconds))
        rest.plannedSeconds = max(0, min(3600, rest.plannedSeconds + seconds))
        if rest.deadline != nil { rest.deadline = now.addingTimeInterval(Double(remaining)) }
        else { rest.remainingWhenPaused = remaining }
        session.rest = rest
        TrainingEffortTiming.restChanged(in: &session, kind: cause, now: now, explicitDelta: rest.plannedSeconds - originalPlanned)
    }
    static func extendForNewFailure(in session: inout TrainingSession, previous: [TrainingExerciseLog], now: Date = Date()) {
        guard session.end == nil, let rest = session.rest,
              let log = session.exercises.first(where: { $0.id == rest.exerciseID }),
              let origin = log.sets.first(where: { $0.id == rest.setID }) else { return }
        let rows = TrainingSequence.members(of: origin, in: log)
        let newlyMarked = rows.contains { set in
            set.done && set.reachesFailure && previous.first(where: { $0.id == log.id })?.sets.first(where: { $0.id == set.id })?.reachesFailure == false
        }
        let wanted = roundSeconds(rows, exercise: log.exercise)
        if newlyMarked, wanted > rest.plannedSeconds {
            adjust(in: &session, by: wanted - rest.plannedSeconds, now: now, cause: .extendedAfterFailure)
            if let ei = session.exercises.firstIndex(where: { $0.id == rest.exerciseID }),
               let si = session.exercises[ei].sets.firstIndex(where: { $0.id == rest.setID }) {
                session.exercises[ei].sets[si].appliedRestSeconds = wanted
            }
        }
    }
}

enum TrainingSessionPrefill {
    /// Only actual completed history of the same canonical movement is eligible.
    /// Prescribed weights (including zero and percentages) always win.
    static func applying(to original: TrainingSession, library: TrainingLibrary) -> TrainingSession {
        var result = original
        let history = library.sessions.filter { $0.id != original.id && $0.end.map { $0 <= original.start } == true && $0.start <= original.start }
            .sorted { $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start > $1.start }
        for ei in result.exercises.indices {
            let exercise = result.exercises[ei].exercise
            guard !exercise.usesDuration, !exercise.excludesStrengthMetrics else { continue }
            for si in result.exercises[ei].sets.indices {
                let set = result.exercises[ei].sets[si]
                guard let p = set.prescription, p.targetLoadKg == nil, p.targetPercentOfTrainingMax == nil,
                      p.attemptRole == nil, !set.isResolved else { continue }
                let candidates = history.flatMap(\.exercises).filter {
                    $0.skipped != true && $0.exercise.canonicalID == exercise.canonicalID
                }.flatMap { log in log.sets.filter { $0.done && $0.canComplete(log.exercise) && $0.resolvedKind == set.resolvedKind } }
                if exercise.separateSides == true {
                    if set.performedSide != .right { result.exercises[ei].sets[si].leftLoadKg = candidates.compactMap { $0.leftLoadKg ?? $0.kg }.first }
                    if set.performedSide != .left { result.exercises[ei].sets[si].rightLoadKg = candidates.compactMap { $0.rightLoadKg ?? $0.kg }.first }
                } else { result.exercises[ei].sets[si].kg = candidates.compactMap(\.kg).first }
            }
        }
        return result
    }
}
