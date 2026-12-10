import Foundation
import AppIntents
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import LedgerCore

/// Stage 13（Flow B/C/D，discovery §4）：
/// 快捷指令「记一笔」接收共享表单/自动化/「截屏」动作传入的截图 → 写入收件箱 → 前台打开 App → 确认页。
/// [Needs Device Test] 共享表单传图与自动化链路需真机验证；Flow A（App 内选择器）始终保底。
struct RecordScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "记一笔（识别截图）"
    static var description = IntentDescription("把支付成功页截图交给记账，自动识别金额与商户，一次确认完成记账。")
    static var openAppWhenRun = true

    // [Engineering Decision] 两个声明缺一不可（依据 iPhoneOS SDK AppIntents.swiftinterface
    // 与 developer.apple.com/documentation/appintents/inputconnectionbehavior）：
    // ① supportedContentTypes: [.image]——IntentFile 参数默认是 [UTType.item]（任意文件），
    //    快捷指令编辑器会只提供文件选择器，图像类型的变量（「截屏」输出）因类型不符无法接入；
    // ② inputConnectionBehavior: .connectToPreviousIntentResult——"permits the parameter to
    //    accept the output"：动作紧跟「截屏」时参数自动接住其输出（.default 交给系统判定，实测不连）。
    @Parameter(
        title: "截图",
        description: "支付成功页截图，可来自上一步动作、共享表单或文件",
        supportedContentTypes: [.image],
        inputConnectionBehavior: .connectToPreviousIntentResult)
    var image: IntentFile

    @MainActor
    func perform() async throws -> some IntentResult {
        try InboxStore.shared.enqueue(data: image.data)
        return .result()
    }
}

struct LedgerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordScreenshotIntent(),
            phrases: [
                "用\(.applicationName)记一笔",
                "用\(.applicationName)截图记账",
            ],
            shortTitle: "记一笔",
            systemImageName: "doc.text.viewfinder")
    }
}

// MARK: - Flow E：免打开 App 横幅确认（用户 2026-09-21 提出，参照钱迹式交互）
//
// 屏幕顶端的确认卡由系统快捷指令的「从列表中选取」渲染（可盖在前台 App 上方）。
// 配套的快捷指令模板（横幅记账.shortcut）100% 由原生动作组成；本 App 只提供两个
// 「单参数自动接线」的意图，用户在手机上按模板注释位插入即可，无需手动连任何变量：
//   ① 识别截图：接住上一步的截屏 → 返回 JSON 文本 → 模板用「从输入获取词典 + 获取词典值」拆字段；
//   ② 确认落账：接住模板拼好的账目文本（逐行：金额/分类/商户/备注/类型/平台）→ 后台落账。

/// Flow E 步骤②：后台识别截图，返回账目 JSON；不打开 App。
struct ParseScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource = "识别截图（免打开 App）"
    static var description = IntentDescription("识别支付成功页的金额、商户、分类，交给快捷指令做横幅确认。")
    static var openAppWhenRun = false

    @Parameter(title: "截图", description: "支付成功页截图，可来自上一步动作、共享表单或文件",
               supportedContentTypes: [.image],
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var image: IntentFile

    /// 词典模板拆字段用的键，与模板逐字对应（勿改中文键名）。
    struct Payload: Codable {
        var amount: String
        var category: String
        var merchant: String
        var note: String
        var type: String
        var platform: String
        var dateInterval: Double?

        /// JSON 编码键必须是中文：「横幅记账」模板按 金额/分类/商户/备注/类型/平台
        /// 「获取词典值」，英文属性名会让横幅永远取到空值（2026-09-22 真机定位）。
        enum CodingKeys: String, CodingKey {
            case amount = "金额"
            case category = "分类"
            case merchant = "商户"
            case note = "备注"
            case type = "类型"
            case platform = "平台"
            case dateInterval = "时间戳"
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let data = image.data
        // Vision 不占主线程（与收件箱消费同写法）。
        let result = try await Task.detached(priority: .userInitiated) {
            try PaymentPipeline.process(data: data)
        }.value
        // 状态拦截（PRD §9-3：失败/处理中页不得落账）。
        switch result.status {
        case .failed: throw ShortcutFlowError.paymentFailed
        case .processing: throw ShortcutFlowError.paymentProcessing
        default: break
        }
        let cents = result.amountCents ?? 0
        let payload = Payload(
            amount: MoneyFormatter.string(cents: cents),
            category: result.suggestedCategory,
            merchant: result.merchant ?? "",
            note: "",
            type: result.suggestedType == .income ? "收入" : "支出",
            platform: result.platform.rawValue,
            dateInterval: Date().timeIntervalSince1970)
        let json = try JSONEncoder().encode(payload)
        return .result(value: String(decoding: json, as: UTF8.self))
    }
}

/// Flow E 步骤④：横幅确认后后台落账。与确认页同一条存储路径（查重 + 商户学习）。
struct CommitEntryIntent: AppIntent {
    static var title: LocalizedStringResource = "确认落账（免打开 App）"
    static var description = IntentDescription("把横幅确认过的金额写入账本：自动查重，并学习商户的常用分类。")
    static var openAppWhenRun = false

    /// 模板「文本」动作拼好的账目（每行：金额/分类/商户/备注/类型/平台），自动接住上一步输出。
    @Parameter(title: "账目数据",
               description: "来自「识别截图」模板的文本，勿手动输入",
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var payload: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let fields = try Self.parsePayload(payload)
        let container: ModelContainer
        do { container = try LedgerStore.makeContainer() } catch {
            throw ShortcutFlowError.storeUnavailable
        }
        let context = ModelContext(container)
        let message = try Self.commit(
            amountText: fields.amount, categoryName: fields.category,
            merchant: fields.merchant, note: fields.note, date: fields.date,
            typeText: fields.type, platformRaw: fields.platform, context: context)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }

    struct Fields {
        var amount: String
        var category: String
        var merchant: String
        var note: String
        var type: String
        var platform: String
        var date: Date
    }

    /// 行式账目解析（从末行反推，备注可含换行）。供 perform 与单元测试共用。
    static func parsePayload(_ payload: String) throws -> Fields {
        let lines = payload.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 6 else { throw ShortcutFlowError.invalidPayload }
        let platform = lines[lines.count - 1]
        let type = lines[lines.count - 2]
        let note = lines[3..<(lines.count - 2)].joined(separator: "\n")
        return Fields(amount: lines[0], category: lines[1], merchant: lines[2],
                      note: note, type: type, platform: platform, date: Date())
    }

    /// 便利入口：payload 文本 → 解析 → 落账。
    @discardableResult
    static func commit(payload: String, context: ModelContext) throws -> String {
        let f = try parsePayload(payload)
        return try commit(amountText: f.amount, categoryName: f.category,
                          merchant: f.merchant, note: f.note, date: f.date,
                          typeText: f.type, platformRaw: f.platform, context: context)
    }

    /// 落账核心（可注入 context 供单元测试）。返回给用户的横幅文案，一律用户可读中文。
    @discardableResult
    static func commit(amountText: String, categoryName: String, merchant: String,
                       note: String, date: Date, typeText: String, platformRaw: String,
                       context: ModelContext) throws -> String {
        guard let cents = MoneyParser.parse(amountText), cents > 0 else {
            throw ShortcutFlowError.invalidAmount
        }
        let type: TxnType = typeText.contains("收") ? .income : .expense
        let platform = PayPlatform(rawValue: platformRaw.trimmingCharacters(in: .whitespaces)) ?? .unknown
        let merchantFinal = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let categoryFinal = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Dedupe.merchantKey(merchantFinal.isEmpty ? nil : merchantFinal)
        let fingerprint = Dedupe.fingerprint(platform: platform,
                                             amountCents: cents,
                                             merchantKey: key,
                                             date: date)
        if let existing = LedgerStore.findDuplicate(fingerprint: fingerprint,
                                                    contentHash: nil,
                                                    context: context) {
            let when = DateFormatter.localizedString(from: existing.transactionDate,
                                                     dateStyle: .short, timeStyle: .short)
            return "这笔可能已经记过（\(when) \(MoneyFormatter.string(cents: existing.amountCents))），未重复落账。"
        }
        context.insert(Transaction(
            type: type,
            amountCents: cents,
            categoryName: categoryFinal.isEmpty ? nil : categoryFinal,
            merchant: merchantFinal.isEmpty ? nil : merchantFinal,
            note: note.isEmpty ? nil : note,
            transactionDate: date,
            source: .shortcut,
            platform: platform,
            fingerprint: fingerprint,
            accountName: SystemAccounts.name(for: platform)))
        if !merchantFinal.isEmpty, !categoryFinal.isEmpty {
            LedgerStore.learnMerchantRule(merchant: merchantFinal,
                                          category: categoryFinal,
                                          context: context)
        }
        try context.save()
        // 意图可能在 App 未打开 UI 时执行（后台落账）：这里直刷小组件快照，
        // 不依赖退后台兜底（后台执行可能没有 scenePhase 变化）。
        // commit 的调用方都在主线程（perform @MainActor / 测试），assumeIsolated 安全。
        MainActor.assumeIsolated {
            WidgetSnapshotWriter.refresh(context: context)
        }
        let sign = type == .income ? "+" : "−"
        return "✅ 已记账 \(sign)\(MoneyFormatter.string(cents: cents))"
             + (categoryFinal.isEmpty ? "" : " · \(categoryFinal)")
    }
}

/// Flow E 的用户可读错误（铁律：不把 NSError 原文抛给用户）。
enum ShortcutFlowError: LocalizedError {
    case paymentFailed
    case paymentProcessing
    case invalidAmount
    case invalidPayload
    case storeUnavailable

    var errorDescription: String? {
        switch self {
        case .paymentFailed: return "这是支付失败页面，已拦截，未记账。"
        case .paymentProcessing: return "这笔支付还在处理中，等最终结果页出来再记。"
        case .invalidAmount: return "金额无效或没识别到，请在横幅里点金额改一下再提交。"
        case .invalidPayload: return "账目数据不完整，请按模板把「确认落账」接在「文本」动作之后。"
        case .storeUnavailable: return "账本暂时打不开，请稍后再试。"
        }
    }
}

/// 截图收件箱：App Intent 与 UI 之间的唯一交接点。
/// 约束：图片只落临时目录、被确认页消费后立即删除（隐私原则，discovery §11）。
final class InboxStore {
    static let shared = InboxStore()

    /// enqueue 后在进程内广播。快捷指令热启动时 App 常驻后台、界面早已挂载，
    /// 若只在 onAppear 检查收件箱，意图写入永远无人消费（2026-09-21 真机反馈）。
    static let didEnqueueNotification = Notification.Name("ledger.inbox.didEnqueue")

    private var inboxURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("inbox", isDirectory: true)
    }

    func enqueue(data: Data) throws {
        try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        let url = inboxURL.appendingPathComponent(UUID().uuidString + ".png")
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        NotificationCenter.default.post(name: Self.didEnqueueNotification, object: nil)
    }

    func pending() -> Data? {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: inboxURL, includingPropertiesForKeys: nil),
              let first = files.first else { return nil }
        let data = try? Data(contentsOf: first)
        clear()
        return data
    }

    func clear() {
        try? FileManager.default.removeItem(at: inboxURL)
    }
}

/// Vision + Parser 的统一入口（收件箱与 App 内选择器共用）。
enum PaymentPipeline {
    static func process(data: Data) throws -> PaymentResult {
        let blocks = try VisionService.recognize(paymentScreenshotData: data)
        return PaymentParser.parse(blocks: blocks)
    }
}

/// 快捷指令安装指引（Flow B/C 需要一次性配置）。
struct ShortcutGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.s5) {
                VStack(alignment: .leading, spacing: DS.s1) {
                    Label("两条路线，都只需装配一次", systemImage: "signpost.right.fill")
                        .font(.headline)
                    Text("先配「快速版」（步骤 5）：截屏 → 自动跳进本 App 识别 → 一屏确认，两个动作就能日常使用。想要「全程不离开微信/支付宝」，再装配「横幅版」（步骤 4）。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                step(number: "1",
                     title: "打开「快捷指令」App",
                     text: "新建一个快捷指令，添加动作「记一笔（识别截图）」——在动作列表搜索本 App 名称即可找到。")
                step(number: "2",
                     title: "开启「接收共享表单中的图片」",
                     text: "在快捷指令的详细信息里，打开「接收 屏幕快照 和 图片」开关。")
                step(number: "3",
                     title: "从截图分享",
                     text: "以后付款截图后，点左下角预览 → 分享 → 「记一笔」，App 会自动识别并弹出确认。")
                step(number: "4",
                     title: "进阶：横幅确认（不打开 App，全程留在付款页）",
                     text: "用 Mac 生成的模板文件「横幅记账.shortcut」（隔空投送到手机 → 点开 → 添加快捷指令），装配只需两步：① 点模板里的「① 在这行下面添加」注释，在动作库搜索并添加「识别截图（免打开 App）」——它会自动接住上一步的截屏；② 点「② 在这行下面添加」注释，添加「确认落账（免打开 App）」——它会自动接住模板拼好的账目文本。然后把指令指给 设置 → 辅助功能 → 触控 → 轻点背面。以后付款成功页轻点两下：屏幕顶端弹出确认卡，金额/商户/分类/备注四行「点任意一行即可修改」，下方分隔线后是按钮区——「点 ✅确认提交（直接落账）」后台写入账本，「点 ❌取消提交（不记账）」放弃，全程不离开微信/支付宝。没有模板文件时也可手动装配：截屏 → 识别截图 → 从输入获取词典 → 6 组「获取词典值 + 设置变量」（金额/分类/商户/备注/类型/平台）→ 重复 20 次{从列表中选取 7 行 → 条件分支（跳出循环/停止/逐项要求输入+设置变量）}→ 文本（6 行账目）→ 确认落账。")
                step(number: "5",
                     title: "快速版：截屏 → 跳进 App 自动识别（推荐先配这条）",
                     text: "付款页在前台时轻点背面：自动截图 → 跳进本 App → 识别好的确认页直接弹出（金额/商户/分类/日期都可改）→ 点「确认记账」完成。装配：新建快捷指令，依次添加「截屏」「记一笔（识别截图）」两个动作——「截图」参数会自动接住上一步的截屏（若显示未连接：长按「截图」一行 → 「选择变量」→「截屏 的结果」）。然后把这条快捷指令指给 设置 → 辅助功能 → 触控 → 轻点背面（轻点两下或三下），或 iPhone 16 系列的「动作按钮」；也可以先把快捷指令命名为「截图记账」，之后对 Siri 说「截图记账」触发。注意：指给触发器的是这条快捷指令，不要单独触发「记一笔」——它没有截图来源，会弹文件选择器。")
                step(number: "6",
                     title: "进阶：截屏自动化（备选）",
                     text: "在「自动化」里新建「截屏时」，关闭「运行前询问」；动作依次为「获取最新截屏」→「从图像获取文本」，仅当文本包含「支付成功」或「付款成功」时才运行「记一笔」，并把它的「截图」参数改为「截屏 的结果」（若参数里显示的是文本变量，务必改选截屏的结果），普通截图不受打扰（首次运行需允许快捷指令访问照片）。若想顺手删除截图，可在最后加「删除照片」——但 iOS 规定每次删除都会弹一次系统确认，无法完全免操作。")
                Text("以上能力依赖系统快捷指令，个别步骤可能随 iOS 版本变化，若某一步找不到请以快捷指令 App 实际界面为准。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(DS.s5)
        }
        .navigationTitle("快捷指令设置")
        .navigationBarTitleDisplayMode(.inline)
        .background { ThemePageBackground() }
    }

    private func step(number: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: DS.s3) {
            Text(number)
                .font(.callout.weight(.semibold))
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.12), in: Circle())
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: DS.s1) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
