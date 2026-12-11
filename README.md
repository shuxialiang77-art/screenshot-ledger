# 截图智能记账 · Screenshot Ledger

> **花钱是快乐的，乱花钱不是。**
> 为热爱买单的那一刻，钱完成了它的使命；而含糊不清的花销，会让快乐失去回声。
> 记账不必是苦行——它可以是记录生活的一种方式：一张付款截图、一次轻轻确认，日子便有了自己的账本。
> 看清每一分钱的去向，不是为了焦虑，而是为了把每一笔「值得」，花得更安心。

**一款纯本地的中文 iPhone 记账 App：微信/支付宝付款后截图 → 设备端 Vision OCR 识别 → 一屏确认完成记账。**
Local Only · 仅 CNY · 简体中文 · 零第三方依赖 · 零服务器 · 零 iCloud · 零遥测

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/ocr-confirmation.png" width="235" alt="截图 OCR 确认页：金额、商户、推荐分类、一屏保存"><br>
      <b>截图识别，一屏确认记账</b>
    </td>
    <td align="center" width="34%">
      <img src="docs/images/home-showcase.png" width="330" alt="首页：本月净支出、安全可花、预算，以及日常开销/专项/愿望清单"><br>
      <b>净支出与安全可花，一眼看清</b>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/stats.png" width="235" alt="收支图表：分类环形图与每日支出柱状图"><br>
      <b>收支趋势与商户明细，随时回看</b>
    </td>
  </tr>
</table>

*截图均为 App 真实界面与内置合成演示数据，不含任何真实账目。*

> 北极星指标：从「截好一张付款图」到「账已记完」**≤ 5 次点击、≤ 12 秒**。少花力气记账，是这个项目所有设计的唯一标尺。

---

## 这是什么

市面上能自动记账的方案几乎都要么联网、要么上传你的账单。这个 App 反其道而行：

1. **微信/支付宝付款后，随手截一张付款成功的图**（和平时保存凭证一样）；
2. 打开 App，从相册选中这张截图（或经系统「共享」菜单送入）；
3. 设备端 Vision OCR **在本机**识别出平台、商户、金额、支付状态——支付失败/处理中的页面会被直接拦下不记账；
4. App 给出推荐分类，你**核对一屏、点一下保存**，记账完成。

所有解析在 iPhone 本机完成。你的支付截图只在内存里即用即弃：OCR 全文不落库、不打日志，识别完就没了。

## 主要功能

| 模块 | 能力 |
|---|---|
| 📷 截图记账 | Vision OCR 识别微信/支付宝付款页；多金额候选 chips、低置信黄色提示、支付失败页拦截、无金额态兜底 |
| ⌨️ 手动记账 | 计算器式金额输入（系统键盘）；**快速文字**——输入「辣子鸡拌面 23 / 霸王茶姬 24」自动填好商户、金额、分类，并学习你的分类习惯 |
| 📒 流水 | 月维度汇总、多维筛选（类型/分类/账户/时间）、全局搜索、退款关联原单、查重 |
| 📊 统计 | 收支环形图、日/月/年柱状图，点图即下钻；**商户归一化**——「美团外卖/美团买菜」不再拆散你的统计 |
| 💰 预算 | 月总预算 + 分类预算；**大额支出不进预算**（装修 3 万不会把月预算打爆，但统计如实反映）；超支直答「超了多少、花在哪」 |
| 🏦 安全可花 | 发薪周期口径的「今天还能花多少」：扣除已花、大额支出与未来预留，避免「看着有余额、月底吃土」 |
| 🎯 专项与愿望 | 日常开销 + 不限数量的专项（恒等式「日常+专项=月支出」逐月成立）；愿望清单与存钱计划 |
| 📥 账单导入 | 微信/支付宝官方导出的 **xlsx/CSV 账单**（纯 Swift 解压解析，零依赖）；预览可编辑、退款按净额入账 |
| ⏱️ 桌面小组件 | 小/中/大尺寸 × 双版式：今日可花、预算圆环、周账柱图、月历账本；支持隐私遮罩（¥•••） |
| 🔒 隐私防护 | Face ID 锁 + App Switcher 隐私遮罩 + 数据库文件保护（重启未解锁前不可读） |
| 💾 备份 | 本机 JSON 全量备份/恢复（版本化迁移，老备份向上兼容） |
| 🎨 主题 | 牛皮纸 / 暗夜棕 / 清爽浅色，Light/Dark 全页面适配 |

## 隐私与数据边界

- **不联网**：代码中没有任何网络请求、云同步、遥测。数据只存在你的 iPhone 本机（SwiftData）。
- **截图即用即弃**：支付截图仅在 OCR 识别的几秒内存在于内存；识别全文绝不写入数据库或日志，日志中禁止出现金额。
- **隐私审查**：仓库 `.gitignore` 明确排除 `Fixtures/private/` 与真实支付截图；仓库内的测试样例（`App/Fixtures/`）全部为标明「合成」的假数据。
- **已知边界**：备份文件为明文 JSON，保存在 App 沙盒内（受系统文件保护）；若你手动导出备份到外部，请自行妥善保管。

## 系统要求

- **运行**：iPhone，iOS 18.0+（仅 iPhone 竖屏，无 iPad 版）
- **开发/部署**：macOS + [Xcode](https://apps.apple.com/app/xcode/id497799835) 16 或更新版本、[XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）
- **核心包测试**：任意装有 Swift 5.10+ 工具链的平台（macOS 直接 `swift test`，CI 在 GitHub Actions macOS runner 上运行）

## 快速开始

```bash
git clone https://github.com/shuxialiang77-art/screenshot-ledger.git
cd screenshot-ledger
bash mac-setup.sh
```

`mac-setup.sh` 会自动：检查 Xcode → 下载 iOS 模拟器 runtime（如缺失）→ 安装 xcodegen → 用 `project.yml` 生成 `Ledger.xcodeproj` → 在第一个可用的 iPhone 模拟器上跑全量测试。

手动跑 App：

```bash
xcodegen generate   # 源码文件增删后需要重新生成工程
open Ledger.xcodeproj   # Xcode 里选一个 iPhone 模拟器，Cmd+R
```

> 首次启动会看到欢迎页（点「开始记账」进入）。想在模拟器里直接看到一整月带数据的界面，见下一节的 `-demoData`。

## 🤖 让 AI 智能体替你部署

把下面这段提示词 **连同仓库地址（或你克隆好的本地目录路径）** 一起发给任意具备本机操作能力的 AI 编码智能体（Codex CLI、ZCode、Cursor、Claude Code 等），它就能自己完成克隆、生成工程、跑测试、装模拟器并交互验证：

```text
你是一位资深 iOS 工程师。请把我提供的这个开源仓库在本机 Mac 上完成部署，并在 iPhone 模拟器里跑通验证。
仓库：https://github.com/shuxialiang77-art/screenshot-ledger （或使用我提供的本地目录路径）

严格按以下步骤执行，每步报告真实结果；失败就修复或如实说明，禁止编造：
1. 环境检查：macOS + 完整 Xcode（xcodebuild -version 能出版本号）、xcodegen（没有就 brew install xcodegen）、
   至少一个可用的 iPhone 模拟器（xcrun simctl list devices available）。缺什么先装什么；
   涉及安装软件或 sudo 的步骤，先征得我同意。
2. 获取代码：给的是 URL 就 git clone 到一个新目录；给的是本地目录就直接使用。不要覆盖任何已有目录。
3. 阅读根目录 README.md 和 AGENTS.md（工程铁律：零第三方依赖、Local Only 不联网、金额一律 Int64 分、UI 只用原生组件），
   然后 xcodegen generate 生成 Ledger.xcodeproj。
4. 核心测试：swift test --package-path Packages/LedgerCore，要求全绿（数百个用例）。
5. 构建并启动：xcodebuild -scheme Ledger -destination "platform=iOS Simulator,id=<选一个可用 iPhone>" build；
   然后 xcrun simctl boot/install/launch <udid> com.liangshu.ledger -demoData（DEBUG 演示数据，免手动录入）。
   注意：首次启动会先显示欢迎页，点「开始记账」进入；或先执行
   xcrun simctl spawn <udid> defaults write com.liangshu.ledger hasOnboarded -bool true 再启动。
6. 验收（逐项报告实际达到的层级，不得把「命令成功」混同于「界面可见」）：
   App 进程已启动 → 首页有演示数据 → 用 xcrun simctl io <udid> screenshot 截图佐证；
   若你具备模拟器 UI 操作能力，再抽查：底部 Tab 切换、流水页搜索、手动记账页输入「奶茶 15」的快速文字识别。
   不具备的能力如实说明做不到哪一层。
7. 收尾报告：环境版本、执行过的命令、测试数字（过/跳/败）、模拟器型号与 iOS 版本、截图路径、遇到的问题与修复、未完成项。

约束：本 App 纯本地不联网；真实支付截图与真实账目数据禁止放入仓库或上传到任何服务。
```

完整的分步手册、故障排查与验收标准见 [DEPLOY.md](DEPLOY.md)。

## 项目结构

```
project.yml               # XcodeGen 工程定义（Ledger / LedgerWidget / LedgerTests / LedgerUITests）
App/                      # SwiftUI 应用层：Features/（各页面）、Models/（SwiftData）、Persistence/、Support/
Widget/                   # 桌面小组件（WidgetKit，与主 App 共享视图与 App Group 快照）
Packages/LedgerCore/      # 纯 Foundation 业务核心：金额(Int64 分)、OCR 解析管线、聚合、查重、安全可花
AppTests/  UITests/       # Mac 侧 XCTest 与 XCUITest
docs/                     # 全部设计文档（见下）
scripts/                  # 历史工具链脚本（Windows swift 工具链时期的 .cmd，留作记录）
mac-setup.sh              # 一键环境检查 + 生成工程 + 跑测试
```

## 测试

```bash
# 核心业务逻辑（纯 Foundation，秒级完成，CI 同款）
swift test --package-path Packages/LedgerCore

# App + UI 全量（需要 iOS 模拟器）
xcodebuild test -scheme Ledger -destination "platform=iOS Simulator,id=<udid>"
```

LedgerCore 当前包含 **561 个单元测试**（金额解析、OCR 评分管线、聚合口径、查重、备份版本迁移、安全可花等；2026-12-11 实测全绿），全部对 `Packages/LedgerCore` 的改动要求保持全绿。

## 文档

| 文档 | 内容 |
|---|---|
| [docs/01-PRD.md](docs/01-PRD.md) | 产品定义、信息架构、页面行为、15 条验收清单 |
| [docs/00-Discovery-Report.md](docs/00-Discovery-Report.md) | 竞品研究、OCR 管线设计、视觉规格、数据架构、威胁模型 |
| [docs/02-Stage-Notes.md](docs/02-Stage-Notes.md) | 各 Stage 实施记录、踩坑与修复、已知待办 |
| [docs/03-Qianji-Comparison.md](docs/03-Qianji-Comparison.md) | 与钱迹的功能对标与取舍决策 |
| [docs/04-SelfTest-Plan.md](docs/04-SelfTest-Plan.md) | 自测计划 |
| [docs/05-V2-Direction-Plan.md](docs/05-V2-Direction-Plan.md) | 2.0 方向规划 |
| [AGENTS.md](AGENTS.md) | 面向 AI 编码智能体的仓库工程简报（铁律/工作循环/验证清单） |
| [DEPLOY.md](DEPLOY.md) | 部署手册（人类与 AI 智能体通用） |

## 贡献

欢迎 Issue 与 PR。单人维护的项目，回复可能不快，但都会看。动手前请先读 [CONTRIBUTING.md](CONTRIBUTING.md)（含工程铁律——零依赖、Local Only、Int64 分等，任何改动不得违反）。

## 安全

发现安全问题请勿公开提 Issue，走 [GitHub 私密漏洞报告](../../security/advisories/new) 或见 [SECURITY.md](SECURITY.md)。

## 许可证

[MIT](LICENSE)
