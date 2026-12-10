import XCTest
@testable import LedgerCore

final class MoneyFormatterTests: XCTestCase {

    func testBasicFormats() {
        XCTAssertEqual(MoneyFormatter.digits(cents: 3850), "38.50")
        XCTAssertEqual(MoneyFormatter.digits(cents: 10000), "100.00")
        XCTAssertEqual(MoneyFormatter.digits(cents: 100), "1.00")
        XCTAssertEqual(MoneyFormatter.digits(cents: 1), "0.01")
        XCTAssertEqual(MoneyFormatter.digits(cents: 0), "0.00")
        XCTAssertEqual(MoneyFormatter.digits(cents: 129900), "1,299.00")
        XCTAssertEqual(MoneyFormatter.digits(cents: 1234567), "12,345.67")
        XCTAssertEqual(MoneyFormatter.digits(cents: MoneyFormatter.maxAmountCents), "99,999,999.99")
    }

    func testSignAndSymbol() {
        XCTAssertEqual(MoneyFormatter.string(cents: 3850), "¥38.50")
        XCTAssertEqual(MoneyFormatter.string(cents: -3850), "−¥38.50")
        XCTAssertEqual(MoneyFormatter.string(cents: 0), "¥0.00")
        XCTAssertEqual(MoneyFormatter.signed(cents: 1_200_000), "+¥12,000.00")
        XCTAssertEqual(MoneyFormatter.signed(cents: -1990), "−¥19.90")
        XCTAssertEqual(MoneyFormatter.signed(cents: 0), "¥0.00")
    }

    func testTransactionByType() {
        XCTAssertEqual(MoneyFormatter.transaction(cents: 1990, type: .expense), "−¥19.90")
        XCTAssertEqual(MoneyFormatter.transaction(cents: 1_200_000, type: .income), "+¥12,000.00")
        // 即使入库带了负号（防御），支出仍展示为减号开头
        XCTAssertEqual(MoneyFormatter.transaction(cents: -1990, type: .expense), "−¥19.90")
    }
}
