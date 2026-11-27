#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

swift build -c release --product MacGuard
BIN_DIR="$(swift build -c release --product MacGuard --show-bin-path)"
APP="$ROOT/dist/MacGuard.app"

/bin/rm -rf "$APP"
/usr/bin/install -d -m 0755 "$APP/Contents/MacOS" "$APP/Contents/Resources"
/usr/bin/install -m 0755 "$BIN_DIR/MacGuard" "$APP/Contents/MacOS/MacGuard"
/usr/bin/install -m 0644 "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
/usr/bin/install -m 0755 "$ROOT/Guard/macos-guard.sh" "$APP/Contents/Resources/macos-guard.sh"

plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"
printf '%s\n' "$APP"
