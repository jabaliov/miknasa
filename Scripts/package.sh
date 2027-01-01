#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config=${1:-release}
swift build -c "$config"
bin=$(swift build -c "$config" --show-bin-path)
app=".build/$config-Miknasa/Miknasa.app"
folder="$app/Contents"
icons=".build/Miknasa.iconset"
mkdir -p "$folder/MacOS" "$folder/Resources" "$icons"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" Site/icon.png --out "$icons/icon_${s}x${s}.png" >/dev/null
  sips -z "$((2*s))" "$((2*s))" Site/icon.png --out "$icons/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$folder/Resources/AppIcon.icns"
# SwiftPM records the oldest supported system as the SDK, and macOS then draws the app in its
# old compatibility look. Record the SDK that was really used.
xcrun vtool -set-build-version macos 14.0 "$(xcrun --show-sdk-version)" -replace \
  -output "$folder/MacOS/Miknasa" "$bin/Miknasa" 2>/dev/null
chmod +x "$folder/MacOS/Miknasa"
cp Scripts/Info.plist "$folder/"
# The Homebrew license asks for its notice beside the data.
cp Scripts/casks.json THIRD_PARTY.md "$folder/Resources/"
for lang in ar en; do
  mkdir -p "$folder/Resources/$lang.lproj"
  cp Scripts/"$lang".strings "$folder/Resources/$lang.lproj/InfoPlist.strings"
done
if [[ "$config" == release ]]; then
  strip -S -x "$folder/MacOS/Miknasa" 2>/dev/null
  if grep -rqaF "$HOME/" "$app"; then echo "The app contains your home folder path. Stopped."; exit 1; fi
fi
keys="${MIKNASA_SIGNING_DIR:-$HOME/Library/Application Support/MiknasaSigning}"
if [[ "$config" == release && -f "$keys/signing.keychain-db" ]]; then
  # The same certificate on every release lets macOS keep the folder permissions.
  chain="$keys/signing.keychain-db"
  security unlock-keychain -p "$(<"$keys/password")" "$chain"
  id=$(security find-certificate -c "Miknasa Signing" -Z "$chain" | awk '/SHA-1/{print $NF}')
  # codesign looks only in the search list, so the keychain joins it for a moment.
  before=()
  while IFS= read -r line; do before+=("$line"); done < <(
    security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/')
  trap 'security list-keychains -d user -s "${before[@]}"' EXIT
  security list-keychains -d user -s "${before[@]}" "$chain"
  codesign --force --options runtime --entitlements Scripts/Miknasa.entitlements \
    --timestamp=none --keychain "$chain" -s "$id" "$app"
else
  codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
echo "$app"
