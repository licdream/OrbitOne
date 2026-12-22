<div align="center">

<img src="docs/icon-1024.png" width="140" alt="OrbitOne icon">

# OrbitOne

**Hold one modifier key and a ring of your apps blooms around the cursor — a native, closed-loop app switcher for macOS.**

**English** | [简体中文](README.zh-CN.md) | [繁體中文](README.zh-TW.md)

[![Release](https://img.shields.io/github/v/release/licdream/OrbitOne?style=flat-square&label=release)](https://github.com/licdream/OrbitOne/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/licdream/OrbitOne/total?style=flat-square)](https://github.com/licdream/OrbitOne/releases)
![macOS](https://img.shields.io/badge/macOS-14%2B-blue?style=flat-square&logo=apple&logoColor=white)
[![License](https://img.shields.io/github/license/licdream/OrbitOne?style=flat-square)](LICENSE)

<img src="docs/preview-light.png" width="400" alt="OrbitOne light">
<img src="docs/preview-dark.png" width="400" alt="OrbitOne dark">

</div>

OrbitOne is a small menu bar utility: hold a modifier key and a ring of running apps opens at the pointer;
move onto the one you want and let go to switch to it. Everything runs locally — no network access, no data collection.

## Features

- **Closed ring**: ten or more equal sectors arranged in a full 360°; the ring grows with the app count so sectors never overlap.
- **Instant**: the interface is rendered before the ring appears, so it shows up fully formed — no per-frame drawing, no entrance animation.
  Idle CPU ~0.0001%, ~43 MB of memory while open.
- **Many ways to pick**: mouse movement, arrow keys, number keys, or the first letter of an app's name.
- **Two modes per sector**: pin a specific app, or turn it into a "send shortcut" sector — sweep over it and the combo is sent when the ring closes (e.g. F11 for Show Desktop).
- **Highly customizable**: trigger key, hold time, close behavior, sector count, inner and outer diameters.
- **Native look**: no SwiftUI; frosted glass is composited by the system, adapting to light and dark mode.

## Install

1. Download the latest `OrbitOne-x.y.dmg` from [Releases](https://github.com/licdream/OrbitOne/releases/latest)
2. Open it and drag OrbitOne into Applications
3. **The first launch is blocked by macOS.** This is a personal open-source project without a paid Apple Developer certificate, so builds cannot be notarized:
   - Double-click OrbitOne to trigger the warning, then go to **System Settings → Privacy & Security → scroll to the bottom → Open Anyway**
   - Or run this in Terminal:
     ```bash
     find /Applications/OrbitOne.app -exec xattr -d com.apple.quarantine {} + 2>/dev/null
     ```
   > macOS 15 removed the old "right-click → Open" workaround; use the steps above.
4. Grant the permissions when asked — they take effect immediately, no restart needed:
   - **Accessibility**: read global modifier keys and send shortcuts to the frontmost app
   - **Input Monitoring**: detect when the trigger key is pressed and released
   - Using F1–F12 system keys will also ask for **Automation** once
5. Hold `⌥` to open the ring.

**Requirements**: macOS 14 Sonoma or later; Apple Silicon and Intel are both supported.

## Usage

Hold `⌥` for about 0.17 s and the ring opens at the pointer, listing your running apps.
Move onto the app you want and release `⌥` to switch to it.

| Action | Result |
| --- | --- |
| Hold `⌥` | Open the ring (trigger key is configurable) |
| Move mouse / `Tab` / arrow keys | Change highlight |
| `1`–`9` | Jump to the Nth sector |
| Letter key | Find apps by the first letter of their name |
| Release `⌥` / click / `↩` | Switch to the highlighted app |
| `esc` / click outside | Close without switching |
| Right-click a sector | Open / hide / reveal in Finder / quit / force quit |

Nothing is preselected when the ring opens (the cursor is still in the center); the highlight appears once you move.
You can also switch the trigger to "double-tap and hold" to prevent accidental activation.

## Settings

Click the ring icon in the menu bar → Settings…

- **General**: trigger key (`⌥` `⌃` `⇧` `⌘`, or click and press a custom combo such as `⌃⌥` or `⌃⌥K`),
  hold / double-tap-and-hold, close behavior, hold time (60–400 ms), sector count (8–18), inner/outer diameter, launch at login
- **Sectors**: click any sector in the preview on the left and edit it on the right — pin an app, make it send a shortcut (F1–F12 can be picked from buttons),
  rename its label; the Reset button next to each slider restores the default
- **About**: version, author, permission self-check

> **Close behavior** defaults to "on trigger release": the switch happens the moment you let go. With "press trigger again", the ring stays open after you release and you can pick at leisure; press the trigger (or click, or `↩`) again to confirm and close.

> Tip: `⌘` easily conflicts with system shortcuts — the default `⌥` is recommended.

## FAQ

**Holding the trigger does nothing?**

- Make sure OrbitOne is enabled under both **Accessibility** and **Input Monitoring** in System Settings → Privacy & Security
- If you just updated, untick and re-tick both
- Open the menu bar icon and check that the menu says listening is OK, or open About → Permission Check
- Another app may already own the trigger key — try a different modifier
- While macOS secure input is active (password fields), key monitoring is not allowed

**Why do I have to re-grant permissions after an update?**

Without a paid Apple Developer certificate, builds are only ad-hoc signed; each version has a different signature fingerprint,
so macOS treats the new version as a different app and the previous grants stop applying (System Settings may still show them ticked).
Just tick them again — no reinstall needed.

**A shortcut set on a sector does not work?**

- Shortcuts are sent when the **ring closes** (on release by default, or when pressing the trigger again), not while it is open
- The sector's action must be set to "Send shortcut"; in that mode it will not launch the app pinned to it
- F1–F12 request Automation permission the first time; they work once allowed

**Does it upload any data?**

No. Everything runs locally; settings stay on your Mac.

## More

- Design notes, full interaction table, performance numbers, project layout, build & release: [description.md](description.md)
- Issues and PRs are welcome
- License: [MIT License](LICENSE) (free to use and sell, keep the copyright and permission notice)
