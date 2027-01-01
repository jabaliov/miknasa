#!/bin/bash
# Installs the latest Miknasa release in /Applications.
# Nothing is installed unless the checksum and the signing certificate both match.
set -euo pipefail

main() {
  local base="https://github.com/jabaliov/miknasa/releases/latest/download"
  local cert="47eb20240b799cb05483f1e277797fb619b94cbc"
  local app="/Applications/Miknasa.app"

  [[ "$(uname)" == Darwin ]] || { echo "Miknasa is a Mac app."; exit 1; }
  [[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]] || { echo "Miknasa needs a Mac with Apple silicon (M1 or later)."; exit 1; }
  local major; major=$(sw_vers -productVersion | cut -d. -f1)
  (( major >= 14 )) || { echo "Miknasa needs macOS 14 or later. This Mac has $(sw_vers -productVersion)."; exit 1; }

  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  echo "Downloading Miknasa..."
  curl -fsSL --proto '=https' "$base/Miknasa.zip" -o "$tmp/Miknasa.zip"
  curl -fsSL --proto '=https' "$base/Miknasa.zip.sha256" -o "$tmp/Miknasa.zip.sha256"

  echo "Checking the download..."
  (cd "$tmp" && shasum -a 256 -c Miknasa.zip.sha256 >/dev/null) || { echo "The checksum doesn't match. Nothing was installed."; exit 1; }
  ditto -x -k "$tmp/Miknasa.zip" "$tmp/app"
  codesign --verify --strict --deep -R="identifier \"io.github.jabaliov.Miknasa\" and certificate leaf = H\"$cert\"" "$tmp/app/Miknasa.app" \
    || { echo "The signature doesn't match. Nothing was installed."; exit 1; }

  if pgrep -xq "Miknasa"; then osascript -e 'tell application id "io.github.jabaliov.Miknasa" to quit' >/dev/null 2>&1 || true; for _ in $(seq 20); do pgrep -xq "Miknasa" || break; sleep 0.5; done; sleep 1; fi
  rm -rf "$app"
  ditto "$tmp/app/Miknasa.app" "$app"
  touch "$app"  # makes macOS refresh the icon
  echo "Installed. Opening Miknasa..."
  for _ in 1 2 3 4 5; do open "$app" 2>/dev/null && break; sleep 1; done  # macOS can refuse just after a quit
}
main
