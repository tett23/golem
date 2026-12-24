#!/bin/sh
# Replaces pages of a finished PDF with golem pdf replace and has shem read
# the outcome (root ADR 0799). The PDF is the RIP input of the directory
# RIP (samples/surface-study/body-rip by default), which has spot colours,
# plates.json and job.json. A1: a page replaced by itself leaves every page
# as shem render draws it, by shem diff. A2: with a page replaced by the
# one before it, shem rip accepts the PDF with the plates.json that golem
# wrote. Everything is written to a new directory that is removed after;
# the script ends with 1 when one of the two does not hold.
#
#   GOLEM=<path of golem> SHEM=<path of shem> pdf-replace.sh [RIP]
#
# GOLEM and SHEM are golem and shem on PATH when they are not set. The
# nightly samples-nightly.yml gives the golem of main and shem 0.1.0-rc13.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
case $# in
  0) RIP=$ROOT/samples/surface-study/body-rip ;;
  1) RIP=$1 ;;
  *) echo "usage: pdf-replace.sh [RIP]" >&2; exit 2 ;;
esac
GOLEM=${GOLEM:-golem}
SHEM=${SHEM:-shem}
for tool in "$GOLEM" "$SHEM"; do
  command -v "$tool" >/dev/null 2>&1 || { echo "pdf-replace: no program at $tool" >&2; exit 1; }
done
set -- "$RIP"/*.pdf
if [ $# -ne 1 ] || [ ! -f "$1" ] || [ ! -f "$RIP/plates.json" ] || [ ! -f "$RIP/job.json" ]; then
  echo "pdf-replace: $RIP: not one PDF beside plates.json and job.json" >&2
  exit 2
fi
BASE=$1
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
trap 'rm -rf "${WORK:?}"; exit 1' HUP INT TERM
mkdir "$WORK/a1" "$WORK/a2"

"$GOLEM" pdf replace "$BASE" --page "2=$BASE:2" --output "$WORK/a1/out.pdf" --plates "$RIP/plates.json" >"$WORK/report"
"$SHEM" render --dpi 144 "$BASE" "$WORK/before"
"$SHEM" render --dpi 144 "$WORK/a1/out.pdf" "$WORK/after"
if ! "$SHEM" diff "$WORK/before" "$WORK/after" "$WORK/diff"; then
  echo "pdf-replace: root ADR 0799 A1: a page replaced by itself is drawn otherwise" >&2
  exit 1
fi
PAGES=$(find "$WORK/after" -type f -name '*.png' | wc -l | tr -d ' ')
echo "pdf-replace: A1: $PAGES pages, no difference"

"$GOLEM" pdf replace "$BASE" --page "2=$BASE:1" --output "$WORK/a2/out.pdf" --plates "$RIP/plates.json" >"$WORK/report"
if ! "$SHEM" rip "$WORK/a2/out.pdf" --plates "$WORK/a2/plates.json" --job "$RIP/job.json" --output "$WORK/rip" >"$WORK/stdout"; then
  echo "pdf-replace: root ADR 0799 A2: shem rip rejects the PDF with a page replaced" >&2
  exit 1
fi
echo "pdf-replace: A2: shem rip accepts it with the new plates.json"
