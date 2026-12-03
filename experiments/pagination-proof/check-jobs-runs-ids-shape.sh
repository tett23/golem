#!/bin/sh
# Root ADR 0352: the lines of Flow/Build.hs that JobsRunsFlow.flowIds reads
# are each once there: a figure that is not wrapped gives one flow
# (FFigure, or FPageFigure when it is turned) at its id and takes one id
# (nuNext = nextId + 1), and a heading gives its lines, numbered from its id
# by numberedLines, in one FHeading and takes one id for each line
# (nuNext = nextId + length ls).
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsFlow.flowIds reads is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
  _ | isJust (pfTurn pf) -> placed (FPageFigure nextId (unitLabel u) fmarks)
  _ -> placed (FFigure nextId (fromIntegral (pfImageLines pf + pfCaptionSpan pf) * pgLinePitch (feGeom fe)) (unitLabel u) fmarks)
    placed f = nb {nuNext = nextId + 1, nuFlow = nuFlow nb <> [f], nuFigures = Map.insert nextId pf (nuFigures nb), nuErrors = nuErrors nb <> ferrs}
      ls = cLines c
      (boxes, set) = numberedLines fe nextId u c (\k -> unitLineIndent fs (uKind u) k + startCut k)
        UHeading l _ recto -> [FHeading l recto (fromIntegral (hbSpan hb) * pitch) boxes]
   in nb {nuNext = nextId + length ls, nuFlow = flow', nuLines = Map.union (nuLines nb) set, nuHeadings = headAcc', nuErrors = errs', nuBoxes = boxes'}
EOF2
exit "$status"
