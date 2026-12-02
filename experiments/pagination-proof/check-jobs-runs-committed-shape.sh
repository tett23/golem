#!/bin/sh
# Root ADR 0352: the lines of paragraph and of the numbering that
# JobsRunsAdvance.partsC and JobsRunsCommitted copy are each once in
# Flow/Build.hs: parts starts from no line committed, keeps the lines and
# breaks committed on a retry, a move and a moved trial, and appends the
# first count lines and breaks of the part when it places a part; the
# number of lines before a part is the number of lines committed, the part
# and the remainder are composed at it, the value stored is combined of the
# lines committed and the part, stored in the table (updated), the rows are
# numberedLines of the part numbered from the first id in that table, the paragraph hands on that table, and the
# numbering moves the id by length (cLines c) of a paragraph's value.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsCommitted copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
    paragraph job pf origin region index later unit initialKeep lastWanted wanted built cursor = parts Nothing initialKeep True 0 [] [] [] built cursor
        parts prefixLimit keep isStart start committed breaks indents current at = do
          let countBefore = length committed
              (tailComposed, tailIndents) = composeAt pf origin region unit at countBefore start source
              combined = source {cLines = committed <> cLines tailComposed, cBreakPositions = breaks <> cBreakPositions tailComposed, cItemStart = 0, cReflowed = True, cActualIndents = Just (indents <> tailIndents)}
              updated = rebuild ((bComposed current) {cuBesides = Map.adjust (\(_, offset) -> (combined, offset)) index (cuBesides (bComposed current))})
              firstId = bUnitFirsts updated Map.! index + countBefore
              (rows, _) = numberedLines fe firstId unit tailComposed (tailIndents !!)
              retry limit = parts limit keep isStart start committed breaks indents current at
              movePart = parts Nothing keep isStart start committed breaks indents current (movePhysicalCursor cfg (Just region) at)
            PhysicalMoved moved relaxed -> parts Nothing relaxed isStart start committed breaks indents current moved
                    then Right (updated, held)
                  let consumedBreaks = take count (cBreakPositions tailComposed)
                      (remainder, _) = composeAt pf origin region unit next (countBefore + count) nextStart source
                continue consumedBreaks nextStart = parts Nothing relaxed False nextStart (committed <> take count (cLines tailComposed)) (breaks <> consumedBreaks) (indents <> take count tailIndents) updated
              [ snd (mapAccumL (\ident j -> let (c, _) = cuBesides composed Map.! j in (ident + length (cLines c), (j, ident))) (firstId + 1) (besideParagraphs unitAt besides i))
               in (nid + length (cLines c), boxAcc <> bs, Map.union setAcc set, Map.union gapAcc before)
EOF2
exit "$status"
