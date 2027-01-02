#!/bin/bash
# Opens the app that build.sh made and saves a picture of its window: screenshot.sh <output folder>
# For a throwaway machine: it changes the system's light or dark appearance.
set -euo pipefail
[[ "${CI:-}" == true ]] || { echo "Run this on a throwaway machine."; exit 1; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
app="$(cd "$(dirname "$0")/.." && pwd)/.build/mac/image/T3 Usage Monitor Widget.app"
fake="$(mktemp -d)/T3 Code.app"
mkdir -p "$fake/Contents"
/usr/libexec/PlistBuddy -c "Add CFBundleShortVersionString string 0.1.18" "$fake/Contents/Info.plist" >/dev/null
sw_vers -productVersion
swiftc --version 2>&1 | head -1

for look in light dark; do
  dark=false; [[ $look == light ]] || dark=true
  osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $dark" || echo "Can't switch to $look."
  open -n --env "T3_APP=$fake" "$app"
  sleep 6
  pid="$(pgrep -f "$app/Contents/MacOS/widget")" # still running: it did not crash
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
  while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
  echo "ok   opens its window ($look)"
done
