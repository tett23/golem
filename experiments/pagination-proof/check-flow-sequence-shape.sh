#!/bin/sh
# Root ADR 0352: the lines of Flow/Build.hs that FlowSequence reads are each
# once there: |<> pushes the items one after the other and joins to the right
# as <> does, the units start with an empty sequence and are folded from the
# left, the flow is a list again once they are numbered, and numberTable and
# numberText read the last flows with Seq.viewr.  Every other change of
# nuFlow adds flows at its end with |<>.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that FlowSequence reads is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
import Data.Sequence qualified as Seq
(|<>) :: Seq a -> [a] -> Seq a
(|<>) = foldl' (Seq.|>)
infixr 6 |<>
      start = Numbered 0 Seq.empty Map.empty Map.empty Map.empty (Seq.fromList (deepListErrors fe widths units <> codeErrors <> internalSpacingErrors <> tocLineErrors fe units <> boxErrors fe units <> separatorErrors)) Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
      (numbered, baseSpans, baseFirsts) = foldl stepFiles (start, Map.empty, Map.empty) units
      flow = toList (nuFlow numbered)
            spaceBefore = case Seq.viewr (nuFlow nb) of
              _ Seq.:> FHeading {} -> 0
              _ Seq.:> FRuled {frBody = RuledHeading {}} -> 0
              earlier Seq.:> FSpace _ | _ Seq.:> FTable {} <- Seq.viewr earlier -> 0
              _ -> 1
      flow' = case (uStanza u, Seq.viewr (nuFlow nb)) of
        (Just i, earlier Seq.:> FStanza k' vs) | i > 0 -> earlier |<> [FStanza k' (vs <> [boxes])] <> after
        (Just i, earlier Seq.:> FBoxed bid kb ka [FStanza k' vs]) | i > 0 -> earlier |<> [FBoxed bid kb ka [FStanza k' (vs <> [boxes])]] <> after
        (Just _, _) -> nuFlow nb |<> before <> boxed [FStanza kp [boxes]] <> after
        _ -> nuFlow nb |<> before <> boxed flowOf <> after
EOF2
others=$(cat "$root"/modules/golem-typeset/src/Golem/Typeset/Flow/*.hs | grep -F -- 'nuFlow = ' | grep -v -F -e 'nuFlow = nuFlow nb |<> ' -e "nuFlow = flow', " || true)
if [ -n "$others" ]; then
  echo "Golem.Typeset.Flow changes nuFlow without |<>: $others" >&2
  status=1
fi
exit "$status"
