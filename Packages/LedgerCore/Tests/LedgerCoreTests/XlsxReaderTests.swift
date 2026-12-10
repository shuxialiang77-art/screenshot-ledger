import XCTest
@testable import LedgerCore

/// xlsx 账单导入（微信官方导出为 xlsx）：zip 解包、纯 Swift deflate、
/// sharedStrings、styles 日期识别、串行日期换算、端到端解析。
/// 全部 zip/deflate 由测试代码合成（stored 条目 + stored-block deflate 流），
/// 结构仿微信导出 xlsx，无任何真实账单。
final class XlsxReaderTests: XCTestCase {

    private let cal = BillImporter.fixedCalendar

    // MARK: - zip / deflate 构造工具

    private func le16(_ value: Int) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
    }

    private func le32(_ value: Int) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
    }

    /// 合成 zip：字段口径与真实写入器一致（local header 无 extra，大小取自 central directory）。
    private func makeZip(entries: [(name: String, data: Data, method: Int, crc: UInt32?)]) -> Data {
        var body = Data()
        var central = Data()
        var offset = 0
        for entry in entries {
            let raw = [UInt8](entry.data)
            let stored = entry.method == 0 ? raw : deflateStoredBlocks(raw)
            let crc = entry.crc ?? Deflate.crc32(raw)
            // local file header
            body += le32(0x0403_4B50)
            body += le16(20) + le16(0) + le16(Int(entry.method)) + le16(0) + le16(0)
            body += le32(Int(crc)) + le32(stored.count) + le32(raw.count)
            body += le16(entry.name.utf8.count) + le16(0)
            body += Data(entry.name.utf8)
            body += Data(stored)
            // central directory entry
            central += le32(0x0201_4B50)
            central += le16(20) + le16(20) + le16(0) + le16(Int(entry.method)) + le16(0) + le16(0)
            central += le32(Int(crc)) + le32(stored.count) + le32(raw.count)
            central += le16(entry.name.utf8.count) + le16(0) + le16(0) + le16(0) + le16(0)
            central += le32(0) + le32(offset)
            central += Data(entry.name.utf8)
            offset += 30 + entry.name.utf8.count + stored.count
        }
        var eocd = Data()
        eocd += le32(0x0605_4B50) + le16(0) + le16(0)
        eocd += le16(entries.count) + le16(entries.count)
        eocd += le32(central.count) + le32(offset) + le16(0)
        return body + central + eocd
    }

    /// 把任意字节包成合法 deflate 流（全部 stored 块，BTYPE=00）。
    /// 由此 method=8 条目可以覆盖真实 deflate 解码路径，而不依赖任何压缩库。
    private func deflateStoredBlocks(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var offset = 0
        repeat {
            let chunk = min(65_535, bytes.count - offset)
            let isFinal = offset + chunk >= bytes.count
            out.append(isFinal ? 0x01 : 0x00) // bit0=BFINAL, BTYPE=00
            out += le16(chunk) + le16(chunk ^ 0xFFFF)
            out.append(contentsOf: bytes[offset..<(offset + chunk)])
            offset += chunk
        } while offset < bytes.count
        return out
    }

    // MARK: - 合成微信 xlsx（结构仿真实导出）

    /// 微信 xlsx：说明行 1–5、注释行 7–14、分隔行 17、表头行 18、数据行 19…22。
    /// 交易时间 = 串行日期（样式 1 → numFmtId 164 "yyyy-mm-dd hh:mm:ss"），
    /// 金额 = 原始数值（样式 3 → numFmtId 165 货币，不转日期）。
    /// 数据：12.9 支出 / 88.88 收入 / 45 支出（已全额退款，应跳过）/ 88.8 支出。
    private func makeWechatXlsx(dateStyleRows: Set<Int> = [1, 2, 3, 4]) -> Data {
        var shared: [String] = [
            "微信支付账单明细（合成样例）",       // 0
            "微信昵称：[测试]",                   // 1
            "起始时间：[2026-01-05 00:00:00]",    // 2
            "导出类型：[全部账单]",               // 3
            "共4笔记录",                          // 4
            "收入：1笔 88.88元",                  // 5
            "支出：3笔 146.70元",                 // 6
            "中性交易：0笔 0.00元",               // 7
            "注：",                               // 8
            "1. 充值/提现等交易计入中性交易",     // 9
            "----------------------微信支付账单明细列表--------------------", // 10
            "交易时间", "交易类型", "交易对方", "商品", "收/支", "金额(元)", "支付方式", "当前状态", // 11–18
            "交易单号", "商户单号", "备注",       // 19–21
            "商户消费", "测试商户A", "买咖啡", "支出", "招商银行储蓄卡(0001)", "支付成功", // 22–27
            "4200000000000001", "1354000000000001", "/", // 28–30
            "微信红包", "朋友", "红包", "收入", "零钱", "4200000000000002", "1354000000000002", // 31–37
            "已全额退款", "测试商户B", "买书",    // 38–40
            "测试商户C", "买水果", "4200000000000004", "1354000000000004", // 41–44
        ]
        func sharedIndex(_ text: String) -> Int {
            if let index = shared.firstIndex(of: text) { return index }
            shared.append(text)
            return shared.count - 1
        }
        let sharedXML = "<sst xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
            + shared.map { "<si><t>\($0)</t></si>" }.joined() + "</sst>"

        // 串行日期精确十进制文本（1899-12-30 基准；2026-01-01 = 46023）
        let serials = ["46027.520833333333",  // 2026-01-05 12:30:00
                       "46028.777777777777",  // 2026-01-06 18:40:00
                       "46029.385416666667",  // 2026-01-07 09:15:00
                       "46030.500000000000"]  // 2026-01-08 12:00:00
        let amounts = ["12.9", "88.88", "45", "88.8"]
        let itemIndexes = [sharedIndex("买咖啡"), sharedIndex("红包"), sharedIndex("买书"), sharedIndex("买水果")]
        let counterparty = [sharedIndex("测试商户A"), sharedIndex("朋友"), sharedIndex("测试商户B"), sharedIndex("测试商户C")]
        let types = [sharedIndex("商户消费"), sharedIndex("微信红包"), sharedIndex("商户消费"), sharedIndex("商户消费")]
        let directions = [sharedIndex("支出"), sharedIndex("收入"), sharedIndex("支出"), sharedIndex("支出")]
        let accounts = [sharedIndex("招商银行储蓄卡(0001)"), sharedIndex("零钱"), sharedIndex("零钱"), sharedIndex("零钱")]
        let statuses = [sharedIndex("支付成功"), sharedIndex("支付成功"), sharedIndex("已全额退款"), sharedIndex("支付成功")]
        let slash = sharedIndex("/")
        let order1 = sharedIndex("4200000000000001"), order1b = sharedIndex("1354000000000001")
        let order2 = sharedIndex("4200000000000002"), order2b = sharedIndex("1354000000000002")
        let order4 = sharedIndex("4200000000000004"), order4b = sharedIndex("1354000000000004")
        let orders = [[order1, order1b], [order2, order2b], [order2, order2b], [order4, order4b]]

        let headerLabels = (11...21).map { sharedIndex(shared[$0]) }
        func headerCell(_ col: Int) -> String {
            "<c r=\"\(Self.columnLetter(col))18\" t=\"s\"><v>\(headerLabels[col - 1])</v></c>"
        }

        func dataCell(_ col: Int, _ rowNumber: Int, value: String, style: Int? = nil) -> String {
            let ref = "\(Self.columnLetter(col))\(rowNumber)"
            let styleAttr = style.map { " s=\"\($0)\"" } ?? ""
            if let int = Int(value) {
                return "<c r=\"\(ref)\"\(styleAttr)><v>\(int)</v></c>"
            }
            if value.hasPrefix("#s") { // 共享字符串占位（#s<索引>）
                return "<c r=\"\(ref)\" t=\"s\"\(styleAttr)><v>\(value.dropFirst(2))</v></c>"
            }
            return "<c r=\"\(ref)\"\(styleAttr)><v>\(value)</v></c>"
        }

        var sheetXML = "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
        sheetXML += " xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">"
        sheetXML += "<sheetData>"
        for metaRow in 1...5 {
            sheetXML += "<row r=\"\(metaRow)\"><c r=\"A\(metaRow)\" t=\"s\"><v>\(metaRow - 1)</v></c></row>"
        }
        for noteRow in 7...14 {
            sheetXML += "<row r=\"\(noteRow)\"><c r=\"A\(noteRow)\" t=\"s\"><v>\(noteRow == 7 ? 4 : noteRow - 2)</v></c></row>"
        }
        sheetXML += "<row r=\"17\"><c r=\"A17\" t=\"s\"><v>10</v></c></row>"
        sheetXML += "<row r=\"18\" spans=\"1:11\">" + (1...11).map(headerCell).joined() + "</row>"
        for (offset, _) in amounts.enumerated() {
            let rowNumber = 19 + offset
            let dateStyle = dateStyleRows.contains(offset + 1) ? 1 : nil
            var cells = "<row r=\"\(rowNumber)\" spans=\"1:11\">"
            cells += dataCell(1, rowNumber, value: serials[offset], style: dateStyle)  // 交易时间
            cells += dataCell(2, rowNumber, value: "#s\(types[offset])")               // 交易类型
            cells += dataCell(3, rowNumber, value: "#s\(counterparty[offset])")        // 交易对方
            cells += dataCell(4, rowNumber, value: "#s\(itemIndexes[offset])")         // 商品
            cells += dataCell(5, rowNumber, value: "#s\(directions[offset])")          // 收/支
            cells += dataCell(6, rowNumber, value: amounts[offset], style: 3)          // 金额(元)
            cells += dataCell(7, rowNumber, value: "#s\(accounts[offset])")            // 支付方式
            cells += dataCell(8, rowNumber, value: "#s\(statuses[offset])")            // 当前状态
            cells += dataCell(9, rowNumber, value: "#s\(orders[offset][0])")           // 交易单号
            cells += dataCell(10, rowNumber, value: "#s\(orders[offset][1])")          // 商户单号
            cells += dataCell(11, rowNumber, value: "#s\(slash)")                      // 备注
            cells += "</row>"
            sheetXML += cells
        }
        sheetXML += "</sheetData></worksheet>"

        let stylesXML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
            + "<numFmts count=\"2\"><numFmt numFmtId=\"164\" formatCode=\"yyyy-mm-dd hh:mm:ss\"/>"
            + "<numFmt numFmtId=\"165\" formatCode=\"¥#,##0.00\"/></numFmts>"
            + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\"/></cellStyleXfs>"
            + "<cellXfs count=\"4\"><xf numFmtId=\"0\"/><xf numFmtId=\"164\" applyNumberFormat=\"1\"/>"
            + "<xf numFmtId=\"0\"/><xf numFmtId=\"165\" applyNumberFormat=\"1\"/></cellXfs>"
            + "</styleSheet>"
        let workbookXML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\""
            + " xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">"
            + "<sheets><sheet name=\"Sheet1\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"
        let relsXML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/>"
            + "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>"
            + "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
            + "</Relationships>"
        let contentTypesXML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
            + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            + "<Default Extension=\"xml\" ContentType=\"application/xml\"/></Types>"

        return makeZip(entries: [
            ("[Content_Types].xml", Data(contentTypesXML.utf8), 8, nil),
            ("_rels/.rels", Data(contentTypesXML.utf8), 0, nil),
            ("xl/workbook.xml", Data(workbookXML.utf8), 8, nil),
            ("xl/_rels/workbook.xml.rels", Data(relsXML.utf8), 8, nil),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8), 8, nil),
            ("xl/sharedStrings.xml", Data(sharedXML.utf8), 8, nil),
            ("xl/styles.xml", Data(stylesXML.utf8), 0, nil),
        ])
    }

    private static func columnLetter(_ index: Int) -> String {
        var value = index
        var letters = ""
        while value > 0 {
            letters = String(UnicodeScalar(UInt8(65 + (value - 1) % 26))) + letters
            value = (value - 1) / 26
        }
        return letters
    }

    // MARK: - 端到端：微信 xlsx → ImportedBillRow

    func testWechatXlsxEndToEndParsesRowsAndTotals() throws {
        let data = makeWechatXlsx()
        let summary = try BillImporter.parse(data: data, source: .wechat, calendar: cal)
        XCTAssertEqual(summary.rows.count, 3, "退款行跳过 → 3 笔可导入")
        XCTAssertEqual(summary.skipped.count, 1)
        XCTAssertEqual(summary.skipped[0].physicalLine, 21, "跳过行提示应使用 Excel 行号")
        XCTAssertTrue(summary.skipped[0].reason.contains("退款"))
        XCTAssertEqual(summary.expenseCents, 1_290 + 8_880, "支出合计只含支付成功行（12.9 + 88.8 元 → 10170 分）")
        XCTAssertEqual(summary.incomeCents, 8_888, "88.88 元 → 8888 分")
        XCTAssertEqual(summary.rows[0].kind, .expense)
        XCTAssertEqual(summary.rows[0].merchant, "测试商户A")
        XCTAssertEqual(summary.rows[0].item, "买咖啡")
        XCTAssertEqual(summary.rows[0].accountName, "招商银行储蓄卡(0001)")
        XCTAssertEqual(summary.rows[0].note, "/")
        XCTAssertEqual(summary.rows[1].kind, .income)
        XCTAssertEqual(summary.rows[1].merchant, "朋友")
        // 串行日期 → "yyyy-MM-dd HH:mm:ss" → 东八区 Date
        XCTAssertEqual(summary.rows[0].date, cal.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 12, minute: 30)))
        XCTAssertEqual(summary.rows[1].date, cal.date(from: DateComponents(year: 2026, month: 1, day: 6, hour: 18, minute: 40)))
        XCTAssertEqual(summary.rows[2].date, cal.date(from: DateComponents(year: 2026, month: 1, day: 8, hour: 12)))
        XCTAssertEqual(summary.earliestDate, summary.rows[0].date)
        XCTAssertEqual(summary.latestDate, summary.rows[2].date)
        XCTAssertEqual(summary.rows.map(\.physicalLine), [19, 20, 22], "physicalLine 用 Excel 行号")
    }

    // MARK: - 串行日期换算

    func testSerialDateConversionAnchors() {
        // 锚点取自真实微信导出（2026-11-21 账单，与文件头部统计自洽）
        XCTAssertEqual(SerialDate.formatted("46347.57907407408"), "2026-11-21 13:53:52")
        XCTAssertEqual(SerialDate.formatted("46347.51887731482"), "2026-11-21 12:27:11")
        XCTAssertEqual(SerialDate.formatted("46347.51613425926"), "2026-11-21 12:23:14")
        XCTAssertEqual(SerialDate.formatted("44927"), "2023-01-01 00:00:00")
        XCTAssertEqual(SerialDate.formatted("43831"), "2020-01-01 00:00:00")
        XCTAssertEqual(SerialDate.formatted("46027.520833333333"), "2026-01-05 12:30:00")
        XCTAssertEqual(SerialDate.formatted("46030.500000000000"), "2026-01-08 12:00:00")
        // 边界与垃圾输入
        XCTAssertNil(SerialDate.formatted("60"), "1900 虚假闰日区不支持")
        XCTAssertNil(SerialDate.formatted("0"))
        XCTAssertNil(SerialDate.formatted("-1"))
        XCTAssertNil(SerialDate.formatted("abc"))
        XCTAssertNil(SerialDate.formatted(""))
        XCTAssertNil(SerialDate.formatted("2958466"), "超出 9999-12-31")
        XCTAssertEqual(SerialDate.formatted("2958465"), "9999-12-31 00:00:00")
    }

    /// 固定 Huffman 块（BTYPE=01）路径：手写比特流（字面量 'A'×3 + 块结束符）。
    /// 真实导出走动态 Huffman，stored-block 测试盖不住固定块——此处按 RFC 1951 §3.2.6
    /// 的固定码表手工编码：字面量 65 的 8 位码 = 0x30+65 = 0x71（Huffman 码按 MSB 先出）。
    func testDeflateFixedHuffmanBlock() throws {
        var bits: [Int] = [1, 1, 0] // BFINAL=1, BTYPE=01（LSB 先出：第二位=1、第三位=0）
        let codeA: [Int] = [0, 1, 1, 1, 0, 0, 0, 1] // 0x71 高位在前
        bits += codeA + codeA + codeA
        bits += [Int](repeating: 0, count: 7)       // 块结束符号 0000000
        var bytes: [UInt8] = []
        var acc = 0, n = 0
        for bit in bits {
            acc |= bit << n
            n += 1
            if n == 8 { bytes.append(UInt8(acc)); acc = 0; n = 0 }
        }
        if n > 0 { bytes.append(UInt8(acc)) }
        let out = try Deflate.inflate(bytes, maxOutput: 1024)
        XCTAssertEqual(out, [UInt8]([65, 65, 65]))
    }

    /// CRC-32 标准校验锚点（zlib 同款："123456789" → 0xCBF43926）。
    func testCRC32KnownAnswer() {
        XCTAssertEqual(Deflate.crc32([UInt8]("123456789".utf8)), 0xCB_F4_39_26)
        XCTAssertEqual(Deflate.crc32([]), 0)
    }

    // MARK: - 缺 styles / inline 字符串 / 内置日期格式

    func testMissingStylesKeepsRawNumbersSoRowsSkipGracefully() throws {
        let workbookXML = "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"
        let relsXML = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"
        let sheetXML = "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
            + "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>交易时间</t></is></c><c r=\"B1\" t=\"inlineStr\"><is><t>收/支</t></is></c><c r=\"C1\" t=\"inlineStr\"><is><t>金额(元)</t></is></c><c r=\"D1\" t=\"inlineStr\"><is><t>当前状态</t></is></c></row>"
            + "<row r=\"2\"><c r=\"A2\"><v>46027.520833333333</v></c><c r=\"B2\" t=\"inlineStr\"><is><t>支出</t></is></c><c r=\"C2\"><v>12.9</v></c><c r=\"D2\" t=\"inlineStr\"><is><t>支付成功</t></is></c></row>"
            + "</sheetData></worksheet>"
        let minimal = makeZip(entries: [
            ("xl/workbook.xml", Data(workbookXML.utf8), 8, nil),
            ("xl/_rels/workbook.xml.rels", Data(relsXML.utf8), 8, nil),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8), 8, nil),
        ])
        let summary = try BillImporter.parse(data: minimal, source: .wechat, calendar: cal)
        XCTAssertEqual(summary.rows.count, 0, "无 styles → 串行数值不转日期 → 时间无法识别逐行跳过")
        XCTAssertEqual(summary.skipped.count, 1)
        XCTAssertTrue(summary.skipped[0].reason.contains("时间"))
    }

    func testInlineStringsAndBuiltinDateFormats() throws {
        // 无 sharedStrings/styles 别名表：inlineStr 表头 + 内置日期格式号 14 → 串行转日期
        let workbookXML = "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"
        let relsXML = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"
        let sheetXML = "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
            + "<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>交易时间</t></is></c><c r=\"B1\" t=\"inlineStr\"><is><t>收/支</t></is></c><c r=\"C1\" t=\"inlineStr\"><is><t>金额(元)</t></is></c><c r=\"D1\" t=\"inlineStr\"><is><t>当前状态</t></is></c></row>"
            + "<row r=\"2\"><c r=\"A2\" s=\"0\"><v>44927</v></c><c r=\"B2\" t=\"inlineStr\"><is><t>支出</t></is></c><c r=\"C2\"><v>1.5</v></c><c r=\"D2\" t=\"inlineStr\"><is><t>支付成功</t></is></c></row>"
            + "</sheetData></worksheet>"
        let stylesXML = "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><cellXfs count=\"1\"><xf numFmtId=\"14\"/></cellXfs></styleSheet>"
        let data = makeZip(entries: [
            ("xl/workbook.xml", Data(workbookXML.utf8), 8, nil),
            ("xl/_rels/workbook.xml.rels", Data(relsXML.utf8), 8, nil),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8), 8, nil),
            ("xl/styles.xml", Data(stylesXML.utf8), 8, nil),
        ])
        let summary = try BillImporter.parse(data: data, source: .wechat, calendar: cal)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.rows[0].date, cal.date(from: DateComponents(year: 2023, month: 1, day: 1)))
        XCTAssertEqual(summary.rows[0].amountCents, 150)
    }

    // MARK: - zip 容器防御

    func testEncryptedCompoundFileReportsFriendlyError() throws {
        let ole = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0x00])
        XCTAssertThrowsError(try BillImporter.parse(data: ole, source: .wechat, calendar: cal)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .encryptedWorkbook)
            XCTAssertTrue((error as? BillImporter.BillImportError)?.message.contains("密码") == true)
        }
    }

    func testCorruptedZipCRCRejected() throws {
        let data = makeWechatXlsx()
        // 篡改压缩数据一字节（保 PK 头与结构），CRC 不再匹配
        var corrupt = [UInt8](data)
        corrupt[corrupt.count / 2] ^= 0xFF
        XCTAssertThrowsError(try BillImporter.parse(data: Data(corrupt), source: .wechat, calendar: cal)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .corruptedArchive)
        }
    }

    func testZipBombOutputOverflowRejected() throws {
        let workbookXML = "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"
        let relsXML = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"
        let bigContent = Data(String(repeating: "A", count: 2_000).utf8)
        // 解压预算 100 字节 < 实际 2000 字节 → entryTooLarge
        let bomb = makeZip(entries: [
            ("xl/workbook.xml", Data(workbookXML.utf8), 8, nil),
            ("xl/_rels/workbook.xml.rels", Data(relsXML.utf8), 8, nil),
            ("xl/worksheets/sheet1.xml", bigContent, 8, nil),
        ])
        XCTAssertThrowsError(try XlsxReader.readGrid(from: bomb, limits: .init(perEntryMaxBytes: 100))) { error in
            XCTAssertEqual(error as? XlsxReader.XlsxError, .entryTooLarge)
        }
        // App 入口统一映射为 corruptedArchive 中文文案
        XCTAssertThrowsError(try BillImporter.parse(data: bomb, source: .wechat, calendar: cal)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .corruptedArchive)
        }
    }

    func testTruncatedZipRejected() {
        let data = makeWechatXlsx()
        let truncated = data.prefix(data.count / 3)
        XCTAssertThrowsError(try BillImporter.parse(data: Data(truncated), source: .wechat, calendar: cal)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .corruptedArchive)
        }
    }

    func testEmptyZipRejectedNotSilent() throws {
        // PK\x05\x06（空 zip）→ 不落入 CSV 分支误报「表头未找到」
        let empty = Data([0x50, 0x4B, 0x05, 0x06] + [UInt8](repeating: 0, count: 18))
        XCTAssertThrowsError(try BillImporter.parse(data: empty, source: .wechat, calendar: cal)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .corruptedArchive)
        }
    }

    func testStoredEntriesReadCorrectly() throws {
        // makeWechatXlsx 已含 stored（method=0）条目，与 deflate 条目混排同样可读
        let data = makeWechatXlsx()
        let grid = try XlsxReader.readGrid(from: data)
        XCTAssertEqual(grid.count, 19, "说明 5 行 + 注释 8 行 + 分隔 1 行 + 表头 1 行 + 数据 4 行")
        XCTAssertEqual(grid.first?.number, 1)
        XCTAssertEqual(grid.last?.number, 22)
    }

    // MARK: - 行号/空行/列缺口

    func testRowGapsFillEmptyAndDropBlankRows() throws {
        let workbookXML = "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"S\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"
        let relsXML = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"
        let sheetXML = "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
            + "<row r=\"1\"><c r=\"B1\" t=\"inlineStr\"><is><t>a</t></is></c><c r=\"D1\" t=\"inlineStr\"><is><t>b</t></is></c></row>"
            + "<row r=\"2\"><c r=\"C2\" t=\"inlineStr\"><is><t>   </t></is></c></row>"
            + "</sheetData></worksheet>"
        let data = makeZip(entries: [
            ("xl/workbook.xml", Data(workbookXML.utf8), 8, nil),
            ("xl/_rels/workbook.xml.rels", Data(relsXML.utf8), 8, nil),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8), 8, nil),
        ])
        let grid = try XlsxReader.readGrid(from: data)
        XCTAssertEqual(grid.count, 1, "全空白行丢弃")
        XCTAssertEqual(grid[0].number, 1)
        XCTAssertEqual(grid[0].cells, ["", "a", "", "b"], "列缺口补空串，行内列号按 r 属性对齐")
    }

    // MARK: - 错误文案

    func testErrorMessagesStayUserReadableChinese() {
        XCTAssertTrue(BillImporter.BillImportError.encryptedWorkbook.message.contains("重新导出"))
        XCTAssertTrue(BillImporter.BillImportError.corruptedArchive.message.contains("重新导出"))
        XCTAssertFalse(BillImporter.BillImportError.corruptedArchive.message.contains("zip"))
    }
}
