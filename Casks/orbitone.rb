# 用法：把这个文件放进 licdream/homebrew-tap 仓库的 Casks/ 目录，
# 推送后用户即可：
#   brew install --cask licdream/tap/orbitone
#
# 升级发版后重跑 ./scripts/make-cask.sh 更新 version 与 sha256。
cask "orbitone" do
  version "1.0"
  sha256 "2d9cac914759335e65a4340755ce773657e835d6eb74a733aaf1a444a9393360"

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
