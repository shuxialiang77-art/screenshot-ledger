import Foundation

/// 纯 Swift DEFLATE（RFC 1951）解压 + CRC-32（ISO 3309，与 zlib/zip 同款）。
///
/// [Engineering Decision] 读取 xlsx（zip 容器）必须解 deflate。Apple 的 Compression 框架
/// 不属于 Foundation，而 LedgerCore 铁律是纯 Foundation（Windows 工具链也要能编译），
/// 因此按规范自带实现（解码算法与 zlib 参考实现 puff.c 同构：canonical Huffman +
/// LSB-first 位流）。只服务账单导入：单条目 ≤ 几 MB、带硬输出上限（zip 炸弹防护），
/// 不做吞吐优化。
enum Deflate {

    enum DeflateError: Error, Equatable {
        /// 压缩流格式错误（数据损坏）
        case corrupted
        /// 解压输出超过硬上限（zip 炸弹 / 声明大小与实际不符）
        case outputOverflow
    }

    // MARK: CRC-32

    private static let crcTable: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var value = UInt32(index)
            for _ in 0..<8 {
                value = (value & 1) != 0 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1)
            }
            return value
        }
    }()

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var value: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            value = crcTable[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8)
        }
        return value ^ 0xFFFF_FFFF
    }

    // MARK: 位读取（DEFLATE 位流为 LSB-first）

    struct BitReader {
        let bytes: [UInt8]
        var position = 0   // 下一个未读字节下标
        var bitBuffer = 0  // 已读入但未消费的位（LSB = 流中下一位）
        var bitCount = 0

        mutating func bits(_ need: Int) throws -> Int {
            guard need >= 0, need <= 15 else { throw DeflateError.corrupted }
            var value = bitBuffer
            while bitCount < need {
                guard position < bytes.count else { throw DeflateError.corrupted }
                value |= Int(bytes[position]) << bitCount
                position += 1
                bitCount += 8
            }
            bitBuffer = value >> need
            bitCount -= need
            return value & ((1 << need) - 1)
        }

        /// 对齐到下一字节边界（stored 块前）：丢弃不足一字节的零头位。
        mutating func alignToByte() {
            let drop = bitCount % 8
            bitBuffer >>= drop
            bitCount -= drop
        }
    }

    // MARK: canonical Huffman

    struct Huffman {
        private var counts = [Int](repeating: 0, count: 16) // counts[len] = 该长度码字数
        private var symbols = [Int]()                        // 按长度（canonical 顺序）排列的符号

        init(lengths: [Int]) throws {
            for length in lengths where length > 0 {
                guard length <= 15 else { throw DeflateError.corrupted }
                counts[length] += 1
            }
            // 过满检查：各长度码字总数不得超过该长度能表示的空间
            var remaining = 1
            for length in 1...15 {
                remaining <<= 1
                remaining -= counts[length]
                if remaining < 0 { throw DeflateError.corrupted }
            }
            // 不完全码（remaining > 0）宽容：解码遇到未定义位模式时抛错（puff 同策略）
            var offsets = [Int](repeating: 0, count: 16)
            for length in 1..<15 {
                offsets[length + 1] = offsets[length] + counts[length]
            }
            symbols = [Int](repeating: 0, count: lengths.lazy.filter { $0 > 0 }.count)
            var cursor = offsets
            for (symbol, length) in lengths.enumerated() where length > 0 {
                symbols[cursor[length]] = symbol
                cursor[length] += 1
            }
        }

        func decode(_ reader: inout BitReader) throws -> Int {
            var code = 0
            var first = 0
            var index = 0
            for length in 1...15 {
                code |= try reader.bits(1)
                let count = counts[length]
                if code - first < count {
                    return symbols[index + (code - first)]
                }
                index += count
                first = (first + count) << 1
                code <<= 1
            }
            throw DeflateError.corrupted
        }

        // RFC 1951 §3.2.6 固定 Huffman 表
        static let fixedLiterals = try! Huffman(lengths:
            Array(repeating: 8, count: 144)   // 0–143
            + Array(repeating: 9, count: 112) // 144–255
            + Array(repeating: 7, count: 24)  // 256–279
            + Array(repeating: 8, count: 8))  // 280–287
        static let fixedDistances = try! Huffman(lengths: Array(repeating: 5, count: 30))

        // RFC 1951 §3.2.7 码长字母表的传输顺序
        static let codeLengthOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        // §3.2.5 长度/距离基值与附加位
        static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43,
                                51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
        static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
        static let distanceBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385,
                                   513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
        static let distanceExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    }

    // MARK: 主入口

    /// 解压原始 deflate 流（不含 zlib/gzip 头）。`maxOutput` 为硬上限，超过即抛 outputOverflow。
    static func inflate(_ input: [UInt8], maxOutput: Int) throws -> [UInt8] {
        var reader = BitReader(bytes: input)
        var output: [UInt8] = []
        output.reserveCapacity(min(maxOutput, 1 << 20))
        var isFinal = false
        while !isFinal {
            isFinal = try reader.bits(1) == 1
            switch try reader.bits(2) {
            case 0:
                try inflateStored(&reader, &output, maxOutput)
            case 1:
                try inflateCodes(&reader, &output, maxOutput, .fixedLiterals, .fixedDistances)
            case 2:
                let (literals, distances) = try readDynamicTables(&reader)
                try inflateCodes(&reader, &output, maxOutput, literals, distances)
            default:
                throw DeflateError.corrupted // BTYPE=11 保留值
            }
        }
        return output
    }

    /// BTYPE=00：非压缩块（LEN/NLEN + 原始字节）
    private static func inflateStored(_ reader: inout BitReader, _ output: inout [UInt8],
                                      _ maxOutput: Int) throws {
        reader.alignToByte()
        let lengthLow = try reader.bits(8)
        let lengthHigh = try reader.bits(8)
        let nlenLow = try reader.bits(8)
        let nlenHigh = try reader.bits(8)
        let length = lengthLow | (lengthHigh << 8)
        let nlen = nlenLow | (nlenHigh << 8)
        guard length ^ 0xFFFF == nlen else { throw DeflateError.corrupted }
        guard output.count + length <= maxOutput else { throw DeflateError.outputOverflow }
        for _ in 0..<length {
            output.append(UInt8(try reader.bits(8)))
        }
    }

    /// BTYPE=01/10：Huffman 块主体（字面量 + 长度/距离回引）
    private static func inflateCodes(_ reader: inout BitReader, _ output: inout [UInt8],
                                     _ maxOutput: Int, _ literals: Huffman, _ distances: Huffman) throws {
        while true {
            let symbol = try literals.decode(&reader)
            if symbol < 256 {
                guard output.count < maxOutput else { throw DeflateError.outputOverflow }
                output.append(UInt8(symbol))
            } else if symbol == 256 {
                return // 块结束符号
            } else {
                let lengthIndex = symbol - 257
                guard lengthIndex < Huffman.lengthBase.count else { throw DeflateError.corrupted }
                let extraBits = try reader.bits(Huffman.lengthExtra[lengthIndex])
                let length = Huffman.lengthBase[lengthIndex] + extraBits
                let distanceSymbol = try distances.decode(&reader)
                guard distanceSymbol < Huffman.distanceBase.count else { throw DeflateError.corrupted }
                let distanceExtra = try reader.bits(Huffman.distanceExtra[distanceSymbol])
                let distance = Huffman.distanceBase[distanceSymbol] + distanceExtra
                guard distance > 0, distance <= output.count else { throw DeflateError.corrupted }
                guard output.count + length <= maxOutput else { throw DeflateError.outputOverflow }
                for _ in 0..<length {
                    output.append(output[output.count - distance])
                }
            }
        }
    }

    /// BTYPE=10：动态 Huffman 表重建
    private static func readDynamicTables(_ reader: inout BitReader) throws -> (Huffman, Huffman) {
        let literalBase = try reader.bits(5)
        let distanceBase = try reader.bits(5)
        let codeLengthBase = try reader.bits(4)
        let literalCount = literalBase + 257
        let distanceCount = distanceBase + 1
        let codeLengthCount = codeLengthBase + 4
        guard literalCount <= 286, distanceCount <= 30 else { throw DeflateError.corrupted }

        var codeLengths = [Int](repeating: 0, count: 19)
        for index in 0..<codeLengthCount {
            codeLengths[Huffman.codeLengthOrder[index]] = try reader.bits(3)
        }
        let codeLengthTable = try Huffman(lengths: codeLengths)

        var lengths = [Int]()
        lengths.reserveCapacity(literalCount + distanceCount)
        let total = literalCount + distanceCount
        while lengths.count < total {
            let symbol = try codeLengthTable.decode(&reader)
            switch symbol {
            case 0...15:
                lengths.append(symbol)
            case 16: // 重复上一个码长 3–6 次
                guard let previous = lengths.last else { throw DeflateError.corrupted }
                let repeatBase = try reader.bits(2)
                let repeatCount = repeatBase + 3
                guard lengths.count + repeatCount <= total else { throw DeflateError.corrupted }
                lengths.append(contentsOf: repeatElement(previous, count: repeatCount))
            case 17: // 3–10 个 0
                let repeatBase = try reader.bits(3)
                let repeatCount = repeatBase + 3
                guard lengths.count + repeatCount <= total else { throw DeflateError.corrupted }
                lengths.append(contentsOf: repeatElement(0, count: repeatCount))
            case 18: // 11–138 个 0
                let repeatBase = try reader.bits(7)
                let repeatCount = repeatBase + 11
                guard lengths.count + repeatCount <= total else { throw DeflateError.corrupted }
                lengths.append(contentsOf: repeatElement(0, count: repeatCount))
            default:
                throw DeflateError.corrupted
            }
        }
        return (try Huffman(lengths: Array(lengths[0..<literalCount])),
                try Huffman(lengths: Array(lengths[literalCount...])))
    }
}
