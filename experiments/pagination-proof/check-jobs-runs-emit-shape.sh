#!/bin/sh
# Root ADR 0352: the lines of numberFigure, numberedLines, itemOwners and
# remainingKeyed that JobsRunsEmit copies are each once in Flow/Build.hs: a
# wrapped figure numbered at nextId with the lines beside it from
# nextId + 1 on, split at narrowCount into FWrapped and an FContinued only
# when lines are left; and each flow owned by the unit whose first id is
# the greatest at or before its first id, a flow with no ids inheriting the
# unit before it when the units before and after it share their outermost
# list item, and the key of a flow the outermost item of its owner.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsEmit copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
            (nextId', allBoxes, sets, wrappedBefore) = foldl go (nextId + 1, [], Map.empty, Map.empty) parasAt
              let (bs, set) = numberedLines fe nid (unitAt Map.! j) c (\k -> indentOf j off distance k + unitLineIndent fs (uKind (unitAt Map.! j)) k)
               in (nid + length (cLines c), boxAcc <> bs, Map.union setAcc set, Map.union gapAcc before)
            (beside, continued) = splitAt narrowCount allBoxes
              { nuNext = nextId',
                nuFlow = nuFlow nb |<> [FWrapped nextId extent (unitLabel u) fmarks beside] <> [FContinued (maybe defaultKeep (\(j, _, _) -> keepOf (unitAt Map.! j)) (listToMaybe (reverse paras))) continued | not (null continued)],
      ids = [nextId .. nextId + length ls - 1]
      boxes = [LineBox lid [NoteBody key (length nls) | (key, nls) <- Map.findWithDefault [] k noteLines] (if k == 0 && cItemStart c == 0 then unitLabel u else []) (Map.findWithDefault [] k marksOf) (lineReach fe l) | (k, (lid, l)) <- zip [0 ..] (zip ids ls)]
      let keyed = [(u >>= listToMaybe . itemPaths, u, f) | (u, f) <- itemOwners units (bUnitFirsts built) (bFlow built)]
EOF2
# itemOwners, whole: the lines it is made of, in order, and nothing else.
expected='itemOwners units firsts flows = annotated
  where
    owners = Map.fromList [(leading, u) | (i, u) <- units, Just leading <- [Map.lookup i firsts]]
    owner f = listToMaybe (flowSlotIds f) >>= \ident -> snd <$> Map.lookupLE ident owners
    raw = [(owner f, f) | f <- flows]
    (_, future) = mapAccumR (\next (u, f) -> (u <|> next, (u, next, f))) Nothing raw
    (_, annotated) = mapAccumL fill Nothing future
    fill previous (u, next, f) =
      let inherited = do
            before <- previous
            after <- next
            leading <- listToMaybe (itemPaths before)
            following <- listToMaybe (itemPaths after)
            if leading == following then Just before else Nothing
       in (u <|> previous, (u <|> inherited, f))'
actual=$(sed -n '/^itemOwners units firsts flows = annotated$/,/^$/p' "$flow" | sed '/^$/d')
if [ "$actual" != "$expected" ]; then
  echo "itemOwners in $flow is not the one JobsRunsEmit copies" >&2
  status=1
fi
exit "$status"
