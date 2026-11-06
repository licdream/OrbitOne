#!/bin/bash
#
# 重新授权辅助功能
# Created by lichang. Co-authored by DeepSeek.
#
# ad-hoc 签名每次重新构建都会改变签名指纹，macOS 会把新产物当成另一个 App，
# 之前的辅助功能授权随之失效（系统设置里却仍显示已勾选）。
# 这个脚本清掉旧记录并重启 App，让系统重新弹一次授权对话框。
#
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="com.lichang.orbitone"

# 优先用「应用程序」里的那份：系统设置的 + 面板默认就停在那，容易找到
if [ -d "/Applications/OrbitOne.app" ]; then
    APP="/Applications/OrbitOne.app"
else
    APP="build/OrbitOne.app"
fi

if [ ! -d "${APP}" ]; then
    echo "找不到 ${APP}，先执行 ./build.sh --install" >&2
    exit 1
fi

echo "清理 ${BUNDLE_ID} 的旧授权记录…"
tccutil reset Accessibility "${BUNDLE_ID}" || true

pkill -f "OrbitOne.app/Contents/MacOS/OrbitOne" 2>/dev/null || true
sleep 0.5

echo "重启应用…"
open "${APP}"

echo
echo "接下来："
echo "  1. 在系统弹窗里允许 OrbitOne 使用「辅助功能」；"
echo "     若没有弹窗，去 系统设置 → 隐私与安全性 → 辅助功能 手动勾选。"
echo "  2. 授权后无需重启，App 每 2 秒自检一次，会自动接上监听。"
echo "  3. 用 ./build/OrbitOne.app/Contents/MacOS/OrbitOne --doctor 确认状态。"
