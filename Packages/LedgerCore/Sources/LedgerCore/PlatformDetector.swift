import Foundation

/// 平台识别结果。
public struct PlatformDetection: Sendable, Hashable {
    public let platform: PayPlatform
    public let confidence: Double
}

/// 支付平台识别（spec §22）：关键词计分 + 版式先验，绝不依赖固定屏幕坐标。
public enum PlatformDetector {

    // (关键词, 权重)。平台独有词权重高，两平台共用词权重低。
    static let wechatWords: [(String, Double)] = [
        ("微信支付", 3), ("微信", 2), ("零钱通", 2), ("零钱", 1.5),
        ("商户单号", 1), ("转账单号", 1), ("wxpay", 2),
    ]
    static let alipayWords: [(String, Double)] = [
        ("支付宝", 3), ("余额宝", 2), ("花呗", 2), ("alipay", 2),
        ("付款方式", 0.5), ("订单号", 0.5),
    ]
    static let sharedWords: [(String, Double)] = [
        ("收款方", 0.5), ("付款成功", 0.5), ("支付成功", 0.5),
    ]

    public static func detect(blocks: [OCRBlock]) -> PlatformDetection {
        let texts = blocks.map { TextNormalizer.normalize($0.text).lowercased() }
        var wechat = 0.0
        var alipay = 0.0

        for text in texts {
            for (word, weight) in wechatWords where text.contains(word) { wechat += weight }
            for (word, weight) in alipayWords where text.contains(word) { alipay += weight }
            for (word, weight) in sharedWords where text.contains(word) {
                wechat += weight
                alipay += weight
            }
        }

        let top = max(wechat, alipay)
        guard top >= 2 else {
            return PlatformDetection(platform: .unknown, confidence: 0.3)
        }
        let platform: PayPlatform = wechat >= alipay ? .wechat : .alipay
        let confidence = min(0.95, 0.5 + 0.1 * top)
        return PlatformDetection(platform: platform, confidence: confidence)
    }
}
