#!/bin/sh
# Puts the fonts and the output profile beside the book, and the drawing
# functions too beside each sheet and cover, since a book reads no file
# outside its own directory.
#
# Usage: prepare.sh
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
sh "$root/scripts/manual/fetch-fonts.sh" "$root/manual/fonts"

for book in "$here" "$here"/sheets/*/ "$here"/cover/*/; do
    [ -f "$book/manifest.toml" ] || continue
    mkdir -p "$book/fonts" "$book/icc"
    for font in NotoSansJP-Bold.otf NotoSansJP-Regular.otf NotoSerifJP-Regular.otf \
        SourceSans3-Bold.otf SourceSerif4-Regular.otf \
        LICENSE-NotoSansJP.txt LICENSE-NotoSerifJP.txt LICENSE-SourceSans3.md LICENSE-SourceSerif4.md; do
        cp "$root/manual/fonts/$font" "$book/fonts/"
    done
    cp "$root/samples/icc/"*JapanColor2011Coated* "$book/icc/"
    if [ "$book" != "$here" ]; then
        mkdir -p "$book/functions"
        cp "$here/functions/"*.emet "$book/functions/"
    fi
done
