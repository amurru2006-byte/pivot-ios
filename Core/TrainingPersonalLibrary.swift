import Foundation

struct TrainingCatalogChoice: Codable, Equatable {
    struct Key: Codable, Hashable {
        let canonicalID: String
        let variant: String

        init(_ exercise: TrainingExercise) {
            canonicalID = exercise.canonicalID
            var technique = TrainingIdentity.inferredVariant(exercise.name, existing: exercise.variant) ?? .init()
            technique.originalImportName = nil
            technique.tempo = exercise.tempo ?? technique.tempo
            if exercise.separateSides == true { technique.laterality = technique.laterality ?? "unilateral" }
            if exercise.movementPauseSeconds != nil || exercise.movementPausePosition != nil { technique.pauseEnabled = true }
            technique.pauseSeconds = exercise.movementPauseSeconds ?? technique.pauseSeconds
            technique.pausePosition = exercise.movementPausePosition ?? technique.pausePosition
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            variant = technique == .init() ? "" : (try? encoder.encode(technique)).map(CoachDocumentSource.digest) ?? ""
        }
    }

    let key: Key
    let catalogID: String
    var isValid: Bool {
        (1...500).contains(key.canonicalID.count) && (key.variant.isEmpty || TrainingGuideAsset.validID(key.variant))
            && (1...500).contains(catalogID.count)
    }
}

enum TrainingPersonalLibrary {
    struct Movement: Identifiable {
        let exercise: TrainingExercise
        let occurrences: [TrainingExercise]
        let ambiguous: Bool
        var id: String { exercise.canonicalID }
        var searchText: String {
            TrainingIdentity.normalized(occurrences.flatMap { [$0.name, $0.variantLabel, $0.variant?.originalImportName ?? ""] }.joined(separator: " "))
        }
    }

    static func movements(in library: TrainingLibrary) -> [Movement] {
        let plans = (library.activePlan.map { [$0] } ?? []) + library.plans.filter { $0.id != library.activePlanID }
        let prescribed = plans.flatMap { ($0.program?.weeks.flatMap(\.days) ?? $0.orderedDays).flatMap(\.exercises) }
        let recorded = library.sessions.sorted { $0.start < $1.start }.flatMap { $0.exercises.map(\.exercise) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let exercises = prescribed + recorded
        let groups = Dictionary(grouping: exercises, by: \.canonicalID)
        var byName: [String: Set<String>] = [:]
        var byCatalog: [String: Set<String>] = [:]
        for exercise in exercises {
            let name = TrainingIdentity.entry(named: exercise.name)?.key ?? TrainingIdentity.normalized(exercise.name)
            byName[name, default: []].insert(exercise.canonicalID)
            if let catalog = exercise.catalogID { byCatalog[catalog, default: []].insert(exercise.canonicalID) }
        }
        var seen = Set<String>()
        return exercises.compactMap { exercise in
            let id = exercise.canonicalID
            guard seen.insert(id).inserted, let occurrences = groups[id] else { return nil }
            let ambiguous = occurrences.contains { candidate in
                let name = TrainingIdentity.entry(named: candidate.name)?.key ?? TrainingIdentity.normalized(candidate.name)
                return (byName[name]?.count ?? 0) > 1 || candidate.catalogID.map { (byCatalog[$0]?.count ?? 0) > 1 } == true
            }
            return Movement(exercise: exercise, occurrences: occurrences, ambiguous: ambiguous)
        }
    }

    static func tip(for exercise: TrainingExercise, in library: TrainingLibrary, values: [String: String]? = nil) -> String? {
        let tips = values ?? library.tips
        if let direct = tips[exercise.canonicalID] { return direct }
        let all = TrainingIdentity.allExercises(library) + [exercise]
        let occurrenceIDs = Set(all.filter { $0.canonicalID == exercise.canonicalID }.map(\.id))
        let contested = Set(all.filter { $0.canonicalID != exercise.canonicalID }.flatMap { [$0.id, $0.canonicalID] })
        let alternatives = Set(occurrenceIDs.subtracting(contested).compactMap { tips[$0] }.filter { !$0.isEmpty })
        if alternatives.count == 1 { return alternatives.first }
        return contested.contains(exercise.id) ? nil : tips[exercise.id]
    }

    static func guidePreviewAssets(for exercise: TrainingExercise, in library: TrainingGuideLibrary?) -> [TrainingGuideAsset] {
        guard let library, let guide = library.guide(for: exercise),
              guide.key.variant != nil || TrainingCatalogChoice.Key(exercise).variant.isEmpty else { return [] }
        let assets = (guide.media ?? []).compactMap { library.assets[$0.assetID] }
        return assets.filter { $0.kind != .gif } + assets.filter { $0.kind == .gif }
    }

    static func catalogID(for exercise: TrainingExercise, in library: TrainingLibrary) -> String? {
        let key = TrainingCatalogChoice.Key(exercise)
        if let choice = library.catalogChoices?.first(where: { $0.key == key }) { return choice.catalogID }
        if let explicit = exercise.catalogID { return explicit }
        let available = Set(TrainingIdentity.allExercises(library).filter {
            $0.canonicalID == exercise.canonicalID && $0.catalogID != nil && TrainingCatalogChoice.Key($0) == key
        }.compactMap(\.catalogID))
        return available.count == 1 ? available.first : nil
    }

    static func associate(_ exercise: TrainingExercise, catalogID: String, library: inout TrainingLibrary) throws {
        var copy = library
        let key = TrainingCatalogChoice.Key(exercise)
        guard TrainingIdentity.allExercises(library).contains(where: { $0.canonicalID == exercise.canonicalID })
        else { throw TrainingError.invalidPlan }
        var choices = (copy.catalogChoices ?? []).filter { $0.key != key }
        choices.append(.init(key: key, catalogID: catalogID))
        copy.catalogChoices = choices
        try copy.validate()
        library = copy
    }
}
