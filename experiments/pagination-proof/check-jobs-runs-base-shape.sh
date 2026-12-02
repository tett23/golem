#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's runJob, paragraphs, paragraph
# and stanza, and of keepPhysicalNext, that JobsRunsBase copies are each
# once in the sources.  besideControlFlow as a whole is checked by
# check-jobs-runs-shape.sh.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
physical=$root/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs
status=0
check() {
  while IFS= read -r line; do
    count=$(grep -F -x -c -- "$line" "$1" || true)
    if [ "$count" != 1 ]; then
      echo "the line that JobsRunsBase copies is $count times in $1: $line" >&2
      status=1
    fi
  done
}
check "$flow" <<'LINES'
    runJob prefix job built cursor = do
          ident = bUnitFirsts built Map.! job
          paras = besideParagraphs (cuUnits composed) (cuBesides composed) job
    controlsBetween composed prior index = concat [flows | i <- [prior + 1 .. index - 1], Just u <- [Map.lookup i (cuUnits composed)], Just flows <- [besideControlFlow u]]
          prefix = controls <> [FSection (OfParagraph (uSpan unit)) kind | kind <- maybe [] pure startBreak]
          let countBefore = length committed
              combined = source {cLines = committed <> cLines tailComposed, cBreakPositions = breaks <> cBreakPositions tailComposed, cItemStart = 0, cReflowed = True, cActualIndents = Just (indents <> tailIndents)}
                  let held = if snd (paraStartAndKeep unit) > 0 then keepPhysicalNext (uSpan unit) required linesOnly settled else settled
                    let held = if snd (paraStartAndKeep lastUnit) > 0 then keepPhysicalNext (uSpan lastUnit) required linesOnly settled else settled
LINES
check "$physical" <<'LINES'
keepPhysicalNext span' wanted linesOnly (PhysicalCursor st) = PhysicalCursor (waitForPrior (UnmetKeepNext span') (max 1 wanted, linesOnly) st)
LINES
exit "$status"
