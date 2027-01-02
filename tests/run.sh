#!/usr/bin/env bash
# Tests the card in the checkout that scripts/build-frontend.sh left in .build/src: run.sh [browser channel]
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
sidebar=src/components/sidebar
cd "$root/.build/src/apps/web"
cp "$root"/card/SidebarUsageCard* "$sidebar/"
cp "$root/tests/card.browser.test.tsx" "$sidebar/SidebarUsageCard.browser.test.tsx"
git checkout -q vite.config.ts
sed -i "s/provider: playwright(),/provider: playwright({ launchOptions: { channel: \"${1:-msedge}\" } }),/" vite.config.ts
vp test run --project browser "$sidebar/SidebarUsageCard.browser.test.tsx"
