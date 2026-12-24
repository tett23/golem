#!/bin/sh
# Builds a book with a spot colour with golem build, then breaks its
# manuscript, and has shem rip the PDF kept in .golem/kept-pdf (root ADR
# 0800). A1: after a dev build, a prod build that fails leaves no build/pdf
# and prints the path of a PDF equal to that of the dev build. A2: shem rip
# accepts that PDF with the plates.json kept next to it. Everything is
# written to a new directory that is removed after; the script ends with 1
# when one of the two does not hold.
#
#   GOLEM=<path of golem> SHEM=<path of shem> kept-pdf.sh
#
# GOLEM and SHEM are golem and shem on PATH when they are not set. The
# nightly samples-nightly.yml gives the golem of main and shem 0.1.0-rc13.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
[ $# -eq 0 ] || { echo "usage: kept-pdf.sh" >&2; exit 2; }
GOLEM=${GOLEM:-golem}
SHEM=${SHEM:-shem}
for tool in "$GOLEM" "$SHEM"; do
  command -v "$tool" >/dev/null 2>&1 || { echo "kept-pdf: no program at $tool" >&2; exit 1; }
done
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
trap 'rm -rf "${WORK:?}"; exit 1' HUP INT TERM

BOOK=$WORK/book
mkdir -p "$BOOK/fonts"
cp "$ROOT/samples/kanikosen/fonts/NotoSerifJP-Regular.otf" "$BOOK/fonts/body.otf"
# the output intent: the CMYK profile embedded in the PDF of a sample, as in
# force-print.sh
perl -MCompress::Zlib -0777 -ne '
  while (/stream\r?\n/g) {
    my ($data) = inflateInit()->inflate(my $rest = substr($_, pos));
    if (defined $data && length $data > 128 && substr($data, 12, 8) eq "prtrCMYK") { print $data; last }
  }' "$ROOT/samples/surface-study/body-rip/surface-rip.pdf" >"$BOOK/x.icc"
[ -s "$BOOK/x.icc" ] || { echo "kept-pdf: no CMYK profile in surface-rip.pdf" >&2; exit 1; }

cat >"$BOOK/manifest.toml" <<'TOML'
chapters = ["a.gm"]

[metadata]
id = "00000000-0000-4000-8000-000000000000"
title = "kept-pdf"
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

[color]
intent = "x.icc"

[[plate]]
name = "Kept Green"
role = "spot"
cmyk = [52428, 0, 52428, 0]

[color.swatches.green]
plates = { "Kept Green" = 65535 }

[character-styles.spot]
color = "green"
TOML
cat >"$BOOK/a.gm" <<'GM'
本文と[style spot: 特色の文字]。
GM
cat >"$WORK/job.json" <<'JSON'
{
  "dpi": 100,
  "box": "bleed",
  "plates": {
    "C": { "kind": "gray", "bits": 8 },
    "M": { "kind": "gray", "bits": 8 },
    "Y": { "kind": "gray", "bits": 8 },
    "K": { "kind": "gray", "bits": 8 },
    "Kept Green": { "kind": "gray", "bits": 8 }
  },
  "delivery": {
    "C": { "embeddedScreenRequired": false, "compression": "none", "acceptedBits": [8] },
    "M": { "embeddedScreenRequired": false, "compression": "none", "acceptedBits": [8] },
    "Y": { "embeddedScreenRequired": false, "compression": "none", "acceptedBits": [8] },
    "K": { "embeddedScreenRequired": false, "compression": "none", "acceptedBits": [8] },
    "Kept Green": { "embeddedScreenRequired": false, "compression": "none", "acceptedBits": [8] }
  }
}
JSON

cd "$BOOK"
if ! "$GOLEM" build --target pdf --marks japanese 2>"$WORK/dev"; then
  echo "kept-pdf: the book does not build" >&2
  cat "$WORK/dev" >&2
  exit 1
fi
cp build/pdf/*.pdf "$WORK/dev.pdf"
printf '@no-such-command\n' >>a.gm
if "$GOLEM" build --target pdf --profile prod --marks japanese 2>"$WORK/prod" || [ -d build/pdf ]; then
  echo "kept-pdf: root ADR 0800 A1: a prod build with an error leaves build/pdf" >&2
  exit 1
fi
KEPT=$(sed -n 's|^  \(\.golem/kept-pdf/pdf/.*\.pdf\)$|\1|p' "$WORK/prod")
if [ ! -f "$KEPT" ] || ! cmp -s "$KEPT" "$WORK/dev.pdf"; then
  echo "kept-pdf: root ADR 0800 A1: the path printed is not that of the PDF of the dev build" >&2
  cat "$WORK/prod" >&2
  exit 1
fi
echo "kept-pdf: A1: no build/pdf, and $KEPT is the PDF of the dev build"

if ! "$SHEM" rip "$KEPT" --plates "$(dirname "$KEPT")/plates.json" --job "$WORK/job.json" --output "$WORK/rip" >"$WORK/stdout" 2>"$WORK/stderr"; then
  echo "kept-pdf: root ADR 0800 A2: shem rip rejects the PDF kept" >&2
  sed 's/^/  /' "$WORK/stderr" >&2
  exit 1
fi
echo "kept-pdf: A2: shem rip accepts it with the plates.json next to it"
