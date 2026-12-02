#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's paragraph that JobsRunsNext
# copies for the table it hands on and the first id it reads are each once
# in Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsNext copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF'
              updated = rebuild ((bComposed current) {cuBesides = Map.adjust (\(_, offset) -> (combined, offset)) index (cuBesides (bComposed current))})
              firstId = bUnitFirsts updated Map.! index + countBefore
EOF
exit "$status"
