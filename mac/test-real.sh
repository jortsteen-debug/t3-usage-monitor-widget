#!/bin/bash
# Installs the published card into the real T3 Code: test-real.sh <release download URL> <T3 Code version>
# For a throwaway Mac; started by hand through the Installers workflow.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
curl -fsSL -o "$temp/t3.zip" "https://github.com/pingdotgg/t3code/releases/download/v$2/T3-Code-$2-arm64.zip"
ditto -xk "$temp/t3.zip" "$temp/app"
rm "$temp/t3.zip"
export T3_APP="$(ls -d "$temp/app/"*.app)"
sed "s|@@DOWNLOADS@@|$1|" "$here/widget.sh" >"$temp/widget.sh"

free() { sync; df -k "$temp" | awk 'NR == 2 { print $4 }'; }
before="$(free)"
bash "$temp/widget.sh" install "$temp/widget" | tee "$temp/log"
sleep 5
echo "Disk space used: $(((before - $(free)) / 1000)) MB; files: $(find "$temp/widget/frontend" -type f | wc -l)"
if grep -q "Downloading everything" "$temp/log"; then echo "FAIL the files of T3 Code were not used"; exit 1; fi
curl -fsSL "$1/t3-v$2/card.tar.xz" | tar -xJf - -C "$temp" files.txt
(cd "$temp/widget/frontend" && shasum -a 256 -c "$temp/files.txt" >/dev/null)
echo "ok   every file matches"
codesign --verify --deep "$T3_APP" && echo "ok   T3 Code is unchanged"
