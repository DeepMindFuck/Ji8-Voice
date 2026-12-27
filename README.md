<div align="center">

<img src="assets/app-icon.png" alt="Ji8 Voice" width="96" />

# Ji8 Voice · Ji8语音

**Pure Apple Silicon ARM64 · 100% Strictly Offline · `631 KB` Hardened Binary · `662 KB` Release · 60 FPS Voice-Reactive Liquid Glass**

<br />

[![Download Ji8-Voice ZIP](https://img.shields.io/badge/⬇_Download_Ji8--Voice_ZIP-662_KB_(v1.1.0)-0071E3?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)

[![Version](https://img.shields.io/badge/Release-v1.1.0-0071E3?style=flat-square&logo=github&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![Platform](https://img.shields.io/badge/Apple_Silicon-macOS_14%E2%80%9327-111111?style=flat-square&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![Privacy](https://img.shields.io/badge/100%25_Offline-Zero_Network-10B981?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![License](https://img.shields.io/badge/License-Closed--Source_Freeware-8A1538?style=flat-square)](./LICENSE)

**English** · [简体中文](./README.zh-CN.md)

</div>

---

## Standalone Mini Edition vs. All-in-One `Ji8-Input`

**Ji8 Voice (`v1.1.0`)** is the ultra-lightweight **standalone voice-only edition** (`1.0 MB` `.app`, `662 KB` `.zip`) for users who keep their own keyboard input method and only want instant offline voice dictation. If you also want a complete macOS Liquid Glass Chinese IME + 140 skins + 20 procedural typing sound themes + built-in offline voice in one suite, check out [**DeepMindFuck/Ji8-Input v1.1.0**](https://github.com/DeepMindFuck/Ji8-Input).

| Dimension | `Ji8-Voice v1.1.0` (This Release) | [`Ji8-Input v1.1.0`](https://github.com/DeepMindFuck/Ji8-Input) |
| :--- | :--- | :--- |
| **Positioning** | Pure voice-only menu bar mini utility (`1.0 MB` `.app`) | All-in-one Chinese IME + 140 Liquid Glass skins + 20 sound themes + optional built-in voice |
| **iCloud Shared Data** | Auto-learned correction memory & voice character stats sync seamlessly via `iCloud Drive/Ji8-Voice/` | Seamlessly shared with standalone `Ji8-Voice` |
| **Hotkey & Preferences** | Isolated per-edition preferences — never overwritten by `Ji8-Input` | Isolated per-edition preferences + gentle co-running notice if both apps are open |

---

## One-Click Download & Quick Start (`v1.1.0`)

| Package | Size | App Bundle / Binary | SHA-256 |
| :--- | :---: | :---: | :--- |
| **[`Ji8-Voice-v1.1.0-arm64.zip`](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)** | **662 KB** (`677,623 B`) | `1.0 MB` `.app` (`631 KB` hardened binary) | `de020809e84becb39c6d702c701caa57f86af9c073617adb3964bf39720427ea` |

1. Download **`Ji8-Voice-v1.1.0-arm64.zip`** from [**GitHub Releases**](https://github.com/DeepMindFuck/Ji8-Voice/releases).
2. Unzip and double-click **`install.command`** (installs `Ji8语音.app` into `/Applications`, clears quarantine, and launches cleanly).
3. In **Settings → Permissions & Memory (`权限与记忆`)**, grant the 3 one-time permissions:
   - **Accessibility (`辅助功能`)** *(On overwrite upgrades, if macOS shows checked yet the tap is blocked, `v1.1.0` automatically alerts you to remove `−` and re-add `+`.)*
   - **Microphone (`麦克风`)**
   - **Offline Speech Recognition & Dictation (`离线语音识别与听写`)** *(Keep System Settings → Keyboard → Dictation enabled; Siri can stay completely OFF, and macOS's built-in Dictation shortcut can be set to Off.)*
4. Hold your trigger key (`F5`, `Right ⌥`, `Fn`) or mouse side button anywhere on macOS, speak naturally, pause whenever you like, and release — instant cursor paste with your original clipboard intact!

---

## Core Highlights in `v1.1.0`

| Highlight | What Makes `v1.1.0` Stand Out |
| :--- | :--- |
| **Ultra-Light Pure Native Apple Silicon** | `1.0 MB` complete `.app` (`631 KB` hardened binary, `662 KB` `.zip`) — zero Electron, zero Python, zero WebKit, zero third-party packages. |
| **Zero-Stutter Async iCloud Boot** | All iCloud Drive coordination runs strictly off the main thread, eliminating first-launch UI freezes completely. |
| **Hard-Enforced 100% On-Device Offline** | Strictly enforces on-device recognition — if the local Apple Silicon model is unavailable, it alerts you clearly and **never** silently downgrades to cloud dictation. Zero network requests, zero telemetry. |
| **400ms Safe Multi-Type Clipboard Restore (On by Default)** | Snapshots your original clipboard (text, rich text, images, file URLs), marks pasted speech as transient so clipboard managers ignore it, and restores your original clipboard 400ms after paste. |
| **Lightweight Voice Character Counter** | Tracks today's characters, cumulative total, and daily streak — synced via iCloud and automatically merged with `Ji8-Input`'s dual-track dashboard. |
| **IME-Safe Auto-Learning Memory + Tombstone Sync** | Pauses post-paste edit observation during active IME composition so pinyin fragments never pollute your word list; 90-day deletion tombstones prevent deleted entries from resurrecting across Macs. |
| **60 FPS Voice-Reactive HomePod Siri Orb** | Hand-crafted CoreGraphics luminous aurora orb in **both** the menu bar (`Color` / `Adaptive White`) and the 42 pt native macOS 26/27 **Liquid Glass** capsule (automatic fallback on macOS 14–15). **0.0% idle CPU**, never steals keyboard focus. |

---

## Pro Ergonomic Setup

- **MacBook (Keyboard-First)**: Select **`F5`**, **`右 ⌥`**, or **`Fn`** in Settings → **Shortcuts (`快捷键`)** with **Smart Dual Mode (`智能双模`)** — hold `> 0.25s` to push-to-talk, or quick tap for hands-free dictation (`Esc` cancels anytime).
- **Desktop Mac + Multi-Button Mouse (e.g., Logitech MX Series)**: Bind your thumb side button to **Middle Click (`中键`, Button 2)**, select **`罗技中键`** in Shortcuts, and keep Short-Press Action **`返回 ⌘[`**.

---

## License

**Copyright (c) 2026 DeepMindFuck. All rights reserved.**

Ji8 Voice is distributed as **closed-source freeware** free for personal download and daily use. Commercial sale, unauthorized redistribution, repackaging, reverse engineering, or decompilation is prohibited. Scraping, ingestion, analysis, or training by Anthropic / Claude or other restricted AI entities is strictly prohibited. See [`LICENSE`](./LICENSE) and [`THIRD_PARTY_NOTICES.md`](./THIRD_PARTY_NOTICES.md).
