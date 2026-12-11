#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SOURCES_DIR="$ROOT_DIR/Sources"
ASSETS_DIR="$ROOT_DIR/assets"
BUILD_TMP="$ROOT_DIR/.build"
DIST_DIR="$ROOT_DIR/dist"
OUT_APP="$DIST_DIR/FloatVideo.app"
CONTENTS="$OUT_APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
ICONSET_DIR="$BUILD_TMP/AppIcon.iconset"

ARCH_MODE="universal" # universal | arm64 | x86_64
VERSION="1.0.0"
MAKE_ZIP=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch)
      ARCH_MODE="${2:-universal}"
      shift 2
      ;;
    --version)
      VERSION="${2#v}"
      shift 2
      ;;
    --no-zip)
      MAKE_ZIP=0
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

rm -rf "$OUT_APP" "$BUILD_TMP"
mkdir -p "$MACOS_DIR" "$RES_DIR" "$ICONSET_DIR"

# 1. Generate multi-resolution macOS AppIcon.icns from assets/icon.png
SRC_ICON="$ASSETS_DIR/icon.png"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$SRC_ICON" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  if [ "$sz2" -le 512 ]; then
    sips -z "$sz2" "$sz2" "$SRC_ICON" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
  else
    cp "$SRC_ICON" "$ICONSET_DIR/icon_${sz}x${sz}@2x.png"
  fi
done
iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"
cp "$ASSETS_DIR/trayTemplate.png" "$RES_DIR/trayTemplate.png"
cp "$ASSETS_DIR/trayTemplate@2x.png" "$RES_DIR/trayTemplate@2x.png"

# 2. Write Info.plist (LSUIElement=true for Space-free menu-bar floating app)
cat > "$CONTENTS/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleExecutable</key>
  <string>FloatVideo</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.floatvideo.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>FloatVideo</string>
  <key>CFBundleDisplayName</key>
  <string>FloatVideo</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
    <key>NSAllowsArbitraryLoadsInWebContent</key>
    <true/>
  </dict>
</dict>
</plist>
EOF

SWIFT_FILES=(
  "$SOURCES_DIR/Settings.swift"
  "$SOURCES_DIR/Platforms.swift"
  "$SOURCES_DIR/HotKeyManager.swift"
  "$SOURCES_DIR/FloatingWindow.swift"
  "$SOURCES_DIR/ToolbarView.swift"
  "$SOURCES_DIR/AppDelegate.swift"
  "$SOURCES_DIR/main.swift"
)

compile_arch() {
  local arch="$1"
  local out_bin="$2"
  swiftc \
    -O \
    -swift-version 5 \
    -target "${arch}-apple-macosx13.0" \
    -framework Cocoa \
    -framework WebKit \
    -framework Carbon \
    "${SWIFT_FILES[@]}" \
    -o "$out_bin"
}

# 3. Compile binary
if [ "$ARCH_MODE" = "universal" ]; then
  compile_arch "arm64" "$BUILD_TMP/FloatVideo-arm64"
  compile_arch "x86_64" "$BUILD_TMP/FloatVideo-x86_64"
  lipo -create "$BUILD_TMP/FloatVideo-arm64" "$BUILD_TMP/FloatVideo-x86_64" -output "$MACOS_DIR/FloatVideo"
else
  compile_arch "$ARCH_MODE" "$MACOS_DIR/FloatVideo"
fi

# 4. Ad-hoc sign locally for smooth macOS execution
codesign --force --deep --sign - "$OUT_APP" >/dev/null 2>&1 || true

rm -rf "$BUILD_TMP"
echo "Built: $OUT_APP ($(du -sh "$OUT_APP" | awk '{print $1}')) [$(lipo -archs "$MACOS_DIR/FloatVideo")]"

if [ "$MAKE_ZIP" -eq 1 ]; then
  ZIP_PATH="$DIST_DIR/FloatVideo-v${VERSION}-macOS-${ARCH_MODE}.zip"
  rm -f "$ZIP_PATH"
  ditto -c -k --sequesterRsrc --keepParent "$OUT_APP" "$ZIP_PATH"
  echo "Packaged: $ZIP_PATH ($(du -sh "$ZIP_PATH" | awk '{print $1}'))"
fi
