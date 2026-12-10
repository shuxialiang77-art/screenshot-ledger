import Foundation

/// 金额搜索（搜索框承诺可搜「金额」）：纯字符串口径，不引入浮点。
/// 匹配规则 = 把查询与格式化金额（MoneyFormatter.digits，如 "1,299.00"）
/// 都去掉千分位逗号 / 空格 / 「¥」后做子串包含："25" 命中 25.50 与 125.00，
/// "1299" 命中 1,299.00，"25.5" 命中 25.50。
/// 只有含至少一个 ASCII 数字的查询才参与金额匹配——避免「.」「,」这类纯标点
/// 借固定小数位/千分位格式命中全部流水；负号不做「支出方向」语义。
public enum AmountSearch {

    /// 归一化查询：去空格、千分位逗号与「¥」；不含 ASCII 数字时返回 nil（不参与金额匹配）。
    public static func normalizedQuery(_ raw: String) -> String? {
        let stripped = raw.filter { !$0.isWhitespace && $0 != "," && $0 != "¥" }
        guard stripped.contains(where: { $0.isASCII && $0.isNumber }) else { return nil }
        return stripped
    }

    /// 该笔金额是否命中查询（收入/支出同口径按绝对值匹配）。
    public static func matches(cents: Int64, query: String) -> Bool {
        guard let q = normalizedQuery(query) else { return false }
        let digits = MoneyFormatter.digits(cents: cents)
            .replacingOccurrences(of: MoneyFormatter.groupingSeparator, with: "")
        return digits.contains(q)
    }
}
