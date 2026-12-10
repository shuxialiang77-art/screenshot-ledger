import Foundation

/// 商户候选（spec §27：商户准确性第二优先，宁缺勿错）。
public struct MerchantCandidate: Sendable, Hashable {
    public let name: String
    public let confidence: Double
    /// 命中来源：锚点词、同行右值或 "fallback"。
    public let source: String
}

/// 商户提取：锚点词邻近取值 + 过滤词防御，无锚点时低置信回退。
///
/// 真实账单详情页（微信/支付宝 2026 版）为「左标签列 + 右值列」两列布局：
/// - 标签块（如「商户全称」）命中锚点后，剩余部分是标签续词而非商户名，
///   此时真正的值在**同一行的右侧块**；
/// - 页脚功能链接（「在此商户的交易」等）含锚点词，须按纵坐标排除；
/// - 顶部回退需避开状态栏（y 过小）与低置信垃圾块。
public enum MerchantExtractor {

    static let anchors = ["收款方", "收款商户", "付款给", "转账给", "商家", "商户"]
    static let filterWords = [
        "本人", "零钱", "零钱通", "余额宝", "余额", "银行卡", "银行", "零钱明细",
        "订单号", "商户单号", "转账单号", "交易单号", "单号", "编号",
        "支付时间", "付款时间", "交易时间", "时间", "日期",
        "支付方式", "付款方式", "支付金额", "付款金额", "金额",
        "微信支付", "支付宝", "支付成功", "付款成功", "交易成功", "支付失败", "退款", "转账",
        // 账单详情页的导航/页脚 chrome（真机冒烟 2026-09-20 补）
        "交易详情", "账单详情", "全部账单", "账单服务", "账单管理", "服务",
        "查看往来记录", "联系商家", "申请电子凭证", "申请电子回单",
        "发起群收款", "对订单有疑惑", "在此商户的交易", "小程序", "喜欢",
    ]
    /// 「锚点 + 续词」构成完整标签（如 商户+全称）→ 值在右侧同行，不是本块剩余文本。
    static let labelFragments = [
        "全称", "机构", "单号", "方式", "说明", "时间", "金额",
        "状态", "分类", "标签", "奖励", "明细", "名称", "编号", "商品",
    ]

    public static func extract(blocks: [OCRBlock]) -> MerchantCandidate? {
        let normalized = OCRBlock.sortedTopDown(blocks).map {
            OCRBlock(text: TextNormalizer.normalize($0.text), rect: $0.rect, confidence: $0.confidence)
        }
        guard !normalized.isEmpty else { return nil }
        let median = OCRBlock.medianLineHeight(of: normalized)

        for (index, block) in normalized.enumerated() {
            // 页脚功能链接区（「在此商户的交易」等）不参与锚点匹配
            guard block.rect.centerY < 0.85 else { continue }
            for anchor in anchors {
                // 「商户」单独作为锚点时跳过「商户单号」行
                if anchor == "商户" && block.text.contains("商户单号") { continue }
                guard let range = block.text.range(of: anchor) else { continue }

                let after = String(block.text[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " :：-—·|"))
                // 标签续词（「商户全称」→「全称」）：找同一行右侧的值块
                if labelFragments.contains(after) {
                    if let right = rightNeighbor(of: block, in: normalized, median: median),
                       isValidMerchantName(right.text) {
                        return MerchantCandidate(name: cleaned(right.text),
                                                 confidence: 0.85, source: anchor + "+同行")
                    }
                    continue
                }
                if isValidMerchantName(after) {
                    return MerchantCandidate(name: after, confidence: 0.85, source: anchor)
                }
                // 锚点行右侧为空 → 下方 1.8 行高内的最近文本块
                if index + 1 < normalized.count {
                    let next = normalized[index + 1]
                    if abs(next.rect.centerY - block.rect.centerY) <= median * 1.8,
                       isValidMerchantName(next.text) {
                        return MerchantCandidate(name: cleaned(next.text), confidence: 0.80, source: anchor)
                    }
                }
            }
        }

        // 回退：页面标题区（0.05–0.40）内首个高置信有效文本。
        // 下限 0.05 避开状态栏；Vision 置信 ≥ 0.6 过滤低置信垃圾（真机冒烟：状态栏被误读为「14:05必」conf 0.30）。
        // 先去掉「是其他候选子串」的块（真机冒烟：logo 图标文字「闪购」是标题「淘宝闪购」的子串且更靠上），
        // Vision 置信 ≥ 0.9 的标题给 0.55——刚好过解析器 0.5 门槛，作为可改建议展示；
        // 其余维持 0.45（< 0.5 时上层置空，宁缺勿错）。
        let fallbackCandidates = normalized
            .filter { $0.rect.centerY >= 0.05 && $0.rect.centerY < 0.4 && $0.confidence >= 0.6 }
            .filter { isValidMerchantName($0.text) }
        let chosen = fallbackCandidates.first { block in
            let name = cleaned(block.text)
            return !fallbackCandidates.contains { other in
                let otherName = cleaned(other.text)
                return otherName != name && otherName.contains(name)
            }
        }
        if let chosen {
            let confidence = chosen.confidence >= 0.9 ? 0.55 : 0.45
            return MerchantCandidate(name: cleaned(chosen.text),
                                     confidence: confidence, source: "fallback")
        }
        return nil
    }

    /// 同一行（centerY 相差 ≤ 0.6 行高）且在本块右侧的最近文本块（两列布局的值列）。
    static func rightNeighbor(of block: OCRBlock, in blocks: [OCRBlock], median: Double) -> OCRBlock? {
        var best: OCRBlock?
        var bestGap = Double.greatestFiniteMagnitude
        for candidate in blocks where candidate.rect.centerY != block.rect.centerY
            || candidate.rect.x != block.rect.x || candidate.rect.y != block.rect.y {
            let dy = abs(candidate.rect.centerY - block.rect.centerY)
            guard dy <= median * 0.6 else { continue }
            let gap = candidate.rect.x - block.rect.right
            guard gap >= -0.02, gap < bestGap else { continue }
            best = candidate
            bestGap = gap
        }
        return best
    }

    static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " :：-—·|，,。."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isValidMerchantName(_ raw: String) -> Bool {
        let name = cleaned(raw)
        guard name.count >= 2, name.count <= 24 else { return false }
        guard !filterWords.contains(where: { name.contains($0) }) else { return false }
        // 纯数字/符号不是商户
        let hasLetterOrCJK = name.unicodeScalars.contains { scalar in
            (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF)
                || (scalar.value >= 0x41 && scalar.value <= 0x7A && scalar.properties.isAlphabetic)
        }
        return hasLetterOrCJK
    }
}
