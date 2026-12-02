import Foundation

/// Technique belongs to a prescription/session, never to the movement's identity.
struct TrainingVariant: Codable, Equatable {
    var barPosition: String? = nil
    var pauseEnabled: Bool? = nil
    var pauseSeconds: Double? = nil
    var pausePosition: String? = nil
    var laterality: String? = nil
    var grip: String? = nil
    var stance: String? = nil
    var tempo: TrainingTempo? = nil
    var externalLoadKg: Double? = nil
    var executionNotes: String? = nil
    var originalImportName: String? = nil
    var isValid: Bool {
        [barPosition, pausePosition, laterality, grip, stance].allSatisfy { ($0?.count ?? 0) <= 200 }
            && (executionNotes?.count ?? 0) <= 2000 && (originalImportName?.count ?? 0) <= 500
            && (pauseSeconds.map { $0.isFinite && (0...60).contains($0) } ?? true)
            && (externalLoadKg.map { $0.isFinite && (0...2000).contains($0) } ?? true)
            && (tempo?.isValid ?? true) && !(pauseEnabled == false && pauseSeconds != nil)
    }
    var label: String {
        var parts: [String] = []
        if let barPosition { parts.append(barPosition == "highBar" ? "High Bar" : barPosition) }
        if let stance { parts.append(stance) }
        if pauseEnabled == true {
            parts.append("Paused" + (pausePosition.map { " · " + $0 } ?? "") + (pauseSeconds.map { " · \($0.formatted()) s" } ?? " · durata non indicata"))
        }
        if let laterality { parts.append(laterality) }
        if let grip { parts.append(grip) }
        if let tempo { parts.append("Tempo " + tempo.label) }
        if let externalLoadKg { parts.append("Zavorra \(externalLoadKg.formatted()) kg") }
        if let executionNotes { parts.append(executionNotes) }
        return parts.joined(separator: " · ")
    }
}

enum TrainingActivityRole: String, Codable, CaseIterable { case warmup, mobility, activation, strength }

enum TrainingIdentity {
    struct Entry {
        let key: String
        let name: String
        let catalogID: String?
        let aliases: [String]
        var role: TrainingActivityRole? = nil
    }
    // Exact aliases only. RDL, assisted pull-ups and lat machine are never merged.
    static let entries: [Entry] = [
        .init(key: "barbell_squat", name: "Barbell Squat", catalogID: "Barbell_Squat", aliases: ["High Bar Squat", "Paused High Bar Squat"]),
        .init(key: "bench_press", name: "Bench Press", catalogID: "Barbell_Bench_Press_-_Medium_Grip", aliases: ["Paused Bench Press"]),
        .init(key: "deadlift", name: "Deadlift", catalogID: "Barbell_Deadlift", aliases: ["Conventional Deadlift", "Paused Conventional Deadlift"]),
        .init(key: "leg_extensions", name: "Leg Extensions", catalogID: "Leg_Extensions", aliases: ["Single-Leg Leg Extension", "Single-Leg Leg Extension - Heavy + Slow Drop"]),
        .init(key: "calf_raises", name: "Calf Raises", catalogID: "Standing_Calf_Raises", aliases: ["Calf Raise"]),
        .init(key: "plank", name: "Plank", catalogID: "Plank", aliases: ["Weighted Plank"]),
        .init(key: "dumbbell_incline_press", name: "Dumbbell Incline Press", catalogID: "Incline_Dumbbell_Press", aliases: ["Incline Dumbbell Press"]),
        .init(key: "hammer_curls", name: "Hammer Curls", catalogID: "Hammer_Curls", aliases: ["Hammer Curl"]),
        .init(key: "cable_tricep_pushdown_rope", name: "Cable Tricep Pushdown (Rope)", catalogID: "Triceps_Pushdown_-_Rope_Attachment", aliases: ["Cable Tricep Pushdown", "Tricep Pushdown"]),
        .init(key: "seated_leg_curl", name: "Seated Leg Curl", catalogID: "Seated_Leg_Curl", aliases: []),
        .init(key: "machine_low_row", name: "Machine Low Row", catalogID: nil, aliases: []),
        .init(key: "machine_rear_delt", name: "Machine Rear Delt", catalogID: nil, aliases: []),
        .init(key: "dumbbell_lateral_raise", name: "Dumbbell Lateral Raise", catalogID: "Side_Lateral_Raise", aliases: []),
        .init(key: "face_pull", name: "Face Pull", catalogID: "Face_Pull", aliases: []),
        .init(key: "cable_crunch", name: "Cable Crunch", catalogID: "Cable_Crunch", aliases: []),
        .init(key: "chest_supported_row", name: "Chest-Supported Row", catalogID: "Pivot_Chest_Supported_Row", aliases: []),
        .init(key: "preacher_curl", name: "Preacher Curl", catalogID: "Preacher_Curl", aliases: []),
        .init(key: "back_extension", name: "Back Extension", catalogID: "Hyperextensions_Back_Extensions", aliases: []),
        .init(key: "farmer_walk", name: "Farmer Walk", catalogID: "Farmers_Walk", aliases: ["Farmer Carry", "Farmer's Walk"]),
        .init(key: "get_ups_90_90", name: "90/90 Get Ups", catalogID: "Pivot_90_90_Get_Ups", aliases: [], role: .mobility),
        .init(key: "ankle_rocks", name: "Ankle Rocks", catalogID: "Pivot_Ankle_Rocks", aliases: [], role: .mobility),
        .init(key: "thoracic_rotation_lunge", name: "Thoracic Rotation Stretch (Lunge)", catalogID: "Pivot_Thoracic_Rotation_in_Lunge", aliases: ["Thoracic Rotation Stretch", "Thoracic Rotation in Lunge"], role: .mobility),
        .init(key: "shoulder_cars", name: "Shoulder CARs", catalogID: "Pivot_Shoulder_CARs", aliases: [], role: .mobility),
        .init(key: "scapula_push_ups", name: "Scapula Push Ups", catalogID: "Pivot_Scapula_Push_Ups", aliases: ["Scapular Push-Up", "Scapular Push Up"], role: .activation),
        .init(key: "serratus_wall_slide", name: "Serratus Wall Slide", catalogID: "Pivot_Serratus_Wall_Slide", aliases: [], role: .activation),
        .init(key: "bodyweight_squat", name: "Bodyweight Squat", catalogID: "Bodyweight_Squat", aliases: ["Paused Bodyweight Squat"], role: .warmup),
        .init(key: "hip_hinge_drill", name: "Hip Hinge Drill", catalogID: "Pivot_Hip_Hinge_Drill", aliases: [], role: .activation)
    ]
    static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    static func entry(named name: String) -> Entry? {
        let key = normalized(name)
        return entries.first { normalized($0.name) == key || $0.aliases.contains { normalized($0) == key } }
    }
    static func allExercises(_ library: TrainingLibrary) -> [TrainingExercise] {
        library.sessions.flatMap(\.exercises).map(\.exercise) + library.plans.flatMap { plan in
            (plan.program?.weeks.flatMap(\.days) ?? plan.payload.days).flatMap(\.exercises)
        }
    }
    static func same(_ a: TrainingExercise, _ b: TrainingExercise) -> Bool {
        if a.exerciseID != nil || b.exerciseID != nil { return a.canonicalID == b.canonicalID }
        return a.id == b.id
    }
    static func role(_ exercise: TrainingExercise) -> TrainingActivityRole? {
        exercise.activityRole ?? entry(named: exercise.name)?.role
    }
    static func inferredVariant(_ name: String, existing: TrainingVariant?) -> TrainingVariant? {
        guard entry(named: name) != nil else { return existing }
        var v = existing ?? .init()
        let key = normalized(name)
        if key.contains("high bar") && v.barPosition == nil { v.barPosition = "highBar" }
        if key.contains("conventional") && v.stance == nil { v.stance = "conventional" }
        if key.contains("single-leg") && v.laterality == nil { v.laterality = "unilateral" }
        if key.hasPrefix("paused ") && v.pauseEnabled == nil { v.pauseEnabled = true }
        // Alias says paused/slow/weighted, but it does NOT specify seconds or kg.
        if key.contains("slow drop") && v.executionNotes == nil { v.executionNotes = "Heavy + Slow Drop · tempo non specificato nel nome" }
        if key == "weighted plank" && v.executionNotes == nil { v.executionNotes = "Zavorra: valore da registrare per serie" }
        if key.contains("rope") && v.grip == nil { v.grip = "rope" }
        if v != TrainingVariant() { return v }
        return existing
    }
    struct Match: Identifiable {
        var id: String { occurrenceID + "|" + sourceName + "|" + target.variantLabel }
        let occurrenceID: String
        let sourceName: String
        let target: TrainingExercise
        let ambiguous: Bool
        var summary: String {
            "\(sourceName) → \(target.name)\nID: \(target.canonicalID)\n" + (target.variantLabel.isEmpty ? "" : "Variante: \(target.variantLabel)\n")
                + (ambiguous ? "Corrispondenza ambigua: mantenuto distinto" : "Storico esistente preservato")
        }
    }
    static func match(_ original: TrainingExercise, library: TrainingLibrary, overrideID: String? = nil) -> Match {
        let known = allExercises(library)
        var result = original
        let explicit = overrideID ?? original.exerciseID
        let explicitEntry = entries.first { $0.key == explicit || ($0.catalogID != nil && $0.catalogID == explicit) }
        let entry = explicitEntry ?? entry(named: original.name) ?? entries.first { $0.catalogID != nil && $0.catalogID == original.catalogID }
        let catalogCandidates = original.catalogID.map { catalogID in known.filter { $0.catalogID == catalogID } } ?? []
        let catalogIdentity = explicit == nil && entry == nil && Set(catalogCandidates.map(\.canonicalID)).count == 1 ? catalogCandidates.first : nil
        let exactID = explicit.flatMap { id in known.first { $0.canonicalID == id } } ?? catalogIdentity
        var ambiguous = entry == nil && explicit == nil && Set(catalogCandidates.map(\.canonicalID)).count > 1
        if let exactID {
            result.exerciseID = exactID.canonicalID; result.name = exactID.name
            result.catalogID = exactID.catalogID ?? original.catalogID
        } else if let entry, overrideID == nil {
            var candidates = known.filter { normalized($0.name) == normalized(entry.name) }
            if candidates.isEmpty && ["scapula_push_ups", "cable_tricep_pushdown_rope"].contains(entry.key) {
                candidates = known.filter { original in entry.aliases.contains { normalized($0) == normalized(original.name) } }
            }
            if candidates.isEmpty, let catalogID = entry.catalogID {
                candidates = known.filter { $0.catalogID == catalogID }
            }
            let ids = Set(candidates.map(\.canonicalID))
            if ids.count > 1 { ambiguous = true }
            else {
                // An existing canonical ID always wins over a new default ID.
                let declaredCanonical = normalized(original.name) == normalized(entry.name) ? explicit : nil
                result.exerciseID = candidates.first?.canonicalID ?? explicitEntry?.key ?? declaredCanonical ?? entry.key
                result.name = entry.key == "scapula_push_ups" ? candidates.first?.name ?? entry.name : entry.name
                result.catalogID = candidates.first?.catalogID ?? original.catalogID ?? entry.catalogID
            }
        } else if let overrideID { result.exerciseID = overrideID }
        if !ambiguous {
            let sourceEntry = self.entry(named: original.name)
            let targetEntry = self.entry(named: result.name) ?? entries.first { $0.catalogID != nil && $0.catalogID == result.catalogID }
            result.variant = sourceEntry?.key == targetEntry?.key ? inferredVariant(original.name, existing: original.variant) : original.variant
            if result.name != original.name {
                var variant = result.variant ?? .init(); variant.originalImportName = original.variant?.originalImportName ?? original.name
                result.variant = variant
            }
            result.activityRole = original.activityRole ?? targetEntry?.role
        }
        return .init(occurrenceID: original.id, sourceName: original.name, target: result, ambiguous: ambiguous)
    }
    static func review(_ program: TrainingProgram, library: TrainingLibrary) -> [Match] {
        var seen = Set<String>()
        return program.weeks.flatMap(\.days).flatMap(\.exercises).filter { seen.insert($0.id + "|" + $0.name + "|" + $0.variantLabel).inserted }
            .map { match($0, library: library) }
    }
    static func normalizedProgram(_ program: TrainingProgram, library: TrainingLibrary, overrides: [String: String] = [:]) throws -> TrainingProgram {
        var result = program
        for wi in result.weeks.indices { for di in result.weeks[wi].days.indices {
            for ei in result.weeks[wi].days[di].exercises.indices {
                let e = result.weeks[wi].days[di].exercises[ei]
                var target = match(e, library: library, overrideID: overrides[e.id]).target
                target.tempo = target.tempo ?? target.variant?.tempo
                target.movementPauseSeconds = target.movementPauseSeconds ?? target.variant?.pauseSeconds
                target.movementPausePosition = target.movementPausePosition ?? target.variant?.pausePosition
                if target.variant?.laterality == "unilateral" { target.separateSides = true }
                if entry(named: target.name)?.key == "plank" { target.isometric = true }
                if normalized(e.name) == "weighted plank" { target.weightedHold = true }
                result.weeks[wi].days[di].exercises[ei] = target
            }
        } }
        for wi in result.weeks.indices { for di in result.weeks[wi].days.indices {
            for ei in result.weeks[wi].days[di].exercises.indices {
                let cleaned = TrainingCoachNotes.visible(result.weeks[wi].days[di].exercises[ei], program: result)
                result.weeks[wi].days[di].exercises[ei].coachNotes = cleaned
            }
        } }
        try result.validate(); return result
    }
    /// Explicit opt-in for a single recorded session. No set, timestamp, note or timing changes.
    static func migrating(_ expected: TrainingSession, library: TrainingLibrary, confirmed: Bool) throws -> TrainingLibrary {
        guard confirmed, let index = library.sessions.firstIndex(where: { $0.id == expected.id }),
              library.sessions[index] == expected, expected.end != nil else { throw TrainingError.invalidPlan }
        var copy = library
        for ei in expected.exercises.indices {
            let original = expected.exercises[ei].exercise
            let resolved = match(original, library: library)
            guard !resolved.ambiguous else { throw TrainingError.invalidPlan }
            // Preserve execution flags and all legacy prescription/snapshot fields.
            copy.sessions[index].exercises[ei].exercise = resolved.target
        }
        try copy.validate(); return copy
    }
}
