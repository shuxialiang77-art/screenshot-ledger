# Stage 实施记录与 Mac 验证清单

更新时间：2026-12-11。**2026-12-11 第二批交互修复（Stage 47，§44）**：§43.5 第二批 18 项候选 + 5 条 §43.5 枚举遗漏补（A1/A4/A8/A12/B5——对照 R1 原始 38 条勾销时发现编号断点即遗漏）共 **23 件全部落地**：A9 金额无效值报错不关页 / A10 收入退款集合控件移除（确认页+手动页六处门禁）/ A11 日期 chip 变橙+「记在昨天」/ B4 明细月头补「净 ¥X」辅助数（毛口径配平+跨页核账）/ B6 日常页补 toolbar + 消灭幽灵指引+汇总行月份词跟随 / B7 专项行「累计」标注 / B9 日期头 ⊕ 暗示+未来日期点按=补记（消「点按不可长按可写」矛盾）/ B10 筛选时间范围 Toggle 化+「不限」显式文案 / B11 心情打卡跟随所选日 / B12 添加预算只列真实支出分类+横幅口径词随开关 / B13 安全可花单笔 Toggle 改三态 Menu（跟随自动推断/计入/不计入，可回推断态，「已手动旁路」术语废弃）/ C4 储蓄详情页「编辑计划」入口（接通既有编辑表单）/ C5 导入 0 行也渲染添加按钮 / C6 完成态「另有 N 笔」与预览同口径复算 / C7 导入行切收支清分类 override / C9 编辑保存后展开已覆盖组+商户框接 FocusState 消键盘互压 / C10「不再提醒」改「永不合并」中性样式 / C11 定期账单删除专用披露「该期永久跳过」/ C12 愿望「已逾期」徽标+归档多选删除修复 / C13 关锁先验证（tryDisableLock，[Needs Device Test]）+秒开 sheet 与锁屏竞争改 pending 补开 / OCR 零钱通·余额宝划转置信降级（专名+方向词双条件防「付款方式 余额宝」误伤，压 0.55 必过低置信阈值走既有黄提示）/ OCR 无锚点多金额取小（labelDelta 全零才触发，−45 抵消居中大字版式加分）/ 遗漏补：A1 拆分继承 excludeFromStats/excludeFromBudget/includeInSafeToSpend、A4 快速文字状态行改述已填入值、A8 新建模式补分类/日期/类型脏检查、A12 拆分页完成键改「收起」、B5 首页环比 chip 锁死 headline 口径。验证：**LedgerCore 572/572 全绿（+6，TZ=UTC 复跑过）+ LedgerTests 148 过/1 跳 + LedgerUITests 36/36 全过（含重写的安全可花三态 Menu 用例与转账放弃确认用例；Stage 46 商户合并 flake 本轮一次过）**；截图审查 Light 全套+nightBrown 深色+xcresult 附件收割 17 张（B5/B9/B10/A11/A10 双态/B13 三态/A4 全部现形；simctl appearance dark 在 iOS 26 模拟器对 App trait 不生效，深色走 `-theme nightBrown`）。此前：**2026-12-11 全功能交互歧义审查 + 第一批修复（Stage 46，§43）**：用户发起「审核所有功能代码、逐功能检查交互逻辑是否合理/是否歧义，并与 arena.ai 讨论（prompt 必须带角色设定与必备经验能力）」——三路并行代理走查（主链路/浏览面/管理辅助面）+ Agent 精读交叉验证得 **38 条问题清单**（4 P0：储蓄「删除主计划」确认按钮空操作只关页不删、删备用方案弹窗承诺「不影响存入记录」实际级联删、清空数据确认漏列 5 类、`try? context.save()` 吞失败仍播「已记账」）；arena 两轮角色化评审（R1 裁决 35 真问题/A11 可接受/B8·B11 吹毛求疵 + Q2 盲区（2 条因已有双指纹/退款按原单月归属不成立）+ Q3 Top10 + Q4 修复文案 + Q5 口径规范；R2 五分歧收敛：B8 升级「安慰剂控件」、C1 文案按「如实告知连带删除」、A11 选日期 chip 变橙方案、OCR 零钱通→置信降级是真实缺口而「实付优先」已被 AmountExtractor 锚点覆盖、图表内口径切换=功能扩张改静态副标题），存档 `arena-outputs/arena-review-full-interaction-{...,r2-...}.md`。用户拍板：第一批 10 件修复（C1→C2→C3→A6→C8→A2→A3→B1+B3→A5→A7）+ B8 Toggle 化 + 首页预算块不补大额提示。全部落地：**C1** 删除主计划接线真实删除+`ensurePrimary` 就地修复无主态；**C2** 备用删除文案如实披露级联；**C3** 清空确认如实列全 10 类+「分类与账户不会被删除」；**C8** CSV/JSON 导出失败弹可读错误（新 exportErrorMessage alert）；**A6** 手动页 save()+新建分类+确认页 save() 三处 `try?` 改 do/catch——失败 rollback+error 触觉+「记账未成功」alert 留在本页，绝不播成功动画；**A2** 确认页退款关联随金额/日期变化重校验、失效即清（只清不重选）；**A3** handleTypeChange 校验分类归属新类型、不符即清（快速文字路径同款 contains 规则；转账→切回保留原分类）；**A5** 单笔滑动删除加 confirmationDialog（含金额+关联退款失效附注），与批量删除同口径；**A7** 确认页取消/下滑放弃确认（onAppear 学习套用后快照 hasUnsavedChanges + confirmationDialog + interactiveDismissDisabled，与手动页同规则）；**B1** 统计环比分子改 headlineExpense 与大数字锁死口径+年档分母同口径（原分子恒毛/分母随开关可反向）；**B2** ComparisonChip 加 `period` 参数（年档「比去年」，月档默认「比上月」）；**B3** LedgerCore `categoryDetail` 增 `linkedRefundCents`/`netTotalCents`（退款归属与 monthSummary.byCategory 逐字同构：目标=原单分类、按退款自身日期入区间、钳 0）+ 下钻页大数字改净合计+「原始支出 ¥X · 退款抵扣 −¥Y」辅助行+流水混排归属退款行（列表代数和=净合计）+毛口径图表注脚，+5 单测（净抵扣/归属跟原单/未关联与不计入不归属/钳 0/原单区间外仍归属）；**B8** 专项「首页显示」三态 Picker（自动≡始终显示两等价选项=安慰剂控件）降维单 Toggle「在首页显示」（nil 旧数据首次拨动固化显式值）。LedgerCore **566 全绿（+5）**；`xcodebuild test` 全量验证见 §43。第二批候选（未做）：B4 明细月头毛口径标注、B6 日常页空态指引、C4 储蓄编辑入口、C5/C6 导入空态与完成态口径、C7 导入行切收支清分类、A9 金额编辑静默失败、A10 收入集合 chip、A11 日期 chip 变橙、B9-B13、C10-C13、零钱通关键词置信降级。此前：**2026-12-11 开源发布 GitHub（Stage 45，§42）**：项目以公开仓库发布至 `github.com/shuxialiang77-art/screenshot-ledger`（MIT，署名 shuxialiang77-art）。**隐私审查先行**：真实支付截图两处（根目录 `支付截图/` 9 张 + `Fixtures/private/`）全部拦下不入库——`支付截图/` 此前竟不在 .gitignore，属最大险情已补；同时排除 `build/`、`.dd/`（隐藏构建产物含本机绝对路径）、`arena-outputs/`（260M 工作产物）、两份个人笔记（UI-完整优化方案/钱迹对照-十大优化点）、`mac-stage15.sh`（一次性本机脚本）、`.zcodeignore`；`com.liangshu.ledger` bundle id 与 App Group id 保留（改动会破坏小组件/深链，真机签名者按 DEPLOY.md §6 自改）。**开源必备件**：README 重写（功能表/隐私边界/快速开始/**AI 智能体一键部署提示词内嵌**）、`DEPLOY.md`（人机通用部署手册：前置检查→xcodegen→swift test→模拟器→验收五层 L1 命令/L2 测试/L3 启动/L4 界面/L5 交互→真机签名指引→故障排查）、CONTRIBUTING（铁律摘要）、SECURITY（GitHub 私密漏洞报告渠道）、MIT LICENSE、CI（`.github/workflows/swift-test.yml`：macOS runner 跑 LedgerCore swift test）、AGENTS.md 状态段翻新（Stage 2–44 已完成语境，去「Stage 15 待办」过时表述）。`Ledger.xcodeproj` 维持不入库（xcodegen 生成），`App/Fixtures/` 两个合成样例（微信 xlsx/CSV，测试运行时依赖）入库。**验证闭环**：本机 `swift test` 561 全绿 → git init（本地身份 shuxialiang77-art + noreply 邮箱，不动全局）→ 暂存清单红线核查（191 文件零泄漏）→ 推送；**E2E 独立部署验证**：全新上下文的 AI 智能体仅凭 README 部署提示词+仓库地址自主完成部署——环境检查→xcodegen 2.46→561 全绿→模拟器构建安装→`-demoData` 首页数据可见（L4）→XCUITest 抽查 3/3 真实点击通过（Tab 切换+手动记账全链路/流水搜索/「奶茶 15」快速文字识别，L5）；期间修复两处文档偏差（欢迎页按钮实为「开始记账」；`simctl uninstall` 不清 cfprefsd 域致 `hasOnboarded` 残留，补 DEPLOY 故障排查条目）；**URL 全新 clone 腿单独补测**（智能体当时用了本地目录）：`git clone` → 同 commit → 红线零泄漏 → 新目录测试通过。arena.ai 方案先行（`arena-outputs/arena-plan-opensource-2026-12-10T19-09-07-877Z.md`：六阶段拆解+验收标准，采纳其三档文件清单/提示词三处布局/「不预设未核实事实」原则）。CI 首跑因 GitHub 免费 macOS runner 容量排队超时失败（runner 未获得执行机器，非测试失败），已重跑观察。此前：Stage 2–19、22 已完成；**2026-12-11 安全可花（Stage 44，§41）：2.0 第四件收尾**——「到发薪日还能花多少」每天一答：LedgerCore `SafeToSpend` 纯函数（发薪日 1–31 小月钳制、月份锚点从月首推算防 1/31 加月漂移；周期=最近发薪日含当天→下次发薪日；主公式 可花=主线收入−周期已花(含大额,净关联退款)−未来固定预留(定期账单落点在周期内且未落账,已落账/skipped 不重复计)；**三态收入标记** nil=按分类推断(工资/薪类→主线,其余→旁路) true/false=手动永远优先,`includeInSafeToSpend` **false 不归一化成 nil**；大额单独成桶如实扣减；未来日期收支不预扣；透支负数不 clamp）；明细页「为什么是这个数」逐项展开+进账明细逐笔「计入可花」开关+透支红卡；首页预算卡下安全可花卡+未设置发薪日一行引导、预算页顶部同口径区块、设置→记账→发薪日、记账页/详情页收入开关（关联退款不显示）；**BackupStore v12→v13**（旧备份不抹本机标记；旧版本字面断言本轮起统一改 formatVersion 常量）；演示播种发薪日+周期锚定工资/奖金/大额机票（钳到 ≤now）；DEBUG `-show safeToSpend`/`-payday`/`-entryType income`；LedgerCore **561 全绿（+29）**+ LedgerTests **148 全绿（+6）**+ UITest 36 条全过（+2；2 条旧用例负载假败单跑复验过并加固 FAB 竞态）；截图 12 张 Light/Dark（`arena-outputs/stage44-safe-to-spend/`，明细页 12,000−3,716.40−2,621=5,637.10 与首页卡完全一致）；**实测坑：SwiftUI Toggle 对 XCUITest a11y 点按无响应必须坐标点按、themeCard 画在 NavigationLink 外层不渲染（padding+themeCard 须在 label 内容上）、fresh install 首启截图白屏先丢一张**；arena 复审间歇封锁按回退规则 Agent 自审（无需改码，待办观察 2 项，`agent-self-review-stage44-*`）。**2.0 四件（41 对账补漏/42 商户归一/43 大额不进预算/44 安全可花）全部交付。** 此前：**2026-12-10 大额支出不进预算（Stage 43，§40）**：2.0 第三件（docs/05 §4）——「装修 3 万把月预算打爆 500%」的弃用痛点闭环：账目级布尔标记 excludeFromBudget（**与 excludeFromStats 语义分开**，优先级 excludeFromStats ⊃ excludeFromBudget——大额要进统计如实反映花在哪，只是不参与预算考核）；LedgerCore `LedgerEntry.excludeFromBudget` + `LedgerAggregator.budgetSpending`（预算考核口径聚合：毛/净已花 + 分类预算口径 byCategory + 大额提示 count/cents；与 monthSummary 支出/退款/分类逻辑同构，**无标记时数值完全一致=老用户数字不跳变**；原支出被标记时关联退款同步跳过防虚低）；预算页 / 首页预算卡 / 小组件快照（**v3 快照可选字段 budget{Net,Gross}SpentCents，旧 v2 快照 decodeIfPresent 回落全口径**）三处同口径；预算页「另有 N 笔大额 ¥X 未计入预算」提示行 + 大额下钻页 `BudgetExcludedListView`（点进账目随时撤标）；入口=账目详情页（小票卡+列表两种布局）/手动记账页/导入预览编辑页三处开关 + 流水行「不进预算」徽标；Transaction 新可选列轻量迁移安全 + **BackupStore v11→v12**（旧备份**不触碰本机标记**，同 v10 collectionUUID 门卫惯例；旧 formatVersion 断言同步 3 处）；演示数据播种苏宁易购 ¥12,880 + 携程 ¥3,600 两笔大额（预算 6,000 若被计入会爆到 290%）；DEBUG 路由 `-show budgetExcluded`；LedgerCore **532 全绿（+12）** + LedgerTests 套件绿（+6 BudgetExclusionTests：nil 归一化/v12 往返/v11 兼容不抹本机/导入落库/收入行不生效）+ 截图 8 张 Light/Dark（`arena-outputs/stage43-budget-exclusion/`，口径守恒实测：统计 ¥20,609.30 − 大额 ¥16,480 = 预算已花 ¥4,129.30，日均还可花 ¥85.03=1870.70/22 精确吻合）。此前：**2026-12-10 商户归一化（Stage 42，§39）**：2.0 第二件（docs/05 §3）——相似商户名拆散统计的痛点闭环：LedgerCore 新增 `MerchantNormalizer`（同 key 集群无条件同组 + 互含 ≥3 字自动合并并查集传递闭包 + 2 字弱互含/前缀+编辑距离建议清单 + 排除对「拆开/不再提醒」可挡传递桥接 + 主名选举笔数最多平局最近），聚合层 `categoryDetail` 接 `merchantAliases` 参数走归一视图（金额守恒单测锚定），账目原始商户名/学习键/查重零改动；App 层新 `MerchantGroupRule` 模型（merge/split 双类，新表轻量迁移安全）+ **备份 v11**（旧备份兼容）+ 设置→记账→商户合并管理页（自动/手动/建议三区 + 新建合并 sheet(item:) 多选→指定显示名）+ 统计页分类下钻商户 Top 黄色建议提示条/行下别名披露/长按快捷合并/归一组下钻逐笔原始名；演示数据播种海底捞（自动归一）/美团系（弱互含建议）/永和系（模糊建议）；LedgerCore **520 全绿（+18，含复审锚点）**+ LedgerTests 136 过/1 跳/0 失败（+14）+ UITest 34 条（+2 全链用例；全量轮 33 过+1 负载假失败、单跑两次全过，同 testRefundSwipe 先例）；**实测坑：List 行内多按钮必须显式 `.buttonStyle(.borderless)`（默认样式整行联动，点「合并…」连带触发「不再提醒」）**、**带参 sheet 必须走 `sheet(item:)`（项目已有先例注释「id 稳定驱动」——isPresented+@State 预选会被吞成空，init 期 State(initialValue:) 不生效）**、拆开后建议按设计回归→UITest 无存在断言须用区标题锚点而非行文本。示例图 `arena-outputs/mock-2026-12-10-merchant-normalize/`（未获答复按图实施）；arena 复审完成（`arena-outputs/arena-review-stage42-merchant-normalize-*.md`，采纳 5 项含 P1-1 真实缺陷修复、其余核实为已覆盖或推断失实，LedgerCore 520 全绿）；截图 `arena-outputs/stage42-merchant-normalize/`。此前：**2026-12-08 快速文字自动识别分类（Stage 40，§37）**：用户实报手动记账页输入「辣子鸡拌面 23 / 昨天霸王茶姬 24」不识别分类（希望先自动识别、错了再手改，并学习现有明细的分类习惯）；落定三层：① `CategoryRecommender` 补菜品/主食高频词 28 个（拌面/麻辣烫/盖浇饭等）+ 新增**泛化主食后缀兜底表** `expenseSuffixRules`（hasSuffix 面/饭/粉/粥/菜/餐 → 餐饮，仅支出仅商户名；「面膜/面料」不以面结尾不误伤，主表先行保护位 `奶粉/面粉→购物`），OCR 确认页同引擎自动受益；② LedgerCore 新增 `HistoryCategoryLearner`（历史明细模糊学习：商户精确=3 分/互含=2 分/备注=1 分，采纳门槛 ≥2，90 天窗同 MerchantLearning，平分取最近；候选由 App 层值类型传入，包不依赖 SwiftData），`LedgerStore.historyCategoryHint` 取最近 200 条支出喂分，接在 `learnedCategory` 精确规则之后；③ 分类网格上方新增提示行「已自动识别分类「餐饮」，不对就点下面的格子改」（确认页 caption2 同款；点格子=手改即消失+记 fieldOverrides，清空输入框重置）。Arena 三次尝试均被 Cloudflare IP 级封锁（无验证组件可交互），经既定回退规则由 Agent 自行设计与实施；**下午站点恢复后补 Arena 复审：采纳 3 项（互含片段≥3字才单条采纳/解析 200ms 防抖/OCR 确认页接模糊学习），其余建议核实后不采纳，LedgerCore 485 全绿（§37 Arena 复审段）**；预期示例图先行（`arena-outputs/mock-2026-12-08-quicktext-category/`）。LedgerCore **484 全绿**（+11）+ LedgerTests（+4 HistoryHintTests）+ 新增 UITest `testQuickTextAutoCategoryDishWords`（识别→提示→手改→提示消失全链路，Light/Dark 截图 `arena-outputs/stage40-quick-category/`）；全量 UI 唯一失败 `testContributionFlow` 系负载下时序抖动（单跑通过，愿望模块与本次改动无交集）。此前：**2026-12-07 小组件 v2 版式重设计（Stage 39，§36）**：用户实测 Stage 38 后五点反馈（小尺寸弃「今日可花」、背景跟牛皮纸主题、中尺寸=收支页日历收起态+周柱、大尺寸参考小/中逻辑、要求数据分析逻辑说话）；先问 Arena（吸收 3 秒原则/未来日期禁误导为 0/指标宁缺毋滥）→ v2 示意图经用户确认（小 A/B、大 A/B 都保留+中尺寸保留环比）→ 实施：六版式全重写（小A 本周花费+周环比、小B 预算圆环、中A 本周账周、大A 月历账本+周柱、大B 预算仪表盘+燃尽预估）；**主题经 WidgetConfig.theme 传组件**（牛皮纸/暗夜棕 hex 与 Theme.swift 双份、纸纹 Canvas、衬线金额、clean 不变）；快照 v2 = WidgetDayAmount 可选 incomeCents + WidgetConfig theme（decodeIfPresent 向后兼容）；WidgetMath 周函数/环比上周同期/燃尽/月周柱/nextWeekStart 纯函数；刷新 policy=min(零点, 周一零点)；深链分版式（中/大A→transactions）；LedgerCore **467**（+11）+ LedgerTests **116（1 跳）**+ UI **30/30** 全绿；截图 arena-outputs/stage39-widgets-v2/；追加修复真机小尺寸双重内缩（**contentMarginsDisabled + 自有 padding=唯一边距源**，见 §36.5）；真机项沿用 §35.5+周一翻篇。此前：**2026-12-07 桌面小组件（Stage 38，§35）**：用户提供 Budgetine 竞品截图并确认两项——金额默认明码+设置页可开关遮罩（¥•••）、大尺寸「月历账本/预算仪表盘」双格式；**App Group 快照方案**（`group.com.liangshu.ledger` + `WidgetSnapshotStore` JSON 原子写，推翻 docs/00「无扩展不需要 App Groups」旧决策，不迁移 SwiftData 存储位置）；LedgerCore 新增 `WidgetSnapshot/Builder/Math/ConfigStore/DeepLink`（渲染期用 dailyExpenseByDay 重算今日/可花——跨零点零点 Timeline policy 重拉即翻篇，App 不必先写快照）+15 测试；新 target `LedgerWidget`（WidgetKit，StaticConfiguration，systemSmall/Medium/Large，A/B 双格式×3 尺寸，containerBackground systemGray6 自动深色，深链 `ledger://home|add|transactions` 不绕 Face ID 锁）；快照刷新钩子=退后台兜底全部写路径+回前台补账后+快捷指令意图落账+`-demoData` 播种（58 处 save 不逐一挂钩）；设置页新增「桌面小组件」（实时预览=渲染小组件本体视图，两端共用 `Widget/WidgetViews.swift`；格式三 Picker+隐私开关；改即存+reload；DEBUG argv `-resetWidgetConfig`/`-widgetFormatsB` 状态钩子；`-show widgetSettings` 截图路由）；project.yml Info.plist 迁显式生成注册 ledger:// scheme；主 App entitlements 补 App Group。LedgerCore **456 全绿**（+15）+ LedgerTests **116（1 跳，+4）**+ LedgerUITests **30/30** 全绿；模拟器实测快照落盘（App Group 容器 JSON 17 键）+ 设置页三尺寸×双格式×深浅色截图（`arena-outputs/stage38-widgets/`）；真机项（App Group 免费签名、真实小组件添加、锁屏遮罩）[Needs Device Test] 见 §35.5。此前：**2026-12-07 随手记账「快速文字」输入（Stage 37，§34）**：用户提供 Budgetine 竞品截图（「奶茶 15」一句话自动填好金额/分类）并确认三点——只做这一项功能、入口在手动记账页顶部（非独立页签）、识别范围按完整清单。落地：LedgerCore 新增 `QuickTextParser`（归一化→日期词先消费数字→收入词→金额 token：量词「2人/8折」排除且连量词消费、带货币符优先、同级取最右、`12.3` 是金额 `12-03` 才是日期→边缘动词剥离→剩余文本=商户→分类「学习规则闭包注入>分类名直说>关键词」nil=不动；日期默认最近过去、仅显式「下周X」允许未来、周一为一週之首、只改年月日时分秒沿用基准）；`CategoryRecommender.expenseRules` 补茶饮品牌词（霸王茶姬/茶百道/古茗等 12 词）+餐次词→餐饮（OCR 管线同步受益）；ManualEntryView 顶部快速文字卡（TextField+识别状态行+清空钮）——**字段覆盖语义**：keypad/类型/分类/商户/日期的手改经 binding setter/回调记入 `fieldOverrides`，后续文字变化不覆盖手改字段、清空输入框=重置标记、「识别不出的字段不动」；编辑/退款/转账隐藏卡片；输入完成自动滚到金额/chips；DEBUG `-quickText <text>` argv 钩子；新增 UITest `testQuickTextFillsManualEntryForm`（含手改金额 8 后文字解析候选 155、金额保持的覆盖语义断言）。Arena 因站点对本环境 Cloudflare 硬封锁（连接关闭×5+403+"Sorry, you have been blocked"）经用户授权跳过 Gate 1/Gate 2，方案与复审 prompt 已存档可补发。LedgerCore **440**（+53）+ LedgerTests 112（1 跳）+ LedgerUITests **30/30** 全绿。此前：**2026-12-02 日均环比口径 + 预算页月份上下文重设计（Stage 36，§33）**：用户实报首页三点——①「比上月 +191%/+294%」应为「总额 ÷ 有支出记录天数」的日均对比；②选 2026年10月时点「超支了看看花在哪」进去却是本月；③预算页须围绕「超支了想知道花在哪」重排。落地：LedgerCore 新增 `activeExpenseDayCount`/`activeDailyExpenseDayCount`/`monthOverMonthDailyAveragePercent`，首页两处 chip 改「比上月日均 ±x%」并标注口径；HomeView 预算按所显月 monthKey 取（历史月无预算则隐藏，不再错拿本月预算减历史月支出）；BudgetView 加 `monthOffsetFromNow` 并按「状态横幅直答超了多少 → 环形概览 → N月花在哪分类排行（点行进既有分类下钻）→ N月节奏（历史月日均/本月剩余日均）→ 预算设置（读写该月）」重排；DemoData 播种两个月前超支场景；DEBUG 钩子 `-monthOffset`/`-budgetOffset`/`-budgetSection`；LedgerCore 387 + LedgerTests 112（1 跳）+ UI 29/29 全绿。此前：**2026-12-02 图表即入口：环形/柱状点击下钻 + 自定义区间持久化（Stage 35，§32）**：用户提两点改进——①图表可点跳明细并删「分类支出」列表卡（点环形扇区/图例→分类下钻、点日柱→当日明细、点年柱→当月明细，年览补年度分类环形图），②自定义起止日期跨 App 重启保留（@AppStorage epoch 秒内聚进 StatisticsPane，重启还原实测+断言双证）；新增 `RangeDrillDownView`；LedgerCore 383 + LedgerTests 112（1 跳）+ UI 28/28 全绿。此前：**2026-12-01 商户 Top 可下钻 + 残留纯白收尾（Stage 34，§31）**：用户实报分类下钻页「商户 Top1 淘宝闪购 ¥359.90 不知道哪来的」、日常开销页仍有纯白行卡——商户 Top 本是同商户多笔的聚合（非 bug，不可见性才是问题）：新增 `MerchantDrillDownView`（商户行带笔数可点 → 该商户在「分类 ∩ 区间」内全部账目 → 账单详情），口径与聚合层逐字一致（新增 `LedgerAggregator.unrecordedMerchantName` 常量）；纯白根因是 `.themeListRow()` 挂在 NavigationLink 的 label 内部时 `listRowBackground` 传不到行上（回落系统白），日常开销/全部专项两页修正挂点；顺带把「即将扣费」行补上点击进对应账单；LedgerCore 383 + 全量 App/UITests 全绿。此前：**2026-11-27 集合交互修复 + UX 惯例打磨（Stage 33，§30）**：用户实报「添加账目/新建专项」取消与完成后不关页、连点完成建出重复专项——根因是 sheet 把关闭责任全推给调用方回调而多数调用方不关；改为页面自 dismiss + 防连点守卫；同时全局排查并把四条拿不准的交互问 Arena，落实三条（取消放弃确认 ×4 表单、新建后统一进详情页、多选模式标题/计数），问题 4（键盘「完成」兼保存）留用户决策；LedgerTests 112（1 预期跳过）+ LedgerUITests 27 全绿。此前：**2026-11-27 真机启动闪退修复 + 首页专项时间倒序（Stage 32，§29）**：用户添加第 3 个专项后 App 启动即崩、无法打开——首页 `makeModel` 的 `[5,3,1][min(count,3)]` 在可见专项 ≥3 时数组越界（SIGTRAP）；顺带按用户要求把首页专项改为按时间新→旧排序（LedgerCore 新增 `CollectionMath.orderedByTime`）；LedgerCore 380 + LedgerTests 112（1 预期跳过）全绿，真机覆盖装验证通过。此前：**2026-11-25 首页「集合」模块——日常开销 + 专项（Stage 30，§27）**：日常=未归入专项的支出实时算出、专项数量不限、恒等式「日常+专项=月支出」逐月成立；备份 v10；LedgerCore 378 + LedgerTests 111（1 预期跳过）+ LedgerUITests 27 全绿；真实旧库升级验证通过；Arena 方案 + 复审各一轮，复审 4P0/5P1/1P2 全部核实并落实修复（§27）。此前：**2026-11-10/11 完成「竞品图复刻 T1–T7」**（见状态表 Stage 23 与 §20）；**2026-11-12 行卡柔化+日期条星期（Stage 24，§21）**；**2026-11-13 主题和谐度全面清扫——两个新增主题下残留系统白面 21 处全部纸底化，29 页×5 组合截图矩阵全覆盖，Arena 四轮复审至「无需改进」（Stage 25，§22）**；**2026-11-21 微信官方 xlsx 账单导入——用户实报 xlsx 无法识别，自带纯 Swift zip/deflate 解包 + Excel 串行日期换算，真实导出文件端到端验证通过（Stage 27，§24）**；**2026-11-22 愿望两 sheet 可用性修复——省入/创建页补金额 hero 显示、文本框聚焦时隐藏自定义键盘（Stage 28，§25）**；**2026-11-22 账单导入状态扩展——已转账入白名单、部分退款按净额入账（74.99−0.58=74.41）、预览行可编辑/添加/删除，确认按钮常驻底栏（Stage 29，§26）**，LedgerCore 345 + LedgerTests 99（1 预期跳过）全绿。

## 0. 本轮速览（2026-09-23，§11 详细记录）

- **钱迹对标差距闭环**（docs/03 差距矩阵）：转账类型、账户体系（余额/净资产/初始余额/转账联动）、流水页月维度+月收支汇总头+高级筛选（类型/分类/账户/时间）、分类管理（增删改/图标/拖动排序/隐藏/删除归「其他」/改名级联）、保存后「再记一笔」。
- 数据模型新增 `Account` 与 `Transaction.accountName/toAccountName`（可选列轻量迁移，旧账本按支付平台一次性回填）；备份格式 v2（向后兼容 v1）；CSV 增账户列。
- 明确不做（沿 docs §8.5）：二级分类/标签/周期记账/报销/批量/Widget/多币/云同步（钱迹的会员功能在本 App 或免费已有或按单人场景裁剪）。

## 0.1 上轮速览（2026-09-21，§8 详细记录）

- **UI 改版全量落地**：设计 tokens/分类色 12+6、首页（紧凑头部+英雄卡+预算日均+最大分类卡+FAB）、流水「列表｜日历」、统计（环形+下钻+月/年/自定义）、确认页（置信徽章+彩色分类网格+退款关联）、设置（信任卡+备份）、六场景空态、触觉层。
- **功能**：分类预算+剩余日均+预算滚月、商户学习 90 天衰减+最近商户、不计入统计、退款关联原支出（净支出口径）、JSON 完整备份/恢复、秒开开关。
- **解析器真机级修复**（真实账单详情页冒烟发现）：两列布局标签续词、页脚锚点排除、回退三重防御（区域/置信/子串）。
- **明确不做**（记录待办）：Widget 扩展、周期记账、平台账单导入、批量编辑、报销三态。

## 1. 实施状态总览

| Stage | 内容 | 状态 | 验证方式 |
|---|---|---|---|
| 2 Foundation | LedgerCore（金额/格式化/枚举/分类种子）、XcodeGen 工程、SwiftData 模型、设计 tokens、Demo data | ✅ 代码完成 | **Windows `swift test` 58/58 通过** |
| 3 Manual Accounting | 记一笔(手动)/流水(分组+小计+搜索+筛选)/详情/编辑/删除 | ✅ 代码完成 | Mac build + UI 审查 |
| 4 Dashboard | 首页（本月支出 hero/今日/收入/结余/预算卡/最大分类/最近5笔） | ✅ 代码完成 | 聚合逻辑已被 LedgerCore 单测覆盖 |
| 5 Statistics | 月导航/头行三数/环比/每日支出 BarMark/分类排行 | ✅ 代码完成 | Mac Charts 审查 |
| 6 Screenshot Import | PhotosPicker(.screenshots) → Data → 处理态 | ✅ 代码完成 | 真机 |
| 7 Vision OCR | VNRecognizeTextRequest(zh-Hans, accurate, 无纠错) + 降采样1600px + 坐标转换 | ✅ 代码完成 | **真机截图冒烟（关键）** |
| 8 Parser | Platform/Status/Amount/Merchant/Category/Confidence 全管线 | ✅ 代码完成 | **Windows 单测 58/58**（含 §51 全用例） |
| 9 Confirmation UX | 状态机 8 态 + 一屏确认 + 候选 chips + 金额/商户/分类编辑 | ✅ 代码完成 | 真机 + 操作数实测 |
| 10 Duplicate | contentHash(SHA-256) 强指纹 + 弱指纹 + 警告 UI | ✅ 代码完成 | 指纹逻辑已单测 |
| 11 Budget | 月预算 + 环形 + 超支警示 | ✅ 代码完成 | Mac |
| 12 Privacy | Face ID 锁（LAContext）/隐私遮罩/Data Protection entitlement/日志纪律 | ✅ 代码完成 | **真机** |
| 13 Fast Entry | RecordScreenshotIntent(IntentFile) + 收件箱 + 快捷指令指南页 | ✅ 代码完成 | **真机 [Needs Device Test]** |
| 14 Export | CSV 导出（UTF-8 BOM，字段/转义/临时文件） | ✅ 代码完成 | App 层 smoke 测试（Mac 跑） |
| 15 Polish | §71 全清单审查 | ✅ 代码级审查修复 + 模拟器逐屏截图审查完成（2026-09-20，§6/§7） | `xcodebuild test` 全绿；真机项待用户 |
| 17 定期账单 | 订阅/房租周期自动入账 | ✅ 代码完成 + Arena 复审两轮收口「无需改进」（§13） | LedgerCore 103 + LedgerTests 29 全绿；真机项 §13.4 |
| 18 储蓄计划 | 定期存款规划/增长曲线/策略对比 | ✅ 代码完成 + Arena 三轮复审最终裁决 **PASS「当前版本没有发现需要继续改进的问题」**（§14） | LedgerCore 133 + LedgerTests 36 + UITests 走查全绿 |
| 19 信息架构重构 | 储蓄计划一级 Tab + 流水/统计合并「收支」页 | ✅ 代码完成 + 模拟器逐屏审查（Light/Dark）+ Arena 复审（§15） | 全量测试跑绿后见 §15 |
| 22 明细空态锁死修复 | 搜索/筛选/空日/空月四种空态不再卸载搜索栏与恢复按钮；「回到当月」归零月份；金额搜索落地 | ✅ 代码完成 + Light/Dark 截图核对 + Arena 一轮复审「无需改进」（§19） | LedgerCore 212 + LedgerTests 53 + UITests 9 全绿；真机拼音组合态 [Needs Device Test] |
| 23 竞品图复刻 T1–T7（2026-11-10/11，竞品牛皮纸风 11 图） | T1 三主题+复古字体；T2 随手记账重做（图标网格+自定义键盘）；T3 日历账单条（横滚日条+农历+日汇总卡）；T4 账单小票（BillReport 双口径+ImageRenderer 分享）；T5 账单处理（滑动报销/退款/拆分+长按批量删除）；T6 心情打卡（MoodType×5+按天打卡+年视图分享+备份 v8）；T7 账单导入（微信/支付宝/钱迹/iCost CSV→预览查重→隔离 context 一次 save） | ✅ 代码完成；每子任务均经 Arena 方案→实施→Arena 复审→修复闭环（方案与复审存档 `arena-outputs/`） | LedgerCore **296** + LedgerTests **88** 全绿；UITests 22 条（心情 2/导入 1/退款/报销/拆分/日历空态等）；牛皮纸+浅色截图目检过；真机项见 §20 |
| 24 视觉打磨：行卡柔化 + 日期条星期（2026-11-12，用户反馈两项） | ① 纸底页 List 行不再叠系统白/黑卡：新增 `themeListRow()`（= `listRowBackground(cardBackground)`），覆盖收支流水行、储蓄详情全部行、储蓄首页、预算、账单、设置、流水详情（清爽白/暗夜棕列表变体）；清爽白主题 cardBackground=系统行色，观感零变化。② 日期条农历改星期：LedgerCore 新增 `WeekdayLabel`（周一…周日固定中文，不随设备语言；时区随传入 calendar），`DayStripView` 小字与 VoiceOver 标签替换原农历（LedgerCore 保留 `LunarDayLabel` 与测试，App 侧不再引用） | ✅ 代码完成；Arena 方案（`arena-outputs/arena-plan-card-soften-lunar-weekday-*.md`）→ 实施 → 截图审查闭环 | LedgerCore **303**（+7 WeekdayLabel）+ LedgerTests/UITests **109 通过 / 1 预期跳过** 全绿；12 张截图过 Light/Dark×3 主题（`arena-outputs/shots-2026-11-12/`）；见 §21 |
| 25 主题和谐度全面清扫（2026-11-13，用户反馈：两新增主题下所有模块不得有系统白面） | 残留系统白/灰面 21 处全部纸底化：①推入页（分类管理/我的账户：纸底+行主题）；②sheet 表单（账单导入/储蓄计划编辑/存法指南/利率明细/分类编辑/账户编辑/账单编辑/新分类/选账户/选日期补 scrollContentBackground/商户/高级筛选/确认页金额编辑）：纸底+themeListScrollBackground+Section/行级 themeListRow；③自定义页（OCR 确认页 body Group 挂纸底覆盖 8 态/欢迎页/截图导入/备份恢复 sheet/流水详情 listBody——清爽白 pageBackground=系统灰底故零回归）。新分类 sheet 提取为独立 `NewCategorySheet` 结构体（行为不变）。DEBUG 路由扩至 12 个二级 sheet（import/rateDetail/strategyGuide/categoryEdit/accountEdit/entryDate/entryNote/entryMerchant/entryAccount/newCategory/restore）；新增 UITest `testDebugRouteImportShowsImportView`。Arena R1→R4 复审闭环，R4 终裁「无需改进」（R1 七条/R2 截图覆盖/R3 矩阵记账逐条落实） | ✅ 代码完成 + Arena 四轮复审闭环（方案/复审存档 `arena-outputs/arena-plan-theme-harmony-sweep-*`、`arena-review-theme-harmony-r1..r4-*`） | `xcodebuild test` **110 通过 / 1 预期跳过 / 0 失败**；截图 **157 张**，29 页 × 5 主题/外观组合 145 格全覆盖 + 12 张额外状态/重拍（`arena-outputs/shots-2026-11-13/`，逐格对照表见 R4 报告）；见 §22 |
| 26 白控件主题化 + 首页愿望清单（2026-11-18，用户反馈：残留白色按钮；需求：最近交易替换为「愿望清单」攒钱模块） | ① 新增 `ThemeSegmentedPicker`（Button+matchedGeometryEffect 自绘选中片，全语义色，运行时切主题即时生效），替换全部 8 处原生 `.pickerStyle(.segmented)`；② `themeTabBar()`（parchment/nightBrown 纸底实栏，clean 保持系统）；③ 新模型 Wish/WishDeposit（uuid 关联+级联删除）、LedgerCore `WishMath`（校验/汇总/进度/期限节奏，脏数据忽略+饱和求和）、备份 **v9**（wishes/wishDeposits，旧备份 nil 跳过+孤儿省入防护+往返测试）；④ 首页行式清单（用户明确不要卡片）：符号+进度线+已省/还差+期限节奏+达成徽标+脚注披露口径，创建/快速省入/详情/记录删除/编辑/归档/恢复（恢复受上限 8 校验）/删除全链路；达成态派生不落库；超额省入允许（进度封顶）；⑤ 演示数据 3 愿望（独立幂等守卫）+ DemoRoute wishNew/wishDeposit/wishDetail 路由；⑥ 顺手修：DemoData 海底捞「上月同日+15天」跨月漂移 → 当月1日−1月+14天；testBatchDeleteLongPress 视口外断言坑 → 滚回顶部再断言 | ✅ 代码完成；Arena 方案（`arena-outputs/arena-plan-wishlist-and-white-fix-*.md`）→ 实施 → Arena R1 输出审查清单（无代码访问能力，Stage 20 R3 同模式），按清单逐项自检发现并修复「恢复归档不受上限约束」1 项；Arena 终审裁决因站点连续 5xx（重试 3 次）未取得，如实记录，终审 prompt 存档 | LedgerCore `swift test` **321 全绿**（+18 WishMath）；`xcodebuild test` LedgerTests 全绿 + LedgerUITests **24/24** 全绿；截图 **16 张**（`arena-outputs/shots-2026-11-18/`）；真实旧库（v8 时代）升级加表验证通过；见 §23 |
| 27 微信官方 xlsx 账单导入（2026-11-21，用户实报：微信导出的 xlsx 账单 App 无法识别——T7 当时只支持 CSV） | ① LedgerCore 新增 `XlsxReader`：魔数分流（PK zip / OLE2 加密）→ 纯 Swift zip 解包（EOCD+central directory，条目≤4096、单条目解压≤32MB 防 zip 炸弹、CRC-32 校验、zip64 拒绝）→ XMLParser 读 workbook/rels/sharedStrings/styles/worksheet → 二维网格；② LedgerCore 新增 `Deflate`：**纯 Swift RFC 1951 inflate + CRC-32**（Apple Compression 非 Foundation，会破坏「LedgerCore 纯 Foundation / Windows 工具链可编译」铁律；算法与 zlib 参考实现 puff.c 同构）；③ **Excel 串行日期**（交易时间列是数值单元格）按 styles.xml numFmtId 识别（内置 14–22/27–36/45–47/50–58 + 自定义 formatCode 含 y 或含 d+m；货币 ¥#,##0.00 与带引号单位 0.00"USD" 不算），Decimal 精确换算秒（无浮点）→ "yyyy-MM-dd HH:mm:ss" 交给既有 parseRowDate；④ `BillImporter.parse` 统一入口按魔数分流，xlsx/CSV 共用表头映射与逐行解析全链路；新错误 `encryptedWorkbook`（带密码提示重新导出）/`corruptedArchive`；physicalLine 用 **Excel 行号**（与用户在 Excel 里看到的行号一致）；⑤ ImportView 文件选择器加 `UTType.spreadsheet`；fixture 注入支持 xlsx（`-importFixture sample-wechat-xlsx`，zip CLI 真 deflate）；⑥ 新增 17 条 XlsxReaderTests（含固定 Huffman 手写比特流、CRC-32 标准锚点 0xCBF43926）+ ImportService xlsx 端到端 + UITest `testBillImportXlsxFixtureFlow`；合成 fixture `App/Fixtures/sample-wechat-xlsx.xlsx`（结构逐字仿微信导出，全假数据） | ✅ 代码完成；**用户真实微信账单一次性端到端验证通过**（临时测试跑后即删，不留真实数据：3 笔/343.00 元/三个精确时间戳/商户/账户全命中，解析 18ms）；Arena 复审因本会话浏览器桥接不可用未执行（prompt 已存档 `arena-outputs/prompt-2026-11-21-xlsx-review-r1.txt` 可重发），改为结构化自检并落实 2 项收紧 | LedgerCore `swift test` **338 全绿**（+17 XlsxReader）；LedgerTests **95 通过 / 1 预期跳过**；LedgerUITests **25/25** 全绿；见 §24 |
| 28 愿望两 sheet 可用性修复（2026-11-22，用户实报：省入页只有键盘没有已输金额显示；点备注时系统键盘叠上来、两键盘同屏互压） | ① `WishDepositSheet` 补 hero 金额显示（与 ManualEntryView.amountDisplay 同款：rawValue 编辑态、"0"→"0.00"、40pt heroDesign+monospacedDigit；插在「这次省下了多少？」与快捷 chips 之间；identifier `wish.deposit.amount`）；② `WishCreateSheet` 同缺陷一并修——目标金额是必填（WishMath.validate 拒 0）此前却完全不可见、盲输；补「目标金额」标签+hero（`wish.create.amount`，置于图标与期限之间）；③ 文本框聚焦时隐藏自定义键盘（`@FocusState` + `if !focused` 条件挂载，ManualEntryView 既有模式）：deposit 备注单焦点，create 名称/备注双焦点任一聚焦即隐藏；`.submitLabel(.done)`+`.onSubmit` 失焦让 return 收键盘；省入 chips 点击顺带失焦（点 chip 后自定义键盘立即回归可用）；④ UITest `testWishCreateDepositAndRevert` 名称输入后补 `typeText("\n")` 先收系统键盘再点金额键 | ✅ 代码完成 + 模拟器截图审查：清爽白/牛皮纸 × 默认态/备注聚焦态（系统键盘独占、自定义键盘消失）/输入态（hero ¥1、¥3000 实时跟随）7 张；scratch UI 测试断言「聚焦时 manual.key.* 不存在、收键盘后恢复存在」通过后删除 | `xcodebuild test` 全绿（LedgerTests + LedgerUITests **25/25**，含改后愿望用例）；本轮未改 LedgerCore；见 §25 |
| 29 账单导入状态扩展 + 部分退款净额 + 预览行编辑/添加/删除（2026-11-22，用户实测真实账单后三项反馈） | ① LedgerCore 微信状态白名单 [支付成功/**已转账**]；**「已退款（¥x）」部分退款按净额入账**（金额−退款额，全/半角括号与「元」后缀通吃 `refundAmountCents`；净额≤0 或「已全额退款」跳过防重复计；退款额解析失败保守跳过绝不猜）；「收/支=“/”」中性行跳过不变；② App 层预览行全面可操作：`ImportService.EditableRow`（值类型可编辑副本，`categoryOverride` 手选分类优先于自动映射）+ `recomputeFlags`（编辑后内容哈希/弱指纹变化→查重标记后台重算）+ `commit(rows:skippedCount:)`（旧 `commit(preview:)` 保留为兼容包装）；③ `ImportView` 预览行：点按进编辑 sheet（`ImportEditRowSheet`：金额 MoneyKeypadView+hero、收/支 ThemeSegmentedPicker、日期 DatePicker、分类 chips（点选覆盖/再点恢复自动映射+展示自动映射基准）、商户/备注；转账行锁定语义）、左滑删除、「添加一笔」兜底入口（解析漏了手动补）；汇总四行+「导入 N 笔」全部改由 workingRows 实时派生；④ **确认按钮改 `safeAreaInset` 底部常驻**——预览内容变长后列表滚到底按钮会整个沉进悬浮 Tab Bar 玻璃后面点不到（UITest 失败录像暴露的真实布局问题，WishDepositSheet 键盘同模式）；⑤ 解析 0 笔不再锁死：提示可手动补一笔；⑥ 测试：LedgerCore +7（已转账/净额/变体/超额退款/解析失败/收入侧退款/未知状态仍跳过）、ImportService +4（编辑重算/添加删除/编辑改判重/兼容包装）、UITest `testBillImportEditAddDeleteRows`（编辑→添加→滑动删除→确认全流程） | ✅ 代码完成；用户报告场景「收/支=支出、¥74.99、已退款（¥0.58）→ 净额 ¥74.41」单测锚定；失败录像（xcresult mp4）逐帧分析定位两处测试设计错误（编辑有孪生的行会解除文件内重复→计数 +1 属 App 正确行为；sheet 收起动画中点击穿透叠开第二个 sheet） | LedgerCore `swift test` **345 全绿**（+7）；LedgerTests **99 通过 / 1 预期跳过**（+4）；LedgerUITests **26/26 全绿**（完整回归，含新增编辑流程用例）；见 §26 |
| 30 首页「集合」：日常开销 + 专项（2026-11-25，用户三段需求 + 确认四项设计） | ① LedgerCore 新增 `Collections.swift`（约 640 行）：CollectionMath（状态 upcoming/ongoing/ended 自然日含端点；首页可见三态 pinnedToHome nil=自动（结束后 7 天内可见、第 8 天收起、无结束日恒显示）/true=始终/false=收起，手动覆盖优先；确定性排序 进行中→未开始→已结束 + 组内规则 + createdAt/uuid 平局；dateText 中文日期（跨年补年份、单边「起/至」）；suggestedCollectionID 仅两端齐全区间唯一匹配（重叠/开放区间不猜）；candidateRange（锚点前看 30 天，起点≥终点返回 nil）；validate（名≤20/注≤50/预算≤¥999,999.99/结束≥开始）。CollectionBreakdown/Totals 单次遍历分桶（daily 残差桶 + special[UUID]），refundAttribution=原支出的桶（原支出缺失→日常残差，保证「日常+专项=月净支出」与 monthSummary 逐月恒等；按退款自身发生日期入月）；collectionMonthSplit 双口径（净/总，跟随「统计按净支出」开关）；溢出全程 addingReportingOverflow 饱和 + overflowed 标记，UI 提示不画条、不展示饱和值；LedgerEntry 加可选 collectionID。② 数据层：SpendingCollection @Model（uuid 关联，pinnedToHome: Bool? 三态）、Transaction 可选 collectionUUID（投影仅 expense 携带）；LedgerStore.Collections（create/update/delete 同一次 save 先解除引用、assign 提交复核目标存在 + 只动合格支出 + 幂等、repairOrphanReferences 启动自愈）；拆分继承专项、复制不继承；备份 **v10**（collections 段 + 账目 collectionUUID；v9 缺键保留本机现值、v10 nil 是明确事实覆盖；孤儿引用归回日常并计数上报 RestoreReport；save 失败 rollback + failed 标记）；CSV 追加第 11 列「集合」（原 10 列位置不变）。③ UI（App/Features/Collections/ 4 文件）：首页删「最大分类卡」换 HomeCollectionsSection 固定三页签滑动区（日常/专项/愿望，TabView 翻页 + @ScaledMetric 高度 + 辅助字号退化纵向三卡 + VoiceOver 翻页动作）；日常页（金额 + 环比 + 构成条 + Top3 + 最近 3 笔 + 查看全部/移到专项）、专项页（可见专项最多 3 行 + 预算条 + 排第一专项「最近记入」单遍历预取）、愿望页（原行式最多 3 个 + 溢出「查看全部」）；CollectionDetailView（进度头 + 预算块 + 添加账目 + 首页显示三态 + 全部账目含抵扣退款行）、AllCollectionsView（按年分组合计）、CollectionAddSheet（挑日常多选，默认候选范围=candidateRange，提交只含当前候选 + skipped 如实计数）、CollectionTargetSheet（批量选目标）、CollectionRadioSheet（单选）、DailyExpensesView（月导航 + 汇总 + 按日分组 + 选择模式）、WishListView；入口 = 确认页/手动记账集合选择（默认 = suggestedCollectionID 手动选过不覆盖）、详情「集合」行、流水批量 bottomBar + 长按菜单；DEBUG：-homeTab、-show collectionNew/collectionDetail/collectionAdd/daily/allCollections/txnDetail；新增 DatePicker 统一固定 zh_CN locale。④ 演示种子：进行中演唱会（预算 25 万分）+ 已结束 35 天的旅行 + 2 笔归属账目——**必须放在账目幂等守卫之后**（此前放在守卫前导致全新安装只种 2 笔、全量 UI 12 条挂，已修复留注释）。⑤ Arena 复审 r1（新页，存档 `arena-outputs/arena-review-2026-11-25-home-collections-r1.md`）：4P0/5P1/1P2 全部逐条核实——已安全的记录理由（退款索引基于全量 + 按自身日期入月；pinnedToHome 三态与午夜重算；主线程单 context 无挂起草稿故 rollback 只撤销本次），真实缺口全部修复（溢出金额 3 处 UI 改「金额超出计算范围」；restore save 失败 rollback + failed 如实报错；详情单选写入校验 + 启动孤儿自愈；候选提交限定当前候选 + 计数一致化；makeModel 单遍历预取消除 O(专项×账目)），并补 8 条锚点测试（乱序退款/退款早于原支出/拆分孤儿退款/溢出语义/pinnedToHome v10 三态往返等） | ✅ 代码完成 + 模拟器逐屏截图 19 张（牛皮纸浅/深 × 三页 + 详情 + 全部专项 + 挑账目 + 新建 + 日常详情 + 确认页 + 手动记账 + 账目详情，清爽白/暗夜棕抽查，`arena-outputs/shots-2026-11-25/`）；真实旧库升级验证（11-21 旧包种数据→覆盖装新版：数据无损、表自动建、演示专项幂等补种） | LedgerCore `swift test` **378 全绿**（+33）；LedgerTests **111/1 跳过**（+12）；LedgerUITests **27/27 全绿**（+1 集合冒烟）；见 §27 |
| 31 图表自定义区间纳入结束日（2026-11-25，用户实报：自定义「从 Nov 20 到 Nov 24」每日支出图只有 20–23 四根柱，24 日不算） | ① LedgerCore 新增 `LedgerAggregator.dayRange(from:to:calendar:)`：自然日选择 → 半开 [start, end)，「到」当天全天纳入（end=次日零点），from/to 可交换；② `StatisticsView.range` `.custom` 分支改走 dayRange（原来 end=`startOfDay(customEnd)`，配合 rangeSummary 的 `date < end` 半开口径把结束日整天排除）；③ `rangeTitle` 展示端回退一天显示用户选中的结束日（end 已是次日零点）；④ DEBUG 截图钩子：DemoRoute `-customRange yyyy-MM-dd:yyyy-MM-dd`（env `LEDGER_CUSTOM_RANGE`）预置图表自定义区间，TransactionListView `@State` 初始化走 `initialCustomStart/End()`；⑤ LedgerCore +4 测试（含结束日 23:59 支出计入 `rangeSummary` 锚点） | ✅ 代码完成（用户指定跳过 Arena 流程，直接改+测）；模拟器截图验证见 §27 | LedgerCore `swift test` **374 全绿**（+4 dayRange/rangeSummary 用例）；LedgerTests **112 通过 / 1 预期跳过 / 0 失败**；模拟器实测日均 ¥204=÷5 证实结束日纳入；见 §28 |
| 32 真机启动闪退修复 + 首页专项时间倒序 + 取消自动收起 + 页签行「更多」（2026-11-27，用户实报：添加专项时卡死闪退、之后 App 一直打不开；要求专项按时间由近到远显示前几项） | ① **P0 崩溃**：`HomeCollectionsSection.makeModel` 的 `model.recentLimit = [5, 3, 1][min(model.visible.count, 3)]` 在可见专项 ≥3 时下标越界（数组只有 0–2），Swift 数组越界 → EXC_BREAKPOINT/SIGTRAP；新建第 3 个专项已落库，首页是启动首屏 → 每次启动渲染即崩、形成死循环（真机崩溃日志 11-26 20:42 起 9 条，全部 `makeModel +6488`）。修复：改为分支表达（1 个→5 行 / 2 个→3 行 / ≥3 个→1 行），语义与原注释「专项越少留白越多」一致且不可越界；② **首页专项排序**：按用户要求弃用状态分组序，LedgerCore 新增 `CollectionMath.orderedByTime`（开始日新的在前、无开始日回退创建时间、平局比 createdAt 再比 uuid 确定性），首页 `makeModel.visible` 改用它；全部专项页/OCR 确认页仍用 `ordered` 状态分组序不动；③ **第二轮（用户删掉 3 个重复专项后仍不见剩余 2 个）**：拉真机 appDataContainer 查库确认数据都在——被 Stage 30「结束 7 天自动收起」规则隐藏（分别结束 12/19 天）。按用户预期**取消日期自动收起**：`isHomeVisible(_:)` 改为只看手动覆盖（false=收起 / nil·true=显示），删 `homeGraceDays`；收起手段保留详情页「从首页收起」；编辑页/详情页脚注文案同步更新；④ **页签行 UI（用户指定）**：专项页签右侧「全部专项 ›」+「+」合并为单个「更多 ›」（identifier `collection.all` 不变）；愿望页签「+」换「更多 ›」（identifier `wish.more`）进全部愿望页（= 原 `WishListView` 溢出页，新增右上角「+」`wish.add` 承接新建）；0 愿望时空态「许下第一个愿望」不变；⑤ LedgerCore +2 测试（时间倒序/平局确定性）+ 可见性用例改写（结束恒自动显示）；⑥ **第三轮（用户：专项卡下方不要「最近记入」，只留专项）**：删 specialPage 的 recentBlock 与 Model.recentLimit/recentBySpecial 预取链路（当初崩溃的 `[5,3,1]` 行随之消失）；⑦ **第四轮工程根因**：验证期发现 `SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG` 自 Stage 31 大修起缺失——`#if DEBUG` 全部静默编译出包（演示种子/截图路由失效、依赖它们的 UI 测试连环挂），被 DerivedData 增量复用旧 DEBUG 目标文件长期掩盖；project.yml debug config 补该设置并 `~/bin/xcodegen generate`（2.44）重新生成 | ✅ 代码完成；**真机覆盖装三轮验证通过**：崩溃修复后稳定运行；两个被自动收起的专项（11.14-15 / 11.08）回到首页专项页签按时间新→旧；「更多 ›」生效、专项卡只列专项行（模拟器 `-homeTab special` 截图核对 + 真机覆盖装） | LedgerCore `swift test` **380 全绿**；LedgerTests **112 通过 / 1 预期跳过 / 0 失败**；UI `testHomeCollectionsTabsSwitch` + `testWishCreateDepositAndRevert`（适配 wish.more→wish.add 新路径）通过；见 §29 |
| 33 集合交互修复 + UX 惯例打磨（2026-11-27，用户实报两界面取消/完成不关页 + 连点完成建出重复专项；四条拿不准的交互问 Arena） | ① **关闭责任收回**：三个 sheet 此前把关闭全推给调用方回调而多数调用方不关——`CollectionAddSheet`「取消」只调 `onFinished(nil)`、`CollectionTargetSheet`「取消」同病、`CollectionEditSheet`「取消/完成」只调 `onSaved` 而 `HomeCollectionsSection.handleCreated` 只在「有日期」时 0.6s 后弹候选页、**从不关当前页**（无日期时连点完成 = 连建重复专项，即用户实报根因）。修复：三页统一自 dismiss（`@Environment(\.dismiss)`），回调只负责传数据；`CollectionTargetSheet` 内嵌新建后的冗余 `showCreate = false` 清除；② **防连点守卫**（收起动画窗口内重复落库的第二成因）：`CollectionEditSheet.isFinished`（finish 只生效一次）、`CollectionAddSheet/CollectionTargetSheet.isCommitting`、`WishCreateSheet/WishDepositSheet/SavingsPlanEditSheet.isSaved`；ManualEntryView 靠全屏材质浮层天然防连点不动；③ **Arena UX 复审**（gpt-6.1-terra-low，咨询 prompt 与判定存档 `arena-outputs/task|prompt-2026-11-27-ux-habit-consult*`、`arena-ux-verdict-*`、`arena-plan-*`）四条判定三条落实：**问题1b 取消放弃确认**（HIG：多选低重做成本直接丢弃合理、表单实质输入应确认）——`CollectionEditSheet/WishCreateSheet/SavingsPlanEditSheet/ManualEntryView` 四表单统一「打开时快照 vs 当前」判定，有改动点取消弹 confirmationDialog（放弃更改/继续编辑）+ `interactiveDismissDisabled` 保下滑路径一致，空表单直接关；**问题2 创建后去向**（建议 B：主流程一致）——首页新建专项保存后不再按「有无日期」分叉（有日期才自动弹候选页显得突然），统一 0.6s 后进新专项详情页（sheet + 详情页新增 `showsCloseButton` 模态关闭钮），候选挑选从详情页「添加账目」进入；**问题3 多选模式上下文**（保留跳转+多选、强化说明）——`DailyExpensesView` 选择模式导航标题改「选择要移入的账目」、工具条按钮带数量「移到专项（N）」；**问题4 键盘「完成」兼保存**（Arena：不太合理，建议导航栏独立「保存」+键盘完成只收键盘+金额可选时不常驻键盘）——**未实施，推翻 Stage 28 以来刻意的键盘优先设计，留用户决策**；④ 全局排查其余 sheet：Wish/储蓄/设置/账单/流水/OCR/快捷分类等取消路径全部核实正常（见 §30）；⑤ **验证期插曲（复用 Stage 32 教训）**：首两轮全量 UI 7 条「首页未加载」假失败——首个失败用例把 `statsMonthOffset`（@AppStorage 持久化）残留成「上月」毒化后续所有首页断言 + 本会话曾强杀 xcodebuild 把模拟器写卡死（手动启动连收支页都黑屏，但 a11y 树正常）；`simctl shutdown && simctl erase <udid>` 重 boot 后全量一次通过，与 §29「强杀后 erase」处置一致 | ✅ 代码完成 + Arena 判定闭环（3 落实 1 留决策）；模拟器手动启动黑屏系渲染服务假象（截图会撒谎，a11y/测试为准） | LedgerTests **112 通过 / 1 预期跳过 / 0 失败**；LedgerUITests **27/27 全绿**（擦除模拟器后全量）；本轮未动 LedgerCore（维持 380）；见 §30 |
| 34 商户 Top 可下钻 + 残留纯白收尾 + 明细行点击全覆盖（2026-12-01，用户实报两图：分类下钻「商户 Top1 淘宝闪购 ¥359.90 不知道哪来的」+ 日常开销页仍有纯白行卡） | ① **商户 Top 可下钻**：¥359.90 本是「分类 ∩ 区间」内同商户多笔的聚合（核实非数据/聚合 bug；合计 888.57 = 商户行之和自洽），不可见性才是问题——新增 `MerchantDrillDownView`（合计+笔数+流水，行 → 账单详情），`CategoryDrillDownView` 商户行变 NavigationLink 并补「N 笔」计数与 chevron；口径与聚合层逐字一致：LedgerCore 抽出 `LedgerAggregator.unrecordedMerchantName`（「未记商户」占位）常量，UI 侧 nil 商户按同一常量匹配；**顺带修口径差**：下钻页流水此前漏过滤 `excludeFromStats`（「不计入统计」行会出现在流水但不进合计/商户 Top，列表之和 ≠ 合计），补齐对齐；② **残留纯白根因**：`.themeListRow()`（= `listRowBackground(cardBackground)`）挂在 **NavigationLink 的 label 内部**时传不到 List 行上，行卡回落系统纯白——`DailyExpensesView`（用户截图页）与 `AllCollectionsView`（同病潜伏页）两处把 modifier 移到 NavigationLink 本体（收支页历来挂本体故从未复现）；③ **明细行点击全覆盖巡检**：收支/分类支出/下钻流水/日常开销/专项详情/储蓄/搜索结果等行均已可点，补上 `BillsView`「即将扣费」行（点开对应定期账单编辑页，加 chevron）；④ DEBUG 截图路由补 `-show drilldown` / `-show merchant`（近 30 天餐饮演示区间）；⑤ LedgerCore +3 测试（categoryDetail 商户分组/排除口径/「未记商户」占位/merchantLimit） | ✅ 代码完成；模拟器截图验证：日常开销页牛皮纸浅/深两模式行卡均纸色（用户截图中的白卡消失）、分类下钻商户行带笔数+chevron、商户下钻页合计=原商户行金额、暗色牛皮纸首页抽查无白块（`arena-outputs/stage34-verify/`） | LedgerCore `swift test` **383 全绿**（+3 categoryDetail 用例）；全量 `xcodebuild test`（LedgerTests + LedgerUITests 27 条）最终代码全绿；见 §31 |
| 35 图表即入口：环形/柱状点击下钻 + 自定义区间持久化（2026-12-02，用户两点改进：①圆环和柱状图可点——点柱跳当天/当月支出明细、点环形扇区或图例跳分类明细，删掉底部「分类支出」列表卡；②自定义起止日期要跨 App 重启保留，自定义页图表交互与月/年一致） | ① **图表点击下钻**：环形扇区纯几何命中（SectorMark 约定 0° 在 12 点方向顺时针、扇区按分类降序数组铺开——与用户截图核对一致；atan2 算角度 + 内环 0.62/外缘放宽 1.05 的半径带判定），图例 chip 由点选高亮 Button 改 NavigationLink，均推入 `CategoryDrillDownView`；日柱/年柱挂 `.chartOverlay` + `SpatialTapGesture`：优先 `ChartProxy.value(atX:)` 反查（日期轴归最近柱、数值轴四舍五入夹紧 1...12），**带宽日期轴反查返回 nil 时按等分映射兜底**（日柱等宽平铺无端点留白，实机截图核实），推入新增 `RangeDrillDownView`（任意 [start,end) 支出账目按日分组下钻，行合计与柱高同口径：支出、计入统计、含关联退款行=毛支出）；推入用 `navigationDestination(item:)`（CategoryRoute/DayRoute/MonthRoute，Identifiable+Hashable）；点击带轻触感；② **删「分类支出」列表卡**（categoryListCard/categoryRow 移除）；**年览补年度分类环形图**——用户只点名删卡，但年页删卡后分类构成别无入口，与月/自定义共用 `donutCard`（不要可整体移除）；③ **自定义区间持久化**：customStart/End 由容器 @State 改 `@AppStorage("statsCustomStartAt/EndAt")`（epoch 秒）内聚进 StatisticsPane（跨切段/Tab/App 重启不丢），读写夹紧 end≥start，DEBUG `-customRange` 路由迁移到 StatisticsPane.onAppear（覆盖存储值保截图可复现）；donutSelection 点选高亮随之移除（点按语义改为导航）；④ DEBUG 路由补 `-show rangedrill`；⑤ UI 测试 +2：`testChartTapDrilldown`（图例/扇区/日柱/年柱四路径，goBack 按「收支」标签找返回键——根栈导航栏仍在元素树，firstMatch 会抓到图表段「心情记录」前导按钮）、`testChartRevampScreenshots`（三档页面+三下钻页截图 + 杀 App 无参重启后区间还原断言）；新卡片挂 `accessibilityElement(children: .contain)` + identifier（stats.donut/daily/year.card）供坐标点击 | ✅ 代码完成；模拟器逐屏截图 S1–S9：月览（无分类支出卡）/年览（月柱+环形）/自定义（区间+环形+日柱）/分类下钻/当日明细空态/当月明细（房租行）/nightBrown 暗色图表页+区间下钻页均主题和谐无纯白；**重启持久化双证**（断言 + 截图还原 11月20日-12月20日）；两个测试坑：新用例结束停在「年」档把 statsTimeScope（@AppStorage）毒化后续用例的「月头」断言——开头结尾强制「月」档（先例 testWalkthroughTapAndType 第 7 步）；日柱卡片下半贴 Tab Bar 时坐标点击被栏吞掉——先 swipeUp 滚进屏幕中带再点；首两轮全量「首页未加载」连环假失败同 §30 毒化特征，`simctl shutdown && erase` 后重跑通过 | LedgerCore `swift test` **383 全绿**（未动）；LedgerTests **112 通过 / 1 预期跳过 / 0 失败**；LedgerUITests **28/28**（+2；erase 后全量，`testRefundSwipeCreatesLinkedRefund` 全量中偶发滑动未露出、单跑即过——List 行滑动系已记录的手势敏感用例）；见 §32 |

### 29. 2026-11-27 追加：真机启动闪退修复 + 首页专项时间倒序（Stage 32，用户实报）

- **现象**：用户添加专项时 App 卡死闪退，之后彻底打不开（每次启动秒崩）。devicectl 带控制台启动复现：`App terminated due to signal 5`。
- **取证路径**（真机诊断可复用）：`xcrun devicectl device info files --domain-type systemCrashLogs` 列崩溃日志 → `device copy from` 拉回本地 → `.ips` 第二行起是 JSON，取 `threads[faultingThread].frames` 对符号。9 条崩溃（11-26 晚 6 条 + 11-27 早 3 条） faulting frame 全部是 `HomeCollectionsSection.makeModel +6488`。
- **根因**：Stage 30 的 `[5, 3, 1][min(visible.count, 3)]` —— `min` 上限写成了 3（数组最大下标只有 2），可见专项到 3 个才触发；此前演示数据/测试从未同时有 3 个可见专项，所以全绿测试没兜住。**教训：数组字面量 + `min(count, N)` 组合里 N 必须是「数组容量−1」而不是「业务上限」；这类「第 N 个才触发」的越界只有真机/真实数据能暴露。**
- **首页专项排序变更**：原 `ordered` 是「进行中→未开始→已结束」状态分组（全部专项页沿用）；用户要求首页「按时间由近到远显示前几项」→ 新增 `CollectionMath.orderedByTime`（开始日 ?? 创建时间，新的在前）。
- **第二轮（用户删掉 3 个重复专项后仍不见剩余 2 个）**：拉真机 appDataContainer 查库确认数据都在——被「结束 7 天自动收起」规则隐藏（分别结束 12/19 天）。按用户预期**取消日期自动收起**：`isHomeVisible(_:)` 只看手动覆盖（false=收起 / nil·true=显示），删 `homeGraceDays`；编辑页/详情页脚注文案同步。**页签行 UI（用户指定）**：专项页签「全部专项 ›」+「+」合并为单个「更多 ›」（identifier `collection.all` 不变）；愿望页签「+」换「更多 ›」（`wish.more`）进全部愿望页（新增右上角「+」`wish.add` 承接新建）。
- **第三轮（用户：专项卡下方不要「最近记入」）**：删掉 specialPage 的 recentBlock 及 Model.recentLimit/recentBySpecial 预取链路（当初崩溃的 `[5,3,1]` 行随之消失，留注释存档）；专项卡只剩专项行 + 超 3 行「其余 N 个在全部专项 ›」溢出链接。
- **第四轮（工程根因，验证期发现）**：第二轮改完后模拟器手动 `simctl launch -demoData` 不种子、argv/env 路由全失效、UI 测试连环挂，且 09:18 还通过的同款测试 09:32 即挂。逐层取证（二进制 grep 特征字符串→发现 19 字节的 `LEDGER_CUSTOM_RANGE` 缺失，而该串只存在于 `#if DEBUG`）→ **根因：Stage 31 工程大修遗漏 `SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG`**——pbxproj（11-25 生成）里完全没有该设置，`#if DEBUG` 全部静默编译出包；长期被 DerivedData 增量复用的旧 DEBUG 目标文件掩盖（改动的文件无 DEBUG 重编、未改动的文件仍是旧 DEBUG 对象，混合链接「看起来正常」），我的全新 `-derivedDataPath build/sim-debug` 第一次完整暴露。修复：project.yml debug config 补 `SWIFT_ACTIVE_COMPILATION_CONDITIONS: DEBUG`（与 ENABLE_TESTABILITY 同族补缺），`~/bin/xcodegen generate`（2.44）重新生成。**教训：诊断「参数失效」先验证 DEBUG 段是否真的编进包（grep 长字符串特征），不要先怀疑工具链；换新 `-derivedDataPath` 是暴露增量掩盖问题的利器。**
- **真机工作流（本机已验证可行）**：`xcodebuild -destination "id=<真机UDID>" -allowProvisioningUpdates -derivedDataPath build/device-build build` → `devicectl device install app` → `device process launch`（不带 `--console` 才不阻塞；带 `--console` 时后台任务被 kill 可能连带前台 App 退到主屏）→ `device info processes | grep Ledger` 确认进程存活 → `device capture screenshot --destination` 截屏核对。注意构建耗时几分钟，手机会在构建期间自动锁屏变 `unavailable`——先构建后解锁再安装；`unavailable` 多半是线松不是锁屏。
- **遗留观察（已解决）**：真机曾现存 3 个同名「火星演唱会 10-25」（0 笔）——闪退当晚反复重试留下的重复专项，用户已自行全部删除。

### 30. 2026-11-27 追加：集合交互修复 + UX 惯例打磨（Stage 33，用户实报 + Arena 复审）

- **用户实报**：①「添加账目」（多选挑账目加入专项）取消无效；②「新建专项」取消与键盘「完成」都无效，连点完成建出多条重复专项。
- **根因（一类设计缺陷，三处同病）**：sheet 把「关闭页面」的责任全推给完成回调，而多数调用方的回调不关页——`CollectionAddSheet`/`CollectionTargetSheet` 的取消只调 `onFinished(nil)`；`CollectionEditSheet` 取消只调 `onSaved(nil)`、完成调 `onSaved(created)`，唯一"会关"的调用方 `HomeCollectionsSection.handleCreated` 只在新建专项**填了日期**时 0.6s 后改弹候选页，**从不关当前页**（无日期 → sheet 纹丝不动 → 连点完成连建）。修复原则：**sheet 自己 dismiss，回调只传数据**；`onFinished`/`onSaved` 的文档注释同步改为「取消/关闭不回调」。
- **防连点守卫**：自定义键盘「完成」无防抖，收起动画窗口内重复点击会二次落库。`CollectionEditSheet.finish(_:)` 用 `isFinished` 只生效一次；`CollectionAddSheet`/`CollectionTargetSheet` 提交加 `isCommitting`；`WishCreateSheet`/`WishDepositSheet`/`SavingsPlanEditSheet` 保存加 `isSaved`。`ManualEntryView` 保存后是全屏材质浮层挡输入，天然免疫，不动。
- **全局排查结论**：逐个核对全部 `Button("取消")`（34 处）与其调用链——其余 sheet 均正常：Wish 两 sheet 靠调用方 binding 关页（工作正常）；`SavingsPlanEditSheet`/`TxnFilterSheet`/`ManualEntryView`/`NewCategorySheet`（调用方 `activeSheet = nil`）/设置/账单/OCR 确认页/快捷动作各 sheet 均 dismiss 或等价重置；confirmationDialog 的取消全部为 `.cancel` 角色自动关闭。
- **Arena 咨询**（用户指示「判断不了是否符合人类习惯就问 arena.ai」）：四问四答（存档 `arena-outputs/arena-ux-verdict-2026-11-27T03-07-17-523Z.md`，咨询任务/prompt 同目录 `task|prompt-2026-11-27-ux-habit-consult*`；第一轮回答被 build_prompt 包装成「给 Codex 的提示词」(`arena-plan-*`)，追问一轮才拿到直接判定——**教训：咨询类任务别用 build_prompt 的实施方案包装，直接把问题原文发给 Arena**）。
  - 问题1（取消是否确认）：多选页直接丢弃合理（勾选未持久化、重做成本低，HIG 只对难恢复损失打断）；**表单有实质输入应确认** → 四表单落地「打开时快照 vs 当前值」+ confirmationDialog「放弃更改/继续编辑」+ `interactiveDismissDisabled`（下滑与取消同策略）；空表单直接关。
  - 问题2（新建专项保存后去向）：判定 **B 统一进详情页**（原「有日期才自动弹候选页」主流程分叉显得突然）；已改——两种分支都进详情页，详情页新增 `showsCloseButton`（sheet 呈现时左上「完成」），候选挑选从详情页「添加账目」一跳可达。全部专项页新建仍回列表（新行可见）。
  - 问题3（首页「移到专项 ›」跳列表进多选）：判定保留跳转+多选、补上下文 → 选择模式标题「选择要移入的账目」、工具条按钮「移到专项（N）」（底栏已有已选计数）。
  - 问题4（键盘「完成」兼表单保存、金额可选时键盘常驻）：Arena 判定不太合理、建议导航栏独立「保存」+键盘完成只收键盘+点金额字段才弹键盘。**未实施**——这会推翻 Stage 28 用户反馈迭代出的「自定义键盘优先」设计（金额不弹系统键盘是本 App 核心交互之一），牵动随手记账/新建专项/许愿/储蓄计划四个页面，留用户拍板。
- **验证期插曲（两轮假失败，留档防复发）**：首两轮全量 UI 有 7 条「首页未加载」失败。取证链：失败用例全是**无 `-tab` 参数落首页**的启动；重跑稳定复现；但首个失败的 `testArchitectureRules` 在重跑里过了首页断言、挂在后面「图表月头」——结合代码注释发现 `statsMonthOffset` 是 **@AppStorage 持久化全局态**，中途失败的测试把「上月」写进容器、毒化后续所有断言「本月净支出」的测试（代码 line 292 注释早已预警过这个坑）。叠加本会话曾**强杀构建中的 xcodebuild**，模拟器渲染服务被写卡死（`simctl launch` 手动启动连收支页都黑屏、但 XCUITest a11y 树正常——**截图会撒谎**）。处置 = §29 同款：`simctl shutdown && simctl erase <udid>` 重 boot + 全量重跑 → **一次全绿**（112/1 跳 + 27 UI）。教训：UI 测试批量「首页未加载」先查 (a) 持久化 @AppStorage 残留 (b) 模拟器是否被强杀过；erase 是合法手段，别急着怀疑刚改的源码。

### 31. 2026-12-01 追加：商户 Top 可下钻 + 残留纯白收尾 + 明细行点击全覆盖（Stage 34，用户实报两图）

- **用户实报**：① 分类下钻页（餐饮 · 11月20日 - 12月20日）「商户 Top1 淘宝闪购 ¥359.90 不知道是哪来的」；② 日常开销页仍有纯白模块（此前 Stage 25 已全局清扫过系统白面）。
- **核实 ①（非数据 bug，是可见性问题）**：¥359.90 = `LedgerAggregator.categoryDetail` 把区间内**同商户多笔**支出按 `merchantName` 分桶求和（验证锚点：图中 商户四行之和 359.90+303.00+180.94+44.73 = 888.57 = 合计，自洽）。用户无法溯源是因为商户行不可点——「哪几笔凑出 359.90」只能靠肉眼在流水里拼。修复 = 新增 `MerchantDrillDownView`：点商户行 → 该商户在「分类 ∩ 区间」内全部账目（合计 + 笔数 + 流水，行再点进账单详情）；商户行补「N 笔」计数 + chevron 提示可点。
- **口径一致性（两处）**：① 商户分组占位「未记商户」原是 `Aggregation.swift` 行内魔法字符串，UI 侧要按 `merchant == nil` 反查——抽成 `LedgerAggregator.unrecordedMerchantName` 常量两侧共用，防漂移；② **发现并修复既有口径差**：下钻页流水（`inRangeTransactions`）此前漏过滤 `excludeFromStats`，而合计/商户 Top 都排除「不计入统计」行 → 标了「不计入」的行会出现在流水里但统计口径没有它，列表之和 ≠ 合计。补齐后三处（合计/商户 Top/流水）严格同口径。
- **核实 ②（根因是 modifier 挂点）**：Stage 25 清扫时给 List 行统一 `.themeListRow()`（= `listRowBackground(cardBackground)`）。本页（`DailyExpensesView.row`）把该 modifier 挂在了 **NavigationLink 的 label 内部** HStack 上——`listRowBackground` 从 label 内容传不到 List 行单元，行卡回落系统纯白（用户截图所见）；而收支页（`TransactionListView.row`）历来挂在 NavigationLink **本体**所以从未复现。修复：`DailyExpensesView` 与同病潜伏页 `AllCollectionsView`（全部专项行）两处把 `.themeListRow()` 移到 NavigationLink 本体。**教训：List 行的 `listRowBackground` 系 modifier 必须挂在行本体（或与 TransactionListView 同构的挂点），label 内部挂点静默失效不报错**——Stage 25 清扫按页面走查、漏了这两处 label 挂点。
- **明细行点击全覆盖巡检**（用户同轮要求「所有明细展示条目都可点进对应账单详情」）：收支流水/搜索结果/分类支出排行/分类下钻流水/日常开销/专项详情（含抵扣退款行）/储蓄计划/账单详情关联行均已可点；补上 `BillsView`「即将扣费（7 天内）」行（点开对应定期账单编辑页 + chevron）。预算页分类预算行点击语义是「改预算额」非账单明细，维持不动。
- **DEBUG 截图路由**：`-show drilldown`（餐饮 · 近 30 天分类下钻）/ `-show merchant`（瑞幸咖啡 · 近 30 天商户下钻）——下钻页此前只能手动导航，无头截图矩阵补口。
- **测试**：LedgerCore +3（`testCategoryDetailMerchantTopGroupsAndExcludes`：同商户合并/退款·不计入·跨分类·区间外四类排除/金额降序；`testCategoryDetailMerchantUnrecordedMerchantFallback`：nil 商户归「未记商户」桶；`testCategoryDetailMerchantLimit`：默认 Top5 截断与排序）。
- **验证**：模拟器截图（`arena-outputs/stage34-verify/`）：日常开销页牛皮纸浅/深两模式行卡均纸色（用户截图中的白卡消失）、分类下钻商户行带笔数+chevron、商户下钻页「合计 1 笔 ¥19.90」与上页商户行金额一致、暗色牛皮纸首页抽查无白块。模拟器插曲：长测后渲染服务又卡死（黑屏但进程在，§30 同款），`shutdown && erase` 后恢复；另外全新安装会回到欢迎页导致 `-show` 路由不呈现——`simctl spawn <udid> defaults write com.liangshu.ledger hasOnboarded -bool true` 可跳过（截图审查工作流备忘）。

### 32. 2026-12-02 追加：图表即入口——环形/柱状点击下钻 + 自定义区间持久化（Stage 35，用户两点改进）

- **用户需求**：① 月/自定义页的圆环与每日支出柱可点——点柱跳**当天支出明细**、点环形任一色块或下方图例（娱乐/餐饮等）跳**分类支出明细**，因此底部「分类支出」模块可以删掉（同信息经点击可达）；年页点「每月支出」柱跳当月明细。② 自定义开始/结束日期要**跨 App 重启保留**（用户常设 11月20日–12月20日，每次重启都重选很烦）；自定义页下方圆环/柱状与月/年页交互一致（此点经共用 monthCharts 天然满足）。
- **实现（全部在 `App/Features/Stats/StatisticsView.swift` + 容器小改）**：
  - **环形扇区命中 = 纯几何**：`chartOverlay` + `SpatialTapGesture`，`plotFrame` 取圆心与外半径（min(w,h)/2），半径带 [0.62, 1.05×] 判定（内环与 `innerRadius: .ratio(0.62)` 同值、外缘放宽盖住圆角切口），`atan2(dx, -dy)` 算顺时针角（SectorMark 约定 0° 在 12 点方向——用用户截图逐扇区核对：紫 41% 从 12 点顺时针铺、末端小扇区贴回 12 点左侧），角分数 × 总额对降序分类数组做累计区间匹配。**没用 `ChartProxy.angle(at:)/value(atAngle:)`**（公开但语义文档不足，铁律不许猜）。
  - **柱命中 = 反查优先、等分兜底**：`proxy.value(atX: x, as: Date.self)` 归最近 `DailyPoint`；实测带宽日期轴（`unit: .day`）反查返回 nil → 兜底 `(x/plotWidth)×N` 等分映射（日柱等宽平铺、无端点留白——首末柱贴边实机核实；年柱数值轴 `value(atX:as: Double.self)` + 四舍五入夹紧 1...12，兜底同构）。`plotFrame.contains` 守卫坐标在绘图区内。
  - **推入**：`navigationDestination(item:)` × 3（CategoryRoute/DayRoute/MonthRoute，需 Identifiable **+ Hashable**，缺 Hashable 编译报错）；图例 chip 改 `NavigationLink` 直推分类下钻。
  - **`RangeDrillDownView`**（新）：合计 · N 笔 + 按日分卡（`TxnDisplay.dayTitle`，日合计右对齐），行 → 账单详情；口径 = 柱高口径（`type == .expense && !excludeFromStats`，含关联退款行——日柱是毛支出），列表之和必然等于所点柱高。DEBUG 路由 `-show rangedrill`。
  - **删卡与补环形**：`categoryListCard`/`categoryRow` 整体移除；年览（`yearCharts`）补 `donutCard(rangeTotals)`——删卡后年页分类构成别无入口，与月/自定义同卡片；若用户不要年览环形，删一行即可。
  - **自定义区间持久化**：`TransactionListView` 的 `@State customStart/customEnd/donutSelection` 与 `initialCustomStart/End()` 全部移除，改 `StatisticsPane` 内 `@AppStorage("statsCustomStartAt/EndAt")`（epoch 秒 Double，默认近 30 天仅首次落库）；`customEnd` 读取时夹紧 ≥ start（DatePicker 允许反向手选）；DEBUG `-customRange` 种子从容器 @State 初始化迁到 `StatisticsPane.onAppear`（覆盖存储值，截图可复现）。
- **测试**：UI +2（`testChartTapDrilldown` 四路径：图例→分类（导航栏按标题文本断言，firstMatch 会抓到根栈旧导航栏）、扇区→分类（环带顶部 dy 0.12 必中最大扇区）、日柱→当日、年柱→当月；goBack 按「收支」标签找返回键 + 左缘滑动兜底——推入后根栈导航栏（图表段的「心情记录/账单小票」前导按钮）仍在元素树里，`navigationBars.buttons.firstMatch` 会点错开 sheet）；`testChartRevampScreenshots`（S1–S7 快照 + **终止 App 无参重启后区间还原断言**）。三张图表卡挂 `accessibilityElement(children: .contain)` + identifier 供坐标点击与容器查询。
- **验证**：LedgerCore 383 全绿（未动）；LedgerTests 112/1 跳过；LedgerUITests erase 后全量 28 条（首两轮「首页未加载」×7 连环假失败同 §30 毒化特征：新用例结束停在「年」档把 statsTimeScope 毒化——已改为开头/结尾强制「月」档；`testRefundSwipeCreatesLinkedRefund` 全量中偶发、单跑即过）。截图 S1–S9（xcresult 附件导出）：月览/年览（月柱+新环形，居住 84% 下图例两行 6 chips）/自定义/分类下钻/当日明细空态/当月明细（房租行合计=柱高）/nightBrown 暗色两页，全部主题和谐；重启持久化双证。

### 33. 2026-12-02 追加：日均环比口径 + 预算页月份上下文重设计（Stage 36，用户实报首页三点问题）

- **用户反馈**（原话存档 `arena-outputs/task-input-2026-12-02.txt`，Arena 提问 prompt `arena-prompt-2026-12-02.txt`）：① 首页两个模块的「比上月 +191%/+294%」计算逻辑不对——应为「本月总支出 ÷ 有支出记录的天数」与上月同口径对比；② 顶部选 2026年10月时点「超支了，看看花在哪」进去显示的却是本月预算；③ 预算页要围绕「我超支了想知道花在哪」重新考虑信息架构（可搜主流记账 App 参考，疑问问 Arena/搜索而非自己编）。
- **实现**：
  - **LedgerCore（`Aggregation.swift`，+4 单测）**：`activeExpenseDayCount`（月内「有支出记录」的自然日数：同日多笔算一天；「不计入统计」/收入/转账不算，与月支出总额同口径）、`activeDailyExpenseDayCount`（日常开销桶口径，供日常卡 chip）、`monthOverMonthDailyAveragePercent`（日均环比；任一期 0 天或上期日均 ≤0 → nil=隐藏 chip；本月进行中按「至今」的总额与天数参与对比——用户口径，不做天数折算）。
  - **首页（`HomeView` + `HomeCollectionsSection`）**：两处 `ComparisonChip` 改 `init(change:metric:)`（文案「比上月日均 ±x%」显式标注口径；原始总额环比 init 保留给统计页）；`monthlyBudget` 改按**所显月份**的 monthKey 查（历史月无预算记录则整块隐藏——旧实现拿本月预算减历史月支出，正是用户投诉点②的根因）；`dailyAllowanceCents` 仅本月有效；预算块 `NavigationLink { BudgetView(monthOffsetFromNow: monthOffset) }`。
  - **BudgetView 重写（月份上下文，参考 another.money 的 envelope+日均 pace+点击下钻、YNAB 超支红标、鲨鱼记账体验分析「预算减少直观反馈」）**：新增 `monthOffsetFromNow`，信息架构 = **状态横幅**（超支红→直答「N月已超支 ¥x（超预算 n%）」+「下面按分类看钱花在哪，点任意分类看明细」；>90% 橙；本月正常蓝→「还剩 ¥x 可用」；历史月预算内；未设预算）→ **环形概览**（N月预算/已支出/剩余|已超支）→ **「N月花在哪」分类排行**（share 条+金额+占比；行点击 → 既有 `CategoryDrillDownView`（每日走势+商户Top+逐笔流水），标题「分类 · N月」；超支月头部分类红条）→ **「N月节奏」**（本月=剩余日均+还剩N天行为指引；历史月=当月日均+比上月日均；footer 披露「日均=支出总额÷有支出记录的天数」）→ **分类预算**（读写所显月，原样保留）→ **「N月预算设置」**（TextField/保存/清除N月预算；历史月 footer「改的是 yyyy年n月自己的预算，不影响其他月份」）。未引入建议引擎/自动调预算等 P2 功能（铁律：不加 PRD 外功能）。
  - **DemoData**：给「两个月前」播种总预算 ¥4,500 + 购物 ¥1,980 + 娱乐 ¥1,450（+既有房租定期账单 ¥2,600）= 稳定超支 ¥1,530（34%）；日期锚定该月 1 日+N 天不随运行日漂移（同 §20 海底捞教训）。
  - **DEBUG 审查钩子**：HomeView `-monthOffset <n>`（首页直落历史月）；`-budgetOffset <n>` + BudgetView `debugSectionsOnly`（`-budgetSection top|bottom` 分段渲染——页面超一屏、模拟器无滚动注入）。
- **验证**：LedgerCore `swift test` **387 全绿**（+4）；`xcodebuild test` 全量 **LedgerTests 112（1 预期跳过）+ LedgerUITests 29/29 全绿**（首跑曾挂 `testRefundSwipeCreatesLinkedRefund`——§32 已记录的「全量偶发、单跑即过」手势特性，隔离重跑通过、终跑全绿）；截图 8 张（`arena-outputs/shots-2026-12-02/`）：首页 10月（超支横幅用 10月自己的预算 ¥4,500、已用 134%、两处「比上月日均 -23%」）、新版预算页 10月态上/下半、12月态上/下半（本月还剩 ¥3,084.40 + 剩余日均 ¥102.81/天·还剩30天 + 花在哪排行 + 分类预算餐饮 ¥43.80/¥1,500）、暗色两页——横幅直答超支额、分类排行、节奏口径、月份化设置逐项核实。
- **本轮新坑**：① **模拟器 defaults 双域**：`simctl spawn defaults write <bundleid>` 写全局域；App 沙盒容器域同名键**遮蔽**全局（`hasOnboarded` 全局写入能生效恰因容器无同名键；`statsMonthOffset` 容器有 0 遮蔽全局 2，plutil 直改容器 plist 又被 cfprefsd 缓存吞掉）——外部预置状态走「进程内 argv 钩子」最可靠；② `simctl` 无滚动/点击注入，超一屏页面截图用「分段渲染」DEBUG 钩子；③ SwiftUI `Text` 插值 Int 会千分位格式化（「2,026年」）——`String()` 包一层（HomeView 头部早修过，本轮 footer 重踩）。
- **Arena 复审**：**未执行 [Needs Follow-up]**——arena.ai 全程被 Cloudflare「Security Verification」人机验证挡住（不绕过安全机制是铁律；用户未在场完成验证）。方案由 Agent 自身 + Exa 调研（another.money Budget 页 / YNAB 超支处理 / 鲨鱼记账体验分析）形成；复审 prompt 已存档 `arena-prompt-2026-12-02.txt`，站点可用后可直接重发取得字面复审。

### 20. 2026-11-10/11 竞品图复刻轮（T1–T7）要点与坑

- **工作流**：每个子任务 = 任务书（工程实测现状+改造目标+请输出清单）→ Arena（gpt-6.1-terra-low）出实施方案 → 真实实施 → Arena 复审 → 修复。产物分四类存档 `arena-outputs/`（task-/arena-plan-/prompt-复审/arena-review-）。
- **T6 心情打卡**：LedgerCore `Mood.swift`（MoodType 5 档/MoodDayKey 严格 yyyy-MM-dd 不滚动非法日期/年网格按 firstWeekday）；`MoodRecord` 独立模型（dayKey 唯一）；BackupStore 升 **v8**（moodRecords，旧备份 nil=跳过不误删）；打卡条在选中日汇总卡下；年视图 12 迷你月历+ImageRenderer 分享票面。Arena R1 修复：MoodStore save 失败 `rollback()`、dayKey 固定公历语义（设备设佛历不漂移）、网格拒绝非公历 Calendar、SF Symbol 用 `UIImage(systemName:)` 实证测试、日格朗读带年份。
- **T7 账单导入**：LedgerCore `BillImport.swift`（CSV 状态机含 **Swift 迭代器 CRLF 单 Character 坑**；UTF-8 严格→GB18030 兜底；表头前 40 行扫描+别名归一化；微信/支付宝/钱迹/iCost 四解析器；金额固定地区解析+全程溢出安全；日期 zh_CN+东八区+回写比对拒绝未补零）；`ImportService` 隔离 context 一次 save+失败 rollback；查重三层（行哈希 SHA-256/Dedupe 弱指纹/**现场指纹**——手动账无指纹列时按平台|金额|商户|分钟补算，手工记过的账再导入能识别）；ImportView 表单三行+预览汇总+「已存在/疑似重复」双 badge+跳过明细；10s 自动超时（task group 计时输→真取消）+「取消」按钮（detached 任务吃不到取消信号的坑：解析必须内联在调用方任务）。Arena R1 修复：删除不存在的「通讯」映射（输出集合校验测试）、千分位严格校验（1,2,3 拒绝）、收入分类越界（人情→转账）。
- **测试日期地雷（重要）**：DemoData 的 `date(-10)`「海底捞」在每月 11 日起落回本月，UITest「上月找海底捞」必挂——已改为**固定上月 15 日**。教训：演示数据/断言不得依赖「运行日相对偏移＝某个月份」。
- **模拟器长跑套件偶发卡死**：连跑 22 条 UI 测试后 `simctl io` 全挂——`killall -9 CoreSimulatorService` + 重 boot 恢复。
- **真机项 [Needs Device Test]**：真实微信/支付宝/钱迹/iCost 导出文件冒烟；fileImporter 真实选择路径与 security-scoped 权限；导入性能（万行级）；VoiceOver 全流程。

### 21. 2026-11-12 追加：视觉打磨（行卡柔化 + 日期条星期，用户两项反馈）

- **背景**：用户反馈（原话存档 `arena-outputs/prompt-2026-11-12-card-soften-lunar-weekday.md`）：① 每笔账单的纯白卡片在牛皮纸纸底上太突兀；② 日期条不要农历，要「周一…周日」。Arena（gpt-6.1-terra-low）出方案后实施，方案存档 `arena-outputs/arena-plan-card-soften-lunar-weekday-2026-11-12T15-14-48-719Z.md`。
- **行卡柔化**：T1 当时行背景刻意保持系统白（「与参考图一致」），用户推翻该偏好。新增 `ThemeListRowModifier`（`App/DesignSystem/ThemeComponents.swift`）+ `View.themeListRow()`；因 `listRowBackground` 逐行生效、且同 Section 多行合并成卡时逐行描边会出现内框，故只填 `cardBackground` 不描边。应用点：`TransactionListView.row(for:)`、`SavingsPlanDetailView`（scenario/progress/maturity/comparison/backups/records/assumption 各区块行）、`SavingsHomeView.migrationList`、`BudgetView` 全部 Section、`BillsView`（即将扣费+账单）、`SettingsView` 主列表各 Section（Section 级 `listRowBackground` 对其所有行生效）、`TransactionDetailView.listBody`（清爽白/暗夜棕变体；牛皮纸走小票布局不受影响）。清爽白主题 cardBackground=`secondarySystemGroupedBackground` 与系统行色相同 → 零回归（截图证实）。
- **阴历改星期**：LedgerCore `WeekdayLabel`（固定中文数组按 `Calendar.weekday` 1=周日 映射，越界返回空串；不随设备语言）；`DayStripView` 小字、无障碍文本（农历→「，周日」）替换；`LunarDayLabel` 保留在 LedgerCore（含全部测试）不再被 App 引用。
- **新增调试参数（DEBUG）**：`-theme clean|parchment|nightBrown` 强制主题（`ThemeRoot.debugThemeOverride`），配合既有 `-demoData -tab/-show` 做「主题×Light/Dark」截图矩阵；未知值回退 AppStorage。
- **验证**：`swift test` LedgerCore 303 全绿；`xcodebuild test` 109 通过/1 跳过（OCR_FIXTURE_DIR 未设，预期）/0 失败（含 ThemeWalkthrough 3 主题走查）；截图 `arena-outputs/shots-2026-11-12/`（收支/储蓄/设置/预算/首页/图表 × 牛皮纸 Light+Dark、清爽白 Light 回归、暗夜棕）。
- **本轮工程坑（复用价值高）**：
  1. `xcrun simctl io <udid> screenshot` 默认可能截到**外接虚拟显示器**（全白图）——必须加 `--display=internal`。
  2. **zsh 不做词切分**：`launch ... $2`（$2="…-tab savings"）整串被当单个 argv，App 收不到任何启动参数（表现为参数全被忽略、回到上次状态）——用 `${=2}` 强制切分。
  3. 模拟器冷启动后 App 首帧渲染慢，截图循环等待 ≤5s 会拍到白屏；≥10s 稳定。

### 22. 2026-11-13 追加：主题和谐度全面清扫（用户反馈：两新增主题不得残留系统白面）

- **范围**：21 处残留系统白/灰面 → 全部 ThemePageBackground + themeListScrollBackground + Section/行级 themeListRow：推入页（分类管理/我的账户）、sheet 表单（账单导入/储蓄计划编辑/存法指南/利率明细/分类编辑/账户编辑/定期账单编辑/快捷新建分类/选账户/选日期补 TextEditor scrollContentBackground/商户/高级筛选/确认页金额编辑）、自定义页（OCR 确认页 body Group 挂纸底覆盖全部 8 态、欢迎页、截图导入、备份恢复 sheet、流水详情 listBody）。ShortcutGuideView 复查发现已有纸底（首轮盘点路径错误误报）。
- **重构**：快捷新建分类从 ManualEntryView 内联实现提取为独立 `NewCategorySheet`（自包含草稿值 + onCreate/onCancel 回调，去重失败保持弹层/成功关闭的行为不变，`category.name` 等标识符不变）；`restoreSheet` 改 internal 供 DEBUG 路由直达。
- **DEBUG 路由扩至 12 个二级 sheet**：import/rateDetail/strategyGuide/categoryEdit/accountEdit/entryDate/entryNote/entryMerchant/entryAccount/newCategory/restore（enum 全在 #if DEBUG）。新增 UITest `testDebugRouteImportShowsImportView`（断言 -show import 解析 → 账单导入页 + import.source/import.file 行存在）。
- **Arena 复审四轮闭环**：R1 七条（restoreSheet 交代/截图缺口/import 路由测试/透明行设计确认/滚动底逐项核对/深色对比度/测试口径）→ R2（截图矩阵 + 四页面实拍：欢迎页/restore/newCategory/确认页剩余三态）→ R3（矩阵记账：逐格清单、口径勘误）→ R4 终裁「无需改进」。透明行（segmented/ chips 网格/净资产 hero）定性为有意设计：避免卡中卡双框，与月历头、随手记 chips、储蓄详情 hero 同模式，理由记录于 R2 回应。
- **截图矩阵**：157 张（`arena-outputs/shots-2026-11-13/`），29 页（含新增「欢迎页」行）× 5 主题/外观组合 145 格全覆盖 + 12 张确认页各态/重拍；逐格文件名对照表见 `arena-outputs/prompt-2026-11-13-theme-harmony-review-r4.txt`。
- **测试**：`xcodebuild test`（Debug，iPhone 18 Pro 模拟器）110 通过 / 1 跳过（OCR 真实截图冒烟未设 fixture，预期）/ 0 失败；本轮未改 LedgerCore（上轮基线 swift test 303 全绿为历史数据）。
- **新坑**：①`simctl io screenshot` 默认可能截到外接虚拟显示器（全白图），必须 `--display=internal`；②zsh 不做词切分，`launch ... $var` 整串变单个 argv（启动参数全失效），用 `${=var}`；③arena 追问回答出现在首个 prose 块（DOM 乱序加剧），按块序提取而非「最后一个」。

### 23. 2026-11-18 追加：白控件主题化收尾 + 首页「愿望清单」攒钱模块（Stage 26）

- **背景**：用户实报两张真机截图——三套主题清扫后仍有残留白块（原生 segmented 选中胶囊、白玻璃 Tab 栏）；并要求把首页「最近交易」替换为「愿望清单」攒钱模块，明确**不要卡片形式**（首页其他模块全是卡片）。Arena 出方案（`arena-outputs/arena-plan-wishlist-and-white-fix-*.md`，任务原话 `task-2026-11-18-*.md`）后实施。
- **ThemeSegmentedPicker**（`ThemeComponents.swift`）：原生 segmented 选中段是系统纯白且 SwiftUI 无 API 改色；组件 = HStack 按钮 + matchedGeometryEffect 滑动选中片，轨道 `border.opacity(0.28)`、选中片 `elevatedBackground`+`border.opacity(0.65)` 描边+微投影（0.16 在清爽白下几乎隐形，实测后调 0.28）。选项即 Button（VoiceOver 逐项+isSelected），容器 `accessibilityElement(children:.contain)`+可选 identifier，逐项可覆盖 identifier（保留 `receipt.period.month` 等查询）。替换全部 8 处：收支明细/图表、筛选 sheet 类型、统计 月/年/自定义、账单小票 周期×2、手动记账 类型、分类管理 类型、储蓄详情 时间范围。
- **themeTabBar()**：`toolbarBackground(cardBackground, .visible, for: .tabBar)` 挂 4 个 Tab 根视图；clean 保持系统玻璃（清爽白即系统观感）；不走 UITabBarAppearance（全局状态 + 运行时切换重建成本为负）。
- **愿望清单**：模型 `Wish`/`WishDeposit`（uuid 关联、`WishStore.deleteWish` 级联、达成态由 `WishMath.summary` 派生不落库——编辑目标自动重算永不矛盾）；`LedgerCore.WishMath`：validate（名≤20/注≤50/金额 ≤¥999,999.99/未归档≤8）、summary（脏省入忽略、`reportingOverflow` 饱和、进度仅展示层转换）、dailyPace（剩余/剩余天数进一取整到角，至少 1 元）；备份 **v9**（wishes/wishDeposits 可选键、uuid 合并、孤儿省入跳过、v8 兼容测试）。UI：首页行式清单（细 Divider + 6pt 进度线 + 已省/还差 + 期限节奏「12月28日前 · 每天约省 ¥22.50」+ 达成绿徽标 + 脚注口径披露）、创建 sheet（12 个 SF Symbol 图标 chips + MoneyKeypadView 自定义键盘）、快速省入（行尾 ⊕ → 金额 chips + 备注 → 完成 ≤3 步）、详情页（进度头 + 记录列表单删确认 + 编辑/归档/删除级联确认）、已归档 sheet（恢复受上限 8 校验——Arena R1 清单自检发现并修复；备份导入不受限：恢复用户数据不得静默丢弃）。超额省入允许（进度封顶显示「攒够了」），与 Arena「默认禁止」建议的有意偏离及理由已记录。
- **首页信息架构**：移除「最近交易」模块与 `onOpenTransactions` 注入；收支明细仍是一级 Tab 直达；`-demoData` 新增 3 个演示愿望（85% 进行中带期限 / 19% 起步 / 已达成未归档，**独立幂等守卫**——老库升级也能补种，与账目守卫解耦）；DemoRoute 新增 `-show wishNew/wishDeposit/wishDetail`。
- **顺手修的既有缺陷**：① DemoData 海底捞「上月同日+15天」随运行日漂移（11-18 算出 11-02 落回本月，上月锚点用例挂）→ 改「当月1日−1月+14天」恒为真·上月15日；② `testBatchDeleteLongPress` 删除后视口停在列表中部，月头控件被 List 虚拟化移出元素树 → 断言前滚回顶部（App 行为正确，测试录像人工复核）。
- **Arena 复审记录**：R1 输出为审查清单而非裁决（该模型无代码访问能力，Stage 20 R3 同模式）；按清单逐项自检发现「恢复归档不受上限约束」1 项并修复；终审裁决因 arena.ai 服务端连续 5xx（含一次 Cloudflare 拦截，重试 3 次失败）未取得，如实记录收敛；终审 prompt 存档 `arena-outputs/prompt-2026-11-18-wishlist-review-r1.txt`（r2 自检汇报在 `arena-review-wishlist-r1-*.md` 同会话）。**[Needs Follow-up]**：站点恢复后可将 r2 prompt 重发取得字面终审。
- **验证**：LedgerCore `swift test` **321 全绿**（+18 WishMath）；`xcodebuild test` LedgerTests 全绿 + LedgerUITests **24/24** 全绿（含改写与新用例）；截图 **16 张**（`arena-outputs/shots-2026-11-18/`：牛皮纸浅/深 × 首页/图表/储蓄详情/愿望详情/创建/存入/分类管理 + 暗夜棕 3 页 + 清爽白回归 2 页）；**真实旧库升级验证**：模拟器 v8 时代旧库首启自动加建 ZWISH/ZWISHDEPOSIT 表数据无损（sqlite 检查点核实）。
- **本轮新坑**：① 同一视图链挂两个 `.confirmationDialog` 只有最后一个生效（与 sheet 同坑）→ 枚举单对话框分派；② 行容器 `.accessibilityElement(children:.combine)` 会吞掉内部按钮的可点击性（depositRow 删除钮点了没反应）→ 合并只包文本列；③ UITest 查询兄弟节点元素不能 `row.buttons[...]`（应同屏 Y 坐标匹配）；④ arena.ai 生成服务间歇 5xx + Cloudflare 拦截（用户手动刷新解除），Retry 按钮需页面内合成点击。

### 24. 2026-11-21 追加：微信官方 xlsx 账单导入（Stage 27）

- **背景**：用户实报「上传微信导出的 xlsx 账单，App 不能识别」。T7（Stage 23）导入只实现了 CSV 管线；微信当前官方导出就是 xlsx（zip 容器 + SpreadsheetML），选进文件选择器后二进制被当 CSV 文本解码 → 表头找不到 → 报「未找到可识别的微信支付账单表头」。本轮把 xlsx 补进同一条导入链路。
- **关键结构事实**（真实导出文件核实）：xlsx = zip（EOCD → central directory → local header，全条目 deflate）；`xl/workbook.xml` 按 `r:id` 经 `xl/_rels/workbook.xml.rels` 映射到 `xl/worksheets/sheet1.xml`；前 17 行为合并说明文字，第 18 行表头（与 CSV 版列名完全一致）；**交易时间列是 Excel 串行日期数值单元格**（如 `46347.57907407408` = 2026-11-21 13:53:52，样式 → numFmtId 164 自定义 `yyyy-mm-dd hh:mm:ss`），**金额列是数值单元格**（303 = 303.00 元，样式 → numFmtId 165 货币 `¥#,##0.00`）。仅把 XML 拼成文本不够，必须按 styles.xml 判定日期样式并换算串行日期。
- **实现**（全在 LedgerCore，保持纯 Foundation）：
  - `Deflate.swift`：纯 Swift RFC 1951 inflate（canonical Huffman，算法与 zlib 参考实现 puff.c 同构）+ CRC-32。**[Engineering Decision]** 不用 Apple Compression 框架——它不属于 Foundation，会破坏「LedgerCore 纯 Foundation / Windows 工具链可编译」约束。硬输出上限防 zip 炸弹。
  - `XlsxReader.swift`：魔数分流（`PK\x03\x04`/`PK\x05\x06` → zip；OLE2 `D0 CF 11 E0…` → 带密码加密工作簿，独立中文报错）；zip 解包（条目≤4096、单条目解压≤32MB、CRC-32 校验、zip64 显式拒绝、大小以 central directory 为准防 local header 说谎）；XMLParser 读 sharedStrings/styles/worksheet（inlineStr/str/b 兜底）；styles 按 ECMA-376 §18.8.30 内置日期格式号（14–22/27–36/45–47/50–58）+ 自定义 formatCode 含 y/h/d 判定日期样式（货币/百分比格式不含 → 不误转）；**串行日期用 Decimal 精确换算**（值×86400 四舍五入取整秒，无 Float/Double；serial<61 的 1900 虚假闰日区与 >9999-12-31 拒绝 → 保持原样 → 行级跳过不误读）。
  - `BillImporter.parse`：统一入口按魔数分流；xlsx 网格转 CSVRecord（**physicalLine = Excel 行号**，跳过提示「第 21 行」与用户在 Excel/WPS 里看到的行号一致）后与 CSV 共用表头映射/逐行解析/查重全链路。新错误：`encryptedWorkbook`（提示重新导出）/`corruptedArchive`（损坏或非官方格式）；`headerNotFound` 文案去掉「改存 UTF-8」的 CSV 专属建议。
- **验证**：LedgerCore +17 条 XlsxReaderTests（端到端/串行锚点/固定 Huffman 手写比特流/CRC-32 标准锚点/加密容器/CRC 篡改/zip 炸弹/截断/空 zip/缺 styles/inline 字符串/列缺口补空/全空白行丢弃/行号=Excel 行号）；**用户真实微信账单一次性端到端验证通过**（临时测试跑后即删——真实账单不入库不入文档：3 笔、343.00 元、13:53:52/12:27:11/12:23:14 三个时间戳、商户与支付账户全命中、解析 18ms）；App/Fixtures 新增合成 `sample-wechat-xlsx.xlsx`（结构逐字仿微信导出、全假数据、zip CLI 真 deflate），ImportService 端到端 + UITest `testBillImportXlsxFixtureFlow` 覆盖。
- **Arena 复审记录**：本会话浏览器桥接不可用（node_repl 报 "Browser runtime bridge is unavailable"），复审未能执行，如实记录；复审 prompt 已存档 `arena-outputs/prompt-2026-11-21-xlsx-review-r1.txt`（站点可用后可直接重发）。改为**结构化自检**并落实 2 项收紧：① `isDateStyle` 自定义 formatCode 判定从「含 y/h/d」收紧为「含 y 或含 d+m」——排除 `0.00"USD"` 这类含字母 d 的带引号单位货币格式被误判为日期样式；② 固定 Huffman 块（BTYPE=01）路径原本零覆盖（真实文件与 zip CLI 都走动态 Huffman），补手写比特流测试 + CRC-32 标准校验锚点测试。
- **本轮新坑**：① Swift 5 语言模式 `try` 不能出现在二元运算符右侧（`3 + try reader.bits(2)` 编译错，Stage 21 同族坑）→ 拆独立语句；② zip 目录条目（`xl/` 0 字节 Stored）会进 central directory——按名查找不受影响，但测试合成 zip 时别忘；③ WorksheetParser 行内列号 1 起（A=1），拼 cells 数组必须 `(1...lastColumn)`，用 `(0...lastColumn)` 整行左移一格（测试抓出）；④ 手写共享字符串索引极易整体偏移（fixture 曾把 26 号写成 25 号 → 状态列读到银行卡名全行跳过）——Swift 测试用 `sharedIndex()` 动态取号无此坑；⑤ SwiftData 无排序 fetch 的返回顺序不保证跨环境稳定：`txns.first { $0.type == .expense }` 在多笔支出时全量跑/单跑结果不同（本次全量挂、单跑过的根因）→ 集合断言替代顺序依赖；⑥ 手写固定 Huffman 比特流测试时 `BFINAL=0` 会在块结束后再找下一块 → EOF 报 corrupted——合成流首位置 1；⑦ node_repl 的 REPL 全局与动态 import 模块是两个 realm，`globalThis` 传不进 arena_driver（要把 prologue 拼进源码再 import）；本会话浏览器桥接干脆不可用，Arena 复审无法执行。
- **已知边界（记入待办，非阻塞）**：仅支持 1900 日期系统 + 首张工作表 + 无密码 xlsx；支付宝/钱迹/iCost 当前官方导出仍以 CSV 为主，未验 xlsx 形态（同一管线天然覆盖，遇真实样本再补锚点测试）；带密码的旧式加密账单走 `encryptedWorkbook` 明确报错提示重新导出。

### 25. 2026-11-22 追加：愿望两 sheet 可用性修复（Stage 28，用户实报）

- **用户反馈**（真机截图两张，牛皮纸主题）：「记一笔省入」只有输入金额的键盘、没有已输入金额的显示；键盘常驻，点备注时系统键盘叠上来，两块键盘同屏互压。
- **根因**：两个 wish sheet 都把 `MoneyKeypadView` 无条件挂在 VStack 底部，且 sheet 内没有渲染 `MoneyInputState.rawValue` 的地方——金额「只进不出」。`ManualEntryView` 早已解决同族问题（hero 金额 + `if !categorySearchFocused` 条件挂键盘），wish sheet 落下了。
- **修复**（零新组件，全部复用既有模式）：
  - `WishDepositSheet`：hero 金额（¥ + `amountDisplayText`，"0"→"0.00"，rawValue 保留 "12."/"12.0" 编辑中形态，minimumScaleFactor(0.5) 防溢出）插在「这次省下了多少？」与快捷 chips 之间；`@FocusState noteFocused`，`if !noteFocused` 才挂键盘；备注 `.submitLabel(.done)` + `.onSubmit` 失焦（return 键收系统键盘、键盘即回归）；chips 点击顺带 `noteFocused = false`——否则点完 chip 键盘仍收着，金额变了却没法手动微调。
  - `WishCreateSheet`：同缺陷一并修——目标金额必填（`WishMath.validate` 拒 0）此前却完全无显示、纯盲输；补「目标金额」标签 + hero（置于图标与设个期限之间）；`nameFocused`/`noteFocused` 任一聚焦即隐藏键盘。
- **测试**：`testWishCreateDepositAndRevert`（创建页输入名称后直接点 `manual.key.*`）在聚焦隐藏键盘后不可点——名称输入后补 `typeText("\n")` 先收系统键盘。全量 `xcodebuild test` 重跑全绿。
- **交互态截图怎么拍**（无头模拟器，无 `simctl tap`、Simulator UI 进程不在、AppleScript 点击无辅助功能权限）：临时 UI 测试 + `XCUIScreen.main.screenshot().pngRepresentation` 写宿主 /tmp（UITest runner 不受 App 沙盒限制），断言同时验证行为（聚焦时 `manual.key.1` 不存在 / 收键盘后 waitForExistence 恢复）；跑完删文件再 `xcodegen generate` 还原项目。截图存 `/tmp/ledger-shots/`（7 张，未入仓库）。
- **本轮新坑**：
  1. **并行会话同仓工作**：另一会话同期在改 ImportService（曾出现 `contentHash(for:)` 重复声明的中间态编译错，后由其自行收敛）；其 `xcodegen generate` 会把当时在 UITests/ 目录里的我的临时测试文件扫进 target（目录 glob）——并行工作时临时文件勿长留于 glob 目录。
  2. 两套会话的 xcodebuild 抢同一模拟器偶发一闪而过的 TEST FAILED（无断言输出），重跑即好；判失败原因前先看完整日志（管道 `| grep | tail` 会把失败细节滤没）。
  3. xcodegen 装在 `/Users/liangshu/tools/xcodegen/bin/`，不在 PATH（`command -v` 永远找不到）。
  4. 冷启动首帧慢的老坑再现：`simctl launch` 后 10s 截图仍可能全白，terminate+重启再等 ≥12s 稳定。

### 26. 2026-11-22 追加：账单导入状态扩展 + 部分退款净额 + 预览行编辑/添加/删除（Stage 29，用户三项反馈）

- **用户反馈**（拿真实月账单实测后）：①「当前状态」除支付成功外还有**已转账**要识别；②收/支列为「/」可跳过（与既有行为一致，确认口径）；③「收/支=支出、金额 ¥74.99、状态=已退款（¥0.58）」这类**部分退款行要按净额入账**（74.99−0.58=74.41）；④解析结果里每笔要能**编辑/添加/删除**（解析错误的兜底）。
- **LedgerCore（解析语义）**：微信状态三分支——`支付成功`/`已转账` 全额；`已退款（¥x）`（hasPrefix「已退款」）→ `refundAmountCents(in:)` 提取退款额（剥全/半角括号与空白后走既有 parseRowAmount，复用货币符号/千分位/两位小数校验）→ `cents.subtractingReportingOverflow(refund)`，净额≤0 抛 RowSkip「退款后净额为零或为负」（防与原账目重复计）；`已全额退款` 单独文案；退款额解析失败「保守跳过」；白名单外状态文案改「非支付成功/已转账」。`makeRow` 的 cents 改 `var` 以承载净额改写。收/支「/」在 incomeExpense switch 落 default 跳过（原有语义，文案补「中性行」说明）。
- **App 层（预览可编辑）**：`ImportService.EditableRow`（id/sourceIndex（nil=手动添加）/全部可编辑字段/`categoryOverride`）+ `editableRows(from:)` + `newEditableRow(source:date:)` + `recomputeFlags(rows:container:)`（后台重算强/弱标记——编辑改变内容哈希与弱指纹，解析时算好的标记立即失效）+ `commit(rows:skippedCount:...)`（分类=手选优先 `resolvedCategory()`，其余落库口径不变；`commit(preview:)` 保留为兼容包装，既有测试零改动）。`ImportView`：`workingRows/strongFlags/weakFlags` 三个状态源，汇总（有效/支出/收入/时间范围/重复）全部实时派生（合计 saturating 防展示层溢出）；行=Button 进 `ImportEditRowSheet`（金额键盘+hero、收/支三段、日期、分类 chips 点选覆盖/再点恢复自动、商户/备注；转账行锁定收/支），左滑删除，「添加一笔」兜底；解析 0 笔也进预览（可手动补）；`onChange(workingRows)` → `Task.detached` 重算标记（完成时校验 stage 与行数防串台）。
- **真实布局 bug（录像抓出来的）**：预览变长后「导入 N 笔」在列表滚到底时**整个沉进悬浮 Tab Bar 玻璃后面**——用户点不到、UITest 点击被栏吞掉且不报错。修复：确认按钮移出 Section，挂 `.safeAreaInset(edge: .bottom)` 常驻（预览期可见、滚到哪都能点；WishDepositSheet 键盘同模式）。
- **测试设计两处翻车（录像逐帧定位，App 均无错）**：①编辑「瑞幸」行（fixture 里有完全相同的第 6 行）会**解除文件内重复**→可导入数 4→5，断言「仍 4」必挂——改编辑无孪生的「盒马」行；②sheet 保存后收起动画未结束时 `addButton.exists` 已为 true，点击穿透到底下预览行叠开第二个 sheet——保存后用 `exists == 0` 谓词等 sheet 完全收起。
- **本轮新坑**：① `app.buttons["id"]` 下标返回 XCUIElement，没有 `.element(boundBy:)`——要 `app.buttons.matching(identifier:).element(boundBy:)`；② 编辑有「文件内孪生」的行会改变重复判定，计数类断言必须选无孪生行；③ 并行会话共仓工作：对方 Stage 28 曾把我中间态的 `contentHash(for:)` 重复声明当成自己的问题记录（其 §25 坑 1 所述即本会话），双方都在跑 xcodebuild 时偶发 TEST FAILED 无断言输出，重跑即好。
- **验证**：LedgerCore `swift test` **345 全绿**（+7 状态用例，含 74.99−0.58=74.41 锚点与收入侧退款对称语义）；LedgerTests **99 通过 / 1 预期跳过**（+4：编辑重算/添加删除/编辑改判重/兼容包装等价）；LedgerUITests 导入三条全绿（CSV 流程/xlsx 流程/编辑添加删除全流程 68s）；完整 UITests 回归见状态表。

### 28. 2026-11-25 追加：图表自定义区间纳入结束日（Stage 31，用户实报；跳过 Arena 流程）

- **现象**：收支·图表 → 自定义「从 Nov 20 到 Nov 24」→ 每日支出柱状图只有 20–23 四根柱，24 日的支出不进环图总额与日均；用户要求结束日整天纳入（直接改+测，不走 Arena）。
- **根因**：`StatisticsView.range` `.custom` 分支取 `end = startOfDay(customEnd)`，而全 App 统计口径是半开 `[start, end)`（`LedgerAggregator.rangeSummary` 过滤 `transactionDate < end`）——结束日 00:00 起整天的交易全被排除。明细 tab 的 `TxnFilter.matches` 早已正确（end+1 天），两处口径不一致。
- **修复**：① LedgerCore `Aggregation.swift` 新增 `dayRange(from:to:calendar:)`（自然日选择→半开区间，end=结束日次日零点；from/to 顺序可交换，零点截断用 calendar 防夏令时）；② `StatisticsView.range` `.custom` 改走 dayRange，下钻页（CategoryDrillDownView 同 `< end` 口径）自动一致；③ `rangeTitle` 展示回退一天（否则会显示「11月25日」）；日均分母 `daily.count` 随 0 消费日自然 +1（24 日成为第 5 根柱，与月维度行为一致）。
- **DEBUG 截图钩子**：DemoRoute `-customRange 2026-11-20:2026-11-24`（env `LEDGER_CUSTOM_RANGE`，真机 devicectl 无 argv 用 env）；`TransactionListView` 的 `@State customStart/customEnd` 改 `initialCustomStart()/initialCustomEnd()` 静态工厂，Release 路径默认值不变。
- **验证**：LedgerCore +4 用例（含「结束日 23:59 的支出计入 rangeSummary」锚点）`swift test` **374 全绿**；LedgerTests **112 通过 / 1 预期跳过 / 0 失败**（最终 project.yml 状态全量回归）；模拟器 `-demoData -tab stats -customRange 2026-11-20:2026-11-24 -statsTimeScope 自定义` 实测：标题「11月20日 - 11月24日」、选择器 Nov 20/Nov 24、总支出 ¥1,019.90 含 24 日、**日均 ¥204 = 1,019.90 ÷ 5**（分母含结束日，旧口径会是 ÷4=¥255）。
- **本轮新坑**：① 本机（Mac Handoff 机）**无 brew 无 xcodegen**——并行会话新增 Swift 文件后 pbxproj 无法再生成；从 XcodeGen GitHub Releases 拉官方二进制装 `~/bin/xcodegen`，**必须 pin 2.44.0**（2.48.0 生成的 scheme `BuildableName` 为空串 `".app"`，`-scheme` 构建全挂）；② 2.44 生成的工程还省略标准设置，已在 project.yml 显式补齐（对两会话的生成器版本均免疫）：`PRODUCT_NAME: $(TARGET_NAME)`（缺→链产物 `.app`、TEST_HOST 找不到宿主）、`ONLY_ACTIVE_ARCH: YES + ARCHS: arm64`（缺→模拟器双 slice 编译而 SwiftPM 包只产 arm64 → "built for incompatible target"）、debug config `ENABLE_TESTABILITY: YES`（缺→@testable 挂）、LedgerTests 显式 `package: LedgerCore`（静态包产物不经宿主传递→Undefined symbols）+ `OTHER_LDFLAGS: -Wl,-undefined,dynamic_lookup`（宿主 App 符号链接期放行）；③ `xcodebuild test` 管道接 `tail` 会把退出码变成 tail 的——判定成败必须看 `** TEST SUCCEEDED / FAILED **`；④ 跑测试中途 kill 掉 xcodebuild 会把模拟器写卡死（后续整批测试无断言报 FAILED、simctl 无响应）——`simctl shutdown all && simctl erase <udid>` 重 boot 恢复；⑤ 并行会话正改 Collections（Stage 30）时其半成品代码会让 App target 编译失败——等对方 mtime 安静 ≥5 分钟再构建，且不要动对方文件；⑥ 同机并行会话共用同一模拟器跑 UITests 会互相顶掉对方 launch 的 App，外部轮询截图时序全部失真——要留帧就把截图放进测试本体（XCTAttachment + `-resultBundlePath` + `xcresulttool export attachments`）。

### 27. 2026-11-25 首页「集合」模块：日常开销 + 专项（Stage 30）

- **需求与决策**（用户三段原话存档 `arena-outputs/task-2026-11-24-home-collections.md`；预期示例图两版 `arena-outputs/mock-2026-11-24-home-collections/`，v2 生效——HTML 生成器 + Chrome 无头截图，色值采样自真机截图）。用户确认四项设计：① 日常开销 = 未归入专项的支出**实时算出**（不建表，用户只做「移出」动作）；② 记账默认归属 = 记账日落在唯一「起止齐全」专项内才默认选中、一键改回，手动选过后改日期不重算；③ 一笔支出只属一个专项（互斥）→「日常 + 专项 = 月支出」恒成立；④ 愿望清单并入滑动区固定一页。用户追问「集合多了怎么办」→ 页签固定三个、专项页最多 3 行、其余进「全部专项」按年分组、结束 7 天自动离开首页。
- **核心口径**（全在 LedgerCore `Collections.swift`）：退款归属 = 原支出的桶（原支出缺失/不可归类 → 日常**残差桶**，保证恒等式含孤儿退款；按退款**自身发生日期**入月，与 monthSummary 同规则）；「不计入统计」不进任何桶；拆分继承归属、复制不继承；日期只做展示/状态/候选/默认值，**不做硬过滤**（改日期不移动账目）；唯一匹配默认值只看两端齐全区间（开放区间如跨月装修不会吸走全部支出）。
- **验证**：LedgerCore 378 全绿（+33：状态边界/第 7、8 天可见性/三态覆盖/排序确定性/日期文案跨年/默认归属重叠/候选范围边界/校验/**逐月恒等式**（混合数据：跨月退款、孤儿退款、自指退款、超额退款、不计入统计、收入转账）/**总额口径恒等式**/清单/分类抵扣截 0/溢出标记/空输入/复审锚点 8 条）；LedgerTests 111/1 跳过（+12：存储 CRUD/assign 只动合格支出+幂等/目标被删不写引用/删专项账目回日常/编辑与置顶不动归属/投影脏数据自愈/v10 往返+pinnedToHome 三态往返/v9 保留本机归属/v10 nil 覆盖/孤儿引用上报/CSV 列位与转义/RestoreReport 语义）；LedgerUITests 27/27（+`testHomeCollectionsTabsSwitch` 集合冒烟；`testArchitectureRules`/`testWishCreateDepositAndRevert` 适配为先进愿望页再找 wish.row/wish.add）。**真实旧库升级验证**：11-21 旧包（无专项表）种 3 愿望 26 账目 → 覆盖装新版 → 启动成功数据无损、ZSPENDINGCOLLECTION 自动建表、演示专项幂等补种、首页渲染且恒等式可见（4505.20+247.00=4752.20）。截图 19 张（`arena-outputs/shots-2026-11-25/`，牛皮纸浅/深为主 + 清爽白/暗夜棕抽查）。
- **Arena 复审 r1**（`arena-outputs/arena-review-2026-11-25-home-collections-r1.md`，gpt-6.1-terra-low）：4P0/5P1/1P2。逐条核实处置见状态表；其中已安全项的理由：退款索引基于**全量**账目构建（`Dictionary`）与遍历顺序无关、按退款自身日期入月；pinnedToHome 切回 nil 立即按当前自然日重算（无缓存）；主线程单 context 且全部写入口「改完即 save」→ rollback 只会撤销本次（MoodStore 既有论证同款）。修复项全部落地并补锚点测试。复审未能当场取得「无需改进」字面裁决（模型声明仅凭摘要无法确认代码，输出为风险清单）；清单已全部核实/修复，如需字面终审可把修复摘要按同页追问重发（会话 `01a21092-7ff0-7d90-953f-44a7cb8a388c`）。
- **本轮新坑（复用价值高）**：
  1. **演示种子自带账目时必须放在「已有账目即跳过」守卫之后**——放在守卫前会让守卫看到种子插入的 2 笔而跳过全部主演示数据，全量 UI 测试 12 条「找不到行」连环挂（本stage最大翻车，修复+留注释）。
  2. **xcodegen 生成的工程文件可能异常**（产物名解析为空导致 `Multiple commands produce '…/.app'`，连 `xcodebuild build` 都挂、清 DerivedData 无效）——重新 `xcodegen generate` 即愈；长时间构建连挂且报错在构建描述阶段时先重新生成工程。
  3. **`simctl ui <udid> appearance dark` 可能不立即生效**（查询返回 dark 但系统 UI 仍浅色）——`shutdown` + `boot` 重启模拟器后生效；深色截图前先看状态栏颜色。
  4. 冷启动白屏/黑屏再现：截图等 11s 不够，**18s 稳定**；用 PNG 文件大小（<300KB≈未渲染）快速判定重拍。
  5. Swift 结构体方法内 `accumulate(into: &self.field)` 触发**独占访问冲突**编译错——先局部变量累加再写回；`let x = x(for:)` 参数遮蔽同名方法（`cannot call value of non-function type`）——换局部名或直接用参数。
  6. **SwiftUI 自带 `Transaction` 类型**与账目模型重名：UITest 文件 `import SwiftUI` 会 `'Transaction' is ambiguous`——测试文件只需要 UIKit 就别引 SwiftUI。
  7. JSONSerialization 的 NSDictionary/数组**不能直接 `as? NSMutableDictionary`**——用 `[String: Any]` 取值后 `NSMutableDictionary(dictionary:)` 重建，行数组就地替换。
  8. arena.ai followup 的 Retry 持续报错 + 重开 direct 会话触发 **Cloudflare 拦截**（`simctl` 无关，浏览器侧）——刷新页面可解除；解除后原会话页可能变成 **A/B 双模型 battle 视图**（.prose 提取会把编辑器自身空 .prose 误当回答——提取时按「最后一个**非空**且不在用户气泡内」过滤）；按用户指示新开标签页走 `direct?model_a=` 单模型视图最稳。
  9. 本会话 node_repl 里**动态 import 的模块是另一个 realm**，拿不到浏览器桥接（`Browser runtime bridge is unavailable`）；直接 `new AsyncFunction(src)(importFn)` 并把 `await import(` 替换为注入的 `__import(` 可在主 realm 跑 arena_driver.mjs。
  10. 新增 DatePicker 一律 `.environment(\.locale, Locale(identifier: "zh_CN"))`（compact 样式默认跟设备 locale，英文模拟器上会露英文日期；确认页既有做法）。

### 34. 2026-12-07 追加：随手记账「快速文字」输入（Stage 37，用户提供竞品截图）

- **需求来源**：用户给到 Budgetine（小红书 @Ed的科技日常 截图）的「快速文字」功能——顶部输入「奶茶 15」，下方金额/类型/账户/分类/日期自动填好、均可手改。经 AskUserQuestion 确认三点：① 本次只做这一项（用户原话「两项功能」实为口误）；② 入口 = 现有手动记账页顶部输入框（非 Budgetine 的独立页签）；③ 识别范围按完整清单：金额（15/15.5/15元/¥15）、相对日期（今天/昨天/前天/大前天）、星期（周X/星期X/礼拜X/上周X/下周X/这周X/本周X）、绝对日期（12月3日/12月3号/3号(本月)/12-03/2026-12-03）、收入词（工资/奖金/红包/报销/退款/利息→收入）、分类推断（学习商户规则>内置关键词>直接说分类名）、剩余文本（如「霸王茶姬」）填入商户栏。
- **Arena 状态**：arena.ai 当日对本环境完全不可达——浏览器 5 次 `ERR_CONNECTION_CLOSED`（含主域名）+ curl 403；晚间重试已能连上但被 **Cloudflare 硬封锁**（"Sorry, you have been blocked"，非可点验证，本机 IP 级拉黑）。Gate 1 方案与 Gate 2 复审均经**用户授权跳过**；方案（Agent 自研）存 `arena-outputs/implementation-plan-2026-12-07-quick-text.md`，Gate 1/Gate 2 prompt 与 pending-request 存档（`arena-outputs/prompt-2026-12-07-quick-text-{plan,review1}.txt`、`pending-request-{gate1,gate2}-2026-12-07-quick-text.txt`），用户可随时手动补发。
- **实现**：
  - **LedgerCore `QuickTextParser.swift`（+`QuickTextDraft`）**：纯 Foundation。解析顺序 = 归一化（全角/￥）→ **日期词**（相对/星期/月日/N号/显式年月日六模式按优先级扫描，**数字先被日期消费**才轮到金额；结构性垃圾「13月40日」消费丢弃、裸数字「15-20」不消费回退金额候选）→ **收入词**（命中即 type=.income 并消费该词）→ **金额 token**（正则一次匹配+量词黑名单：数字后跟 人/个/杯/张/折/年/月/日/号/点 等则连量词一起消费且不作金额；带 ¥/元/块 者优先、同级取最右；复用 `MoneyParser`，3 位小数/超上限拒收但 token 仍消费不进商户）→ **边缘动词剥离**（两端反复剥 花了/买了/支付/记一笔/的钱…，每轮剥离后重新修剪空白——修「花了 30 买咖啡」剥离后露空格导致「买咖啡」不剥的 bug）→ 剩余文本=商户 → **分类**：`learnedLookup` 闭包注入（App 层包装 `LedgerStore.learnedCategory`，含 90 天新鲜度）> 剩余文本恰为分类名（按解析出的类型取对应集合）> `CategoryRecommender.recommend`（落「其他」视为未命中）> nil。
  - **日期语义**（[Engineering Decision]）：默认指向**最近的过去**（记账是事后行为），仅显式「下周X」允许未来；一周按**周一起算**（不依赖 locale firstWeekday）；日期词**只改年月日、时分秒沿用基准**（晚上补昨天的账→昨天晚上；区别于 OCR 管线 12:00 约定——OCR 有真实时间而口语没有）；「N号」本月≤今天取本月否则逐月回退（最多 24 个月）；显式年份 ≥2010（单号垃圾防护，与 PaymentTimeExtractor 同规）；`12.3` 是金额 ¥12.30 不是日期（只有 `-` 分隔才视为日期）。
  - **`CategoryRecommender.expenseRules` 扩词表**：现制茶饮/咖啡品牌 霸王茶姬/茶百道/古茗/沪上阿姨/茶颜悦色/书亦/益禾堂/乐乐茶/一点点/CoCo/库迪/Manner + 早饭/午饭/晚饭/夜宵/宵夜/下午茶 → 餐饮（用户原话「霸王茶姬是奶茶名称」的直接落实；OCR 管线同步受益；「瑞幸」表首已有未重复添加）。
  - **`ManualEntryView` 快速文字卡**：wand.and.stars 图标 + plain TextField（占位「试试：奶茶 15 / 昨天霸王茶姬15」）+ 识别状态行（「已识别 ¥15.00 · 餐饮 · 霸王茶姬 · 昨天」/金额缺失「…；金额没认出，用键盘输入」/全无命中「没认出内容。试试…」）+ 清空钮。**字段覆盖语义**：`fieldOverrides: Set<EntryField>`——keypad 金额经 `userMoneyInput` 包装 binding、类型经 `userTypeSelection`、分类 onSelect/商户 merchantPicked/日期 sheet 回调处插入标记；`applyDraft` 跳过被标记字段；**清空输入框=重置标记**（表单值不动）；nil 字段一律不动（「识别不出的字段不动」）；自动填充只在新建支出/收入卡显示（编辑/退款/转账隐藏）；「再记一笔」连文字带标记全清。**输入完成自动滚动**：quickTextFocused 失焦时 ScrollViewReader 滚到 chips（identifier `entryFormBottom`）——数字键盘回归会盖住金额行，输入时系统键盘占位反而看得见，收键盘后必须滚；argv 预填走 0.5s 延迟 tick 同滚。
  - **DEBUG 钩子**：DemoRoute `-quickText <text>`（env `LEDGER_QUICK_TEXT`）——直接写 `quickText` 并调用与 onChange 同一条 `handleQuickTextChange` 路径。**引入原因：XCUITest 中文 typeText 经 IME 逐字上屏不稳定**（第一轮全量进、第二轮只进「奶」两字，已录像取证），argv 是确定性入口；覆盖语义改用 ASCII 追加输入验证。
  - **新增 UITest `testQuickTextFillsManualEntryForm`**：预填「奶茶15」→ 断言状态行含 ¥15.00、`manual.category.餐饮` isSelected（注意：查选中要用 `isSelected == true` 谓词，`label CONTAINS '已选择'` 查的是 accessibilityValue 不是 label——第一版断言写错白跑一轮）、商户 chip 带出「奶茶」→ swipeUp 收系统键盘（`typeText("\n")` 对 plain TextField 不稳定收焦，改滑动）→ DEL×2+按 8 手改金额 → field 聚焦 ASCII 追加「5」（解析候选 155）→ **断言「金额 8 元」文本仍在**（覆盖语义；注意 `manual.amount` identifier 会被 SwiftUI 传播到「¥」子元素且其 label 为空，按金额数字文本的 label 断言才可靠）。
- **验证与坑**：
  - LedgerCore `swift test` **440 全绿**（+53 QuickTextParserTests：金额 15 形态/量词排除/最右/货币符优先/相对日期×5/星期×6（含「今天是周三则裸周三=今天」「本周五字面未来」「礼拜天=最近已过周日」）/绝对日期×7（含今年未来回退去年、N号跨月回退、显式年未来拒收、垃圾消费）/收入词×6/分类×4/商户剥离×2/空态/全角/标点/中文年份形式）；测试期望自查修正 4 处（上周三=12-02 非代入期算的 11-25；礼拜天无前缀=最近已过；上限实为 ¥99,999,999.99；「15-20」月份非法回退金额后商户=奶茶保留）。
  - 全量 `xcodebuild test` **LedgerTests 112（1 预期跳过）+ LedgerUITests 30/30 全绿**（含新用例）；自动滚动改动后新用例又单跑两轮（浅色+外观深色）均过。
  - **模拟器截图渲染服务假象再次出现**（§29/§30 同源）：`simctl io screenshot` 对同一 boot 的第 2+ 次 App 启动持续白/黑屏（进程存活、CPU 正常、a11y 树正常），erase 后仅首次启动可拍；改用**每次 shutdown+boot 拍一张**规律绕过，并最终以 **XCUITest XCTAttachment 截图**（不受影响）作为浅/深已填充态的权威视觉证据（`arena-outputs/shots-2026-12-07/`：light-empty/light-filled/light-filled-after-keyedit/light-filled-override-kept/dark-filled/dark-empty）。**教训：模拟器视觉审查优先用 XCTest 附件，simctl screenshot 仅在 boot 后首启动可靠。**
- **已知取舍 / 待办**：①「奶茶」类泛词也进商户栏（用户确认清单⑦字面语义），保存时 `learnMerchantRule` 会把泛词学成商户规则（下次 OCR 商户=「奶茶」也能带出餐饮分类，可接受副作用）；② 中文输入法 marked text 阶段 SwiftUI onChange 不触发（拼音高亮不上屏不解析），真机行为待用户验证 [Needs Device Test]；③ 转账/拆分/备注不解析、「1.2万/2k」式金额未支持（记待办）；④ sim 侧 locale 为英文故截图 chips 日期显示「Dec 7 at 14:03」，中文设备显示中文格式（既有 `formatted` 行为，非本 Stage 引入）。

### 35. 2026-12-07 追加：桌面小组件（Stage 38，用户提供 Budgetine 竞品截图 + 两项用户决策）

#### 35.1 需求与决策
用户提供 Budgetine 竞品桌面小组件截图（「不用开 App，主屏看一眼今天还能花多少」），要求：支持小/中/大三尺寸、组件内容可自定义且入口放设置页、先出两三种格式供选择。经 AskUserQuestion 两项拍板：**① 金额默认明码 + 设置页「隐藏小组件金额」开关（¥•••）；② 大尺寸「月历账本 / 预算仪表盘」双格式都做、设置页可切换**（小/中尺寸 A/B 两格式也全做，共 6 版式）。格式示例图先行（HTML→Chrome 无头截图 7 张，`arena-outputs/mock-2026-12-07-widgets/`，尺寸按真实 pt：158/338/158×345）。Arena 双模型方案存档 `arena-outputs/arena-plan-widget-model{0,1}-*.md`（两模型结论一致：App Group 快照、写入后 reload+零点 Timeline 兜底、URL scheme 深链、隐私遮罩开关）。

#### 35.2 架构（关键取舍）
- **数据通道 = App Group JSON 快照**，不共享 SwiftData 容器（迁移既有库有丢数据风险，且扩展进程直接读库有并发面）。`group.com.liangshu.ledger`（主 App 与扩展 entitlements 同组；**推翻 docs/00 §10.4「App Groups 不需要」旧决策**，本节即变更记录）。`WidgetSnapshotStore`：`widget-snapshot.json` 原子写 + `.completeFileProtectionUntilFirstUserAuthentication`（重启未解锁前小组件仍可读；文件只含聚合数字，无 OCR/备注——隐私铁律不破）；容器目录不存在时先建（模拟器首用路径）。
- **快照形状决定跨零点正确性**：只存聚合（月汇总毛/净、月预算、当月每日金额 map、近 14 日序列、当日明细前 5 条+总数、分类 Top3、净口径开关、周起始日），**「今日已花/今日可花」不落快照**——`WidgetMath` 在渲染时刻结合当前日期查 map 重算，零点 Timeline `.after(nextMidnight)` 重拉即得到新一天数字，App 不必先写快照；月份翻篇（monthKey 不匹配）→ 空态「新月份开始了」+ 每小时重试 policy 等用户打开 App。
- **刷新钩子只挂 4 处**（58 处 `context.save()` 不逐一挂）：退后台/失活（本次会话所有写路径的兜底——小组件刷新时机与用户「离开 App 去看桌面」天然对齐）、回前台+冷启动补账后、快捷指令 `CommitEntryIntent.commit`（后台执行意图可能无 scenePhase 变化，必须直挂）、DEBUG `-demoData` 播种后。
- **今日可花口径与首页同源**：`(月预算 − 月已花) ÷ 剩余天数(含今天)`（`LedgerAggregator.dailySpendAllowanceCents`），月已花跟随「统计按净支出」开关；超支红色「已超」、>90% 橙（与首页预算块一致）；未设预算隐藏「今日可花」显示「今日已花」。
- **深链不绕锁**：`ledger://home|add|transactions`（CFBundleURLTypes 显式 Info.plist 注册，project.yml 从 GENERATE_INFOPLIST_FILE 迁 `info:` 块）→ RootView `.onOpenURL` → NotificationCenter 广播 → MainTabView 切 Tab / 开随手记账 sheet；锁屏遮罩（fullScreenCover）照常覆盖，验证通过前看不到路由结果。
- **视图两端共用**：`Widget/WidgetViews.swift`（纯 SwiftUI+LedgerCore，无 WidgetKit import）同时编进 Ledger 与 LedgerWidget 两 target——设置页「预览」渲染的就是小组件本体（所见即所得）；`CategoryStyle` 色映射因依赖 App 层 TxnDisplay 不能整文件共享，在 WidgetViews 内联同值映射（注释标明需与 DesignTokens 同步）。
- **主题色决策**：小组件用系统语义色 + `containerBackground(systemGray6)`（自动深色），不引入 App 三主题——桌面小组件贴合 HIG，主题同步记待办。

#### 35.3 落地清单
- **LedgerCore**（+15 测试）：`WidgetSnapshot.swift`（WidgetTxnBrief/WidgetCategoryBrief/WidgetDayAmount/WidgetSnapshot/WidgetSnapshotBuilder/WidgetDayKey/WidgetMath/WidgetMoney.compact——月历格 4 位数缩写 `1.2w`）；`WidgetConfig.swift`（WidgetFormat A/B、WidgetConfig、WidgetConfigStore=App Group defaults JSON、WidgetSnapshotStore、WidgetDeepLink）。
- **LedgerWidget target**（project.yml `app-extension` + `com.liangshu.ledger.widget` + NSExtension widgetkit-extension Info.plist）：`LedgerWidgetBundle.swift`（StaticConfiguration，三 family，Timeline 单条目：正常 `.after(零点)` / 翻篇 `.after(+1h)`；图库 `isPreview` 用 `WidgetSnapshot.demo()` 占位）；`WidgetViews.swift` 六版式：小 A 今日可花 / 小 B 预算进度 / 中 A 可花+近7日柱图 / 中 B 可花+当日明细 / 大 A 月历账本（周起始日跟随设置、today 高亮、每日金额 compact）/ 大 B 预算仪表盘（可花大字+14日柱图+分类Top3 彩条）；柱状图 `WidgetDayBars` GeometryReader 自适应容器高（首版固定 100pt 在 44pt 容器溢出压到分类区，已修）；空态两种（无快照/翻篇）。
- **App 侧**：`WidgetSnapshotWriter`（refresh=build+write+`WidgetCenter.reloadAllTimelines()`；buildSnapshot 供预览复用；`optionalBool` 区分 @AppStorage 缺省语义——`UserDefaults.bool` 对缺省键 false ≠ @AppStorage(default true)）；`DeepLink.swift`；`WidgetSettingsView`（预览/格式三 Picker/隐私开关/三步添加指引；改即 persist+reload+触感；DEBUG argv `-resetWidgetConfig`、`-widgetFormatsB` 预置钩子；`-show widgetSettings` 无头截图路由）；SettingsView「外观」后新增「小组件」Section。
- **测试**：LedgerCore `WidgetSnapshotTests` 15 条（月聚合毛/净、每日 map、近14日跨月、明细过滤排序截断、净口径差=关联退款、跨零点重算、翻篇、可花=首页口径、超支负数、无预算、1号昨日=0、compact、配置往返、快照存储降级/往返、dayKey）；AppTests `WidgetSnapshotWriterTests` 4 条（真实库 build 快照断言、无预算无数据、refresh 落盘读回、默认配置）；测试坑：明细只取「今天」——插 day 1 的账在 7 号跑不进 detail（改 today 缺省 + 月初跑测试日期错开）。

#### 35.4 验证
LedgerCore `swift test` **456 全绿**（+15）；`xcodebuild test` LedgerTests **116 通过 / 1 预期跳过 / 0 失败**（+4）+ LedgerUITests **30/30 全绿**（新增设置行不影响既有走查）；模拟器实测：`-demoData` 播种后 App Group 容器出现 `widget-snapshot.json`（17 键、14 日序列、3 条今日明细、Top3 分类）；`LedgerWidget.appex` 正确嵌入 PlugIns；设置页三尺寸×A/B×浅/深截图（`arena-outputs/stage38-widgets/`：light/formatB/dark）与示例图版式一致。**截图假象再遇**（§34 同源）：重装后首启截到整屏白——进程存活非崩溃，sleep 拉长到 10s 即正常；本月历 4 位金额 "2629" 缩写溢出以 minimumScaleFactor 修。

#### 35.5 [Needs Device Test]（真机清单，需用户在场）
1. **签名 spike（P0，唯一风险点）**：Xcode 签名 & Capabilities 确认主 App+Widget 扩展的 App Group 在个人免费团队（ZNHZSDDM3T）下可注册；若真机安装报 App Group 相关错误，反馈现象（模拟器全程无碍）。
2. 长按桌面 → + → 搜「记账」→ 添加小/中/大三尺寸；对照设置页预览。
3. 记一笔（截图/手动/快捷指令）→ 退后台 → 桌面小组件数字已更新；跨零点后（不开 App）小组件翻到新一天。
4. 点小组件 → 进首页（开 Face ID 锁时先验证再进，路由不绕锁）；设置页开「隐藏小组件金额」→ 桌面全部 ¥•••。
5. 深色模式桌面观感；删除全部数据后小组件显示空态。

### 36. 2026-12-07 追加：小组件 v2 版式重设计（Stage 39，用户实测 Stage 38 后五点反馈）

#### 36.1 需求与决策
用户实测后反馈五点（原话存 arena prompt）：①小尺寸不要「今日可花」→要「本周花费」或「本月预算圆环」；②白色背景要跟 App 复古牛皮纸主题；③中尺寸=收支页日历收起态（12月第N周→小字支出/收入→一行日历→底部周几柱状图）；④大尺寸参考小/中数据逻辑；⑤要求以数据排列/分析逻辑说话。先经 Arena 讨论（`arena-outputs/arena-plan-widgets-v2-2026-12-07T08-35-24-024Z.md`——回答是「给编码智能体的阶段化提示词模板」，吸收其 3 秒原则/「每个数字回答所以呢」/未来日期禁止误导为 0/口径可追溯/指标宁缺毋滥），再出 v2 示意图（HTML→Chrome 无头截图，`arena-outputs/mock-2026-12-07-widgets-v2/`）经用户确认：**小 A/B 都保留、大 A/B 都保留、中尺寸保留「↓32% 上周同期」环比**。用户拍板后实施。

#### 36.2 版式（六版式全重写，`Widget/WidgetViews.swift`）
- **小 A「本周花费」**：本周至今（衬线英雄数字）+ 日均（÷本周已过天数）+ 迷你 7 日柱（今天实心、过去半透、未来只有淡基线不画 0）+ 底部 **周环比 ↓/↑N%（对比上周同期=同星期几数，非全周比部分周）**；上周同期为 0 → 环比隐藏（避免 −100% 式误导）。
- **小 B「预算圆环」**：进度环（中心衬线百分比；>90% 橙、超支红）+ 已花/预算/剩余键值列 + 底部「按剩余天数 日均还可花」（=首页口径）/超支红提示/未设预算降级「本月已花」。
- **中 A「本周账周」**：`WidgetMath.weekTitle`（12月第2周，跟随周起始设置）+ 区间文案 + 支出（衬线）·收入（绿，v1 旧快照无收入数据则隐藏）+ 环比 → 7 列「日号/周几/紧凑金额/柱」基线对齐，今天 brand 圆、0 消费日短横线、未来日淡显无柱。
- **中 B「可花+今日明细」**：沿用 v1 结构，仅主题化。
- **大 A「月历账本」**：月头已花（衬线）+收入>0 才显示 + 预算细进度条（未设预算隐藏）→ 带紧凑金额月历（今天圈注）→ 底部 **周柱 1..N 周**（`WidgetMath.monthWeekBars`：当前周全彩+「至今」、未来周淡基线）。
- **大 B「预算仪表盘」**：大环 63% + 已花/剩余（超支红）/日均还可花 + **燃尽预估**「按当前速度月底约 ¥X · 超预算 ¥Y（红▲）/预算内（绿）」（月已花÷已过天数×当月天数，净口径跟随设置）+ 全月日柱 + 分类 Top3。
- **主题**：`WidgetConfig.theme`（App 主题 rawValue）经 App Group 传递（@AppStorage 组件进程读不到）；`WidgetTheme.resolve` 按 colorScheme 切牛皮纸/暗夜棕色板（hex 与 Theme.swift 双份维护、注释标同步）；纸纹 = Canvas 两组固定角度 1px 细线（透明度 0.03 级，无随机性）；衬线金额跟随主题（`usesSerifAmounts` 同语义）；**clean 主题保持 systemGray6 系统观感不变**。同步链路 = `WidgetSnapshotWriter.syncConfigTheme()`（挂每次快照刷新兜底）+ WidgetSettingsView onAppear/persist。
- **深链分版式**：中 A / 大 A → `ledger://transactions`（周/月数据源头），其余 → `ledger://home`。
- **刷新 policy**：下次刷新 = min(明天零点, 下周周起始日零点)（`WidgetMath.nextWeekStart`），周翻篇（周一零点）自动换「第 N 周」；月份翻篇 hourly 重试不变。

#### 36.3 数据扩展（快照 v2，向后兼容）
- `WidgetDayAmount` 增可选 `incomeCents`（v1 JSON 缺键 → synthesized decode 为 nil，视图按「无收入数据」隐藏不误当 0；builder 按日聚合收入，不计入统计的不进）。
- `WidgetConfig` 增 `theme: String`（自定义 `init(from:)` decodeIfPresent，旧配置缺键 → "clean"）。
- `WidgetMath` 新增纯函数：`weekInterval/weekTitle/weekRangeText/weekExpenseCents/weekIncomeCents/weekDailyAverageCents/weekOverWeekPercent/lastWeekSamePeriodCents/monthBurnForecast/monthWeekBars/nextWeekStart`；`WidgetDayKey.date(from:)` 从视图层收编进 LedgerCore。

#### 36.4 验证
- LedgerCore **467 全绿**（+11：周区间/标题/区间文案/双周起始口径/同期窗口/环比 nil 兜底/v1 快照收入兼容/燃尽/月周柱/nextWeekStart/配置兼容解码）。
- LedgerTests **116（1 跳）+ LedgerUITests 30/30** 全绿；最终代码状态复跑 LedgerTests 通过。
- 设置页预览截图（`arena-outputs/stage39-widgets-v2/`：parchment light A / dark A / light B）：牛皮纸浅深双模式、衬线金额、纸纹、今天圈注、未来淡显、周柱「至今」、燃尽红字全部成立（截图审查修正两处：小 B 键值列截断→缩环加缩放、中 B 明细金额换行→单行缩放）。
- DEBUG 截图钩子新增 `-widgetTheme parchment|nightBrown`（直写组件配置，不污染 App 主题存储）；`WidgetPreviewFrame` 大尺寸误值 158×345 修正为真实 338×324。

#### 36.5 追加修复：真机小尺寸被挤碎（用户实测反馈截图）
- **根因 = 双重内缩**：iOS 17 `containerBackground` 自带系统 content margins，叠加上一节视图里的 `.padding(14)`——设置页预览没有系统边距所以「看着正常」，真机桌面小尺寸实际内容宽度只剩 ~100pt，小 B 键值列被压成竖排单字。
- **修复 [Official]**：`.contentMarginsDisabled()`（iOS 17+ WidgetConfiguration 修饰符，查证 Apple 文档后使用）禁用系统默认边距，让视图 `.padding(14)` 成为**唯一边距源**——设置页预览与桌面 1:1。全尺寸受益（中/大也多出 ~10pt 内容宽）。
- 小 B 同步抗窄化：环 60→50（百分比字号 13→12）、底部行删「按剩余天数」前缀（口径移设置页 footer）、值缩放下限 0.7→0.6/0.5。
- **验证教训（Stage 32 同源再确认）**：改码后模拟器仍显示旧行为——DerivedData 增量构建把旧 WidgetViews.o 链进新二进制（`grep -a` 查二进制含已删除字符串证实），`rm -rf DerivedData/Ledger-*` 全量重建后才生效。**以后「源码已改、构建成功、行为仍旧」一律先查二进制字符串再怀疑人生。**
- 截图 `arena-outputs/stage39-widgets-v2/`（*-marginfix.png）。

#### 36.6 追加：小尺寸第三版式 C「区间收支」（用户提出）
- 需求：小尺寸再加一个样式 = 收支页自定义区间的数据——已花/预算/剩余 → **支出/收入/结余**，日均行与圆环保留；圆环要支持支出比收入多（>100%）。
- **数据**：快照新增可选 `WidgetSnapshot.range: WidgetRangeBrief?`（title「12月1日 - 12月7日」写入时格式化 / expenseCents 口径跟随 netExpenseMode 同统计页 headline / incomeCents 同收入列含退款行 / dayCount 含首尾=日均分母）；builder 增 `customRangeStart/End` 参数（`LedgerAggregator.dayRange` 同语义，首尾可交换）；`WidgetSnapshotWriter` 读 Stage 35 的 `statsCustomStartAt/EndAt`（键缺失 → nil → 组件显示引导态）。可选字段向后兼容 v1 快照；`currentVersion` 1→2。
- **版式**：`WidgetFormat` 增 `.c`（仅小尺寸有实义，中/大选 C 回退各自 B）；`WidgetSmallRangeView` = 区间标题+N天 → 环+支出/收入(+符号)/结余(负红) → 日均支出（区间支出÷天数，同统计页「日均」）；深链小 C → `ledger://transactions`。圆环 `WidgetProgressRing` 增 `style` 参数：`.spendRatio` 规则 = 支出≥收入（含零收入却有支出）转红，弧 clamp 一圈、百分比显示真实值（如 113%），accessibility「区间支出已达收入的 N%」。
- **WidgetMath** 新增：`rangeSpendRatio/rangeSpendPercent/rangeBalanceCents/rangeDailyAverageCents`。
- **「日均可花」行（用户追加）**：结余 ÷ 区间剩余天数（含今天，与首页「日均还可花」同约定；区间已结束/结余 ≤ 0 时隐藏）。为此 `WidgetRangeBrief` 增可选 `endKey`（用户选中结束日，渲染期按今天翻篇算剩余天数；缺键 → nil 隐藏）+ `WidgetMath.rangeDailyAllowanceCents`。
- **测试** +7（区间聚合/标题/日均、净口径+首尾交换、>100% 比例与负结余、未设区间与零收入兜底、v1 JSON 无 range 键解码兼容、日均可花含翻篇/已结束/零结余/缺 endKey 四态）；LedgerCore **473 全绿** + LedgerTests 116（1 跳）复跑全绿。
- **截图** `arena-outputs/stage39-widgets-v2/settings-parchment-light-C-{normal,over,allowance}.png`：正常态（17 天窗口覆盖工资：34% 环、收入 +¥12,150 绿、结余 +¥8,017.80）；超支态（13 天零收入窗口：满环红 100%、结余 −¥3,993.20 红）；日均可花态（区间延到 12/15：日均支出 ¥165.28 + **日均可花 ¥890.86 = 结余 8,017.80 ÷ 剩余 9 天**）。DEBUG 钩子 `-widgetSmallC` / `-widgetRangeDays <n>` / `-widgetRangeAhead <n>`（结束日延后 n 天，构造有剩余天数素材；真机真实链路=收支页设置区间 → 退后台刷新快照）。

#### 36.7 遗留
- 真机项沿用 §35.5（App Group 免费签名、真实添加、跨零点/周一翻篇、深链不绕锁）；新增：真机验证周一零点周翻篇（模拟器无法等 7 天）+ 真机桌面核对小尺寸（模拟器预览现已与桌面 1:1）。
- 中 A 的收入行依赖快照 v2 的 `incomeCents`——用户升级 App 后第一次写快照即有（App+组件同包分发，无版本裂痕）。

### 37. 2026-12-08 追加：快速文字自动识别分类（Stage 40，用户实报）

- **需求**：手动记一笔顶部快速文字输入「辣子鸡拌面 23」「昨天霸王茶姬 24」不识别分类；期望先自动识别、错了手改，并学习现有花费明细的分类习惯（明显的菜品/主食字眼=餐饮）。
- **现状核实**：Stage 37 的 `QuickTextParser` 已有分类推断链（学习规则闭包 > 分类名直说 > `CategoryRecommender` 关键词，`QuickTextParser.swift` 第 5 步），App 层也已传入 `learnedLookup` 与分类集合——「霸王茶姬」等词表内品牌词本来就命中；真实缺口 = ①词表没有泛化菜品/主食词（「辣子鸡拌面」零命中→分类栏不动）；②历史学习只有**精确商户键**（MerchantRule），「辣子鸡拌面」这类自由文本连不上历史里的「老王辣子鸡拌面大王」。
- **落地**：
  1. `CategoryRecommender`：餐饮段补高频菜品/主食词 28 个（拌面/拉面/炒面/盖浇饭/炒饭/麻辣烫/黄焖鸡/螺蛳粉/饺子/包子/馄饨/寿司/日料/牛排/快餐/食堂/便当/轻食/沙拉 等）；购物段补 `奶粉/面粉→购物` 挡误伤；新增 `expenseSuffixRules` 泛化后缀兜底（`hasSuffix` 面/饭/粉/粥/菜/餐 → 餐饮）——只扫 merchant、只支出、主表全未命中才轮到；「面膜/面料」不以「面」结尾天然不误伤，「机票/门票」主表先行不受影响。OCR 确认页共用此引擎自动受益。
  2. LedgerCore 新增 `HistoryCategoryLearner.swift`：历史明细模糊学习。`Candidate(merchant,note,category,date)` 值类型入参（包不依赖 SwiftData）；打分 = 精确商户键 3 / 商户互含（双方键≥2 字，双向 contains）2 / 备注包含 query 1；采纳门槛 ≥2（单条备注命中不足以推荐）；候选限定 90 天窗（与 MerchantLearning 同窗）；平分取最近一次使用。
  3. `LedgerStore.historyCategoryHint(for:context:)`：最近 200 条支出（按日期倒序）→ 候选 → 评分；`ManualEntryView` 的 `learnedLookup` 闭包改为 `learnedCategory ?? historyCategoryHint`（精确规则优先级不变）。
  4. UI：分类区上方提示行「已自动识别分类「餐饮」，不对就点下面的格子改」（caption2 + secondaryText，确认页「已按历史推荐」同款层级；identifier `manual.category.hint`）。仅在快速文字实际套用分类时出现；点格子（`onSelect`）= 手改，提示消失 + `fieldOverrides.insert(.category)` 后续文字不再覆盖；清空输入框重置。
- **测试**：LedgerCore +11（CategoryRecommender 泛化词/后缀兜底不误伤 2 条、HistoryCategoryLearner 8 条：精确/互含双向/备注双条才够/90 天窗/单字拒绝/平分取最近/分数优先/空类目、QuickTextParser 用户原话 2 句 1 条）；App 层新增 `AppTests/HistoryHintTests.swift` +4（精确/互含/收入不参与/单字与无匹配）。
- **验证**：LedgerCore `swift test` **484 全绿**（473→484）；LedgerTests 全绿（含新 4 条）；新增 UITest `testQuickTextAutoCategoryDishWords`（识别→餐饮自动选中→提示行在→点交通→选中+提示消失）通过；全量 UI 唯一失败 `testContributionFlow` 为负载下时序抖动（单跑通过；愿望模块，与本次改动无交集）。
- **Arena 缺席说明**：按用户指示尝试咨询 arena.ai，3 次（open + 2 次 reload/backoff）均被 Cloudflare **IP 级硬封锁**（"Sorry, you have been blocked"，无验证组件可交互，非登录/验证码可由用户代解的形态）；按技能既定回退规则由 Agent 自行设计实施。方案先出预期示例图（HTML+无头 Chrome，`arena-outputs/mock-2026-12-08-quicktext-category/`）再实施。
- **截图**：`arena-outputs/stage40-quick-category/`（qt4 识别态 light/dark：提示行+状态行「已识别 ¥23.00 · 餐饮 · 辣子鸡拌面」+餐饮蓝圈；qt5 手改态 dark：交通选中、提示消失）。UI 测试快照经 XCUITest 附件导出（simctl 直截同 boot 多次启动会白屏，§34 教训沿用）。
- **Arena 复审（2026-12-08 下午，用户告知站点恢复后补做）**：站点恢复访问（此前上午 3 次 Cloudflare IP 级硬封锁为间歇性）。按 Stage 33 经验直发评审问题（非实施方案模板），提取回答 9994 字符存档 `arena-outputs/arena-review-stage40-quick-category-*.md`。**采纳 3 项并实施**：①互含片段分级——双向 contains 的重叠片段 ≥3 字=明确互含（2 分，单条采纳），片段仅 2 字降级为弱信号（1 分，需第二条佐证），防「美团」连上「美团买菜」短前缀误判；「星巴克↔星巴克臻选店」（片段 3）仍单条采纳；+1 测试，LedgerCore **485 全绿**。②快速文字解析 200ms 防抖——`handleQuickTextChange` 改为 Task 取消语义（新输入取消旧任务+执行时二次校验文本未变），**清空输入框仍立即重置**（不防抖），onDisappear 取消挂起任务；主线程执行（SwiftData context 绑定主线程）。③OCR 确认页 `applyLearning` 接 `historyCategoryHint`——精确商户规则未命中时历史模糊学习也参与确认页推荐（仅推荐可改；与关键词推荐一致时不显示提示行，行为与手动页同规则），确认页路由实测正常（`-show confirmation -state high`：瑞幸咖啡→餐饮）。**核实后不采纳**：P0-1 大批保护词（其列举的「菜油/机票/餐券/挂号费」等按 hasSuffix 语义根本不会命中六后缀，真正命中的歧义词仅腌菜/泡菜类且可接受；Arena 自己也承认「简单规则比黑名单可靠」）；P0-3 错误学习反哺（核实现有代码：`save()` 本就只学用户最终确认的分类，`learnMerchantRule` 换类重置 hitCount 即覆盖语义，已成立）；P1-2 纠正覆盖（同上已存在）；P1-3 规则元数据/P1-5 置信度结构化/P2-3 撤销恢复（为未来调优铺路，当前无消费场景，按「不加新功能」记待办）；P2-1 文案（Arena 认可现文案足够好，来源区分依赖 P1-5 结构化故一并缓）。**验证**：LedgerCore 485/0 + LedgerTests 120（1 跳）/0 + 两条快速文字 UI 测试通过（防抖不影响 argv 预填与覆盖语义）；确认页截图 `confirmation-fuzzy-learn.png`。

### 38. 2026-12-10 追加：账单对账补漏 · 覆盖核对（Stage 41，2.0 第一件，docs/05 §2）

- **需求**（docs/05-V2-Direction-Plan.md 定稿，2.0 四件之首）：官方账单是比对基准，导入预览升级为「覆盖核对」——已覆盖 X / 疑似缺失 Y / 方向二一行汇总（账本另有 N 笔不在账单内）；缺失候选逐笔确认补录，漏掉的免密扣款、忘记截图的消费找回来。**示例图先行**：`arena-outputs/mock-2026-12-10-coverage-check/`（老板未及答复，按图实施并注明；「历史账单从设置页重新核对」入口拍板项同样未获答复，按推荐**本期不做**——重新选同一文件复跑即可，幂等；AskUserQuestion 两次均无答复，非确认）。
- **LedgerCore 新增 `CoverageCheck.swift`**（纯函数；输入=账单行数组+账本快照值类型，输出=覆盖/缺失/汇总三元）：
  1. 覆盖判定两层任一命中：①行内容哈希精确相等（强指纹，字符串比对）；②平台|金额(分)|商户key 相等 **且时间差 ≤5 分钟**（`defaultTimeTolerance=300s` 可注入）——既有「精确分钟弱指纹」的严格超集，**容忍跨零点**（23:58 扣款 vs 次日 00:02 记录）。手动账（无指纹列）由调用方现场补算字段（merchantKey 缺失用 `Dedupe.merchantKey(merchant)` 现算），与本层同一口径无特判（既有「现场指纹」语义的推广）。
  2. 一条账目只被一行消费（先到先得）；**文件内重复行**（内容哈希与更早行相同）直接归覆盖组不进候选——否则「补录 N 笔」虚高（commit 反正会拦，且候选数应等-commit 数）。
  3. 方向二 `ledgerOnlyCount` = 账期（账单行日期 min/max）内该平台、type=expense、非 excludeFromStats、未被匹配的账目笔数。**绝不逐笔打扰、不下钻、不删改**（用户拍板：单向补漏 + 一行汇总）。
  4. 幂等：补录后复跑，新账目（带哈希/字段）自然命中覆盖，缺失数相应减少（UITest 全链断言「疑似缺失 4 → 补录 → 复跑疑似缺失 0 + 按钮禁用」）。
  5. **覆盖窗可比导入去重宽**（关键推理）：覆盖行不进补录提交集 → 窗口放宽不会重复落账；反之候选必不命中精确分钟 → commit 复查不误拦。两层各司其职，互不污染。
- **App 层**：
  1. `ImportService.reconcileFlagsAndCoverage(rows:container:dismissedSourceIndices:)`：一次取全量账本快照，同时产出既有强/弱标记（徽标口径不变）+ 覆盖核对三元；`recomputeFlags` 变薄包装保留兼容（旧测试零改动）。
  2. `ImportView` 预览升级为「覆盖核对」结果区：摘要行（已覆盖 X · 疑似缺失 Y[土黄 accentOchre] · 跳过 M）→ 缺失候选列表（复用预览行样式：点按 ImportEditRowSheet 可改金额/商户/分类/日期、左滑删除）→ **已覆盖折叠组**（DisclosureGroup 默认收起——月账单数百行时候选不被淹没，这是本 stage 的核心 UX 价值）→ 跳过行组不变；底部按钮改「**补录 N 笔**」（N=候选数，safeAreaInset 常驻底栏不变），**只提交候选行**；完成态「已补录 X 笔」+ 补录后复算的方向二汇总行（`resultLedgerOnly`）。
  3. **对账会话内记忆**：删除行记录 sourceIndex，复跑同账单这些行不再进候选（换文件/换来源清空；解析重建 workingRows 时同步过滤）。
  4. 部分退款净额匹配：解析层已改写净额 → 净额对净额；截图链路按原额记的账对不上 → 保守列候选由用户确认（宁可多问不漏记；模糊层记 §5 待办 P2）。
- **测试**：LedgerCore +17（`CoverageCheckTests`：精确哈希/弱指纹同分钟与跨桶/现场指纹/商户key归一桥接/退款净额双向/跨零点窗内外/字段不等三向/候选+会话记忆/一账目一行消费/方向二五向过滤/空账单/空账本/文件内重复×2（折叠+双账目先匹配）/最近时间候选确定性/收支方向键/幂等复跑）；App 层新增 `AppTests/ImportCoverageTests.swift` 3 条（服务级全链：核对→只提交候选→复跑缺失清零；方向二口径六向过滤含 excludeFromStats；会话记忆排除）。
- **验证**：LedgerCore `swift test` **502 全绿**（485→502）；全量 `xcodebuild test` **154 通过 / 0 失败 / 1 预期跳过**（LedgerTests+LedgerUITests，含导入 4 条既有用例适配后全绿 + 新增 `testBillImportCoverageBackfillAndRerun`）；arena 复审采纳项落地后导入相关 AppTests/UITests 复跑全绿。
- **坑（真实崩溃）**：行删除后 `workingRows` 缩短，旧 coverage 快照的行位（如 5）在重算返回前的毫秒窗口指向已消失的下标 → `ForEach` 内 `workingRows[5]` **越界崩溃**（XCUITest 报 "crashed in closure in previewSection"；第一现场是删除后计数断言超时，重跑带 resultBundle 才定位）。修复：派生分组 `candidateIndices/coveredIndices` 必须按当前 `workingRows.indices` 过滤。防串台守卫沿用 `rows.count == workingRows.count`。
- **顺手修的视觉铁律违规**：预览行金额继承 Button 全局 brand tint 全蓝 → 显式着色：收入 `+` palette.income 绿、支出/转账 `−` primaryText（Stage 29 遗留，截图审查发现）。
- **文案变更**：确认按钮「导入 N 笔」→「补录 N 笔」、完成「已导入 X 笔」→「已补录 X 笔」；旧 UITest 断言同步更新（「跳过重复 1 笔」断言改为已覆盖组断言——文件内重复行不再进 commit，由核对层拦截）。
- **Arena 复审（2026-12-10）**：首轮 3 次均被 Cloudflare IP 级硬封锁（prompt 存档 `arena-outputs/prompt-stage41-coverage-check-review-2026-12-10.md`），按回退规则先做了 Agent 自评审（`arena-outputs/agent-self-review-stage41-coverage-check-2026-12-10.md`）；**用户告知站点恢复后补发成功**——build_prompt 包装又把首轮回答带偏成「给 Codex 写提示词」（12-09 讨论轮同款坑），同一会话**追问直答**后拿到正式评审（13.7k 字符，`arena-outputs/arena-review-stage41-coverage-check-2026-12-10T02-23-46-211Z.md`，含「有条件通过 + 放行条件」与逐问回答两段）。**逐条核实裁决**：
  - **采纳①文件内重复行先匹配后折叠**（真问题）：原实现无条件折叠第二行 → 「账本真记了两笔同额交易」时第二笔账目没被消费、被错算进方向二 N。改为先尝试匹配、确无可匹配账目才折叠（有账目则一对一命中；无账目时 commit 必拦该行，仍归覆盖组不进候选——arena 建议「应成为候选」与 commit 语义冲突，**不采纳**，否则「补录 N 笔」虚高）。
  - **采纳②同窗多账目取时间差最小**（平局取小 id）：匹配结果不再依赖账目数组顺序，稳定可复现。
  - **采纳③匹配依据透出**：Report 增加 `coveredMatchKinds`（contentHash/fieldWindow/intraFileDuplicate）；App 层窗口命中且无强/弱徽标的覆盖行加「时间近似·将跳过」土黄轻量徽标（与「已存在」置信度区分；不加第三徽标体系，只标行内）。
  - **采纳④收支方向进匹配键**：BillLine 增加 typeDomain（expense/ignored→.expense），收入行不覆盖支出账目、转账只对转账。
  - **采纳⑤方向二文案补口径**：「另有 N 笔**该平台支出**不在本账单内…」（不含转账/收入/不计收支）。
  - **不采纳**：退款净额模糊层（双模型一致：金额差不构成退款证据，候选+用户确认才是安全行为；已有可靠关联键才做，记 §5 待办）； dismissed 换 (contentHash,occurrence) 复合身份（会话级记忆 + sourceIndex 同文件确定性解析已够，跨版本行号漂移不适用）；空账单状态机（解析层已有空态与错误文案分支）；TOCTOU/连点（commit 自带事务内复查 + stage 已禁按钮）；报告 matches 全量映射（kinds 已覆盖 UI 所需）。
  - 新增单测 3 条（文件内重复×双账目、最近时间候选确定性、收支方向键）；导入相关 AppTests/UITests 复跑全绿。
- **截图**：`arena-outputs/stage41-coverage-check/{light,dark}/`（核对首跑「已覆盖 1 · 疑似缺失 4[土黄]」/ 补录完成「已补录 4 笔」/ 复跑清零「疑似缺失 0 + 补录 0 禁用」各 Light+Dark，XCUITest 附件导出）。
- **真机项 [Needs Device Test]**：真实微信+支付宝月账单各一份走通全链（金额首选命中、商户合理、缺失数与肉眼比对一致；真实账单不进仓库，`Fixtures/private/`）。

## 2. 与 PRD 的偏差记录

1. **记一笔入口**：PRD 写"中央 + 按钮"；实现为各页 toolbar +（confirmationDialog 二选一）+ 首页"截图记账"大按钮。理由：iOS 26 Liquid Glass 下自定义中央按钮与系统材质冲突，toolbar/hero 按钮更原生。Mac 审查时若想要中央按钮再评估。
2. **部署目标** iOS 18.0，`SWIFT_VERSION=5.0`（Swift 5 语言模式，避开 Swift 6 严格并发的批量改造；LedgerCore 同为 Swift 5 模式）。
3. **Vision 用 VNRecognizeTextRequest**（iOS 14+ 老牌 API），而非 iOS 18 新 Swift API——API 面完全确定、零猜测；行为差异可忽略。
4. **amountConfidence 权重**：实现为 `0.45×vision + 0.45×min(1, score/80) + 0.10×statusBonus`（`PaymentParser.confidence`），与 discovery §6.10 的 `0.5/0.3/0.2` 不同——评分饱和常数 80 与权重是配套调参，58 个单测（含 §51 组合用例与置信门控阈值）按实现验证通过。门控阈值 0.70/0.95 不变。
5. **首启页**：已含快捷指令指引入口（PRD §6 首启行）；「记一笔」为 toolbar + confirmationDialog（同偏差 1）。

## 3. Windows 工具链（已就绪，供后续会话复用）

- Swift 6.4.0 官方工具链：`D:\Swift\Toolchain`（安装器 `D:\Swift\swift-6.4.0-RELEASE-windows10.exe`）
- MSVC 14.44 + Windows SDK 10.0.22621：`D:\VS2022BuildTools`（SDK 在系统共享目录 `C:\Program Files (x86)\Windows Kits\10`）
- 关键点（排障记录）：
  - Swift 6.4 起为分层布局，**必须 `SDKROOT=D:\Swift\Toolchain\Platforms\6.4.0\Windows.platform\Developer\SDKs\Windows.sdk`**（安装器写入用户环境变量）。
  - **LLVM 工具对中文路径的响应文件处理会失败**：构建一律走 ASCII 联接 `D:\LedgerPkg`（`scripts\test-ledgercore.cmd` 已自动创建并使用）。
  - 运行测试：`cmd //c "scripts\test-ledgercore.cmd"`（脚本自动装配 SDKROOT/PATH/INCLUDE/LIB）。

## 4. Mac 验证清单（下次 Mac 会话按序执行）

```bash
# 0) 生成工程
cd <repo> && xcodegen generate
# 1) 单元测试（App 层 smoke + SwiftData 容器）
xcodebuild test -scheme Ledger -destination 'platform=iOS Simulator,name=iPhone 16'
# 2) 真机/模拟器逐屏截图审查（Light × Dark × Dynamic Type 两档）
#    首页 / 流水 / 统计 / 预算 / 设置 / 手动记账 / 确认页 / 空态 / 锁定遮罩
# 3) Vision 真实截图冒烟：微信、支付宝各 3 张真实支付成功页（开发者设备本地，勿入库）
#    验收：金额首选命中、商户、状态、置信档位
# 4) 操作数实测：截图→确认 ≤5 步、≤12 秒（北极星 1）
# 5) 真机项 [Needs Device Test]：
#    - Face ID 锁 + App Switcher 隐私遮罩
#    - Data Protection 生效（重启后首解锁前 DB 不可读）
#    - 快捷指令：共享表单图片 → 记一笔 Intent → 确认页；「截屏时」自动化 + 文本预筛
#    - OCR 耗时 ≤2s（近 3 年 iPhone）
# 6) 修完所有审查问题后：重跑 xcodebuild test 全绿
```

## 5. 已知待办（P1/P2，见 PRD §7）

- 商户学习 currently 在确认保存时写入；`hitCount` 衰减（90 天）未实现（P1）
- 分类预算（Budget.categoryName 预留，UI 未开放）
- JSON 备份、Flow C 自动化预筛快捷指令模板分享、Action Button 入口（P2）
- 月预算逐月需重设（Budget 按 monthKey 存，不自动滚动到下月，P2 增强）
- 全自动免确认落账（用户 2026-09-20 提出：理想为"支付时自动截屏→落账→删图，零操作"。经查证 iOS 做不到：① 无面容识别/支付成功触发器，微信/支付宝不经过 Apple Pay，连 Wallet「Transaction」触发器也不适用；② 快捷指令「删除照片」动作每次必弹系统确认，无法跳过。已把最接近的方案写进设置页快捷指令指引：推荐「轻点背面/动作按钮 + 拍屏快照 → 记一笔」（截图不进相册、无需删除）；备选「截屏时自动化 + 文本预筛 + 记一笔 + 删除照片」。若用户仍想去掉最后一步确认点击，可做"高置信直接落账"开关——P2，涉及诚实解析原则，需用户明确同意）
- 覆盖核对候选「退款净额模糊层」（Stage 41 自评审产出，P2）：截图链路按原额记账（74.99）、账单部分退款行按净额（74.41）→ 现状保守列候选由用户确认（行为正确，只是候选偏多）；可加 `BillLine.refundCents` 让 `CoverageCheck` 增加「原额 = 净额 + 退款额」匹配分支减少这类候选。
- 安全可花旁路推断误伤观察（Stage 44 自审产出，P2 观察项）：`SafeToSpend.isPayrollCategory` 用 contains「工资」/「薪」，含「薪」的自定义收入分类理论上会误入主线；实际影响面小（内置收入分类仅「工资」命中、误判可逐笔手动关且记忆），收紧为精确匹配会让「薪资/薪酬/年薪」类自定义分类退化为旁路，维持现状；有用户反馈再收紧。
- 安全可花明细页「跨周期退款独立行」（Stage 44 自审产出，P2）：上周期支出在本周期退款 → 本周期已花净额为负（可花相应变高，语义正确、单测锚定）；「周期已花」行 signed 投影显示 +¥X 可读性一般。单独成行需按原支出归属周期分桶，低频场景暂不做。

### 41. 2026-12-11 追加：安全可花（Stage 44，2.0 第四件收尾，docs/05 §5）

- **需求**（docs/05 §5 定稿）：记账用户最高频自问「今天这杯 30 元的奶茶能不能买」——按发薪周期给透明、可解释的答案。示例图先行 `arena-outputs/mock-2026-12-10-safe-to-spend/`（7 帧：首页卡两态/明细展开/发薪日设置/记账收入开关/预算页区块/透支边界），老板确认「按此实施」。
- **LedgerCore 新增 `SafeToSpend.swift`**（纯函数）：
  1. **周期计算**：`paydayDate(inMonthOf:)` 月份锚点从每月 1 号推算钳制日期（**1/31 加月不漂移**：对钳制后的日期加月份会得 2/28+1月=3/28，必须回到月首再钳）；`cycle(payDay:now:)` = 最近发薪日（含当天）→ 下次发薪日 0 点（半开区间）；payDay 越界返回 nil（App 层视为未设置隐藏功能）。
  2. **主公式** `summary(entries:bills:recordedKeys:payDay:now:)`：可花 = 主线收入 − 周期已花（含大额，净关联退款） − 未来固定预留；可为负不 clamp（透支红色直说）。大额（excludeFromBudget）单独成桶让用户看到挤占；excludeFromStats/转账整体排除；**未来日期收支不预扣**（收入未到账、支出未发生；预留不受此限——预留本来就是未来）。
  3. **关联退款分桶**：原支出是大额 → 抵大额桶，否则抵日常桶，找不到原单抵日常（同 Stage 43 联动口径）；关联退款不进收入侧；未关联退款按普通收入参与推断。
  4. **旁路推断**：收入三态（safeToSpendMark：nil=推断/true=手动计入/false=手动旁路，手动永远优先）；推断 = `isPayrollCategory`（contains「工资」或「薪」，覆盖薪资/薪酬/年薪）；Summary.incomes 带 per-entry included+inferred 供明细页逐笔开关投影。
  5. **预留**：active 模板 occurrences 落在 [max(周期起点, max(startDate,effectiveFrom)), 周期末日] 且不在 recordedKeys（App 层合并已落账 recurringBillUUID+dayKey 与 skippedKeys）、≤endDate；weekly 一周期多次落点逐次累加；生效窗守卫（effectiveFrom 未到/endDate 已过不预留）。
- **App 层**：
  1. `Transaction.includeInSafeToSpend: Bool?` 可选新列轻量迁移安全；**三态语义 false 不归一化成 nil**（「未手动标记」与「显式旁路」必须可区分——与 excludeFromStats 两态惯例不同，注释已写明）；`LedgerEntry` 尾部追加 `safeToSpendMark`（防 named-arg 全序坑）。
  2. **BackupStore v12→v13**：TxnDTO 增键；update 分支 `formatVersion >= 13` 门卫（旧备份不抹本机标记，同 v12/v10 惯例）；insert 直传；3 处旧版本字面断言改用 `BackupStore.formatVersion` 常量（终结每轮升版改字面量的循环）。
  3. **UI**（`App/Features/SafeToSpend/SafeToSpendViews.swift` 单文件）：`SafeToSpendSummaryView`（内容件：数字+周期区间+剩余天数+公式摘要一行+旁路橙行，首页包 themeCard、预算页包 themeListRow——两个入口视觉各归其位而数字同源）；首页预算卡下安全可花卡（整卡进明细页）；未设置发薪日 → 一行虚线引导 `SafeToSpendGuideRow` → `PaydayPickerSheet`（wheel 1–31+未设置）；`SafeToSpendDetailView`（「为什么是这个数」逐项 + 进账明细逐笔 Toggle 计入可花（拨动即落手动标记并即时刷新汇总）+ 透支红卡 + 零收入引导 + 公式透明 footer）；预算页顶部同口径区块（仅当月）；设置→记账→「发薪日」menu Picker（footer 说明钳制）；记账页收入「计入可花」开关（初值=分类推断，拨动落手动标记；再记一笔重置）；账目详情页同款开关卡（**关联退款不显示**——走已花净额抵扣无从开关）。
  4. DemoData：发薪日 10 播种在账目守卫**之前**（老演示库升级账目段早退也生效；`-payday` argv 显式覆盖让位）；工资锚定本/上周期发薪日、奖金（旁路演示）落周期内、周期内大额机票——**日期一律钳到 ≤ now**（当天早于锚点时刻运行也保证「已到账/已发生」语义）。
  5. DEBUG 钩子：`-show safeToSpend`（明细页无头截图）、`-payday 0..31`（首页引导/卡片两态强制）、`-entryType income`（手动记账收入态截图）。
- **测试**：LedgerCore **561 全绿（+29 SafeToSpendTests）**：月初月末/31 钳制小月与 2 月/1 号发薪=自然月/当天=发薪日/周期跨月/payDay 越界/钳制锚点不漂移/分类推断全集/主公式/旁路默认/手动三态覆盖/大额单列/关联退款分桶/未关联退款/未来不预扣/周期外/转账与不计入/预留已落账与 skipped/weekly 多次/生效窗守卫/零收入/透支负数/空集/退款>支出净额为负/排序确定性。LedgerTests **148 全绿（+6 SafeToSpendStoreTests）**：三态持久化与投影/**false 不归一化**/推断端到端/v13 往返/v12 恢复不抹本机标记（**双向**：手动旁路 false 与手动计入 true 都保）/v12 入空库=推断态。UITest 36 条全过（+2：`testSafeToSpendCardDetailAndBypassToggle` 首页卡→明细→旁路奖金开关→汇总联动→拨回；`testSafeToSpendGuideRowWhenPaydayUnset` 引导行→选择 sheet）。
- **实测坑（本轮沉淀）**：
  1. **SwiftUI Toggle 对 XCUITest 的 a11y activate 点按无响应**（tap 合成成功但 value 不变、binding set 不触发）——必须 `element.coordinate(withNormalizedOffset:).tap()` 坐标点按（真实触点）才生效；首例即 TestGpt 式「值断言拆分歧义」：先断开关视觉值再断文案，一次定位。
  2. **themeCard 只画底色不提供内边距，且画在 NavigationLink 外层时不渲染**（首页卡无底色贴边）——首页 heroCard 既有模式 = padding + themeCard 都放 label 内容上，照抄即修。
  3. **fresh install 首启 simctl 截图白/黑屏**（渲染服务竞态，同 Stage 37 坑加强版）：截图脚本先丢一张再拍真图 + 预热空跑一次；切暗色后首帧更慢，等待需加长。
  4. **UITest 负载假败再现（同 Stage 43 先例）**：全量轮 2 条旧用例挂（设置页入口查找、下滑唤出搜索框），单跑复验均过；顺带把 FAB 展开「3 秒自动收回」竞态（Stage 12 已知）三处 + 搜索框下滑各加重试保护。
  5. moodBackupTests 等旧版本字面断言每轮升版都要手改 → 本轮起统一改 `BackupStore.formatVersion` 常量。
- **截图审查**（`arena-outputs/stage44-safe-to-spend/{light,dark}/` 各 6 张）：首页卡/引导行/明细展开/预算页区块/设置/记账收入开关 × Light/Dark；金额守恒实测：明细页 12,000 − 3,716.40（4 笔含大额 3,600） − 2,621（房租 2,600 + iCloud 21） = 5,637.10 与首页卡完全一致；预算页顶部同口径区块与「另有 3 笔大额未计入预算」（自然月口径）并存各标注——预算按月、可花按周期，两个问题一屏各自回答。
- **arena 复审**：2026-12-11 发起（prompt 存档 `prompt-stage44-safe-to-spend-review-r1-2026-12-10.md` 可补发），浏览器 3 次尝试均败于间歇封锁（页面壳加载、App 未水合，同 Stage 40 形态），按既定回退规则 **Agent 自审**（存档 `agent-self-review-stage44-safe-to-spend-2026-12-11.md`）：逐问核 6 项（周期边界时钟/预留交接竞态守恒/旁路误伤面/三态备份合并/跨周期退款/真实使用风险）——**无需改码**；产出待办观察 2 项（见 §5）。
- **2.0 四件（Stage 41–44）至此全部交付。**

### 40. 2026-12-10 追加：大额支出不进预算（Stage 43，2.0 第三件，docs/05 §4）

- **需求**（docs/05 §4 定稿）：装修花了 3 万，当月预算爆掉 500%，满屏红色，用户从此不再打开预算。新增账目级布尔标记「不计入预算」（excludeFromBudget），**独立于既有「不计入统计」**——大额**要进统计**（花在哪如实反映），只是不参与预算考核；标记可随时加/撤，撤回立即恢复参与预算口径。优先级 **excludeFromStats ⊃ excludeFromBudget**（「不计入统计」的账目两者皆不计入，且不再重复计入大额提示）。
- **LedgerCore（Aggregation.swift）**：
  1. `LedgerEntry.excludeFromBudget: Bool`（默认 false，既有构造零改动）。
  2. 新 `BudgetSpending` 结构 + `LedgerAggregator.budgetSpending(of:year:month:calendar:)`：预算考核口径的月度支出聚合 = 毛已花 / 关联退款 / 净已花 / 分类预算口径 `byCategory`（同构 monthSummary 排序与 share）/ 大额提示 `excludedCount`+`excludedCents`（只计 `expense && excludeFromBudget && !excludeFromStats`）。支出/退款/分类逻辑与 monthSummary **同构**——无标记时数值与 monthSummary 对应字段完全一致（单测锚定，老用户数字不跳变）。
  3. **关联退款联动**：原支出被标记大额 → 其关联退款同步不进预算（支出不在考核集，退款扣除会造成「已花」虚低）；未标记的原支出退款照常抵扣；统计口径 monthSummary 照常抵扣（单测双口径对照）。
  4. `WidgetSnapshot` **v2→v3**：可选字段 `budgetNetSpentCents`/`budgetGrossSpentCents`（合成 Codable 对 Optional 自动 decodeIfPresent → 旧 v2 快照零迁移回落全口径）；`WidgetMath.monthSpentCents` 优先取预算口径字段、缺键回落 monthNet/TotalExpenseCents——小组件的预算圆环/仪表盘/今日可花与 App 首页预算卡同口径。
- **App 层**：
  1. 模型：`Transaction.excludeFromBudget: Bool?` 可选新列（nil=false 归一化，轻量迁移安全同 excludeFromStats 惯例）+ `isExcludedFromBudget` 读取口径 + `ledgerEntry` 投影带上标记。
  2. **BackupStore v11→v12**：TxnDTO 增 `excludeFromBudget: Bool?`（v12 起存在）；恢复 **update 分支 `formatVersion >= 12` 门卫**（旧备份恢复不得抹掉本机标记，同 v10 collectionUUID 惯例）；insert 分支 `?? false`。既有 3 处旧 formatVersion 字面断言同步（MerchantNormalizationTests/MoodBackupTests/SavingsPlanStoreTests 文案）。
  3. 入口三处：账目详情页（小票 `budgetToggleCard` + 列表 `budgetToggle`，均仅支出行显示，footer 说明与「不计入统计」的语义分工）；手动记账页（`budgetToggleRow`，仅支出且非退款出现，改类型自动清除，`hasUnsavedChanges` 纳入）；导入预览编辑页（`ImportEditRowSheet` 支出行 Toggle；`EditableRow.excludeFromBudget` 默认 false 尾插不破坏既有 memberwise 调用，`commit` 仅 `type == .expense` 落库）。
  4. 预算页联动：`spentCents`/`spentByCategory`（分类预算考核）切到 `budgetSpending` 口径；**「花在哪」区块保持统计口径**（monthSummary 不动——大额如实进排行）；overview 区提示行「另有 N 笔大额 ¥X 未计入预算」→ 下钻 `BudgetExcludedListView`（当月大额标记支出逐笔 `TransactionRowView`，「不计入统计」不在此列）；横幅数字口径补充「（另有 N 笔大额未计入）」后缀防误导。
  5. 首页 `budgetSpentCents` 切预算口径（英雄数字 headline 保持统计口径——双轨并存是设计意图）。
  6. 流水行新增「不进预算」灰胶囊徽标（与「不计入」同款式）。
  7. DemoData 播种两笔大额标记（苏宁易购 ¥12,880 + 携程 ¥3,600，锚定当月 3/5 日不随运行日漂移）；`-show budgetExcluded` DEBUG 路由（下钻页无头截图，同 merchantMerge 先例）。
- **测试**：LedgerCore **+12 全绿（532）**：`BudgetSpendingTests` 9 条（标记不进预算已花/仍进统计与排行/**无标记两口径一致性守恒**/分类预算口径/excludeFromStats 叠加不重复计/撤标还原/退款联动两向/跨月边界/空集）+ `WidgetSnapshotTests` +3（快照预算口径剔除/v2 旧快照回落/v3 字段往返）。LedgerTests +6（`BudgetExclusionTests`：nil 归一化+投影/v12 往返/**v11 恢复不抹本机标记**/v11 入空库默认无标记/导入支出行落库/收入行脏数据不生效）。
- **实测坑（本轮沉淀）**：
  1. **Transaction init 是 named-arg 全序校验**：新参数插入签名中部后，尾部传参必须整体按签名顺序（两处编译错：ManualEntryView 的 `excludeFromBudget` 放 `relatedTransactionId` 后、DemoData 放 `accountName` 后——参数默认值可省略但**出现即必须有序**）。
  2. **快照测试的 JSONEncoder/Decoder 不得设 `.iso8601`**：`WidgetSnapshotStore` 用默认 deferredToDate 策略，测试编码策略与 store 不同源会在 `generatedAt` 上 typeMismatch（备份 BackupStore 相反——它用 iso8601，两套日期惯例别混）。
  3. 手动记账页开关行在表单底部被数字键盘遮挡属预期（`-quickText` 解析完成自动滚动锚点 `entryFormBottom` 已含开关行）。
- **截图审查**（`arena-outputs/stage43-budget-exclusion/{light,dark}/`，Light/Dark × 预算页/下钻页/详情页/手动页/首页）：口径守恒实测——首页统计 ¥20,609.30（含大额）− ¥16,480 = 预算页已花 ¥4,129.30；预算页同屏呈现「已用 69%」健康进度 + 提示行 + 「花在哪」购物 ¥13,214.30 占 64%（大额如实进统计）——Stage 43 的完整故事一屏讲完；日均还可花 ¥85.03 = (6,000−4,129.30)/22 精确吻合。
- **遗留待办（P2，非阻塞）**：首页预算块不放大额提示（口径差由预算页提示行承担，避免首页过度设计；用户反馈矛盾感再议）；分类预算行不加「含大额豁免」小字；QuickTextParser/OCR 确认页不支持口述「大额」标记（低频，手动开）。

### 39. 2026-12-10 追加：商户归一化（Stage 42，2.0 第二件，docs/05 §3）

- **需求**（docs/05 §3 定稿，用户拍板「互含自动 + 相似仅建议」）：统计页商户 Top 里「美团」「美团外卖」「美团平台商户」各占一行 → 归一后一行「美团」；归一 = **映射表**，绝不改写原始账目商户字段；统计/排行/下钻走归一视图，拆开即时还原；明细页逐笔保留原始名；学习键（MerchantRule/HistoryCategoryLearner）与查重继续用原始商户名。**示例图先行**：`arena-outputs/mock-2026-12-10-merchant-normalize/` 四帧（下钻归一后/管理页三区/新建合并/归一组下钻原始名）；AskUserQuestion 两次均未获答复（非拒绝），按推荐口径实施并注明可低成本翻转。
- **LedgerCore 新增 `MerchantNormalizer.swift`**（纯函数，`build(usages:manualGroups:excludedGroups:) -> NormalizedMap{groups, displayNameByOriginal, suggestions}`，全序确定）：
  1. **互含判定**在 `Dedupe.merchantKey` 层（分店括号/空白/分隔符/大小写已消）：双向 contains，重叠片段 = 较短 key 长度（HistoryCategoryLearner 同款阈值经验）；**≥3 字强（自动合并）/恰 2 字弱（只进建议）/1 字不采**；同 key 无条件同组。[Engineering Decision] 2 字互含（如「美团↔美团买菜」）取 Stage 40 的保守读法——聚合层误合并代价高于分类推荐，永不自动、只进建议清单（PRD 的「美团系归一为一行」叙事经建议确认一步达成）。
  2. **自动组** = key 集群 + 强互含并查集**传递闭包**（A–X 强、X–B 强 ⇒ 三者一组）；**排除对**（用户拆开/拒绝建议，成员名单展开为两两 key 对）在每次合并前校验「终态任何组不得同时含被排除对」——**可挡传递桥接回组**（拆开 {海底捞, 海底捞火锅} 后第三个强互含名字不得把两者连回）。
  3. **主名选举两级**：key 集群代表名 = 笔数最多（平局最近一笔、再平局名字字典序）；组主名 = 覆盖笔数（**集群合计**，非单名）最多的集群之代表名；手动组主名 = 用户指定不参与选举。
  4. **建议合并** = 2 字弱互含 + 模糊相似（公共前缀 ≥2 字且编辑距离 ≤2，如「永和大王/永和豆浆」），按弱互含优先→合计笔数降序→名字序确定性排序；手动挂接的集群与已排除对不进。
  5. `Aggregation.categoryDetail` 增加 `merchantAliases` 参数（原始名→归一显示名），商户 Top 按归一显示名分桶；「未记商户」占位不参与归一。金额守恒单测锚定（归一只是分桶改名）。
- **App 层**：
  1. 新 `MerchantGroupRule` @Model（kindRaw = merge/split；merge = canonicalName+memberNames 用户显式合并；split = 拆开/不再提醒的成员名单）；新表轻量迁移安全；`LedgerStore.schema` 注册。
  2. `LedgerStore.Merchants` 写路径：`merge()` 吸收与成员重叠的既有手动组（防同名双组脏状态）、解除成员 key 的 split 记录（用户改主意）、成员去重+主名并入、<2 名不落库；`split()` 按成员 key 集合去重、**同 key 变体拒绝拆分**（本就同一商户）；`deleteRule()`。
  3. `MerchantNormalization` 装配层：SwiftData → `MerchantNormalizer.Usage`（全量账目按 merchant 名聚合 count/latest）+ 规则转 manualGroups/excludedGroups；快照含 `originalsByDisplay` 反查（下钻过滤用）、`aliasNames(forDisplay:)`（别名披露）、`suggestions(relatedTo:)`（本页相关提示条）。
  4. **BackupStore v10→v11**：`merchantGroupRules` 段（MerchantGroupRuleDTO），恢复按 uuid 合并、未知 kind 防御跳过；v10 及以下备份无键 → 保留本机映射（nil=跳过不误删）；摘要行加「商户合并 N 条」。既有 4 处 `formatVersion == 10` 断言同步改为 `BackupStore.formatVersion`。
- **UI**：
  1. 设置 → 记账 → 新增「**商户合并**」管理页（`MerchantMergeManageView`）：自动归一区（主名+N 商户·M 笔，点开组详情可拆）/手动合并区（可拆=删映射）/建议合并区（pair 行「合并…」+「不再提醒」双按钮，reason 文案互含/名称相似）/新建合并入口；页脚披露数据原则。全组同 key（同名分店）的组不显示拆分入口。
  2. `MerchantMergeEditorView` 新建合并：全量商户按笔数降序多选 → 「统计里显示为」单选（默认笔数最多者+自定义 TextField）→ 合并落库。预选在 **init 期落 @State**。
  3. 统计页 `CategoryDrillDownView` 商户 Top：本页相关建议 → 黄色提示条「发现 N 组相似商户」（accentOchre 14% 底）点击进管理页；归一组行下小字「已含别名：…」披露；行长按 contextMenu「与其他商户合并…」（未记商户占位不提供）；下钻 `MerchantDrillDownView` 按归一组原始名集合过滤，逐笔显示原始商户名，合计=组成员之和（=上页商户行金额）。
  4. DemoData 播种：海底捞×3+海底捞火锅×1（自动归一，主名=海底捞）、美团外卖×2+美团×1（2 字弱互含建议）、永和豆浆×1（与既有永和大王构成模糊建议）；clearAll 清理 MerchantGroupRule；DEBUG 路由 `-show merchantMerge`（管理页）/`-show merchantMergeEditor`（编辑器预选直开）/`-show merchant` 改指海底捞（归一组下钻）。
- **测试**：LedgerCore +18（互含阈值/传递闭包/排除对挡桥接/主名选举平局与集群合计/拆开还原/手动组优先+同 key 变体并入/空值占位/建议排序确定性/别名映射金额守恒/**输入打乱确定性/纯括号名排除**）；LedgerTests +14（装配/写路径吸收与去重/**外科手术式 split 修剪**/同 key 不可拆/备份 v11 往返+摘要/旧备份保留本机映射/未知 kind 防御/**脏备份重叠手动组确定性**）；UITest +2（`testMerchantNormalizedTopAndDrillDown` 下钻归一+别名披露+提示条+原始名下钻；`testMerchantMergeManageSuggestionAndSplit` 设置页导航→建议采纳→编辑器预选→手动组→拆开→自动组拆开全链）。
- **实测坑（三轮 UITest 迭代定位）**：
  1. **List 行内多按钮必须显式 `.buttonStyle(.borderless)`**：默认样式下整行按钮联动，点「合并…」同时触发「不再提醒」→ 弹确认框而非编辑器（首两轮挂因）。
  2. **带参数的 sheet 必须走 `sheet(item:)`**（项目先例 ImportView 注释「id 稳定驱动」）：`sheet(isPresented:)+@State` 传预选时内容在父渲染期提前求值，预选被吞成空——编辑器「合并」按钮永久禁用；改为 EditorTarget: Identifiable + sheet(item:) 后一次通过。
  3. **拆开后建议按设计回归**：删除手动映射后该 pair 的建议重新出现（应用行为正确），UITest 的「无存在」断言被同名建议行污染 → 断言锚点改用**区标题**（BEGINSWITH '手动合并'）而非行文本。
  4. **编辑器行内 Button 用 `.plain` + `contentShape(Rectangle())`**：`.borderless` 在 List 里仍会把 label 染成 tint 色（截图审查发现，正文变蓝）——plain 尊重显式 foregroundStyle，contentShape 保整行可点；管理页建议行的「合并…/不再提醒」是动作按钮、tint 色正确，维持 borderless。
  5. **备份结构重编码必须带 `.iso8601` 日期策略**：测试里 `JSONEncoder().encode(backup)`（默认 deferredToDate）→ `BackupStore.decode`（iso8601）必抛 → 返回 nil → 强解包 SIGTRAP 且**测试进程崩溃被 runner 重启跳过**（无 failed 行、套件汇总仍"passed"）——全量轮靠逐用例 verdict 核查才发现；MoodBackupTests 同款模式有设策略，照抄时漏了。
  6. 顺带：AppTests 的 `Transaction` 与 SwiftUI.Transaction 同名歧义（测试文件勿 import SwiftUI）；swift test 汇总行在结果包写入失败时计数失真，以逐用例行为准。
- **Arena 复审（同日，4.5k 字符存档 `arena-outputs/arena-review-stage42-merchant-normalize-2026-12-10T05-31-34-923Z.md`；复审 prompt 原文直发不走 build_prompt 包装——Stage 41 教训；TipTap 换行折叠 39 字符属已知行为，头尾片段校验；shadow DOM 下 evaluate 采样失效改 Playwright 定位器采样——Stage 40 教训）**：逐条对照真实代码核实后裁定——
  - **采纳 5 项已落地（LedgerCore 520 全绿）**：①P1-1 手动合并清除 split 范围过大（**真实缺陷**）：`merge()` 原实现按「成员有交集即整条删」会连「合并 {A,C}」把 A–D 的拆开记录一起清掉、D 被自动并回——改**外科手术式**：只摘除与新组重叠的名字，剩余 ≥2 key 保留记录、否则整条删；跨界排除无需保留（手动组 key 集群整体退出自动推导，边界对不参与），+1 测试锚定；②P1-6 备份摘要按类披露「商户合并 X 条 · 拆开 Y 条」；③P0-1 测试锚点：打乱输入次序输出必须完全相同（确定性单测）；④P0-2 测试锚点：纯括号/纯符号名（key nil）不参与归一；⑤P0-4 测试锚点：脏备份（两手动组 key 重叠）恢复不崩、归一防御性取名字序首个。build() 注释明示「排除约束下归并按 (keyA,keyB) 字典序贪心解，输出是输入的确定函数」。
  - **核实后不采纳（实现已覆盖或 Arena 推断失实）**：P0-1「顺序不确定」主体——强边枚举自 key 升序集群数组而非 Set/Dictionary 遍历，确定性本就成立；P0-2 主体——build 入口已 guard merchantKey nil、containment 有 overlap ≥2 guard；P0-3——originalsByDisplay 用 subscript default 构造非 uniqueKeysWithValues，clusterIndexByKey 的 key 天然唯一；Q1(b)——实现已是按 key 挂接（同 key 新变体自动跟手动组）；Q1(c)——按原始名存、构建期展开 key 对，同 key 变体天然不可拆；Q4 收紧参数（长度/分级距离/泛化前缀黑名单）——与规格自带示例「永和大王/永和豆浆」（4 字、距离 2）特征完全相同无法区分，收紧即否定规格示例，建议确认流+reason 副文案兜底，误伤参数留用户拍板；占比分母（商户 Top 无占比）、空态文案（已有）、长名截断（alias lineLimit(2)）、NFKC（TextNormalizer 已做全角→半角）。
  - **记待办（P2，含用户决策点）**：Q2 显示名稳定化（「已接受快照」+变化提示，防主名随账目增长翻转）、Q3 主名选举「裸品牌名优先」（偏离规格字面，需拍板）、泛化词停用词（便利店/超市类互含）、撤销 toast、孤儿规则清理入口、contextMenu 的 VoiceOver 等价操作、自定义显示名校验（纯符号/与他组重名提示）、几千唯一名压测。

- **明确不做**（范围冻结）：归一不联动分类学习、不做全局替换商户名、无网络/品牌库；商户 Top 仅支出口径维持现状。
- **遗留待办（P2）**：自动组落库快照（当前动态推导，每次页面渲染现算，个人量级毫秒级）；「唯一佐证自动合并」的激进口径若用户反馈自动归一太少再评估；主名选举加「同笔数优先裸品牌名」规则（现规格字面：纯笔数）。

## 6. 2026-09-20 Mac 会话审查记录（Stage 15 代码级）

环境事实：本机（macOS 15.6.1）初始无完整 Xcode（App Store 获取需用户手动一次；开发者无 sudo 权限，mas headless 购买走不通）。用户已安装 **Xcode 27.0 (27A266a)**，iOS 27 SDK。

**首次编译暴露的 App 层问题（此前 Windows 侧从未编译过 App target，均已在 Xcode 27 下修复并 BUILD SUCCEEDED）**：

1. `Label(_, systemName:)` 参数标签错误 ×2（ConfirmationView / TransactionDetailView）→ 正确为 `systemImage:`（`Image` 才用 `systemName:`）。
2. `AppShortcut(intent:)` 必须传**实例**（`RecordScreenshotIntent()`）；传类型名会被推导为元类型 `.Type`，报 `cannot conform to 'AppIntent'`（iOS 27 SDK 下的真实约束行为，已用最小探针验证）。
3. `LabeledContent(_, _)` 两参调用在 iOS 27 SDK 要求 `value:` 标签 ×9。
4. `ScreenshotSheet` 缺省 `onFinished` 参数（AddMenuButton 处零参调用）→ 补默认值 `{}`。
5. `foregroundStyle(condition ? Color.orange : .tertiary)` 三元混用 `Color` 与层级样式类型不匹配 → 统一为 `Color`。

本轮修复（全部通过 `swiftc -parse` 语法验证；类型级验证待 Xcode 构建）：

1. **确认页查重警告 UI 缺失（P0 逻辑 bug）**：`ConfirmationView.attemptSave` 命中双指纹后仅置 `duplicateExisting` 而无任何 UI，用户点「确认记账」无响应，违反 PRD 验收 #4。已补 `可能已经记过了` 弹窗（查看已有记录/仍然添加/取消）+「查看已有记录」详情 sheet（alert→sheet 时序已处理）。
2. **首启页缺快捷指令指引入口**（PRD §6 首启行）：WelcomeView 补 NavigationStack + 指引入口；三步图示加序号徽章（与快捷指令指引页视觉一致）。
3. 首页 P1 三数（今日/收入/结余）原为单行 Label 栈，窄屏会截断金额 → 改为等宽三列、逐列 `minimumScaleFactor` 收窄。
4. VoiceOver 金额读法补齐（PRD 无障碍基线）：首页英雄金额、流水行、详情金额 → 「支出，19.90 元」式读法（符号+语义，不只靠颜色/符号）。
5. OCR 识别失败 alert 透传 `VisionError` 的具体用户可读文案（原一律盖通用文案）。
6. 确认页平台图标区分 unknown/other；金额被用户改过（chips/手动）后「请核对」黄标恢复中性。
7. LedgerModels.swift 重复 `import Foundation` 清理。

审查通过项（抽查确认符合 PRD/视觉规格）：Int64 分铁律（无 Float/Double 入财务路径）、金额只走 `MoneyFormatter`、零第三方依赖、无网络代码、SF Symbols+语义色、错误文案全中文、`-demoData` 启动参数、entitlements/Info.plist 键（Face ID 描述、竖屏、显示名「记账」）、DailyAmount 全月序列（含零消费日）、AxisMarks 与 Int 轴匹配、查重双指纹不误伤用例。

## 7. 2026-09-21 Stage 15：快捷指令「记一笔」无法接收截屏输入（已修复）

用户真机反馈：快捷指令中「记一笔（识别截图）」的截图参数只能「选取文件」，「拍屏快照（Take Screenshot）」的图像输出连不进来。

根因：`RecordScreenshotIntent` 的 `@Parameter var image: IntentFile` 未声明内容类型；SDK 中 `IntentFile` 参数的 `supportedContentTypes` 默认值是 `[UTType.item]`（任意文件），快捷指令编辑器据此只提供文件选择器，且图像类型的变量因类型不匹配无法接入。[Official] 依据：iPhoneOS 27 SDK `AppIntents.swiftinterface`——`IntentParameter(where ValueType == IntentFile)` 的 init 带 `supportedContentTypes: [UTType] = [UTType.item]`，iOS 18.0+ 可用（旧 `InputOptions` 版本 iOS 18 起废弃）。

修复（App/Support/AppIntents.swift）：参数改为 `@Parameter(title: "截图", description: ..., supportedContentTypes: [.image])`（部署目标恰为 iOS 18.0，走非废弃重载）；同步改写指引页步骤 4/5 文案（截图参数选「拍屏快照/屏幕快照」的结果作为变量）。已验证：`xcodebuild test` 全绿（单元+UI）；构建产物 `Metadata.appintents/extract.actionsdata` 中该参数的 `LNValueTypeMetadataKeyFileSupportedTypes` 已为 `public.image`。真机上参数能弹出哪些选项仍属 [Needs Device Test]（AGENTS §4 第 5 条）。

**第二轮（同日，用户真机复测反馈）**：用户重装后「选取」仍进文件页面，且真机 iOS 26 上该动作名是「截屏」而非「拍屏快照」。分析：①「选取」按钮本身是"现在选一个文件"的入口，变量接线走的是自动连接/长按→选择变量，`.default`（"allows the system to determine"）下系统没有自动连；②动作名以真机为准。修复：参数追加 `inputConnectionBehavior: .connectToPreviousIntentResult`（[Official] 语义为 "permits the parameter to accept the output"，developer.apple.com/documentation/appintents/inputconnectionbehavior）——「截屏」后紧跟「记一笔」时参数自动接住截屏输出；指引页步骤 4/5 动作名统一改为「截屏」并写明自动连接行为与兜底手势（长按参数 → 选择变量）。已验证：测试全绿；extract.actionsdata 中 `inputConnectionBehavior: 2`（原 0）。用户验证清单见真机项 §4 第 5 条；判别新版本的标记：App 内指引页步骤 4 是否已出现「截屏」字样。

**第三轮（同日，用户真机复测反馈）**：快捷指令能跳进 App 但不弹识别确认页。根因：收件箱只在 `MainTabView` 首次 `.task`（出现）时检查一次；快捷指令热启动时 App 常驻后台、界面早已挂载，`perform()` 写入收件箱后无人再消费。修复：① `InboxStore.enqueue` 后发进程内通知 `InboxStore.didEnqueueNotification`；② `MainTabView` 增加两条触发——`onReceive(通知)` 与 `onChange(scenePhase == .active)`，与原冷启动 `.task` 三路并保。用户第二诉求「识别后出现可修改再提交的确认页」即既有 ConfirmationView 设计（金额可点改+备选 chips、商户、分类宫格、日期时间、确认记账；下滑取消），无需改 UI。

模拟器端到端验证（首次在 Mac 上用真实截图全链路跑通）：把 `Fixtures/private/IMG_4361/4357` 注入 App 容器收件箱——冷启动与"后台→回前台"两条路径确认页均自动弹出，识别结果与 expected.json 逐一吻合（¥37.02 美团 微信 / ¥53.38 美团 微信，含备选金额 chip 与「手动确认」黄标）。`xcodebuild test` 全绿。真机快捷指令链路（拍屏→确认页）仍属 [Needs Device Test]。

**第四轮（同日，用户追加需求：钱迹式横幅确认）**：用户要求截屏后**不打开 App**，屏幕顶端弹确认卡、逐行可改后提交。屏幕顶端横幅由系统快捷指令「从列表中选取」渲染（可盖在前台 App 上方），App 侧拆两个后台意图 + 指引配方，新增 Flow E（App/Support/AppIntents.swift）：
- `ParsedPaymentEntity`（AppEntity）：金额文本/金额分/商户/分类/时间/平台，供横幅各行引用。[Engineering Decision] iOS 27 SDK 的 AppEntity 属性包装器是 `@EntityProperty(title:)`（无 `@Property`；且包装器无 wrappedValue init，成员初始化需显式 init——探针验证）；`displayRepresentation` 拼金额+商户。
- `ParseScreenshotIntent`（openAppWhenRun=false）：Vision 解析 → 返回实体；`.failed/.processing` 页中文报错拦截（PRD §9-3）。
- `CommitEntryIntent`（openAppWhenRun=false）：`MoneyParser.parse` 解析金额文本（支持 ¥ 前缀/千分位）→ 复用 `findDuplicate`/`learnMerchantRule`/`Transaction` 插入，`source = .shortcut`；查重命中返回「已记过」且不落账；结果以 `ProvidesDialog` 横幅展示。`commit(context:)` 静态可注入，供内存库单测。注意：后台落账在系统后台启动的 App 进程内新建容器（与前台容器 SQLite 多连接并存）。
- 指引页步骤 4 重写为完整横幅配方（截屏 → 识别截图 → 重复循环{7 个文本行 → 从列表中选取 → 确认跳出/取消停止/点行「要求输入」改变量}→ 确认落账），原「轻点背面→App 内确认页」降为步骤 5 简化版。
- 验证：测试全绿 + 新增 `testBannerCommitSavesAndDedupes`（保存/同指纹拦截/¥前缀解析/非法金额报错）；extract.actionsdata 中三意图齐备（两后台意图 params 正确）。横幅渲染、后台进程 OCR（headless 模拟器 Vision 病理只影响 XCTest，App 进程已证可用）属 [Needs Device Test]。
- 隐私边界：横幅流程不落原图（contentHash 传 nil，仅弱指纹查重）；若设备锁定时自动化触发落账，不经过 Face ID（机主主动配置触发，已向用户说明）。
- 待办池新增：Flow E 快捷指令模板一键导入（iCloud 链接涉及外部分发，仍 Local Only 优先评估）。

**第五轮（同日，模板落地）**：用户问「Mac 手机相连能否直接配好快捷指令」。结论：向手机快捷指令库写入无公开接口（系统保护域），但装配已压缩为「导入文件 + 插两个动作」：
- `ParseScreenshotIntent` 改为返回 JSON 文本（模板用「从输入获取词典」拆字段），`CommitEntryIntent` 改为单 `payload` 参数（行式账目文本，`connectToPreviousIntentResult` 自动接住模板「文本」输出）——两个意图都是**单参数自动接线**，用户零手动连变量；删除 `ParsedPaymentEntity`。行式解析 `parsePayload` 从末行反推（备注可含换行），单测覆盖。
- 生成签名模板 `~/Desktop/横幅记账.shortcut`（39 个原生动作，生成器固化在 `scripts/gen-banner-shortcut.py`）。逆向方法（本地可复现，无猜测）：从 macOS/iOS 27 dyld 共享缓存 strings 提取 410 个 `is.workflow.actions.*` identifier 与全部 WF* 参数键（WFDictionaryKey/WFItems/WFCondition/WFControlFlowMode/GroupingIdentifier… 均已核对存在性）；App Intents 动作确认**无静态 identifier**（WFAppIntentExecutionAction 动态序列化），故模板只含原生动作、两个意图由用户在手机上按注释位插入（自动接线）。`shortcuts sign --mode anyone` 成功 = WorkflowKit 完整解析通过。
- 用户装配路径：双击桌面文件导入（或隔空投送手机）→ 手机上点两条注释插入两个动作 → 绑轻点背面。横幅 UI/后台 OCR/条件分支枚举值（WFCondition=4 包含）属 [Needs Device Test]。

模拟器端到端验证（首次在 Mac 上用真实截图全链路跑通）：把 `Fixtures/private/IMG_4361/4357` 注入 App 容器收件箱——冷启动与"后台→回前台"两条路径确认页均自动弹出，识别结果与 expected.json 逐一吻合（¥37.02 美团 微信 / ¥53.38 美团 微信，含备选金额 chip 与「手动确认」黄标）。`xcodebuild test` 全绿。真机快捷指令链路（拍屏→确认页）仍属 [Needs Device Test]。

遗留（待 Xcode 后必做，`mac-stage15.sh` 覆盖）：模拟器逐屏截图（Light/Dark × Dynamic Type）、iOS 26 视觉走查；真机项见 §4 清单 3–6。`xcodebuild build`（iphonesimulator, Xcode 27）已通过。

## 7. 2026-09-20 Mac 会话续：模拟器构建、测试与逐屏审查（Xcode 27 / iOS 27 runtime）

**结果：`xcodebuild test` 全绿（LedgerCore 58/58 + AppTests 4/4），Light/Dark 双模式 21 张逐屏截图审查通过**（`build/screenshots/`）。为支持无头审查新增 DEBUG-only 启动参数路由（`App/Support/DemoRoute.swift`）：`-tab home|transactions|stats|settings`、`-show budget|manual|screenshot|confirmation`、`-state high|medium|low|multi|failed|processing|noAmount|unknown`（合成 OCR 输入走公开 `PaymentParser.parse`，不绕过解析逻辑）；Release 不参与编译。

**本轮新发现并修复：**

1. **TabView 缺 `.tabItem`（P0）**：四个 Tab 页从未注册 tab 项——Tab 栏渲染为空、页面无法切换。补齐 首页/流水/统计/设置 图标+标签（house/list.bullet/chart.bar.fill/gearshape）。
2. 统计页头行三数在金额较长时折行断数字（`¥16,036.50` 断成三行）→ 支出独占一行 + 收入/结余一行 + `lineLimit(1)` + `minimumScaleFactor`。
3. 隐私遮罩在冷启动未激活时即全屏覆盖（观感为白屏闪遮罩；无头环境恒为遮罩）→ 改为「首次 `.active` 之后」才生效，App Switcher 防窥行为不变。
4. `AppShortcut(intent:)` 传实例（iOS 27 SDK 下传类型名为元类型约束错误）。
5. `DemoData.insertSampleData` 幂等（已有账目不再重复插入）。

**视觉审查通过项（对照 discovery §10）**：首页英雄金额层级与三列 P1 指标、流水日分组+日小计+行排版+tabular 金额、统计月导航/环比/BarMark 轴标/分类占比条、预算环形空态与禁用态、设置四组 inset grouped、确认页 8 态（高置信/低置信橙色提示/多候选首选消歧 §51 用例 `订单100/优惠20/实付80→¥80.00`/失败拦截/处理中/无金额/未知状态）、首启欢迎页、空态文案、Dark Mode 全语义色、Liquid Glass TabBar 高亮态。

**环境注意事项（后续会话）：** 模拟器进程重启后首轮渲染有 ~40s 延迟（无头模式下 dyld 同步通知病理，系统级现象；本机 M2/Metal 4 正常）。`simctl terminate` 后立即 `launch` 的新参数可能被忽略（截图脚本已用渲染轮询规避）。**[Needs Device Test] 真机冷启动时长需按 PRD「首页 2 秒」口径复测。**

## 8. 2026-09-21 追加轮：钱迹对照优化 + UI 完整改版（优化点 #1–#11 裁剪落地）

依据：`钱迹对照-十大优化点.md` + `UI-完整优化方案.md`。裁剪原则：单人使用、只覆盖微信/支付宝，与「半自动但准确、零服务器」零冲突。

### 8.1 已落地（全部验证通过）

**UI 改版（#11 全量，三波次）**
- 设计 tokens（`App/DesignSystem/DesignTokens.swift` 重写）：卡片圆角 20/.continuous、语义色（brand/income/expenseMark/overspend）、卡片底 `secondarySystemGroupedBackground`；`CategoryStyle` 12 支出 + 6 收入分类色映射（唯一彩色来源：图标底/环形/日历点/分类条）；彩色 `CategoryIcon`；`AmountText`（monospacedDigit + numericText 滚动动画）。
- 首页重设计：紧凑头部「2026年9月 ▾」（Menu 切月，与统计共享 `statsMonthOffset`）+ 双动作 FAB（点按展开「截图/手动」，长按直达截图，3s 自动收回）+ 英雄卡（净支出口径 + 环比 chip + 三数竖线分隔 + 预算块：厚 8pt 条/已用 %/日均还可花/超支红态）+ 最大分类卡（分类色条，点击进下钻）+ 最近交易（标题=商户、副标题=分类·渠道·时间、退款橙角标、「不计入」灰角标、「全部」跳流水 Tab）。
- 流水「列表｜日历」分段（`flowMode` 持久化）：列表加复制一笔（左滑）；日历完整实现（LazyVGrid 7 列、日号+支出缩写或圆点双模式、今天描边、选中蓝底、未来日 0.35 淡化+warning 触觉、‹›切月+横滑手势、长按月份回今天、选中日汇总行+当日流水、长按格 contextMenu 补记一笔日期预填、空月提示）。
- 统计重做：汇总卡（环比 chip/退款抵扣列/口径说明）+「月｜年｜自定义」分段（AppStorage 持久化）+ SectorMark 环形图（中心总额、图例 chips 点选联动、分类色）+ 每日柱状（圆角柱+日均虚线 RuleMark+中文轴标）+ 年览 12 柱 + 自定义双 DatePicker + 分类排行（彩色条+chevron）→ **分类下钻页**（每日趋势+商户 Top+流水）。
- 确认页改版：平台+置信徽章（高=绿「置信」/中=橙「请核对」/低=红「手动确认」）+ 截图缩略图（点按全屏放大）+ 彩色分类网格 4 列（选中=分类色实心白字）+「已按『商户』历史推荐」微文案 + 退款态「关联原支出」候选列表（RefundMatcher 打分、默认勾选最优、可取消）+ 保存成功勾选弹跳 + success 触觉 + 0.7s 自动收起；DatePicker 强制 zh_CN。
- 设置：信任卡「数据只存在这台 iPhone」+ 记账偏好（秒开/净支出口径/日历周起始日/日历金额模式）+ 数据（CSV/JSON 备份/恢复/清空）。
- 触觉层：tab 切换/切月/选日 selection、保存 success（sensoryFeedback）。
- 空态：首页无数据 CTA、流水搜索空态、日历空日「补一笔」、图表空区间提示、超支红态文案。

**功能（裁剪后 6 项）**
- #2 分类预算+剩余日均+滚月：`Budget.categoryName` 开放 UI（预算页分类预算区、点行改额、滑动删除、添加菜单）；`dailySpendAllowanceCents`（剩余÷剩余天数，含今天）；滚月 `LedgerStore.ensureCurrentMonthBudgets`（当月无预算时复制最近历史月整套，Home/Budget onAppear 触发）。
- #8 商户学习收尾：`MerchantLearning`（90 天窗口 isActive + score=min(hit,20)×新鲜度）；`learnedCategory` 超窗不再自动套用（再确认即续期）；手动记账「最近」chips（最近 8 商户带分类色点，点填商户+分类）。
- #7 不计入统计：`Transaction.excludeFromStats`（**Bool?**，见 8.3）；详情页开关 + 行角标；聚合（月汇总/日历/今日/预算）整体跳过。
- #3 退款关联：`relatedTransactionId`；确认页退款态候选建议；详情页双向跳转（原单「已退 ¥x · 净支出 ¥y」）+ `MonthSummary.linkedRefundCents/netExpenseCents`（分类抵扣到原支出类目、钳 ≥0）；设置「统计按净支出」开关（默认开），首页/统计/预算同口径。
- #10 JSON 备份/恢复：`BackupStore`（formatVersion=1；Transaction/Budget/MerchantRule 全字段；导出临时文件+CompleteFileProtection；恢复=按 uuid 合并不删数据；恢复前摘要确认 sheet）。
- #1 秒开：设置开关 `quickOpen`，冷启动 onAppear 直开截图选择 sheet（每冷启动一次）。

### 8.2 OCR 真实截图冒烟（用户 9 张真实账单详情页，`支付截图/` → `Fixtures/private/`）

无头模拟器 Vision 挂起（headless ANE 病理，见 §7），改为 **Mac 侧同管线冒烟**（`scripts/ocr-smoke-mac.swift`：macOS Vision 同参数 + LedgerCore 同解析器）：**9/9 全过**（金额/平台/状态/商户），最慢 0.78s（Mac；iOS 侧仍按 AGENTS.md §4 真机验收 ≤2s）。冒烟发现并修复 3 个真实解析 bug（全部补单测，LedgerCore 58→78）：
1. **两列布局**：微信/支付宝账单详情页为「左标签列+右值列」，锚点「商户」命中标签「商户全称」后把续词「全称」当商户名 → `labelFragments` 续词表 + `rightNeighbor` 同行右侧取值（4 张修复：安徽省非税/邮政/邻几/杜家土菜馆）。
2. **页脚锚点**：「在此商户的交易」「联系商家」等页脚链接（y>0.85）含锚点词被当商户 → 锚点行限 centerY<0.85 + chrome 过滤词扩充（账单详情/交易详情/小程序/喜欢等）。
3. **回退三重防御**：状态栏低置信垃圾（「14:05必」conf 0.30）污染回退 → 回退区 y∈[0.05,0.40) 且 Vision conf≥0.6，且剔除「是其他候选子串」的块（logo「闪购」⊂标题「淘宝闪购」）；高置信标题（conf≥0.9）回退置信 0.55（恰过解析器 0.5 门槛，作为可改建议），其余 0.45 维持宁缺勿错（美团/淘宝闪购直接命中）。

### 8.3 重要工程发现：SwiftData 加列必须可选

新增非可选 `excludeFromStats: Bool` 使旧库轻量迁移失败（`missing attribute values on mandatory destination attribute`，SwiftData 迁移**不套用 Swift 默认值**）——真机升级会「无法打开账本」。改为 `Bool?`（nil=false，读取走 `isExcludedFromStats`）后旧库平滑迁移（已在含旧数据的模拟器容器实测）。**后续任何加字段一律可选或新 Schema 版本。**

### 8.4 验证记录

- LedgerCore 78/78（新增 ExtendedAggregationTests/RefundMatcherTests/MerchantLearningTests + MerchantExtractor 新用例）。
- AppTests 4/4（旧库迁移实测通过）；LedgerUITests 交互走查通过（首页→FAB 展开→手动记账打字保存→流水→日历切换→统计→年览→设置→搜索，真实点击驱动，9 张附件截图在 `build/walkthrough.xcresult`）。
- 双模式逐屏截图 `build/screenshots2/{light,dark}/`（首页/列表/日历/统计月/统计年/预算/确认页 high·multi·refund·low/手动/设置/日历圆点/上月）；深色全语义色无硬编码。
- 净口径自洽验证：英雄数字=统计=预算消耗（demo：毛 2077.10 − 退款 150 = 净 1927.10；已用 32%；日均 407.29=(6000−1927.10)/10）。

### 8.5 明确不做（待办池，见 §5 增补）

Widget 桌面小组件（✅ Stage 38 + v2 重设计完成，见 §35/§36；剩余：锁屏 accessory 尺寸、长按编辑按实例配置 AppIntent 版）、周期记账、微信/支付宝官方账单导入、流水批量编辑、报销三态、高置信静默直存（仍需用户显式同意）。

### 8.6 [Needs Device Test]（在 AGENTS.md §4 基础上追加）

- 真实截图在 iOS Vision 上的商户/金额复验（Mac 已 9/9，iOS 模型可能略有差异）。
- 净支出开关切换后首页/统计/预算三处数字一致性。
- Face ID 与秒开并存：锁屏解锁后秒开 sheet 是否仍弹出（预期：弹出）。
- 备份 JSON 导出→清空→恢复 全链路（模拟器已可手动验证）。

## 9. 2026-09-22 追加：App 图标（数钱小人）

- 用户新图标（`seedream` 生成，2048² JPEG）→ `sips` 缩至 1024² PNG（无 alpha，符合 iOS 要求）落位 `App/Assets.xcassets/AppIcon.appiconset/`（单尺寸 universal 1024，Xcode 14+ 规格）。
- `project.yml` Ledger target 增加 `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`；`xcodegen generate` 重建工程。
- 验证：构建后 `assetutil` 确认 Assets.car 含 AppIcon；模拟器主屏实拍图标渲染正常；`xcodebuild test` 全绿（AppTests + UITests 走查）。
- 顺手清理：模拟器残留旧 bundle ID `com.personal.ledger`（无图标网格占位幽灵图标）与 UITests runner 桌面图标已卸载；主屏现仅一个「记账」。
- 真机无需重验图标项（随正常安装生效）。
- **白边修复（同日）**：用户真机反馈图标四周有白边——原图自带奶白圆角相框。写 `/tmp` 级 Swift 小工具（CoreGraphics）：四边中线+连续 8px 非背景段检测边框厚度（70–80px），内容区自身还有更大圆角弧 → 逐 8px 加深直至四角 200px 方形内零背景色像素，最终内缩 188px/侧（9.2%），输出 1024² 32bpp RGBX PNG（无 alpha）。注意：内容里的美元钞票与边框同为奶白色，纯颜色阈值会误判，必须用几何扫描；角落弧线比边框厚得多，只裁边框不够。模拟器主屏验证通过。

## 10. 2026-09-22 追加：真机（iPhone 16 / iOS 26.6.1）DeviceHub 自动化 E2E + 快捷指令空值根因修复

### 10.1 设备与工具链（本轮新沉淀的自动化测试通路）

- **用户真机钉死版本**：iPhone 16 (iPhone17,3)，**iOS 26.6.1（Build 23G83）**（`devicectl device info details` 自报，与用户口述一致）。UDID `00008140-001C50D10102801C`，CoreDevice id `72914487-6AD7-53E8-B88E-48C239C20145`。
- **DeviceHub**：Xcode 自带 `/Applications/Xcode.app/Contents/Applications/DeviceHub.app`（常驻运行）；深链 `devices://device/open?id=<CoreDevice-id>` 可直达设备屏幕窗口。
- **全自动 E2E 配方（无需用户在场、无需 Mac 屏幕权限）**：
  - `devicectl device capture screenshot --destination x.png`：熄屏也拿 framebuffer（纯黑=AOD），`capture screen-record` 可录像。
  - `devicectl device info lockState`：`passcodeRequired: false` = 未锁可测（熄屏≠锁定）。
  - **熄屏唤醒**：`devicectl device process openURL ... "photos-redirect://"`——openURL 会点亮屏幕；截屏前先 openURL 再 launch 目标 App（launch 本身不唤醒）。
  - **注入收件箱**：`devicectl device copy to --domain-type appDataContainer --domain-identifier com.liangshu.ledger --source <img> --destination "Library/Application Support/inbox/x.png"`；`info files --subdirectory ...` 验证落位。收件箱被 App `pending()` 消费后整个目录删除（目录不存在=已消费，隐私设计生效）。
  - 启动：`process launch --terminate-existing <bundle>`；**注意 launch 后不能接位置参数**（`-quickOpen NO` 会被 devicectl 的选项解析吃掉报 "Unknown option '-u'"），且未见绕过写法；quickOpen 秒开 sheet 与收件箱确认页可叠加弹出（确认页在上层，实测无冲突）。
  - 终止：`process terminate` 必须 `--pid`（先 `info processes` 查 PID）。
- **签名**：钥匙串证书 OU=`ZNHZSDDM3T` 与 pbxproj `DEVELOPMENT_TEAM` 一致；CLI `xcodebuild build -destination id=<UDID> -allowProvisioningUpdates` 直接签名成功（无需 Xcode UI）。构建产物 `build/device-dl/`。

### 10.2 真机识别 E2E 结果（收件箱路径 = 快捷指令落地同一条管线）

- 最新构建装机后 3/3 全对（对照 `Fixtures/private/expected.json`）：
  - IMG_4361 微信支付 ¥37.02 美团 → 分类餐饮，备选 chip ¥482.00，低置信黄标 ✓
  - IMG_4364 支付宝 ¥35.48 淘宝闪购 → 分类购物 ✓
  - IMG_4358 微信支付 ¥40.00 **安徽省非税收入征收管理局**（完整商户名）→ 分类其他 ✓
- **OCR 耗时**：冷启动+Vision+解析+确认页弹出全程 **≈1.3s**（启动后 1.3s 截屏确认页已完整）→ AGENTS §4 第 7 条（≤2s）通过。
- 测试全程不点「确认记账」，无测试数据入账；收件箱零残留。

### 10.3 快捷指令「不起作用」的真正根因（第五轮修复）：JSON 键名错位

- **现象**：手机上「横幅记账」模板能跑、横幅能弹，但 金额/商户/分类/备注 全是空值。
- **根因**：`ParseScreenshotIntent.Payload` 属性名是英文，`JSONEncoder` 直接按属性名编码出 `{"amount":...}`；而模板「获取词典值」的键是中文 `金额/分类/商户/备注/类型/平台`（gen-banner-shortcut.py）→ 字典里永远取不到 → 横幅空值。**与 iOS 版本无关**，此前按"版本问题"排查方向错了。
- **修复**：Payload 增加 `CodingKeys`（中文键：金额/分类/商户/备注/类型/平台/时间戳）——**手机上已导入的模板无需重装即对上**；新增契约测试 `AppSmokeTests.testParseScreenshotPayloadKeysMatchTemplate`（编码后断言 7 个中文键齐全）防回归。
- **顺带证实的机制（真机）**：`shortcuts://run-shortcut?name=横幅记账`（URL 编码中文）可从 Mac 远程触发；横幅菜单正常渲染（原 6 行→新 7 行）；「截屏」动作无首次授权弹窗（用户此前已授）；条件分支键「确认提交/取消提交/金额/商户/分类/备注」按行 contains 匹配可用。
- **测试方法局限（记下别踩）**：URL 触发会把快捷指令 App 带到前台 → 模板第 1 步「截屏」截到的是快捷指令库而非付款页 → 横幅必然空值。这是**触发方式造成的假象**，真实触发（轻点背面/动作按钮，付款页在前台）不受影响；URL 触发无法在 Mac 侧复现真实场景的值传递，最终值传递由键名契约测试 + 用户真机轻点背面兜底验证。
- **模板 v2（按用户要求改按钮观感）**：确认卡 7 行 = 4 账目行（点行可改）+ `──────────` 分隔线 + `✅ 确认提交（直接落账）` / `❌ 取消提交（不记账）`；菜单提示语改为「核对账目：点 ✅ 直接落账；点金额/商户/分类/备注任意一行可修改」。已重签名，`~/Desktop/横幅记账.shortcut` 已更新；HTTP 分发链接（Mac 8765 端口，仅局域网）已推到手机 Safari，用户点「下载」→ Shortcuts 导入即换新版；旧版模板可删。
- **挂起进程清理**：远程触发的横幅菜单会一直等选择（无超时），`terminate --pid` 杀 `BackgroundShortcutRunner`/`ShortcutsUI`/`Shortcuts` 三件套即可（等效「取消提交」，系统按需自启，无副作用）。

### 10.4 更新后的真机剩余项（AGENTS §4 收窄）

- ~~OCR 耗时 ≤2s~~ ✅（本轮 1.3s）
- ~~Vision 真实截图商户/金额复验~~ ✅（收件箱路径 3/3，§8.6 首条）
- 快捷指令最终闭环：**用户在真机**完成 ① 新模板导入（删除旧「横幅记账」）② 轻点背面/动作按钮触发，在真实付款页上看横幅出现识别值 → 点行改值 → ✅ 落账（横幅确认→落账全链路只剩这一步人手指验证）
- Flow B/C 共享表单/截屏自动化、Face ID 锁+隐私遮罩、Data Protection、北极星操作数 ≤5 步 ≤12s：仍待用户在场。

### 10.5 第六轮（同日晚）：「未知操作」根因——动作标识符跨代改名；模板 v3 全量重写

- **现象**：用户导入 v2 模板后 4 个「未知操作：无法在此版本的快捷指令中找到这个操作」。位置经连拍逐屏比对锁定：重复开始+确认卡文本+重复结束+账目文本。
- **根因（Mac dyld 共享缓存全量提取 411 个 `is.workflow.actions.*` 核对）**：本代系统已**移除裸 `is.workflow.actions.repeat` 与 `is.workflow.actions.text`**——计数重复改为 `is.workflow.actions.repeat.count`；组合文本动作不再是裸 `text`（现存 text.changecase/combine/match/replace/split/translate/trimwhitespace）。旧版 v2 模板恰含 2×repeat + 2×text = 4 个未知。`ask`（要求输入）仍在。
- **附带发现并修正的逻辑 bug**：v2 在「✅确认提交」分支里用 `exit`（=停止**整个**快捷指令，不是跳出循环）——用户点 ✅ 会直接终止、永远到不了落账。v3 改为置「完成」标记，循环内检测标记→拼文本→落账→停止。
- **文件导入的硬限制（实测再确认）**：文本动作内的变量附件（WFTextTokenString 内嵌 WFTextTokenAttachment）导入后被丢弃→动态账目卡在文件模板里不可实现（旧版横幅"空值"的另一半根因）。单引用型附件（如 getvalueforkey 的词典参数、ask 默认答案）可存活。
- **v3 结构（54 动作，全部经 /tmp/wf_actions_all.txt 机器校验）**：截屏→注释①[识别截图]→获取词典→6×(获取词典值+设变量)→repeat.count 20×{「列表」6 静态行（✅确认提交/❌取消提交/💰金额/🏬商户/🎁分类/📝备注）→从列表中选取→条件链（取消→exit；确认→置完成=true；金额/商户/分类/备注→ask(默认=变量)→setvar）→如果完成→6×(获取变量+添加到变量「行」)→合并文本(新行)→注释②[确认落账]→exit}。
- **UX 变化**：菜单行不再内嵌值（文件导入限制）；当前值在点值行弹出的「要求输入」里以默认答案呈现。✅/❌ 是真正的两个按钮行。
- **分发**：Mac `shortcuts sign --mode anyone`（AEA 包装）→ HTTP 局域网推送（注意 Mac IP 会漂移：18:21=192.168.32.211，20:44=172.20.10.3 手机热点网；绑定 IP 失败 errno 49 = IP 已变）。桌面 `~/Desktop/横幅记账.shortcut` 同步 v3。用户手机已导入为「横幅记账 2」，**编辑器零未知操作**（截屏确认）。
- **杂项坑**：zsh 的 `log` 是内建（用 /usr/bin/log，且采设备日志需 root，未走通）；系统 App 容器（com.apple.shortcuts / group.com.apple.shortcuts）devicectl 文件服务拒读；设备崩溃日志目录无同步。动作表全量清单留在 /tmp/wf_actions_all.txt（重启即失，可按 §10.5 命令重取）。

## 11. 2026-09-23 追加：钱迹对标 Stage 16（转账 / 账户 / 月维度流水 / 分类管理 / 连续记账）

> 背景：用户要求对照钱迹补齐体验差距（单用户、无共享）。竞品清单、差距矩阵与实施记录见 `docs/03-Qianji-Comparison.md`；Arena（gpt-5.5-instant）方案建议存于 `arena-outputs/arena-plan-2026-09-22T16-15-50-373Z.md`（方法论采纳：差距矩阵 → 分阶段实施 → 回归；功能取舍以仓库铁律与 docs 既有「不做」清单为准）。

### 11.1 已落地

1. **转账类型**（LedgerCore）：`TxnType.transfer`；所有聚合（monthSummary/rangeSummary/monthlySeries/dayAggregates/今日支出/分类排行）显式排除转账——转账只动两端账户余额，不进收支/预算/日历/统计。`MoneyFormatter.transaction` 转账无正负号。手动记账页类型分段「支出｜收入｜转账」，转账模式为「从 → 到」双账户选择（同账户不可两端）。
2. **账户体系**：新 `Account` 模型（名称/SF Symbol/排序/初始余额/隐藏，内置 4 个：现金/微信/支付宝/银行卡）；`Transaction.accountName/toAccountName` 可选列（**轻量迁移安全**，同 §8.3 结论）；旧账本按支付平台一次性回填（wechat→微信、alipay→支付宝、other/unknown→现金，UserDefaults 标记幂等）。余额口径 = 初始 + 收入 − 支出 + 转入 − 转出；「不计入统计」仍影响余额（钱确实动过）。计算在 `LedgerCore.AccountBalancer`（可测）。
3. **记账链路带账户**：手动记账页账户 chips（默认账户 = 上次使用，AppStorage 记忆）；OCR 确认页按识别平台预选账户（chips 可改）；快捷指令横幅落账按平台映射账户；手动/详情/复制均读写账户。
4. **流水页月维度**（钱迹口径）：列表模式 = 月切换 ‹ › + 「今天」+ 当月收支汇总头（不受筛选影响）；搜索或筛选激活自动切「全部时间」模式（提示条 + N 笔 + 「回到当月」）；日分组 header 点按即补记该日；行副标题含账户名（转账行显示「从 → 到」标题 +「转账」副标题）。
5. **高级筛选 sheet**：类型（全部/支出/收入/转账）+ 分类多选 + 账户多选（转账任一端命中即算）+ 时间范围（从/到 DatePicker）；草稿-确定两段式，重置一键清空；筛选按钮带激活态与计数角标。
6. **分类管理**（设置 → 记账 → 分类管理）：支出/收入分段；新建/编辑（名称 + 40 个 SF Symbol 图标宫格，颜色按名称哈希自动分配且稳定）；**名称查重**（同类型内不可重名，钱迹口径）；拖动排序持久化；隐藏/恢复（隐藏后不进记账网格，历史账单不受影响）；删除（仅自定义）：账单归「其他」+ 删该分类预算 + 商户记忆改指「其他」，删除前展示受影响笔数；**改名级联**：账单/预算/商户记忆同步改名（名字引用的一致性维护）。
7. **我的账户页**（设置 → 记账 → 我的账户）：净资产卡 + 账户列表（图标/本月支出/余额，负余额红色）+ 新增账户（可标负债=负初始余额）+ 编辑/隐藏/删除（内置账户只能隐藏）；页内「转账」快捷入口直达转账记账。
8. **连续记账**（钱迹「再记」对标）：手动记账保存后出现「已记账」覆盖层，默认 1.6s 自动收起，可点「再记一笔」保留类型/账户/分类并重新聚焦金额。
9. **兼容层**：备份 v2（+账户清单 + 账目两账户字段；**v1 旧备份仍可恢复**，decode 接受 {1,2}）；CSV 增「账户/转账对方账户」列 + 转账中文类型；演示数据含转账与账户示例；DEBUG 审查路由新增 `-show accounts/categories/transfer/filter`。
10. **自定义分类颜色**：`CategoryStyle` 对非内置名按名字哈希从 12 色板取稳定色（零模型改动）；分类行图标优先读存储 symbol（内置名仍走名字映射）。

### 11.2 验证记录

- LedgerCore：`swift test` **88/88 通过**（新增 TransferAndAccountTests 10 项：转账不进月汇总/日历格/年览/分类排行、余额公式、不计入统计仍影响余额、余额排序含未知账户追加、accountFlows 排除转账且守区间、转账格式化、rawValue 回环）。
- App 层：`xcodebuild test`（iPhone 18 Pro 模拟器，iOS 27）**AppSmokeTests + OCRFixtureSmokeTests + LedgerWalkthroughUITests 全部通过**；走查扩至 15 步，新页面（我的账户/分类管理/筛选/转账模式）纳入真实点击走查并带 keepAlways 截图（Light + Dark 各一轮，归档 `build/screenshots-stage16/{light,dark}/`）。
- 走查修出的三个真问题：①管理页 List 行 Button 缺 `.buttonStyle(.plain)` → 整行渲染成链接蓝（已修）；②List 强制 `editMode .active` 会禁用 swipeActions → 改为 EditButton 切换编辑态（已修）；③测试环境系统语言为英文且键盘弹着时点 Tab 会被拦截 → 走查先点「Close/取消」收键盘再切 Tab。
- 兼容冒烟：AppSmokeTests 含转账 CSV 断言（新表头 + 账户列 + 中文「转账」类型）；SwiftData 老库升级路径 = 可选列加列（§8.3 已验证过的机制，本轮同法）。

### 11.3 本轮明确不做（记入待办池）

二级分类（钱迹有，网格/统计口径成本高）、标签、周期记账、报销三态、批量编辑、Widget、多币种、主题头图、自绘数字键盘（铁律：不自绘键盘）、微信/支付宝账单导入、云同步/共享（用户明确不要）。

### 11.4 待用户真机验证（新增性质）

1. 真机升级安装（老账本）→ 首启账户回填是否正确（微信/支付宝账单各查一笔）。
2. 转账 + 资产页余额在真机上核对一遍（尤其信用卡负余额场景）。
3. 旧备份 v1 文件恢复演练（导出过的用户）。

> **2026-09-23 追加：Arena 独立复审轮（docs/04）**。把本轮全部产出提交 Arena（gpt-5.5-instant）复审，其返回的「独立验收提示词」由代理在仓库执行：①补 2 个最小测试（v1 旧备份解码恢复 `testV1BackupStillDecodableAndRestorable`、分类改名/删除级联 `testCategoryRenameAndDeleteCascade`）→ AppSmokeTests 8/8；②静态审计 grep：网络 API 0、第三方依赖 0、try!/fatalError/TODO 0、Double 仅用于显示比例（金额存储计算全 Int64 分）；③全量重跑全绿（LedgerCore 88/88 + App 8/8 + UI 走查 15 步）。三节式审计结论（自测方案 A 模拟器/B 真机+发布前最小必测集、遗漏与补充、达标判断）落在 `docs/04-SelfTest-Plan.md`：**有条件达到「与钱迹功能和使用体验基本一致」，放行条件 = docs/04 §B 标★真机项（升级回填/二次启动幂等/转账余额/v1 备份恢复/OCR 冒烟）**。

## 12. 2026-09-23 追加：用户确认主链路「快捷指令截屏 → 跳进 App → 自动识别」；指引页快速版前置 + UI 走查竞态修复

### 12.1 需求审计结论：无代码缺口，纯装配问题

用户提出「我需要一个功能：通过快捷指令截屏，然后跳转到记账app，然后自动识别」。逐段核对现有实现：

| 用户描述 | 对应实现 | 状态 |
| --- | --- | --- |
| 通过快捷指令截屏 | 「截屏」动作 → `RecordScreenshotIntent.image`（`supportedContentTypes:[.image]` + `connectToPreviousIntentResult` 自动接线，§7 第二轮修复） | ✅ 已实现 |
| 跳转到记账app | `openAppWhenRun = true` → 系统把 App 带到前台、意图在 App 进程内执行 | ✅ 已实现 |
| 自动识别 | `InboxStore.enqueue` → 三路消费（冷启 `.task` / 进程内通知 / 回前台兜底，§7 第三轮修复）→ OCR → 确认页自动弹出 | ✅ 已实现，真机 1.3s（§10.2 同管线） |

即 App 内指引页原步骤 5「简化版」。用户之所以当作新需求：入口埋得深（排在 54 动作横幅配方之后）且标题叫「简化版」。处理 = 引导前置，不改功能代码。

### 12.2 指引页打磨（`ShortcutGuideView`，无功能代码改动）

1. 顶部新增「两条路线，都只需装配一次」选择卡：先配快速版（步骤 5）跑通，再按需装配横幅版（步骤 4）。
2. 步骤 5 改题「快速版：截屏 → 跳进 App 自动识别（推荐先配这条）」，正文补齐装配与触发细节：两个动作自动接线（含未连接兜底手势）、指给 轻点背面/动作按钮、或命名后对 Siri 说「截图记账」；新增关键坑提示——**触发器必须指整条快捷指令，不能单独触发「记一笔」**（单独触发无截图来源，会弹文件选择器）。
3. 步骤 4 标题去掉「推荐」字样（避免与快速版双推荐打架），改「进阶：横幅确认（不打开 App，全程留在付款页）」。
4. 顺手修视觉瑕疵：步骤 4 文案里 `**…**` Markdown 星号被 `Text` 原样渲染（`Text` 不解析 Markdown），改用「」强调。
5. 步骤编号 1–6 保持不变（历史文档交叉引用「步骤 4/5」仍有效）。

### 12.3 UI 走查测试：`fab.手动` 间歇失败根因与修复

- **现象**：走查第 2 步点 `fab.手动` 间歇报 `Automation type mismatch: computed Button vs PopUpButton`，同一晚 3 过 4 败；重启模拟器、甚至 `simctl erase` 抹掉重灌均复现，一度疑为本轮改动引起（机制上不可能：改动只在 `ShortcutGuideView` 文案，不在 FAB 流程）。
- **根因**：`EntryFAB` 展开 **3 秒无操作自动收回**（UI 方案 §3.2）。测试在「存在性断言 → 截图附件 → 点击」之间耗时可变，点击一旦落在收起动画进行中，iOS 26 XCUITest 对瞬时 SwiftUI 节点的类型解析失真即报错。此前通过 = 时间裕量内；失败 = 环境稍慢越界。**与 App 代码无关，纯测试竞态**。
- **修复**：① 查询改 `descendants(matching: .any)` 按 identifier 匹配（不预设类型，无类型矛盾可报）；② 存在后立刻点、`snap` 挪到点击之后（把 存在→点击 的窗口压到远小于 3s）。
- **顺带**：走查并入本轮新段落「设置 → 快捷指令设置」（滚动到步骤 4/5 区域断言 + 2 张 keepAlways 截图：顶部路线卡、快速版步骤 5），指引页自此进永久走查。该段与并行 Stage 16 轮对 UITests 的改动（键盘收起、§9.5 新页面、入口滚动查找）同文件合并无冲突。

### 12.4 验证记录

- 全量绿（iPhone 18 Pro 模拟器）：LedgerCore **88/88**（SwiftPM）+ App smoke **8/8** + UI 走查 **9 通过 / 1 跳过**（含新增指引页 2 步）。
- 指引页渲染人工核对：顶部路线卡、步骤 4 星号清理、步骤 5 长文案折行均无瑕疵（走查附件 10/11 + 模拟器直截双确认）。

### 12.5 剩余（用户侧，2 分钟装配 + 一次真机端到端）

1. 手机上新快捷指令 =「截屏」+「记一笔（识别截图）」（参数自动接线）。
2. 指给 轻点背面（或 iPhone 16 动作按钮）；真实付款页轻点 → App 自动跳出、确认页弹出（识别 ≤2s）→ 点「确认记账」。
3. 北极星核对：截图 → 记账完成 ≤5 次点击、≤12s。

### 12.6 Arena 复审轮（同日）

- 本轮总结提交 Arena（gpt-5.5-instant）复审，Prompt 与回答存档：`arena-outputs/prompt-2026-09-23-quickflow.md`、`arena-outputs/arena-review-quickflow-2026-09-22T23-52-14-945Z.md`（trusted: false，仅作建议）。
- Arena 产出「发布验收负责人」复审提示词（分层自测矩阵 A–E / 装配检查单 / Golden Path 最终验收 / 15 项 Pass Gate），并点名三个最易漏的审计点。对这三点当场用代码核实：
  1. **三路消费 exactly-once**：`checkInbox` 的 `guard inboxImport == nil` + `pending()` 破坏式读（读→clear→返回）同在 MainActor 同步段，结构上保证单消费者，**核实安全**。
  2. **连续两次快捷指令**：确认页还开着时第二张截图入收件箱后无人再消费（通知是一次性的、 dismissed 后无重查），要等下次 scenePhase active 才弹——**有界延迟非丢单**（数据留在收件箱），P2 改进：sheet onDismiss 后补一次 `checkInbox()`。按「不擅自扩大 scope」原则本轮只记录不修改。
  3. **截图临时文件生命周期**：消费即清目录；App 被杀未消费 → 下次冷启动 `.task` 恢复消费；坏文件读取失败也已 clear 自愈——**核实安全**。
- Arena 预期结论与本项目一致：**B 档「功能实现已具备，但最终真机闭环尚未验收」**——差一次真机 Golden Path（付款页轻点背面 → 自动跳出 → 自动识别 → 确认记账，仅 +1 条账目、≤5 步 ≤12s）。

## 13. 2026-10-22 追加：Stage 17 定期账单（订阅 / 房租周期自动入账）

> 背景：用户明确提出「每个月都会有订阅会员和房租等费用，希望按每月订阅日期自动扣费入账」。§11.3 曾把「周期记账」列入不做池，本条为需求变更，用户直接要求，予以实施。Arena（gpt-5.5-instant）实施方案存档：`arena-outputs/arena-plan-subscription-2026-10-22T01-02-52-104Z.md`（trusted: false，仅作建议；采纳其「定期账单」命名、幂等/补记/暂停不补记/编辑只影响未来/月末闰年钳制等原则，按本仓库铁律裁剪：不建独立执行记录表——单机单进程用「模板 UUID + 自然日 key」查重即可；不做每天周期/12 个月预测/推送提醒，记待办）。

### 13.1 设计要点（核心决策）

1. **纯本地补账模型**：iOS 无后台常驻，到期入账在 **App 冷启动（MainTabView `.task`）与回前台（scenePhase .active）** 两个时机执行 `LedgerStore.RecurringBills.processDueBills`，幂等可反复调用；几天/几周没打开 App 的缺口一次补齐。补记的账 `transactionDate` = 发生日 + 处理时刻的日内时间（保留时间语义），自然日归属正确。
2. **幂等**：`Transaction.recurringBillUUID + recurringOccurrenceKey`（自然日 key "2026-10-22"）组合即事实唯一约束；已生成或被用户删除（skip 标记）的日子跳过。不建独立执行记录表（Arena 方案亦注明「不要求机械三张表」）。
3. **不悄悄补历史**：新建账单 `effectiveFrom = 创建时刻`，开始日期只影响未来；改周期结构（周期/扣费日/开始日期）时 `effectiveFrom` 前移到当天且清空 skip 标记；只改金额/分类/账户不动窗口——历史账目永不回改，未来按新值。
4. **暂停/恢复**：暂停立即停发；恢复把 `effectiveFrom` 重置为恢复日——暂停期间缺口不补记（与「未打开 App 漏记」靠 effectiveFrom 区分，即 Arena 方案的暂停区间语义的最小实现）。
5. **删除语义**：删除自动生成的交易 → 该期记入 `skippedKeys`，永不悄悄重生；删除账单模板 → 停止未来入账、历史保留（凭冗余 `recurringBillName` 仍可溯源，模板没了名字还在）。
6. **日期引擎（LedgerCore `RecurringEngine`）**：每月 day 1–31 小月钳月末且**锚点不漂移**（2 月 28/29 后 3 月仍回 31 日）；每年支持 2 月 29 → 平年 2 月 28；每周按 Calendar.weekday。全部按 Calendar 自然日语义，dayKey 与时刻无关。
7. **周期范围**：每周/每月/每年三档（不做每天——单机记账场景无意义且易刷屏）。

### 13.2 落地清单

- **LedgerCore**：`RecurringEngine.swift`（RecurringRule + occurrences/nextOccurrence/dayKey）+ `TxnSource.recurring`。
- **模型**：新 `RecurringBill`（模板：名称/金额/分类/账户/周期结构/startDate/endDate?/status/effectiveFrom/skippedKeys/pausedAt）；`Transaction` 增 `recurringBillUUID/recurringOccurrenceKey/recurringBillName`（全部可选列，§8.3 轻量迁移安全）。
- **存取层**：`LedgerStore.RecurringBills`（processDueBills / pause / resume / applyScheduleEdit / deleteTransaction(带 skip) / deleteBill / transactions(of:)）。
- **UI**：设置 → 记账 → **定期账单**（`BillsView`：本月预计/已入账/待入账三口径概览 + 「即将扣费 7 天内」+ 账单列表（暂停 chip、滑动暂停/恢复/删除）+ 新建/编辑 sheet（`BillEditSheet`：周期/扣费日联动「下一期」预览、金额校验））；流水行标题显示模板名 + `arrow.triangle.2.circlepath` 循环标记；详情页「定期账单」来源行；流水搜索覆盖账单名。
- **触发**：MainTabView `.task` + scenePhase active + BillsView onAppear（三处都幂等）。
- **兼容**：备份格式 **v3**（+定期账单模板 + 账目三个溯源字段；v1/v2 旧备份仍可恢复）；`clearAll` 连同模板一起清；演示数据含房租（历史月补账效果）/iCloud/暂停年卡三例。

### 13.3 验证记录

- LedgerCore：`swift test` **102/102 通过**（新增 RecurringEngineTests 14 项：月末钳制锚点、闰年 2/29、周/年窗口边界、跨年、长窗补记、dayKey 时刻无关、规则归一化）。
- App 层：`xcodebuild test -only-testing:LedgerTests` **全绿**（新增 RecurringBillStoreTests 15 项：到期入账、重复执行不重、三月补记、新建不回补、31 日落库、暂停停发、恢复不补暂停期、结构编辑前移窗口、金额编辑只影响未来、删除 skip 不重生、结构编辑清 skip、删模板留历史、多账单独立处理）。
- 截图审查（iPhone 18 Pro 模拟器，新增 `-show bills` / `-show billNew` 审查路由，Light + Dark）：概览三列、账单行（暂停态灰色胶囊、无「下次」）、新建表单（默认「每月 1 日」、开始日期自动带到下一期 11/1、footer「下一期」预览联动）渲染正常，无截断/重叠/对比度问题，暗色模式正常。
- 数据库硬核对（sqlite 直查 default.store）：演示账单房租 4 期（7–10 月 1 日）+ iCloud 2 期（9/15、10/15）全部按日补齐，暂停的健身年卡 0 生成——引擎与补账链路端到端正确。
- UI 走查（LedgerUITests，15 步全流程点击）：**通过**（首轮「手动记账页未打开」为 §12.3 已记录的 FAB 3 秒自动收回竞态，重跑即过，与本轮改动无关）。

### 13.4 [Needs Device Test]

1. 真机冷启动/回前台补账时机实测（连着几天不开 App，缺口一次补齐且无重复）。
2. 每月 31 日账单跨 2 月的实机入账日期核对。

### 13.5 待办（P2）

- 未来 12 个月定期支出预测（Arena 建议，按周期逐笔算而非月费×12）；「即将扣费」本地通知推送（当前仅页内展示）；结束日期（endDate 模型已留，UI 未开放）；每天周期；提醒确认模式（电费水费金额浮动场景，到期提醒人工确认后入账）。

### 13.6 Arena 复审轮（2026-10-22 同日，第 1 轮）

- 实施总结提交 Arena（gpt-5.5-instant）复审，回答存档 `arena-outputs/arena-review-subscription-2026-10-22T02-33-07-634Z.md`（trusted: false）。Arena 结论：整体完成度高、架构无需重构；提出 3 个正确性风险 + 3 个业务逻辑修正 + 测试清单。
- 逐条核实后的处置：
  1. **【采纳·P0】自然日 key 日历/时区策略**：原实现用 `Calendar.current`，跨时区旅行会让 dayKey 漂移（幂等失效/重复入账风险）。→ 新增 `RecurringCalendar`（公历 + Asia/Shanghai，中国无夏令时、单用户简体中文 App 的最简稳定方案），入账/概览/表单预览/演示数据全部统一切换；LedgerCore 补跨 UTC 边界稳定性测试。
  2. **【采纳·P1】概览口径**：「本月预计」改为整月计划口径；「待入账」改为独立逐笔计算（不再用预计−已入账，手动改过某期金额后不再失真）；预计 = 已入账 + 待入账；已生成 key 按模板分组（同日多账单不互相误判）。
  3. **【核实·无需改】并发 exactly-once**：三个触发入口全部主线程同步执行（函数内无 await），查重与插入之间无交错点，@Environment modelContext 亦 mainActor 绑定——结构上已串行化；论证固化进 `processDueBills` 注释，并补 20 次连续触发测试。
  4. **【核实·无需改】删模板后溯源**：交易的三字段（UUID/key/名）在模板删除后全部保留，同名新建模板是新 UUID 不会错误关联（Arena 自述「若已保留即满足」）。
  5. **【补测试·P0-1 回归】**删历史期 → 改周期结构 → 反复补账：窗口前移保证历史永不重生。
  6. **【补测试·Arena 点名 A】**备份恢复后补账幂等：v3 备份完整保留模板 UUID/发生日 key/跳过标记，恢复到全新容器后补账只生成新一期。
  7. **【明确规则·方案 A】**改金额后补记旧缺口 = 未生成期次统一按当前模板金额（轻量定位，不引入版本表）；测试固化该语义。
  8. 补记时间戳展示优化（UI 优先显示自然日）记入 P2（Arena：非必须，不建议为此重构）。
- 测试基线更新：LedgerCore **103**（+时区稳定性）；AppTests RecurringBillStoreTests **19** 项（+20×防重/备份恢复幂等/改金额补缺口/删后改周期回归）。

### 13.7 Arena 复审第 2 轮与最终裁决（2026-10-22 同日）

- 第 2 轮在新会话页进行（旧页已用满 2 轮对话，遵守每页 ≤2 轮约定）。Arena 对八项处置全部评价「通过」，并提出 4 项「待核实」边界 + 最终结论前置条件。
- 四项核实与处置：
  1. **保存失败处理**：`processDueBills` 保存从 `try?` 静默改为显式 do/try/catch——失败即 `context.rollback()` 并返回 0，不留半持久化状态，下次触发从头重补（不重复不丢账）。
  2. **改交易日期后的幂等（Arena 最优先项）**：发生日 key 为入账时固化的存储字段，编辑交易只改 `transactionDate` 不重算 key；补测试 `testEditingTransactionDateKeepsOccurrenceKeyStable`。
  3. **非空库恢复**：恢复策略 = 按 UUID 合并（同 UUID 整条更新），补测试同备份连恢复两次交易数恒定、恢复后补账只生成新一期。
  4. **概览日期边界**：待入账窗口 [max(生效日,开始日,月初), 月末] 含未来发生日、排除生效日前锚点日、尊重结束日期（代码核实 + 整月口径实测）。
  - 附带确认：流水行「今天/日期」标签用系统日历属纯展示细节（跨时区旅行可能与账本日历差一天，数据语义不受影响）→ P2。
- **Arena 最终裁决（存档 `arena-outputs/arena-review-subscription-final-2026-10-22T02-43-15-735Z.md`）**：「P0 未发现遗留；P1 未发现需整改；P2 待办合理；**最终结论：无需改进**，可结束本轮审查，无需继续增加防御性设计或扩大改动范围。」（并注明结论基于实现说明与测试结果，非源码直接审计。）
- 最终测试基线：LedgerCore **103/103**；LedgerTests **29 全绿**（定期账单端到端 21 项）；UI 走查回归通过；第 2 轮复审后的模拟器实测：预计 ¥2,621 = 已入账 ¥2,621 + 待入账 ¥0 与数据库逐笔一致。

### 13.8 真机反馈修复（2026-10-22 部署后）：开始日期在未来的账单「下次」早于开始日期

- **现象（用户真机）**：房租账单扣费日每月 10 日、开始日期 2026-12-01，保存后列表行显示「下次 11月10日」（早于开始日期）。
- **根因**：入账引擎窗口正确（下界含开始日期，11 月不会实际入账），但展示层两处——列表行「下次」与「即将扣费 7 天内」——只从"今天"起算周期规则，未把 max(生效日, 开始日) 作为下界。纯展示 bug，无误扣。
- **修复**：新增 `LedgerStore.RecurringBills.nextDisplayDate(of:now:calendar:)`（下界 = max(now, 生效日, 开始日)，结束日期已过返回 nil，可单测），列表行改用它；「即将扣费」窗口下界同口径。补 3 个回归测试（未来开始日期→12-10、常规账单不变→11-01、结束日期后→nil），并断言 11 月引擎 0 入账、12-10 首笔。
- **语义说明（面向用户）**：开始日期是"从这天起才产生账单"的下界，实际扣费日由「扣费日」决定——每月 10 日 + 开始 12-01 的第一期是 12-10；想让房租在每月 1 日扣，把扣费日设为每月 1 日即可（下一期即 12-01）。

## 14. 2026-10-22 追加：Stage 18 储蓄计划（定期存款规划 + 增长曲线 + 策略对比）

### 14.1 需求与调研

- 用户需求：「增加定期存款功能，可查看储蓄金额和预估金额增长曲线；每月存 5000 元，怎么存收益最大化。」
- 全网调研（Exa + 知乎专栏/央行科普/建行理财/腾讯新闻/B站，2026-10-22）：十二存单法（流动性）、阶梯存款法（大额存量）、组合策略；**2026-10 利率环境**：国有大行挂牌 1 年 0.95%、3 年 1.25%、5 年 1.30%、活期 0.05%；股份行约高 20bp；城商/农商 1 年可达 1.30%、3 年 1.75%；部分银行 5 年期低于 3 年期（**利率倒挂**）；大额存单 20 万起 3 年约 1.55%–2.0%；储蓄国债 3 年 1.63%/5 年 1.70%（免税收益略高）；7 天通知存款约 0.3%–0.5%。结论：不存在统一最优解，收益最大化取决于利率结构 + 期限 + 流动性约束——App 只做同口径对比 + 透明假设，不承诺收益。
- Arena 第 1 轮方案（存档 `arena-outputs/arena-plan-stage18-deposit-*.md`）：核心采纳点 = 真·金融计算引擎（整数运算、事件驱动、统一期末估值口径）、策略参数化（不把某一存法当最优）、实际记录与模拟预测分离、利率标注来源时间可解释。

### 14.2 实现

- **LedgerCore `Savings.swift`**（纯 Foundation，无浮点参与计算）：
  - `SavingsMath`：整存整取单利利息 `本金分 × bp × 月 / 120000`（half-up，溢出钳制）；对月对日到期日（月末钳制/闰年）；收益率 bp；利率排版 `95 → "0.95%"`（纯整数）。
  - `BankTier`：3 档参考利率（国有大行/股份制/城商农商，2026-10 调研值，含 5 年期倒挂如实保留；界面标注「参考利率，实际以银行执行为准」）。
  - `SavingsStrategyKind`：策略 = 「每月新钱开什么存单 + 到期按什么期限滚存」参数化。四特例：`demand` 活期 / `monthlySlip1Y` 十二存单法 / `rollingLadder` 阶梯滚存（1 年期起步到期滚 3 年）/ `threeYearLock` 3 年锁定。到期本息**独立开滚存单、不与新钱合并**（保证阶梯语义）。
  - `SavingsProjector`：按月事件推进（活期月初结息 → 到期结算滚存 → 当月新钱开单 → 记录投影点）。口径：总资产 = 活期桶 + 在途存单本金 + 单利应计利息；`firstMaturityMonthIndex` = 计划内已结算首月与在途最早到期月的较早者；`nextYearAvailableCents` = 结束后 1 年内可到期取用（流动性）。转存利率 = 当前参考值为明确假设。
  - `SavingsStrategyComparison`：同现金流/同规划期/同口径跑 4 策略，期末资产降序。
- **App 层**：`SavingsPlan` @Model（新表，无迁移风险）；`LedgerStore.SavingsPlans`（monthAnchor 统一月锚点）；`SavingsHomeView`（列表/空态/删除）+ `SavingsPlanDetailView`（hero 预估卡 + 主图「预计总资产/累计本金」双线 + **利息独立小图**（面积图、独立纵轴）+ 到期节奏 + 策略对比（当前方案徽章、比活期多多少）+ 测算口径四行说明）+ `SavingsPlanEditSheet`（名称/月存/初始本金/开始月/规划期 1/3/5/10 年/存款方式/银行档位+利率明细）。入口 = 设置 → 记账 → 储蓄计划。备份 **v4**（含储蓄计划，v1–v3 仍可恢复）；清空数据含储蓄计划；`-show savings/savingsNew/savingsDetail` 截图路由；DemoData 演示计划（月存 5000 + 初始 2 万 × 12 存单 3 年）。
- **设计约束**：全程 Int64 分 + Int bp，图表纵轴转 Double 仅渲染；预估口径与"真实记账"严格分离（不产生交易、不与流水勾稽）；免责文案「不构成任何收益承诺」。

### 14.3 测试与审查

- **LedgerCore 129/129**（新增 `SavingsTests` 27 项：利息数学 half-up/溢出、对月对日/月末钳制/闰年、12 存单首年应计逐月手算 26126 分、第 13 个月到期滚存、阶梯滚 3 年、3 年锁定无到期、零输入、总资产不变量逐月断言、大金额不溢出、策略同现金流一致性与排序）。
- **LedgerTests 35（1 skip OCR 夹具）+ UITests 走查 2 项全绿**（新增 `testSavingsWalkthrough`：设置 → 列表 → 详情滚动全页 → 新建表单，7 张 keepAlways 截图）。
- 模拟器逐屏审查通过：列表/详情（Light×Dark）/空态/新建表单；数值抽验：期末 ¥203,065.94 = 20 万本金 + 3,065.94 利息（12 存单 3 年 0.95%，引擎=手算一致）。
- **过程中抓到并修复 3 个真问题**：①本金公式误把初始本金按月重复（投影+对比全错，测试抓住）；②`firstMaturityMonthIndex` 只看模拟后在途存单 → 十二存单法误报「首笔第 37 个月」（正确=第 13 个月，已修+回归测试）；③Swift Charts 同一 ForEach 内多条 LineMark 被连成一条线（锯齿）→ 每系列独立 ForEach；利息第三线叠主图仍互相干扰 → 独立小图方案。

### 14.4 Arena 复审（第 2 轮，实施完成后同页咨询；存档 arena-outputs/arena-review-savings-r2-*.md）

Arena 结论：MVP 基础具备，但「暂时不能回复无改进」——3 项 P0 核实项 + 若干 P1。逐条处理：

- **P0-1 应计/到期利息舍入口径**：核实代码本就符合其建议——到期结算一次性按满期限舍入；应计按「原始本金×利率×已存整月」整体重算（非逐月舍入累加）。新增 `testAccruedIsRecomputedFromPrincipalNotMonthlyRounding` 固化口径 + SavingsMath 文档注释。
- **P0-2 活期按月复利高估**：真实问题，已改——活期改为**按季结息**近似（每 3 个月把整季利息计入本金），UI 测算口径注明「活期按季结息近似（真实按日计息，以银行条款为准）」。新增 `testDemandQuarterlySettlement`（手算 12 个月 = 6,001,626 分）。
- **P0-3 Int64 溢出钳制**：核实输入边界（MoneyParser 上限 + 总月数≤600）下溢出不可达，按 Arena 意见降级处理：保留钳制为最后防线 + 文档说明 + 新增 `testBoundedInputsNeverHitOverflowClamp`（1 亿×600 月×999bp 不触发钳制）。
- **P1-1 估值表述**：hero 增加一行「按计划持有的模拟估值，含尚未到账的应计利息；提前支取按活期计息」。
- **P1-3「最优」表述**：对比区标题改「4 种常见方案同口径对比」，footer 明示「不是所有可能方案中的最优解」。
- **P1-4 档位表述**：测算口径与编辑页注明「档位是模拟参考场景，不代表任何具体银行当前可办理的产品利率」。
- **P1-5 流动性指标定义**：改「规划期结束后 1 年内预计到期本息（含活期余额，按各存单到期日计息；到期后按当前方案继续滚存）」。
- **P1-6 利率快照**：SavingsPlan 新增 3 个可选快照列（demandRateBpSnapshot 等，轻量迁移安全）；init 写入、编辑保存 = 用户确认按新利率重算（refreshRateSnapshot）；备份 v4 DTO 同步；新增 `testRateSnapshotLocksHistoricalPlan`。
- **P1-9 差额+锁定期代价**：对比行拆两行——绿色差额「比活期多约 X 元」+ 独立流动性说明行（修掉了拼接截断与重复文案 bug）。
- **P1-10 合规表述**：免责升级为「本功能仅用于个人储蓄规划与收益模拟，不构成收益承诺或任何金融产品推荐」；全 App 无「智能推荐」措辞（本就是确定性对比排序）。
- **记入待办（Arena P1/P2，不在本轮扩范围）**：收益优先/流动性优先双视图、图表点选单月、计算元数据 modelVersion、RateReference 来源结构、自定义利率（Arena 建议下阶段第一优先）、反向目标、利率情景、提前支取模拟、多期限混合、大额存单/国债。

回归期间 UITest 两次失败均非产品缺陷：新区块标题断言过脆（长标题 + `.any` 后代查询过重）→ 改 staticTexts + CONTAINS + 滚动循环；顺带抓到对比行重复文案 bug（deltaText 拼接 summary + 独立 summary 行并存）。

### 14.5 Arena 第 3 轮最终裁决（新页咨询；同页 2 次上限后按规则换页；存档 arena-outputs/arena-review-savings-final-*.md）

提交 R2 全部处理结果后，Arena 最终裁决：**通过（PASS）——「当前版本没有发现需要继续改进的问题。Stage 18 可以正式关闭，无须继续修改。」**
- P0：3/3 已关闭；P1 必要处理已完成；延期事项（流动性双视图/计算元数据/图表单月点选）可接受，不构成发布阻断。
- 数据兼容：利率快照可选字段 + 备份 v1–v4 恢复通过。
- 注明：裁决基于实现说明与测试结果，非独立源码审计。
- 评审循环结束条件满足（Arena 明确无改进意见），Stage 18 关闭。

### 14.6 已知待办（P2，非阻塞）

- 自定义利率覆盖（Arena 建议下阶段第一优先：Local Only 下利率变化只能靠 App 更新，用户自输实际利率最有价值）；真实存单录入与「计划 vs 实际」对照；到期本地提醒（UNUserNotificationCenter，需权限）；点击曲线查看单月明细；收益优先/流动性优先双视图；计算元数据（modelVersion/RateReference 来源结构）；大额存单/国债作为策略选项；反向目标计算（「5 年存够 30 万每月要存多少」）；利率情景模拟（升/降）；提前支取模拟。
- 真机项：无（纯本地计算，无 OCR/权限依赖；模拟器已覆盖）。利率数据为 2026-10 调研值，发布前可人工校准 `BankTier`。

## 15. 2026-10-22 追加：Stage 19 信息架构重构（储蓄计划一级 Tab + 流水/统计合并「收支」页）

### 15.1 需求与方案

用户需求：「把储蓄计划单开一个页面，将现有的首页、流水、统计和设置中的『流水』『统计』合并到一个页面中，确保每个页面的数据排版合理」。经 Arena.ai 两轮咨询定案（方案存档 `arena-outputs/arena-plan-2026-10-22T12-18-50-305Z.md`（总体方案）与 `arena-plan-merged-tab-r2-2026-10-22T12-27-21-727Z.md`（Q1–Q6 定案））：

- 底部 Tab 固定：**首页 ｜ 收支（arrow.up.arrow.down）｜ 储蓄计划（banknote.fill）｜ 设置**。
- 「收支」= 原流水 + 统计合并，顶部 segmented **明细 ｜ 图表 ｜ 日历**，inline 标题；+ 常驻右上，筛选按钮仅明细段。
- 月份状态：**明细 ↔ 日历共享流水月份**（页内状态，提升到容器）；**图表 ↔ 首页共享 `statsMonthOffset`**（原 key 不变），两组互不影响。
- 储蓄计划升为一级 Tab（large 标题），设置→记账旧入口删除；首页「最近交易·全部」→ 先落明细段再切 Tab，不重置搜索/筛选/月份。
- 数据层零改动（无新表、无迁移、金额仍 Int64 分）；纯信息架构调整。

### 15.2 实际改动清单（7 文件，零新增文件）

| 文件 | 改动 |
|---|---|
| `App/LedgerApp.swift` | `MainTab` 枚举去 `.stats` 增 `.savings`；新增 `txnSection` 状态（MainTabView 持有）；TabView 四 Tab 新结构；DemoRoute init 支持 `transactions/stats/calendar/savings/settings`（`stats` 兼容旧名落图表段） |
| `App/Features/Transactions/TransactionListView.swift` | 新增顶层 `TxnSection` 枚举（明细/图表/日历）；`TransactionListView` 改为三段容器（`@Binding section`，去 `flowMode`）；navigationTitle「收支」；`CalendarPane` 月份改 `@Binding` 与明细共享 |
| `App/Features/Stats/StatisticsView.swift` | `StatisticsView` → `StatisticsPane`（去 NavigationStack/导航标题，作为图表段嵌入；Month/Year/Custom 全部逻辑原样保留） |
| `App/Features/Savings/SavingsHomeView.swift` | 标题改 `.large`；入口注释更新 |
| `App/Features/Settings/SettingsView.swift` | 记账分区删除「储蓄计划」入口 |
| `App/Features/Home/HomeView.swift` | 仅注释（跳转行为由 MainTabView 注入闭包完成） |
| `UITests/LedgerWalkthroughUITests.swift` | 走查步骤同步新结构（「收支」Tab/明细图表日历分段/图表段断言/储蓄 Tab 直达） |

### 15.3 验证

- 全量 `xcodebuild test`（LedgerTests + LedgerUITests）：**38 执行 = 37 通过 + 0 失败 + 1 跳过**（OCR 夹具测试按设计跳过）。
- 模拟器逐屏截图（iPhone 18 Pro，Light + Dark）：首页 / 收支·明细 / 收支·图表（月/年/自定义）/ 收支·日历 / 储蓄计划（Tab 大标题）/ 设置（无储蓄入口）/ 筛选 sheet。两层 segmented 层级清晰、toolbar 无重复、明细首屏可见交易列表、储蓄大标题滚動收起正常。
- 踩坑复现（已沉淀记忆）：① simctl 截图早于渲染再现（3s 白屏，8s + 复核解决；快速 terminate→launch 循环会放大）；② `-statsTimeScope year` 失效——`TimeScope` rawValue 是中文「年/自定义」，启动参数须用中文值。

### 15.4 Arena 复审记录

- **R1**（复审存档 `arena-outputs/arena-review-stage19-r1-2026-10-22T13-32-18-113Z.md`）：整体实施与定案一致、架构取舍认可（@State 单一状态源、零新增文件）；提出 2×P1（本轮必须）+ 2×P2（验收必须）+ 1×P3（非本轮）：
  - **P1-1 图表段局部状态保留**：`customStart/customEnd/donutSelection` 由 StatisticsPane 内部 @State 提升到收支容器传 Binding（原统计 Tab 常驻语义，切段不重置）；`timeScope/monthOffset` 本就是 @AppStorage 不受影响。
  - **P1-2 跨 Tab/跨段自动化回归**：新增 `testArchitectureRules`（①首页「全部」→收支·明细断言；②明细↔日历月份同步双向断言；③首页切月→图表月份同步断言）与 `testDebugRouteStatsLandsOnCharts`（④`-tab stats` 落图表段）；补 a11y 标识 `home.recentAll`/`home.monthMenu`/`txn.month.header`/`txn.month.prev`/`txn.month.next`/`cal.month.header`/`stats.month.header`。
  - **P2-3 图表边界数据验收**：新增 DEBUG 种子 `-demoDataEdge`（`DemoData.insertEdgeCaseData`：大金额 ¥99.9 万+长分类名「数码配件与智能设备」+足额退款净支出归零+仅收入月）；截图验收通过：大金额不溢出、长分类名合理截断、单分类 100% 圆环正常、极端环比 chip 不破版、零支出月空态正确。
  - **P2-4 紧凑宽度与较大字体验收**：iPhone 17e 窄屏（首页/图表/储蓄）+ 18 Pro AX 大字档（明细/图表/储蓄）截图；据此修 4 处 AX 排版：`AmountText` 单行缩放（金额不再断成多行，全局组件）、明细月汇总头支出/收入单行缩放、图表月头单行缩放、分类支出空态卡片全宽（与卡片栅格一致）。
  - P3（容器语义改名 TransactionsContainerView / 枚举英文 case）：记录为后续重构，本轮不动。
  - **测试污染教训**：`testArchitectureRules` 初版切月后未复位，`statsMonthOffset`（@AppStorage 持久化）泄漏导致后续测试启动时首页显示「N月净支出」而误报「首页未加载」——测试收尾必须恢复全局态。
- **R2**（新页，终审存档 `arena-outputs/arena-review-stage19-r2-2026-10-23T03-32-41-480Z.md`）：**最终裁决「当前方案没有需要继续改进的地方，可以结束本次任务」**——P1-1/P1-2/P2-3/P2-4 四项全部通过；新发现四项裁定：测试污染已解决无须改动、并行储蓄计划细化轮共存集成状态接受（LedgerCore 153 + LedgerTests 45 + UITests 5/5）、储蓄行 AX 换行不阻塞（留存储蓄轮 UI 优化清单）、P3 命名整理维持延期。评审循环结束条件满足，Stage 19 关闭。


## 16. 2026-10-23 追加：储蓄计划细化轮（实际存入追踪 + 具体银行官方利率 + 自由期限 + 存法说明）

### 16.1 需求与调研

用户四点反馈（实际使用后）：①每月计划金额固定，但实际存入会有出入，要能记录；②「存多久」要输入框不要年数选择；③看不懂活期/十二存单法等方法差异，要通俗解释且要搜索网络经验分享；④银行档位要细分为建设银行、招商银行等具体银行，利率必须来自官方网站真实数据。

联网调研（2026-10-22）：
- **官网利率**（附录进 Arena 方案）：工/建/农/中/交（官方公告 2025-05-20 起）0.65/0.85/0.95/1.05/1.25/1.30；邮储官网 6M 0.86/1Y 0.98 略高；招商官网同大行档；中信官方公告（2025-05-21，居民档）0.70/0.95/1.15/1.20/1.30/1.35；兴业官网同中信；浦发官网未更新到最新轮 → 按公开报道口径标注；城商/农商参考档 5 年 1.60 < 3 年 1.75 倒挂如实保留。
- **存款经验**：央行 pbc.gov.cn 官方储蓄科普（十二存单法/阶梯/通知存款/利滚利/4分法/72定律）。
- Arena 方案存档：`arena-outputs/arena-plan-savings-v2-*.md`（P0/P1/P2 分级 + 七专家视角）。

### 16.2 实施内容

**LedgerCore**（新文件 `SavingsBank.swift`、`SavingsProgress.swift`）：
- `SavingsBank` 11 项（工/建/农/中/交/邮储/招商/中信/兴业/浦发 + 其他银行参考档），`SavingsRateSourceKind` 来源四级（官网公告/官网利率表/公开报道/参考估算）+ effectiveDateText + sourceNote（含官网入口文字）。旧 `BankTier` 三档保留兼容（旧计划不静默换银行），并加 golden test 锁定历史数值。
- `SavingsProgressCalculator`：日历月索引、区间外记录不计进度、最近 N 完整月达标数、完成率万分比、溢出钳制、负数忽略；`SavingsPlanBaseline` 冻结基数（月额修改不改写历史：累计计划 = 冻结值 + 之后月数×新月额，同月多次修改不膨胀）。
- `SavingsTargetMath`：不计利息保守反推（ceil 整数分，`((gap-1)/m)+1` 防溢出）。
- `SavingsStrategyGuide`：四策略 oneLiner/适合/优点/缺点/流动性星级（阶梯滚存文案如实标注"简化版"）。
- `SavingsProjection` 新增 `unmaturedPrincipalCents/latestMaturityMonthIndex/earlyWithdrawalValueCents`（期末提前支取估值，资金守恒已验证）；`conclusionText` 动态结论（按胜出策略属性生成括注、并列阈值 100 分含边界测试）。
- `SavingsStrategyComparison.run(bank:)` 按具体银行对比。

**App 层**：
- `SavingsPlan` 加列 `bankRaw/targetCents/baselinePlannedCents/baselineMonthIndex`（全 Optional，轻量迁移安全）；新表 `SavingsContribution`（uuid 关联计划，删计划级联清理）；`LedgerStore` Schema 注册；备份 **v5**（存入记录/银行/目标；v1–v4 仍可恢复；孤儿记录跳过；重复导入幂等）。
- 编辑表单：规划期自由输入（1–600 月 +「约 X 年 Y 个月」换算 + 快捷 chips）、银行 Picker（旧计划多「保留旧版档」项）、目标金额 + 静态反推、实时测算预览、存法说明入口、>120 月长期提示、编辑冻结基准/区间外说明。
- 详情页：新增「执行进度（实际存入）」区（本月计划/已存/橙±图标差额、累计完成率、区间外提示、目标进度条+VoiceOver、动态反推）；存入记录列表（增删改、删除确认、同月多笔）；对比区动态结论 + 每行「计划结束全部取出」第二口径 + 快照/当前表脚注；测算口径区（数据截至 2026-10、存款保险 50 万、名义值/通胀、进度口径、利率来源与官网入口）。
- 存法说明页：四策略卡 + 存钱小知识（通知存款 5 万起存/大额存单 20 万/国债提前兑取扣息/四分法/72 定律复利前提/存款保险同一机构本息 50 万）。
- 记一笔存入表单：金额>0 校验、日期规范到当天 12:00 + 按自然日禁未来、键盘工具条「完成」（decimalPad 挡工具栏的真实 UX 修复）。

### 16.3 验证

- LedgerCore `swift test`：**153/153 全绿**（133 → 153，新增 20：银行快照/来源诚实性/进度边界/溢出/反推/golden/双口径/动态结论/冻结边界/并列阈值等）。
- LedgerTests：**45 执行 0 失败 1 跳过**（OCR 夹具既有）；新增 9（银行快照优先级/旧档兼容/存入 CRUD+进度/级联删除/v5 往返/v4 兼容/孤儿跳过/幂等/冻结基准）。
- UITests：**5/5 通过**；新增 `testContributionFlow`（记一笔→滚找记录→左滑删除→确认→笔数回落）。
- 模拟器截图（iPhone 18 Pro，Light+Dark）：列表（副标题含已存）/详情（执行进度+橙色差额+动态反推+双口径对比+动态结论）/新建表单（期限输入框+目标金额）全部正确。

### 16.4 Arena 复审三轮（存档 arena-outputs/arena-review-savings2-{r1,r2,final}-*.md）

- **R1**（同页对话1）：2 确定 P0 + 4 核对 P0 + 10 P1。落实：双口径估值/动态结论/golden/幂等测试/P1 全部十项；核实后不成立 2 项（快照错配——save() 无条件刷新；uuid 非 Optional）。
- **R2**（新页对话1）：2 P0 待核查（资金守恒/冻结边界）+ 3 P1。核实：守恒成立（demand+滚存单本金含已实现利息，无遗漏重复）→ 降级文案披露；冻结语义"当月旧额次月生效"确认 → 补边界测试；并列文案限定"模拟收益口径"、存款保险补"同一投保机构本息合计/超出≠必然损失"、名义值补购买力。
- **R3**（同页对话2）：**最终裁决「无需改进」**——资金守恒/冻结边界/收益口径/信息披露/工程质量/架构取舍六项全部通过，可关闭复审。

### 16.5 本轮新坑（沉淀）

1. **残留 UITest runner 抢 App**：被中断的 xcodebuild 留下的 xctrunner 在模拟器里反复 terminate→launch，simctl 截图全白屏。解法：`pkill -f xcodebuild` + 杀模拟器内 uitests.xctrunner 进程。
2. **SwiftUI List 懒加载 a11y 树**：滚出屏幕的行从 XCUITest 树移除（视觉可见但 exists=false），大幅 swipeUp 单向滚动必然 overshoot；断言策略=「滚到底再 swipeDown 往回找」。
3. **Section header/行内 Text 匹配**：行内多 Text 可能合并为单一元素，断言优先用普通 Text（正文/结论行）。
4. **凌晨测试踩时间陷阱**：存入日期规范化到 12:00 再与"现在"比，凌晨运行会把当天误判未来——按自然日比较（`compare(_:to:toGranularity:)`）。
5. **`subtractingReportingOverflow` 无 by 标签**；`(gap+m-1)/m` 在 gap≈Int64.max 时加法陷阱 → `((gap-1)/m)+1`。
6. **arena.ai 回答 DOM 顺序坑再次出现**：新页首轮回答也可能在首个 div.prose——按内容特征定位提取，别默认 last。
7. 记录行金额 label 是「+¥123.45」，XCUITest 精确匹配要 CONTAINS。

### 16.6 已知限制（如实）

实际存入仍靠手动记录、不与流水勾稽、不管理真实存单；修改开始日期/期限不回补历史（区间外如实展示）；冻结基数不保证重建任意历史月额（产品未承诺）；利率为 2026-10 静态快照（浦发/城市档为报道/估算口径，UI 已如实标注）；日期 12:00 规范化按设备时区解释（仅面向中国大陆用户）。

## 17. 2026-10-24 追加：主计划轮（收支两段重排 + 储蓄主计划/备用方案/储蓄池 + 增长曲线升级 + 推荐引擎 + 利率明细 + 能力参考）

### 17.1 需求与方案
用户四点反馈：①收支三段（明细/图表/日历）数据冗余要重排；②储蓄 Tab 要直接是主计划详情页，其他计划作备用方案且建立在已有储蓄金额上；③增长曲线太简陋；④选银行后看不到利率数据，新建计划要有 1–2 个可解释的储蓄方案推荐。另要求以经济学/社会学专家视角补充优化点。
Arena 方案：`arena-outputs/arena-plan-savings3-txn-*.md`（页1对话1）。设计裁决：收支=两段（日历并入明细为可折叠月历+节律行，图表保持 statsMonthOffset 与首页共享——统计维度≠流水维度）；储蓄=主计划承载储蓄池（初始本金+全部存入记录，累计投入口径），备用方案=纯情景引用池值，切换=池整体随主计划转移；旧数据保守迁移（最早者为主，绝不静默合并资金，旧资金并入需用户确认）。

### 17.2 实施
- **LedgerCore 新文件**：`SavingsRecommender.swift`（硬筛 eligibleStrategies：存单期限须放进规划期；银行排序=来源可信度→同口径利息→固定序；输出≤2 方案「利息更多/用钱更灵活/随时可取」，reason/tradeoff/适用前提/银行差额披露含"低可信高息银行未经官网核验未作为首选"；`SavingsInput.make` 统一装配）、`SavingsPool.swift`（poolCents 累计投入口径；ensurePrimaryActions/switchPrimaryActions（含 moveInitial 本金随池转移）/mergeLegacyFundsActions；SavingsActualSeries 实际累计月序列（区间外不计、脏数据忽略）；SavingsMilestones（目标达成月/存款保险 50 万））、`SavingsCapacity.swift`（最近 3 完整月均结余五态 verdict + monthsSkipped 幸存者偏差披露 + 中性文案）、`SpendingRhythm.swift`（周一至五/周六日日均、单日峰值；不含节假日语义）。
- **数据层**：`SavingsPlan.isPrimary: Bool?`；LedgerStore.SavingsPlans 新增 primary/backups/snapshots/poolCents/ensurePrimary（幂等）/makePrimary/deletePrimary(promoting:)/mergeLegacyFunds/apply（纯函数动作序列单次 save，do/catch 失败返回 false，日志无金额）；备份 **v6**（isPrimary Optional，v1–v5 可恢复，恢复后 ensurePrimary）。DemoData：主计划（3 月前起、3 笔存入）+ 备用：3 年锁定。
- **储蓄 UI**：Tab 直达主计划详情（isRoot 模式：hero 增「累计投入（储蓄池）」、备用方案区（行=情景期末预计、左滑设为主计划/删除）、旧资金并入横幅、菜单=新建备用方案/切换/删除）；`SavingsGrowthChart`（实际累计绿实线+终点圆点、预计总资产今天前实线后虚线、计划本金灰虚线、今天竖线、首笔到期菱形、预计达标三角、期末>50 万存款保险参考线、chartXSelection 读数卡含"比计划多/少"对照计划本金、利息小图、实/虚线图例）；`BankRateDetailView`（7 档全表+逐档对比差额+全行 1/3 年速览+来源图标）；表单新增参考方案卡（采用只写存法与银行）+ 储蓄能力参考行 + 利率明细入口 + 已有主计划提示；切换确认弹窗动态披露备用旧资金并入。
- **收支 UI**：明细月头加月历开关（展开=周几行+MonthGrid+节律行+按日过滤条「只看 M月d日·N笔」+查看整月）；全局模式自动收起月历；删 CalendarPane（-8.8KB）；-tab calendar 兼容映射明细。
- **真 bug 修复（R1 复审前发现）**：List 行内「今天」「月历开关」默认样式 Button 整行接管点击，一次点击同时触发月份归零与展开（模拟器日志实测 monthOffset 1→0 与展开同帧）。修复：均 .borderless；新增 UITest 断言「展开月历不得改变月份」防回归。

### 17.3 验证
LedgerCore **186/186**；LedgerTests **53**（1 skip OCR）；UITests **5/5**。关键测试：守恒三连（重复切换幂等/切回守恒/v6 往返一致）、引擎确定性+同口径一致+文案禁用词、可信度披露、monthsSkipped、节律、里程碑、容量五态。截图：Light 全页（UITest 附件）+ Dark 储蓄详情；Dark 收支/图表因模拟器 wedged 未截（待补）。

### 17.4 Arena 复审轮（R1 页1对话2 → R2 新页对话1 → R3 同页对话2；存档 arena-outputs/arena-review-savings3-{r1,r2}-*.md 与 prompt-*-r3.md）
- **R1** 五风险点全部落实：切换原子性（apply 单次 save+do/catch+幂等测试）、备用转主本金语义（弹窗披露+守恒测试）、曲线口径（脚注：与灰虚线比执行差距/预测为原计划假设口径）、可信度排序（门槛+低可信高息披露测试）、月份状态（维持两套，语义分层）。
- **R2** 落实：save() 失败后脏上下文——apply 显式 catch+返回 false+调用方触觉门控（动作集完整，后续保存整套落库，无半套持久化）。
- **R3**：Arena 两次均只输出裁决提示词并明确「无法代替下裁决（看不到代码）」，未提出任何新改进项；其自定通过条件（P0 防护+守恒测试/无阻断 P1/无证实回归）逐项满足，复审循环按其标准收敛。诚实记录：无字面"无需改进"裁决语。
- **R1 过程新坑**：①arena 回答 DOM 乱序（新回答出现在首个 prose 块）→ 按内容特征提取；②wait 阶段可能把旧回答当稳定（chars 相同）→ 提取前核对块数。

### 17.5 已知限制（如实）
实际存入仍手动记录、不与流水勾稽；储蓄池为累计投入口径（无取出/实际利息记录，UI 已披露）；备用方案切换会将其旧资金并入池（弹窗已披露）；利率静态快照；Dark 收支/图表截图、利率明细/推荐卡专用截图、600 月点按性能、VoiceOver 真机、Face ID/快捷指令/Data Protection 真机项留待真机验证清单（见 AGENTS.md §4）。

## 18. 2026-10-26 追加：OCR 支付时间解析（确认页日期取截图支付时间）

### 18.1 需求与方案
用户需求：识别截图里的支付时间作为记账日期，而不是当前日期（原 §5 待办落地）。方案：解析管线新增 `PaymentTimeExtractor`（LedgerCore 纯 Foundation），`PaymentResult` 新增 `paymentDate / paymentDateConfidence`；确认页 `date` 初始值改为 `result.paymentDate ?? Date()`。三个入口（App 内选择器、快捷指令收件箱、DemoRoute）都经 `PaymentParser.parse`，自动全部生效。

### 18.2 版式覆盖与防御（全部有单测）
- 同行锚定：「支付时间 2026-09-19 14:32[:05]」（微信/支付宝成功页）置信 0.90；
- 两列布局：「交易时间」标签 + 同行右值（账单详情页，复用商户提取的 rightNeighbor）0.85；
- OCR 拆行：日期块 + 相邻纯时间块拼接（真实合入时分秒，不只是加分）；
- 无年份（账单列表行「9月19日 14:32」）：按当前年推断，落在未来回退一年（去年 12 月截图 1 月补记）；只识别到日期时缺省 12:00；
- 分隔符：`-` `/` `.` `年月日` 全支持（含 OCR 吞空格「19日14:32」）；
- 防御：显式年份 < 2010 拒绝（单号垃圾）；分量日历校验（2月30日拒绝）；任何结果不得晚于当前时间 + 10 分钟时钟容忍（显式年份的未来时间直接拒绝、无年份回退一年）；时间分量垃圾（25:99）时保留日期部分降级 dateOnly。
- 顺带收益：弱指纹（平台|金额|商户|分钟桶）改用支付时间后，隔天重导同一张截图也能命中查重（此前跨分钟即漏）。

### 18.3 UI 与确认页
日期选择器下方新增 tertiary 小字「支付时间识别自截图，可修改」（仅在识别到时显示）；未识别到完全维持旧行为。DemoRoute high 夹具补「支付时间 2026-09-19 14:32」行供模拟器截图审查。

### 18.4 验证
LedgerCore **208/208**（新增 `PaymentTimeExtractorTests` 22 条：各版式/无年份回退/未来拒绝/垃圾年份/单号行/拆行拼接/两列布局/置信度分层/管线集成）。App 侧全量测试见本轮完成报告。
- **工程坑（沉淀）**：① Swift 5 语言模式下裸斜杠正则字面量 `/.../` 需 `-enable-bare-slash-regex` 编译开关，包未开 → 改用 NSRegularExpression（Windows 工具链零改动）；② Swift 5 解析器不接受 `guard let x = seq { 尾随闭包 } else`（报"expected else after guard"）→ 用 `max(by:)` + 括号。

## 19. 2026-10-26 追加：收支明细空态锁死修复（Stage 22；搜索栏随 List 一起卸载）

### 19.1 现象与根因
用户实报：明细搜索栏拼音还没拼完，页面就变成「没有找到相关账目」空态，而且再也回不去。根因在 `TransactionListPane.body`：`sections.isEmpty` 时用 `ContentUnavailableView` **整体替换** `list`，而 `.searchable`、月头（‹ › / 今天）、「回到当月」「查看整月」全部挂在 `list` 内部，随之一起从视图树卸载；`searchText` 归父视图、留着 "w"，sections 永远为空，切段/切 Tab 都救不回来，只能杀 App。与拼音本身无关——任何 0 匹配输入都触发，拼音组合态（w / wa / wai）只是让它必然发生。
同根因还有三个变体，之前都没被发现：②月历选中一个没账目的日期 → 提示写着「点上方“查看整月”」，按钮却随列表消失；③切到一个没账目的月份 → ‹ › 消失无法切回，文案还误报「这个筛选下没有账目 / 点右上角回到当月」（右上角只有 +，根本没有筛选）；④筛选无结果 → 「回到当月」消失，只能靠筛选 sheet 里的重置。

### 19.2 修复（Arena 方案 A；方案存档 `arena-outputs/arena-plan-txn-search-empty-*.md`，任务 prompt `prompt-2026-10-26-txn-search-empty*.md`）
- **List 常驻**：只有 `transactions.isEmpty`（一笔账都没有）才走全屏空态；其余空结果在 `ForEach(sections)` 前渲染一个 Section 内的 `ContentUnavailableView`（clear 行底 / 零 inset / 隐藏分隔线 / 纵向 `DS.s8` 留白、不设固定高度）。搜索栏、月头、月历、日过滤横幅、全局横幅全部保留。实测空态在列表剩余区域垂直居中，Light/Dark 原生观感。
- **空态四分流** `EmptyResults`：搜索无结果 / 筛选无结果 / 选中日无账目 / 空月，各有标题 + 可操作提示，提示点名的按钮都真实存在于页面上；空月文案改为「这个月没有账目 / 换个月份看看，或点右上角 + 补一笔」。
- **「回到当月」= 清搜索 + 清筛选 + `monthOffset = 0` + `selectedDay = nil`**（Arena 复审抓到：原来只清前两项，用户在 7 月搜过东西会被送回 7 月，按钮说谎）。搜索栏自带取消键仍是「只清搜索、不动月份」，两条路径语义不同且都可用。
- 搜索词 `trimmingCharacters(.whitespacesAndNewlines)`：纯空格不进全局模式。
- **金额搜索落地**：搜索框一直承诺「金额」但从未匹配。LedgerCore 新增 `AmountSearch`（纯字符串：查询与 `MoneyFormatter.digits` 都去千分位 / 空格 / ¥ 后子串包含；只有含 ASCII 数字的查询参与，纯 `.` `,` 不会借两位小数/千分位格式命中全部；"25,5"→"255"；负号不做方向语义）。
- IME 裁决 [Engineering Decision]：不做防抖、不碰 marked text——结构修掉后组合态只是短暂空态行，候选字上屏即恢复；系统邮件/备忘录同样边组合边过滤。
- 横幅两个按钮加 `.buttonStyle(.borderless)`（List 行内默认样式会整行接管，点横幅文字也会触发）。

### 19.3 验证
LedgerCore **212/212**（+`AmountSearchTests` 4）；LedgerTests **53**（1 skip 既有）；UITests **9/9**（+4：`testSearchEmptyStateRecovers` / `testSearchEmptyStateSurvivesSegmentSwitch` / `testCalendarAndMonthEmptyStatesRecover` / `testFilterEmptyStateRecovers`，每条都断言「空态出现 → 恢复按钮仍在 → 点击后内容真的恢复」，附件 e1–e4 即 Light/Dark 截图验收源）。Arena 复审一轮即「无需改进」（`arena-outputs/arena-review-txn-search-empty-r1-*.md`）。
- **[Needs Device Test]**：真机简体拼音键盘输入 `waimai` 不选候选，观察搜索栏不消失、键盘不收起、上屏后恢复；最大辅助字号下空态/横幅不裁切；VoiceOver 能独立读到「回到当月」「查看整月」。
- **工程坑（沉淀）**：给 HStack 这类容器挂 `.accessibilityIdentifier`，SwiftUI 会把整个容器合并成一个 a11y 元素，里面的按钮对 UITest / VoiceOver 不再单独可达（原 `txn.dayFilter.banner` 让 `txn.dayFilter.clear` 找不到，UITest 先红、删掉容器 identifier 即绿）。**容器只在确实要合并朗读时才加 a11y 修饰符（如 DayCell），可点元素的 identifier 挂在元素自身。**

## 42. 2026-12-11 追加：开源发布 GitHub（Stage 45）

### 42.1 发布物与排除清单

公开仓库 `github.com/shuxialiang77-art/screenshot-ledger`（main，commit 9720f32 起，MIT，署名 shuxialiang77-art；git 身份用 repo 本地配置 + GitHub noreply 邮箱，不动全局）。191 个文件入库：全部源码（App/Widget/Packages/LedgerCore/AppTests/UITests）、project.yml、mac-setup.sh、AGENTS.md（状态段翻新）、docs/ 全部 6 份、scripts/（Windows 遗留留作记录）、`App/Fixtures/` 合成样例 ×2（测试运行时经 Bundle.main 读取，必入库）；新增 README（重写+内嵌 AI 部署提示词）/DEPLOY.md/CONTRIBUTING/SECURITY/LICENSE/.github/workflows/swift-test.yml。

排除（.gitignore 本轮扩充）：`支付截图/`（**9 张真实截图，此前不在 .gitignore，本轮最大险情**）、`Fixtures/private/`（既有）、`build/`、`.dd/`（隐藏构建产物含本机绝对路径）、`arena-outputs/`、`UI-完整优化方案.md`、`钱迹对照-十大优化点.md`、`mac-stage15.sh`（引用 ~/Downloads 一次性路径）、`.zcodeignore`。保留标识：`com.liangshu.ledger` bundle id / `group.com.liangshu.ledger` App Group（改动破坏小组件与深链；真机签名冲突者按 DEPLOY.md §6 自改）。

### 42.2 验证记录

- 本机 `swift test --package-path Packages/LedgerCore`：**561/0/0 全绿**（0.65s）。
- 暂存红线核查：`git status --short` 逐项过滤，红线路径零命中。
- **E2E 独立部署验证**：全新上下文 AI 智能体，输入仅 README 提示词+仓库地址——xcodegen 2.46 生成工程 → 561 全绿 → 模拟器（iPhone 18 Pro / iOS 27）构建安装启动 → `-demoData` 首页数据可见（L4，截图佐证）→ XCUITest 抽查 **3/3 真实点击通过**（testWalkthroughTapAndType 全链路记账 / testSearchEmptyStateRecovers / testQuickTextFillsManualEntryForm「奶茶 15」识别，L5）。截图存 `build/verify/`（已 ignore）。
- E2E 发现并修复两处文档偏差：欢迎页主按钮实为「**开始记账**」（README/DEPLOY 误写「开始使用」）；`simctl uninstall` 不清 cfprefsd 域 → `hasOnboarded` 跨重装残留（补入 DEPLOY §7 故障排查）。
- **URL 全新 clone 腿补测**（智能体当时复用了本地目录）：`git clone` 拉取 → 同 commit 9720f32 → 红线零泄漏 → 新目录 swift test 通过。
- arena.ai 方案先行存档：`arena-outputs/arena-plan-opensource-2026-12-10T19-09-07-877Z.md`（六阶段拆解；采纳三档文件清单/提示词三处布局/「不预设未核实事实」「已配置≠已验证」原则）。

### 42.3 遗留与状态

- CI（LedgerCore swift test on macos-latest）：已配置；**首跑因 GitHub 免费 macOS runner 容量排队超时失败**（"job was not acquired by Runner… capacity constraints"，非测试失败），已重跑观察；跑通前一律表述为「已配置，尚未验证」。
- AGENTS.md §4 真机项（真实截图 OCR 冒烟/操作数实测/Face ID/快捷指令流/Data Protection/OCR ≤2s）[Needs Device Test] 不变，仍需用户在场。
- 仓内文档不再引用 `mac-stage15.sh` 与 `支付截图/`；本机这两个文件原地保留未删。

### 42.4 追记（同日）：CI 抓到真实时区 bug 并修复

第三次触发 CI（容量排队两次后 runner 终于获得机器）**抓到 2 个真失败**：`WidgetSnapshotTests.testWeekTitleAndRange`/`testRangeAggregatesTitleAndDailyAverage`——根因是 `WidgetSnapshot.swift` 两处 `DateFormatter` **未设 timeZone**（数学全走传入 `calendar`（fixture 钉 Asia/Shanghai），格式化却跟进程时区：本机 CST 全绿、runner UTC 即漂一天）。**这是会影响到真实跨时区用户的产品 bug**（小组件周区间/自定义区间文案整体偏一天）。修复=两处补 `formatter.timeZone = calendar.timeZone`（与 `BillImport.parseRowDate` 既有模式一致；XlsxReader 已钉 GMT 无需动）；**本地 `TZ=UTC` 复现环境验证 561 全绿**后推送（README 的「561 全绿」表述自此含跨时区语义）。方法论沉淀：**「本机全绿」不等于「全绿」——任何带日期/格式化的测试套件必须在 `TZ=UTC` 下复跑一遍**；这正是开源发布要配 CI 的价值实证。

## 43. 2026-12-11 追加：全功能交互歧义审查 + 第一批修复（Stage 46）

### 43.1 审查方法与裁决流程

1. **三路并行代理走查**（general-purpose，只读）：主链路（OCR 确认页/截图导入/手动记账/拆分/详情/快捷指令/LedgerStore 写路径）、浏览面（LedgerApp/首页/集合五件套/收支/统计/下钻/预算/安全可花）、管理辅助面（愿望/储蓄/定期账单/心情/小票/导入/设置/商户合并/锁/备份/导出）。每条发现必须带 file:line + 用户场景还原 + P0/P1/P2 定级 +「确认缺陷 vs 需真机疑点」区分。
2. **Agent 精读交叉验证**：亲自读 ConfirmationView 全文、ManualEntryView 关键段、Dedupe、LedgerApp 骨架；对代理的 9 条重量级断言逐一抽验（全部属实）。Agent 独立发现 2 条代理漏报：A6 `try? context.save()` 吞错、A8 hasUnsavedChanges 新建模式漏比较。
3. **合并 38 条清单**（主链路 A1-A12 / 浏览面 B1-B13 / 管理辅助 C1-C13）。
4. **arena.ai 两轮评审**（gpt-6.1-terra-low，浏览器桥接；本轮站点畅通无 Cloudflare 拦截）。**Prompt 按用户要求注入角色设定**：资深移动应用交互审查专家 + 10 年 iOS HIG 经验 + 主导过财务类 App 交互设计 + 熟悉中文记账 App 生态 + 明确裁决不给模棱两可（此模板沿用至后续所有 arena 咨询）。R1 逐条裁决 38 条（35 真问题 / A11 设计使然可接受 / B8·B11 吹毛求疵）+ 深度裁决 5 条 + Q2 盲区 5 条 + Q3 Top10 + Q4 修复文案 + Q5 口径规范；R2 对 5 个分歧点追问收敛（见 §43.2）。
5. **用户拍板**：① 第一批顺序认可；② 首页预算块不补大额提示（维持 Stage 43 决策）；③ B8 走 Toggle 化。

### 43.2 arena 两轮裁决要点（存档 `arena-outputs/arena-review-full-interaction-2026-12-10T15-30-06-541Z.md` 与 `arena-review-full-interaction-r2-2026-12-10T15-33-13-870Z.md`）

- **R1 Q2 盲区 5 条中 2 条不成立**（arena 无本仓库上下文）：「同图重复投喂」已有内容哈希强指纹+分钟桶弱指纹双查重；「退款跨月负支出」已按原支出所在月归属抵扣。**有效缺口**：「零钱通/余额宝转入误判为支出」（OCR 置信降级规则缺失）、「优惠券原价 vs 实付」（经核实 AmountExtractor 已有实付(40)/付款金额(35)/合计(20)加权锚点，基本覆盖；「无锚点双金额取小」记 P2 待办）、「发薪周期 vs 自然月预算心智冲突」（安全可花已部分回答）。
- **R2 五分歧收敛**：① C1 修复文案选「如实告知连带删除」（「删除前迁移存入记录为只读归档」被否——违背不加新功能铁律且制造僵尸数据黑洞；arena R1 原文案「存入明细将作为普通流水保留」经核实与数据模型不符——存入记录是独立模型且会被级联删，已修正）；② B8 收回「吹毛求疵」升级真问题——「两个名字不同、行为 100% 相同的选项属安慰剂控件，切换无反馈必被当成没保存」，修法=降维单 Toggle；③ A11 提示位置选「日期 chip ≠今天变橙+显『记在昨天』」（否决保存前弹窗=打断心流、否决状态行附注=视觉盲区）；④ OCR 防线裁决=不加新 UI 拦截层、解析层静默前置规则（零新增点击），零钱通关键词→强制低置信；⑤ 图表内口径切换 Segment 确认为功能扩张（收回），替代=大数字下静态副标题「当前统计：净支出（已扣退款）」。
- **Q5 口径总原则**（全 App 适用）：口径并存不可避免（退款时滞→毛/净、大额豁免防预算瘫痪、发薪周期→安全可花），铁律=**同屏必须同口径、下钻必须能配平、非默认口径必须带显式标注**。

### 43.3 第一批修复清单（11 件全部落地）

| # | 修复 | 位置 | 要点 |
|---|---|---|---|
| C1[P0] | 删除主计划接线真实删除 | SavingsPlanDetailView.swift | 原 destructive 按钮只触觉+dismiss；现调 `SavingsPlans.delete` + 直删后有备用时 `ensurePrimary` 就地修复「有计划必有主」不变量（绝不移动资金/记录），避免落回「无主标记」异常兜底页 |
| C2[P0] | 备用删除文案如实披露 | 同上 :199 | 原「不影响储蓄池与存入记录」与级联删除行为相反；新文案「删除将连同该方案名下的存入记录（若有）一并删除…主计划与储蓄池不受影响」 |
| C3[P0] | 清空确认列全 | SettingsView.swift :189 | 原列 5 类实际删 11 类模型；新文案如实列全（账目/预算/商户记忆/定期账单/储蓄计划与存入记录/心情打卡/愿望与省入/专项集合/商户合并规则）+「分类与账户不会被删除」保留（这句本来就真） |
| A6[P1] | 保存失败如实报错 | ManualEntryView.swift ×2 + ConfirmationView.swift | 三处 `try? context.save()` 改 do/catch：失败 rollback+error 触觉+「记账未成功」alert（含磁盘满指引），留在本页输入不丢；绝不播「已记账」成功动画/不自动关页。新建分类保存失败同样不吞错 |
| C8[P1] | 导出失败反馈 | SettingsView.swift + 新 exportErrorMessage | CSV/JSON 导出返回 nil 时弹「无法写入本机（可能是存储空间已满）」——备份是本地-only App 唯一逃生通道，磁盘满时静默失败最危险 |
| A2[P1] | 退款关联失效即清 | ConfirmationView.swift | 金额/日期变化后重校验：已选关联不在当前候选（RefundMatcher 排除>退款额的原单）→清空；只清不重选（选择权交还用户）。杜绝「可以不关联直接保存」文案与隐形写库矛盾 |
| A3[P1] | 类型切换清残留分类 | ManualEntryView.swift handleTypeChange | 支出↔收入切换后分类不属于新类型即清（与快速文字路径同款 contains 校验）；转账→切回保留原分类（用户此前挑选不算错账） |
| A7[P1] | 确认页放弃确认 | ConfirmationView.swift | onAppear 学习套用后取快照（自动改动不算用户改动）；取消有改动弹「要放弃这笔账吗？」+interactiveDismissDisabled——与手动记账页 Stage 33 同规则 |
| A5[P1] | 滑动删除加确认 | TransactionListView.swift | pendingDelete item 槽位+confirmationDialog（金额+日期+关联退款失效附注）；与批量删除同口径，消除「单笔秒删、批量反而确认」的保护倒挂 |
| B1[P1] | 环比口径锁死 | StatisticsView.swift :192,241 | 分子改 headlineExpense（与大数字同净/毛口径）；年档分母同口径。修复「同屏 headline 下降而 chip 上涨」 |
| B2[P1] | 年档环比文案 | Components.swift ComparisonChip | 新增 `period` 参数；年档传「去年」（原硬编码「比上月」实比去年全年） |
| B3[P1] | 下钻净额配平 | Aggregation.swift categoryDetail + StatisticsView.swift | CategoryDetail 增 `linkedRefundCents`/`netTotalCents`；退款归属与 monthSummary.byCategory 逐字同构（目标=原单分类回退退款自身、按退款自身日期入区间、钳 0、excludeFromStats 跳过）。下钻页大数字改净合计+辅助行「原始支出 ¥X · 退款抵扣 −¥Y」+流水混排归属退款行（代数和=净合计）+毛口径图表/商户注脚 |
| B8[P2] | 三态→Toggle | CollectionsViews.swift displayControl | 「自动」≡「始终显示」（isHomeVisible 对 nil/true 同判）两个等价选项删除，改单 Toggle「在首页显示」；旧数据 nil 首次拨动固化为显式值；CollectionModels.swift 注释同步 |

### 43.4 验证（2026-12-11 全部收口）

- **LedgerCore `swift test` 566/566 全绿（+5 categoryDetail 净额配平用例）**。其中 1 条初版预期写错：悬空 relatedID 回退退款自身分类是 monthSummary 既有语义，修正测试而非实现（教训：单测预期先对照既有实现语义再写）。
- **全量 `xcodebuild test` 最终轮：182 通过 / 0 失败 / 1 预期跳过**（LedgerTests 148 全绿 + LedgerUITests 35/36，唯一失败 `testMerchantMergeManageSuggestionAndSplit` 经三次单跑（败败过）+ DEBUG 路由截图实证（建议行/合并按钮/文案全在）判定为 Stage 42 已记录的时序 flake 家族，非本轮回归）。
- **过程中抓到并修复 1 个真回归（A3 自伤）**：退款 sheet 的预填流程 `type=.income` + `category=原支出分类`（「居住」，支出侧分类——退款挂原单的既定语义），A3 的分类归属校验在 onChange 里把它按收入分类表清洗掉 → 退款行落库无分类 → `testRefundSwipeCreatesLinkedRefund` 断言失败。修复=校验加 `refundOf == nil` 豁免（ManualEntryView handleTypeChange）；修复后该用例单跑通过。教训：**onChange 型校验必须排查所有程序化 setState 路径（onAppear 预填/编辑回填），不只用户手势**。
- **基础设施事故记录（教训沉淀）**：首轮全量（169/177）后为排查失败做了 `simctl erase` + `killall -9 CoreSimulatorService`，此后服务每况愈下——失败签名变异（runner handleStalledWait 崩溃 / AX loaded 超时 / Mach -308 安装失败 / 设备随机关机 / simctl 挂起 / screen surfaces 超时），4 路判别实验（换设备/换 DerivedData/git worktree 纯净基线交替）证明失败随环境而非代码（纯净 worktree 在健康窗口 54s 过、劣化后同签名失败）。**最终靠重启宿主 Mac 恢复**。方法论：**模拟器基础设施劣化会伪造「代码回归」的假象（连纯净基线都失败），单点单跑不足以定罪——必须健康窗口对照 + DEBUG 路由截图实证数据面；killall CoreSimulatorService 是不可逆降级操作，erase 无效时直接建议重启而非继续折腾**。

- **arena 实施复审 ✅（站点恢复后接续原会话 01a26090 完成，`arena-outputs/arena-review-stage46-implementation-2026-12-11T05-05-11-439Z.md`）**：结论「需改进，但已无阻断性 P0/P1 缺陷」，11 项与 R1/R2 一致。7 条收尾建议逐条对照真实代码裁决：C1 ensurePrimary 确定性——earliest=createdAt 平局比 uuid（SavingsPool.swift:130-133）**已满足**；C2 按钮文案**采纳**改「删除方案及记录」（防误以为只删计划）；B3 四组组合验证（同月/跨月/退款自身不计入/归属跟原单）——已有 5 条新单测**全覆盖**；A7 快照覆盖——确认页无备注字段，现有 7 字段=全部可编辑面**已满足**；A2 四组合由 onChange(amount)+onChange(date) 结构性满足；C3 文案 11 类与 clearAll 实删集合逐一核对一致；C8 失败提示加重试按钮记 P2。封锁期 prompt/自审双存档保留（`prompt-stage46-implementation-review-*`、`agent-self-review-stage46-*`）。**工作区未提交**：A3 refundOf 豁免 + C2 按钮文案 + 本节记录（多会话共享工作区，提交时机待用户拍板）。

### 43.5 第二批候选（未做，按用户排期）

B4 明细月头毛口径标注、B6 日常页空态幽灵按钮+历史月「本月」硬编码、C4 储蓄编辑入口、C5 导入 0 行幽灵按钮、C6 导入完成态方向二口径、C7 导入行切收支清分类 override、C9 行消失入折叠组+商户键盘互压、A9 确认页金额编辑静默失败、A10 收入/退款集合 chip 静默丢弃、A11 日期 chip 变橙（arena R2 已定方案）、B7 专项累计口径标注、B9-B13、C10「不再提醒」语义与样式、C11 定期账单删除=该期跳过披露、C12 愿望逾期态+多选删除、C13 关锁无验证+秒开冲突疑点、OCR 零钱通关键词置信降级、优惠券无锚点双金额取小（P2）。

### 43.6 本轮工作流坑（沉淀）

1. **arena 提取三层坑**：evaluate 主框架读不到 shadow DOM 内容（重载后 body.innerText=0 但截图 UI 可见）→必须用 Playwright locator（自动穿透）；DOM 乱序加剧→按块内容锚定（「以下是针对这 5 个问题」）不按「最后一个」；TipTap fill 折行 -58 字符属已知（回读校验阈值 8 会误报，头尾一致即可放行）。
2. **mcp node_repl 内核不持久**：ARENA_ARGS/prompt 每次 js call 必须重带（上一步装填的 globalThis 下一步不存在）。
3. **LedgerEntry 具名参数全序**：`id` 是首参——测试里把 `id:` 写在尾部与 `type:` 乱序会编译失败（Stage 43 同坑再现，本轮用 python 批量改序）。
4. **与实现同构的测试预期**：categoryDetail 悬空 relatedID 回退退款自身分类是 monthSummary 既有语义——单测预期必须先对照既有实现语义再写，否则「实现同构、测试打架」。

## 44. 2026-12-11 追加：第二批交互修复（Stage 47）——审查遗留 23 项全量收口

### 44.1 范围：§43.5 第二批 18 项候选 + 5 条 §43.5 遗漏补

核对代码时发现 §43.5 的枚举跳过了 5 条 R1 已裁「真问题」的发现（A1 拆分丢标记 / A4 状态行识别 vs 套用矛盾 / A8 新建模式漏比较 / A12 完成键同名不同义 / B5 首页环比口径），两批清单均未接、存档也无「有意不做」的记录——判定为枚举遗漏，随本批一并修复（用户可定向回退）。B4 直跳 B6、A8 后直跳 A9 的断点即遗漏位置。

**台账数量口径（arena 复审指出，此处说明）**：「18 项候选」按 §43.5 原文行数计（B6/B9/C9/C12 各行含两个子修复、B9-B13 折一行计 5 项）；展开后第二批=22 个可核对子项，+补漏 5 项=**27 个可核对子项**；「23 件」=18 行+5 项的混合口径，表格按子项粒度列 22+5 行。

### 44.2 逐项落点（23 件全部落地）

**第二批 18 项（§43.5 原定范围）**

| # | 修复 | 位置 | 要点 |
|---|---|---|---|
| A9[P2] | 金额无效值报错不关页 | ConfirmationView.swift | 「确定」对空/0/12.345 不再静默关 sheet：红色原因留在本页（空=「请输入金额」；其余=「没认出这个金额：请输入正数，最多两位小数」），输入变化即清错；detent 220→260 容错错文案 |
| A10[P2] | 收入/退款不给集合控件 | ConfirmationView.swift ×3 + ManualEntryView.swift ×3 | 保存路径本就丢弃非支出的 collectionUUID——确认页集合区仅 `txnType == .expense` 渲染（含 onAppear/onChange 推荐同门禁），手动页 quickActionsRow 集合 chip 对收入/退款/转账传 nil；「可选了却不生效」的行为脱节消除 |
| A11[P2] | 日期 chip 变橙+注明 | EntryQuickActionsView.swift + ManualEntryView.swift | 「再记一笔」保留上一笔日期是批处理效率设计（arena R1 认可），非今天时 chip 变橙描边+文字「记在昨天/记在X月X日」（TxnDisplay.dayTitle），不只靠颜色，a11y label 同步 |
| B4[P1] | 明细月头口径配平 | TransactionListView.swift | 明细页=毛口径（与日历格/分组头配平）不变；当月有关联退款时补「净 ¥X」辅助数——用户拿它即可与首页/统计净支出核账，同月三页三个数从此可对上。无退款月份不加数（恒等时不噪声） |
| B6[P1] | 空态幽灵按钮+本月硬编码 | HomeCollectionsPages.swift | ①日常页补 toolbar `AddMenuButton()`（与其余页「+ 保底」同款）——空态「点右上角 +」从幽灵指引变成真实入口；②汇总行月份词 `summaryMonthLabel`（历史月=「12月」），净/毛分支如实随口径 |
| B7[P2] | 专项累计标注 | HomeCollectionsSection.swift | CollectionHomeRow 金额（全时期）后加「累计」副词，与隔壁日常卡「本月」双时期显式区分；a11y 改「累计已花」 |
| B9[P2] | 隐形按钮+未来日期 | TransactionListView.swift | ①日期分组头加 ⊕ plus.circle 可点暗示 + a11y「在X补记一笔」；②未来日期点按从「静默清选」改为直接弹补记 sheet（与长按菜单同路径同语义——原来同格「点按不可、长按可写」互相矛盾） |
| B10[P2] | 筛选假占位→显式不限 | TransactionListView.swift TxnFilterSheet | DatePicker「3年前~今天」假值占位删除；改「限定时间范围」Toggle——关=「不限——所有时间的账目都参与筛选」，开=两个真实日期选择器；重置联动 |
| B11[P2] | 心情打卡历史日文案 | MoodCheckinStrip.swift | 所选日≠今天时问「X月X日心情如何？」（dayTitle），不再对历史日问「今天」 |
| B12[P2] | 死预算+横幅口径 | BudgetView.swift | ①添加分类预算只列真实支出且未隐藏分类（本页 @Query 无谓词，原把收入/隐藏分类全列出来——可创建永远 ¥0 的死预算卡）；②横幅三处「净支出」硬编码改 `spentLabel`（随净/毛开关「净支出/毛支出」） |
| B13[P2] | 旁路术语+三态回自动 | SafeToSpendViews.swift | 单笔 Toggle 改三态 Menu：「跟随自动推断（写回 nil）/计入本期生活费/不计入」——旧 Toggle 拨动后永远回不去推断态；「已手动旁路」生造词废弃，状态词=「自动推断·计入/不计入」「手动设为计入/不计入」；说明文案同步。**配套重写 testSafeToSpendCardDetailAndBypassToggle（Menu 交互路径+新断言）** |
| C4[P1] | 储蓄编辑入口 | SavingsPlanDetailView.swift | 详情页 ⋯ 菜单加「编辑计划」→ `SavingsPlanEditSheet(existing: plan)`——表单编辑路径（更新+月额冻结+利率快照）早已完备，只是全工程只以 nil 调用；「编辑计划可改为具体银行」文案从死胡同变真 |
| C5[P1] | 0 行也有添加按钮 | ImportView.swift | 预览区渲染条件去掉 `!workingRows.isEmpty`——0 行结果时「添加一笔」按钮在屏；空态提示不再指向不存在的按钮 |
| C6[P1] | 完成态口径统一 | ImportView.swift startImport | 完成态「另有 N 笔」复算改用与预览页同份输入（全量 workingRows + dismissedSourceIndices），旧实现拿候选子集复算导致「2 笔→290 笔」跳变 |
| C7[P1] | 切收支清分类 override | ImportEditRowSheet.swift | onChange(of: kind) 校验 override 不在新类型分类集即清（A3 同规则）——杜绝「改收入的账单挂支出分类」落库 |
| C9[P2] | 折叠失踪+键盘互压 | ImportView.swift + ImportEditRowSheet.swift | ①编辑保存后 withAnimation 展开「已覆盖」组——刚编辑的行被核对判重移组时不再从视野无声消失；②商户输入框接 FocusState（原只接备注），系统键盘弹出即收自定义数字键盘，两键盘不再互压 |
| C10[P2] | 不再提醒→永不合并 | MerchantMergeView.swift | 按钮/确认弹窗改「永不合并」+ 去掉 destructive 红色（不删数据不该用危险色），正文如实「永久记住不归一、不再出现在建议里、可随时手动新建」；页脚与注释同步 |
| C11[P2] | 定期删除披露 | TransactionDetailView.swift | 定期来源账目删除确认改专用文案：标题「删除这条自动入账？」+正文披露「这一期会被永久跳过、不再自动补记、无法恢复」，按钮「删除并跳过这一期」；普通账目维持原文案 |
| C12[P2] | 愿望逾期+多选删除 | WishViews.swift | ①期限已过未攒够显示「已逾期」徽标（accentRed+图标，不只靠颜色），a11y 追加；②归档清单 onDelete 单选/多选同走确认弹窗（多选报数量）——原 count == 1 才弹、多选静默无效 |
| C13[P1·疑点] | 关锁验证+秒开冲突 | AppLock.swift + SettingsView.swift + LedgerApp.swift | ①新增 `tryDisableLock()`（LAContext 验证通过才允许关），设置页开关两向都先验证——手机短暂离手任何人可一键关锁的漏洞封死 [Needs Device Test：真机 Face ID]；②秒开 sheet 与锁屏 fullScreenCover 同帧/叠层竞争互顶——已锁/落锁时挂 pendingQuickOpen，解锁 onChange 补开；退后台落锁前先收秒开 sheet |
| OCR 零钱通 | 资产划转置信降级 | LedgerCore PaymentParser.swift | 「零钱通/余额宝」产品专名 + 「转入/转出」方向词**同时命中**才降级（产品名单独出现常是付款方式：「付款方式 余额宝」=正常消费，单关键词会误伤——testAlipaySuccessPage 即此版式）；命中后金额置信度压到 0.55 上限 → 必过低置信阈值 → 确认页走既有黄色提示，零新增 UI/点击（arena R2 裁决口径） |
| OCR 优惠券[P2] | 无锚点多金额取小 | LedgerCore AmountExtractor.swift | 成功页 + ≥2 金额候选 + **全部候选无任何锚点词**（labelDelta 全零）时，比最小值大的金额 −45 降权（=「合计」锚点权重，语义：无锚点时「居中大字」版式优势不可信——原价往往才是大字号）。OCR 置信度显著差距仍可翻盘；有锚点即不触发 |

**§43.5 遗漏补 5 项**

| # | 修复 | 位置 | 要点 |
|---|---|---|---|
| A1[P1] | 拆分继承豁免标记 | TxnSplitSheetView.swift | 子账补继承 excludeFromStats/excludeFromBudget/includeInSafeToSpend——已标「不计入统计」的垫付拆分后不再整体回流统计（大额豁免同理不再回流预算）；报销/集合继承原已覆盖 |
| A4[P1] | 状态行说已套用值 | ManualEntryView.swift | 先 applyDraft 再拼状态行，内容取自表单当前状态（=实际会保存的值）：「已填入 ¥8.00 · 餐饮 · 奶茶，都能改」——原「已识别 ¥155」在用户手改后仍说旧值。截图实证：输入「奶茶155」状态行如实说 8 |
| A8[P1] | 新建模式漏比较补齐 | ManualEntryView.swift | 打开时取基线快照（openedType/openedDate）；新建模式 hasUnsavedChanges 补 category != nil、type/openedType、date/openedDate；退款分支补 date 比较——只挑了分类/只拨了日期再取消也弹放弃确认 |
| A12[P2] | 完成键如实命名 | MoneyKeypadView.swift + TxnSplitSheetView.swift | 新增 completeTitle 参数；拆分页传「收起」——同名「完成」在手动页=落账、拆分页=收键盘的同名不同义消除；其余 5 处 keypad 语义即保存，维持「完成」 |
| B5[P1] | 首页环比口径锁死 | HomeView.swift | heroDailyAverageChange 分子改 headlineExpenseCents、分母随净/毛开关——原分子恒毛、大数字随开关，同卡主数字与环比 chip 口径相反（B1 的首页孪生） |

### 44.3 验证（2026-12-11 全部收口）

- **LedgerCore `swift test` 572/572 全绿（基线 566 + 新 6 用例）**：零钱通转入页置信 ≤0.55 且触发低置信警告 / 余额宝付款方式不误伤（回归守卫）/ 关键词变体单测；无锚点取小（首选更小金额+降权理由）/ 有锚点不受影响 / 单金额不触发。**TZ=UTC 复跑 572/572**（延续 42.4 的跨时区铁律）。
- **全量 `xcodebuild test`：LedgerTests 148 过 / 0 失败 / 1 预期跳过 + LedgerUITests 36/36 全过**——含重写的安全可花三态 Menu 用例（弹菜单→计入→恢复自动推断全链）与补放弃确认处理的转账用例；**Stage 46 三次单跑才过的商户合并 flake 本轮一次通过**。
- **两处既有 UITest 按行为变更同步**（非回归）：①安全可花用例改走 Menu 断言新文案；②转账模式用例取消后补「放弃更改」对话框处理（A8 生效后切过类型即视为有改动——这正是修复目标）。
- **截图审查（Light 全套 + nightBrown 深色 + xcresult 交互附件 17 张）**：B5 首页环比同口径 ✓ / B9 日期头 ⊕ 暗示 ✓ / B10 Toggle+「不限」✓ / A11 橙色日期 chip「记在昨天」✓ / A10 支出确认页集合区在、退款页消失 ✓ / B13 三态 Menu+平实状态词+回自动推断 ✓ / A4 状态行如实说已填入值 ✓ / nightBrown 深色下新增色（橙 chip/徽标/次级数字）对比度正常 ✓。
- 已知边界：`simctl ui appearance dark` 在本台 iOS 26 模拟器对 App trait 不生效（设置成功但 App 仍 Light），深色核验走 `-theme nightBrown`（App 自带强制深色调板 DEBUG argv）完成；B4 的「净 ¥X」标注 12 月演示数据无关联退款故不显示（无退款不加数是设计），净数来源与首页/统计同源（MonthSummary.netExpenseCents）且单测已覆盖。

### 44.4 本轮沉淀

1. **§43.5 式人工枚举清单要有断点自检**：B4→B6、A8→A9 的编号断点就是遗漏信号——5 条真问题差点第三次漏接。对照 R1 原始 38 条逐条勾销（A1–A12/B1–B13/C1–C13）后收口，比按清单抄清单可靠。
2. **关键词规则必须带「反例守卫用例」**：零钱通/余额宝若只按产品名降级，`testAlipaySuccessPage`（付款方式 余额宝）立刻误伤——既有测试当反例守卫，是发现这类误伤的最快路径；专名+方向词同现才触发。
3. **改共享 UI 控件语义（Toggle→Menu）前先 grep UITests**：本轮提前抓到 2 处会被打断的用例（s44 Toggle 流、转账取消流），随行为变更同步重写而不是等失败再归因。
4. **XCUITest 附件是交互态截图的低成本来源**：交互状态（菜单展开、三态往返）用 simctl 拍不到，但全套 UITests 刚跑完——`xcresulttool export attachments` + manifest 映射可直接收割 91 张现场截图，无需为截图单写 UI 走查。
5. **EOF 型 heredoc 追加 + python 批量替换**在长 diff 多文件场景比逐个 Edit 稳（本轮 20+ 文件仅一次因 heredoc 转义不一致需重试）；但 `git stash` 验证「警告是否存量」后必须立即 `stash pop` 并核对 `git status` 文件数。

### 44.5 arena 实施复审（2026-12-11，`arena-outputs/arena-review-stage47-implementation-2026-12-11T06-19-21-164Z.md`；prompt 存档 `prompt-stage47-implementation-review-2026-12-11.md`）

**结论：「需改进，但目前没有足够证据认定存在 P0」；B4 偏离裁决=「接受（有条件）」**——「明细页核心任务是看流水、下钻并配平；月头随开关而日历格/分组头仍毛反而制造无法配平的疑惑。整页随开关可成立但必须全页要素一起切换，比本次范围大」。**P1×4（关项前验证或修正）+ P2×4**，逐条对照真实代码裁决如下：

**采纳并已落地（3 件代码改动 + 3 个新用例，LedgerCore 575/575、TZ=UTC 复跑绿）**：
1. **B4 条件①标签明确**：「净 ¥X」→「净支出 ¥X」（可见文字与 a11y 同义）；条件②跨月/部分退款归属——辅助净数与首页/统计同源（同一 `monthSummary`，净=毛−关联退款按原支出月归属，B3 时代 5 条单测锚定），相等由构造保证，范围不同不存在。
2. **B5 负净值防护**（复审连带发现的本批新边界）：净模式下退款超过支出 → headline 为负，对负数求环比无意义（日常卡已有 `netCents >= 0` 同款防护，首页英雄卡 B5 改口径时未带过来）——补 `guard headlineExpenseCents >= 0 else { return nil }`。
3. **OCR 无锚点取小强制低置信**（P1-1 的「若高置信误取→强制低置信」路径）：`AmountCandidate` 增 `isNoAnchorHeuristic` 标记（整页进入启发式即全候选标记），`PaymentParser` 对启发式 top 置信度封顶 0.65（必过 0.70 低置信线）——「取小是替用户赌，模糊场景不得伪装高置信」；+3 用例：启发式页置信 ≤0.65+黄提示 / arena 点名反例「小额可能是优惠价、大额才是实付」→ 仍取小但必须低置信示警（已知取舍） / 有锚点页面不被误伤（对照守卫）。

**核实为已满足/构造性成立，不改码（附证据）**：
- **C11 永久跳期**（P1-3）：`RecurringBillStoreTests.testDeletingGeneratedTxnMarksSkipAndDoesNotRegenerate`（删除→反复 processDueBills 不重生）+ 备份恢复幂等用例（9/1 跳过标记随备份往返、后续 11/1 照常生成）——「删除、重启、再次运行自动入账均不重建且后续期不受影响」全部有测试锚定。
- **B12 已隐藏分类的既有预算**（P2）：`categoryBudgets` 只按 monthKey+categoryName 过滤、不按 isHidden——隐藏分类的既有预算照常列出可管理 ✓。
- **A8 恢复基线不误报**（P2）：脏检查是与打开时基线的等值比较——改动后改回基线值即回到「无改动」✓；**B13 切回自动后重新推断**（P2）：写回 nil 后 SafeToSpend.summary 每次按当前分类重算推断 ✓（UITest 已断言恢复「自动推断·不计入」）；**B10 重置边界**（P2）：重置=TxnFilter()+timeFilterOn=false、关 toggle 确定=写 nil ✓。
- **A11 跨年**（P2）：`TxnDisplay.dayTitle` 对非当年日期带年份（「2025年12月28日」）✓；**C12 期限当天**（P2）：`startOfDay(deadline) < startOfDay(today)`——当天不算逾期 ✓；**C6 混合会话状态**（P2）：预览与完成页走同一 `reconcileFlagsAndCoverage` 同一套规则，只是输入统一为全量行+会话删除记忆 ✓。
- **C4 历史冻结/利率快照回归**（P2）：`freezeBaselineIfNeeded`/`refreshRateSnapshot` 为既有路径（Stage 42/43 时代已有 SavingsPlanStoreTests 锚定），本轮仅接线入口未动其逻辑。

**记待办/维持现状（说明理由）**：
- **C13 真机与竞态矩阵**（P1-4）：维持 [Needs Device Test] 标注——认证成功/失败/取消路径为 LAContext 既有语义（失败=不关锁+提示文案，代码面已核）；秒开竞态（解锁后只补开一次/重复落锁）逻辑面已按单次 pending 标记实现；真机验证不可替代，**未通过前不声称完全验证**（与现有标注一致）。
- **OCR 取小真实样本验证**（P1-1 余项）：反例单测已固定「猜小+示警」立场；真实微信/支付宝截图样本验证并入既有 [Needs Device Test] 真实截图冒烟（AGENTS §4-2），不在模拟器造图自证。
- **A9 VoiceOver/大字体、C9 键盘焦点实机**（P2）：入既有真机/真机项清单。
- **OCR 专名规则「无关方向词」保守触发**（P2）：双条件命中即降级是保守方向（误伤→黄色提示，用户可改；漏放行→高风险方向），不收紧；已由「付款方式 余额宝不误伤」回归守卫锚定反向。
- **台账数量**：§44.1 已补口径说明（18 行=22 子项+5=27；「23 件」为行口径）。

**流程沉淀**：本轮提取用 `[class*='message']` 回退选择器把 prompt 回声一并存档——已裁去并注记；prose-exclude-user 策略在会话态页面结构下未命中，后续复审提取应优先校准 .prose 块是否存在再落盘。测试造景教训：**给 parser 级用例造 OCR 块时必须带上让 StatusDetector 达到目标状态的词**——取小规则只在成功页触发，无状态词的 fixture 会静默走 unknown 分支（首轮 5 失败全是这个，不是实现错误）。
