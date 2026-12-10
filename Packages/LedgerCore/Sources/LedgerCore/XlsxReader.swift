import Foundation

/// xlsx（Office Open XML SpreadsheetML）→ 二维字符串网格。
///
/// [Official] 容器按 ECMA-376（workbook/rels/sharedStrings/styles/worksheet），
/// zip 布局按 APPNOTE.TXT（EOCD → central directory → local header）。
/// 只实现读取微信/支付宝账单导出所需子集：
/// - shared strings 解析（`t="s"`）与 inline string（`t="inlineStr"`/`t="str"`）
/// - styles.xml 日期格式识别（内置格式号 + 自定义 formatCode 含 y/h/d）
/// - Excel 1900 日期系统串行值 → "yyyy-MM-dd HH:mm:ss"（Decimal 精确换算，无浮点）
///
/// 防御上限：条目数 ≤ 4096、单条目解压 ≤ `Limits.perEntryMaxBytes`（zip 炸弹）、
/// 解压后 CRC-32 校验；不支持 zip64 与加密工作簿（给出独立可识别错误）。
/// 本模块不打印日志，错误不携带账单内容。
public enum XlsxReader {

    public enum XlsxError: Error, Equatable {
        /// 不是 zip 容器（xlsx 必以 PK\x03\x04 或 PK\x05\x06 开头）
        case notZipArchive
        /// OLE2 复合文档（带密码的旧式加密工作簿）
        case encryptedWorkbook
        /// zip 结构损坏、缺关键部件、CRC 不符、XML 解析失败等
        case corruptedArchive
        /// 解压内容超过硬上限（zip 炸弹防护）
        case entryTooLarge
    }

    /// 解压预算。
    public struct Limits: Sendable {
        public let perEntryMaxBytes: Int
        public init(perEntryMaxBytes: Int = 32 * 1_048_576) {
            self.perEntryMaxBytes = perEntryMaxBytes
        }
    }

    /// 网格中的一行。`number` 为 Excel 行号（1 起，与用户在 Excel 里看到的行号一致，
    /// 用于跳过行提示「第 N 行」）。
    public struct SheetRow: Equatable, Sendable {
        public let number: Int
        public let cells: [String]
    }

    // MARK: 格式嗅探（在 BillImporter.parse 入口分流）

    public static func looksLikeZip(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0x50, 0x4B, 0x05, 0x06])
    }

    /// OLE2 复合文件魔数（D0 CF 11 E0 A1 B1 1A E1）：旧式「带密码」xlsx 实为该容器。
    public static func looksLikeEncryptedCompoundFile(_ data: Data) -> Bool {
        data.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
    }

    // MARK: 主入口

    /// 读取第一张工作表为字符串网格（空行丢弃；单元格留白补空串）。
    public static func readGrid(from data: Data, limits: Limits = Limits()) throws -> [SheetRow] {
        guard !looksLikeEncryptedCompoundFile(data) else { throw XlsxError.encryptedWorkbook }
        guard looksLikeZip(data) else { throw XlsxError.notZipArchive }
        let archive = try ZipArchive(data: data, perEntryMaxBytes: limits.perEntryMaxBytes)
        let workbookData = Data(try archive.entryData(named: "xl/workbook.xml"))
        let relationshipId = try WorkbookParser.firstSheetRelationshipId(in: workbookData)
        let relsData = Data(try archive.entryData(named: "xl/_rels/workbook.xml.rels"))
        let sheetPath = try RelsParser.worksheetTarget(in: relsData, relationshipId: relationshipId)
        let sheetData = Data(try archive.entryData(named: sheetPath))
        // sharedStrings/styles 缺失可容忍（inline 字符串账单 + 无日期列仍可读）
        let sharedStrings = (try? archive.entryData(named: "xl/sharedStrings.xml"))
            .map { (try? SharedStringsParser.parse(Data($0))) ?? [] } ?? []
        let styles = (try? archive.entryData(named: "xl/styles.xml"))
            .map { (try? StylesParser.parse(Data($0))) ?? Styles.empty } ?? Styles.empty
        return try WorksheetParser.parse(sheetData, sharedStrings: sharedStrings, styles: styles)
    }
}

// MARK: - Excel 串行日期

/// Excel 1900 日期系统：serial 1 = 1900-01-01；serial ≥ 61（≥1900-03-01）按
/// 「1899-12-30 + serial 天」计算（吸收 Lotus 兼容的虚假闰日 1900-02-29）。
/// [Engineering Decision] 用 Decimal 精确换算秒（禁止 Float/Double 参与数值换算），
/// 输出固定 UTC 格式串，由既有 `parseRowDate`（东八区）按字面解析，两端口径一致。
enum SerialDate {

    /// 串行值文本 → "yyyy-MM-dd HH:mm:ss"；不在可表示范围/无法解析返回 nil（按原样保留）。
    static func formatted(_ raw: String) -> String? {
        guard let value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        // 1900-02-29（serial ≤ 60）为虚假日期；9999-12-31 = 2_958_465 为上限
        guard value >= 61, value <= 2_958_465 else { return nil }
        let totalSeconds = NSDecimalNumber(decimal: value * 86400)
            .rounding(accordingToBehavior: Self.roundingBehavior).int64Value
        guard totalSeconds >= 61 * 86_400, totalSeconds <= 2_958_465 * 86_400 else { return nil }

        var components = DateComponents()
        components.year = 1899
        components.month = 12
        components.day = 30
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let base = calendar.date(from: components) else { return nil }
        let date = base.addingTimeInterval(TimeInterval(totalSeconds)) // ≤2.6e11 秒，Double 整数区精确

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private static let roundingBehavior = NSDecimalNumberHandler(
        roundingMode: .plain, scale: 0,
        raiseOnExactness: false, raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false)
}

// MARK: - zip 容器

struct ZipArchive {
    private struct Entry {
        let method: Int
        let crc: UInt32
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let bytes: [UInt8]
    private let perEntryMaxBytes: Int
    private var entries: [String: Entry] = [:]

    init(data: Data, perEntryMaxBytes: Int) throws {
        self.bytes = [UInt8](data)
        self.perEntryMaxBytes = perEntryMaxBytes
        try scanCentralDirectory()
    }

    private func u16(_ offset: Int) throws -> Int {
        guard bytes.indices.contains(offset + 1) else { throw XlsxReader.XlsxError.corruptedArchive }
        return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
    }

    private func u32(_ offset: Int) throws -> Int {
        guard bytes.indices.contains(offset + 3) else { throw XlsxReader.XlsxError.corruptedArchive }
        return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            | (Int(bytes[offset + 2]) << 16) | (Int(bytes[offset + 3]) << 24)
    }

    /// 定位 EOCD（PK\x05\x06）→ 遍历 central directory 建立条目表。
    private mutating func scanCentralDirectory() throws {
        let signature: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        let scanFloor = max(0, bytes.count - 22 - 65_535) // EOCD 定长 22 + 注释上限 65535
        var endOfDirectory: Int?
        var cursor = bytes.count - 22
        while cursor >= scanFloor {
            if bytes[cursor] == signature[0], bytes[cursor + 1] == signature[1],
               bytes[cursor + 2] == signature[2], bytes[cursor + 3] == signature[3] {
                endOfDirectory = cursor
                break
            }
            cursor -= 1
        }
        guard let eocd = endOfDirectory else { throw XlsxReader.XlsxError.corruptedArchive }
        let entryCount = try u16(eocd + 10)
        let directorySize = try u32(eocd + 12)
        let directoryOffset = try u32(eocd + 16)
        guard entryCount > 0, entryCount <= 4096 else { throw XlsxReader.XlsxError.corruptedArchive }
        guard directoryOffset != 0xFFFF_FFFF, directorySize != 0xFFFF_FFFF else {
            throw XlsxReader.XlsxError.corruptedArchive // zip64 不支持（账单导出远达不到）
        }
        guard directoryOffset + directorySize <= bytes.count else { throw XlsxReader.XlsxError.corruptedArchive }

        var position = directoryOffset
        let directoryEnd = directoryOffset + directorySize
        for _ in 0..<entryCount {
            guard try u32(position) == 0x0201_4B50 else { throw XlsxReader.XlsxError.corruptedArchive }
            let method = try u16(position + 10)
            let crc = UInt32(truncatingIfNeeded: try u32(position + 16))
            let compressedSize = try u32(position + 20)
            let uncompressedSize = try u32(position + 24)
            let nameLength = try u16(position + 28)
            let extraLength = try u16(position + 30)
            let commentLength = try u16(position + 32)
            let localHeaderOffset = try u32(position + 42)
            let nameStart = position + 46
            guard nameStart + nameLength <= bytes.count else { throw XlsxReader.XlsxError.corruptedArchive }
            let name = String(decoding: bytes[nameStart..<(nameStart + nameLength)], as: UTF8.self)
            if !name.hasPrefix("/") && !name.contains("..") {
                entries[name] = Entry(method: method, crc: crc, compressedSize: compressedSize,
                                      uncompressedSize: uncompressedSize, localHeaderOffset: localHeaderOffset)
            }
            position = nameStart + nameLength + extraLength + commentLength
            guard position <= directoryEnd else { throw XlsxReader.XlsxError.corruptedArchive }
        }
    }

    /// 按名称解出条目内容（大小/方法以 central directory 为准，local header 只用于定位数据起点）。
    func entryData(named name: String) throws -> [UInt8] {
        guard let entry = entries[name] else { throw XlsxReader.XlsxError.corruptedArchive }
        guard try u32(entry.localHeaderOffset) == 0x0403_4B50 else { throw XlsxReader.XlsxError.corruptedArchive }
        let nameLength = try u16(entry.localHeaderOffset + 26)
        let extraLength = try u16(entry.localHeaderOffset + 28)
        let dataStart = entry.localHeaderOffset + 30 + nameLength + extraLength
        guard entry.compressedSize >= 0, dataStart + entry.compressedSize <= bytes.count else {
            throw XlsxReader.XlsxError.corruptedArchive
        }
        let slice = Array(bytes[dataStart..<(dataStart + entry.compressedSize)])
        let output: [UInt8]
        switch entry.method {
        case 0: // stored
            guard entry.compressedSize == entry.uncompressedSize else { throw XlsxReader.XlsxError.corruptedArchive }
            output = slice
        case 8: // deflate
            do {
                output = try Deflate.inflate(slice, maxOutput: perEntryMaxBytes)
            } catch Deflate.DeflateError.outputOverflow {
                throw XlsxReader.XlsxError.entryTooLarge
            }
            guard output.count == entry.uncompressedSize else { throw XlsxReader.XlsxError.corruptedArchive }
        default:
            throw XlsxReader.XlsxError.corruptedArchive
        }
        guard Deflate.crc32(output) == entry.crc else { throw XlsxReader.XlsxError.corruptedArchive }
        return output
    }
}

// MARK: - XML 解析

/// `<si>` 汇集为字符串（`<r>` 富文本 run 的 `<t>` 一并并入）。
private final class SharedStringsParser: NSObject, XMLParserDelegate {
    private var strings: [String] = []
    private var current = ""
    private var inItem = false

    static func parse(_ xml: Data) throws -> [String] {
        let delegate = SharedStringsParser()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { throw XlsxReader.XlsxError.corruptedArchive }
        return delegate.strings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        guard elementName == "si" else { return }
        inItem = true
        current = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem else { return }
        current += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard elementName == "si", inItem else { return }
        strings.append(current)
        inItem = false
    }
}

/// styles.xml：cellXfs 的 numFmtId 序列 + 自定义 numFmt 表。
private struct Styles {
    let numFmtIds: [Int]
    let customPatterns: [Int: String]

    static let empty = Styles(numFmtIds: [], customPatterns: [:])

    /// 该样式索引的单元格是否为日期/时间格式（决定数值串行是否转日期串）。
    func isDateStyle(_ index: Int) -> Bool {
        guard index >= 0, numFmtIds.indices.contains(index) else { return false }
        let id = numFmtIds[index]
        // [Official] ECMA-376 §18.8.30 内置格式号：14–22 / 27–36 / 45–47 / 50–58 为日期时间
        if (14...22).contains(id) || (27...36).contains(id) || (45...47).contains(id) || (50...58).contains(id) {
            return true
        }
        guard let pattern = customPatterns[id]?.lowercased() else { return false }
        // 自定义格式：含年（y），或同时含日与月（d+m）才视为日期；
        // 货币（¥#,##0.00）、百分比、带引号单位（0.00"USD"）等纯数字格式不含 y，也不含 d+m 组合
        return pattern.contains("y") || (pattern.contains("d") && pattern.contains("m"))
    }
}

private final class StylesParser: NSObject, XMLParserDelegate {
    private var numFmtIds: [Int] = []
    private var customPatterns: [Int: String] = [:]
    private var inCellXfs = false

    static func parse(_ xml: Data) throws -> Styles {
        let delegate = StylesParser()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { throw XlsxReader.XlsxError.corruptedArchive }
        return Styles(numFmtIds: delegate.numFmtIds, customPatterns: delegate.customPatterns)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        switch elementName {
        case "cellXfs":
            inCellXfs = true
        case "numFmt":
            if let id = Int(attributes["numFmtId"] ?? "") {
                customPatterns[id] = attributes["formatCode"] ?? ""
            }
        case "xf" where inCellXfs:
            numFmtIds.append(Int(attributes["numFmtId"] ?? "") ?? 0)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "cellXfs" { inCellXfs = false }
    }
}

/// workbook.xml：取第一张工作表的 r:id（微信账单固定单表，按顺序取首个）。
private final class WorkbookParser: NSObject, XMLParserDelegate {
    private var firstSheetRelationshipId: String?

    static func firstSheetRelationshipId(in xml: Data) throws -> String {
        let delegate = WorkbookParser()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { throw XlsxReader.XlsxError.corruptedArchive }
        guard let id = delegate.firstSheetRelationshipId else { throw XlsxReader.XlsxError.corruptedArchive }
        return id
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        guard elementName == "sheet", firstSheetRelationshipId == nil else { return }
        firstSheetRelationshipId = attributes["r:id"] ?? attributes["id"]
    }
}

/// workbook.xml.rels：r:id → worksheet 部件路径（归一化为 "xl/…" 包内绝对名）。
private final class RelsParser: NSObject, XMLParserDelegate {
    private var targets: [String: String] = [:]

    static func worksheetTarget(in xml: Data, relationshipId: String) throws -> String {
        let delegate = RelsParser()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { throw XlsxReader.XlsxError.corruptedArchive }
        guard let raw = delegate.targets[relationshipId] else { throw XlsxReader.XlsxError.corruptedArchive }
        if raw.hasPrefix("/") { return String(raw.dropFirst()) }
        if raw.hasPrefix("xl/") { return raw }
        return "xl/" + raw
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        guard elementName == "Relationship",
              let id = attributes["Id"], let target = attributes["Target"],
              attributes["Type"]?.hasSuffix("/worksheet") == true else { return }
        targets[id] = target
    }
}

/// worksheet：逐行逐格还原字符串网格。
/// 列号来自 r 属性字母（缺省按顺序 +1）；行号来自 r 属性（缺省 +1）；
/// 空单元格补 ""，整行无内容则丢弃。
private final class WorksheetParser: NSObject, XMLParserDelegate {

    private enum CaptureKind { case none, value, inlineText }

    private var rows: [XlsxReader.SheetRow] = []
    private var sharedStrings: [String] = []
    private var styles = Styles.empty
    private var failure: XlsxReader.XlsxError?

    private var rowNumber = 0
    private var rowCells: [Int: String] = [:]
    private var lastColumnInRow = -1
    private var currentColumn = 0
    private var cellType = ""
    private var styleIndex = -1
    private var textBuffer = ""
    private var capture: CaptureKind = .none

    static func parse(_ xml: Data, sharedStrings: [String], styles: Styles) throws -> [XlsxReader.SheetRow] {
        let delegate = WorksheetParser()
        delegate.sharedStrings = sharedStrings
        delegate.styles = styles
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        parser.parse() // XMLParser 对截断输入也返回 false；已收集的行仍交给下方 failure 检查
        if let failure = delegate.failure { throw failure }
        guard parser.parserError == nil else { throw XlsxReader.XlsxError.corruptedArchive }
        return delegate.rows
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes: [String: String] = [:]) {
        switch elementName {
        case "row":
            rowNumber = Int(attributes["r"] ?? "") ?? rowNumber + 1
            rowCells = [:]
            lastColumnInRow = -1
            currentColumn = 0
        case "c":
            if let reference = attributes["r"], let column = Self.columnIndex(reference) {
                currentColumn = column
            } else {
                currentColumn += 1
            }
            cellType = attributes["t"] ?? ""
            styleIndex = Int(attributes["s"] ?? "") ?? -1
            textBuffer = ""
            capture = .none
        case "v":
            capture = .value
            textBuffer = ""
        case "t" where cellType == "inlineStr":
            capture = .inlineText
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard capture != .none else { return }
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "v":
            capture = .none
        case "t" where capture == .inlineText:
            capture = .none
        case "c":
            finishCell()
        case "row":
            finishRow()
        default:
            break
        }
    }

    private func finishCell() {
        defer {
            cellType = ""
            styleIndex = -1
            textBuffer = ""
            capture = .none
        }
        let value: String
        switch cellType {
        case "s": // shared string 索引
            guard let index = Int(textBuffer), sharedStrings.indices.contains(index) else {
                failure = failure ?? .corruptedArchive
                return
            }
            value = sharedStrings[index]
        case "inlineStr", "str":
            value = textBuffer
        case "b":
            value = textBuffer == "1" ? "TRUE" : "FALSE"
        case "e":
            value = "" // 错误单元格按空处理
        default: // 数值：日期样式 → 串行日期；其余（金额等）保留原样数字串
            if styles.isDateStyle(styleIndex), let formatted = SerialDate.formatted(textBuffer) {
                value = formatted
            } else {
                value = textBuffer
            }
        }
        rowCells[currentColumn] = value
        lastColumnInRow = max(lastColumnInRow, currentColumn)
    }

    private func finishRow() {
        guard failure == nil else { return }
        guard lastColumnInRow >= 1 else { return } // 整行无单元格 → 空行丢弃
        let cells = (1...lastColumnInRow).map { rowCells[$0] ?? "" } // 列号 1 起，与 columnIndex 对齐
        let hasContent = cells.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard hasContent else { return }
        rows.append(XlsxReader.SheetRow(number: rowNumber, cells: cells))
    }

    /// "BC19" → 列号（前导字母，A=1…Z=26, AA=27…）；无字母前缀返回 nil。
    private static func columnIndex(_ reference: String) -> Int? {
        var value = 0
        for scalar in reference.unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { break } // 'A'...'Z'
            value = value * 26 + Int(scalar.value - 64)
        }
        return value > 0 ? value : nil
    }
}
