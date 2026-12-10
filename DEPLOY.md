# 部署手册 · DEPLOY

本手册面向两类读者：**想在本机跑起来的人类开发者**，以及**受用户委托部署本仓库的 AI 编码智能体**（Codex CLI / ZCode / Cursor / Claude Code 等）。两者遵循同一套步骤与验收标准。

快速路径：README 里的「🤖 让 AI 智能体替你部署」提示词可直接复制使用；本文是其完整展开。

---

## 0. 前置要求

| 依赖 | 检查命令 | 缺失时 |
|---|---|---|
| macOS（Apple Silicon 或 Intel） | — | — |
| 完整 Xcode 16+（含 iOS 18 SDK） | `xcodebuild -version` | App Store 安装；装完跑一次 `sudo xcode-select -s /Applications/Xcode.app` |
| iOS 模拟器 runtime | `xcrun simctl list devices available` | `xcodebuild -downloadPlatform iOS` 或 Xcode → Settings → Platforms |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | `command -v xcodegen` | `brew install xcodegen` |
| Git | `git --version` | 随 Xcode Command Line Tools 提供 |

磁盘空间：源码 + 工程生成 + 首次 iOS 构建约需 10–15 GB 空闲（主要是 Xcode 派生数据）。

## 1. 获取代码

```bash
# 方式 A：从 GitHub 克隆（推荐新目录，勿覆盖已有目录）
git clone https://github.com/shuxialiang77-art/screenshot-ledger.git
cd screenshot-ledger

# 方式 B：已有本地目录则直接 cd 进去
```

## 2. 生成 Xcode 工程

本仓库**不提交** `Ledger.xcodeproj`（由 XcodeGen 生成，避免工程文件漂移）：

```bash
xcodegen generate    # 读取 project.yml，生成 Ledger.xcodeproj
```

之后**每次增删 Swift 文件**都要重新 `xcodegen generate`。

## 3. 跑核心测试（秒级）

```bash
swift test --package-path Packages/LedgerCore
```

`LedgerCore` 是纯 Foundation 的 Swift Package（金额 Int64 分、OCR 解析管线、聚合口径、查重、备份迁移、安全可花），数百个单元测试应当**全绿**。任何对核心逻辑的修改必须保持全绿。

## 4. 构建 App 并装进模拟器

```bash
# 选一个可用的 iPhone 模拟器
xcrun simctl list devices available          # 记下形如 xxxxxxxx-xxxx-... 的 UDID
UDID=<粘贴你的 UDID>

# 构建（首次约几分钟）
xcodebuild -scheme Ledger -destination "platform=iOS Simulator,id=$UDID" build

# 找到构建产物
APP=$(find ~/Library/Developer/Xcode/DerivedData -path "*Build/Products/Debug-iphonesimulator/Ledger.app" -maxdepth 6 | head -1)

# 启动模拟器、安装、带演示数据启动
xcrun simctl boot $UDID 2>/dev/null || true
open -a Simulator
xcrun simctl install $UDID "$APP"
xcrun simctl launch $UDID com.liangshu.ledger -demoData
```

**关于 `-demoData`**（仅 DEBUG 构建生效）：自动填充两个月的演示账目、预算、专项、愿望，免去手动录入。注意两点：

- 首次安装启动会**先显示欢迎页**（这是正常产品行为），点「开始记账」即可进入主界面看到演示数据；
- 想跳过欢迎页直接进主界面：先退出 App，写一个偏好键再启动——

```bash
xcrun simctl terminate $UDID com.liangshu.ledger 2>/dev/null || true
xcrun simctl spawn $UDID defaults write com.liangshu.ledger hasOnboarded -bool true
xcrun simctl launch $UDID com.liangshu.ledger -demoData
```

## 5. 验收标准（分五层，逐层如实报告）

| 层级 | 标准 | 验证方式 |
|---|---|---|
| L1 命令成功 | 每条命令退出码 0 | 终端输出 |
| L2 测试通过 | LedgerCore 全绿（过/跳/败有具体数字） | `swift test` 输出 |
| L3 App 已启动 | `simctl launch` 返回进程句柄，无崩溃 | `xcrun simctl spawn $UDID launchctl list | grep liangshu` |
| L4 界面可见 | 首页有演示数据（预算卡、收支卡、专项） | `xcrun simctl io $UDID screenshot home.png` 并查看图片 |
| L5 交互验证 | 底部 Tab 可切换、流水页搜索有结果、手动记账输入「奶茶 15」触发快速文字识别 | 需要模拟器 UI 操作能力（XCUITest 或可自动化模拟器），不具备则如实停在 L4 |

**禁止把 L1 当作 L4 汇报**。「命令执行成功」≠「App 跑起来了」≠「界面正确」。

## 6. 真机安装（可选）

1. Xcode → Signing & Capabilities → 用你自己的 Apple ID（免费 Personal Team 即可）；
2. 若提示 bundle id 冲突（`com.liangshu.ledger` 已被作者签名占用），把 `project.yml` 里四个 `PRODUCT_BUNDLE_IDENTIFIER` 改成你自己的反向域名（如 `com.yourname.ledger`），App Group（`group.com.liangshu.ledger`）与 `ledger://` 深链同步改名，再 `xcodegen generate`；
3. 插 iPhone → 选真机 → Cmd+R；免费签名 7 天过期，重新 Cmd+R 即续。

## 7. 故障排查

| 现象 | 处置 |
|---|---|
| `xcodebuild -version` 报错或指向 Command Line Tools | `sudo xcode-select -s /Applications/Xcode.app` |
| 没有可用的 iPhone 模拟器 | `xcodebuild -downloadPlatform iOS`；或在 Xcode → Settings → Platforms 下载 |
| `command not found: xcodegen` | `brew install xcodegen`（无 Homebrew 先装 [brew.sh](https://brew.sh)） |
| `git clone` 缓慢/失败 | 中国大陆网络访问 GitHub 不稳属常态，可配置代理后重试，或用镜像加速后再 `git remote set-url` 回原地址 |
| 构建报 «No profiles for com.liangshu.ledger» | 真机签名问题，见 §6 第 2 步改 bundle id；模拟器构建不受影响 |
| 首次启动只有欢迎页 | 产品行为；见 §4 的 `hasOnboarded` 命令 |
| 找不到 Ledger.app 产物 | 确认 build 用了 `-destination "platform=iOS Simulator,..."`；DerivedData 路径可用 `xcodebuild -scheme Ledger -showBuildSettings | grep TARGET_BUILD_DIR` 查 |
| 卸载重装后跳过了欢迎页/残留旧偏好 | `simctl uninstall` 不清 cfprefsd 域，`hasOnboarded` 等键可能存活（E2E 实测）。用 §4 的 `defaults write com.liangshu.ledger hasOnboarded -bool false` 显式归位，或 `xcrun simctl erase <udid>` 彻底清机 |

## 8. 给 AI 智能体的特别约束

- 你的每一步结论都必须来自实际执行；**失败就修复或如实报告，禁止编造成功**。
- 「已配置」和「已验证」是两个状态：CI 配置了但没跑到，就说「已配置，尚未验证」。
- 不上传任何本机数据到第三方服务；真实支付截图、真实账目数据禁止进入仓库或日志。
- 涉及安装软件、`sudo`、修改系统设置的操作，先向用户请求授权。
- 完成后输出收尾报告：环境版本、执行过的命令、测试数字、模拟器型号与 iOS 版本、截图路径、问题与修复、未完成项。
