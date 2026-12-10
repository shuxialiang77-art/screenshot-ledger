import SwiftUI
import LedgerCore

/// 账单报告小票（T4，竞品图「账单小票」）：一键生成本月/本年报告小票并可分享为图片。
/// 票面（BillReceiptPaperView）与交互分离——分享渲染只渲染票面，不含 chips/按钮/导航。
/// 口径见 BillReport：金额行随 netExpenseMode 切换原始/净支出口径，结余成对取值避免退款双重抵扣。
struct BillReceiptView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let transactions: [Transaction]

    @AppStorage("netExpenseMode") private var netExpenseMode = true
    @State private var periodMode: PeriodMode = .year
    @State private var shareImage: UIImage?
    @State private var showShareSheet = false
    @State private var shareErrorText: String?

    enum PeriodMode: String, CaseIterable, Identifiable {
        case month = "本月"
        case year = "本年"
        var id: Self { self }
    }

    private var calendar: Calendar { Calendar.current }

    /// 报告周期：本月/本年取自然当期（图表入口不隐式依赖明细的月份状态）。
    private var periodRange: (start: Date, end: Date)? {
        let now = Date()
        if periodMode == .year {
            return BillReportBuilder.yearRange(year: calendar.component(.year, from: now), calendar: calendar)
        }
        let comps = calendar.dateComponents([.year, .month], from: now)
        return BillReportBuilder.monthRange(year: comps.year ?? 2026, month: comps.month ?? 1, calendar: calendar)
    }

    private var report: BillReport? {
        guard let range = periodRange else { return nil }
        return BillReportBuilder.build(entries: transactions.map(\.ledgerEntry),
                                       from: range.start, to: range.end, calendar: calendar)
    }

    /// 中文周期标签用字符串拼装（不经 DateFormatter），预览与导出恒一致。
    private var periodLabel: String {
        let now = Date()
        let year = calendar.component(.year, from: now)
        if periodMode == .year { return "\(year)年" }
        return "\(year)年\(calendar.component(.month, from: now))月"
    }

    // MARK: 口径行（成对取值，避免关联退款双重抵扣，见 BillReport 注释）

    private var expenseRowCents: Int64 {
        netExpenseMode ? (report?.netExpenseCents ?? 0) : (report?.grossExpenseCents ?? 0)
    }
    private var incomeRowCents: Int64 {
        netExpenseMode ? (report?.netModeIncomeCents ?? 0) : (report?.totalIncomeCents ?? 0)
    }
    private var balanceRowCents: Int64 {
        netExpenseMode ? (report?.netModeBalanceCents ?? 0) : (report?.rawBalanceCents ?? 0)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let report, !report.isEmpty {
                    paperStage(report)
                } else {
                    emptyState
                }
            }
            .background { ThemePageBackground() }
            .navigationTitle("账单小票")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityIdentifier("receipt.close")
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
        }
    }

    // MARK: 有报告：周期 chips + 可滚动票面 + 分享

    private func paperStage(_ report: BillReport) -> some View {
        VStack(spacing: DS.s3) {
            ThemeSegmentedPicker(label: "周期", selection: $periodMode,
                                 options: PeriodMode.allCases.map { mode in
                                     .init(value: mode, title: mode.rawValue,
                                           identifier: mode == .month ? "receipt.period.month"
                                                                      : "receipt.period.year")
                                 })
            .padding(.horizontal, DS.s4)
            .accessibilityIdentifier("receipt.period")
            ScrollView {
                BillReceiptPaperView(report: report,
                                     periodLabel: periodLabel,
                                     expenseCents: expenseRowCents,
                                     incomeCents: incomeRowCents,
                                     balanceCents: balanceRowCents,
                                     refundDisclosure: refundDisclosure)
                    .padding(.horizontal, DS.s4)
                    .padding(.top, DS.s1)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button {
                share(report)
            } label: {
                Label("分享", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(ThemePrimaryButtonStyle())
            .disabled(showShareSheet)
            .accessibilityIdentifier("receipt.share")
            .padding(.horizontal, DS.s6)
            .padding(.bottom, DS.s3)
        }
    }

    private var emptyState: some View {
        VStack(spacing: DS.s4) {
            ThemeSegmentedPicker(label: "周期", selection: $periodMode,
                                 options: PeriodMode.allCases.map { mode in
                                     .init(value: mode, title: mode.rawValue,
                                           identifier: mode == .month ? "receipt.period.month"
                                                                      : "receipt.period.year")
                                 })
            .padding(.horizontal, DS.s4)
            ContentUnavailableView("这个周期没有账目",
                                   systemImage: "receipt",
                                   description: Text("换个周期看看；记一笔账就能生成小票。"))
                .accessibilityIdentifier("receipt.emptyState")
        }
    }

    /// 退款披露文案：两种口径下分类都按净额，票面必须说明——
    /// 净模式：「已扣关联退款」（退款从收支两侧同时扣除）；
    /// 原始模式：「退款已计入收入」（分类仍按净额，与总支出行不一定一致）。
    private var refundDisclosure: String? {
        guard let report, report.linkedRefundCents > 0 else { return nil }
        let amount = MoneyFormatter.string(cents: report.linkedRefundCents)
        return netExpenseMode
            ? "已扣关联退款 \(amount)，分类按净额。"
            : "关联退款 \(amount) 已计入收入，分类按净额。"
    }

    /// 主线程同步渲染票面（数据量小）；导出固定 .large 字号保证图片排版可预期。
    @MainActor
    private func renderShareImage(_ report: BillReport) -> UIImage? {
        let paper = BillReceiptPaperView(report: report,
                                         periodLabel: periodLabel,
                                         expenseCents: expenseRowCents,
                                         incomeCents: incomeRowCents,
                                         balanceCents: balanceRowCents,
                                         refundDisclosure: refundDisclosure)
            .environment(\.appTheme, theme)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: paper)
        renderer.scale = 3
        renderer.proposedSize = ProposedViewSize(width: 340, height: nil)
        return renderer.uiImage
    }

    private func share(_ report: BillReport) {
        guard let image = renderShareImage(report) else {
            shareErrorText = "票面图片没有生成出来，请重试；若反复失败请重启 App。"
            return
        }
        shareImage = image
        showShareSheet = true
    }
}

// MARK: - 票面（仅报告内容，供预览与分享渲染复用）

struct BillReceiptPaperView: View {
    @Environment(\.appTheme) private var theme
    let report: BillReport
    let periodLabel: String
    /// 已按 netExpenseMode 解析好的三个金额行与退款披露文案。
    let expenseCents: Int64
    let incomeCents: Int64
    let balanceCents: Int64
    let refundDisclosure: String?

    /// 票头品牌：读 App 显示名（project.yml INFOPLIST_KEY_CFBundleDisplayName = 记账）。
    private static var appName: String {
        (Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (Bundle.main.infoDictionary?["CFBundleName"] as? String)
            ?? "Ledger"
    }

    var body: some View {
        ReceiptSurface {
            VStack(spacing: DS.s3) {
                Text("\(Self.appName) · 账单报告")
                    .font(.caption.weight(.medium))
                    .letterSpacing(2)
                    .foregroundStyle(theme.palette.receiptInk.opacity(0.6))
                Text("您的账单报告 · \(periodLabel)")
                    .font(.system(.title3, design: theme.heroDesign).weight(.bold))
                    .foregroundStyle(theme.palette.receiptInk)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("receipt.title")

                ReceiptDivider(color: theme.palette.receiptRule)

                VStack(spacing: DS.s2) {
                    fieldRow("账单周期", periodLabel)
                    fieldRow("账单总量", "\(report.totalCount) 笔")
                    fieldRow("记录天数", "\(report.recordedDays) 天")
                }

                ReceiptDivider(color: theme.palette.receiptRule)

                VStack(spacing: DS.s2) {
                    amountRow("总支出", expenseCents, color: theme.palette.receiptInk)
                    amountRow("总收入", incomeCents, color: theme.palette.income)
                    amountRow("转账", text: transferText, color: theme.palette.receiptInk.opacity(0.8))
                    amountRow("净结余", balanceCents, color: theme.palette.receiptInk, bold: true)
                    if let refundDisclosure {
                        Text(refundDisclosure)
                            .font(.caption2)
                            .foregroundStyle(theme.palette.receiptInk.opacity(0.55))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                ReceiptDivider(color: theme.palette.receiptRule)

                topCategories

                ReceiptDivider(color: theme.palette.receiptRule)

                ReceiptBarcodeDecoration(color: theme.palette.receiptInk)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                Text("金额以分为单位存储，统计不会有小数误差。")
                    .font(.caption2)
                    .foregroundStyle(theme.palette.receiptInk.opacity(0.55))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var transferText: String {
        guard report.transferCount > 0 else { return MoneyFormatter.string(cents: 0) }
        return "\(MoneyFormatter.string(cents: report.transferCents))（\(report.transferCount)笔）"
    }

    // MARK: 票面行

    private func fieldRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(theme.palette.receiptInk.opacity(0.7))
            Spacer(minLength: DS.s3)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(theme.palette.receiptInk)
        }
        .accessibilityElement(children: .combine)
    }

    private func amountRow(_ label: String, _ cents: Int64, color: Color, bold: Bool = false) -> some View {
        amountRow(label, text: MoneyFormatter.string(cents: cents), color: color, bold: bold,
                  a11yCents: cents)
    }

    /// 文本已格式化的行（转账带笔数），无障碍朗读用原始分值。
    private func amountRow(_ label: String, text: String, color: Color,
                           bold: Bool = false, a11yCents: Int64? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(bold ? .subheadline.weight(.bold) : .subheadline)
                .foregroundStyle(theme.palette.receiptInk.opacity(bold ? 1 : 0.7))
            Spacer(minLength: DS.s3)
            Text(text)
                .font(.system(.subheadline, design: theme.amountDesign, weight: bold ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(a11yCents.map { MoneyFormatter.digits(cents: $0) + " 元" } ?? text)")
    }

    // MARK: 金额 Top5（比例条为装饰，文本等价「占 X.X%」）

    private var topCategories: some View {
        VStack(alignment: .leading, spacing: DS.s2) {
            Text("金额 Top5（支出）")
                .font(.caption.weight(.medium))
                .letterSpacing(1)
                .foregroundStyle(theme.palette.receiptInk.opacity(0.7))
            if report.topExpenseCategories.isEmpty {
                Text(report.totalCount == 0 ? "—" : "本周期没有支出分类")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.receiptInk.opacity(0.55))
            } else {
                ForEach(Array(report.topExpenseCategories.enumerated()), id: \.offset) { index, category in
                    topRow(rank: index + 1, category: category)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func topRow(rank: Int, category: CategoryTotal) -> some View {
        let percentText = String(format: "%.1f%%", category.share * 100)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: DS.s2) {
                Text(String(format: "%02d", rank))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.palette.receiptInk.opacity(0.5))
                Text(category.name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(theme.palette.receiptInk)
                    .lineLimit(2)
                Spacer(minLength: DS.s2)
                Text(MoneyFormatter.string(cents: category.amountCents))
                    .font(.system(.footnote, design: theme.amountDesign, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.palette.receiptInk)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.palette.receiptRule.opacity(0.35))
                    Capsule()
                        .fill(theme.palette.brand)
                        .frame(width: max(2, proxy.size.width * CGFloat(min(max(category.share, 0), 1))))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
            Text("占 \(percentText)")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(theme.palette.receiptInk.opacity(0.55))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("第\(rank)名 \(category.name)，\(MoneyFormatter.digits(cents: category.amountCents)) 元，占 \(percentText)")
    }
}

// MARK: - 系统分享面板包装（用户主动触发；App 不落盘不联网）

private struct ActivityView: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

extension Text {
    /// 中文票据小标题的字距（纯视觉）。
    func letterSpacing(_ size: CGFloat) -> some View {
        kerning(size)
    }
}
