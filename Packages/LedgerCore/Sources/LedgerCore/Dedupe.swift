import Foundation

/// 重复检测（spec §30）。
///
/// 双指纹：
/// - 强指纹 `contentHash`：截图原文件 SHA-256（在 App 层用 CryptoKit 计算，此处只消费字符串）。
/// - 弱指纹 `fingerprint`：平台|金额|商户 key|分钟时间桶。同商户同金额不同时间不误伤。
public enum Dedupe {

    /// 商户归一化 key：去括号分店内容、空白与分隔符，小写。
    /// `"星巴克(万象城店)" → "星巴克"`。
    public static func merchantKey(_ merchant: String?) -> String? {
        guard var key = merchant else { return nil }
        key = TextNormalizer.normalize(key)
        key = key.replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
        key = key.replacingOccurrences(of: "[\\s·・:：\\-—/]", with: "", options: .regularExpression)
        key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? nil : key.lowercased()
    }

    /// 弱指纹。时间桶精确到分钟：同一分钟内同平台同金额同商户判为疑似重复。
    public static func fingerprint(platform: PayPlatform,
                                   amountCents: Int64,
                                   merchantKey: String?,
                                   date: Date,
                                   calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func pad(_ v: Int?) -> String { String(format: "%02d", v ?? 0) }
        let minuteBucket = "\(c.year ?? 0)-\(pad(c.month))-\(pad(c.day)) \(pad(c.hour)):\(pad(c.minute))"
        return "\(platform.rawValue)|\(amountCents)|\(merchantKey ?? "-")|\(minuteBucket)"
    }

    /// 判断两个指纹是否疑似重复（弱指纹相等即疑似）。
    public static func isSuspectedDuplicate(existing: String, incoming: String) -> Bool {
        existing == incoming
    }
}
