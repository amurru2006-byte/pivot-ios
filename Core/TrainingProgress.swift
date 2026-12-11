import Foundation

struct ExercisePerformance: Identifiable {
    struct Segment: Identifiable {
        let exercise: TrainingExercise
        let sets: [TrainingSet]
        var id: String { exercise.id }
    }
    var id: UUID
    var date: Date
    var sets: [TrainingSet]
    var volume: Double
    var bestLoad: Double
    var estimatedMax: Double?
    var finished: Bool
    var bestHold: Int = 0
    var totalHold: Int = 0
    var phase: TrainingPhase? = nil
    var segments: [Segment] = []
}

struct ExerciseProgress {
    var performances: [ExercisePerformance]
    var bestLoad: Double? { performances.map(\.bestLoad).max() }
    var bestVolume: Double? { performances.map(\.volume).max() }
    var estimatedMax: Double? { performances.compactMap(\.estimatedMax).max() }
    var bestHold: Int? { performances.map(\.bestHold).filter { $0 > 0 }.max() }
    static func estimatedMax(_ set: TrainingSet) -> Double? {
        guard set.holdTotal == 0, set.done, set.attemptOutcome != .failed, set.attemptOutcome != .notAttempted, let kg = set.kg, kg.isFinite, kg > 0, let reps = set.reps, (1...10).contains(reps) else { return nil }
        return reps == 1 ? kg : kg * (1 + Double(reps) / 30)
    }
    static func calculate(exerciseID: String, library: TrainingLibrary, current: TrainingSession? = nil, exercise: TrainingExercise? = nil) -> ExerciseProgress {
        var sessions = library.sessions.filter { $0.end != nil }
        if let current { sessions.removeAll { $0.id == current.id }; sessions.append(current) }
        var performances: [ExercisePerformance] = []
        let targetID = exercise?.canonicalID ?? TrainingIdentity.allExercises(library).first(where: { $0.id == exerciseID })?.canonicalID ?? exerciseID
        for session in sessions {
            for log in session.exercises where log.exercise.canonicalID == targetID {
            if let exercise, exercise.exerciseID == nil, log.exercise.exerciseID == nil,
               !TrainingRepProgression.sameIdentity(log.exercise, exercise) { continue }
            let sets = log.sets.filter { $0.done && $0.canComplete(log.exercise) && $0.attemptOutcome != .failed && $0.attemptOutcome != .notAttempted }
            guard !sets.isEmpty else { continue }
            let usesDuration = log.exercise.usesDuration
            let volume: Double = usesDuration || log.exercise.excludesStrengthMetrics ? 0 : sets.reduce(0.0) { total, set in
                if log.exercise.separateSides == true && (set.prescription != nil || set.hasRecordedRepSides) {
                    // Work volume adds kg·reps, never turns left+right loads into a combined working weight.
                    return total + (set.leftLoadKg ?? 0) * Double(set.leftReps ?? 0)
                        + (set.rightLoadKg ?? 0) * Double(set.rightReps ?? 0)
                }
                if log.exercise.separateSides == true && set.reassignment != nil { return total }
                return total + (set.kg ?? 0) * Double(set.reps ?? 0)
            }
            let recordedLoads = sets.flatMap { set -> [Double] in
                if log.exercise.separateSides == true && set.reassignment != nil {
                    return [set.leftLoadKg, set.rightLoadKg].compactMap { $0 }
                }
                return [set.kg, set.leftLoadKg, set.rightLoadKg].compactMap { $0 }
            }
            let load: Double = log.exercise.excludesStrengthMetrics ? 0 : recordedLoads.max() ?? 0
            let maximum: Double? = usesDuration ? nil : sets.compactMap { TrainingRecords.maximum($0, exercise: log.exercise) }.max()
            let bestHold: Int = sets.map { set in
                let sideMaximum = max(set.leftSeconds ?? 0, set.rightSeconds ?? 0)
                return set.reassignment != nil && set.hasRecordedDurationSides ? sideMaximum : max(set.durationSeconds ?? 0, sideMaximum)
            }.max() ?? 0
            let totalHold: Int = sets.reduce(0) { $0 + $1.holdTotal }
            let performance = ExercisePerformance(id: session.id, date: session.start, sets: sets, volume: volume, bestLoad: load,
                estimatedMax: maximum, finished: session.end != nil, bestHold: bestHold, totalHold: totalHold, phase: session.phase,
                segments: [.init(exercise: log.exercise, sets: sets)])
            if let index = performances.firstIndex(where: { $0.id == session.id }) {
                performances[index].sets += performance.sets
                performances[index].segments += performance.segments
                performances[index].volume += performance.volume
                performances[index].bestLoad = max(performances[index].bestLoad, performance.bestLoad)
                performances[index].estimatedMax = [performances[index].estimatedMax, performance.estimatedMax].compactMap { $0 }.max()
                performances[index].bestHold = max(performances[index].bestHold, performance.bestHold)
                performances[index].totalHold += performance.totalHold
            } else { performances.append(performance) }
            }
        }
        return .init(performances: performances.sorted { $0.date < $1.date })
    }
}

enum TrainingEdits {
    static func withSavedCatalog(_ exercise: TrainingExercise, library: TrainingLibrary) -> TrainingExercise {
        var resolved = exercise
        resolved.catalogID = TrainingPersonalLibrary.catalogID(for: exercise, in: library)
        return resolved
    }
    static func preservingCatalogChoices(in session: TrainingSession, library: TrainingLibrary) -> TrainingSession {
        var updated = session
        for index in updated.exercises.indices where updated.exercises[index].exercise.catalogID == nil {
            updated.exercises[index].exercise = withSavedCatalog(updated.exercises[index].exercise, library: library)
        }
        return updated
    }
    static func associateCatalog(exerciseID: String, catalogID: String, library: inout TrainingLibrary) throws {
        guard !exerciseID.isEmpty, !catalogID.isEmpty else { throw TrainingError.invalidPlan }
        var updated = library
        var found = false
        for planIndex in updated.plans.indices {
            for dayIndex in updated.plans[planIndex].payload.days.indices {
                for exerciseIndex in updated.plans[planIndex].payload.days[dayIndex].exercises.indices where updated.plans[planIndex].payload.days[dayIndex].exercises[exerciseIndex].id == exerciseID {
                    updated.plans[planIndex].payload.days[dayIndex].exercises[exerciseIndex].catalogID = catalogID; found = true
                }
            }
        }
        for planIndex in updated.plans.indices {
            guard var program = updated.plans[planIndex].program else { continue }
            for wi in program.weeks.indices {
                for di in program.weeks[wi].days.indices {
                    for ei in program.weeks[wi].days[di].exercises.indices where program.weeks[wi].days[di].exercises[ei].id == exerciseID {
                        program.weeks[wi].days[di].exercises[ei].catalogID = catalogID; found = true
                    }
                }
            }
            updated.plans[planIndex].program = program
        }
        for sessionIndex in updated.sessions.indices {
            for exerciseIndex in updated.sessions[sessionIndex].exercises.indices where updated.sessions[sessionIndex].exercises[exerciseIndex].id == exerciseID {
                updated.sessions[sessionIndex].exercises[exerciseIndex].exercise.catalogID = catalogID; found = true
            }
        }
        guard found else { throw TrainingError.invalidPlan }
        try updated.validate(); library = updated
    }
    static func revise(planID: UUID, payload: TrainingPlanPayload, note: String, library: inout TrainingLibrary, now: Date = Date()) throws {
        try payload.validate()
        guard let index = library.plans.firstIndex(where: { $0.id == planID }),
              library.plans[index].program == nil else { throw TrainingError.invalidPlan }
        guard library.plans[index].payload != payload else { return }
        var updated = library
        var revisions = updated.plans[index].revisions ?? []
        revisions.append(.init(payload: updated.plans[index].payload, date: now, note: note))
        updated.plans[index].revisions = revisions; updated.plans[index].payload = payload
        try updated.validate(); library = updated
        // Recorded sessions contain their own prescription snapshots and remain unchanged.
    }
    static func replace(in session: inout TrainingSession, exerciseID: String, with replacement: TrainingExercise, library: TrainingLibrary) throws {
        guard replacement.isValid, let index = session.exercises.firstIndex(where: { $0.id == exerciseID }),
              !session.exercises[index].sets.contains(where: \.done),
              replacement.id == exerciseID || !session.exercises.contains(where: { $0.id == replacement.id }) else { throw TrainingError.invalidPlan }
        var updated = session
        updated.exercises[index] = newLog(replacement, library: library, before: session.start)
        session = updated
    }
    static func add(to session: inout TrainingSession, exercise: TrainingExercise, library: TrainingLibrary) throws {
        guard exercise.isValid, !session.exercises.contains(where: { $0.id == exercise.id }), session.exercises.count < 40 else { throw TrainingError.invalidPlan }
        var extra = withSavedCatalog(exercise, library: library)
        // Prescription IDs belong to their original plan occurrence, not a catalog
        // choice added to this session. Keep the movement and its entry mode.
        extra.prescribedSets = nil
        session.exercises.append(newLog(extra, library: library, before: session.start))
    }
    private static func newLog(_ exercise: TrainingExercise, library: TrainingLibrary, before date: Date) -> TrainingExerciseLog {
        let previous = library.previous(exerciseID: exercise.canonicalID, before: date)
        var resolved = exercise
        resolved.isometric = exercise.isometric ?? previous?.exercise.isometric
        resolved.separateSides = exercise.separateSides ?? previous?.exercise.separateSides
        resolved.weightedHold = exercise.weightedHold ?? previous?.exercise.weightedHold
        resolved.bodyweightOnly = exercise.bodyweightOnly ?? previous?.exercise.bodyweightOnly
        return TrainingExerciseLog(exercise: resolved, sets: TrainingSetTemplate.next(previous: previous, prescribedWorkingSets: exercise.sets))
    }
}

enum TrainingTiming {
    static func merging(_ session: TrainingSession, previous: TrainingSession?, into record: EventRecord, now: Date = Date()) -> EventRecord {
        // Opening/closing the workout diary or editing sets/notes is not a timer edit.
        // A manually corrected activity must not be replaced by an older session clock.
        guard previous == nil || previous?.start != session.start || previous?.end != session.end else { return record }
        var updated = record
        updated.actualStart = session.start; updated.actualEnd = session.end
        updated.timingFromCalendar = false
        updated.trainingSessionID = session.id
        updated.activeMinutes = max(0, Int((session.end ?? now).timeIntervalSince(session.start) / 60))
        updated.status = session.end == nil ? .running : .completed
        updated.updatedAt = now
        return updated
    }
}
