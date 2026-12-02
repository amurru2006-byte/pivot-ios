import Foundation

enum TrainingPatchValue: Codable, Equatable {
    case number(Double), text(String), flag(Bool), null, object([String: TrainingPatchValue])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .flag(value) }
        else if let value = try? c.decode(Double.self), value.isFinite { self = .number(value) }
        else if let value = try? c.decode(String.self) { self = .text(value) }
        else { self = .object(try c.decode([String: TrainingPatchValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .number(let v): try c.encode(v)
        case .text(let v): try c.encode(v)
        case .flag(let v): try c.encode(v)
        case .null: try c.encodeNil()
        case .object(let v): try c.encode(v)
        }
    }
}

struct TrainingProgramPatch: Codable, Equatable {
    var formatVersion: Int = 1
    var programID: UUID
    // SHA-256 of the entire, exact program. formatVersion alone is not a revision.
    var baseProgramVersion: String
    var changes: [Change]
    struct Change: Codable, Equatable {
        var weekNumber: Int
        var dayID: String
        var exerciseID: String
        var occurrenceID: String? = nil
        var setID: UUID? = nil
        // Without setID only ordinary working/back-off sets are selected.
        // Warm-ups, drops and 1RM attempts always require an explicit setID.
        var changes: [String: TrainingPatchValue]
    }
    static let begin = "PIVOT-WORKOUT-PATCH-V1"
    static let end = "END-PIVOT-WORKOUT-PATCH"
    static let maximumBytes = 256_000
    static let fields: Set<String> = ["kind", "targetReps", "targetRepMax", "targetDurationSeconds", "targetLoadKg",
        "targetPercentOfTrainingMax", "trainingMaxKey", "targetRPE", "targetRIR", "targetRPEMax", "targetRIRMax", "restSeconds", "failureRestSeconds",
        "tempo", "movementPauseSeconds", "movementPausePosition", "dropSetParentSetID", "sequenceGroupID",
        "roundNumber", "sequenceOrder", "loadChangeBefore", "side", "attemptRole", "note"]
    static func version(of program: TrainingProgram) throws -> String {
        try program.validate()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return CoachDocumentSource.digest(try encoder.encode(program))
    }
    static func parse(_ text: String) throws -> Self {
        guard text.utf8.count <= maximumBytes else { throw TrainingError.invalidPlan }
        let bytes: Data
        if text.contains(begin) {
            guard text.components(separatedBy: begin).count == 2, text.components(separatedBy: end).count == 2,
                  !text.contains(TrainingPDFFormat.begin), !text.contains(TrainingPDFFormatV2.begin),
                  let a = text.range(of: begin), let b = text.range(of: end, range: a.upperBound..<text.endIndex),
                  let decoded = Data(base64Encoded: String(text[a.upperBound..<b.lowerBound].filter { !$0.isWhitespace })) else { throw TrainingError.invalidPlan }
            bytes = decoded
        } else { bytes = Data(text.utf8) }
        guard CoachJSONIntegrity.hasUniqueObjectKeys(bytes, maximumBytes: maximumBytes),
              let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              Set(root.keys) == ["formatVersion", "programID", "baseProgramVersion", "changes"],
              let rows = root["changes"] as? [[String: Any]], (1...500).contains(rows.count) else { throw TrainingError.invalidPlan }
        for row in rows {
            guard Set(row.keys).isSubset(of: ["weekNumber", "dayID", "exerciseID", "occurrenceID", "setID", "changes"]),
                  Set(["weekNumber", "dayID", "exerciseID", "changes"]).isSubset(of: Set(row.keys)),
                  let changes = row["changes"] as? [String: Any], !changes.isEmpty,
                  Set(changes.keys).isSubset(of: fields) else { throw TrainingError.invalidPlan }
            if let tempo = changes["tempo"] as? [String: Any] {
                guard Set(tempo.keys).isSubset(of: ["eccentricSeconds", "pauseBottomSeconds", "concentricSeconds", "pauseTopSeconds", "concentricExplosive"]) else { throw TrainingError.invalidPlan }
            }
        }
        let patch = try JSONDecoder().decode(Self.self, from: bytes)
        guard patch.formatVersion == 1, patch.baseProgramVersion.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
              patch.changes.allSatisfy({ (1...52).contains($0.weekNumber) && !$0.dayID.isEmpty && $0.dayID.count <= 500 && !$0.exerciseID.isEmpty && $0.exerciseID.count <= 500 && ($0.occurrenceID?.count ?? 0) <= 500 }) else { throw TrainingError.invalidPlan }
        return patch
    }
    func encodedBlock() throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(self)
        _ = try Self.parse(String(decoding: bytes, as: UTF8.self))
        let result = Self.begin + "\n" + bytes.base64EncodedString() + "\n" + Self.end
        guard result.utf8.count <= Self.maximumBytes else { throw TrainingError.invalidPlan }
        return result
    }
    struct Preview: Equatable {
        let original: TrainingProgram
        let proposed: TrainingProgram
        let lines: [String]
    }
    func preview(planID: UUID, library: TrainingLibrary) throws -> Preview {
        guard let original = library.plans.first(where: { $0.id == planID })?.program,
              original.id == programID, try Self.version(of: original) == baseProgramVersion,
              formatVersion == 1, (1...500).contains(changes.count) else { throw TrainingError.invalidPlan }
        var proposed = original, touched = Set<String>(), lines: [String] = []
        for change in changes {
            if case .object(let tempo)? = change.changes["tempo"] {
                guard Set(tempo.keys).isSubset(of: ["eccentricSeconds", "pauseBottomSeconds", "concentricSeconds", "pauseTopSeconds", "concentricExplosive"]) else { throw TrainingError.invalidPlan }
            }
            guard let wi = original.weeks.firstIndex(where: { $0.weekNumber == change.weekNumber }),
                  let di = original.weeks[wi].days.firstIndex(where: { $0.id == change.dayID }),
                  !TrainingProgramProtection.dayIDs(planID: planID, week: original.weeks[wi], library: library).contains(change.dayID),
                  !change.changes.isEmpty, Set(change.changes.keys).isSubset(of: Self.fields) else { throw TrainingError.invalidPlan }
            let candidates = original.weeks[wi].days[di].exercises.indices.filter {
                let e = original.weeks[wi].days[di].exercises[$0]
                return e.canonicalID == change.exerciseID && (change.occurrenceID == nil || e.id == change.occurrenceID)
            }
            guard candidates.count == 1 else { throw TrainingError.invalidPlan }
            let ei = candidates[0], exercise = original.weeks[wi].days[di].exercises[ei]
            guard let sets = exercise.prescribedSets else { throw TrainingError.invalidPlan }
            let selected = sets.indices.filter { i in change.setID.map { sets[i].id == $0 } ?? [.working, .backoff].contains(sets[i].kind) }
            guard !selected.isEmpty else { throw TrainingError.invalidPlan }
            for si in selected {
                let old = sets[si], key = "\(change.weekNumber):\(change.dayID):\(exercise.id):\(old.id)"
                guard touched.insert(key).inserted else { throw TrainingError.invalidPlan }
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                var object = try JSONDecoder().decode([String: TrainingPatchValue].self, from: encoder.encode(old))
                for (field, value) in change.changes { if value == .null { object.removeValue(forKey: field) } else { object[field] = value } }
                let updated = try JSONDecoder().decode(TrainingSetPrescription.self, from: encoder.encode(object))
                guard updated.id == old.id, updated.isValid else { throw TrainingError.invalidPlan }
                proposed.weeks[wi].days[di].exercises[ei].prescribedSets![si] = updated
                if updated != old {
                    let prefix = "W\(change.weekNumber) · \(original.weeks[wi].days[di].name) · \(exercise.name) · S\(si + 1)"
                    lines.append(prefix + "\n" + TrainingPrescriptionText.label(old, exercise: exercise, loadKg: TrainingLoad.resolve(old, exercise: exercise, maxes: original.maxes(for: original.weeks[wi]), increment: library.loadIncrementKg ?? 2.5))
                        + "\n→ " + TrainingPrescriptionText.label(updated, exercise: exercise, loadKg: TrainingLoad.resolve(updated, exercise: exercise, maxes: original.maxes(for: original.weeks[wi]), increment: library.loadIncrementKg ?? 2.5)))
                }
            }
        }
        guard !lines.isEmpty else { throw TrainingError.invalidPlan }
        try proposed.validate()
        return .init(original: original, proposed: proposed, lines: lines)
    }
    func apply(planID: UUID, expected: Preview, confirmed: Bool, library: inout TrainingLibrary, now: Date = Date()) throws {
        guard confirmed, try preview(planID: planID, library: library) == expected else { throw TrainingError.invalidPlan }
        try TrainingProgramEdits.revise(planID: planID, expected: expected.original, program: expected.proposed, library: &library, now: now)
    }
}
