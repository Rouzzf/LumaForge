[English](README.md) | **简体中文**

# LumaForge

**LumaForge** 是一款开源、轻量、原生的 macOS 创意生产力套件，将 **平面精修与 UI 设计 + 音频/DAW 工作站 + 多轨视频剪辑 + 本地 AI 创作助手** 融合于同一个基于 Metal GPU 加速的桌面应用中（`v1.1.0`）。

全链路采用 **Swift 6 + Metal GPU + CoreImage + AVFoundation** 构建，以开放式 `.luma` 目录工程格式与全局可撤销事务引擎贯穿三大工作台。

---

## v1.1.0 更新亮点

- **支持全球 10 种主流语言 (`LumaLocalization`)**：完整覆盖 **English、简体中文、繁體中文、日本語、한국어、Español、Français、Deutsch、Português (Brasil)、Русский**，10 个词库保持 100% 键位对齐，启动自动识别系统语言，支持顶部菜单栏与工作台一键切换，并自动联动设备端语音识别字幕语言。
- **Photoshop 风格顶部工具选项栏 + 像素标尺与磁吸参考线 (`⌘R`)**：画布上方提供随当前工具动态变化的快捷参数栏；支持顶部/左侧像素标尺，点击标尺生成青色参考线，拖拽定位、图层拖拽自动 10px 磁吸对齐，双击删除。
- **图层编组与取消编组 (`⌘G` / `⇧⌘G`)**：支持将多选图层封装为非破坏性 `.group` 图层组容器，子图层完整保留画笔涂鸦、调色、特效、3D 变换、蒙版与混合模式。
- **三路专业调色色轮 (Lift / Gamma / Gain)**：支持交互式拖动暗部 Lift、中间调 Gamma、高光 Gain 色轮（双击复位），底层由 GPU `CIColorMatrix` 与 `CIColorPolynomial` 实时渲染。
- **视频淡入/淡出斜角与音频分离 (Detach Audio)**：时间轴片段顶部直观显示淡入/淡出斜角遮罩与合成透明度包络线；视频素材支持一键 **分离音频** 到独立音频轨，轻松制作 J-Cut / L-Cut。
- **DAW 节拍器与钢琴卷帘力度条**：音频渲染引擎内置重音/弱音合成节拍器轨道（离线混音与实时流式播放同步可用），并在钢琴卷帘底部新增可交互拖拽的音符力度条。

---

## 支持语言列表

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

## 核心生产力能力

- **三合一跨工作台架构 (`⌘1` / `⌘2` / `⌘3`)**：
  - 实时跨端嵌套与流转（`图片合成 -> 视频时间轴`、`音频混音 -> 视频时间轴`、`视频帧 -> 图片精修`、`视频音频分离`）。
  - 统一 **媒体库 (`⌘B`)**：支持素材分类徽章、`PROXY` 代理标识、Finder 定位、一键插入当前工作台及清理未使用素材。
  - 4 种自适应 **创作模式**（大众轻松、专业设计、专业剪辑、开发者），配备可折叠渐进式属性面板。
- **平面设计与 UI 精修工作台**：
  - 24 种图层混合模式、**Figma 风格多选对齐（6 向对齐 + 水平/垂直均分）**、**图层编组 (`⌘G` / `⇧⌘G`)**、**标尺与青色参考线 (`⌘R`)**、顶部工具选项栏、拖拽缩放旋转控制框、水平/垂直翻转与可撤销拼合图层。
  - **矩形选区 (`M`)** 与蚂蚁线动画（转蒙版 / 反向蒙版 / 裁切到选区），**钢笔矢量路径 (`P`)** 生成分辨率无关的贝塞尔曲线与图形。
  - **O(1) 增量缓存画笔 (`B`) 与橡皮擦 (`E`)**、**吸管取色 (`I`)**、**蒙版画笔 (`Q`)**、非破坏性 **画布裁切 (`C`)**、Camera RAW (`CIRAWFilter`)、3D `.usdz`/`.obj` 物体图层 (`SceneKit`)、`.cube` 3D LUT、30 种 Metal/CoreImage 特效与 Apple Vision 一键主体抠图。
  - **设计 Tokens 与开发交付**：内置与自定义色板 Token、一键复制 **SwiftUI / CSS 代码片段**、**W3C SVG 矢量导出 (`.svg`)** 及 **`@1x / @2x / @3x` UI 多倍图切图**（`PNG / JPEG / TIFF / HEIC / WebP / BMP / PDF`）。
- **音频与 DAW 工作台**：
  - 多轨波形图 & FFT 频谱图 (`vDSP`)，**硬件时钟零漂移播放头**、内置 **合成节拍器** 及可拖拽/修剪/分割音频片段 (`AudioClipMath`)。
  - 交互式 **音量包络线自动化**、**AI 人声闪避背景音乐 (Auto-Duck)**、麦克风实时录音、**带音符力度条的钢琴卷帘 MIDI 编辑器**（原声钢琴 / 合成铺底 / 贝斯 / 鼓组）、12 种内置 DSP 效果器 + 系统 AUv3 插件支持，支持 LUFS 响度标准导出 (`WAV / FLAC / AAC / ALAC / AIFF / CAF / MIDI`)。
- **多轨视频剪辑与调色工作台**：
  - `AVAssetReader` 硬件顺序解码、**720p H.264 代理媒体生成与播放切换**、视频内置音轨同步混音及一键 **分离音频 (Detach Audio)**。
  - **三路色轮 (Lift / Gamma / Gain)**、色调曲线、3D LUT、5 通道 **缓动关键帧动画**（时间轴直接拖拽菱形关键帧与曲线预览）、片段 **淡入/淡出斜角控制**、**变速曲线预设 (Speed Ramp)**、一键 **定格帧 (`⇧F`)**、广电级 **示波器 (直方图 / 亮度波形 / RGB 分量图)**、SMPTE `HH:MM:SS:FF` 时间码、循环播放、完整 `.srt`/`.vtt` 字幕管理与导出，以及可取消的 **H.264 / HEVC / ProRes 422 & 4444 / GIF / PNG 序列 / FCPXML** 导出。
- **稳定性与开放扩展**：
  - 后台原子级自动崩溃恢复快照 + `⌘Q` 未保存更改确认防护。
  - 开放式 `.luma` 目录工程格式、运行时 `.metal` 着色器插件、`JavaScriptCore` 沙盒脚本以及内置 **MCP Server**（`--mcp-server` JSON-RPC 2.0）。

---

## 快捷键速查

| 快捷键 | 作用域 | 功能 |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` | 全局 | 切换 图片 / 音频 / 视频 工作台 |
| `⌘K` / `⌘B` / `⌘I` | 全局 | 命令面板 / 媒体库 / AI 创作助手 |
| `⌥⌘L` | 全局 | 轮换切换界面语言（支持 10 种语言） |
| `⌘Z` / `⇧⌘Z` | 全局 | 撤销 / 重做 |
| `⌘S` / `⇧⌘S` / `⌘E` | 全局 | 保存 / 另存为 / 导出媒体 |
| `⌘+` / `⌘-` / `⌘0` | 全局 | 放大 / 缩小 / 适应窗口 |
| `Space` | 音频 / 视频 | 播放 / 暂停 |
| `Delete` / `⇧+Delete` | 全工作台 | 删除选中 / 波纹删除（视频） |
| `V` / `M` / `P` / `B` / `E` / `I` / `C` / `Q` / `T` | 图片工作台 | 选择 / 选区 / 钢笔 / 画笔 / 橡皮 / 吸管 / 裁切 / 蒙版画笔 / 文字 |
| `⌘G` / `⇧⌘G` / `⌘R` | 图片工作台 | 图层编组 / 取消编组 / 显示或隐藏标尺与参考线 |
| `[` / `]` | 图片工作台 | 减小 / 增大画笔尺寸 |
| `J` / `K` / `L` / `←` / `→` | 视频工作台 | 倒放 1s / 暂停 / 快进 1s / 逐帧步进 |
| `B` / `N` / `M` / `⇧F` | 视频工作台 | 分割片段 / 磁性吸附 / 添加标记 / 插入定格帧 |
| `R` / `A` / `B` | 音频工作台 | 录音 / 音量包络线 / 分割音频片段 |

---

## 下载与安装

前往 [GitHub Releases](https://github.com/Rouzzf/LumaForge/releases) 下载最新 macOS 正式安装包（Apple Silicon / macOS 14.0+）：
- `LumaForge-v1.1.0-macOS.dmg`（拖拽安装镜像）
- `LumaForge-v1.1.0-macOS-arm64.zip`

> **首次打开提示**：由于开源版本使用 Ad-hoc 本地签名，首次安装后若 macOS 提示安全验证，可在终端执行：
> ```bash
> xattr -cr /Applications/LumaForge.app
> ```

---

## 模块架构与源码构建

环境要求：macOS 14.0+（推荐 Apple Silicon）、Xcode 16+ / Swift 6+。

| 模块 | 职责说明 |
| :--- | :--- |
| `LumaCore` | `.luma` 工程存储、数据模型、参考线、编组、命令历史、关键帧与时间轴数学库 |
| `LumaLocalization` | 10 国语言 JSON 词库、系统语言自动识别与插件多语言覆盖 |
| `LumaRender` | Metal / CoreImage GPU 渲染管线、三路色轮、RAW 显影、SceneKit 3D 与 SVG 导出 |
| `LumaAudio` | `AVAudioEngine` 硬件时钟流式播放、节拍器、DSP 效果链、LUFS 混音与 MIDI 合成器 |
| `LumaVideo` | `AVAssetReader` 硬件解码、720p 代理转码、淡入淡出合成与 ProRes/HEVC/GIF/FCPXML 导出 |
| `LumaAI` | 本地内置 AI + OpenAI / Ollama / Claude 适配、自动调色、节拍识别、Auto-Duck 与语音字幕 |
| `LumaPlugins` | 运行时 Metal 着色器插件、`JavaScriptCore` 自动化脚本、AUv3 与 stdio MCP Server |
| `LumaForge` | SwiftUI 原生三合一桌面工作台界面 |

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
