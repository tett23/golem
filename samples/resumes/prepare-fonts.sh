#!/bin/sh
# Copies Noto Serif JP of the kanikosen example into fonts/ next to this
# script. ROOT, the first argument, is the root of the repository; it is
# the folder two levels up when not given (scripts/determinism.sh builds a
# copy of the résumés elsewhere and gives it).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=${1:-$(CDPATH= cd -- "$HERE/../.." && pwd)}
mkdir -p "$HERE/fonts"
cp "$ROOT/examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf" "$ROOT/examples/driver/kanikosen/fonts/LICENSE-NotoSerifJP.txt" "$HERE/fonts/"
