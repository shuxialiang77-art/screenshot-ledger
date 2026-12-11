import Foundation

/// 金额候选（spec §24）。score 越高越可信。
public struct AmountCandidate: Sendable, Hashable {
    public let amountCents: Int64
    public let rawText: String
    /// 所在文本块的矩形（Vision 行级粒度）。
    public let rect: NormalizedRect
    public let score: Double
    /// 评分依据（中文短语，便于调试与未来展示）。
    public let reasons: [String]
    public let visionConfidence: Double
    /// 该候选出自「无锚点多金额取小」启发式（arena 复审 Stage 47-P1）：
    /// 取小是在替用户赌「更小者更可能是实付」，页面本身是模糊场景——
    /// PaymentParser 据此把金额置信度一并压到低置信线下，黄色提示交用户复核，
    /// 不让启发式选择伪装成高置信结论。
    public let isNoAnchorHeuristic: Bool

    public init(amountCents: Int64, rawText: String, rect: NormalizedRect,
                score: Double, reasons: [String], visionConfidence: Double,
                isNoAnchorHeuristic: Bool = false) {
        self.amountCents = amountCents
        self.rawText = rawText
        self.rect = rect
        self.score = score
        self.reasons = reasons
        self.visionConfidence = visionConfidence
        self.isNoAnchorHeuristic = isNoAnchorHeuristic
    }
}

/// 金额候选提取与评分。纯函数，可全量单测。
public enum AmountExtractor {

    // MARK: - 评分词表（spec §24）

    static let positiveLabels: [(String, Double)] = [
        ("实付", 40), ("实际支付", 40), ("实付款", 40),
        ("付款金额", 35), ("支付金额", 35),
        ("本次支付", 30), ("实际金额", 30),
        ("合计", 20),
        ("退款金额", 40),
    ]

    static let negativeLabels: [(String, Double)] = [
        ("优惠券", -55), ("优惠", -50), ("立减", -50), ("红包", -50),
        ("积分", -50), ("满减", -50), ("节省", -50),
        ("可用余额", -55), ("余额", -50),
        ("原价", -45), ("单价", -45),
        ("订单号", -40), ("单号", -40), ("编号", -40),
        ("时间", -30), ("日期", -30), ("数量", -20),
    ]

    // MARK: - 提取

    public static func extract(blocks: [OCRBlock], status: PaymentStatus) -> [AmountCandidate] {
        let normalized = OCRBlock.sortedTopDown(blocks).map {
            OCRBlock(text: TextNormalizer.normalize($0.text), rect: $0.rect, confidence: $0.confidence)
        }
        guard !normalized.isEmpty else { return [] }
        let medianHeight = OCRBlock.medianLineHeight(of: normalized)

        var result: [AmountCandidate] = []
        var anyLabeled = false
        for (index, block) in normalized.enumerated() {
            let tokens = MoneyScanner.scan(block.text)
            let neighbors = normalized.enumerated()
                .filter { $0.offset != index && abs($0.element.rect.centerY - block.rect.centerY) <= medianHeight * 1.8 }
                .map(\.element)

            for token in tokens where token.cents > 0 {
                let scored = score(token: token, block: block,
                                   blockText: block.text,
                                   neighbors: neighbors,
                                   medianHeight: medianHeight,
                                   status: status)
                if scored.labelDelta != 0 { anyLabeled = true }
                result.append(AmountCandidate(
                    amountCents: token.cents,
                    rawText: token.rawText,
                    rect: block.rect,
                    score: scored.total,
                    reasons: scored.reasons,
                    visionConfidence: block.confidence))
            }
        }

        // 去重：同金额同块只留一个
        var seen = Set<String>()
        let deduped = result.filter { candidate in
            let key = "\(candidate.amountCents)|\(candidate.rect.hashValue)|\(candidate.rawText)"
            if seen.contains(key) { return false }
            seen.insert(key)
            return true
        }
        // 过滤明显噪声：得分过低（无任何上下文支持的裸数字）
        let filtered = deduped
            .filter { $0.score >= 30 }

        // 无锚点多金额取小（2026-12-11 交互审查 arena Q2）：电商/外卖截图常同时出现
        // 商品原价与实付款，且原价字号往往更大（会吃满「居中大字 +30」版式加分）；
        // 页面又没有任何「实付/合计/优惠券」锚点词时，更小的金额是实付的概率显著更高。
        // 只对成功页、且全部候选都无语境标签时生效；降权取 45（=「合计」锚点权重），
        // 语义是「无锚点时版式优势不可信」，但 OCR 识别置信度的显著差距仍能翻盘。
        if status == .success, filtered.count >= 2, !anyLabeled {
            let minimum = filtered.map(\.amountCents).min() ?? 0
            return filtered
                .map { candidate -> AmountCandidate in
                    // 整页进入取小启发式：无论最终选哪个候选，都带上启发式标记
                    //（PaymentParser 据此压低置信度——模糊场景不得伪装成高置信）
                    if candidate.amountCents > minimum {
                        return AmountCandidate(
                            amountCents: candidate.amountCents, rawText: candidate.rawText,
                            rect: candidate.rect, score: max(0, candidate.score - 45),
                            reasons: candidate.reasons + ["无锚点多金额：更小者常见为实付 −45"],
                            visionConfidence: candidate.visionConfidence,
                            isNoAnchorHeuristic: true)
                    }
                    return AmountCandidate(
                        amountCents: candidate.amountCents, rawText: candidate.rawText,
                        rect: candidate.rect, score: candidate.score,
                        reasons: candidate.reasons + ["无锚点多金额页面：整体低置信待复核"],
                        visionConfidence: candidate.visionConfidence,
                        isNoAnchorHeuristic: true)
                }
                .sorted { lhs, rhs in
                    lhs.score != rhs.score ? lhs.score > rhs.score : lhs.amountCents > rhs.amountCents
                }
        }

        return filtered.sorted { lhs, rhs in
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.amountCents > rhs.amountCents
        }
    }

    // MARK: - 评分

    static func score(token: MoneyScanner.MoneyToken, block: OCRBlock, blockText: String,
                      neighbors: [OCRBlock], medianHeight: Double, status: PaymentStatus)
        -> (total: Double, reasons: [String], labelDelta: Double) {
        var total = 10.0
        var reasons: [String] = []
        // 正/负锚点词的实际加减总量：extract 用它判断「页面有没有任何金额语境」
        //（无锚点多金额取小规则只在全部候选 labelDelta == 0 时生效）。
        var labelDelta = 0.0

        total += block.confidence * 20
        reasons.append(String(format: "识别置信度 %.2f", block.confidence))

        let prefix = String(Array(blockText)[..<token.startOffset])
        let suffix = String(Array(blockText)[(token.startOffset + token.length)...])
        let nearbyTexts = [prefix, suffix] + neighbors.map(\.text)

        for (label, weight) in positiveLabels {
            if nearbyTexts.contains(where: { $0.contains(label) }) {
                total += weight
                labelDelta += weight
                reasons.append("正向语境「\(label)」+\(Int(weight))")
            }
        }
        for (label, weight) in negativeLabels {
            if nearbyTexts.contains(where: { $0.contains(label) }) {
                total += weight
                labelDelta += weight
                reasons.append("负向语境「\(label)」\(Int(weight))")
            }
        }

        // 「支付成功页」版式特征：大字号且水平居中
        if block.rect.height > medianHeight * 1.35, abs(block.rect.centerX - 0.5) <= 0.18 {
            total += 30
            reasons.append("居中大字金额 +30")
        }
        // 货币符号
        if token.rawText.contains("¥") || token.rawText.contains("元") || token.rawText.uppercased().contains("RMB") {
            total += 15
            reasons.append("货币符号 +15")
        }
        // 小数位
        if token.decimalCount == 2 {
            total += 10
            reasons.append("两位小数 +10")
        } else if token.decimalCount == 1 {
            total += 5
            reasons.append("一位小数 +5")
        }
        // 失败/处理中页面上的金额不应被采信
        if status == .failed || status == .processing {
            total -= 20
            reasons.append("非成功页面 −20")
        }
        return (max(0, total), reasons, labelDelta)
    }
}

/// 金额字面量扫描器：手写扫描，跨平台行为完全一致。
/// 覆盖 `¥38.50 / ￥38.50(已归一) / 38.50元 / RMB 38.50 / ¥1,299.00 / 100 / 0.01`。
/// OCR 混淆修正（O→0、l→1、B→8 等）仅在数字上下文中生效。
enum MoneyScanner {

    struct MoneyToken {
        let cents: Int64
        let rawText: String
        let startOffset: Int
        let length: Int
        let decimalCount: Int
    }

    static let confusionMap: [Character: Character] = [
        "O": "0", "o": "0",
        "l": "1", "I": "1", "|": "1",
        "B": "8",
    ]

    static func isDigit(_ c: Character) -> Bool {
        c.isASCII && c.isWholeNumber
    }

    static func digit(_ c: Character) -> Character? {
        if isDigit(c) { return c }
        return confusionMap[c]
    }

    static func scan(_ raw: String) -> [MoneyToken] {
        let s = Array(raw)
        var tokens: [MoneyToken] = []
        var i = 0

        while i < s.count {
            var numberStart = i
            var rawStart = i

            // 前缀货币：¥ 后允许一个空格；或紧邻前缀 RMB（含/不含空格）
            if s[i] == "¥" {
                rawStart = i
                var j = i + 1
                if j < s.count, s[j] == " " { j += 1 }
                numberStart = j
            } else if i >= 3, s[i - 3] == "R", s[i - 2] == "M", s[i - 1] == "B" {
                rawStart = i - 3
                numberStart = i
            } else if i >= 4, s[i - 4] == "R", s[i - 3] == "M", s[i - 2] == "B", s[i - 1] == " " {
                rawStart = i - 4
                numberStart = i
            }

            guard numberStart < s.count, digit(s[numberStart]) != nil else {
                i += 1
                continue
            }

            var j = numberStart
            var digits: [Character] = []
            var decimals: [Character] = []
            var seenDot = false
            var end = numberStart

            while j < s.count {
                let c = s[j]
                if c == "," {
                    // 千分位：后面必须恰有 3 位数字
                    guard j + 3 < s.count,
                          digit(s[j + 1]) != nil, digit(s[j + 2]) != nil, digit(s[j + 3]) != nil
                    else { break }
                    if seenDot { break }
                    j += 1
                    continue
                }
                if c == "." {
                    if seenDot { break }
                    // 小数点后必须紧跟 1-2 位数字才算金额
                    guard j + 1 < s.count, digit(s[j + 1]) != nil else { break }
                    let d2 = j + 2 < s.count ? digit(s[j + 2]) : nil
                    let thirdIsDigit = j + 2 < s.count && digit(s[j + 2]) != nil
                    let d3 = j + 3 < s.count ? digit(s[j + 3]) : nil
                    // 第三位仍是数字 → 不是两位小数金额（如版本号/日期），截断
                    if thirdIsDigit && d3 != nil && d2 != nil {
                        break
                    }
                    seenDot = true
                    j += 1
                    continue
                }
                guard let d = digit(c) else { break }
                if seenDot {
                    guard decimals.count < 2 else { break }
                    decimals.append(d)
                } else {
                    digits.append(d)
                }
                j += 1
                end = j
            }

            // 元后缀并入 rawText
            if j < s.count, s[j] == "元" {
                j += 1
                end = j
            }

            if !digits.isEmpty || !decimals.isEmpty {
                let yuanString = String(digits)
                guard yuanString.count <= 10 else {
                    i = max(end, i + 1)
                    continue
                }
                let yuan = Int64(yuanString) ?? 0
                var fen = Int64(String(decimals)) ?? 0
                if decimals.count == 1 { fen *= 10 }
                let cents = yuan * 100 + fen
                if cents > 0 && cents <= MoneyFormatter.maxAmountCents {
                    tokens.append(MoneyToken(
                        cents: cents,
                        rawText: String(s[rawStart..<end]),
                        startOffset: rawStart,
                        length: end - rawStart,
                        decimalCount: decimals.count))
                }
                i = max(end, i + 1)
            } else {
                i = max(numberStart, i + 1)
            }
        }
        return tokens
    }
}
