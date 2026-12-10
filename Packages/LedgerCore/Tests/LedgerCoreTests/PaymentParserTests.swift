import XCTest
@testable import LedgerCore

/// 端到端 fixture：模拟微信/支付宝支付成功页的 OCR 输出版式。
final class PaymentParserTests: XCTestCase {

    private func block(_ text: String, y: Double, h: Double = 0.03, conf: Double = 0.9) -> OCRBlock {
        OCRBlock(text: text, rect: NormalizedRect(x: 0.1, y: y, width: 0.8, height: h), confidence: conf)
    }

    func testWechatSuccessPage() {
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥38.50", y: 0.10, h: 0.08),
            block("付款方式", y: 0.25),
            block("零钱", y: 0.29),
            block("收款方", y: 0.40),
            block("星巴克", y: 0.44),
            block("支付时间 2026-09-19 14:32", y: 0.55),
            block("商户单号 4200018820260919", y: 0.65),
            block("微信支付", y: 0.80),
        ]
        let result = PaymentParser.parse(blocks: blocks)

        XCTAssertEqual(result.platform, .wechat)
        XCTAssertEqual(result.status, .success)
        XCTAssertEqual(result.amountCents, 3850)
        XCTAssertGreaterThanOrEqual(result.amountConfidence, 0.95, "干净成功页应达到一次确认档位")
        XCTAssertEqual(result.merchant, "星巴克")
        XCTAssertEqual(result.suggestedType, .expense)
        XCTAssertEqual(result.suggestedCategory, "餐饮")
        XCTAssertFalse(result.warnings.contains(.noAmount))
    }

    func testAlipaySuccessPage() {
        let blocks = [
            block("付款成功", y: 0.02, h: 0.05),
            block("¥86.30", y: 0.10, h: 0.08),
            block("收款方 盒马", y: 0.25),
            block("付款方式 余额宝", y: 0.31),
            block("订单号 2026091920001234567899", y: 0.42),
        ]
        let result = PaymentParser.parse(blocks: blocks)

        XCTAssertEqual(result.platform, .alipay)
        XCTAssertEqual(result.status, .success)
        XCTAssertEqual(result.amountCents, 8630)
        XCTAssertEqual(result.merchant, "盒马")
        XCTAssertEqual(result.suggestedCategory, "购物")
    }

    func testDiscountComboPage() {
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("订单金额 ¥100.00", y: 0.12),
            block("优惠 ¥20.00", y: 0.20),
            block("实付 ¥80.00", y: 0.28, h: 0.04),
        ]
        let result = PaymentParser.parse(blocks: blocks)
        XCTAssertEqual(result.amountCents, 8000)
        XCTAssertFalse(result.warnings.contains(.multipleStrongAmounts), "实付与订单金额分差应足够大")
    }

    func testFailedPageIsFlagged() {
        let result = PaymentParser.parse(blocks: [
            block("支付失败", y: 0.05, h: 0.05),
            block("¥100.00", y: 0.15, h: 0.06),
        ])
        XCTAssertEqual(result.status, .failed)
        XCTAssertTrue(result.warnings.contains(.notASuccessPage))
    }

    func testProcessingPageIsFlagged() {
        let result = PaymentParser.parse(blocks: [
            block("银行处理中", y: 0.05, h: 0.05),
            block("¥50.00", y: 0.15),
        ])
        XCTAssertEqual(result.status, .processing)
        XCTAssertTrue(result.warnings.contains(.notASuccessPage))
    }

    func testRefundPageSuggestsIncome() {
        let result = PaymentParser.parse(blocks: [
            block("退款成功", y: 0.02, h: 0.05),
            block("退款金额 ¥19.90", y: 0.12),
        ])
        XCTAssertEqual(result.status, .refund)
        XCTAssertEqual(result.amountCents, 1990)
        XCTAssertEqual(result.suggestedType, .income)
        XCTAssertEqual(result.suggestedCategory, "退款")
    }

    func testCroppedScreenshotLowConfidence() {
        let result = PaymentParser.parse(blocks: [block("¥38.50", y: 0.40, h: 0.08)])
        XCTAssertEqual(result.amountCents, 3850)
        XCTAssertEqual(result.platform, .unknown)
        XCTAssertEqual(result.status, .unknown)
        XCTAssertTrue(result.warnings.contains(.unknownStatus))
    }

    func testNoAmountPage() {
        let result = PaymentParser.parse(blocks: [
            block("支付成功", y: 0.05, h: 0.05),
            block("微信支付", y: 0.20),
        ])
        XCTAssertNil(result.amountCents)
        XCTAssertTrue(result.warnings.contains(.noAmount))
    }

    func testLowConfidenceWarning() {
        // 无任何上下文的小号金额 → 置信度应落入低档
        let result = PaymentParser.parse(blocks: [block("88", y: 0.5)])
        if let confidence = result.amountCents != nil ? result.amountConfidence : nil {
            XCTAssertLessThan(confidence, 0.70)
            XCTAssertTrue(result.warnings.contains(.lowAmountConfidence))
        } else {
            XCTAssertTrue(result.warnings.contains(.noAmount))
        }
    }

    func testConfidenceFormulaBounds() {
        // 完美候选：score 饱和 + vision 1.0 + success → 1.0
        XCTAssertEqual(PaymentParser.confidence(vision: 1.0, score: 100, status: .success), 1.0, accuracy: 0.0001)
        // 最弱候选：score 0 + vision 0 + failed → 0
        XCTAssertEqual(PaymentParser.confidence(vision: 0, score: 0, status: .failed), 0.0, accuracy: 0.0001)
    }
}
