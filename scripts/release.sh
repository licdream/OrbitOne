#!/bin/bash
#
# OrbitOne release script
# 打包出可以直接挂到 GitHub Releases 的产物：
#
#   VERSION=1.1 BUILD=7 ./scripts/release.sh
#   ./scripts/release.sh            # 版本号取 Info.plist 里的值
#
# 产出（dist/）：
#   OrbitOne-<version>.dmg          拖拽安装
#   OrbitOne-<version>.app.zip      免 DMG 的备用包（Sparkle/直连下载）
#   SHA256SUMS.txt
#
# 关于签名：这里固定用 ad-hoc（-），不用本机的「OrbitOne Signing」自签名证书。
# 自签名证书在别人的 Mac 上不受信任，效果比 ad-hoc 更糟（会报「无法验证开发者」）。
# 想要用户双击就能装、且升级后不用重新授权，唯一出路是 Developer ID + 公证。
#
# 硬化运行时（--options runtime）：本 App 需要辅助功能 / 输入监控这类高权限，
# 没有 hardened runtime 时同用户的进程可以用 DYLD_INSERT_LIBRARIES 注入代码并继承这些权限。
# 构建不带 --dev：调试入口（--post-key 等）不会进发布包。
#
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="OrbitOne"
BUNDLE="build/${APP_NAME}.app"
DIST="dist"

VERSION="${VERSION-}"
BUILD="${BUILD-}"

echo "== 通用二进制构建 =="
ORBITONE_SIGN_IDENTITY="-" ./build.sh --universal

if [ -z "${VERSION}" ]; then
    VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${BUNDLE}/Contents/Info.plist")"
fi
if [ -z "${BUILD}" ]; then
    BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "${BUNDLE}/Contents/Info.plist")"
fi

# 版本号只写进产物，不回写源码里的 Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "${BUNDLE}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD}" "${BUNDLE}/Contents/Info.plist"

# 改过 Info.plist 必须重新签名，否则签名与内容不一致，Gatekeeper 直接判损坏。
# --options runtime 启用硬化运行时；签名后核对它确实在位。
codesign --force --sign - --options runtime --timestamp=none "${BUNDLE}" >/dev/null 2>&1
codesign --verify --strict "${BUNDLE}"
if ! codesign -d --verbose=4 "${BUNDLE}" 2>&1 | grep -q "flags=.*runtime"; then
    echo "签名缺少 hardened runtime（--options runtime 未生效）" >&2
    exit 1
fi

echo "== 校验二进制架构 =="
lipo -archs "${BUNDLE}/Contents/MacOS/${APP_NAME}"

rm -rf "${DIST}"
mkdir -p "${DIST}"

echo "== 打 zip =="
ditto -c -k --sequesterRsrc --keepParent "${BUNDLE}" "${DIST}/${APP_NAME}-${VERSION}.app.zip" >/dev/null

echo "== 打 DMG =="
STAGE="build/dmg"
rm -rf "${STAGE}"
mkdir -p "${STAGE}"
cp -R "${BUNDLE}" "${STAGE}/"
ln -s /Applications "${STAGE}/Applications"
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGE}" \
    -ov -format UDZO \
    "${DIST}/${APP_NAME}-${VERSION}.dmg" >/dev/null
rm -rf "${STAGE}"

echo "== 校验和 =="
( cd "${DIST}" && shasum -a 256 ./* > SHA256SUMS.txt && cat SHA256SUMS.txt )

echo
echo "产物 → ${DIST}/"
ls -lh "${DIST}"
echo
echo "提醒：这一版没有公证，用户首次打开会被 Gatekeeper 拦。"
echo "README 里必须写清「系统设置 → 隐私与安全性 → 仍要打开」。"
