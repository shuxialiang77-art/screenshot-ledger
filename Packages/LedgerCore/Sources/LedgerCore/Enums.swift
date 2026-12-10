import Foundation

/// 交易类型。`transfer`（账户间转账，钱迹口径）不计入收支统计，只影响两端账户余额。
public enum TxnType: String, Codable, CaseIterable, Sendable {
    case expense
    case income
    case transfer
}

/// 记账来源。`imported` 对应规格中的 import（CSV 回导等）。
public enum TxnSource: String, Codable, CaseIterable, Sendable {
    case manual
    case screenshotPicker   // Flow A：App 内截图选择器
    case shareSheet         // Flow B：共享表单
    case shortcut           // Flow C/D：快捷指令 / 自动化
    case imported
    case recurring          // 定期账单到期自动入账（Stage 17）
}

/// 支付平台。
public enum PayPlatform: String, Codable, CaseIterable, Sendable {
    case wechat
    case alipay
    case other
    case unknown
}

/// 支付状态（OCR 判定结果）。
public enum PaymentStatus: String, Codable, CaseIterable, Sendable {
    case success
    case failed
    case processing
    case refund
    case unknown
}
