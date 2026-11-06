#!/bin/bash
#
# 生成本机代码签名证书（一次性）
# Created by lichang. Co-authored by DeepSeek.
#
# 为什么要它：build.sh 默认用 ad-hoc 签名（`codesign --sign -`），
# 每编译一次二进制指纹就变一次。macOS 的 TCC（辅助功能 / 自动化）是把这个指纹
# 当作应用身份的，所以每次重装都要重新授权，甚至有时直接拒绝、连弹窗都没有。
#
# 换成固定证书签名后，应用身份变成「bundle id + 证书」，重编译不再影响授权。
#
# 证书是自签名的：只用于本机，不具备分发公信力（拿去别的机器会被 Gatekeeper 拦）。
#
set -euo pipefail

IDENTITY="OrbitOne Signing"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning 2>/dev/null | grep -q "${IDENTITY}"; then
    echo "已存在签名身份：${IDENTITY}"
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

echo "生成自签名证书 …"
openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "${TMP}/key.pem" -out "${TMP}/cert.pem" \
    -subj "/CN=${IDENTITY}" \
    -addext "basicConstraints=critical,CA:false" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" >/dev/null 2>&1

# macOS 的导入要求老式加密参数，否则会报 MAC verification failed
openssl pkcs12 -export \
    -inkey "${TMP}/key.pem" -in "${TMP}/cert.pem" -out "${TMP}/cert.p12" \
    -passout pass:orbitone -name "${IDENTITY}" \
    -macalg sha1 -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES >/dev/null 2>&1

security import "${TMP}/cert.p12" -k "${KEYCHAIN}" -P orbitone \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null

echo "完成。可以用 ./build.sh --install 重新构建了。"
echo
echo "可选：把证书标记为受信任（需要输入登录密码，走 Gatekeeper 更干净）"
echo "  security add-trusted-cert -r trustRoot -p codeSign -k \"${KEYCHAIN}\" <证书文件>"
