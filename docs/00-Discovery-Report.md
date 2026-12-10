# Product & Technical Discovery Report
## 截图智能记账 iPhone App（Screenshot-first Personal Finance Tracker）

| 项 | 值 |
|---|---|
| 版本 | v1.0（Stage 0 产出） |
| 日期 | 2026-09-19 |
| 范围 | Stage 0（Discovery）全部 + Stage 1（Product Spec）核心决策 |
| 状态 | 待进入 Stage 2（Foundation） |

---

## 0. 阅读约定与开发环境约束

### 0.1 结论标签约定

全文所有关键技术结论均标注：

- **[Official]** —— Apple 官方文档/系统行为明确支持。
- **[Engineering Decision]** —— 基于产品与工程目标做出的选择，非官方强制。
- **[Needs Device Test]** —— 必须在真实 iPhone 上验证，模拟器/文档不足以判断。

### 0.2 开发环境约束（影响所有后续阶段）

| 事实 | 影响 | 对策 |
|---|---|---|
| 本机为 Windows 11，无 macOS / Xcode | SwiftUI / Vision / SwiftData 无法在本机编译运行 | ① 所有纯业务逻辑（金额、解析、评分、查重、分类推荐）抽为 **LedgerCore** Swift Package，仅依赖 Foundation，若本机安装 swift.org Windows 工具链可直接 `swift test` 跑单元测试 [Engineering Decision]；② 工程用 **XcodeGen**（`project.yml`）描述，Mac 上一条 `xcodegen` 生成 `.xcodeproj`，不在 Windows 上手写 pbxproj；③ UI 验证集中到 Mac 会话执行（Build → Run → Screenshot → Inspect → Improve） |
| iOS 27.0 于 2026-09-14 正式发布，上一稳定版为 iOS 26.6，支持 iPhone 12 及更新机型 [Official, Apple Newsroom] | "当前稳定 iOS" 取 26.6 / 27.0 | **部署目标定为 iOS 18.0**（Vision 新 Swift API `RecognizeTextRequest` 与 SwiftData `#Index` 的最低版本），设计与验收基于 iOS 26/27 [Engineering Decision] |
| 用户唯一设备为个人 iPhone | 无兼容性包袱 | 只需覆盖一台真机 + 模拟器 |

**本项目当前最大工程风险即"无 Mac 常驻"**：代码可在 Windows 侧高质量产出（LedgerCore 高测试覆盖兜底），但 UI 打磨循环必须集中 Mac 会话完成。详见 §14。

---

## 1. Product Definition（产品定义）

**一段话定义：**

> 一个只属于我本人的简体中文 iPhone 记账 App：微信/支付宝付款后截一张支付成功页的截图，通过系统相册选择器（或共享表单/快捷指令）交给 App，设备端 Vision OCR 自动识别支付平台、支付状态、实付金额、商户与时间，推荐分类后弹出一屏极简确认，绝大多数情况我只需点一次「确认记账」；所有数据仅存本机（SwiftData + Int64 分），不联网、不上传、不用 iCloud，支持 Face ID 锁与 CSV 导出——一个我愿意每天用 10 次的原生个人工具，而不是一个 FinTech 平台。

**三个北极星指标（所有决策向其收敛）：**

1. **Screenshot → Recorded Transaction 操作数**：目标 ≤ 5 次点击、≤ 12 秒（Flow A 主路径实测口径见 §4）。
2. **OCR 金额识别准确率**：正常微信/支付宝支付成功页截图上，金额首选命中率 ≥ 95%（fixture 集上度量，见 §6.10）。
3. **长期日活意愿**：宁要"半自动但准确"，不要"全自动但记错账"。任何候选结果不可信时，明确降级为手动，绝不编造确定性。

**明确不做（防蔓延清单）：** 多语言、多货币、多用户、登录注册、服务器/SaaS、CloudKit/iCloud 同步、社交、广告、银行聚合、投资、第三方 SDK、Cloud OCR/LLM。

---

## 2. Competitive Research（竞品研究）

### 2.1 研究对象总览

| 产品 | 类型 | 一句话定位 |
|---|---|---|
| 钱迹 Qianji | 中文个人记账 | 无广告、本地优先、主打"自动记账"的国民级记账工具 |
| 鲨鱼记账 | 中文个人记账 | 新手向极简记账，"3 秒记一笔" |
| YNAB | 海外专业预算 | Envelope 预算方法论鼻祖 |
| Copilot Money | 海外原生美学标杆 | iOS 原生质感的订阅制个人财务 App |
| MoneyWiz | 海外专业复式 | 账户/复式记账的重度专业工具 |
| Actual Budget | 开源 | local-first 的信封预算系统 |
| Monarch Money | 海外综合 | Dashboard-first 的家庭财务平台 |
| （参照系）Apple Wallet / Health / Fitness / Settings | 系统应用 | 见 §3 |

### 2.2 逐产品分析

#### 2.2.1 钱迹（2026 现状）

- **IA**：底部多 Tab（明细/图表/资产/我的）+ 中央记一笔；多账本体系。
- **Transaction Flow**：自定义数字键盘优先，金额第一屏；支持周期记账、模板、二次确认提醒。iOS 侧自动记账弱于 Android（无障碍能力不可用），主要靠**账单文件导入**（微信/支付宝 CSV）与**手动**。2026 年 App Store 文案已主打 "AI 自动记账"，系统相册权限用于把"账单图片"附加到账目上。
- **社区现实**：大量用户用「快捷指令：截屏 → 正则提取金额 → 调用记账」+「轻点背面触发」自己拼装截图记账流（V2EX 等社区多见）。
- **Statistics**：分类环形图、收支趋势、排行，密度偏高偏"报表"。
- **Budget**：总预算+分类预算，进度条表达清晰。
- **Visual**：功能密度高，信息层级偏工具化；无开屏广告但存在会员解锁。
- **优点**：本地优先立场、记账动线短、账单导入保障数据主权、分类定制强。
- **缺点**：功能多而杂、学习成本、会员付费墙、iOS 截图记账没有一体化官方方案。
- **我们借鉴**：① 金额键盘第一动线；② "截图→正则→记账"的需求真实性（我们把社区拼装方案做成原生一体体验）；③ 数据导入导出是一等公民。
- **我们不借鉴**：多账本、资产/负债体系、复杂报表、付费墙。

#### 2.2.2 鲨鱼记账

- **Dashboard**：首页 = 当月支出大数字 + 剩余预算环形 + 最近几笔。信息优先级执行得非常坚决。
- **Transaction Flow**：数字键盘 + 分类宫格两屏完成；分类 icon 为卡通/Emoji 风格。
- **Statistics**：环形 + 排行，深度浅。
- **优点**：动线极短，首页 2 秒可回答"这个月花了多少"。
- **缺点**：广告与会员推广重、账号云绑定、图表浅、icon 风格廉价。
- **我们借鉴**：① 首页信息优先级（本月支出 P0、其余 P1/P2）；② 预算环形/进度的心智模型；③ "先金额后分类"的录入顺序。
- **我们不借鉴**：广告、账号体系、Emoji/卡通 icon、浅层图表。

#### 2.2.3 YNAB

- **IA**：预算页即首页，交易/报表为辅。
- **Budget**：Envelope 方法论（给每一块钱安排工作）、"Ready to Assign" 概念、月度滚动、inspector 侧栏细节好。
- **Statistics**：月环比、支出构成，克制且准确。
- **优点**：预算交互（快捷分配、剩余可用表达）业内最佳；报表诚实。
- **缺点**：订阅贵、强绑定方法论、录入成本高、无中文。
- **我们借鉴**：① 预算"剩余可用"的表达方式；② 月环比呈现；③ inspector 式详情布局思想。
- **我们不借鉴**：Envelope 全套方法论、订阅、账户/清算体系。

#### 2.2.4 Copilot Money

- **Visual / Charts**：iOS 原生美学标杆——Swift Charts 风格的交互图（拖动 scrubbing、高亮联动）、月份横滑切换、暗色模式一等公民、动效克制精致。
- **Transaction List**：行内 = 分类 icon + 商户名 + 分类小字 + 右对齐 tabular 金额；按日分组；分组小计。
- **Category**：自动分类 + 用户纠正学习（与我们 MerchantRule 思路同源）。
- **优点**：图表交互、交易行排版、月切换、insights（AI 周报）。
- **缺点**：订阅制、强依赖银行聚合（我们不适用）、无截图记账。
- **我们借鉴**：① 交易行排版规范（icon+商户+分类+tabular 金额）；② 图表 scrubbing/高亮交互；③ 月份横滑；④ "用户纠正 → 学习"的分类闭环。
- **我们不借鉴**：云同步、银行聚合、订阅。

#### 2.2.5 MoneyWiz

- **定位**：复式记账、多账户、周期交易、强报表，桌面级专业工具。
- **优点**：周期/计划交易设计成熟；交易搜索、筛选、保存的智能视图体系完整；报表维度多。
- **缺点**：概念负担重（账户/转账/清算），同步依赖自家云服务，订阅。
- **我们借鉴**：① 周期交易概念（列入 P2）；② 交易筛选器的默认项设计（类型/分类/时间段/金额区间）。
- **我们不借鉴**：复式记账、账户体系、银行同步。

#### 2.2.6 Actual Budget（开源）

- **定位**：local-first 信封预算，数据完全自持，CSV 导入导出一等公民。
- **优点**：本地优先的工程典范（数据模型干净、导入导出完善）、分组预算 UI 干净。
- **缺点**：Web 技术栈、envelope 方法论、无移动原生端。
- **我们借鉴**：① "用户永远拥有自己的数据"的工程立场（导出不是附属功能）；② 简单分组预算 UI。
- **我们不借鉴**：envelope 方法论、多设备 sync server。

#### 2.2.7 Monarch Money

- **Dashboard**：净值 hero → 各区块卡片 → 近期交易，"总览→细节"的滚动叙事清晰。
- **我们借鉴**：首页滚动叙事顺序（本月核心数字 → 预算 → 近期流水）。
- **我们不借鉴**：净值/投资/账户聚合/协作。

### 2.3 十个研究问题的回答（spec §37）

1. **首页最重要的信息是什么？** 本月已花金额（P0 唯一），其次是剩余预算与最近交易。所有优秀产品都把"一个英雄数字"放在首位，而非 KPI 阵列。
2. **如何快速记账？** 金额第一（自定义键盘或 OCR 已填好），分类一步可选，其余字段渐进披露；高频用户路径 ≤ 2 屏。
3. **如何处理 Transaction List？** 按日分组 + 分组小计；行内四要素（icon/商户、分类·来源小字、右对齐 tabular 金额）；swipe 删除/编辑；分组 header 悬浮。
4. **如何设计 Category？** 支出 10–12 个、收入 5–6 个封顶；icon 用 SF Symbols；用户纠正必须被学习（MerchantRule）。
5. **如何做月度统计？** 一张月趋势图 + 一个分类构成图就够；交互做深（scrubbing、月份切换）而不是图表数量做多。
6. **如何显示 Budget？** 一个环形/进度条 + 三个数字（预算/已花/剩余）；分类预算是增强项。
7. **如何降低重复输入？** 商户记忆（规则学习）、模板/周期、以及本产品的核心答案：截图 OCR 免输入。
8. **什么功能实际有价值？** 快速录入、诚实统计、搜索、导出、锁。价值都围绕"少花力气记账 + 看懂钱"。
9. **哪些属于 Feature Bloat？** 多账本、账户净值、投资、发票、社交、信用卡账期、多币种、报表导出为 PDF 等——全部不做。
10. **什么细节让产品显得成熟？** tabular 数字对齐、空态/错误态有专属文案、Haptic 有节制、暗色模式细节（图表/分隔线）、分组小计、重复账目提醒、"宁缺勿错"的商户字段。

---

## 3. Apple Design Research（Apple 设计研究）

### 3.1 HIG 基线（2026 现状）

- iOS 26 起系统设计语言为 **Liquid Glass**：`TabView`、`sheet`、`toolbar`、`List`、滑块等**标准 SwiftUI 组件自动获得新材质与一致行为**；自定义越少，原生一致性越高，且 iOS 27 无缝跟进。[Official]
- 布局/字体/动效遵循系统默认：语义字体（自动 Dynamic Type）、系统间距与分隔线、默认转场。[Official]
- 结论：**本 App 不自绘任何系统已做好的组件**；设计感来自排版、层级、留白、对齐、动效细节，而非自创控件。

### 3.2 Apple 自家应用的 UX Pattern 拆解

| 应用 | 具体模式 | 对本产品的启示 |
|---|---|---|
| **Wallet** | 卡片 → 详情以 bottom sheet 呈现；交易列表商户名+日期，金额右对齐 tabular；几乎全 semantic 色 | 交易详情用 sheet 而非整页 push；金额排版抄作业对象 |
| **Health** | Summary 用"亮点卡 + 脚注链接"聚合多主题；图表页顶部**日/周/月/6月/年**分段控件；空态友好并给行动指引 | 统计页时间颗粒度分段控件；空态要给下一步动作（"记第一笔"） |
| **Fitness** | **进度环**表达"目标 vs 已完成"；大数字 metric；活动按日期分组列表 | 预算进度采用环形（心智模型与 Fitness 完全一致）；首页近期交易分组 |
| **Settings** | Inset grouped list、页内搜索、footer 说明文字、标准 toggle/子页、层级扁平 | 设置页与分类管理直接套用该范式 |

### 3.3 我们的设计原则（12 条）

1. 金额是唯一英雄元素：大数字 + tabular 对齐 + 千分位。
2. 每屏一个主操作，一个视觉重心。
3. 语义色优先，唯一 accent 用系统默认；红绿只做辅助语义。
4. 能用系统组件就不自绘；不自定义导航/键盘/选择器外观。
5. 中文排版为一等公民：PingFang 层级、中文+数字混排留空隙、日期本地化。
6. 列表永远 inset grouped；分组 header 用 13pt secondary。
7. 空态、错误态、低置信态都有专属中文文案与下一步动作。
8. 动效只在"成功/处理中/数字变化"三处出现，Reduce Motion 全降级。
9. Haptic 只在结果性时刻（成功/警告/选择）。
10. 权限按需申请：相册选择器零权限起步。
11. Dark Mode 与 Light Mode 同日达成，全 semantic token。
12. 44pt 触控、VoiceOver 金额可读、Dynamic Type 全程语义字体。

---

## 4. Screenshot Workflow Research（截图工作流研究）

### 4.1 前置能力事实

- **PhotosPicker**（SwiftUI PhotosUI，iOS 16+）：进程外选择器，**无需相册权限**；`PHPickerFilter.screenshots` 可直接进入"屏幕截图"相簿；结果以 `Data`/`Image` 加载。[Official]
- **Shortcuts 共享表单入口**：快捷指令可配置"接收共享表单中的图片"，进而调用第三方 App 的 **App Intent**；App Intent 以 `IntentFile` 参数接收图片，`openAppWhenRun = true` 时前台打开宿主 App。[Official, Apple Support / App Intents 文档]
- **Shortcuts 自动化**：存在 **「截屏时（Screenshot is taken）」个人自动化触发器**。[Official, WWDCNotes] 触发器能否把"刚截的这张图"作为输入直接传给快捷指令 → **[Needs Device Test]**（文档未明确，实现期第一步验证）。
- **Action Button / 轻点背面（Back Tap）**：可触发任意快捷指令。[Official]
- **Share Extension（独立扩展 target）**：可接收图片，但扩展进程内存受限，且 `extensionContext?.open()` 打开宿主 App 的行为不受官方保证。[Official + Needs Device Test]

### 4.2 四条流程设计与操作数计算

> 口径：1 次操作 = 1 次界面点击或 1 次 App 切换；"截图"本身是既有习惯不计入。目标终点均为**确认页**（绝不自动入账）。

**Flow A：App 内 · 截图相簿选择器（P0 主路径）**

```
付款成功 → 截图 → 切到本 App → 点「+」→（截图 Tab 默认）点「选择截图」
→ PhotosPicker 已过滤 Screenshots 相簿 → 点最新一张 → 自动 OCR → 确认页 → [确认记账]
```
- 操作数：**5 次**（切 App、+、选择截图、选图、确认）；约 8–12 秒。
- 隐私：零权限（进程外选择器）。可靠性最高。[Official]

**Flow B：共享表单 · 快捷指令「记一笔」（P1）**

```
付款成功 → 截图 → 点左下角预览 → 点分享 → 选「记一笔」快捷指令
→ App Intent(IntentFile) 前台打开 App → OCR → 确认页 → [确认记账]
```
- 操作数：**4 次**；优势：**可从相册对历史截图批量补记**，不依赖先打开 App。
- 风险：共享表单里入口需滚动寻找；快捷指令首次配置成本（提供安装指引页）。[Official，真机验证体验 → Needs Device Test]

**Flow C：截屏自动化 + 文本预筛（P1→P2）**

```
付款成功 → 截图 →（系统自动化「截屏时」后台运行）
→ 快捷指令内置「从图像提取文本」→ 包含"支付成功/付款成功"才继续
→ 调用 App Intent 前台打开并传图 → 确认页 → [确认记账]
（非支付截图：预筛不命中，静默结束，零打扰）
```
- 操作数：**1 次（确认）**，支付场景几乎零负担。
- 风险：自动化后台执行可靠性、iOS 大版本行为差异、频繁截屏时后台耗电。→ **[Needs Device Test]**；Flow A 始终保底。

**Flow D：物理入口（Action Button / 轻点背面，P2）**

```
付款成功 → 截图 → 按动作按钮/轻点背面两下 → 快捷指令取「最新截图」（需相册权限）
→ 调用 App Intent → 确认页 → [确认记账]
```
- 操作数：**2 次**；代价：App 需申请相册读取权限（破坏"零权限"卖点），仅作进阶可选。

### 4.3 五维对比

| 维度 | Flow A 选择器 | Flow B 共享表单 | Flow C 自动化 | Flow D 物理键 |
|---|---|---|---|---|
| Speed | 5 步 | 4 步 | **1 步** | 2 步 |
| Reliability | **最高**（系统组件） | 高 | 中（后台执行受系统调度影响）[Needs Device Test] | 高 |
| Privacy | **零权限** | 零权限（图经快捷指令内存） | 图经快捷指令内存 | **需相册权限** |
| iOS 限制 | 无 | 快捷指令需手动配置一次 | 自动化策略可能随版本变化 | 需硬件支持（Action Button）|
| 实现复杂度 | 低 | 中（App Intent + 指引） | 中高（预筛快捷指令） | 低（复用 Flow C/D 快捷指令） |

### 4.4 结论（推荐组合）

- **P0 = Flow A**（保底、隐私最优、当天可用）。
- **P1 = Flow B**（共享表单 App Intent），并在首启页提供 30 秒快捷指令安装指引。
- **P1 末 → P2 = Flow C**（自动化 + 关键词预筛），真机验证后再推荐给日常使用。
- **P2 = Flow D**（Action Button，可选进阶）。
- 所有入口共用同一 OCR Pipeline 与确认页；**任何入口都不自动入账**（北极星指标 3）。

---

## 5. iOS Capability Verification（iOS 能力核实）

| 能力 | 版本基线 | 官方结论 | 标签 | 本项目采用 |
|---|---|---|---|---|
| PhotosPicker (PhotosUI) | iOS 16+ | 进程外选择器，免相册权限；`PHPickerFilter.screenshots`；`loadTransferable(Data)` | [Official] | ✅ Flow A 核心 |
| App Intents + IntentFile | iOS 16+（`openAppWhenRun` 16.4+） | Intent 可接收文件/图片参数并前台打开 App | [Official] | ✅ Flow B/C/D 核心 |
| Shortcuts 共享表单接收图片 | 现行 iOS | 快捷指令 Details 中开启"接收 共享表单中的图片" | [Official, Apple Support] | ✅ |
| Shortcuts 自动化「截屏时」 | 现行 iOS | 触发器存在 | [Official]；输入传递与后台可靠性 [Needs Device Test] | ✅（P1/P2） |
| Vision 文本识别 | `VNRecognizeTextRequest` iOS 14+；Swift 新 API `RecognizeTextRequest` iOS 18+ | `recognitionLanguages` 按优先级数组；支持 zh-Hans；`.accurate` 级别 | [Official] | ✅ 用 iOS 18 Swift API |
| VisionKit DataScannerViewController | iOS 16+ | 面向实时相机取景的文本扫描 | [Official] | ❌ 不适用相册截图导入 [Engineering Decision] |
| LocalAuthentication | 极早且稳定 | `LAContext` 生物识别；生物数据永不出安全隔区 | [Official] | ✅ App Lock |
| SwiftData（含 `#Index`） | iOS 17+（`#Index` 18+） | `@Model` / `#Predicate` / `#Index` / 历史追踪 | [Official] | ✅ 唯一持久层 |
| Data Protection | Entitlement | `com.apple.developer.default-data-protection = NSFileProtectionComplete`：静态加密，首次解锁前不可读 | [Official]；效果真机核验 [Needs Device Test] | ✅ |
| Swift Charts | iOS 16+ | 声明式图表 | [Official] | ✅ |
| Share Extension 独立 target | 长期可用 | 可接收图片；内存受限；自动打开宿主 App 不受保证 | [Official + Needs Device Test] | ❌ **不采用**——用"快捷指令+App Intent"实现共享表单入口，省一个 target 与 App Group 复杂度 [Engineering Decision] |
| App Groups | — | 仅多 target 共享容器需要 | — | ❌ 不需要（无扩展 target）[Engineering Decision] |
| 第三方依赖 | — | — | — | **0 个**（目标达成 [Engineering Decision]） |

---

## 6. OCR Technical Design（OCR 技术设计）

### 6.1 Pipeline 总览（模块边界即测试边界）

```
PhotosPicker / IntentFile 图片输入
        ↓
ScreenshotImportService        （加载 Data、内存生命周期管理）
        ↓
ImagePreprocessor              （方向校正、降采样长边≤1600px、可选主色弱信号）
        ↓
TextRecognitionService         （Vision 适配层：Image → [OCRBlock]）
        ↓                      ——— 以上依赖 UIKit/Vision，以下全部位于 LedgerCore（纯 Foundation，Windows 可测）———
PaymentParser
  ├─ Normalizer                （全角→半角、¥/￥剥离、OCR 混淆修正）
  ├─ PlatformDetector          （微信 / 支付宝 / 未知）
  ├─ PaymentStatusDetector     （成功 / 失败 / 处理中 / 退款 / 未知）
  ├─ AmountExtractor           （[AmountCandidate] + 评分排序）
  ├─ MerchantExtractor         （锚点提取，宁缺勿错）
  ├─ CategoryRecommender       （规则 → 历史 → 关键词 → 其他）
  └─ ConfidenceScorer          （amountConfidence + overall 门控）
        ↓
PaymentResult {platform, status, amount?, amountConfidence,
               merchant?, merchantConfidence, suggestedCategory,
               candidates, warnings}
        ↓
ConfirmationViewModel → Confirmation UI（状态机见 6.11）
```

### 6.2 图像预处理

- 方向：按 EXIF/`CGImagePropertyOrientation` 校正（PhotosPicker 图片可能带元数据）。
- 降采样：长边 ≤ 1600px——识别率不降（Vision 内部亦重采样），内存与耗时显著下降（Share 类场景内存经验值紧张 [Engineering Decision]）。
- 弱信号（可选，v1.x）：顶部区域主色相采样（微信绿 / 支付宝蓝）作平台判别辅助分，仅 +2 分级别，绝不单独定平台。[Engineering Decision]

### 6.3 Vision 调用参数 [Official]

```swift
let request = RecognizeTextRequest()          // iOS 18+ Swift API
request.recognitionLanguages = ["zh-Hans"]    // 简中优先
request.usesLanguageCorrection = false        // 金额/商户名禁用语言纠错，防止"改对改错"
request.recognitionLevel = .accurate
// customWords: 如暴露，注入 ["微信支付","支付宝","收款方","实付","付款金额"] 提升关键词命中率（实现时核对新 API 属性面）
```
输出每个观察转 **OCRBlock**：`{ text, rect(归一化，转为 UIKit 顶左坐标系), confidence, estimatedLineHeight }`。

### 6.4 文本归一化（Normalizer）

- 全角→半角：`０-９ Ａ-Ｚ ａ-ｚ ￥ ，`。
- 货币符号剥离记录：`¥ / ￥ / RMB / 元` 前后缀。
- OCR 混淆修正（仅数字上下文）：`l/I→1`、`O/o→0`、`，→.`、`。→.`、`B→8`（金额位）。
- 空白折叠、行序按 rect.y 重排。

### 6.5 PlatformDetector（平台识别）

关键词计分（命中即累加，非单关键词决定），并叠加版式先验：

| 平台 | 正向词 | 版式先验 |
|---|---|---|
| 微信支付 | 微信支付 / 微信 / 零钱 / 零钱通 / 收款方 / 商户单号 / WXPAY | "支付成功"大标题 + 居中大金额 + 下方"收款方"行 |
| 支付宝 | 支付宝 / 余额宝 / 花呗 / 付款方式 / 订单号 / Alipay | "付款成功/支付成功" + 居中大金额 + "收款方"行 |
| 未知 | 得分 < 阈值 | 按"通用支付成功页"降级解析，platform=unknown |

禁止固定屏幕坐标判定（spec §22）；坐标只以**相对版式关系**参与打分。

### 6.6 PaymentStatusDetector（支付状态）

| 状态 | 关键词 | 行为 |
|---|---|---|
| success | 支付成功 / 付款成功 / 交易成功 / 已支付 | 正常进入金额提取 |
| failed | 支付失败 / 付款失败 / 交易失败 | **终止**：提示"这是一张支付失败页面，不会记账"，提供 [关闭] |
| processing | 处理中 / 银行处理中 / 等待付款 | **终止**：提示可稍后再截；不记成功支出 |
| refund | 退款成功 / 已退款 / 退款金额 | 引导记为收入-退款（`isRefund=true`），金额取"退款金额"标签邻接值 |
| unknown | 无命中 | 允许继续但 confidence 上限 0.90，UI 显示"未能确认支付状态" |

### 6.7 AmountExtractor（金额候选与评分）

**正则**（归一化文本上执行）：
```
(?<![0-9.,])((?:¥|￥|RMB\s?)?\s?\d{1,3}(?:,\d{3})+(?:\.\d{2})?|\d+(?:\.\d{1,2})?)\s*(?:元)?(?![0-9%])
```
**AmountCandidate**：`{ amountCents: Int64, rawText, rect, nearbyText, score, reasons: [String] }`

**评分表（核心逻辑，全部可在 LedgerCore 单测）**：

| 因子 | 分值 | 说明 |
|---|---|---|
| 标签邻接（同行左侧 / 上 1.5 行高内）："实付 / 实付款 / 付款金额 / 支付金额 / 本次支付 / 合计" | **+40** | spec §24 正向词 |
| "支付成功页"大字：rect 高度 > 全图中位数 ×1.4 且水平居中 | **+30** | 成功页版式主特征 |
| 带 ¥/￥ 符号 | +15 | |
| 两位小数 | +10 | |
| 负向标签邻接："优惠 / 优惠券 / 立减 / 红包 / 积分 / 原价 / 单价 / 余额 / 可用余额 / 满减 / 节省 / 共N件 / 退款金额" | **−50** | spec §24 负向词 |
| 与 failed/processing 状态同屏 | −20 | |

**组合场景验证（spec §51）**：`订单金额¥100 / 优惠¥20 / 实付¥80` → "订单金额"不在正向表（无加分），"优惠"强负分，"实付"强正分 → 首选 ¥80.00 ✅。`¥0.01 / ¥1 / 38.50元 / RMB 38.50 / ￥38.50` 全部由正则+归一化覆盖。

### 6.8 MerchantExtractor（商户提取，宁缺勿错）

- 锚点词：`收款方 / 商家 / 商户 / 付款给 / 收款商户`；取锚点**右侧同行**或**下方 2 行高内**的最近非数字文本。
- 过滤词：`本人 / 零钱 / 零钱通 / 银行卡 / 余额 / 订单号 / 单号 / 支付时间 / 转账单号`。
- 无锚点回退：图像顶部 40% 区域内首个非数字、非状态词文本，**merchantConfidence 封顶 0.45**。
- **merchantConfidence < 0.50 → merchant = nil**（spec §27：金额 0.98 + 商户 0.42 时，商户留空，绝不猜错）。

### 6.9 CategoryRecommender（智能分类，全部本地）

优先级：**MerchantRule 精确/前缀匹配**（归一化商户 key）→ **历史投票**（同 key 近 90 天多数分类）→ **内置关键词规则表**（约 40 条：咖啡/茶/餐/外卖→餐饮；滴滴/打车/地铁/加油→交通；超市/便利店/百货→购物；药/医院→医疗；话费/会员→订阅；酒店/机票/火车→旅行；Apple/App Store→数码 …）→ `其他`。
学习闭环在确认时发生（见 §11.5）。

### 6.10 ConfidenceScorer（置信度与门控，对齐 spec §25）

```
amountConfidence = 0.5×visionConfidence + 0.3×normalize(score) + 0.2×statusBonus
```

| amountConfidence | UI 行为 |
|---|---|
| ≥ 0.95 | 金额默认选中，一屏一次确认 [确认记账] |
| 0.70 – 0.95 | 金额默认选中但**黄色高亮"请核对"**，一键可改 |
| < 0.70 | 明示"没有找到足够可信的支付金额"，展示候选 chips（次优候选）+ [手动输入] |
| 多候选分差 < 0.15（≥2 个） | 多金额候选态：横向候选 chips 供点选 |

**验收口径**：建立匿名化 fixture 集（微信/支付宝真实版式重绘 + 开发期真机截图匿名化，均不入 Git，spec §52），金额首选命中率目标 ≥ 95%，错误必不"沉默记错"。

### 6.11 Confirmation UI 状态机

```
states: highConfidence / mediumConfidence / lowConfidence / multiAmount
      / statusFailed / statusProcessing / refund / noAmount / ocrError
每态: 主文案 + 主操作 + 次操作（详见 PRD §屏幕定义）
通用: 点金额→数字键盘 sheet；点分类→分类 sheet；点平台/时间→minor 编辑；[确认记账] 恒为主按钮
```
布局（非表单）：居中大金额 → 商户（可空）→ 分类 pill → 平台·时间行 → 主按钮。禁止传统 Form 堆叠（spec §26）。

### 6.12 降级矩阵

| 输入情形 | 行为 |
|---|---|
| 裁剪截图（只有金额） | platform/status=unknown，金额正常提取，置信上限 0.90 |
| 深色支付页 | Vision 无损（文本级），预处理不做反色 [Engineering Decision] |
| 多金额（订单/优惠/实付） | §6.7 评分消歧，失败则进 multiAmount 态 |
| 无金额 | noAmount 态：候选 chips / 手动输入 |
| 模糊/OCR 噪声 | ocrError 态：中文错误文案 + [重试] [手动记账] |

---

## 7. Information Architecture（信息架构）

**决策：4 Tab + 中央主操作，而非 5 Tab、更非 8 入口。**

```
┌──────────────────────────────────────────┐
│  首页          流水       统计       设置   │  ← TabView
│            （含搜索）                      │
│                                          │
│                 ( + )                    │  ← 中央主按钮
│          「记一笔」Sheet：                 │
│     [ 截图记账 ｜ 手动记账 ]（默认截图）     │
└──────────────────────────────────────────┘
下沉入口：预算 = 首页预算卡 → 预算页（设置内亦有）
        搜索 = 流水页原生 .searchable（非独立 Tab）
        分类管理 = 设置内
```

**理由：**
- 8 个页面 ≠ 8 个入口。高频路径（记账、看本月花费）一步可达；统计与设置天然低频。
- 截图记账与手动记账共享一个入口但默认截图态——把产品命题（截图优先）直接编码进 IA。
- 搜索依附流水（场景：找一笔历史），独立 Tab 是 Tab 浪费；原生 `.searchable` 获得系统级搜索体验。
- 对比 5-Tab 方案（首页/流水/+/统计/设置）：一致，但明确"+"是 sheet 而非 Tab，规避 Tab 语义混乱；对比 3-Tab（首页/流水/设置 + 统计入首页）：统计访问成本变高，4-Tab 成本为零且不臃肿。[Engineering Decision]

---

## 8. Core Screens（核心页面定义）

| # | 页面 | 目的 | 主操作 | 信息层级 |
|---|---|---|---|---|
| 1 | **首页** | 2 秒回答"这个月花了多少" | 进入截图记账（+） | P0 本月支出英雄数字；P1 结余/本月收入/预算环形/今日支出；P2 最大分类/近 5 笔 |
| 2 | **流水** | 找到并管理任何一笔 | 搜索 / 点行进详情 | 按日分组+日小计；行=分类icon+商户 / 分类·平台小字 / tabular 金额；swipe 删除、编辑 |
| 3 | **记一笔 Sheet** | 两类录入的统一入口 | 截图（默认）/手动 切换 | 分段控件 + 内容区；无表单 |
| 4 | **OCR 确认页** | 全 App 最重要的交互 | [确认记账] | 居中大金额 → 商户 → 分类 pill → 平台·时间；状态机态文案见 §6.11 |
| 5 | **手动记账** | 不依赖 OCR 完整记账 | [保存] | 金额大字+系统数字键盘第一；支出/收入切换；分类宫格；备注/日期渐进披露 |
| 6 | **交易详情/编辑** | 核对与修改 | [保存] / swipe 删除 | 只读展示+进入编辑；来源/平台/置信度小字（透明但不喧宾） |
| 7 | **统计** | 看懂钱花在哪 | 月份切换 | 月支出/收入/结余头行；月趋势 BarMark；Top 分类水平条形+占比；环比 chip |
| 8 | **预算** | 月预算管理 | [设置预算] | 环形进度 + 预算/已花/剩余三数；超支态换警示表达（非纯红） |
| 9 | **搜索态**（流水内） | 定位历史 | 系统搜索 | 结果沿用流水行样式；空结果专属文案 |
| 10 | **设置** | 安全/数据/记账偏好 | — | Inset grouped：安全(Face ID)/数据(导出/清空)/记账(分类管理/月预算)/关于(版本/隐私说明) |
| 11 | **锁定遮罩** | 后台防窥 | Face ID 解锁 | 全屏模糊+logo+[解锁]；App Switcher 中替代真实内容（spec §46） |
| 12 | **首启欢迎** | 30 秒说明 | [开始记账] | 单屏：一句话 + 三步图示（截图→识别→确认）；**无多页 Carousel**；权限零预请求（spec §43） |

---

## 9. MVP 与优先级（P0 / P1 / P2）

| 级别 | 内容 | 对应 Stage |
|---|---|---|
| **P0（v1.0 必须）** | SwiftData 模型 + Int64 金额系统 + 设计系统 tokens；手动记账（增删改查）；流水（分组/搜索/swipe/筛选基础）；首页（P0/P1 信息）；统计（月趋势+分类构成+环比基础）；总月预算；**截图记账 Flow A（PhotosPicker→OCR Pipeline→确认页）**；状态检测与低置信兜底；重复检测（双指纹+警告 UI）；Face ID 锁 + 隐私遮罩；CSV 导出（UTF-8 BOM）；设置页；全部空态/错误态中文文案；Dark Mode；无障碍基线 | Stage 2–12, 14, 15 |
| **P1（v1.x）** | Flow B 共享表单快捷指令（App Intent+安装指引）；Flow C 自动化+预筛；MerchantRule 学习强化；分类预算；统计月份横滑与完整环比；JSON 备份；重复检测增强（查看已有记录入口细化） | Stage 13 等 |
| **P2（v2 可选）** | Flow D Action Button / Back Tap；周期交易；退款关联原交易；分类自定义排序与别名；CSV 回导 | — |

---

## 10. Visual Specification（视觉规格）

### 10.1 Typography（中文优先）

| 用途 | 规格 |
|---|---|
| 首页英雄金额 | `.system(size: 40 @ScaledMetric, weight: .semibold, design: .rounded)` + `.monospacedDigit()` |
| 列表/确认页金额 | 系统正文 17pt `.semibold` + `.monospacedDigit()`，右对齐 tabular |
| 行标题（商户） | 17pt body，`Label` |
| 行副题（分类 · 平台） | 13pt footnote，`SecondaryLabel` |
| 分组 header | 13pt footnote，`SecondaryLabel` |
| 英雄数字以下层级 | 全部语义 textStyle（自动 Dynamic Type） |

### 10.2 金额格式化（UI 层唯一职责）

`3850 → ¥38.50`；`¥` 紧贴首位数字；千分位 `,`；两位小数恒显（整数 ¥100 → `¥100.00`）；支出 `−¥19.90`（U+2212 减号）、收入 `+¥12,000.00`；`NumberFormatter(locale: zh_CN, currency: CNY)` 为底 [Official]，封装进 `MoneyFormatter` 单测。

### 10.3 Color

- 界面基底：`SystemBackground / SecondarySystemBackground / Label / SecondaryLabel / Separator`。
- **Accent：系统默认 tint（systemBlue），不自建品牌色** [Engineering Decision]——最克制、双模式零风险、与系统组件（开关/进度/高亮）天然一致。
- 语义金额：支出 = 主 Label 色 + `−` 前缀（**不着色**）；收入 = `systemGreen` + `+` 前缀。符号+色彩双编码，色弱可用（spec §7/§40）。
- 图表：accent 为主；分类 12 色环采用**低饱和 muted 色板**（Light/Dark 各一套 asset，对比度 ≥ 3:1），绝不用霓虹色。

### 10.4 Spacing / Radius / Separator / Icon

- Spacing 阶梯：`4 / 8 / 12 / 16 / 20 / 24 / 32`；列表行内边距用系统默认（16）。
- Radius：列表/系统容器用系统值；自绘容器最多 12–16 continuous 曲线，**每屏至多一处卡感**。
- Separator：系统默认 inset grouped 分隔线。
- Icon：SF Symbols；列表分类 icon = 28×28 `secondarySystemFill` 圆角容器内 15pt symbol；Tab/Toolbar 用系统默认尺寸。分类 symbol 对照（餐饮 `fork.knife`、交通 `car.fill`、购物 `bag.fill`、娱乐 `gamecontroller.fill`、居住 `house.fill`、医疗 `cross.case.fill`、教育 `book.fill`、数码 `desktopcomputer`、旅行 `airplane`、订阅 `arrow.triangle.2.circlepath`、人情 `gift.fill`、其他 `circle.grid.2x2.fill`；收入：工资 `banknote.fill`、奖金 `sparkles`、退款 `arrow.uturn.left`、投资 `chart.line.uptrend.xyaxis`、转账 `arrow.left.arrow.right`、其他 `circle.grid.2x2.fill`）。**无 Emoji。**

### 10.5 Charts / Motion / Haptics / 双模式 / 无障碍

- Charts（Swift Charts [Official]）：月趋势 `BarMark`（日粒度聚合）；分类构成用**水平条形 + 百分比**（比饼图更可读、更 Apple）；scrubbing 高亮；月份切换横滑。
- Motion：系统默认转场；3 处微动效——记账成功（✓ symbol + 一次轻弹）、OCR 处理（进度+阶段文案）、金额 `contentTransition(.numericText)`；`Reduce Motion` 全部降级为淡入。
- Haptics 仅 4 处：记账成功 `.success`、删除 `.warning`、OCR 完成 `.success(light)`、分类选择 `selection`。
- Light/Dark 第一天达成：全部 semantic token，无硬编码色；图表色板双模式 asset。
- 无障碍：Dynamic Type（自定义字号走 `@ScaledMetric`）；VoiceOver 金额读"支出，19.90 元"；对比度 ≥ 4.5:1；触控 ≥ 44pt；Reduce Motion/Transparent 文字跟随系统。

---

## 11. Data Architecture（数据架构）

### 11.1 金额表示

**`Int64 cents` 唯一真源**（spec §9）：模型存 `amountCents: Int64`（恒为正数，方向由 type 表达）；比较、求和、预算扣减全部整数运算；`MoneyFormatter` 仅在 UI 层做 `3850 → ¥38.50`。禁止 Float/Double 参与任何财务计算。[Engineering Decision]

### 11.2 SwiftData Schema（V1）

```swift
enum SchemaV1: VersionedSchema {
    @Model final class Transaction {
        @Attribute(.unique) var id: UUID
        var type: TxnType                       // expense / income
        var amountCents: Int64                  // > 0
        var categoryID: UUID?                   // → Category
        var merchant: String?                   // 展示名
        var merchantKey: String?                // 归一化 key（规则/查重用）
        var note: String?
        var transactionDate: Date
        var createdAt: Date
        var updatedAt: Date
        var source: TxnSource                   // manual / screenshotPicker / shareSheet / shortcut / import
        var platform: PayPlatform               // wechat / alipay / other / unknown
        var ocrAmountConfidence: Double?        // 仅数值，绝不存 OCR 全文
        var contentHash: String?                // 截图原文件 SHA-256（强查重）
        var fingerprint: String?                // platform|amount|merchantKey|分钟桶（弱查重）
        var isRefund: Bool
        #Index<Transaction>([\.transactionDate], [\.contentHash], [\.merchantKey])   // iOS 18+ [Official]
    }
    @Model final class Category { id, name, symbol, kind(expense/income), sortOrder, isSystem }
    @Model final class Budget    { id, monthKey "2026-09", amountCents, categoryID? }   // nil = 总预算
    @Model final class MerchantRule { @Attribute(.unique) merchantKey, categoryID, hitCount, updatedAt }
}
```
说明：不用关系（relationship）而存 `categoryID`——单机无级联需求，查询走内存 map，schema 更稳。[Engineering Decision]

### 11.3 重复检测（spec §30）

- **强指纹** `contentHash`：同一张截图文件再导入 → 必中。
- **弱指纹** `fingerprint`：`platform + amountCents + merchantKey + transactionDate(分钟桶)`；同金额同商户不同时间不误伤（spec §51 用例），同商户同金额不同商户不误伤。
- 命中弱指纹 → 确认前弹警："这笔 ¥38.50 可能已经记录过。"+[查看已有记录] [仍然添加] [取消]。

### 11.4 查询与列表性能

按月分区取数（`#Predicate` on `transactionDate`），分组在内存完成（单机数据量级 < 10⁴ 行）；统计聚合走内存 reduce，不引第三方 DB。

### 11.5 MerchantRule 学习算法

确认记账时：若用户**修改了推荐分类** → `MerchantRule(key).hitCount += 1` 并指向新分类；推荐时规则命中直接采用，`hitCount` 衰减（90 天未命中权重减半）防旧规则僵化。[Engineering Decision]

### 11.6 种子数据与 Demo Data

系统分类按 spec §29 内置（`isSystem=true` 不可删，可隐藏）；DEBUG 构建提供 §53 所列 Demo 数据一键填充，UI/图表/搜索/暗色全链路自检用，Release 不含。

### 11.7 导出（spec §34）

CSV（**UTF-8 + BOM**，Excel 中文直开）：`日期, 类型, 金额, 分类, 商户, 备注, 来源, 支付平台`；金额两位小数字符串。JSON 备份列 P1。导出文件走系统分享面板，用后即弃（临时目录清理）。

### 11.8 迁移

`VersionedSchema` 起步 V1；破坏性变更走新 Vn + `SchemaMigrationPlan`；导出即兜底（数据永远可带走）。

---

## 12. Privacy & Security（隐私与安全）

### 12.1 威胁模型（spec §47，务实版）

| # | 威胁 | 风险 | 措施 |
|---|---|---|---|
| 1 | 别人拿到手机（解锁态） | 看到账本 | 可选 Face ID 锁（LocalAuthentication）；生物数据由系统管理，App 永不接触 [Official] |
| 2 | 数据库文件泄漏（备份/iTunes） | 静态数据外流 | Data Protection entitlement = `NSFileProtectionComplete` [Official]；真机核验 [Needs Device Test] |
| 3 | 支付截图泄漏 | 隐私泄露 | **截图永不落盘**：内存加载 → OCR → 释放；不存缩略图 |
| 4 | OCR 文本泄漏 | 隐私泄露 | OCR 全文仅内存；DB 只存 `ocrAmountConfidence` 数值；不落库、不上传、不打日志 |
| 5 | Debug/系统日志 | 敏感信息进入日志 | 日志纪律：Release 零业务日志；DEBUG 亦禁 OCR 原文与金额，仅打阶段码（如 `parse=ok cand=3`） |
| 6 | App Switcher 快照 | 背后偷窥 | `scenePhase != .active` 时隐私遮罩盖全屏（spec §46） |
| 7 | CSV 导出 | 明文导出外流 | 用户显式触发；临时文件即用即删；设置页提示"导出文件含全部账目，请妥善保管" |
| 8 | 本地备份 / 换机 | 数据丢失 | 明示"无云恢复"；CSV/JSON 导出为唯一保险（产品立场：可控 > 自动） |
| 9 | 第三方 SDK | 供应链 | **零第三方依赖**，无网络权限需求，无可泄漏通道 |

### 12.2 明确不做（防过度设计）

自研加密协议、越狱检测、反调试、截图水印检测、网络上报开关——全部不做。[Engineering Decision]

---

## 13. Implementation Plan（实施计划：Vertical Slices）

### 13.1 仓库结构（Windows 侧即开始建设）

```
D:\IOS记账工具\
├─ docs/                        # 本报告、PRD、阶段纪要
├─ project.yml                  # XcodeGen 工程定义（App target + tests）
├─ Packages/
│  └─ LedgerCore/               # 纯 Foundation：Money/Normalizer/Parsers/
│     ├─ Sources/               #   Scorer/CategoryRules/Dedupe/Models
│     └─ Tests/                 # swift test（Windows 可跑 [Engineering Decision]）
├─ App/                         # SwiftUI 壳：Views/ViewModels/Vision 适配层/
│                               #   SwiftData 存储/Export/AppIntents
├─ AppTests/                    # Mac 侧 XCTest（Vision 适配 mock、持久层）
└─ Fixtures/                    # 匿名化 OCR fixtures（.gitignore 保护，spec §52）
```

### 13.2 阶段切片（对齐 spec §57–70，每片 Build → Test → Inspect → Fix → Continue）

| Stage | 目标 | 交付物 | 验证门 | 本机/Mac |
|---|---|---|---|---|
| 2 Foundation | 工程骨架 | project.yml、LedgerCore（Money/Models/Formatter）、tokens、Demo data | LedgerCore 单测全绿（金额格式化/四则） | 本机（swift test）+ Mac build |
| 3 Manual Accounting | 无 OCR 完整记账 | 手动记账/流水/详情/编辑/删除/搜索 | 增删改查持久化测试 | 本机逻辑 + Mac UI |
| 4 Dashboard | 首页 | 本月支出/收入/结余/今日/预算卡/近期 5 笔 | 聚合逻辑单测 + 双模式截图审查 | Mac 截图 |
| 5 Statistics | 统计 | 月趋势/分类构成/环比 | 聚合单测 + 图表截图 | Mac 截图 |
| 6 Screenshot Import | 图片进 App | PhotosPicker(screenshots)→Data→展示 Processing | 加载与释放审计（无落盘） | Mac |
| 7 Vision OCR | 文本层 | Vision 适配层 → [OCRBlock] | 中文/数字/¥ 识别冒烟（真机截图） | **Mac/真机** |
| 8 Parser | 理解层 | Platform/Status/Amount/Merchant/Confidence | **LedgerCore fixture 单测优先（§51 全用例）** | **本机为主** |
| 9 Confirmation UX | 核心交互 | 确认页状态机 | 状态机单测 + 操作数实测 ≤5 | Mac 截图审查 |
| 10 Duplicate | 查重 | 双指纹 + 警告 UI | 指纹碰撞/不误伤单测 | 本机 + Mac |
| 11 Budget | 预算 | 月预算 + 环形 | 预算计算单测 | Mac 截图 |
| 12 Privacy | 安全 | Face ID/遮罩/Data Protection/日志审计 | 清单核查 | **真机** [Needs Device Test] |
| 13 Fast Entry | 快捷入口 | Flow B/C（AppIntent+快捷指令指引页） | 真机端到端 | **真机** [Needs Device Test] |
| 14 Export | 导出 | CSV(UTF-8 BOM) | 编码/字段快照测试 | 本机逻辑 + Mac |
| 15 Polish | 打磨 | §71 全清单审查（对齐/间距/层级/双模式/空态/错误态/无障碍） | 逐屏截图对比 | Mac 集中会话 |

### 13.3 Mac 会话清单（集中验证时逐项执行）

`xcodegen generate` → `xcodebuild test` → 模拟器逐屏截图（Light/Dark × Dynamic Type 两档）→ 真机：Vision 真实截图冒烟、Face ID、快捷指令流、Data Protection 核验。

---

## 14. Risks（风险清单）

| 风险 | 影响 | 缓解 | 标签 |
|---|---|---|---|
| **无 Mac 常驻，UI 迭代验证滞后** | 项目最大工程风险 | LedgerCore 高测试覆盖；UI 一次写成 + Mac 集中审查会话；文档先行减少返工 | [Engineering Decision] |
| OCR 对真实微信/支付宝截图准确率未知 | 核心命题 | 真机截图匿名化 fixture 先行（不入 Git）；置信门控保证"不确定必问"，坏情况是"多一次手动"而非"记错账" | [Needs Device Test] |
| 「截屏时」自动化后台可靠性 | Flow C 体验 | Flow A 永远保底；预筛避免误打扰；真机验证后再推荐 | [Needs Device Test] |
| iOS 26 Liquid Glass / iOS 27 视觉大改 | UI 需返工 | 全标准组件，自动跟进系统；不自绘材质 | [Official] |
| SwiftData 演进/成熟度 | 数据层返工 | Schema 极简 + VersionedSchema + CSV 导出兜底 | [Official/Engineering Decision] |
| Data Protection 真机行为 | 安全声明 | 真机核验后再写入隐私说明文案 | [Needs Device Test] |
| 快捷指令配置门槛（Flow B/C） | 用户弃用 | 首启页 30 秒图形化指引 + 一键跳转快捷指令 | [Engineering Decision] |
| 单人产品动力衰减（第三指标） | 项目夭折 | 北极星 1（≤5 步）每个 Stage 复测；功能决策原则 §76 常驻 | — |
| 金额解析极端 case（全角/混淆/裁剪） | 记错账 | §6.4 归一化 + §6.12 降级矩阵 + fixture 单测先行 | [Engineering Decision] |

---

## 15. Final Recommendation（最终结论）

**我们最终准备构建的 App 是：** 一个部署目标 iOS 18、以系统组件为骨架的简体中文单机记账 App。它的心脏是一条**设备端 OCR Pipeline**——微信/支付宝支付截图经 Vision 识别后，由可单测的纯逻辑层（平台/状态/金额候选评分/商户锚点/置信门控）产出一个"诚实"的结果，再经一屏极简确认落账（Int64 分存储于 SwiftData，本地加密，永不上传）。它的入口是分层的：P0 用零权限的 PhotosPicker 截图相簿（5 步内完成记账），P1 加共享表单与截屏自动化把路径压到 1–2 步。它周围的器官全部从简但完整：手动记账、日分组流水与搜索、月统计两图、总预算环形、Face ID 锁与隐私遮罩、UTF-8 CSV 导出。零第三方依赖、零服务器、零 iCloud。**Discovery 阶段无不可逆决策待确认，建议直接进入 Stage 2（Foundation）。**

---

## 附录 A：参考资料

- Apple Newsroom：iOS 27 更新发布（2026-09）
- Apple Developer：Vision `RecognizeTextRequest` / `recognitionLanguages`（iOS 18+）
- Apple Support：快捷指令"接收共享表单中的项目"
- WWDCNotes：Shortcuts 自动化触发器（含 Screenshot）；WWDC24 What's new in SwiftData（`#Index`）
- App Store / docs.qianjiapp.com：钱迹功能与权限说明
- Apple HIG（Human Interface Guidelines，2026 现行版）

*（以上均为 Discovery 期间联网核实之来源；具体 URL 已在研究过程中访问验证。）*
