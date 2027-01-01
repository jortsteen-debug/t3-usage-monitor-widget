#!/usr/bin/env bash
# Builds T3 Code's web frontend with the card: build-frontend.sh <T3 Code version> <output folder>
# Writes two archives, each with a .sha256 file. Needs git, Node.js and Vite+ (vp).
#   card.tar.xz   only the files that differ from T3 Code's own build, and a list of all files
#   frontend.zip  everything, for when the widget can't use the files of the local T3 Code
set -euo pipefail

version="$1"
mkdir -p "$2"
out="$(cd "$2" && pwd)"
root="$(cd "$(dirname "$0")/.." && pwd)"
src="$root/.build/src"

rm -rf "$src"
mkdir -p "$src"
cd "$src"
git init -q
git config core.longpaths true
git config core.autocrlf false
git fetch -q --depth 1 --no-tags https://github.com/pingdotgg/t3code.git "refs/tags/v$version"
git checkout -q --detach FETCH_HEAD

(cd "$root/card" && node apply-card.mjs "$src")

vp install --frozen-lockfile --filter '@t3tools/web...' --filter . --filter './oxlint-plugin-t3code...'

# Types only: T3 Code's style rules change often and say nothing about whether the card works.
sidebar=apps/web/src/components/sidebar
vp exec effect-tsgo vp check --no-fmt --no-lint \
  "$sidebar/SidebarUsageCard.tsx" "$sidebar/SidebarUsageCardGlass.tsx" "$sidebar/SidebarChrome.tsx"

(cd apps/web && APP_VERSION="$version" T3CODE_WEB_SOURCEMAP=0 vp build)
dist="$src/apps/web/dist"
test -f "$dist/index.html"
grep -qrl --include='*.css' 'usage-glass-pane' "$dist/assets"

# Starts the production build in a real browser, so a build that can't open is never published.
if [[ "${BOOT_CHECK:-0}" == 1 ]]; then
  node apps/web/node_modules/playwright/cli.js install --with-deps --only-shell chromium
  node apps/web/scripts/verify-built-boot.ts
fi

rm -f "$out/frontend.zip"
cd "$dist"
if command -v zip >/dev/null; then
  zip -q -9 -r "$out/frontend.zip" .
else
  "$SYSTEMROOT/System32/tar.exe" -a -cf "$(cygpath -w "$out/frontend.zip")" ./*
fi

# T3 Code ships the same web files on every platform, so its smallest download to unpack is enough.
official="$root/.build/official"
card="$root/.build/card"
rm -rf "$official" "$card"
mkdir -p "$official" "$card/files"
if ! curl -fsSL --retry 3 "https://github.com/pingdotgg/t3code/releases/download/v$version/t3-$version-linux-x64.tar.gz" |
  tar -xz -C "$official" --strip-components=2 t3-linux-x64/client; then
  echo "::warning::T3 Code's own build was not found, so the card download holds every file."
fi
(cd "$root/scripts" && node pack-card.mjs "$dist" "$official" "$card")
XZ_OPT=-9 tar -cJf "$out/card.tar.xz" -C "$card" files.txt files

for name in card.tar.xz frontend.zip; do
  sha256sum "$out/$name" | sed 's/^\\//' | cut -d' ' -f1 >"$out/$name.sha256"
done
echo "Built T3 Code $version: card $(du -h "$out/card.tar.xz" | cut -f1), everything $(du -h "$out/frontend.zip" | cut -f1)"
