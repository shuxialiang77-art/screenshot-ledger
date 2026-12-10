import XCTest
@testable import LedgerCore

final class DetectorTests: XCTestCase {

    private func block(_ text: String, y: Double, h: Double = 0.03, conf: Double = 0.9) -> OCRBlock {
        OCRBlock(text: text, rect: NormalizedRect(x: 0.1, y: y, width: 0.8, height: h), confidence: conf)
    }

    // MARK: - Platform

    func testWechatDetection() {
        let blocks = [
            block("支付成功", y: 0.02),
            block("收款方：星巴克", y: 0.10),
            block("付款方式：零钱", y: 0.16),
            block("商户单号 42000188", y: 0.22),
            block("微信支付", y: 0.28),
        ]
        let result = PlatformDetector.detect(blocks: blocks)
        XCTAssertEqual(result.platform, .wechat)
        XCTAssertGreaterThanOrEqual(result.confidence, 0.8)
    }

    func testAlipayDetection() {
        let blocks = [
            block("付款成功", y: 0.02),
            block("收款方 盒马", y: 0.10),
            block("付款方式 余额宝", y: 0.16),
            block("订单号 2026091920001", y: 0.22),
        ]
        let result = PlatformDetector.detect(blocks: blocks)
        XCTAssertEqual(result.platform, .alipay)
    }

    func testUnknownPlatform() {
        let blocks = [block("hello world", y: 0.1), block("123456", y: 0.2)]
        XCTAssertEqual(PlatformDetector.detect(blocks: blocks).platform, .unknown)
    }

    // MARK: - Status

    func testSuccessStatus() {
        let result = StatusDetector.detect(blocks: [block("支付成功", y: 0.1)])
        XCTAssertEqual(result.status, .success)
        XCTAssertEqual(result.confidence, 0.9)
    }

    func testFailedStatusMustNotBeSuccess() {
        let result = StatusDetector.detect(blocks: [block("支付失败", y: 0.1), block("¥100.00", y: 0.2)])
        XCTAssertEqual(result.status, .failed)
    }

    func testProcessingStatus() {
        XCTAssertEqual(StatusDetector.detect(blocks: [block("银行处理中", y: 0.1)]).status, .processing)
    }

    func testRefundStatus() {
        let result = StatusDetector.detect(blocks: [block("退款成功", y: 0.1), block("退款金额 ¥19.90", y: 0.2)])
        XCTAssertEqual(result.status, .refund)
    }

    func testUnknownStatus() {
        XCTAssertEqual(StatusDetector.detect(blocks: [block("随便什么", y: 0.1)]).status, .unknown)
    }
}
