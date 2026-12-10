import XCTest
@testable import LedgerCore

final class AmountExtractorTests: XCTestCase {

    private func block(_ text: String, y: Double, h: Double = 0.03, x: Double = 0.1, w: Double = 0.8, conf: Double = 0.9) -> OCRBlock {
        OCRBlock(text: text, rect: NormalizedRect(x: x, y: y, width: w, height: h), confidence: conf)
    }

    func testSimpleSuccessPageBigAmount() {
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥38.50", y: 0.10, h: 0.08),
            block("收款方：瑞幸咖啡", y: 0.25),
            block("付款方式：零钱", y: 0.30),
        ]
        let candidates = AmountExtractor.extract(blocks: blocks, status: .success)
        XCTAssertEqual(candidates.first?.amountCents, 3850)
        XCTAssertTrue(candidates.first?.reasons.contains(where: { $0.contains("居中大字") }) ?? false)
    }

    /// 订单 ¥100 / 优惠 ¥20 / 实付 ¥80 → 必须识别 ¥80（spec §24）。
    func testDiscountComboPicksActualPayment() {
        let blocks = [
            block("订单金额 ¥100.00", y: 0.05),
            block("优惠 ¥20.00", y: 0.12),
            block("实付 ¥80.00", y: 0.20, h: 0.04),
            block("支付成功", y: 0.30, h: 0.05),
        ]
        let candidates = AmountExtractor.extract(blocks: blocks, status: .success)
        XCTAssertEqual(candidates.first?.amountCents, 8000)
        // 优惠金额必须被负向语境压掉
        XCTAssertFalse(candidates.contains { $0.amountCents == 2000 })
    }

    func testSpecAmountFormats() {
        // spec §51 的字面量形态都应产生对应金额候选
        let cases: [(String, Int64)] = [
            ("¥0.01", 1), ("¥1", 100), ("¥28.50", 2850), ("¥100", 10_000),
            ("¥1,299.00", 129_900), ("￥38.50", 3850), ("38.50元", 3850), ("RMB 38.50", 3850),
        ]
        for (text, expected) in cases {
            let candidates = AmountExtractor.extract(blocks: [block(text, y: 0.1, h: 0.08)], status: .success)
            XCTAssertEqual(candidates.first?.amountCents, expected, "输入: \(text)")
        }
    }

    func testOCRConfusionInDigitContext() {
        let candidates = AmountExtractor.extract(blocks: [block("¥3B.lO", y: 0.1, h: 0.08)], status: .success)
        // 3B.lO → 38.10
        XCTAssertEqual(candidates.first?.amountCents, 3810)
    }

    func testBalanceAndTimeAreSuppressed() {
        let blocks = [
            block("可用余额 ¥1,234.56", y: 0.05),
            block("支付时间 2026-09-19 14:32", y: 0.15),
            block("实付 ¥28.50", y: 0.25),
        ]
        let candidates = AmountExtractor.extract(blocks: blocks, status: .success)
        XCTAssertEqual(candidates.first?.amountCents, 2850)
        XCTAssertFalse(candidates.contains { $0.amountCents == 123_456 })
        XCTAssertFalse(candidates.contains { $0.amountCents == 202_600 })
    }

    func testMultipleStrongAmountsRanking() {
        let blocks = [
            block("¥100.00", y: 0.05, h: 0.08),
            block("¥80.00", y: 0.20, h: 0.08),
        ]
        let candidates = AmountExtractor.extract(blocks: blocks, status: .success)
        // 两个居中大字金额都保留，评分接近时靠金额稳定排序
        XCTAssertEqual(candidates.count, 2)
    }

    func testFailedPagePenalizesAmounts() {
        let withFailure = AmountExtractor.extract(
            blocks: [block("实付 ¥80.00", y: 0.1, h: 0.05)], status: .failed)
        let withSuccess = AmountExtractor.extract(
            blocks: [block("实付 ¥80.00", y: 0.1, h: 0.05)], status: .success)
        XCTAssertLessThan(withFailure[0].score, withSuccess[0].score)
    }

    func testZeroAmountsAreIgnored() {
        let candidates = AmountExtractor.extract(blocks: [block("¥0.00", y: 0.1)], status: .success)
        XCTAssertTrue(candidates.isEmpty)
    }
}
