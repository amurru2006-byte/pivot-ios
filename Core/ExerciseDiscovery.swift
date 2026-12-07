import Foundation

enum ExerciseFamily: String, CaseIterable {
    case push = "Spinte", pull = "Tirate", legs = "Gambe", core = "Addome"
    case fullBody = "Corpo intero", mobility = "Mobilità"
}

enum ExercisePosition: String, CaseIterable {
    case floor = "A terra", standing = "In piedi", seated = "Seduto"
    case kneeling = "In ginocchio", bench = "Su panca"
}

enum ExerciseTransition: String, CaseIterable {
    case floorToStanding = "Da terra a in piedi"
}

struct ExerciseSearchState: Equatable {
    var family: ExerciseFamily?
    var equipment: String?
    var position: ExercisePosition?
    var transition: ExerciseTransition?
    var query = ""
    var showsAll = false
    var anchor: String?
    var scrollOffset: Double?

    var hasFilters: Bool { family != nil || equipment != nil || position != nil || transition != nil }
    var showsResults: Bool {
        showsAll || hasFilters || !ExerciseDiscovery.searchKey(query).isEmpty
    }

    mutating func clear(_ filter: Filter) {
        switch filter {
        case .family: family = nil
        case .equipment: equipment = nil
        case .position: position = nil
        case .transition: transition = nil
        }
        anchor = nil
        scrollOffset = nil
    }

    enum Filter { case family, equipment, position, transition }
}

struct ExerciseDiscovery {
    struct Item: Identifiable {
        let id: String
        let exercise: TrainingExercise
        let title: String
        let detail: String
        let group: String?
        let equipment: String?
        let families: Set<ExerciseFamily>
        let positions: Set<ExercisePosition>
        let transitions: Set<ExerciseTransition>
        let searchable: String
    }

    struct Group: Identifiable {
        let id: String
        let title: String
        var choices: [Item]
    }

    let items: [Item]

    init(catalog: [CatalogExercise], known: [TrainingExercise]) {
        let rows = catalog.map { Self.makeItem($0.prescription(), catalog: $0, origin: "catalog") }
        let curated = Self.benchChoices(catalog: catalog)
        // Keep saved prescriptions, even when several share a catalog record.
        // Duplicate rows across weeks collapse only when their identity and variant agree.
        var seen = Set<String>()
        let saved = known.compactMap { exercise -> Item? in
            let item = Self.makeItem(exercise, catalog: ExerciseCatalog.match(exercise, in: catalog), origin: "saved")
            return seen.insert(item.id).inserted ? item : nil
        }
        items = (saved + (curated + rows).filter { seen.insert($0.id).inserted }).sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    private static func benchChoices(catalog: [CatalogExercise]) -> [Item] {
        guard let entry = TrainingIdentity.entries.first(where: { $0.key == "bench_press" }),
              let record = catalog.first(where: { $0.id == entry.catalogID }) else { return [] }
        var exercise = record.prescription()
        exercise.id = entry.key
        exercise.exerciseID = entry.key
        exercise.name = entry.name
        let flat = makeItem(exercise, catalog: record, origin: "curated")
        exercise.variant = TrainingIdentity.inferredVariant("Paused Bench Press", existing: nil)
        return [flat, makeItem(exercise, catalog: record, origin: "curated")]
    }

    func results(_ state: ExerciseSearchState) -> [Group] {
        let words = Self.searchKey(state.query).split(separator: " ").map(String.init)
        var index: [String: Int] = [:]
        var groups: [Group] = []
        for item in items {
            guard state.family.map(item.families.contains) ?? true,
                  state.equipment.map({ $0 == item.equipment }) ?? true,
                  state.position.map(item.positions.contains) ?? true,
                  state.transition.map(item.transitions.contains) ?? true,
                  words.allSatisfy({ item.searchable.contains($0) }) else { continue }
            let id = item.group.map { "group:" + $0 } ?? item.id
            if let position = index[id] {
                groups[position].choices.append(item)
            } else {
                index[id] = groups.count
                groups.append(Group(id: id, title: item.group ?? item.title, choices: [item]))
            }
        }
        return groups
    }

    static func searchKey(_ text: String) -> String {
        EventCoalescer.normalized(text)
            .replacingOccurrences(of: "push ups", with: "push up")
            .replacingOccurrences(of: "pushups", with: "push up")
            .replacingOccurrences(of: "pushup", with: "push up")
            .replacingOccurrences(of: "getup", with: "get up")
    }

    private struct Pilot {
        let title: String
        let group: String
        let aliases: String
        let families: Set<ExerciseFamily>
        let positions: Set<ExercisePosition>
        var transitions: Set<ExerciseTransition> = []
    }

    private static let pilots: [String: Pilot] = [
        "Barbell_Bench_Press_-_Medium_Grip": .init(title: "Panca piana", group: "Panca piana", aliases: "panca bilanciere flat bench press", families: [.push], positions: [.bench]),
        "Leverage_Chest_Press": .init(title: "Chest press a leva", group: "Chest press", aliases: "chest press macchina spinta petto", families: [.push], positions: [.seated]),
        "Machine_Bench_Press": .init(title: "Chest press a pacco pesi", group: "Chest press", aliases: "chest press macchina spinta petto panca alla macchina", families: [.push], positions: [.seated]),
        "Leverage_Shoulder_Press": .init(title: "Shoulder press a leva", group: "Shoulder press", aliases: "shoulder press macchina spinta spalle", families: [.push], positions: [.seated]),
        "Machine_Shoulder_Military_Press": .init(title: "Military press alla macchina", group: "Shoulder press", aliases: "shoulder press macchina spinta spalle", families: [.push], positions: [.seated]),
        "Pushups": .init(title: "Piegamenti classici", group: "Piegamenti", aliases: "piegamenti flessioni push-up classico", families: [.push], positions: [.floor]),
        "Incline_Push-Up": .init(title: "Piegamenti su rialzo", group: "Piegamenti", aliases: "piegamenti flessioni push-up incline mani rialzate rialzo", families: [.push], positions: [.floor]),
        "Kettlebell_Turkish_Get-Up_Lunge_style": .init(title: "Get-up · affondo", group: "Turkish get-up", aliases: "get up turco classico lunge affondo", families: [.fullBody, .core], positions: [.floor, .kneeling, .standing], transitions: [.floorToStanding]),
        "Kettlebell_Turkish_Get-Up_Squat_style": .init(title: "Get-up · squat", group: "Turkish get-up", aliases: "get up turco squat", families: [.fullBody, .core], positions: [.floor, .standing], transitions: [.floorToStanding])
    ]

    private static func makeItem(_ exercise: TrainingExercise, catalog: CatalogExercise?, origin: String) -> Item {
        let catalogID = catalog?.id ?? exercise.catalogID
        let pilot = catalogID.flatMap { pilots[$0] }
        let bench = catalogID == "Barbell_Bench_Press_-_Medium_Grip" || exercise.canonicalID == "bench_press"
        let pausedBench = bench && TrainingGuideVariant(paused: true).matches(exercise)
        let title = pausedBench ? "Panca con fermo" : pilot?.title ?? exercise.name
        let aliases = pausedBench ? "panca piana con fermo paused bench press pausa" : pilot?.aliases ?? ""
        let identity = TrainingIdentity.entry(named: exercise.name) ?? catalogID.flatMap { id in
            TrainingIdentity.entries.first { $0.catalogID == id }
        }
        let identityAliases = identity?.aliases.filter { alias in
            guard let inferred = TrainingIdentity.inferredVariant(alias, existing: nil) else { return true }
            return inferred == exercise.variant
        } ?? []
        let keyText = searchKey([exercise.name, identity?.name ?? "", exercise.variant?.originalImportName ?? "",
                                 identityAliases.joined(separator: " "), catalog?.name ?? "", catalog?.displayName ?? "", aliases,
                                 title, exercise.variantLabel, catalog?.muscleSummary ?? "", catalog?.equipmentLabel ?? ""].joined(separator: " "))
        var positions = pilot?.positions ?? []
        let name = " " + searchKey(exercise.name) + " "
        if name.contains(" standing ") { positions.insert(.standing) }
        if name.contains(" seated ") { positions.insert(.seated) }
        if name.contains(" kneeling ") { positions.insert(.kneeling) }
        if name.contains(" lying ") || name.contains(" floor ") { positions.insert(.floor) }
        let equipment = catalog?.equipment
        let label = equipment.map { ExerciseCatalog.equipmentNames[$0] ?? $0 } ?? ""
        let equipmentDetail = catalogID == "Incline_Push-Up" ? "Corpo libero · rialzo" : label
        let originDetail = origin == "saved" ? "Dalle tue schede o sessioni" : (bench ? (origin == "curated" ? "Identità Pivot" : "Voce del catalogo") : "")
        let detail = [equipmentDetail, originDetail].filter { !$0.isEmpty }.joined(separator: " · ")
        let variant = exercise.variantLabel
        let id = "exercise:" + [exercise.canonicalID, exercise.id, variant]
            .map { "\($0.utf8.count):\($0)" }.joined()
        let group = pilot?.group ?? (bench ? "Panca piana" : nil)
        return Item(id: id, exercise: exercise, title: title, detail: detail, group: group,
                    equipment: equipment, families: pilot?.families ?? classify(exercise, catalog: catalog),
                    positions: positions, transitions: pilot?.transitions ?? [], searchable: keyText)
    }

    private static func classify(_ exercise: TrainingExercise, catalog: CatalogExercise?) -> Set<ExerciseFamily> {
        let name = " " + searchKey(exercise.name) + " "
        let muscles = Set(catalog?.primaryMuscles ?? [])
        var families = Set<ExerciseFamily>()
        if catalog?.category == "stretching" || TrainingIdentity.role(exercise) == .mobility { families.insert(.mobility) }
        if !muscles.isDisjoint(with: ["chest", "triceps"]) ||
            [" press ", " push ", " dip ", " dips "].contains(where: name.contains) { families.insert(.push) }
        if !muscles.isDisjoint(with: ["lats", "middle back", "traps", "biceps", "forearms"]) ||
            [" row ", " pull ", " pulldown ", " chin up "].contains(where: name.contains) { families.insert(.pull) }
        if !muscles.isDisjoint(with: ["quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors"]) { families.insert(.legs) }
        if muscles.contains("abdominals") || name.contains(" plank ") { families.insert(.core) }
        if catalog?.category == "olympic weightlifting" || catalog?.category == "strongman" ||
            [" get up ", " burpee ", " snatch ", " clean ", " carry ", " farmers walk "].contains(where: name.contains) { families.insert(.fullBody) }
        return families
    }
}
