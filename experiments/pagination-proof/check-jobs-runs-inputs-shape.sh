#!/bin/sh
# Root ADR 0352: the lines of causalFreeFlow and paragraph that
# JobsRunsInputs copies are each once in Flow/Build.hs: the loop reads the item of
# a figure only when it retains, of the first flow at the figure's FWrapped;
# itemJobs takes the next figure into the item when the first flow at its
# FWrapped is under the item; the retention is markBookParts when it
# retains, the flows otherwise; and paragraph stores the committed lines
# and those composed for the part, countBefore the committed ones.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsInputs copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
    retaining = keepUnit /= KeepColumn
    retain built = if retaining then markBookParts keepUnit units (bUnitFirsts built) else id
    isWrapped ident = \case FWrapped {fwId = candidate} -> ident == candidate; _ -> False
          (before, atJob) = break (isWrapped ident . flowOf) (remainingKeyed prior done built)
      case [key | retaining, (Just key, _, _) <- take 1 atJob] of
        | (before, (Just k, _, _) : _) <- break (isWrapped (bUnitFirsts built Map.! next) . flowOf) (remainingKeyed (Just prior) Nothing built),
          k == key -> do
          let countBefore = length committed
              combined = source {cLines = committed <> cLines tailComposed, cBreakPositions = breaks <> cBreakPositions tailComposed, cItemStart = 0, cReflowed = True, cActualIndents = Just (indents <> tailIndents)}
EOF2
# markBookParts, whole: the lines it is made of, in order, and nothing else.
expected='markBookParts unit units firsts flows = special (wrapLists 0 annotated)
  where
    owners = Map.fromList [(leading, u) | (i, u) <- units, Just leading <- [Map.lookup i firsts]]
    owner f = listToMaybe (flowSlotIds f) >>= \ident -> snd <$> Map.lookupLE ident owners
    paths = itemPaths
    key depth (u, _) = u >>= (listToMaybe . drop depth . paths)
    annotated = itemOwners units firsts flows
    wrapLists _ [] = []
    wrapLists depth allFlows@(leading : _) = case key depth leading of
      Just wanted ->
        let (inside, rest) = span ((== Just wanted) . key depth) allFlows
            body = special (wrapLists (depth + 1) inside)
            source = maybe (mkSpan (fst wanted) 0 0) uSpan (fst leading)
         in retained source "リスト項目" (concatMap flowSlotIds body) body : wrapLists depth rest
      Nothing ->
        let (plain, rest) = span (isNothing . key depth) allFlows
         in map snd plain <> wrapLists depth rest
    retained = FBookPart unit
    sourceOf f = case owner f of
      Just u -> case uKind u of
        UTerm _ -> maybe (uSpan u) inlineSpan (listToMaybe (uInlines u))
        _ -> uSpan u
      Nothing -> mkSpan (FileId 0) 0 0
    defKey f = do
      u <- owner f
      n <- listToMaybe [i | (i, Frame _ FDefItem _) <- zip [0 ..] (uFrames u)]
      pure (spanFile (uSpan u), take (n + 1) (uFrames u))
    isTerm FDefTerm {} = True
    isTerm _ = False
    special [] = []
    special allFlows@(leading@FDefTerm {} : _) =
      let (terms, following) = span (\f -> isTerm f && defKey f == defKey leading) allFlows
          (controls, material) = span (null . flowSlotIds) following
          (description0, rest) = case material of
            next : more | not (isTerm next) && defKey next == defKey leading -> ([next], more)
            _ -> ([], material)
          description = special description0
          body = terms <> controls <> description
          firstIds = case description of
            [FBookPart _ _ _ keptIds _] -> keptIds
            _ -> take 1 (concatMap flowSlotIds description)
          ids = concatMap flowSlotIds terms <> firstIds
       in retained (sourceOf leading) "定義用語と説明" ids body : special rest
    special (f@FTable {ftHeader = header, ftRows = rows, ftCaption = caption, ftCaptionBelow = below} : rest) =
      let ids = map lbId ((if below then [] else caption) <> header <> concat (take 1 rows))
       in retained (sourceOf f) "表の見出しと最初の行" ids [f] : special rest
    special (FBoxed i before after body : rest) = FBoxed i before after (special body) : special rest
    special (f : rest) = f : special rest'
actual=$(sed -n '/^markBookParts unit units firsts flows = special (wrapLists 0 annotated)$/,/^$/p' "$flow" | sed '/^$/d')
if [ "$actual" != "$expected" ]; then
  echo "markBookParts in $flow is not the one JobsRunsInputs copies" >&2
  status=1
fi
exit "$status"
