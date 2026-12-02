#!/bin/sh
# Root ADR 0352: the decisions of causalFreeFlow's jobsFrom and itemJobs that
# JobsRunsDecide copies (jobsFromK, itemJobsK) are in Flow/Build.hs as copied:
# remainingKeyed keys each flow by the outermost item of its owner in
# itemOwners; jobsFrom reads the item of the first flow at the figure's
# FWrapped in the flows remainingKeyed leaves after prior and done, only
# when it retains, and goes on after a list item from its last figure and
# the item; itemJobs takes the next figure into the item when the first
# flow at its FWrapped after prior is under the item.  The whole of the
# loop, from remainingKeyed to the end of itemJobs, is compared.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
expected=$(cat <<'EOF2'
    -- each flow with its outermost list item; after a finished item, what follows it
    remainingKeyed prior done built =
      let keyed = [(u >>= listToMaybe . itemPaths, u, f) | (u, f) <- itemOwners units (bUnitFirsts built) (bFlow built)]
          afterPrior = case prior >>= (`Map.lookup` bUnitFirsts built) of
            Nothing -> keyed
            Just ident -> case dropWhile (\(_, _, f) -> not (isWrapped ident f)) keyed of
              [] -> []
              _ : (_, _, FContinued {}) : rest -> rest
              _ : rest -> rest
       in maybe afterPrior (\key -> dropWhile (\(k, _, _) -> k == Just key) afterPrior) done
    flowOf (_, _, f) = f
    isWrapped ident = \case FWrapped {fwId = candidate} -> ident == candidate; _ -> False
    jobsFrom prior done built cursor [] = do
      finalCursor <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf (remainingKeyed prior done built)))
      Right built {bFreePages = Just (Right (finishPhysicalCursor (settings built) finalCursor))}
    jobsFrom prior done built cursor (job : rest) = do
      let ident = bUnitFirsts built Map.! job
          (before, atJob) = break (isWrapped ident . flowOf) (remainingKeyed prior done built)
      case [key | retaining, (Just key, _, _) <- take 1 atJob] of
        key : _ -> do
          -- the figure is in a list item: the whole item is composed again at each trial cursor
          let inside = reverse (takeWhile (\(k, _, _) -> k == Just key) (reverse before))
              outside = take (length before - length inside) before
              source = case [uSpan u | (_, Just u, _) <- inside <> atJob] of
                sp : _ -> sp
                [] -> mkSpan (fst key) 0 0
          ready <- stepPhysicalCursor (settings built) cursor (retain built (map flowOf outside))
          ((placedBuilt, lastJob, later), placedCursor) <-
            retainPhysicalPart (settings built) keepUnit source "リスト項目" ready $ \at -> do
              (firstBuilt, firstCursor) <- runJob (map flowOf inside) job built at
              itemJobs key job firstBuilt firstCursor rest
          jobsFrom (Just lastJob) (Just key) placedBuilt placedCursor later
        [] -> do
          (placedBuilt, placedCursor) <- runJob (retain built (map flowOf before)) job built cursor
          jobsFrom (Just job) Nothing placedBuilt placedCursor rest
    -- the later figures of the same item, then the rest of the item
    itemJobs key prior built cursor later = case later of
      next : more
        | (before, (Just k, _, _) : _) <- break (isWrapped (bUnitFirsts built Map.! next) . flowOf) (remainingKeyed (Just prior) Nothing built),
          k == key -> do
            (nextBuilt, nextCursor) <- runJob (map flowOf before) next built cursor
            itemJobs key next nextBuilt nextCursor more
      _ -> do
        let rest = takeWhile (\(k, _, _) -> k == Just key) (remainingKeyed (Just prior) Nothing built)
            ids = concat [flowSlotIds f | (Just k, _, f) <- remainingKeyed Nothing Nothing built, k == key]
        final <- stepPhysicalCursor (settings built) cursor (map flowOf rest)
        Right ((built, prior, later), ids, final)
EOF2
)
actual=$(sed -n '/^    -- each flow with its outermost list item; after a finished item, what follows it$/,/^        Right ((built, prior, later), ids, final)$/p' "$flow")
if [ "$actual" != "$expected" ]; then
  echo "the loop of causalFreeFlow in $flow is not the one JobsRunsDecide copies" >&2
  exit 1
fi
