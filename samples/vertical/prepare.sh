#!/bin/sh
# Prepares the three vertical sample books: the fonts of the manual, fetched
# and checked against their SHA-256 by scripts/manual/fetch-fonts.sh, and the
# CC0 plate of the magazine, copied from samples/monet-catalog.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
for book in magazine play audio-drama; do
    mkdir -p "$HERE/$book/fonts"
    cp "$ROOT/manual/fonts/"* "$HERE/$book/fonts/"
    mkdir -p "$HERE/$book/icc"
    cp "$ROOT/samples/icc/"* "$HERE/$book/icc/"
done
mkdir -p "$HERE/magazine/images"
cp "$ROOT/samples/monet-catalog/assets/seine.jpg" "$HERE/magazine/images/seine.jpg"
