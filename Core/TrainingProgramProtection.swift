import Foundation

/// Value snapshot of the prescription at session creation. Results stay in the
/// existing TrainingExerciseLog/TrainingSet records; no duplicate history.
struct TrainingPrescriptionSnapshot: Codable, Equatable {
    let planID: UUID
    let planName: String
    let day: TrainingDay
    let capturedAt: Date
    let phase: TrainingPhase?
    let programID: UUID?
    let weekID: String?
    let weekNumber: Int?
    let weekName: String?
    let weekNotes: String?
    let trainingMaxes: [String: Double]?
    let loadIncrementKg: Double?

    func captured(at date: Date) -> Self {
        .init(planID: planID, planName: planName, day: day, capturedAt: date, phase: phase,
              programID: programID, weekID: weekID, weekNumber: weekNumber, weekName: weekName,
              weekNotes: weekNotes, trainingMaxes: trainingMaxes, loadIncrementKg: loadIncrementKg)
    }
    func validate(for session: TrainingSession) throws {
        guard planID == session.planID, day.id == session.dayID,
              !planName.isEmpty, capturedAt.timeIntervalSinceReferenceDate.isFinite,
              programID == session.programID, weekID == session.programWeekID,
              weekNumber == session.programWeekNumber,
              trainingMaxes == session.trainingMaxSnapshot, loadIncrementKg == session.loadIncrementKg else { throw TrainingError.invalidPlan }
        try TrainingPlanPayload(formatVersion: 1, name: planName, days: [day], phase: phase).validate()
        if programID != nil {
            guard weekID?.isEmpty == false, weekNumber.map({ (1...52).contains($0) }) == true,
                  let maxes = trainingMaxes, let increment = loadIncrementKg,
                  TrainingLoad.rounded(0, increment: increment) != nil,
                  maxes.allSatisfy({ !$0.key.isEmpty && $0.value.isFinite && (0.1...2000).contains($0.value) }),
                  (weekNotes?.count ?? 0) <= 4000 else { throw TrainingError.invalidPlan }
            for exercise in day.exercises {
                guard let sets = exercise.prescribedSets,
                      TrainingPrescriptionValidation.sets(sets, exercise: exercise, maxes: maxes) else { throw TrainingError.invalidPlan }
            }
            let originals = day.exercises.flatMap { exercise in (exercise.prescribedSets ?? []).map { (exercise, $0) } }
            guard Set(originals.map { $0.1.id }).count == originals.count else { throw TrainingError.invalidPlan }
            for log in session.exercises { for set in log.sets {
                guard let prescription = set.prescription else { continue }
                if let original = originals.first(where: { $0.1.id == prescription.id }) {
                    guard prescription == original.1,
                          set.prescribedLoadKg == TrainingLoad.resolve(original.1, exercise: original.0, maxes: maxes, increment: increment) else { throw TrainingError.invalidPlan }
                } else { guard set.isAdditional == true else { throw TrainingError.invalidPlan } }
            } }
        }
    }
}

enum TrainingProgramProtection {
    static func sessions(planID: UUID, week: TrainingWeek, dayID: String, library: TrainingLibrary) -> [TrainingSession] {
        library.sessions.filter { session in
            guard session.planID == planID, session.programWeekID == week.id else { return false }
            if let id = session.prescriptionSnapshot?.day.id ?? session.dayID { return id == dayID }
            // Older V2 archives normally have dayID. An absent ID is matched
            // conservatively by name, never by weekday/date or exercise alone.
            return week.days.contains { $0.id == dayID && EventCoalescer.normalized($0.name) == EventCoalescer.normalized(session.dayName) }
        }
    }
    static func dayIDs(planID: UUID, week: TrainingWeek, library: TrainingLibrary) -> Set<String> {
        Set(week.days.filter { !sessions(planID: planID, week: week, dayID: $0.id, library: library).isEmpty }.map(\.id))
    }
    static func label(planID: UUID, week: TrainingWeek, dayID: String, library: TrainingLibrary) -> String {
        let saved = sessions(planID: planID, week: week, dayID: dayID, library: library)
        if saved.isEmpty { return "DA FARE · Modificabile" }
        return (saved.contains { $0.end == nil } ? "IN CORSO" : "COMPLETATO") + " · Prescrizione protetta"
    }
}

/// activePlanID remains the sole source of truth for both V1 and V2.
enum TrainingPlanSelection {
    static func install(_ plan: TrainingPlan, activate: Bool, library: inout TrainingLibrary) throws {
        var copy = library
        guard copy.canAddPlan, plan.archivedAt == nil, !copy.plans.contains(where: { $0.id == plan.id }) else { throw TrainingError.invalidPlan }
        copy.plans.append(plan)
        if activate { copy.activePlanID = plan.id }
        try copy.validate(); library = copy
    }
    static func activate(planID: UUID, weekID: String? = nil, confirmed: Bool, library: inout TrainingLibrary) throws {
        guard confirmed, let index = library.plans.firstIndex(where: { $0.id == planID }) else { throw TrainingError.invalidPlan }
        var copy = library
        if let weekID { try TrainingProgramEdits.selectWeek(planID: planID, weekID: weekID, library: &copy) }
        copy.plans[index].archivedAt = nil
        copy.activePlanID = planID
        try copy.validate(); library = copy
    }
    static func archive(planID: UUID, confirmed: Bool, library: inout TrainingLibrary, now: Date = Date()) throws {
        guard confirmed, let index = library.plans.firstIndex(where: { $0.id == planID }) else { throw TrainingError.invalidPlan }
        var copy = library
        copy.plans[index].archivedAt = copy.plans[index].archivedAt ?? now
        if copy.activePlanID == planID { copy.activePlanID = nil }
        try copy.validate(); library = copy
    }
    static func makeActiveSession(planID: UUID, dayID: String, expectedWeekID: String?,
                                  eventID: String?, library: TrainingLibrary, now: Date = Date()) throws -> TrainingSession {
        guard let plan = library.activePlan, plan.id == planID, plan.selectedWeekID == expectedWeekID,
              let day = plan.orderedDays.first(where: { $0.id == dayID }) else { throw TrainingError.invalidPlan }
        if let program = plan.program {
            try program.validate()
            guard let week = program.weeks.first(where: { $0.id == plan.selectedWeekID }),
                  plan.payload == program.projection(week) else { throw TrainingError.invalidPlan }
            // V2 failure must never fall through to the legacy session template.
            guard let session = TrainingProgramSession.make(plan: plan, day: day, eventID: eventID,
                increment: library.loadIncrementKg ?? 2.5, now: now) else { throw TrainingError.invalidPlan }
            return TrainingSessionPrefill.applying(to: TrainingEdits.preservingCatalogChoices(in: session, library: library), library: library)
        }
        var session = library.makeSession(plan: plan, day: day, eventID: eventID, now: now)
        session.prescriptionSnapshot = .init(planID: plan.id, planName: plan.payload.name, day: day,
            capturedAt: now, phase: session.phase, programID: nil, weekID: nil, weekNumber: nil,
            weekName: nil, weekNotes: nil, trainingMaxes: nil, loadIncrementKg: nil)
        return session
    }
}
