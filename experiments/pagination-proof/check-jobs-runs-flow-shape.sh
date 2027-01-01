#!/bin/sh
# Root ADR 0352: the lines of numberComposedFlow, numberFigure and
# causalFreeFlow that JobsRunsFlow copies for the flows between the figures
# (remainingKeyed, the break of jobsFrom and itemJobs, the flows of a list
# item, and a wrapped figure's flows) are each once in Flow/Build.hs.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsFlow copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
      (numbered, baseSpans, baseFirsts) = foldl stepFiles (start, Map.empty, Map.empty) units
                nuFlow = nuFlow nb |<> [FWrapped nextId extent (unitLabel u) fmarks beside] <> [FContinued (maybe defaultKeep (\(j, _, _) -> keepOf (unitAt Map.! j)) (listToMaybe (reverse paras))) continued | not (null continued)],
          afterPrior = case prior >>= (`Map.lookup` bUnitFirsts built) of
            Nothing -> keyed
            Just ident -> case dropWhile (\(_, _, f) -> not (isWrapped ident f)) keyed of
              _ : (_, _, FContinued {}) : rest -> rest
              _ : rest -> rest
       in maybe afterPrior (\key -> dropWhile (\(k, _, _) -> k == Just key) afterPrior) done
    isWrapped ident = \case FWrapped {fwId = candidate} -> ident == candidate; _ -> False
          (before, atJob) = break (isWrapped ident . flowOf) (remainingKeyed prior done built)
          let inside = reverse (takeWhile (\(k, _, _) -> k == Just key) (reverse before))
              outside = take (length before - length inside) before
        let rest = takeWhile (\(k, _, _) -> k == Just key) (remainingKeyed (Just prior) Nothing built)
EOF2
exit "$status"
