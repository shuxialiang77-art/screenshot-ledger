import Foundation

/// 文本归一化：OCR 结果进入解析前的统一清洗。
/// 只做无争议的字符映射，混淆修正（O→0 等）仅在金额扫描的数字上下文中进行（见 MoneyScanner）。
public enum TextNormalizer {

    /// 全角 → 半角，全角空格 → 空格，全角人民币 ￥ → 半角 ¥。
    public static func normalize(_ raw: String) -> String {
        var out = String()
        out.reserveCapacity(raw.count)
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x3000:
                out.unicodeScalars.append(" ")
            case 0xFFE5: // ￥
                out.unicodeScalars.append("¥")
            case 0xFF01...0xFF5E:
                out.unicodeScalars.append(Unicode.Scalar(scalar.value - 0xFEE0)!)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// 去除首尾货币表达：¥ / ￥(已归一为¥) / RMB / 元 / 块 / CNY。
    public static func stripCurrency(_ s: String) -> String {
        var t = s
        let prefixes = ["RMB ", "RMB", "CNY "]
        for p in prefixes where t.hasPrefix(p) {
            t.removeFirst(p.count)
        }
        let symbolScalars: Set<Character> = ["¥", "$"]
        while let first = t.first, symbolScalars.contains(first) {
            t.removeFirst()
        }
        while t.hasPrefix(" ") { t.removeFirst() }
        let suffixes = ["元", "块", "CNY", "人民币"]
        var changed = true
        while changed {
            changed = false
            for suf in suffixes where t.hasSuffix(suf) {
                t.removeLast(suf.count)
                changed = true
            }
            while t.hasSuffix(" ") { t.removeLast() }
        }
        return t
    }
}
