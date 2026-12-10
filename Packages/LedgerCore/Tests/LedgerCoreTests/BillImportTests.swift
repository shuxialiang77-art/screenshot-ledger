import XCTest
@testable import LedgerCore

/// 账单导入解析（T7）：CSV 状态机、编码、四来源规则、表头映射、分类映射、汇总。
/// 全部 fixture 为测试代码内嵌合成数据（结构仿各平台导出格式），无任何真实账单。
final class BillImportTests: XCTestCase {

    private let cal = BillImporter.fixedCalendar

    private func parse(_ csv: String, source: BillImporter.BillSource,
                       limits: BillImporter.Limits = BillImporter.Limits()) throws -> BillImporter.BillImportSummary {
        try BillImporter.parse(data: Data(csv.utf8), source: source, limits: limits, calendar: cal)
    }

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    // MARK: CSV 状态机

    func testCSVBasicAndTrailingEmptyColumn() throws {
        let records = try CSVParser.parse("a,b,c\n1,2,\n")
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[1].fields, ["1", "2", ""])
        XCTAssertEqual(records[1].index, 1)
    }

    func testCSVCRLFAndNoTrailingNewline() throws {
        let records = try CSVParser.parse("h1,h2\r\nv1,v2")
        XCTAssertEqual(records.count, 2)
        XCTAssertEqual(records[1].fields, ["v1", "v2"])
    }

    func testCSVQuotedFieldWithCommaAndNewline() throws {
        let csv = "name,note\n\"张三\",\"有逗号,有换行\n第二行\"\nnext,ok\n"
        let records = try CSVParser.parse(csv)
        XCTAssertEqual(records.count, 3)
        XCTAssertEqual(records[1].fields[1], "有逗号,有换行\n第二行")
        XCTAssertEqual(records[2].fields, ["next", "ok"])
        // 引号内换行也累加物理行：1=表头 2=张三行 3=引号内续行 4=next 行
        XCTAssertEqual(records[2].physicalLine, 4)
    }

    func testCSVEscapedQuote() throws {
        let records = try CSVParser.parse("a\n\"他说\"\"你好\"\"\"\n")
        XCTAssertEqual(records[1].fields, ["他说\"你好\""])
    }

    func testCSVUnclosedQuoteIsFatal() {
        XCTAssertThrowsError(try CSVParser.parse("a,b\n\"未闭合,1\n")) { error in
            guard case BillImporter.BillImportError.malformedCSV(let line) = error else {
                return XCTFail("应为 malformedCSV")
            }
            XCTAssertEqual(line, 3)
        }
    }

    func testCSVBlankLinesSkippedAndPhysicalLineNumbers() throws {
        let records = try CSVParser.parse("h\n\n\nv1\n\nv2")
        XCTAssertEqual(records.map(\.fields), [["h"], ["v1"], ["v2"]])
        XCTAssertEqual(records[1].physicalLine, 4)
        XCTAssertEqual(records[2].physicalLine, 6)
    }

    // MARK: 编码

    func testDecodeUTF8WithBOM() throws {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("微信支付账单明细\n".utf8)
        XCTAssertEqual(try BillImporter.decode(data), "微信支付账单明细\n")
    }

    func testDecodeGB18030Fallback() throws {
        // "交易时间,金额\n2024-01-01 10:00:00,1.00\n" 的 GB18030 字节序列
        let nsEncoding = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let encoding = String.Encoding(rawValue: nsEncoding)
        let original = "交易时间,金额\n2024-01-01 10:00:00,1.00\n"
        let gbBytes = original.data(using: encoding)!
        XCTAssertNotEqual(gbBytes, Data(original.utf8), "构造的 GB 字节应与 UTF-8 不同")
        XCTAssertEqual(try BillImporter.decode(gbBytes), original)
    }

    func testDecodeRejectsBothEncodings() {
        // 孤立续字节既非合法 UTF-8 也非合法 GB18030
        let garbage = Data([0x80, 0x81, 0xFF, 0xFE, 0x80])
        XCTAssertThrowsError(try BillImporter.decode(garbage)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .undecodable)
        }
    }

    // MARK: 微信

    private let wechatHeader = "微信支付账单明细，以下是交易记录，不对，这里是凑行数的说明文字\n交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,备注\n"

    func testWechatParsesSuccessRows() throws {
        // 千分位金额在真实导出里是带引号的字段（含逗号）
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,瑞幸咖啡,拿铁,支出,\"¥1,299.00\",零钱,支付成功,\n2024-09-16 11:30:00,微信红包,朋友,红包,收入,88.88,零钱,支付成功,生日快乐\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 2)
        XCTAssertEqual(summary.rows[0].kind, .expense)
        XCTAssertEqual(summary.rows[0].amountCents, 129_900, "¥1,299.00 千分位+货币符号应解析为 129900 分")
        XCTAssertEqual(summary.rows[0].merchant, "瑞幸咖啡")
        XCTAssertEqual(summary.rows[0].accountName, "零钱")
        XCTAssertEqual(summary.rows[1].kind, .income)
        XCTAssertEqual(summary.rows[1].amountCents, 8_888)
        XCTAssertEqual(summary.incomeCents, 8_888)
        XCTAssertEqual(summary.expenseCents, 129_900)
        XCTAssertEqual(summary.earliestDate, date(2024, 9, 16, 10))
        XCTAssertEqual(summary.dataRecordCount, 2)
        XCTAssertEqual(summary.rows[0].physicalLine, 3)
    }

    func testWechatSkipsRefundedAndUnknownStatus() throws {
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,京东,书,支出,35.00,零钱,已全额退款,\n2024-09-16 11:00:00,商户消费,便利店,水,支出,2.00,零钱,,\n2024-09-16 12:00:00,商户消费,药店,药,支出,15.00,零钱,支付成功,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 1, "只导入支付成功")
        XCTAssertEqual(summary.skipped.count, 2)
        XCTAssertEqual(summary.rows[0].merchant, "药店")
    }

    // MARK: 微信状态扩展（Stage 28：已转账 + 部分退款净额）

    func testWechatTransferStatusAccepted() throws {
        // 「已转账」白名单：收/支=支出 → 全额支出；收/支=「/」仍跳过
        let csv = wechatHeader + "2024-09-16 10:00:00,转账,朋友,伙食费,支出,50.00,零钱,已转账,\n2024-09-16 11:00:00,转账,朋友,代付,/,50.00,零钱,已转账,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 1, "「/」中性行跳过")
        XCTAssertEqual(summary.rows[0].kind, .expense)
        XCTAssertEqual(summary.rows[0].amountCents, 5_000)
        XCTAssertEqual(summary.rows[0].merchant, "朋友")
        XCTAssertTrue(summary.skipped[0].reason.contains("收/支"))
    }

    func testWechatPartialRefundNetsAmount() throws {
        // 收/支=支出、金额 ¥74.99、状态 已退款（¥0.58）→ 净额 74.41
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,网店,商品,支出,\"¥74.99\",零钱,已退款（¥0.58）,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.rows[0].kind, .expense)
        XCTAssertEqual(summary.rows[0].amountCents, 7_441, "74.99 − 0.58 = 74.41 → 7441 分")
        XCTAssertEqual(summary.expenseCents, 7_441, "支出合计按净额计")
    }

    func testWechatRefundStatusVariants() throws {
        // 半角括号 / 无括号 / 元后缀 / 千分位 → 同一净额语义
        let csv = wechatHeader
            + "2024-09-16 10:00:00,商户消费,A,商品,支出,100.00,零钱,已退款(¥0.50),\n"
            + "2024-09-16 11:00:00,商户消费,B,商品,支出,100.00,零钱,已退款 ¥1.00,\n"
            + "2024-09-16 12:00:00,商户消费,C,商品,支出,\"1,000.00\",零钱,已退款（1.50元）,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 3)
        XCTAssertEqual(summary.rows.map(\.amountCents), [9_950, 9_900, 99_850])
    }

    func testWechatFullOrOverRefundSkips() throws {
        // 全额退款（净额 0）与超额退款（净额负）→ 跳过，防重复计
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,A,商品,支出,74.99,零钱,已退款（¥74.99）,\n2024-09-16 11:00:00,商户消费,B,商品,支出,10.00,零钱,已退款（¥80.00）,\n2024-09-16 12:00:00,商户消费,C,商品,支出,10.00,零钱,已全额退款,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 0)
        XCTAssertEqual(summary.skipped.count, 3)
        XCTAssertTrue(summary.skipped.contains { $0.reason.contains("净额为零或为负") })
        XCTAssertTrue(summary.skipped.contains { $0.reason.contains("已全额退款") })
    }

    func testWechatUnparseableRefundAndIncomeSideRefund() throws {
        // 退款额缺失/无法解析 → 保守跳过；收入侧行同样按净额语义
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,A,商品,支出,10.00,零钱,已退款,\n2024-09-16 11:00:00,商户消费,B,商品,支出,10.00,零钱,已退款（abc）,\n2024-09-16 12:00:00,微信红包,C,红包,收入,88.88,零钱,已退款（¥8.88）,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 1, "退款额无法解析的两行保守跳过")
        XCTAssertEqual(summary.skipped.count, 2)
        XCTAssertTrue(summary.skipped.contains { $0.reason.contains("退款金额无法识别") })
        XCTAssertEqual(summary.rows[0].kind, .income)
        XCTAssertEqual(summary.rows[0].amountCents, 8_000, "收入 88.88 − 退款 8.88 = 80.00")
    }

    func testWechatUnknownStatusStillSkipped() throws {
        // 白名单外（已存入零钱等）保持保守跳过
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,A,商品,支出,10.00,零钱,已存入零钱,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 0)
        XCTAssertTrue(summary.skipped[0].reason.contains("保守跳过"))
    }

    func testRefundAmountParsingVariants() {
        XCTAssertEqual(BillImporter.refundAmountCents(in: "已退款（¥0.58）"), 58)
        XCTAssertEqual(BillImporter.refundAmountCents(in: "已退款(0.58元)"), 58)
        XCTAssertEqual(BillImporter.refundAmountCents(in: "已退款 ¥1,234.56"), 123_456)
        XCTAssertEqual(BillImporter.refundAmountCents(in: "已退款"), nil, "缺退款额 → nil")
        XCTAssertEqual(BillImporter.refundAmountCents(in: "已退款（abc）"), nil)
        XCTAssertEqual(BillImporter.refundAmountCents(in: "支付成功"), nil, "无「已退款」前缀 → nil")
    }

    func testWechatIgnoresKindMapsToExcludeStatsRow() throws {
        let csv = wechatHeader + "2024-09-16 10:00:00,转账,自己,垫付,不计收支,100.00,零钱,支付成功,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows[0].kind, .ignored)
        XCTAssertEqual(summary.expenseCents, 0, "不计收支不进支出合计")
    }

    func testWechatInvalidAmountAndTimeSkips() throws {
        let csv = wechatHeader + "2024-09-16 10:00:00,商户消费,A,商品,支出,1.234,零钱,支付成功,\n坏时间,商户消费,B,商品,支出,5.00,零钱,支付成功,\n2024-09-16 12:00:00,商户消费,C,商品,支出,6.00,零钱,支付成功,\n"
        let summary = try parse(csv, source: .wechat)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.rows[0].merchant, "C")
        XCTAssertTrue(summary.skipped.contains { $0.physicalLine == 3 })
    }

    // MARK: 支付宝

    private let alipayNewHeader = "支付宝交易记录\n交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付方式,交易状态,备注\n"

    func testAlipayNewHeaderParses() throws {
        let csv = alipayNewHeader + "2024-09-16 08:00:00,餐饮美食,肯德基,,早餐,支出,25.50,余额,交易成功,\n2024-09-16 09:00:00,工资金薪,公司,,九月工资,收入,8000.00,银行卡,交易成功,备注内容\n"
        let summary = try parse(csv, source: .alipay)
        XCTAssertEqual(summary.rows.count, 2)
        XCTAssertEqual(summary.rows[0].sourceCategoryName, "餐饮美食")
        XCTAssertEqual(summary.rows[1].amountCents, 800_000)
        XCTAssertEqual(summary.rows[1].note, "备注内容")
    }

    func testAlipayOldHeaderParses() throws {
        let csv = "支付宝（中国）网络技术有限公司  交易记录明细\n交易号,商家订单号,交易创建时间,交易对方,商品名称,金额（元）,收/支,交易状态\n20240916xx,po123,2024-09-16 08:00:00,移动公司,话费,50.00,支出,交易成功\n"
        let summary = try parse(csv, source: .alipay)
        XCTAssertEqual(summary.rows.count, 1, "旧版表头（全角括号/旧列名）应识别")
        XCTAssertEqual(summary.rows[0].amountCents, 5_000)
        XCTAssertEqual(summary.rows[0].merchant, "移动公司")
    }

    func testAlipaySkipsRefundSuccessAndEmptyIncomeExpense() throws {
        let csv = alipayNewHeader + "2024-09-16 08:00:00,购物,商店,,衣服,支出,99.00,余额,退款成功,\n2024-09-16 09:00:00,,,,转账给朋友,,500.00,余额,,\n2024-09-16 10:00:00,交通,地铁,,通勤,支出,4.00,余额,交易成功,\n"
        let summary = try parse(csv, source: .alipay)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.skipped.count, 2)
        XCTAssertTrue(summary.skipped[0].reason.contains("退款"))
        XCTAssertTrue(summary.skipped[1].reason.contains("收/支"))
    }

    func testAlipayCategoryMapping() throws {
        let csv = alipayNewHeader + "2024-09-16 08:00:00,餐饮美食,面馆,,面,支出,18.00,余额,交易成功,\n2024-09-16 09:00:00,交通出行,公交,,公交,支出,2.00,余额,交易成功,\n2024-09-16 10:00:00,花草绿植,花店,,花,支出,60.00,余额,交易成功,\n"
        let summary = try parse(csv, source: .alipay)
        XCTAssertEqual(ImportCategoryMapper.map(summary.rows[0].sourceCategoryName, kind: .expense), "餐饮")
        XCTAssertEqual(ImportCategoryMapper.map(summary.rows[1].sourceCategoryName, kind: .expense), "交通")
        XCTAssertEqual(ImportCategoryMapper.map(summary.rows[2].sourceCategoryName, kind: .expense), "其他", "未命中兜底其他")
    }

    // MARK: 钱迹

    private let qianjiHeader = "时间,类型,分类,账户1,账户2,金额,币种,备注,记账修改时间,账本,成员,商家,标签\n"

    func testQianjiParsesAllTypes() throws {
        let csv = qianjiHeader + "2024-09-16 08:00:00,支出,餐饮,微信,,35.00,CNY,午饭,,默认账单,,肯德基,\n2024-09-16 09:00:00,收入,工资,银行卡,,12000.00,CNY,,\n2024-09-16 10:00:00,转账,理财,银行卡,零钱理财,5000.00,CNY,转入,\n"
        let summary = try parse(csv, source: .qianji)
        XCTAssertEqual(summary.rows.count, 3)
        XCTAssertEqual(summary.rows[0].kind, .expense)
        XCTAssertEqual(summary.rows[0].accountName, "微信")
        XCTAssertEqual(summary.rows[1].kind, .income)
        XCTAssertEqual(summary.rows[2].kind, .transfer)
        XCTAssertEqual(summary.rows[2].accountName, "银行卡")
        XCTAssertEqual(summary.rows[2].toAccountName, "零钱理财")
        XCTAssertEqual(summary.incomeCents, 1_200_000)
        XCTAssertEqual(summary.expenseCents, 3_500, "转账不进支出合计")
    }

    func testQianjiUnsupportedCurrencySkips() throws {
        let csv = qianjiHeader + "2024-09-16 08:00:00,支出,购物,现金,,10.00,USD,,\n2024-09-16 09:00:00,支出,购物,现金,,10.00,人民币,,\n"
        let summary = try parse(csv, source: .qianji)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertTrue(summary.skipped[0].reason.contains("币种"))
    }

    func testQianjiIncomeCategoryDirectMatch() throws {
        let csv = qianjiHeader + "2026-02-15 10:00:00,收入,工资,银行卡,,8500.00,CNY,二月工资,\n"
        let summary = try parse(csv, source: .qianji)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.rows[0].kind, .income)
        XCTAssertEqual(ImportCategoryMapper.map(summary.rows[0].sourceCategoryName, kind: .income), "工资", "系统分类直接命中")
    }

    func testQianjiTransferWithoutAccount2Skips() throws {
        let csv = qianjiHeader + "2024-09-16 08:00:00,转账,理财,银行卡,,100.00,CNY,,\n"
        let summary = try parse(csv, source: .qianji)
        XCTAssertEqual(summary.rows.count, 0)
        XCTAssertTrue(summary.skipped[0].reason.contains("账户2"))
    }

    // MARK: iCost

    private let icostHeader = "Timestamp,Type,Category,Subcategory,Account,Amount,Currency,Note\n"

    func testIcostParsesTypeAndDefaults() throws {
        let csv = icostHeader + "2024-09-16 08:00:00,Expense,Food & Drink,Coffee,Cash,18.00,CNY,latte\n2024-09-16 09:00:00,Income,Salary,,Bank,5000,CNY,\n"
        let summary = try parse(csv, source: .icost)
        XCTAssertEqual(summary.rows.count, 2)
        XCTAssertEqual(summary.rows[0].kind, .expense)
        XCTAssertEqual(summary.rows[0].amountCents, 1_800)
        XCTAssertEqual(summary.rows[1].kind, .income)
        XCTAssertEqual(summary.rows[1].amountCents, 500_000, "无小数金额按整元")
    }

    func testIcostUnknownTypeAndCurrencySkip() throws {
        let csv = icostHeader + "2024-09-16 08:00:00,Refund,Shop,,Cash,10.00,CNY,\n2024-09-16 09:00:00,Expense,Shop,,Cash,10.00,JPY,\n2024-09-16 10:00:00,Expense,Shop,,Cash,10.00,CNY,\n"
        let summary = try parse(csv, source: .icost)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.skipped.count, 2)
    }

    func testQianjiNoteAndMerchantMapped() throws {
        let csv = qianjiHeader + "2026-02-14 19:30:00,支出,餐饮,微信,,128.00,CNY,周年聚餐,,默认账单,,海底捞,\n"
        let summary = try parse(csv, source: .qianji)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.rows[0].merchant, "海底捞")
        XCTAssertEqual(summary.rows[0].note, "周年聚餐")
        XCTAssertEqual(summary.rows[0].amountCents, 12_800)
    }

    func testIcostMissingTypeColumnSkipsAllRows() throws {
        // type 列缺失（表头映射失败 → 缺列错误，而不是静默按收入处理）
        let csv = "Timestamp,Category,Account,Amount,Currency\n2024-09-16 08:00:00,Food,Cash,18.00,CNY\n"
        XCTAssertThrowsError(try parse(csv, source: .icost)) { error in
            guard case BillImporter.BillImportError.missingColumns(_, let columns) = error else {
                return XCTFail("应为 missingColumns")
            }
            XCTAssertTrue(columns.contains("类型"))
        }
    }

    func testIcostChineseAliasHeaders() throws {
        let csv = "时间,类型,类别,账户,金额,币种,说明\n2024-09-16 08:00:00,支出,餐饮,现金,12.00,人民币,面条\n"
        let summary = try parse(csv, source: .icost)
        XCTAssertEqual(summary.rows.count, 1)
        XCTAssertEqual(summary.rows[0].note, "面条")
        XCTAssertEqual(summary.rows[0].sourceCategoryName, "餐饮")
    }

    // MARK: 表头与来源识别

    func testHeaderNotFoundAndMissingColumns() {
        XCTAssertThrowsError(try parse("随便一行字\n另一行字\n", source: .wechat)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .headerNotFound(source: .wechat))
        }
        // 部分命中 → 缺列明细
        XCTAssertThrowsError(try parse("交易时间,金额(元)\n2024-09-16 10:00:00,1.00\n", source: .wechat)) { error in
            guard case BillImporter.BillImportError.missingColumns(_, let columns) = error else {
                return XCTFail("应为 missingColumns")
            }
            XCTAssertTrue(columns.contains("收/支"))
            XCTAssertTrue(columns.contains("状态"))
        }
    }

    func testAmbiguousRequiredColumnErrors() {
        let csv = wechatHeader.replacingOccurrences(of: "金额(元),", with: "金额(元),金额(元),") + "2024-09-16 10:00:00,商户消费,A,商品,支出,1.00,1.00,零钱,支付成功,\n"
        XCTAssertThrowsError(try parse(csv, source: .wechat)) { error in
            guard case BillImporter.BillImportError.ambiguousColumns(_, let column) = error else {
                return XCTFail("应为 ambiguousColumns")
            }
            XCTAssertEqual(column, "金额")
        }
    }

    func testSourceAutoDetectionSuggestion() throws {
        // 自动识别仅作建议：微信特征行建议 wechat；钱迹表头建议 qianji
        XCTAssertEqual(BillImporter.suggestSource(in: "微信支付账单明细，起始日期：2024-09-01"), .wechat)
        XCTAssertEqual(BillImporter.suggestSource(in: "支付宝（中国）网络技术有限公司  交易记录明细"), .alipay)
        let records = try CSVParser.parse(qianjiHeader)
        XCTAssertEqual(BillImporter.suggestSource(inHeaderFields: records[0].fields), .qianji)
        let icostRecords = try CSVParser.parse(icostHeader)
        XCTAssertEqual(BillImporter.suggestSource(inHeaderFields: icostRecords[0].fields), .icost)
        XCTAssertNil(BillImporter.suggestSource(in: "看不出是什么的文本"))
    }

    // MARK: 金额与汇总

    func testAmountParsingVariants() {
        XCTAssertEqual(BillImporter.parseRowAmount("¥1,299.00"), 129_900)
        XCTAssertEqual(BillImporter.parseRowAmount("￥88.88"), 8_888)
        XCTAssertEqual(BillImporter.parseRowAmount("100"), 10_000)
        XCTAssertEqual(BillImporter.parseRowAmount("0.5"), 50)
        XCTAssertEqual(BillImporter.parseRowAmount("1.234"), nil, "三位小数拒绝")
        XCTAssertEqual(BillImporter.parseRowAmount("-5.00"), nil, "负数拒绝")
        XCTAssertEqual(BillImporter.parseRowAmount(""), nil)
        XCTAssertEqual(BillImporter.parseRowAmount("abc"), nil)
    }

    func testSummaryOverflowIsRowSafe() throws {
        // 单笔合法（≤ Int64.max/100 分）的巨款两笔：合计溢出时第二笔进 skipped（中文原因），
        // 不崩溃、不误报成功（graceful 降级，Arena 方案「金额累加溢出安全报错」的落地形态）。
        // 千分位逗号在真实 CSV 里是带引号字段
        let csv = qianjiHeader + "2024-09-16 08:00:00,支出,购物,现金,,\"92,233,720,368,547,758.07\",CNY,,\n2024-09-16 09:00:00,支出,购物,现金,,\"92,233,720,368,547,758.07\",CNY,,\n"
        let summary = try parse(csv, source: .qianji)
        XCTAssertEqual(summary.rows.count, 1, "第二笔因合计溢出跳过")
        XCTAssertEqual(summary.skipped.count, 1)
        XCTAssertTrue(summary.skipped[0].reason.contains("超出"))
        // 超过单笔可解析上限的金额按行跳过（parseRowAmount 溢出安全返回 nil）
        let csvHuge = qianjiHeader + "2024-09-16 08:00:00,支出,购物,现金,,\"92,233,720,368,547,759.00\",CNY,,\n"
        let summaryHuge = try parse(csvHuge, source: .qianji)
        XCTAssertEqual(summaryHuge.rows.count, 0)
        XCTAssertEqual(summaryHuge.skipped.count, 1)
    }

    func testCancelCallbackStopsParsing() {
        let csv = wechatHeader + String(repeating: "2024-09-16 10:00:00,商户消费,A,商品,支出,1.00,零钱,支付成功,\n", count: 10)
        XCTAssertThrowsError(try BillImporter.parse(data: Data(csv.utf8), source: .wechat,
                                                    calendar: cal, shouldCancel: { true })) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .cancelled)
        }
    }

    func testLimitsEnforced() throws {
        let csv = wechatHeader + String(repeating: "2024-09-16 10:00:00,商户消费,A,商品,支出,1.00,零钱,支付成功,\n", count: 5)
        let tight = BillImporter.Limits(maxBytes: 10 * 1_048_576, maxRows: 3)
        XCTAssertThrowsError(try parse(csv, source: .wechat, limits: tight)) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .tooManyRows(maxRows: 3))
        }
        XCTAssertThrowsError(try BillImporter.parse(data: Data(count: 100), source: .wechat,
                                                    limits: BillImporter.Limits(maxBytes: 50, maxRows: 10))) { error in
            XCTAssertEqual(error as? BillImporter.BillImportError, .tooLarge(maxBytes: 50))
        }
    }

    // MARK: 分类映射

    func testCategoryMapperDirectSystemMatch() {
        XCTAssertEqual(ImportCategoryMapper.map("餐饮", kind: .expense), "餐饮")
        XCTAssertEqual(ImportCategoryMapper.map("人情", kind: .expense), "人情")
        XCTAssertEqual(ImportCategoryMapper.map("工资", kind: .income), "工资")
    }

    func testCategoryMapperKeywordPriorityAndFallback() {
        XCTAssertEqual(ImportCategoryMapper.map("奶茶饮品", kind: .expense), "餐饮")
        XCTAssertEqual(ImportCategoryMapper.map("打车", kind: .expense), "交通")
        XCTAssertEqual(ImportCategoryMapper.map("医疗健康", kind: .expense), "医疗")
        XCTAssertEqual(ImportCategoryMapper.map("文化生活", kind: .expense), "教育")
        XCTAssertEqual(ImportCategoryMapper.map("住房物业", kind: .expense), "居住")
        XCTAssertEqual(ImportCategoryMapper.map("人情往来", kind: .expense), "人情")
        XCTAssertEqual(ImportCategoryMapper.map("未知分类", kind: .expense), "其他")
        XCTAssertEqual(ImportCategoryMapper.map("未知分类", kind: .income), "其他")
        XCTAssertEqual(ImportCategoryMapper.map(nil, kind: .expense), "其他")
        XCTAssertEqual(ImportCategoryMapper.map("任意", kind: .transfer), nil)
    }

    // MARK: Arena R1 边界补测

    func testHeaderOnlyFileYieldsZeroRows() throws {
        let summary = try parse(wechatHeader, source: .wechat)
        XCTAssertEqual(summary.rows.count, 0)
        XCTAssertEqual(summary.skipped.count, 0)
        XCTAssertFalse(summary.hasImportableRows)
    }

    func testClosedQuoteFollowedByGarbageTolerated() throws {
        // 闭合引号后出现非分隔符字符：宽容合并进字段（账单导出脏数据常见），不错列不崩溃
        let records = try CSVParser.parse("a,b\n\"你好\"世界,x\n")
        XCTAssertEqual(records[1].fields[0], "你好世界")
    }

    func testAmountRejectsInvalidThousandGrouping() {
        XCTAssertEqual(BillImporter.parseRowAmount("1,2,3"), nil, "无效千分位不得静默变 123")
        XCTAssertEqual(BillImporter.parseRowAmount("1,2345.00"), nil, "分组不足 3 位拒绝")
        XCTAssertEqual(BillImporter.parseRowAmount("1,234,567.89"), 1_234_567_89, "连续分组合法")
        XCTAssertEqual(BillImporter.parseRowAmount("12,345"), 12_345_00)
    }

    func testRowDateRejectsLenientNormalization() {
        XCTAssertNil(BillImporter.parseRowDate("2024-13-01 10:00:00", calendar: cal), "13 月拒绝")
        XCTAssertNil(BillImporter.parseRowDate("2024-02-30 10:00:00", calendar: cal), "2 月 30 拒绝")
        XCTAssertNil(BillImporter.parseRowDate("2024-09-16", calendar: cal), "缺时分秒拒绝")
        XCTAssertNil(BillImporter.parseRowDate("2024/9/16 10:00:00", calendar: cal), "未补零拒绝")
        XCTAssertNotNil(BillImporter.parseRowDate("2024-09-16 10:00:00", calendar: cal))
        XCTAssertNotNil(BillImporter.parseRowDate("2024/09/16 10:00:00", calendar: cal))
    }

    func testCategoryMapperOutputsStayInSystemSeeds() {
        // Arena R1 §4：映射输出必须是真实存在的系统分类（曾误输出不存在的「通讯」）
        let expenseSources = ["餐饮美食", "打车", "服饰装扮", "医疗健康", "文化生活", "住房物业",
                              "人情往来", "花草绿植", "话费", "宠物", "母婴", "免责赔偿"]
        for source in expenseSources {
            let mapped = ImportCategoryMapper.map(source, kind: .expense)!
            XCTAssertTrue(SystemCategories.expense.contains { $0.name == mapped },
                          "\(source) 映射到 \(mapped)，不在系统支出分类中")
        }
        let incomeSources = ["工资金薪", "年终奖", "退款", "理财收益", "亲友转账", "副业"]
        for source in incomeSources {
            let mapped = ImportCategoryMapper.map(source, kind: .income)!
            XCTAssertTrue(SystemCategories.income.contains { $0.name == mapped },
                          "\(source) 映射到 \(mapped)，不在系统收入分类中")
        }
    }

    // MARK: 错误文案（中文用户可读）

    func testErrorMessagesAreUserReadableChinese() {
        XCTAssertFalse(BillImporter.BillImportError.undecodable.message.contains("NSError"))
        XCTAssertTrue(BillImporter.BillImportError.undecodable.message.contains("编码"))
        XCTAssertTrue(BillImporter.BillImportError.headerNotFound(source: .alipay).message.contains("支付宝"))
        XCTAssertTrue(BillImporter.BillImportError.missingColumns(source: .wechat, columns: ["收/支"]).message.contains("收/支"))
        XCTAssertTrue(BillImporter.BillImportError.tooManyRows(maxRows: 20000).message.contains("拆分"))
    }
}
