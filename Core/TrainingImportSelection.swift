import Foundation

enum TrainingImportSelection {
    enum Decision: Equatable {
        case useExisting(UUID)
        case update(UUID)
        case distinct
    }

    struct Match: Identifiable {
        let plan: TrainingPlan
        let sameContent: Bool
        var id: UUID { plan.id }
    }

    private struct Content: Encodable {
        let payload: TrainingPlanPayload?
        let program: TrainingProgram?
        let guides: TrainingGuideChanges?
    }

    static func fingerprint(_ plan: TrainingPlan) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let content = Content(payload: plan.program == nil ? plan.payload : nil,
                              program: plan.program, guides: plan.pendingGuideChanges)
        return CoachDocumentSource.digest(try encoder.encode(content))
    }

    static func matches(_ source: TrainingPlan, library: TrainingLibrary) -> [Match] {
        let digest = source.importFingerprint ?? (try? fingerprint(source))
        return library.plans.compactMap { plan in
            let exact = digest != nil && (
                plan.importFingerprint == digest ||
                (plan.importFingerprint == nil && (try? fingerprint(plan)) == digest)
            )
            let sameProgram: Bool
            if let program = source.program {
                sameProgram = (plan.sourceProgramID ?? plan.program?.id) == (source.sourceProgramID ?? program.id)
            } else {
                sameProgram = plan.program == nil
                    && TrainingIdentity.normalized(plan.payload.name) == TrainingIdentity.normalized(source.payload.name)
                    && Set(plan.payload.days.map(\.id)) == Set(source.payload.days.map(\.id))
            }
            return exact || sameProgram ? Match(plan: plan, sameContent: exact) : nil
        }
    }

    /// Returns the selected record without changing activation or touching sessions.
    static func save(_ source: TrainingPlan, decision: Decision, library: inout TrainingLibrary) throws -> UUID {
        var copy = library
        var plan = source
        plan.pendingPDFData = nil
        plan.pendingGuideChanges = nil
        let existing = matches(source, library: library)
        switch decision {
        case .useExisting(let id):
            guard existing.contains(where: { $0.id == id }) else { throw TrainingError.invalidPlan }
            return id
        case .distinct:
            if let sourceProgram = source.program {
                plan.sourceProgramID = source.sourceProgramID ?? sourceProgram.id
                if copy.plans.contains(where: { $0.program?.id == sourceProgram.id }) {
                    var program = sourceProgram
                    program.id = UUID()
                    plan.program = program
                }
            }
            try TrainingPlanSelection.install(plan, activate: false, library: &copy)
        case .update(let id):
            guard existing.contains(where: { $0.id == id }),
                  let index = copy.plans.firstIndex(where: { $0.id == id }) else { throw TrainingError.invalidPlan }
            let previous = copy.plans[index]
            if var proposed = plan.program, let original = previous.program {
                proposed.id = original.id
                proposed.trainingMaxes = original.trainingMaxes
                proposed.trainingMaxRevisions = original.trainingMaxRevisions
                let oldWeeks = Dictionary(uniqueKeysWithValues: original.weeks.map { ($0.id, $0) })
                for wi in proposed.weeks.indices {
                    guard let old = oldWeeks[proposed.weeks[wi].id] else { throw TrainingError.invalidPlan }
                    proposed.weeks[wi].trainingMaxes = old.trainingMaxes
                    let ids = TrainingProgramProtection.dayIDs(planID: id, week: old, library: copy)
                    for saved in old.days where ids.contains(saved.id) {
                        guard let di = proposed.weeks[wi].days.firstIndex(where: { $0.id == saved.id }) else {
                            throw TrainingError.invalidPlan
                        }
                        proposed.weeks[wi].days[di] = saved
                    }
                }
                try TrainingProgramEdits.revise(planID: id, expected: original, program: proposed, library: &copy)
            } else {
                guard plan.program == nil && previous.program == nil else { throw TrainingError.invalidPlan }
                var payload = plan.payload
                let sessions = copy.sessions.filter { $0.planID == id }
                for day in previous.payload.days {
                    let protected = sessions.contains { session in
                        if let dayID = session.prescriptionSnapshot?.day.id ?? session.dayID { return dayID == day.id }
                        return TrainingIdentity.normalized(session.dayName) == TrainingIdentity.normalized(day.name)
                    }
                    if protected {
                        guard let di = payload.days.firstIndex(where: { $0.id == day.id }),
                              TrainingPhase.resolved(plan: payload, day: day) == TrainingPhase.resolved(plan: previous.payload, day: day)
                        else { throw TrainingError.invalidPlan }
                        payload.days[di] = day
                    }
                }
                try TrainingEdits.revise(planID: id, payload: payload, note: "Aggiornamento da PDF", library: &copy)
            }
            copy.plans[index].document = plan.document ?? previous.document
            copy.plans[index].importFingerprint = plan.importFingerprint
            copy.plans[index].sourceProgramID = previous.sourceProgramID ?? plan.program?.id
            plan.id = id
        }
        try copy.validate()
        library = copy
        return plan.id
    }
}
