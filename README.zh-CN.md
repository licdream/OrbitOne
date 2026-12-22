<div align="center">

<img src="docs/icon-1024.png" width="140" alt="OrbitOne 图标">

# OrbitOne

**长按一个修饰键，就在鼠标旁绽开一圈应用 —— 原生闭环环形应用切换器。**

[English](README.md) | **简体中文** | [繁體中文](README.zh-TW.md)

[![Release](https://img.shields.io/github/v/release/licdream/OrbitOne?style=flat-square&label=release)](https://github.com/licdream/OrbitOne/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/licdream/OrbitOne/total?style=flat-square)](https://github.com/licdream/OrbitOne/releases)
![macOS](https://img.shields.io/badge/macOS-14%2B-blue?style=flat-square&logo=apple&logoColor=white)
[![License](https://img.shields.io/github/license/licdream/OrbitOne?style=flat-square)](LICENSE)

<img src="docs/preview-light.png" width="400" alt="OrbitOne 亮色">
<img src="docs/preview-dark.png" width="400" alt="OrbitOne 暗色">

</div>

OrbitOne 是一个常驻菜单栏的小工具：按住修饰键，鼠标位置展开一圈正在运行的应用；
把鼠标移到目标上松开，立刻切过去。全部逻辑在本机完成，不联网、不收集任何数据。

## 特性

- **闭环圆环**：360° 等分的扇区环，格数越多自动变大，任何数量都首尾相接、互不遮挡。
- **即开即用**：界面在呼出前就渲染完毕，展开即最终形态，不逐帧绘制、不做入场动画。
  空闲 CPU 约 0.0001%，展开后常驻内存约 43 MB。
- **多种定位方式**：鼠标移动、方向键、数字键、首字母都能切换高亮。
- **扇区二选一**：固定到某个应用，或设成「发送快捷键」—— 鼠标扫过、环关闭时发出组合键（例如 F11 显示桌面）。
- **高度可定制**：触发键、触发速度、关闭方式、扇区数量、内外直径都能调。
- **原生观感**：不依赖 SwiftUI，毛玻璃由系统合成，自动适配亮暗色。

## 安装

1. 到 [Releases](https://github.com/licdream/OrbitOne/releases/latest) 下载最新的 `OrbitOne-x.y.dmg`
2. 打开后把 OrbitOne 拖进「应用程序」
3. **首次打开会被系统拦下**。这是个人开源项目，没有付费的 Apple 开发者证书，无法公证：
   - 双击 OrbitOne 让系统拦下，然后打开 **系统设置 → 隐私与安全性 → 拉到底 → 仍要打开**
   - 或在终端执行：
     ```bash
     find /Applications/OrbitOne.app -exec xattr -d com.apple.quarantine {} + 2>/dev/null
     ```
   > macOS 15 起已移除「右键 → 打开」的旧绕过方式，只能用上面的办法。
4. 按提示授权，勾上即生效，无需重启：
   - **辅助功能**：读取全局按键、向当前应用发送快捷键
   - **输入监控**：感知触发键的按下与松开
   - 用到 F1–F12 系统功能键时，还会额外请求一次「自动化」权限
5. 长按 `⌥` 呼出。

**系统要求**：macOS 14 Sonoma 或更高；Apple Silicon 与 Intel 均支持。

## 使用

按住 `⌥` 约 0.17 秒，环在鼠标位置展开，列出正在运行的应用。
把鼠标移到想切的应用上，松开 `⌥` 就切过去。

| 操作 | 效果 |
| --- | --- |
| 长按 `⌥` | 呼出环（触发键可在设置里改） |
| 移动鼠标 / `Tab` / 方向键 | 切换高亮 |
| `1`–`9` | 直接跳到第 N 格 |
| 字母键 | 按应用名称首字母查找 |
| 松开 `⌥` / 单击 / `↩` | 切换到高亮的应用 |
| `esc` / 点环外 | 收起，不切换 |
| 右键某一格 | 打开 / 隐藏 / 在访达中显示 / 退出 / 强制退出 |

展开时不会预选任何一格（鼠标还在中心），移动鼠标后才出现高亮。
也可以把触发方式改成「快按两次并按住」，防止误触。

## 设置

点击菜单栏的圆环图标 →「设置…」

- **常规**：触发键（`⌥` `⌃` `⇧` `⌘`，或点击后直接按组合键录制，如 `⌃⌥`、`⌃⌥K`）、
  长按 / 快按两次并按住、关闭方式、触发速度（60–400 ms）、扇区数量（8–18 个）、环的内外直径、登录时启动
- **扇区**：点左边预览里的任意一格，在右边编辑它 —— 固定 App、设为发送快捷键（F1–F12 可点选）、
  修改显示名称；滑块旁的「恢复」回到默认值
- **关于**：版本、作者、权限自检

> **关闭方式**默认「松开触发键」：松开瞬间切换。改成「再次按下触发键」后，松手时环保持展开，
> 可以慢慢点选，再按一次触发键（或单击、`↩`）确认并关闭。

> 提示：`⌘` 容易与系统快捷键冲突，建议用默认的 `⌥`。

## 常见问题

**长按没反应？**

- 确认 系统设置 → 隐私与安全性 里「辅助功能」和「输入监控」中的 OrbitOne 都已勾选
- 刚升级过版本的话，取消勾选再重新勾一次
- 点开菜单栏图标，确认菜单中显示「监听：正常」；或到「关于 → 权限自检」查看
- 触发键可能被别的应用占用，换一个修饰键试试
- 输入密码等系统「安全输入」状态下，系统不允许监听按键

**为什么升级后要重新授权？**

没有付费的 Apple 开发者证书，只能临时（ad-hoc）签名，每个版本的签名指纹都不同，
系统会把新版本当成另一个应用，原授权随之失效（但系统设置里可能仍显示勾选）。重新勾一次即可，无需重装。

**扇区上设置的快捷键不生效？**

- 快捷键在**环关闭时**发出（默认松手，或再次按下触发键），不是按下时
- 该扇区的动作需设为「发送快捷键」，此时不会启动它绑定的应用
- F1–F12 首次使用会请求「自动化」授权，允许后生效

**数据会上传吗？**

不会。全部逻辑在本机完成，不联网、不收集任何数据；设置只保存在本机。

## 更多

- 设计取舍、完整交互表、性能数据、项目结构、构建与发布：[description.md](description.md)
- 欢迎 issue 与 PR
- 许可证：[MIT License](LICENSE)（可自由使用与商用，保留版权与许可声明）
