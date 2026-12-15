#!/bin/sh
# root ADR 0670 A1 (root_adr0670_a1_model): break the paragraphs of
# model-cases.txt with the Lean model and compare the break positions and the
# pass with those the implementation gives (test/LineBreakingSpec.hs of
# golem-layout checks the same lines against breakParagraph).
#
#   model.sh
#
# Lean is $LEAN, or lean on PATH, as for check.sh.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
lean=${LEAN:-lean}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/line-breaking-model.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

(cd "$here" && LEAN_PATH="$tmp" "$lean" -o "$tmp/LineBreakingModel.olean" LineBreakingModel.lean)
{
  cat <<'LEAN'
import LineBreakingModel
open LineBreaking

def params : Params := ⟨100, 200, 0, 10, 10000, 10000, 0, false⟩

def breakCase (name : String) (width : Int) (items : List Item) : IO Unit :=
  match Input.breakParagraph ⟨params, fun _ => width, items⟩ with
  | some b => IO.println s!"{name}|{",".intercalate (b.positions.map toString)}|{b.pass}"
  | none => IO.println s!"{name}|none|none"
LEAN
  grep -v '^#' "$here/model-cases.txt" | grep -v '^$' | awk -F'|' '{
    n = split($3, it, " "); s = ""
    for (i = 1; i <= n; i++) {
      t = it[i]; k = substr(t, 1, 1); split(substr(t, 2), v, ",")
      if (k == "B") x = ".box " (i - 1) " (" v[1] ")"
      else if (k == "G") x = ".glue (" v[1] ") (" v[2] ") (" v[3] ") .other"
      else x = ".penalty (" v[1] ") (" v[2] ") .none"
      s = s (i > 1 ? ", " : "") x
    }
    printf "#eval breakCase \"%s\" (%s) [%s]\n", $1, $2, s
  }'
} > "$tmp/Cases.lean"
(cd "$tmp" && LEAN_PATH="$tmp" "$lean" Cases.lean) > "$tmp/got"
grep -v '^#' "$here/model-cases.txt" | grep -v '^$' | awk -F'|' '{ print $1 "|" $4 "|" $5 }' > "$tmp/want"
if diff "$tmp/want" "$tmp/got"; then
  echo "ok: root_adr0670_a1_model: the model breaks $(wc -l < "$tmp/want" | tr -d ' ') paragraphs as the implementation does"
else
  echo "NG: root_adr0670_a1_model: the model and the implementation differ (- implementation, + model)" >&2
  exit 1
fi
