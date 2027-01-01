#!/bin/bash
# Installs and updates the widget on a Mac. Used by the app and by the background updater.
#   widget.sh version | install <folder> [--auto-update] | update <folder> | uninstall <folder>
# Works with macOS's own bash 3.2; nothing else needs to be installed.
set -euo pipefail

DOWNLOADS="@@DOWNLOADS@@"
LABEL="dev.t3-usage-monitor-widget.update"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"

fail() { echo "$1" >&2; exit 1; }

find_app() {
  local app
  for app in "${T3_APP:-}" \
    {/Applications,"$HOME/Applications"}/"T3 Code (Nightly).app" \
    {/Applications,"$HOME/Applications"}/"T3 Code (Beta).app" \
    {/Applications,"$HOME/Applications"}/"T3 Code.app"; do
    if [[ -n "$app" && -f "$app/Contents/Info.plist" ]]; then
      echo "$app"
      return
    fi
  done
  return 1
}

find_version() {
  local app
  app="$(find_app)" || return 1
  /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist"
}

# download <url> <file>: checks the file against its published SHA-256.
download() {
  local expected actual
  expected="$(curl -fsSL --retry 2 --connect-timeout 20 "$1.sha256" | tr -d '[:space:]')" || fail "Downloaden is mislukt."
  curl -fsSL --retry 2 --connect-timeout 20 -o "$2" "$1" || fail "Downloaden is mislukt."
  actual="$(shasum -a 256 "$2" | cut -d' ' -f1)"
  [[ "$actual" == "$expected" ]] || fail "De download is beschadigd. Probeer het opnieuw."
}

# collect <T3 Code app> <card> <new>: adds the files that T3 Code already has to the downloaded ones.
# Fails when one is missing or different. Files that lie loose in T3 Code are listed for share().
collect() {
  /usr/bin/perl - "$@" <<'PERL'
use strict;
use warnings;
use Digest::SHA;
use File::Basename;
use File::Path;
use JSON::PP;

my ($app, $card, $new) = @ARGV;
my $client = "apps/server/dist/client";
my ($archive, $start, $files);

sub find {
  my ($node, $path) = @_;
  for my $part (split m{/}, $path) {
    $node = $node->{files}{$part} or return;
  }
  return $node;
}

for my $path (glob(qq("$app/Contents/Resources/*.asar"))) {
  open(my $in, "<:raw", $path) or next;
  read($in, my $head, 16) == 16 or next;
  my (undef, $size, undef, $length) = unpack("V4", $head);
  read($in, my $json, $length) == $length or next;
  my $root = eval { JSON::PP->new->utf8->max_depth(1000)->decode($json) } or next;
  $files = find($root, $client) or next;
  ($archive, $start) = ($path, 8 + $size);
  last;
}
$archive or die "T3 Code's web files were not found\n";

open(my $asar, "<:raw", $archive) or die "$archive: $!\n";
open(my $list, "<", "$card/files.txt") or die "files.txt: $!\n";
open(my $shared, ">", "$card/shared") or die "shared: $!\n";
while (my $line = <$list>) {
  chomp $line;
  my ($hash, $name) = $line =~ /^([0-9a-f]{64})  (.+)$/ or die "bad list\n";
  die "bad path\n" if $name =~ m{^/|\.\.};
  next if -f "$new/$name";
  my $entry = find($files, $name) or die "missing: $name\n";
  File::Path::make_path(dirname("$new/$name"));
  if ($entry->{unpacked}) {
    my $loose = "$archive.unpacked/$client/$name";
    my $sha = eval { Digest::SHA->new(256)->addfile($loose, "b")->hexdigest } || "";
    $sha eq $hash or die "different: $name\n";
    print $shared "$loose\0$new/$name\0";
    next;
  }
  seek($asar, $start + $entry->{offset}, 0);
  read($asar, my $content, $entry->{size});
  Digest::SHA::sha256_hex($content) eq $hash or die "different: $name\n";
  open(my $out, ">:raw", "$new/$name") or die "$name: $!\n";
  print $out $content;
  close($out) or die "$name: $!\n";
}
close($shared) or die "shared: $!\n";
PERL
}

# replace <new> <frontend>: assets first, index.html last. T3 Code reloads its window when that changes.
replace() {
  local name
  (cd "$1" && find . -type f | LC_ALL=C sort) >"$TEMP/wanted"
  (cd "$1" && find . -type d) | while IFS= read -r name; do mkdir -p "$2/$name"; done
  grep -vx './index.html' "$TEMP/wanted" | while IFS= read -r name; do mv -f "$1/$name" "$2/$name"; done
  touch "$1/index.html"
  mv -f "$1/index.html" "$2/index.html"
  (cd "$2" && find . -type f | LC_ALL=C sort) | LC_ALL=C comm -13 "$TEMP/wanted" - |
    while IFS= read -r name; do rm -f "$2/$name"; done
}

# Returns 0 when the card is up to date or updated, 3 when there is no build for this version yet.
update() {
  local dir="$1" app version url expected status source target
  version="$(find_version)" || fail "T3 Code staat niet in de map Apps."
  app="$(find_app)"
  url="$DOWNLOADS/t3-v$version"
  TEMP="$(mktemp -d "$dir/.download.XXXXXX")"
  trap 'rm -rf "$TEMP"' EXIT

  status="$(curl -sSL --retry 2 --connect-timeout 20 -o "$TEMP/sha" -w '%{http_code}' "$url/card.tar.xz.sha256")" ||
    fail "Geen verbinding met GitHub. Controleer je internet."
  [[ "$status" == 404 ]] && return 3
  [[ "$status" == 200 ]] || fail "GitHub gaf een fout ($status). Probeer het later opnieuw."
  expected="$(tr -d '[:space:]' <"$TEMP/sha")"
  if [[ "$(cat "$dir/installed.txt" 2>/dev/null)" == "$version $expected" && -f "$dir/frontend/index.html" ]]; then
    return 0
  fi

  echo "Kaart voor T3 Code $version downloaden..."
  download "$url/card.tar.xz" "$TEMP/card.tar.xz"
  mkdir "$TEMP/card"
  tar -xJf "$TEMP/card.tar.xz" -C "$TEMP/card"
  if ! collect "$app" "$TEMP/card" "$TEMP/card/files" 2>"$TEMP/reason"; then
    echo "Alles downloaden: $(cat "$TEMP/reason")"
    rm -rf "$TEMP/card"
    mkdir -p "$TEMP/card"
    : >"$TEMP/card/shared"
    download "$url/frontend.zip" "$TEMP/frontend.zip"
    ditto -xk "$TEMP/frontend.zip" "$TEMP/card/files"
  fi

  echo "Kaart installeren..."
  [[ -f "$TEMP/card/files/index.html" ]] || fail "De download is onvolledig."
  ditto --hfsCompression "$TEMP/card/files" "$TEMP/new"
  # Clones share their disk space with T3 Code; on another disk cp makes normal copies.
  while IFS= read -r -d '' source && IFS= read -r -d '' target; do
    target="$TEMP/new/${target#"$TEMP/card/files/"}"
    mkdir -p "$(dirname "$target")"
    cp -c "$source" "$target" 2>/dev/null || cp "$source" "$target"
  done <"$TEMP/card/shared"
  replace "$TEMP/new" "$dir/frontend"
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
