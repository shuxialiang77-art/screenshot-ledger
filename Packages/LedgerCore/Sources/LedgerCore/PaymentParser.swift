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
            var value = confidence(vision: top.visionConfidence, score: top.score, status: statusResult.status)
            // 零钱通/余额宝资产划转（转入/转出，2026-12-11 交互审查 arena R2 裁决）：版式与付款页
            // 几乎一致，OCR 极易当成消费支出；解析层静默前置降级（不加新 UI 层、零新增点击），
            // 把金额置信度压到低置信阈值之下 → 确认页走既有黄色低置信提示，交用户复核。
            if looksLikeInternalTransfer(fullText) {
                value = min(value, internalTransferConfidenceCap)
            }
            // 无锚点多金额取小是启发式（arena 复审 Stage 47-P1：不能让启发式选择伪装成高置信）：
            // 页面本就模糊——两个金额都没有语境词，取小只是更可能的猜测；
            // 无论选了哪个，置信度压到低置信线下，黄色提示交用户复核。
            if top.isNoAnchorHeuristic {
                value = min(value, noAnchorHeuristicConfidenceCap)
            }
            amountConfidence = value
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

    /// 资产划转识别（转入零钱通/余额宝等）。必须**产品专名 + 划转方向词同时命中**：
    /// 「零钱通」「余额宝」单独出现常是付款方式（「付款方式 余额宝」= 正常消费），
    /// 只按产品名降级会误伤；「转入/转出」单独出现又太泛。两者同现才是资产划转页。
    /// 「余额」「理财」等泛词不收（普通账单页常含「余额」）。
    static let internalTransferProducts = ["零钱通", "余额宝"]
    static let internalTransferVerbs = ["转入", "转出"]

    /// 命中资产划转后的金额置信度上限（< 0.70 低置信阈值，必然触发黄色提示）。
    static let internalTransferConfidenceCap = 0.55

    /// 无锚点多金额取小启发式页面的金额置信度上限（同样必过低置信线）。
    static let noAnchorHeuristicConfidenceCap = 0.65

    static func looksLikeInternalTransfer(_ fullText: String) -> Bool {
        internalTransferProducts.contains { fullText.contains($0) }
            && internalTransferVerbs.contains { fullText.contains($0) }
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
