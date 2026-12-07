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

# Generate programmatic app icon (.icns) using CoreGraphics + iconutil
ICONSET_DIR="$(mktemp -d /tmp/luma-icon.XXXXXX)/LumaForge.iconset"
mkdir -p "$ICONSET_DIR"
swift - <<'SWIFT' "$ICONSET_DIR"
import AppKit
import ImageIO
import UniformTypeIdentifiers

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [16, 32, 128, 256, 512]
let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

for sz in sizes {
    for scale in [1, 2] {
        let px = sz * scale
        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: px * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { continue }

        let rect = CGRect(x: 0, y: 0, width: px, height: px)
        let inset = rect.insetBy(dx: CGFloat(px) * 0.06, dy: CGFloat(px) * 0.06)
        let path = CGPath(roundedRect: inset, cornerWidth: CGFloat(px) * 0.22, cornerHeight: CGFloat(px) * 0.22, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let c0 = CGColor(red: 0.12, green: 0.24, blue: 0.56, alpha: 1)
        let c1 = CGColor(red: 0.48, green: 0.18, blue: 0.72, alpha: 1)
        if let grad = CGGradient(colorsSpace: cs, colors: [c0, c1] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(px)), end: CGPoint(x: CGFloat(px), y: 0), options: [])
        }
        ctx.restoreGState()

        if let cg = ctx.makeImage() {
            let suffix = scale == 2 ? "@2x" : ""
            let url = outDir.appendingPathComponent("icon_\(sz)x\(sz)\(suffix).png")
            if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, cg, nil)
                CGImageDestinationFinalize(dest)
            }
        }
    }
}
SWIFT

if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES/AppIcon.icns" || true
fi
rm -rf "$(dirname "$ICONSET_DIR")"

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
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>LumaForge uses your microphone to record voiceovers and instruments in the Audio Studio.</string>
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

echo "==> Bundled $APP_DIR"
