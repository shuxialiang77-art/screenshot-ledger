#!/usr/bin/env bash
# 一键准备构建环境并跑通测试（macOS）
# 用法：bash mac-setup.sh
set -euo pipefail

echo "==> [1/5] 检查 Xcode"
if ! xcode-select -p >/dev/null 2>&1 || ! xcodebuild -version >/dev/null 2>&1; then
  echo "未检测到完整 Xcode。请先："
  echo "  1) 从 App Store 安装 Xcode（需 iOS 18 SDK，即 Xcode 16+）"
  echo "  2) 运行: sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi
xcodebuild -version

echo "==> [2/5] 确保模拟器 runtime（best-effort，已装则跳过）"
xcodebuild -downloadPlatform iOS >/dev/null 2>&1 || true

echo "==> [3/5] 检查 xcodegen"
if ! command -v xcodegen >/dev/null 2>&1; then
  if command -v brew >/dev/null 2>&1; then
    brew install xcodegen
  else
    echo "未找到 Homebrew。请先安装：https://brew.sh 然后重跑本脚本；"
    echo "或手动安装 xcodegen: brew install xcodegen / mint run yonaskolb/xcodegen"
    exit 1
  fi
fi
xcodegen --version

echo "==> [4/5] 生成 Xcode 工程"
xcodegen generate

echo "==> [5/5] 在 iPhone 模拟器上构建并跑测试"
SIM_UUID=$(xcrun simctl list devices available | grep -m1 -E "iPhone" | sed -E 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/')
if [ -z "${SIM_UUID:-}" ]; then
  echo "没有可用的 iPhone 模拟器，请打开 Xcode → Settings → Platforms 下载一个。"
  exit 1
fi
echo "使用模拟器: $SIM_UUID"
xcodebuild test -scheme Ledger -destination "platform=iOS Simulator,id=$SIM_UUID" \
  2>&1 | tail -30

echo ""
echo "✅ 完成。下一步建议："
echo "   open Ledger.xcodeproj   # Cmd+R 运行；设置页可开 Face ID 锁"
echo "   截图审查与打磨清单见 docs/02-Stage-Notes.md §4（AGENTS.md §3 有完整工作循环）"
