import Foundation

struct TrainingExercise: Codable, Identifiable, Equatable {
    // Stable across later plans so last performance and personal tips survive an import.
    var id: String
    var name: String
    var sets: Int
    var reps: String
    var restSeconds: Int
    var coachNotes: String
    var catalogID: String? = nil
    var isometric: Bool? = nil
    var separateSides: Bool? = nil
    var weightedHold: Bool? = nil
    var bodyweightOnly: Bool? = nil
    var prescribedSets: [TrainingSetPrescription]? = nil
    var trainingMaxKey: String? = nil
    var tempo: TrainingTempo? = nil
    var movementPauseSeconds: Double? = nil
    var movementPausePosition: String? = nil
    var progressionRule: TrainingProgressionRule? = nil
    // id is the row identity (two variants may occur on the same day).
    var exerciseID: String? = nil
    var variant: TrainingVariant? = nil
    var activityRole: TrainingActivityRole? = nil
    var canonicalID: String { exerciseID ?? id }
    var variantLabel: String {
        var v = variant ?? .init()
        if let seconds = movementPauseSeconds { v.pauseEnabled = true; v.pauseSeconds = seconds }
        if let position = movementPausePosition { v.pauseEnabled = true; v.pausePosition = position }
        v.tempo = tempo ?? v.tempo
        return v.label
    }
    var excludesStrengthMetrics: Bool { TrainingIdentity.role(self).map { $0 != .strength } ?? false }
    var prescriptionSummary: String {
        prescribedSets.map { "\($0.count) serie · obiettivi specifici per serie" } ?? "\(sets) serie × \(reps)"
    }
    var usesDuration: Bool {
        if let isometric { return isometric }
        let key = EventCoalescer.normalized(name)
        return ["plank", "front plank", "side plank", "copenhagen plank", "weighted plank", "plank laterale", "wall sit", "sedia al muro"].contains(key)
    }
    var isValid: Bool {
        (exerciseID.map { !$0.isEmpty && $0.count <= 500 } ?? true) && (variant?.isValid ?? true)
            && !id.isEmpty && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (1...30).contains(sets) && (0...3600).contains(restSeconds)
    }
}

struct TrainingDay: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var exercises: [TrainingExercise]
    var phase: TrainingPhase? = nil
    var targetDurationMinutes: Int? = nil
}

struct TrainingPlanPayload: Codable, Equatable {
    var formatVersion: Int
    var name: String
    var days: [TrainingDay]
    var phase: TrainingPhase? = nil
    func validate() throws {
        guard formatVersion == 1, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (1...14).contains(days.count), Set(days.map(\.id)).count == days.count else { throw TrainingError.invalidPlan }
        for day in days {
            guard !day.id.isEmpty, !day.name.isEmpty, (1...40).contains(day.exercises.count),
                  Set(day.exercises.map(\.id)).count == day.exercises.count else { throw TrainingError.invalidPlan }
            for exercise in day.exercises {
                guard exercise.isValid else { throw TrainingError.invalidPlan }
            }
        }
    }
}

enum TrainingDayOrder {
    /// The first Pivot training PDF stored this specific three-day plan in
    /// alphabetical order. Keep every other plan exactly as authored.
    static func corrected(_ days: [TrainingDay]) -> [TrainingDay] {
        let names = days.map { EventCoalescer.normalized($0.name) }
        guard names == ["bench", "deadlift", "squat"] else { return days }
        return [days[2], days[0], days[1]]
    }
    static func corrected(_ payload: TrainingPlanPayload) -> TrainingPlanPayload {
        var result = payload
        result.days = corrected(payload.days)
        return result
    }
}

struct TrainingPlan: Codable, Identifiable {
    var id = UUID()
    var payload: TrainingPlanPayload
    var document: StudyDocument?
    var importedAt = Date()
    var revisions: [TrainingPlanRevision]? = nil
    var program: TrainingProgram? = nil
    var selectedWeekID: String? = nil
    var archivedAt: Date? = nil
    var importFingerprint: String? = nil
    var sourceProgramID: UUID? = nil
    // Transport-only; preview bytes never enter the live TrainingPlan JSON.
    var pendingGuideChanges: TrainingGuideChanges? = nil
    var pendingPDFData: Data? = nil
    enum CodingKeys: String, CodingKey {
        case id, payload, document, importedAt, revisions, program, selectedWeekID, archivedAt, importFingerprint, sourceProgramID
    }
    var orderedDays: [TrainingDay] { program == nil ? TrainingDayOrder.corrected(payload.days) : payload.days }
}

struct TrainingPlanRevision: Codable, Identifiable {
    var id = UUID()
    var payload: TrainingPlanPayload
    var date: Date
    var note: String
    var program: TrainingProgram? = nil
    var selectedWeekID: String? = nil
}

enum TrainingSetKind: String, Codable, CaseIterable, Identifiable {
    case warmup, working, backoff, superset, dropSet, testAttempt
    var id: String { rawValue }
    var label: String {
        switch self {
        case .warmup: return "Warm-up"
        case .working: return "Working"
        case .backoff: return "Back-off"
        case .superset: return "Superset"
        case .dropSet: return "Drop set"
        case .testAttempt: return "Tentativo 1RM"
        }
    }
}

struct TrainingSet: Codable, Identifiable, Equatable {
    var id = UUID()
    var number: Int
    var kg: Double? = nil
    var reps: Int? = nil
    var done = false
    // Optional fields preserve every backup created before 0.7.4.
    var kind: TrainingSetKind? = nil
    var toFailure: Bool? = nil
    var supersetGroup: String? = nil
    // Warm-up load divided by the working load. It lets the same warm-up
    // structure follow a manually changed working weight next time.
    var loadFraction: Double? = nil
    var durationSeconds: Int? = nil
    var leftSeconds: Int? = nil
    var rightSeconds: Int? = nil
    var restSeconds: Int? = nil
    var actualRestSeconds: Int? = nil
    var appliedRestSeconds: Int? = nil
    var effortTiming: TrainingEffortSample? = nil
    var recordedLate: Bool? = nil
    var retroactiveRecordedAt: Date? = nil
    var completedAt: Date? = nil
    // nil identifies backups and sessions created before 0.7.5. New sets added
    // during a workout are marked so only they can be removed with a swipe.
    var isAdditional: Bool? = nil
    var legacyKG: Double? = nil
    var legacyReps: Int? = nil
    var skipped: Bool? = nil
    var note: String? = nil
    var prescription: TrainingSetPrescription? = nil
    var prescribedLoadKg: Double? = nil
    var externalLoadKg: Double? = nil
    var actualRPE: Double? = nil
    var actualRIR: Double? = nil
    var leftLoadKg: Double? = nil
    var leftReps: Int? = nil
    var rightLoadKg: Double? = nil
    var rightReps: Int? = nil
    var attemptOutcome: TrainingAttemptOutcome? = nil
    var actualSide: TrainingExecutionSide? = nil
    // Optional on old backups. No result or timestamp is inferred from this marker.
    var reassignment: TrainingSetReassignment.Record? = nil
    var reassignedResultID: UUID? = nil

    var hasRecordedRepSides: Bool { leftReps != nil || rightReps != nil }
    var hasRecordedDurationSides: Bool { leftSeconds != nil || rightSeconds != nil }
    var performedSide: TrainingSide? {
        if let actualSide = reassignment?.confirmedSide ?? actualSide {
            switch actualSide { case .left: return .left; case .right: return .right; case .both: return nil }
        }
        return prescription?.side
    }
    var isResolved: Bool { done || skipped == true }
    func explicitlySkippedHold(_ exercise: TrainingExercise) -> Bool {
        guard exercise.usesDuration else { return false }
        return exercise.separateSides == true ? leftSeconds == 0 && rightSeconds == 0 : durationSeconds == 0
    }
    func usesRepOnlyEntry(_ exercise: TrainingExercise) -> Bool {
        !exercise.usesDuration && exercise.separateSides != true && prescription?.attemptRole == nil
            && (exercise.excludesStrengthMetrics || exercise.bodyweightOnly == true)
            && kg == nil && prescribedLoadKg == nil && prescription?.targetLoadKg == nil
            && prescription?.targetPercentOfTrainingMax == nil
    }
    // Older resolved, prescription-free rows can carry one combined value;
    // display that value as recorded rather than inventing left/right results.
    func usesPairedRepEntry(_ exercise: TrainingExercise) -> Bool {
        guard exercise.separateSides == true, !exercise.usesDuration else { return false }
        let hasSideData = leftReps != nil || rightReps != nil || leftLoadKg != nil || rightLoadKg != nil
        let legacyScalar = prescription == nil && !hasSideData && (kg != nil || reps != nil)
        return !legacyScalar
    }
    func showsStandardLoadField(_ exercise: TrainingExercise) -> Bool {
        if exercise.usesDuration { return exercise.weightedHold == true }
        if usesPairedRepEntry(exercise) { return false }
        return !usesRepOnlyEntry(exercise)
    }
    func canComplete(_ exercise: TrainingExercise) -> Bool {
        guard skipped != true else { return false }
        if usesRepOnlyEntry(exercise) { return (reps ?? 0) > 0 }
        if exercise.excludesStrengthMetrics && !exercise.usesDuration && exercise.separateSides != true
            && prescription?.attemptRole == nil && prescribedLoadKg == nil && prescription?.targetLoadKg == nil
            && prescription?.targetPercentOfTrainingMax == nil { return (reps ?? 0) > 0 }
        if exercise.usesDuration {
            let valid: Bool
            if reassignment != nil && exercise.separateSides == true {
                // A moved aggregate remains usable as an aggregate; unknown
                // sides are not populated from it. Explicit side entries take priority.
                if hasRecordedDurationSides {
                    if performedSide == .left { valid = (leftSeconds ?? 0) > 0 && rightSeconds == nil }
                    else if performedSide == .right { valid = (rightSeconds ?? 0) > 0 && leftSeconds == nil }
                    else { valid = (leftSeconds ?? -1) >= 0 && (rightSeconds ?? -1) >= 0 && ((leftSeconds ?? 0) + (rightSeconds ?? 0)) > 0 }
                } else { valid = (durationSeconds ?? 0) > 0 }
            } else if exercise.separateSides == true {
                valid = leftSeconds.map { $0 >= 0 } == true && rightSeconds.map { $0 >= 0 } == true && ((leftSeconds ?? 0) + (rightSeconds ?? 0)) > 0
            } else { valid = (durationSeconds ?? 0) > 0 }
            return valid && (exercise.weightedHold != true || ((externalLoadKg ?? kg).map { $0.isFinite && $0 >= 0 } ?? false))
        }
        if usesPairedRepEntry(exercise) {
            let left = leftLoadKg.map { $0.isFinite && $0 >= 0 } == true && (leftReps ?? 0) > 0
            let right = rightLoadKg.map { $0.isFinite && $0 >= 0 } == true && (rightReps ?? 0) > 0
            if performedSide == .left { return left }
            if performedSide == .right { return right }
            return left && right
        }
        if prescription?.attemptRole != nil {
            guard kg.map({ $0.isFinite && $0 > 0 }) == true else { return false }
            if attemptOutcome == .failed { return reps == 0 }
            return attemptOutcome == .success && reps == 1
        }
        return kg.map { $0.isFinite && $0 >= 0 } == true && (reps ?? 0) > 0
    }
    var holdTotal: Int {
        let sides = (leftSeconds ?? 0) + (rightSeconds ?? 0)
        return reassignment != nil && hasRecordedDurationSides ? sides : (durationSeconds ?? 0) + sides
    }
    var resolvedKind: TrainingSetKind { kind ?? .working }
    var reachesFailure: Bool { toFailure == true }
}

enum TrainingSetTemplate {
    static func markingOrigins(_ sets: [TrainingSet], prescribedWorkingSets: Int) -> [TrainingSet] {
        var nonWarmupCount = 0
        return sets.map { original in
            var set = original
            if set.resolvedKind != .warmup { nonWarmupCount += 1 }
            if set.isAdditional == nil {
                set.isAdditional = set.resolvedKind == .warmup || nonWarmupCount > prescribedWorkingSets
            }
            return set
        }
    }
    static func canRemove(_ sets: [TrainingSet], at index: Int, prescribedWorkingSets: Int) -> Bool {
        guard sets.indices.contains(index), !sets[index].done else { return false }
        if let isAdditional = sets[index].isAdditional { return isAdditional }
        // Compatibility for sessions created before 0.7.5.
        if sets[index].resolvedKind == .warmup { return true }
        let nonWarmupsBefore = sets[..<index].filter { $0.resolvedKind != .warmup }.count
        return nonWarmupsBefore >= prescribedWorkingSets
    }
    static func workingLoad(_ sets: [TrainingSet]) -> Double? {
        sets.filter { $0.skipped != true && [.working, .superset].contains($0.resolvedKind) }
            .compactMap(\.kg).filter { $0.isFinite && $0 > 0 }.max()
    }
    static func next(previous: TrainingExerciseLog?, prescribedWorkingSets: Int) -> [TrainingSet] {
        guard let previous else {
            return (1...prescribedWorkingSets).map { TrainingSet(number: $0, kind: .working, isAdditional: false) }
        }
        // Only work actually performed becomes the next session's suggested
        // load.  We still preserve the manually arranged set types, but an
        // abandoned or half-filled set must not silently become history.
        let completed = previous.sets.filter { $0.done && ($0.reassignment == nil || previous.exercise.separateSides != true) }
        let oldTarget = workingLoad(completed)
        var result = markingOrigins(previous.sets, prescribedWorkingSets: prescribedWorkingSets).enumerated().map { offset, old -> TrainingSet in
            let eligible = old.done && (old.reassignment == nil || previous.exercise.separateSides != true)
            var fraction = eligible ? old.loadFraction : nil
            if eligible, old.resolvedKind == .warmup, fraction == nil, let kg = old.kg, let oldTarget, oldTarget > 0 {
                fraction = kg / oldTarget
            }
            var next = TrainingSet(number: offset + 1, kg: eligible ? old.kg : nil, reps: eligible ? old.reps : nil, kind: old.resolvedKind == .testAttempt ? .working : old.resolvedKind,
                               toFailure: old.toFailure, supersetGroup: old.supersetGroup, loadFraction: fraction,
                               isAdditional: old.isAdditional)
            next.durationSeconds = eligible ? old.durationSeconds : nil
            next.leftSeconds = eligible ? old.leftSeconds : nil; next.rightSeconds = eligible ? old.rightSeconds : nil
            next.restSeconds = old.restSeconds
            return next
        }
        let currentWorkingCount = result.filter { $0.isAdditional == false }.count
        if currentWorkingCount < prescribedWorkingSets {
            for _ in currentWorkingCount..<prescribedWorkingSets {
                result.append(TrainingSet(number: result.count + 1, kind: .working, isAdditional: false))
            }
        }
        rescaleWarmups(in: &result, workingLoad: oldTarget)
        return renumbered(result)
    }
    static func rememberWarmupFractions(in sets: inout [TrainingSet]) {
        guard let target = workingLoad(sets), target > 0 else { return }
        for index in sets.indices where sets[index].resolvedKind == .warmup && sets[index].skipped != true {
            if sets[index].prescription == nil, let kg = sets[index].kg, kg > 0 { sets[index].loadFraction = kg / target }
        }
    }
    static func rescaleWarmups(in sets: inout [TrainingSet], workingLoad: Double?) {
        guard let workingLoad, workingLoad > 0 else { return }
        for index in sets.indices where sets[index].resolvedKind == .warmup && !sets[index].done && sets[index].skipped != true {
            guard sets[index].prescription == nil, let fraction = sets[index].loadFraction, fraction.isFinite, fraction > 0 else { continue }
            sets[index].kg = roundedPlateLoad(workingLoad * fraction)
        }
    }
    static func renumbered(_ sets: [TrainingSet]) -> [TrainingSet] {
        sets.enumerated().map { offset, value in var copy = value; copy.number = offset + 1; return copy }
    }
    private static func roundedPlateLoad(_ value: Double) -> Double {
        max(0, (value / 2.5).rounded() * 2.5)
    }
}

struct TrainingExerciseLog: Codable, Identifiable, Equatable {
    var id: String { exercise.id }
    var exercise: TrainingExercise
    var sets: [TrainingSet]
    var notes: String = ""
    var skipped: Bool? = nil
    var skipReason: String? = nil
    // Only actual warm-up/drop omissions; the original prescription remains in
    // exercise.prescribedSets and the immutable session snapshot.
    var omittedPrescriptionIDs: [UUID]? = nil
}

struct TrainingSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var planID: UUID
    var dayName: String
    var calendarEventID: String?
    var start: Date
    var end: Date?
    var exercises: [TrainingExerciseLog]
    var notes: String = ""
    var updatedAt = Date()
    var dayID: String? = nil
    var rest: TrainingRest? = nil
    var effortWindow: TrainingEffortWindow? = nil
    var interruptions: [TrainingSessionInterruption]? = nil
    var retroactiveRecordedAt: Date? = nil
    var wasAbandoned: Bool? = nil
    var isSuspended: Bool { interruptions?.last.map { $0.endedAt == nil } ?? false }
    // Snapshot of declared context at creation; never inferred retroactively.
    var phase: TrainingPhase? = nil
    var durationExcluded: Bool? = nil
    var durationPrediction: TrainingDurationPrediction? = nil
    var sleepContext: TrainingSleepContext? = nil
    var programID: UUID? = nil
    var programWeekID: String? = nil
    var programWeekNumber: Int? = nil
    var trainingMaxSnapshot: [String: Double]? = nil
    var loadIncrementKg: Double? = nil
    var programName: String? = nil
    // Original prescription, independent of later program edits and recorded results.
    // Nil in older archives: never reconstruct historical prescriptions from today's plan.
    var prescriptionSnapshot: TrainingPrescriptionSnapshot? = nil
}

struct TrainingLibrary: Codable {
    var plans: [TrainingPlan] = []
    var activePlanID: UUID?
    var sessions: [TrainingSession] = []
    var tips: [String: String] = [:]
    var achievements: [TrainingAchievement]? = nil
    // Optional for compatibility; health reports are separate from workout logs.
    var concerns: [TrainingConcern]? = nil
    var loadIncrementKg: Double? = nil
    var technicalGuides: TrainingGuideLibrary? = nil
    var catalogChoices: [TrainingCatalogChoice]? = nil
    var activePlan: TrainingPlan? { plans.first { $0.id == activePlanID && $0.archivedAt == nil } }
    var canAddPlan: Bool { plans.count < 50 && plans.filter { $0.archivedAt == nil }.count < 6 }
    /// An existing session keeps its place, even if its plan was archived or it is suspended.
    func openSessions(excluding sessionID: UUID) -> [TrainingSession] {
        sessions.filter { $0.id != sessionID && $0.end == nil }.sorted { lhs, rhs in
            if lhs.start == rhs.start { return lhs.id.uuidString < rhs.id.uuidString }
            return lhs.start > rhs.start
        }
    }
    func previous(exerciseID: String, before: Date, excluding sessionID: UUID? = nil) -> TrainingExerciseLog? {
        sessions.filter { $0.id != sessionID && $0.end != nil && $0.start <= before }
            .sorted { $0.start > $1.start }.compactMap { $0.exercises.first { $0.exercise.canonicalID == exerciseID && $0.sets.contains(where: \.done) } }.first
    }
    func makeSession(plan: TrainingPlan, day: TrainingDay, eventID: String?, now: Date = Date()) -> TrainingSession {
        if let prescribed = TrainingProgramSession.make(plan: plan, day: day, eventID: eventID,
                increment: loadIncrementKg ?? 2.5, now: now) { return TrainingSessionPrefill.applying(to: TrainingEdits.preservingCatalogChoices(in: prescribed, library: self), library: self) }
        let logs = day.exercises.map { exercise in
            let last = previous(exerciseID: exercise.canonicalID, before: now)
            let sets = TrainingSetTemplate.next(previous: last, prescribedWorkingSets: exercise.sets)
            var resolved = exercise
            resolved.isometric = exercise.isometric ?? last?.exercise.isometric
            resolved.separateSides = exercise.separateSides ?? last?.exercise.separateSides
            resolved.weightedHold = exercise.weightedHold ?? last?.exercise.weightedHold
            return TrainingExerciseLog(exercise: resolved, sets: sets)
        }
        return TrainingSession(planID: plan.id, dayName: day.name, calendarEventID: eventID, start: now, exercises: logs, dayID: day.id,
                               phase: TrainingPhase.resolved(plan: plan.payload, day: day))
    }
    func validate() throws {
        try technicalGuides?.validate()
        guard loadIncrementKg.map({ TrainingLoad.rounded(0, increment: $0) != nil }) ?? true else { throw TrainingError.invalidPlan }
        if let concerns {
            guard concerns.count <= 500, Set(concerns.map(\.id)).count == concerns.count,
                  concerns.allSatisfy(\.isValid) else { throw TrainingConcerns.ConcernError.invalid }
        }
        guard plans.count <= 50, plans.filter({ $0.archivedAt == nil }).count <= 6,
              Set(plans.map(\.id)).count == plans.count, activePlanID == nil || activePlan != nil,
              Set(sessions.map(\.id)).count == sessions.count else { throw TrainingError.invalidPlan }
        if let catalogChoices {
            guard catalogChoices.count <= 2000, catalogChoices.allSatisfy(\.isValid),
                  Set(catalogChoices.map(\.key)).count == catalogChoices.count else { throw TrainingError.invalidPlan }
        }
        for plan in plans {
            guard plan.archivedAt.map({ $0.timeIntervalSinceReferenceDate.isFinite }) ?? true,
                  plan.importFingerprint.map({ $0.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil }) ?? true
            else { throw TrainingError.invalidPlan }
            try plan.payload.validate()
            if let program = plan.program {
                try program.validate()
                guard let week = program.weeks.first(where: { $0.id == plan.selectedWeekID }),
                      plan.payload == program.projection(week) else { throw TrainingError.invalidPlan }
            }
            for revision in plan.revisions ?? [] {
                try revision.payload.validate()
                if let program = revision.program { try program.validate() }
            }
        }
        if let achievements {
            guard achievements.count <= 500, Set(achievements.map(\.id)).count == achievements.count,
                  achievements.allSatisfy({ $0.value.isFinite && $0.value > 0 && $0.value <= 10000
                    && ($0.previousValue.map { $0.isFinite && $0 >= 0 } ?? true)
                    && ($0.rankLevel.map { (0...6).contains($0) } ?? true)
                    && ($0.kind != .rank || ($0.rankLevel != nil && $0.benchmark != nil)) }) else { throw TrainingError.invalidPlan }
        }
        for session in sessions {
            if let snapshot = session.prescriptionSnapshot { try snapshot.validate(for: session) }
            if session.programID != nil {
                guard session.programWeekID.map({ !$0.isEmpty }) == true,
                      session.programWeekNumber.map({ (1...52).contains($0) }) == true,
                      let maxes = session.trainingMaxSnapshot,
                      maxes.allSatisfy({ !$0.key.isEmpty && $0.value.isFinite && (0.1...2000).contains($0.value) }),
                      session.loadIncrementKg.map({ TrainingLoad.rounded(0, increment: $0) != nil }) == true else { throw TrainingError.invalidPlan }
            }
            guard session.durationPrediction.map(\.isValid) ?? true,
                  session.durationPrediction.map({ !$0.sampleIDs.contains(session.id) }) ?? true,
                  session.end.map({ $0 >= session.start }) ?? true,
                  Set(session.exercises.map(\.id)).count == session.exercises.count else { throw TrainingError.invalidPlan }
            guard TrainingSessionSuspension.isValid(session), session.sleepContext?.isValid ?? true else { throw TrainingError.invalidPlan }
            if let rest = session.rest {
                guard (0...3600).contains(rest.plannedSeconds),
                      rest.remainingWhenPaused.map({ (0...3600).contains($0) }) ?? true,
                      session.exercises.contains(where: { $0.id == rest.exerciseID && $0.sets.contains { $0.id == rest.setID } }) else { throw TrainingError.invalidPlan }
            }
            if let timing = session.effortWindow {
                guard timing.isValid, session.exercises.contains(where: { $0.sets.contains { $0.id == timing.targetSetID } }) else { throw TrainingError.invalidPlan }
            }
            for log in session.exercises {
                guard log.exercise.prescribedSets != nil || log.omittedPrescriptionIDs == nil else { throw TrainingError.invalidPlan }
                if let prescribed = log.exercise.prescribedSets {
                    guard !prescribed.isEmpty, TrainingSessionAdjustments.valid(log, maxes: session.trainingMaxSnapshot ?? [:]) else { throw TrainingError.invalidPlan }
                    for set in log.sets where set.prescription != nil {
                        guard set.prescribedLoadKg == TrainingLoad.resolve(set.prescription!, exercise: log.exercise,
                            maxes: session.trainingMaxSnapshot ?? [:], increment: session.loadIncrementKg ?? 2.5) else { throw TrainingError.invalidPlan }
                    }
                }
                guard log.exercise.isValid, (1...60).contains(log.sets.count), Set(log.sets.map(\.number)).count == log.sets.count,
                      !(log.skipped == true && log.sets.contains(where: \.done)),
                      (log.skipReason?.count ?? 0) <= 2000,
                      Set(log.sets.map(\.id)).count == log.sets.count,
                      log.sets.allSatisfy({ set in (1...60).contains(set.number)
                          && (set.kg.map { $0.isFinite && (0...2000).contains($0) } ?? true)
                          && (set.reps.map { (0...1000).contains($0) } ?? true)
                          && (set.loadFraction.map { $0.isFinite && (0...1.5).contains($0) } ?? true)
                          && (set.supersetGroup.map { $0.count <= 20 } ?? true)
                          && ([set.durationSeconds, set.leftSeconds, set.rightSeconds].allSatisfy { $0.map { (0...86400).contains($0) } ?? true })
                          && (set.restSeconds.map { (0...3600).contains($0) } ?? true)
                          && (set.actualRestSeconds.map { $0 >= 0 } ?? true)
                          && (set.appliedRestSeconds.map { (0...3600).contains($0) } ?? true)
                          && (set.effortTiming.map { $0.isValid && set.done } ?? true)
                          && (set.reassignment?.isValid ?? true)
                          && set.reassignedResultID != set.id
                          && (set.note?.count ?? 0) <= TrainingSetEntry.noteLimit
                          && TrainingSetV2Validation.valid(set, exercise: log.exercise)
                          && !(set.done && set.skipped == true)
                          && (!set.done || set.canComplete(log.exercise) || (set.prescription == nil && log.exercise.prescribedSets == nil && set.holdTotal == 0 && set.kg != nil && set.reps != nil)) }) else { throw TrainingError.invalidPlan }
            }
        }
    }
}

enum TrainingError: LocalizedError {
    case missingPayload, invalidPlan
    var errorDescription: String? {
        switch self {
        case .missingPayload: return "Questo PDF non contiene una scheda Pivot. Mandami prima la scheda del personal in chat: la prepariamo senza inventare esercizi o carichi."
        case .invalidPlan: return "La scheda contiene dati mancanti o non validi. Non è stata importata."
        }
    }
}

enum TrainingPDFFormat {
    static let begin = "PIVOT-WORKOUT-V1"
    static let end = "END-PIVOT-WORKOUT"
    static func parse(_ text: String) throws -> TrainingPlanPayload {
        guard text.utf8.count <= 2 * 1024 * 1024,
              let from = text.range(of: begin), let to = text.range(of: end, range: from.upperBound..<text.endIndex) else { throw TrainingError.missingPayload }
        let base64 = text[from.upperBound..<to.lowerBound].filter { !$0.isWhitespace }
        guard base64.count <= 1_000_000, let bytes = Data(base64Encoded: String(base64)) else { throw TrainingError.invalidPlan }
        try TrainingGuideImport.rejectLegacyMedia(bytes)
        do {
            let payload = try JSONDecoder().decode(TrainingLegacyPayload.self, from: bytes).payload
            try payload.validate()
            return payload
        } catch { throw TrainingError.invalidPlan }
    }
    static func encodedBlock(_ payload: TrainingPlanPayload) throws -> String {
        try payload.validate()
        return begin + "\n" + (try JSONEncoder().encode(payload)).base64EncodedString() + "\n" + end
    }
}

enum TrainingExport {
    static func text(_ session: TrainingSession, library: TrainingLibrary) -> String {
        var rows = ["PIVOT — \(session.dayName)", "Data: \(PivotDate.key(session.start))", "Inizio: \(PivotDate.time(session.start))", "Fine: \(session.end.map(PivotDate.time) ?? "in corso")"]
        rows.append("Fase dichiarata: \(session.phase?.label ?? "non dichiarata")")
        if let name = session.prescriptionSnapshot?.planName ?? session.programName { rows.append("Programma della sessione: " + name) }
        if let week = session.programWeekNumber { rows.append("Settimana: W\(week)") }
        for log in session.exercises {
            rows.append(log.exercise.prescribedSets == nil ? "\n\(log.exercise.name) · programma \(log.exercise.sets) × \(log.exercise.reps)" : "\n\(log.exercise.name) · \(log.exercise.prescriptionSummary)")
            if let last = library.previous(exerciseID: log.exercise.canonicalID, before: session.start, excluding: session.id) {
                rows.append("Precedente: " + last.sets.filter(\.done).map { (last.exercise.usesDuration || last.exercise.separateSides == true) ? TrainingReports.performance($0, exercise: last.exercise) : "\($0.kg ?? 0) kg × \($0.reps ?? 0)" }.joined(separator: "; "))
            }
            for set in log.sets {
                if let p = set.prescription { rows.append("Prescritto: " + TrainingPrescriptionText.label(p, exercise: log.exercise, loadKg: set.prescribedLoadKg)) }
                if set.actualRPE != nil || set.actualRIR != nil {
                    rows.append("RPE effettivo: \(set.actualRPE?.formatted() ?? "—") · RIR: \(set.actualRIR?.formatted() ?? "—")")
                }
                if let outcome = set.attemptOutcome { rows.append("Esito tentativo: " + outcome.rawValue) }
                let group = set.resolvedKind == .superset && !(set.supersetGroup ?? "").isEmpty ? " \(set.supersetGroup!)" : ""
                let failure = set.reachesFailure ? " · cedimento" : ""
                rows.append("Serie \(set.number) · \(set.resolvedKind.label)\(group): \(TrainingReports.performance(set, exercise: log.exercise)) · \(set.done ? "fatta" : "non fatta")\(failure) · recupero \(set.restSeconds ?? log.exercise.restSeconds) s" + (set.effortTiming.map { " · ritardo stimato +" + TrainingEffortTiming.clock($0.lateSeconds) } ?? ""))
            }
            if !log.notes.isEmpty { rows.append("Note: \(log.notes)") }
            if let tip = TrainingPersonalLibrary.tip(for: log.exercise, in: library), !tip.isEmpty { rows.append("Promemoria tecnici: \(tip)") }
        }
        if !session.notes.isEmpty { rows.append("\nNote allenamento: \(session.notes)") }
        return rows.joined(separator: "\n")
    }
}
