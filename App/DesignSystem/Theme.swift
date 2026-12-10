import SwiftUI

// MARK: - 主题系统（T1 复古牛皮纸，方案 arena-outputs/arena-plan-t1-theme-v2-*.md）
//
// 静态 DS 色值无法读取 SwiftUI Environment，因此主题色统一走 \.appTheme 环境注入：
// View 内 `@Environment(\.appTheme) private var theme` → `theme.palette.brand`。
// 布局类 token（间距/圆角）仍在 DS，不随主题变化。

/// 可切换主题。raw 持久化到 @AppStorage("selectedAppTheme")，未知值回退 .clean。
enum AppTheme: String, CaseIterable, Identifiable {
    case clean          // 清爽白（系统默认观感）
    case parchment      // 复古牛皮纸
    case nightBrown     // 暗夜棕

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clean: "清爽白"
        case .parchment: "复古牛皮纸"
        case .nightBrown: "暗夜棕"
        }
    }

    var subtitle: String {
        switch self {
        case .clean: "简洁明亮的系统风格"
        case .parchment: "温暖纸张与复古小票"
        case .nightBrown: "沉静耐看的暖棕色调"
        }
    }

    var symbol: String {
        switch self {
        case .clean: "sun.max"
        case .parchment: "doc.text"
        case .nightBrown: "moon.fill"
        }
    }

    /// 复古衬线金额只属于牛皮纸主题。
    var usesSerifAmounts: Bool { self == .parchment }

    /// 各主题 × 系统浅色/深色的完整语义色板。
    /// 暗夜棕为深色专属主题（ThemeRoot 强制深色外观），浅色入参也返回深棕板。
    func palette(for scheme: ColorScheme) -> ThemePalette {
        let dark = scheme == .dark
        switch self {
        case .clean:
            return ThemePalette(
                pageBackground: Color(.systemGroupedBackground),
                cardBackground: Color(.secondarySystemGroupedBackground),
                elevatedBackground: Color(.tertiarySystemGroupedBackground),
                primaryText: .primary,
                secondaryText: .secondary,
                border: Color(.separator),
                brand: .blue,
                onBrand: .white,
                income: .green,
                expense: .orange,
                overspend: .red,
                accentRed: .red,
                accentOchre: .orange,
                accentGreen: .green,
                receiptBackground: Color(.secondarySystemGroupedBackground),
                receiptInk: .primary,
                receiptRule: Color(.separator),
                paperEffect: false
            )

        case .parchment:
            if dark {
                return ThemePalette(
                    pageBackground: Color(hex: 0x292119),
                    cardBackground: Color(hex: 0x3B3025),
                    elevatedBackground: Color(hex: 0x493A2C),
                    primaryText: Color(hex: 0xF3E4C8),
                    secondaryText: Color(hex: 0xCDBA9A),
                    border: Color(hex: 0x80694F),
                    brand: Color(hex: 0xE4CDA8),
                    onBrand: Color(hex: 0x302318),
                    income: Color(hex: 0xA8C39B),
                    expense: Color(hex: 0xE8B36E),
                    overspend: Color(hex: 0xF1A49A),
                    accentRed: Color(hex: 0xD9998B),
                    accentOchre: Color(hex: 0xD9AD73),
                    accentGreen: Color(hex: 0xA8C39B),
                    receiptBackground: Color(hex: 0xE9D9BA),
                    receiptInk: Color(hex: 0x49372A),
                    receiptRule: Color(hex: 0x9C876C),
                    paperEffect: true
                )
            }
            return ThemePalette(
                pageBackground: Color(hex: 0xE8D7B6),
                cardBackground: Color(hex: 0xF8EED9),
                elevatedBackground: Color(hex: 0xFFF7E8),
                primaryText: Color(hex: 0x5A4636),
                secondaryText: Color(hex: 0x735D49),
                border: Color(hex: 0xB49A76),
                brand: Color(hex: 0x5A4636),
                onBrand: Color(hex: 0xFFF8EB),
                income: Color(hex: 0x476A4D),
                expense: Color(hex: 0x9B5B2E),
                overspend: Color(hex: 0xA23F36),
                accentRed: Color(hex: 0xA84E40),
                accentOchre: Color(hex: 0xA87332),
                accentGreen: Color(hex: 0x526E4F),
                receiptBackground: Color(hex: 0xFFF7E6),
                receiptInk: Color(hex: 0x5A4636),
                receiptRule: Color(hex: 0xAE987A),
                paperEffect: true
            )

        case .nightBrown:
            // 暗夜棕是深色主题：ThemeRoot 会强制系统深色外观（导航/Tab/开关/分隔线自动跟随），
            // 因此色板不再按系统外观分叉，永远用深棕一组。
            return ThemePalette(
                pageBackground: Color(hex: 0x1B1512),
                cardBackground: Color(hex: 0x30241F),
                elevatedBackground: Color(hex: 0x403029),
                primaryText: Color(hex: 0xF8EBDD),
                secondaryText: Color(hex: 0xD0BBAA),
                border: Color(hex: 0x806452),
                brand: Color(hex: 0xE7C5A2),
                onBrand: Color(hex: 0x2B1C16),
                income: Color(hex: 0xA5C7A5),
                expense: Color(hex: 0xEDB879),
                overspend: Color(hex: 0xF3A7A0),
                accentRed: Color(hex: 0xDB998E),
                accentOchre: Color(hex: 0xDAB080),
                accentGreen: Color(hex: 0xA5C7A5),
                receiptBackground: Color(hex: 0xEAD9C5),
                receiptInk: Color(hex: 0x3F2C23),
                receiptRule: Color(hex: 0x9B806B),
                paperEffect: false
            )
        }
    }
}

/// 主题语义色板。receiptBackground/receiptInk 必须成对使用（票面永远自成明暗体系）。
struct ThemePalette {
    let pageBackground: Color
    let cardBackground: Color
    let elevatedBackground: Color
    let primaryText: Color
    let secondaryText: Color
    let border: Color
    let brand: Color
    let onBrand: Color
    let income: Color
    let expense: Color
    let overspend: Color
    let accentRed: Color
    let accentOchre: Color
    let accentGreen: Color
    let receiptBackground: Color
    let receiptInk: Color
    let receiptRule: Color
    /// 牛皮纸主题启用纸张质感背景（渐变 + 稀疏纸纹线）。
    let paperEffect: Bool
}

/// 主题上下文：当前选择 + 解析后的色板 + 主题化字体。
struct ThemeContext {
    let selection: AppTheme
    let palette: ThemePalette

    var usesSerifAmounts: Bool { selection.usesSerifAmounts }

    /// 金额字体设计：牛皮纸用衬线（New York），其余系统默认。
    /// 配合 Font.system(_:design:weight:) 的 TextStyle 重载，保留 Dynamic Type 缩放。
    var amountDesign: Font.Design { usesSerifAmounts ? .serif : .default }
    /// 首页英雄金额等大数字：非主题用圆体（保持现状），牛皮纸用衬线。
    var heroDesign: Font.Design { usesSerifAmounts ? .serif : .rounded }

    /// 金额字体（等宽对齐由调用方 .monospacedDigit() 负责）。
    func amountFont(_ style: Font.TextStyle = .body, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: amountDesign, weight: weight)
    }
}

private struct AppThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = ThemeContext(
        selection: .clean,
        palette: AppTheme.clean.palette(for: .light))
}

extension EnvironmentValues {
    var appTheme: ThemeContext {
        get { self[AppThemeEnvironmentKey.self] }
        set { self[AppThemeEnvironmentKey.self] = newValue }
    }
}

/// 根部包装：读 @AppStorage + 系统 colorScheme，注入主题环境与全局 tint。
/// 设置页写入同一 AppStorage key 后即时全 App 生效。
struct ThemeRoot<Content: View>: View {
    @AppStorage("selectedAppTheme") private var selectedThemeRaw = AppTheme.clean.rawValue
    @Environment(\.colorScheme) private var colorScheme

    /// 截图审查专用（DEBUG）：`-theme clean|parchment|nightBrown` 启动参数强制主题，
    /// 便于逐屏对照「主题 × Light/Dark」矩阵而不必每次进设置页手点。未知值回退 AppStorage。
    private static var debugThemeOverride: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-theme"), index + 1 < args.count else { return nil }
        return args[index + 1]
        #else
        return nil
        #endif
    }

    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let selection = AppTheme(rawValue: Self.debugThemeOverride ?? selectedThemeRaw) ?? .clean
        let context = ThemeContext(selection: selection,
                                   palette: selection.palette(for: colorScheme))
        content
            .environment(\.appTheme, context)
            .tint(context.palette.brand)
            // 暗夜棕 = 深色专属主题：强制系统深色外观，系统容器（导航/Tab/开关）
            // 的文字与分隔线自动可读；其余主题跟随系统。
            .preferredColorScheme(selection == .nightBrown ? .dark : nil)
    }
}

extension Color {
    /// 0xRRGGBB → Color（主题色板专用，预览/组件也可复用）。
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}
