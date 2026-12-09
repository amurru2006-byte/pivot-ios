import Foundation

/// A historical entry is not a live workout. Confirmation records when data
/// was entered, never when each set was supposedly performed.
enum TrainingRetroactiveRecording {
    enum RecordingError: LocalizedError {
        case notADraft, invalidTimes, invalidSets

        var errorDescription: String? {
            switch self {
            case .notADraft: return "Usa una nuova registrazione, senza modificare una sessione esistente."
            case .invalidTimes: return "Inserisci gli orari reali: la fine deve essere dopo l’inizio e non nel futuro."
            case .invalidSets: return "Seleziona almeno una serie realmente svolta e completa i suoi risultati."
            }
        }
    }

    /// Adding a missing result to a closed workout never reopens it,
    /// creates a timer, or changes the evidence from other completed sets.
    @discardableResult
    static func completeMissingSet(in session: inout TrainingSession, exerciseIndex: Int, setIndex: Int,
                                   recordedAt: Date = Date()) -> Bool {
        guard let end = session.end, end >= session.start, end <= recordedAt,
              recordedAt.timeIntervalSinceReferenceDate.isFinite,
              session.exercises.indices.contains(exerciseIndex),
              session.exercises[exerciseIndex].sets.indices.contains(setIndex)
        else { return false }
        let log = session.exercises[exerciseIndex]
        var set = log.sets[setIndex]
        guard !set.isResolved, log.skipped != true, set.canComplete(log.exercise),
              TrainingRound.containing(set, in: log) == nil
        else { return false }
        set.done = true
        set.completedAt = nil
        set.actualRestSeconds = nil
        set.appliedRestSeconds = nil
        set.effortTiming = nil
        set.recordedLate = nil
        set.retroactiveRecordedAt = recordedAt
        session.exercises[exerciseIndex].sets[setIndex] = set
        session.updatedAt = recordedAt
        return true
    }

    static func completed(_ draft: TrainingSession, performedFrom: Date, performedTo: Date,
                          performedSetIDs: Set<UUID>, recordedAt: Date = Date()) throws -> TrainingSession {
        guard draft.end == nil, draft.rest == nil, draft.effortWindow == nil,
              draft.interruptions?.isEmpty != false, draft.retroactiveRecordedAt == nil,
              draft.exercises.allSatisfy({ log in log.sets.allSatisfy { !$0.done && $0.completedAt == nil } })
        else { throw RecordingError.notADraft }
        guard [performedFrom, performedTo, recordedAt].allSatisfy({ $0.timeIntervalSinceReferenceDate.isFinite }),
              performedFrom < performedTo, performedTo <= recordedAt
        else { throw RecordingError.invalidTimes }
        guard !performedSetIDs.isEmpty else { throw RecordingError.invalidSets }

        var output = draft
        var processed = Set<UUID>()
        for ei in output.exercises.indices {
            let exercise = output.exercises[ei].exercise
            let exerciseSkipped = output.exercises[ei].skipped == true
            for si in output.exercises[ei].sets.indices {
                var set = output.exercises[ei].sets[si]
                set.actualRestSeconds = nil
                set.appliedRestSeconds = nil
                set.effortTiming = nil
                set.recordedLate = nil
                if performedSetIDs.contains(set.id) {
                    guard !exerciseSkipped, set.canComplete(exercise), processed.insert(set.id).inserted
                    else { throw RecordingError.invalidSets }
                    set.done = true
                    set.retroactiveRecordedAt = recordedAt
                }
                output.exercises[ei].sets[si] = set
            }
        }
        guard processed == performedSetIDs else { throw RecordingError.invalidSets }
        output.start = performedFrom
        output.end = performedTo
        output.updatedAt = recordedAt
        output.retroactiveRecordedAt = recordedAt
        output.durationExcluded = true
        output.durationPrediction = nil
        return output
    }
}
