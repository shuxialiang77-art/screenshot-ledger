import Foundation

/// 系统内置分类种子（spec §29）。SF Symbols，不使用 Emoji。
public struct CategorySeed: Sendable, Hashable, Codable {
    public let name: String
    public let symbol: String
    public let kind: TxnType
    public let sortOrder: Int

    public init(name: String, symbol: String, kind: TxnType, sortOrder: Int) {
        self.name = name
        self.symbol = symbol
        self.kind = kind
        self.sortOrder = sortOrder
    }
}

public enum SystemCategories {

    public static let expense: [CategorySeed] = [
        CategorySeed(name: "餐饮", symbol: "fork.knife", kind: .expense, sortOrder: 0),
        CategorySeed(name: "交通", symbol: "car.fill", kind: .expense, sortOrder: 1),
        CategorySeed(name: "购物", symbol: "bag.fill", kind: .expense, sortOrder: 2),
        CategorySeed(name: "娱乐", symbol: "gamecontroller.fill", kind: .expense, sortOrder: 3),
        CategorySeed(name: "居住", symbol: "house.fill", kind: .expense, sortOrder: 4),
        CategorySeed(name: "医疗", symbol: "cross.case.fill", kind: .expense, sortOrder: 5),
        CategorySeed(name: "教育", symbol: "book.fill", kind: .expense, sortOrder: 6),
        CategorySeed(name: "数码", symbol: "desktopcomputer", kind: .expense, sortOrder: 7),
        CategorySeed(name: "旅行", symbol: "airplane", kind: .expense, sortOrder: 8),
        CategorySeed(name: "订阅", symbol: "arrow.triangle.2.circlepath", kind: .expense, sortOrder: 9),
        CategorySeed(name: "人情", symbol: "gift.fill", kind: .expense, sortOrder: 10),
        CategorySeed(name: "其他", symbol: "circle.grid.2x2.fill", kind: .expense, sortOrder: 11),
    ]

    public static let income: [CategorySeed] = [
        CategorySeed(name: "工资", symbol: "banknote.fill", kind: .income, sortOrder: 0),
        CategorySeed(name: "奖金", symbol: "sparkles", kind: .income, sortOrder: 1),
        CategorySeed(name: "退款", symbol: "arrow.uturn.left", kind: .income, sortOrder: 2),
        CategorySeed(name: "投资", symbol: "chart.line.uptrend.xyaxis", kind: .income, sortOrder: 3),
        CategorySeed(name: "转账", symbol: "arrow.left.arrow.right", kind: .income, sortOrder: 4),
        CategorySeed(name: "其他", symbol: "circle.grid.2x2.fill", kind: .income, sortOrder: 5),
    ]

    public static var all: [CategorySeed] { expense + income }

    public static func seed(named name: String, kind: TxnType) -> CategorySeed? {
        all.first { $0.name == name && $0.kind == kind }
    }
}

/// 系统内置账户种子（钱迹对标，docs/03）。OCR 识别出的支付平台 → 默认账户的映射也在此。
public struct AccountSeed: Sendable, Hashable, Codable {
    public let name: String
    public let symbol: String
    public let sortOrder: Int

    public init(name: String, symbol: String, sortOrder: Int) {
        self.name = name
        self.symbol = symbol
        self.sortOrder = sortOrder
    }
}

public enum SystemAccounts {

    public static let seeds: [AccountSeed] = [
        AccountSeed(name: "现金", symbol: "banknote.fill", sortOrder: 0),
        AccountSeed(name: "微信", symbol: "message.fill", sortOrder: 1),
        AccountSeed(name: "支付宝", symbol: "a.circle.fill", sortOrder: 2),
        AccountSeed(name: "银行卡", symbol: "creditcard.fill", sortOrder: 3),
    ]

    /// OCR 平台 → 账户名（回填与确认页预选共用）。unknown 也回「现金」，保证旧账本余额完整。
    public static func name(for platform: PayPlatform) -> String {
        switch platform {
        case .wechat: "微信"
        case .alipay: "支付宝"
        case .other, .unknown: "现金"
        }
    }
}
