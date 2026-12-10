import Foundation

/// Local association to a specific Calendar occurrence. Titles are display-only.
struct TrainingCalendarLink: Codable, Equatable {
    let eventID: String
    let calendarID: String
    let occurrenceAnchor: Date
    let planID: UUID
    let weekID: String?
    let dayID: String
    var extraTime: ExtraTime? = nil

    struct ExtraTime: Codable, Equatable {
        var preparationMinutes: Int?
        var bufferMinutes: Int?

        var isValid: Bool {
            [preparationMinutes, bufferMinutes].allSatisfy { $0.map { (0...180).contains($0) } ?? true }
        }
        var isEmpty: Bool { preparationMinutes == nil && bufferMinutes == nil }
    }

    func withExtraTime(_ value: ExtraTime?) -> Self {
        var copy = self
        copy.extraTime = value?.isEmpty == false ? value : nil
        return copy
    }

    private static func anchor(_ event: CalendarItem) -> Date { event.occurrenceAnchor ?? event.start }

    func matches(_ event: CalendarItem) -> Bool {
        eventID == event.id && calendarID == event.calendarIdentifier
            && (event.recurring != true || occurrenceAnchor == Self.anchor(event))
    }

    enum Resolution: Equatable {
        case unavailable
        case choose([String])
        case linked(TrainingCalendarLink)
    }

    /// The plan has no structured weekday assignments. A multi-day plan
    /// therefore requires a choice unless this occurrence is already linked.
    static func resolve(event: CalendarItem, library: TrainingLibrary,
                        existing: TrainingCalendarLink?, selectedDayID: String? = nil) -> Resolution {
        guard !event.id.isEmpty, !event.calendarIdentifier.isEmpty, !event.isAllDay,
              event.start.timeIntervalSinceReferenceDate.isFinite,
              event.end.timeIntervalSinceReferenceDate.isFinite, event.end > event.start,
              anchor(event).timeIntervalSinceReferenceDate.isFinite,
              let plan = library.activePlan else { return .unavailable }

        let days = plan.orderedDays
        guard !days.isEmpty else { return .unavailable }
        if selectedDayID == nil, let existing, existing.matches(event), existing.planID == plan.id,
           existing.weekID == plan.selectedWeekID, existing.extraTime?.isValid ?? true,
           days.contains(where: { $0.id == existing.dayID }) {
            return .linked(existing)
        }

        let selected = selectedDayID ?? (days.count == 1 ? days.first?.id : nil)
        guard let selected else { return .choose(days.map(\.id)) }
        guard days.contains(where: { $0.id == selected }) else { return .unavailable }
        let extraTime = existing.flatMap { $0.matches(event) && ($0.extraTime?.isValid ?? true) ? $0.extraTime : nil }
        return .linked(.init(eventID: event.id, calendarID: event.calendarIdentifier,
                             occurrenceAnchor: anchor(event), planID: plan.id, weekID: plan.selectedWeekID,
                             dayID: selected, extraTime: extraTime))
    }

    /// Preserves the existing confirmation boundary. This never changes Calendar.
    static func saving(_ link: TrainingCalendarLink, event: CalendarItem, library: TrainingLibrary,
                       existing: EventRecord?, confirmed: Bool) -> EventRecord? {
        guard confirmed,
              case .linked(let fresh) = resolve(event: event, library: library, existing: nil, selectedDayID: link.dayID),
              fresh == link.withExtraTime(nil), link.extraTime?.isValid ?? true,
              existing.map({ $0.id == event.id }) ?? true else { return nil }
        var record = existing ?? .init(id: event.id, snapshot: event)
        record.plannedTraining = link.withExtraTime(link.extraTime)
        return record
    }
}
