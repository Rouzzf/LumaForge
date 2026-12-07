#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="${1:-release}"
echo "==> Building LumaForge ($CONFIG)..."
BUILD_FLAGS=(-c "$CONFIG")
if [ "${LUMA_DISABLE_SANDBOX:-0}" = "1" ]; then
    BUILD_FLAGS+=(--disable-sandbox)
fi
swift build "${BUILD_FLAGS[@]}"

BIN_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"
APP_DIR="$ROOT_DIR/dist/LumaForge.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES/Plugins"

cp "$BIN_DIR/LumaForge" "$MACOS/LumaForge"
chmod +x "$MACOS/LumaForge"

# Copy SwiftPM resource bundles (e.g., LumaLocalization)
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$RESOURCES/" \;

# Copy example plugins
cp -R "$ROOT_DIR/Plugins/Examples" "$RESOURCES/Plugins/"

# Generate programmatic app icon (.icns) directly using CoreGraphics + Apple ICNS container
TMP_SWIFT="$(mktemp /tmp/luma-icon-gen.XXXXXX.swift)"
cat > "$TMP_SWIFT" <<'SWIFT'
import AppKit
import ImageIO
import UniformTypeIdentifiers

let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
let entries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024),
]

let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

func makeIconPNG(px: Int) -> Data? {
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: px * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let fpx = CGFloat(px)
    let rect = CGRect(x: 0, y: 0, width: fpx, height: fpx)
    let inset = rect.insetBy(dx: fpx * 0.06, dy: fpx * 0.06)
    let bgPath = CGPath(roundedRect: inset, cornerWidth: fpx * 0.22, cornerHeight: fpx * 0.22, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let c0 = CGColor(red: 0.09, green: 0.22, blue: 0.54, alpha: 1)
    let c1 = CGColor(red: 0.48, green: 0.17, blue: 0.72, alpha: 1)
    if let grad = CGGradient(colorsSpace: cs, colors: [c0, c1] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: fpx), end: CGPoint(x: fpx, y: 0), options: [])
    }

    // Crisp glowing prism diamond emblem
    let cx = fpx * 0.5
    let cy = fpx * 0.5
    let r = fpx * 0.24
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.94))
    ctx.beginPath()
    ctx.move(to: CGPoint(x: cx, y: cy + r))
    ctx.addLine(to: CGPoint(x: cx + r, y: cy))
    ctx.addLine(to: CGPoint(x: cx, y: cy - r))
    ctx.addLine(to: CGPoint(x: cx - r, y: cy))
    ctx.closePath()
    ctx.fillPath()
    ctx.restoreGState()

    guard let cg = ctx.makeImage(),
          let data = CFDataCreateMutable(nil, 0),
          let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, cg, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return data as Data
}

var body = Data()
for (osType, px) in entries {
    guard let png = makeIconPNG(px: px), osType.utf8.count == 4 else { continue }
    body.append(contentsOf: osType.utf8)
    var chunkSize = UInt32(8 + png.count).bigEndian
    body.append(Data(bytes: &chunkSize, count: 4))
    body.append(png)
}

var icns = Data("icns".utf8)
var totalSize = UInt32(8 + body.count).bigEndian
icns.append(Data(bytes: &totalSize, count: 4))
icns.append(body)
try icns.write(to: outURL, options: .atomic)
SWIFT

swift "$TMP_SWIFT" "$RESOURCES/AppIcon.icns"
rm -f "$TMP_SWIFT"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>LumaForge</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>dev.lumaforge.studio</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LumaForge</string>
    <key>CFBundleDisplayName</key>
    <string>LumaForge</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>LumaForge uses your microphone to record voiceovers and instruments in the Audio Studio.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>LumaForge uses on-device speech recognition to automatically transcribe captions for video timelines.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>luma</string>
            </array>
            <key>CFBundleTypeName</key>
            <string>LumaForge Project Package</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSTypeIsPackage</key>
            <true/>
        </dict>
    </array>
</dict>
</plist>
PLIST

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP_DIR" 2>/dev/null || true
fi

echo "==> Bundled $APP_DIR"
