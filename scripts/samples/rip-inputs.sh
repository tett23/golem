#!/bin/sh
# Puts every RIP input of the sample projects through shem rip (root ADR
# 0771). A RIP input is the one PDF of a directory under SAMPLES (samples/
# of the repository by default) that has plates.json and job.json; it is
# separated with those two files into a new directory that is removed after.
# The relative path and the standard error of each input that shem rip
# rejects are printed, and the script ends with 1 when one did, or when a
# directory with plates.json and job.json has no PDF or more than one.
#
#   SHEM=<path of shem> rip-inputs.sh [SAMPLES]
#
# SHEM is the shem to use (shem on PATH when it is not set), as
# scripts/visual/check.sh takes it. The nightly samples-nightly.yml gives a
# shem 0.1.0-rc13, the first version that checks the PDF/X-4 document
# identification of a RIP input.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
case $# in
  0) SAMPLES=$ROOT/samples ;;
  1) SAMPLES=$1 ;;
  *) echo "usage: rip-inputs.sh [SAMPLES]" >&2; exit 2 ;;
esac
[ -d "$SAMPLES" ] || { echo "rip-inputs: $SAMPLES is not a directory" >&2; exit 2; }
SAMPLES=$(cd "$SAMPLES" && pwd)
SHEM=${SHEM:-shem}
command -v "$SHEM" >/dev/null 2>&1 || { echo "rip-inputs: no shem at $SHEM; give the path of a shem 0.1.0-rc13 or later in SHEM" >&2; exit 1; }
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
trap 'rm -rf "${WORK:?}"; exit 1' HUP INT TERM

find "$SAMPLES" -type f -name plates.json | LC_ALL=C sort >"$WORK/plates"
COUNT=0
FAILED=0
while IFS= read -r plates; do
  dir=$(dirname "$plates")
  [ -f "$dir/job.json" ] || continue
  rel=${dir#"$SAMPLES"/}
  set -- "$dir"/*.pdf
  if [ $# -ne 1 ] || [ ! -f "$1" ]; then
    echo "rip-inputs: $rel: not one PDF beside plates.json and job.json" >&2
    FAILED=$((FAILED + 1))
    continue
  fi
  COUNT=$((COUNT + 1))
  if "$SHEM" rip "$1" --plates "$plates" --job "$dir/job.json" --output "$WORK/out" >"$WORK/stdout" 2>"$WORK/stderr"; then
    echo "rip-inputs: $rel/${1##*/}: accepted"
  else
    echo "rip-inputs: $rel/${1##*/}: shem rip failed" >&2
    sed 's/^/  /' "$WORK/stderr" >&2
    FAILED=$((FAILED + 1))
  fi
  rm -rf "$WORK/out"
done <"$WORK/plates"
echo "rip-inputs: $COUNT RIP inputs, $FAILED failed"
[ "$FAILED" -eq 0 ]
