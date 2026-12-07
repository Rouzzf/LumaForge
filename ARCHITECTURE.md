# LumaForge Architecture

## 1. Module Topology (SwiftPM)

```text
LumaForge (Executable: AppKit + SwiftUI + MTKView + --mcp-server CLI)
 ├── LumaCore         (Pure Sendable/Codable models, .luma package store, CommandBus, Undo/Redo)
 ├── LumaLocalization (Runtime EN / zh-Hans JSON i18n + plugin locale overlay)
 ├── LumaRender       (Metal + CoreImage + CIRAWFilter + SceneKit 3D + Vision + Runtime .metal compiler)
 ├── LumaAudio        (AVAudioEngine + vDSP FFT/Waveform + Synth/MIDI + 12 DSP Effects + AUv3 + Export)
 ├── LumaVideo        (AVFoundation MediaStore + LRU Frame Cache + SRT/VTT + Compositor + AVAssetWriter)
 └── LumaPlugins      (Plugin discovery + JavaScriptCore sandbox + Metal/AUv3 registration + MCP Server)
```

## 2. Open `.luma` Project Package Format

Inspired by transparent file-driven creative workflows, a `.luma` project is a standard directory:

```text
MyProject.luma/
 ├── manifest.json    # Atomic-written project tree (assets, imageDocuments, audioDocuments, videoDocuments)
 ├── assets/          # UUID-named media files (<uuid>.png, <uuid>.wav, <uuid>.mp4, <uuid>.usdz)
 └── luts/            # Imported 3D LUT (.cube) files
```

### Cross-Modal Nesting
- `ImageDocument` can be referenced inside `VideoClip.sourceKind = .imageDocument(UUID)`.
- `AudioDocument` can be referenced inside `VideoClip.sourceKind = .audioDocument(UUID)`.
- `VideoDocument` frames and audio tracks can be extracted directly into new `ImageDocument` / `AudioDocument` entries.

## 3. 4-Tier Extensibility

1. **Runtime Metal Shader Plugins**: Folder with `plugin.json`, `kernel.metal`, and `locales/*.json`. Compiled at runtime via `MTLDevice.makeLibrary(source:options:)`.
2. **Preset Packs**: JSON presets for color grading, effect chains, and export configurations.
3. **JavaScriptCore Automation**: Sandboxed `JSContext` exposing `luma.*` project/layer/track/MIDI/timeline APIs.
4. **Native AUv3 & Built-in MCP Server**: Discovers system Audio Units and exposes JSON-RPC 2.0 MCP tools via `--mcp-server`.

## 4. Internationalization (i18n)

- All UI labels, effect parameters, action descriptors, and error messages use stable translation keys resolved via `LumaLocalization` (`en.json` and `zh-Hans.json`).
- Plugins ship their own `locales/{lang}.json` overlaid into the central registry at load time with automatic English fallback.
