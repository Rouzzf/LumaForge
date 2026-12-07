#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

"$ROOT_DIR/scripts/bundle-app.sh" release

APP_DIR="$ROOT_DIR/dist/LumaForge.app"
DMG_OUT="$ROOT_DIR/dist/LumaForge-macOS.dmg"
STAGING="$(mktemp -d /tmp/luma-dmg.XXXXXX)"

trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP_DIR" "$STAGING/LumaForge.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG_OUT"
hdiutil create -volname "LumaForge" -srcfolder "$STAGING" -ov -format UDZO "$DMG_OUT"
echo "==> Packaged $DMG_OUT"
