import Foundation
import XCTest
@testable import PivotCore

final class TrainingSleepContextTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_789_894_800)
    private var night: HealthSleepSummary {
        .init(start: start.addingTimeInterval(-8 * 3600), end: start.addingTimeInterval(-1800),
              durationSeconds: 25_200, interruptionSeconds: nil, awakenings: nil)
    }

    func testOnlySuccessfulPastReadProducesDatedContext() throws {
        let saved = try XCTUnwrap(TrainingSleepContext.capture(night, readAt: start.addingTimeInterval(-60), before: start,
            sources: ["Watch Test", "Watch Test", "Phone Test"], healthEnabled: true, successfulRead: true))
        XCTAssertEqual(saved.sleepSeconds, 25_200)
        XCTAssertEqual(saved.sources, ["Phone Test", "Watch Test"])
        XCTAssertNil(saved.interruptionSeconds)
        XCTAssertTrue(saved.isValid)
    }

    func testMissingDisabledUnsuccessfulOrFutureReadCannotBeCalledSleep() {
        for (enabled, success, read, input) in [
            (false, true, start, night), (true, false, start, night),
            (true, true, start.addingTimeInterval(3600), night), (true, true, start, nil)
        ] as [(Bool, Bool, Date, HealthSleepSummary?)] {
            XCTAssertNil(TrainingSleepContext.capture(input, readAt: read, before: start,
                sources: ["Test"], healthEnabled: enabled, successfulRead: success))
        }
    }

    func testBackupStripNeverLeaksStoredSleepContext() throws {
        let saved = try XCTUnwrap(TrainingSleepContext.capture(night, readAt: start, before: start,
            sources: ["Synthetic-private-source"], healthEnabled: true, successfulRead: true))
        var data = AppData()
        let exercise = TrainingExercise(id: "ctx", name: "Esercizio test", sets: 1, reps: "8", restSeconds: 60, coachNotes: "")
        let log = TrainingExerciseLog(exercise: exercise, sets: [TrainingSet(number: 1)])
        let session = TrainingSession(planID: UUID(), dayName: "Test", calendarEventID: nil, start: start,
            end: nil, exercises: [log], sleepContext: saved)
        data.training = .init(sessions: [session])
        let raw = try BackupCodec.encodeCompact(data)
        let decoded = try JSONDecoder.configuredForTest.decode(AppData.self, from: raw)
        XCTAssertEqual(decoded.training?.sessions.first?.sleepContext, saved)
        for allow in [false, true] {
            let export = HealthImport.exportData(data, allowHealth: allow)
            XCTAssertEqual(export.training?.sessions.first?.id, session.id)
            XCTAssertNil(export.training?.sessions.first?.sleepContext)
            XCTAssertFalse(String(decoding: try BackupCodec.encode(export), as: UTF8.self).contains("Synthetic-private-source"))
        }
        XCTAssertEqual(data.training?.sessions.first?.sleepContext, saved)
    }
}

private extension JSONDecoder {
    static var configuredForTest: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
