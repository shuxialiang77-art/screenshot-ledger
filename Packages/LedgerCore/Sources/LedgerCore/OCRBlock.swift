import Foundation

/// 归一化矩形：坐标原点为图像左上角，取值 0...1（Vision 原生为左下原点，由适配层转换）。
public struct NormalizedRect: Sendable, Hashable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }
    public var right: Double { x + width }
}

/// OCR 文本块：Vision 一行观察结果的平台无关投影。
public struct OCRBlock: Sendable, Hashable {
    public let text: String
    public let rect: NormalizedRect
    /// Vision 识别置信度 0...1。
    public let confidence: Double

    public init(text: String, rect: NormalizedRect, confidence: Double) {
        self.text = text
        self.rect = rect
        self.confidence = max(0, min(1, confidence))
    }

    /// 按 centerY 从上到下排序。
    public static func sortedTopDown(_ blocks: [OCRBlock]) -> [OCRBlock] {
        blocks.sorted { $0.rect.centerY < $1.rect.centerY }
    }

    public static func medianLineHeight(of blocks: [OCRBlock]) -> Double {
        guard !blocks.isEmpty else { return 0.04 }
        let heights = blocks.map(\.rect.height).sorted()
        let mid = heights.count / 2
        return heights.count % 2 == 1 ? heights[mid] : (heights[mid - 1] + heights[mid]) / 2
    }
}
