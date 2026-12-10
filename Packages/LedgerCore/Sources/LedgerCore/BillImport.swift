import Foundation
import CoreFoundation

/// 账单导入（T7 竞品图「微信、支付宝、钱迹、iCost 等账单都能导入」）。
///
/// 纯 Foundation/CoreFoundation，不依赖 SwiftUI/SwiftData。链路：
/// 文件魔数分流（xlsx zip / CSV 文本）→ CSV：编码解码（UTF-8 优先，GB18030 兜底）→ CSV 状态机；
/// xlsx：XlsxReader 解包+串行日期转换 → 得到统一记录
/// → 表头定位/别名映射 → 按来源逐行解析（状态过滤/金额/日期）→ ImportedBillRow + 跳过原因 + 汇总。
/// 落库（Transaction 映射、查重、批量保存）在 App 层 ImportService 完成。
///
/// 隐私铁律：本模块不打印日志；错误只带行号与中文原因，不带账单内容。
public enum BillImporter {

    // MARK: 来源

    public enum BillSource: String, CaseIterable, Sendable, Identifiable {
        case wechat
        case alipay
        case qianji
        case icost

        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .wechat: return "微信支付"
            case .alipay: return "支付宝"
            case .qianji: return "钱迹"
            case .icost: return "iCost"
            }
        }
        /// 「账单版本」行展示的策略文案（竞品语义：版本可选，我们按来源固定策略）。
        public var versionLabel: String {
            switch self {
            case .wechat: return "官方导出 xlsx / CSV（UTF-8 / GB18030）"
            case .alipay: return "自动识别新旧版（UTF-8 / GB18030）"
            case .qianji: return "标准模板 CSV"
            case .icost: return "通用导出 CSV"
            }
        }
    }

    // MARK: 行类型

    /// 账单行的收支语义。ignored = 来源明确标「不计收支」的行（落库带 excludeFromStats）。
    public enum ImportedKind: String, Equatable, Sendable {
        case expense
        case income
        case transfer
        case ignored
    }

    public struct ImportedBillRow: Equatable, Sendable, Identifiable {
        public let id: Int                      // rows 数组下标（预览列表用）
        public let kind: ImportedKind
        public let amountCents: Int64           // 恒为正，方向由 kind 表达
        public let date: Date
        public let sourceCategoryName: String?  // 来源账单里的分类原文（映射前的）
        public let merchant: String?            // 交易对方 / 商家
        public let item: String?                // 商品 / 说明
        public let accountName: String?
        public let toAccountName: String?
        public let note: String?
        public let source: BillSource
        public let physicalLine: Int
    }

    public struct SkippedRow: Equatable, Sendable {
        public let physicalLine: Int
        public let reason: String               // 中文，可直接展示
    }

    public struct BillImportSummary: Equatable, Sendable {
        public let rows: [ImportedBillRow]
        public let skipped: [SkippedRow]
        /// CSV 数据记录数（表头之后、含被跳过的；不含表头前的说明文字与空行）。
        public let dataRecordCount: Int
        public let expenseCents: Int64          // 仅 expense（不含转账/不计收支）
        public let incomeCents: Int64           // 仅 income
        public let earliestDate: Date?
        public let latestDate: Date?
        public var hasImportableRows: Bool { !rows.isEmpty }
    }

    // MARK: 错误

    public enum BillImportError: Error, Equatable {
        case tooLarge(maxBytes: Int)
        case tooManyRows(maxRows: Int)
        case undecodable
        case malformedCSV(line: Int)
        case headerNotFound(source: BillSource)
        case missingColumns(source: BillSource, columns: [String])
        case ambiguousColumns(source: BillSource, column: String)
        case encryptedWorkbook
        case corruptedArchive
        case cancelled

        /// 用户可读中文；不透出 NSError 原文与账单内容。
        public var message: String {
            switch self {
            case .tooLarge(let maxBytes):
                return "文件过大（上限 \(maxBytes / 1_048_576) MB），请拆分后重试。"
            case .tooManyRows(let maxRows):
                return "账单行数超过上限（\(maxRows) 行），请拆分后重试。"
            case .undecodable:
                return "无法识别文件编码，请导出为 UTF-8 或 GB18030 格式的 CSV 后重试。"
            case .malformedCSV(let line):
                return "第 \(line) 行 CSV 格式有误（如引号未闭合），无法继续解析。"
            case .headerNotFound(let source):
                return "未找到可识别的\(source.displayName)账单表头，请确认导入来源与文件一致；若文件经过手动编辑，请使用官方导出的原始文件重试。"
            case .missingColumns(let source, let columns):
                return "这份文件缺少\(source.displayName)账单必需的列：\(columns.joined(separator: "、"))。请检查导入来源是否选对。"
            case .ambiguousColumns(let source, let column):
                return "「\(column)」列在文件里出现了多个可能的匹配，无法确定，请检查文件。"
            case .encryptedWorkbook:
                return "这份账单带密码保护（加密格式），无法读取。请在微信里重新导出一份账单文件后再试。"
            case .corruptedArchive:
                return "Excel 账单文件已损坏或不是微信/支付宝官方导出格式，请重新导出后再试。"
            case .cancelled:
                return "解析已取消。"
            }
        }
    }

    // MARK: 限制（App 层可用默认值；测试可调小）

    public struct Limits: Sendable {
        public let maxBytes: Int
        public let maxRows: Int
        public init(maxBytes: Int = 10 * 1_048_576, maxRows: Int = 20_000) {
            self.maxBytes = maxBytes
            self.maxRows = maxRows
        }
    }

    // MARK: 解码

    /// UTF-8 严格解码（剥 BOM）；失败转 GB18030（支付宝旧版导出为 GBK 系编码）；
    /// 两者皆失败报中文错误。
    public static func decode(_ data: Data) throws -> String {
        var payload = data
        if payload.starts(with: [0xEF, 0xBB, 0xBF]) {
            payload = payload.dropFirst(3)
        }
        if let text = String(data: payload, encoding: .utf8), text.isValidUTF8Strict {
            return text
        }
        let nsEncoding = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let encoding = String.Encoding(rawValue: nsEncoding)
        if let text = String(data: payload, encoding: encoding) {
            return text
        }
        throw BillImportError.undecodable
    }

    // MARK: 统一入口

    /// 解析账单文件。按魔数自动分流：xlsx（zip 容器）→ XlsxReader 网格；
    /// 其余按 CSV 文本（UTF-8 优先，GB18030 兜底）。表头定位/逐行解析两路共用。
    /// `shouldCancel` 由调用方注入（如 Task.isCancelled），逐行检查实现真取消。
    public static func parse(data: Data,
                             source: BillSource,
                             limits: Limits = Limits(),
                             calendar: Calendar = fixedCalendar,
                             shouldCancel: (() -> Bool)? = nil) throws -> BillImportSummary {
        guard data.count <= limits.maxBytes else { throw BillImportError.tooLarge(maxBytes: limits.maxBytes) }
        let records: [CSVParser.CSVRecord]
        if XlsxReader.looksLikeEncryptedCompoundFile(data) {
            throw BillImportError.encryptedWorkbook
        }
        if XlsxReader.looksLikeZip(data) {
            let grid = try readXlsxGrid(from: data)
            records = grid.enumerated().map { offset, row in
                // physicalLine = Excel 行号（与用户在 Excel/WPS 里看到的行号一致，报错可对照）
                CSVParser.CSVRecord(index: offset, fields: row.cells, physicalLine: row.number)
            }
        } else {
            records = try CSVParser.parse(try decode(data))
        }
        let mapped = try BillHeader.map(records: records, source: source)

        var rows: [ImportedBillRow] = []
        var skipped: [SkippedRow] = []
        var dataRecordCount = 0
        var expenseCents: Int64 = 0
        var incomeCents: Int64 = 0
        var earliest: Date?
        var latest: Date?

        for record in records where record.index > mapped.headerIndex {
            if shouldCancel?() == true { throw BillImportError.cancelled }
            guard !record.fields.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) else { continue }
            dataRecordCount += 1
            if rows.count >= limits.maxRows { throw BillImportError.tooManyRows(maxRows: limits.maxRows) }
            do {
                let parsed = try makeRow(record: record, mapped: mapped, source: source, calendar: calendar)
                let row = ImportedBillRow(id: rows.count, kind: parsed.kind, amountCents: parsed.amountCents,
                                          date: parsed.date, sourceCategoryName: parsed.sourceCategoryName,
                                          merchant: parsed.merchant, item: parsed.item, accountName: parsed.accountName,
                                          toAccountName: parsed.toAccountName, note: parsed.note,
                                          source: parsed.source, physicalLine: parsed.physicalLine)
                // 汇总先于入列：合计溢出的行按跳过处理，不进预览（避免 rows/skipped 自相矛盾）
                switch row.kind {
                case .expense:
                    expenseCents = try checkedAdd(expenseCents, row.amountCents)
                case .income:
                    incomeCents = try checkedAdd(incomeCents, row.amountCents)
                case .transfer, .ignored:
                    break // 转账/不计收支不进收支合计
                }
                earliest = min(earliest ?? row.date, row.date)
                latest = max(latest ?? row.date, row.date)
                rows.append(row)
            } catch let skip as RowSkip {
                skipped.append(SkippedRow(physicalLine: record.physicalLine, reason: skip.reason))
            }
        }
        return BillImportSummary(rows: rows, skipped: skipped, dataRecordCount: dataRecordCount,
                                 expenseCents: expenseCents, incomeCents: incomeCents,
                                 earliestDate: earliest, latestDate: latest)
    }

    /// xlsx 读取，错误统一映射为账单导入中文错误（带密码加密单独提示）。
    private static func readXlsxGrid(from data: Data) throws -> [XlsxReader.SheetRow] {
        do {
            return try XlsxReader.readGrid(from: data)
        } catch let error as XlsxReader.XlsxError {
            switch error {
            case .encryptedWorkbook:
                throw BillImportError.encryptedWorkbook
            case .notZipArchive, .corruptedArchive, .entryTooLarge:
                throw BillImportError.corruptedArchive
            }
        }
    }

    /// 汇总溢出安全：Int64 分累加（单笔已在金额解析限幅），溢出按行报错不崩溃。
    static func checkedAdd(_ a: Int64, _ b: Int64) throws -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        guard !overflow else { throw RowSkip(reason: "金额合计超出可记录范围") }
        return sum
    }

    /// 单行解析；可跳过（RowSkip）与致命（BillImportError）分开。
    struct RowSkip: Error {
        let reason: String
    }

    /// 日期/金额解析固定上下文：中国区账单固定东八区 + 公历 + zh_CN 数字节
    /// （Arena 方案 §四.D：不能把设备地区差异当作账单日期变化）。
    public static var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return cal
    }

    static let rowDateFormats = ["yyyy-MM-dd HH:mm:ss", "yyyy/MM/dd HH:mm:ss"]

    static func makeRow(record: CSVParser.CSVRecord,
                        mapped: BillHeader.MappedColumns,
                        source: BillSource,
                        calendar: Calendar) throws -> ImportedBillRow {
        func field(_ semantic: BillHeader.Semantic) -> String? {
            // 数据行列数可能少于表头（真实坏行），越界按缺失处理不崩溃
            guard let col = mapped.index(for: semantic), record.fields.indices.contains(col) else { return nil }
            return record.fields[col].trimmingCharacters(in: .whitespaces)
        }
        func requiredField(_ semantic: BillHeader.Semantic) throws -> String {
            let value = field(semantic) ?? ""
            if value.isEmpty {
                throw RowSkip(reason: "缺少「\(semantic.rawValue)」内容")
            }
            return value
        }

        // 时间（必填）
        let timeText = try requiredField(.time)
        guard let date = parseRowDate(timeText, calendar: calendar) else {
            throw RowSkip(reason: "时间「无法识别」：仅支持 yyyy-MM-dd 或 yyyy/MM/dd 开头的时分秒格式")
        }

        // 金额（必填，恒为正；微信部分退款行按净额改写）
        let amountText = try requiredField(.amount)
        guard var cents = parseRowAmount(amountText) else {
            throw RowSkip(reason: "金额无法解析（仅支持最多两位小数的人民币金额）")
        }
        guard cents > 0 else {
            throw RowSkip(reason: "金额为 0 或为负，跳过")
        }

        let note = field(.note)
        let account = field(.account)
        let toAccount = field(.toAccount)
        let category = field(.category)
        let merchant = field(.merchant) ?? field(.counterparty)
        let item = field(.item)

        let kind: ImportedKind
        switch source {
        case .wechat:
            // 收/支 ∈ 收入/支出/不计收支（「/」等中性行保守跳过）；
            // 状态白名单 [支付成功/已转账] 全额入账；[已退款（¥x）] 按净额入账（金额−退款额）；
            // [已全额退款] 与退款后净额 ≤0 跳过（防重复计）；其余状态（已存入零钱等）保守跳过。
            let incomeExpense = try requiredField(.incomeExpense)
            let status = field(.status) ?? ""
            switch incomeExpense {
            case "支出": kind = .expense
            case "收入": kind = .income
            case "不计收支": kind = .ignored
            default: throw RowSkip(reason: "收/支「无法识别」（「/」中性行跳过）")
            }
            switch status {
            case "支付成功", "已转账":
                break // 全额入账
            case "已全额退款":
                throw RowSkip(reason: "已全额退款，净额为零，跳过")
            default:
                if status.hasPrefix("已退款") {
                    guard let refund = Self.refundAmountCents(in: status) else {
                        throw RowSkip(reason: "退款金额无法识别，保守跳过")
                    }
                    let (net, underflow) = cents.subtractingReportingOverflow(refund)
                    guard !underflow, net > 0 else {
                        throw RowSkip(reason: "退款后净额为零或为负，跳过（不重复计）")
                    }
                    cents = net
                } else {
                    throw RowSkip(reason: status.isEmpty ? "缺少交易状态，保守跳过" : "状态「非支付成功/已转账」，保守跳过")
                }
            }
        case .alipay:
            // 新旧表头统一映射；收/支为空（转账等）保守跳过；状态白名单 [交易成功]，退款成功跳过防双重计算。
            let incomeExpense = try requiredField(.incomeExpense)
            let status = field(.status) ?? ""
            guard status == "交易成功" else {
                throw RowSkip(reason: status.isEmpty ? "缺少交易状态，保守跳过" : "状态「非交易成功」跳过（退款不重复计）")
            }
            switch incomeExpense {
            case "支出": kind = .expense
            case "收入": kind = .income
            case "不计收支": kind = .ignored
            default: throw RowSkip(reason: "收/支为空或无法识别（可能是转账），保守跳过")
            }
        case .qianji:
            let typeName = try requiredField(.type)
            let currency = field(.currency) ?? ""
            if !currency.isEmpty, !isSupportedCNY(currency) {
                throw RowSkip(reason: "币种「非人民币」，暂不支持")
            }
            switch typeName {
            case "支出": kind = .expense
            case "收入": kind = .income
            case "转账": kind = .transfer
            default: throw RowSkip(reason: "类型「无法识别」")
            }
            guard kind != .transfer || !(toAccount ?? "").isEmpty else {
                throw RowSkip(reason: "转账缺少账户2")
            }
        case .icost:
            // type 优先于金额符号；type 缺失时不猜（无符号正数不默认收入）。
            let typeName = try requiredField(.type)
            let currency = field(.currency) ?? ""
            if !currency.isEmpty, !isSupportedCNY(currency) {
                throw RowSkip(reason: "币种「非人民币」，暂不支持")
            }
            let normalized = typeName.lowercased()
            switch normalized {
            case "expense", "支出": kind = .expense
            case "income", "收入": kind = .income
            default: throw RowSkip(reason: "类型「无法识别」")
            }
        }

        return ImportedBillRow(id: 0, kind: kind, amountCents: cents, date: date,
                               sourceCategoryName: category, merchant: merchant, item: item,
                               accountName: account, toAccountName: toAccount, note: note,
                               source: source, physicalLine: record.physicalLine)
    }

    /// 「已退款（¥0.58）」「已退款(0.58元)」「已退款 ¥0.58」→ 退款额（分）。
    /// 去掉括号/空白后走 parseRowAmount（复用货币符号/千分位/两位小数校验）。
    /// 解析失败返回 nil（调用方保守跳过，绝不猜一个退款额）。
    static func refundAmountCents(in status: String) -> Int64? {
        guard let range = status.range(of: "已退款") else { return nil }
        var rest = String(status[range.upperBound...])
        for symbol in ["（", "）", "(", ")", " "] {
            rest = rest.replacingOccurrences(of: symbol, with: "")
        }
        return rest.isEmpty ? nil : parseRowAmount(rest)
    }

    /// 支持的「人民币」表述（含空 = 来源无币种列，默认人民币）。
    static func isSupportedCNY(_ currency: String) -> Bool {
        let normalized = currency.trimmingCharacters(in: .whitespaces).lowercased()
        return normalized.isEmpty || ["cny", "rmb", "人民币", "￥", "¥", "元"].contains(normalized)
    }

    // MARK: 来源自动识别（仅作建议，用户可手改）

    /// 文本特征识别（微信/支付宝有标志性说明文字；识别不确定返回 nil，不强选）。
    public static func suggestSource(in text: String) -> BillSource? {
        let head = String(text.prefix(2000))
        if head.contains("微信支付账单明细") || head.contains("微信支付交易明细") { return .wechat }
        if head.contains("支付宝") && (head.contains("交易记录") || head.contains("交易流水明细")) { return .alipay }
        // 无标志文字时尝试表头特征（取前几行当表头候选）
        let records = (try? CSVParser.parse(head)) ?? []
        for record in records.prefix(5) {
            if let source = suggestSource(inHeaderFields: record.fields) {
                return source
            }
        }
        return nil
    }

    /// 表头特征识别：钱迹有「账户1」列；iCost 常见英文表头；微信/支付宝按列名特征。
    public static func suggestSource(inHeaderFields fields: [String]) -> BillSource? {
        let normalized = fields.map { BillHeader.normalize($0) }
        func has(_ alias: String) -> Bool { normalized.contains(alias) }
        if has("账户1") && has("类型") { return .qianji }
        if has("timestamp") || (has("type") && (has("category") || has("类目"))) { return .icost }
        if has("交易时间") && has("当前状态") { return .wechat }
        if has("交易创建时间") || (has("交易时间") && has("交易状态")) { return .alipay }
        return nil
    }

    static func parseRowDate(_ text: String, calendar: Calendar) -> Date? {
        for format in rowDateFormats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.timeZone = calendar.timeZone
            formatter.calendar = calendar
            formatter.dateFormat = format
            formatter.isLenient = false // 拒绝宽松归一化（13 月/40 日等必须 nil）
            if let date = formatter.date(from: text),
               formatter.string(from: date) == text { // 回写比对：数字字段天然接受未补零（9 月），比对拒绝
                return date
            }
        }
        return nil
    }

    /// 金额固定解析（不经设备地区敏感的 MoneyFormatter 分隔符）：
    /// 去 ¥￥/人民币 前缀、千分位逗号后，仅接受 `123` / `123.4` / `123.45`，整数分换算（无 Double）。
    static func parseRowAmount(_ raw: String) -> Int64? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        for symbol in ["¥", "￥", "人民币", "元"] where s.hasPrefix(symbol) {
            s.removeFirst(symbol.count)
        }
        for symbol in ["¥", "￥", "元"] where s.hasSuffix(symbol) {
            s.removeLast(symbol.count)
        }
        s = s.trimmingCharacters(in: .whitespaces)
        if s.contains(",") {
            // 千分位校验（Arena R1 §6）：逗号必须处于「数字后 + 恰 3 位数字组」，
            // 1,2,3 这类无效逗号不再静默删除（否则会误读成 123 元）
            let chars = Array(s)
            for (i, c) in chars.enumerated() where c == "," {
                let prevIsDigit = i > 0 && chars[i - 1].isNumber
                let next3 = Array(chars[(i + 1)...].prefix(3))
                let after = i + 4 < chars.count ? chars[i + 4] : nil
                let valid = prevIsDigit
                    && next3.count == 3 && next3.allSatisfy({ $0.isNumber })
                    && (after == nil || !after!.isNumber) // 后面可以是逗号（连续分组）或小数点
                guard valid else { return nil }
            }
            s = s.replacingOccurrences(of: ",", with: "")
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count) else { return nil }
        guard let yuan = Int64(parts[0]), yuan >= 0 else { return nil }
        // 溢出安全（不可崩溃）：元×100 与加分项都走 reportingOverflow
        let (scaled, mulOverflow) = yuan.multipliedReportingOverflow(by: 100)
        guard !mulOverflow else { return nil }
        var cents = scaled
        if parts.count == 2 {
            let frac = parts[1]
            guard (0...2).contains(frac.count), frac.allSatisfy({ $0.isASCII && $0.isWholeNumber }) else { return nil }
            if frac.count == 1 {
                let (v, o) = cents.addingReportingOverflow(Int64(frac)! * 10)
                guard !o else { return nil }
                cents = v
            } else if frac.count == 2 {
                let (v, o) = cents.addingReportingOverflow(Int64(frac)!)
                guard !o else { return nil }
                cents = v
            }
        }
        return cents
    }
}

// MARK: - CSV 状态机

/// RFC 4180 风格解析：逗号分隔、双引号包裹、"" 转义、引号内逗号/换行、CRLF/LF、末行无换行。
/// 未闭合引号 = 致命错误（不能静默错列）。空行跳过（不计数据记录）。
/// 物理行号从 1 起算（含表头前的说明文字，引号内换行也累加）。
public enum CSVParser {

    public struct CSVRecord: Equatable, Sendable {
        /// 数据在文件里的序号（表头 = 0，第一条数据 = 1…）；说明文字行不计入。
        public let index: Int
        public let fields: [String]
        public let physicalLine: Int
    }

    public static func parse(_ text: String) throws -> [CSVRecord] {
        var records: [CSVRecord] = []
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var fieldStarted = false      // 当前字段是否已见内容/引号（区分「空字段」与「空行」）
        var recordHasContent = false
        var physicalLine = 1
        var dataRecordIndex = 0

        var it = text.makeIterator()
        var pending: Character? = it.next()
        func advance() -> Character? {
            let next = it.next()
            // Swift 迭代器把 CRLF "\r\n" 视为单个 Character（经典坑），两种都要计行
            if pending == "\n" || pending == "\r\n" { physicalLine += 1 }
            pending = next
            return pending
        }

        while let c = pending {
            if inQuotes {
                if c == "\"" {
                    advance()
                    if pending == "\"" {
                        current.append("\"")
                        advance()
                    } else {
                        inQuotes = false
                    }
                    continue
                }
                current.append(c)
                let _ = advance()
                continue
            }
            switch c {
            case "\"":
                inQuotes = true
                fieldStarted = true
                recordHasContent = true
                advance()
            case ",":
                fields.append(current)
                current = ""
                fieldStarted = false
                recordHasContent = true
                advance()
            case "\r\n":
                // CRLF 组合字符（Windows 账单文件）
                advance()
                endRecord(&records, &fields, &current, &fieldStarted, &recordHasContent,
                          &dataRecordIndex, physicalLine - 1)
            case "\r":
                advance()
                if pending == "\n" { advance() }
                endRecord(&records, &fields, &current, &fieldStarted, &recordHasContent,
                          &dataRecordIndex, physicalLine - 1)
            case "\n":
                advance()
                endRecord(&records, &fields, &current, &fieldStarted, &recordHasContent,
                          &dataRecordIndex, physicalLine - 1)
            default:
                current.append(c)
                fieldStarted = true
                if !c.isWhitespace { recordHasContent = true }
                advance()
            }
        }
        if inQuotes {
            throw BillImporter.BillImportError.malformedCSV(line: physicalLine)
        }
        // 末行无换行
        if fieldStarted || !current.isEmpty || !fields.isEmpty {
            endRecord(&records, &fields, &current, &fieldStarted, &recordHasContent,
                      &dataRecordIndex, physicalLine)
        }
        return records
    }

    /// 收束一条记录；全空白行丢弃（空行不计数据记录）。
    private static func endRecord(_ records: inout [CSVRecord], _ fields: inout [String],
                                  _ current: inout String, _ fieldStarted: inout Bool,
                                  _ recordHasContent: inout Bool, _ dataRecordIndex: inout Int,
                                  _ line: Int) {
        fields.append(current)
        current = ""
        fieldStarted = false
        defer { recordHasContent = false }
        guard recordHasContent else {
            fields.removeAll()
            return
        }
        records.append(CSVRecord(index: dataRecordIndex, fields: fields, physicalLine: line))
        dataRecordIndex += 1
        fields.removeAll()
    }
}

// MARK: - 表头定位与列映射

public enum BillHeader {

    /// 列语义（rawValue = 中文语义名，用于错误提示）。
    public enum Semantic: String, Sendable {
        case time = "时间"
        case type = "类型"
        case incomeExpense = "收/支"
        case amount = "金额"
        case status = "状态"
        case category = "分类"
        case merchant = "商家"
        case counterparty = "交易对方"
        case item = "商品"
        case account = "账户"
        case toAccount = "对方账户"
        case currency = "币种"
        case note = "备注"
    }

    /// 每来源：必填/可选语义 → 别名表（已归一化匹配；顺序即消歧优先级）。
    struct SourceSpec {
        let required: [(Semantic, [String])]
        let optional: [(Semantic, [String])]
    }

    static func spec(for source: BillImporter.BillSource) -> SourceSpec {
        switch source {
        case .wechat:
            return SourceSpec(
                required: [(.time, ["交易时间"]), (.incomeExpense, ["收/支", "收支"]),
                           (.amount, ["金额(元)", "金额"]), (.status, ["当前状态"])],
                optional: [(.type, ["交易类型"]), (.counterparty, ["交易对方"]), (.item, ["商品"]),
                           (.account, ["支付方式"]), (.note, ["备注"])])
        case .alipay:
            // 新旧表头统一别名（旧版：交易创建时间/商品名称/金额；新版：交易时间/商品说明/金额（元））
            return SourceSpec(
                required: [(.time, ["交易时间", "交易创建时间"]), (.incomeExpense, ["收/支", "收支"]),
                           (.amount, ["金额(元)", "金额"]), (.status, ["交易状态"])],
                optional: [(.category, ["交易分类", "分类"]), (.counterparty, ["交易对方"]),
                           (.item, ["商品说明", "商品名称"]), (.account, ["收/付方式", "付款方式"]),
                           (.note, ["备注"])])
        case .qianji:
            return SourceSpec(
                required: [(.time, ["时间", "日期"]), (.type, ["类型"]),
                           (.category, ["分类"]), (.amount, ["金额"])],
                optional: [(.account, ["账户1", "账户"]), (.toAccount, ["账户2"]),
                           (.currency, ["币种"]), (.note, ["备注"]), (.merchant, ["商家"])])
        case .icost:
            return SourceSpec(
                required: [(.time, ["时间", "时间戳", "日期", "timestamp", "date"]),
                           (.type, ["类型", "type"]), (.amount, ["金额", "amount"])],
                optional: [(.category, ["分类", "类别", "category"]),
                           (.account, ["账户", "account"]),
                           (.currency, ["币种", "currency"]),
                           (.note, ["备注", "说明", "note", "memo"]),
                           (.item, ["商品", "item", "product"])])
        }
    }

    public struct MappedColumns {
        public let headerIndex: Int
        let mapping: [Semantic: Int]
        let headerFields: [String]

        func index(for semantic: Semantic) -> Int? { mapping[semantic] }
    }

    /// 表头归一化：去 BOM/空白、全角括号→半角、全角逗号→半角、小写。
    static func normalize(_ raw: String) -> String {
        var s = raw
        if s.hasPrefix("\u{FEFF}") { s.removeFirst() }
        s = s.replacingOccurrences(of: "（", with: "(")
             .replacingOccurrences(of: "）", with: ")")
             .replacingOccurrences(of: "，", with: ",")
        return s.components(separatedBy: .whitespacesAndNewlines).joined().lowercased()
    }

    /// 在前若干条记录中定位真实表头（账单前常有 N 行说明文字）：
    /// 必填语义按精确归一化别名全部命中才算表头；歧义（一个语义匹配到多列）报错；
    /// 必填列被更高优先级语义占用视为未命中（别名表顺序即优先级，先到先得）。
    /// 全文扫描仍找不到 → 若存在「部分命中」的最佳候选行，报缺列明细；否则报表头未找到。
    public static func map(records: [CSVParser.CSVRecord], source: BillImporter.BillSource) throws -> MappedColumns {
        let spec = self.spec(for: source)
        let required = spec.required.map { $0.0 }
        let lastScanIndex = min(records.count, 40) // 表头一般在文件前部；扫描上限防止全文扫描

        var bestCandidate: (record: CSVParser.CSVRecord, missing: [Semantic])?

        for record in records.prefix(lastScanIndex) {
            let normalizedFields = record.fields.map(normalize)
            var mapping: [Semantic: Int] = [:]
            var ambiguous: String?
            var occupied = Set<Int>()

            func match(_ semantic: Semantic, aliases: [String], isRequired: Bool) {
                let hits = normalizedFields.indices.filter { aliases.contains(normalizedFields[$0]) }
                guard hits.count <= 1 || !isRequired else {
                    ambiguous = semantic.rawValue
                    return
                }
                // 多列同名且为可选语义 → 取第一列
                guard let col = hits.first(where: { !occupied.contains($0) }) ?? hits.first else { return }
                guard !occupied.contains(col) else { return }
                mapping[semantic] = col
                occupied.insert(col)
            }

            for (semantic, aliases) in spec.required {
                match(semantic, aliases: aliases, isRequired: true)
                if ambiguous != nil { break }
            }
            if ambiguous == nil {
                for (semantic, aliases) in spec.optional {
                    match(semantic, aliases: aliases, isRequired: false)
                }
            }

            if let ambiguous {
                throw BillImporter.BillImportError.ambiguousColumns(source: source, column: ambiguous)
            }
            let missing = required.filter { mapping[$0] == nil }
            if missing.isEmpty {
                return MappedColumns(headerIndex: record.index, mapping: mapping,
                                     headerFields: record.fields)
            }
            // 记录「缺列最少」的候选行，用于最终缺列报错
            if missing.count < (bestCandidate?.missing.count ?? Int.max) {
                bestCandidate = (record, missing)
            }
        }
        if let candidate = bestCandidate, candidate.missing.count < required.count {
            let missingNames = missingColumns(inFields: candidate.record.fields, source: source)
            throw BillImporter.BillImportError.missingColumns(source: source, columns: missingNames)
        }
        throw BillImporter.BillImportError.headerNotFound(source: source)
    }

    /// 缺列明细（错误信息用）：对指定文本行按必填语义求缺集。
    static func missingColumns(inFields fields: [String], source: BillImporter.BillSource) -> [String] {
        let spec = self.spec(for: source)
        let normalizedFields = fields.map(normalize)
        return spec.required
            .filter { (_, aliases) in !aliases.contains(where: { alias in normalizedFields.contains(alias) }) }
            .map { $0.0.rawValue }
    }
}

private extension String {
    /// UTF-8 严格校验：String(data:encoding:.utf8) 对含孤立续字节的 Data 仍可能成功（替换 U+FFFD），
    /// 这里拒绝含替换字符的解码结果，逼向 GB18030 兜底。
    var isValidUTF8Strict: Bool {
        !contains("\u{FFFD}")
    }
}

// MARK: - 分类映射

/// 来源分类 → 本 App 系统分类（LedgerCore/Categories.swift CategorySeed）。
/// 关键词包含匹配（来源分类名含关键词即命中），按规则表顺序取先；未命中 → 支出「其他」/收入「其他」。
/// 不自动创建、不强行匹配用户自定义分类。
public enum ImportCategoryMapper {

    struct Rule {
        let category: String
        let keywords: [String]
    }

    /// 支出映射（顺序即优先级：具体在前、宽泛在后）。
    static let expenseRules: [Rule] = [
        Rule(category: "餐饮", keywords: ["餐饮", "三餐", "外卖", "奶茶", "饮品", "早餐", "午餐", "晚餐", "宵夜", "咖啡", "零食", "水果", "买菜", "食材"]),
        Rule(category: "交通", keywords: ["交通", "打车", "出租", "公交", "地铁", "出行", "加油", "停车", "火车", "机票", "_flight_", "flight"]),
        Rule(category: "购物", keywords: ["购物", "服饰", "日用", "美妆", "百货", "数码", "家电", "淘宝", "京东", "拼多多", "电商"]),
        Rule(category: "医疗", keywords: ["医疗", "健康", "药品", "挂号", "医院", "药店"]),
        Rule(category: "教育", keywords: ["教育", "文化", "学习", "培训", "书籍", "课程", "学费"]),
        Rule(category: "居住", keywords: ["居住", "住房", "物业", "房租", "水电", "燃气", "宽带"]),
        Rule(category: "娱乐", keywords: ["娱乐", "电影", "游戏", "演出", "会员", "旅游", "度假", "酒店"]),
        Rule(category: "旅行", keywords: ["旅行", "景区", "门票"]),
        Rule(category: "订阅", keywords: ["订阅", "会员续费", "自动续费"]),
        Rule(category: "人情", keywords: ["人情", "红包", "礼物", "礼金", "随礼", "转账-亲属"]),
        // 「通讯/话费」不单列：系统支出分类无此项（Arena R1 §4），归「其他」
    ]

    /// 收入映射（系统收入分类 = 工资/奖金/退款/投资/转账/其他，输出不得越界——Arena R1 §4）。
    static let incomeRules: [Rule] = [
        Rule(category: "工资", keywords: ["工资", "薪金", "薪酬", "劳务"]),
        Rule(category: "奖金", keywords: ["奖金", "绩效", "年终"]),
        Rule(category: "退款", keywords: ["退款", "退货"]),
        Rule(category: "投资", keywords: ["投资", "理财", "利息", "分红", "收益"]),
        Rule(category: "转账", keywords: ["转账", "亲友转账"]),
    ]

    /// 映射到系统分类名。transfer/无分类 → nil（Transaction.categoryName 可空）。
    /// 未命中 → 支出「其他」/收入「其他」；ignored（不计收支）按其记录方向（支出）兜底。
    public static func map(_ sourceCategory: String?, kind: BillImporter.ImportedKind) -> String? {
        switch kind {
        case .transfer:
            return nil
        case .expense, .ignored:
            return mapExpense(sourceCategory)
        case .income:
            return mapIncome(sourceCategory)
        }
    }

    static func mapExpense(_ source: String?) -> String {
        guard let source, !source.isEmpty else { return "其他" }
        if SystemCategories.expense.contains(where: { $0.name == source }) { return source }
        for rule in expenseRules where rule.keywords.contains(where: source.contains) {
            return rule.category
        }
        return "其他"
    }

    static func mapIncome(_ source: String?) -> String {
        guard let source, !source.isEmpty else { return "其他" }
        if SystemCategories.income.contains(where: { $0.name == source }) { return source }
        for rule in incomeRules where rule.keywords.contains(where: source.contains) {
            return rule.category
        }
        return "其他"
    }
}
