import XCTest
@testable import PivotCore

final class GuidedRepairDirectReceiptsTests: XCTestCase {
    private let time = Date(timeIntervalSince1970: 1_715_000_000)

    private func fixture(credit: Int = 2800) throws -> (AppData, UUID, [UUID], UUID, UUID) {
        var d = AppData()
        let c = Client(name: "Contatto sintetico", rateCents: 1700)
        let other = Client(name: "Altro sintetico", rateCents: 1900)
        d.clients = [c, other]
        let previous = UUID(), target = UUID(), untouched = UUID(), otherLesson = UUID()
        d.income = [
            .init(id: previous, clientID: c.id, clientName: c.name, date: time.addingTimeInterval(-90),
                  minutes: 60, amountCents: 1300, paidCents: 1300),
            .init(id: target, clientID: c.id, clientName: c.name, date: time.addingTimeInterval(-45),
                  minutes: 60, amountCents: 1700, paidCents: 1700),
            .init(id: untouched, clientID: c.id, clientName: c.name, date: time.addingTimeInterval(-30),
                  minutes: 60, amountCents: 1400),
            .init(id: otherLesson, clientID: other.id, clientName: other.name, date: time.addingTimeInterval(-20),
                  minutes: 60, amountCents: 1900, paidCents: 1900)
        ]
        let split = [UUID(), UUID()]
        d.payments = [
            .init(incomeID: previous, clientName: c.name, date: time.addingTimeInterval(-89), amountCents: 1300),
            .init(incomeID: previous, clientName: c.name, date: time.addingTimeInterval(-88), amountCents: credit, kind: .advance),
            .init(id: split[0], incomeID: target, clientName: c.name, date: time.addingTimeInterval(-44), amountCents: 800),
            .init(id: split[1], incomeID: target, clientName: c.name, date: time.addingTimeInterval(-43), amountCents: 900),
            .init(incomeID: otherLesson, clientName: other.name, date: time.addingTimeInterval(-19), amountCents: 1900),
            .init(incomeID: otherLesson, clientName: other.name, date: time.addingTimeInterval(-18), amountCents: 9000, kind: .advance)
        ]
        try IncomeSettlement.validate(d)
        return (d, target, split, untouched, c.id)
    }

    func testSplitReceiptsBecomeCreditWithoutChangingAnyLessonOrOtherCash() throws {
        var (d, target, split, untouched, client) = try fixture()
        let original = try BackupCodec.encode(d)
        let p = try GuidedRepairAdvancePreview.prepareDirect(incomeID: target, data: d, at: time)
        XCTAssertEqual(try BackupCodec.encode(d), original)
        XCTAssertEqual(Set((p.directReceipts ?? []).map(\.id)), Set(split))
        XCTAssertEqual(p.cashBefore, 5800)
        XCTAssertEqual(p.cashAfter, 4100)
        XCTAssertEqual(p.creditBefore, 2800)
        XCTAssertEqual(p.creditAfter, 1100)
        XCTAssertEqual(p.affectedLessons.map(\.id), [target])
        XCTAssertEqual(p.affectedLessons.first?.afterOutstanding, 0)
        XCTAssertEqual(p.affectedLessons.first?.afterFromAdvance, 1700)
        try p.apply(to: &d)
        let restored = try BackupCodec.decode(BackupCodec.encode(d))
        XCTAssertEqual(restored.income.first { $0.id == target }?.paidCents, 1700)
        XCTAssertEqual(restored.income.first { $0.id == untouched }?.paidCents, 0)
        XCTAssertEqual(IncomeSettlement.available(clientID: client, data: restored, at: time), 1100)
        XCTAssertEqual(Set((restored.incomeEdits ?? []).compactMap(\.paymentID)), Set(split))
        XCTAssertEqual(restored.payments.map(\.amountCents).reduce(0,+), 15000)
        XCTAssertThrowsError(try p.apply(to: &d))
    }

    func testInsufficientSameContactCreditOrIncompleteSelectionIsAtomic() throws {
        var (d, target, split, _, _) = try fixture(credit: 1200)
        let original = try BackupCodec.encode(d)
        XCTAssertThrowsError(try GuidedRepairAdvancePreview.prepareDirect(incomeID: target, data: d, at: time))
        XCTAssertThrowsError(try IncomeEdits.replaceMistakenDirectReceipts(
            incomeID: target, paymentIDs: Set(split), now: time, data: &d))
        XCTAssertEqual(try BackupCodec.encode(d), original)
        var (enough, target2, split2, _, _) = try fixture()
        let unchanged = try BackupCodec.encode(enough)
        XCTAssertThrowsError(try IncomeEdits.replaceMistakenDirectReceipts(
            incomeID: target2, paymentIDs: [split2[0]], now: time, data: &enough))
        XCTAssertEqual(try BackupCodec.encode(enough), unchanged)
    }

    func testDirectRecipePermitsOnlyTheOperationName() throws {
        let r = GuidedRepairRecipe.replaceMistakenCashWithAdvance
        XCTAssertEqual(try GuidedRepairRecipe.parse(r.canonicalText), r)
        XCTAssertThrowsError(try GuidedRepairRecipe.parse(r.canonicalText + " 1700"))
    }
}
