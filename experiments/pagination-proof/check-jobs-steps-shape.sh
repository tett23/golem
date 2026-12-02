#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's jobsFrom and itemJobs that
# JobsSteps.engineJobs copies are each once in Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line of jobsFrom or itemJobs that JobsSteps copies is $count times in Flow/Build.hs: $line" >&2
    status=1
  fi
done <<'EOF'
      finalCursor <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf (remainingKeyed prior done built)))
          ready <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf outside))
            retainPhysicalPart (settings built) keepUnit source "リスト項目" ready $ \at -> do
        final <- stepPhysicalCursor (settings built) cursor (map flowOf rest)
          (placedBuilt, placedCursor) <- runJob (retain built (map flowOf before)) job built cursor
EOF
exit "$status"
