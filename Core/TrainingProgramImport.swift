import Foundation

/// Separate version dispatch: V1 keeps its original wire schema and legacy corrections.
enum TrainingPDFImport {
    static func parse(_ text: String) throws -> TrainingPlan {
        if text.contains(TrainingGuideImport.workout) {
            guard !text.contains(TrainingPDFFormat.begin), !text.contains(TrainingPDFFormatV2.begin) else { throw TrainingError.invalidPlan }
            return try TrainingGuideImport.parseWorkout(text)
        }
        let markers = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        if markers.contains(where: {
            $0.hasPrefix("PIVOT-WORKOUT-V") && $0 != TrainingPDFFormat.begin && $0 != TrainingPDFFormatV2.begin
        }) { throw TrainingGuideError.unsupported }
        if text.contains(TrainingPDFFormatV2.begin) {
            guard !text.contains(TrainingPDFFormat.begin) else { throw TrainingError.invalidPlan }
            return try TrainingPDFFormatV2.parse(text).plan()
        }
        return TrainingPlan(payload: try TrainingPDFFormat.parse(text), document: nil)
    }
}

enum TrainingPDFFormatV2 {
    static let begin = "PIVOT-WORKOUT-V2"
    static let end = "END-PIVOT-WORKOUT"
    static func parse(_ text: String) throws -> TrainingProgram {
        guard text.utf8.count <= 8 * 1024 * 1024,
              text.components(separatedBy: begin).count == 2,
              text.components(separatedBy: end).count == 2,
              let from = text.range(of: begin), let to = text.range(of: end, range: from.upperBound..<text.endIndex) else { throw TrainingError.invalidPlan }
        let encoded = text[from.upperBound..<to.lowerBound].filter { !$0.isWhitespace }
        guard encoded.count <= 6 * 1024 * 1024, let bytes = Data(base64Encoded: String(encoded)) else { throw TrainingError.invalidPlan }
        try TrainingGuideImport.rejectLegacyMedia(bytes)
        do {
            let program = try JSONDecoder().decode(TrainingProgram.self, from: bytes)
            try program.validate()
            return program
        } catch { throw TrainingError.invalidPlan }
    }
    static func encodedBlock(_ program: TrainingProgram) throws -> String {
        try program.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(program)
        guard bytes.base64EncodedString().count <= 6 * 1024 * 1024 else { throw TrainingError.invalidPlan }
        return begin + "\n" + bytes.base64EncodedString() + "\n" + end
    }
}

enum TrainingSetV2Validation {
    static func valid(_ set: TrainingSet, exercise: TrainingExercise) -> Bool {
        guard TrainingPrescriptionValidation.effort(rpe: set.actualRPE, rir: set.actualRIR),
              [set.leftLoadKg, set.rightLoadKg, set.prescribedLoadKg, set.externalLoadKg].allSatisfy({ $0.map { $0.isFinite && (0...2000).contains($0) } ?? true }),
              [set.leftReps, set.rightReps].allSatisfy({ $0.map { (0...1000).contains($0) } ?? true }),
              set.prescription?.isValid ?? true,
              set.actualSide == nil || (exercise.separateSides == true && !exercise.usesDuration && set.prescription?.sequenceGroupID != nil) else { return false }
        if let p = set.prescription {
            guard set.resolvedKind == p.kind else { return false }
            if exercise.separateSides == true && !exercise.usesDuration {
                guard set.kg == nil, set.reps == nil else { return false }
                if set.performedSide == .left && (set.rightLoadKg != nil || set.rightReps != nil) { return false }
                if set.performedSide == .right && (set.leftLoadKg != nil || set.leftReps != nil) { return false }
            }
            if p.attemptRole == nil { return set.attemptOutcome == nil }
            guard !exercise.usesDuration, exercise.separateSides != true else { return false }
            if set.attemptOutcome == .notAttempted { return p.attemptRole == .thirdAttempt && !set.done }
            if set.done { return set.canComplete(exercise) }
        }
        return set.attemptOutcome == nil || set.prescription?.attemptRole != nil
    }
}

enum TrainingPrescriptionText {
    static func label(_ p: TrainingSetPrescription, exercise: TrainingExercise, loadKg: Double?) -> String {
        var parts = [p.kind.label]
        if p.loadChangeBefore == true { parts.append("cambio carico prima della serie") }
        if let side = p.side { parts.append(side == .left ? "sinistra" : "destra") }
        if let role = p.attemptRole { parts.append(role.rawValue) }
        if let reps = p.targetReps {
            parts.append((p.targetRepMax.map { "\(reps)–\($0)" } ?? "\(reps)") + " rip.")
        }
        if let duration = p.targetDurationSeconds { parts.append("\(duration) s\(exercise.separateSides == true ? " per lato" : "")") }
        if let percent = p.targetPercentOfTrainingMax { parts.append("\(percent.formatted())% TM") }
        if let kg = loadKg ?? p.targetLoadKg { parts.append("\(kg.formatted()) kg") }
        if p.targetLoadKg == nil && p.targetPercentOfTrainingMax == nil { parts.append("carico non prescritto") }
        if let rpe = p.targetRPE { parts.append("RPE " + rpe.formatted() + (p.targetRPEMax.map { "–" + $0.formatted() } ?? "")) }
        if let rir = p.targetRIR { parts.append("RIR " + rir.formatted() + (p.targetRIRMax.map { "–" + $0.formatted() } ?? "")) }
        if let tempo = p.tempo ?? exercise.tempo { parts.append("tempo \(tempo.label)") }
        if let pause = p.movementPauseSeconds ?? exercise.movementPauseSeconds {
            parts.append("pausa nel movimento \(pause.formatted()) s " + (p.movementPausePosition ?? exercise.movementPausePosition ?? ""))
        } else if let position = p.movementPausePosition ?? exercise.movementPausePosition {
            parts.append("pausa nel movimento: \(position) · durata non indicata")
        }
        parts.append("rec. \(p.restSeconds ?? exercise.restSeconds) s")
        if let failure = p.failureRestSeconds { parts.append("cedimento: rec. \(failure) s") }
        if let note = p.note, !note.isEmpty { parts.append(note) }
        if let round = p.roundNumber { parts.append("round \(round), ordine \(p.sequenceOrder ?? 0); recupero a fine round") }
        if let parent = p.dropSetParentSetID { parts.append("drop della serie \(parent.uuidString)") }
        return parts.joined(separator: " · ")
    }

    static func review(_ program: TrainingProgram, increment: Double) -> [String] {
        var lines = ["\(program.weeks.count) settimane · \(program.weeks.reduce(0) { $0 + $1.days.count }) sedute"]
        for key in program.trainingMaxes.keys.sorted() { lines.append("TM iniziale \(key): \(program.trainingMaxes[key]!.formatted()) kg") }
        lines.append("Arrotondamento percentuali: \(increment.formatted()) kg")
        for block in program.blocks ?? [] { lines.append("Blocco \(block.name): " + block.weekIDs.joined(separator: ", ")) }
        for week in program.weeks {
            lines.append("W\(week.weekNumber) · \(week.name) · \(week.phase.label) · \(week.days.count) sedute")
            if let maxes = week.trainingMaxes {
                for key in maxes.keys.sorted() { lines.append("TM W\(week.weekNumber) \(key): \(maxes[key]!.formatted()) kg") }
            }
            if let notes = week.notes { lines.append(notes) }
            for day in week.days {
                let duration = TrainingProgramBudget.minutes(day).map { "stima prudente \($0) min" } ?? "durata non stimabile: reps o durata mancanti"
                lines.append("\(day.name) · \(duration)" + (day.targetDurationMinutes.map { " / budget \($0) min" } ?? ""))
                if let minutes = TrainingProgramBudget.minutes(day), let target = day.targetDurationMinutes, minutes > target {
                    lines.append("Avviso: durata prevista oltre il budget; nessun esercizio viene eliminato.")
                }
                if let phase = day.phase { lines.append("Contesto giornata: \(phase.label)") }
                for exercise in day.exercises {
                    lines.append("\(exercise.name) · \(exercise.sets) serie\(exercise.usesDuration ? " · isometria" : "")\(exercise.separateSides == true ? " · monolaterale" : "")")
                    if !exercise.variantLabel.isEmpty { lines.append("Variante: " + exercise.variantLabel) }
                    if let role = TrainingIdentity.role(exercise), role != .strength { lines.append("Sezione: " + role.rawValue) }
                    for (i, p) in (exercise.prescribedSets ?? []).enumerated() {
                        lines.append("S\(i + 1): " + label(p, exercise: exercise, loadKg: TrainingLoad.resolve(p, exercise: exercise, maxes: program.maxes(for: week), increment: increment)))
                    }
                    if let rule = exercise.progressionRule { lines.append("Double progression \(rule.repMin)–\(rule.repMax) · RIR \(rule.targetRIR.formatted())–\((rule.targetRIRMax ?? rule.targetRIR).formatted()) · incremento da confermare \(rule.loadIncrement.formatted()) kg") }
                }
            }
        }
        return lines
    }
}

struct TrainingCheckpointObservation: Identifiable {
    var id: UUID { self.set.id }
    var sessionID: UUID
    var date: Date
    var weekNumber: Int?
    var set: TrainingSet
    var estimatedMax: Double?
}

enum TrainingCheckpoint {
    static func observations(key: String, planID: UUID, afterWeek: Int, library: TrainingLibrary) -> [TrainingCheckpointObservation] {
        library.sessions.filter { $0.planID == planID && $0.end != nil && ($0.programWeekNumber ?? Int.max) <= afterWeek }
            .sorted { $0.start > $1.start }.flatMap { session in
                session.exercises.filter { $0.skipped != true }.flatMap { log in
                    log.sets.filter { $0.done && $0.skipped != true && ($0.prescription?.trainingMaxKey ?? log.exercise.trainingMaxKey) == key && $0.resolvedKind != .warmup && $0.resolvedKind != .dropSet }
                        .map { TrainingCheckpointObservation(sessionID: session.id, date: session.start, weekNumber: session.programWeekNumber, set: $0,
                                                            estimatedMax: TrainingRecords.maximum($0, exercise: log.exercise)) }
                }
            }
    }
    // Optional conservative proposal, never a write or a prescription of a PR.
    static func proposal(observations: [TrainingCheckpointObservation], current: Double, increment: Double) -> Double? {
        guard current.isFinite, (0.1...2000).contains(current), (0.1...100).contains(increment) else { return nil }
        let eligible = observations.filter { $0.estimatedMax.map { $0.isFinite && $0 > 0 } ?? false }
        let sessions = Dictionary(grouping: eligible, by: \.sessionID)
        var seen = Set<UUID>()
        let recent = eligible.sorted { $0.date > $1.date }
            .filter { seen.insert($0.sessionID).inserted }.prefix(12)
            .compactMap { sessions[$0.sessionID]?.compactMap(\.estimatedMax).max() }
        guard recent.count >= 3 else { return nil }
        let sorted = recent.sorted()
        let center = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[center - 1] + sorted[center]) / 2 : sorted[center]
        let cap = min(2000, current * 1.05)
        let maxSteps = (cap / increment).rounded(.down)
        let steps = min((median * 0.9 / increment).rounded(.toNearestOrAwayFromZero), maxSteps)
        let proposed = steps * increment
        return proposed > current ? proposed : nil
    }
}
