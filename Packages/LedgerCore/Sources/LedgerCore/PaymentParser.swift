import Foundation

/// OCR 解析总输出（spec §6）。
public struct PaymentResult: Sendable {
    public let platform: PayPlatform
    public let platformConfidence: Double
    public let status: PaymentStatus
    public let amountCents: Int64?
    public let amountConfidence: Double
    public let merchant: String?
    public let merchantConfidence: Double
    public let merchantCandidates: [MerchantCandidate]
    public let amountCandidates: [AmountCandidate]
    public let suggestedType: TxnType
    public let suggestedCategory: String
    /// 截图中识别出的支付时间；取不到为 nil（上层回退当前时间，见 ConfirmationView）。
    public let paymentDate: Date?
    public let paymentDateConfidence: Double
    public let warnings: [Warning]

    public enum Warning: String, Sendable, Hashable {
        case notASuccessPage      // 失败/处理中页面
        case noAmount             // 未找到金额
        case lowAmountConfidence  // 金额置信度 < 0.70
        case multipleStrongAmounts// 多个强金额候选（分差 < 15）
        case unknownStatus        // 未识别到支付状态
    }
}

/// 解析 Pipeline 门面：Platform → Status → Amount → Merchant → Category → Confidence。
/// 输入为 Vision 适配层产出的 [OCRBlock]；本类型只含纯逻辑。
public enum PaymentParser {

    /// 置信度权重（discovery §6.10 实现常量）。
    static let visionWeight = 0.45
    static let scoreWeight = 0.45
    static let scoreSaturation = 80.0
    static let statusWeight = 0.10

    public static func parse(blocks: [OCRBlock],
                             learnedCategory: String? = nil,
                             now: Date = Date(),
                             timeZone: TimeZone = .current) -> PaymentResult {
        let normalized = OCRBlock.sortedTopDown(blocks).map {
            OCRBlock(text: TextNormalizer.normalize($0.text), rect: $0.rect, confidence: $0.confidence)
        }
        let fullText = normalized.map(\.text).joined(separator: "\n")

        let platformResult = PlatformDetector.detect(blocks: normalized)
        let statusResult = StatusDetector.detect(blocks: normalized)

        let allCandidates = AmountExtractor.extract(blocks: normalized, status: statusResult.status)
        var warnings: [PaymentResult.Warning] = []

        // ---- 金额 ----
        var top: AmountCandidate?
        if statusResult.status == .failed || statusResult.status == .processing {
            warnings.append(.notASuccessPage)
        }
        if allCandidates.isEmpty {
            warnings.append(.noAmount)
        } else {
            top = allCandidates[0]
            if allCandidates.count >= 2, allCandidates[0].score - allCandidates[1].score < 15 {
                warnings.append(.multipleStrongAmounts)
            }
        }

        let amountConfidence: Double
        if let top {
            amountConfidence = confidence(vision: top.visionConfidence, score: top.score, status: statusResult.status)
            if amountConfidence < 0.70 { warnings.append(.lowAmountConfidence) }
        } else {
            amountConfidence = 0
        }

        if statusResult.status == .unknown { warnings.append(.unknownStatus) }

        // ---- 商户（宁缺勿错：< 0.5 置空）----
        let merchantCandidate = MerchantExtractor.extract(blocks: normalized)
        let merchant: String?
        var merchantConfidence = 0.0
        if let candidate = merchantCandidate {
            merchantConfidence = candidate.confidence
            merchant = candidate.confidence >= 0.5 ? candidate.name : nil
        } else {
            merchant = nil
        }

        // ---- 类型与分类 ----
        let isRefund = statusResult.status == .refund
        let type: TxnType = isRefund ? .income : .expense
        let category = CategoryRecommender.recommend(
            type: type,
            merchant: merchant,
            contextText: fullText,
            learnedCategory: learnedCategory)

        // ---- 支付时间（宁缺勿错：nil 时上层回退当前时间）----
        let timeCandidate = PaymentTimeExtractor.extract(blocks: normalized, now: now, timeZone: timeZone)

        return PaymentResult(
            platform: platformResult.platform,
            platformConfidence: platformResult.confidence,
            status: statusResult.status,
            amountCents: top?.amountCents,
            amountConfidence: amountConfidence,
            merchant: merchant,
            merchantConfidence: merchantConfidence,
            merchantCandidates: merchantCandidate.map { [$0] } ?? [],
            amountCandidates: allCandidates,
            suggestedType: type,
            suggestedCategory: category,
            paymentDate: timeCandidate?.date,
            paymentDateConfidence: timeCandidate?.confidence ?? 0,
            warnings: warnings)
    }

    static func statusBonus(_ status: PaymentStatus) -> Double {
        switch status {
        case .success: return 1.0
        case .refund: return 0.9
        case .unknown: return 0.7
        case .failed, .processing: return 0.0
        }
    }

    /// `conf = 0.45×vision + 0.45×min(1, score/80) + 0.10×statusBonus`
    public static func confidence(vision: Double, score: Double, status: PaymentStatus) -> Double {
        let normalizedScore = min(1.0, score / scoreSaturation)
        return min(1.0, visionWeight * vision + scoreWeight * normalizedScore + statusWeight * statusBonus(status))
    }
}
