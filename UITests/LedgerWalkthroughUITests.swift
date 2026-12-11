import XCTest

/// Stage 15 + UI 改版交互走查（AGENTS.md §3 工作循环的“可交互”版）：
/// 在模拟器上以真实点击 / 手势 / 键盘输入驱动 App，每一步截图为 keepAlways 附件，
/// 供 Mac 侧用 xcresulttool 导出查看。只覆盖应用内元素；
/// 系统相册选择器是独立进程，不在 XCUITest 元素树内，仍走逐屏截图审查。
final class LedgerWalkthroughUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// List 虚拟化：屏幕外的行不在 a11y 树里，先滚动查找（有界，防死循环）。
    @MainActor
    @discardableResult
    func scrollToFind(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 14) -> Bool {
        var swipes = 0
        while !element.exists && swipes < maxSwipes {
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        return element.exists
    }

    /// 滚动到元素**可命中**（isHittable）：贴 Tab Bar 的按钮 exists=true 但点击会被栏吞掉
    /// （Stage 20 坑），必须滚进可视中带再点。
    @MainActor
    @discardableResult
    func scrollToHittable(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 12) -> Bool {
        var swipes = 0
        while swipes < maxSwipes {
            if element.exists && element.isHittable { return true }
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        return element.exists && element.isHittable
    }

    /// 翻到上一月并滚动查找目标行（海底捞等 date(-N) 演示行常落在上月）。
    @MainActor
    @discardableResult
    func findInLastMonth(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 18) -> Bool {
        app.buttons["txn.month.prev"].firstMatch.tap()
        return scrollToFind(element, in: app, maxSwipes: maxSwipes)
    }

    /// 慢速拖动露出行的滑动动作（swipeLeft/Right 的 flick 在 List 行上不可靠）。
    /// direction: "left" = 露出 trailing，"right" = 露出 leading。
    @MainActor
    func revealSwipeActions(on row: XCUIElement, in app: XCUIApplication, direction: String) {
        // 行贴近 Tab Bar 时拖拽会落在栏上——先把行滚进屏幕中带（XCUIElement 是惰性查询，自动重解析）
        if row.exists, row.frame.maxY > app.frame.maxY * 0.82 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        let (fromX, toX): (CGFloat, CGFloat) = direction == "left" ? (0.9, 0.15) : (0.1, 0.85)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: fromX, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: toX, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testWalkthroughTapAndType() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1"]
        app.launch()

        // 1. 首页（新英雄卡：本月净支出 + 预算日均 + 最大分类卡）
        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 10), "首页未加载")
        snap("01-首页")

        // 2. 首页 FAB 展开 → 手动记一笔
        // 注意：FAB 展开 3 秒无操作会自动收回（UI 方案 §3.2），存在后必须立刻点，截图挪到点击后；
        // 查询用 .any 后代匹配——iOS 26 XCUITest 对收起动画中的 SwiftUI 按钮会误报
        // 「Automation type mismatch: Button vs PopUpButton」。
        let fab = app.buttons["add.menu"].firstMatch
        XCTAssertTrue(fab.waitForExistence(timeout: 5), "首页 FAB 不存在")
        fab.tap()
        let manualEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'fab.手动'")).firstMatch
        XCTAssertTrue(manualEntry.waitForExistence(timeout: 5), "FAB 未展开")
        if manualEntry.exists {
            manualEntry.tap()
        } else {
            // 展开菜单 3 秒自动收回的竞态（Stage 12 已知）：查询窗口耗尽窗口期时重开一次再点
            fab.tap()
            XCTAssertTrue(manualEntry.waitForExistence(timeout: 5), "FAB 二次展开失败")
            manualEntry.tap()
        }
        snap("02-FAB展开")

        // 3. 手动记账（T2 数字键盘版）：键盘输金额 → 分类 → 商户 sheet → 保存
        let amount = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'manual.amount'")).firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: 5), "手动记账页未打开")
        for key in ["manual.key.2", "manual.key.5", "manual.key.decimal", "manual.key.5"] {
            app.buttons[key].firstMatch.tap()
        }
        app.buttons["交通"].firstMatch.tap()
        // chips 用 FlowLayout 自动换行，全部可见可点（无需滚动）
        let merchantChip = app.buttons["manual.merchant.chip"].firstMatch
        XCTAssertTrue(merchantChip.waitForExistence(timeout: 5), "商户 chip 不存在")
        merchantChip.tap()
        let merchant = app.textFields["manual.merchant"]
        XCTAssertTrue(merchant.waitForExistence(timeout: 5), "商户 sheet 未打开")
        merchant.tap()
        merchant.typeText("地铁")
        app.buttons["确定"].firstMatch.tap()
        XCTAssertTrue(app.buttons["manual.merchant.chip"].waitForExistence(timeout: 5), "商户 sheet 未关闭")
        snap("03-手动记账-已填写")
        app.buttons["保存"].tap()

        // 4. 切到收支（明细段），应出现新账目（25.50）
        XCTAssertTrue(app.buttons["保存"].waitForNonExistence(timeout: 5), "保存后页面未关闭")
        app.tabBars.buttons["收支"].tap()
        let newAmount = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '25.50'")).firstMatch
        XCTAssertTrue(newAmount.waitForExistence(timeout: 5), "收支明细未见新账目")
        snap("04-收支明细-新账目")

        // 5. 收支 → 展开月历（原「日历」段并入明细）：开关态切换 + 网格出现
        let gridToggle = app.buttons["txn.grid.toggle"].firstMatch
        XCTAssertTrue(gridToggle.waitForExistence(timeout: 5), "月历开关不存在")
        gridToggle.tap()
        XCTAssertEqual(gridToggle.label, "收起月历", "月历未展开")
        let monthTitle = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH '2026年'")).firstMatch
        XCTAssertTrue(monthTitle.waitForExistence(timeout: 5), "月历网格未出现")
        snap("05-收支-月历")

        // 6. 收支 → 图表段（环形图 + 月/年/自定义，原统计页内容）
        app.tabBars.buttons["收支"].tap()
        app.buttons["图表"].firstMatch.tap()
        XCTAssertTrue(app.buttons["自定义"].waitForExistence(timeout: 5), "图表段时间维度分段未出现")
        snap("06-图表")

        // 7. 图表切「年」维度（看完切回「月」，避免状态泄漏到后续步骤）
        let yearSegment = app.buttons["年"].firstMatch
        if yearSegment.exists && yearSegment.isHittable {
            yearSegment.tap()
            XCTAssertTrue(app.staticTexts["每月支出"].waitForExistence(timeout: 5), "年览图未出现")
            snap("07-图表-年览")
            app.buttons["月"].firstMatch.tap()
        }
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5), "设置页未打开")
        snap("08-设置")

        // 8. 回收支明细段：搜索（iOS 26+ 搜索框默认收起，先下滑唤出）
        app.tabBars.buttons["收支"].tap()
        let detailSegment = app.buttons["明细"].firstMatch
        if detailSegment.exists && detailSegment.isHittable { detailSegment.tap() }
        XCTAssertTrue(app.navigationBars["收支"].waitForExistence(timeout: 5))
        app.swipeDown()
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 3) {
            // 下滑手势偶发未唤出收起态搜索框（负载下竞态）：再试一次
            app.swipeDown()
            XCTAssertTrue(search.waitForExistence(timeout: 5), "下滑后搜索框仍未出现")
        }
        search.tap()
        search.typeText("瑞幸")
        XCTAssertTrue(app.staticTexts["瑞幸咖啡"].waitForExistence(timeout: 5), "搜索未命中演示商户")
        snap("09-收支明细-搜索命中")
        // 收起搜索键盘（系统语言为英文时按钮是 Close；中文是取消）。
        // 键盘弹着切 Tab 会被拦截（2026-09-23 走查实测：停在流水页导致后续断言失败）。
        for label in ["Close", "取消"] {
            let btn = app.buttons[label].firstMatch
            if btn.exists && btn.isHittable {
                btn.tap()
                break
            }
        }
        app.swipeDown()

        // 9.5 新页面走查（docs/03）：我的账户 / 分类管理 / 流水筛选 sheet / 转账模式
        app.tabBars.buttons["设置"].tap()
        let accountsLink = app.buttons["我的账户"].firstMatch
        if !accountsLink.exists { app.swipeUp() }
        XCTAssertTrue(accountsLink.waitForExistence(timeout: 5), "设置页未见「我的账户」入口")
        accountsLink.tap()
        XCTAssertTrue(app.navigationBars["我的账户"].waitForExistence(timeout: 5), "我的账户页未打开")
        XCTAssertTrue(app.staticTexts["净资产"].waitForExistence(timeout: 5), "净资产卡未出现")
        snap("12-我的账户")
        app.navigationBars.buttons.firstMatch.tap() // 返回

        let categoriesLink = app.buttons["分类管理"].firstMatch
        if !categoriesLink.exists { app.swipeUp() }
        XCTAssertTrue(categoriesLink.waitForExistence(timeout: 5), "设置页未见「分类管理」入口")
        categoriesLink.tap()
        XCTAssertTrue(app.buttons["新建分类"].waitForExistence(timeout: 5), "分类管理页未打开")
        snap("13-分类管理")
        app.navigationBars.buttons.firstMatch.tap() // 返回

        app.tabBars.buttons["收支"].tap()
        let listSegment2 = app.buttons["明细"].firstMatch
        if listSegment2.exists && listSegment2.isHittable { listSegment2.tap() }
        let filterButton = app.buttons["筛选（已启用）"].firstMatch
        let filterIdle = app.buttons["筛选"].firstMatch
        let target = filterButton.exists ? filterButton : filterIdle
        XCTAssertTrue(target.waitForExistence(timeout: 5), "收支明细未见筛选按钮")
        target.tap()
        XCTAssertTrue(app.navigationBars["筛选"].waitForExistence(timeout: 5), "筛选 sheet 未打开")
        snap("14-筛选")
        app.buttons["确定"].firstMatch.tap()

        // 转账模式（手动记账页切「转账」段 + 资产页直达入口二选一，走页内切换最稳）
        app.buttons["add.menu"].firstMatch.tap()
        app.buttons["手动记一笔"].firstMatch.tap()
        let transferSegment = app.buttons["转账"].firstMatch
        XCTAssertTrue(transferSegment.waitForExistence(timeout: 5), "手动记账页未见「转账」分段")
        transferSegment.tap()
        XCTAssertTrue(app.staticTexts["从"].waitForExistence(timeout: 5), "转账模式未出现转出账户行")
        snap("15-转账模式")
        app.buttons["取消"].firstMatch.tap()
        // A8（2026-12-11 交互审查）：切过类型 = 有改动，取消先弹放弃确认（与改金额同规则）
        let discard = app.buttons["放弃更改"].firstMatch
        if discard.waitForExistence(timeout: 2) { discard.tap() }

        // 9. 设置 → 快捷指令设置：两条路线卡 + 步骤 5 快速版（滑到底验证长文案排版）
        app.tabBars.buttons["设置"].tap()
        let guideLink = app.buttons["快捷指令设置"].firstMatch
        // 设置页本轮新增「我的账户/分类管理」入口后，目标行可能被挤出首屏：滚动直到出现。
        var tries = 0
        while !(guideLink.exists && guideLink.isHittable) && tries < 4 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(guideLink.waitForExistence(timeout: 5), "设置页未见快捷指令入口")
        guideLink.tap()
        XCTAssertTrue(app.staticTexts["两条路线，都只需装配一次"].waitForExistence(timeout: 5),
                      "快捷指令指引页未打开")
        snap("10-快捷指令指引-顶部")
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["快速版：截屏 → 跳进 App 自动识别（推荐先配这条）"].exists
                      || app.staticTexts["进阶：横幅确认（不打开 App，全程留在付款页）"].exists,
                      "指引页未滚动到步骤 4/5 区域")
        snap("11-快捷指令指引-快速版")
    }

    /// Stage 19 信息架构规则回归（Arena R1 P1-2）：
    /// ① 首页「全部」→ 收支 Tab + 明细段；② 明细↔日历月份同步；
    /// ③ 首页切月 → 图表月份同步（statsMonthOffset 共享）。
    @MainActor
    func testArchitectureRules() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1"]
        app.launch()

        // ① 首页愿望清单（Stage 30 起在集合滑动区第三页）：先切到愿望页再点行 → 详情页
        let wishTab = app.buttons["home.collection.tab.wish"]
        XCTAssertTrue(wishTab.waitForExistence(timeout: 10), "首页集合页签不存在")
        wishTab.tap()
        let wishRow = app.buttons["wish.row"].firstMatch
        XCTAssertTrue(wishRow.waitForExistence(timeout: 10), "首页未见愿望行")
        wishRow.tap()
        XCTAssertTrue(app.buttons["wish.detail.deposit"].waitForExistence(timeout: 5),
                      "愿望详情页未打开")
        app.navigationBars.buttons.firstMatch.tap() // 返回首页

        // ①b 收支 Tab 直达明细段（原「全部」按钮跳转路径已被 Tab 直达取代）
        let transactionsTab = app.tabBars.buttons["收支"]
        XCTAssertTrue(transactionsTab.waitForExistence(timeout: 5), "收支 Tab 不存在")
        transactionsTab.tap()
        XCTAssertTrue(transactionsTab.isSelected, "收支 Tab 未选中")
        let detailSegment = app.buttons["明细"].firstMatch
        XCTAssertTrue(detailSegment.waitForExistence(timeout: 5), "收支页分段不存在")
        XCTAssertTrue(detailSegment.isSelected, "默认落在明细段")

        // ② 明细切月 → 展开月历（月份不得被改变）→ 点月头回当月
        app.buttons["txn.month.prev"].firstMatch.tap()
        let detailMonth = app.buttons["txn.month.header"].firstMatch.label
        XCTAssertEqual(detailMonth, previousMonthTitle(), "明细切月后月头不符")
        app.buttons["txn.grid.toggle"].firstMatch.tap()
        XCTAssertEqual(app.buttons["txn.grid.toggle"].firstMatch.label, "收起月历", "月历未展开")
        XCTAssertEqual(app.buttons["txn.month.header"].firstMatch.label, previousMonthTitle(),
                       "展开月历不应改变月份")
        app.buttons["txn.month.header"].firstMatch.tap() // 月头点击 = 回当月
        XCTAssertEqual(app.buttons["txn.month.header"].firstMatch.label, currentMonthTitle(),
                       "点月头未回到当月")
        app.buttons["txn.grid.toggle"].firstMatch.tap() // 收起月历

        // ③ 首页切月 → 图表同月
        app.tabBars.buttons["首页"].tap()
        let monthMenu = app.buttons["home.monthMenu"]
        XCTAssertTrue(monthMenu.waitForExistence(timeout: 5), "首页月份菜单不存在")
        monthMenu.tap()
        let option = app.buttons[previousMonthTitle()].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "月份菜单未展开")
        option.tap()
        app.tabBars.buttons["收支"].tap()
        app.buttons["图表"].firstMatch.tap()
        let statsHeader = app.staticTexts["stats.month.header"].firstMatch
        XCTAssertTrue(statsHeader.waitForExistence(timeout: 5), "图表月头未出现")
        XCTAssertEqual(statsHeader.label, previousMonthTitle(), "首页→图表月份不同步")

        // 收尾：恢复「本月」。statsMonthOffset 是 @AppStorage 持久化全局态，
        // 不复位会让后续测试（断言「本月净支出」）在启动时看到「N月净支出」而误报。
        app.tabBars.buttons["首页"].tap()
        app.buttons["home.monthMenu"].firstMatch.tap()
        let currentOption = app.buttons["本月"].firstMatch
        XCTAssertTrue(currentOption.waitForExistence(timeout: 5), "月份菜单未展开")
        currentOption.tap()
        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 5),
                      "未恢复本月视图")
    }

    /// 愿望清单关键路径（Stage 26）：创建愿望 → 快速省入 → 进度推进 → 删除记录回退。
    /// 基于 -resetDemoData 的演示愿望（不依赖空态）；金额输入走自定义键盘 identifier 精确点击。
    @MainActor
    func testWishCreateDepositAndRevert() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1"]
        app.launch()

        // 创建新愿望「新相机」目标 ¥3,000（Stage 32：页签行「+」移入「更多 ›」的愿望列表页）
        let wishTab = app.buttons["home.collection.tab.wish"]
        XCTAssertTrue(wishTab.waitForExistence(timeout: 10), "首页集合页签不存在")
        wishTab.tap()
        let more = app.buttons["wish.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "愿望页未见「更多 ›」入口")
        more.tap()
        let add = app.buttons["wish.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "愿望列表页未见添加入口")
        add.tap()
        let nameField = app.textFields["wish.create.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "创建页未打开")
        nameField.tap()
        nameField.typeText("新相机")
        // 名称聚焦时自定义键盘被隐藏（Stage 28）：按 return 收起系统键盘让它回来再点金额键。
        nameField.typeText("\n")
        for key in ["3", "0", "0", "0"] {
            app.buttons["manual.key.\(key)"].firstMatch.tap()
        }
        app.buttons["wish.create.complete"].firstMatch.tap()

        // 新愿望行出现（行 label = 名称+进度摘要），点行尾「+」快速省入 ¥100
        let newRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '新相机'")).firstMatch
        XCTAssertTrue(newRow.waitForExistence(timeout: 5), "新愿望行未出现")
        // 快速存入按钮与行按钮是兄弟节点：按同屏 Y 坐标定位新相机行尾的「+」
        let quicks = app.buttons.matching(identifier: "wish.deposit.quick")
        var quick: XCUIElement?
        for index in 0..<quicks.count {
            let candidate = quicks.element(boundBy: index)
            if candidate.exists, abs(candidate.frame.midY - newRow.frame.midY) < 40 {
                quick = candidate
                break
            }
        }
        let quickButton = try XCTUnwrap(quick, "行尾快速省入按钮不存在")
        quickButton.tap()
        for key in ["1", "0", "0"] {
            app.buttons["manual.key.\(key)"].firstMatch.tap()
        }
        app.buttons["wish.deposit.complete"].firstMatch.tap()
        let depositedRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS '已省 100.00 元'")).firstMatch
        XCTAssertTrue(depositedRow.waitForExistence(timeout: 5), "省入后进度未推进到 100")

        // 详情页删除这笔省入 → 回到无记录空态文案
        depositedRow.tap()
        let deleteDeposit = app.buttons["wish.deposit.delete"].firstMatch
        XCTAssertTrue(deleteDeposit.waitForExistence(timeout: 5), "详情页未见省入记录")
        deleteDeposit.tap()
        let confirm = app.buttons["删除记录"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "删除确认未弹出")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["还没有省入。少喝一杯奶茶、少打一次车，回来点「记一笔省入」。"]
                        .waitForExistence(timeout: 5), "删除记录后未回到空记录态")
    }

    /// 首页集合滑动区（Stage 30）：三页签可切；专项页 → 全部专项；日常页默认选中。
    @MainActor
    func testHomeCollectionsTabsSwitch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1"]
        app.launch()
        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 10), "首页未加载")

        // 默认在日常开销页：页签选中态 + 日常卡入口可见
        let dailyOpen = app.buttons["home.collection.daily.open"]
        XCTAssertTrue(dailyOpen.waitForExistence(timeout: 5), "日常开销卡未出现")

        // 切到专项页：演示里有进行中的演唱会
        app.buttons["home.collection.tab.special"].firstMatch.tap()
        let specialRow = app.buttons["collection.row.0"]
        XCTAssertTrue(specialRow.waitForExistence(timeout: 5), "专项页未见专项行")
        let allEntry = app.buttons["collection.all"]
        XCTAssertTrue(allEntry.waitForExistence(timeout: 5), "全部专项入口不存在")
        allEntry.tap()
        XCTAssertTrue(app.buttons["col.all.row"].firstMatch.waitForExistence(timeout: 5), "全部专项页未打开")
        app.navigationBars.buttons.firstMatch.tap()

        // 愿望页有演示愿望；页签行右侧是「更多 ›」（Stage 32）
        app.buttons["home.collection.tab.wish"].firstMatch.tap()
        XCTAssertTrue(app.buttons["wish.row"].firstMatch.waitForExistence(timeout: 5), "愿望页未见愿望行")

        // 回到日常页：日常卡入口仍在
        app.buttons["home.collection.tab.daily"].firstMatch.tap()
        XCTAssertTrue(dailyOpen.waitForExistence(timeout: 5), "切回日常页失败")
    }

    /// Stage 19 调试路由兼容（Arena R1 P1-2 ④）：-tab stats 落到收支·图表。
    @MainActor
    func testDebugRouteStatsLandsOnCharts() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "stats"]
        app.launch()
        let chartsSegment = app.buttons["图表"].firstMatch
        XCTAssertTrue(chartsSegment.waitForExistence(timeout: 10), "收支页分段未出现")
        XCTAssertTrue(chartsSegment.isSelected, "-tab stats 未落到图表段")
        XCTAssertTrue(app.tabBars.buttons["收支"].isSelected, "-tab stats 未切到收支 Tab")
    }

    /// 图表点击下钻（2026-12-01 交互改版）：图例 chip / 环形扇区 → 分类下钻，
    /// 日柱 → 当日明细，年柱 → 当月明细（RangeDrillDownView）。
    @MainActor
    func testChartTapDrilldown() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "stats"]
        app.launch()

        let chartsSegment = app.buttons["图表"].firstMatch
        XCTAssertTrue(chartsSegment.waitForExistence(timeout: 10), "收支页分段未出现")
        // statsTimeScope 是 @AppStorage 持久化的：开头强制落「月」（不受此前运行残留影响），
        // 结尾也切回「月」，避免毒化后续用例（先例：testWalkthroughTapAndType 第 7 步）。
        app.buttons["月"].firstMatch.tap()

        func assertPushed(_ message: String) {
            XCTAssertTrue(app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS '合计 ·'")).firstMatch.waitForExistence(timeout: 5),
                          message)
        }
        // 返回：推入后根栈导航栏（含图表段的「心情记录」等前导按钮）仍在元素树里，
        // firstMatch 会抓错——优先按「收支」标签找返回键，兜底左缘滑动手势。
        func goBack() {
            let back = app.navigationBars.buttons
                .matching(NSPredicate(format: "label CONTAINS '收支'")).firstMatch
            if back.exists && back.isHittable {
                back.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
            }
        }

        // 1. 图例 chip → 分类下钻（标题含分类名）
        let donutCard = app.otherElements["stats.donut.card"].firstMatch
        XCTAssertTrue(donutCard.waitForExistence(timeout: 5), "环形图卡片不在 a11y 树")
        let legendChip = donutCard.buttons.firstMatch
        XCTAssertTrue(legendChip.waitForExistence(timeout: 5), "图例 chips 不存在")
        let categoryName = legendChip.label.components(separatedBy: "，").first ?? legendChip.label
        legendChip.tap()
        assertPushed("点图例未进分类下钻")
        // 推入后根栈导航栏仍在元素树里，firstMatch 可能抓到它——直接按标题文本查。
        XCTAssertTrue(app.navigationBars.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", categoryName)).firstMatch.waitForExistence(timeout: 5),
                      "下钻分类不匹配（期望 \(categoryName)）")
        goBack()

        // 2. 环形扇区（环带顶部，12 点方向起是占比最大的分类）→ 分类下钻
        donutCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        assertPushed("点环形扇区未进分类下钻")
        goBack()

        // 3. 日柱 → 当日明细（卡片下半常贴着 Tab Bar，先上滑滚进屏幕中带再点）
        let dailyCard = app.otherElements["stats.daily.card"].firstMatch
        XCTAssertTrue(dailyCard.waitForExistence(timeout: 5), "每日支出卡不存在")
        app.swipeUp()
        dailyCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        assertPushed("点日柱未进当日明细")
        goBack()

        // 4. 年柱 → 当月明细
        let yearSegment = app.buttons["年"].firstMatch
        XCTAssertTrue(yearSegment.waitForExistence(timeout: 5), "年维度分段不存在")
        yearSegment.tap()
        let yearCard = app.otherElements["stats.year.card"].firstMatch
        XCTAssertTrue(yearCard.waitForExistence(timeout: 5), "每月支出卡不存在")
        yearCard.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55)).tap()
        assertPushed("点年柱未进当月明细")
        snap("09-图表点击下钻")
        goBack()

        // 恢复「月」维度：时间档是持久化状态，别把「年」泄漏给后续用例。
        app.buttons["月"].firstMatch.tap()
    }

    /// 图表改版逐屏截图（2026-12-01）：三档时间维度 + 三个下钻落点页 + 自定义区间重启持久化。
    @MainActor
    func testChartRevampScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "stats",
                               "-customRange", "2026-11-20:2026-12-20"]
        app.launch()

        func goBack() {
            let back = app.navigationBars.buttons
                .matching(NSPredicate(format: "label CONTAINS '收支'")).firstMatch
            if back.exists && back.isHittable {
                back.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
            }
        }
        func assertPushed(_ app: XCUIApplication, _ message: String) {
            XCTAssertTrue(app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS '合计 ·'")).firstMatch.waitForExistence(timeout: 5),
                          message)
        }

        XCTAssertTrue(app.buttons["月"].firstMatch.waitForExistence(timeout: 10), "图表段未出现")
        app.buttons["月"].firstMatch.tap()
        let donut = app.otherElements["stats.donut.card"].firstMatch
        XCTAssertTrue(donut.waitForExistence(timeout: 5), "环形图卡不存在")
        snap("S1-月览-环形+日柱")

        // 图例 → 分类下钻
        let chip = donut.buttons.firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "图例 chips 不存在")
        chip.tap()
        assertPushed(app, "图例未进分类下钻")
        snap("S2-分类下钻")
        goBack()

        // 日柱 → 当日明细
        app.swipeUp()
        let daily = app.otherElements["stats.daily.card"].firstMatch
        XCTAssertTrue(daily.waitForExistence(timeout: 5), "每日支出卡不存在")
        daily.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        assertPushed(app, "日柱未进当日明细")
        snap("S3-当日明细")
        goBack()

        // 年览（月柱 + 新增环形）→ 年柱 → 当月明细
        app.buttons["年"].firstMatch.tap()
        let yearCard = app.otherElements["stats.year.card"].firstMatch
        XCTAssertTrue(yearCard.waitForExistence(timeout: 5), "年览月柱卡不存在")
        snap("S4-年览-月柱+环形")
        yearCard.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55)).tap()
        assertPushed(app, "年柱未进当月明细")
        snap("S5-当月明细")
        goBack()
        app.buttons["月"].firstMatch.tap()

        // 自定义（-customRange 路由预置 11-20 ~ 12-20）
        app.buttons["自定义"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '12月20日'")).firstMatch.waitForExistence(timeout: 5),
                      "自定义路由未生效")
        snap("S6-自定义-预置区间")

        // 杀掉重启（无路由）→ 区间必须保留（@AppStorage 持久化）
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "stats"]
        relaunched.launch()
        XCTAssertTrue(relaunched.buttons["自定义"].firstMatch.waitForExistence(timeout: 10), "重启后图表段未出现")
        relaunched.buttons["自定义"].firstMatch.tap()
        XCTAssertTrue(relaunched.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '12月20日'")).firstMatch.waitForExistence(timeout: 5),
                      "重启后自定义区间未保留")
        snap("S7-自定义-重启后保留")
    }

    /// DEBUG 路由回归：-show import 直达账单导入页（2026-11-13 主题和谐度轮新增路由）。
    /// 断言路由解析 → ImportView 实际呈现（导航标题 + 三个表单行 identifier）。
    @MainActor
    func testDebugRouteImportShowsImportView() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-show", "import"]
        app.launch()
        XCTAssertTrue(app.navigationBars["账单导入"].waitForExistence(timeout: 10), "-show import 未呈现账单导入页")
        XCTAssertTrue(app.otherElements["import.source"].waitForExistence(timeout: 5)
                      || app.buttons["import.source"].waitForExistence(timeout: 5)
                      || app.staticTexts["import.source"].exists, "导入来源行未出现")
        XCTAssertTrue(app.buttons["import.file"].exists || app.otherElements["import.file"].exists, "文件路径行未出现")
    }

    // MARK: - 收支明细空态回归（2026-10-26 用户实报：拼音没拼完页面就锁死）
    //
    // 根因：结果为空时整个 List（含 .searchable、月头、「回到当月」「查看整月」）被换成空态视图，
    // 搜索栏随之卸载而 searchText 留在父视图，页面再也回不来。四个空态入口都要验证
    // 「空态出现 → 恢复按钮仍在 → 点击后内容真的恢复」，只断言空态文字出现是不够的。

    /// ① 搜索无结果：搜索栏必须仍在，「回到当月」可点且恢复列表。
    @MainActor
    func testSearchEmptyStateRecovers() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        let monthHeader = app.buttons["txn.month.header"].firstMatch
        XCTAssertTrue(monthHeader.waitForExistence(timeout: 10), "明细月头未出现")

        app.swipeDown()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "下滑后搜索框未出现")
        search.tap()
        search.typeText("zzzz")
        XCTAssertTrue(app.staticTexts["没有找到相关账目"].waitForExistence(timeout: 5), "搜索空态未出现")
        XCTAssertTrue(search.exists, "空态出现后搜索栏必须仍在（锁死 bug 的核心断言）")
        snap("e1-搜索空态-搜索栏仍在")

        let back = app.buttons["txn.global.clear"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 3), "「回到当月」按钮未见")
        back.tap()
        XCTAssertTrue(monthHeader.waitForExistence(timeout: 5), "点「回到当月」后月头未恢复")
        XCTAssertTrue(app.staticTexts["瑞幸咖啡"].waitForExistence(timeout: 5), "清空搜索后列表未恢复")
        XCTAssertFalse(app.staticTexts["没有找到相关账目"].exists, "恢复后空态仍在")
        for label in ["Close", "取消"] {
            let btn = app.buttons[label].firstMatch
            if btn.exists && btn.isHittable { btn.tap(); break }
        }
    }

    /// ② 搜索无结果时切「图表」再切回：searchText 在父视图不会清空，明细必须仍可恢复。
    @MainActor
    func testSearchEmptyStateSurvivesSegmentSwitch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10))

        app.swipeDown()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "下滑后搜索框未出现")
        search.tap()
        search.typeText("zzzz")
        XCTAssertTrue(app.staticTexts["没有找到相关账目"].waitForExistence(timeout: 5), "搜索空态未出现")
        search.typeText("\n") // 键盘「搜索」键：收键盘、保留搜索词（键盘弹着切段会被拦）

        app.buttons["图表"].firstMatch.tap()
        XCTAssertTrue(app.buttons["自定义"].waitForExistence(timeout: 5), "未切到图表段")
        app.buttons["明细"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["没有找到相关账目"].waitForExistence(timeout: 5), "切回明细后空态丢失")
        let back = app.buttons["txn.global.clear"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 3), "切回明细后「回到当月」未见")
        back.tap()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 5), "切段后无法恢复月头")
        XCTAssertTrue(app.staticTexts["瑞幸咖啡"].waitForExistence(timeout: 5), "切段后列表未恢复")
    }

    /// ③ 月历选「无记录」日 →「查看整月」仍在且恢复；④ 连续切到空月 → 月头 / 「今天」仍在且回当月。
    @MainActor
    func testCalendarAndMonthEmptyStatesRecover() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        let monthHeader = app.buttons["txn.month.header"].firstMatch
        XCTAssertTrue(monthHeader.waitForExistence(timeout: 10), "明细月头未出现")

        // 上月演示数据只有房租(1 日)/iCloud(15 日)，随便一个「无记录」日都是过去日、可点
        app.buttons["txn.month.prev"].firstMatch.tap()
        XCTAssertEqual(monthHeader.label, previousMonthTitle(), "未切到上月")
        app.buttons["txn.grid.toggle"].firstMatch.tap()
        let emptyDay = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '无记录'")).firstMatch
        XCTAssertTrue(emptyDay.waitForExistence(timeout: 5), "上月月历没有「无记录」日（演示数据变了？）")
        emptyDay.tap()
        // 心情打卡条（T6）加在日汇总卡下方，把空态推出懒加载视口——滚动查找
        let emptyState = app.staticTexts["这天没有账目"]
        var emptySwipes = 0
        while !emptyState.exists && emptySwipes < 5 {
            app.swipeUp(velocity: .fast)
            emptySwipes += 1
        }
        XCTAssertTrue(emptyState.waitForExistence(timeout: 5), "选中空日未出现空态")
        snap("e2-空日-查看整月仍在")
        let clearDay = app.buttons["txn.dayFilter.clear"].firstMatch
        // 「查看整月」在空态上方的日汇总卡里，滚下去后可能出视口，滚回来找
        var clearSwipes = 0
        while !clearDay.exists && clearSwipes < 5 {
            app.swipeDown(velocity: .fast)
            clearSwipes += 1
        }
        XCTAssertTrue(clearDay.waitForExistence(timeout: 3), "「查看整月」按钮未见（旧 bug：随列表一起消失）")
        clearDay.tap()
        // 月头在 List 内容里，滚动断言前先把header滚回视口（懒加载回收会丢元素）
        var headerSwipes = 0
        while !monthHeader.exists && headerSwipes < 6 {
            app.swipeDown(velocity: .fast)
            headerSwipes += 1
        }
        XCTAssertTrue(app.staticTexts["这天没有账目"].waitForNonExistence(timeout: 5), "点「查看整月」后未回整月")
        XCTAssertEqual(monthHeader.label, previousMonthTitle(), "查看整月不应改变月份")
        app.buttons["txn.grid.toggle"].firstMatch.tap() // 收起月历

        // 演示数据最早只到 3 个月前（房租补账），有界地往前翻直到空月
        let emptyMonth = app.staticTexts["这个月没有账目"]
        var taps = 0
        while !emptyMonth.exists && taps < 8 {
            app.buttons["txn.month.prev"].firstMatch.tap()
            _ = emptyMonth.waitForExistence(timeout: 1.5)
            taps += 1
        }
        XCTAssertTrue(emptyMonth.exists, "翻了 \(taps) 个月仍未遇到空月（演示数据范围变了？）")
        XCTAssertTrue(app.buttons["txn.month.prev"].firstMatch.exists, "空月下月头 ‹ 消失")
        snap("e3-空月-月头仍在")
        let today = app.buttons["txn.month.today"].firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 3), "空月下「今天」按钮未见")
        today.tap()
        XCTAssertEqual(monthHeader.label, currentMonthTitle(), "点「今天」未回当月")
        XCTAssertTrue(app.staticTexts["瑞幸咖啡"].waitForExistence(timeout: 5), "回当月后列表未恢复")
    }

    /// T3 日历账单条：点条上日期只看该日（汇总卡出现）→ 再点同日取消过滤；
    /// 选中非今天 →「回到今天」出现，点击回本月、清过滤。
    @MainActor
    func testDayStripFilterAndReturn() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        let monthHeader = app.buttons["txn.month.header"].firstMatch
        XCTAssertTrue(monthHeader.waitForExistence(timeout: 10), "明细月头未出现")

        // 上月 1 日有定期「房租」（dayOfMonth: 1，确定存在）
        app.buttons["txn.month.prev"].firstMatch.tap()
        XCTAssertEqual(monthHeader.label, previousMonthTitle(), "未切到上月")
        let rentDay = app.buttons["txn.daystrip.1"].firstMatch
        XCTAssertTrue(rentDay.waitForExistence(timeout: 5), "日历账单条未见上月 1 日")
        rentDay.tap()
        let summaryCard = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '总笔数'")).firstMatch
        XCTAssertTrue(summaryCard.waitForExistence(timeout: 5), "选中日未出现当日汇总卡")
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '房租'")).firstMatch
            .waitForExistence(timeout: 5), "选中 1 日未见房租")
        snap("t3-日历条-选中日-汇总卡")

        // 再点同一天 = 取消日过滤，回整月
        app.buttons["txn.daystrip.1"].firstMatch.tap()
        XCTAssertTrue(summaryCard.waitForNonExistence(timeout: 5), "再次点击未取消日过滤")

        // 选中非今天的无记录日（上月 5 日无演示数据）→ 零值卡 + 空态 +「回到今天」
        let emptyDay = app.buttons["txn.daystrip.5"].firstMatch
        XCTAssertTrue(emptyDay.waitForExistence(timeout: 5), "日历账单条未见上月 5 日")
        emptyDay.tap()
        XCTAssertTrue(app.staticTexts["这天没有账目"].waitForExistence(timeout: 5), "空日空态未出现")
        let backToday = app.buttons["txn.month.today"].firstMatch
        XCTAssertTrue(backToday.waitForExistence(timeout: 3), "选中非今天后「回到今天」未见")
        XCTAssertTrue(summaryCard.waitForExistence(timeout: 3), "空日也应显示零值汇总卡")
        backToday.tap()
        XCTAssertEqual(monthHeader.label, currentMonthTitle(), "「回到今天」未回本月")
        XCTAssertTrue(app.staticTexts["这天没有账目"].waitForNonExistence(timeout: 5), "「回到今天」未清除日过滤")
        XCTAssertTrue(summaryCard.waitForNonExistence(timeout: 5), "清除日过滤后汇总卡仍在")
        XCTAssertTrue(app.staticTexts["瑞幸咖啡"].waitForExistence(timeout: 5), "回本月后列表未恢复")

        // ⑥ 本月选中非今天（昨天）→「回到今天」也出现（monthOffset=0 的第二条路径）
        let cal = Calendar.current
        let sameMonth: (Date, Date) -> Bool = { a, b in
            let x = cal.dateComponents([.year, .month], from: a)
            let y = cal.dateComponents([.year, .month], from: b)
            return x.year == y.year && x.month == y.month
        }
        let yesterday = cal.date(byAdding: .day, value: -1, to: Date())!
        if sameMonth(yesterday, Date()) {
            let yesterdayCell = app.buttons["txn.daystrip.\(cal.component(.day, from: yesterday))"].firstMatch
            XCTAssertTrue(yesterdayCell.waitForExistence(timeout: 5), "日历账单条未见昨日格")
            yesterdayCell.tap()
            XCTAssertTrue(backToday.waitForExistence(timeout: 3), "本月选中非今天后「回到今天」未见")
            backToday.tap()
            XCTAssertTrue(summaryCard.waitForNonExistence(timeout: 5), "本月「回到今天」未清除日过滤")
        }

        // ⑦ 未来日点击不产生选中（不可选）
        let futureDay = cal.date(byAdding: .day, value: 3, to: Date())!
        if sameMonth(futureDay, Date()) {
            let futureCell = app.buttons["txn.daystrip.\(cal.component(.day, from: futureDay))"].firstMatch
            XCTAssertTrue(futureCell.waitForExistence(timeout: 5), "日历账单条未见未来格")
            futureCell.tap()
            XCTAssertFalse(summaryCard.exists, "点击未来日不应产生日过滤")
        }

        // ⑧ 月历 ↔ 日历条同步：选 1 日后（无论从月历还是日历条点入），条上 1 日应为选中态
        app.buttons["txn.grid.toggle"].firstMatch.tap()
        let day1Label = "\(cal.component(.month, from: Date()))月1日"
        let anyDay1 = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", day1Label)).firstMatch
        XCTAssertTrue(anyDay1.waitForExistence(timeout: 5), "月历/日历条未见 1 日格")
        anyDay1.tap() // 月历格与条格点击语义一致（都设 selectedDay = 1 日），命中最前者即可
        let stripDay1 = app.buttons["txn.daystrip.1"].firstMatch
        XCTAssertTrue(stripDay1.waitForExistence(timeout: 3), "日历条 1 日格消失")
        XCTAssertTrue(stripDay1.isSelected, "选中 1 日后日历条未同步选中态")
    }

    /// T5 账单处理：长按进批量模式 → 再点选一行 → 删除 2 笔 → 列表减少且恢复入口仍在。
    @MainActor
    func testBatchDeleteLongPress() throws {
        let app = XCUIApplication()
        // -resetDemoData：每轮重新播种，测试间数据互不污染
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        let monthHeader = app.buttons["txn.month.header"].firstMatch
        XCTAssertTrue(monthHeader.waitForExistence(timeout: 10), "明细月头未出现")

        // 定期「房租」当月 1 日必存在，但月初的行在屏幕外 → 先滚动查找
        let rentRow = app.staticTexts["房租"].firstMatch
        XCTAssertTrue(scrollToFind(rentRow, in: app), "未见房租行")
        // 长按行弹 contextMenu →「选择多笔」进入批量模式
        rentRow.press(forDuration: 0.8)
        let menuItem = app.buttons["选择多笔"].firstMatch
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5), "长按未弹出选择菜单")
        menuItem.tap()
        let deleteButton = app.buttons["txn.batch.delete"].firstMatch
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5), "未进入批量模式")

        // 编辑态点第二行 = 追加选中（瑞幸 = 今天，在列表顶部，滚回顶部）
        let luckinRow = app.staticTexts["瑞幸咖啡"].firstMatch
        var downs = 0
        while !luckinRow.exists && downs < 8 {
            app.swipeDown(velocity: .fast)
            downs += 1
        }
        XCTAssertTrue(luckinRow.waitForExistence(timeout: 3), "未见瑞幸行")
        luckinRow.tap()
        XCTAssertTrue(deleteButton.label.contains("2"), "未选中 2 行（\(deleteButton.label)）")

        deleteButton.tap()
        let confirm = app.buttons["删除 2 笔"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "确认对话框未出现")
        confirm.tap()

        let toast = app.staticTexts["txn.batch.toast"].firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "未出现删除反馈")
        // 删掉今天的瑞幸后「回到今天」本就隐藏（monthOffset=0 且无日过滤）——断言页面结构完好即可。
        // List 虚拟化坑（2026-11-18）：删除时视口停在列表中部（为找房租滚到了 11月1日），
        // 月头行的「月历开关」在视口外根本不在元素树里——先滚回顶部再断言。
        let gridToggle = app.buttons["txn.grid.toggle"].firstMatch
        var ups = 0
        while !gridToggle.exists && ups < 8 {
            app.swipeDown(velocity: .fast)
            ups += 1
        }
        XCTAssertTrue(gridToggle.exists, "删除后页面结构损坏")
        snap("t5-批量删除-完成")
    }

    /// T5 账单处理：滑动报销标记往返（取消 → 徽标消失 → 再标回 → 徽标出现）。
    @MainActor
    func testReimburseSwipeToggle() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10))

        // 演示数据里海底捞自带「可报销」标记（date(-10) = 上月）
        let targetRow = app.staticTexts["海底捞"].firstMatch
        XCTAssertTrue(findInLastMonth(targetRow, in: app), "上月未找到海底捞行")
        // 初始徽标在（行内容会被合并进 NavigationLink button 的 label——用任意元素 label CONTAINS）
        let badge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '可报销'")).firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "演示行初始无可报销徽标")

        // 滑出 trailing 动作 → 取消报销 → 徽标消失 → 再标回 → 徽标出现（往返）
        revealSwipeActions(on: targetRow, in: app, direction: "left")
        let cancelAction = app.buttons["取消报销"].firstMatch
        XCTAssertTrue(cancelAction.waitForExistence(timeout: 3), "滑动未出现「取消报销」")
        cancelAction.tap()
        XCTAssertTrue(badge.waitForNonExistence(timeout: 5), "取消报销后徽标仍在")

        revealSwipeActions(on: targetRow, in: app, direction: "left")
        let markAction = app.buttons["报销"].firstMatch
        XCTAssertTrue(markAction.waitForExistence(timeout: 3), "滑动未出现「报销」")
        markAction.tap()
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "标记后徽标未出现")
    }

    /// T5 账单处理：滑动「退款」→ 预关联记退款 → 保存后行数 +1（退款图标行）。
    @MainActor
    func testRefundSwipeCreatesLinkedRefund() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10))

        let rentRow = app.staticTexts["房租"].firstMatch
        XCTAssertTrue(scrollToFind(rentRow, in: app), "未见房租行")
        revealSwipeActions(on: rentRow, in: app, direction: "right")
        let refundAction = app.buttons["退款"].firstMatch
        XCTAssertTrue(refundAction.waitForExistence(timeout: 3), "滑动未出现「退款」")
        refundAction.tap()

        // 记退款页：标题 + 预填金额 = 2600.00（渲染有 onAppear 时序，轮询读取）
        XCTAssertTrue(app.navigationBars["记退款"].firstMatch.waitForExistence(timeout: 5), "未进入记退款页")
        let amountText = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '2,600'")).firstMatch
        XCTAssertTrue(amountText.waitForExistence(timeout: 5), "预填金额应等于原额 2,600（未出现）")

        let completeKey = app.buttons["manual.complete"].firstMatch
        XCTAssertTrue(completeKey.waitForExistence(timeout: 5), "完成键未见")
        var ups = 0
        while !completeKey.isHittable && ups < 4 {
            app.swipeUp()
            ups += 1
        }
        completeKey.tap()
        // 覆盖层「已记账」只停留 1.6s 就自动收起整个 sheet——断言这个瞬态文本是轮询竞态，
        // 改为断言持久结果：sheet 收起（保存成功的可靠信号）+ 退款行落库。
        XCTAssertTrue(app.navigationBars["记退款"].firstMatch.waitForNonExistence(timeout: 8), "退款 sheet 未自动收起（保存可能失败）")

        // 退款行落库：退回原账户（房租=银行卡），行标题为分类「居住」+ 退款图标
        let refundRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '居住' AND label CONTAINS '退款'")).firstMatch
        // 退款记在今天，而查找房租时列表已滚到 1 号——Lazy List 视口外的行不在元素树里，滚回顶部再断言。
        var downs = 0
        while !refundRow.exists && downs < 10 {
            app.swipeDown(velocity: .fast)
            downs += 1
        }
        XCTAssertTrue(refundRow.waitForExistence(timeout: 5), "退款行未出现在列表")
    }

    /// T5 账单处理：滑动「拆分」→ 均分预填 → 保存 → 原行替换为 2 行（金额守恒）。
    @MainActor
    func testSplitSwipeKeepsAmountConserved() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10))

        let targetRow = app.staticTexts["海底捞"].firstMatch
        XCTAssertTrue(findInLastMonth(targetRow, in: app), "上月未找到海底捞行")
        revealSwipeActions(on: targetRow, in: app, direction: "right")
        let splitAction = app.buttons["拆分"].firstMatch
        XCTAssertTrue(splitAction.waitForExistence(timeout: 3), "滑动未出现「拆分」")
        splitAction.tap()

        let save = app.buttons["txn.split.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "拆分 sheet 未出现")
        // 均分预填：4290 分 = 21.45 × 2，可直接保存（守恒）
        save.tap()

        // 原行替换为两行（同商户），备注后缀不在行标题中 → 用数量守恒断言
        let splitRows = app.staticTexts.matching(NSPredicate(format: "label == '海底捞'"))
        XCTAssertTrue(splitRows.firstMatch.waitForExistence(timeout: 5), "拆分后行未出现")
        XCTAssertGreaterThanOrEqual(splitRows.count, 2, "拆分后应有至少两行同商户")
    }


    /// T4 账单小票：入口只在图表段；打开默认本年 → 切本月 → 关闭返回。
    @MainActor
    func testBillReceiptEntryAndPeriods() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10), "明细段未出现")
        // 明细段没有小票入口
        XCTAssertFalse(app.buttons["receipt.entry"].exists, "明细段不应显示账单小票入口")

        // 切到图表段 → 入口出现
        app.buttons["图表"].firstMatch.tap()
        let entry = app.buttons["receipt.entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "图表段未见账单小票入口")
        entry.tap()

        let title = app.staticTexts["receipt.title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "小票标题未见")
        XCTAssertTrue(title.label.contains("年"), "默认应为本年标题（\(title.label)）")
        // 字段行（combine 后以行 label 存在）
        let totalField = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '账单总量'")).firstMatch
        XCTAssertTrue(totalField.waitForExistence(timeout: 5), "账单总量字段未见")
        snap("t4-小票-本年")

        // 切本月：标题带「月」，有数据 → 分享按钮在
        let monthChip = app.buttons["receipt.period.month"].firstMatch
        XCTAssertTrue(monthChip.waitForExistence(timeout: 3), "本月 chip 未见")
        monthChip.tap()
        XCTAssertTrue(title.label.contains("月"), "切本月后标题未更新（\(title.label)）")
        let share = app.buttons["receipt.share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5), "有数据周期未见分享按钮")
        snap("t4-小票-本月")

        // 关闭返回图表段，入口仍在（明细 List 不受影响）
        app.buttons["receipt.close"].firstMatch.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "关闭后未回到图表段")
    }

    /// ⑤ 筛选组合无结果（转账 × 餐饮分类：转账无分类，必为 0 笔）→「回到当月」仍在且恢复。
    @MainActor
    func testFilterEmptyStateRecovers() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10))

        let filterActive = app.buttons["筛选（已启用）"].firstMatch
        let filterIdle = app.buttons["筛选"].firstMatch
        let target = filterActive.exists ? filterActive : filterIdle
        XCTAssertTrue(target.waitForExistence(timeout: 5), "筛选按钮未见")
        target.tap()
        XCTAssertTrue(app.navigationBars["筛选"].waitForExistence(timeout: 5), "筛选 sheet 未打开")
        app.buttons["转账"].firstMatch.tap()
        app.buttons["餐饮"].firstMatch.tap()
        app.buttons["确定"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["这个筛选下没有账目"].waitForExistence(timeout: 5), "筛选空态未出现")
        snap("e4-筛选空态-回到当月仍在")
        let back = app.buttons["txn.global.clear"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 3), "筛选空态下「回到当月」未见")
        back.tap()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 5), "清筛选后月头未恢复")
        XCTAssertTrue(app.staticTexts["瑞幸咖啡"].waitForExistence(timeout: 5), "清筛选后列表未恢复")
        XCTAssertTrue(app.buttons["筛选"].firstMatch.exists, "清筛选后筛选按钮应回到未启用态")
    }

    /// 上个月标题（本地日历），与明细/图表月头文案同源。
    private func previousMonthTitle() -> String {
        let calendar = Calendar.current
        let previous = calendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
        let comps = calendar.dateComponents([.year, .month], from: previous)
        return "\(comps.year ?? 2026)年\(comps.month ?? 1)月"
    }

    /// 本月标题（本地日历）。
    private func currentMonthTitle() -> String {
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        return "\(comps.year ?? 2026)年\(comps.month ?? 1)月"
    }

    /// Stage 18 储蓄计划走查（Stage 19 起为一级 Tab；细化轮补执行进度/存入记录断言）：
    /// Tab → 详情（滚动全页）→ 新建表单。
    @MainActor
    func testSavingsWalkthrough() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1"]
        app.launch()

        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 10), "首页未加载")
        app.tabBars.buttons["储蓄计划"].tap()
        // 主计划轮：Tab 直达主计划详情（不再经过计划列表）
        XCTAssertTrue(app.staticTexts["累计计划投入"].waitForExistence(timeout: 5), "储蓄 Tab 未直达主计划详情")
        XCTAssertTrue(app.staticTexts["累计投入（储蓄池）"].waitForExistence(timeout: 5),
                      "主计划详情未见累计投入行")
        snap("s1-主计划详情-头部")

        // 滚动截全页（执行进度/曲线/到期节奏/策略对比/备用方案/测算口径）
        // 细化轮新增「执行进度（实际存入）」区：本月计划/已存 + 记一笔存入入口
        XCTAssertTrue(app.staticTexts["执行进度（实际存入）"].waitForExistence(timeout: 5),
                      "执行进度区未出现")
        XCTAssertTrue(app.buttons["记一笔存入"].firstMatch.exists, "记一笔存入按钮未出现")
        app.swipeUp()
        snap("s3-储蓄详情-曲线")
        app.swipeUp()
        snap("s4-储蓄详情-到期节奏")
        app.swipeUp()
        // 对比区断言：懒加载 List 会把滚出屏幕的行从 a11y 树移除，大幅 swipe 易 overshoot
        //（实测 3 屏就滚过结论行）。策略：先滚到底，再往回一屏一屏找「比活期多约」差额行。
        let compareRow = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '比活期多约'")).firstMatch
        for _ in 0..<10 { app.swipeUp() }
        var compareFound = compareRow.exists
        var downTries = 0
        while !compareFound && downTries < 10 {
            app.swipeDown()
            compareFound = compareRow.exists
            downTries += 1
            usleep(300_000)
        }
        XCTAssertTrue(compareFound, "策略对比区未出现")
        snap("s5-储蓄详情-策略对比")
        app.swipeUp()
        snap("s6-储蓄详情-测算口径")

        // 回顶部 → 工具栏菜单 → 新建备用方案表单（细化轮：期限输入框 + 目标金额字段）
        var downTries2 = 0
        while downTries2 < 12 {
            app.swipeDown()
            if app.buttons["savings.menu"].firstMatch.exists
                && app.buttons["savings.menu"].firstMatch.isHittable { break }
            downTries2 += 1
        }
        let menuButton = app.buttons["savings.menu"].firstMatch
        XCTAssertTrue(menuButton.waitForExistence(timeout: 5), "储蓄菜单按钮未出现")
        menuButton.tap()
        let newBackupItem = app.buttons["新建备用方案"].firstMatch
        XCTAssertTrue(newBackupItem.waitForExistence(timeout: 5), "菜单未见「新建备用方案」")
        newBackupItem.tap()
        XCTAssertTrue(app.navigationBars["新建储蓄计划"].waitForExistence(timeout: 5), "新建表单未打开")
        XCTAssertTrue(app.staticTexts["存多久"].waitForExistence(timeout: 5), "存多久区未出现")
        XCTAssertTrue(app.textFields["目标金额（元，可选）"].firstMatch.exists, "目标金额字段未出现")
        snap("s7-新建备用方案")
        app.buttons["取消"].firstMatch.tap()
    }

    /// 细化轮流程测试（Arena 复审 R1 P1-10）：记一笔存入 → 进度变化 → 删除记录。
    @MainActor
    func testContributionFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-tab", "savings"]
        app.launch()
        _ = app.staticTexts["累计计划投入"].waitForExistence(timeout: 10)
        _ = app.staticTexts["执行进度（实际存入）"].waitForExistence(timeout: 5)

        // 记一笔存入：填金额 123.45 → 保存
        let addEntry = app.buttons["记一笔存入"].firstMatch
        XCTAssertTrue(addEntry.waitForExistence(timeout: 5), "记一笔存入按钮未出现")
        addEntry.tap()
        let amountField = app.textFields["存入金额（元）"].firstMatch
        XCTAssertTrue(amountField.waitForExistence(timeout: 5), "存入金额输入框未出现")
        amountField.tap()
        // 冷启动首装时 tap 可能没吃到焦点：等键盘出现，没出现就再 tap 一次
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) {
            amountField.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        }
        amountField.typeText("123.45")
        // decimalPad 无收起键：先点键盘工具条「完成」收键盘，避免挡住工具栏「保存」
        let doneKey = app.buttons["完成"].firstMatch
        if doneKey.waitForExistence(timeout: 2) {
            doneKey.tap()
        }
        app.buttons["保存"].firstMatch.tap()

        // 保存成功验证：滚到底再往回找 123.45（记录行 label 是「+¥123.45」需 CONTAINS；
        // 懒加载 List 两头都会把滚出的行移出 a11y 树，单向大幅滑动易 overshoot）
        let record = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '123.45'")).firstMatch
        for _ in 0..<6 { app.swipeUp() }
        var found = record.exists
        var upTries = 0
        while !found && upTries < 8 {
            app.swipeUp()
            found = record.exists
            upTries += 1
        }
        var downTries = 0
        while !found && downTries < 10 {
            app.swipeDown()
            found = record.exists
            downTries += 1
        }
        XCTAssertTrue(found, "保存后未找到 123.45 存入记录")
        snap("c1-记一笔存入后")

        // 删除这笔 123.45：左滑删除 → 确认
        record.swipeLeft()
        app.buttons["删除"].firstMatch.tap()
        let confirm = app.buttons["删除记录"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "删除确认未出现")
        confirm.tap()

        // 记录数回落：删除后回滚查找记录头（3 笔）
        let backHeader = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '存入记录（3 笔）'")).firstMatch
        var backTries = 0
        while !backHeader.exists && backTries < 8 {
            app.swipeDown()
            backTries += 1
        }
        XCTAssertTrue(backHeader.waitForExistence(timeout: 5) || backHeader.exists, "删除后存入记录数未回落到 3")
    }

    /// T6 心情打卡：选中今天 → 点「开心」→ 已选中 → 再点取消 → 未选中。
    /// 演示心情只种到昨天（-45…-1），今天未打卡，断言无预选干扰。
    @MainActor
    func testMoodCheckinToggleOnSelectedDay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["txn.month.header"].firstMatch.waitForExistence(timeout: 10))

        // 点日历账单条里的「今天」→ 出现日汇总卡与打卡条
        let calendar = Calendar.current
        let todayChip = app.buttons["txn.daystrip.\(calendar.component(.day, from: Date()))"].firstMatch
        XCTAssertTrue(todayChip.waitForExistence(timeout: 5), "日历账单条未见今天")
        todayChip.tap()
        XCTAssertTrue(app.buttons["mood.checkin.happy"].firstMatch.waitForExistence(timeout: 5), "心情打卡条未出现")

        let happy = app.buttons["mood.checkin.happy"].firstMatch
        XCTAssertEqual(happy.value as? String, "未选中", "今天不应预选开心")
        snap("t6-打卡条-未选")
        happy.tap()
        XCTAssertEqual(happy.value as? String, "已选中", "点按开心后应变为已选中")
        snap("t6-打卡条-已选开心")
        happy.tap()
        XCTAssertEqual(happy.value as? String, "未选中", "再点开心应取消打卡")
    }

    /// T6 心情年视图：图表段入口 → sheet → 12 个月块标题 + 分享按钮存在 + 演示数据有打卡格。
    @MainActor
    func testMoodYearSheetShowsTwelveMonthsAndShare() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "stats"]
        app.launch()
        XCTAssertTrue(app.buttons["receipt.entry"].firstMatch.waitForExistence(timeout: 10), "图表段未就绪")

        app.buttons["mood.year.entry"].firstMatch.tap()
        XCTAssertTrue(app.buttons["mood.year.close"].firstMatch.waitForExistence(timeout: 5), "心情年视图 sheet 未打开")
        snap("t6-心情年视图")

        for month in 1...12 {
            let title = app.staticTexts["mood.year.month.\(String(format: "%02d", month))"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 3), "缺少 \(month) 月块标题")
        }
        XCTAssertTrue(app.buttons["mood.year.share"].firstMatch.waitForExistence(timeout: 5), "分享按钮未出现")

        // 演示数据含昨天的心情：昨天色块应存在（键与 DemoData 同规则生成）
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: yesterday)
        let yesterdayKey = String(format: "%04d-%02d-%02d", comps.year!, comps.month!, comps.day!)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "mood.year.day.\(yesterdayKey)").firstMatch.exists, "昨天的心情色块未渲染")
    }

    /// T7 账单导入：设置 → 账单导入 →（-importFixture 注入合成样例，绕过文件选择器不绕过业务）
    /// → 自动解析 → 预览汇总 → 确认导入 → 成功提示。
    @MainActor
    func testBillImportFlowWithFixture() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "settings",
                               "-importFixture", "sample-wechat"]
        app.launch()
        let entry = app.buttons["import.entry"].firstMatch
        // 数据分组在 List 下方（Lazy List 视口外不创建元素），滚动查找
        var swipes = 0
        while !entry.exists && swipes < 8 {
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "设置页未见账单导入入口")
        entry.tap()

        XCTAssertTrue(app.buttons["import.source"].firstMatch.waitForExistence(timeout: 5), "导入页未打开")
        // fixture 注入只绕过文件选择器；「点解析」交互照常覆盖（Arena R1 §10）
        let parseButton = app.buttons["import.parse"].firstMatch
        XCTAssertTrue(parseButton.waitForExistence(timeout: 5), "解析按钮未出现")
        parseButton.tap()
        let summary = app.descendants(matching: .any)
            .matching(identifier: "import.preview.summary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "解析预览未出现")

        let confirm = app.buttons["import.confirm"].firstMatch
        // 确认按钮在预览列表底部（Lazy List 视口外不创建），滚动查找
        var confirmSwipes = 0
        while !confirm.exists && confirmSwipes < 6 {
            app.swipeUp(velocity: .fast)
            confirmSwipes += 1
        }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "补录按钮未出现")
        XCTAssertTrue(confirm.label.contains("4"), "补录数应为 4（fixture 含 1 行退款跳过 + 1 行文件内重复）")
        // 覆盖核对分组（Stage 41）：文件内重复行归「已覆盖」折叠组，不进候选
        let coveredGroup = app.descendants(matching: .any)
            .matching(identifier: "import.coverage.covered").firstMatch
        XCTAssertTrue(coveredGroup.waitForExistence(timeout: 5), "已覆盖折叠组未出现")
        XCTAssertTrue(coveredGroup.label.contains("已覆盖 1 笔"), "文件内重复行应计入已覆盖组（实际：\(coveredGroup.label)）")
        snap("t7-导入预览")
        scrollToHittable(confirm, in: app)
        confirm.tap()

        let success = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '已补录 4 笔'")).firstMatch
        XCTAssertTrue(success.waitForExistence(timeout: 15), "补录成功提示（已补录 4 笔）未出现")
        snap("t7-导入完成")
    }

    /// Stage 41 覆盖核对全链：解析 → 核对（疑似缺失 4）→ 补录 → 复跑缺失清零（幂等）。
    @MainActor
    func testBillImportCoverageBackfillAndRerun() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "settings",
                               "-importFixture", "sample-wechat"]
        app.launch()
        let entry = app.buttons["import.entry"].firstMatch
        var swipes = 0
        while !entry.exists && swipes < 8 {
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "设置页未见账单导入入口")
        entry.tap()

        let parseButton = app.buttons["import.parse"].firstMatch
        XCTAssertTrue(parseButton.waitForExistence(timeout: 5), "解析按钮未出现")
        parseButton.tap()
        let summary = app.descendants(matching: .any)
            .matching(identifier: "import.preview.summary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "核对结果未出现")
        let missingFour = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '疑似缺失 4'"), object: summary)
        XCTAssertEqual(XCTWaiter().wait(for: [missingFour], timeout: 10), .completed,
                       "首跑应有 4 笔疑似缺失（等待后台核对完成）")
        snap("t41-核对首跑")

        let confirm = app.buttons["import.confirm"].firstMatch
        var confirmSwipes = 0
        while !confirm.exists && confirmSwipes < 6 {
            app.swipeUp(velocity: .fast)
            confirmSwipes += 1
        }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "补录按钮未出现")
        scrollToHittable(confirm, in: app)
        confirm.tap()

        let success = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '已补录 4 笔'")).firstMatch
        XCTAssertTrue(success.waitForExistence(timeout: 15), "补录成功提示（已补录 4 笔）未出现")
        snap("t41-补录完成")

        // 复跑同一账单：候选全部已覆盖，缺失清零、按钮归零禁用（幂等）
        let parseAgain = app.buttons["import.parse"].firstMatch
        XCTAssertTrue(parseAgain.waitForExistence(timeout: 5), "完成态解析按钮未出现")
        parseAgain.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "复跑核对结果未出现")
        let missingZero = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '疑似缺失 0'"), object: summary)
        XCTAssertEqual(XCTWaiter().wait(for: [missingZero], timeout: 10), .completed,
                       "复跑后缺失应清零（等待后台核对完成）")
        let confirmAgain = app.buttons["import.confirm"].firstMatch
        var rerunSwipes = 0
        while !confirmAgain.exists && rerunSwipes < 6 {
            app.swipeUp(velocity: .fast)
            rerunSwipes += 1
        }
        XCTAssertTrue(confirmAgain.waitForExistence(timeout: 5), "复跑后补录按钮未出现")
        XCTAssertTrue(confirmAgain.label.contains("补录 0 笔"), "复跑后应无可补录候选（实际：\(confirmAgain.label)）")
        XCTAssertFalse(confirmAgain.isEnabled, "无可补录时按钮应禁用")
        snap("t41-复跑清零")
    }

    /// 微信 xlsx 导入（官方导出格式）：-importFixture 注入 xlsx 样例（系统 zip 工具真实
    /// deflate 压缩），覆盖 zip 解包/串行日期在 UI 全链路的解析 → 预览 → 确认 → 成功。
    @MainActor
    func testBillImportXlsxFixtureFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "settings",
                               "-importFixture", "sample-wechat-xlsx"]
        app.launch()
        let entry = app.buttons["import.entry"].firstMatch
        var swipes = 0
        while !entry.exists && swipes < 8 {
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "设置页未见账单导入入口")
        entry.tap()

        XCTAssertTrue(app.buttons["import.source"].firstMatch.waitForExistence(timeout: 5), "导入页未打开")
        let parseButton = app.buttons["import.parse"].firstMatch
        XCTAssertTrue(parseButton.waitForExistence(timeout: 5), "解析按钮未出现")
        parseButton.tap()
        let summary = app.descendants(matching: .any)
            .matching(identifier: "import.preview.summary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "xlsx 解析预览未出现")

        let confirm = app.buttons["import.confirm"].firstMatch
        var confirmSwipes = 0
        while !confirm.exists && confirmSwipes < 6 {
            app.swipeUp(velocity: .fast)
            confirmSwipes += 1
        }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "导入按钮未出现")
        XCTAssertTrue(confirm.label.contains("3"), "预计可导入数应为 3（xlsx fixture 3 笔支付成功 + 1 笔退款跳过）")
        snap("t7-xlsx导入预览")
        scrollToHittable(confirm, in: app)
        confirm.tap()

        let success = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '已补录 3 笔'")).firstMatch
        XCTAssertTrue(success.waitForExistence(timeout: 15), "xlsx 补录成功提示（已补录 3 笔）未出现")
        snap("t7-xlsx导入完成")
    }

    /// Stage 28 预览行编辑：解析 → 编辑「盒马」行金额（键盘）→ 添加一笔 → 左滑删除「自己」行 → 确认导入。
    /// 编辑/删除行特意选**无文件内孪生**的行（瑞幸在 fixture 里有完全相同的第 6 行，
    /// 编辑它会把「重复 1 笔」解除 → 可导入数 +1，断言就不确定了）。sheet 保存后必须等
    /// 其完全收起再进行下一步（否则点击穿透到底下的预览行，叠开第二个 sheet——录像实锤）。
    @MainActor
    func testBillImportEditAddDeleteRows() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "settings",
                               "-importFixture", "sample-wechat"]
        app.launch()
        let entry = app.buttons["import.entry"].firstMatch
        var swipes = 0
        while !entry.exists && swipes < 8 {
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "设置页未见账单导入入口")
        entry.tap()

        let parseButton = app.buttons["import.parse"].firstMatch
        XCTAssertTrue(parseButton.waitForExistence(timeout: 5), "解析按钮未出现")
        parseButton.tap()
        let summary = app.descendants(matching: .any)
            .matching(identifier: "import.preview.summary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 15), "解析预览未出现")

        /// sheet 保存后等其完全收起（穿透点击防线）
        func waitSheetGone(_ amountField: XCUIElement, timeout: TimeInterval = 5) {
            let gone = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == 0"), object: amountField)
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: timeout), .completed,
                           "编辑 sheet 未收起")
        }
        let amountField = app.descendants(matching: .any)
            .matching(identifier: "import.edit.amount").firstMatch

        // ① 编辑「盒马」行（无孪生）：1,299.00 → 1234（C 清空后逐位输入）
        let secondRow = app.buttons.matching(identifier: "import.row").element(boundBy: 1)
        XCTAssertTrue(scrollToHittable(secondRow, in: app), "盒马行未滚入可视区")
        secondRow.tap()
        XCTAssertTrue(amountField.waitForExistence(timeout: 5), "编辑 sheet 未打开")
        app.buttons["manual.key.clear"].firstMatch.tap()
        for digit in ["1", "2", "3", "4"] {
            app.buttons["manual.key.\(digit)"].firstMatch.tap()
        }
        app.buttons["import.edit.save"].firstMatch.tap()
        waitSheetGone(amountField)
        let confirmAfterEdit = app.buttons["import.confirm"].firstMatch
        XCTAssertTrue(confirmAfterEdit.waitForExistence(timeout: 5), "确认按钮未出现")
        XCTAssertTrue(confirmAfterEdit.label.contains("4"), "编辑无孪生行不改变补录数（仍 4 笔）")

        // ② 添加一笔（兜底）：50 元
        let addButton = app.buttons["import.add"].firstMatch
        XCTAssertTrue(scrollToHittable(addButton, in: app), "添加入口未滚入可视区")
        addButton.tap()
        XCTAssertTrue(amountField.waitForExistence(timeout: 5), "添加 sheet 未打开")
        for digit in ["5", "0"] {
            app.buttons["manual.key.\(digit)"].firstMatch.tap()
        }
        app.buttons["import.edit.save"].firstMatch.tap()
        waitSheetGone(amountField)
        let confirmAfterAdd = app.buttons["import.confirm"].firstMatch
        XCTAssertTrue(confirmAfterAdd.waitForExistence(timeout: 5), "确认按钮未出现")
        let addedPredicate = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '5'"), object: confirmAfterAdd)
        XCTAssertEqual(XCTWaiter().wait(for: [addedPredicate], timeout: 10), .completed,
                       "添加后可导入数应为 5（等待查重重算刷新）")

        // ③ 左滑删除「自己」行（boundBy 3，无孪生；慢速拖露动作同 revealSwipeActions 语义）
        let rowToDelete = app.buttons.matching(identifier: "import.row").element(boundBy: 3)
        XCTAssertTrue(scrollToHittable(rowToDelete, in: app), "待删除行未滚入可视区")
        let start = rowToDelete.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        let end = rowToDelete.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        let deleteButton = app.buttons["删除"].firstMatch
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5), "滑动删除动作未露出")
        deleteButton.tap()
        let deletedPredicate = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '4'"), object: confirmAfterAdd)
        XCTAssertEqual(XCTWaiter().wait(for: [deletedPredicate], timeout: 10), .completed,
                       "删除后可导入数应回到 4")

        // ④ 确认补录：4 笔（瑞幸/盒马1234/朋友/手动补50；瑞幸孪生行在核对时已归覆盖组）
        snap("t7-预览行编辑")
        XCTAssertTrue(confirmAfterAdd.isHittable, "常驻确认按钮应可直接点按")
        confirmAfterAdd.tap()
        let success = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '已补录 4 笔'")).firstMatch
        XCTAssertTrue(success.waitForExistence(timeout: 15), "补录成功提示（已补录 4 笔）未出现")
        snap("t7-预览行编辑完成")
    }

    /// Stage 37 快速文字：手动记账页顶部一句话 → 金额/分类/商户/日期自动填充（均可手改）。
    /// 文字用 -quickText argv 预填（XCUITest 中文 typeText 经 IME 逐字上屏不稳定）；
    /// 覆盖语义用 ASCII 追加输入验证（确定性）。
    @MainActor
    func testQuickTextFillsManualEntryForm() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-quickText", "奶茶15"]
        app.launch()

        // 首页 FAB → 手动记一笔
        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 10), "首页未加载")
        let fab = app.buttons["add.menu"].firstMatch
        XCTAssertTrue(fab.waitForExistence(timeout: 5), "首页 FAB 不存在")
        fab.tap()
        let manualEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'fab.手动'")).firstMatch
        XCTAssertTrue(manualEntry.waitForExistence(timeout: 5), "FAB 未展开")
        if manualEntry.exists {
            manualEntry.tap()
        } else {
            // 展开菜单 3 秒自动收回的竞态（Stage 12 已知）：查询窗口耗尽窗口期时重开一次再点
            fab.tap()
            XCTAssertTrue(manualEntry.waitForExistence(timeout: 5), "FAB 二次展开失败")
            manualEntry.tap()
        }

        // 预填文字已在输入框，状态行出现且金额被识别
        let quickText = app.textFields["manual.quicktext"]
        XCTAssertTrue(quickText.waitForExistence(timeout: 5), "快速文字输入框不存在")
        let status = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'manual.quicktext.status'")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5), "识别状态行不存在")
        let statusFilled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '15.00'"), object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [statusFilled], timeout: 5), .completed,
                       "状态行未显示识别出的金额")

        // 分类网格：餐饮被自动选中（isSelected 走 accessibility trait）
        let dining = app.buttons["manual.category.餐饮"].firstMatch
        XCTAssertTrue(dining.waitForExistence(timeout: 5), "餐饮分类不存在")
        let diningSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"), object: dining)
        XCTAssertEqual(XCTWaiter().wait(for: [diningSelected], timeout: 5), .completed,
                       "餐饮未被自动选中")

        // 商户 chip 带出「奶茶」
        let merchantChip = app.buttons["manual.merchant.chip"].firstMatch
        XCTAssertTrue(merchantChip.waitForExistence(timeout: 5), "商户 chip 不存在")
        let merchantFilled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS '奶茶'"), object: merchantChip)
        XCTAssertEqual(XCTWaiter().wait(for: [merchantFilled], timeout: 5), .completed,
                       "商户未带出剩余文本")
        snap("qt-1-已自动填充")

        // 手改金额（键盘清零再输 8）→ 再改文字（ASCII 追加 5，解析金额变 155）→ 金额不被覆盖。
        // 滑动收起系统键盘（scrollDismissesKeyboard=.immediately），自定义键盘随现。
        app.swipeUp()
        let backspace = app.buttons["manual.key.delete"].firstMatch
        XCTAssertTrue(backspace.waitForExistence(timeout: 5), "退格键不存在")
        for _ in 0..<2 { backspace.tap() }   // "15" → 清空
        app.buttons["manual.key.8"].firstMatch.tap()
        snap("qt-2-手改金额")
        quickText.tap()
        quickText.typeText("5")   // "奶茶155"：金额候选 155 ≠ 用户手改的 8
        // 金额行 identifier 会被 SwiftUI 传播到「¥」子元素（label 为空），
        // 「金额 8 元」a11y label 在金额数字文本上——按 label 断言更可靠。
        let amountKept = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '金额 8 元'")).firstMatch
        XCTAssertTrue(amountKept.waitForExistence(timeout: 5), "手改金额被后续文字覆盖")
        snap("qt-3-覆盖语义")
    }

    /// Stage 40：菜品/主食文字自动识别分类（辣子鸡拌面 → 餐饮）+ 网格上方提示行；
    /// 点格子 = 手改，提示消失且后续文字不再覆盖分类。
    @MainActor
    func testQuickTextAutoCategoryDishWords() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-quickText", "辣子鸡拌面 23"]
        app.launch()

        XCTAssertTrue(app.staticTexts["本月净支出"].waitForExistence(timeout: 10), "首页未加载")
        let fab = app.buttons["add.menu"].firstMatch
        XCTAssertTrue(fab.waitForExistence(timeout: 5), "首页 FAB 不存在")
        fab.tap()
        let manualEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'fab.手动'")).firstMatch
        XCTAssertTrue(manualEntry.waitForExistence(timeout: 5), "FAB 未展开")
        if manualEntry.exists {
            manualEntry.tap()
        } else {
            // 展开菜单 3 秒自动收回的竞态（Stage 12 已知）：查询窗口耗尽窗口期时重开一次再点
            fab.tap()
            XCTAssertTrue(manualEntry.waitForExistence(timeout: 5), "FAB 二次展开失败")
            manualEntry.tap()
        }

        // 餐饮被自动选中 + 提示行出现
        let dining = app.buttons["manual.category.餐饮"].firstMatch
        XCTAssertTrue(dining.waitForExistence(timeout: 5), "餐饮分类不存在")
        let diningSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"), object: dining)
        XCTAssertEqual(XCTWaiter().wait(for: [diningSelected], timeout: 5), .completed,
                       "辣子鸡拌面未自动选中餐饮")
        let hint = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'manual.category.hint'")).firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "自动识别分类提示行不存在")
        app.swipeDown()   // 自动滚到表单底部后回滚到顶：提示行与快速文字卡入镜（截图审查用）
        app.swipeDown()
        snap("qt-4-自动识别分类")

        // 手改分类 → 提示消失
        let traffic = app.buttons["manual.category.交通"].firstMatch
        XCTAssertTrue(traffic.waitForExistence(timeout: 5), "交通分类不存在")
        traffic.tap()
        let trafficSelected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"), object: traffic)
        XCTAssertEqual(XCTWaiter().wait(for: [trafficSelected], timeout: 5), .completed,
                       "点击交通未生效")
        XCTAssertFalse(hint.exists, "手改分类后提示行应消失")
        snap("qt-5-手改分类")
    }

    // MARK: - Stage 42 商户归一化

    /// 归一后统计页（验收：金额守恒 + 别名披露）：商户 Top 显示主名与别名小字、
    /// 弱相似不自动合并 → 黄色提示条；点进归一组下钻，逐笔仍显示原始商户名。
    @MainActor
    func testMerchantNormalizedTopAndDrillDown() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-show", "drilldown"]
        app.launch()

        XCTAssertTrue(app.staticTexts["海底捞"].waitForExistence(timeout: 10), "下钻页未加载或归一行缺失")
        let alias = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '已含别名：海底捞火锅'")).firstMatch
        XCTAssertTrue(alias.waitForExistence(timeout: 5), "别名披露未出现（自动归一未生效）")
        let banner = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '组相似商户'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 5), "建议合并提示条未出现")
        snap("m42-1-下钻页归一")

        // 金额守恒的行为验证：归一组下钻 = 组内全部原始名的账目（合计=上一页商户行金额）
        app.staticTexts["海底捞"].firstMatch.tap()
        let hotpotRow = app.staticTexts["海底捞火锅"].firstMatch
        XCTAssertTrue(hotpotRow.waitForExistence(timeout: 5), "归一组下钻未含原始名「海底捞火锅」行")
        XCTAssertTrue(app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '合计 ·'")).firstMatch
            .waitForExistence(timeout: 5), "下钻合计未出现")
        snap("m42-2-归一组下钻原始名")
    }

    /// 设置页商户合并管理（验收：拆开操作 + 建议合并确认流）：建议→合并→手动组→拆开还原、
    /// 自动组拆开落排除（不再自动合并也不再提醒）。
    @MainActor
    func testMerchantMergeManageSuggestionAndSplit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1", "-tab", "settings"]
        app.launch()

        let entry = app.buttons["商户合并"].firstMatch
        XCTAssertTrue(scrollToHittable(entry, in: app), "设置页未加载或「商户合并」入口缺失")
        entry.tap()

        // 建议合并确认流：采纳「永和大王 / 永和豆浆」→ 手动合并区出现
        let mergeSuggestion = app.buttons["合并 永和大王 与 永和豆浆"].firstMatch
        XCTAssertTrue(scrollToHittable(mergeSuggestion, in: app), "建议合并行未出现")
        snap("m42-3-管理页建议")
        mergeSuggestion.tap()

        let confirmMerge = app.buttons["合并"].firstMatch
        XCTAssertTrue(confirmMerge.waitForExistence(timeout: 5), "合并编辑器未弹出")
        XCTAssertTrue(confirmMerge.isEnabled, "预选两名后合并按钮应可用")
        confirmMerge.tap()

        // 区标题做分区锚点：拆开后建议按设计回归，建议行也含「永和大王」文本，
        // 用行文本判无会被建议行污染（Stage 42 实测踩中）
        let manualSection = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH '手动合并'")).firstMatch
        XCTAssertTrue(manualSection.waitForExistence(timeout: 5), "合并后手动合并区未出现")
        let manualGroup = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '永和大王'")).firstMatch

        // 拆开手动组（删除映射）
        manualGroup.tap()
        let splitManual = app.buttons["拆开（删除映射）"].firstMatch
        XCTAssertTrue(splitManual.waitForExistence(timeout: 5), "拆开按钮未出现")
        splitManual.tap()
        let confirmSplit = app.buttons["拆开"].firstMatch
        XCTAssertTrue(confirmSplit.waitForExistence(timeout: 5), "拆开确认未弹出")
        confirmSplit.tap()
        XCTAssertTrue(manualSection.waitForNonExistence(timeout: 5), "拆开后手动合并区未消失")

        // 拆开自动归一组：落排除记录，不再自动合并也不再提醒
        let autoSection = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH '自动归一'")).firstMatch
        XCTAssertTrue(autoSection.waitForExistence(timeout: 5), "自动归一区未出现")
        let autoGroup = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '海底捞'")).firstMatch
        XCTAssertTrue(scrollToHittable(autoGroup, in: app), "自动归一组未出现")
        autoGroup.tap()
        let splitAuto = app.buttons["拆开这组"].firstMatch
        XCTAssertTrue(splitAuto.waitForExistence(timeout: 5), "自动组拆开按钮未出现")
        splitAuto.tap()
        let confirmSplitAuto = app.buttons["拆开"].firstMatch
        XCTAssertTrue(confirmSplitAuto.waitForExistence(timeout: 5), "自动组拆开确认未弹出")
        confirmSplitAuto.tap()
        XCTAssertTrue(autoGroup.waitForNonExistence(timeout: 5), "拆开后自动组未消失")
        snap("m42-4-拆开还原")
    }
}

// MARK: - Stage 44 安全可花（发薪周期 + 非周期收入旁路）

extension LedgerWalkthroughUITests {

    /// 全链：发薪日已设（demo 播种 10 号）→ 首页摘要卡 → 明细展开页「为什么是这个数」
    /// → 旁路奖金三态 Menu「计入本期生活费」→ 汇总即时联动（旁路归零、手动标记文案出现）
    /// → 「跟随自动推断」恢复 nil 推断态（B13：2026-12-11 交互审查，两态 Toggle 改三态 Menu）。
    /// 带 -resetDemoData：周期内奖金/工资是账目数据，依赖全新播种（老演示库没有）。
    @MainActor
    func testSafeToSpendCardDetailAndBypassToggle() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-resetDemoData", "-hasOnboarded", "1"]
        app.launch()

        // 首页：安全可花卡出现（demo 已设发薪日 + 本周期工资）
        let card = app.descendants(matching: .any)["home.safeToSpendCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "已设发薪日时首页应出现安全可花卡")
        snap("s44-1-首页卡")
        card.tap()

        // 明细展开页：逐项公式 + 进账明细（奖金默认旁路）
        XCTAssertTrue(app.staticTexts["为什么是这个数"].waitForExistence(timeout: 8), "明细页未出现公式区")
        XCTAssertTrue(app.staticTexts["进账明细"].exists, "明细页未出现进账明细区")
        snap("s44-2-明细页")

        // 三态 Menu：奖金（默认推断·不计入）改为「计入本期生活费」→ 旁路汇总行消失、文案变手动计入
        let bonusMenu = app.buttons
            .matching(NSPredicate(format: "label CONTAINS '奖金' AND label CONTAINS '计入可花'")).firstMatch
        XCTAssertTrue(bonusMenu.waitForExistence(timeout: 5), "奖金行三态标签未出现")
        XCTAssertTrue(scrollToHittable(bonusMenu, in: app), "奖金行标签在屏外且滚动后仍不可点")
        bonusMenu.tap()
        let includeItem = app.buttons["计入本期生活费"].firstMatch
        XCTAssertTrue(includeItem.waitForExistence(timeout: 5), "Menu 未弹出「计入本期生活费」")
        includeItem.tap()
        snap("s44-3-选计入后")
        XCTAssertTrue(app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '手动设为计入'")).firstMatch
            .waitForExistence(timeout: 5), "改计入后未落手动标记文案")
        let bypassHint = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '未计入'")).firstMatch
        XCTAssertFalse(bypassHint.exists, "奖金计入后旁路汇总行应消失")
        snap("s44-3-计入联动")

        // 改回「跟随自动推断」：恢复 nil 推断态（B13 新能力：旧 Toggle 拨动后回不去），旁路汇总行回归
        let bonusMenuAgain = app.buttons
            .matching(NSPredicate(format: "label CONTAINS '奖金' AND label CONTAINS '计入可花'")).firstMatch
        _ = scrollToHittable(bonusMenuAgain, in: app)
        bonusMenuAgain.tap()
        let autoItem = app.buttons["跟随自动推断"].firstMatch
        XCTAssertTrue(autoItem.waitForExistence(timeout: 5), "Menu 未弹出「跟随自动推断」")
        autoItem.tap()
        XCTAssertTrue(app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS '自动推断·不计入'")).firstMatch
            .waitForExistence(timeout: 5), "恢复推断后未回落默认不计入文案")
        XCTAssertTrue(bypassHint.waitForExistence(timeout: 5), "恢复推断后旁路汇总行应回归")
        snap("s44-4-改回自动推断")
    }

    /// 未设置发薪日（-payday 0 强制）：功能本体隐藏，只留一行虚线引导，点开可设。
    @MainActor
    func testSafeToSpendGuideRowWhenPaydayUnset() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demoData", "-hasOnboarded", "1", "-payday", "0"]
        app.launch()

        let guide = app.descendants(matching: .any)["home.safeToSpendGuide"].firstMatch
        XCTAssertTrue(guide.waitForExistence(timeout: 10), "未设发薪日时应出现引导行")
        let card = app.descendants(matching: .any)["home.safeToSpendCard"].firstMatch
        XCTAssertFalse(card.exists, "未设发薪日时不应出现安全可花卡")
        snap("s44-5-引导行")

        guide.tap()
        XCTAssertTrue(app.staticTexts["发薪日"].waitForExistence(timeout: 5), "发薪日选择 sheet 未出现")
        snap("s44-6-发薪日选择")
    }
}
