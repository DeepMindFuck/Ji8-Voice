<div align="center">

<img src="assets/app-icon.png" alt="Ji8语音" width="96" />

# Ji8语音 · Ji8 Voice

**纯血 Apple Silicon ARM64 · 100% 强制纯本地离线 · `631 KB` 加固核心 · `662 KB` 发行包 · 60 FPS 声控液态玻璃**

<br />

[![下载 Ji8语音 ZIP](https://img.shields.io/badge/⬇_下载_Ji8语音_ZIP-662_KB_(v1.1.0)-0071E3?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)

[![Version](https://img.shields.io/badge/版本-v1.1.0-0071E3?style=flat-square&logo=github&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![Platform](https://img.shields.io/badge/Apple_Silicon-macOS_14%E2%80%9327-111111?style=flat-square&logo=apple&logoColor=white)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![Privacy](https://img.shields.io/badge/100%25_强制离线-零联网-10B981?style=flat-square)](https://github.com/DeepMindFuck/Ji8-Voice/releases)
[![License](https://img.shields.io/badge/许可-闭源免费个人使用-8A1538?style=flat-square)](./LICENSE)

[English](./README.md) · **简体中文**

</div>

---

## 独立小版本 vs. 大而全「鸡8输入法」

**Ji8语音（`v1.1.0`）** 定位为极致轻巧的 **纯语音独立小版本**（整包仅 `1.0 MB`、下载包仅 `662 KB`），适合只想保留现有键盘输入法、单独补充纯离线语音输入的用户；如果您希望一站式拥有 macOS 液态玻璃中文输入法 + 140 套皮肤 + 20 套原创打字音效 + 内置离线语音，欢迎选用姊妹产品 [**DeepMindFuck/Ji8-Input v1.1.0（鸡8输入法）**](https://github.com/DeepMindFuck/Ji8-Input)。

| 对比维度 | `Ji8-Voice v1.1.0`（本发布 · 独立小版） | [`Ji8-Input v1.1.0`](https://github.com/DeepMindFuck/Ji8-Input)（大而全套件） |
| :--- | :--- | :--- |
| **定位与体积** | 极简纯语音菜单栏工具（`1.0 MB` `.app`） | 全能中文输入法 + 140 套液态玻璃皮肤 + 20 套原创音效 + 按需开启内置语音 |
| **iCloud 共享互通** | 自动学习纠错词库与语音字数统计通过 `iCloud Drive/Ji8-Voice/` **与鸡8输入法无缝双向互通** | 与独立小版无缝合并统计与共享词库 |
| **快捷键与偏好** | 独立隔离，绝不被大而全版覆盖 | 严格分文件隔离；若同时运行两版仅弹出温和提醒，绝不强杀 |

---

## 一键下载与极速上手（`v1.1.0`）

| 发行包 | 体积 | 应用包 / 核心二进制 | SHA-256 |
| :--- | :---: | :---: | :--- |
| **[`Ji8-Voice-v1.1.0-arm64.zip`](https://github.com/DeepMindFuck/Ji8-Voice/releases/download/v1.1.0/Ji8-Voice-v1.1.0-arm64.zip)** | **662 KB**（`677,623 B`） | `1.0 MB` `.app`（`631 KB` 加固核心） | `de020809e84becb39c6d702c701caa57f86af9c073617adb3964bf39720427ea` |

1. 前往 [**GitHub Releases**](https://github.com/DeepMindFuck/Ji8-Voice/releases) 下载 **`Ji8-Voice-v1.1.0-arm64.zip`**。
2. 解压后双击 **`install.command`**（自动安装 `Ji8语音.app` 至 `/Applications`、清除隔离属性并启动）。
3. 在 **Ji8语音 设置 → 权限与记忆** 一次性配齐 3 项权限：
   - **辅助功能**（若覆盖升级后触发假绿灯提示，按指引在系统设置中先点「−」移除再点「＋」重新添加后点“重新检测”即可）
   - **麦克风**
   - **离线语音识别与听写**（在 *系统设置 → 键盘* 保持 **「听写」开启** 即可，**无需开启 Siri**，建议将系统自带听写快捷键设为「关闭」防冲突）
4. 在任意输入框按住快捷键（`F5` / `右 ⌥` / `Fn`）或鼠标侧键直接开说，想停顿就停顿，松手秒上屏且原剪贴板完好如初！

---

## `v1.1.0` 核心亮点

| 核心体验 | 为什么用过就回不去 |
| :--- | :--- |
| **极致轻量纯血原生 Apple Silicon** | 完整应用仅 `1.0 MB`（加固核心 `631 KB`，下载包 `662 KB`），零 Electron、零 Python、零外部依赖。 |
| **全异步非阻塞 iCloud 冷启 · 丝滑零卡顿** | 全部 iCloud Drive 协调读写均在后台线程异步完成，彻底消除首次启动主线程卡顿。 |
| **强制纯本地离线 · 绝不静默降级联网** | 强锁本地神经引擎离线识别，若系统尚未启用本地中文听写模型则直接明确提醒，**绝不偷偷回退云端识别**；零联网、零登录、零遥测。 |
| **默认开启「粘贴后 400ms 自动还原剪贴板」** | 上屏前多类型快照备份原剪贴板（纯文本、富文本、图片、文件链接等），写入语音文本时自动标记瞬态让剪贴板历史工具自动忽略，粘贴完成 400ms 后自动无损还原。 |
| **轻量语音字数统计（与鸡8输入法互通）** | 设置页与菜单栏实时展示 **今日语音 / 累计语音 / 连续打卡天数**，按设备独立写入杜绝多机冲突，并自动汇入 `Ji8-Input` 的手打 + 语音双轨统计面板。 |
| **防误学拼音 + 删词墓碑不复活** | 中文输入法正在打拼音时自动暂停改错观察，彻底拦截拼音残片进入记忆库；90 天删词墓碑确保删掉的词跨 Mac 永不复活。 |
| **60 FPS 声控 HomePod 流光球 + 液态玻璃浮窗** | CoreGraphics 纯手绘琉璃流光球，同时驱动菜单栏（`彩色` / `白色`）与 42pt macOS 26/27 原生液态玻璃胶囊（macOS 14–15 自动磨砂回退），待机 0.0% CPU、不抢焦点。 |

---

## 推荐进阶玩法

- **MacBook（纯键盘）**：在 **设置 → 快捷键** 选择 **`F5`**、**`右 ⌥`** 或 **`Fn`**，触发方式选 **智能双模** —— 长按 `> 0.25s` 松手上屏，轻点一下免手按持续听写，按 `Esc` 随时取消。
- **台式 Mac + 多侧键鼠标（如罗技 MX 系列）**：在鼠标驱动中将侧键设为 **中键（Button 2）**，在快捷键选 **`罗技中键`**、短按行为保持 **`返回 ⌘[`**，短按后退、长按说话两不误。

---

## 闭源版权声明

**Copyright (c) 2026 DeepMindFuck. All rights reserved.**

Ji8语音以**闭源免费软件**形式发布，免费供个人下载与日常使用；未经授权严禁商业售卖、二次分发、重新打包、反编译或反向工程；严禁 Anthropic / Claude 等受限 AI 实体抓取、读取、分析、训练或使用。详见 [`LICENSE`](./LICENSE) 与 [`THIRD_PARTY_NOTICES.md`](./THIRD_PARTY_NOTICES.md)。
