#!/bin/bash
# Builds the Mac app and its disk image: build.sh <release download URL> <output folder>
set -euo pipefail
downloads="$1"
mkdir -p "$2"
out="$(cd "$2" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
build="$here/../.build/mac"
app="$build/image/T3 Usage Monitor Widget.app"

rm -rf "$build"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$build/icon.iconset"

# One app for both Apple silicon and Intel.
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$arch-apple-macos13.0" -o "$build/widget-$arch" "$here/App.swift"
done
lipo -create "$build/widget-arm64" "$build/widget-x86_64" -output "$app/Contents/MacOS/widget"

sed "s|@@DOWNLOADS@@|$downloads|" "$here/widget.sh" >"$app/Contents/Resources/widget.sh"
for size in 16 32 128 256 512; do
  sips -z $size $size "$here/icon.png" --out "$build/icon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$here/icon.png" --out "$build/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$build/icon.iconset" -o "$app/Contents/Resources/icon.icns"

cat >"$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>T3 Usage Monitor Widget</string>
  <key>CFBundleIdentifier</key><string>dev.t3-usage-monitor-widget</string>
  <key>CFBundleExecutable</key><string>widget</string>
  <key>CFBundleIconFile</key><string>icon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2.0</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST

# Ad hoc: Apple silicon refuses unsigned code. This is not a Developer ID signature.
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ln -s /Applications "$build/image/Applications"
hdiutil create -quiet -ov -volname "T3 Usage Monitor Widget" -srcfolder "$build/image" -format UDZO "$out/T3-Usage-Monitor-Widget.dmg"
ls -lh "$out"
