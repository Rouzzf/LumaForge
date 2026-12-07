# LumaForge

**LumaForge** is an open-source, lightweight, native macOS creative production suite unifying **Graphic & UI Design + Audio/DAW Production + Video Editing + AI Copilot** in a single Metal GPU-accelerated app.

**LumaForge** 是一款开源、轻量、原生的 macOS 创作生产力套件，将 **平面精修与 UI 设计 + 音频/DAW 工作站 + 多轨视频剪辑 + 本地 AI 助手** 融为一体，全链路采用 Swift 6 + Metal GPU + AVFoundation 构建，以开放式 `.luma` 目录工程格式与全局可撤销事务体系贯穿三大工作台。

---

## Key Capabilities / 核心生产能力

- **Tri-Studio Architecture (`⌘1` / `⌘2` / `⌘3`)**:
  - Live cross-modal nesting (`Image -> Video`, `Audio -> Video`, `Video Frame -> Image`, `Video Audio -> Audio`).
  - Unified **Media Bin (`⌘B`)** with asset category badges, `PROXY` indicators, Finder reveal, one-click studio insertion, and unused-asset cleanup.
  - 4 adaptive **Workspace Personas** (Casual, Designer, Video Editor, Developer) with collapsible progressive inspectors & **English / 简体中文** live toggle.

- **Graphic & UI Design Studio**:
  - Multi-layer compositing with `24` blend modes, **Figma-style multi-selection, 6-way alignment & horizontal/vertical equal distribution**, transform handles, horizontal/vertical flip, and undoable Layer Flattening.
  - **Rectangular Marquee (`M`)** with marching-ants overlay (Convert to Mask / Invert Mask / Crop to Selection) and **Vector Bézier Pen (`P`)** for crisp resolution-independent curves & shapes.
  - **O(1) incremental Paint Brush (`B`) & Eraser (`E`)**, **Eyedropper (`I`)**, **Mask Brush (`Q`)**, non-destructive **Canvas Crop (`C`)**, Camera RAW (`CIRAWFilter`), 3D `.usdz`/`.obj` layers (`SceneKit`), `.cube` 3D LUTs, `30` Metal/CoreImage effects, and Apple Vision one-click subject cutout.
  - **Design Tokens & Developer Handoff**: Curated & custom brand Color Tokens, one-click **SwiftUI / CSS code snippet** copy, **W3C SVG Vector (`.svg`)** export, and **`@1x / @2x / @3x` UI Asset Slice** export (`PNG / JPEG / TIFF / HEIC / WebP / BMP / PDF`).

- **Audio & DAW Studio**:
  - Multi-track waveform & FFT spectrogram (`vDSP`) with **hardware-clock playhead** and draggable/trimmable/splittable audio clips (`AudioClipMath`).
  - Interactive **Volume Automation envelope curve**, **AI Auto-Duck Music under Voice**, live microphone recording, **Piano Roll MIDI editor** (`piano`, `synthPad`, `bass`, `drumKit`), `12` built-in DSP effects + AUv3 hosting, and LUFS loudness export (`WAV / FLAC / AAC / ALAC / AIFF / CAF / MIDI`).

- **Video Editing Studio**:
  - `AVAssetReader` hardware sequential decoding, **720p H.264 Proxy transcoding & playback toggle**, embedded `.mp4` audio mixing synced to hardware audio clock, and `180`-frame async prefetch pipeline.
  - `5`-channel **Eased Keyframe Animation** with timeline-draggable diamonds & Bézier curve preview, **Curve Speed Ramping** (`Constant`, `Slow-Mo Dip`, `Ramp Up`, `Bullet Time`), one-click **Freeze Frame (`⇧F`)**, broadcast **Scopes (Histogram / Luma Waveform / RGB Parade)**, SMPTE `HH:MM:SS:FF` timecode, loop playback, full `.srt`/`.vtt` subtitle editing & export, and cancellable **H.264 / HEVC / ProRes 422 & 4444 / GIF / PNG Sequence / FCPXML** export.

- **Reliability & Extensibility**:
  - Background atomic crash recovery snapshots with startup restore banner & native macOS `⌘Q` unsaved-changes quit guard.
  - Open `.luma` folder format, runtime `.metal` compute shader plugins, sandboxed `JavaScriptCore` script plugins, and built-in **MCP Server** (`--mcp-server` JSON-RPC 2.0).

---

## Keyboard Shortcuts / 快捷键速查

| Shortcut | Scope | Action |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` | Global | Switch Image / Audio / Video Studio |
| `⌘K` / `⌘B` / `⌘I` | Global | Command Palette / Media Bin / AI Copilot |
| `⌘Z` / `⇧⌘Z` | Global | Undo / Redo |
| `⌘S` / `⇧⌘S` / `⌘E` | Global | Save / Save As / Export |
| `⌘+` / `⌘-` / `⌘0` | Global | Zoom In / Zoom Out / Reset Fit |
| `Space` | Audio & Video | Play / Pause |
| `Delete` / `⇧+Delete` | All Studios | Delete Selection / Ripple Delete (Video) |
| `V` / `M` / `P` / `B` / `E` / `I` / `C` / `Q` / `T` | Image Studio | Select / Marquee / Pen / Brush / Eraser / Eyedropper / Crop / Mask Brush / Text |
| `[` / `]` | Image Studio | Decrease / Increase Brush Size |
| `J` / `K` / `L` / `←` / `→` | Video Studio | Shuttle -1s / Pause / Shuttle +1s / Frame Step |
| `B` / `N` / `M` / `⇧F` | Video Studio | Split Clip / Toggle Magnetic Snap / Add Marker / Insert Freeze Frame |
| `R` / `A` / `B` | Audio Studio | Record / Toggle Volume Automation / Split Audio Clip |

---

## Download & Install / 下载安装

Download the latest macOS release from [GitHub Releases](https://github.com/Rouzzf/LumaForge/releases) (Apple Silicon / macOS 14.0+):
- `LumaForge-v1.0.0-macOS.dmg` (drag-and-drop installer)
- `LumaForge-v1.0.0-macOS-arm64.zip`

> **First Launch Note (Ad-hoc Signed)**: If macOS Gatekeeper warns on first open for an unsigned/ad-hoc open-source build, run:
> ```bash
> xattr -cr /Applications/LumaForge.app
> ```

---

## Build, Test & Package / 构建与测试

Requirements: macOS 14.0+ (Apple Silicon recommended), Xcode 16+ / Swift 6+.

```bash
# Build & run all 14 test suites (46 tests)
swift build
swift test

# Package standalone LumaForge.app (dist/LumaForge.app)
./scripts/bundle-app.sh release

# Build distributable drag-and-drop DMG (dist/LumaForge-macOS.dmg)
./scripts/build-dmg.sh

# Run built-in MCP Server over stdio
./dist/LumaForge.app/Contents/MacOS/LumaForge --mcp-server
```

---

## License

MIT License. See [LICENSE](LICENSE).
