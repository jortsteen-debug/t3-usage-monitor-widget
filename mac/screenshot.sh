#!/bin/bash
# Opens the app that build.sh made and saves a picture of its window: screenshot.sh <output folder>
set -euo pipefail
mkdir -p "$1"
out="$(cd "$1" && pwd)"
app="$(cd "$(dirname "$0")/.." && pwd)/.build/mac/image/T3 Usage Monitor Widget.app"
fake="$(mktemp -d)/T3 Code.app"
mkdir -p "$fake/Contents"
/usr/libexec/PlistBuddy -c "Add CFBundleShortVersionString string 0.1.18" "$fake/Contents/Info.plist" >/dev/null
sw_vers -productVersion
swiftc --version 2>&1 | head -1

for look in light dark; do
  style=(-AppleInterfaceStyle Light)
  [[ $look == light ]] || style=(-AppleInterfaceStyle Dark)
  T3_APP="$fake" "$app/Contents/MacOS/widget" "${style[@]}" &
  pid=$!
  sleep 6
  kill -0 "$pid" # still running: it did not crash
  window="$(swift - "$pid" <<'SWIFT'
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
let own = windows.first { $0[kCGWindowOwnerPID as String] as? Int == pid && $0[kCGWindowLayer as String] as? Int == 0 }
print(own?[kCGWindowNumber as String] as? Int ?? 0)
SWIFT
)"
  [[ "$window" != 0 ]] || { echo "FAIL no window"; exit 1; }
  screencapture -x -l"$window" "$out/$look.png" || echo "No permission to take a picture."
  kill "$pid"
  wait "$pid" 2>/dev/null || true
  echo "ok   opens its window ($look)"
done
