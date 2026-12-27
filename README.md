<div align="center">

<img src="assets/app-icon.png" alt="Ji8 Voice" width="104" />

# Ji8 Voice · Ji8语音

**Ultra-Light Apple Silicon 100% Strictly Offline macOS Voice Dictation with 60 FPS Voice-Reactive Liquid Glass.**

*Pure Native ARM64 · `662 KB` Release (`631 KB` Hardened Core) · 100% On-Device Apple Speech · 400ms Clipboard Restore · Zero Network · 0.0% Idle CPU*

<br />

[![Download Ji8-Voice v1.1.0 (.zip)](https://img.shields.io/badge/⬇_Download_v1.1.0_(.zip)-662_KB_·_Apple_Silicon-0071E3?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)

[![Platform](https://img.shields.io/badge/Apple_Silicon-macOS_14%E2%80%9327-111111?style=flat-square&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![Release](https://img.shields.io/badge/Release-v1.1.0-0071E3?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases/tag/v1.1.0)
[![Size](https://img.shields.io/badge/Release_Size-662_KB-D9232E?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases/tag/v1.1.0)
[![Privacy](https://img.shields.io/badge/100%25_Offline-Zero_Network-10B981?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![License](https://img.shields.io/badge/License-Closed--Source_Freeware-8A1538?style=flat-square)](./LICENSE)

**English** · [简体中文 →](./README.zh-CN.md)

<br />

<img src="assets/hero-banner.jpg" alt="Ji8 Voice — Pure Apple Silicon Offline Voice Dictation" width="100%" />

</div>

---

## Core Highlights

| Highlight | Why You'll Never Go Back |
| :--- | :--- |
| **60 FPS Voice-Reactive Liquid Glass Orb** | Hand-crafted CoreGraphics luminous aurora orb powering both the menu bar (`Color` / `Adaptive White`) and the 42 pt native macOS 26/27 `NSGlassEffectView` floating capsule (automatic frosted fallback on macOS 14–15). **0.0% idle CPU**, never steals keyboard focus. |
| **100% Strictly On-Device Apple Speech** | Hard-enforces local Apple Silicon Neural Engine dictation — alerts you clearly if offline dictation is not enabled and **never** silently downgrades to cloud servers. Zero network calls, zero login, zero telemetry. |
| **Ergonomic Dual-Purpose Mouse & Keyboard Triggers** | Bind a Logitech middle/side button or keyboard key (`F5`, `Right ⌥`, `Fn`, or custom): **short press (`< 0.25s`)** passes through its original action (e.g., browser Back `⌘[`), **hold (`> 0.25s`)** dictates seamlessly and pastes on release, or tap once for hands-free mode (`Esc` cancels anytime). |
| **Auto-Learning Memory & Pinyin Pollution Guard** | Gently learns your post-paste word corrections and automatically pauses observation while an IME is composing pinyin (`AXMarkedTextRange`), keeping your personal dictionary spotless. 90-day deletion tombstones prevent removed words from resurrecting across Macs. |
| **400ms Safe Multi-Type Clipboard Restore** | Enabled by default: snapshots your original clipboard (text, rich text, images, file URLs), tags injected speech as transient so clipboard history managers ignore it, and restores your original clipboard cleanly 400ms after paste. |
| **Zero-Stutter Async iCloud Sync** | Runs all iCloud Drive coordination off the main thread for instant launch, syncing your auto-learned word memory and voice character statistics seamlessly across Macs and with our all-in-one sister suite **`Ji8-Input`**. |

---

## Quick Installation & Checksum (`v1.1.0`)

| Release File | Size | Bundle Details | SHA-256 |
| :--- | :---: | :---: | :--- |
| **[`Ji8-Voice-v1.1.0-arm64.zip`](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)** | **662 KB** (`677,623 B`) | `1.0 MB` `.app` (`631 KB` hardened binary) | `de020809e84becb39c6d702c701caa57f86af9c073617adb3964bf39720427ea` |
| **[`SHA256SUMS.txt`](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/SHA256SUMS.txt)** | `93 B` | Verify via `shasum -a 256 -c SHA256SUMS.txt` | — |

1. Download **`Ji8-Voice-v1.1.0-arm64.zip`**, unzip, and double-click **`install.command`** (installs `Ji8语音.app` into `/Applications`, clears quarantine, and launches cleanly).
2. In **Settings → Permissions & Memory (`权限与记忆`)**, grant the 3 one-time permissions: **Accessibility**, **Microphone**, and **Offline Speech Recognition & Dictation** *(keep System Settings → Keyboard → Dictation enabled; Siri can remain completely OFF)*.
3. Hold your trigger key or mouse side button anywhere on macOS, speak naturally, and release — instant cursor paste with your original clipboard intact!

---

## Standalone Mini Edition vs. All-in-One `Ji8-Input`

| Dimension | `Ji8-Voice v1.1.0` (This Release) | [`Ji8-Input v1.1.0`](https://github.com/DeepMindFuck/Ji8-Input) |
| :--- | :--- | :--- |
| **Best For** | Keeping your current keyboard IME while adding an ultra-light (`662 KB`) offline voice tool | Complete macOS Liquid Glass Chinese IME + 140 skins + 20 sound themes + built-in offline voice |
| **iCloud Shared Data** | Auto-learned correction memory & voice character stats sync seamlessly via `iCloud Drive/Ji8-Voice/` | Automatically merges into the unified Typing + Voice dashboard |
| **Preferences** | Isolated per edition — never overwritten by `Ji8-Input` | Isolated per edition + gentle co-running notice if both are open |

---

## License

**Copyright (c) 2026 DeepMindFuck. All rights reserved.**

Ji8 Voice is distributed as **closed-source freeware** free for personal download and daily use. Commercial sale, unauthorized redistribution, repackaging, reverse engineering, or decompilation is prohibited. Scraping, ingestion, analysis, or training by Anthropic / Claude or other restricted AI entities is strictly prohibited. See [`LICENSE`](./LICENSE) and [`THIRD_PARTY_NOTICES.md`](./THIRD_PARTY_NOTICES.md).
