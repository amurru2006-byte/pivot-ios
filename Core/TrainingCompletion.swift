import Foundation

/// The app and Live Activity share completion semantics. A skipped set never
/// contributes to work, records or suggested loads, and needs no invented data.
enum TrainingCompletion {
    enum Outcome: Equatable { case performed, skipped, reopened, invalid }
    @discardableResult
    static func toggle(in session: inout TrainingSession, exerciseIndex: Int, setIndex: Int, now: Date = Date(), timingLibrary: TrainingLibrary? = nil, recordedLate: Bool = false) -> Outcome {
        guard !session.isSuspended, session.exercises.indices.contains(exerciseIndex),
              session.exercises[exerciseIndex].sets.indices.contains(setIndex),
              session.exercises[exerciseIndex].skipped != true else { return .invalid }
        let exercise = session.exercises[exerciseIndex].exercise
        var set = session.exercises[exerciseIndex].sets[setIndex]
        let result: Outcome
        if set.isResolved {
            set.done = false; set.skipped = nil; set.completedAt = nil
            set.effortTiming = nil; set.recordedLate = nil; set.retroactiveRecordedAt = nil; session.effortWindow = nil
            set.appliedRestSeconds = nil
            if TrainingSequence.members(of: set, in: session.exercises[exerciseIndex]).contains(where: { $0.id == session.rest?.setID }) { session.rest = nil }
            result = .reopened
        } else if set.explicitlySkippedHold(exercise) {
            let log = session.exercises[exerciseIndex]
            guard TrainingSequence.canPerform(set, in: log) else { return .invalid }
            set.skipped = true; set.done = false; set.completedAt = nil
            if set.prescription?.sequenceGroupID != nil,
               TrainingSequence.members(of: set, in: log).contains(where: \.done),
               TrainingSequence.startsRest(after: set, in: log) {
                finishRest(in: &session, now: now)
                let seconds = TrainingSequence.restSeconds(after: set, in: log)
                if seconds > 0 && session.end == nil {
                    session.rest = .init(exerciseID: exercise.id, setID: set.id, seconds: seconds, now: now)
                }
            }
            result = .skipped
        } else if set.prescription?.attemptRole == .thirdAttempt && set.attemptOutcome == .notAttempted {
            guard TrainingSequence.canPerform(set, in: session.exercises[exerciseIndex]) else { return .invalid }
            set.skipped = true; set.done = false; set.completedAt = nil
            result = .skipped
        } else if set.canComplete(exercise) {
            guard TrainingSequence.canPerform(set, in: session.exercises[exerciseIndex]) else { return .invalid }
            set.effortTiming = TrainingEffortTiming.completed(setID: set.id, session: session, now: now, recordedLate: recordedLate)
            set.recordedLate = recordedLate ? true : nil
            finishRest(in: &session, now: now, captureObservation: !recordedLate)
            set.done = true; set.skipped = nil; set.completedAt = now
            let log = session.exercises[exerciseIndex]
            let seconds = TrainingSequence.restSeconds(after: set, in: log)
            set.appliedRestSeconds = TrainingSequence.startsRest(after: set, in: log) ? seconds : 0
            session.rest = TrainingSequence.startsRest(after: set, in: log) && seconds > 0 && session.end == nil
                ? .init(exerciseID: exercise.id, setID: set.id, seconds: seconds, now: now) : nil
            result = .performed
        } else { return .invalid }
        session.exercises[exerciseIndex].sets[setIndex] = set
        if result == .performed || result == .skipped { TrainingEffortTiming.prepare(in: &session, library: timingLibrary, now: now,
            previousOccurrenceID: result == .performed ? exercise.id : nil) }
        return result
    }
    static func finishRest(in session: inout TrainingSession, now: Date = Date(), captureObservation: Bool = true) {
        guard let rest = session.rest else { return }
        if captureObservation, let ei = session.exercises.firstIndex(where: { $0.id == rest.exerciseID }),
           let si = session.exercises[ei].sets.firstIndex(where: { $0.id == rest.setID }) {
            session.exercises[ei].sets[si].actualRestSeconds = rest.elapsed(at: now)
        }
        session.rest = nil
    }
    static func skipExercise(in session: inout TrainingSession, at index: Int, reason: String = "") {
        guard session.exercises.indices.contains(index) else { return }
        var log = session.exercises[index]
        // Preserve existing performed work. In that case only remaining sets
        // are skipped; the whole exercise is never labelled non svolto.
        if log.sets.contains(where: \.done) {
            for si in log.sets.indices where !log.sets[si].done { log.sets[si].skipped = true }
        } else { log.skipped = true }
        let value = String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        log.skipReason = value.isEmpty ? nil : value
        session.exercises[index] = log
    }
    static func resumeExercise(in session: inout TrainingSession, at index: Int) {
        guard session.exercises.indices.contains(index) else { return }
        session.exercises[index].skipped = nil; session.exercises[index].skipReason = nil
        for si in session.exercises[index].sets.indices { session.exercises[index].sets[si].skipped = nil }
    }
}
