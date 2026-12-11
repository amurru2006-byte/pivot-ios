import Foundation

/// A correction to the exercise attribution of one performed set, not a program edit.
/// The transferred record retains its UUID. A prescribed source slot is left
/// available for a real result, with a different UUID and no copied actuals.
enum TrainingSetReassignment {
    struct Record: Codable, Equatable {
        let originExerciseID: String
        let lastSourceExerciseID: String
        let originalPrescriptionID: UUID?
        let correctedAt: Date
        let confirmedSide: TrainingExecutionSide?
        let correctionCount: Int

        var isValid: Bool {
            !originExerciseID.isEmpty && originExerciseID.count <= 500
                && !lastSourceExerciseID.isEmpty && lastSourceExerciseID.count <= 500
                && correctedAt.timeIntervalSinceReferenceDate.isFinite && (1...100).contains(correctionCount)
        }
    }

    enum Destination {
        case existing(String)
        case add(TrainingExercise)
    }

    struct SideEntry {
        var leftLoadKg: Double? = nil
        var leftReps: Int? = nil
        var rightLoadKg: Double? = nil
        var rightReps: Int? = nil
        var leftSeconds: Int? = nil
        var rightSeconds: Int? = nil
    }

    enum CorrectionError: LocalizedError {
        case stale, missingSource, destination, incompatibleUnits, liveRound, runningTimer, attempt, invalidEntry, capacity, missingSession

        var errorDescription: String? {
            switch self {
            case .stale: return "L’allenamento è cambiato. Apri una nuova anteprima."
            case .missingSource: return "La serie non è più disponibile come prestazione registrata."
            case .destination: return "Scegli un altro esercizio non saltato."
            case .incompatibleUnits: return "I risultati registrati non sono compatibili con le unità dell’esercizio scelto."
            case .liveRound: return "Completa l’allenamento prima di spostare un componente del round."
            case .runningTimer: return "Concludi il recupero legato a questa serie prima di spostarla."
            case .attempt: return "Questa serie è un tentativo strutturato. Il suo esito va corretto senza separarlo dalla sequenza."
            case .invalidEntry: return "Controlla i valori inseriti per lato. I risultati già registrati non possono essere sovrascritti qui."
            case .capacity: return "La sessione o l’esercizio ha raggiunto il limite di serie."
            case .missingSession: return "L’allenamento non è più disponibile."
            }
        }
    }

    struct Preview {
        let sourceName: String
        let destinationName: String
        let resultLabel: String
        let setID: UUID
        let destinationID: String
        let sourcePlaceholderID: UUID?
        let preservedPrescribedSlot: Bool
        let sidesStillUnknown: Bool
        fileprivate let expected: TrainingSession
        fileprivate let proposed: TrainingSession
    }

    static func preview(in session: TrainingSession, sourceID: String, setID: UUID,
                        destination: Destination, sides: SideEntry? = nil, now: Date = Date()) throws -> Preview {
        guard now.timeIntervalSinceReferenceDate.isFinite, now >= session.start,
              session.end.map({ $0 <= now }) ?? true, session.wasAbandoned != true,
              let sourceIndex = session.exercises.firstIndex(where: { $0.id == sourceID }),
              let setIndex = session.exercises[sourceIndex].sets.firstIndex(where: { $0.id == setID }),
              session.exercises.flatMap(\.sets).filter({ $0.id == setID }).count == 1
        else { throw CorrectionError.missingSource }

        let source = session.exercises[sourceIndex]
        let original = source.sets[setIndex]
        guard original.done, original.skipped != true, source.skipped != true else { throw CorrectionError.missingSource }
        if original.attemptOutcome != nil || original.prescription?.attemptRole != nil || original.resolvedKind == .testAttempt {
            throw CorrectionError.attempt
        }
        let sourceRound = TrainingSequence.members(of: original, in: source)
        if session.end == nil && (sourceRound.count > 1 || original.prescription?.sequenceGroupID != nil) {
            throw CorrectionError.liveRound
        }
        if session.end == nil && (session.rest?.setID == setID || session.rest?.exerciseID == sourceID) {
            throw CorrectionError.runningTimer
        }

        var revised = session
        let destinationIndex: Int
        switch destination {
        case .existing(let id):
            guard id != sourceID, let found = revised.exercises.firstIndex(where: { $0.id == id }),
                  revised.exercises[found].skipped != true else { throw CorrectionError.destination }
            destinationIndex = found
        case .add(var exercise):
            guard exercise.id != sourceID, !revised.exercises.contains(where: { $0.id == exercise.id }),
                  exercise.isValid else { throw CorrectionError.destination }
            guard revised.exercises.count < 40 else { throw CorrectionError.capacity }
            // The correction creates an occurrence in this workout, not a
            // prescription in the plan or a synthetic set in the diary.
            if exercise.usesDuration { exercise.isometric = true }
            exercise.prescribedSets = nil
            exercise.sets = 1
            guard exercise.isValid else { throw CorrectionError.destination }
            destinationIndex = revised.exercises.count
            revised.exercises.append(.init(exercise: exercise, sets: []))
        }

        let target = revised.exercises[destinationIndex]
        guard target.sets.count < 60 else { throw CorrectionError.capacity }
        guard source.exercise.usesDuration == target.exercise.usesDuration else { throw CorrectionError.incompatibleUnits }

        var moved = original
        let usedNumbers = Set(target.sets.map(\.number))
        let next = (usedNumbers.max() ?? 0) + 1
        moved.number = next <= 60 ? next : ((1...60).first { !usedNumbers.contains($0) } ?? 60)
        moved.isAdditional = true
        // Structural identifiers stay with the original prescription, not
        // with the observed performance in another movement.
        moved.prescription = nil
        moved.prescribedLoadKg = nil
        moved.supersetGroup = nil
        moved.loadFraction = nil
        moved.restSeconds = nil
        moved.actualSide = nil
        let prior = original.reassignment
        let explicitlyKnown = prior?.confirmedSide ?? original.actualSide
        let recordedSide = try apply(sides, to: &moved, exercise: target.exercise, previouslyKnown: explicitlyKnown)
        guard (prior?.correctionCount ?? 0) < 100 else { throw CorrectionError.capacity }
        moved.reassignment = .init(originExerciseID: prior?.originExerciseID ?? sourceID, lastSourceExerciseID: sourceID,
                                   originalPrescriptionID: prior?.originalPrescriptionID ?? original.prescription?.id,
                                   correctedAt: now, confirmedSide: recordedSide, correctionCount: (prior?.correctionCount ?? 0) + 1)
        guard moved.reassignment?.isValid == true, moved.canComplete(target.exercise) else { throw CorrectionError.invalidEntry }

        let keepSlot = original.prescription != nil || original.isAdditional != true || source.sets.count == 1
        var placeholder: UUID?
        if keepSlot {
            var empty = TrainingSet(number: original.number, kind: original.kind, supersetGroup: original.supersetGroup,
                                    loadFraction: original.loadFraction, restSeconds: original.restSeconds,
                                    isAdditional: original.isAdditional, prescription: original.prescription,
                                    prescribedLoadKg: original.prescribedLoadKg)
            empty.reassignedResultID = moved.id
            placeholder = empty.id
            revised.exercises[sourceIndex].sets[setIndex] = empty
        } else {
            revised.exercises[sourceIndex].sets.remove(at: setIndex)
            revised.exercises[sourceIndex].sets = TrainingSetTemplate.renumbered(revised.exercises[sourceIndex].sets)
        }
        revised.exercises[destinationIndex].sets.append(moved)

        // Preserve the observations as recorded. Their attribution to a
        // movement/round and neighboring intervals is no longer reliable.
        // Leave unrelated logs and the original saved forecast untouched.
        let precedingCompletion = moved.effortTiming?.interval?.previousConfirmation
        for ei in revised.exercises.indices {
            for si in revised.exercises[ei].sets.indices {
                guard let sample = revised.exercises[ei].sets[si].effortTiming else { continue }
                if ei == sourceIndex || ei == destinationIndex ||
                    (original.completedAt != nil && sample.interval?.previousConfirmation == original.completedAt) ||
                    (precedingCompletion != nil && revised.exercises[ei].sets[si].completedAt == precedingCompletion) {
                    revised.exercises[ei].sets[si].effortTiming = excluding(sample)
                }
            }
        }
        if let oldWindow = revised.effortWindow {
            if oldWindow.targetSetID == setID { revised.effortWindow = nil }
            else { revised.effortWindow?.eligibleForLearning = false }
        }
        if revised.end != nil, revised.rest?.setID == setID { revised.rest = nil }
        revised.updatedAt = now
        // Reject out-of-range manual fields before showing a confirmable preview.
        do { try TrainingLibrary(sessions: [revised]).validate() }
        catch { throw CorrectionError.invalidEntry }

        let haveSides = target.exercise.usesDuration
            ? (moved.leftSeconds != nil || moved.rightSeconds != nil)
            : (moved.leftReps != nil || moved.rightReps != nil)
        return .init(sourceName: source.exercise.name, destinationName: target.exercise.name,
                     resultLabel: TrainingReports.performance(moved, exercise: target.exercise), setID: moved.id,
                     destinationID: target.id, sourcePlaceholderID: placeholder, preservedPrescribedSlot: keepSlot,
                     sidesStillUnknown: target.exercise.separateSides == true && !haveSides && recordedSide == nil,
                     expected: session, proposed: revised)
    }

    /// One compare-and-swap against the persisted session, including history.
    /// No calendar write, new timer, result duplication or program mutation.
    static func applying(_ preview: Preview, confirmed: Bool, to data: AppData) throws -> AppData {
        guard confirmed else { return data }
        guard var library = data.training, let index = library.sessions.firstIndex(where: { $0.id == preview.expected.id })
        else { throw CorrectionError.missingSession }
        guard library.sessions[index] == preview.expected else { throw CorrectionError.stale }
        library.sessions[index] = preview.proposed
        // A visible live PR may already refer to the wrong movement. Reconcile
        // existing achievements without manufacturing a new celebration.
        library.achievements = TrainingRecords.reconciled(library: library, profile: data.strengthProfile, now: preview.proposed.updatedAt)
        try library.validate()
        var copy = data
        copy.training = library
        copy.updatedAt = max(data.updatedAt, preview.proposed.updatedAt)
        return copy
    }

    private static func applyingValue<T: Equatable>(_ newValue: T?, over field: inout T?) throws {
        guard let newValue else { return }
        guard field == nil || field == newValue else { throw CorrectionError.invalidEntry }
        field = newValue
    }

    private static func apply(_ entry: SideEntry?, to set: inout TrainingSet, exercise: TrainingExercise,
                              previouslyKnown: TrainingExecutionSide?) throws -> TrainingExecutionSide? {
        let sourceHasRepSides = set.leftReps != nil || set.rightReps != nil || set.leftLoadKg != nil || set.rightLoadKg != nil
        let sourceHasTimeSides = set.leftSeconds != nil || set.rightSeconds != nil
        guard exercise.separateSides == true else {
            guard entry == nil, !sourceHasRepSides, !sourceHasTimeSides,
                  previouslyKnown != .left && previouslyKnown != .right else { throw CorrectionError.incompatibleUnits }
            return previouslyKnown
        }
        if let entry {
            if exercise.usesDuration {
                guard [entry.leftLoadKg, entry.rightLoadKg].allSatisfy({ $0 == nil }),
                      [entry.leftReps, entry.rightReps].allSatisfy({ $0 == nil }) else { throw CorrectionError.invalidEntry }
                try applyingValue(entry.leftSeconds, over: &set.leftSeconds)
                try applyingValue(entry.rightSeconds, over: &set.rightSeconds)
            } else {
                guard entry.leftSeconds == nil && entry.rightSeconds == nil,
                      (entry.leftLoadKg == nil) == (entry.leftReps == nil),
                      (entry.rightLoadKg == nil) == (entry.rightReps == nil) else { throw CorrectionError.invalidEntry }
                try applyingValue(entry.leftLoadKg, over: &set.leftLoadKg)
                try applyingValue(entry.leftReps, over: &set.leftReps)
                try applyingValue(entry.rightLoadKg, over: &set.rightLoadKg)
                try applyingValue(entry.rightReps, over: &set.rightReps)
            }
        }
        let left = exercise.usesDuration ? set.leftSeconds != nil : set.leftLoadKg != nil || set.leftReps != nil
        let right = exercise.usesDuration ? set.rightSeconds != nil : set.rightLoadKg != nil || set.rightReps != nil
        if previouslyKnown == .left, right { throw CorrectionError.invalidEntry }
        if previouslyKnown == .right, left { throw CorrectionError.invalidEntry }
        if left && right { return .both }
        if left { return .left }
        if right { return .right }
        return previouslyKnown
    }

    private static func excluding(_ sample: TrainingEffortSample) -> TrainingEffortSample {
        var sample = sample
        sample.eligibleForLearning = false
        sample.interval?.excludedBySetReassignment = true
        return sample
    }
}
