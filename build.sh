#!/bin/bash
#
# OrbitOne build script
# Created by lichang. Co-authored by DeepSeek.
#
# 仅依赖 Xcode Command Line Tools（无需完整 Xcode）：
#   ./build.sh             构建 .app（当前架构，发布形态：不含调试入口）
#   ./build.sh --dev       开发构建：编入 --render / --bench / --post-key 等调试入口
#   ./build.sh --universal 构建 Intel + Apple Silicon 通用版本
#   ./build.sh --run       构建后直接启动
#   ./build.sh --install   构建并安装到 /Applications（推荐：系统设置里能直接找到）
#
# 多个参数可组合，例如 ./build.sh --dev --install
#
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="OrbitOne"
BUILD_DIR="build"
BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
SDK_PATH="$(xcrun --show-sdk-path)"
SWIFT_VERSION="5"
MIN_MACOS="14.0"

UNIVERSAL=0
DEV=0
RUN_APP=0
INSTALL=0

for arg in "$@"; do
    case "${arg}" in
        --universal) UNIVERSAL=1 ;;
        --dev) DEV=1 ;;
        --run) RUN_APP=1 ;;
        --install) INSTALL=1 ;;
        -h|--help)
            sed -n '5,16p' "$0"
            exit 0
            ;;
        *)
            echo "未知参数：${arg}" >&2
            exit 2
            ;;
    esac
done

SOURCES=()
while IFS= read -r file; do
    SOURCES+=("$file")
done < <(find Sources -name "*.swift" | sort)

if [ ${#SOURCES[@]} -eq 0 ]; then
    echo "找不到源码文件" >&2
    exit 1
fi

# 调试入口（--post-key 等合成按键能力）只在显式 --dev 时编入
DEV_FLAG=""
if [ "${DEV}" = "1" ]; then
    DEV_FLAG="-D DEV_TOOLS"
fi

compile() {
    local target_arch="$1"
    local output="$2"
    swiftc \
        -O -wmo \
        ${DEV_FLAG} \
        -swift-version "${SWIFT_VERSION}" \
        -target "${target_arch}-apple-macos${MIN_MACOS}" \
        -sdk "${SDK_PATH}" \
        -Xlinker -dead_strip \
        -framework AppKit \
        -framework QuartzCore \
        -framework CoreImage \
        -framework ServiceManagement \
        -o "${output}" \
        "${SOURCES[@]}"
}

rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"
cp Resources/Info.plist "${BUNDLE}/Contents/Info.plist"
# 图标：scripts/make-icon.swift 生成，缺失时不阻断构建
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "${BUNDLE}/Contents/Resources/"
# 隐私清单：上架 App Store 必需，直接分发也建议带上
[ -f Resources/PrivacyInfo.xcprivacy ] && cp Resources/PrivacyInfo.xcprivacy "${BUNDLE}/Contents/Resources/"

HOST_ARCH="$(uname -m)"
MODE_LABEL="发布形态"
[ "${DEV}" = "1" ] && MODE_LABEL="开发版（含调试入口，勿分发）"

if [ "${UNIVERSAL}" = "1" ]; then
    echo "编译 arm64（${MODE_LABEL}）…"
    compile arm64 "${BUILD_DIR}/${APP_NAME}-arm64"
    echo "编译 x86_64（${MODE_LABEL}）…"
    compile x86_64 "${BUILD_DIR}/${APP_NAME}-x86_64"
    lipo -create -output "${BUNDLE}/Contents/MacOS/${APP_NAME}" \
        "${BUILD_DIR}/${APP_NAME}-arm64" "${BUILD_DIR}/${APP_NAME}-x86_64"
    rm -f "${BUILD_DIR}/${APP_NAME}-arm64" "${BUILD_DIR}/${APP_NAME}-x86_64"
else
    echo "编译 ${HOST_ARCH}（${MODE_LABEL}）…"
    compile "${HOST_ARCH}" "${BUNDLE}/Contents/MacOS/${APP_NAME}"
fi

# 优先用固定证书签名：ad-hoc 每次都会变指纹，TCC（辅助功能/自动化）授权会随之失效。
# 没有证书时退回 ad-hoc，并提示一次性生成。
# 发布产物要传给陌生人的机器，本机自签名证书在那边不被信任，必须显式置 ad-hoc：
#   ORBITONE_SIGN_IDENTITY="-" ./build.sh
if [ -n "${ORBITONE_SIGN_IDENTITY+x}" ]; then
    SIGN_IDENTITY="${ORBITONE_SIGN_IDENTITY}"
else
    SIGN_IDENTITY="$(security find-identity -p codesigning 2>/dev/null | sed -n 's/.*"\(.*\)".*/\1/p' | grep -m1 "OrbitOne Signing" || true)"
fi
if [ -n "${SIGN_IDENTITY}" ] && [ "${SIGN_IDENTITY}" != "-" ]; then
    codesign --force --sign "${SIGN_IDENTITY}" --timestamp=none "${BUNDLE}" >/dev/null 2>&1 || true
    echo "签名：${SIGN_IDENTITY}"
else
    codesign --force --sign - --timestamp=none "${BUNDLE}" >/dev/null 2>&1 || true
    echo "签名：ad-hoc（重新编译会让辅助功能/自动化授权失效）"
    [ -z "${ORBITONE_SIGN_IDENTITY+x}" ] && echo "    建议先跑一次 ./scripts/setup-signing.sh"
fi

SIZE="$(du -sh "${BUNDLE}" | cut -f1)"
echo "完成 → ${BUNDLE} (${SIZE})"

if [ "${RUN_APP}" = "1" ]; then
    open "${BUNDLE}"
fi

if [ "${INSTALL}" = "1" ]; then
    INSTALL_DIR="/Applications"
    if [ ! -w "${INSTALL_DIR}" ]; then
        INSTALL_DIR="${HOME}/Applications"
        mkdir -p "${INSTALL_DIR}"
    fi
    TARGET="${INSTALL_DIR}/${APP_NAME}.app"
    STAGING="${INSTALL_DIR}/.${APP_NAME}.installing"
    echo "安装到 ${TARGET} …"
    # 先拷到临时目录再整体 mv：避免中途中断留下半个 bundle（系统会报「已损坏或不完整」）
    rm -rf "${STAGING}"
    ditto "${BUNDLE}" "${STAGING}"
    rm -rf "${TARGET}"
    mv "${STAGING}" "${TARGET}"

    # 只保留「应用程序」里这一份：两份同 Bundle ID 的副本会让
    # 系统设置的授权、LaunchServices 的解析都变得不确定。
    rm -rf "${BUNDLE}"
    echo "已移除 build/ 下的临时副本，只保留 ${TARGET}"

    # 先退出旧实例，否则 open 只会把老进程提到前台，新二进制不会真正跑起来
    pkill -f "${TARGET}/Contents/MacOS/${APP_NAME}" 2>/dev/null || true
    sleep 0.5
    open "${TARGET}"
    echo "已安装。若需要授权辅助功能：系统设置 → 隐私与安全性 → 辅助功能 → + → 应用程序 → ${APP_NAME}"
fi
