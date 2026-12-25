#!/bin/sh
# Reuse the CI manual fonts and their checksum-verified fetch script.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
for project in muromachi-court discourse-politeness honorifics unsupervised-proofreading; do
    mkdir -p "$HERE/$project/fonts"
    cp "$ROOT/manual/fonts/"* "$HERE/$project/fonts/"
    mkdir -p "$HERE/$project/icc"
    cp "$ROOT/samples/icc/"* "$HERE/$project/icc/"
done
