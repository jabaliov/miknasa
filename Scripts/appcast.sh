#!/bin/bash
# Writes appcast.xml, the signed file that tells installed copies about a new version.
# appcast.sh <app> <zip> <address of the zip> <folder with en.html and ar.html> <output>
set -euo pipefail
app=$1 zip=$2 url=$3 news=$4 out=$5
root="$(cd "$(dirname "$0")/.." && pwd)"
key="${MIKNASA_UPDATE_KEY:-${MIKNASA_SIGNING_DIR:-$HOME/Library/Application Support/MiknasaSigning}/update-key}"
tool="$root/.build/artifacts/miknasa/Sparkle/bin/sign_update"
[[ -f "$key" ]] || { echo "No update key. See Scripts/setup-update-key.sh."; exit 1; }
info() { plutil -extract "$1" raw "$app/Contents/Info.plist"; }
version=$(info CFBundleShortVersionString)
for lang in en ar; do
  [[ "$(head -1 "$news/$lang.html")" == "<!-- $version -->" ]] ||
    { echo "$news/$lang.html is not about $version yet."; exit 1; }
done
signature=$("$tool" -f "$key" -p "$zip")
cat > "$out" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel>
<title>Miknasa</title>
<sparkle:bundleIdentifier>$(info CFBundleIdentifier)</sparkle:bundleIdentifier>
<item>
<title>$version</title>
<pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
<sparkle:version>$(info CFBundleVersion)</sparkle:version>
<sparkle:shortVersionString>$version</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>$(info LSMinimumSystemVersion).0</sparkle:minimumSystemVersion>
<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
<description xml:lang="en"><![CDATA[$(<"$news/en.html")]]></description>
<description xml:lang="ar"><![CDATA[$(<"$news/ar.html")]]></description>
<enclosure url="$url" length="$(stat -f %z "$zip")" type="application/octet-stream" sparkle:edSignature="$signature"/>
</item>
</channel>
</rss>
XML
"$tool" -f "$key" "$out"
# The installed copies trust only the key in their own Info.plist, so check against it.
"$tool" --verify -f "$key" "$out"
mine=$(MIKNASA_UPDATE_KEY="$key" bash "$root/Scripts/setup-update-key.sh" 2>/dev/null)
[[ "$mine" == "$(info SUPublicEDKey)" ]] ||
  { rm -f "$out"; echo "The update key does not match the app. Stopped."; exit 1; }
