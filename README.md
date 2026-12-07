# LumaForge

**LumaForge** is an open-source, lightweight, native macOS creative studio unifying **Image Editing + Audio/DAW Production + Video Editing** in a single GPU-accelerated application.

**LumaForge** 是一款开源、轻量、原生的 macOS 创作工作室，将 **图片编辑 + 音频制作/基础 DAW + 视频剪辑** 融为一体，共用同一套 Metal GPU 渲染引擎、开放式 `.luma` 工程目录、统一撤销总线与多语言插件体系。

---

## Key Features / 核心特性

- **Tri-Studio Workflow (三工作台融合)**: Switch seamlessly between **Image** (`⌘1`), **Audio** (`⌘2`), and **Video** (`⌘3`) with live cross-modal nesting (`Image -> Video`, `Audio -> Video`, `Video Frame -> Image`, `Video Audio -> Audio`).
- **Image Studio**: Unlimited layers, groups, adjustment layers, 24 Photoshop-compatible blend modes, 5 mask types, 10-control color grading + `.cube` 3D LUTs, 30 GPU effects, Vision one-click foreground cutout, **Camera RAW** (`CIRAWFilter`), and **2.5D/3D** layers (`.usdz`/`.obj` + built-in primitives via SceneKit + Metal).
- **Audio & Basic DAW Studio**: Multi-track timeline with waveform & FFT spectrogram (`vDSP`), live microphone recording, built-in Signal Generator, **Piano Roll MIDI editor** with built-in polyphonic synthesizer (`piano`, `synthPad`, `bass`, `drumKit`) + SoundFont/AUv3 support, and **12 DSP effects** + LUFS loudness normalization.
- **Video Studio**: Multi-track nonlinear timeline, real-time compositing, 15 GPU transitions, speed control, `.srt`/`.vtt` subtitles, nested Image & Audio documents, and hardware-accelerated H.264 / HEVC / ProRes export (`AVAssetWriter`).
- **Command Palette (`⌘K`) & Progressive UI**: Fuzzy search across actions, effects, plugins, and live **English / 简体中文** language switching.
- **4-Tier Extensibility**: Open `.luma` folder format, runtime-compiled `.metal` shader plugins, sandboxed `JavaScriptCore` script plugins, native `AUv3` audio plugins, and a built-in **MCP Server** (`--mcp-server`).

## Keyboard Shortcuts / 常用快捷键

| Shortcut | Action |
| :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` | Switch Image / Audio / Video Studio |
| `⌘K` | Open Command Palette (命令面板) |
| `⌘Z` / `⇧⌘Z` | Undo / Redo |
| `⌘S` / `⇧⌘S` | Save / Save As `.luma` package |
| `⌘E` | Export current studio output |
| `Space` | Play / Pause (Audio & Video) |
| `V` / `T` / `C` / `B` | Select / Text / Crop / Split Blade |

## Build & Run / 构建与运行

Requirements: macOS 14.0+ (Apple Silicon recommended), Xcode 16+ / Swift 6+.

```bash
# Build & run tests
swift build
swift test

# Run directly
swift run LumaForge

# Bundle standalone .app into dist/LumaForge.app
./scripts/bundle-app.sh
open dist/LumaForge.app

# Run headless MCP Server (for Claude / Cursor / Antigravity)
./dist/LumaForge.app/Contents/MacOS/LumaForge --mcp-server
```

## License

MIT License. See [LICENSE](LICENSE).
