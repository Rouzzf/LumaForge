**English** | [简体中文](README.zh-CN.md)

# LumaForge

**LumaForge** is an open-source, lightweight, native macOS creative production workstation unifying **Graphic & UI Design + Audio/DAW Production + Video Editing & Color + AI Copilot** in a single Metal GPU-accelerated app (`v1.2.0`).

Engineered end-to-end with **Swift 6 + Metal GPU + CoreImage + AVFoundation + CoreMIDI**, LumaForge connects all three studios over an open `.luma` folder package format and a unified transactional undo/redo history engine.

---

## What's New in v1.2.0 (Pro Workstation Edition)

- **Pro Retouching, Selections & Print Pipeline (Photoshop-Grade)**:
  - **Freehand Lasso (`L`) & Magic Wand Flood-Fill (`W`)** with adjustable tolerance and polygon masking (`MaskKind.polygon`).
  - **Clone Stamp (`S`)** (`⌥+Click` source anchor), **Spot Healing (`J`)**, **Dodge & Burn** brushes, plus live **Stylus/Trackpad Pressure Sensitivity** (`NSEvent.pressure`).
  - **Adobe Photoshop `.psd` Multi-Layer Binary Importer** (`PSDImporter`, supporting Raw & PackBits RLE channels), **16-bit Deep Color** export, **CMYK** print profile conversion, and real-time **CMYK Soft Proofing**.
- **Pro Vector & UI Workflow (Figma / Illustrator-Grade)**:
  - **Direct Selection (`A`)** for dragging individual Bézier anchors and cubic handles directly on the canvas.
  - **Exact CoreGraphics Vector Boolean Operations** (**Union / Subtract / Intersect / Exclude** via `VectorBooleanEngine`).
  - **Unified Multi-Selection Transform Box**, Photoshop-style Top Context Options Bar, Pixel Rulers & Magnetic Snap Guides (`⌘R`), Layer Grouping (`⌘G` / `⇧⌘G`), and **Visual History Snapshot Panel**.
- **Pro NLE & Broadcast Color (Premiere / DaVinci-Grade)**:
  - True variable-speed **J / K / L Shuttle Playback** (`-4x / -2x / -1x / 0 / 1x / 2x / 4x`) & **Three-Point In/Out (`I` / `O`) Range Extraction**.
  - **Inline Audio Waveforms** rendered inside timeline video/audio clips.
  - **Interactive Cubic Bézier Keyframe Graph Editor** (Newton-Raphson solver with draggable `cp1` / `cp2` tangent handles).
  - **Broadcast Vectorscope (Rec.709 Cb/Cr + Skin-Tone I-Line)**, **Log Color Space Transforms (`Apple Log / S-Log3 / V-Log → Rec.709 / ACES Filmic CST`)**, and **6-Band Selective HSL Qualifier**, plus **3-Way Color Wheels (Lift / Gamma / Gain)**, clip Fade wedges, and Detach Audio.
- **Pro Audio DAW (Logic / Ableton-Grade)**:
  - Expandable **Multi-Bar Piano Roll** (`2–8` bars) with **draggable note duration handles**, **Beat Quantization (`1/4`, `1/8`, `1/16`)**, **Metronome**, and interactive **Velocity Lane**.
  - **CoreMIDI Hardware Input** (`CoreMIDIInputManager`) for live audition & recording, **Send / Aux Mix Bus Routing**, keyed **Sidechain Compression**, granular overlap-add **Pitch Shift DSP**, and **Native AUv3 Plugin GUI Window Hosting** (`CoreAudioKit` floating studio panels).

---

## Supported Languages (10 Major Languages, 100% Parity)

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

## Keyboard Shortcuts

| Shortcut | Scope | Action |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` | Global | Switch Image / Audio / Video Studio |
| `⌘K` / `⌘B` / `⌘I` | Global | Command Palette / Media Bin / AI Copilot |
| `⌥⌘L` | Global | Cycle UI Language (10 Languages) |
| `⌘Z` / `⇧⌘Z` | Global | Undo / Redo (plus clickable History Panel) |
| `⌘S` / `⇧⌘S` / `⌘E` | Global | Save / Save As / Export |
| `⌘+` / `⌘-` / `⌘0` | Global | Zoom In / Zoom Out / Reset Fit |
| `Space` | Audio & Video | Play / Pause |
| `Delete` / `⇧+Delete` | All Studios | Delete Selection / Ripple Delete (Video) |
| `V` / `A` / `M` / `L` / `W` | Image Studio | Select / Direct Select / Marquee / Lasso / Magic Wand |
| `P` / `B` / `S` / `J` / `E` | Image Studio | Pen / Brush / Clone Stamp (`⌥+Click`) / Spot Heal / Eraser |
| `I` / `C` / `Q` / `T` / `[` / `]` | Image Studio | Eyedropper / Crop / Mask Brush / Text / Brush Size |
| `⌘G` / `⇧⌘G` / `⌘R` | Image Studio | Group Layers / Ungroup Layers / Toggle Rulers & Guides |
| `J` / `K` / `L` / `←` / `→` | Video Studio | Shuttle `-4x..+4x` / Pause / Frame Step |
| `I` / `O` / `B` / `N` / `M` / `⇧F` | Video Studio | Mark In / Mark Out / Split / Snap / Marker / Freeze Frame |
| `R` / `A` / `B` | Audio Studio | Record (incl. CoreMIDI) / Automation / Split Clip |

---

## Download & Install

Download the latest macOS release from [GitHub Releases](https://github.com/Rouzzf/LumaForge/releases) (Apple Silicon / macOS 14.0+):
- `LumaForge-v1.2.0-macOS.dmg` (drag-and-drop installer)
- `LumaForge-v1.2.0-macOS-arm64.zip`

> **First Launch Note (Ad-hoc Signed)**: If macOS Gatekeeper warns on first open for an ad-hoc signed open-source build, run:
> ```bash
> xattr -cr /Applications/LumaForge.app
> ```

---

## Architecture & Build

Requirements: macOS 14.0+ (Apple Silicon recommended), Xcode 16+ / Swift 6+.

| Module | Responsibility |
| :--- | :--- |
| `LumaCore` | `.luma` package storage, documents, guides, grouping, history jump, Bézier & timeline math |
| `LumaLocalization` | 10-language JSON localization tables, OS language auto-detection & plugin locale overrides |
| `LumaRender` | Metal/CoreImage GPU renderer, 3-way wheels, CST, HSL, Vector Booleans, PSD parser, 16-bit & CMYK |
| `LumaAudio` | Streaming `AVAudioEngine`, CoreMIDI input, Aux Bus & Sidechain mixer, Pitch Shift DSP & MIDI synth |
| `LumaVideo` | `AVAssetReader` sequential decode, proxy transcoding, fade-ramps, ProRes/HEVC/GIF/FCPXML export |
| `LumaAI` | Built-in local + OpenAI / Ollama / Claude copilot, Auto-Color, Beat Detection, Auto-Duck, Vision/Speech |
| `LumaPlugins` | Runtime Metal shader compiler hooks, `JavaScriptCore` scripts, AUv3 discovery & stdio MCP Server |
| `LumaForge` | SwiftUI native Tri-Studio workstation & floating AUv3 Cocoa UI host |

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
