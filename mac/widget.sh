#!/bin/bash
# Installs and updates the widget on a Mac. Used by the app and by the background updater.
#   widget.sh version | install <folder> [--auto-update] | update <folder> | uninstall <folder>
# Works with macOS's own bash 3.2; nothing else needs to be installed.
set -euo pipefail

DOWNLOADS="@@DOWNLOADS@@"
LABEL="dev.t3-usage-monitor-widget.update"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"

fail() { echo "$1" >&2; exit 1; }

find_version() {
  local app
  for app in "${T3_APP:-}" \
    {/Applications,"$HOME/Applications"}/"T3 Code (Nightly).app" \
    {/Applications,"$HOME/Applications"}/"T3 Code (Beta).app" \
    {/Applications,"$HOME/Applications"}/"T3 Code.app"; do
    if [[ -n "$app" && -f "$app/Contents/Info.plist" ]]; then
      /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist"
      return
    fi
  done
  return 1
}

# Returns 0 when the card is up to date or updated, 3 when there is no build for this version yet.
update() {
  local dir="$1" version url expected status actual name
  version="$(find_version)" || fail "T3 Code staat niet in de map Apps."
  url="$DOWNLOADS/t3-v$version/frontend.zip"
  TEMP="$(mktemp -d "$dir/.download.XXXXXX")"
  trap 'rm -rf "$TEMP"' EXIT

  status="$(curl -sSL --retry 2 --connect-timeout 20 -o "$TEMP/sha" -w '%{http_code}' "$url.sha256")" ||
    fail "Geen verbinding met GitHub. Controleer je internet."
  [[ "$status" == 404 ]] && return 3
  [[ "$status" == 200 ]] || fail "GitHub gaf een fout ($status). Probeer het later opnieuw."
  expected="$(tr -d '[:space:]' <"$TEMP/sha")"
  if [[ "$(cat "$dir/installed.txt" 2>/dev/null)" == "$version $expected" && -f "$dir/frontend/index.html" ]]; then
    return 0
  fi

  echo "Kaart voor T3 Code $version downloaden..."
  curl -fsSL --retry 2 --connect-timeout 20 -o "$TEMP/frontend.zip" "$url" || fail "Downloaden is mislukt."
  actual="$(shasum -a 256 "$TEMP/frontend.zip" | cut -d' ' -f1)"
  [[ "$actual" == "$expected" ]] || fail "De download is beschadigd. Probeer het opnieuw."

  echo "Kaart installeren..."
  ditto -xk "$TEMP/frontend.zip" "$TEMP/new"
  [[ -f "$TEMP/new/index.html" ]] || fail "De download is onvolledig."
  # Assets first, index.html last: T3 Code reloads its window when index.html changes.
  mkdir -p "$dir/frontend"
  rsync -a --exclude /index.html "$TEMP/new/" "$dir/frontend/"
  cp "$TEMP/new/index.html" "$dir/frontend/index.html"
  rsync -a --delete "$TEMP/new/" "$dir/frontend/"
  echo "$version $expected" >"$dir/installed.txt"
}

# In its own process: bash ignores "set -e" inside a function whose result is being checked.
run_update() {
  result=0
  /bin/bash "$0" fetch "$1" || result=$?
}

xml() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' <<<"$1"; }

stop_agent() {
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$AGENT"
}

start_agent() {
  stop_agent
  mkdir -p "$(dirname "$AGENT")"
  cat >"$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array>
    <string>/bin/bash</string><string>$(xml "$1/widget.sh")</string><string>update</string><string>$(xml "$1")</string>
  </array>
  <key>StartInterval</key><integer>900</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardErrorPath</key><string>$(xml "$1/update.log")</string>
</dict></plist>
PLIST
  launchctl bootstrap "gui/$(id -u)" "$AGENT" || fail "Automatisch bijwerken kon niet worden aangezet."
}

command="${1:-}"
dir="${2:-}"
case "$command" in
  version) find_version || fail "T3 Code staat niet in de map Apps." ;;
  install)
    [[ -n "$dir" ]] || fail "Geen map gekozen."
    mkdir -p "$dir"
    run_update "$dir"
    [[ $result != 3 ]] || fail "Voor jouw versie van T3 Code is de kaart nog niet klaar. Probeer het over een uur opnieuw."
    [[ $result == 0 ]] || exit 1
    [[ "$0" -ef "$dir/widget.sh" ]] || cp "$0" "$dir/widget.sh"
    if [[ "${3:-}" == --auto-update ]]; then start_agent "$dir"; else stop_agent; fi
    ;;
  update)
    # A version without a build yet keeps the current card and is tried again later.
    : >"$dir/update.log"
    run_update "$dir" >/dev/null
    [[ $result == 0 || $result == 3 ]] || exit 1
    ;;
  fetch) update "$dir" ;;
  uninstall)
    stop_agent
    # Only what this script put there, in case the folder holds anything else.
    rm -rf "${dir:?}/frontend" "$dir/installed.txt" "$dir/update.log" "$dir/widget.sh"
    rmdir "$dir" 2>/dev/null || true
    ;;
  *) fail "Gebruik: widget.sh version | install <map> [--auto-update] | update <map> | uninstall <map>" ;;
esac
