import SwiftUI
import LedgerCore

/// 展示层的枚举中文文案（错误信息一律用户可读中文，spec §45）。
enum TxnDisplay {
    static func type(_ type: TxnType) -> String {
        switch type {
        case .expense: "支出"
        case .income: "收入"
        case .transfer: "转账"
        }
    }

    static func platform(_ platform: PayPlatform) -> String {
        switch platform {
        case .wechat: "微信支付"
        case .alipay: "支付宝"
        case .other: "其他"
        case .unknown: "未知"
        }
    }

    static func source(_ source: TxnSource) -> String {
        switch source {
        case .manual: "手动"
        case .screenshotPicker: "截图"
        case .shareSheet: "共享"
        case .shortcut: "快捷指令"
        case .imported: "导入"
        case .recurring: "定期账单"
        }
    }

    static func status(_ status: PaymentStatus) -> String {
        switch status {
        case .success: "支付成功"
        case .failed: "支付失败"
        case .processing: "处理中"
        case .refund: "退款"
        case .unknown: "未识别"
        }
    }

    static func categorySymbol(named name: String?, kind: TxnType) -> String {
        guard let name, let seed = SystemCategories.seed(named: name, kind: kind) else {
            return kind == .income
                ? SystemCategories.income.last!.symbol
                : SystemCategories.expense.last!.symbol
        }
        return seed.symbol
    }

    /// 该分类名是否是系统内置（内置分类图标按名字映射；自定义分类读存储的 symbol）。
    static func hasSystemSymbol(named name: String?, kind: TxnType) -> Bool {
        guard let name else { return false }
        return SystemCategories.seed(named: name, kind: kind) != nil
    }

    static func dayTitle(for date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let currentYear = calendar.component(.year, from: Date())
        if comps.year == currentYear {
            return "\(comps.month ?? 0)月\(comps.day ?? 0)日"
        }
        return "\(comps.year ?? 0)年\(comps.month ?? 0)月\(comps.day ?? 0)日"
    }
}
