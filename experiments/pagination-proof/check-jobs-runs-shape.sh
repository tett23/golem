#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow's runJob and paragraphs, of
# beginPhysicalWrapAfter and stepPhysicalPrefix that JobsRuns copies are
# each once in the sources, and besideControlFlow is the one it reads. A
# switch of the columns (ColumnSwitch, root ADR 0717) gives no flows there,
# as any unit that is not a control.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
frames=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Frames.hs
physical=$root/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs
status=0
check() {
  while IFS= read -r line; do
    count=$(grep -F -x -c -- "$line" "$1" || true)
    if [ "$count" != 1 ]; then
      echo "the line that JobsRuns copies is $count times in $1: $line" >&2
      status=1
    fi
  done
}
check "$flow" <<'EOF'
      (anchored, region) <- beginPhysicalWrapAfter cfg cursor prefix ident (pfExclusionLength pf) (unitLabel unit) marks
      (placedBuilt, placedCursor) <- paragraphs job pf origin region job built anchored paras
      Right (placedBuilt, endPhysicalWrap (Just region) placedCursor)
    controlsBetween composed prior index = concat [flows | i <- [prior + 1 .. index - 1], Just u <- [Map.lookup i (cuUnits composed)], Just flows <- [besideControlFlow u]]
          controls = controlsBetween composed prior index
          prefix = controls <> [FSection (OfParagraph (uSpan unit)) kind | kind <- maybe [] pure startBreak]
      preliminary <- stepPhysicalCursor (settings built) cursor prefix
          ready <- stepPhysicalPrefix (settings updated) cursor prefix [FParagraph (keepOf unit) rows]
          ready <- stepPhysicalPrefix (settings trialBuilt) cursor prefix [FStanza (keepOf unit) (map rowsAt verseIndices)]
EOF
check "$physical" <<'EOF'
beginPhysicalWrapAfter cfg (PhysicalCursor initialState) prefix ident extent labels marks = do
  go initialState (prefix <> [FWrapped ident extent labels marks []])
    go st [_] = beginPhysicalWrap cfg (PhysicalCursor st) ident extent labels marks
stepPhysicalPrefix cfg (PhysicalCursor st0) prefix following = do
      next <- placeNext cfg st flow (rest <> following)
EOF
# besideControlFlow as a whole: its flows are those JobsRuns.isControl lists.
controls=$(awk '/^besideControlFlow u = case uKind u of$/{f=1} f&&/^$/{exit} f' "$frames")
expected=$(cat <<'EOF'
besideControlFlow u = case uKind u of
  UGap n -> Just [FSpace n]
  UBreak kind -> Just [FBreak kind]
  UPageControl (ColumnSwitch _) -> Nothing
  UPageControl control ->
    Just
      [ case control of
          NoBreak -> FNoBreak (uSpan u)
          NoBreakLines n -> FNoBreakLines (uSpan u) (fromInteger (min (toInteger n) (toInteger (maxBound :: Int))))
          NeedLines n -> FNeedLines (uSpan u) n
          AdjustLines n -> FAdjustLines (uSpan u) n
      ]
  UBlank n -> Just [FBlank (uSpan u) (fromIntegral n)]
  UKeepNext n -> Just [FKeepNext (uSpan u) n]
  UHeldNeedLines {} -> Just []
  UMaster k -> Just [FMaster k]
  _ -> Nothing
EOF
)
if [ "$controls" != "$expected" ]; then
  echo "besideControlFlow in $frames is not the one JobsRuns.isControl reads" >&2
  status=1
fi
exit "$status"
