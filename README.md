**English** | [简体中文](README.zh-CN.md)

# LumaForge

**LumaForge** is an open-source, lightweight, native macOS creative production suite unifying **Graphic & UI Design + Audio/DAW Production + Video Editing + AI Copilot** in a single Metal GPU-accelerated app (`v1.1.0`).

Engineered end-to-end with **Swift 6 + Metal GPU + CoreImage + AVFoundation**, LumaForge connects all three studios over an open `.luma` folder package format and a unified transactional undo/redo history engine.

---

## What's New in v1.1.0

- **10 Major World Languages (`LumaLocalization`)**: Full native UI localization with 100% key parity across **English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português (Brasil), and Русский**, automatic OS language detection on first launch, a 10-language switcher in both the toolbar & menu bar, and locale-matched on-device AI speech transcription.
- **Photoshop-Style Top Context Options Bar + Pixel Rulers & Snap Guides (`⌘R`)**: Context-sensitive tool options bar docked above the canvas, live top/left pixel rulers (click to drop vertical/horizontal cyan guides, drag to reposition, snap layers within 10px, double-click to remove).
- **Layer Grouping & Ungrouping (`⌘G` / `⇧⌘G`)**: Non-destructive `.group` containers preserving child paint strokes, color adjustments, effects, transforms, masks, and blend modes.
- **Interactive 3-Way Color Wheels (Lift / Gamma / Gain)**: Real-time draggable HSV color wheels backed by GPU `CIColorMatrix` + `CIColorPolynomial` math for shadows, midtones, and highlights.
- **Video Clip Fade Wedges & Audio Detachment**: Visual clip fade-in/fade-out wedges with compositor opacity ramps, plus one-click **Detach Audio** on `.videoAsset` clips for J-cuts and L-cuts.
- **DAW Metronome & Piano Roll Velocity Lane**: Synthesized beat-accurate downbeat/upbeat metronome click track inside the streaming and offline audio mixer, plus interactive per-note MIDI velocity bars.

---

## Supported Languages

| Code | Language | Speech Locale |
| :--- | :--- | :--- |
| `en` | English | `en-US` |
| `zh-Hans` | 简体中文 (Simplified Chinese) | `zh-CN` |
| `zh-Hant` | 繁體中文 (Traditional Chinese) | `zh-TW` |
| `ja` | 日本語 (Japanese) | `ja-JP` |
| `ko` | 한국어 (Korean) | `ko-KR` |
| `es` | Español (Spanish) | `es-ES` |
| `fr` | Français (French) | `fr-FR` |
| `de` | Deutsch (German) | `de-DE` |
| `pt-BR` | Português (Brasil) | `pt-BR` |
| `ru` | Русский (Russian) | `ru-RU` |

---

## Key Capabilities

- **Tri-Studio Architecture (`⌘1` / `⌘2` / `⌘3`)**:
  - Live cross-modal workflows (`Image -> Video`, `Audio -> Video`, `Video Frame -> Image`, `Video Audio -> Audio`).
  - Unified **Media Bin (`⌘B`)** with asset type badges, `PROXY` status indicators, Finder reveal, one-click studio insertion, and unused-asset purge.
  - 4 adaptive **Workspace Personas** (Easy Mode, Pro Design, Pro Editor, Developer) with collapsible progressive inspectors.
- **Graphic & UI Design Studio**:
  - Multi-layer compositing with `24` blend modes, **Figma-style multi-selection, 6-way align & H/V distribute**, **Layer Grouping (`⌘G` / `⇧⌘G`)**, **Pixel Rulers & Draggable Cyan Guides (`⌘R`)**, Top Context Options Bar, transform handles, H/V flip, and undoable Layer Flattening.
  - **Rectangular Marquee (`M`)** with marching-ants overlay (Convert to Mask / Invert Mask / Crop to Selection) and **Vector Bézier Pen (`P`)** for resolution-independent curves & shapes.
  - **O(1) incremental Paint Brush (`B`) & Eraser (`E`)**, **Eyedropper (`I`)**, **Mask Brush (`Q`)**, non-destructive **Canvas Crop (`C`)**, Camera RAW (`CIRAWFilter`), 3D `.usdz`/`.obj` layers (`SceneKit`), `.cube` 3D LUTs, `30` Metal/CoreImage effects, and Apple Vision one-click subject cutout.
  - **Design Tokens & Developer Handoff**: Curated & custom brand Color Tokens, one-click **SwiftUI / CSS code snippet** copy, **W3C SVG Vector (`.svg`)** export, and **`@1x / @2x / @3x` UI Asset Slice** export (`PNG / JPEG / TIFF / HEIC / WebP / BMP / PDF`).
- **Audio & DAW Studio**:
  - Multi-track waveform & FFT spectrogram (`vDSP`) with **hardware-clock playhead**, synthesized **Metronome Click Track**, and draggable/trimmable/splittable audio clips (`AudioClipMath`).
  - Interactive **Volume Automation envelope curves**, **AI Auto-Duck Music under Voice**, live microphone recording, **Piano Roll MIDI editor with interactive Velocity Lane** (`piano`, `synthPad`, `bass`, `drumKit`), `12` built-in DSP effects + AUv3 hosting, and LUFS loudness export (`WAV / FLAC / AAC / ALAC / AIFF / CAF / MIDI`).
- **Video & Color Studio**:
  - `AVAssetReader` hardware sequential decoding, **720p H.264 Proxy transcoding & playback toggle**, embedded `.mp4` audio mixing synced to the hardware audio clock, and **Detach Audio** for J/L cuts.
  - **3-Way Color Wheels (Lift / Gamma / Gain)**, Tone Curve, 3D LUTs, `5`-channel **Eased Keyframe Animation** with timeline-draggable diamonds, clip **Fade In / Fade Out wedges**, **Curve Speed Ramping**, one-click **Freeze Frame (`⇧F`)**, broadcast **Scopes (Histogram / Luma Waveform / RGB Parade)**, SMPTE `HH:MM:SS:FF` timecode, loop playback, full `.srt`/`.vtt` subtitle editing & export, and cancellable **H.264 / HEVC / ProRes 422 & 4444 / GIF / PNG Sequence / FCPXML** export.
- **Reliability & Extensibility**:
  - Background atomic crash recovery snapshots with startup restore banner & native macOS `⌘Q` unsaved-changes quit guard.
  - Open `.luma` folder package format, runtime `.metal` compute shader plugins, sandboxed `JavaScriptCore` script plugins, and built-in **MCP Server** (`--mcp-server` JSON-RPC 2.0).

---

## Keyboard Shortcuts

| Shortcut | Scope | Action |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` | Global | Switch Image / Audio / Video Studio |
| `⌘K` / `⌘B` / `⌘I` | Global | Command Palette / Media Bin / AI Copilot |
| `⌥⌘L` | Global | Cycle UI Language (10 Languages) |
| `⌘Z` / `⇧⌘Z` | Global | Undo / Redo |
| `⌘S` / `⇧⌘S` / `⌘E` | Global | Save / Save As / Export |
| `⌘+` / `⌘-` / `⌘0` | Global | Zoom In / Zoom Out / Reset Fit |
| `Space` | Audio & Video | Play / Pause |
| `Delete` / `⇧+Delete` | All Studios | Delete Selection / Ripple Delete (Video) |
| `V` / `M` / `P` / `B` / `E` / `I` / `C` / `Q` / `T` | Image Studio | Select / Marquee / Pen / Brush / Eraser / Eyedropper / Crop / Mask Brush / Text |
| `⌘G` / `⇧⌘G` / `⌘R` | Image Studio | Group Layers / Ungroup Layers / Toggle Rulers & Guides |
| `[` / `]` | Image Studio | Decrease / Increase Brush Size |
| `J` / `K` / `L` / `←` / `→` | Video Studio | Shuttle -1s / Pause / Shuttle +1s / Frame Step |
| `B` / `N` / `M` / `⇧F` | Video Studio | Split Clip / Toggle Magnetic Snap / Add Marker / Insert Freeze Frame |
| `R` / `A` / `B` | Audio Studio | Record / Toggle Volume Automation / Split Audio Clip |

---

## Download & Install

Download the latest macOS release from [GitHub Releases](https://github.com/Rouzzf/LumaForge/releases) (Apple Silicon / macOS 14.0+):
- `LumaForge-v1.1.0-macOS.dmg` (drag-and-drop installer)
- `LumaForge-v1.1.0-macOS-arm64.zip`

> **First Launch Note (Ad-hoc Signed)**: If macOS Gatekeeper warns on first open for an ad-hoc signed open-source build, run:
> ```bash
> xattr -cr /Applications/LumaForge.app
> ```

---

## Architecture & Build

Requirements: macOS 14.0+ (Apple Silicon recommended), Xcode 16+ / Swift 6+.

| Module | Responsibility |
| :--- | :--- |
| `LumaCore` | `.luma` package storage, documents, guides, grouping, command history, keyframe & timeline math |
| `LumaLocalization` | 10-language JSON localization tables, OS language auto-detection & plugin locale overrides |
| `LumaRender` | Metal / CoreImage GPU renderer, 3-way Color Wheels, RAW develop, SceneKit 3D, SVG export |
| `LumaAudio` | Streaming `AVAudioEngine` hardware clock, metronome, DSP rack, LUFS mixer & MIDI synthesizer |
| `LumaVideo` | `AVAssetReader` sequential decode, proxy transcoding, fade-ramps, ProRes/HEVC/GIF/FCPXML export |
| `LumaAI` | Built-in local + OpenAI / Ollama / Claude copilot, Auto-Color, Beat Detection, Auto-Duck, Vision/Speech |
| `LumaPlugins` | Runtime Metal shader compiler hooks, `JavaScriptCore` scripts, AUv3 host & stdio MCP Server |
| `LumaForge` | SwiftUI native Tri-Studio desktop workspace |

```bash
# Build & run all automated test suites
swift build
swift test

# Package standalone LumaForge.app (dist/LumaForge.app)
./scripts/bundle-app.sh release

# Build distributable drag-and-drop DMG
./scripts/build-dmg.sh

# Run built-in MCP Server over stdio
./dist/LumaForge.app/Contents/MacOS/LumaForge --mcp-server
```

---

## License

MIT License. See [LICENSE](LICENSE).
