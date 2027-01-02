#!/bin/bash
# Prepares a full update to try on made-up files: an old copy, a newer one, and a feed on this
# Mac with a key of its own. Both are signed like a release. Opens nothing.
# try-update.sh [good|altered|foreign]
set -euo pipefail
cd "$(dirname "$0")/.."
kind=${1:-good}
base=../../work/MiknasaQA/Update
dist="$base/feed"
id=io.github.jabaliov.Miknasa.qa05
mkdir -p "$dist" "$base/new" "$base/keys" "$base/SampleHome"
public() { MIKNASA_UPDATE_KEY="$base/keys/$1" bash Scripts/setup-update-key.sh 2>/dev/null; }
mine=$(public mine)
bash Scripts/package.sh debug >/dev/null 2>&1
make() {
  rm -rf "${1:?}"
  ditto .build/debug-Miknasa/Miknasa.app "$1"
  local info="$1/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string "$id" "$info"
  plutil -replace CFBundleShortVersionString -string "$2" "$info"
  plutil -replace CFBundleVersion -string "$3" "$info"
  plutil -replace SUPublicEDKey -string "$mine" "$info"
  plutil -insert SUFeedURL -string "http://127.0.0.1:8765/appcast.xml" "$info"
  plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$info"
  MIKNASA_ONLY_SIGN="$1" bash Scripts/package.sh debug >/dev/null 2>&1
}
make "$base/MiknasaOld.app" 0.0.1 1
make "$base/new/MiknasaOld.app" 0.0.2 2
ditto -c -k --norsrc --noextattr --keepParent "$base/new/MiknasaOld.app" "$dist/Miknasa.zip"
mkdir -p "$base/news"
for lang in en ar; do sed '1s/.*/<!-- 0.0.2 -->/' "docs/news/$lang.html" > "$base/news/$lang.html"; done
MIKNASA_UPDATE_KEY="$base/keys/mine" bash Scripts/appcast.sh "$base/new/MiknasaOld.app" \
  "$dist/Miknasa.zip" http://127.0.0.1:8765/Miknasa.zip "$base/news" "$dist/appcast.xml"
sign() { .build/artifacts/miknasa/Sparkle/bin/sign_update -f "$base/keys/$1" "${@:2}"; }
case "$kind" in
  # The download changed on its way.
  altered) printf x | dd of="$dist/Miknasa.zip" bs=1 seek=900000 conv=notrunc 2>/dev/null ;;
  # Someone else signed the feed.
  foreign) public other >/dev/null; sign other "$dist/appcast.xml" ;;
esac
echo "$base/MiknasaOld.app"
