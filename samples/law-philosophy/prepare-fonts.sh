#!/bin/sh
# Puts the fonts of the book and of its covers into fonts/.
# scripts/manual/fetch-fonts.sh fetches them and checks their SHA-256.
# All fonts are under the SIL Open Font License 1.1.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
mkdir -p "$HERE/fonts"
cp "$ROOT/manual/fonts/"* "$HERE/fonts/"
for project in cover/jacket cover/case; do
  mkdir -p "$HERE/$project/fonts"
  cp "$HERE/fonts/"* "$HERE/$project/fonts/"
done
