import XCTest
@testable import PivotCore

final class TrainingIntervalMeasurementTests: XCTestCase {
    private let t = Date(timeIntervalSince1970: 1_700_000_000)

    private func sample(end: Double = 125, ready: Double? = nil,
                        excluding: [TrainingIntervalMeasurement.Exclusion] = []) -> TrainingIntervalMeasurement {
        .init(previousConfirmation: t, nominalRecovery: 60, scheduledDeadline: t.addingTimeInterval(60),
              completedAt: t.addingTimeInterval(end), estimatedWork: 50,
              earlyReadyAt: ready.map { t.addingTimeInterval($0) }, exclusions: excluding)
    }

    func testPhasesCoverContinuousIntervalWithoutMovingNominalDeadline() throws {
        let value = sample(ready: 45)
        let phases = try XCTUnwrap(value.phases)
        XCTAssertEqual(phases.recovery, 60)
        XCTAssertEqual(phases.preparationExecutionAndLogging, 50)
        XCTAssertEqual(phases.estimatedOverrun, 15)
        XCTAssertEqual(phases.recovery + phases.preparationExecutionAndLogging + phases.estimatedOverrun, 125)
        XCTAssertEqual(value.nominalWorkWindow, 65)
        XCTAssertEqual(value.earlyWorkWindow, 80)
    }

    func testEarlySignalWeightsAndBoundaryValues() {
        XCTAssertEqual(sample().learningWeight, 1)
        XCTAssertEqual(sample(ready: 45).learningWeight, 0.7)
        XCTAssertEqual(sample(ready: 44).learningWeight, 0.3)
        XCTAssertEqual(sample(ready: 30).learningWeight, 0.3)
        XCTAssertEqual(sample(ready: 29).learningWeight, 0)
    }

    func testRetrospectiveInterruptionsAndTransitionsPreserveObservationButExcludeIt() {
        for reason: TrainingIntervalMeasurement.Exclusion in [.retrospective, .sessionInterruption, .transition, .recoveryEdited, .recoveryPaused, .recoveryReset, .incompatibleRound] {
            let value = sample(ready: 45, excluding: [reason])
            XCTAssertEqual(value.learningWeight, 0)
            XCTAssertEqual(value.nominalWorkWindow, 65)
            XCTAssertEqual(value.earlyWorkWindow, 80)
        }
    }

    func testFinishBeforeDeadlineDoesNotInventWorkOrOverrun() {
        let value = sample(end: 55, ready: 50)
        XCTAssertEqual(value.phases?.recovery, 55)
        XCTAssertEqual(value.phases?.preparationExecutionAndLogging, 0)
        XCTAssertEqual(value.phases?.estimatedOverrun, 0)
        XCTAssertEqual(value.learningWeight, 0)
        XCTAssertEqual(value.earlyWorkWindow, 5)
    }

    func testInvalidTimestampsAreNotUsedAndValidObservationRoundTrips() throws {
        XCTAssertNil(sample(end: -1).phases)
        XCTAssertNil(sample(ready: 61).earlyWorkWindow)
        XCTAssertEqual(sample(ready: -.infinity).learningWeight, 0)
        let value = sample(ready: 37, excluding: [.sessionInterruption])
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(TrainingIntervalMeasurement.self, from: data), value)
    }
}
