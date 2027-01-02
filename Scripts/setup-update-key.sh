#!/bin/bash
# Creates the key that signs updates, beside the signing certificate and outside this repository.
# Run it once. Prints only the public half, which goes in Info.plist as SUPublicEDKey.
set -euo pipefail
dir="${MIKNASA_SIGNING_DIR:-$HOME/Library/Application Support/MiknasaSigning}"
key="${MIKNASA_UPDATE_KEY:-$dir/update-key}"
if [[ ! -f "$key" ]]; then
  umask 077
  mkdir -p "$(dirname "$key")"
  openssl rand -base64 32 > "$key"
fi
swift - "$key" <<'SWIFT'
import CryptoKit
import Foundation
let text = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
let seed = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines))!
print(try Curve25519.Signing.PrivateKey(rawRepresentation: seed).publicKey.rawRepresentation.base64EncodedString())
SWIFT
echo "Back up $key. Without this key, nobody who has the app can be offered another update." >&2
