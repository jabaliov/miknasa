#!/bin/bash
# Opens a copy of the app that sees only made-up files, with its own engines.
# Pass "build" to prepare it without opening it.
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/package.sh debug
base=../../work/MiknasaQA
home="$base/SampleHome"
mkdir -p "$base"
ditto .build/debug-Miknasa/Miknasa.app "$base/MiknasaQA.app"
plutil -replace CFBundleIdentifier -string io.github.jabaliov.Miknasa.qa04 "$base/MiknasaQA.app/Contents/Info.plist"
codesign --force --sign - "$base/MiknasaQA.app"

# Real data, about 400 MB in all. Cloned files would be listed as 0 bytes, because Mole
# counts only the space that would really be freed.
data() {
  mkdir -p "$(dirname "$home/$1")"
  [[ -f "$home/$1" ]] || dd if=/dev/urandom of="$home/$1" bs=1m count="$2" 2>/dev/null
}
old() {
  data "$1" "$2"
  touch -t 202601010000 "$home/$1"
}
data "Library/Caches/com.example.Music/stream.data" 96
data "Library/Caches/com.example.Studio/render.data" 52
data "Library/Caches/Firefox/Profiles/sample/cache2/entries.data" 41
data "Library/Developer/Xcode/DerivedData/Sample-abcdef/build.data" 74
data ".npm/_cacache/content-v2/package.data" 33
old "Library/Logs/Build.log" 12
old "Library/Logs/سجل تجريبي.log" 7
old "Downloads/Example.dmg" 28
old "Downloads/تطبيق قديم.pkg" 19
old "Downloads/Photos.zip" 6
old "Documents/تقرير.pdf" 3
old "Movies/Trip.mov" 24
for copy in "Downloads/Photos copy.zip" "Downloads/نسخة الصور.zip"; do
  [[ -f "$home/$copy" ]] || cp "$home/Downloads/Photos.zip" "$home/$copy"
done
mkdir -p "$home/Downloads/Empty folder"
if [[ "${1:-}" != build ]]; then open "$base/MiknasaQA.app"; fi
