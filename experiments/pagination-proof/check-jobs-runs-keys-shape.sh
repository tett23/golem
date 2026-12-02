#!/bin/sh
# Root ADR 0352: JobsRunsKeys takes that golem-typeset stores the paragraphs
# beside a figure only with Map.adjust, so the keys of cuBesides never
# change, and that numberOther classifies a unit as beside a figure by the
# keys of cuBesides alone.  Each record update of cuBesides in Flow/Build.hs is a
# Map.adjust, and the classifying line is once in Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
updates=$(grep -c -F 'cuBesides =' "$flow" || true)
adjusts=$(grep -c -F 'cuBesides = Map.adjust ' "$flow" || true)
if [ "$updates" = 0 ] || [ "$updates" != "$adjusts" ]; then
  echo "of $updates updates of cuBesides in $flow, $adjusts are Map.adjust" >&2
  exit 1
fi
line='  | Map.member i (cuBesides cu) = nb -- set beside its figure'
count=$(grep -F -x -c -- "$line" "$flow" || true)
if [ "$count" != 1 ]; then
  echo "the line that JobsRunsKeys copies is $count times in $flow: $line" >&2
  exit 1
fi
