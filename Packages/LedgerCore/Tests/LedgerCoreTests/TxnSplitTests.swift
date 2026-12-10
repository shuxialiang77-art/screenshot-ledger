import XCTest
@testable import LedgerCore

/// 流水拆分校验：均分预填（含尾差进最后一份）+ 实时校验的独立业务预期（手算）。
final class TxnSplitTests: XCTestCase {

    private func money(_ cents: Int64) -> String { "\(cents)" }

    // MARK: 均分预填

    func testEvenPartsExactDivision() {
        XCTAssertEqual(TxnSplit.evenParts(totalCents: 100, parts: 2), [50, 50])
        XCTAssertEqual(TxnSplit.evenParts(totalCents: 100, parts: 4), [25, 25, 25, 25])
    }

    func testEvenPartsRemainderGoesToLastPart() {
        XCTAssertEqual(TxnSplit.evenParts(totalCents: 100, parts: 3), [33, 33, 34], "尾差应进最后一份")
        XCTAssertEqual(TxnSplit.evenParts(totalCents: 10, parts: 3), [3, 3, 4])
        XCTAssertEqual(TxnSplit.evenParts(totalCents: 2, parts: 2), [1, 1], "每份至少一分的最小用例")
    }

    func testEvenPartsInvalidInputs() {
        XCTAssertNil(TxnSplit.evenParts(totalCents: 0, parts: 2))
        XCTAssertNil(TxnSplit.evenParts(totalCents: -5, parts: 2))
        XCTAssertNil(TxnSplit.evenParts(totalCents: 100, parts: 1), "少于 2 份")
        XCTAssertNil(TxnSplit.evenParts(totalCents: 100, parts: 11), "超过 10 份")
        XCTAssertNil(TxnSplit.evenParts(totalCents: 1, parts: 2), "原额小于份数（每份不足一分）")
    }

    // MARK: 校验

    func testValidatePasses() {
        XCTAssertNil(TxnSplit.validate(totalCents: 100, parts: [50, 50]))
        XCTAssertNil(TxnSplit.validate(totalCents: 100, parts: [33, 33, 34]))
        XCTAssertNil(TxnSplit.validate(totalCents: 300, parts: Array(repeating: 30, count: 10)))
    }

    func testValidateMismatchDiffSign() {
        // 少分：还差 10
        XCTAssertEqual(TxnSplit.validate(totalCents: 100, parts: [50, 40]),
                       .mismatch(diffCents: 10))
        // 多分：超出 5
        XCTAssertEqual(TxnSplit.validate(totalCents: 100, parts: [50, 55]),
                       .mismatch(diffCents: -5))
        XCTAssertEqual(TxnSplit.mismatchMessage(.mismatch(diffCents: 10), money: money), "还差 10 没分完")
        XCTAssertEqual(TxnSplit.mismatchMessage(.mismatch(diffCents: -5), money: money), "超出原金额 5")
    }

    func testValidateInvalidParts() {
        XCTAssertEqual(TxnSplit.validate(totalCents: 100, parts: [0, 100]), .nonPositivePart(index: 1))
        XCTAssertEqual(TxnSplit.validate(totalCents: 100, parts: [60, -1, 41]), .nonPositivePart(index: 2))
        XCTAssertEqual(TxnSplit.validate(totalCents: 100, parts: [100]), .invalidPartCount(min: 2, max: 10))
        XCTAssertEqual(TxnSplit.validate(totalCents: 0, parts: [0, 0]), .invalidTotal)
        XCTAssertEqual(TxnSplit.validate(totalCents: -1, parts: [1, 1]), .invalidTotal)
    }

    func testValidateOverflowDetected() {
        let huge = Int64.max - 1
        // 两份各自合法（> 0），但求和超过 Int64.max（huge + 2 溢出）
        XCTAssertEqual(TxnSplit.validate(totalCents: huge, parts: [huge, 2]), .overflow)
    }
}
