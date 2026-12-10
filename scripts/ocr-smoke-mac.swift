// OCR 冒烟（Mac 侧）：真实支付截图 → macOS Vision(zh-Hans) → PaymentParser → 与 expected.json 对比。
// 用法：swiftc 本文件 + LedgerCore 全部源码编译成可执行文件后运行：
//   swiftc scripts/ocr-smoke-mac.swift Packages/LedgerCore/Sources/LedgerCore/*.swift -o build/ocr-smoke-mac
//   build/ocr-smoke-mac Fixtures/private
// 说明：macOS Vision 模型与 iOS 有差异，结果代表「管线正确性」；
//       iOS 真机识别质量仍按 AGENTS.md §4 以真机冒烟为准。

import Foundation
import Vision
import CoreGraphics
import ImageIO

// MARK: - 复刻 VisionService 的块提取（App/Persistence/VisionService.swift 同参数）

func downsample(_ cgImage: CGImage, maxLongEdge: CGFloat = 1600) -> CGImage {
    let longEdge = max(CGFloat(cgImage.width), CGFloat(cgImage.height))
    guard longEdge > maxLongEdge else { return cgImage }
    let scale = maxLongEdge / longEdge
    let width = max(1, Int((CGFloat(cgImage.width) * scale).rounded()))
    let height = max(1, Int((CGFloat(cgImage.height) * scale).rounded()))
    guard let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return cgImage
    }
    context.interpolationQuality = .high
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage() ?? cgImage
}

func recognize(data: Data) throws -> [OCRBlock] {
    guard let image = CGImageSourceCreateWithData(data as CFData, nil).flatMap({
        CGImageSourceCreateImageAtIndex($0, 0, nil)
    }) else {
        throw NSError(domain: "ocr-smoke", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "图片无法读取"])
    }
    let cg = downsample(image)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["zh-Hans"]
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    try handler.perform([request])
    guard let observations = request.results else { return [] }
    return observations.compactMap { observation in
        guard let candidate = observation.topCandidates(1).first else { return nil }
        let box = observation.boundingBox
        return OCRBlock(text: candidate.string,
                        rect: NormalizedRect(x: Double(box.minX), y: Double(1 - box.maxY),
                                             width: Double(box.width), height: Double(box.height)),
                        confidence: Double(candidate.confidence))
    }
}

// MARK: - 期望值

struct Expected: Codable {
    let file: String
    let platform: String
    let status: String
    let amountCents: Int64
    let merchantContains: String?
}
struct ResultsBox: Codable { let fixtures: [Expected] }

// MARK: - 主流程

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("用法: ocr-smoke-mac <fixture 目录>\n".data(using: .utf8)!)
    exit(2)
}
let dir = URL(fileURLWithPath: args[1])
let box = try JSONDecoder().decode(ResultsBox.self,
                                   from: Data(contentsOf: dir.appendingPathComponent("expected.json")))

var failures: [String] = []
var durations: [Double] = []

for expected in box.fixtures {
    let url = dir.appendingPathComponent(expected.file)
    let data = try Data(contentsOf: url)
    let start = CFAbsoluteTimeGetCurrent()
    let blocks = try recognize(data: data)
    let result = PaymentParser.parse(blocks: blocks)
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
    let verdict = problems.isEmpty ? "PASS" : "FAIL"
    print("[\(verdict)] \(expected.file) 金额=\(result.amountCents.map(String.init) ?? "nil") "
        + "商户=\(result.merchant ?? "nil") 置信=\(String(format: "%.2f", result.amountConfidence)) "
        + "耗时=\(String(format: "%.2f", elapsed))s")
    if !problems.isEmpty {
        failures.append("\(expected.file): " + problems.joined(separator: "；"))
    }
}

print("----")
print("共 \(box.fixtures.count) 张，最慢 \(String(format: "%.2f", durations.max() ?? 0))s，失败 \(failures.count) 张")
if !failures.isEmpty {
    print(failures.joined(separator: "\n"))
    exit(1)
}
