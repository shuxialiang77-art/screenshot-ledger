import Foundation
import Vision
import UIKit
import CryptoKit
import LedgerCore

/// Vision 适配层（discovery §6.3）：Image → [OCRBlock]。
/// 采用 VNRecognizeTextRequest（iOS 14+，现行系统长期稳定 API）[Official]；
/// 参数：zh-Hans、accurate、禁用语言纠错（金额/商户名不适合自动纠正）。
/// [Needs Device Test] 真实微信/支付宝截图的识别质量需真机验证。
enum VisionService {

    struct VisionError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func recognize(paymentScreenshotData data: Data) throws -> [OCRBlock] {
        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            throw VisionError(message: "无法读取这张图片。")
        }
        let downsampled = downsample(cgImage, maxLongEdge: 1600)

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["zh-Hans"]

        let handler = VNImageRequestHandler(cgImage: downsampled, options: [:])
        try handler.perform([request])

        guard let observations = request.results else { return [] }
        return observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            // Vision boundingBox 原点在左下 → 转为左上原点（discovery §6.3）
            let box = observation.boundingBox
            return OCRBlock(
                text: candidate.string,
                rect: NormalizedRect(x: Double(box.minX),
                                     y: Double(1 - box.maxY),
                                     width: Double(box.width),
                                     height: Double(box.height)),
                confidence: Double(candidate.confidence))
        }
    }

    /// 降采样：长边 ≤ 1600px，控制内存与耗时（discovery §6.2）。
    static func downsample(_ cgImage: CGImage, maxLongEdge: CGFloat = 1600) -> CGImage {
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
}

/// 内容哈希（重复检测强指纹，discovery §11.3）。
enum Hashing {
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
