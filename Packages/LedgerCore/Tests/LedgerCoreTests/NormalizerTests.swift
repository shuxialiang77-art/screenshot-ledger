import XCTest
@testable import LedgerCore

final class NormalizerTests: XCTestCase {

    func testFullWidthToHalfWidth() {
        XCTAssertEqual(TextNormalizer.normalize("￥３８．５０"), "¥38.50")
        XCTAssertEqual(TextNormalizer.normalize("ＡＢＣ１２３"), "ABC123")
        XCTAssertEqual(TextNormalizer.normalize("支付成功"), "支付成功")
    }

    func testFullWidthSpaceAndYen() {
        XCTAssertEqual(TextNormalizer.normalize("实付　¥１０"), "实付 ¥10")
        XCTAssertEqual(TextNormalizer.normalize("￥88"), "¥88")
    }

    func testStripCurrency() {
        XCTAssertEqual(TextNormalizer.stripCurrency("¥38.50"), "38.50")
        XCTAssertEqual(TextNormalizer.stripCurrency("RMB 38.50"), "38.50")
        XCTAssertEqual(TextNormalizer.stripCurrency("38.50元"), "38.50")
        XCTAssertEqual(TextNormalizer.stripCurrency("38.50块"), "38.50")
        XCTAssertEqual(TextNormalizer.stripCurrency("100"), "100")
    }
}
