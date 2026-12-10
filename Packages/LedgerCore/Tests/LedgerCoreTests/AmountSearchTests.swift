import XCTest
@testable import LedgerCore

/// 金额搜索规则（2026-10-26 收支明细搜索修复附带：搜索框承诺「金额」但原实现未匹配）。
final class AmountSearchTests: XCTestCase {

    func testNormalizedQueryRejectsNonNumeric() {
        XCTAssertNil(AmountSearch.normalizedQuery(""))
        XCTAssertNil(AmountSearch.normalizedQuery("   "))
        XCTAssertNil(AmountSearch.normalizedQuery("."))
        XCTAssertNil(AmountSearch.normalizedQuery(","))
        XCTAssertNil(AmountSearch.normalizedQuery(",,,"))
        XCTAssertNil(AmountSearch.normalizedQuery("¥"))
        XCTAssertNil(AmountSearch.normalizedQuery("咖啡"))
        XCTAssertNil(AmountSearch.normalizedQuery("abc"))
        // 全角数字不是 ASCII 数字：不参与金额匹配（格式化金额恒为 ASCII）
        XCTAssertNil(AmountSearch.normalizedQuery("２５"))
    }

    func testNormalizedQueryStripsSeparators() {
        XCTAssertEqual(AmountSearch.normalizedQuery(" 25 "), "25")
        XCTAssertEqual(AmountSearch.normalizedQuery("1,299"), "1299")
        XCTAssertEqual(AmountSearch.normalizedQuery("¥25.5"), "25.5")
        XCTAssertEqual(AmountSearch.normalizedQuery("25."), "25.")
        // 简单一致规则：逗号一律视作千分位分隔符去掉（"25,5" → "255"），不做小数点猜测
        XCTAssertEqual(AmountSearch.normalizedQuery("25,5"), "255")
        // 混合文本保留原样（由文本字段各自匹配，本函数只负责金额侧）
        XCTAssertEqual(AmountSearch.normalizedQuery("咖啡25"), "咖啡25")
        XCTAssertEqual(AmountSearch.normalizedQuery("-25"), "-25")
    }

    func testMatchesByDigitsSubstring() {
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: "25"))        // 25.50
        XCTAssertTrue(AmountSearch.matches(cents: 12500, query: "25"))       // 125.00
        XCTAssertTrue(AmountSearch.matches(cents: 129900, query: "1299"))    // 1,299.00
        XCTAssertTrue(AmountSearch.matches(cents: 129900, query: "1,299"))
        XCTAssertTrue(AmountSearch.matches(cents: 129900, query: "1299.00"))
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: "25.5"))
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: "25.50"))
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: "25."))
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: "¥25.5"))
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: " 25 "))
        XCTAssertTrue(AmountSearch.matches(cents: 2550, query: "50"))        // 尾部子串也算
        XCTAssertTrue(AmountSearch.matches(cents: 15_000, query: "150"))     // 收入 150.00 同口径
        XCTAssertTrue(AmountSearch.matches(cents: -2550, query: "25.5"))     // 按绝对值
    }

    func testMatchesRejectsPunctuationAndMisses() {
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: "999"))
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: "."))       // 纯标点不借小数点命中
        XCTAssertFalse(AmountSearch.matches(cents: 129900, query: ","))     // 纯逗号不借千分位命中
        XCTAssertFalse(AmountSearch.matches(cents: 129900, query: ",,,"))
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: "咖啡"))    // 文本查询走文本字段
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: "咖啡25"))  // 不做跨字段组合解析
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: "-25"))     // 负号不是方向筛选
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: "  "))
        XCTAssertFalse(AmountSearch.matches(cents: 2550, query: ""))
    }
}
