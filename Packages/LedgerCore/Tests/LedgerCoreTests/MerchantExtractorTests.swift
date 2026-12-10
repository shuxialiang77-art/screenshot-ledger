import XCTest
@testable import LedgerCore

final class MerchantExtractorTests: XCTestCase {

    private func block(_ text: String, y: Double, h: Double = 0.03) -> OCRBlock {
        OCRBlock(text: text, rect: NormalizedRect(x: 0.1, y: y, width: 0.8, height: h), confidence: 0.9)
    }

    func testAnchorSameLine() {
        let result = MerchantExtractor.extract(blocks: [
            block("支付成功", y: 0.02),
            block("收款方：星巴克", y: 0.15),
            block("付款方式：零钱", y: 0.25),
        ])
        XCTAssertEqual(result?.name, "星巴克")
        XCTAssertEqual(result?.confidence, 0.85)
    }

    func testAnchorNextLine() {
        let result = MerchantExtractor.extract(blocks: [
            block("收款方", y: 0.40),
            block("星巴克咖啡", y: 0.44),
            block("商户单号 42000188", y: 0.60),
        ])
        XCTAssertEqual(result?.name, "星巴克咖啡")
        XCTAssertEqual(result?.confidence, 0.80)
    }

    func testFilterWordsPreventFalseMerchant() {
        // 锚点行只有过滤词（零钱/银行卡），下方也无有效文本 → 不应给出高置信商户
        let result = MerchantExtractor.extract(blocks: [
            block("收款方：零钱", y: 0.15),
            block("招商银行(1234)", y: 0.20),
            block("支付时间 2026-09-19", y: 0.30),
        ])
        XCTAssertNotEqual(result?.confidence, 0.85)
        if let candidate = result {
            XCTAssertLessThan(candidate.confidence, 0.5)
        }
    }

    func testOrderNumberRowNotMistakenForMerchant() {
        let result = MerchantExtractor.extract(blocks: [
            block("商户单号 4200018820260919", y: 0.60),
            block("支付时间 2026-09-19 14:32", y: 0.66),
        ])
        XCTAssertNil(result)
    }

    func testFallbackHasCappedConfidence() {
        // Vision 高置信标题（≥0.9）→ 0.55：刚好过解析器 0.5 门槛，作为可改建议展示
        let result = MerchantExtractor.extract(blocks: [
            block("微信支付", y: 0.02),
            block("瑞幸咖啡", y: 0.10),
        ])
        XCTAssertEqual(result?.name, "瑞幸咖啡")
        XCTAssertEqual(result?.confidence, 0.55)
        XCTAssertEqual(result?.source, "fallback")
    }

    func testFallbackLowVisionConfidenceStaysBelowGate() {
        // Vision 置信 0.6–0.9 的标题 → 0.45（< 0.5 解析器置空，宁缺勿错）
        let weak = OCRBlock(text: "瑞幸咖啡",
                            rect: NormalizedRect(x: 0.1, y: 0.10, width: 0.8, height: 0.03),
                            confidence: 0.7)
        let result = MerchantExtractor.extract(blocks: [weak])
        XCTAssertEqual(result?.name, "瑞幸咖啡")
        XCTAssertEqual(result?.confidence, 0.45)
    }

    func testEmptyInput() {
        XCTAssertNil(MerchantExtractor.extract(blocks: []))
    }

    // MARK: - 真实账单详情页两列布局（2026-09 真机冒烟发现）

    /// 左标签列「商户全称」命中锚点后，值在右侧同行块。
    func testTwoColumnLabelWithRightNeighborValue() {
        let label = OCRBlock(text: "商户全称",
                             rect: NormalizedRect(x: 0.08, y: 0.55, width: 0.2, height: 0.02),
                             confidence: 1.0)
        let value = OCRBlock(text: "安徽邻几便利店有限公司",
                             rect: NormalizedRect(x: 0.30, y: 0.55, width: 0.6, height: 0.02),
                             confidence: 1.0)
        let result = MerchantExtractor.extract(blocks: [label, value])
        XCTAssertEqual(result?.name, "安徽邻几便利店有限公司")
        XCTAssertEqual(result?.source, "商户+同行")
    }

    /// 页脚功能链接（y > 0.85）含锚点词也不得成为商户。
    func testFooterLinkWithAnchorWordIgnored() {
        let result = MerchantExtractor.extract(blocks: [
            block("支付成功", y: 0.30),
            block("在此商户的交易", y: 0.90),
        ])
        XCTAssertNil(result)
    }

    /// 回退忽略状态栏低置信垃圾块（真实截图把 14:05 误读成「14:05必」conf 0.30）。
    func testFallbackSkipsLowConfidenceStatusBarJunk() {
        let junk = OCRBlock(text: "14:05必",
                            rect: NormalizedRect(x: 0.09, y: 0.023, width: 0.2, height: 0.025),
                            confidence: 0.30)
        let title = OCRBlock(text: "美团",
                             rect: NormalizedRect(x: 0.23, y: 0.151, width: 0.2, height: 0.028),
                             confidence: 1.0)
        let result = MerchantExtractor.extract(blocks: [junk, title])
        XCTAssertEqual(result?.name, "美团")
        XCTAssertEqual(result?.source, "fallback")
    }

    /// 页面标题 chrome（账单详情）不作为回退商户。
    func testFallbackSkipsChromeTitles() {
        let result = MerchantExtractor.extract(blocks: [
            block("账单详情", y: 0.06),
            block("淘宝闪购", y: 0.12),
        ])
        XCTAssertEqual(result?.name, "淘宝闪购")
    }
}
