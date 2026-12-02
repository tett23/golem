#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's paragraphs, tryVerses and
# stanza that JobsRunsVerses copies are each once in Flow/Build.hs: the verse line
# composed at the cursor from the item 0 with no line committed, stored in the
# table (updated) and numbered from its first id there, the trials that keep
# that table, the table of the accepted trials (chosenBuilt) that stanza
# returns and hands on, the move that keeps the table, the fallback through
# paragraph, and the table the loop hands on after a stanza.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsVerses copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'LINES'
          (trial, indents) = composeAt pf origin region unit cursor 0 0 source
          updated = rebuild (composed {cuBesides = Map.adjust (\(_, offset) -> (trial {cActualIndents = Just indents}, offset)) index (cuBesides composed)})
          (rows, _) = numberedLines fe (bUnitFirsts updated Map.! index) unit trial (indents !!)
        PhysicalPlaced count placed _ | count == length rows && sameColumn cursor placed -> ((updated, placed) :) <$> tryVerses job pf origin region updated placed later
    stanza _ _ _ _ [] _ _ _ built cursor = Right (built, finishPhysicalUnit cursor)
          move = stanza job pf origin region indices later keep isStart built (movePhysicalCursor (settings built) (Just region) cursor)
            let (chosenBuilt, placed) = trials !! (count - 1)
                      then Right (chosenBuilt, held)
                          else if not (physicalCursorIsEmpty cursor) then move else Right (chosenBuilt, held)
                  else stanza job pf origin region remainingVerses later keep False chosenBuilt (movePhysicalCursor (settings chosenBuilt) (Just region) warned)
                      (nextBuilt, nextCursor) <- paragraph job pf origin region firstIndex (drop 1 indices <> later) firstUnit defaultKeep 0 0 built cursor
                      stanza job pf origin region (drop 1 indices) later keep False nextBuilt nextCursor
          (nextBuilt, nextCursor) <- stanza job pf origin region verseIndices afterVerses (keepOf unit) True built ready
          paragraphs job pf origin region (last verseIndices) nextBuilt nextCursor afterVerses
LINES
exit "$status"
