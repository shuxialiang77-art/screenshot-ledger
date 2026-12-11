import SwiftUI
import SwiftData
import LedgerCore

// MARK: - 商户合并管理页（设置 → 记账 → 商户合并，Stage 42）

/// 商户归一管理：自动归一组（可拆开）/ 手动合并组（可拆开）/ 建议合并（采纳或永不合并）/ 手动新建。
/// 数据原则：归一 = 映射表（MerchantGroupRule），绝不改写原始账目；本页只写映射，统计立即生效。
struct MerchantMergeManageView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]
    @Query private var rules: [MerchantGroupRule]

    /// 编辑器呈现目标（id 稳定驱动 sheet(item:)，同 ImportView 编辑行惯例）。
    /// 用 isPresented+@State 预选时 sheet 内容在父渲染期提前求值，预选会被吞掉（实测踩中）。
    struct EditorTarget: Identifiable {
        let id = UUID()
        let preselect: [String]
    }
    @State private var editorTarget: EditorTarget?
    /// 建议行「永不合并」确认（拆开在组详情页内确认）。
    @State private var ignoreCandidate: MerchantNormalizer.MergeSuggestion?

    private var snapshot: MerchantNormalization.Snapshot {
        MerchantNormalization.build(transactions: transactions, rules: rules)
    }
    private var autoGroups: [MerchantNormalizer.Group] { snapshot.map.groups.filter { !$0.isManual } }
    private var manualGroups: [MerchantNormalizer.Group] { snapshot.map.groups.filter { $0.isManual } }
    private var suggestions: [MerchantNormalizer.MergeSuggestion] { snapshot.map.suggestions }
    private var isEmptyState: Bool { autoGroups.isEmpty && manualGroups.isEmpty && suggestions.isEmpty }

    var body: some View {
        List {
            if isEmptyState {
                Section {
                    Text("暂无可归一的商户。同名不同写法（分店、括号、空格）与互含商户名（如「海底捞」与「海底捞火锅」）会自动归一；名称相似的（如「永和大王」与「永和豆浆」）会出现在建议里，由你确认。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .themeListRow()
            }

            if !autoGroups.isEmpty {
                Section {
                    ForEach(autoGroups, id: \.canonicalName) { group in
                        NavigationLink {
                            MerchantGroupDetailView(group: group, backingRule: nil)
                        } label: {
                            groupRow(group)
                        }
                    }
                } header: {
                    Text("自动归一 · \(String(autoGroups.count)) 组")
                } footer: {
                    Text("互含商户名（≥3 字）与同店不同写法自动归一，直接生效；点开可查看成员或拆开。")
                }
                .themeListRow()
            }

            if !manualGroups.isEmpty {
                Section {
                    ForEach(manualGroups, id: \.canonicalName) { group in
                        NavigationLink {
                            MerchantGroupDetailView(group: group,
                                                    backingRule: rules.first {
                                                        $0.kind == .merge && $0.canonicalName == group.canonicalName
                                                    })
                        } label: {
                            groupRow(group)
                        }
                    }
                } header: {
                    Text("手动合并 · \(String(manualGroups.count)) 组")
                } footer: {
                    Text("你确认过的合并。拆开后各商户立即恢复独立统计。")
                }
                .themeListRow()
            }

            if !suggestions.isEmpty {
                Section {
                    ForEach(suggestions, id: \.self) { suggestion in
                        suggestionRow(suggestion)
                    }
                } header: {
                    Text("建议合并 · \(String(suggestions.count)) 组")
                } footer: {
                    Text("相似但拿不准的商户名不会自动合并：点「合并」选主名后生效，或选「永不合并」。")
                }
                .themeListRow()
            }

            Section {
                Button {
                    editorTarget = EditorTarget(preselect: [])
                } label: {
                    Label("新建合并", systemImage: "plus")
                }
            } footer: {
                Text("归一只改变统计显示，不改任何账目的原始商户名；查重与分类学习不受影响。拆开立即生效，历史统计还原。")
            }
            .themeListRow()
        }
        .sheet(item: $editorTarget) { target in
            MerchantMergeEditorView(preselect: target.preselect)
        }
        // C10（2026-12-11 交互审查）：原名「不再提醒」+红色 destructive 三层语义错位——
        // 文案像「暂时别烦我」，样式像「删数据」，底层却是永久的不合并规则。改如实名称
        // 「永不合并」+中性样式（不删任何数据，不该用危险色）。
        .confirmationDialog(
            ignoreCandidate.map { "永不合并「\($0.nameA) / \($0.nameB)」？" } ?? "",
            isPresented: Binding(get: { ignoreCandidate != nil }, set: { if !$0 { ignoreCandidate = nil } }),
            titleVisibility: .visible) {
            Button("永不合并") {
                guard let suggestion = ignoreCandidate else { return }
                LedgerStore.Merchants.split(members: [suggestion.nameA, suggestion.nameB], context: context)
                ignoreCandidate = nil
            }
            Button("取消", role: .cancel) { ignoreCandidate = nil }
        } message: {
            Text("将永久记住这两个名字不归一：它们不再出现在合并建议里（已有的合并不受影响）。以后想合并可随时手动新建。")
        }
        .navigationTitle("商户合并")
        .navigationBarTitleDisplayMode(.inline)
        .background { ThemePageBackground() }
        .themeListScrollBackground()
    }

    private func groupRow(_ group: MerchantNormalizer.Group) -> some View {
        HStack {
            Text(group.canonicalName)
                .font(.body)
                .lineLimit(1)
            Spacer()
            Text("\(String(group.members.count)) 商户 · \(String(group.totalCount)) 笔")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func suggestionRow(_ suggestion: MerchantNormalizer.MergeSuggestion) -> some View {
        VStack(alignment: .leading, spacing: DS.s1) {
            HStack(spacing: DS.s2) {
                Text(suggestion.nameA)
                    .font(.subheadline)
                    .lineLimit(1)
                Text("· \(String(suggestion.countA)) 笔")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "arrow.left.arrow.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text(suggestion.nameB)
                    .font(.subheadline)
                    .lineLimit(1)
                Text("· \(String(suggestion.countB)) 笔")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text(suggestion.reason == .weakContainment ? "商户名互含" : "名称相似")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                // List 行内多按钮必须显式 borderless：默认样式下整行按钮联动，
                // 点「合并…」会同时触发「永不合并」（Stage 42 UITest 实测踩中，按钮名已改）。
                Button("合并…") {
                    editorTarget = EditorTarget(preselect: [suggestion.nameA, suggestion.nameB])
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
                .accessibilityLabel("合并 \(suggestion.nameA) 与 \(suggestion.nameB)")
                Button("永不合并") {
                    ignoreCandidate = suggestion
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, DS.s1)
    }
}

// MARK: - 归一组详情（成员 + 拆开）

struct MerchantGroupDetailView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let group: MerchantNormalizer.Group
    /// 手动组的落库映射（nil = 自动组，拆开落 split 记录）。
    let backingRule: MerchantGroupRule?

    @State private var confirmSplit = false

    /// 全组同 key（同名分店/括号变体）时不可拆：它们本就语义同一商户。
    private var isIndivisible: Bool {
        Set(group.members.compactMap { Dedupe.merchantKey($0.name) }).count <= 1
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("统计里显示为")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(group.canonicalName)
                        .fontWeight(.semibold)
                }
                ForEach(group.members, id: \.name) { member in
                    HStack {
                        Text(member.name)
                            .lineLimit(1)
                        Spacer()
                        Text("\(String(member.count)) 笔")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("组内商户 · \(String(group.members.count)) 个")
            } footer: {
                Text(backingRule == nil
                     ? "此组由自动归一生效（互含/同店不同写法）。逐笔明细仍显示各账目的原始商户名。"
                     : "此组由你手动合并。逐笔明细仍显示各账目的原始商户名。")
            }
            .themeListRow()

            if !isIndivisible {
                Section {
                    Button(role: .destructive) {
                        confirmSplit = true
                    } label: {
                        Label(backingRule == nil ? "拆开这组" : "拆开（删除映射）", systemImage: "arrow.uturn.left")
                    }
                }
                .themeListRow()
            }
        }
        .confirmationDialog("拆开「\(group.canonicalName)」？",
                            isPresented: $confirmSplit, titleVisibility: .visible) {
            Button("拆开", role: .destructive) {
                if let rule = backingRule {
                    LedgerStore.Merchants.deleteRule(rule, context: context)
                } else {
                    LedgerStore.Merchants.split(members: group.members.map(\.name), context: context)
                }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(backingRule == nil
                 ? "统计立即还原为各商户独立显示；之后不再自动合并，也不再出现在建议里。"
                 : "各商户恢复独立统计；之后可通过建议或手动新建重新合并。")
        }
        .navigationTitle(group.canonicalName)
        .navigationBarTitleDisplayMode(.inline)
        .background { ThemePageBackground() }
        .themeListScrollBackground()
    }
}

// MARK: - 新建合并（多选商户 → 指定显示名）

/// 多选商户 → 指定统计显示名 → 落手动合并映射。账目原始商户名不变，随时可拆。
/// 建议清单的「合并…」与统计页商户行的「与其他商户合并…」都落到本页（带预选）。
struct MerchantMergeEditorView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Transaction.transactionDate, order: .reverse) private var transactions: [Transaction]

    /// 预选商户名（统计页快捷合并 / 建议采纳）。
    let preselect: [String]

    @State private var selected: Set<String>
    @State private var displayChoice: String?
    @State private var isCustomName = false
    @State private var customName = ""
    @State private var initialized = false

    /// 预选在 init 期直接落 @State：sheet 呈现动画期间「合并」按钮即可用
    ///（onAppear 才初始化会让 UI 测试在动画窗口读到禁用态——实测踩中）。
    /// onAppear 再做未知名过滤与显示名默认值修正。
    init(preselect: [String]) {
        self.preselect = preselect
        _selected = State(initialValue: Set(preselect))
        _displayChoice = State(initialValue: preselect.first)
    }

    /// 全量商户按笔数降序（平局名字序）。「未记商户」占位（nil 商户桶）不参与合并。
    private var usages: [MerchantNormalizer.Usage] {
        MerchantNormalization.usages(from: transactions)
            .filter { $0.name != LedgerAggregator.unrecordedMerchantName }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                return a.name < b.name
            }
    }

    private var canSave: Bool {
        selected.count >= 2
            && (isCustomName ? !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                             : displayChoice != nil)
    }

    var body: some View {
        NavigationStack {
            List {
                if usages.isEmpty {
                    Section {
                        Text("还没有带商户名的账目。")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    selectionSection
                    displaySection
                }
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            .navigationTitle("新建合并")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("合并") {
                        let canonical = isCustomName
                            ? customName.trimmingCharacters(in: .whitespacesAndNewlines)
                            : (displayChoice ?? "")
                        LedgerStore.Merchants.merge(canonicalName: canonical,
                                                    members: Array(selected), context: context)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .onAppear {
                guard !initialized else { return }
                initialized = true
                // 只修正显示名默认值（取已选商户中笔数最多者）；**绝不清 selection**——
                // sheet 的 @Query 首帧可能未就绪，此时按 known 过滤会把预选清空、
                // 合并按钮永远禁用（Stage 42 UITest 两轮实测踩中）。init 期已直接预选。
                if let top = topSelectedName, selected.contains(top),
                   displayChoice == nil || !selected.contains(displayChoice ?? "") {
                    displayChoice = top
                }
            }
        }
    }

    private var selectionSection: some View {
        Section {
            ForEach(usages, id: \.name) { usage in
                Button {
                    toggle(usage.name)
                } label: {
                    HStack {
                        Image(systemName: selected.contains(usage.name) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected.contains(usage.name) ? Color.accentColor : Color.secondary)
                        Text(usage.name)
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(String(usage.count)) 笔")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                // List 行内选择行用 .plain（borderless 仍会把 label 染成 tint 色）；
                // contentShape 保整行可点
                .buttonStyle(.plain)
            }
        } header: {
            Text("选择商户（\(String(selected.count))）")
        } footer: {
            Text("按笔数排序。带分店名/括号等同一商户的不同写法已自动归一，无需在这里合并；本页用于合并不同的相似商户。")
        }
        .themeListRow()
    }

    private var displaySection: some View {
        Section {
            ForEach(selectedNames, id: \.self) { name in
                Button {
                    isCustomName = false
                    displayChoice = name
                } label: {
                    HStack {
                        Image(systemName: !isCustomName && displayChoice == name
                              ? "record.circle" : "circle")
                            .foregroundStyle(!isCustomName && displayChoice == name
                                             ? Color.accentColor : Color.secondary)
                        Text(name)
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                        Spacer()
                        if name == topSelectedName {
                            Text("笔数最多")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                isCustomName = true
            } label: {
                HStack {
                    Image(systemName: isCustomName ? "record.circle" : "circle")
                        .foregroundStyle(isCustomName ? Color.accentColor : Color.secondary)
                    if isCustomName {
                        TextField("自定义显示名", text: $customName)
                    } else {
                        Text("自定义…")
                            .foregroundStyle(.primary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("统计里显示为")
        } footer: {
            Text("勾选 ≥2 个商户 → 指定显示名 → 合并。账目原始商户名不变，随时可拆。")
        }
        .themeListRow()
    }

    private var selectedNames: [String] {
        usages.filter { selected.contains($0.name) }.map(\.name)
    }

    /// 显示名默认值 = 已选商户中笔数最多者。
    private var topSelectedName: String? {
        selectedNames.first
    }

    private func toggle(_ name: String) {
        if selected.contains(name) {
            selected.remove(name)
        } else {
            selected.insert(name)
        }
        // 默认显示名：当前选择失效或尚无默认时，取笔数最多者（空预选进入本页的兜底）
        if let current = displayChoice, !selected.contains(current) {
            displayChoice = topSelectedName
            isCustomName = false
        } else if displayChoice == nil, !selected.isEmpty {
            displayChoice = topSelectedName
        }
    }
}
