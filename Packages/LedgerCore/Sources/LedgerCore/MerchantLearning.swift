import Foundation

/// 商户分类学习规则的新鲜度与权重（90 天衰减，spec 待办收尾）。
///
/// 衰减语义：规则「参与自动推荐」的有效窗口 = 最近 90 天内有确认记录；
/// 超窗后不再自动套用（保留数据，用户再次确认即续期）。
/// 多条候选冲突时取「最近 + 高 hit」：`score = min(hitCount, 20) × 新鲜度`。
public enum MerchantLearning {

    public static let defaultWindowDays = 90

    @discardableResult
    public static func isActive(_ ruleUpdatedAt: Date, now: Date, windowDays: Int = defaultWindowDays) -> Bool {
        ruleUpdatedAt >= now.addingTimeInterval(-Double(windowDays) * 86_400)
    }

    public static func score(hitCount: Int, updatedAt: Date, now: Date,
                             windowDays: Int = defaultWindowDays) -> Double {
        guard isActive(updatedAt, now: now, windowDays: windowDays) else { return 0 }
        let days = max(0, now.timeIntervalSince(updatedAt) / 86_400)
        let recency = 1.0 - days / Double(windowDays)
        return Double(min(max(hitCount, 1), 20)) * recency
    }
}
