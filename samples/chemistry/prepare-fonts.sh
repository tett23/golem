#!/bin/sh
# Reuse the CI manual fonts and their checksum-verified fetch script.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
sh "$ROOT/scripts/manual/fetch-fonts.sh" "$ROOT/manual/fonts"
mkdir -p "$HERE/fonts"
cp "$ROOT/manual/fonts/"* "$HERE/fonts/"
# STIX Two Math of the formulas, which the manual does not use
cp "$ROOT/samples/math/fonts/STIX2Math.otf" "$ROOT/samples/math/fonts/LICENSE-STIX.txt" "$HERE/fonts/"
# the output intent, which every sample book takes from samples/icc
mkdir -p "$HERE/icc"
cp "$ROOT/samples/icc/"* "$HERE/icc/"
