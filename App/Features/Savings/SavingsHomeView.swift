import SwiftUI
import SwiftData
import LedgerCore

/// 储蓄计划（主计划轮）：Tab 打开即「主计划详情」——主计划承载真实储蓄池（初始本金 + 全部存入记录），
/// 备用方案是建立在同一储蓄池上的情景（共用本金测算，不单独记录存入，不重复计算资金）。
/// 旧数据无主标记：最早创建者自动成为主计划（不动任何资金或记录）；多个旧计划仍是独立的钱，
/// 由详情页的「并入主计划」入口在用户确认后合并。
struct SavingsHomeView: View {
    @Environment(\.modelContext) private var context
    @Query private var plans: [SavingsPlan]

    @State private var showNew = false
    @State private var choosePrimary: UUID?

    var body: some View {
        Group {
            if plans.isEmpty {
                emptyState
            } else if let primary = plans.first(where: \.isPrimaryPlan) {
                SavingsPlanDetailView(plan: primary, isRoot: true)
            } else {
                migrationList
            }
        }
        .background { ThemePageBackground() }
        .sheet(isPresented: $showNew) {
            NavigationStack { SavingsPlanEditSheet(existing: nil) }
                .presentationDetents([.large])
        }
    }

    private var emptyState: some View {
        VStack(spacing: DS.s4) {
            ContentUnavailableView("还没有储蓄计划",
                                   systemImage: "chart.line.uptrend.xyaxis",
                                   description: Text("比如每月存 5000 元，看看一年、三年后能攒下多少，哪种存法利息更多。"))
            Button("创建储蓄计划") { showNew = true }
                .buttonStyle(.borderedProminent)
        }
        .navigationTitle("储蓄计划")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("新建储蓄计划")
                    .accessibilityIdentifier("savings.new")
            }
        }
    }

    /// 旧数据无主标记（正常情况不会出现——启动时 ensurePrimary 已补齐；出现在多主竞争被清后的极端态）。
    private var migrationList: some View {
        List {
            Section {
                ForEach(plans.sorted { $0.createdAt < $1.createdAt }) { plan in
                    Button {
                        choosePrimary = plan.uuid
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(plan.name).font(.body).foregroundStyle(.primary)
                            Text("创建于 \(Self.dateText(plan.createdAt))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .themeListRow()
                }
            } header: {
                Text("选择主计划")
            } footer: {
                Text("主计划承载储蓄池（初始本金 + 全部存入记录），其余计划自动成为备用方案。不同计划的资金不会自动合并——旧计划若各自代表不同的钱，可以在主计划详情页用「并入主计划」逐个确认。")
            }
        }
        .themeListScrollBackground()
        .navigationTitle("储蓄计划")
        .confirmationDialog("把它设为主计划？",
                            isPresented: Binding(get: { choosePrimary != nil },
                                                 set: { if !$0 { choosePrimary = nil } }),
                            titleVisibility: .visible) {
            Button("设为主计划") {
                guard let id = choosePrimary,
                      let plan = plans.first(where: { $0.uuid == id }) else { return }
                let saved = LedgerStore.SavingsPlans.makePrimary(plan, context: context)
                UINotificationFeedbackGenerator().notificationOccurred(saved ? .success : .error)
                choosePrimary = nil
            }
            Button("取消", role: .cancel) { choosePrimary = nil }
        } message: {
            Text("主计划承载储蓄池与存入记录；当前其余计划的记录不会移动。")
        }
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: date)
    }
}
