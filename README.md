# OrbitOne

**原生 macOS 环形应用切换器 —— 闭环圆环、零 SwiftUI、零逐帧绘制。**

长按一个修饰键（默认 `⌥`），鼠标处绽开一圈闭环的应用环；移动、点按或松手即可切换。
全部逻辑在本地完成，不联网、不收集任何数据。

<p align="center">
  <img src="docs/icon-1024.png" width="120" alt="OrbitOne 图标">
</p>

<p align="center">
  <img src="docs/preview-light.png" width="420" alt="OrbitOne 亮色闭环">
  <img src="docs/preview-dark.png" width="420" alt="OrbitOne 暗色闭环">
</p>

---

## 安装

到 [Releases](https://github.com/licdream/OrbitOne/releases) 下载 `OrbitOne-x.y.dmg`，打开后把 OrbitOne 拖进「应用程序」。

**首次打开会被 Gatekeeper 拦下**——项目没有付费的 Apple 开发者账号，产物无法公证。二选一：

| 方式 | 操作 |
| --- | --- |
| 图形界面 | 先双击一次让系统拦下它，然后 系统设置 → 隐私与安全性 → 拉到底 → **仍要打开** |
| 终端 | `find /Applications/OrbitOne.app -exec xattr -d com.apple.quarantine {} + 2>/dev/null` |

> macOS 15 起「右键 → 打开」的旧旁路已移除，只能走「仍要打开」。

启动后需要授权两项，勾上即生效，不用重启：

- **辅助功能**：发送扇区快捷键、读取全局修饰键状态
- **输入监控**：监听触发键的按下与松开

### 升级后要重新授权一次

没有 Developer ID 就只能 ad-hoc 签名，每个版本的代码指纹都不同，macOS 会把新版当成另一个 App，辅助功能授权随之失效——系统设置里可能仍显示勾选，但实际不生效。重新勾一次即可，不用重装。

想彻底免掉这一步（以及 Gatekeeper 拦截），只有 Developer ID + 公证一条路，需要付费的 Apple Developer Program。

### 更省事的装法

```bash
# 从源码构建：产物不带隔离属性，打开时不会触发 Gatekeeper
git clone https://github.com/licdream/OrbitOne.git
cd OrbitOne && ./build.sh --install
```

`./build.sh` 只依赖 Xcode Command Line Tools，不需要完整的 Xcode。

---

## 设计

闭环、每格自带背景、运行期零绘制——三个决定互相支撑：

- **闭环**：360° 首尾相接，每一格都是等分的环形扇区，互不遮挡。半径不是固定值，而是按「弧长必须放得下图标和文字」反推出来的，所以 8 格紧凑、18 格自动变大。
- **每格自带背景**：扇区填充、描边、投影、图标、名称合成在同一张位图里。没有整圈底板，也没有中心圆盘，因此不会出现「背景先出现、图标后到位」的分层。
- **运行期零绘制**：位图在窗口上屏之前就渲染完毕，展开即最终形态；不缩放、不旋转、不飞入、不逐个弹出。

## 交互

| 操作 | 效果 |
| --- | --- |
| 长按 `⌥`（可换成 `⌃` / `⌘` / `⇧`，或自定义组合如 `⌃⌥`；也可改为「快按两次并按住第二下」） | 在鼠标位置绽开闭环 |
| 松开触发键 | 激活当前高亮的那一格；没有高亮（鼠标仍在中心）时只关闭 |
| 展开瞬间 | 不预选任何扇区——鼠标还在中心，环上没有任何格子是“激活”的 |
| 移动鼠标 / `Tab` / `←` `→` `↑` `↓` | 切换高亮 |
| `1`–`9` | 直接跳到第 N 格 |
| 字母键 | 按首字母循环定位 |
| 单击 | 激活并收起 |
| `↩` | 激活并收起 |
| `esc` / 点击环外 | 收起，不切换 |
| 右键某格 | 打开 / 隐藏 / 在 Finder 中显示 / 退出 / 强制退出 |
| 扇区快捷键 | 把某个扇区设成「发送快捷键」：格内显示快捷键名，**松开触发键**时把该组合键发给前台应用 |

## 设置

设置窗口分三栏：

- **常规**：触发键（四个单键，或**点击录制后直接按下组合**，如 `⌃⌥`、`⌃⌥K`）、触发方式（长按 / 快按两次并按住，后者防误触；**自定义组合只支持长按**）、扇区数量、环的尺寸（外直径与内直径可分别调整，外直径 240–432 pt、内直径 92–340 pt，环壁最薄 44 pt；图标与文字随弧宽和壁厚自动缩放）、**关闭方式**（松开触发键 / 再次按下触发键）、**触发速度**（60–400 ms，拖拽调节）、登录时启动、辅助功能状态。
- **扇区**：左边是**真实渲染的闭环预览**（复用同一套图层与渲染管线），
  右边编辑当前选中的扇区 —— 点预览里的任意一格即可切换编辑目标。
  - **固定 App**：把某个扇区钉死到指定应用；应用没在运行时点它会直接启动。
  - **恢复自动**：取消固定，回落到「按名称排序的运行中应用」。
  - **快捷键**：点击录制，按下组合键即写入（esc 取消）；F1–F12 从按钮列表里点选，
    左侧 ⌃ ⌥ ⇧ ⌘ 开关用来拼组合（例如 ⌃ ⌥ + F5）。
  - **动作（二选一）**：「启动应用」= 照常显示图标与名称，松开即切过去；
    「发送快捷键」= 整格只显示快捷键名称（可用「显示名称」自定义，中心文字同步），
    鼠标移到该扇区、**松开触发键**时把这条组合键发给前台应用，**不会启动扇区绑定的 App**。
    必须等松手才发：呼出环时触发键（默认 ⌥，也可能是你改成的 ⌘）还按着，那时发出去会变成「⌘F11」这种没有绑定的组合。
  - **系统功能键（F1–F12）**：这些键的动作（F11 显示桌面等）由 macOS 自己处理，
    `CGEvent` 注入会被忽略，所以改走 System Events。首次触发会请求「自动化」授权，
    允许后每次多约 100–300 ms；授权被撤销就失效。
- **关于**：版本、作者、许可证、权限自检。

## 性能

设计目标不是「跑得动」，而是**稳态零开销**。

| 指标 | 数值 | 说明 |
| --- | --- | --- |
| 空闲 CPU（常驻待命） | **0.0001%** | 10 秒累计 0.00 ms，无定时器轮询、无动画 |
| 稳态展开（全部缓存命中） | **≈ 0.01 ms** | 12 次查表 + 12 次 `contents` 赋值 |
| 命中测试 | **0.02 µs / 次** | 极坐标反解，`O(1)`，无视图遍历 |
| 单格合成 | **0.52 ms** | 扇区背景 + 描边 + 自身投影 + 图标 + 文字，一次性烘成位图 |
| 整圈冷启动 | **6.3 ms**（12 格 @2x） | 只在格数/尺寸/配色变化时发生，且可后台预热 |
| 毛玻璃遮罩 | 0.57 ms | 只画一次，随后常驻缓存 |
| 展开动画的主线程耗时 | **0** | 没有动画 |
| 常驻内存 | **43 MB**（展开后）/ 14 MB（未展开） | 主要由 12 格 × 2 态位图构成，多次展开不增长 |

> `./build.sh && ./build/OrbitOne.app/Contents/MacOS/OrbitOne --bench` 可复现上述数字（Apple Silicon）。
> 内存与 CPU 用 `libproc` 读取进程 rusage 实测；`top` 显示的数值包含共享库映射，会偏高。

具体做法：

1. **没有 SwiftUI**。没有 `NSHostingView`、没有视图树布局、没有 `@Published` 引起的整树失效。
2. **每格一张自包含位图**。扇区背景、描边、**自己的投影**、图标、名称一次画完，运行期只是一个 `layer.contents`。
   格子之间没有共享底板，所以也没有「背景先出现、图标后到位」的分层，更没有一整圈悬浮的阴影。
3. **没有入场动画**。位图在窗口上屏之前就渲染完毕，展开即最终形态；不缩放、不旋转、不飞入、不逐个弹出。
4. **选中只换位图**。选中态与普通态各缓存一张，悬停时只做两次 `contents` 赋值。
5. **窗口复用**。面板、图层池、位图缓存跨多次展开存活，第二次之后展开没有分配成本。
6. **毛玻璃交给系统**。`NSVisualEffectView` 以各格并集作 `maskImage`，模糊由窗口服务器合成，不占 CPU。
7. **后台预热**。启动后空闲时预先把每格位图、投影、遮罩放进缓存。

## 项目结构

```
Sources/
├── main.swift                       入口；--render / --bench / --doctor 等开发模式
├── App/AppDelegate.swift            菜单栏、权限提示、热键接线
├── Core/
│   ├── Geometry.swift               闭环几何：扇区路径、命中测试、尺寸策略
│   ├── Theme.swift                  配色、内容度量、轻量本地化
│   ├── Bitmap.swift                 离屏位图 + LRU 图像缓存
│   ├── IconStore.swift              应用图标缓存
│   ├── Settings.swift               偏好、内外半径约束、权限封装
│   ├── SectorSettings.swift         槽位配置：固定 App / 快捷键 / 动作模式
│   └── Diagnostics.swift            --doctor 的自检输出
├── Render/
│   ├── CellRenderer.swift           每格一张位图：背景 + 描边 + 投影 + 图标/快捷键 + 名称
│   ├── RingMaskRenderer.swift       毛玻璃遮罩（各格并集，只画一次）
│   ├── HubTitleRenderer.swift       中心应用名的描边文字
│   └── RingSceneView.swift          图层编排、选中态、鼠标与键盘命中
├── Window/
│   ├── RingPanel.swift              透明浮层面板（非激活式）
│   └── RingController.swift         生命周期、悬停判定、快捷键发送、右键菜单
├── Input/
│   ├── HotkeyCenter.swift           长按 / 双击按住检测（只订阅 flagsChanged 的 tap）
│   ├── ShortcutSender.swift         把组合键投递给前台应用
│   ├── SystemKeySender.swift        F1–F12 走 System Events
│   ├── ShortcutRegistry.swift       扇区快捷键的注册与匹配
│   └── GlobalHotKeyCenter.swift     Carbon 全局热键（保留，当前未启用）
├── Services/AppCatalog.swift        运行中应用、扇区组合
├── UI/
│   ├── SettingsWindow.swift         三栏设置窗口
│   ├── SectorEditorView.swift       扇区编辑：动作模式、固定 App、快捷键
│   ├── ShortcutRecorderView.swift   快捷键录制控件
│   └── RingPreviewView.swift        设置页里的真实闭环预览
└── Dev/
    ├── Preview.swift                离屏预览与性能基准
    └── HotKeySelfTest.swift         合成按键自检
```

更细的渲染管线与取舍说明见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 构建

只依赖 Xcode Command Line Tools：

```bash
./build.sh            # 构建 build/OrbitOne.app
./build.sh --install  # 构建并安装到 /Applications（推荐）
./build.sh --run      # 构建并启动
./build.sh --universal  # Intel + Apple Silicon 通用二进制
```

> **装在 `build/` 里的 App 在系统设置里不好找。**「辅助功能」的「+」面板默认停在「应用程序」，
> 而构建产物在 `~/Documents/.../build/` 下。要么用 `--install` 装到 `/Applications`，
> 要么在「+」面板按 `⌘⇧G` 直接粘贴路径：`~/Documents/Personal/Projects/OrbitOne/build/OrbitOne.app`。

用 Xcode：

```bash
open Package.swift      # 直接打开 SwiftPM 工程
# 或
brew install xcodegen && xcodegen generate && open OrbitOne.xcodeproj
```

## 首次运行（从源码构建）

> 直接下载 Release 的话跳过第 1、2 步，从第 3 步开始。

1. `./scripts/setup-signing.sh` 生成本机自签名证书（只需一次）。
2. `./build.sh --install`，App 出现在 `/Applications/OrbitOne.app`。
3. 启动后菜单栏出现圆环图标。
4. 系统设置 → 隐私与安全性 → 辅助功能 → 点「+」→ 在「应用程序」里选 OrbitOne → 打开。
5. 不用重启：App 每 2 秒自检，勾上后监听会自动接上；菜单栏可确认「监听：正常」。
6. 此后长按 `⌥` 即可呼出。

> **为什么要固定证书。** ad-hoc 签名每次编译都会换二进制指纹，macOS 会把新产物当成另一个 App，
> 辅助功能与自动化授权随之失效（但系统设置里可能仍显示已勾选，很容易误判）。
> `build.sh` 会自动使用本机的「OrbitOne Signing」证书，应用身份固定为「bundle id + 证书」，
> 之后重编译不再掉授权。没生成证书时会退回 ad-hoc，并在构建输出里提示。
>
> 发布给别人的产物**不能**用这张自签名证书（别人机器不信任它），
> `./scripts/release.sh` 会强制走 ad-hoc。
>
> 授权状态以 `--doctor` 的输出为准，不要只看系统设置里的勾选。

## 发布

```bash
VERSION=1.1 BUILD=7 ./scripts/release.sh
```

产出 `dist/`：`OrbitOne-1.1.dmg`、`OrbitOne-1.1.app.zip`、`SHA256SUMS.txt`（universal 二进制）。
推 `v1.1` 这样的 tag 会由 `.github/workflows/release.yml` 自动构建并建 Release。

发版后要同步 Homebrew：`./scripts/make-cask.sh` 会按最新 DMG 的 sha256 重写 `Casks/orbitone.rb`，
把它推到 `homebrew-tap` 仓库即可。

## 长按没反应？

先跑一次自检：

```bash
/Applications/OrbitOne.app/Contents/MacOS/OrbitOne --doctor
```

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `辅助功能 Accessibility ❌` | 授权绑定的是旧版本二进制（重新构建过），或从未授权 | `tccutil reset Accessibility com.lichang.orbitone` 后重启 App，按系统提示授权 |
| `辅助功能 ✅` 但 `事件监听 ❌` | 系统里 App 已被替换（例如更新了安装位置） | 菜单栏 → 重新开始监听 |
| 两项都 ✅ 仍无反应 | 触发键被别的 App 抢占，或正处在密码输入等「安全输入」状态 | 换一个修饰键；点击输入框外再试 |
| 长按 `⌘` 很别扭 | `⌘` 与系统的「⌘ 多选 / ⌘ 拖拽」冲突 | 设置里改成 `⌥` 或 `⌃` |

授权状态以 `--doctor` 的输出为准，不要看系统设置里的勾选——两者可能不一致。
App 在未授权时会每 2 秒自检一次，你在系统设置里勾上后**无需重启**，监听会自动接上。

## 开发工具

默认用「应用程序」里的那份（`--install` 之后 `build/` 下的副本会被移除，避免出现两个同 Bundle ID 的 App）：

```bash
APP=/Applications/OrbitOne.app/Contents/MacOS/OrbitOne

# 把闭环离屏渲染成 PNG（不弹窗，用来检查视觉）
$APP --render /tmp/ring.png 12
$APP --render /tmp/ring-dark.png 16 --dark

# 性能基准
$APP --bench

# 权限与事件监听自检（长按没反应时先跑这个）
$APP --doctor

# 真机自检：屏幕中央展开 3 秒后退出；可选导出窗口图层树
$APP --demo --demo-seconds 3 --dump /tmp/window.png

# 导出设置窗口（--tab-sectors / --tab-about 切换栏位）
$APP --dump-settings /tmp/settings.png --tab-sectors
```

## 作者

- 设计与实现：**lichang**
- 协作：**DeepSeek**（架构讨论、渲染管线与代码实现）

## 许可证

[MIT License](LICENSE) —— 随便用，商用、修改、再发布都可以，保留版权与许可声明即可。

环形交互概念源自 [Orbit](https://github.com/yuzeguitarist/Orbit)（PolyForm Noncommercial），
本项目为独立重写，未包含其源代码；对其署名保留在 [NOTICE](NOTICE)。
