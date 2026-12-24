#!/bin/sh
# Root ADR 0352: the lines of numberUnit, numberOther, numberFigure,
# composeBeside, buildFlow, numberComposedFlow and causalFreeFlow that
# JobsRunsUnits copies are each once in Flow/Build.hs and Flow/Figures.hs: a table numbered by its
# rows, a figure numbered through numberFigure and counted with the
# paragraphs beside it when it has an exclusion and no errors, the
# paragraphs composeBeside takes and the controls it passes over, the jobs
# of the wrapped figures, the table of their paragraphs (cuBesides) the
# numbering classifies by and holds (bComposed), and the loop that starts
# at it. The paragraphs read from the disk (reusedBesideDisk, root ADR
# 0662) are those a run of composeBeside's copy takes (BesideDisk.lean).
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
figures=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs
types=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Types.hs
status=0
while IFS= read -r line; do
  count=$(cat "$flow" "$figures" | grep -F -x -c -- "$line" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsUnits copies is $count times in $flow and $figures: $line" >&2
    status=1
  fi
done <<'EOF2'
  UTable t -> maybe nb (\r -> numberTable fe u t r nb) (Map.lookup i (cuTables cu))
      UFigure _ -> maybe nb (\placed -> numberFigure fe cu i u placed nb) (Map.lookup i (cuFigures cu))
  Just ex
    | null ferrs ->
composeBeside fe widths unitAt i pf = go (i + 1) 0 0
      | not free && offset >= exLines ex = pure []
      | Just u@Unit {uKind = UPara _, uRules = (Nothing, Nothing), uBox = Nothing} <- Map.lookup j unitAt,
      | free, Just u <- Map.lookup j unitAt, Just controls <- besideControlFlow u = go (j + 1) offset (distance + sum [gap | FSpace gap <- controls])
      jobs = [(i, pf) | (i, (pf, [], _, _)) <- Map.toList figures, isJust (pfExclusion pf)]
  besides <- Map.fromList . concat <$> mapper (\(i, pf) -> maybe (maybe (composeBeside fe widths unitAt i pf) pure (reusedBesideDisk i)) pure (reusedBeside i)) jobs
      composed = ComposedUnits unitAt besides figures singles tables (codeBlocksOf fe units) ownedControls
      built = numberComposedFlow inp geom fe units widths composed
causalFreeFlow inp geom fe units widths jobs initialBuilt = jobsFrom Nothing Nothing initialBuilt (startPhysicalCursor (settings initialBuilt)) jobs
EOF2
# Built holds the units, the environment and the composed units in this order
# (bUnits, bFlowEnv, bComposed), so the loop's table is the numbering's.
fragment=' separatorLines headingNames units fe composed widths '
count=$(grep -F -c -- "$fragment" "$flow" || true)
if [ "$count" != 1 ]; then
  echo "the Built that JobsRunsUnits copies is $count times in $flow:$fragment" >&2
  status=1
fi
fields=$(sed -n '/^data Built = Built/,/^  }/p' "$types" | grep -o 'b[A-Z][A-Za-z]* ::' | tr '\n' ' ')
case "$fields" in
  *'bHeadingNames :: bUnits :: bFlowEnv :: bComposed :: bWidths ::'*) ;;
  *) echo "the fields of Built in $types are not bHeadingNames, bUnits, bFlowEnv, bComposed, bWidths in order" >&2; status=1 ;;
esac
exit "$status"
