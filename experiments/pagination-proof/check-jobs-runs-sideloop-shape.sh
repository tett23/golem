#!/bin/sh
# Root ADR 0352: the lines of Flow/Build.hs that JobsRunsSideLoop reads are each
# once in it: the loop's figures (jobs) are the figures with an exclusion and
# no error, which are those numberFigure gives an FWrapped (the premise hall);
# and jobsFrom and itemJobs compute the flows before a figure, its inside and
# outside, and the rest of an item on remainingKeyed.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsSideLoop reads is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
      jobs = [(i, pf) | (i, (pf, [], _, _)) <- Map.toList figures, isJust (pfExclusion pf)]
      then case causalFreeFlow inp geom fe units widths jobs built of
  (units, widths, jobs, composed, _) <- runStage stages PhaseLayoutCompose forceUnits (\(units, _, _, composed, reused) -> composeCounts (piBook inp) units composed reused) (composeUnits cacheDir globalKey fe images prev)
  pure (units, widths, map fst jobs, composed, takenOver)
numberFigure fe cu i u (pf, ferrs, _, fmarks) nb = case pfExclusion pf of
  Just ex
    | null ferrs ->
          (before, atJob) = break (isWrapped ident . flowOf) (remainingKeyed prior done built)
          let inside = reverse (takeWhile (\(k, _, _) -> k == Just key) (reverse before))
              outside = take (length before - length inside) before
          ready <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf outside))
              (firstBuilt, firstCursor) <- runJob (map flowOf inside) job built at
          jobsFrom (Just lastJob) (Just key) placedBuilt placedCursor later
          (placedBuilt, placedCursor) <- runJob (retain built (map flowOf before)) job built cursor
        let rest = takeWhile (\(k, _, _) -> k == Just key) (remainingKeyed (Just prior) Nothing built)
EOF2
exit "$status"
