import Foundation
import LedgerCore

/// CSV 导出（spec §34）：UTF-8 + BOM，Excel 直开中文不乱码。
enum CSVExporter {

    /// `collectionNames`：专项 id → 名称（Stage 30）。「集合」列追加在最后，原有 10 列的位置不变，
    /// 老的 Excel 公式 / 外部脚本不受影响。只有支出有集合；收入、转账留空。
    static func export(transactions: [Transaction], collectionNames: [UUID: String] = [:]) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        var rows: [String] = ["日期,类型,金额,分类,账户,转账对方账户,商户,备注,来源,支付平台,集合"]
        for txn in transactions.sorted(by: { $0.transactionDate < $1.transactionDate }) {
            let amount = String(format: "%.2f", Double(txn.amountCents) / 100)
            let fields: [String] = [
                formatter.string(from: txn.transactionDate),
                TxnDisplay.type(txn.type),
                amount,
                txn.categoryName ?? "",
                txn.accountName ?? "",
                txn.toAccountName ?? "",
                txn.merchant ?? "",
                txn.note ?? "",
                TxnDisplay.source(txn.source),
                TxnDisplay.platform(txn.platform),
                collectionColumn(txn, names: collectionNames),
            ]
            rows.append(fields.map(escape).joined(separator: ","))
        }

        // BOM 让 Excel 正确识别 UTF-8 中文
        let csv = "\u{FEFF}" + rows.joined(separator: "\r\n")
        let stamp = formatter.string(from: Date())
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: ":", with: "")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("账本导出-\(stamp).csv")
        do {
            try Data(csv.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return url
        } catch {
            return nil
        }
    }

    /// 集合列：支出 = 专项名称或「日常开销」；其余留空。名称表里查不到（不应发生）如实写「未知专项」。
    private static func collectionColumn(_ txn: Transaction, names: [UUID: String]) -> String {
        guard txn.type == .expense else { return "" }
        guard let id = txn.collectionUUID else { return LedgerStore.Collections.dailyName }
        return names[id] ?? "未知专项"
    }

    private static func escape(_ field: String) -> String {
        let cleaned = field.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        if cleaned.contains(",") || cleaned.contains("\"") {
            return "\"" + cleaned.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return cleaned
    }
}
