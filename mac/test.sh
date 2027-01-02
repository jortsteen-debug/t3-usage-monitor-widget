#!/bin/bash
# Tests install, update, damaged download, missing build and uninstall against a local server.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
temp="$(mktemp -d)"
server=""
trap '[[ -z "$server" ]] || kill "$server"; rm -rf "$temp"' EXIT
version=1.2.3
site="$temp/site/t3-v$version"
target="$temp/Test folder & more"
mkdir -p "$site" "$temp/T3 Code.app/Contents"
mkdir -p "$temp/T3 Code.app/Contents/Resources"
/usr/libexec/PlistBuddy -c "Add CFBundleShortVersionString string $version" "$temp/T3 Code.app/Contents/Info.plist" >/dev/null
export T3_APP="$temp/T3 Code.app"

# A stand-in for T3 Code, with one web file inside its archive and one next to it.
node - "$T3_APP/Contents/Resources" <<'JS'
const fs = require("node:fs");
const folder = process.argv[2];
const packed = Buffer.from("packed");
const tree = { assets: { files: { "packed.js": { size: packed.length, offset: "3" }, "loose.wasm": { size: 5, unpacked: true } } } };
const json = Buffer.from(JSON.stringify(
  ["client", "dist", "server", "apps"].reduce((files, name) => ({ [name]: { files } }), tree)).replace(/^/, '{"files":') + "}");
const padded = Math.ceil(json.length / 4) * 4;
const head = Buffer.alloc(16 + padded);
[4, padded + 8, padded + 4, json.length].forEach((value, i) => head.writeUInt32LE(value, i * 4));
json.copy(head, 16);
fs.writeFileSync(folder + "/app.asar", Buffer.concat([head, Buffer.from("xyz"), packed]));
const loose = folder + "/app.asar.unpacked/apps/server/dist/client/assets";
fs.mkdirSync(loose, { recursive: true });
fs.writeFileSync(loose + "/loose.wasm", "loose");
JS

# publish <name> [more]: with "more", the card needs a file that this T3 Code doesn't have.
publish() {
  rm -rf "$temp/web" "$site"/*
  mkdir -p "$temp/web/assets"
  echo "$1" >"$temp/web/index.html"
  echo "$1" >"$temp/web/assets/$1.js"
  printf packed >"$temp/web/assets/packed.js"
  printf loose >"$temp/web/assets/loose.wasm"
  [[ -z "${2:-}" ]] || echo other >"$temp/web/assets/other.js"
  rm -rf "$temp/card"
  mkdir -p "$temp/card/files/assets"
  (cd "$temp/web" && find . -type f | sed 's|^./||' | xargs shasum -a 256) >"$temp/card/files.txt"
  cp "$temp/web/index.html" "$temp/card/files/"
  cp "$temp/web/assets/$1.js" "$temp/card/files/assets/"
  tar -cJf "$site/card.tar.xz" -C "$temp/card" files.txt files
  (cd "$temp/web" && zip -qr "$site/frontend.zip" .)
  for name in card.tar.xz frontend.zip; do
    shasum -a 256 "$site/$name" | cut -d' ' -f1 >"$site/$name.sha256"
  done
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
check "takes files from T3 Code's archive" grep -qx packed "$target/frontend/assets/packed.js"
check "takes loose files from T3 Code" grep -qx loose "$target/frontend/assets/loose.wasm"
publish all more
check "downloads everything when T3 Code lacks a file" bash "$target/widget.sh" update "$target"
check "has every file" test "$(find "$target/frontend" -type f | wc -l | tr -d ' ')" = 5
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
echo 0000 >"$site/card.tar.xz.sha256"
check "refuses a damaged download" refuses bash "$target/widget.sh" update "$target"
check "keeps the working card" grep -qx two "$target/frontend/index.html"
rm "$site"/*
check "waits for a missing build" bash "$target/widget.sh" update "$target"
check "leaves no temporary files" test -z "$(find "$target" -name '.download*')"
echo mine >"$target/mine.txt"
check "uninstalls" bash "$target/widget.sh" uninstall "$target"
check "leaves other files alone" test "$(ls "$target")" = mine.txt
