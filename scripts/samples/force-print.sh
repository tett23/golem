#!/bin/sh
# Builds a book whose Latin font raises G08134 with golem build
# --force-print and has shem separate its pages (root ADR 0798). The font is
# the Source Sans Pro of the tests of golem-font with 1536 units per em,
# which leave a factor 3 in the denominators of its widths. A1: without
# --force-print there is no PDF, and with it the PDF and forced-print.json.
# A2: shem separate writes every page of that PDF and prints no warning.
# Everything is written to a new directory that is removed after; the script
# ends with 1 when one of the two does not hold.
#
#   GOLEM=<path of golem> SHEM=<path of shem> force-print.sh
#
# GOLEM and SHEM are golem and shem on PATH when they are not set. The
# nightly samples-nightly.yml gives the golem of main and the shem of a commit
# of its main, since shem 0.1.0-rc13 has no shem separate.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
[ $# -eq 0 ] || { echo "usage: force-print.sh" >&2; exit 2; }
GOLEM=${GOLEM:-golem}
SHEM=${SHEM:-shem}
for tool in "$GOLEM" "$SHEM"; do
  command -v "$tool" >/dev/null 2>&1 || { echo "force-print: no program at $tool" >&2; exit 1; }
done
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
trap 'rm -rf "${WORK:?}"; exit 1' HUP INT TERM

BOOK=$WORK/book
mkdir -p "$BOOK/fonts"
cp "$ROOT/samples/kanikosen/fonts/NotoSerifJP-Regular.otf" "$BOOK/fonts/body.otf"
cp "$ROOT/modules/golem-font/test/fonts/SourceSansPro-Regular.otf" "$BOOK/fonts/latin.otf"
# the output intent: the CMYK profile (557168 bytes, class prtr) embedded in
# the PDF of a sample, as shem separates only by a profile with its tables,
# which golem-test-cmyk.icc of the tests does not have
perl -MCompress::Zlib -0777 -ne '
  while (/stream\r?\n/g) {
    my ($data) = inflateInit()->inflate(my $rest = substr($_, pos));
    if (defined $data && length $data > 128 && substr($data, 12, 8) eq "prtrCMYK") { print $data; last }
  }' "$ROOT/samples/surface-study/body-rip/surface-rip.pdf" >"$BOOK/x.icc"
[ -s "$BOOK/x.icc" ] || { echo "force-print: no CMYK profile in surface-rip.pdf" >&2; exit 1; }
# the offset of the table head, from its record in the table directory of the
# font (16 bytes each after 12: the tag, the checksum, the offset, the
# length); unitsPerEm is the two bytes at 18 of the table
HEAD=$(od -An -v -tu1 -N 1024 "$BOOK/fonts/latin.otf" | awk '
  { for (i = 1; i <= NF; i++) b[n++] = $i }
  END {
    for (r = 12; r + 16 <= n; r += 16)
      if (b[r] == 104 && b[r+1] == 101 && b[r+2] == 97 && b[r+3] == 100) {
        print ((b[r+8] * 256 + b[r+9]) * 256 + b[r+10]) * 256 + b[r+11]; exit
      }
  }')
[ -n "$HEAD" ] || { echo "force-print: no table head in the Latin font" >&2; exit 1; }
printf '\006\000' | dd of="$BOOK/fonts/latin.otf" bs=1 seek=$((HEAD + 18)) conv=notrunc 2>/dev/null

cat >"$BOOK/manifest.toml" <<'TOML'
chapters = ["a.gm"]

[metadata]
id = "00000000-0000-4000-8000-000000000000"
title = "force-print"
language = "ja"
date = 2026-12-25

[source]
paragraph-separator = "blank-line"

[targets.pdf]
TOML
cat >"$BOOK/style.toml" <<'TOML'
[page]
size = "A5"
binding = "left"
writing-mode = "horizontal"
bleed = "3mm"

[page.grid]
font-size = "10pt"
characters = 30
lines = 30
line-pitch = "15pt"
position = { top = "18mm", gutter = "20mm" }

[fonts.body]
ja = "fonts/body.otf"
latin = "fonts/latin.otf"

[color]
intent = "x.icc"
TOML
cat >"$BOOK/a.gm" <<'GM'
本文と Golem の文字。

@page-break

次のページの AAA の文字。
GM

cd "$BOOK"
if "$GOLEM" build --target pdf --profile prod --marks japanese 2>"$WORK/stopped"; then
  echo "force-print: root ADR 0798 A1: the book builds without --force-print" >&2
  exit 1
fi
if ! grep -q 'error\[G08134\]' "$WORK/stopped" || [ -d build/pdf ]; then
  echo "force-print: root ADR 0798 A1: G08134 does not stop the PDF" >&2
  cat "$WORK/stopped" >&2
  exit 1
fi
if ! "$GOLEM" build --target pdf --profile prod --marks japanese --force-print G08134 2>"$WORK/forced"; then
  echo "force-print: root ADR 0798 A1: --force-print G08134 writes no PDF" >&2
  cat "$WORK/forced" >&2
  exit 1
fi
set -- build/pdf-forced/*.pdf
if [ $# -ne 1 ] || [ ! -f "$1" ] || [ ! -f build/pdf-forced/forced-print.json ]; then
  echo "force-print: root ADR 0798 A1: not one PDF beside forced-print.json" >&2
  exit 1
fi
echo "force-print: A1: no PDF without --force-print, the PDF and its record with it"

if ! "$SHEM" separate --dpi 600 "$1" "$WORK/plates" >"$WORK/stdout" 2>"$WORK/stderr" || [ -s "$WORK/stderr" ]; then
  echo "force-print: root ADR 0798 A2: shem separate fails or warns" >&2
  sed 's/^/  /' "$WORK/stderr" >&2
  exit 1
fi
PAGES=$(find "$WORK/plates" -type d -name 'page-*' | wc -l | tr -d ' ')
if [ "$PAGES" -ne 2 ]; then
  echo "force-print: root ADR 0798 A2: shem separate wrote $PAGES of 2 pages" >&2
  exit 1
fi
echo "force-print: A2: shem separate wrote $PAGES pages without a warning"
