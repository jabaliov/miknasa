#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config=${1:-release}
if [[ -n "${MIKNASA_ONLY_SIGN:-}" ]]; then
  # Signs a copy that Scripts/try-update.sh has changed.
  app="$MIKNASA_ONLY_SIGN"
  kit="$app/Contents/Frameworks/Sparkle.framework"
else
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
  install_name_tool -add_rpath @executable_path/../Frameworks "$folder/MacOS/Miknasa" 2>/dev/null
  cp Scripts/Info.plist "$folder/"
  # Copies for testing never look for updates.
  if [[ "$config" != release ]]; then plutil -remove SUFeedURL "$folder/Info.plist"; fi
  # Sparkle installs updates of the app. Its XPC services are only for sandboxed apps.
  kit="$folder/Frameworks/Sparkle.framework"
  mkdir -p "$folder/Frameworks"
  rm -rf "$kit"
  ditto "$bin/Sparkle.framework" "$kit"
  for part in XPCServices Headers PrivateHeaders Modules; do
    rm -rf "${kit:?}/$part" "$kit/Versions/B/$part"
  done
  # The Homebrew license asks for its notice beside the data.
  cp Scripts/casks.json THIRD_PARTY.md "$folder/Resources/"
  cp .build/artifacts/miknasa/Sparkle/LICENSE "$folder/Resources/Sparkle-LICENSE.txt"
  for lang in ar en; do
    mkdir -p "$folder/Resources/$lang.lproj"
    cp Scripts/"$lang".strings "$folder/Resources/$lang.lproj/InfoPlist.strings"
  done
  if [[ "$config" == release ]]; then
    strip -S -x "$folder/MacOS/Miknasa" 2>/dev/null
    if grep -rqaF "$HOME/" "$app"; then echo "The app contains your home folder path. Stopped."; exit 1; fi
  fi
fi
parts=("$kit/Versions/B/Autoupdate" "$kit/Versions/B/Updater.app" "$kit")
keys="${MIKNASA_SIGNING_DIR:-$HOME/Library/Application Support/MiknasaSigning}"
if [[ ( "$config" == release || -n "${MIKNASA_ONLY_SIGN:-}" ) && -f "$keys/signing.keychain-db" ]]; then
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
  sign=(codesign --force --options runtime --timestamp=none --keychain "$chain" -s "$id")
  "${sign[@]}" "${parts[@]}"
  "${sign[@]}" --entitlements Scripts/Miknasa.entitlements "$app"
else
  codesign --force --sign - "${parts[@]}" "$app"
fi
codesign --verify --strict --deep "$app"
echo "$app"
