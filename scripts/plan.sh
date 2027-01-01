#!/usr/bin/env bash
# Prints the T3 Code versions that still need a build, as a JSON array.
# Needs GH_TOKEN and GH_REPO. An open issue for a version stops retries until it is closed.
set -euo pipefail

card="$1"
oldest=0.1.18 # Older versions lack the contracts exports that the card imports.
tags="$(git ls-remote --tags --refs https://github.com/pingdotgg/t3code.git | sed 's#.*refs/tags/v##')"
stable="$(grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' <<<"$tags" | sort -V | tail -2)"
nightly="$(grep -E '^[0-9.]+-nightly\.[0-9]+\.[0-9]+$' <<<"$tags" | sort -V | tail -3)"
failed="$(gh issue list --state open --label build-failed --limit 100 --json title --jq '.[].title')"

for version in $stable $nightly; do
  [[ "$(printf "%s\n" "$oldest" "$version" | sort -V | head -1)" == "$oldest" ]] || continue
  built="$(gh release view "t3-v$version" --json body --jq .body 2>/dev/null || true)"
  [[ "$built" == *"card:$card"* ]] && continue
  grep -qxF "T3 Code $version ($card)" <<<"$failed" && continue
  # A tag comes before its downloads, and the build compares itself with those.
  assets="$(gh release view "v$version" -R pingdotgg/t3code --json assets --jq '.assets | length' 2>/dev/null || true)"
  [[ "${assets:-0}" -gt 0 ]] || continue
  echo "$version"
done | node -e 'console.log(JSON.stringify(require("fs").readFileSync(0, "utf8").split("\n").filter(Boolean)))'
