#!/bin/sh
# Root ADR 0352: the lines of paragraph and numberedLines that
# JobsRunsValues copies are each once in Flow/Build.hs: countBefore is the
# number of committed lines, the part is composed at countBefore, the
# value stored is the source with the committed lines and those of the part
# (combined), and the rows of the part are numberedLines of it, one box
# for each of its lines, numbered from nextId.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsValues copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
          let countBefore = length committed
              (tailComposed, tailIndents) = composeAt pf origin region unit at countBefore start source
              combined = source {cLines = committed <> cLines tailComposed, cBreakPositions = breaks <> cBreakPositions tailComposed, cItemStart = 0, cReflowed = True, cActualIndents = Just (indents <> tailIndents)}
              updated = rebuild ((bComposed current) {cuBesides = Map.adjust (\(_, offset) -> (combined, offset)) index (cuBesides (bComposed current))})
              (rows, _) = numberedLines fe firstId unit tailComposed (tailIndents !!)
numberedLines fe nextId u c indentOf =
  let ls = cLines c
      ids = [nextId .. nextId + length ls - 1]
      boxes = [LineBox lid [NoteBody key (length nls) | (key, nls) <- Map.findWithDefault [] k noteLines] (if k == 0 && cItemStart c == 0 then unitLabel u else []) (Map.findWithDefault [] k marksOf) (lineReach fe l) | (k, (lid, l)) <- zip [0 ..] (zip ids ls)]
   in (boxes, set)
EOF2
exit "$status"
