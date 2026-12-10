import XCTest
import Foundation
@testable import LedgerCore

/// 愿望清单纯逻辑测试（首页「为愿望攒钱」模块）。
final class WishMathTests: XCTestCase {

    private let cal = Calendar(identifier: .gregorian)

    // MARK: summary 基本口径

    func testSummaryNormalProgress() {
        let s = WishMath.summary(targetCents: 10_000, deposits: [3_000, 2_500])
        XCTAssertEqual(s.depositedCents, 5_500)
        XCTAssertEqual(s.remainingCents, 4_500)
        XCTAssertEqual(s.progress, 0.55, accuracy: 1e-9)
        XCTAssertFalse(s.isAchieved)
    }

    func testSummaryAchievedExactly() {
        let s = WishMath.summary(targetCents: 10_000, deposits: [6_000, 4_000])
        XCTAssertEqual(s.remainingCents, 0)
        XCTAssertEqual(s.progress, 1.0, accuracy: 1e-9)
        XCTAssertTrue(s.isAchieved)
    }

    func testSummaryOverDepositClampsAt100Percent() {
        // 超额省入允许：进度封顶、剩余归零，不出现负数
        let s = WishMath.summary(targetCents: 10_000, deposits: [6_000, 6_000])
        XCTAssertEqual(s.depositedCents, 12_000)
        XCTAssertEqual(s.remainingCents, 0)
        XCTAssertEqual(s.progress, 1.0, accuracy: 1e-9)
        XCTAssertTrue(s.isAchieved)
    }

    func testSummaryEmptyDeposits() {
        let s = WishMath.summary(targetCents: 5_000, deposits: [])
        XCTAssertEqual(s.depositedCents, 0)
        XCTAssertEqual(s.remainingCents, 5_000)
        XCTAssertEqual(s.progress, 0, accuracy: 1e-9)
        XCTAssertFalse(s.isAchieved)
    }

    // MARK: 脏数据与溢出

    func testSummaryIgnoresDirtyDeposits() {
        // ≤0 与超单笔上限的记录按脏数据忽略（与 SavingsContribution 引擎口径一致）
        let s = WishMath.summary(targetCents: 10_000,
                                 deposits: [0, -500, WishMath.maxAmountCents + 1, 4_000])
        XCTAssertEqual(s.depositedCents, 4_000)
        XCTAssertEqual(s.remainingCents, 6_000)
    }

    func testSummaryAcceptsUpperBoundDeposit() {
        let s = WishMath.summary(targetCents: WishMath.maxAmountCents + 5_000,
                                 deposits: [WishMath.maxAmountCents])
        XCTAssertEqual(s.depositedCents, WishMath.maxAmountCents)
    }

    func testSafeSumSaturatesOnOverflowWithoutCrashing() {
        // 单笔有上限导致 summary 实际不可达溢出；饱和分支由 safeSum 直测兜底
        let huge = Int64.max - 3
        XCTAssertEqual(WishMath.safeSum([huge, huge]), Int64.max)
        XCTAssertEqual(WishMath.safeSum([1, 2, 3]), 6)
        XCTAssertEqual(WishMath.safeSum([]), 0)
        // summary 收到脏巨款时忽略之（走不到饱和，也应安全）
        let s = WishMath.summary(targetCents: 10_000, deposits: [huge, huge])
        XCTAssertEqual(s.depositedCents, 0)
        XCTAssertFalse(s.isAchieved)
    }

    func testSummaryZeroTargetIsDefensive() {
        // 创建入口会拦 ≤0 目标；引擎层仍要安全：不除零、不判达成
        let s = WishMath.summary(targetCents: 0, deposits: [1_000])
        XCTAssertEqual(s.progress, 0, accuracy: 1e-9)
        XCTAssertFalse(s.isAchieved)
        XCTAssertEqual(s.remainingCents, 0)
        XCTAssertEqual(s.depositedCents, 1_000)
    }

    func testSummaryNegativeTargetIsDefensive() {
        let s = WishMath.summary(targetCents: -100, deposits: [])
        XCTAssertFalse(s.isAchieved)
        XCTAssertEqual(s.progress, 0, accuracy: 1e-9)
    }

    // MARK: 校验

    func testValidateNormalInput() {
        XCTAssertEqual(WishMath.validate(name: " 新手机 ", targetCents: 599_900,
                                         note: "给旧手机换个下家", wishCount: 2), nil)
    }

    func testValidateEmptyName() {
        XCTAssertEqual(WishMath.validate(name: "   ", targetCents: 100,
                                         note: nil, wishCount: 0), .emptyName)
    }

    func testValidateNameTooLong() {
        let long = String(repeating: "愿", count: WishMath.maxNameLength + 1)
        XCTAssertEqual(WishMath.validate(name: long, targetCents: 100,
                                         note: nil, wishCount: 0), .nameTooLong)
    }

    func testValidateNameAtMaxLengthOK() {
        let name = String(repeating: "愿", count: WishMath.maxNameLength)
        XCTAssertEqual(WishMath.validate(name: name, targetCents: 100,
                                         note: nil, wishCount: 0), nil)
    }

    func testValidateNoteTooLong() {
        let note = String(repeating: "记", count: WishMath.maxNoteLength + 1)
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: 100,
                                         note: note, wishCount: 0), .noteTooLong)
    }

    func testValidateAmountRange() {
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: 0, note: nil, wishCount: 0),
                       .invalidAmount)
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: -1, note: nil, wishCount: 0),
                       .invalidAmount)
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: WishMath.maxAmountCents + 1,
                                         note: nil, wishCount: 0), .invalidAmount)
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: WishMath.maxAmountCents,
                                         note: nil, wishCount: 0), nil)
    }

    func testValidateWishCountLimit() {
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: 100,
                                         note: nil, wishCount: WishMath.maxWishes), .tooManyWishes)
        XCTAssertEqual(WishMath.validate(name: "愿望", targetCents: 100,
                                         note: nil, wishCount: WishMath.maxWishes - 1), nil)
    }

    func testDepositValidity() {
        XCTAssertFalse(WishMath.isValidDeposit(0))
        XCTAssertFalse(WishMath.isValidDeposit(-1))
        XCTAssertTrue(WishMath.isValidDeposit(1))
        XCTAssertTrue(WishMath.isValidDeposit(WishMath.maxAmountCents))
        XCTAssertFalse(WishMath.isValidDeposit(WishMath.maxAmountCents + 1))
    }

    // MARK: 节奏提示

    func testDailyPaceNormal() {
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 18))!
        let deadline = cal.date(byAdding: .day, value: 10, to: now)!
        // 剩余 10000 分（¥100）/ 10 天 = 1000 分/天
        let pace = WishMath.dailyPaceCents(remainingCents: 10_000, deadline: deadline,
                                           now: now, calendar: cal)
        XCTAssertEqual(pace, 1_000)
    }

    func testDailyPaceRoundsUpToJiao() {
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 18))!
        let deadline = cal.date(byAdding: .day, value: 7, to: now)!
        // 1000/7 = 142.86 → 143 → 取整到角 150
        let pace = WishMath.dailyPaceCents(remainingCents: 1_000, deadline: deadline,
                                           now: now, calendar: cal)
        XCTAssertEqual(pace, 150)
    }

    func testDailyPaceReturnsNilWithoutDeadlineOrAchieved() {
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 18))!
        XCTAssertNil(WishMath.dailyPaceCents(remainingCents: 1_000, deadline: nil,
                                             now: now, calendar: cal))
        let deadline = cal.date(byAdding: .day, value: 5, to: now)!
        XCTAssertNil(WishMath.dailyPaceCents(remainingCents: 0, deadline: deadline,
                                             now: now, calendar: cal))
    }

    func testDailyPaceReturnsNilForPastOrTodayDeadline() {
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 12))!
        let today = cal.date(from: DateComponents(year: 2026, month: 11, day: 18))!
        let past = cal.date(byAdding: .day, value: -1, to: today)!
        XCTAssertNil(WishMath.dailyPaceCents(remainingCents: 1_000, deadline: today,
                                             now: now, calendar: cal))
        XCTAssertNil(WishMath.dailyPaceCents(remainingCents: 1_000, deadline: past,
                                             now: now, calendar: cal))
    }
}
