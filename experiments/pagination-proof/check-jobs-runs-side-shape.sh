#!/bin/sh
# Root ADR 0352: the lines of Flow/Build.hs that JobsRunsSide reads are each once
# in it: in free placement the paragraphs beside a figure take first ids
# after the figure's (besideFirsts), so itemOwners gives an FContinued the
# paragraph that holds its first line; and numberOther gives no flows to
# the paragraphs beside a figure, to the controls between them, and to a
# gap between them (the premise hgap of JobsRunsSide).
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsSide reads is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
  | Set.member i (cuBesideControls cu) = nb
  | Map.member i (cuBesides cu) = nb -- set beside its figure
  | Just Unit {uKind = UGap _} <- Map.lookup i (cuUnits cu),
    Map.member (i - 1) (cuBesides cu) || Map.member (i - 1) (cuFigures cu),
    Map.member (i + 1) (cuBesides cu) =
      nb -- included in the figure's side job
              [ snd (mapAccumL (\ident j -> let (c, _) = cuBesides composed Map.! j in (ident + length (cLines c), (j, ident))) (firstId + 1) (besideParagraphs unitAt besides i))
              | (i, firstId) <- Map.toList baseFirsts,
                Map.member i figures
      unitFirsts = Map.union (Map.fromList besideFirsts) baseFirsts
EOF2
exit "$status"
