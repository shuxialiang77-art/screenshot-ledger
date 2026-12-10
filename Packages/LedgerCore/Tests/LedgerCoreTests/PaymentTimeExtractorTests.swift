import XCTest
@testable import LedgerCore

/// 支付时间提取：真实账单页各版式 + 防御性拒绝（未来时间、垃圾年份、单号行）。
final class PaymentTimeExtractorTests: XCTestCase {

    private var tz: TimeZone { TimeZone(identifier: "Asia/Shanghai")! }
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    private func date(_ year: Int, _ month: Int, _ day: Int,
                      _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day,
                                      hour: hour, minute: minute, second: second))!
    }

    private func block(_ text: String, y: Double, x: Double = 0.1, w: Double = 0.8,
                       h: Double = 0.03, conf: Double = 0.95) -> OCRBlock {
        OCRBlock(text: text, rect: NormalizedRect(x: x, y: y, width: w, height: h), confidence: conf)
    }

    /// 常用基准：2026-10-26 10:00（上海）。
    private var now: Date { date(2026, 10, 26, 10, 0, 0) }

    private func extract(_ blocks: [OCRBlock], now: Date? = nil) -> PaymentTimeCandidate? {
        PaymentTimeExtractor.extract(blocks: blocks, now: now ?? self.now, timeZone: tz)
    }

    // MARK: 同行锚定（支付成功页主版式）

    func testAnchoredFullDatetime() {
        let candidate = extract([block("支付时间 2026-09-19 14:32", y: 0.55)])
        XCTAssertNotNil(candidate)
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 14, 32, 0))
        XCTAssertEqual(candidate?.source, "inline")
        XCTAssertGreaterThanOrEqual(candidate?.confidence ?? 0, 0.8)
    }

    func testAnchoredWithSecondsAndColon() {
        let candidate = extract([block("交易时间：2026-09-19 14:32:05", y: 0.4)])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 14, 32, 5))
    }

    func testAlipayLabelAnchored() {
        let candidate = extract([block("付款时间 2026-10-24 18:33:05", y: 0.5)])
        XCTAssertEqual(candidate?.date, date(2026, 10, 24, 18, 33, 5))
    }

    func testSlashAndDotSeparators() {
        XCTAssertEqual(extract([block("2026/9/19 8:05", y: 0.3)])?.date, date(2026, 9, 19, 8, 5, 0))
        XCTAssertEqual(extract([block("2026.09.19 08:05:09", y: 0.3)])?.date, date(2026, 9, 19, 8, 5, 9))
    }

    func testChineseYearMonthDayFormat() {
        XCTAssertEqual(extract([block("2026年9月19日 14:32", y: 0.3)])?.date, date(2026, 9, 19, 14, 32, 0))
        // OCR 常见吞空格
        XCTAssertEqual(extract([block("2026年9月19日14:32:05", y: 0.3)])?.date, date(2026, 9, 19, 14, 32, 5))
    }

    // MARK: 两列布局（账单详情页）与拆行拼接

    func testTwoColumnLayout() {
        let candidate = extract([
            block("交易时间", y: 0.40, x: 0.08, w: 0.24),
            block("2026-09-19 14:32:05", y: 0.40, x: 0.40, w: 0.5),
        ])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 14, 32, 5))
        XCTAssertEqual(candidate?.source, "column")
    }

    func testSplitLinesPaired() {
        let candidate = extract([
            block("支付时间", y: 0.55),
            block("2026-09-19", y: 0.60),
            block("14:32:05", y: 0.65),
        ])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 14, 32, 5))
    }

    func testSplitLinesWithoutLabel() {
        let candidate = extract([
            block("2026-09-19", y: 0.60),
            block("14:32:05", y: 0.65),
        ])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 14, 32, 5))
    }

    // MARK: 无年份（账单列表行）

    func testNoYearInfersCurrentYear() {
        let candidate = extract([block("9月19日 14:32", y: 0.3)])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 14, 32, 0))
    }

    func testNoYearRollsBackWhenFuture() {
        // 去年 12 月的截图在 1 月补记
        let candidate = extract([block("12月31日 23:00", y: 0.3)], now: date(2027, 1, 5, 10, 0, 0))
        XCTAssertEqual(candidate?.date, date(2026, 12, 31, 23, 0, 0))
    }

    // MARK: 防御性拒绝

    func testExplicitFutureDateRejected() {
        XCTAssertNil(extract([block("支付时间 2027-06-01 12:00", y: 0.3)]))
    }

    func testFutureTimeTodayRejected() {
        // 显式年份不做回退：今天晚些时候的时间不可信，宁可回退当前时间
        XCTAssertNil(extract([block("支付时间 2026-10-26 23:50", y: 0.3)]))
    }

    func testJunkYearRejected() {
        XCTAssertNil(extract([block("支付时间 0999-01-01 00:00", y: 0.3)]))
    }

    func testOrderNumberLineNotMatched() {
        XCTAssertNil(extract([block("商户单号 4200018820260919", y: 0.6)]))
    }

    func testInvalidCalendarDateRejected() {
        XCTAssertNil(extract([block("2026-02-30 12:00", y: 0.3)]))
    }

    func testGarbageTimeFallsBackToDateOnly() {
        // 时/分超出范围是 OCR 噪声，但日期本身可信 → 保留日期（12:00 缺省），丢弃垃圾时间
        let candidate = extract([block("支付时间 2026-09-19 25:99", y: 0.3)])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 12, 0, 0))
    }

    func testEmptyInput() {
        XCTAssertNil(PaymentTimeExtractor.extract(blocks: [], now: now, timeZone: tz))
    }

    // MARK: 置信度分层

    func testDateOnlyDefaultsNoonWithLowerConfidence() {
        let candidate = extract([block("2026-09-19", y: 0.3)])
        XCTAssertEqual(candidate?.date, date(2026, 9, 19, 12, 0, 0))
        XCTAssertEqual(candidate?.source, "dateOnly")
        XCTAssertLessThan(candidate?.confidence ?? 1, 0.7)
    }

    func testAnchoredBeatsStandalone() {
        let anchored = extract([block("支付时间 2026-09-19 14:32", y: 0.3)])
        let standalone = extract([block("2026-09-19 14:32", y: 0.3)])
        XCTAssertGreaterThan(anchored?.confidence ?? 0, standalone?.confidence ?? 0)
    }

    func testLowVisionConfidenceLowersResult() {
        let low = extract([block("支付时间 2026-09-19 14:32", y: 0.3, conf: 0.3)])
        let high = extract([block("支付时间 2026-09-19 14:32", y: 0.3, conf: 0.95)])
        XCTAssertGreaterThan(high?.confidence ?? 0, low?.confidence ?? 0)
    }

    // MARK: 解析管线集成

    func testParserSurfacesPaymentDate() {
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥38.50", y: 0.10, h: 0.08),
            block("收款方 星巴克", y: 0.40),
            block("支付时间 2026-09-19 14:32", y: 0.55),
        ]
        let result = PaymentParser.parse(blocks: blocks, now: now, timeZone: tz)
        XCTAssertEqual(result.paymentDate, date(2026, 9, 19, 14, 32, 0))
        XCTAssertGreaterThan(result.paymentDateConfidence, 0.8)
    }

    func testParserWithoutTimeFallsBackToNil() {
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥38.50", y: 0.10, h: 0.08),
        ]
        let result = PaymentParser.parse(blocks: blocks, now: now, timeZone: tz)
        XCTAssertNil(result.paymentDate)
        XCTAssertEqual(result.paymentDateConfidence, 0)
    }
}
