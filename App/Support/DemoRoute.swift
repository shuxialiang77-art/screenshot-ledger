import Foundation
import LedgerCore

/// DEBUG 专用的无头审查路由：`-demoData -tab <name>` / `-demoData -show <route>` 启动参数
/// 直接落到目标页面/状态，供模拟器逐屏截图（AGENTS.md §3 工作循环）。Release 不参与编译。
#if DEBUG
enum DemoRoute {

    static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag),
              index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    // MARK: - Tab 路由

    /// 真机 devicectl 无法传 argv 参数，环境变量为第二入口（LEDGER_TAB / LEDGER_SHOW / LEDGER_STATE）。
    static func routeValue(flag: String, envKey: String) -> String? {
        value(after: flag) ?? ProcessInfo.processInfo.environment[envKey]
    }

    /// home / transactions（收支·明细）/ stats（收支·图表，兼容旧名）/ calendar（收支·日历）/ savings / settings
    static var initialTab: String? { routeValue(flag: "-tab", envKey: "LEDGER_TAB") }

    /// 图表自定义区间预置：-customRange 2026-11-20:2026-11-24。
    /// 返回用户手选的两个自然日（与 DatePicker 绑定同形）；结束日纳入由 StatisticsView 的 dayRange 统一处理。
    static var demoCustomRange: (start: Date, end: Date)? {
        guard let value = routeValue(flag: "-customRange", envKey: "LEDGER_CUSTOM_RANGE") else { return nil }
        let parts = value.split(separator: ":")
        guard parts.count == 2 else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let from = formatter.date(from: String(parts[0])),
              let to = formatter.date(from: String(parts[1])) else { return nil }
        return (start: from, end: to)
    }

    /// 预算页月份偏移预置：-budgetOffset 2 = 显示两个月前（历史月超支页审查用，配合 -show budget）。
    static var budgetMonthOffset: Int? {
        guard let raw = routeValue(flag: "-budgetOffset", envKey: "LEDGER_BUDGET_OFFSET"),
              let offset = Int(raw), offset >= 0 else { return nil }
        return offset
    }

    /// 随手记账快速文字预填：-quickText "奶茶 15"（Stage 37）。
    /// 走与手动输入相同的 onChange 解析路径；供无头截图与 UI 测试用
    /// （XCUITest 中文 typeText 经 IME 逐字上屏不稳定，argv 是确定性入口）。
    static var quickTextPreset: String? { routeValue(flag: "-quickText", envKey: "LEDGER_QUICK_TEXT") }

    // MARK: - 页面路由（sheet 呈现）

    /// budget / manual / transfer / screenshot / confirmation / accounts / categories / filter
    static var showRoute: String? { routeValue(flag: "-show", envKey: "LEDGER_SHOW") }

    /// 确认页状态合成（discovery §6.11 状态机）：high / medium / low / multi / failed / processing / noAmount / unknown
    static var confirmationState: String? { routeValue(flag: "-state", envKey: "LEDGER_STATE") }

    /// 用公开的 PaymentParser.parse 合成确认页输入（不绕过任何解析逻辑）。
    static func makeConfirmationResult() -> PaymentResult {
        func blocks(_ lines: [(String, Double, Double, Double)]) -> [OCRBlock] {
            // (text, y, height, confidence)：y 为左上原点归一化纵坐标
            lines.map { text, y, h, conf in
                OCRBlock(text: text,
                         rect: NormalizedRect(x: 0.15, y: y, width: 0.7, height: h),
                         confidence: conf)
            }
        }
        switch confirmationState {
        case "medium":
            return PaymentParser.parse(blocks: blocks([
                ("微信支付", 0.04, 0.05, 0.9),
                ("支付成功", 0.12, 0.07, 0.95),
                ("付款金额", 0.36, 0.035, 0.9),
                ("¥38.50", 0.42, 0.055, 0.82),
            ]))
        case "low":
            return PaymentParser.parse(blocks: blocks([
                ("支付成功", 0.12, 0.055, 0.9),
                ("商户单号 5201314000", 0.78, 0.03, 0.85),
                ("38.50", 0.90, 0.028, 0.55),
            ]))
        case "multi":
            return PaymentParser.parse(blocks: blocks([
                ("支付成功", 0.10, 0.06, 0.95),
                ("订单金额 ¥100.00", 0.34, 0.04, 0.92),
                ("优惠 ¥20.00", 0.42, 0.04, 0.92),
                ("实付 ¥80.00", 0.50, 0.05, 0.93),
            ]))
        case "failed":
            return PaymentParser.parse(blocks: blocks([
                ("支付失败", 0.14, 0.07, 0.96),
                ("银行卡余额不足", 0.30, 0.035, 0.9),
                ("¥38.50", 0.44, 0.05, 0.92),
            ]))
        case "processing":
            return PaymentParser.parse(blocks: blocks([
                ("银行处理中", 0.14, 0.07, 0.96),
                ("支付结果确认后另行通知", 0.30, 0.035, 0.9),
            ]))
        case "noAmount":
            return PaymentParser.parse(blocks: blocks([
                ("支付成功", 0.12, 0.06, 0.95),
                ("收款方 便利店", 0.30, 0.035, 0.9),
            ]))
        case "refund":
            return PaymentParser.parse(blocks: blocks([
                ("微信支付", 0.04, 0.05, 0.95),
                ("退款成功", 0.12, 0.08, 0.98),
                ("退款金额", 0.36, 0.035, 0.95),
                ("¥53.38", 0.42, 0.06, 0.97),
                ("收款方 美团", 0.58, 0.035, 0.93),
            ]))
        case "unknown":
            return PaymentParser.parse(blocks: blocks([
                ("已支付 ¥128.00", 0.40, 0.05, 0.94),
            ]))
        default: // high
            return PaymentParser.parse(blocks: blocks([
                ("微信支付", 0.04, 0.05, 0.95),
                ("支付成功", 0.12, 0.08, 0.98),
                ("付款金额", 0.36, 0.035, 0.95),
                ("¥38.50", 0.42, 0.06, 0.97),
                ("收款方 瑞幸咖啡", 0.58, 0.035, 0.93),
                ("支付时间 2026-09-19 14:32", 0.66, 0.035, 0.95),
            ]))
        }
    }
}
#endif
