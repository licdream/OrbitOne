#!/bin/bash
#
# 由本地 dist/ 里的 DMG 生成 Homebrew Cask 文件（Casks/orbitone.rb）。
#
#   ./scripts/make-cask.sh            # 版本号从 dist/ 里的 DMG 文件名推断
#   ./scripts/make-cask.sh 1.1
#
# 注意：这个文件不能留在这个仓库里直接生效，要放到名为 homebrew-tap 的仓库
# （或者任一同名规则的仓库）里，用户才能用 `brew install --cask licdream/tap/orbitone`。
# 具体步骤见文件头的注释和 README「通过 Homebrew 安装」一节。
#
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1-}"
if [ -z "${VERSION}" ]; then
    VERSION="$(ls dist/*.dmg 2>/dev/null | head -1 | sed -E 's#.*OrbitOne-(.+)\.dmg#\1#')"
fi
if [ -z "${VERSION}" ]; then
    echo "找不到 dist/*.dmg，先跑 ./scripts/release.sh，或显式传版本号：./scripts/make-cask.sh 1.1" >&2
    exit 1
fi

DMG="dist/OrbitOne-${VERSION}.dmg"
if [ ! -f "${DMG}" ]; then
    echo "找不到 ${DMG}" >&2
    exit 1
fi

SHA="$(shasum -a 256 "${DMG}" | cut -d' ' -f1)"
mkdir -p Casks

cat > Casks/orbitone.rb <<RUBY
# 用法：把这个文件放进 licdream/homebrew-tap 仓库的 Casks/ 目录，
# 推送后用户即可：
#   brew install --cask licdream/tap/orbitone
#
# 升级发版后重跑 ./scripts/make-cask.sh 更新 version 与 sha256。
cask "orbitone" do
  version "${VERSION}"
  sha256 "${SHA}"

  url "https://github.com/licdream/OrbitOne/releases/download/v#{version}/OrbitOne-#{version}.dmg"
  name "OrbitOne"
  desc "Radial ring app switcher for macOS"
  homepage "https://github.com/licdream/OrbitOne"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :sonoma"

  app "OrbitOne.app"

  zap trash: [
    "~/Library/Preferences/com.lichang.orbitone.plist",
    "~/Library/Saved Application State/com.lichang.orbitone.savedState",
  ]
end
RUBY

echo "→ Casks/orbitone.rb"
echo "  version ${VERSION}"
echo "  sha256  ${SHA}"
echo
echo "下一步：把 Casks/orbitone.rb 推到 homebrew-tap 仓库，然后"
echo "  brew install --cask licdream/tap/orbitone"
