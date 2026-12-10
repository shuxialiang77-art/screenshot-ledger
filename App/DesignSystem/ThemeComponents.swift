import SwiftUI

// MARK: - 主题化公共组件（纸张背景 / 主题卡片 / 主按钮）

/// 主题化页面背景：牛皮纸主题带纸张质感（低对比渐变 + 稀疏纸纹线，纯 Shape 无图片、无噪点动画）；
/// 其他主题为纯色页面底。放在 ZStack 最底层或 .background {} 中，自带 ignoresSafeArea。
struct ThemePageBackground: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            theme.palette.pageBackground

            if theme.palette.paperEffect {
                LinearGradient(
                    colors: [
                        theme.palette.cardBackground.opacity(0.35),
                        .clear,
                        theme.palette.border.opacity(0.18),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)

                PaperLines()
                    .stroke(theme.palette.border.opacity(0.10), lineWidth: 0.5)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// 极低对比的横向纸纹线（静态 Shape，不随滚动重绘闪烁）。
private struct PaperLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let spacing: CGFloat = 30
        var y: CGFloat = 0
        while y <= rect.height {
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: rect.width, y: y))
            y += spacing
        }
        return path
    }
}

/// List 行主题化背景（配合 themeListRow()）。
private struct ThemeListRowModifier: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content.listRowBackground(theme.palette.cardBackground)
    }
}

/// 主题化卡片：主题卡片底色；牛皮纸主题额外加细棕边框。
struct ThemeCardModifier: ViewModifier {
    @Environment(\.appTheme) private var theme
    var radius: CGFloat = DS.corner

    func body(content: Content) -> some View {
        content
            .background(
                theme.palette.cardBackground,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if theme.palette.paperEffect {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(theme.palette.border.opacity(0.65), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// 卡片容器：替代 `background(DS.cardBackground, in: RoundedRectangle(...))`。
    func themeCard(radius: CGFloat = DS.corner) -> some View {
        modifier(ThemeCardModifier(radius: radius))
    }

    /// List 行背景跟随主题卡片色：牛皮纸/暗夜棕页面的行不再叠系统白/黑行卡
    /// （T15 用户反馈：纯白行卡在纸底上太突兀）。清爽白主题 cardBackground = 系统行色，观感不变。
    /// 只填色不描边：同 Section 多行合并成一张卡时，逐行描边会在行间出现内框。
    /// 圆角与合并仍由系统 insetGrouped 处理。
    func themeListRow() -> some View {
        modifier(ThemeListRowModifier())
    }

    /// List 页主题纸底：List 的系统 grouped 滚动底色是不透明灰/黑，会把 ThemePageBackground
    /// （牛皮纸纸纹）整页盖住，导致主题只在导航区生效。统一隐藏让页面背景透出；
    /// 行卡片背景用 themeListRow() 跟随主题，不再保持系统白。
    func themeListScrollBackground() -> some View {
        scrollContentBackground(.hidden)
    }
}

/// 主题化主按钮（深棕胶囊 / 系统蓝胶囊）。
struct ThemePrimaryButtonStyle: ButtonStyle {
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(theme.palette.onBrand)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(
                theme.palette.brand.opacity(
                    isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45),
                in: Capsule())
    }
}

// MARK: - 主题化分段控件（替代原生 .pickerStyle(.segmented)）

/// 原生 segmented 的选中段是系统纯白胶囊，在三套主题的纸底上都是突兀白块，且 SwiftUI
/// 无法改色。此组件用 Button + matchedGeometryEffect 自绘同构控件：
/// 轨道 = border 低透明度，选中片 = elevatedBackground 纸片 + 细边 + 微投影（浮起感），
/// 未选中文字 = secondary。全部语义色，运行时切主题即时生效（UIKit appearance 做不到）。
/// 选项即 Button：VoiceOver 逐项朗读 + isSelected；选项标签/容器标识符可由调用方注入，
/// UITest 原有 identifier/label 查询不受影响。
struct ThemeSegmentedPicker<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        /// 覆盖该项的 accessibilityIdentifier（如 BillReceipt 的 receipt.period.month）。
        var identifier: String?
        var id: Value { value }

        init(value: Value, title: String, identifier: String? = nil) {
            self.value = value
            self.title = title
            self.identifier = identifier
        }
    }

    let label: String
    @Binding var selection: Value
    let options: [Option]
    /// 容器 accessibilityIdentifier（对齐原生 Picker 的 identifier 用法）。
    var containerIdentifier: String? = nil

    @Environment(\.appTheme) private var theme
    @Namespace private var selectionSpace

    var body: some View {
        HStack(spacing: DS.s1) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    guard option.value != selection else { return }
                    withAnimation(.snappy(duration: 0.22)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(theme.palette.elevatedBackground)
                                    .overlay {
                                        Capsule().stroke(
                                            theme.palette.border.opacity(0.65), lineWidth: 1)
                                    }
                                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "selectedChip", in: selectionSpace)
                            }
                        }
                        .foregroundStyle(isSelected
                                         ? theme.palette.primaryText
                                         : theme.palette.secondaryText)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityIdentifier(option.identifier ?? option.title)
            }
        }
        .padding(3)
        // 轨道要有可感知的锚定感：清爽白下 border(separator)@0.16 几乎隐形（实测），
        // 0.28 在三套主题浅深色下都清晰可辨且不过重。
        .background(theme.palette.border.opacity(0.28), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .modifier(OptionalAccessibilityIdentifier(id: containerIdentifier))
    }
}

/// 只有传入 identifier 才挂标识符（避免空字符串覆盖子元素查询）。
private struct OptionalAccessibilityIdentifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

// MARK: - 底部 Tab 栏主题化

/// 系统浮动 Tab 栏默认白玻璃，在牛皮纸上同样突兀。parchment/nightBrown 用主题卡底色
/// 实底栏替换；clean 保持系统默认（清爽白主题即系统观感）。
/// [Engineering Decision] 走 SwiftUI toolbarBackground（逐视图偏好，随主题即时切换），
/// 不用 UITabBarAppearance 全局代理——那需要处理运行时切换/多场景重建，收益为负。
private struct ThemeTabBarModifier: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        if theme.selection == .clean {
            content
        } else {
            content
                .toolbarBackground(theme.palette.cardBackground, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        }
    }
}

extension View {
    /// 在每个 Tab 根视图上调用，使底部 Tab 栏跟随主题（见 ThemeTabBarModifier）。
    func themeTabBar() -> some View {
        modifier(ThemeTabBarModifier())
    }
}
