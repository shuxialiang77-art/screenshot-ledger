import XCTest

/// 主题系统视觉走查（T1）：三主题 × 浅色 + 牛皮纸深色，逐页截图 keepAlways 附件。
/// 主题经 launchArguments 注入 UserDefaults（-selectedAppTheme <raw>）；
/// 系统外观经 XCUIDevice.appearance 切换。供 xcresulttool 导出审查。
final class ThemeWalkthroughUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 走一遍核心页面并截图：首页 / 收支明细 / 账单详情 / 手动记账 / 设置 / 主题选择。
    @MainActor
    private func walkPages(themeName: String, dark: Bool) throws {
        let themeFlag = ["-selectedAppTheme", themeName]
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1"] + themeFlag
        app.launch()

        let prefix = (dark ? "dark" : "light") + "-" + themeName

        // 首页
        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 10), "首页未加载")
        snap(app, prefix + "-1-首页")

        // 收支明细
        app.tabBars.buttons["收支"].firstMatch.tap()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 8), "明细月头未出现")
        snap(app, prefix + "-2-收支明细")

        // 账单详情（点瑞幸咖啡行；牛皮纸下应为小票样式）
        if app.staticTexts["瑞幸咖啡"].firstMatch.waitForExistence(timeout: 5) {
            app.staticTexts["瑞幸咖啡"].firstMatch.tap()
            let detailTitle = app.navigationBars["账单详情"].firstMatch
            let receiptTitle = app.navigationBars["账单详情"].firstMatch
            _ = detailTitle.waitForExistence(timeout: 5) || receiptTitle.waitForExistence(timeout: 2)
            snap(app, prefix + "-3-账单详情")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }

        // 手动记账（DEBUG 路由直达 sheet）
        // 直接用 toolbar + → confirmationDialog → 手动记一笔
        let add = app.buttons["add.menu"].firstMatch
        if add.waitForExistence(timeout: 5) {
            add.tap()
            let manual = app.buttons["手动记一笔"].firstMatch
            if manual.waitForExistence(timeout: 3) {
                manual.tap()
                let amount = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier == 'manual.amount'")).firstMatch
                XCTAssertTrue(amount.waitForExistence(timeout: 6), "手动记账页未出现")
                snap(app, prefix + "-4-手动记账")
                let cancel = app.buttons["取消"].firstMatch
                if cancel.exists && cancel.isHittable { cancel.tap() }
            }
        }

        // 设置 + 主题选择器
        let settingsTab = app.tabBars.buttons["设置"].firstMatch
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 8), "设置 Tab 不存在")
        settingsTab.tap()
        XCTAssertTrue(settingsTab.isSelected, "未切到设置 Tab")
        _ = app.navigationBars["设置"].waitForExistence(timeout: 8)
        snap(app, prefix + "-5-设置")
        let themeRow = app.buttons["主题"].firstMatch
        var scrolled = 0
        while !themeRow.exists && !themeRow.isHittable && scrolled < 4 {
            app.swipeUp()
            scrolled += 1
        }
        XCTAssertTrue(themeRow.waitForExistence(timeout: 4), "主题入口不存在")
        themeRow.tap()
        XCTAssertTrue(app.staticTexts["复古牛皮纸"].firstMatch.waitForExistence(timeout: 6), "主题选择页未出现")
        snap(app, prefix + "-6-主题选择")
    }

    @MainActor
    func testThemeLightClean() throws { try walkPages(themeName: "clean", dark: false) }

    @MainActor
    func testThemeLightParchment() throws { try walkPages(themeName: "parchment", dark: false) }

    @MainActor
    func testThemeLightNightBrown() throws { try walkPages(themeName: "nightBrown", dark: false) }

    @MainActor
    func testThemeDarkParchment() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        try walkPages(themeName: "parchment", dark: true)
    }
}
