#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's runJob, paragraphs and
# paragraph that JobsRunsAligned copies with the table each call hands on are
# each once in Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsAligned copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF'
          ident = bUnitFirsts built Map.! job
      (placedBuilt, placedCursor) <- paragraphs job pf origin region job built anchored paras
      Right (placedBuilt, endPhysicalWrap (Just region) placedCursor)
    paragraphs _ _ _ _ _ built cursor [] = Right (built, cursor)
          (nextBuilt, nextCursor) <- paragraph job pf origin region index later unit (keepOf unit) lastWanted wanted built ready
          paragraphs job pf origin region index nextBuilt nextCursor later
          (nextBuilt, nextCursor) <- stanza job pf origin region verseIndices afterVerses (keepOf unit) True built ready
          paragraphs job pf origin region (last verseIndices) nextBuilt nextCursor afterVerses
    paragraph job pf origin region index later unit initialKeep lastWanted wanted built cursor = parts Nothing initialKeep True 0 [] [] [] built cursor
EOF
exit "$status"
