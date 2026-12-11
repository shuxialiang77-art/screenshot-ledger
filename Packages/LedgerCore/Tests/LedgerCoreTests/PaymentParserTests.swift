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

// MARK: - 资产划转置信降级（2026-12-11 交互审查 arena R2：零钱通/余额宝转入勿当消费）

extension PaymentParserTests {

    func testInternalTransferPageIsCappedLowConfidence() {
        // 「转入零钱通」页：产品专名 + 划转方向词同现 → 强制低置信（确认页黄色提示）
        let blocks = [
            block("零钱通", y: 0.02, h: 0.05),
            block("转入成功", y: 0.07),
            block("¥1,000.00", y: 0.14, h: 0.08),
            block("当前余额 ¥3,200.50", y: 0.30),
        ]
        let result = PaymentParser.parse(blocks: blocks)
        XCTAssertEqual(result.amountCents, 100_000)
        XCTAssertLessThanOrEqual(result.amountConfidence,
                                 PaymentParser.internalTransferConfidenceCap + 0.0001)
        XCTAssertTrue(result.warnings.contains(.lowAmountConfidence))
    }

    func testYuebaoAsPaymentMethodIsNotPenalized() {
        // 「付款方式 余额宝」= 正常消费页，不得降级（误伤回归守卫）
        let blocks = [
            block("付款成功", y: 0.02, h: 0.05),
            block("¥86.30", y: 0.10, h: 0.08),
            block("付款方式 余额宝", y: 0.25),
        ]
        let result = PaymentParser.parse(blocks: blocks)
        XCTAssertEqual(result.amountCents, 8630)
        XCTAssertFalse(result.warnings.contains(.lowAmountConfidence),
                       "付款方式里的余额宝不是资产划转")
    }

    func testInternalTransferKeywordVariants() {
        XCTAssertTrue(PaymentParser.looksLikeInternalTransfer("零钱通\n转入成功"))
        XCTAssertTrue(PaymentParser.looksLikeInternalTransfer("余额宝-自动转入"))
        XCTAssertTrue(PaymentParser.looksLikeInternalTransfer("零钱通转出"))
        // 只有产品名（付款方式）或只有方向词（转账给好友）都不触发
        XCTAssertFalse(PaymentParser.looksLikeInternalTransfer("付款方式 零钱通"))
        XCTAssertFalse(PaymentParser.looksLikeInternalTransfer("转账给好友 ¥200.00"))
        XCTAssertFalse(PaymentParser.looksLikeInternalTransfer("账户余额 ¥100.00"))
    }
}

extension PaymentParserTests {

    // MARK: - 无锚点多金额取小：启发式不得伪装高置信（arena 复审 Stage 47-P1）

    func testNoAnchorMultipleAmountsIsFlaggedLowConfidence() {
        // 双金额无锚点：取小启发式生效，但整页置信度必须压到低置信线下（黄色提示交用户复核）。
        // 注意规则只在成功页触发（StatusDetector 判 success 需状态词），fixture 必须带「支付成功」。
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥45.00", y: 0.10, h: 0.08),
            block("¥15.00", y: 0.30),
        ]
        let result = PaymentParser.parse(blocks: blocks)
        XCTAssertEqual(result.amountCents, 1500, "启发式仍首选更小者")
        XCTAssertLessThanOrEqual(result.amountConfidence,
                                 PaymentParser.noAnchorHeuristicConfidenceCap + 0.0001,
                                 "启发式选择不得伪装成高置信结论")
        XCTAssertTrue(result.warnings.contains(.lowAmountConfidence))
    }

    func testNoAnchorCounterexampleSmallMightNotBeRealPayment() {
        // arena 点名反例：较小金额可能是优惠额/单价，较大金额才是实付——
        // 无锚点时无法从版式区分，规则的立场是「猜小 + 如实示警」而非「保证正确」：
        // 首选仍是小金额，但置信度必须落入低置信档，用户在确认页会看到黄色提示并可改。
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥3.00", y: 0.30),
            block("¥98.00", y: 0.10, h: 0.08),
        ]
        let result = PaymentParser.parse(blocks: blocks)
        XCTAssertEqual(result.amountCents, 300, "无锚点时启发式仍取小（已知取舍）")
        XCTAssertTrue(result.warnings.contains(.lowAmountConfidence),
                      "取小结果必须伴随低置信提示，绝不静默高置信落账")
    }

    func testAnchoredPageKeepsNormalConfidence() {
        // 有锚点页面不受启发式置信压制：实付 ¥15 应保持高置信（对照守卫）
        let blocks = [
            block("支付成功", y: 0.02, h: 0.05),
            block("¥45.00", y: 0.10),
            block("实付 ¥15.00", y: 0.20, h: 0.06),
        ]
        let result = PaymentParser.parse(blocks: blocks)
        XCTAssertEqual(result.amountCents, 1500)
        XCTAssertFalse(result.warnings.contains(.lowAmountConfidence),
                       "有锚点的正常页面不得被无锚点启发式误伤")
    }
}
