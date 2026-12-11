import Foundation

enum TrainingExecutionSide: String, Codable, CaseIterable { case left, right, both }

/// A view over existing sequenceGroupID/roundNumber/parent relationships, not a
/// second representation of the prescription. Components keep their own IDs.
struct TrainingRound: Identifiable {
    let groupID: UUID
    let number: Int
    let components: [TrainingSet]
    var id: String { groupID.uuidString + ":" + String(number) }
    var heavySets: [TrainingSet] { components.filter { $0.resolvedKind != .dropSet } }
    var slowDropSets: [TrainingSet] { components.filter { $0.resolvedKind == .dropSet } }
    var completed: Bool { components.allSatisfy(\.done) }
    static func prescriptions(number: Int, unilateral: Bool) -> [TrainingSetPrescription] {
        let group = UUID()
        let sides: [TrainingSide?] = unilateral ? [.right, .left] : [nil]
        let heavy = sides.enumerated().map { index, side in
            TrainingSetPrescription(targetReps: 10, targetRIR: 1, restSeconds: 150, failureRestSeconds: 150,
                sequenceGroupID: group, roundNumber: number, sequenceOrder: index + 1, side: side)
        }
        let drop = sides.reversed().enumerated().map { index, side in
            TrainingSetPrescription(kind: .dropSet, targetReps: 10, targetRepMax: 15, targetRIR: 0, targetRIRMax: 1,
                restSeconds: 150, failureRestSeconds: 150,
                tempo: .init(eccentricSeconds: 3, pauseBottomSeconds: nil, concentricSeconds: nil, pauseTopSeconds: nil),
                dropSetParentSetID: heavy.first(where: { $0.side == side })!.id,
                sequenceGroupID: group, roundNumber: number, sequenceOrder: heavy.count + index + 1,
                loadChangeBefore: index == 0, side: side)
        }
        return heavy + drop
    }
    static func containing(_ set: TrainingSet, in log: TrainingExerciseLog) -> Self? {
        guard let group = set.prescription?.sequenceGroupID, let number = set.prescription?.roundNumber else { return nil }
        let rows = TrainingSequence.members(of: set, in: log).sorted { ($0.prescription?.sequenceOrder ?? 0) < ($1.prescription?.sequenceOrder ?? 0) }
        guard rows.contains(where: { $0.resolvedKind == .dropSet }), rows.contains(where: { $0.resolvedKind != .dropSet }) else { return nil }
        return .init(groupID: group, number: number, components: rows)
    }
    @discardableResult
    static func complete(in session: inout TrainingSession, exerciseIndex: Int, setID: UUID,
                         now: Date = Date(), library: TrainingLibrary? = nil) -> TrainingCompletion.Outcome {
        guard !session.isSuspended, session.exercises.indices.contains(exerciseIndex), session.end == nil else { return .invalid }
        let log = session.exercises[exerciseIndex]
        guard log.skipped != true, let set = log.sets.first(where: { $0.id == setID }),
              let round = containing(set, in: log), !round.components.isEmpty else { return .invalid }
        var copy = session
        if round.components.allSatisfy(\.isResolved) {
            for i in copy.exercises[exerciseIndex].sets.indices where round.components.contains(where: { $0.id == copy.exercises[exerciseIndex].sets[i].id }) {
                copy.exercises[exerciseIndex].sets[i].done = false
                copy.exercises[exerciseIndex].sets[i].skipped = nil
                copy.exercises[exerciseIndex].sets[i].completedAt = nil
                copy.exercises[exerciseIndex].sets[i].effortTiming = nil
                copy.exercises[exerciseIndex].sets[i].appliedRestSeconds = nil
            }
            if round.components.contains(where: { $0.id == copy.rest?.setID }) { copy.rest = nil }
            copy.effortWindow = nil; session = copy; return .reopened
        }
        guard round.components.allSatisfy({ $0.done || ($0.skipped != true && $0.canComplete(log.exercise)) }) else { return .invalid }
        TrainingCompletion.finishRest(in: &copy, now: now)
        let sample = round.components.last.flatMap { TrainingEffortTiming.completed(setID: $0.id, session: session, now: now) }
        for i in copy.exercises[exerciseIndex].sets.indices {
            guard round.components.contains(where: { $0.id == copy.exercises[exerciseIndex].sets[i].id }), !copy.exercises[exerciseIndex].sets[i].done else { continue }
            copy.exercises[exerciseIndex].sets[i].done = true
            copy.exercises[exerciseIndex].sets[i].completedAt = now
            copy.exercises[exerciseIndex].sets[i].skipped = nil
            if copy.exercises[exerciseIndex].sets[i].id == round.components.last?.id { copy.exercises[exerciseIndex].sets[i].effortTiming = sample }
        }
        let seconds = TrainingRecovery.roundSeconds(round.components, exercise: log.exercise)
        for i in copy.exercises[exerciseIndex].sets.indices where round.components.contains(where: { $0.id == copy.exercises[exerciseIndex].sets[i].id }) {
            copy.exercises[exerciseIndex].sets[i].appliedRestSeconds = copy.exercises[exerciseIndex].sets[i].id == round.components.last?.id ? seconds : 0
        }
        copy.rest = seconds > 0 ? .init(exerciseID: log.id, setID: round.components.last!.id, seconds: seconds, now: now) : nil
        TrainingEffortTiming.prepare(in: &copy, library: library, now: now, previousOccurrenceID: log.exercise.id)
        session = copy; return .performed
    }
}

enum TrainingSessionAdjustments {
    static func addWorking(in log: inout TrainingExerciseLog, maxes: [String: Double], increment: Double) throws {
        guard log.sets.count < 60 else { throw TrainingError.invalidPlan }
        let previous = log.sets.last { $0.resolvedKind != .warmup && $0.prescription?.sequenceGroupID == nil }
        var template = previous?.prescription ?? log.exercise.prescribedSets?.first { $0.kind == .working }
        if template?.kind == .testAttempt || template?.kind == .dropSet { template = nil }
        if var target = template {
            target.id = UUID()
            target.kind = .working
            target.sequenceGroupID = nil; target.roundNumber = nil; target.sequenceOrder = nil
            target.side = nil; target.loadChangeBefore = nil; target.dropSetParentSetID = nil
            log.sets.append(draft(target, exercise: log.exercise, maxes: maxes, increment: increment))
        } else {
            var set = TrainingSet(number: 1, kind: .working, restSeconds: previous?.restSeconds, isAdditional: true)
            if log.exercise.usesDuration {
                set.externalLoadKg = previous?.externalLoadKg ?? previous?.kg
                set.durationSeconds = previous?.durationSeconds
                set.leftSeconds = previous?.leftSeconds; set.rightSeconds = previous?.rightSeconds
            } else if log.exercise.separateSides == true {
                set.leftLoadKg = previous?.leftLoadKg; set.rightLoadKg = previous?.rightLoadKg
                set.leftReps = previous?.leftReps; set.rightReps = previous?.rightReps
            } else {
                set.kg = previous?.kg; set.reps = previous?.reps
            }
            log.sets.append(set)
        }
        log.sets = TrainingSetTemplate.renumbered(log.sets)
    }

    static func addRound(in log: inout TrainingExerciseLog, maxes: [String: Double], increment: Double) throws {
        let originalLog = log
        guard let source = originalLog.sets.lazy.filter({ $0.isAdditional != true })
            .compactMap({ TrainingRound.containing($0, in: originalLog) }).first else {
            throw TrainingError.invalidPlan
        }
        let rows = source.components.filter { $0.isAdditional != true }.compactMap(\.prescription)
        guard rows.contains(where: { $0.kind == .dropSet }), log.sets.count + rows.count <= 60 else { throw TrainingError.invalidPlan }
        let number = (log.sets.compactMap { $0.prescription?.roundNumber }.max() ?? 0) + 1
        guard number <= 30 else { throw TrainingError.invalidPlan }
        guard Set(rows.map(\.id)).count == rows.count else { throw TrainingError.invalidPlan }
        let group = UUID(), ids = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, UUID()) })
        let candidates = rows.enumerated().map { index, old -> TrainingSet in
            var target = old
            target.id = ids[old.id]!
            target.dropSetParentSetID = old.dropSetParentSetID.flatMap { ids[$0] }
            target.sequenceGroupID = group; target.roundNumber = number; target.sequenceOrder = index + 1
            return draft(target, exercise: log.exercise, maxes: maxes, increment: increment)
        }
        var updated = log
        updated.sets = TrainingSetTemplate.renumbered(log.sets + candidates)
        guard valid(updated, maxes: maxes) else { throw TrainingError.invalidPlan }
        log = updated
    }

    private static func draft(_ target: TrainingSetPrescription, exercise: TrainingExercise, maxes: [String: Double], increment: Double) -> TrainingSet {
        let load = TrainingLoad.resolve(target, exercise: exercise, maxes: maxes, increment: increment)
        var set = TrainingSet(number: 1, kind: target.kind, restSeconds: target.restSeconds, isAdditional: true, prescription: target)
        set.prescribedLoadKg = load
        if exercise.usesDuration {
            if exercise.weightedHold == true { set.externalLoadKg = load }
            if exercise.separateSides == true {
                set.leftSeconds = target.targetDurationSeconds; set.rightSeconds = target.targetDurationSeconds
            } else { set.durationSeconds = target.targetDurationSeconds }
        } else if exercise.separateSides == true {
            if target.side != .right { set.leftLoadKg = load; set.leftReps = target.targetReps }
            if target.side != .left { set.rightLoadKg = load; set.rightReps = target.targetReps }
        } else {
            set.kg = load; set.reps = target.targetReps
        }
        return set
    }

    static func canRemove(at index: Int, in log: TrainingExerciseLog) -> Bool {
        var copy = log
        do { try remove(at: index, in: &copy); return true } catch { return false }
    }
    static func remove(at index: Int, in log: inout TrainingExerciseLog) throws {
        guard log.sets.indices.contains(index), !log.sets[index].isResolved, log.sets.count > 1 else { throw TrainingError.invalidPlan }
        let set = log.sets[index]
        if let round = TrainingRound.containing(set, in: log) {
            guard set.resolvedKind == .dropSet, round.slowDropSets.count > 1,
                  !round.components.contains(where: \.isResolved) else { throw TrainingError.invalidPlan }
        }
        if let p = set.prescription, set.isAdditional != true {
            guard [.warmup, .dropSet].contains(p.kind) else { throw TrainingError.invalidPlan }
            log.omittedPrescriptionIDs = (log.omittedPrescriptionIDs ?? []) + [p.id]
        } else { guard TrainingSetTemplate.canRemove(log.sets, at: index, prescribedWorkingSets: log.exercise.sets) else { throw TrainingError.invalidPlan } }
        log.sets.remove(at: index); log.sets = TrainingSetTemplate.renumbered(log.sets)
    }
    static func addDrop(to setID: UUID, side: TrainingSide?, in log: inout TrainingExerciseLog) throws {
        guard log.sets.count < 60, let set = log.sets.first(where: { $0.id == setID }),
              let round = TrainingRound.containing(set, in: log), !round.components.contains(where: \.isResolved),
              let parent = round.heavySets.first(where: { $0.prescription?.side == side }),
              let parentID = parent.prescription?.id else { throw TrainingError.invalidPlan }
        var p = TrainingSetPrescription(kind: .dropSet, tempo: .init(eccentricSeconds: 3, pauseBottomSeconds: nil, concentricSeconds: nil, pauseTopSeconds: nil), dropSetParentSetID: parentID,
            sequenceGroupID: round.groupID, roundNumber: round.number,
            sequenceOrder: (round.components.compactMap { $0.prescription?.sequenceOrder }.max() ?? 0) + 1, side: side)
        // Actual additions have no invented target reps/kg. The immutable
        // original day still describes exactly what was prescribed.
        p.restSeconds = round.components.last?.prescription?.restSeconds
        let actual = TrainingSet(number: 1, kind: .dropSet, isAdditional: true, prescription: p)
        let insertion = (log.sets.lastIndex { $0.prescription?.sequenceGroupID == round.groupID && $0.prescription?.roundNumber == round.number } ?? log.sets.count - 1) + 1
        log.sets.insert(actual, at: insertion); log.sets = TrainingSetTemplate.renumbered(log.sets)
    }
    static func valid(_ log: TrainingExerciseLog, maxes: [String: Double]) -> Bool {
        guard let original = log.exercise.prescribedSets else { return log.omittedPrescriptionIDs == nil }
        guard TrainingPrescriptionValidation.sets(original, exercise: log.exercise, maxes: maxes) else { return false }
        let omitted = log.omittedPrescriptionIDs ?? []
        guard Set(omitted).count == omitted.count, omitted.allSatisfy({ id in original.contains { $0.id == id && [.warmup, .dropSet].contains($0.kind) } }) else { return false }
        let actual = log.sets.filter { $0.isAdditional != true }.compactMap(\.prescription)
        guard actual == original.filter({ !omitted.contains($0.id) }) else { return false }
        let rows = log.sets.compactMap(\.prescription)
        guard Set(rows.map(\.id)).count == rows.count else { return false }
        for set in log.sets where set.isAdditional == true && set.prescription != nil {
            let p = set.prescription!
            guard !original.contains(where: { $0.id == p.id }), p.isValid else { return false }
            var template = log.exercise
            if p.sequenceGroupID == nil {
                template.sets = 1
                guard p.kind == .working, p.side == nil,
                      TrainingPrescriptionValidation.sets([p], exercise: template, maxes: maxes) else { return false }
            } else {
                let members = TrainingSequence.members(of: set, in: log)
                let belongsToOriginal = original.contains { $0.sequenceGroupID == p.sequenceGroupID && $0.roundNumber == p.roundNumber }
                if belongsToOriginal || p.kind == .dropSet && p.targetLoadKg == nil && p.targetReps == nil {
                    // Individual drop component still follows the original parent rule.
                    guard p.kind == .dropSet, p.targetLoadKg == nil, p.targetPercentOfTrainingMax == nil,
                          members.contains(where: { member in
                              let parent = member.prescription
                              return parent?.id == p.dropSetParentSetID && parent?.side == p.side
                                  && ![TrainingSetKind.warmup, .dropSet, .testAttempt].contains(member.resolvedKind)
                          }) else { return false }
                } else {
                    let additionalRound = members.compactMap(\.prescription)
                    template.sets = additionalRound.count
                    guard members.allSatisfy({ $0.isAdditional == true }),
                          additionalRound.contains(where: { $0.kind == .dropSet }),
                          TrainingPrescriptionValidation.sets(additionalRound, exercise: template, maxes: maxes) else { return false }
                }
            }
        }
        for set in log.sets where set.prescription?.sequenceGroupID != nil {
            let members = TrainingSequence.members(of: set, in: log)
            guard Set(members.compactMap { $0.prescription?.sequenceOrder }).count == members.count else { return false }
            if set.resolvedKind == .dropSet {
                guard members.contains(where: { $0.prescription?.id == set.prescription?.dropSetParentSetID }) else { return false }
            }
            let originallyHadDrop = original.contains { p in p.kind == .dropSet && p.sequenceGroupID == set.prescription?.sequenceGroupID && p.roundNumber == set.prescription?.roundNumber }
            if originallyHadDrop, !members.contains(where: { $0.resolvedKind == .dropSet }) { return false }
        }
        return true
    }
}
