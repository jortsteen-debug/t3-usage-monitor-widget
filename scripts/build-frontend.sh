#!/usr/bin/env bash
# Builds T3 Code's web frontend with the card: build-frontend.sh <T3 Code version> <output folder>
# Writes frontend.zip and frontend.zip.sha256. Needs git, Node.js and Vite+ (vp).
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
sha256sum "$out/frontend.zip" | sed 's/^\\//' | cut -d' ' -f1 >"$out/frontend.zip.sha256"
echo "Built T3 Code $version: $(du -h "$out/frontend.zip" | cut -f1)"
