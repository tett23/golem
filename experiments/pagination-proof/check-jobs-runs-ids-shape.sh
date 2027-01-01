#!/bin/sh
# Root ADR 0352: the lines of Flow/Build.hs that JobsRunsFlow.flowIds reads
# are each once there: a figure that is not wrapped gives one flow
# (FFigure, or FPageFigure when it is turned) at its id and takes one id
# (nuNext = nextId + 1), and a heading gives its lines, numbered from its id
# by numberedLines, in one FHeading and takes one id for each line
# (nuNext = nextId + length boxes): a line of a heading takes one grid line
# of its own (rooms, root ADR 0640), so its boxes are those of its text.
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
  _ -> placed (FFigure nextId (fromIntegral (pfLines pf) * pgLinePitch (feGeom fe)) (unitLabel u) fmarks)
    placed f = nb {nuNext = nextId + 1, nuFlow = nuFlow nb |<> [f], nuFigures = Map.insert nextId pf (nuFigures nb), nuErrors = nuErrors nb |<> ferrs}
      ls = cLines c
      (textBoxes, textSet) = numberedLines fe nextId u c (\k -> unitLineIndent fs (uKind u) k + startCut k)
      rooms = map (if isJust headingLevel then const (1, 0) else mathLineRoom fe u) ls
      groups = snd (mapAccumL (\next (box, (count, _)) -> (next + count - 1, box : [LineBox lid [] [] [] 0 | lid <- [next .. next + count - 2]])) (nextId + length ls) (zip textBoxes rooms))
      boxes = concat groups
        UHeading l _ _ -> Just l
        UHeading l _ recto -> [FHeading l recto (fromIntegral (hbSpan hb) * pitch) boxes]
   in nb {nuNext = nextId + length boxes, nuFlow = flow', nuLines = Map.union (nuLines nb) set, nuHeadings = headAcc', nuErrors = errs', nuBoxes = boxes'}
EOF2
exit "$status"
