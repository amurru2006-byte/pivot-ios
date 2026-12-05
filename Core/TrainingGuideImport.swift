import Foundation

struct TrainingWorkoutV3: Codable {
    var formatVersion: Int = 3
    var program: TrainingProgram
    var guideChanges: TrainingGuideChanges?
}

struct TrainingGuidePatch: Codable {
    var formatVersion: Int = 1
    var changes: TrainingGuideChanges
}

enum TrainingGuideImport {
    static let workout = "PIVOT-WORKOUT-V3"
    static let patch = "PIVOT-GUIDES-PATCH-V1"
    static let workoutEnd = "END-PIVOT-WORKOUT"
    static let patchEnd = "END-PIVOT-GUIDES-PATCH"
    static let maximumTextBytes = 8 * 1024 * 1024

    static func parseWorkout(_ text: String) throws -> TrainingPlan {
        let data = try extract(text, begin: workout, end: workoutEnd)
        let object = try json(data)
        try keys(object, ["formatVersion","program","guideChanges"])
        guard let program = object["program"] as? [String: Any] else { throw TrainingGuideError.invalid }
        try rejectLegacyMedia(program)
        if let changes = object["guideChanges"], !(changes is NSNull) { try validateShape(changes) }
        let decoded = try JSONDecoder().decode(TrainingWorkoutV3.self, from: data)
        guard decoded.formatVersion == 3 else { throw TrainingGuideError.unsupported }
        try decoded.program.validate()
        if let changes = decoded.guideChanges {
            guard changes.remove?.isEmpty ?? true else { throw TrainingGuideError.invalid }
            _ = try changes.validate(known: exercises(decoded.program), existing: nil, fullDecode: true)
        }
        var plan = try decoded.program.plan()
        plan.pendingGuideChanges = decoded.guideChanges
        return plan
    }

    static func parsePatch(_ text: String) throws -> TrainingGuideChanges {
        let data = try extract(text, begin: patch, end: patchEnd)
        let object = try json(data)
        try keys(object, ["formatVersion","changes"])
        guard let changes = object["changes"] else { throw TrainingGuideError.invalid }
        try validateShape(changes)
        let decoded = try JSONDecoder().decode(TrainingGuidePatch.self, from: data)
        guard decoded.formatVersion == 1 else { throw TrainingGuideError.unsupported }
        for item in decoded.changes.assets ?? [] where !item.asset.verified(item.bytes, decode: true) {
            throw TrainingGuideError.invalidMedia
        }
        return decoded.changes
    }

    static func block<T: Encodable>(_ value: T, begin: String, end: String) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return begin + "\n" + (try encoder.encode(value)).base64EncodedString() + "\n" + end
    }

    static func exercises(_ program: TrainingProgram) -> [TrainingExercise] {
        program.weeks.flatMap(\.days).flatMap(\.exercises)
    }

    /// The existing Identity review may preserve an older ID. Carry guide keys
    /// through the same review, but never silently guess between split mappings.
    static func remap(_ changes: TrainingGuideChanges, from: TrainingProgram, to: TrainingProgram) throws -> TrainingGuideChanges {
        let source = exercises(from), target = exercises(to)
        guard source.count == target.count, zip(source, target).allSatisfy({ $0.0.id == $0.1.id }) else {
            throw TrainingGuideError.wrongExercise
        }
        var remapped = changes
        remapped.guides = try changes.guides.map { guide in
            let matches = zip(source, target).filter { old, _ in
                old.canonicalID == guide.key.exerciseID && (guide.key.variant?.matches(old) ?? true)
            }
            let ids = Set(matches.map { $0.1.canonicalID })
            guard ids.count == 1, let id = ids.first else { throw TrainingGuideError.wrongExercise }
            var value = guide
            value.key.exerciseID = id
            return value
        }
        return remapped
    }

    static func rejectLegacyMedia(_ value: Any) throws {
        if let dictionary = value as? [String: Any] {
            for (key, child) in dictionary {
                // Older DTOs are permissive for compatibility, but never silently drop guide/media extensions.
                let lower = key.lowercased()
                if lower.contains("guide") || lower.contains("media") || lower.contains("gif")
                    || lower.contains("image") || lower.contains("asset") || lower.contains("attachment") {
                    throw TrainingGuideError.unsupported
                }
                try rejectLegacyMedia(child)
            }
        } else if let list = value as? [Any] {
            for child in list { try rejectLegacyMedia(child) }
        }
    }

    static func rejectLegacyMedia(_ data: Data) throws { try rejectLegacyMedia(try json(data) as Any) }

    private static func extract(_ text: String, begin: String, end: String) throws -> Data {
        guard text.utf8.count <= maximumTextBytes,
              text.components(separatedBy: begin).count == 2, text.components(separatedBy: end).count == 2,
              let from = text.range(of: begin), let to = text.range(of: end, range: from.upperBound..<text.endIndex) else {
            throw TrainingGuideError.invalid
        }
        let encoded = text[from.upperBound..<to.lowerBound].filter { !$0.isWhitespace }
        guard encoded.count <= 6 * 1024 * 1024, let data = Data(base64Encoded: String(encoded)) else {
            throw TrainingGuideError.invalid
        }
        return data
    }

    private static func json(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TrainingGuideError.invalid }
        return object
    }

    private static func keys(_ object: [String: Any], _ allowed: Set<String>) throws {
        guard Set(object.keys).isSubset(of: allowed) else { throw TrainingGuideError.unsupported }
    }

    private static func rows(_ value: Any?) throws -> [[String: Any]] {
        if value == nil || value is NSNull { return [] }
        guard let result = value as? [[String: Any]] else { throw TrainingGuideError.invalid }
        return result
    }

    private static func validateKey(_ value: [String: Any]) throws {
        try keys(value, ["exerciseID","variant"])
        if let variant = value["variant"], !(variant is NSNull) {
            guard let object = variant as? [String: Any] else { throw TrainingGuideError.invalid }
            try keys(object, ["paused","pausePosition","barPosition","laterality","grip","stance"])
        }
    }

    private static func validateShape(_ value: Any) throws {
        guard let object = value as? [String: Any] else { throw TrainingGuideError.invalid }
        try keys(object, ["guides","assets","remove"])
        for guide in try rows(object["guides"]) {
            try keys(guide, ["key","objective","startingPosition","steps","muscularSensations","jointSensations","commonErrors","media"])
            guard let key = guide["key"] as? [String: Any] else { throw TrainingGuideError.invalid }
            try validateKey(key)
            for reference in try rows(guide["media"]) { try keys(reference, ["assetID","caption"]) }
        }
        for item in try rows(object["assets"]) { try keys(item, ["id","kind","bytes"]) }
        for key in try rows(object["remove"]) { try validateKey(key) }
    }
}

enum TrainingGuideFiles {
    static func url(for id: String, in directory: URL) -> URL {
        directory.appendingPathComponent("TrainingGuideMedia", isDirectory: true).appendingPathComponent(id)
    }

    static func read(_ asset: TrainingGuideAsset, in directory: URL) throws -> Data {
        guard asset.isValid else { throw TrainingGuideError.invalidMedia }
        let path = url(for: asset.id, in: directory)
        guard let values = try? path.resourceValues(forKeys: [.fileSizeKey]), values.fileSize == asset.byteCount,
              let data = try? Data(contentsOf: path), asset.verified(data, decode: false) else { throw TrainingGuideError.missingMedia }
        return data
    }

    static func stage(_ items: [TrainingGuideAssetImport], in directory: URL) throws {
        guard !items.isEmpty else { return }
        let parent = url(for: items[0].id, in: directory).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        for item in items {
            guard item.asset.verified(item.bytes, decode: false) else { throw TrainingGuideError.invalidMedia }
            let file = url(for: item.id, in: directory)
            if (try? read(item.asset, in: directory)) == nil {
                try item.bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
    }

    static func validateBackup(_ data: AppData, requireFiles: Bool = false) throws {
        let assets = data.training?.technicalGuides?.assets ?? [:]
        guard let bytes = data.trainingGuideMedia else {
            if requireFiles && !assets.isEmpty { throw TrainingGuideError.missingMedia }
            return
        }
        guard Set(bytes.keys) == Set(assets.keys) else { throw TrainingGuideError.missingMedia }
        for (id, asset) in assets {
            guard let file = bytes[id], asset.verified(file, decode: true) else { throw TrainingGuideError.invalidMedia }
        }
    }

    static func completeBackup(_ data: AppData, directory: URL) throws -> AppData {
        var result = data
        let assets = data.training?.technicalGuides?.assets ?? [:]
        var files: [String: Data] = [:]
        for (id, asset) in assets { files[id] = try read(asset, in: directory) }
        result.trainingGuideMedia = files.isEmpty ? nil : files
        return result
    }

    static func installBackup(_ restored: AppData, directory: URL) throws -> AppData {
        try validateBackup(restored, requireFiles: true)
        let items = (restored.training?.technicalGuides?.assets ?? [:]).compactMap { id, asset in
            restored.trainingGuideMedia?[id].map { TrainingGuideAssetImport(id: id, kind: asset.kind, bytes: $0) }
        }
        try stage(items, in: directory)
        var result = restored
        result.trainingGuideMedia = nil
        return result
    }
}
