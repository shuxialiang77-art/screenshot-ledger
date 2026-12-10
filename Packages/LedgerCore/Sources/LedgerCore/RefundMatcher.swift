import Foundation

/// 退款 → 原支出的候选匹配（纯启发式，供确认页建议，绝不自动落账）。
///
/// 打分依据（对齐钱迹「退款挂原单」的产品语义）：
/// - 只考虑退款日之前 90 天内的非退款支出；
/// - 同商户 key 强加权（同一商家退款最常见）；
/// - 原支出金额 ≥ 退款金额者优先（部分退款），恰好相等再加权（全额退款）；
/// - 越近越高（衰减线性）。
public enum RefundMatcher {

    public struct Candidate: Sendable, Hashable {
        public let entry: LedgerEntry
        public let score: Double
    }

    public static let lookbackDays = 90

    public static func candidates(refundAmountCents: Int64,
                                  refundDate: Date,
                                  merchantKey: String?,
                                  entries: [LedgerEntry],
                                  calendar: Calendar = .current,
                                  limit: Int = 3) -> [Candidate] {
        let day: TimeInterval = 86_400
        let earliest = refundDate.addingTimeInterval(-Double(lookbackDays) * day)
        var scored: [Candidate] = []
        for entry in entries where entry.type == .expense && !entry.isRefund && !entry.excludeFromStats {
            guard entry.transactionDate <= refundDate, entry.transactionDate >= earliest else { continue }
            let daysAgo = refundDate.timeIntervalSince(entry.transactionDate) / day
            let recency = 1.0 - daysAgo / Double(lookbackDays)
            var score = 0.2 + 0.2 * recency
            if let key = merchantKey, !key.isEmpty, entry.merchantKey == key {
                score += 0.35
            }
            if entry.amountCents == refundAmountCents {
                score += 0.25
            } else if entry.amountCents > refundAmountCents, refundAmountCents > 0 {
                score += 0.1
            } else {
                continue  // 原支出比退款还小：不可能是它的退款
            }
            scored.append(Candidate(entry: entry, score: score))
        }
        return Array(scored.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.entry.transactionDate > $1.entry.transactionDate
        }.prefix(limit))
    }
}
