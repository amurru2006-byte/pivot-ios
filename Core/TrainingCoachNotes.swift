import Foundation

/// No free text becomes a prescription. Only provably redundant coach clauses
/// are omitted. Personal tips and session notes are never arguments to this API.
enum TrainingCoachNotes {
    static func visible(_ exercise: TrainingExercise, program: TrainingProgram? = nil) -> String {
        let text = exercise.coachNotes
        guard text.count <= 8000, let sets = exercise.prescribedSets, !sets.isEmpty else { return text }
        let clauses = text.components(separatedBy: ";").flatMap { $0.components(separatedBy: ". ") }
        let kept = clauses.filter { !redundant($0, exercise: exercise, program: program) }
        if kept.count == clauses.count { return text }
        return kept.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "; ")
    }
    private static func captures(_ text: String, _ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.range.length == text.utf16.count else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
    private static func redundant(_ raw: String, exercise: TrainingExercise, program: TrainingProgram?) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard let sets = exercise.prescribedSets, !sets.isEmpty else { return false }
        if let m = captures(text, #"Base\s+([0-9]+(?:[.,][0-9]+)?)\s*kg"#),
           let kg = Double(m[0].replacingOccurrences(of: ",", with: ".")) {
            return sets.allSatisfy { $0.targetLoadKg == kg }
        }
        if let m = captures(text, #"(RIR|RPE)\s+([0-9]+(?:[.,][0-9]+)?)(?:\s*[-–]\s*([0-9]+(?:[.,][0-9]+)?))?"#),
           let low = Double(m[1].replacingOccurrences(of: ",", with: ".")) {
            let high = Double(m[2].replacingOccurrences(of: ",", with: ".")) ?? low
            return sets.allSatisfy { p in m[0].uppercased() == "RIR"
                ? p.targetRIR == low && (p.targetRIRMax ?? p.targetRIR) == high
                : p.targetRPE == low && (p.targetRPEMax ?? p.targetRPE) == high }
        }
        if let program, let m = captures(text, #"W([0-9]{1,2})(?:\s*[-–]\s*([0-9]{1,2}))?\s+([0-9]{1,2})(?:\s+serie)?"#),
           let first = Int(m[0]), let count = Int(m[2]) {
            let last = Int(m[1]) ?? first
            guard first <= last, first >= 1, last <= program.weeks.count else { return false }
            return (first...last).allSatisfy { number in
                let occurrences = program.weeks[number - 1].days.flatMap(\.exercises).filter {
                    $0.canonicalID == exercise.canonicalID && $0.variant == exercise.variant
                }
                return !occurrences.isEmpty && occurrences.allSatisfy { $0.prescribedSets?.count == count }
            }
        }
        return false
    }
}
