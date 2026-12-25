#!/bin/sh
# Puts the fonts of the book and of its covers into fonts/.
# The six fonts of the manual come from scripts/manual/fetch-fonts.sh, which
# checks their SHA-256. Shippori Mincho ExtraBold, which only the title of
# this book uses, is fetched from a pinned commit of google/fonts and checked
# here in the same way. All fonts are under the SIL Open Font License 1.1.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
mkdir -p "$HERE/fonts"
cp "$ROOT/manual/fonts/"* "$HERE/fonts/"
SHIPPORI=https://raw.githubusercontent.com/google/fonts/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/shipporimincho
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}
# fetch NAME SHA-256 URL
fetch() {
  if [ ! -e "$HERE/fonts/$1" ]; then
    sh "$ROOT/scripts/ci/fetch-url.sh" "$HERE/fonts/$1" "$2" "$3"
  fi
  if [ "$(sha256 "$HERE/fonts/$1")" != "$2" ]; then
    echo "prepare-fonts: the SHA-256 of fonts/$1 does not match; removed it" >&2
    rm -f "$HERE/fonts/$1"
    exit 1
  fi
}
fetch ShipporiMincho-ExtraBold.ttf bdb787644b4b347e9a7efdd576f0d16ee4528cc9b5c86d23e06fa1a14ae0444c "$SHIPPORI/ShipporiMincho-ExtraBold.ttf"
fetch LICENSE-ShipporiMincho.txt 41fba056279be5f45ff9a99e44b7b53897b42732f5806d8e666e0ab49ac6bd38 "$SHIPPORI/OFL.txt"
# the output intent, which every sample book takes from samples/icc
mkdir -p "$HERE/icc"
cp "$ROOT/samples/icc/"* "$HERE/icc/"
for project in cover/jacket cover/case; do
  mkdir -p "$HERE/$project/fonts"
  cp "$HERE/fonts/"* "$HERE/$project/fonts/"
  mkdir -p "$HERE/$project/icc"
  cp "$HERE/icc/"* "$HERE/$project/icc/"
done
