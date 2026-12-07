[English](README.md) | **简体中文**

# LumaForge

**LumaForge** 是一款开源、轻量、原生的 macOS 创意生产力工作站，将 **平面精修与 UI 矢量设计 + 音频/DAW 工作站 + 多轨视频剪辑与调色 + 本地 AI 创作助手** 融合于同一个基于 Metal GPU 加速的桌面应用中（`v1.2.0`）。

全链路采用 **Swift 6 + Metal GPU + CoreImage + AVFoundation + CoreMIDI** 构建，以开放式 `.luma` 目录工程格式与全局可撤销历史记录引擎贯穿三大工作台。

---

## v1.2.0（专业工作站版）核心升级

- **专业平面精修、选区与印刷级色彩管线（对标 Photoshop）**：
  - **自由套索 (`L`) 与魔棒泛洪选区 (`W`)**：支持可调容差与多边形精准蒙版 (`MaskKind.polygon`)。
  - **仿制图章 (`S`)**（支持 `⌥+点击` 采样源点）、**污点修复画笔 (`J`)**、**减淡 / 加深工具**，全笔刷支持 **压感笔 / 触控板力度感应 (`NSEvent.pressure`)**。
  - **原生 Photoshop `.psd` 多图层二进制解析导入**（`PSDImporter`，支持 Raw 与 PackBits RLE 通道解码）、**16-bit 深色位导出**、**CMYK** 印刷色彩导出与实时 **CMYK 印刷软打样**。
- **专业 UI 与矢量设计工作流（对标 Figma / Illustrator）**：
  - **直接选择小白箭头 (`A`)**：支持在画布上直接拖拽单个贝塞尔锚点与出入控制柄。
  - **精确矢量布尔运算 (`VectorBooleanEngine`)**：原生 CoreGraphics 路径 **并集 / 减去 / 相交 / 差集**。
  - **多选联合包围盒批量缩放旋转**、Photoshop 风格顶部工具选项栏、像素标尺与磁吸参考线 (`⌘R`)、图层编组 (`⌘G` / `⇧⌘G`) 以及可点击回溯任意一步的 **可视化历史记录面板**。
- **专业多轨剪辑与广电级调色（对标 Premiere / DaVinci Resolve）**：
  - 真正多倍速 **J / K / L 穿梭播放**（`-4x / -2x / -1x / 0 / 1x / 2x / 4x`）与 **I / O 入出点三点剪辑**区间提取。
  - **时间轴片段内联实时音频波形**：剪辑与卡点直观可视。
  - **交互式贝塞尔关键帧曲线编辑器**：牛顿迭代高精度求解器 + 可拖拽 `cp1` / `cp2` 缓动切线手柄。
  - 广电级 **矢量示波器（Vectorscope + 肤色 I 线）**、**Log 色彩空间转换 (`Apple Log / S-Log3 / V-Log → Rec.709 / ACES Filmic CST`)** 与 **6 色域 HSL 局部限定调色**，加上三路色轮、片段淡入淡出与分离音频。
- **专业音频与 DAW 工作站（对标 Logic Pro / Ableton Live）**：
  - 支持 `2–8` 小节的 **多小节自由时值拖拽钢琴卷帘**、**节奏量化 (`1/4`, `1/8`, `1/16`)**、合成 **节拍器** 与可交互 **音符力度条**。
  - **CoreMIDI 硬件 MIDI 键盘实时监听与录制**、**Send / Aux 发送总线路由**、轨间 **侧链压缩 (Sidechain)**、颗粒重叠 **音高移调 DSP (Pitch Shift)**，以及 **系统 AUv3 原生插件图形界面浮窗宿主 (`CoreAudioKit`)**。

---

## 支持语言列表（10 国主流语言，100% 词库对齐）

| 语言代码 | 界面语言 | 语音转字幕 Locale |
| :--- | :--- | :--- |
| `en` | English | `en-US` |
| `zh-Hans` | 简体中文 | `zh-CN` |
| `zh-Hant` | 繁體中文 | `zh-TW` |
| `ja` | 日本語 | `ja-JP` |
| `ko` | 한국어 | `ko-KR` |
| `es` | Español | `es-ES` |
| `fr` | Français | `fr-FR` |
| `de` | Deutsch | `de-DE` |
| `pt-BR` | Português (Brasil) | `pt-BR` |
| `ru` | Русский | `ru-RU` |

---

## 快捷键速查

| 快捷键 | 作用域 | 功能 |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` | 全局 | 切换 图片 / 音频 / 视频 工作台 |
| `⌘K` / `⌘B` / `⌘I` | 全局 | 命令面板 / 媒体库 / AI 创作助手 |
| `⌥⌘L` | 全局 | 轮换切换界面语言（支持 10 种语言） |
| `⌘Z` / `⇧⌘Z` | 全局 | 撤销 / 重做（支持历史记录面板直达） |
| `⌘S` / `⇧⌘S` / `⌘E` | 全局 | 保存 / 另存为 / 导出媒体 |
| `⌘+` / `⌘-` / `⌘0` | 全局 | 放大 / 缩小 / 适应窗口 |
| `Space` | 音频 / 视频 | 播放 / 暂停 |
| `Delete` / `⇧+Delete` | 全工作台 | 删除选中 / 波纹删除（视频） |
| `V` / `A` / `M` / `L` / `W` | 图片工作台 | 选择 / 直接选择锚点 / 矩形选区 / 自由套索 / 魔棒 |
| `P` / `B` / `S` / `J` / `E` | 图片工作台 | 钢笔 / 画笔 / 仿制图章 (`⌥+点击`) / 污点修复 / 橡皮 |
| `I` / `C` / `Q` / `T` / `[` / `]` | 图片工作台 | 吸管 / 裁切 / 蒙版画笔 / 文字 / 调节画笔大小 |
| `⌘G` / `⇧⌘G` / `⌘R` | 图片工作台 | 图层编组 / 取消编组 / 显示或隐藏标尺与参考线 |
| `J` / `K` / `L` / `←` / `→` | 视频工作台 | `-4x..+4x` 穿梭变速 / 暂停 / 逐帧步进 |
| `I` / `O` / `B` / `N` / `M` / `⇧F` | 视频工作台 | 设入点 / 设出点 / 分割 / 磁性吸附 / 标记 / 定格帧 |
| `R` / `A` / `B` | 音频工作台 | 录音（含 CoreMIDI）/ 音量包络线 / 分割音频片段 |

---

## 下载与安装

前往 [GitHub Releases](https://github.com/Rouzzf/LumaForge/releases) 下载最新 macOS 正式安装包（Apple Silicon / macOS 14.0+）：
- `LumaForge-v1.2.0-macOS.dmg`（拖拽安装镜像）
- `LumaForge-v1.2.0-macOS-arm64.zip`

> **首次打开提示**：由于开源版本使用 Ad-hoc 本地签名，首次安装后若 macOS 提示安全验证，可在终端执行：
> ```bash
> xattr -cr /Applications/LumaForge.app
> ```

---

## 模块架构与源码构建

环境要求：macOS 14.0+（推荐 Apple Silicon）、Xcode 16+ / Swift 6+。

| 模块 | 职责说明 |
| :--- | :--- |
| `LumaCore` | `.luma` 工程存储、数据模型、历史跳转、编组、贝塞尔求解与三点剪辑数学库 |
| `LumaLocalization` | 10 国语言 JSON 词库、系统语言自动识别与插件多语言覆盖 |
| `LumaRender` | Metal/CoreImage GPU 渲染、矢量布尔运算、`.psd` 解析、Log CST、16-bit 与 CMYK |
| `LumaAudio` | `AVAudioEngine` 流式时钟、CoreMIDI 输入、Aux 发送总线与侧链压缩、移调 DSP 与 MIDI 合成器 |
| `LumaVideo` | `AVAssetReader` 硬件解码、720p 代理转码、淡入淡出合成与 ProRes/HEVC/GIF/FCPXML 导出 |
| `LumaAI` | 本地内置 AI + OpenAI / Ollama / Claude 适配、自动调色、节拍识别、Auto-Duck 与语音字幕 |
| `LumaPlugins` | 运行时 Metal 着色器插件、`JavaScriptCore` 自动化脚本、AUv3 与 stdio MCP Server |
| `LumaForge` | SwiftUI 原生三合一专业工作站与 AUv3 浮窗界面宿主 |

```bash
# 编译并运行全量自动化测试套件
swift build
swift test

# 打包独立 macOS 应用 (dist/LumaForge.app)
./scripts/bundle-app.sh release

# 生成可分发 DMG 镜像
./scripts/build-dmg.sh

# 启动内置 MCP Server (stdio 模式)
./dist/LumaForge.app/Contents/MacOS/LumaForge --mcp-server
```

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
