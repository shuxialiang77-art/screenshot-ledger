import XCTest
import LedgerCore
@testable import Ledger

/// 随手记账金额输入状态机（T2）。覆盖 Arena 方案 §10.1 验收清单。
final class MoneyInputStateTests: XCTestCase {

    private func state(_ raw: String) -> MoneyInputState {
        var s = MoneyInputState()
        for ch in raw {
            if ch == "." { s.appendDecimalPoint() } else if let d = ch.wholeNumberValue { s.appendDigit(d) }
        }
        return s
    }

    func testBasicDigits() {
        XCTAssertEqual(state("0").cents, 0)
        XCTAssertEqual(state("1").cents, 100)
        XCTAssertEqual(state("123").cents, 12_300)
    }

    func testFractions() {
        XCTAssertEqual(state("0.1").cents, 10)
        XCTAssertEqual(state("0.01").cents, 1)
        XCTAssertEqual(state("12.5").cents, 1_250)
        XCTAssertEqual(state("12.50").cents, 1_250)
    }

    func testTrailingDotAndZeroPreservedWhileEditing() {
        XCTAssertEqual(state("12.").rawValue, "12.")
        XCTAssertEqual(state("12.").parserReadyText, "12")
        XCTAssertEqual(state("12.0").rawValue, "12.0")
    }

    func testSecondDecimalPointIgnored() {
        XCTAssertEqual(state("1.2").appendAndRead(.decimal), "1.2")
    }

    func testThirdFractionDigitIgnored() {
        XCTAssertEqual(state("1.25").appendAndRead(.digit(9)), "1.25")
    }

    func testLeadingZeros() {
        XCTAssertEqual(state("00").rawValue, "0")          // "00" 非法 → 保持 "0"
        XCTAssertEqual(state("0").appendAndRead(.digit(5)), "5") // 0 后直接进位为 5，不出现 "05"
        var s = MoneyInputState()
        s.appendDigit(0)
        s.appendDecimalPoint()
        s.appendDigit(0)
        XCTAssertEqual(s.rawValue, "0.0")
    }

    func testDeleteToEmptyRestoresZero() {
        var s = state("5")
        s.deleteBackward()
        XCTAssertEqual(s.rawValue, "0")
        s.deleteBackward()
        XCTAssertEqual(s.rawValue, "0")
    }

    func testClearRestoresZero() {
        var s = state("123.45")
        s.clear()
        XCTAssertEqual(s.rawValue, "0")
        XCTAssertEqual(s.cents, 0)
    }

    func testOverflowRejected() {
        // 边界修正（T3 回归时发现原预期算错）："92233720368547758.07" 元 = Int64.max 分
        // 恰好不溢出，合法保留；真正溢出的是再加一分（.08）。
        var s = MoneyInputState(rawValue: "92233720368547758.07")
        XCTAssertEqual(s.rawValue, "92233720368547758.07")
        XCTAssertEqual(s.cents, Int64.max)
        // 超出 Int64 分上限的初值 → 回落 "0"
        s = MoneyInputState(rawValue: "92233720368547758.08")
        XCTAssertEqual(s.rawValue, "0")
        // 整数部分继续追加导致溢出 → 拒绝本次输入，原值保留
        s = MoneyInputState()
        for ch in "92233720368547758" { s.appendDigit(ch.wholeNumberValue!) }
        XCTAssertEqual(s.cents, 9_223_372_036_854_775_800)
        s.appendDigit(0) // ×100 将溢出
        XCTAssertEqual(s.rawValue, "92233720368547758")
        // Int64 分上限附近逐位输入：92,233,720,368,547.75 元合法
        s = MoneyInputState()
        for ch in "92233720368547" { s.appendDigit(ch.wholeNumberValue!) }
        s.appendDecimalPoint()
        for ch in "75" { s.appendDigit(ch.wholeNumberValue!) }
        XCTAssertEqual(s.cents, 9_223_372_036_854_775)
        s.appendDigit(9) // 第三位小数，忽略
        XCTAssertEqual(s.rawValue, "92233720368547.75")
    }

    func testConsistentWithMoneyParser() {
        // 状态机与 LedgerCore.MoneyParser 对同一合法输入解析一致（保存前复核用）
        for raw in ["0", "1", "25.5", "12.34", "999.99"] {
            let s = state(raw)
            XCTAssertEqual(MoneyParser.parse(s.parserReadyText), s.cents, "输入 \(raw) 两套解析不一致")
        }
    }

    func testInitFromCents() {
        XCTAssertEqual(MoneyInputState(nonNegativeCents: 0).rawValue, "0")
        XCTAssertEqual(MoneyInputState(nonNegativeCents: 1_250).rawValue, "12.50")
        XCTAssertEqual(MoneyInputState(nonNegativeCents: 12_300).rawValue, "123")
        XCTAssertEqual(MoneyInputState(nonNegativeCents: -5).rawValue, "0")
    }

    func testIsPositive() {
        XCTAssertFalse(state("0").isPositive)
        XCTAssertTrue(state("0.01").isPositive)
    }
}

private extension MoneyInputState {
    /// 测试辅助：追加一个键后回读编辑串。
    func appendAndRead(_ key: Key) -> String {
        var copy = self
        switch key {
        case .decimal: copy.appendDecimalPoint()
        case .digit(let d): copy.appendDigit(d)
        }
        return copy.rawValue
    }
    enum Key { case decimal, digit(Int) }
}
