#!/bin/sh
# Puts the fonts of the Emet book into fonts/.
# The six fonts of the manual come from scripts/manual/fetch-fonts.sh, which
# checks their SHA-256. Source Sans 3 Regular, which only this book uses for
# the text of its columns, is fetched from the same tagged release and checked
# here in the same way. All fonts are under the SIL Open Font License 1.1.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
mkdir -p "$HERE/fonts"
cp "$ROOT/manual/fonts/"* "$HERE/fonts/"
name=SourceSans3-Regular.otf
sha=08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6
url=https://raw.githubusercontent.com/adobe-fonts/source-sans/3.052R/OTF/$name
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}
if [ ! -e "$HERE/fonts/$name" ]; then
  sh "$ROOT/scripts/ci/fetch-url.sh" "$HERE/fonts/$name" "$sha" "$url"
fi
if [ "$(sha256 "$HERE/fonts/$name")" != "$sha" ]; then
  echo "prepare-fonts: the SHA-256 of fonts/$name does not match; removed it" >&2
  rm -f "$HERE/fonts/$name"
  exit 1
fi
# the output intent, which every sample book takes from samples/icc
mkdir -p "$HERE/icc"
cp "$ROOT/samples/icc/"* "$HERE/icc/"
for project in cover/jacket cover/case; do
  mkdir -p "$HERE/$project/fonts"
  cp "$HERE/fonts/"* "$HERE/$project/fonts/"
  mkdir -p "$HERE/$project/icc"
  cp "$HERE/icc/"* "$HERE/$project/icc/"
done
