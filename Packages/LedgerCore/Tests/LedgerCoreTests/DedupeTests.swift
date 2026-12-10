import XCTest
@testable import LedgerCore

final class DedupeTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day
        comps.hour = hour; comps.minute = minute
        return calendar.date(from: comps)!
    }

    func testMerchantKeyNormalization() {
        XCTAssertEqual(Dedupe.merchantKey("星巴克(万象城店)"), "星巴克")
        XCTAssertEqual(Dedupe.merchantKey(" 星巴克咖啡 "), "星巴克咖啡")
        XCTAssertEqual(Dedupe.merchantKey("瑞幸·咖啡"), "瑞幸咖啡")
        XCTAssertNil(Dedupe.merchantKey("   "))
        XCTAssertNil(Dedupe.merchantKey(nil))
    }

    func testFingerprintStability() {
        let a = Dedupe.fingerprint(platform: .wechat, amountCents: 3850,
                                   merchantKey: "星巴克", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        let b = Dedupe.fingerprint(platform: .wechat, amountCents: 3850,
                                   merchantKey: "星巴克", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        XCTAssertEqual(a, b)
    }

    func testSameMerchantSameAmountDifferentTimeNotDuplicate() {
        let a = Dedupe.fingerprint(platform: .wechat, amountCents: 3850,
                                   merchantKey: "星巴克", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        let b = Dedupe.fingerprint(platform: .wechat, amountCents: 3850,
                                   merchantKey: "星巴克", date: date(2026, 9, 19, 15, 10), calendar: calendar)
        XCTAssertNotEqual(a, b)
        XCTAssertFalse(Dedupe.isSuspectedDuplicate(existing: a, incoming: b))
    }

    func testSameAmountDifferentMerchantNotDuplicate() {
        let a = Dedupe.fingerprint(platform: .wechat, amountCents: 3850,
                                   merchantKey: "星巴克", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        let b = Dedupe.fingerprint(platform: .wechat, amountCents: 3850,
                                   merchantKey: "瑞幸", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        XCTAssertNotEqual(a, b)
    }

    func testMinuteRolloverIsDuplicate() {
        let a = Dedupe.fingerprint(platform: .alipay, amountCents: 8630,
                                   merchantKey: "盒马", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        let b = Dedupe.fingerprint(platform: .alipay, amountCents: 8630,
                                   merchantKey: "盒马", date: date(2026, 9, 19, 14, 32), calendar: calendar)
        XCTAssertTrue(Dedupe.isSuspectedDuplicate(existing: a, incoming: b))
    }
}
