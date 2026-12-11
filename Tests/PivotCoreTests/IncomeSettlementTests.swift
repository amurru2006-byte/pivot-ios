import XCTest
@testable import PivotCore

final class IncomeSettlementTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)
    private func fixture() -> AppData { var d=AppData();d.clients=[Client(name:"Cliente QA",rateCents:1500),Client(name:"Altro QA",rateCents:1500)];return d }
    @discardableResult private func add(_ d: inout AppData, paid: Int, excess: IncomeExcessChoice? = nil, offset: Double = 0, person: Int = 0, category: String? = nil) throws -> UUID {
        try ManualIncome.register(id: UUID(), client:d.clients[person], date:date.addingTimeInterval(offset),minutes:60,
            amountCents:1500,receivedCents:paid,paymentDate:date.addingTimeInterval(offset),notes:"Sintetico",excess:excess,categoryID:category,data:&d)
    }
    func testAdvanceTwentyThenTenSettlesTwoFifteenLessonsWithoutDoubleCash() throws {
        var d=fixture();try add(&d,paid:2000,excess:.advance)
        XCTAssertEqual(IncomeSettlement.available(clientID:d.clients[0].id,data:d,at:date),500)
        let id=try add(&d,paid:1000,offset:86400)
        XCTAssertEqual(d.income.first{$0.id==id}?.outstandingCents,0)
        XCTAssertEqual(IncomeSettlement.applied(incomeID:id,data:d),500)
        XCTAssertEqual(d.payments.map(\.amountCents).reduce(0,+),3000)
        XCTAssertEqual(IncomeSettlement.available(clientID:d.clients[0].id,data:d,at:date.addingTimeInterval(86400)),0)
        XCTAssertNoThrow(try BackupCodec.decode(BackupCodec.encode(d)))
        let observations=try OrdinaryIncomePreparation.make(data:d,coverage:.init(from:date.addingTimeInterval(-1209600),through:date.addingTimeInterval(1209600),activitiesConfirmed:true,expensesConfirmed:false),now:date.addingTimeInterval(1209600))
        XCTAssertEqual(observations.unknownPaymentDates,0)
        XCTAssertEqual(observations.weeks.map(\.knownCashCents).reduce(0,+),3000)
        let excel=LedgerExcel.make(data:d,year:PivotDate.calendar.component(.year,from:date))
        XCTAssertNotNil(excel.range(of:Data("Coperto con anticipi EUR".utf8)))
    }
    func testTipIncreasesCashAndDoesNotSettleOlderDebt() throws {
        var d=fixture();let old=try add(&d,paid:0);try add(&d,paid:2000,excess:.tip,offset:100)
        XCTAssertEqual(d.income.first{$0.id==old}?.outstandingCents,1500)
        XCTAssertEqual(d.payments.map(\.amountCents).reduce(0,+),2000)
        XCTAssertEqual(d.payments.last?.receiptKind,.tip)
        XCTAssertEqual(IncomeSettlement.available(clientID:d.clients[0].id,data:d),0)
    }
    func testAdvanceCompensatesSamePersonsArrearsOldestFirst() throws {
        var d=fixture();let old=try add(&d,paid:0);try add(&d,paid:2000,excess:.advance,offset:100)
        XCTAssertEqual(d.income.first{$0.id==old}?.outstandingCents,1000)
        XCTAssertEqual(IncomeSettlement.available(clientID:d.clients[0].id,data:d),0)
        XCTAssertEqual(d.payments.map(\.amountCents).reduce(0,+),2000)
    }
    func testAdvanceNeverPaysAnotherPersonAndCanBePartiallyUsed() throws {
        var d=fixture();try add(&d,paid:3500,excess:.advance)
        try add(&d,paid:0,offset:100,person:1);try add(&d,paid:0,offset:200)
        XCTAssertEqual(d.income[1].outstandingCents,1500);XCTAssertEqual(d.income[2].outstandingCents,0)
        XCTAssertEqual(IncomeSettlement.available(clientID:d.clients[0].id,data:d),500)
    }
    func testMissingExcessChoiceAndStaleConfirmationAreAtomic() throws {
        var d=fixture();let before=try BackupCodec.encode(d)
        XCTAssertThrowsError(try add(&d,paid:2000));XCTAssertEqual(try BackupCodec.encode(d),before)
        let id=try add(&d,paid:500);let saved=try BackupCodec.encode(d)
        XCTAssertThrowsError(try IncomeSettlement.collect(incomeID:id,cents:1000,date:date,expectedPaidCents:0,data:&d))
        XCTAssertEqual(try BackupCodec.encode(d),saved)
    }
    func testZeroCashCanUseExistingCreditWithoutNewReceipt() throws {
        var d=fixture();try add(&d,paid:3000,excess:.advance)
        try add(&d,paid:0,offset:100)
        XCTAssertEqual(d.income[1].outstandingCents,0);XCTAssertEqual(d.payments.count,2)
    }
    func testCrossPersonOrOverspentAllocationsAreRejectedInBackups() throws {
        var d=fixture();try add(&d,paid:2000,excess:.advance);let target=try add(&d,paid:0,offset:100,person:1)
        let advance=try XCTUnwrap(d.payments.first{$0.receiptKind == .advance})
        d.incomeAdvanceUses=[.init(paymentID:advance.id,incomeID:target,cents:500,date:date.addingTimeInterval(100))]
        d.income[1].paidCents=500
        XCTAssertThrowsError(try BackupCodec.decode(BackupCodec.encode(d)))
        d.income[1].clientID=d.clients[0].id;d.income[1].paidCents=501;d.incomeAdvanceUses?[0].cents=501
        XCTAssertThrowsError(try BackupCodec.decode(BackupCodec.encode(d)))
    }
    func testUsedAdvanceCannotBeReducedAndTipCorrectionDoesNotRepriceLesson() throws {
        var d=fixture();try add(&d,paid:2000,excess:.advance);try add(&d,paid:1000,offset:100)
        let advance=try XCTUnwrap(d.payments.first{$0.receiptKind == .advance});let before=try BackupCodec.encode(d)
        XCTAssertThrowsError(try IncomeEdits.receipt(paymentID:advance.id,cents:400,data:&d));XCTAssertEqual(try BackupCodec.encode(d),before)
        try add(&d,paid:2000,excess:.tip,offset:200)
        let tip=try XCTUnwrap(d.payments.first{$0.receiptKind == .tip});try IncomeEdits.receipt(paymentID:tip.id,cents:600,data:&d)
        XCTAssertEqual(d.income.last?.amountCents,1500);XCTAssertEqual(d.income.last?.paidCents,1500)
    }
    func testCancelsMistakenExtraWithoutChangingGenuineCashOrSettledLessons() throws {
        var d = fixture()
        let first = try add(&d, paid: 5100, excess: .advance)
        let second = try add(&d, paid: 0, offset: 100)
        let third = try add(&d, paid: 0, offset: 200)
        let now = date.addingTimeInterval(250)
        try IncomeSettlement.collect(incomeID: third, cents: 800, date: now, excess: .advance, data: &d)
        let wrong = try XCTUnwrap(d.payments.last)
        XCTAssertEqual(IncomeSettlement.available(clientID: d.clients[0].id, data: d, at: now), 1400)
        try IncomeEdits.cancelMistakenAdvance(paymentID: wrong.id, expectedCents: 800, now: now, data: &d)
        XCTAssertEqual(IncomeSettlement.available(clientID: d.clients[0].id, data: d, at: now), 600)
        XCTAssertEqual(d.income.filter { [first, second, third].contains($0.id) }.map(\.outstandingCents), [0, 0, 0])
        XCTAssertEqual(d.payments.map(\.amountCents).reduce(0, +), 5100)
        XCTAssertEqual(d.incomeEdits?.last?.paymentID, wrong.id)
        XCTAssertEqual(d.incomeEdits?.last?.correctedCents, 0)
        XCTAssertNoThrow(try BackupCodec.decode(BackupCodec.encode(d)))
    }

    func testCancellingUsedMistakenAdvanceReopensOnlyUncoveredDebtAndIsAtomic() throws {
        var d = fixture()
        _ = try add(&d, paid: 3200, excess: .advance)
        let wrong = try XCTUnwrap(d.payments.last)
        let other = try add(&d, paid: 0, offset: 50, person: 1)
        let activity = try add(&d, paid: 0, offset: 100)
        let now = date.addingTimeInterval(200)
        XCTAssertEqual(IncomeSettlement.applied(incomeID: activity, data: d), 1500)
        let before = try BackupCodec.encode(d)
        XCTAssertThrowsError(try IncomeEdits.cancelMistakenAdvance(paymentID: wrong.id, expectedCents: 999, now: now, data: &d))
        XCTAssertEqual(try BackupCodec.encode(d), before)
        try IncomeEdits.cancelMistakenAdvance(paymentID: wrong.id, expectedCents: wrong.amountCents, now: now, data: &d)
        XCTAssertEqual(d.income.first { $0.id == activity }?.outstandingCents, 1500)
        XCTAssertEqual(d.income.first { $0.id == other }?.outstandingCents, 1500)
        XCTAssertEqual(IncomeSettlement.applied(incomeID: activity, data: d), 0)
        XCTAssertFalse(d.payments.contains { $0.id == wrong.id })
        XCTAssertNoThrow(try BackupCodec.decode(BackupCodec.encode(d)))
    }

    func testBulkPaymentStillSettlesOldestLessonsAndRetainsExcessCredit() throws {
        var d=fixture();try add(&d,paid:0);try add(&d,paid:0,offset:100)
        XCTAssertTrue(StudentPayments.collect(clientID:d.clients[0].id,cents:3500,date:date.addingTimeInterval(200),excess:.advance,data:&d))
        XCTAssertEqual(d.income.map(\.outstandingCents),[0,0]);XCTAssertEqual(d.payments.map(\.amountCents).reduce(0,+),3500)
        XCTAssertEqual(IncomeSettlement.available(clientID:d.clients[0].id,data:d),500)
    }
    func testRoundTripKeepsCreditSourcesAndLegacyNilKinds() throws {
        var d=fixture();try add(&d,paid:2000,excess:.advance);try add(&d,paid:1000,offset:100)
        let decoded=try BackupCodec.decode(BackupCodec.encode(d));XCTAssertEqual(decoded.incomeAdvanceUses,d.incomeAdvanceUses)
        XCTAssertNil(decoded.payments.first?.kind);XCTAssertEqual(decoded.payments.first?.receiptKind,.compensation)
        XCTAssertEqual(decoded.payments.map(\.id),d.payments.map(\.id))
    }
    func testCategoriesSortByCashHoursAndMaturedRateNotUnusedAdvances() throws {
        var d=fixture();d.incomeCategories=[.init(id:"job-b",name:"Lavoro B")]
        try add(&d,paid:3000,excess:.advance);try add(&d,paid:1500,person:1,category:"job-b")
        d.incomeCategoryPreferences = .init(customOrder:["job-b","lesson"],selectedIDs:["lesson"],sort:.cash)
        var rows=IncomeCategories.rows(d,period:.all)
        XCTAssertEqual(rows.first?.id,"lesson");XCTAssertEqual(rows.first?.hourlyEuros,15)
        d.incomeCategoryPreferences?.sort = .custom;rows=IncomeCategories.rows(d,period:.all)
        XCTAssertEqual(rows.first?.id,"job-b");XCTAssertEqual(d.incomeCategoryPreferences?.selectedIDs,["lesson"])
        let decoded=try BackupCodec.decode(BackupCodec.encode(d));XCTAssertEqual(decoded.incomeCategoryPreferences,d.incomeCategoryPreferences)
    }
    func testCategoryFiltersDatesAndMissingHoursDoNotInventRates() throws {
        var d=fixture();try add(&d,paid:1500)
        let gift=Client(name:"Regalo QA",rateCents:0,activity:.gift,billing:.fixed);d.clients.append(gift)
        try ManualIncome.register(id:UUID(),client:gift,date:date,minutes:0,amountCents:1000,receivedCents:1000,paymentDate:date,notes:"",data:&d)
        let rows=IncomeCategories.rows(d,period:.all);XCTAssertNil(rows.first{$0.id=="gift"}?.hourlyEuros)
        XCTAssertEqual(IncomeCategories.rows(d,period:.year(1900)).map(\.cashCents).reduce(0,+),0)
        d.incomeCategories=[.init(id:"lesson",name:"Duplicata")];XCTAssertThrowsError(try BackupCodec.decode(BackupCodec.encode(d)))
    }
}
