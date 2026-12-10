import SwiftUI
import LedgerCore

/// 设计 tokens（discovery §10 + UI 优化方案 §2）。
/// 间距/圆角/尺寸阶梯在此；颜色与字体已迁入主题系统（Theme.swift 的 \.appTheme 环境注入）。
enum DS {
    // MARK: 间距阶梯
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s8: CGFloat = 32

    // MARK: 形状（UI 方案 §2.3：卡片 20 / 小件 10，continuous）
    static let corner: CGFloat = 20
    static let cornerS: CGFloat = 10

    // MARK: 金额排版（最重要的信息）
    /// 首页英雄金额的缩放基准（配合 @ScaledMetric 跟随 Dynamic Type）。
    /// 字体设计（圆体/衬线）由主题决定：theme.heroDesign。
    static let heroAmountBase: CGFloat = 36

    // MARK: 分类 icon（36×36 圆角方，彩色 15% 底）
    static let categoryIconSize: CGFloat = 36
}

// MARK: - 分类色映射（UI 方案 §2.1：唯一彩色来源，只用于图标底/圆环/日历点，不用于大面积）

enum CategoryStyle {

    /// 自定义分类（无固定映射）按名字哈希取稳定色：同一名永远同色，无模型改动。
    static let palette: [Color] = [.orange, .blue, .pink, .purple, .teal, .red,
                                   .indigo, .cyan, .mint, .yellow, .brown, .green]

    static func paletteColor(named name: String) -> Color {
        let scalarSum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return palette[scalarSum % palette.count]
    }

    static func color(named name: String?, kind: TxnType) -> Color {
        switch name {
        case "餐饮": return .orange
        case "交通": return .blue
        case "购物": return .pink
        case "娱乐": return .purple
        case "居住": return .teal
        case "医疗": return .red
        case "教育": return .indigo
        case "数码": return .cyan
        case "旅行": return .mint
        case "订阅": return .yellow
        case "人情": return .brown
        case "工资": return .green
        case "奖金": return .mint
        case "退款": return .orange
        case "投资": return .purple
        case "转账": return .blue
        case nil: return kind == .income ? .green : .gray
        case .some(let n): return paletteColor(named: n)
        }
    }

    static func symbol(named name: String?, kind: TxnType) -> String {
        TxnDisplay.categorySymbol(named: name, kind: kind)
    }
}

// MARK: - 账户图标/颜色（钱迹对标：账户是金额之外的第二个维度）

enum AccountStyle {
    static func color(named name: String) -> Color {
        switch name {
        case "现金": return .brown
        case "微信": return .green
        case "支付宝": return .blue
        case "银行卡": return .indigo
        default: return CategoryStyle.paletteColor(named: name)
        }
    }

    /// 分类/账户管理共用的图标候选库（全部 SF Symbols，遵守零 Emoji 规则）。
    static let iconChoices: [String] = [
        "fork.knife", "car.fill", "bag.fill", "gamecontroller.fill", "house.fill",
        "cross.case.fill", "book.fill", "desktopcomputer", "airplane", "arrow.triangle.2.circlepath",
        "gift.fill", "banknote.fill", "creditcard.fill", "wallet.pass.fill", "sparkles",
        "chart.line.uptrend.xyaxis", "heart.fill", "dog.fill", "drop.fill", "bolt.fill",
        "phone.fill", "music.note", "paintpalette.fill", "dumbbell.fill", "wineglass.fill",
        "cart.fill", "cup.and.saucer.fill", "scissors", "wrench.fill", "graduationcap.fill",
        "pawprint.fill", "leaf.fill", "message.fill", "a.circle.fill", "building.columns.fill",
        "piggy.tail.fill", "ticket.fill", "bicycle", "headphones", "tshirt.fill",
    ]
}

struct CategoryIcon: View {
    let categoryName: String?
    var kind: TxnType = .expense
    var size: CGFloat = DS.categoryIconSize

    var body: some View {
        let color = CategoryStyle.color(named: categoryName, kind: kind)
        Image(systemName: CategoryStyle.symbol(named: categoryName, kind: kind))
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.15),
                        in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
            .accessibilityLabel(categoryName ?? (kind == .income ? "收入" : "支出"))
    }
}

/// 金额文本：等宽数字 + 数值变化滚动动画（UI 方案 §2.2）。字体随主题（牛皮纸=衬线）。
struct AmountText: View {
    let cents: Int64
    /// nil → `¥38.50`；给定方向 → `−¥38.50` / `+¥38.50`。
    var type: TxnType? = nil
    /// nil = 主题金额字体（正文号、semibold、主题衬线/默认设计）。
    var font: Font? = nil
    var color: Color = .primary

    @Environment(\.appTheme) private var theme

    var body: some View {
        let text = type.map { MoneyFormatter.transaction(cents: cents, type: $0) }
            ?? MoneyFormatter.string(cents: cents)
        Text(text)
            .font(font ?? theme.amountFont())
            .monospacedDigit()
            .foregroundStyle(color)
            // 极大动态字体档单行缩放，金额断成多行比截断更难读（Stage 19 AX 验收）。
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText())
    }
}
