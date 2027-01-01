#!/bin/sh
# Builds the two sheets of other paper and writes them where the book reads
# them: art/window.pdf and art/veil.pdf. Run it after the seed or a drawing
# function changes, and commit the two files.
#
# Usage: sheets/build.sh [GOLEM]
set -eu

golem=${1:-golem}
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
sh "$here/../prepare.sh"
mkdir -p "$here/../art"
for sheet in window veil; do
    (cd "$here/$sheet" && "$golem" build --target pdf --profile prod)
    cp "$here/$sheet"/build/pdf/urn-*.pdf "$here/../art/$sheet.pdf"
done
