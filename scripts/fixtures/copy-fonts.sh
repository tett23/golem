#!/bin/sh
# Copies the fonts of 『蟹工船』 and The Tempest (samples/, root ADR 0716) into the ten
# books of examples/driver/pd/ and the single-page
# excerpt, which do not commit their fonts (docs/adr/0026, docs/adr/0400).
# The Japanese books get Noto Serif JP, the English ones Source Serif,
# each with its licence.
#
# Usage: scripts/fixtures/copy-fonts.sh
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FIX=$ROOT/examples/driver
SAMPLES=$ROOT/samples
for book in merry-wives frogs snark elements-of-style nightmare-abbey; do
  mkdir -p "$FIX/pd/$book/fonts"
  cp "$SAMPLES/tempest/fonts/SourceSerifVariable-Roman.ttf" "$SAMPLES/tempest/fonts/LICENSE-SourceSerif.txt" "$FIX/pd/$book/fonts/"
done
for book in koya-hijiri ichiaku-no-suna haru-to-shura taira-no-masakado ushiyama-hotel; do
  mkdir -p "$FIX/pd/$book/fonts"
  cp "$SAMPLES/kanikosen/fonts/NotoSerifJP-Regular.otf" "$SAMPLES/kanikosen/fonts/LICENSE-NotoSerifJP.txt" "$FIX/pd/$book/fonts/"
done

mkdir -p "$FIX/single-page/fonts"
cp "$SAMPLES/kanikosen/fonts/NotoSerifJP-Regular.otf" "$FIX/single-page/fonts/ja.otf"
cp "$SAMPLES/kanikosen/fonts/LICENSE-NotoSerifJP.txt" "$FIX/single-page/fonts/"
