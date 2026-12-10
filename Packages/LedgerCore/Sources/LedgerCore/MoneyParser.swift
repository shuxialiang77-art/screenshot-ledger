import Foundation

/// 把自由文本中的金额解析为分（用于手动输入与 OCR 候选）。
///
/// 支持：`¥38.50` / `￥38.50` / `38.50` / `38.50元` / `RMB 38.50` / `¥1,299.00` / `¥0.01` / `¥100`。
/// 不支持（返回 nil）：多个小数点、超过 2 位小数、空串、纯符号、超出上限。
public enum MoneyParser {

    public static func parse(_ raw: String) -> Int64? {
        var s = TextNormalizer.normalize(raw)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // 去前后缀货币表达
        s = TextNormalizer.stripCurrency(s)
        s = s.trimmingCharacters(in: .whitespaces)

        guard !s.isEmpty else { return nil }

        let chars = Array(s)
        var yuanDigits: [Character] = []
        var fenDigits: [Character] = []
        var seenDot = false
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c == MoneyFormatter.groupingSeparator.first {
                // 千分位：仅当后面恰好跟 3 位数字时合法
                let next3 = i + 3 < chars.count || i + 3 == chars.count
                guard next3,
                      i + 3 < chars.count + 1,
                      chars.count - (i + 1) >= 3,
                      (1...3).contains(chars[(i + 1)...(i + 3)].count),
                      chars[(i + 1)...(i + 3)].allSatisfy({ $0.isASCII && $0.isWholeNumber })
                else { return nil }
                i += 1
                continue
            }
            if c == MoneyFormatter.decimalSeparator.first {
                guard !seenDot else { return nil }
                seenDot = true
                i += 1
                continue
            }
            guard c.isASCII, c.isWholeNumber, let d = c.wholeNumberValue else { return nil }
            if seenDot {
                guard fenDigits.count < 2 else { return nil }
                fenDigits.append(Character(String(d)))
            } else {
                yuanDigits.append(Character(String(d)))
            }
            i += 1
        }

        guard !yuanDigits.isEmpty || !fenDigits.isEmpty else { return nil }
        // "38.5" 合法（一位小数）；".50" 也允许（补 0 元）
        let yuan = yuanDigits.isEmpty ? 0 : Int64(String(yuanDigits)) ?? 0
        var fen = fenDigits.isEmpty ? 0 : Int64(String(fenDigits)) ?? 0
        if fenDigits.count == 1 { fen *= 10 }

        let total = yuan * 100 + fen
        guard total <= MoneyFormatter.maxAmountCents else { return nil }
        return total
    }
}
