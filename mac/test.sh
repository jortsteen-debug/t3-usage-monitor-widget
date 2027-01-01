#!/bin/bash
# Tests install, update, damaged download, missing build and uninstall against a local server.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
temp="$(mktemp -d)"
server=""
trap '[[ -z "$server" ]] || kill "$server"; rm -rf "$temp"' EXIT
version=1.2.3
site="$temp/site/t3-v$version"
target="$temp/Test map & meer"
mkdir -p "$site" "$temp/T3 Code.app/Contents"
/usr/libexec/PlistBuddy -c "Add CFBundleShortVersionString string $version" "$temp/T3 Code.app/Contents/Info.plist" >/dev/null
export T3_APP="$temp/T3 Code.app"

publish() {
  rm -rf "$temp/web" "$site"/*
  mkdir -p "$temp/web/assets"
  echo "$1" >"$temp/web/index.html"
  echo "$1" >"$temp/web/assets/$1.js"
  (cd "$temp/web" && zip -qr "$site/frontend.zip" .)
  shasum -a 256 "$site/frontend.zip" | cut -d' ' -f1 >"$site/frontend.zip.sha256"
}
check() { if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; exit 1; fi; }
refuses() { ! "$@" 2>/dev/null; }

python3 -m http.server 8765 --bind 127.0.0.1 --directory "$temp/site" >/dev/null 2>&1 &
server=$!
curl -s --retry 20 --retry-connrefused --retry-delay 1 -o /dev/null http://127.0.0.1:8765/
sed 's|@@DOWNLOADS@@|http://127.0.0.1:8765|' "$here/widget.sh" >"$temp/widget.sh"

publish one
check "finds T3 Code" test "$(bash "$temp/widget.sh" version)" = "$version"
check "installs" bash "$temp/widget.sh" install "$target"
check "has the files" test -f "$target/frontend/assets/one.js"
publish two
check "updates" bash "$target/widget.sh" update "$target"
check "has the new page" grep -qx two "$target/frontend/index.html"
check "removes old files" test ! -e "$target/frontend/assets/one.js"
if [[ "${CI:-}" == true ]]; then # only a throwaway machine gets the background updater
  mkdir -p "$HOME/Applications"
  cp -R "$T3_APP" "$HOME/Applications/"
  check "turns on automatic updates" bash "$target/widget.sh" install "$target" --auto-update
  sleep 3
  publish two-auto
  launchctl kickstart "gui/$(id -u)/dev.t3-usage-monitor-widget.update"
  for _ in {1..30}; do grep -qx two-auto "$target/frontend/index.html" && break; sleep 1; done
  check "updates in the background" grep -qx two-auto "$target/frontend/index.html"
  publish two
  check "updates again" bash "$target/widget.sh" update "$target"
fi
echo 0000 >"$site/frontend.zip.sha256"
check "refuses a damaged download" refuses bash "$target/widget.sh" update "$target"
check "keeps the working card" grep -qx two "$target/frontend/index.html"
rm "$site"/*
check "waits for a missing build" bash "$target/widget.sh" update "$target"
check "leaves no temporary files" test -z "$(find "$target" -name '.download*')"
echo mine >"$target/mine.txt"
check "uninstalls" bash "$target/widget.sh" uninstall "$target"
check "leaves other files alone" test "$(ls "$target")" = mine.txt
