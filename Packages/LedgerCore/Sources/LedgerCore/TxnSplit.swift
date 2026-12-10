import Foundation

/// 流水拆分校验（T5 账单处理，纯 Foundation）。
/// 拆分 = 一笔账按金额拆成 2…10 笔，拆分前后金额守恒；尾差不自动分配，
/// 由 UI 展示差额让用户调整（如 100 分拆 3 份 = 33/33/34，需用户确认或手动改）。
public enum TxnSplit {

    public enum ValidationError: Equatable, Sendable {
        /// 原金额非法（≤ 0）。
        case invalidTotal
        /// 份数不在 2…maxParts。
        case invalidPartCount(min: Int, max: Int)
        /// 第几份金额非法（≤ 0，1 起始）。
        case nonPositivePart(index: Int)
        /// 合计不足/超出原金额，附带差额（正数 = 还差多少分，负数 = 超了多少分）。
        case mismatch(diffCents: Int64)
        /// 合计累加溢出（防御：份额本身合法但求和溢出）。
        case overflow
    }

    public static let minParts = 2
    public static let maxParts = 10

    /// 均分预填：每份 floor(total/n)，尾差（余数）全部进最后一份，保证 Σ == total。
    /// total ≤ 0 或份数不合法时返回 nil。
    public static func evenParts(totalCents: Int64, parts: Int) -> [Int64]? {
        guard totalCents > 0, (minParts...maxParts).contains(parts),
              totalCents >= Int64(parts) // 每份至少 1 分
        else { return nil }
        let base = totalCents / Int64(parts)
        let remainder = totalCents % Int64(parts)
        var result = [Int64](repeating: base, count: parts)
        result[parts - 1] += remainder
        return result
    }

    /// 校验拆分方案：全部通过返回 nil；否则返回第一个错误（UI 实时校验 + 保存前复核）。
    /// 份额求和用防溢出加法，不允许静默溢出。
    public static func validate(totalCents: Int64, parts: [Int64]) -> ValidationError? {
        guard totalCents > 0 else { return .invalidTotal }
        guard (minParts...maxParts).contains(parts.count) else {
            return .invalidPartCount(min: minParts, max: maxParts)
        }
        var sum: Int64 = 0
        for (index, part) in parts.enumerated() {
            guard part > 0 else { return .nonPositivePart(index: index + 1) }
            let (added, overflow) = sum.addingReportingOverflow(part)
            guard !overflow else { return .overflow }
            sum = added
        }
        if sum != totalCents {
            return .mismatch(diffCents: totalCents - sum)
        }
        return nil
    }

    /// 差额的中文提示（UI 直接展示；正差 = 还差，负差 = 超出）。
    public static func mismatchMessage(_ error: ValidationError, money: (Int64) -> String) -> String? {
        guard case .mismatch(let diff) = error else { return nil }
        return diff > 0
            ? "还差 \(money(diff)) 没分完"
            : "超出原金额 \(money(-diff))"
    }
}
