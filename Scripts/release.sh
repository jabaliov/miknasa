#!/bin/bash
# Builds .build/dist/Miknasa.zip, its checksum and appcast.xml, signed with the release keys.
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/package.sh release
out=.build/dist
app=.build/release-Miknasa/Miknasa.app
mkdir -p "$out"
signer=$(codesign -dvv "$app" 2>&1)
[[ "$signer" == *"Authority=Miknasa Signing"* ]] ||
  { echo "Not signed with the release certificate. See Scripts/setup-signing.sh."; exit 1; }
ditto -c -k --norsrc --noextattr --keepParent "$app" "$out/Miknasa.zip"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
bash Scripts/appcast.sh "$app" "$out/Miknasa.zip" \
  "https://github.com/jabaliov/miknasa/releases/download/v$version/Miknasa.zip" \
  docs/news "$out/appcast.xml"
cd "$out"
shasum -a 256 Miknasa.zip | tee Miknasa.zip.sha256
