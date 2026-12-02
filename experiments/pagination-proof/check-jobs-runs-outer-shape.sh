#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's jobsFrom and itemJobs that
# JobsRunsOuter copies for the table handed from one run of a figure to the
# next are each once in Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsOuter copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
          ((placedBuilt, lastJob, later), placedCursor) <-
            retainPhysicalPart (settings built) keepUnit source "リスト項目" ready $ \at -> do
              (firstBuilt, firstCursor) <- runJob (map flowOf inside) job built at
              itemJobs key job firstBuilt firstCursor rest
          jobsFrom (Just lastJob) (Just key) placedBuilt placedCursor later
          (placedBuilt, placedCursor) <- runJob (retain built (map flowOf before)) job built cursor
          jobsFrom (Just job) Nothing placedBuilt placedCursor rest
            (nextBuilt, nextCursor) <- runJob (map flowOf before) next built cursor
            itemJobs key next nextBuilt nextCursor more
        Right ((built, prior, later), ids, final)
EOF2
exit "$status"
