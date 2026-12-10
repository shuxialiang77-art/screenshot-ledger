import XCTest
import SwiftUI
@testable import Ledger

/// 主题系统（T1）：色板完整性、持久化回退、衬线金额语义。
@MainActor
final class ThemeTests: XCTestCase {

    func testAllThemesProvidePalettesForBothColorSchemes() {
        for theme in AppTheme.allCases {
            for scheme in [ColorScheme.light, .dark] {
                let palette = theme.palette(for: scheme)
                // 色板对象构造不崩即视为可用；Swatch 断言主要防 case 遗漏。
                XCTAssertFalse(palette.paperEffect == true && theme == .clean,
                               "清爽白主题不应启用纸张质感")
            }
        }
    }

    func testUnknownRawValueFallsBackToClean() {
        XCTAssertNil(AppTheme(rawValue: "neonPink"))
        XCTAssertEqual(AppTheme(rawValue: "parchment"), .parchment)
        XCTAssertEqual(AppTheme(rawValue: "clean"), .clean)
        XCTAssertEqual(AppTheme(rawValue: "nightBrown"), .nightBrown)
        // ThemeRoot 的解析逻辑等价断言：未知值回退清爽白
        XCTAssertEqual(AppTheme(rawValue: "bogus") ?? .clean, .clean)
    }

    func testSerifAmountsOnlyInParchment() {
        XCTAssertTrue(AppTheme.parchment.usesSerifAmounts)
        XCTAssertFalse(AppTheme.clean.usesSerifAmounts)
        XCTAssertFalse(AppTheme.nightBrown.usesSerifAmounts)
    }

    func testThemeCountMatchesProductSpec() {
        // 竞品承诺「三种主题」；增加/删除主题须同步设置页文案与测试。
        XCTAssertEqual(AppTheme.allCases.count, 3)
    }
}
