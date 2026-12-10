import XCTest
@testable import LedgerCore

final class MoneyParserTests: XCTestCase {

    func testSpecFormats() {
        XCTAssertEqual(MoneyParser.parse("¥38.50"), 3850)
        XCTAssertEqual(MoneyParser.parse("￥38.50"), 3850)          // 全角 ¥
        XCTAssertEqual(MoneyParser.parse("38.50元"), 3850)
        XCTAssertEqual(MoneyParser.parse("RMB 38.50"), 3850)
        XCTAssertEqual(MoneyParser.parse("¥0.01"), 1)
        XCTAssertEqual(MoneyParser.parse("¥1"), 100)
        XCTAssertEqual(MoneyParser.parse("¥28.50"), 2850)
        XCTAssertEqual(MoneyParser.parse("¥100"), 10_000)
        XCTAssertEqual(MoneyParser.parse("¥1,299.00"), 129_900)
    }

    func testLenientForms() {
        XCTAssertEqual(MoneyParser.parse("38.5"), 3850)
        XCTAssertEqual(MoneyParser.parse("38"), 3800)
        XCTAssertEqual(MoneyParser.parse(".50"), 50)
        XCTAssertEqual(MoneyParser.parse("  ¥ 99,999,999.00 "), 9_999_999_900)
    }

    func testInvalidInputs() {
        XCTAssertNil(MoneyParser.parse(""))
        XCTAssertNil(MoneyParser.parse("abc"))
        XCTAssertNil(MoneyParser.parse("¥"))
        XCTAssertNil(MoneyParser.parse("12,00"))      // 千分位不合法
        XCTAssertNil(MoneyParser.parse("1.2.3"))
        XCTAssertNil(MoneyParser.parse("38.505"))     // 超过两位小数
        XCTAssertNil(MoneyParser.parse("¥999,999,999.00")) // 超出上限
    }
}
