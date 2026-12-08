# LumaForge

[![macOS](https://img.shields.io/badge/macOS-14.0%2B%20Apple%20Silicon-0A84FF?logo=apple)](https://github.com/Rouzzf/LumaForge/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift)](https://swift.org)
[![Release](https://img.shields.io/github/v/release/Rouzzf/LumaForge)](https://github.com/Rouzzf/LumaForge/releases/tag/v2.2.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**LumaForge** 是一款面向 macOS Apple Silicon 原生打造的跨模态全能创作工作站，在单一 GPU 加速 `.luma` 工程架构下深度整合 **专业图像精修与 UI 设计**、**实时多轨音频 DAW 与 MIDI 编曲** 以及 **非线性视频剪辑与广电级调色**。

> 其他语言文档：**[English Documentation (README.md)](README.md)**

---

## v2.2.0（创作链路补全与 100% 十语对齐）

- **音视频工作台直达创建入口闭环**：
  - **音频工作室**：`+ 轨道` 菜单新增 **导入音频…**（支持 `.wav` / `.mp3` / `.m4a` / `.aiff` / `.flac` 自动读取时长并创建片段）与 **导入 .mid 乐谱…**，同步修复停止播放时的播放头计时器清理。
  - **视频工作台**：`+ 添加` 菜单新增一键插入 **+ 文字标题**、**+ 3D 模型片段**、**+ 调整层片段**；选中标题片段时右侧检视器自动提供 **标题文字样式面板**（文本内容、字体颜色、字号、描边宽度与对齐方式实时编辑）。
- **画布交互精度与高频操作升级**：
  - **钢笔工具** 绘制锚点时实时显示虚线路径预览，支持按 `Return` 结束开放路径、`⇧Return` 自动闭合。
  - 修复 **Before / After 对比分割线** 拖拽坐标系（`.named("imageCanvasSpace")`），并在顶部状态栏左侧新增带未保存状态提示的快捷 **保存（`⌘S`）** 按钮。
- **10 国语言 100% 覆盖**：清理剪辑上下文菜单、Piano Roll 提示、混音器发送与侧链选项、开发者控制台及快捷键速查表残留英文，全库 **513 个本地化键 × 10 种语言 100% 对齐**、**67 个命令面板动作** 全覆盖。

---

## v2.1.0（4 大职业工作流模式深度重构）

顶部工具栏切换模式后，不再只是开关底部控制台，而是**整体重排各工作台的界面结构、工具栏、检视面板与功能入口**，精准适配不同使用场景：
- **轻松模式（`.casual` / 一键出片）**：隐藏复杂专业参数，左侧精简为 6 项高频基础工具 + **6 款一键风格滤镜**（电影青橙、落日余晖、日系胶片、高反差黑白、鲜明清透、柔和人像）；顶部提供 Express AI 魔法条；剪辑与音频自动精简为短视频快剪与播客配乐工作台。
- **专业设计（`.designer` / Photoshop + Figma 场景）**：自动进入图像工作台，显示完整 22 工具箱、**专业设计捷径栏**（PSD 导入、CMYK 软打样、新建主组件、矢量布尔运算），默认展开 **历史快照面板**、标尺参考线及设计令牌/组件面板。
- **专业剪辑（`.editor` / Premiere + DaVinci + 混音场景）**：自动进入视频工作台并在监视器旁常驻 **广电级监看示波器停靠栏**（大号 SMPTE 时码、Rec.709 矢量示波器/RGB 分量图、一键复制 `FCPXML`/`EDL`），完整启用波纹/滚动/滑移/滑动修剪；切换音频工作台时默认直达 **Mixer 混音台 & AUv3 插件机架**。
- **开发者模式（`.developer` / Dev Mode + 引擎研发）**：右侧检视器顶部常驻 **Dev Mode 标注与代码面板**（实时展示盒模型属性及 `SwiftUI` / `CSS` / `JSON` 代码与一键复制），音视频工作台顶部显示实时节点遥测条，并开启底部 **JS REPL / Metal 实时编译 / JSON 清单 / MCP 调试控制台**。

---

## v2.0.0（"Real-Time Pro Core" 实时专业内核版）回顾

- **真·实时多轨音频引擎（`AVAudioEngine`）与 AUv3 完整机架**：
  - 每条音轨拥有独立实时节点链 `AVAudioPlayerNode -> AVAudioUnitEQ -> [AUv3 插件链] -> AVAudioMixerNode -> mainMixerNode`，回放过程中拖动音量、声像、静音/独奏、3 段 EQ 及 AUv3 旁通实现**零延迟即时生效**。
  - 完整 **AUv3 `fullState` 状态持久化**：关闭第三方插件悬浮窗自动抓取二进制参数状态并存入工程，离线混音与导出通过 `AVAudioEngine` 离线渲染保证**所听即所得**。
  - 原生接入 `AVAudioUnitSampler`，支持加载 `.sf2` / `.dls` SoundFont 音色库驱动 MIDI 轨道渲染。
- **专业 NLE 修剪范式与 Apple Vision 运动跟踪**：
  - 原生实现 **波纹（Ripple）、滚动（Roll）、滑移（Slip）、滑动（Slide）** 四大专业剪辑修剪模式；配合支持反向/快进预取的 `-4x..+4x` J/K/L 变速穿梭。
  - 支持多片段封装为 **复合片段（Compound Clip）**，支持导出工业级 **CMX 3600 EDL（`.edl`）** 与 **Final Cut Pro XML（`.fcpxml`）**。
  - 内置基于 **Apple Vision (`VNTrackObjectRequest`)** 的目标运动跟踪器，一键生成平滑位置与缩放关键帧。
- **UI 组件化设计系统、`.psd` 双向导出与高精修图**：
  - 支持 **浅色/深色（Light/Dark）设计变量主题** 一键切换、语义令牌绑定，以及 **主组件（Master Component）修改向所有实例同步（同时保留实例文案/色彩覆盖）**。
  - **`.psd` 双向无损互导**：导出 Adobe Photoshop 多图层 `.psd` 文件时完整保留混合模式（`Multiply`/`Screen`/`Overlay` 等）、透明度、可见性与 PackBits RLE 压缩。
  - GPU 非破坏性 **液化变形（前推 / 膨胀 / 收缩 / 旋转）**、泊松边界扩散 **内容感知填充（Content-Aware Fill）**，以及面向 8K+ 超大画布的 **按需分块视口渲染（Tiled Viewport）**。
- **模块化架构与完整验证**：按领域拆分为 `StudioViewModel+*.swift` 扩展模块；覆盖 **17 个测试套件 / 70 项自动化测试** 与 **10 国语言 100% 键对齐**。

---

## 核心工作台与模块架构

| 模块 / 工作台 | 核心能力 |
|---|---|
| **`LumaRender`（图像精修与 UI）** | Metal + CoreImage 管线、8K 视口分块渲染、套索/魔棒/钢笔与直接选择贝塞尔手柄、矢量布尔运算（并/减/交/差）、数位板压感修图（仿制图章/污点修复/减淡/加深/液化/内容感知填充）、`.psd` 双向读写、16-bit Deep 与 CMYK 软打样导出、Light/Dark 设计变量与主组件实例系统 |
| **`LumaAudio`（音频 DAW 与编曲）** | 真·实时多轨 `AVAudioEngine` 节点图、AUv3 插件机架与状态持久化、`AVAudioUnitSampler` SoundFont 音色加载、CoreMIDI 硬件实时录音、2–8 小节可调钢琴卷帘窗与网格量化、Send/Aux 辅助母线、侧链压缩与颗粒感变调 |
| **`LumaVideo`（非线性剪辑与调色）** | 多轨时间线（Ripple/Roll/Slip/Slide）、复合片段、Vision 目标运动跟踪、交互式 Cubic Bézier 关键帧曲线、Rec.709 广播矢量示波器、Log 还原（Apple Log / S-Log3 / V-Log / ACES Filmic）、6 段 HSL 限色器，支持 ProRes 422/4444、H.264、HEVC、GIF、PNG 序列、FCPXML 及 CMX 3600 EDL |
| **`LumaAI` & `LumaPlugins`** | 本地端侧 Vision 主体抠图、语音转字幕、静音裁剪、自动闪避、智能重构图、JavaScriptCore + Metal 插件扩展与 `--mcp-server` 协议服务 |
| **`LumaLocalization`** | 原生支持 10 国主流语言（简中、繁中、英文、日文、韩文、西语、法语、德语、葡语、俄语），自动识别系统语言并支持热切换 |

---

## 构建与运行

运行环境：**macOS 14.0+**（Apple Silicon）及 **Xcode 16+ / Swift 6**。

```bash
# 编译全量模块与主程序
swift build --disable-sandbox

# 运行全量自动化测试（17 套件 / 70 项测试）
swift test --disable-sandbox

# 打包发布版 macOS .app 应用包
./scripts/bundle-app.sh release
open dist/LumaForge.app
```

---

## MCP 协议服务支持

LumaForge 内置符合 MCP `2024-11-05` 规范的标准输入输出工具服务（`--mcp-server`）：

```bash
./dist/LumaForge.app/Contents/MacOS/LumaForge --mcp-server
```

---

## 开源许可

本项目基于 [MIT License](LICENSE) 开源发布。
