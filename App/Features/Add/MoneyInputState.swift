import Foundation

/// 随手记账金额输入状态机（T2 随手记账，方案 arena-outputs/arena-plan-t2-quick-entry-*.md）。
/// 内部保存用户原始输入（保留 "12." / "12.0" 的编辑中形态），转换到 Int64 分不过 Double；
/// 溢出拒绝本次输入。展示编辑中形态、保存走 MoneyParser 复核。
struct MoneyInputState: Equatable {
    private(set) var rawValue: String

    init(rawValue: String = "0") {
        self.rawValue = Self.isValid(rawValue) ? rawValue : "0"
    }

    /// 编辑已有交易：从 Int64 分恢复输入值（金额恒为非负，方向由 type 表达）。
    init(nonNegativeCents cents: Int64) {
        guard cents >= 0 else {
            self.rawValue = "0"
            return
        }
        let whole = cents / 100
        let fraction = cents % 100
        if fraction == 0 {
            self.rawValue = String(whole)
        } else {
            self.rawValue = "\(whole).\(String(format: "%02lld", fraction))"
        }
    }

    /// 当前输入对应的分值；非法（溢出）返回 nil。
    var cents: Int64? { Self.parseCents(rawValue) }

    var isPositive: Bool {
        guard let cents else { return false }
        return cents > 0
    }

    mutating func appendDigit(_ digit: Int) {
        guard (0...9).contains(digit) else { return }
        let character = String(digit)
        let candidate = rawValue == "0" ? character : rawValue + character
        guard Self.isValid(candidate) else { return }
        rawValue = candidate
    }

    mutating func appendDecimalPoint() {
        guard !rawValue.contains(".") else { return }
        let candidate = rawValue + "."
        guard Self.isValid(candidate) else { return }
        rawValue = candidate
    }

    mutating func deleteBackward() {
        rawValue.removeLast()
        if rawValue.isEmpty { rawValue = "0" }
    }

    mutating func clear() {
        rawValue = "0"
    }

    /// 交给 MoneyParser 前的规范化：去掉编辑中的尾部小数点（"12." → "12"）。
    var parserReadyText: String {
        rawValue.hasSuffix(".") ? String(rawValue.dropLast()) : rawValue
    }

    // MARK: - 校验与解析

    private static func isValid(_ raw: String) -> Bool {
        guard !raw.isEmpty else { return false }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return false }
        let whole = parts[0]
        guard !whole.isEmpty, whole.allSatisfy(\.isASCIIWholeDigit) else { return false }
        // 前导零：只允许 "0" 与 "0.xxx"
        if whole.count > 1, whole.first == "0" { return false }
        if parts.count == 2 {
            let fraction = parts[1]
            guard fraction.count <= 2, fraction.allSatisfy(\.isASCIIWholeDigit) else { return false }
        }
        return parseCents(raw) != nil
    }

    private static func parseCents(_ raw: String) -> Int64? {
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let whole = Int64(parts[0]), whole >= 0 else { return nil }

        let fraction: Int64
        if parts.count == 1 || parts[1].isEmpty {
            fraction = 0
        } else {
            let fractionString = String(parts[1])
            guard fractionString.count <= 2, let parsedFraction = Int64(fractionString) else { return nil }
            fraction = fractionString.count == 1 ? parsedFraction * 10 : parsedFraction
        }

        let (scaledWhole, multiplyOverflow) = whole.multipliedReportingOverflow(by: 100)
        guard !multiplyOverflow else { return nil }
        let (result, addOverflow) = scaledWhole.addingReportingOverflow(fraction)
        return addOverflow ? nil : result
    }
}

private extension Character {
    var isASCIIWholeDigit: Bool {
        unicodeScalars.allSatisfy { $0 >= "0" && $0 <= "9" }
    }
}
