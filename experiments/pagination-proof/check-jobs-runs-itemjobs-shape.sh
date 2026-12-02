#!/bin/sh
# Root ADR 0352: the lines of Flow/Build.hs and Flow/Figures.hs that
# JobsRunsItemJobs reads are each once in them: numberUnit numbers a figure unit by numberFigure on its entry
# of cuFigures, which is figures; numberFigure gives an FWrapped past a first
# guard that needs errors (keepsOffPages or a non-empty ferrs) to Just ex
# with null ferrs, whose result is the only FWrapped the modules of Golem.Typeset.Flow build; jobs keeps the entries of figures with no errors and an
# exclusion; itemJobs runs a later figure of the same item with all the
# flows break leaves after the figure before (map flowOf before), and
# jobsFrom runs the first figure of an item with those of the item
# (map flowOf inside).
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
figures=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs
status=0
while IFS= read -r line; do
  count=$(cat "$flow" "$figures" | grep -F -x -c -- "$line" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsItemJobs reads is $count times in $flow and $figures: $line" >&2
    status=1
  fi
done <<'EOF2'
      UFigure _ -> maybe nb (\placed -> numberFigure fe cu i u placed nb) (Map.lookup i (cuFigures cu))
numberFigure fe cu i u (pf, ferrs, _, fmarks) nb = case pfExclusion pf of
    | keepsOffPages ferrs || (not (null ferrs) && isNothing (pfTurn pf) && pfImageLines pf + pfCaptionSpan pf == 0) ->
        nb {nuErrors = nuErrors nb <> ferrs}
  Just ex
    | null ferrs ->
                nuFlow = nuFlow nb <> [FWrapped nextId extent (unitLabel u) fmarks beside] <> [FContinued (maybe defaultKeep (\(j, _, _) -> keepOf (unitAt Map.! j)) (listToMaybe (reverse paras))) continued | not (null continued)],
keepsOffPages = any ((== DiagnosticCode "G07135") . diagCode)
      jobs = [(i, pf) | (i, (pf, [], _, _)) <- Map.toList figures, isJust (pfExclusion pf)]
      composed = ComposedUnits unitAt besides figures singles tables (codeBlocksOf fe units) ownedControls
    itemJobs key prior built cursor later = case later of
      next : more
        | (before, (Just k, _, _) : _) <- break (isWrapped (bUnitFirsts built Map.! next) . flowOf) (remainingKeyed (Just prior) Nothing built),
          k == key -> do
            (nextBuilt, nextCursor) <- runJob (map flowOf before) next built cursor
            itemJobs key next nextBuilt nextCursor more
              (firstBuilt, firstCursor) <- runJob (map flowOf inside) job built at
              itemJobs key job firstBuilt firstCursor rest
EOF2
built=$(cat "$root"/modules/golem-typeset/src/Golem/Typeset/Flow/*.hs | grep -c -F -- '[FWrapped ' || true)
if [ "$built" != 1 ]; then
  echo "Golem.Typeset.Flow builds an FWrapped on $built lines, not only in numberFigure" >&2
  status=1
fi
exit "$status"
