import Foundation
import ImageIO

enum TrainingGuideError: LocalizedError {
    case unsupported, invalid, invalidMedia, missingMedia, wrongExercise
    var errorDescription: String? {
        switch self {
        case .unsupported: return "Estensione guide non supportata. Usa il formato guide documentato."
        case .invalid: return "Guide non valide o oltre i limiti. Nessuna guida è stata modificata."
        case .invalidMedia: return "Immagine o GIF non valida, corrotta o oltre i limiti."
        case .missingMedia: return "Manca un file multimediale della guida. Nessuna guida è stata modificata."
        case .wrongExercise: return "Una guida non corrisponde a un esercizio o a una variante della scheda. Controlla gli ID canonici."
        }
    }
}

struct TrainingGuideVariant: Codable, Equatable, Hashable {
    var paused: Bool? = nil
    var pausePosition: String? = nil
    var barPosition: String? = nil
    var laterality: String? = nil
    var grip: String? = nil
    var stance: String? = nil

    static func key(_ value: String) -> String { TrainingIdentity.normalized(value) }
    var normalized: Self {
        .init(paused: pausePosition == nil ? paused : true,
              pausePosition: pausePosition.map(Self.key), barPosition: barPosition.map(Self.key),
              laterality: laterality.map(Self.key), grip: grip.map(Self.key), stance: stance.map(Self.key))
    }
    var specificity: Int {
        [pausePosition, barPosition, laterality, grip, stance].compactMap { $0 }.count + (paused != nil && pausePosition == nil ? 1 : 0)
    }
    var isValid: Bool {
        specificity > 0 && !(paused == false && pausePosition != nil) &&
        [pausePosition, barPosition, laterality, grip, stance].compactMap { $0 }.allSatisfy {
            !$0.isEmpty && $0.count <= 200 && !Self.key($0).isEmpty
        }
    }
    static func matchesValue(_ expected: String?, _ actual: String?) -> Bool {
        guard let expected else { return true }
        return actual.map(Self.key) == Self.key(expected)
    }
    func matches(_ exercise: TrainingExercise) -> Bool {
        let v = TrainingIdentity.inferredVariant(exercise.name, existing: exercise.variant)
        let pause = exercise.movementPausePosition ?? v?.pausePosition
        let isPaused = exercise.movementPauseSeconds != nil || pause != nil || v?.pauseEnabled == true || v?.pauseSeconds != nil
        return (normalized.paused.map { $0 == isPaused } ?? true)
            && Self.matchesValue(pausePosition, pause) && Self.matchesValue(barPosition, v?.barPosition)
            && Self.matchesValue(laterality, v?.laterality ?? (exercise.separateSides == true ? "unilateral" : nil))
            && Self.matchesValue(grip, v?.grip) && Self.matchesValue(stance, v?.stance)
    }
    func overlaps(_ other: Self) -> Bool {
        let a = normalized, b = other.normalized
        if let x = a.paused, let y = b.paused, x != y { return false }
        let pairs = [(a.pausePosition,b.pausePosition),(a.barPosition,b.barPosition),
                     (a.laterality,b.laterality),(a.grip,b.grip),(a.stance,b.stance)]
        return pairs.allSatisfy { x, y in x == nil || y == nil || x == y }
    }
}

struct TrainingGuideKey: Codable, Hashable {
    var exerciseID: String
    var variant: TrainingGuideVariant? = nil
    var normalized: Self { .init(exerciseID: exerciseID, variant: variant?.normalized) }
    var isValid: Bool {
        !exerciseID.isEmpty && exerciseID.count <= 500 && exerciseID == exerciseID.trimmingCharacters(in: .whitespacesAndNewlines)
            && exerciseID.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
            && (variant?.isValid ?? true)
    }
}

struct TrainingGuideReference: Codable, Equatable {
    var assetID: String
    var caption: String
    var isValid: Bool { TrainingGuideAsset.validID(assetID) && TrainingGuide.validText(caption, limit: 500) }
}

struct TrainingGuide: Codable, Equatable, Identifiable {
    var id: TrainingGuideKey { key.normalized }
    var key: TrainingGuideKey
    var objective: String? = nil
    var startingPosition: String? = nil
    var steps: [String]? = nil
    var muscularSensations: String? = nil
    var jointSensations: String? = nil
    var commonErrors: [String]? = nil
    var media: [TrainingGuideReference]? = nil
    static func validText(_ string: String, limit: Int = 4000) -> Bool {
        !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && string.count <= limit
    }
    var isValid: Bool {
        let text = [objective, startingPosition, muscularSensations, jointSensations].compactMap { $0 }
        let groups = [steps, commonErrors].compactMap { $0 }
        let refs = media ?? []
        return key.isValid && (!text.isEmpty || groups.contains(where: { !$0.isEmpty }) || !refs.isEmpty)
            && text.allSatisfy { Self.validText($0) }
            && groups.allSatisfy { $0.count <= 24 && $0.allSatisfy { Self.validText($0, limit: 1200) } }
            && refs.count <= 12 && refs.allSatisfy(\.isValid) && Set(refs.map(\.assetID)).count == refs.count
    }
}

enum TrainingGuideMediaKind: String, Codable {
    case png, jpeg, gif
    var uti: String {
        switch self { case .png: return "public.png"; case .jpeg: return "public.jpeg"; case .gif: return "com.compuserve.gif" }
    }
    var maximumBytes: Int { self == .gif ? 1024 * 1024 : 512 * 1024 }
    var maximumDimension: Int { self == .gif ? 720 : 1600 }
}

struct TrainingGuideAsset: Codable, Equatable, Identifiable {
    let id: String
    let kind: TrainingGuideMediaKind
    let byteCount: Int
    static func validID(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    var isValid: Bool { Self.validID(id) && (1...kind.maximumBytes).contains(byteCount) }
    func verified(_ bytes: Data, decode: Bool) -> Bool {
        guard isValid, bytes.count == byteCount, CoachDocumentSource.digest(bytes) == id else { return false }
        guard decode else { return true }
        switch kind {
        case .png:
            guard bytes.starts(with: [137,80,78,71,13,10,26,10]),
                  bytes.suffix(12).elementsEqual([0,0,0,0,73,69,78,68,174,66,96,130]) else { return false }
        case .jpeg:
            guard bytes.starts(with: [255,216,255]), bytes.suffix(2).elementsEqual([255,217]) else { return false }
        case .gif:
            guard (bytes.starts(with: Data("GIF87a".utf8)) || bytes.starts(with: Data("GIF89a".utf8))),
                  bytes.last == 59 else { return false }
        }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
              CGImageSourceGetType(source).map({ $0 as String }) == kind.uti,
              CGImageSourceGetStatus(source) == .statusComplete else { return false }
        let count = CGImageSourceGetCount(source)
        guard kind == .gif ? (2...48).contains(count) : count == 1 else { return false }
        var pixels = 0
        for frame in 0..<count {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, frame, options) as? [String: Any],
                  let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
                  (1...kind.maximumDimension).contains(width), (1...kind.maximumDimension).contains(height),
                  CGImageSourceGetStatusAtIndex(source, frame) == .statusComplete else { return false }
            pixels += width * height
            guard pixels <= 12_000_000, CGImageSourceCreateImageAtIndex(source, frame, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil else { return false }
        }
        return true
    }
}

struct TrainingGuideAssetImport: Codable {
    var id: String
    var kind: TrainingGuideMediaKind
    var bytes: Data
    var asset: TrainingGuideAsset { .init(id: id, kind: kind, byteCount: bytes.count) }
}

struct TrainingGuideChanges: Codable {
    var guides: [TrainingGuide]
    var assets: [TrainingGuideAssetImport]? = nil
    var remove: [TrainingGuideKey]? = nil

    func validate(known: [TrainingExercise], existing: TrainingGuideLibrary?, fullDecode: Bool) throws -> TrainingGuideLibrary {
        let imports = assets ?? []
        let deletions = remove ?? []
        guard (1...256).contains(guides.count + deletions.count), imports.count <= 64,
              guides.allSatisfy(\.isValid), deletions.allSatisfy(\.isValid),
              Set(imports.map(\.id)).count == imports.count,
              Set(guides.map(\.id) + deletions.map(\.normalized)).count == guides.count + deletions.count,
              imports.reduce(0, { $0 + $1.bytes.count }) <= TrainingGuideLibrary.maximumImportBytes else { throw TrainingGuideError.invalid }
        let byKey = Dictionary(grouping: known, by: \.canonicalID)
        guard guides.allSatisfy({ guide in
            guard let candidates = byKey[guide.key.exerciseID] else { return false }
            return candidates.contains { guide.key.variant?.matches($0) ?? true }
        }) else { throw TrainingGuideError.wrongExercise }
        let references = Set(guides.flatMap { ($0.media ?? []).map(\.assetID) })
        guard imports.allSatisfy({ references.contains($0.id) && $0.asset.verified($0.bytes, decode: fullDecode) }) else { throw TrainingGuideError.invalidMedia }
        var result = existing ?? .init()
        for key in deletions {
            guard result.guides.contains(where: { $0.id == key.normalized }) else { throw TrainingGuideError.invalid }
            result.guides.removeAll { $0.id == key.normalized }
        }
        for guide in guides {
            result.guides.removeAll { $0.id == guide.id }
            var normalized = guide; normalized.key = guide.id
            result.guides.append(normalized)
        }
        for item in imports { result.assets[item.id] = item.asset }
        let retained = Set(result.guides.flatMap { ($0.media ?? []).map(\.assetID) })
        result.assets = result.assets.filter { retained.contains($0.key) }
        guard retained.isSubset(of: Set(result.assets.keys)) else { throw TrainingGuideError.missingMedia }
        try result.validate()
        return result
    }
}

struct TrainingGuideLibrary: Codable, Equatable {
    static let maximumImportBytes = 2 * 1024 * 1024
    static let maximumLibraryBytes = 12 * 1024 * 1024
    var guides: [TrainingGuide] = []
    var assets: [String: TrainingGuideAsset] = [:]
    func validate() throws {
        guard guides.count <= 512, assets.count <= 256, guides.allSatisfy(\.isValid), Set(guides.map(\.id)).count == guides.count,
              assets.allSatisfy({ $0.key == $0.value.id && $0.value.isValid }),
              Set(assets.keys) == Set(guides.flatMap { ($0.media ?? []).map(\.assetID) }),
              assets.values.reduce(0, { $0 + $1.byteCount }) <= Self.maximumLibraryBytes else { throw TrainingGuideError.invalid }
        for group in Dictionary(grouping: guides, by: { $0.key.exerciseID }).values {
            let variants = group.compactMap { $0.key.variant }
            for (index, item) in variants.enumerated() {
                guard !variants.dropFirst(index + 1).contains(where: { $0.specificity == item.specificity && item.overlaps($0) }) else {
                    throw TrainingGuideError.invalid
                }
            }
        }
    }
    func general(for exercise: TrainingExercise) -> TrainingGuide? {
        guides.first { $0.key.exerciseID == exercise.canonicalID && $0.key.variant == nil }
    }
    func guide(for exercise: TrainingExercise) -> TrainingGuide? {
        let matching = guides.filter { $0.key.exerciseID == exercise.canonicalID }
        return matching.filter { $0.key.variant?.matches(exercise) == true }
            .max(by: { ($0.key.variant?.specificity ?? 0) < ($1.key.variant?.specificity ?? 0) })
            ?? matching.first { $0.key.variant == nil }
    }
}
