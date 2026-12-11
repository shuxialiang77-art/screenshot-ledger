# AGENTS.md — 截图智能记账（Screenshot-first Personal Finance Tracker）

> 你（AI 编码代理）正在一台 Mac 上接手这个开源项目。本文件是你的任务简报。
> 项目状态：**Stage 2–47 代码已完成**（截图记账全功能 + 预算/安全可花/小组件/账单导入 + 交互歧义审查两批修复），核心解析层 `Packages/LedgerCore` 数百个单元测试在本机 `swift test` 全绿；完整实施史见 `docs/02-Stage-Notes.md`。
> 你的任务二选一：**部署验证**（外部来的智能体按 `DEPLOY.md` 克隆→生成工程→测试→模拟器跑通）或**继续迭代**（按 `docs/02-Stage-Notes.md` §5 待办）。工程铁律见 §5，任何改动不得违反。

## 1. 这是什么项目

一个只属于用户本人的简体中文 iPhone 记账 App：微信/支付宝付款后截图 → 设备端 Vision OCR 识别平台/状态/金额/商户 → 推荐分类 → **一屏一次确认**完成记账。数据仅存本机（SwiftData + Int64 分），零服务器、零 iCloud、零第三方依赖。

先按顺序读这三份文档（都在 `docs/`）：
1. `docs/02-Stage-Notes.md` —— 各 Stage 实施状态、与 PRD 的偏差、已知待办、**Mac 验证清单 §4**
2. `docs/01-PRD.md` —— 页面行为与 §9 的 15 条验收清单（= 完成标准）
3. `docs/00-Discovery-Report.md` —— 全部设计决策的依据（按需查阅，勿跳过 §6 OCR 设计与 §10 视觉规格）

## 2. 快速开始

```bash
bash mac-setup.sh
```
该脚本会：检查 Xcode → 确保 xcodegen（无则 brew 安装）→ `xcodegen generate` 生成 `Ledger.xcodeproj` → 找一个可用 iPhone 模拟器跑 `xcodebuild test`。

**每次新增/删除 Swift 文件后必须重新 `xcodegen generate`。**

## 3. 工作循环（Build → Test → Inspect → Fix → Continue）

1. **测试**：`xcodebuild test -scheme Ledger -destination "platform=iOS Simulator,id=<sim-uuid>"` 必须全绿。
2. **逐屏截图审查**（UI 无法靠读代码判断）：
   ```bash
   xcrun simctl boot "<模拟器>"
   xcodebuild -scheme Ledger -destination ... build
   xcrun simctl install <udid> <DerivedData 里的 Ledger.app>
   xcrun simctl launch <udid> com.liangshu.ledger -demoData   # 自动填充演示数据（DEBUG）
   xcrun simctl io <udid> screenshot home.png
   ```
   用 `-demoData` 启动参数可免手动点击直接得到有数据的界面（已实现在 `RootView`，DEBUG-only）。
3. **必查页面**：首页 / 流水（含搜索、空态）/ 统计 / 预算 / 设置 / 手动记账 / 截图记账选择器 / OCR 确认页（在确认页重点检查 8 个状态：高置信、低置信黄色提示、多金额候选 chips、支付失败页拦截、无金额态）/ Face ID 锁定遮罩。
   每页 × Light/Dark 两模式；对照 `docs/00-Discovery-Report.md` §10 视觉规格检查：对齐、间距、层级、中文排版、金额 tabular 对齐、对比度、一致性。
4. 发现问题 → 改代码 → 回到第 1 步。**如果某个页面"像一个课程 Demo"，不要停止，继续打磨。**
5. 全部通过后：更新 `docs/02-Stage-Notes.md` 的状态表，并给用户一份完成报告。

## 4. 真机项（需要用户在场，标 [Needs Device Test]）

模拟器无法验证，必须引导用户在真机执行：
1. **签名安装**：Xcode → Signing & Capabilities → 用用户 Apple ID（Personal Team 即可）→ 插 iPhone → Cmd+R。
2. **Vision 真实截图冒烟**：用户自己的微信/支付宝支付成功页各 3 张（提醒：真实截图不要提交进仓库，`.gitignore` 已含 `Fixtures/private/`）。验收：金额首选命中、商户合理、失败/处理中页被拦截。
3. **操作数实测**（北极星指标）：截图 → 记账完成 ≤ 5 次点击、≤ 12 秒。
4. **Face ID 锁**：设置页开启 → 退后台 → 回来必须验证；App Switcher 快照应为隐私遮罩。
5. **快捷指令流（Flow B/C）**：按 App 内「设置 → 快捷指令设置」的 4 步指引配置；验证共享表单图片 → 确认页；再试「截屏时」自动化 + 文本预筛。任一步在真机上不工作，记录现象并回退到 Flow A（始终可用）。
6. **Data Protection**：重启手机、首次解锁前用另一设备/电脑确认数据库不可读（或至少确认 entitlement 已打包）。
7. **OCR 耗时**：一张截图识别 ≤ 2 秒（近 3 年 iPhone）。

## 5. 铁律（任何改动不得违反）

- **零第三方依赖**。引入任何库之前先回答"为什么 Apple 官方 Framework 不够？"
- **Local Only**：不加入任何网络请求、云同步、遥测。
- **隐私**：支付截图只在内存中即用即弃；OCR 全文绝不落库、绝不打日志；日志中禁止出现金额。
- **金额一律 Int64 分**，禁止 Float/Double 参与财务计算；格式化只走 `MoneyFormatter`。
- **核心解析逻辑属于 `Packages/LedgerCore`**（纯 Foundation）。如果你改了它：必须同步补/改单元测试，并保持全绿（Mac 上 `swift test --package-path Packages/LedgerCore` 即可，无需 Windows）。
- **UI 用原生组件**：SwiftUI 标准控件 + SF Symbols + 语义色；不自绘导航/键盘；不自建品牌色；收入 = `+` + systemGreen，支出 = `−` 不着色（无障碍：不只靠颜色）。
- **错误与空态一律用户可读中文**，禁止把 NSError/Error 原文抛给用户。
- 不确定的 Apple API **不许猜**，查 Apple Developer 文档；区分 [Official] / [Engineering Decision] / [Needs Device Test]。
- **不加新功能**：任何不在 PRD §7 P0/P1 范围内的想法，记入待办即可。判断标准：这个功能能帮用户"少花力气记账"或"更懂自己的钱"吗？都不能就不做。

## 6. 工程速览

```
project.yml               XcodeGen 定义（target: Ledger / LedgerWidget / LedgerTests / LedgerUITests；改 target 配置改这里）
App/                      SwiftUI 层：LedgerApp(入口+Tab)、Models(SwiftData)、Persistence(LedgerStore/VisionService)、
                          Features/(Home/Transactions/Add/OCR/Stats/Budget/Settings/Welcome)、Support/(锁/导出/Intent/文案)
Widget/                   桌面小组件（WidgetKit；与主 App 共享 Widget/WidgetViews.swift + App Group 快照）
Packages/LedgerCore/      纯逻辑核心：Money、MoneyParser、OCR 解析管线(PaymentParser+各 Detector/Extractor)、
                          Aggregation、Dedupe、SafeToSpend、QuickTextParser、MerchantNormalizer
AppTests/  UITests/       Mac 侧 XCTest 与 XCUITest
App/Fixtures/             合成测试样例（xlsx/CSV 导入用；真实截图在 Fixtures/private/，绝不入库）
scripts/                  Windows 工具链脚本（Mac 上可忽略）
docs/                     全部文档
```

关键实现位置：OCR 管线参数（`App/Persistence/VisionService.swift`）→ 解析评分（`Packages/LedgerCore/Sources/LedgerCore/`）→ 确认页状态机（`App/Features/OCR/ConfirmationView.swift`）→ 查重（`LedgerStore.findDuplicate` + `Dedupe`）。

## 7. 已知待办（非阻塞，见 docs/02-Stage-Notes.md §5）

商户规则 90 天衰减、分类预算 UI、OCR 支付时间解析、Flow C 自动化模板、全自动免确认落账（P2，用户 2026-09 提出；iOS 无支付/面容触发器、删照片必弹确认，已查证，详见 docs/02-Stage-Notes.md §5）。这些是 P1/P2，在做完手头 Stage 且用户同意时再做。
