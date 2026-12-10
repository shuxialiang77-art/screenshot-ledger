import WidgetKit
import SwiftUI
import LedgerCore

// MARK: - WidgetKit 侧：Bundle / Provider / Timeline / EntryView
// 视图本体在 WidgetViews.swift（与主 App 共用，供设置页实时预览）。

@main
struct LedgerWidgetBundle: WidgetBundle {
    var body: some Widget {
        LedgerHomeWidget()
    }
}

/// 单条目 Timeline：快照是整份重写的，不需要多条目滑动；
/// 刷新时机 = App 数据变更后主动 reload + 零点翻篇系统重拉 + 翻篇未更新每小时重试。
struct LedgerWidgetEntry: TimelineEntry {
    let date: Date
    /// nil = App 还没写过快照（首次添加/刚装 App）。
    let snapshot: WidgetSnapshot?
    let config: WidgetConfig
    /// 图库预览 / placeholder 用演示数据。
    let isPreview: Bool
}

struct LedgerWidgetProvider: TimelineProvider {

    func placeholder(in context: Context) -> LedgerWidgetEntry {
        previewEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping (LedgerWidgetEntry) -> Void) {
        // 小组件图库里需要一眼看到效果：无真实快照时用演示数据。
        completion(context.isPreview ? previewEntry() : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LedgerWidgetEntry>) -> Void) {
        let entry = currentEntry()
        let calendar = Calendar.current
        if let snapshot = entry.snapshot, WidgetMath.isStaleMonth(snapshot, now: entry.date) {
            // 月份已翻篇且 App 没来重写：每小时重试一次（等用户打开 App）。
            let retry = calendar.date(byAdding: .minute, value: 60, to: entry.date) ?? entry.date
            completion(Timeline(entries: [entry], policy: .after(retry)))
            return
        }
        // 正常路径：下次刷新取「明天零点」与「下周周起始日零点」中较早者——
        // 零点让「今日/昨日/日历高亮」翻篇，周一零点让「本周账周/周环比」翻篇。
        let nextMidnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: entry.date) ?? entry.date)
        let nextWeekStart = WidgetMath.nextWeekStart(after: entry.date,
                                                     weekStartMonday: entry.snapshot?.weekStartMonday ?? true,
                                                     calendar: calendar) ?? nextMidnight
        let nextRefresh = min(nextMidnight, nextWeekStart)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func currentEntry() -> LedgerWidgetEntry {
        LedgerWidgetEntry(date: Date(),
                          snapshot: WidgetSnapshotStore.load(),
                          config: WidgetConfigStore.load(),
                          isPreview: false)
    }

    private func previewEntry() -> LedgerWidgetEntry {
        LedgerWidgetEntry(date: Date(),
                          snapshot: .demo(),
                          config: WidgetConfigStore.load(),
                          isPreview: true)
    }
}

struct LedgerHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LedgerHomeWidget", provider: LedgerWidgetProvider()) { entry in
            LedgerWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("记账")
        .description(Text("一眼看到本周花费、预算进度与每日账周。"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        // v2 版式自带 .padding(14)，禁用系统默认 content margins：
        // 不禁用会双重内缩（真机小尺寸被挤碎，设置页预览却正常——预览没有系统边距）。
        // 禁用后视图内边距成为唯一边距源，预览与桌面 1:1。
        .contentMarginsDisabled()
    }
}

struct LedgerWidgetEntryView: View {
    let entry: LedgerWidgetEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        WidgetBodyView(snapshot: entry.snapshot,
                       config: entry.config,
                       size: sizeKind)
            .widgetURL(deepLink ?? WidgetDeepLink.home ?? URL(string: "ledger://home")!)
            // 背景跟随 App 主题（WidgetConfig.theme），牛皮纸/暗夜棕渐变+纸纹，clean 保持系统材质灰。
            .containerBackground(for: .widget) {
                WidgetContainerBackground(
                    theme: WidgetTheme.resolve(themeRaw: entry.config.theme, scheme: scheme))
            }
    }

    private var sizeKind: WidgetSizeKind {
        switch family {
        case .systemMedium: return .medium
        case .systemLarge: return .large
        default: return .small
        }
    }

    /// 分尺寸深链：数据源版式跳收支页（中 A 本周账周 / 大 A 月历账本 / 小 C 区间收支），
    /// 其余跳首页（预算概览在首页）。
    private var deepLink: URL? {
        let format: WidgetFormat
        switch family {
        case .systemMedium: format = entry.config.formatMedium
        case .systemLarge: format = entry.config.formatLarge
        default: format = entry.config.formatSmall
        }
        switch (family, format) {
        case (.systemMedium, .a), (.systemLarge, .a), (.systemSmall, .c):
            return WidgetDeepLink.transactions
        default:
            return WidgetDeepLink.home
        }
    }
}
