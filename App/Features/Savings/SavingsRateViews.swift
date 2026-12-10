import SwiftUI
import LedgerCore

// MARK: - 参考利率明细（主计划轮：选银行后"看不到对应利率"的修复）
//
// 移动端友好的比较：先看选中银行的全部 7 档（活期 + 6 个定期档位），再选一家对比行逐档看差额；
// 下方给全部银行的「1 年 / 3 年」速览（两列数字可读，不做 11×7 大矩阵）。
// 来源分级如实标注；利率为安装包内静态参考数据，不是实时报价。

struct BankRateDetailView: View {
    @Environment(\.appTheme) private var theme
    let bank: SavingsBank
    @Environment(\.dismiss) private var dismiss
    @State private var compareBank: SavingsBank?

    /// 行：活期 + 六档定期。
    private var terms: [(label: String, rate: (SavingsBank) -> Int)] {
        [("活期", { $0.demandRateBp })] + DepositTerm.allCases.map { term in
            (term.displayName, { $0.rateBp(term: term) })
        }
    }

    var body: some View {
        List {
            Section {
                Grid(alignment: .leading, horizontalSpacing: DS.s3, verticalSpacing: DS.s2) {
                    GridRow {
                        Text("期限").font(.caption).foregroundStyle(.secondary)
                        Text(bank.displayName).font(.caption.weight(.medium)).gridColumnAlignment(.trailing)
                        if let compareBank {
                            Text(compareBank.displayName).font(.caption.weight(.medium)).gridColumnAlignment(.trailing)
                            Text("差额").font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(terms, id: \.label) { row in
                        GridRow {
                            Text(row.label).font(.subheadline)
                            Text(SavingsMath.rateText(bp: row.rate(bank)))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            if let compareBank {
                                let other = row.rate(compareBank)
                                Text(SavingsMath.rateText(bp: other))
                                    .font(.subheadline)
                                    .monospacedDigit()
                                deltaText(row.rate(bank) - other)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, DS.s1)
            } header: {
                Text("\(bank.displayName)参考利率（年利率）")
            } footer: {
                Text("\(bank.effectiveDateText) 起执行 · 来源：\(bank.sourceKind.displayName) · \(bank.sourceNote)\(bank.isSpecificBank ? "" : "（汇总参考档，不代表任何一家银行）")")
            }
            .themeListRow()

            Section {
                Picker("对比银行", selection: $compareBank) {
                    Text("不对比").tag(SavingsBank?.none)
                    ForEach(SavingsBank.allCases.filter { $0 != bank }, id: \.self) { other in
                        Text(other.displayName).tag(SavingsBank?.some(other))
                    }
                }
            } footer: {
                Text("差额 = \(bank.displayName) − 对比银行；正数表示本行更高。各行差异真实存在，但实际办理利率以银行当日执行为准。")
            }
            .themeListRow()

            Section {
                ForEach(SavingsBank.allCases, id: \.self) { other in
                    HStack(spacing: DS.s2) {
                        Image(systemName: trustSymbol(other.sourceKind))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(other.sourceKind.displayName)
                        Text(other.displayName)
                            .font(.subheadline.weight(other == bank ? .semibold : .regular))
                        Spacer()
                        Text("1年 \(SavingsMath.rateText(bp: other.rateBp(term: .y1)))")
                            .font(.subheadline)
                            .monospacedDigit()
                        Text("3年 \(SavingsMath.rateText(bp: other.rateBp(term: .y3)))")
                            .font(.subheadline)
                            .monospacedDigit()
                            .frame(width: 84, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("各银行 1 年 / 3 年速览")
            } footer: {
                Text("来源图标：对勾徽章 = 官网公告或官网利率表核验；文档 = 公开报道口径；问号 = 市场参考估算。数据截至 2026-10，App 不联网更新，随版本刷新。本页仅为参考利率展示，不构成收益承诺、不构成金融产品推荐。")
            }
            .themeListRow()
        }
        .themeListScrollBackground()
        .background { ThemePageBackground() }
        .navigationTitle("参考利率明细")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
            }
        }
    }

    @ViewBuilder
    private func deltaText(_ deltaBp: Int) -> some View {
        if deltaBp == 0 {
            Text("持平").font(.caption).foregroundStyle(.secondary)
        } else {
            // 正差额「+」绿色、负差额「−」不着色——与收入/支出的符号规则一致，不只靠颜色。
            Text((deltaBp > 0 ? "+" : "−") + SavingsMath.rateText(bp: abs(deltaBp)))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(deltaBp > 0 ? theme.palette.income : .primary)
        }
    }

    private func trustSymbol(_ kind: SavingsRateSourceKind) -> String {
        switch kind {
        case .officialAnnouncement, .officialPage: return "checkmark.seal"
        case .publicReport: return "doc.text"
        case .referenceEstimate: return "questionmark.circle"
        }
    }
}

// MARK: - 参考方案卡（新建/编辑表单内）

/// 展示引擎输出的 1–2 个「存法 + 银行」参考方案；「采用」只写入存法与银行，不碰金额/期限/目标。
struct SavingsRecommendationCard: View {
    @Environment(\.appTheme) private var theme
    let recommendations: [SavingsRecommendation]
    let currentStrategy: SavingsStrategyKind
    let currentBank: SavingsBank?
    let onAdopt: (SavingsRecommendation) -> Void

    var body: some View {
        ForEach(Array(recommendations.enumerated()), id: \.offset) { index, rec in
            let isCurrent = rec.strategy == currentStrategy && rec.bank == currentBank
            VStack(alignment: .leading, spacing: DS.s2) {
                HStack(spacing: DS.s2) {
                    Text("方案\(index == 0 ? "一" : "二") · \(rec.profile.title)")
                        .font(.subheadline.weight(.semibold))
                    if isCurrent {
                        Text("当前选择")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(theme.palette.brand)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.palette.brand.opacity(0.12), in: Capsule())
                    }
                    Spacer()
                }
                Text("\(rec.strategy.displayName) · \(rec.bank.displayName)")
                    .font(.subheadline)
                HStack(spacing: DS.s5) {
                    metric("期末预计", rec.projection.finalTotalCents)
                    metric("预计利息", rec.projection.totalInterestCents)
                    Spacer()
                }
                detailRow("为什么", rec.reason)
                detailRow("取舍", rec.tradeoff)
                detailRow("适合", rec.precondition)
                if let note = rec.bankAlternativeNote {
                    detailRow("换行", note)
                }
                if !isCurrent {
                    Button {
                        onAdopt(rec)
                    } label: {
                        Label("采用这个方案（只改存法与银行）", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.medium))
                    }
                    .accessibilityIdentifier("savings.recommend.adopt.\(index)")
                }
            }
            .padding(.vertical, DS.s1)
            .accessibilityElement(children: .contain)
        }
    }

    private func metric(_ title: String, _ cents: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(MoneyFormatter.string(cents: cents))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }

    private func detailRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: DS.s2) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .leading)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
