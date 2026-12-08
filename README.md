# LumaForge

[![macOS](https://img.shields.io/badge/macOS-14.0%2B%20Apple%20Silicon-0A84FF?logo=apple)](https://github.com/Rouzzf/LumaForge/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift)](https://swift.org)
[![Release](https://img.shields.io/github/v/release/Rouzzf/LumaForge)](https://github.com/Rouzzf/LumaForge/releases/tag/v2.2.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**LumaForge** is a native macOS Apple Silicon cross-modal creative workstation integrating **Photo & UI Design**, **Multi-Track DAW & MIDI Studio**, and **Non-Linear Video & Color Grading** inside a single zero-electron GPU-accelerated `.luma` project architecture.

> Read in other languages: **[简体中文文档 (README.zh-CN.md)](README.zh-CN.md)**

---

## What's New in v2.2.0 ("Creation Closure & 100% Localization")

- **Complete Direct Creation Flows Across DAW & NLE**:
  - **Audio Studio**: Direct **Import Audio…** (`.wav`, `.mp3`, `.m4a`, `.aiff`, `.flac`) + **Import .mid…** inside `+ Tracks`, with duration probing and automatic track assignment, plus synchronized playback Stop timer cleanup.
  - **Video Studio**: 1-click **+ Text Title**, **+ 3D Clip**, and **+ Adjustment Clip** inside `+ Add` (alongside `+ Video / Audio / Adjustment Track`), plus a live **Title Typography Inspector** (`Text`, `Color`, `Font Size`, `Stroke Width`, `Alignment`).
- **Canvas Precision & UX Ergonomics**:
  - Live dashed **Pen Tool polyline path preview** while plotting anchors, plus **Enter/Return** (`⇧Return` closed) path completion.
  - Fixed **Before/After split wipe drag** coordinate space (`imageCanvasSpace`) and added a quick **Save (`⌘S`)** dirty-state button in the top bar.
- **100% 10-Language Coverage**: Translated every remaining UI label, context menu, Piano Roll hint, and cheat sheet entry across all **10 locales (513 keys × 10 languages)** and **67 Command Palette actions**.

---

## What's New in v2.1.0 ("4 Purpose-Built Persona Workspaces")

Switching workspace modes in the top bar now transforms the entire layout, toolset, inspectors, and workflow to fit each user role:
- **Easy Mode (`.casual`)**: Decluttered Express Creator workflow — swaps the 22-tool grid for 6 essential tools + **One-Click Style Looks** (`Cinema Teal`, `Warm Sunset`, `Film Classic`, `High Noir`, `Vivid Pop`, `Soft Portrait`), quick sliders, Express AI Magic Bar, CapCut-style simplified timeline, and Express Podcast/Beat bar.
- **Pro Design (`.designer`)**: Full Photoshop/Figma workstation — switches straight to Image Studio with full 22-tool grid, **Pro Design Quick Dock** (`Import PSD`, `CMYK Proof`, `Create Component`, `Vector Boolean`), **Visual History Panel** open by default, Pixel Rulers, and Design Tokens & Components expanded.
- **Pro Editor (`.editor`)**: Premiere/DaVinci Broadcast NLE & Mixing suite — switches straight to Video Studio with a permanent **Broadcast Scopes Dock** (live SMPTE Timecode, Rec.709 Vectorscope/Parade/Waveform, quick `FCPXML`/`EDL` copy), full `Ripple / Roll / Slip / Slide` trim modes, and Audio Studio defaulted to **Mixer & DSP Console + AUv3 Rack**.
- **Developer (`.developer`)**: Technical Design & Engine Lab — adds a live **Dev Mode Spec Inspector** (`SwiftUI` | `CSS` | `JSON` code generator with box model telemetry), Sequence & Live `AVAudioEngine` Telemetry strips, plus the bottom JS REPL / Live Metal Compiler / JSON Manifest / MCP Inspector console.

---

## v2.0.0 ("Real-Time Pro Core") Highlights

- **True Real-Time Per-Track Audio Engine (`AVAudioEngine`) & AUv3 Insert Rack**:
  - Dedicated per-track `AVAudioPlayerNode -> AVAudioUnitEQ -> [AUv3 Inserts] -> AVAudioMixerNode -> mainMixerNode` graph enabling glitch-free live volume, pan, mute/solo, 3-band EQ, and AUv3 bypass tweaking during playback.
  - Full AUv3 insert persistence (`fullState` Base64 binary plist capture on plugin window close) with identical offline `AVAudioEngine` manual-render parity on export.
  - Native `AVAudioUnitSampler` `.sf2` / `.dls` SoundFont instrument rendering alongside built-in procedural synthesis.
- **Pro NLE Editing & Apple Vision Motion Tracking**:
  - Dedicated **Ripple, Roll, Slip, and Slide** timeline trim modes (`TimelineMath`) alongside variable-speed J/K/L shuttle (`-4x..+4x`) with bidirectional prefetch caching.
  - Nested **Compound Clips** (`VideoClipSourceKind.compound`), **CMX 3600 EDL (`.edl`)** & **FCPXML (`.fcpxml`)** timeline interchange.
  - Built-in **Apple Vision (`VNTrackObjectRequest`) Motion Tracker** generating frame-accurate position & scale keyframes.
- **Pro Design System, Bidirectional `.psd` & High-Res Retouching**:
  - **Light / Dark Design Tokens** with live semantic layer binding and **Master Component / Instance Override** propagation (`DesignSystemEngine`).
  - Bidirectional multi-layer **Adobe Photoshop `.psd` export & import** preserving blend modes, opacity, visibility, and PackBits RLE scanline compression.
  - Non-destructive GPU **Liquify Warp** (`Push`, `Bloat`, `Pinch`, `Twirl`), harmonic Poisson **Content-Aware Fill**, and lazy CoreImage **8K+ Tiled Viewport Rendering**.
- **Modular Architecture**: Refactored into domain-scoped `StudioViewModel+*.swift` extensions backed by **70 automated tests across 17 suites** and 100% key parity across **10 languages**.

---

## Core Architecture & Workspaces

| Module / Studio | Key Capabilities |
|---|---|
| **`LumaRender` (Photo & UI)** | Metal + CoreImage pipeline, Tiled 8K viewport rendering, Freehand Lasso / Magic Wand / Pen / Direct-Select Bézier handles, CoreGraphics Vector Booleans (`Union`, `Subtract`, `Intersect`, `Exclude`), tablet-pressure Retouching (`Clone Stamp`, `Spot Heal`, `Dodge`, `Burn`, `Liquify`, `Content-Aware Fill`), `.psd` bidirectional R/W, 16-bit Deep & CMYK Soft-Proof export, Light/Dark Design Tokens & Components |
| **`LumaAudio` (DAW & MIDI)** | Real-time per-track `AVAudioEngine` graph, AUv3 Insert Rack with live Cocoa UI & `fullState` persistence, `AVAudioUnitSampler` `.sf2`/`.dls` playback, CoreMIDI live hardware input, expandable 2–8 bar Piano Roll with Quantize (`1/4`, `1/8`, `1/16`), Send/Aux Buses, keyed Sidechain Compression, granular Pitch Shift |
| **`LumaVideo` (NLE & Color)** | Multi-track timeline (`Ripple`, `Roll`, `Slip`, `Slide`), Compound Clips, Vision `VNTrackObjectRequest` Motion Tracker, Interactive Cubic Bézier Keyframes, Rec.709 Broadcast Vectorscope, Log CST (`Apple Log`, `S-Log3`, `V-Log`, `ACES Filmic`), 6-Band HSL Qualifier, ProRes 422/4444 / H.264 / HEVC / GIF / PNG Sequence / FCPXML / CMX 3600 EDL |
| **`LumaAI` & `LumaPlugins`** | On-device Vision Cutout, Auto-Captions, Silence Removal, Auto-Duck, Smart Reframe, Beat Sync, JavaScriptCore + Metal Runtime Plugins, `--mcp-server` JSON-RPC bridge |
| **`LumaLocalization`** | 10-language engine (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`, `fr`, `de`, `pt-BR`, `ru`) with automatic OS detection & live switching |

---

## Build & Run

Requires **macOS 14.0+** on Apple Silicon and **Xcode 16+ / Swift 6**.

```bash
# Build all modules and executable
swift build --disable-sandbox

# Run full test suite (17 suites / 70 tests)
swift test --disable-sandbox

# Package standalone macOS .app bundle
./scripts/bundle-app.sh release
open dist/LumaForge.app
```

---

## MCP Server Integration

LumaForge includes a built-in Model Context Protocol (`--mcp-server`) server over stdio (`2024-11-05`):

```bash
./dist/LumaForge.app/Contents/MacOS/LumaForge --mcp-server
```

---

## License

Released under the [MIT License](LICENSE).
