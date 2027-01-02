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

# Apps that do nothing, with files of their own. The numbers are megabytes, days since
# it was opened (- for no record) and the version.
app() {
  local folder="$home/Applications/$1.app/Contents"
  if [[ ! -d "$folder" ]]; then
    mkdir -p "$folder/MacOS"
    printf '#!/bin/sh\n' > "$folder/MacOS/app"
    chmod +x "$folder/MacOS/app"
    plutil -create xml1 "$folder/Info.plist"
    plutil -insert CFBundleIdentifier -string "$2" "$folder/Info.plist"
    plutil -insert CFBundleName -string "${1##*/}" "$folder/Info.plist"
    plutil -insert CFBundleExecutable -string app "$folder/Info.plist"
    plutil -insert CFBundlePackageType -string APPL "$folder/Info.plist"
  fi
  plutil -replace CFBundleShortVersionString -string "${5:-1.0}" "$folder/Info.plist"
  data "Applications/$1.app/Contents/Resources/app.data" "$3"
  [[ "$4" != - ]] || return 0
  local when
  when=$(printf '%08x' "$(($(date +%s) - $4 * 86400))")
  xattr -wx 'com.apple.lastuseddate#PS' \
    "${when:6:2}${when:4:2}${when:2:2}${when:0:2}000000000000000000000000" "$home/Applications/$1.app"
}
app "Example Studio" com.example.studio 64 760
app "Sample Games" com.example.games 48 430
app "Demo Meetings" com.example.meetings 31 2
app "Example VPN" com.example.vpn 12 40
app "Sample Notes" com.example.notes 9 1
# The same app twice: once where one copy is in use, and once where nobody can tell.
app "Sample Browser" com.example.browser 20 1 5.2
app "More Apps/Sample Browser" com.example.browser 20 - 5.2
app "Sample Editor" com.example.editor 7 - 1.149.0
app "More Apps/Sample Editor" com.example.editor 6 - 1.99.3
data "Library/Caches/com.example.browser/pages.data" 3
# Made-up apps with Apple's names, an iPad app, and some that are not offered.
app "Sample Xcode" com.apple.dt.Xcode 17 3
app "Sample iMovie" com.apple.iMovieApp 15 90
app "Sample Safari" com.apple.Safari 2 -
data "Library/Application Support/com.apple.iMovieApp/movie.data" 4
data "Library/Caches/com.apple.iMovieApp/preview.data" 3
if [[ ! -d "$home/Applications/Sample Drawing.app" ]]; then
  app "Plain" com.example.drawing 11 -
  mkdir -p "$home/Applications/Sample Drawing.app/Wrapper/Drawing.app"
  mv "$home/Applications/Plain.app/Contents/"* "$home/Applications/Sample Drawing.app/Wrapper/Drawing.app/"
  rm -r "$home/Applications/Plain.app"
  ln -s Wrapper/Drawing.app "$home/Applications/Sample Drawing.app/WrappedBundle"
fi
[[ -L "$home/Applications/Sample Shortcut.app" ]] ||
  ln -s "More Apps/Sample Editor.app" "$home/Applications/Sample Shortcut.app"
mkdir -p "$home/Applications/Example VPN.app/Contents/Library/SystemExtensions/vpn.systemextension"
data "Library/Caches/com.example.studio/preview.data" 18
data "Library/Application Support/com.example.studio/project.data" 26
data "Library/Application Support/Example Studio/shared.data" 2
mkdir -p "$home/Library/Preferences"
[[ -f "$home/Library/Preferences/com.example.studio.plist" ]] ||
  plutil -create xml1 "$home/Library/Preferences/com.example.studio.plist"
# Files of made-up apps that are not here. "All" and "Shared" stand for the places all users share.
mkdir -p "$home/Library/LaunchAgents" "$home/All/LaunchDaemons" "$home/All/PrivilegedHelperTools"
start() {
  plutil -create xml1 "$1"
  plutil -insert Label -string "$2" "$1"
  plutil -insert Program -string "$3" "$1"
}
start "$home/Library/LaunchAgents/com.oldpaint.updater.plist" com.oldpaint.updater /Nowhere/OldPaint
start "$home/All/LaunchDaemons/com.oldpaint.service.plist" com.oldpaint.service /Nowhere/service
data "All/Application Support/OldPaint/engine.data" 31
data "Library/Caches/com.oldpaint.studio/preview.data" 12
data "Library/Application Support/OldPaint/signature.data" 3
data "Shared/OldPaint Extras/extra.data" 2
data "Library/Caches/com.lostgame.play/levels.data" 9
data "Applications/Empty Suite 20/Readme.data" 4
start "$home/All/LaunchDaemons/com.oldshield.vpn.plist" com.oldshield.vpn /Nowhere/vpn
if [[ "${1:-}" != build ]]; then open "$base/MiknasaQA.app"; fi
