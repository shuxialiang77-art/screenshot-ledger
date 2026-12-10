import Foundation

/// 金额展示格式化。
///
/// 内部金额唯一表示为 `Int64` 分（spec §9）；本类型负责 `3850 → ¥38.50`。
/// 采用手写格式化而非 NumberFormatter，保证 iOS / Windows 单元测试结果逐字符一致。
public enum MoneyFormatter {

    public static let currencySymbol = "¥"
    /// U+2212 MINUS SIGN，比连字符更符合排版（Accessibility：金额不只靠颜色区分，靠符号）。
    public static let minusSign = "−"
    public static let plusSign = "+"
    public static let decimalSeparator = "."
    public static let groupingSeparator = ","
    /// 单笔金额上限 ¥99,999,999.99，防御性截断。
    public static let maxAmountCents: Int64 = 9_999_999_999

    /// 无符号数字部分：`3850 → "38.50"`、`129900 → "1,299.00"`。
    public static func digits(cents: Int64) -> String {
        let magnitude = cents == .min ? Int64.max : Int64(abs(cents))
        let clamped = min(magnitude, maxAmountCents)
        let yuan = clamped / 100
        let fen = clamped % 100

        var grouped = String(yuan)
        if grouped.count > 3 {
            var groups: [String] = []
            var remainder = Substring(grouped)
            while remainder.count > 3 {
                let cut = remainder.index(remainder.endIndex, offsetBy: -3)
                groups.insert(String(remainder[cut...]), at: 0)
                remainder = remainder[..<cut]
            }
            groups.insert(String(remainder), at: 0)
            grouped = groups.joined(separator: groupingSeparator)
        }

        let fenString = fen < 10 ? "0\(fen)" : String(fen)
        return grouped + decimalSeparator + fenString
    }

    /// `3850 → "¥38.50"`、`-3850 → "−¥38.50"`。
    public static func string(cents: Int64) -> String {
        let prefix = cents < 0 ? minusSign : ""
        return prefix + currencySymbol + digits(cents: cents)
    }

    /// 显式符号版（流水行内使用）：支出 `−¥19.90`、收入 `+¥12,000.00`。
    public static func signed(cents: Int64) -> String {
        guard cents != 0 else { return currencySymbol + digits(cents: 0) }
        let sign = cents > 0 ? plusSign : minusSign
        return sign + currencySymbol + digits(cents: cents)
    }

    /// 按交易类型展示：金额恒以正数入库，方向由 type 表达。
    public static func transaction(cents: Int64, type: TxnType) -> String {
        let magnitude = cents == .min ? Int64.max : Int64(abs(cents))
        switch type {
        case .expense:
            return cents < 0 ? string(cents: cents) : minusSign + currencySymbol + digits(cents: magnitude)
        case .income:
            return plusSign + currencySymbol + digits(cents: magnitude)
        case .transfer:
            // 转账无收支方向，只展示金额本身（明细页副标题已标「转账」）。
            return currencySymbol + digits(cents: magnitude)
        }
    }
}
