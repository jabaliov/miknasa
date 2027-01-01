#!/bin/bash
# Pictures for the README and the site, from real scans of the sample files.
set -eu
cd "$(dirname "$0")/.."
bash Scripts/qa.sh build
app=../../work/MiknasaQA/MiknasaQA.app/Contents/MacOS/Miknasa
dir=$(mktemp -d "$PWD/.build/capture.XXXXXX")
# One at a time: two scans at once would write the same Mole list.
for lang in en ar; do
  take() {
    local name=$1
    shift
    env "$@" MIKNASA_CAPTURE="$dir/$lang-$name.png" "$app" \
      -language "$lang" -NSRequiresAquaSystemAppearance YES
    sips -Z "$size" "$dir/$lang-$name.png" --out "Site/$lang-$name.png" >/dev/null
  }
  size=1560
  take results MIKNASA_SCAN=1
  take app MIKNASA_PAGE=5 MIKNASA_STATE=app
  take find MIKNASA_PAGE=1
  take copies MIKNASA_PAGE=1 MIKNASA_STATE=copies
  take storage MIKNASA_PAGE=2 MIKNASA_STATE=disk
  size=900
  take access MIKNASA_STATE=introduction
  take help MIKNASA_STATE=help
done
