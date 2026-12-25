#!/bin/sh
# Copies the fonts of the slides into fonts/ next to this script. They are
# the manual's fonts, fetched and checked by scripts/manual/fetch-fonts.sh;
# all of them are under the SIL Open Font License 1.1.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
mkdir -p "$HERE/fonts"
for name in NotoSansJP-Regular.otf NotoSansJP-Bold.otf LICENSE-NotoSansJP.txt \
    SourceSans3-Bold.otf LICENSE-SourceSans3.md \
    SourceCodePro-Regular.otf LICENSE-SourceCodePro.md; do
  cp "$ROOT/manual/fonts/$name" "$HERE/fonts/"
done
# the output intent, which every sample book takes from samples/icc
mkdir -p "$HERE/icc"
cp "$ROOT/samples/icc/"* "$HERE/icc/"
