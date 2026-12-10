// swift-tools-version:5.10
import PackageDescription

/// LedgerCore：与平台无关的记账业务核心（金额、OCR 解析、聚合、查重）。
/// 仅依赖 Foundation，可在 iOS / macOS / Windows(swift.org 工具链) 上编译与测试。
let package = Package(
    name: "LedgerCore",
    products: [
        .library(name: "LedgerCore", targets: ["LedgerCore"])
    ],
    targets: [
        .target(name: "LedgerCore"),
        .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"])
    ]
)
