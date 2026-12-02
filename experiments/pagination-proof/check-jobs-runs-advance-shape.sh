#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's parts that JobsRunsAdvance
# copies for the composition paragraph stores and returns are each once in
# Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsAdvance copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF'
          let countBefore = length committed
              combined = source {cLines = committed <> cLines tailComposed, cBreakPositions = breaks <> cBreakPositions tailComposed, cItemStart = 0, cReflowed = True, cActualIndents = Just (indents <> tailIndents)}
                    then Right (updated, held)
                            else Right (updated, held)
                continue consumedBreaks nextStart = parts Nothing relaxed False nextStart (committed <> take count (cLines tailComposed)) (breaks <> consumedBreaks) (indents <> take count tailIndents) updated
EOF
exit "$status"
