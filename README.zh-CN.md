<div align="center">

<img src="assets/app-icon.png" alt="Ji8语音" width="104" />

# Ji8语音 · Ji8 Voice

**纯血 Apple Silicon 极致轻量 100% 离线 macOS 语音输入工具 · 60 FPS 声控液态玻璃流光球。**

*纯血原生 ARM64 · `662 KB` 发行包（`631 KB` 加固核心）· 100% 本地苹果语音引擎 · 400ms 剪贴板无损还原 · 零联网 · 待机 0.0% CPU*

<br />

[![下载 v1.1.0 发行包 (.zip)](https://img.shields.io/badge/⬇_下载_v1.1.0_发行包_(.zip)-662_KB_·_Apple_Silicon-0071E3?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)

[![Platform](https://img.shields.io/badge/Apple_Silicon-macOS_14%E2%80%9327-111111?style=flat-square&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![Release](https://img.shields.io/badge/最新版本-v1.1.0-0071E3?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases/tag/v1.1.0)
[![Size](https://img.shields.io/badge/发行体积-662_KB-D9232E?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases/tag/v1.1.0)
[![Privacy](https://img.shields.io/badge/100%25_纯本地离线-零联网-10B981?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![License](https://img.shields.io/badge/许可-闭源免费个人使用-8A1538?style=flat-square)](./LICENSE)

[English](./README.md) · **简体中文**

<br />

<img src="assets/hero-banner.jpg" alt="Ji8语音 — 纯血 Apple Silicon 离线语音输入" width="100%" />

</div>

---

## 核心特性亮点

| 核心亮点 | 为什么用过就彻底回不去 |
| :--- | :--- |
| **60 FPS 声控液态玻璃流光球** | CoreGraphics 纯手绘 HomePod 琉璃流光球，同时驱动菜单栏图标（`彩色` / `自适应白色`）与 42pt macOS 26/27 原生 `NSGlassEffectView` 液态玻璃浮窗（macOS 14–15 自动磨砂回退），待机 **0.0% CPU**、绝不抢占焦点。 |
| **100% 强制纯本地离线苹果原生引擎** | 硬锁 Apple Silicon 本地神经引擎识别；若系统尚未启用本地听写模型则明确提醒，**绝不偷偷降级云端**。零网络请求、零账号登录、零遥测埋点。 |
| **罗技中键 / 快捷键：短按原功能、长按开语音** | 支持罗技等鼠标侧键（绑定中键 Button 2）或键盘快捷键（`F5` / `右 ⌥` / `Fn` / 自定义）：**短按（`< 0.25s`）**无感执行原功能（如网页后退 `⌘[`），**长按（`> 0.25s`）**即刻说话松手上屏，亦支持轻点持续听写（`Esc` 随时取消）。 |
| **自动学习纠错 + 根治误学拼音** | 上屏后轻柔观察您的手动改字自动记住专属词库，并在中文输入法打拼音期间自动暂停（`AXMarkedTextRange` 防护），彻底杜绝拼音残片污染记忆；90 天删词墓碑确保删掉的词跨 Mac 永不复活。 |
| **400ms 多类型剪贴板无损还原** | 出厂默认开启：上屏前完整快照原剪贴板（纯文本、富文本、图片、文件链接等），写入语音文本时自动附带瞬态标记（剪贴板历史工具自动忽略），粘贴 400ms 后自动无损还原原剪贴板。 |
| **全异步 iCloud 跨机同步 · 丝滑零卡顿** | 全部 iCloud Drive 协调读写均在后台线程完成，冷启零卡顿，自动学习纠错词库与语音字数统计跨 Mac 同步，并与大而全姊妹产品 **`Ji8-Input`** 无缝双向互通。 |

---

## 极简安装与校验值（`v1.1.0`）

| 发行文件 | 精确体积 | 应用包规格 | SHA-256 |
| :--- | :---: | :---: | :--- |
| **[`Ji8-Voice-v1.1.0-arm64.zip`](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)** | **662 KB**（`677,623 B`） | `1.0 MB` `.app`（`631 KB` 加固核心） | `de020809e84becb39c6d702c701caa57f86af9c073617adb3964bf39720427ea` |
| **[`SHA256SUMS.txt`](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/SHA256SUMS.txt)** | `93 B` | 可用 `shasum -a 256 -c SHA256SUMS.txt` 校验 | — |

1. 下载并解压 **`Ji8-Voice-v1.1.0-arm64.zip`**，双击 **`install.command`**（自动安装 `Ji8语音.app` 至 `/Applications`、清除隔离属性并启动）。
2. 在 **Ji8语音 设置 → 权限与记忆** 一次性配齐 3 项权限：**辅助功能**、**麦克风**、**离线语音识别与听写** *(在系统设置 → 键盘保持「听写」开启即可，无需开 Siri，覆盖升级如遇辅助功能假绿灯按提示移除重加即可)*。
3. 在任意输入框按住快捷键或鼠标侧键直接开说，想停顿就停顿，松手秒上屏且原剪贴板完好如初！

---

## 独立小版 vs. 大而全「鸡8输入法」

| 对比维度 | `Ji8-Voice v1.1.0`（本发布 · 独立小版） | [`Ji8-Input v1.1.0`](https://github.com/DeepMindFuck/Ji8-Input)（大而全套件） |
| :--- | :--- | :--- |
| **适用人群** | 保留现有键盘输入法，只想补充极致轻巧（`662 KB`）的纯离线语音工具 | 一站式拥有 macOS 液态玻璃中文输入法 + 140 套皮肤 + 20 套原创音效 + 内置离线语音 |
| **iCloud 共享互通** | 自动学习纠错词库与语音字数统计通过 `iCloud Drive/Ji8-Voice/` 无缝互通 | 自动汇入手打 + 语音双轨字数统计看板 |
| **快捷键与偏好** | 独立隔离，绝不被大而全版覆盖 | 严格分文件隔离；同时运行时仅温和提醒不强杀 |

---

## 闭源版权声明

**Copyright (c) 2026 DeepMindFuck. All rights reserved.**

Ji8语音以**闭源免费软件**形式发布，免费供个人下载与日常使用；未经授权严禁商业售卖、二次分发、重新打包、反编译或反向工程；严禁 Anthropic / Claude 等受限 AI 实体抓取、读取、分析、训练或使用。详见 [`LICENSE`](./LICENSE) 与 [`THIRD_PARTY_NOTICES.md`](./THIRD_PARTY_NOTICES.md)。
