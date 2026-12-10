# 贡献指南 · CONTRIBUTING

感谢愿意参与这个项目。这是一个**单人维护**的开源项目，回应可能不快，但每个 Issue 和 PR 都会被认真阅读。

## 动手前必读：工程铁律

以下约束是项目的立身之本，**任何改动不得违反**（详见 [AGENTS.md](AGENTS.md) §5）：

1. **零第三方依赖**——引入任何库之前，先回答「为什么 Apple 官方 Framework 不够？」
2. **Local Only**——不加入任何网络请求、云同步、遥测。
3. **隐私红线**——支付截图只在内存中即用即弃；OCR 全文绝不落库、绝不打日志；日志中禁止出现金额；真实截图/账目绝不进入仓库（`.gitignore` 已排除 `Fixtures/private/`，测试只允许合成样例）。
4. **金额一律 Int64 分**——禁止 Float/Double 参与财务计算；格式化只走 `MoneyFormatter`。
5. **核心解析逻辑在 `Packages/LedgerCore`**（纯 Foundation）——改动必须同步补/改单元测试并保持全绿。
6. **UI 用原生组件**——SwiftUI 标准控件 + SF Symbols + 语义色；不自绘导航/键盘、不自建品牌色。
7. **用户可见文案一律简体中文**，错误与空态不许把系统错误原文抛给用户。

## 开发流程

```bash
git clone https://github.com/shuxialiang77-art/screenshot-ledger.git
cd screenshot-ledger
bash mac-setup.sh          # 环境检查 + xcodegen generate + 跑全量测试
```

- **增删 Swift 文件后必须重新 `xcodegen generate`**（工程文件不入库，由 `project.yml` 生成）。
- 提交前跑绿两套测试：
  - `swift test --package-path Packages/LedgerCore`（核心逻辑，秒级）
  - `xcodebuild test -scheme Ledger -destination "platform=iOS Simulator,id=<udid>"`（App/UI，较慢）
- UI 改动请附 Light/Dark 两模式的效果说明或截图（模拟器截图即可）。

## 提 PR 的建议

- 一个 PR 聚焦一件事；改动动机写清楚（解决什么问题、为什么这个方案）。
- 涉及 `LedgerCore` 的 PR，测试覆盖是硬要求。
- 不确定某个方向要不要做？先开 Issue 讨论，避免做完不被合并的返工。

## 功能范围

本项目恪守「帮用户少花力气记账、更懂自己的钱」这一标尺（见 [docs/05-V2-Direction-Plan.md](docs/05-V2-Direction-Plan.md)）。与此无关的功能（社交、云同步、多币种、Android 版等）原则上不做。
