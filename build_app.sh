#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/src"
ASSETS="$ROOT/assets"
OUT_DIR="$ROOT/dist"
APP_NAME="PaperTrail Reader.app"
APP="$OUT_DIR/$APP_NAME"
MACOS="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"

mkdir -p "$MACOS" "$RES"
cp "$ASSETS/AppIcon.icns" "$RES/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>PaperTrail Reader</string>
    <key>CFBundleDisplayName</key>
    <string>PaperTrail Reader</string>
    <key>CFBundleIdentifier</key>
    <string>dev.papertrail.reader</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleVersion</key>
    <string>1.2</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>PaperTrailReader</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Markdown Document</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>md</string>
                <string>markdown</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

ARCH_FLAGS=""
if [ "$(uname -m)" = "arm64" ]; then
    ARCH_FLAGS="-arch arm64 -arch x86_64"
fi

clang $ARCH_FLAGS -O2 -fobjc-arc -Wall -Wextra -Wno-unused-parameter \
    -framework AppKit \
    -framework WebKit \
    "$SRC/MarkdownRenderer.m" \
    "$SRC/main.m" \
    -o "$MACOS/PaperTrailReader"

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    TARGET="/Applications/$APP_NAME"
    rm -rf "$TARGET"
    cp -R "$APP" "$TARGET"
    echo "Installed $TARGET"
fi
