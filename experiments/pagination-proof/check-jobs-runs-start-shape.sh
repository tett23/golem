#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's runJob and besideParagraphs
# that JobsRunsStart copies for the indices of a run are each once in
# Flow.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsStart copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF'
          paras = besideParagraphs (cuUnits composed) (cuBesides composed) job
besideParagraphs units beside = go . (+ 1)
      | Map.member j beside = j : go (j + 1)
      | Just u <- Map.lookup j units, isJust (besideControlFlow u) = go (j + 1)
      | otherwise = []
EOF
exit "$status"
