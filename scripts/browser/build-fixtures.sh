#!/bin/sh
# Builds the HTML of the checks of scripts/browser/html-checks.mjs
# (docs/adr/0234 section 3) with GOLEM (golem unless given):
#
#   build-fixtures.sh OUT
#
# OUT/horizontal, OUT/vertical, OUT/pictures-horizontal and
# OUT/pictures-vertical are the build/html of the directories of
# scripts/browser/fixtures, with the fonts of the tests of the repository
# copied in (ja: Noto Serif JP of kanikosen; latin and code: Source Sans Pro
# of golem-font; math: STIX Two Math of samples/math) and the licences of ja
# and latin, which horizontal needs to embed its fonts (root ADR 0433);
# OUT/figures is that of the figures fixture of golem-driver, whose four PNGs
# have tRNS. A build with a diagnostic fails: the checks would look at other
# HTML. OUT/ja.otf is the font that the check of the pictures sets the text
# in, since the HTML of golem leaves the font of the text to the browser.
set -eu
[ $# -eq 1 ] || { echo "usage: build-fixtures.sh OUT" >&2; exit 2; }
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GOLEM=${GOLEM:-golem}
OUT=$1
JA=$ROOT/samples/kanikosen/fonts/NotoSerifJP-Regular.otf
JA_LICENSE=$ROOT/samples/kanikosen/fonts/LICENSE-NotoSerifJP.txt
LATIN=$ROOT/modules/golem-font/test/fonts/SourceSansPro-Regular.otf
LATIN_LICENSE=$ROOT/modules/golem-font/test/fonts/OFL.txt
MATH=$ROOT/samples/math/fonts/STIX2Math.otf
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$OUT"
# build NAME SRC: OUT/NAME is the HTML of a copy of SRC
build() {
  cp -R "$2" "$WORK/$1"
  rm -rf "$WORK/$1/build"
  mkdir -p "$WORK/$1/fonts"
  cp "$JA" "$WORK/$1/fonts/ja.otf"
  cp "$JA_LICENSE" "$WORK/$1/fonts/ja-license.txt"
  cp "$LATIN" "$WORK/$1/fonts/latin.otf"
  cp "$LATIN_LICENSE" "$WORK/$1/fonts/latin-license.txt"
  cp "$LATIN" "$WORK/$1/fonts/code.otf"
  cp "$MATH" "$WORK/$1/fonts/math.otf"
  (cd "$WORK/$1" && "$GOLEM" build --target html 2>"$WORK/$1.err") || { cat "$WORK/$1.err" >&2; exit 1; }
  if [ -s "$WORK/$1.err" ]; then cat "$WORK/$1.err" >&2; echo "build-fixtures: $1 has diagnostics" >&2; exit 1; fi
  rm -rf "${OUT:?}/$1"
  cp -R "$WORK/$1/build/html" "$OUT/$1"
}
build horizontal "$ROOT/scripts/browser/fixtures/horizontal"
build vertical "$ROOT/scripts/browser/fixtures/vertical"
build pictures-horizontal "$ROOT/scripts/browser/fixtures/pictures-horizontal"
build pictures-vertical "$ROOT/scripts/browser/fixtures/pictures-vertical"
build figures "$ROOT/examples/driver/figures"
cp "$JA" "$OUT/ja.otf"
