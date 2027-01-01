#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
archive=${1:?Provide the Sparkle 2.11.2 SPM archive}
echo "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68  $archive" | shasum -a 256 -c -
mkdir -p .build/UpdateKit
ditto -x -k "$archive" .build/UpdateKit
swiftc -swift-version 6 -parse-as-library -F .build/UpdateKit/Sparkle.xcframework/macos-arm64_x86_64 -framework Sparkle Sources/Miknasa/*.swift -o .build/UpdateKit/link-test
