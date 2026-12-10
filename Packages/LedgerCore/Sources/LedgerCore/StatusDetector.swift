import Foundation

/// 支付状态检测（spec §23）。失败/处理中绝不能记成成功支出。
public enum StatusDetector {

    // (关键词, 权重)。检测按 failed > processing > refund > success 的安全优先级。
    static let failedWords: [(String, Double)] = [
        ("支付失败", 3), ("付款失败", 3), ("交易失败", 3), ("扣款失败", 3),
    ]
    static let processingWords: [(String, Double)] = [
        ("处理中", 3), ("银行处理中", 3), ("等待付款", 2), ("正在支付", 2),
    ]
    static let refundWords: [(String, Double)] = [
        ("退款成功", 3), ("已退款", 2), ("退款金额", 2), ("退款", 1),
    ]
    static let successWords: [(String, Double)] = [
        ("支付成功", 3), ("付款成功", 3), ("交易成功", 2), ("已支付", 2), ("支付完成", 2),
    ]

    public struct Result: Sendable, Hashable {
        public let status: PaymentStatus
        public let confidence: Double
        public let matched: String?
    }

    public static func detect(blocks: [OCRBlock]) -> Result {
        let text = blocks.map { TextNormalizer.normalize($0.text) }.joined(separator: "\n")

        func best(_ table: [(String, Double)]) -> Double {
            table.compactMap { text.contains($0.0) ? $0.1 : nil }.max() ?? 0
        }

        let failed = best(failedWords)
        let processing = best(processingWords)
        let refund = best(refundWords)
        let success = best(successWords)

        // 安全优先：失败 > 处理中 > 退款 > 成功
        let ordered: [(Double, PaymentStatus)] = [
            (failed, .failed), (processing, .processing), (refund, .refund), (success, .success),
        ]
        guard let winner = ordered.max(by: { $0.0 < $1.0 }), winner.0 > 0 else {
            return Result(status: .unknown, confidence: 0.3, matched: nil)
        }
        let confidence: Double
        switch winner.0 {
        case 3: confidence = 0.9
        case 2: confidence = 0.75
        default: confidence = 0.6
        }
        let matched = matchedWord(for: winner.1, in: text)
        return Result(status: winner.1, confidence: confidence, matched: matched)
    }

    static func matchedWord(for status: PaymentStatus, in text: String) -> String? {
        let table: [(String, Double)]
        switch status {
        case .failed: table = failedWords
        case .processing: table = processingWords
        case .refund: table = refundWords
        case .success: table = successWords
        case .unknown: return nil
        }
        return table.first { text.contains($0.0) }?.0
    }
}
