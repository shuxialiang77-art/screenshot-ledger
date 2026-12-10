import XCTest
@testable import Ledger
import LedgerCore

/// 真实支付截图 OCR 冒烟（AGENTS.md §4 项 2 的模拟器先行版）。
///
/// 用法：夹具放在本地目录（约定 `Fixtures/private/`，不入库）：
///   - `*.PNG`：微信/支付宝真实支付页截图
///   - `expected.json`：每张的期望 {platform, status, amountCents, merchantContains}
/// 运行：
///   xcodebuild test ... TEST_RUNNER_OCR_FIXTURE_DIR=$PWD/Fixtures/private
/// 目录不存在时整组跳过（CI / 无夹具环境全绿不受影响）。
/// 隐私：只断言解析结果字段；失败信息只输出解析出的金额与商户，不输出 OCR 全文。
final class OCRFixtureSmokeTests: XCTestCase {

    struct Expected: Codable {
        let file: String
        let platform: String
        let status: String
        let amountCents: Int64
        let merchantContains: String?
    }

    private struct ResultsBox: Codable { let fixtures: [Expected] }

    @MainActor
    func testRealPaymentScreenshotsParse() async throws {
        let dir = ProcessInfo.processInfo.environment["TEST_RUNNER_OCR_FIXTURE_DIR"]
            ?? ProcessInfo.processInfo.environment["OCR_FIXTURE_DIR"]
        guard let dir, FileManager.default.fileExists(atPath: dir) else {
            throw XCTSkip("未提供 OCR_FIXTURE_DIR，跳过真实截图冒烟")
        }
        let expectedURL = URL(fileURLWithPath: dir).appendingPathComponent("expected.json")
        let box = try JSONDecoder().decode(ResultsBox.self, from: Data(contentsOf: expectedURL))
        XCTAssertFalse(box.fixtures.isEmpty)

        var failures: [String] = []
        var durations: [Double] = []

        for expected in box.fixtures {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(expected.file)
            guard FileManager.default.fileExists(atPath: url.path) else {
                failures.append("\(expected.file): 夹具文件缺失")
                continue
            }
            let data = try Data(contentsOf: url)

            let start = CFAbsoluteTimeGetCurrent()
            let result = try PaymentPipeline.process(data: data)
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            durations.append(elapsed)

            var problems: [String] = []
            if result.platform.rawValue != expected.platform {
                problems.append("平台=\(result.platform.rawValue) 期望=\(expected.platform)")
            }
            if result.status.rawValue != expected.status {
                problems.append("状态=\(result.status.rawValue) 期望=\(expected.status)")
            }
            if result.amountCents != expected.amountCents {
                problems.append("金额=\(result.amountCents.map(String.init) ?? "nil") 期望=\(expected.amountCents)")
            }
            if let contains = expected.merchantContains,
               !(result.merchant?.contains(contains) ?? false) {
                problems.append("商户=\(result.merchant ?? "nil") 未含「\(contains)」")
            }
            if problems.isEmpty {
                print("[OCR smoke] \(expected.file): PASS (\(String(format: "%.2f", elapsed))s)")
            } else {
                failures.append("\(expected.file): " + problems.joined(separator: "；"))
                print("[OCR smoke] \(expected.file): FAIL (\(String(format: "%.2f", elapsed))s)")
            }
        }

        if let maxDuration = durations.max() {
            print("[OCR smoke] 共 \(durations.count) 张，最慢 \(String(format: "%.2f", maxDuration))s（模拟器值仅供参考，真机验收 ≤2s）")
        }
        XCTAssertTrue(failures.isEmpty, "OCR 冒烟失败 →\n" + failures.joined(separator: "\n"))
    }
}
