import Foundation

/// 历史明细模糊学习（Stage 40，快速文字/手动输入）：
/// 「辣子鸡拌面」不在关键词表、也没存过精确商户规则时，从用户自己的账里找答案——
/// 商户/备注与输入互含的历史支出，按评分推荐其分类。纯 Foundation、零网络；
/// 候选由 App 层从 SwiftData 读出后以值类型传入（包不依赖 SwiftData）。
///
/// 与 MerchantRule 的分工：精确商户规则（保存时写入、90 天窗）优先级更高，
/// 由调用方先行查询；本引擎只在精确规则未命中时兜底。
public enum HistoryCategoryLearner {

    public struct Candidate: Sendable, Equatable {
        public var merchant: String?
        public var note: String?
        public var category: String?
        public var date: Date

        public init(merchant: String?, note: String?, category: String?, date: Date) {
            self.merchant = merchant
            self.note = note
            self.category = category
            self.date = date
        }
    }

    /// 与 MerchantLearning 同窗：90 天内的历史才参与（旧偏好不再自动套用）。
    static let windowDays = 90
    /// 精确商户命中（归一化后完全相等）。
    static let exactScore: Double = 3
    /// 明确互含命中（一方包含另一方且重叠片段 ≥3 字）：一次明确的历史行为即可推荐。
    static let containmentScore: Double = 2
    /// 备注命中 / 短互含（重叠片段仅 2 字）的弱信号：单条不足以推荐，两条叠加才够门槛。
    /// 短互含降级防「美团」连上「美团买菜」这类短前缀误判（Arena 复审 2026-12-08 P0-2）。
    static let noteScore: Double = 1
    /// 采纳门槛 = 一次明确互含（或两条弱信号）。
    static let acceptThreshold: Double = 2

    /// - Parameters:
    ///   - query: 快速文字剩余文本（商户候选）。
    ///   - candidates: 最近支出明细（App 层按日期倒序取 200 条即可）。
    ///   - now: 窗口基准。
    /// 返回得分最高的分类；采纳门槛不足返回 nil（不动分类栏）。平分取最近一次使用。
    public static func suggestCategory(query: String,
                                       candidates: [Candidate],
                                       now: Date = Date(),
                                       calendar: Calendar = .current) -> String? {
        guard let queryKey = Dedupe.merchantKey(query), queryKey.count >= 2 else { return nil }
        let cutoff = calendar.date(byAdding: .day, value: -windowDays, to: now) ?? now
        var scores: [String: Double] = [:]
        var lastUse: [String: Date] = [:]
        for candidate in candidates {
            guard candidate.date >= cutoff,
                  let category = candidate.category, !category.isEmpty else { continue }
            let score = matchScore(queryKey: queryKey, candidate: candidate)
            guard score > 0 else { continue }
            scores[category, default: 0] += score
            lastUse[category] = max(lastUse[category] ?? .distantPast, candidate.date)
        }
        guard let best = scores.max(by: {
            if $0.value != $1.value { return $0.value < $1.value }
            return (lastUse[$0.key] ?? .distantPast) < (lastUse[$1.key] ?? .distantPast)
        }), best.value >= acceptThreshold else { return nil }
        return best.key
    }

    /// 单条历史记录的命中分值（0 = 不相关）。
    /// 商户互含要求双方键 ≥2 字，防「鸡」这类单字误连；双向 contains ⇒ 重叠片段 = 较短方长度。
    static func matchScore(queryKey: String, candidate: Candidate) -> Double {
        if let merchantKey = Dedupe.merchantKey(candidate.merchant) {
            if merchantKey == queryKey { return exactScore }
            if merchantKey.count >= 2,
               merchantKey.contains(queryKey) || queryKey.contains(merchantKey) {
                return min(merchantKey.count, queryKey.count) >= 3
                    ? containmentScore
                    : noteScore
            }
        }
        if let noteKey = Dedupe.merchantKey(candidate.note), noteKey.contains(queryKey) {
            return noteScore
        }
        return 0
    }
}
