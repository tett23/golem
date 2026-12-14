#!/bin/sh
# Root ADR 0352: the lines of the modules of Golem.Typeset.Flow
# (Flow/*.hs) that JobsRunsBeside reads: besideParagraphs takes the keys of
# beside from the unit after the figure, passes over the units
# besideControlFlow gives flows and ends at anything else; numberFigure sets beside a wrapped figure the paragraphs
# of besideRows, which are those of besideParagraphs, and its FContinued has
# their lines past narrowCount; numberUnit numbers every unit that is not a
# table by numberOther and headingAndTocLines, which adds no flow;
# numberOther gives no flow to a unit of cuBesides nor to one of
# cuBesideControls, which in free placement are the controls between a
# figure of jobs and its last paragraph.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
dir=$root/modules/golem-typeset/src/Golem/Typeset/Flow
flow=$(mktemp)
trap 'rm -f "$flow"' EXIT
cat "$dir"/*.hs > "$flow"
status=0
# A guard such as "| otherwise = []" occurs in unrelated functions.
# Compare the full definition, including the order of its guards.
beside=$(awk '
  /^[^[:space:]]/ { in_definition = /^besideParagraphs .*=/ }
  in_definition { print }
' "$dir/Frames.hs")
expected='besideParagraphs units beside = go . (+ 1)
  where
    go j
      | Map.member j beside = j : go (j + 1)
      | Just u <- Map.lookup j units, isJust (besideControlFlow u) = go (j + 1)
      | otherwise = []'
if [ "$beside" != "$expected" ]; then
  echo "JobsRunsBeside does not match besideParagraphs in $dir/Frames.hs" >&2
  status=1
fi
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsBeside reads is $count times in $dir/*.hs: $line" >&2
    status=1
  fi
done <<'EOF2'
besideRows fe cu i = snd (mapAccumL step (i, 0) paras)
    paras = [(j, c, off) | j <- besideParagraphs unitAt besides i, let (c, off) = besides Map.! j]
            parasAt = besideRows fe cu i
            (nextId', allBoxes, sets, wrappedBefore) = foldl go (nextId + 1, [], Map.empty, Map.empty) parasAt
            (beside, continued) = splitAt narrowCount allBoxes
numberUnit fe cu nb (i, u) = case uKind u of
  UTable t -> maybe nb (\r -> numberTable fe u t r nb) (Map.lookup i (cuTables cu))
  _ -> headingAndTocLines (pgFontSize (feGeom fe)) cu (nuNext nb) i u (numberOther fe cu nb (i, u))
numberOther fe cu nb (i, u)
  | Set.member i (cuBesideControls cu) = nb
  | Map.member i (cuBesides cu) = nb -- set beside its figure
  let ownedControls =
          then Set.empty
              [k | (i, _) <- jobs, let paras = besideParagraphs unitAt besides i, lastPara <- maybe [] pure (listToMaybe (reverse paras)), k <- [i + 1 .. lastPara - 1], Just u <- [Map.lookup k unitAt], isJust (besideControlFlow u)]
      composed = ComposedUnits unitAt besides figures singles tables (codeBlocksOf fe units) ownedControls
EOF2
# numberOther's two guards come first, right after its head
guards=$(awk '/^numberOther fe cu nb \(i, u\)$/ { getline a; getline b; print a; print b; exit }' "$flow")
expected='  | Set.member i (cuBesideControls cu) = nb
  | Map.member i (cuBesides cu) = nb -- set beside its figure'
if [ "$guards" != "$expected" ]; then
  echo "numberOther does not start with the guards of cuBesideControls and cuBesides" >&2
  status=1
fi
# ownedControls is empty unless in free placement
owned=$(awk '/^  let ownedControls =$/ { getline a; getline b; print a; print b; exit }' "$flow")
expected='        if not free
          then Set.empty'
if [ "$owned" != "$expected" ]; then
  echo "ownedControls is not empty only in free placement" >&2
  status=1
fi
# headingAndTocLines adds no flow
flows=$(awk '/^headingAndTocLines ::/ { on = 1 } on && /^$/ { exit } on && /nuFlow/ { n++ } END { print n + 0 }' "$flow")
if [ "$flows" != 0 ]; then
  echo "headingAndTocLines changes nuFlow on $flows lines" >&2
  status=1
fi
# the seventh field of ComposedUnits, which composed gives ownedControls, is cuBesideControls
fields=$(awk '/^data ComposedUnits = ComposedUnits$/ { on = 1; next } on && /^  }$/ { exit } on { if (match($0, /cu[A-Za-z]+ ::/)) printf "%s ", substr($0, RSTART, RLENGTH - 3) }' "$flow")
if [ "$fields" != "cuUnits cuBesides cuFigures cuSingles cuTables cuCodeBlocks cuBesideControls " ]; then
  echo "the fields of ComposedUnits are not in the order JobsRunsBeside reads: $fields" >&2
  status=1
fi
exit "$status"
