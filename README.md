# LumaForge

**LumaForge** is an open-source, lightweight, native macOS creative production suite unifying **Image Editing + Audio/DAW Production + Video Editing + AI Copilot** in a single Metal GPU-accelerated app.

**LumaForge** 是一款开源、轻量、原生的 macOS 创作生产力套件，将 **图片精修 + 音频/DAW 工作站 + 多轨视频剪辑 + 本地 AI 助手** 融为一体，全链路采用 Swift 6 + Metal GPU + AVFoundation 构建，开放式 `.luma` 目录工程格式与全局可撤销事务体系贯穿三大工作台。

---

## Key Capabilities / 核心生产能力

- **Tri-Studio Architecture (`⌘1` / `⌘2` / `⌘3`)**:
  - Live cross-modal nesting (`Image -> Video`, `Audio -> Video`, `Video Frame -> Image`, `Video Audio -> Audio`).
  - Unified **Media Bin (`⌘B`)** with asset inspection, one-click studio insertion, Finder reveal, and unused-asset cleanup.
- **Image Studio**:
  - Non-destructive multi-layer stack with **Figma-style multi-selection & 6-way alignment**, `24` blend modes, transform handles, horizontal/vertical flip, **O(1) incremental Paint Brush & Eraser**, **Eyedropper (`I`)**, **Mask Brush (`Q`)**, non-destructive **Canvas Crop (`C`)**, Layer Flattening, Camera RAW (`CIRAWFilter`), 3D `.usdz`/`.obj` layers (`SceneKit`), `.cube` 3D LUTs, `30` Metal/CoreImage effects, and Vision one-click cutout.
- **Audio & DAW Studio**:
  - Multi-track waveform & FFT spectrogram (`vDSP`), **hardware-clock playhead**, interactive **draggable/trimmable/splittable audio clips**, **Volume Automation envelope curve**, microphone recording, Piano Roll MIDI editor (`piano`, `synthPad`, `bass`, `drumKit`), `12` DSP effects + AUv3 instantiation, and LUFS loudness export.
- **Video Studio**:
  - `AVAssetReader` hardware sequential decoding + **720p H.264 Proxy transcoding & playback toggle**, embedded `.mp4` audio mixing synced to hardware audio clock, `180`-frame async prefetch pipeline, `5`-channel **Eased Keyframe Animation** with timeline-draggable diamonds & Bézier curve preview, filmstrip clip thumbnails, SMPTE `HH:MM:SS:FF` timecode, loop playback, full `.srt`/`.vtt` subtitle editing & export, and cancellable H.264/HEVC/ProRes/GIF/FCPXML export.
- **Reliability & Extensibility**:
  - Background atomic crash recovery snapshots with startup restore banner, native macOS unsaved-changes quit confirmation, bilingual **English / 简体中文** live toggle, `.metal` compute shader + JavaScriptCore plugins, and headless `--mcp-server` JSON-RPC 2.0 interface.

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
| `V` / `B` / `E` / `I` / `C` / `Q` / `T` | Image Studio | Select / Brush / Eraser / Eyedropper / Crop / Mask Brush / Text |
| `[` / `]` | Image Studio | Decrease / Increase Brush Size |
| `J` / `K` / `L` / `←` / `→` | Video Studio | Shuttle -1s / Pause / Shuttle +1s / Frame Step |
| `B` / `N` / `M` | Video Studio | Split Clip / Toggle Magnetic Snap / Add Marker |
| `R` / `A` / `B` | Audio Studio | Record / Toggle Volume Automation / Split Audio Clip |

---

## Build, Test & Package / 构建与打包

Requirements: macOS 14.0+ (Apple Silicon recommended), Xcode 16+ / Swift 6+.

```bash
# Build & run all 12 test suites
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
