import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import LedgerCore

/// 账单导入（T7 竞品图「账单导入」）：来源选择 → 文件选择 → 解析 → 预览（含重复标记）
/// → 确认入库。解析/落库走 ImportService（隔离 context，主线程只拿值类型结果）。
/// DEBUG 且带 `-importFixture <资源名>` 启动参数时，解析用 bundle 内合成样例替代文件选择器
/// （仅供 UITest；普通启动不走该分支，业务链路与真实文件完全一致）。
struct ImportView: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.modelContext) private var modelContext

    enum Stage: Equatable {
        case idle, parsing, preview, importing, done
    }

    @State private var source: BillImporter.BillSource = .wechat
    @State private var fileName: String?
    @State private var fileURL: URL?
    @State private var showFilePicker = false
    @State private var stage: Stage = .idle
    @State private var preview: ImportService.ImportPreview?
    @State private var workingRows: [ImportService.EditableRow] = []
    @State private var strongFlags: [Bool] = []
    @State private var weakFlags: [Bool] = []
    /// 覆盖核对三元（Stage 41）：覆盖行 / 缺失候选 / 方向二汇总。行位与 workingRows 对齐。
    @State private var coverage: CoverageCheck.Report?
    /// 对账会话内记忆：用户删除/跳过行的来源行号，复跑同账单不再进候选（换文件即清）。
    @State private var dismissedSourceIndices: Set<Int> = []
    @State private var editTarget: EditTarget?
    @State private var reconcileTask: Task<Void, Never>?
    @State private var errorText: String?
    @State private var resultText: String?
    /// 补录完成后复算的方向二汇总（done 态展示；0 = 不显示）。
    @State private var resultLedgerOnly: Int = 0
    /// 已覆盖折叠组展开态（默认收起：月账单数百行，候选优先）。
    @State private var coveredExpanded = false
    @State private var parseTask: Task<Void, Never>?

    /// 编辑 sheet 目标（id 稳定驱动 sheet(item:)）
    private struct EditTarget: Identifiable {
        let id = UUID()
        let row: ImportService.EditableRow
        let isNewRow: Bool
    }

    /// 汇总全部来自 workingRows（编辑/添加/删除即时生效）；
    /// 跳过行来自解析结果（编辑不影响「解析时跳过」的语义）。
    private var skippedRows: [BillImporter.SkippedRow] { preview?.summary.skipped ?? [] }
    private var expenseCents: Int64 { saturatingSum(of: workingRows.filter { $0.kind == .expense }) }
    private var incomeCents: Int64 { saturatingSum(of: workingRows.filter { $0.kind == .income }) }
    /// 覆盖核对分组（行位对齐 workingRows；核对未返回前全部按候选展示，毫秒级会被覆盖）。
    /// 行删除/添加后到重算返回前 coverage 是上一份快照，必须按当前行数过滤防越界（崩溃实锤过）。
    private var candidateIndices: [Int] {
        let bounds = workingRows.indices
        return (coverage?.missingLineIDs ?? Set(workingRows.indices)).filter { bounds.contains($0) }.sorted()
    }
    private var coveredIndices: [Int] {
        let bounds = workingRows.indices
        return (coverage?.coveredLineIDs ?? []).filter { bounds.contains($0) }.sorted()
    }
    private var candidateCount: Int { candidateIndices.count }
    private var dateRange: (start: Date, end: Date)? {
        guard let first = workingRows.first else { return nil }
        var start = first.date, end = first.date
        for row in workingRows {
            start = min(start, row.date)
            end = max(end, row.date)
        }
        return (start, end)
    }
    private var rangeText: String? {
        guard let range = dateRange else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = BillImporter.fixedCalendar.timeZone
        formatter.dateFormat = "yyyy年M月d日"
        return range.start == range.end ? formatter.string(from: range.start)
            : "\(formatter.string(from: range.start)) - \(formatter.string(from: range.end))"
    }

    /// 预览合计溢出时封顶（仅展示层；单笔金额在解析/键盘两端已限幅）
    private func saturatingSum(of rows: [ImportService.EditableRow]) -> Int64 {
        var total: Int64 = 0
        for row in rows {
            let (value, overflow) = total.addingReportingOverflow(row.amountCents)
            total = overflow ? Int64.max : value
        }
        return total
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    sourceRow
                    fileRow
                    versionRow
                } header: {
                    Text("我的导出文件")
                }
                .themeListRow()
                if let errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(theme.palette.accentRed)
                            .accessibilityIdentifier("import.error")
                    }
                    .themeListRow()
                }
                // C5（2026-12-11 交互审查）：0 行结果时也渲染预览区——「添加一笔」按钮只在预览区，
                // 旧条件把空结果整个藏掉，空态提示「点下方添加一笔」指向一个不存在的按钮。
                if let preview, stage == .preview || stage == .importing {
                    previewSection(preview.summary.skipped)
                }
                if stage == .done, let resultText {
                    Section {
                        Label(resultText, systemImage: "checkmark.seal.fill")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.palette.income)
                            .accessibilityIdentifier("import.success")
                        if resultLedgerOnly > 0 {
                            Label("账本另有 \(resultLedgerOnly) 笔该平台支出不在本账单内（现金、其他渠道消费属正常），未作改动。",
                                  systemImage: "tray.full")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .accessibilityIdentifier("import.coverage.ledgerOnly")
                        }
                    }
                    .themeListRow()
                }
            }
            .themeListScrollBackground()
            .background { ThemePageBackground() }
            // 主操作常驻底部（safeAreaInset）：列表滚到底也不会沉进悬浮 Tab Bar 玻璃后面
            // （预览行可编辑后内容变长，滚动定位不再可靠；WishDepositSheet 键盘同模式）
            .safeAreaInset(edge: .bottom) {
                if stage == .preview || stage == .importing, !workingRows.isEmpty {
                    confirmButton
                        .padding(.horizontal, DS.s4)
                        .padding(.top, DS.s2)
                        .padding(.bottom, DS.s1)
                }
            }
            .navigationTitle("账单导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    parseButton
                }
            }
            .fileImporter(isPresented: $showFilePicker,
                          allowedContentTypes: [UTType.commaSeparatedText, UTType.spreadsheet, UTType.data],
                          allowsMultipleSelection: false) { result in
                handlePick(result)
            }
            .sheet(item: $editTarget) { target in
                ImportEditRowSheet(initialRow: target.row, isNewRow: target.isNewRow) { saved in
                    applySavedRow(saved)
                }
                .presentationDetents([.large])
            }
            .onChange(of: workingRows) { _, _ in
                scheduleFlagRecompute()
            }
        }
        .onAppear {
            loadFixtureIfRequested()
        }
    }

    // MARK: 表单三行

    private var sourceRow: some View {
        Picker(selection: $source) {
            ForEach(BillImporter.BillSource.allCases) { candidate in
                Label(candidate.displayName, systemImage: sourceSymbol(candidate))
                    .tag(candidate)
            }
        } label: {
            Label("导入来源", systemImage: sourceSymbol(source))
        }
        .onChange(of: source) { _, _ in
            // 来源/文件变更后旧预览失效（Arena 方案 §五）
            invalidatePreview()
        }
        .accessibilityIdentifier("import.source")
    }

    private var fileRow: some View {
        Button {
            showFilePicker = true
        } label: {
            HStack {
                Label("文件路径", systemImage: "doc.text")
                Spacer()
                Text(fileName ?? "点击选择")
                    .font(.footnote)
                    .foregroundStyle(fileName == nil ? Color.secondary : Color.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityIdentifier("import.file")
        .accessibilityLabel(fileName.map { "文件路径：\($0)" } ?? "文件路径：点击选择")
    }

    private var versionRow: some View {
        HStack {
            Label("账单版本", systemImage: "number")
            Spacer()
            Text(source.versionLabel)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("import.version")
    }

    private func sourceSymbol(_ candidate: BillImporter.BillSource) -> String {
        // 全部为 SF Symbols 目录长期存在的基础符号（AppTests 已逐一 UIImage(systemName:) 实证）
        switch candidate {
        case .wechat: return "message.fill"
        case .alipay: return "a.circle.fill"
        case .qianji: return "checkmark.seal"
        case .icost: return "square.grid.2x2"
        }
    }

    // MARK: 解析

    private var parseButton: some View {
        Button {
            startParse()
        } label: {
            if stage == .parsing {
                ProgressView()
            } else {
                Text("解析")
            }
        }
        .disabled(fileName == nil || stage == .parsing || stage == .importing)
        .accessibilityIdentifier("import.parse")
        .accessibilityLabel("解析账单文件")
    }

    private func handlePick(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        fileURL = url
        fileName = url.lastPathComponent
        invalidatePreview()
    }

    private func invalidatePreview() {
        parseTask?.cancel()
        parseTask = nil
        reconcileTask?.cancel()
        reconcileTask = nil
        preview = nil
        workingRows = []
        strongFlags = []
        weakFlags = []
        coverage = nil
        // 换来源/换文件后旧行号不再对应同一份账单，会话记忆随之作废
        dismissedSourceIndices = []
        coveredExpanded = false
        resultLedgerOnly = 0
        editTarget = nil
        if stage != .done { stage = .idle }
        errorText = nil
        resultText = nil
    }

    // MARK: 预览行编辑（编辑/添加/删除，Stage 28）

    private func applySavedRow(_ saved: ImportService.EditableRow) {
        if let index = workingRows.firstIndex(where: { $0.id == saved.id }) {
            workingRows[index] = saved
            // C9（2026-12-11 交互审查）：编辑保存后若该行被核对判为已覆盖，会移入默认收起的
            // 折叠组、从视野里无声消失。展开组让行留在视野内——刚编辑的东西不该凭空不见。
            withAnimation(.snappy) { coveredExpanded = true }
        } else {
            workingRows.append(saved)
        }
    }

    /// 编辑/添加/删除后重算核对结果（内容哈希/字段随编辑变化；后台执行，主线程只收结果）。
    private func scheduleFlagRecompute() {
        guard stage == .preview, !workingRows.isEmpty else { return }
        reconcileTask?.cancel()
        let rows = workingRows
        let dismissed = dismissedSourceIndices
        let container = modelContext.container
        reconcileTask = Task.detached {
            let result = try? ImportService.reconcileFlagsAndCoverage(
                rows: rows, container: container, dismissedSourceIndices: dismissed)
            guard !Task.isCancelled, let result else { return }
            await MainActor.run {
                guard stage == .preview, rows.count == workingRows.count else { return }
                strongFlags = result.flags.strong
                weakFlags = result.flags.weak
                coverage = result.coverage
            }
        }
    }

    private func startParse() {
        guard fileName != nil else { return }
        errorText = nil
        resultText = nil
        stage = .parsing
        let isFixture = fixtureName != nil
        let url = fileURL
        let chosenSource = source
        let modelContainer = modelContext.container
        parseTask = Task.detached {
            do {
                let data: Data
                if isFixture {
                    let url = Bundle.main.url(forResource: fixtureName, withExtension: "xlsx")
                        ?? Bundle.main.url(forResource: fixtureName, withExtension: "csv")
                    guard let url, let fixtureData = try? Data(contentsOf: url) else {
                        await MainActor.run {
                            errorText = "内置样例账单缺失，无法解析。"
                            stage = .idle
                        }
                        return
                    }
                    data = fixtureData
                } else if let url {
                    // security-scoped：读取期间持有权限，读完即释放（Arena 方案 §五）
                    let gotAccess = url.startAccessingSecurityScopedResource()
                    defer { if gotAccess { url.stopAccessingSecurityScopedResource() } }
                    guard let fileData = try? Data(contentsOf: url) else {
                        throw ImportService.ImportError.readFailed
                    }
                    data = fileData
                } else {
                    return
                }
                // 10s 自动超时：计时输 → cancel → shouldCancel 逐行真停（Arena R1 §2）；
                // 「已取消」与「解析超时」文案区分。
                let result = try await withThrowingTaskGroup(
                    of: ImportService.ImportPreview.self) { group -> ImportService.ImportPreview in
                        group.addTask {
                            try await ImportService.parseAndMark(
                                data: data, source: chosenSource, container: modelContainer,
                                shouldCancel: { Task.isCancelled })
                        }
                        group.addTask {
                            try await Task.sleep(nanoseconds: 10_000_000_000)
                            throw ImportService.ImportError.timeout
                        }
                        let first = try await group.next()!
                        group.cancelAll()
                        return first
                    }
                try Task.checkCancellation()
                await MainActor.run {
                    preview = result
                    // 会话记忆：本会话内删除/跳过过的行复跑同账单不再出现（Stage 41）
                    workingRows = ImportService.editableRows(from: result.summary).filter { row in
                        row.sourceIndex.map { !dismissedSourceIndices.contains($0) } ?? true
                    }
                    strongFlags = result.strongFlags
                    weakFlags = result.weakFlags
                    coverage = nil // 触发下方 onChange → 后台核对（毫秒级）
                    stage = .preview
                    if !result.summary.hasImportableRows {
                        errorText = "没有从账单解析出可核对的行，可以点下方「添加一笔」手动补上。"
                    }
                }
            } catch is CancellationError {
                await MainActor.run { if stage == .parsing { stage = preview == nil ? .idle : .preview } }
            } catch let billError as BillImporter.BillImportError {
                await MainActor.run {
                    errorText = billError.message
                    stage = .idle
                }
            } catch {
                await MainActor.run {
                    errorText = (error as? ImportService.ImportError)?.errorDescription
                        ?? "文件读取失败，请重新选择文件再试。"
                    stage = .idle
                }
            }
        }
    }

    // MARK: 覆盖核对结果区（Stage 41：预览即核对，官方账单是比对基准）

    private func previewSection(_ skipped: [BillImporter.SkippedRow]) -> some View {
        Section {
            VStack(alignment: .leading, spacing: DS.s2) {
                if let coverage {
                    // 核对摘要行：已覆盖 X / 疑似缺失 Y / 跳过 M（缺失计数土黄提示，数值本身已在文本里）
                    Text("已覆盖 \(coverage.coveredCount) 笔 · ").foregroundColor(.secondary)
                        + Text("疑似缺失 ").foregroundColor(.secondary)
                        + Text("\(coverage.missingCount)")
                            .foregroundColor(coverage.missingCount > 0 ? theme.palette.accentOchre : .primary)
                        + Text(" 笔 · ").foregroundColor(.secondary)
                        + Text("跳过 \(skipped.count) 行").foregroundColor(.secondary)
                } else {
                    summaryLine("核对中…（有效 \(workingRows.count) 笔 · 跳过 \(skipped.count) 行）")
                }
                summaryLine("支出 \(MoneyFormatter.string(cents: expenseCents)) · 收入 \(MoneyFormatter.string(cents: incomeCents))")
                if let rangeText {
                    summaryLine("时间范围 \(rangeText)")
                }
                if let coverage, coverage.ledgerOnlyCount > 0 {
                    // 方向二（拍板口径）：账本有、账单无 → 只给一行汇总，不逐笔打扰、不下钻、不删改。
                    // 口径（arena 复审采纳⑤）：明确「该平台支出」——不含转账/收入/不计收支。
                    Text("另有 \(coverage.ledgerOnlyCount) 笔该平台支出不在本账单内（现金、其他渠道消费属正常），未作改动。")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("import.coverage.ledgerOnly")
                }
            }
            .padding(.vertical, DS.s1)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("import.preview.summary")
            ForEach(candidateIndices, id: \.self) { index in
                previewRow(index: index, row: workingRows[index])
            }
            addButton
            if !coveredIndices.isEmpty {
                DisclosureGroup(isExpanded: $coveredExpanded) {
                    ForEach(coveredIndices, id: \.self) { index in
                        previewRow(index: index, row: workingRows[index])
                    }
                } label: {
                    Label("已覆盖 \(coveredIndices.count) 笔（自动跳过，不重复入账）", systemImage: "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("import.coverage.covered")
            }
            if !skipped.isEmpty {
                DisclosureGroup("跳过的 \(skipped.count) 行") {
                    ForEach(Array(skipped.enumerated()), id: \.offset) { _, skip in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("第 \(skip.physicalLine) 行")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(skip.reason)
                                .font(.footnote)
                        }
                    }
                }
                .font(.footnote)
            }
        } header: {
            Text("覆盖核对")
        }
        .themeListRow()
    }

    private func summaryLine(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .monospacedDigit()
    }

    /// 预览行：点按进入编辑 sheet；左滑删除（Stage 28）。重复徽标随编辑实时重算。
    private func previewRow(index: Int, row: ImportService.EditableRow) -> some View {
        let isStrong = strongFlags.indices.contains(index) && strongFlags[index]
        let isWeak = !isStrong && weakFlags.indices.contains(index) && weakFlags[index]
        let duplicateText = isWeak ? "疑似重复·将跳过" : "已存在·将跳过"
        // arena 复审采纳③：窗口命中（非精确分钟）的覆盖行没有强/弱徽标时，
        // 用「时间近似」标明它只是时间相近的另一笔——与「已存在」的置信度区分开。
        let isApproximate = !isStrong && !isWeak
            && coverage?.coveredMatchKinds[index] == .fieldWindow
        let category = row.resolvedCategory()
        return Button {
            editTarget = EditTarget(row: row, isNewRow: false)
        } label: {
            HStack(spacing: DS.s2) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.s1) {
                        Text(row.merchant ?? row.item ?? "（无说明）")
                            .font(.subheadline)
                            .lineLimit(1)
                        if row.isAdded {
                            Text("手动")
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(theme.palette.brand.opacity(0.14), in: Capsule())
                        }
                        if isApproximate {
                            Text("时间近似·将跳过")
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(theme.palette.accentOchre.opacity(0.16), in: Capsule())
                        }
                    }
                    HStack(spacing: DS.s1) {
                        Text(shortDate(row.date))
                        if let category {
                            Text(category)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(theme.palette.brand.opacity(0.12), in: Capsule())
                        }
                        if isStrong || isWeak {
                            Text(duplicateText)
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(theme.palette.accentRed.opacity(0.14), in: Capsule())
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Text(amountLabel(row))
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    // 行是 Button，不显式着色会继承全局 brand tint 变蓝（视觉审查发现）；
                    // 金额铁律：收入 = + 系统绿，支出/转账 = − 主色不着色
                    .foregroundStyle(row.kind == .income ? theme.palette.income : theme.palette.primaryText)
            }
        }
        .buttonStyle(.borderless)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                // 会话内记忆：复跑同账单时该行不再进候选（Stage 41）
                if let sourceIndex = row.sourceIndex {
                    dismissedSourceIndices.insert(sourceIndex)
                }
                workingRows.removeAll { $0.id == row.id }
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("import.row")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(shortDate(row.date))，\(a11yKind(row))，\(MoneyFormatter.digits(cents: row.amountCents))元\(category.map { "，\($0)" } ?? "")\(row.isAdded ? "，手动添加" : "")\(isStrong ? "，已存在将跳过" : isWeak ? "，疑似重复将跳过" : isApproximate ? "，时间近似匹配将跳过" : "")，点按编辑")
        .accessibilityHint("左滑可删除")
    }

    private var addButton: some View {
        Button {
            editTarget = EditTarget(row: ImportService.newEditableRow(source: source, date: Date()),
                                    isNewRow: true)
        } label: {
            Label("添加一笔（解析漏了？手动补上）", systemImage: "plus.circle")
                .font(.subheadline)
                .frame(maxWidth: .infinity)
        }
        // List 行内多按钮必须显式 buttonStyle（Stage 20 坑：默认样式整行接管点击）
        .buttonStyle(.borderless)
        .accessibilityIdentifier("import.add")
    }

    private func amountLabel(_ row: ImportService.EditableRow) -> String {
        switch row.kind {
        case .income: return "+" + MoneyFormatter.string(cents: row.amountCents)
        case .transfer: return MoneyFormatter.string(cents: row.amountCents)
        case .expense, .ignored: return "−" + MoneyFormatter.string(cents: row.amountCents)
        }
    }

    private func a11yKind(_ row: ImportService.EditableRow) -> String {
        switch row.kind {
        case .expense: return "支出"
        case .income: return "收入"
        case .transfer: return "转账"
        case .ignored: return "不计收支"
        }
    }

    private func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = BillImporter.fixedCalendar.timeZone
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }

    // MARK: 确认导入

    private var confirmButton: some View {
        Button {
            startImport()
        } label: {
            if stage == .importing {
                HStack(spacing: DS.s2) {
                    ProgressView()
                        .tint(.white)
                    Text("补录中…")
                }
                .frame(maxWidth: .infinity)
            } else {
                Label("补录 \(candidateCount) 笔", systemImage: "tray.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(ThemePrimaryButtonStyle())
        .disabled(candidateCount == 0 || stage == .importing || stage == .done)
        .accessibilityIdentifier("import.confirm")
        .accessibilityLabel("补录 \(candidateCount) 笔缺失账目")
        .padding(.vertical, DS.s2)
    }

    private func startImport() {
        // 只提交缺失候选：覆盖行不进提交集（核对的时间窗比 commit 的精确分钟去重宽，混入会重复落账）
        let rows = candidateIndices.map { workingRows[$0] }
        guard !rows.isEmpty else { return }
        stage = .importing
        let skippedCount = preview?.summary.skipped.count ?? 0
        let container = modelContext.container
        // C6（2026-12-11 交互审查）：完成态的「另有 N 笔」必须与预览页同口径——用同一份完整
        // 行集（workingRows 全量，而非只提交的候选）+ 同一份会话内删除记忆复算。旧实现拿候选
        // 子集复算，「账单侧」骤减 → 完成页数字从 2 跳到 290，同月同账单两个数互相矛盾。
        let allRows = workingRows
        let dismissed = dismissedSourceIndices
        Task.detached {
            do {
                let outcome = try await ImportService.commit(
                    rows: rows, skippedCount: skippedCount, container: container,
                    shouldCancel: { Task.isCancelled })
                // 补录后复算方向二汇总：账本有、账单无的支出笔数（一行汇总口径）
                let final = try? ImportService.reconcileFlagsAndCoverage(
                    rows: allRows, container: container, dismissedSourceIndices: dismissed)
                await MainActor.run {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    resultText = "已补录 \(outcome.imported) 笔"
                        + (outcome.duplicates > 0 ? "，跳过重复 \(outcome.duplicates) 笔" : "")
                        + (outcome.parseSkipped > 0 ? "；解析时另有 \(outcome.parseSkipped) 行未识别" : "")
                    resultLedgerOnly = final?.coverage.ledgerOnlyCount ?? 0
                    stage = .done
                    preview = nil
                    workingRows = []
                    strongFlags = []
                    weakFlags = []
                    coverage = nil
                }
            } catch is CancellationError {
                await MainActor.run { stage = .idle }
            } catch {
                await MainActor.run {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    errorText = (error as? ImportService.ImportError)?.errorDescription
                        ?? "导入没有保存成功，请重试。"
                    stage = .preview
                }
            }
        }
    }

    // MARK: UITest 注入（仅 DEBUG；绕过文件选择器、不绕过解析业务）

    private var fixtureName: String? {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-importFixture"),
              let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-importFixture"),
              ProcessInfo.processInfo.arguments.indices.contains(index + 1) else { return nil }
        return ProcessInfo.processInfo.arguments[index + 1]
        #else
        return nil
        #endif
    }

    /// UITest：注入 fixture 作为「已选文件」（仅绕过系统文件选择器；解析仍由点「解析」触发，
    /// 交互覆盖：选来源 → 点解析 → 预览 → 确认，Arena R1 §10）。xlsx 优先（微信官方导出格式）。
    private func loadFixtureIfRequested() {
        guard let name = fixtureName, fileName == nil else { return }
        let ext = Bundle.main.url(forResource: name, withExtension: "xlsx") != nil ? "xlsx" : "csv"
        fileName = "\(name).\(ext)"
    }
}
