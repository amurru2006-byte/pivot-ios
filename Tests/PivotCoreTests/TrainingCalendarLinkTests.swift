import Foundation
import XCTest
@testable import PivotCore

final class TrainingCalendarLinkTests: XCTestCase {
    private func library(_ count: Int) -> TrainingLibrary {
        let exercise = TrainingExercise(id: "press", name: "Press", sets: 2, reps: "8", restSeconds: 30, coachNotes: "")
        let days = (1...count).map { TrainingDay(id: "day-\($0)", name: "Test", exercises: [exercise]) }
        let plan = TrainingPlan(payload: .init(formatVersion: 1, name: "Test", days: days))
        return .init(plans: [plan], activePlanID: plan.id)
    }

    private func event() -> CalendarItem {
        let start = Date(timeIntervalSinceReferenceDate: 10_000)
        return .init(id: "calendar-event", eventIdentifier: "event", externalIdentifier: nil,
                     calendarIdentifier: "local", calendarTitle: "Test", title: "Test",
                     start: start, end: start.addingTimeInterval(3600), location: "", notes: "",
                     colorHex: "", isAllDay: false, writable: true, kind: .workout)
    }

    func testOneDayLinksWithoutTitleAndReturnsTheSameLinkAfterRenaming() throws {
        let plan = library(1)
        var item = event()
        guard case .linked(let link) = TrainingCalendarLink.resolve(event: item, library: plan, existing: nil) else {
            return XCTFail("Expected one candidate")
        }
        XCTAssertEqual(link.dayID, "day-1")
        item.title = "Renamed"
        XCTAssertEqual(TrainingCalendarLink.resolve(event: item, library: plan, existing: link), .linked(link))
        let encoded = try JSONEncoder().encode(link)
        XCTAssertEqual(try JSONDecoder().decode(TrainingCalendarLink.self, from: encoded), link)
    }

    func testMultipleDaysRequireAChoiceAndSavingRequiresConfirmation() throws {
        let plan = library(2), item = event()
        XCTAssertEqual(TrainingCalendarLink.resolve(event: item, library: plan, existing: nil), .choose(["day-1", "day-2"]))
        guard case .linked(let link) = TrainingCalendarLink.resolve(event: item, library: plan, existing: nil, selectedDayID: "day-2") else {
            return XCTFail("Expected chosen candidate")
        }
        var record = EventRecord(id: item.id, snapshot: item)
        record.notes = "Keep this local note"
        XCTAssertNil(TrainingCalendarLink.saving(link, event: item, library: plan, existing: record, confirmed: false))
        let saved = try XCTUnwrap(TrainingCalendarLink.saving(link, event: item, library: plan, existing: record, confirmed: true))
        XCTAssertEqual(saved.plannedTraining, link)
        XCTAssertEqual(saved.notes, record.notes)
        XCTAssertNil(saved.trainingSessionID)
    }

    func testExtraTimeIsLocalOptionalAndSavedOnlyOnConfirmation() throws {
        let plan = library(2), item = event()
        guard case .linked(let proposed) = TrainingCalendarLink.resolve(event: item, library: plan, existing: nil, selectedDayID: "day-1") else {
            return XCTFail("Expected chosen candidate")
        }
        let link = proposed.withExtraTime(.init(preparationMinutes: 0, bufferMinutes: 15))
        XCTAssertNil(TrainingCalendarLink.saving(link, event: item, library: plan, existing: nil, confirmed: false))
        let saved = try XCTUnwrap(TrainingCalendarLink.saving(link, event: item, library: plan, existing: nil, confirmed: true))
        let roundTrip = try JSONDecoder().decode(EventRecord.self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(roundTrip.plannedTraining?.extraTime?.preparationMinutes, 0)
        XCTAssertEqual(roundTrip.plannedTraining?.extraTime?.bufferMinutes, 15)
        XCTAssertNil(roundTrip.trainingSessionID)
        XCTAssertEqual(roundTrip.snapshot.start, item.start)
        XCTAssertEqual(roundTrip.snapshot.end, item.end)
        XCTAssertEqual(TrainingCalendarLink.resolve(event: item, library: plan, existing: roundTrip.plannedTraining), .linked(link))
        let bad = proposed.withExtraTime(.init(preparationMinutes: nil, bufferMinutes: 181))
        XCTAssertNil(TrainingCalendarLink.saving(bad, event: item, library: plan, existing: saved, confirmed: true))
    }

    func testRecurringOccurrencesDoNotShareChoicesAndStalePlanCannotBeSaved() {
        let plan = library(2)
        var item = event()
        item.recurring = true
        item.occurrenceAnchor = item.start
        guard case .linked(let link) = TrainingCalendarLink.resolve(event: item, library: plan, existing: nil, selectedDayID: "day-2") else {
            return XCTFail("Expected chosen candidate")
        }
        var moved = item
        moved.start = item.start.addingTimeInterval(7200)
        moved.end = item.end.addingTimeInterval(7200)
        XCTAssertEqual(TrainingCalendarLink.resolve(event: moved, library: plan, existing: link), .linked(link))
        var detached = moved
        detached.id = "different-event-key"
        XCTAssertEqual(TrainingCalendarLink.resolve(event: detached, library: plan, existing: link), .choose(["day-1", "day-2"]))
        item.occurrenceAnchor = item.start.addingTimeInterval(7 * 86400)
        XCTAssertEqual(TrainingCalendarLink.resolve(event: item, library: plan, existing: link), .choose(["day-1", "day-2"]))
        XCTAssertNil(TrainingCalendarLink.saving(link, event: item, library: plan, existing: nil, confirmed: true))
        XCTAssertEqual(TrainingCalendarLink.resolve(event: item, library: .init(), existing: nil), .unavailable)
    }
}
