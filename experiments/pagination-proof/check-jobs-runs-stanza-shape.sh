#!/bin/sh
# Root ADR 0352: the lines of flow' of numberText that
# JobsRunsStanza.joinStanzas copies are each once in Flow/Build.hs: a verse
# line after the first adds its lines to the FStanza the flows end with, or
# to the FStanza alone in an FBoxed they end with, keeping that flow, and
# gives a new FStanza (boxed when the unit has a box) when they end with
# neither.  nuFlow is a Seq; FlowSequence.lean shows that Seq.viewr and |<>
# give the list that unsnoc and ++ give.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
flow=$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs
status=0
while IFS= read -r line; do
  count=$(grep -F -x -c -- "$line" "$flow" || true)
  if [ "$count" != 1 ]; then
    echo "the line that JobsRunsStanza copies is $count times in $flow: $line" >&2
    status=1
  fi
done <<'EOF2'
      flow' = case (uStanza u, Seq.viewr (nuFlow nb)) of
        (Just i, earlier Seq.:> FStanza k' vs) | i > 0 -> earlier |<> [FStanza k' (vs <> [boxes])] <> after
        (Just i, earlier Seq.:> FBoxed bid kb ka [FStanza k' vs]) | i > 0 -> earlier |<> [FBoxed bid kb ka [FStanza k' (vs <> [boxes])]] <> after
        (Just _, _) -> nuFlow nb |<> before <> boxed [FStanza kp [boxes]] <> after
EOF2
exit "$status"
