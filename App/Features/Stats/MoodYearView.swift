import SwiftUI
import SwiftData
import LedgerCore

/// 心情年视图（T6 竞品图「心情打卡 · 整月情绪一目了然」）：12 个迷你月历，
/// 打卡日 = 心情色块、未打卡 = 空格、今天描边；底部通栏分享（ImageRenderer 渲染
/// 专用票面 MoodYearSharePaperView，不含交互控件）。票面只含心情，不含任何交易金额。
///
/// 初始年份规则：取明细段当前展示月所在年（TransactionListView.monthOffset 推算）——
/// 与用户正在浏览的时间保持一致；与 StatisticsPane 的 yearScope 不做双向联动，避免跨段状态耦合。
struct MoodYearView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let initialYear: Int

    @State private var year: Int
    @State private var entries: [MoodEntry] = []
    @State private var shareImage: UIImage?
    @State private var showShareSheet = false
    @State private var shareErrorText: String?

    private var calendar: Calendar { Calendar.current }

    init(initialYear: Int) {
        self.initialYear = initialYear
        _year = State(initialValue: initialYear)
    }

    private var monthGrids: [MoodMonthGrid] {
        MoodCalendarGrid.months(inYear: year, calendar: calendar, entries: entries)
            ?? MoodCalendarGrid.months(inYear: calendar.component(.year, from: Date()),
                                       calendar: calendar, entries: entries) ?? []
    }

    private var canGoBack: Bool { year > MoodDayKey.supportedYearRange.lowerBound }
    private var canGoForward: Bool { year < MoodDayKey.supportedYearRange.upperBound }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                yearNavigator
                ScrollView {
                    VStack(spacing: DS.s2) {
                        legend
                        monthBlocks
                    }
                    .padding(.horizontal, DS.s4)
                    .padding(.top, DS.s2)
                }
                .scrollBounceBehavior(.basedOnSize)
                shareBar
            }
            .background { ThemePageBackground() }
            .navigationTitle("心情记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityIdentifier("mood.year.close")
                    .accessibilityLabel("关闭")
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let shareImage {
                    ActivityView(image: shareImage)
                }
            }
            .alert("生成图片失败", isPresented: Binding(
                get: { shareErrorText != nil },
                set: { if !$0 { shareErrorText = nil } })) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(shareErrorText ?? "")
            }
            .onAppear(perform: reload)
            .onChange(of: year) { _, _ in reload() }
        }
        .accessibilityIdentifier("mood.year.sheet")
    }

    // MARK: 年份导航

    private var yearNavigator: some View {
        HStack {
            Button {
                if canGoBack { year -= 1 }
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .disabled(!canGoBack)
            .accessibilityIdentifier("mood.year.previous")
            Spacer()
            Text("\(String(year))年")
                .font(.headline)
                .monospacedDigit()
                .accessibilityIdentifier("mood.year.title")
            Spacer()
            Button {
                if canGoForward { year += 1 }
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .disabled(!canGoForward)
            .accessibilityIdentifier("mood.year.next")
        }
        .padding(.horizontal, DS.s6)
        .padding(.vertical, DS.s2)
        .sensoryFeedback(.selection, trigger: year)
    }

    // MARK: 图例（不只靠颜色传达）

    private var legend: some View {
        HStack(spacing: DS.s3) {
            ForEach(MoodType.allCases, id: \.self) { mood in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(mood.moodColor)
                        .frame(width: 9, height: 9)
                    Text(mood.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("心情颜色图例：开心绿、平静蓝、疲惫橙、烦躁红、难过靛")
    }

    // MARK: 12 迷你月历（普通 VStack 分行，保证 12 块全部在元素树里供 UITest/朗读）

    private var monthBlocks: some View {
        VStack(spacing: DS.s2) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: DS.s2) {
                    ForEach(0..<3, id: \.self) { col in
                        if let grid = monthGrids[safe: row * 3 + col] {
                            monthBlock(grid)
                        }
                    }
                }
            }
        }
        .padding(.bottom, DS.s2)
    }

    private func monthBlock(_ grid: MoodMonthGrid) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "%02d月", grid.month))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityIdentifier("mood.year.month.\(String(format: "%02d", grid.month))")
            let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(0..<(grid.leadingBlanks + grid.days.count), id: \.self) { slot in
                    if slot < grid.leadingBlanks {
                        Color.clear.frame(height: 12)
                    } else {
                        dayCell(grid.days[slot - grid.leadingBlanks])
                    }
                }
            }
        }
        .padding(DS.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(radius: DS.cornerS)
    }

    private func dayCell(_ cell: MoodDayCell) -> some View {
        let isToday = cell.dayKey == MoodDayKey.key(for: Date(), calendar: calendar)
        return RoundedRectangle(cornerRadius: 2.5)
            .fill(cell.mood?.moodColor ?? theme.palette.border.opacity(0.35))
            .overlay {
                if isToday {
                    RoundedRectangle(cornerRadius: 2.5)
                        .strokeBorder(theme.palette.brand, lineWidth: 1.2)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cell.mood.map { "\(gridDayLabel(cell))，心情\($0.label)" }
                                ?? "\(gridDayLabel(cell))，未打卡")
            .accessibilityIdentifier("mood.year.day.\(cell.dayKey)")
    }

    /// 朗读用日期标签（含年份，翻年后 VoiceOver 仍有完整日期语境）。
    private func gridDayLabel(_ cell: MoodDayCell) -> String {
        let month = Int(cell.dayKey.dropFirst(5).prefix(2)) ?? 0
        return "\(String(year))年\(month)月\(cell.day)日"
    }

    // MARK: 分享

    private var shareBar: some View {
        Button {
            share()
        } label: {
            Label("分享", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ThemePrimaryButtonStyle())
        .disabled(showShareSheet)
        .accessibilityIdentifier("mood.year.share")
        .padding(.horizontal, DS.s6)
        .padding(.vertical, DS.s3)
    }

    private func reload() {
        let records = LedgerStore.MoodStore.records(inYear: year, context: context)
        entries = records.compactMap { record in
            MoodType.parse(record.moodRaw).map { MoodEntry(dayKey: record.dayKey, mood: $0) }
        }
    }

    /// 主线程同步渲染（12 小块数据量小）；导出固定 .large 字号保证图片排版可预期。
    @MainActor
    private func renderShareImage() -> UIImage? {
        let paper = MoodYearSharePaperView(year: year,
                                           grids: monthGrids,
                                           calendar: calendar)
            .environment(\.appTheme, theme)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: paper)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(width: 360, height: nil)
        return renderer.uiImage
    }

    private func share() {
        guard let image = renderShareImage() else {
            shareErrorText = "图片没有生成出来，请重试；若反复失败请重启 App。"
            return
        }
        shareImage = image
        showShareSheet = true
    }
}

// MARK: - 分享票面（仅内容：标题 + 图例 + 12 月历，无交互控件）

struct MoodYearSharePaperView: View {
    @Environment(\.appTheme) private var theme
    let year: Int
    let grids: [MoodMonthGrid]
    let calendar: Calendar

    var body: some View {
        VStack(spacing: DS.s3) {
            Text("心情记录 · \(String(year))年")
                .font(.system(.title3, design: .serif, weight: .semibold))
                .foregroundStyle(theme.palette.receiptInk)
            legend
            VStack(spacing: DS.s2) {
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: DS.s2) {
                        ForEach(0..<3, id: \.self) { col in
                            if row * 3 + col < grids.count {
                                monthBlock(grids[row * 3 + col])
                            }
                        }
                    }
                }
            }
            Text("记录每一天的心情 · 来自记账本")
                .font(.caption2)
                .foregroundStyle(theme.palette.receiptInk.opacity(0.6))
        }
        .padding(DS.s4)
        .background(theme.palette.receiptBackground, in: RoundedRectangle(cornerRadius: DS.corner, style: .continuous))
    }

    private var legend: some View {
        HStack(spacing: DS.s3) {
            ForEach(MoodType.allCases, id: \.self) { mood in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(mood.moodColor)
                        .frame(width: 9, height: 9)
                    Text(mood.label)
                        .font(.caption2)
                        .foregroundStyle(theme.palette.receiptInk.opacity(0.75))
                }
            }
        }
    }

    private func monthBlock(_ grid: MoodMonthGrid) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "%02d月", grid.month))
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.palette.receiptInk.opacity(0.75))
                .monospacedDigit()
            let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(0..<(grid.leadingBlanks + grid.days.count), id: \.self) { slot in
                    if slot < grid.leadingBlanks {
                        Color.clear.frame(height: 12)
                    } else {
                        let cell = grid.days[slot - grid.leadingBlanks]
                        let isToday = cell.dayKey == MoodDayKey.key(for: Date(), calendar: calendar)
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(cell.mood?.moodColor ?? theme.palette.receiptRule.opacity(0.4))
                            .overlay {
                                if isToday {
                                    RoundedRectangle(cornerRadius: 2.5)
                                        .strokeBorder(theme.palette.brand, lineWidth: 1.2)
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
        }
        .padding(DS.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.receiptBackground.opacity(0.6),
                    in: RoundedRectangle(cornerRadius: DS.cornerS, style: .continuous))
    }
}

// MARK: - 系统分享面板包装（与 BillReceiptView 同款；用户主动触发，不落盘不联网）

private struct ActivityView: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
// 安全下标 subscript(safe:) 已在 BudgetView.swift 定义，全局复用。
