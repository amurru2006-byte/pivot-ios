import Foundation

/// Prepare before saving: invalid timings must not partially close the live
/// session. Re-exporting a finished workout preserves its real end time.
enum TrainingFinalization {
    enum FinalizationError: LocalizedError {
        case invalidTiming
        var errorDescription: String? { "La fine deve essere successiva all’inizio. Controlla gli orari prima di terminare." }
    }
    /// Close an unfinished workout without changing performed sets or learning from a partial session.
    static func abandoned(_ session: TrainingSession, now: Date = Date()) throws -> TrainingSession {
        guard session.end == nil, now.timeIntervalSince1970.isFinite, now >= session.start,
              TrainingSessionSuspension.isValid(session) else { throw FinalizationError.invalidTiming }
        var result = session
        if result.isSuspended && !TrainingSessionSuspension.closeOpen(&result, at: now) { throw FinalizationError.invalidTiming }
        TrainingCompletion.finishRest(in: &result, now: now, captureObservation: false)
        result.effortWindow = nil
        result.end = now
        result.updatedAt = now
        result.wasAbandoned = true
        result.durationExcluded = true
        guard TrainingSessionSuspension.isValid(result) else { throw FinalizationError.invalidTiming }
        return result
    }

    static func completed(_ session: TrainingSession, now: Date = Date()) throws -> TrainingSession {
        let end = session.end ?? now
        guard session.start.timeIntervalSince1970.isFinite, end.timeIntervalSince1970.isFinite,
              end >= session.start else { throw FinalizationError.invalidTiming }
        var result = session
        if result.isSuspended && !TrainingSessionSuspension.closeOpen(&result, at: end) { throw FinalizationError.invalidTiming }
        TrainingCompletion.finishRest(in: &result, now: end)
        result.end = end
        result.updatedAt = now
        return result
    }
}

enum TrainingReportFiles {
    /// UUID identity avoids collisions between two workouts on the same day;
    /// renaming a day or correcting the time never creates a second report.
    static func url(for sessionID: UUID, directory: URL) -> URL {
        directory.appendingPathComponent("Pivot-allenamento-\(sessionID.uuidString).pdf")
    }
}
