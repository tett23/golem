#!/bin/sh
# Tests of check.sh on the fixtures (root ADR 0670 テスト設計).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
check=$here/check.sh
tmp=$(mktemp -d "${TMPDIR:-/tmp}/line-breaking-proof-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
fails=0
ok() { echo "ok: $1"; }
ng() { echo "NG: $1" >&2; fails=$((fails + 1)); }
has() { grep -Fqx "$1" "$2"; }

# root_adr0670_i2_closure: a hole two levels down and a hole in an unused
# lemma are found; comments and strings are not holes; the first stage allows
# the holes and the complete check does not.
name=root_adr0670_i2_closure
if sh "$check" "$here/fixtures/closure" > "$tmp/closure" 2> "$tmp/closure.err"; then
  ok "$name: the first stage allows holes"
else
  ng "$name: the first stage allows holes"
fi
for line in \
  "hole Closure.lean:5 Fx.L1_leaf" \
  "hole Closure.lean:11 Fx.L3_unused" \
  "infected Fx.L1_leaf direct" \
  "infected Fx.L2_mid via Fx.L2_mid -> Fx.L1_leaf" \
  "infected Fx.C1_top via Fx.C1_top -> Fx.L2_mid -> Fx.L1_leaf" \
  "infected Fx.L3_unused direct"; do
  if has "$line" "$tmp/closure"; then ok "$name: $line"; else ng "$name: $line"; fi
done
if [ "$(grep -c '^hole ' "$tmp/closure")" = 2 ]; then
  ok "$name: no hole in comments or strings"
else
  ng "$name: no hole in comments or strings"
fi
if grep -q 'C2_done' "$tmp/closure"; then
  ng "$name: a declaration without holes is not infected"
else
  ok "$name: a declaration without holes is not infected"
fi
if sh "$check" --complete "$here/fixtures/closure" > /dev/null 2>&1; then
  ng "$name: the complete check fails on holes"
else
  ok "$name: the complete check fails on holes"
fi

# root_adr0670_i2_closure: an unapproved axiom in place of a lemma fails in
# both stages.
if sh "$check" "$here/fixtures/axiom" > /dev/null 2> "$tmp/axiom.err"; then
  ng "$name: an unapproved axiom fails"
else
  if has "unapproved axiom Stand.L1_assumed in Stand.C1_uses" "$tmp/axiom.err"; then
    ok "$name: an unapproved axiom fails"
  else
    ng "$name: an unapproved axiom fails"
  fi
fi

# A module that does not build, and the modules that import it, are
# unchecked; the others are still checked.
name=root_adr0670_unchecked
if sh "$check" "$here/fixtures/broken" > "$tmp/broken" 2> /dev/null; then
  ng "$name: a module that does not build fails"
else
  ok "$name: a module that does not build fails"
fi
for line in "unchecked Broken did not build" "unchecked User imports Broken"; do
  if has "$line" "$tmp/broken"; then ok "$name: $line"; else ng "$name: $line"; fi
done
if grep -q '^unchecked Other' "$tmp/broken"; then
  ng "$name: a module beside it is checked"
else
  ok "$name: a module beside it is checked"
fi

# root_adr0670_i1_statement: the approved design passes; a changed premise, a
# changed definition and an unplanned dependency each fail until approved.txt
# records a new approval.
name=root_adr0670_i1_statement
variant() {
  rm -rf "$tmp/$1"
  cp -R "$here/fixtures/statement" "$tmp/$1"
  if [ -n "$2" ]; then
    sed "$2" "$here/fixtures/statement/Design.lean" > "$tmp/$1/Design.lean"
  fi
}
variant same ""
if sh "$check" "$tmp/same" > "$tmp/same.out" 2>&1 \
  && has "uses St.C1_top St.L1_double" "$tmp/same.out"; then
  ok "$name: the approved design passes"
else
  ng "$name: the approved design passes"
fi
for v in \
  "premise|s/(h : 0 < n)/(h : 1 < n)/|unapproved statement St.C1_top" \
  "definition|s/:= n + n$/:= n + n + 0/|unapproved definition St.double" \
  "edge|s/  rw \[L1_double\]/  rw [L1_double, ← L2_unused (2 * n)]/|unplanned dependency St.L2_unused -> St.C1_top"; do
  label=${v%%|*}
  rest=${v#*|}
  expr=${rest%%|*}
  want=${rest#*|}
  variant "$label" "$expr"
  if sh "$check" "$tmp/$label" > /dev/null 2> "$tmp/$label.err"; then
    ng "$name: a changed $label fails"
  elif has "$want" "$tmp/$label.err"; then
    ok "$name: a changed $label fails"
  else
    ng "$name: a changed $label fails"
  fi
done
# a new approval of the changed definition records it, and the check passes
{
  grep '^#' "$tmp/definition/approved.txt"
  sh "$check" --design "$tmp/definition"
  grep '^edge ' "$tmp/definition/approved.txt"
} > "$tmp/approved.txt"
mv "$tmp/approved.txt" "$tmp/definition/approved.txt"
if sh "$check" "$tmp/definition" > /dev/null 2>&1; then
  ok "$name: the check passes after a new approval"
else
  ng "$name: the check passes after a new approval"
fi

[ "$fails" -eq 0 ] || { echo "$fails failed" >&2; exit 1; }
