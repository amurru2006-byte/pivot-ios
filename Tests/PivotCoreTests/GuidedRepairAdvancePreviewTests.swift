import XCTest
@testable import PivotCore

final class GuidedRepairAdvancePreviewTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_731_000_000)

    private func fixture() throws -> (data: AppData, receipt: UUID, lesson: UUID) {
        var data = AppData()
        let client = Client(name: "Contatto QA", rateCents: 1600)
        data.clients = [client]
        let helper = start.addingTimeInterval(60)
        let first = try ManualIncome.register(id: UUID(), client: client, date: start, minutes: 60,
            amountCents: 1600, receivedCents: 2100, paymentDate: start, notes: "", excess: .advance, data: &data)
        try IncomeSettlement.collect(incomeID: first, cents: 2150, date: helper, excess: .advance, data: &data)
        let receipt = try XCTUnwrap(data.payments.first { $0.receiptKind == .advance && $0.amountCents == 2150 })
        let lessonDate = start.addingTimeInterval(120)
        let lesson = try ManualIncome.register(id: UUID(), client: client, date: lessonDate, minutes: 60,
            amountCents: 1800, receivedCents: 0, paymentDate: lessonDate, notes: "", excess: nil, data: &data)
        return (data, receipt.id, lesson)
    }

    func testReadOnlyPreviewThenConfirmationKeepsValidCashAndAudit() throws {
        let f = try fixture()
        var data = f.data
        let now = start.addingTimeInterval(180)
        let original = try BackupCodec.encode(data)
        let preview = try GuidedRepairAdvancePreview.prepare(receiptID: f.receipt, data: data, at: now)
        XCTAssertEqual(try BackupCodec.encode(data), original)
        XCTAssertEqual(preview.amount, 2150)
        XCTAssertEqual(preview.cashBefore, 4250)
        XCTAssertEqual(preview.cashAfter, 2100)
        XCTAssertEqual(preview.creditBefore, 850)
        XCTAssertEqual(preview.creditAfter, 0)
        XCTAssertEqual(preview.affectedLessons.map(\.id), [f.lesson])
        XCTAssertEqual(preview.affectedLessons.first?.beforeOutstanding, 0)
        XCTAssertEqual(preview.affectedLessons.first?.afterOutstanding, 1300)

        let unrelatedUpdate = now.addingTimeInterval(1)
        data.updatedAt = unrelatedUpdate
        try preview.apply(to: &data)
        XCTAssertEqual(data.updatedAt, unrelatedUpdate)
        XCTAssertEqual(data.payments.map(\.amountCents).reduce(0, +), 2100)
        XCTAssertEqual(data.incomeEdits?.last?.paymentID, f.receipt)
        XCTAssertEqual(data.incomeEdits?.last?.correctedCents, 0)
        let restored = try BackupCodec.decode(BackupCodec.encode(data))
        XCTAssertEqual(restored.income.first { $0.id == f.lesson }?.outstandingCents, 1300)
        XCTAssertThrowsError(try preview.apply(to: &data))
    }

    func testChangedLedgerRejectsOldPreviewWithoutAdditionalChanges() throws {
        let f = try fixture()
        var data = f.data
        let now = start.addingTimeInterval(180)
        let preview = try GuidedRepairAdvancePreview.prepare(receiptID: f.receipt, data: data, at: now)
        try IncomeSettlement.collect(incomeID: f.lesson, cents: 300, date: now, excess: .tip, data: &data)
        let edited = try BackupCodec.encode(data)
        XCTAssertThrowsError(try preview.apply(to: &data))
        XCTAssertEqual(try BackupCodec.encode(data), edited)
    }
}
