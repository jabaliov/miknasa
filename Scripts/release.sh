#!/bin/bash
# Builds .build/dist/Miknasa.zip and its checksum, signed with the release certificate.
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
cd "$out"
shasum -a 256 Miknasa.zip | tee Miknasa.zip.sha256
