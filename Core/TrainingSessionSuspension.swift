import Foundation

struct TrainingSessionInterruption: Codable, Equatable {
    let startedAt: Date
    var endedAt: Date?
}

enum TrainingSessionSuspension {
    static func suspend(_ session: inout TrainingSession, now: Date = Date()) -> Bool {
        guard session.end == nil, !session.isSuspended,
              now.timeIntervalSinceReferenceDate.isFinite, now >= session.start,
              (session.interruptions?.count ?? 0) < 1000,
              session.interruptions?.last?.endedAt.map({ now >= $0 }) ?? true else { return false }
        session.interruptions = (session.interruptions ?? []) + [.init(startedAt: now, endedAt: nil)]
        session.effortWindow?.interrupted = true
        TrainingCompletion.finishRest(in: &session, now: now, captureObservation: false)
        return true
    }

    static func resume(_ session: inout TrainingSession, now: Date = Date()) -> Bool {
        guard session.end == nil, closeOpen(&session, at: now) else { return false }
        return true
    }

    static func closeOpen(_ session: inout TrainingSession, at instant: Date) -> Bool {
        guard var entries = session.interruptions, let last = entries.indices.last,
              entries[last].endedAt == nil, instant.timeIntervalSinceReferenceDate.isFinite,
              instant >= entries[last].startedAt else { return false }
        entries[last].endedAt = instant
        session.interruptions = entries
        return true
    }

    static func isValid(_ session: TrainingSession) -> Bool {
        let entries = session.interruptions ?? []
        guard entries.count <= 1000 else { return false }
        var earliest = session.start
        for (index, item) in entries.enumerated() {
            guard item.startedAt.timeIntervalSinceReferenceDate.isFinite, item.startedAt >= earliest else { return false }
            guard let end = item.endedAt else { return index == entries.count - 1 && session.end == nil }
            guard end.timeIntervalSinceReferenceDate.isFinite, end >= item.startedAt,
                  session.end.map({ end <= $0 }) ?? true else { return false }
            earliest = end
        }
        return true
    }

    static func effectiveSeconds(_ session: TrainingSession, at now: Date = Date()) -> TimeInterval? {
        let end = session.end ?? now
        guard isValid(session), end.timeIntervalSinceReferenceDate.isFinite, end >= session.start else { return nil }
        let total = end.timeIntervalSince(session.start)
        let interrupted = (session.interruptions ?? []).reduce(0.0) { partial, item in
            partial + max(0, min(item.endedAt ?? end, end).timeIntervalSince(item.startedAt))
        }
        return max(0, total - interrupted)
    }
}
