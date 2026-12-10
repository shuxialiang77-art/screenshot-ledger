import SwiftUI
import SwiftData
import WidgetKit
import LedgerCore

/// 设置 → 桌面小组件（Stage 38）。
/// 配置存 App Group defaults（`WidgetConfigStore`），改任意项立即 `reloadAllTimelines`；
/// 预览直接渲染小组件本体视图（`Widget/WidgetViews.swift` 两端共用，所见即所得）。
struct WidgetSettingsView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [Budget]

    @State private var config = WidgetConfigStore.load()

    var body: some View {
        List {
            previewSection
            formatSection
            privacySection
            howToAddSection
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle("桌面小组件")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // 主题同步：把主 App 当前主题写进小组件配置（组件进程读不到 @AppStorage）
            WidgetSnapshotWriter.syncConfigTheme()
            config = WidgetConfigStore.load()
            #if DEBUG
            // UI 测试/截图审查状态钩子（argv 预置，不写 defaults 双域）
            if ProcessInfo.processInfo.arguments.contains("-resetWidgetConfig") {
                WidgetConfigStore.save(.default)
                config = .default
            }
            // 无头截图审查 B 格式：-widgetFormatsB 三个尺寸全切 B
            if ProcessInfo.processInfo.arguments.contains("-widgetFormatsB") {
                var allB = WidgetConfig.default
                allB.formatSmall = .b
                allB.formatMedium = .b
                allB.formatLarge = .b
                allB.theme = config.theme
                WidgetConfigStore.save(allB)
                config = allB
            }
            // 无头截图审查主题：-widgetTheme parchment|nightBrown 直写组件配置
            // （不改 App 主题存储，避免污染其它截图；真实链路 = App 换主题 → 退后台 syncConfigTheme）
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-widgetTheme"),
               index + 1 < ProcessInfo.processInfo.arguments.count {
                var themed = config
                themed.theme = ProcessInfo.processInfo.arguments[index + 1]
                WidgetConfigStore.save(themed)
                config = themed
            }
            // 无头截图审查 C 版式：-widgetSmallC 切小尺寸 C；
            // -widgetRangeDays <n> 区间=本日起往前 n 天；-widgetRangeAhead <n> 结束日延到 n 天后
            // （开发库直接写 @AppStorage 同源键，构造「有收入/零收入/有剩余天数」截图素材；
            // 真机无此参数，真实链路=收支页设置区间）
            if ProcessInfo.processInfo.arguments.contains("-widgetSmallC") {
                var c = config
                c.formatSmall = .c
                WidgetConfigStore.save(c)
                config = c
            }
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-widgetRangeDays"),
               index + 1 < ProcessInfo.processInfo.arguments.count,
               let days = Int(ProcessInfo.processInfo.arguments[index + 1]), days > 0 {
                let cal = Calendar.current
                let start = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: Date())) ?? Date()
                let ahead = ProcessInfo.processInfo.arguments.firstIndex(of: "-widgetRangeAhead")
                    .flatMap { $0 + 1 < ProcessInfo.processInfo.arguments.count ? Int(ProcessInfo.processInfo.arguments[$0 + 1]) : nil }
                let end = cal.date(byAdding: .day, value: ahead ?? 0, to: cal.startOfDay(for: Date())) ?? Date()
                // 统计页约定：customEndAt = 选中日 00:00（dayRange 内部 +1 天得半开端点）
                UserDefaults.standard.set(start.timeIntervalSince1970, forKey: "statsCustomStartAt")
                UserDefaults.standard.set(end.timeIntervalSince1970, forKey: "statsCustomEndAt")
            }
            #endif
        }
    }

    // MARK: - 预览

    private var liveSnapshot: WidgetSnapshot {
        WidgetSnapshotWriter.buildSnapshot(context: context)
    }

    private var previewSection: some View {
        Section {
            VStack(spacing: DS.s3) {
                WidgetPreviewFrame(size: .small, snapshot: liveSnapshot, config: config)
                WidgetPreviewFrame(size: .medium, snapshot: liveSnapshot, config: config)
                WidgetPreviewFrame(size: .large, snapshot: liveSnapshot, config: config)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.s2)
        } header: {
            Text("预览")
        } footer: {
            Text("预览用的就是你手机上的真实数据，和桌面显示一致。小组件外观跟随「外观与主题」里选的主题。")
        }
        .themeListRow()
    }

    // MARK: - 格式

    private var formatSection: some View {
        Section {
            Picker("小尺寸", selection: formatBinding(\.formatSmall)) {
                Text("本周花费").tag(WidgetFormat.a)
                Text("预算圆环").tag(WidgetFormat.b)
                Text("区间收支").tag(WidgetFormat.c)
            }
            Picker("中尺寸", selection: formatBinding(\.formatMedium)) {
                Text("本周账周").tag(WidgetFormat.a)
                Text("可花 + 今日明细").tag(WidgetFormat.b)
            }
            Picker("大尺寸", selection: formatBinding(\.formatLarge)) {
                Text("月历账本").tag(WidgetFormat.a)
                Text("预算仪表盘").tag(WidgetFormat.b)
            }
        } header: {
            Text("每种尺寸的格式")
        } footer: {
            Text("「本周花费」含今天，环比对比的是上周同期（同样天数）；「预算圆环」= 本月已花 ÷ 月预算，「日均还可花」=（月预算 − 本月已花）÷ 剩余天数（含今天，与首页口径一致）；未设预算会退回「本月已花」；「区间收支」= 收支页自定义区间的支出/收入/结余与日均支出，圆环 = 支出 ÷ 收入，超过 100% 表示花得比收入多（转红）；「日均可花」= 区间结余 ÷ 剩余天数（含今天，区间已结束或结余为负时不显示）。")
        }
        .themeListRow()
    }

    private func formatBinding(_ keyPath: WritableKeyPath<WidgetConfig, WidgetFormat>) -> Binding<WidgetFormat> {
        Binding(
            get: { config[keyPath: keyPath] },
            set: { config[keyPath: keyPath] = $0; persist() })
    }

    // MARK: - 隐私

    private var privacySection: some View {
        Section {
            Toggle("隐藏小组件上的金额", isOn: Binding(
                get: { config.privacyMask },
                set: { config.privacyMask = $0; persist() }))
        } header: {
            Text("隐私")
        } footer: {
            Text("开启后桌面小组件上的金额都显示为 ¥•••，App 内不受影响。小组件无法触发 Face ID，介意旁人看到金额就开这开关。")
        }
        .themeListRow()
    }

    // MARK: - 添加方式

    private var howToAddSection: some View {
        Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                step(index: 1, text: "回到桌面，长按空白处进入编辑")
                step(index: 2, text: "点左上「+」，搜索「记账」")
                step(index: 3, text: "选小 / 中 / 大尺寸，添加到桌面")
            }
            .padding(.vertical, DS.s1)
        } header: {
            Text("添加到桌面")
        } footer: {
            Text("数据在你离开 App 时自动更新；当天新记的账也会在切回桌面时刷新。")
        }
        .themeListRow()
    }

    private func step(index: Int, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.s3) {
            Text("\(index)")
                .font(.caption.weight(.bold))
                .foregroundStyle(theme.palette.brand)
                .frame(width: 20, height: 20)
                .background(theme.palette.brand.opacity(0.12), in: Circle())
            Text(text)
                .font(.subheadline)
        }
    }

    // MARK: - 持久化

    private func persist() {
        // 顺手同步主题（改隐私开关等场景下也让 config.theme 与 App 主题保持一致）
        config.theme = UserDefaults.standard.string(forKey: "selectedAppTheme") ?? "clean"
        WidgetConfigStore.save(config)
        WidgetCenter.shared.reloadAllTimelines()
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// 预览容器：按真实小组件尺寸渲染，圆角/底色与桌面一致（背景走同一份主题视图）。
struct WidgetPreviewFrame: View {
    let size: WidgetSizeKind
    let snapshot: WidgetSnapshot?
    let config: WidgetConfig

    @Environment(\.colorScheme) private var scheme

    private var dimensions: (width: CGFloat, height: CGFloat) {
        switch size {
        case .small: return (158, 158)
        case .medium: return (338, 158)
        // systemLarge 真实尺寸（iPhone 15/16 系列）
        case .large: return (338, 324)
        }
    }

    var body: some View {
        WidgetBodyView(snapshot: snapshot, config: config, size: size)
            .frame(width: dimensions.width, height: dimensions.height)
            .background(WidgetContainerBackground(
                theme: WidgetTheme.resolve(themeRaw: config.theme, scheme: scheme)))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            .frame(maxWidth: .infinity)
    }
}
