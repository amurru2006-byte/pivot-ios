import Foundation

enum TrainingSide: String, Codable, CaseIterable { case left, right }
enum TrainingAttemptRole: String, Codable, CaseIterable { case opener, secondAttempt, thirdAttempt }
enum TrainingAttemptOutcome: String, Codable, CaseIterable { case success, failed, notAttempted }

struct TrainingTempo: Codable, Equatable {
    var eccentricSeconds: Double?
    var pauseBottomSeconds: Double?
    var concentricSeconds: Double?
    var pauseTopSeconds: Double?
    // Missing seconds remain unknown. X is an explicit prescription, never inferred from omission.
    var concentricExplosive: Bool? = nil
    var isValid: Bool {
        !(concentricExplosive == true && concentricSeconds != nil)
            && [eccentricSeconds, pauseBottomSeconds, concentricSeconds, pauseTopSeconds].allSatisfy { $0.map { $0.isFinite && (0...60).contains($0) } ?? true }
    }
    var label: String {
        [eccentricSeconds.map { $0.formatted() } ?? "—", pauseBottomSeconds.map { $0.formatted() } ?? "—",
         concentricSeconds.map { $0.formatted() } ?? (concentricExplosive == true ? "X" : "—"), pauseTopSeconds.map { $0.formatted() } ?? "—"].joined(separator: "-")
    }
}

struct TrainingProgressionRule: Codable, Equatable {
    enum Kind: String, Codable { case doubleProgression }
    var kind: Kind = .doubleProgression
    var repMin: Int
    var repMax: Int
    var targetRIR: Double
    var targetRIRMax: Double?
    var loadIncrement: Double
    var isValid: Bool {
        (1...100).contains(repMin) && (repMin...100).contains(repMax)
            && TrainingPrescriptionValidation.effort(rpe: nil, rir: targetRIR)
            && (targetRIRMax.map { $0.isFinite && (targetRIR...10).contains($0) } ?? true)
            && loadIncrement.isFinite && (0.1...100).contains(loadIncrement)
    }
    /// Missing ratings are unknown, not proof of hitting the prescribed RIR.
    func requiresEffortConfirmation(for log: TrainingExerciseLog) -> Bool {
        let kinds: [TrainingSetKind] = [.working, .backoff, .superset]
        let required = log.sets.filter { $0.isAdditional != true && kinds.contains($0.resolvedKind) }
        guard isValid, !log.exercise.usesDuration, log.skipped != true, !required.isEmpty,
              required.count == (log.exercise.prescribedSets?.filter { kinds.contains($0.kind) }.count ?? log.exercise.sets)
        else { return false }
        let range = targetRIR...(targetRIRMax ?? targetRIR)
        return required.contains { $0.actualRIR == nil }
            && required.allSatisfy { set in
                guard set.done, set.skipped != true, !set.reachesFailure,
                      set.actualRIR.map(range.contains) ?? true else { return false }
                if log.exercise.separateSides == true {
                    if set.performedSide == .left { return (set.leftReps ?? 0) >= repMax }
                    if set.performedSide == .right { return (set.rightReps ?? 0) >= repMax }
                    return (set.leftReps ?? 0) >= repMax && (set.rightReps ?? 0) >= repMax
                }
                return (set.reps ?? 0) >= repMax
            }
    }
    func suggestion(for log: TrainingExerciseLog) -> String? {
        let required = log.sets.filter { $0.isAdditional != true && [.working, .backoff, .superset].contains($0.resolvedKind) }
        guard isValid, log.skipped != true, !required.isEmpty,
              required.count == (log.exercise.prescribedSets?.filter { [.working, .backoff, .superset].contains($0.kind) }.count ?? log.exercise.sets),
              required.allSatisfy({ set in
                  guard set.done, set.skipped != true, let rir = set.actualRIR,
                        (targetRIR...(targetRIRMax ?? targetRIR)).contains(rir) else { return false }
                  if log.exercise.separateSides == true {
                      if set.performedSide == .left { return (set.leftReps ?? 0) >= repMax }
                      if set.performedSide == .right { return (set.rightReps ?? 0) >= repMax }
                      return (set.leftReps ?? 0) >= repMax && (set.rightReps ?? 0) >= repMax
                  }
                  return (set.reps ?? 0) >= repMax
              }) else { return nil }
        return "Range completato in tutte le serie mantenendo il RIR target: puoi valutare +\(loadIncrement.formatted()) kg. Nessuna modifica automatica."
    }
}

struct TrainingSetPrescription: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var kind: TrainingSetKind = .working
    var targetReps: Int? = nil
    var targetRepMax: Int? = nil
    var targetDurationSeconds: Int? = nil
    var targetLoadKg: Double? = nil
    // Percent units, e.g. 75 = 75%, never a fraction.
    var targetPercentOfTrainingMax: Double? = nil
    var trainingMaxKey: String? = nil
    var targetRPE: Double? = nil
    // Only an explicitly declared repetitions-based scale can become RIR.
    var rpeScale: TrainingRPEScale? = nil
    var targetRIR: Double? = nil
    var targetRPEMax: Double? = nil
    var targetRIRMax: Double? = nil
    var restSeconds: Int? = nil
    var failureRestSeconds: Int? = nil
    var note: String? = nil
    var tempo: TrainingTempo? = nil
    var movementPauseSeconds: Double? = nil
    var movementPausePosition: String? = nil
    var dropSetParentSetID: UUID? = nil
    var sequenceGroupID: UUID? = nil
    var roundNumber: Int? = nil
    var sequenceOrder: Int? = nil
    var loadChangeBefore: Bool? = nil
    var side: TrainingSide? = nil
    var attemptRole: TrainingAttemptRole? = nil

    var isValid: Bool {
        (targetLoadKg == nil || targetPercentOfTrainingMax == nil)
            && (targetLoadKg.map { $0.isFinite && (0...2000).contains($0) } ?? true)
            && (targetPercentOfTrainingMax.map { $0.isFinite && (1...150).contains($0) } ?? true)
            && TrainingPrescriptionValidation.effort(rpe: targetRPE, rir: targetRIR)
            && (targetRPEMax.map { high in high.isFinite && targetRPE.map { low in (low...10).contains(high) } == true } ?? true)
            && (targetRIRMax.map { high in high.isFinite && targetRIR.map { low in (low...10).contains(high) } == true } ?? true)
            && (targetReps.map { (1...1000).contains($0) } ?? true)
            && (targetRepMax.map { targetReps != nil && ((targetReps ?? 1)...1000).contains($0) } ?? true)
            && (targetDurationSeconds.map { (1...86400).contains($0) } ?? true)
            && !(targetReps != nil && targetDurationSeconds != nil)
            && (restSeconds.map { (0...3600).contains($0) } ?? true)
            && (failureRestSeconds.map { (0...3600).contains($0) && $0 >= (restSeconds ?? 0) } ?? true)
            && (note?.count ?? 0) <= 2000
            && (tempo?.isValid ?? true)
            && (movementPauseSeconds.map { $0.isFinite && (0...60).contains($0) } ?? true)
            && (movementPausePosition?.count ?? 0) <= 200
            && (trainingMaxKey.map { !$0.isEmpty && $0.count <= 100 } ?? true)
            && (sequenceGroupID == nil ? roundNumber == nil && sequenceOrder == nil :
                (roundNumber.map { (1...30).contains($0) } == true && sequenceOrder.map { (1...60).contains($0) } == true))
            && (kind == .dropSet ? dropSetParentSetID != nil : dropSetParentSetID == nil)
            && ((kind == .testAttempt) == (attemptRole != nil))
            && (kind != .testAttempt || (targetReps == 1 && targetRepMax == nil && targetPercentOfTrainingMax == nil))
    }
}

enum TrainingPrescriptionValidation {
    static func effort(rpe: Double?, rir: Double?) -> Bool {
        !(rpe != nil && rir != nil)
            && (rpe.map { $0.isFinite && (1...10).contains($0) } ?? true)
            && (rir.map { $0.isFinite && (0...10).contains($0) } ?? true)
    }
    static func sets(_ rows: [TrainingSetPrescription], exercise: TrainingExercise, maxes: [String: Double]) -> Bool {
        guard (1...30).contains(rows.count), rows.count == exercise.sets,
              Set(rows.map(\.id)).count == rows.count, rows.allSatisfy(\.isValid) else { return false }
        var groups: [String: [(Int, TrainingSetPrescription)]] = [:]
        for (i, row) in rows.enumerated() {
            if row.targetPercentOfTrainingMax != nil {
                guard let key = row.trainingMaxKey ?? exercise.trainingMaxKey, let tm = maxes[key],
                      tm * (row.targetPercentOfTrainingMax ?? 0) / 100 <= 2000 else { return false }
            }
            if exercise.usesDuration ? row.targetReps != nil || row.side != nil : row.targetDurationSeconds != nil { return false }
            if row.side != nil && exercise.separateSides != true { return false }
            if row.attemptRole != nil && (exercise.usesDuration || exercise.separateSides == true) { return false }
            if let parent = row.dropSetParentSetID {
                guard let pi = rows.firstIndex(where: { $0.id == parent }), pi < i,
                      rows[pi].kind != .dropSet, rows[pi].kind != .warmup, rows[pi].kind != .testAttempt,
                      row.sequenceGroupID != nil, row.sequenceGroupID == rows[pi].sequenceGroupID,
                      row.roundNumber == rows[pi].roundNumber, row.side == rows[pi].side else { return false }
            }
            if let group = row.sequenceGroupID {
                groups["\(group):\(row.roundNumber ?? 0)", default: []].append((i, row))
            }
        }
        for group in groups.values {
            guard group.count >= 2,
                  group.map({ $0.1.sequenceOrder! }) == Array(1...group.count),
                  group.map({ $0.0 }) == Array(group.first!.0...group.last!.0) else { return false }
        }
        let attempts = rows.compactMap(\.attemptRole)
        return attempts.isEmpty || attempts == [.opener, .secondAttempt] || attempts == [.opener, .secondAttempt, .thirdAttempt]
    }
}

struct TrainingWeek: Codable, Identifiable, Equatable {
    var id: String
    var weekNumber: Int
    var name: String
    var phase: TrainingPhase
    var days: [TrainingDay]
    var notes: String? = nil
    // A checkpoint replaces this map only for unstarted future weeks.
    var trainingMaxes: [String: Double]? = nil
}

struct TrainingBlock: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var weekIDs: [String]
}

struct TrainingMaxRevision: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var afterWeekNumber: Int
    var previous: [String: Double]
    var confirmed: [String: Double]
    var changedWeekIDs: [String]
}

struct TrainingProgram: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var formatVersion: Int = 2
    var trainingMaxes: [String: Double]
    var weeks: [TrainingWeek]
    var blocks: [TrainingBlock]? = nil
    var checkpointAfterWeeks: [Int]? = nil
    var trainingMaxRevisions: [TrainingMaxRevision]? = nil
    var currentTrainingMaxes: [String: Double] { trainingMaxRevisions?.last?.confirmed ?? trainingMaxes }
    func maxes(for week: TrainingWeek) -> [String: Double] { week.trainingMaxes ?? trainingMaxes }
    func validate() throws {
        func validMaxes(_ values: [String: Double]) -> Bool {
            values.count <= 100 && values.allSatisfy { !$0.key.isEmpty && $0.key.count <= 100 && $0.value.isFinite && (0.1...2000).contains($0.value) }
        }
        guard formatVersion == 2, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 200,
              (1...52).contains(weeks.count), weeks.map(\.weekNumber) == Array(1...weeks.count),
              Set(weeks.map(\.id)).count == weeks.count, validMaxes(trainingMaxes),
              (checkpointAfterWeeks ?? []).allSatisfy({ (1...weeks.count).contains($0) }),
              (checkpointAfterWeeks ?? []) == (checkpointAfterWeeks ?? []).sorted(),
              Set(checkpointAfterWeeks ?? []).count == (checkpointAfterWeeks ?? []).count else { throw TrainingError.invalidPlan }
        guard weeks.reduce(0, { $0 + $1.days.count }) <= 400,
              weeks.flatMap(\.days).reduce(0, { $0 + $1.exercises.count }) <= 4000,
              weeks.flatMap(\.days).flatMap(\.exercises).reduce(0, { $0 + ($1.prescribedSets?.count ?? 0) }) <= 20000 else { throw TrainingError.invalidPlan }
        var assignedWeeks = Set<String>()
        guard Set((blocks ?? []).map(\.id)).count == (blocks ?? []).count else { throw TrainingError.invalidPlan }
        for block in blocks ?? [] {
            let indices = block.weekIDs.compactMap { id in weeks.firstIndex { $0.id == id } }
            guard !block.id.isEmpty, !block.name.isEmpty, !indices.isEmpty, indices.count == block.weekIDs.count,
                  indices == indices.sorted(), indices == Array(indices.first!...indices.last!),
                  block.weekIDs.allSatisfy({ assignedWeeks.insert($0).inserted }) else { throw TrainingError.invalidPlan }
        }
        var dayIDs = Set<String>(), setIDs = Set<UUID>(), identities: [String: String] = [:]
        for week in weeks {
            let maxes = maxes(for: week)
            guard !week.id.isEmpty, !week.name.isEmpty, (week.notes?.count ?? 0) <= 4000,
                  validMaxes(maxes), Set(maxes.keys) == Set(trainingMaxes.keys) else { throw TrainingError.invalidPlan }
            let payload = projection(week)
            try payload.validate()
            for day in week.days {
                guard dayIDs.insert(day.id).inserted,
                      day.targetDurationMinutes.map({ (1...1440).contains($0) }) ?? true else { throw TrainingError.invalidPlan }
                for exercise in day.exercises {
                    // Repeating an identity is expected; assigning it to a different movement is not.
                    let identity = exercise.catalogID ?? EventCoalescer.normalized(exercise.name)
                    if let known = identities[exercise.canonicalID], known != identity { throw TrainingError.invalidPlan }
                    identities[exercise.canonicalID] = identity
                    guard exercise.progressionRule?.isValid ?? true,
                          exercise.tempo?.isValid ?? true,
                          exercise.movementPauseSeconds.map({ $0.isFinite && (0...60).contains($0) }) ?? true,
                          (exercise.movementPausePosition?.count ?? 0) <= 200,
                          let sets = exercise.prescribedSets,
                          TrainingPrescriptionValidation.sets(sets, exercise: exercise, maxes: maxes),
                          sets.allSatisfy({ setIDs.insert($0.id).inserted }),
                          !sets.contains(where: { $0.kind == .testAttempt }) || week.phase == .test else { throw TrainingError.invalidPlan }
                }
            }
        }
        var preceding = trainingMaxes, lastCheckpoint = 0
        for revision in trainingMaxRevisions ?? [] {
            guard revision.previous == preceding, validMaxes(revision.confirmed),
                  Set(revision.confirmed.keys) == Set(trainingMaxes.keys), revision.date.timeIntervalSinceReferenceDate.isFinite,
                  revision.afterWeekNumber >= lastCheckpoint, (checkpointAfterWeeks ?? []).contains(revision.afterWeekNumber),
                  Set(revision.changedWeekIDs).count == revision.changedWeekIDs.count,
                  revision.changedWeekIDs.allSatisfy({ id in weeks.contains { $0.id == id && $0.weekNumber > revision.afterWeekNumber } }) else { throw TrainingError.invalidPlan }
            preceding = revision.confirmed; lastCheckpoint = revision.afterWeekNumber
        }
    }
    func projection(_ week: TrainingWeek) -> TrainingPlanPayload {
        .init(formatVersion: 1, name: name, days: week.days, phase: week.phase)
    }
    func plan(document: StudyDocument? = nil) throws -> TrainingPlan {
        try validate()
        return TrainingPlan(payload: projection(weeks[0]), document: document, program: self, selectedWeekID: weeks[0].id)
    }
}

enum TrainingProgramEdits {
    static func newOccurrence(of exercise: TrainingExercise) -> TrainingExercise {
        // Reuse movement identity/technique, not another week's set IDs or load prescriptions.
        var copy = exercise
        copy.sets = 1; copy.reps = "—"; copy.prescribedSets = [.init()]; copy.progressionRule = nil
        return copy
    }
    static func revise(planID: UUID, expected: TrainingProgram, program: TrainingProgram,
                       library: inout TrainingLibrary, now: Date = Date()) throws {
        guard let i = library.plans.firstIndex(where: { $0.id == planID }), library.plans[i].program == expected,
              program.id == expected.id, program.trainingMaxes == expected.trainingMaxes,
              program.trainingMaxRevisions == expected.trainingMaxRevisions,
              program.weeks.map(\.id) == expected.weeks.map(\.id),
              zip(program.weeks, expected.weeks).allSatisfy({ new, old in new.trainingMaxes == old.trainingMaxes }) else { throw TrainingError.invalidPlan }
        // A saved session protects only its own day, including an inherited phase.
        // Recheck live sessions here as well as in the editor: a day may have
        // started while an older editor remained open.
        for (new, old) in zip(program.weeks, expected.weeks) {
            let protected = TrainingProgramProtection.dayIDs(planID: planID, week: old, library: library)
            for day in old.days where protected.contains(day.id) {
                guard let replacement = new.days.first(where: { $0.id == day.id }), replacement == day,
                      (replacement.phase ?? new.phase) == (day.phase ?? old.phase) else { throw TrainingError.invalidPlan }
            }
        }
        try program.validate()
        var copy = library
        copy.plans[i].revisions = (copy.plans[i].revisions ?? []) + [
            .init(payload: copy.plans[i].payload, date: now, note: "Modifica programma futuro", program: expected,
                  selectedWeekID: copy.plans[i].selectedWeekID)
        ]
        copy.plans[i].program = program
        if let week = program.weeks.first(where: { $0.id == copy.plans[i].selectedWeekID }) { copy.plans[i].payload = program.projection(week) }
        try copy.validate(); library = copy
    }
    static func selectWeek(planID: UUID, weekID: String, library: inout TrainingLibrary) throws {
        var copy = library
        guard let i = copy.plans.firstIndex(where: { $0.id == planID }),
              let program = copy.plans[i].program,
              let week = program.weeks.first(where: { $0.id == weekID }) else { throw TrainingError.invalidPlan }
        copy.plans[i].selectedWeekID = week.id; copy.plans[i].payload = program.projection(week)
        try copy.validate(); library = copy
    }

    static func updateTrainingMaxes(planID: UUID, expected: TrainingProgram, afterWeek: Int,
                                   values: [String: Double], confirmed: Bool, library: inout TrainingLibrary, now: Date = Date()) throws {
        guard confirmed, let i = library.plans.firstIndex(where: { $0.id == planID }),
              library.plans[i].program == expected, (expected.checkpointAfterWeeks ?? []).contains(afterWeek),
              afterWeek >= (expected.trainingMaxRevisions?.last?.afterWeekNumber ?? 0),
              Set(values.keys) == Set(expected.trainingMaxes.keys),
              values != expected.currentTrainingMaxes else { throw TrainingError.invalidPlan }
        var copy = library, program = expected
        let started = Set(copy.sessions.filter { $0.planID == planID }.compactMap(\.programWeekID))
        var changed: [String] = []
        for wi in program.weeks.indices where program.weeks[wi].weekNumber > afterWeek && !started.contains(program.weeks[wi].id) {
            program.weeks[wi].trainingMaxes = values; changed.append(program.weeks[wi].id)
        }
        guard !changed.isEmpty else { throw TrainingError.invalidPlan }
        program.trainingMaxRevisions = (program.trainingMaxRevisions ?? []) + [
            .init(date: now, afterWeekNumber: afterWeek, previous: expected.currentTrainingMaxes, confirmed: values, changedWeekIDs: changed)
        ]
        try program.validate()
        copy.plans[i].revisions = (copy.plans[i].revisions ?? []) + [
            .init(payload: copy.plans[i].payload, date: now, note: "Training Max confermato dopo W\(afterWeek)",
                  program: expected, selectedWeekID: copy.plans[i].selectedWeekID)
        ]
        copy.plans[i].program = program
        if let week = program.weeks.first(where: { $0.id == copy.plans[i].selectedWeekID }) { copy.plans[i].payload = program.projection(week) }
        try copy.validate(); library = copy
    }
}

enum TrainingLoad {
    static func rounded(_ kg: Double, increment: Double) -> Double? {
        guard kg.isFinite, (0...2000).contains(kg), increment.isFinite, (0.1...100).contains(increment) else { return nil }
        let steps = (kg / increment).rounded(.toNearestOrAwayFromZero)
        return min(steps, (2000 / increment).rounded(.down)) * increment
    }
    static func resolve(_ set: TrainingSetPrescription, exercise: TrainingExercise, maxes: [String: Double], increment: Double) -> Double? {
        if let kg = set.targetLoadKg { return kg }
        guard let percent = set.targetPercentOfTrainingMax, let key = set.trainingMaxKey ?? exercise.trainingMaxKey,
              let tm = maxes[key] else { return nil }
        return rounded(tm * percent / 100, increment: increment)
    }
}

enum TrainingProgramSession {
    static func make(plan: TrainingPlan, day: TrainingDay, eventID: String?, increment: Double, now: Date) -> TrainingSession? {
        guard let program = plan.program, let week = program.weeks.first(where: { $0.id == plan.selectedWeekID }),
              week.days.contains(day), TrainingLoad.rounded(0, increment: increment) != nil else { return nil }
        let maxes = program.maxes(for: week)
        let logs = day.exercises.map { exercise -> TrainingExerciseLog in
            let sets = (exercise.prescribedSets ?? []).enumerated().map { i, p -> TrainingSet in
                let load = TrainingLoad.resolve(p, exercise: exercise, maxes: maxes, increment: increment)
                var set = TrainingSet(number: i + 1, kg: exercise.separateSides == true && !exercise.usesDuration ? nil : load,
                                      kind: p.kind, restSeconds: p.restSeconds, isAdditional: false)
                set.prescription = p; set.prescribedLoadKg = load
                if exercise.separateSides == true && !exercise.usesDuration {
                    if p.side != .right { set.leftLoadKg = load }
                    if p.side != .left { set.rightLoadKg = load }
                }
                // Attempts always require an explicit load confirmation, even with a suggested kg value.
                if p.attemptRole != nil { set.kg = nil }
                return set
            }
            return TrainingExerciseLog(exercise: exercise, sets: sets)
        }
        return TrainingSession(planID: plan.id, dayName: day.name, calendarEventID: eventID, start: now, exercises: logs,
                               dayID: day.id, phase: day.phase ?? week.phase, programID: program.id,
                               programWeekID: week.id, programWeekNumber: week.weekNumber, trainingMaxSnapshot: maxes,
                               loadIncrementKg: increment, programName: program.name,
                               prescriptionSnapshot: .init(planID: plan.id, planName: program.name, day: day,
                                   capturedAt: now, phase: day.phase ?? week.phase, programID: program.id,
                                   weekID: week.id, weekNumber: week.weekNumber, weekName: week.name,
                                   weekNotes: week.notes, trainingMaxes: maxes, loadIncrementKg: increment))
    }
}

enum TrainingSequence {
    static func members(of set: TrainingSet, in log: TrainingExerciseLog) -> [TrainingSet] {
        guard let p = set.prescription, let group = p.sequenceGroupID else { return [set] }
        return log.sets.filter { $0.prescription?.sequenceGroupID == group && $0.prescription?.roundNumber == p.roundNumber }
    }
    static func canPerform(_ set: TrainingSet, in log: TrainingExerciseLog) -> Bool {
        if set.prescription?.attemptRole != nil, let index = log.sets.firstIndex(where: { $0.id == set.id }) {
            guard log.sets.prefix(index).filter({ $0.prescription?.attemptRole != nil }).allSatisfy(\.isResolved) else { return false }
        }
        guard let order = set.prescription?.sequenceOrder else { return true }
        return members(of: set, in: log).allSatisfy { ($0.prescription?.sequenceOrder ?? 0) >= order || $0.isResolved }
    }
    static func startsRest(after set: TrainingSet, in log: TrainingExerciseLog) -> Bool {
        members(of: set, in: log).allSatisfy { $0.id == set.id || $0.isResolved }
    }
    static func restSeconds(after set: TrainingSet, in log: TrainingExerciseLog) -> Int {
        return TrainingRecovery.roundSeconds(members(of: set, in: log), exercise: log.exercise)
    }
}

enum TrainingProgramBudget {
    // A conservative planning estimate, not a measured personal prediction.
    static func minutes(_ day: TrainingDay) -> Int? {
        guard !day.exercises.isEmpty, day.exercises.allSatisfy({ exercise in
            guard let sets = exercise.prescribedSets, !sets.isEmpty, exercise.isValid,
                  exercise.tempo?.isValid ?? true,
                  exercise.movementPauseSeconds.map({ $0.isFinite && (0...60).contains($0) }) ?? true else { return false }
            return sets.allSatisfy { $0.isValid && ($0.targetReps != nil || $0.targetDurationSeconds != nil) }
        }) else { return nil }
        var seconds = 300.0 // general preparation/warm-up
        for exercise in day.exercises {
            seconds += 90 // setup / exercise transition
            let sets = exercise.prescribedSets ?? []
            for (i, p) in sets.enumerated() {
                let tempo = p.tempo ?? exercise.tempo
                let pause = p.movementPauseSeconds ?? exercise.movementPauseSeconds ?? 0
                let eccentric: Double = tempo?.eccentricSeconds ?? 2
                let bottom: Double = tempo?.pauseBottomSeconds ?? 0
                let concentric: Double = tempo?.concentricSeconds ?? 1
                let top: Double = tempo?.pauseTopSeconds ?? 0
                let repSeconds: Double = max(4.0, eccentric + bottom + pause + concentric + top)
                let sides = exercise.separateSides == true && p.side == nil ? 2.0 : 1.0
                seconds += Double(p.targetDurationSeconds ?? 0) * sides
                seconds += Double(p.targetRepMax ?? p.targetReps ?? 0) * repSeconds * (exercise.usesDuration ? 0 : sides)
                seconds += 30 // positioning / change of load, also between heavy and drop
                let next = i + 1 < sets.count ? sets[i + 1] : nil
                if p.sequenceGroupID == nil || next?.sequenceGroupID != p.sequenceGroupID || next?.roundNumber != p.roundNumber {
                    seconds += Double(p.restSeconds ?? exercise.restSeconds)
                }
            }
        }
        guard seconds.isFinite else { return nil }
        return Int(ceil(max(0, seconds) / 60))
    }
}
