#!/bin/sh
# root ADR 0893: check the proof of the intervals taken from the round before.
#
# 1. Every module of modules.txt builds, none has a hole, and every
#    declaration depends on the axioms of Lean alone (propext,
#    Classical.choice, Quot.sound), by experiments/line-breaking-proof/check.sh.
# 2. The definitions of the model give what the functions of golem-layout that
#    they stand for give (K4 and K5 of design.md): Compare.hs makes the inputs
#    and the answers of golem-layout, Compare.lean those of the model.
#
# The project has to be built (cabal build all), for the packages of Compare.hs.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
lean=${LEAN:-lean}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/interval-reuse-proof.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

sh "$root/experiments/line-breaking-proof/check.sh" --complete "$here"

if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|native_decide|implemented_by|extern)([^A-Za-z_]|$)' "$here/Compare.lean"; then
  echo "unchecked Lean declaration in Compare.lean" >&2
  exit 1
fi
# the compiler that built the project, as in experiments/pagination-proof/check.sh
plan=${CABAL_PLAN:-$root/dist-newstyle/cache/plan.json}
compiler=$(jq -er '."compiler-id" | select(startswith("ghc-"))' "$plan")
runghc=${RUNGHC:-runghc-${compiler#ghc-}}
ghc=$(command -v "$compiler") || {
  echo "missing Cabal compiler $compiler" >&2
  exit 1
}
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages \
  -package=base -package=containers -package=mtl -package=text \
  -package-id=golem-doc-0.1.0-inplace -package-id=golem-layout-0.1.0-inplace -package-id=golem-project-0.1.0-inplace -package-id=golem-syntax-0.1.0-inplace \
  "$here/Compare.hs" "$tmp/inputs") > "$tmp/haskell"
"$lean" -o "$tmp/IntervalReuseModel.olean" "$here/IntervalReuseModel.lean"
# lean writes its errors to stdout
LEAN_PATH="$tmp" "$lean" --run "$here/Compare.lean" "$tmp/inputs" > "$tmp/lean" || {
  head -40 "$tmp/lean" >&2
  exit 1
}
diff -u "$tmp/haskell" "$tmp/lean"
# both answers of every condition are among the inputs
for taken in 0 1; do
  grep -q "^solvedBefore $taken" "$tmp/lean" || { echo "no solvedBefore that gives $taken" >&2; exit 1; }
done
echo "the $(wc -l < "$tmp/lean" | tr -d ' ') inputs give the same in IntervalReuseModel.lean and golem-layout"
