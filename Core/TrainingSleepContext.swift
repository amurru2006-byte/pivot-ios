import Foundation

/// Private point-in-time context, never a current HealthKit authorization result.
struct TrainingSleepContext: Codable, Equatable {
    let nightEndedAt: Date
    let readAt: Date
    let workoutStartedAt: Date
    let sleepSeconds: Int
    let interruptionSeconds: Int?
    let sources: [String]

    var isValid: Bool {
        [nightEndedAt, readAt, workoutStartedAt].allSatisfy { $0.timeIntervalSinceReferenceDate.isFinite }
            && nightEndedAt <= readAt && readAt <= workoutStartedAt
            && (0...86_400).contains(workoutStartedAt.timeIntervalSince(nightEndedAt))
            && (1...86_400).contains(sleepSeconds)
            && (interruptionSeconds.map { (1...86_400).contains($0) } ?? true)
            && !sources.isEmpty && sources.count <= 8 && Set(sources).count == sources.count
            && sources.allSatisfy { !$0.isEmpty && $0.count <= 80 && !$0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }
    }

    static func capture(_ summary: HealthSleepSummary?, readAt: Date?, before start: Date, sources: [String],
                        healthEnabled: Bool, successfulRead: Bool) -> Self? {
        guard healthEnabled, successfulRead, let summary, let readAt,
              PivotDate.key(summary.end) == PivotDate.key(start) else { return nil }
        let cleaned = Set(sources.map {
            String($0.components(separatedBy: .controlCharacters).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        }.filter { !$0.isEmpty }).sorted()
        let value = Self(nightEndedAt: summary.end, readAt: readAt, workoutStartedAt: start,
                         sleepSeconds: summary.durationSeconds, interruptionSeconds: summary.interruptionSeconds,
                         sources: Array(cleaned.prefix(8)))
        return value.isValid ? value : nil
    }
}
