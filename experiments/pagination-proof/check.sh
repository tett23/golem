#!/bin/sh
# Golem ADR 0352: every Alloy command must have a Lean counterpart.
set -eu

root=$(cd "$(dirname "$0")/../.." && pwd)
model=$root/docs/golem-layout/models/pagination.als
expected=$root/docs/golem-layout/models/expected.txt
nightly=$root/docs/golem-layout/models/nightly.txt
proof=$root/experiments/pagination-proof/Pagination.lean
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

sed -n 's/^run[[:space:]][[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\).*/\1/p' "$model" | sort > "$tmp/model"
awk '$1 !~ /^#/ && NF { print $1 }' "$expected" "$nightly" | sort > "$tmp/listed"
diff -u "$tmp/model" "$tmp/listed"
[ "$(wc -l < "$tmp/model" | tr -d ' ')" -eq 42 ]
[ -f "$proof" ] || { echo "missing Lean proof: $proof" >&2; exit 1; }

# Theorem names carry the invariant number of root ADR 0352 (for example
# I3_someFits); a command matches a theorem whose name is the command name
# after that prefix.
theorems() {
  sed -n "s/^theorem[[:space:]][[:space:]]*I[0-9][0-9]*_\([A-Za-z0-9_]*\).*/\1/p" "$1" | sort -u
}
theorems "$proof" > "$tmp/theorems"

missing=0
while IFS= read -r name; do
  grep -Fqx "$name" "$tmp/theorems" || {
    echo "missing Lean counterpart: $name" >&2
    missing=$((missing + 1))
  }
done < "$tmp/model"
if [ "$missing" -gt 0 ]; then
  echo "$missing of 42 Alloy commands lack a Lean counterpart" >&2
  exit 1
fi

# Every command is also stated on the transcribed predicates, in namespace
# Alloy.
transcribed='someFits noneMeetsAll noneMeetsAllButGreedy greedyOrphan greedyWidow
greedyKeepHeading greedyFigure orphanEmpty widowEmpty keepHeadingEmpty orphanWidow
keepHeadingOrphan keepHeadingWidow keepHeadingFigure figureOrder figureEmpty tallFigure
strictAfterHeadings relaxedAfterHeadings rectoKept rectoEnds keep21 decidedSome
waitingBlankSome waitingBlankNone waitingBlankAllButGreedy blankFigureOrder
blankBeforeWaiting25 blankRules25
needSpaceSome needSpaceAllButGreedy needFigure needGreedy needMoreSome needMore27
needMoreSpace46 needMoreSpace46Here keepNone keepDefaultDiffers keepAllSome
needSpaceNone needMoreNone'
sed -n '/^namespace Alloy$/,/^end Alloy$/p' "$proof" > "$tmp/alloy"
theorems "$tmp/alloy" > "$tmp/alloy-theorems"
for name in $transcribed; do
  grep -Fqx "$name" "$tmp/alloy-theorems" || {
    echo "missing transcribed Lean counterpart: Alloy.$name" >&2
    missing=$((missing + 1))
  }
done
if [ "$missing" -gt 0 ]; then
  echo "$missing transcribed commands lack a Lean counterpart" >&2
  exit 1
fi

if grep -En '(^|[^A-Za-z])(sorry|admit|axiom)([^A-Za-z]|$)' "$proof"; then
  echo "unproved Lean declaration" >&2
  exit 1
fi

lean=${LEAN:-lean}
# Match the compiler that built the project instead of the system default.
# CABAL_PLAN and RUNGHC follow the parser proof exporter's overrides.
plan=${CABAL_PLAN:-$root/dist-newstyle/cache/plan.json}
compiler=$(jq -er '."compiler-id" | select(startswith("ghc-"))' "$plan")
runghc=${RUNGHC:-runghc-${compiler#ghc-}}
ghc=$(command -v "$compiler") || {
  echo "missing Cabal compiler $compiler" >&2
  exit 1
}
command -v "$runghc" >/dev/null || {
  echo "missing $runghc for Cabal compiler $compiler" >&2
  exit 1
}
echo "checking pagination with $compiler and $runghc"

# Support.hs imports libraries directly.  Cabal's project environment
# can register them as hidden, so expose the in-place package IDs just
# as the standalone layout checks below do.  This also prevents picking
# an installed copy of a library from another checkout.
driverCheck() {
  cabal exec -v0 -- "$runghc" -f "$ghc" --ghc-arg=-XGHC2021 --ghc-arg=-XLambdaCase \
    --ghc-arg=-XOverloadedStrings --ghc-arg=-XDerivingStrategies --ghc-arg=-imodules/golem-driver/test \
    -package-id=golem-assemble-0.1.0-inplace -package-id=golem-bibliography-0.1.0-inplace \
    -package-id=golem-doc-0.1.0-inplace -package-id=golem-driver-0.1.0-inplace \
    -package-id=golem-layout-0.1.0-inplace -package-id=golem-layout-spec-0.1.0-inplace \
    -package-id=golem-length-0.1.0-inplace -package-id=golem-pdf-0.1.0-inplace \
    -package-id=golem-project-0.1.0-inplace -package-id=golem-syntax-0.1.0-inplace \
    -package-id=golem-test-support-0.1.0-inplace -package-id=golem-typeset-0.1.0-inplace \
    -package-id=golem-unicode-0.1.0-inplace "$@"
}

"$lean" -o "$tmp/Pagination.olean" "$proof"

# The free placement of root ADR 0397 (Paginate/Physical.hs): every
# definition must be total and every theorem proved.  It is checked in the
# background, beside Whole.lean, as the separators below need it.
physical=$root/experiments/pagination-proof/Physical.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$physical"; then
  echo "unproved or unchecked Lean declaration in $physical" >&2
  exit 1
fi
"$lean" -o "$tmp/Physical.olean" "$physical" &
physicalPid=$!

# The whole pagination of the grid mode: every definition must be total
# and every theorem proved.
whole=$root/experiments/pagination-proof/Whole.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$whole"; then
  echo "unproved or unchecked Lean declaration in $whole" >&2
  exit 1
fi
"$lean" -o "$tmp/Whole.olean" "$whole"
echo "the whole pagination model is total and its theorems are proved"

# The footnote lines of the grid mode, note by note (WholeNotes.lean):
# every theorem proved.
wholeNotes=$root/experiments/pagination-proof/WholeNotes.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wholeNotes"; then
  echo "unproved or unchecked Lean declaration in $wholeNotes" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/WholeNotes.olean" "$wholeNotes"
echo "every footnote line of the grid mode is placed once, note by note"

# The order of the footnote lines of the grid mode (root ADR 0444 I1,
# WholeOrder.lean): every theorem proved.  It is checked in the background
# and waited for at the end.
wholeOrder=$root/experiments/pagination-proof/WholeOrder.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wholeOrder"; then
  echo "unproved or unchecked Lean declaration in $wholeOrder" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" "$wholeOrder" > "$tmp/whole-order" 2>&1 &
wholeOrderPid=$!

# The rules of the ruled blocks of the grid mode (WholeRules.lean): every
# theorem proved.  It is checked in the background and waited for at the
# end.
wholeRules=$root/experiments/pagination-proof/WholeRules.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wholeRules"; then
  echo "unproved or unchecked Lean declaration in $wholeRules" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" "$wholeRules" > "$tmp/whole-rules" 2>&1 &
wholeRulesPid=$!

# The separators of root ADR 0398 on the flows of Whole.lean: every
# definition must be total and every theorem proved.  The manuscripts of
# SeparatorBoundary.hs are laid out by golem-typeset in the background,
# to be compared below.
separator=$root/experiments/pagination-proof/Separator.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$separator"; then
  echo "unproved or unchecked Lean declaration in $separator" >&2
  exit 1
fi
(cd "$root" && LEAN_PATH="$tmp" "$lean" -o "$tmp/Separator.olean" "$separator")
echo "the separator flows are total and their theorems are proved"
# Where the ids of the slots the text leaves out come from in the grid
# mode (WholeSlots.lean).
wholeSlots=$root/experiments/pagination-proof/WholeSlots.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wholeSlots"; then
  echo "unproved or unchecked Lean declaration in $wholeSlots" >&2
  exit 1
fi
(cd "$root" && LEAN_PATH="$tmp" "$lean" "$wholeSlots")
echo "the slots the text leaves out hold ids of the manuscript in the grid mode"
# The manuscripts in the ten modes of SeparatorBoundary.hs: the grid and
# the free placement, without and with boxes, ruled blocks and items of
# lists, with a no-break after the paragraph a separator is held with, and
# with code blocks, whose slots print the ids of their rows, and with
# one-line paragraph keeps that distinguish a one-line separator hold
# from an incorrect two-line hold.
modes='grid free blocks blocks-free holds holds-free code code-free split split-free'
separatorPids=
for mode in $modes; do
  case $mode in
    grid) args= ;;
    free) args=free ;;
    blocks) args=blocks ;;
    blocks-free) args='blocks free' ;;
    holds) args=holds ;;
    holds-free) args='holds free' ;;
    code) args=code ;;
    code-free) args='code free' ;;
    split) args=split ;;
    split-free) args='split free' ;;
  esac
  # shellcheck disable=SC2086
  (cd "$root" && driverCheck experiments/pagination-proof/SeparatorBoundary.hs $args) > "$tmp/separator-haskell-$mode" &
  separatorPids="$separatorPids $!"
done

# The boundary inputs of boundaryTableTests on Whole.lean's paginate,
# evaluated under the Env of Paginate/Decide.hs, against golem-layout's
# paginate (root ADR 0352). Boundary.lean is evaluated, not proved, so it
# may use partial; it must not decide anything by native code.
boundary=$root/experiments/pagination-proof/Boundary.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|native_decide|implemented_by|extern)([^A-Za-z_]|$)' "$boundary"; then
  echo "unchecked Lean declaration in $boundary" >&2
  exit 1
fi
# The inputs are evaluated in four parts side by side, in order.
parts=4
pids=
part=0
while [ "$part" -lt "$parts" ]; do
  LEAN_PATH="$tmp" "$lean" --run "$boundary" "$part" "$parts" > "$tmp/boundary-lean.$part" &
  pids="$pids $!"
  part=$((part + 1))
done
for pid in $pids; do
  wait "$pid"
done
part=0
: > "$tmp/boundary-lean"
while [ "$part" -lt "$parts" ]; do
  cat "$tmp/boundary-lean.$part" >> "$tmp/boundary-lean"
  part=$((part + 1))
done
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages -package=base \
  -package-id=golem-layout-0.1.0-inplace -package-id=golem-syntax-0.1.0-inplace -package-id=golem-length-0.1.0-inplace \
  experiments/pagination-proof/Boundary.hs) > "$tmp/boundary-haskell"
diff -u "$tmp/boundary-haskell" "$tmp/boundary-lean"
inputs=$(grep -c '^[0-9]' "$tmp/boundary-lean")
echo "the $inputs boundary inputs give the same pages in Whole.lean and golem-layout"

# The manuscripts of SeparatorBoundary.hs on the flows Separator.lean
# makes, Whole.lean's paginate and the G07134 of Separator.lean, against
# golem-typeset's layoutPdf (root ADR 0352, root ADR 0398).
# SeparatorBoundary.lean is evaluated, not proved; it imports
# Boundary.lean for its Env and prints by #eval, as main is Boundary.lean's.
sboundary=$root/experiments/pagination-proof/SeparatorBoundary.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|native_decide|implemented_by|extern)([^A-Za-z_]|$)' "$sboundary"; then
  echo "unchecked Lean declaration in $sboundary" >&2
  exit 1
fi
(cd "$root" && LEAN_PATH="$tmp" "$lean" -o "$tmp/Boundary.olean" "$boundary")
# The separators in the free placement (SeparatorPhysical.lean) and next
# to boxes, ruled blocks and book parts (SeparatorBlocks.lean): every
# definition must be total and every theorem proved.
wait "$physicalPid"
for model in SeparatorBlocks SeparatorPhysical; do
  file=$root/experiments/pagination-proof/$model.lean
  if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$file"; then
    echo "unproved or unchecked Lean declaration in $file" >&2
    exit 1
  fi
  (cd "$root" && LEAN_PATH="$tmp" "$lean" -o "$tmp/$model.olean" "$file")
done
echo "the separator flows of the free placement and next to boxes, ruled blocks and book parts are total and their theorems are proved"
leanPids=
for mode in $modes; do
  (cd "$root" && SEPARATOR_MODE=${mode#grid} LEAN_PATH="$tmp" "$lean" "$sboundary") > "$tmp/separator-lean-$mode" &
  leanPids="$leanPids $!"
done
for pid in $separatorPids $leanPids; do
  wait "$pid"
done
for mode in $modes; do
  diff -u "$tmp/separator-haskell-$mode" "$tmp/separator-lean-$mode"
  manuscripts=$(grep -c '^[0-9]' "$tmp/separator-lean-$mode")
  echo "the $manuscripts manuscripts ($mode) with separators give the same pages and G07134 in the Lean models and golem-typeset"
done

echo "the free placement model is total and its theorems are proved"

# The footnote lines of the free placement, note by note (PhysicalNotes.lean).
physicalNotes=$root/experiments/pagination-proof/PhysicalNotes.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$physicalNotes"; then
  echo "unproved or unchecked Lean declaration in $physicalNotes" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PhysicalNotes.olean" "$physicalNotes"
echo "every footnote line of the free placement is placed once, note by note"

# The premise drainOk of drainCarry at the end of the free placement
# (PhysicalDrain.lean).
physicalDrain=$root/experiments/pagination-proof/PhysicalDrain.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$physicalDrain"; then
  echo "unproved or unchecked Lean declaration in $physicalDrain" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" "$physicalDrain"
echo "drainOk holds at the last drainCarry of the free placement"

# The exclusion is created at the cursor and remains behind it.  In
# particular, trialWrapRest_putLine's next-column premise is derived
# from the cursor position, not assumed as a conclusion.
wrapPosition=$root/experiments/pagination-proof/WrapPosition.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wrapPosition"; then
  echo "unproved or unchecked Lean declaration in $wrapPosition" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/WrapPosition.olean" "$wrapPosition"
echo "a wrap is outside the next column after beginWrap and successful forward parts"

wrapCalls=$root/experiments/pagination-proof/WrapCalls.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wrapCalls"; then
  echo "unproved or unchecked Lean declaration in $wrapCalls" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-wrap-call-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/WrapCalls.olean" "$wrapCalls"
echo "every recursive parts entry preserves its wrap position and nonempty active column"

wrapVerses=$root/experiments/pagination-proof/WrapVerses.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wrapVerses"; then
  echo "unproved or unchecked Lean declaration in $wrapVerses" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-wrap-verse-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/WrapVerses.olean" "$wrapVerses"
echo "every recursive verse trial entry and returned snapshot preserves its wrap readiness"

# Only the arithmetic component of the retry's first-ID premise is
# proved here; the connection to the complete rebuild/parts model remains.
causalFirstIds=$root/experiments/pagination-proof/CausalFirstIds.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$causalFirstIds"; then
  echo "unproved or unchecked Lean declaration in $causalFirstIds" >&2
  exit 1
fi
"$lean" -o "$tmp/CausalFirstIds.olean" "$causalFirstIds"
echo "the arithmetic first-ID scan preserves the current unit's ID under rebreaking"

# Model the owning figure's contribution and the following beside scan.
builtFirstIds=$root/experiments/pagination-proof/BuiltFirstIds.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$builtFirstIds"; then
  echo "unproved or unchecked Lean declaration in $builtFirstIds" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BuiltFirstIds.olean" "$builtFirstIds" > "$tmp/built-first-ids"
printf '%s\n' true > "$tmp/built-first-ids-expected"
diff -u "$tmp/built-first-ids-expected" "$tmp/built-first-ids"
echo "root ADR 0352 I5: two-pass owner and beside numbering preserves the rebroken paragraph's first ID; 648 boundaries and 2 counterchecks pass"

# Retain the composed row payload as well as the existing Physical ID list.
numberedPayload=$root/experiments/pagination-proof/NumberedPayload.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberedPayload"; then
  echo "unproved or unchecked Lean declaration in $numberedPayload" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberedPayload.olean" "$numberedPayload"
echo "root ADR 0352 I5: numbered composed rows preserve payload, order, split prefixes, and the existing Physical ID projection"

# Derive source progress from the actual selected caption scan and partial trial.
chosenSourceProgress=$root/experiments/pagination-proof/ChosenSourceProgress.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$chosenSourceProgress"; then
  echo "unproved or unchecked Lean declaration in $chosenSourceProgress" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" "$chosenSourceProgress"

# Derive retry-limit decrease and positivity in PhysicalPagination.parts (root ADR 0352 I4).
retryLimitProgress=$root/experiments/pagination-proof/RetryLimitProgress.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$retryLimitProgress"; then
  echo "unproved or unchecked Lean declaration in $retryLimitProgress" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/RetryLimitProgress.olean" "$retryLimitProgress"
# Lean breaks the axioms after a long name over lines; they are joined, as for the bridge modules below.
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/RetryLimitProgressBoundary.lean" | \
  awk '/^'\''/ { if (buf != "") print buf; buf = $0; next } { sub(/^ +/, " "); buf = buf $0 } END { if (buf != "") print buf }' \
  > "$tmp/retry-limit-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/retry-limit-axioms"; then
  echo "a theorem of $retryLimitProgress depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c -E 'depends on axioms|does not depend on any axioms' "$tmp/retry-limit-axioms")" -eq 3 ]
echo "root ADR 0352 I4: PhysicalPagination.parts retry-limit bounds strictly decrease and stay positive"
echo "root ADR 0352 I4: chosen fresh-suffix breaks and partial trials discharge the modeled source-progress guard"

# Check the caller-derived positive cutoffs and the complete front retry rank.
retryPrefix=$root/experiments/pagination-proof/RetryPrefix.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$retryPrefix"; then
  echo "unproved or unchecked Lean declaration in $retryPrefix" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-parts-retry-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/RetryPrefix.olean" "$retryPrefix"
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages -package=base -package=containers \
  -package-id=golem-layout-0.1.0-inplace -package-id=golem-length-0.1.0-inplace \
  experiments/pagination-proof/RetryPrefixChecks.hs)
echo "root ADR 0352 I4: all modeled retry entries have positive cutoffs and a decreasing complete-front retry rank"

# Derive the proper-prefix retry rank from the actual branch guard.
partialRetryRank=$root/experiments/pagination-proof/PartialRetryRank.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$partialRetryRank"; then
  echo "unproved or unchecked Lean declaration in $partialRetryRank" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PartialRetryRank.olean" "$partialRetryRank"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/PartialRetryRankBoundary.lean"
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages -package=base -package=containers \
  -package-id=golem-layout-0.1.0-inplace -package-id=golem-length-0.1.0-inplace \
  experiments/pagination-proof/PartialRetryRankChecks.hs)
echo "root ADR 0352 I4: the selected proper-prefix retry has a smaller rank; forced and zero-cutoff counterexamples remain"

# Retain the public-counter/rank counterexample and check the adopted caller fix.
lastRetryCounter=$root/experiments/pagination-proof/RetryLastCounter.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$lastRetryCounter"; then
  echo "unproved or unchecked Lean declaration in $lastRetryCounter" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" "$lastRetryCounter"
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages -package=base -package=containers -package=text \
  -package-id=golem-layout-0.1.0-inplace -package-id=golem-syntax-0.1.0-inplace \
  -package-id=golem-length-0.1.0-inplace -package-id=golem-doc-0.1.0-inplace \
  -package-id=golem-project-0.1.0-inplace \
  experiments/pagination-proof/RetryLastCounter.hs)
echo "root ADR 0352 I4: unchanged public trial/rank counterexample and forced caller consumption are checked by the kernel"

# Side-job unit keys remain ordered and separate at a hard barrier.
besideOwnership=$root/experiments/pagination-proof/BesideOwnership.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideOwnership"; then
  echo "unproved or unchecked Lean declaration in $besideOwnership" >&2
  exit 1
fi
"$lean" -o "$tmp/BesideOwnership.olean" "$besideOwnership"
echo "root ADR 0352 I5: modeled side-job keys are unique, ordered, and separate across figure barriers"

# All and only eligible rows before a barrier enter the side job.
besideCoverage=$root/experiments/pagination-proof/BesideCoverage.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideCoverage"; then
  echo "unproved or unchecked Lean declaration in $besideCoverage" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" "$besideCoverage"
echo "root ADR 0352 I5: modeled side-job membership is exactly the eligible prefix, with no eligible row lost"

# A value-only Map.adjust preserves the side-job key domain and selection.
besideAdjustment=$root/experiments/pagination-proof/BesideAdjustment.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideAdjustment"; then
  echo "unproved or unchecked Lean declaration in $besideAdjustment" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideAdjustment.olean" "$besideAdjustment"
echo "root ADR 0352 I5: modeled rebreaking preserves the side-job domain, guards, and selected keys"

# Derive unchanged earlier row counts from unique selected keys and one-key updates.
selectedCountPrefix=$root/experiments/pagination-proof/SelectedCountPrefix.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$selectedCountPrefix"; then
  echo "unproved or unchecked Lean declaration in $selectedCountPrefix" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/SelectedCountPrefix.olean" "$selectedCountPrefix"
echo "root ADR 0352 I5: unique selected keys discharge the inner row-count prefix premise of two-pass numbering"

# Fresh composition only emits paragraph keys, so figures provide real barriers.
besideProducer=$root/experiments/pagination-proof/BesideProducer.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideProducer"; then
  echo "unproved or unchecked Lean declaration in $besideProducer" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideProducer.olean" "$besideProducer"
echo "root ADR 0352 I5: fresh modeled producers exclude figure keys and discharge the figure-barrier guards"

# Each fresh job stays after its owner and before a later figure.
besideProducerRange=$root/experiments/pagination-proof/BesideProducerRange.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideProducerRange"; then
  echo "unproved or unchecked Lean declaration in $besideProducerRange" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideProducerRange.olean" "$besideProducerRange"
echo "root ADR 0352 I5: fresh jobs preserve source-key order and stay separated by later figures"

# Reused composition checks the previous domain and the current surrounding units.
besideReuse=$root/experiments/pagination-proof/BesideReuse.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideReuse"; then
  echo "unproved or unchecked Lean declaration in $besideReuse" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideReuse.olean" "$besideReuse"
echo "root ADR 0352 I5: cached and fresh jobs preserve the paragraph-kind invariant"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BesideReuseBoundary.lean"

# Carry the previous-domain premise through arbitrary modeled cache rounds.
besideReuseRounds=$root/experiments/pagination-proof/BesideReuseRounds.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideReuseRounds"; then
  echo "unproved or unchecked Lean declaration in $besideReuseRounds" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideReuseRounds.olean" "$besideReuseRounds"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BesideReuseRoundsBoundary.lean"
echo "root ADR 0352 I5: modeled cache rounds preserve paragraph kinds and finite input bounds"

# Derive separation and source order for cached/fresh mixed jobs.
besideReuseOrder=$root/experiments/pagination-proof/BesideReuseOrder.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideReuseOrder"; then
  echo "unproved or unchecked Lean declaration in $besideReuseOrder" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideReuseOrder.olean" "$besideReuseOrder"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BesideReuseOrderBoundary.lean"
echo "root ADR 0352 I5: mixed cached/fresh jobs preserve order and remain separated by figures"

# Derive the outer contribution prefix from prior figure ownership ranges.
priorUnitCounts=$root/experiments/pagination-proof/PriorUnitCounts.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$priorUnitCounts"; then
  echo "unproved or unchecked Lean declaration in $priorUnitCounts" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PriorUnitCounts.olean" "$priorUnitCounts"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/PriorUnitCountsBoundary.lean"
echo "root ADR 0352 I5: selected target updates preserve modeled prior-unit contributions and two-pass first IDs"

# Carry per-job source order into complete rounds and their retained caches.
mixedRoundOrder=$root/experiments/pagination-proof/MixedRoundOrder.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$mixedRoundOrder"; then
  echo "unproved or unchecked Lean declaration in $mixedRoundOrder" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/MixedRoundOrder.olean" "$mixedRoundOrder"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/MixedRoundOrderBoundary.lean"
echo "root ADR 0352 I5: legal mixed-job rounds retain globally ordered and unique keys"

# Unique selected keys preserve every associated payload at the store boundary.
roundPayloadStore=$root/experiments/pagination-proof/RoundPayloadStore.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$roundPayloadStore"; then
  echo "unproved or unchecked Lean declaration in $roundPayloadStore" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-side-store-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/RoundPayloadStore.olean" "$roundPayloadStore"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/RoundPayloadStoreBoundary.lean"
echo "root ADR 0352 I5: unique mixed-job keys preserve opaque payloads in the modeled association store"

# Derive the key projection from fresh/cache producers carrying opaque payloads.
producedPayloadKeys=$root/experiments/pagination-proof/ProducedPayloadKeys.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$producedPayloadKeys"; then
  echo "unproved or unchecked Lean declaration in $producedPayloadKeys" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-side-payload-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/ProducedPayloadKeys.olean" "$producedPayloadKeys"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/ProducedPayloadKeysBoundary.lean"
echo "root ADR 0352 I5: payload producers discharge their key projection and preserve the generated pairs through storage"

# Derive the stored-table typing premise through reachable payload cache rounds.
payloadRounds=$root/experiments/pagination-proof/PayloadRounds.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$payloadRounds"; then
  echo "unproved or unchecked Lean declaration in $payloadRounds" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PayloadRounds.olean" "$payloadRounds"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/PayloadRoundsBoundary.lean"
echo "root ADR 0352 I5: reachable payload tables derive their paragraph typing and preserve ordered readback"

# The paragraphs read from the disk are a run of the same producer (root ADR 0662).
besideDisk=$root/experiments/pagination-proof/BesideDisk.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideDisk"; then
  echo "unproved or unchecked Lean declaration in $besideDisk" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideDisk.olean" "$besideDisk"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BesideDiskBoundary.lean"
echo "root ADR 0352 I5: the paragraphs read from the disk keep the keys, the typing and the readback of the payload rounds"

# Derive job legality from a source-index scan before connecting cache rounds.
derivedJobs=$root/experiments/pagination-proof/DerivedJobs.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$derivedJobs"; then
  echo "unproved or unchecked Lean declaration in $derivedJobs" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/DerivedJobs.olean" "$derivedJobs"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/DerivedJobsBoundary.lean"
echo "root ADR 0352 I5: source-index job generation derives the ordering and figure premises for payload readback"

# Derive the figure typing of the currently constructed table before job selection.
figureTable=$root/experiments/pagination-proof/FigureTable.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$figureTable"; then
  echo "unproved or unchecked Lean declaration in $figureTable" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/FigureTable.olean" "$figureTable"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/FigureTableBoundary.lean"
echo "root ADR 0352 I5: constructed figure tables discharge the type check in the ordered job scan"

# Connect sorted window enumeration and row-based job selection to figure storage.
figureWindow=$root/experiments/pagination-proof/FigureWindow.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$figureWindow"; then
  echo "unproved or unchecked Lean declaration in $figureWindow" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/FigureWindow.olean" "$figureWindow"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/FigureWindowBoundary.lean"
echo "root ADR 0352 I5: sorted figure-table enumeration preserves values and agrees with row-based job selection"

# Preserve the selected figure value when initializing each job state.
figureJobValues=$root/experiments/pagination-proof/FigureJobValues.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$figureJobValues"; then
  echo "unproved or unchecked Lean declaration in $figureJobValues" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/FigureJobValues.olean" "$figureJobValues"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/FigureJobValuesBoundary.lean"
echo "root ADR 0352 I5: job state initialization receives the selected original figure value"

# Derive prior-owner and cache-typing premises for the classified unit prefix.
classifiedPrefix=$root/experiments/pagination-proof/ClassifiedPrefix.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$classifiedPrefix"; then
  echo "unproved or unchecked Lean declaration in $classifiedPrefix" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/ClassifiedPrefix.olean" "$classifiedPrefix"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/ClassifiedPrefixBoundary.lean"
echo "root ADR 0352 I5: classified prefixes derive prior owners and reached cache typing before a target update"

# Connect reached payload caches and current figure jobs to owned first IDs.
ownedFirst=$root/experiments/pagination-proof/OwnedFirst.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ownedFirst"; then
  echo "unproved or unchecked Lean declaration in $ownedFirst" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/OwnedFirst.olean" "$ownedFirst"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/OwnedFirstBoundary.lean"
echo "root ADR 0352 I5: owned first IDs are unchanged from reached caches and current figure jobs"

# Preserve the keyed inner numbering scan through its modeled storage.
ownedFirstScan=$root/experiments/pagination-proof/OwnedFirstScan.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ownedFirstScan"; then
  echo "unproved or unchecked Lean declaration in $ownedFirstScan" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/OwnedFirstScan.olean" "$ownedFirstScan"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/OwnedFirstScanBoundary.lean"
echo "root ADR 0352 I5: keyed owned first-ID scans preserve their canonical lookup through storage"

# Retain each local owned pair after concatenating all figure-job scans.
ownedRows=$root/experiments/pagination-proof/OwnedRows.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ownedRows"; then
  echo "unproved or unchecked Lean declaration in $ownedRows" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/OwnedRows.olean" "$ownedRows"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/OwnedRowsBoundary.lean"
echo "root ADR 0352 I5: concatenated owned first-ID scans retain local pairs under derived unique keys"

# Derive every owner start from prior unit contributions before global lookup.
ownedGlobal=$root/experiments/pagination-proof/OwnedGlobal.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ownedGlobal"; then
  echo "unproved or unchecked Lean declaration in $ownedGlobal" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/OwnedGlobal.olean" "$ownedGlobal"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/OwnedGlobalBoundary.lean"
echo "root ADR 0352 I5: derived global owned first IDs are invariant under changes to the queried target body"

# Selected body callers retain an existing ID through the left-biased union.
ownedUnion=$root/experiments/pagination-proof/OwnedUnion.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ownedUnion"; then
  echo "unproved or unchecked Lean declaration in $ownedUnion" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/OwnedUnion.olean" "$ownedUnion"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/OwnedUnionBoundary.lean"
echo "root ADR 0352 I5: selected body callers have the same existing ID after arbitrary base-map changes"

# Repeated value-only body edits preserve caller domains and selections.
bodyEdits=$root/experiments/pagination-proof/BodyEdits.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$bodyEdits"; then
  echo "unproved or unchecked Lean declaration in $bodyEdits" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BodyEdits.olean" "$bodyEdits"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BodyEditsBoundary.lean"
echo "root ADR 0352 I5: arbitrary value-only edit histories preserve domains, selections, and reached paragraph typing"

# Current callers after edit histories derive an existing stable first ID.
historyFirst=$root/experiments/pagination-proof/HistoryFirst.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$historyFirst"; then
  echo "unproved or unchecked Lean declaration in $historyFirst" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/HistoryFirst.olean" "$historyFirst"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/HistoryFirstBoundary.lean"
echo "root ADR 0352 I5: current targets have stable existing IDs after arbitrary value-only edit histories"

# Finite retry prefixes retain the current paragraph's existing first ID.
selfRetries=$root/experiments/pagination-proof/SelfRetries.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$selfRetries"; then
  echo "unproved or unchecked Lean declaration in $selfRetries" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/SelfRetries.olean" "$selfRetries"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/SelfRetriesBoundary.lean"
echo "root ADR 0352 I5: all finite same-target retry prefixes retain the current paragraph-begin ID"

# Later body updates cannot change the earlier selected target's first ID.
suffixCountPrefix=$root/experiments/pagination-proof/SuffixCountPrefix.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$suffixCountPrefix"; then
  echo "unproved or unchecked Lean declaration in $suffixCountPrefix" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/SuffixCountPrefix.olean" "$suffixCountPrefix"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/SuffixCountPrefixBoundary.lean"
echo "root ADR 0352 I5: later body updates preserve the queried earlier target's existing first ID"

# Finite selected suffix prefixes derive their update order from the scan.
laterEdits=$root/experiments/pagination-proof/LaterEdits.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$laterEdits"; then
  echo "unproved or unchecked Lean declaration in $laterEdits" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/LaterEdits.olean" "$laterEdits"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/LaterEditsBoundary.lean"
echo "root ADR 0352 I5: finite selected suffix prefixes preserve the current paragraph-begin ID"

# Rebuilt cache IDs number the tail after the committed composed-row prefix.
cacheNumberedRows=$root/experiments/pagination-proof/CacheNumberedRows.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$cacheNumberedRows"; then
  echo "unproved or unchecked Lean declaration in $cacheNumberedRows" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/CacheNumberedRows.olean" "$cacheNumberedRows"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/CacheNumberedRowsBoundary.lean"
echo "root ADR 0352 I5: derived cache IDs preserve composed prefix/tail numbering and row payload order"

# A valid cache-backed numbering family derives the modeled parts hb premise.
cacheBreaker=$root/experiments/pagination-proof/CacheBreaker.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$cacheBreaker"; then
  echo "unproved or unchecked Lean declaration in $cacheBreaker" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/CacheBreaker.olean" "$cacheBreaker"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/CacheBreakerBoundary.lean"
echo "root ADR 0352 I5: valid cache-backed row numbering discharges the modeled parts numbering premise"

# The wrapped figure row fold derives its contribution and preserves payload order.
wrappedRowFold=$root/experiments/pagination-proof/WrappedRowFold.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wrappedRowFold"; then
  echo "unproved or unchecked Lean declaration in $wrappedRowFold" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/WrappedRowFold.olean" "$wrappedRowFold"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/WrappedRowFoldBoundary.lean"
echo "root ADR 0352 I5: wrapped row folds derive one figure ID plus row counts and preserve composed payload order"


# Relate each besideFirsts entry to the first actual row of its chunk fold.
besideScanRows=$root/experiments/pagination-proof/BesideScanRows.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideScanRows"; then
  echo "unproved or unchecked Lean declaration in $besideScanRows" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideScanRows.olean" "$besideScanRows"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BesideScanRowsBoundary.lean"
echo "root ADR 0352 I5: beside first-ID scan entries agree with their actual composed-row folds"


# Unique-key storage retains the actual first row and the derived owned ID.
besideScanStore=$root/experiments/pagination-proof/BesideScanStore.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$besideScanStore"; then
  echo "unproved or unchecked Lean declaration in $besideScanStore" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/BesideScanStore.olean" "$besideScanStore"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/BesideScanStoreBoundary.lean"
echo "root ADR 0352 I5: stored row scans retain their first rendered ID and derived owned first ID"

# Store every numbered payload and retain earlier keys under the fresh-ID bound.
numberedStore=$root/experiments/pagination-proof/NumberedStore.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberedStore"; then
  echo "unproved or unchecked Lean declaration in $numberedStore" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberedStore.olean" "$numberedStore"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberedStoreBoundary.lean"
echo "root ADR 0352 I5: numbered row storage agrees with old-table-first union under fresh IDs and preserves earlier rows"

# Derive fresh row IDs from the initial empty store through the modeled fold.
numberedStoreFresh=$root/experiments/pagination-proof/NumberedStoreFresh.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberedStoreFresh"; then
  echo "unproved or unchecked Lean declaration in $numberedStoreFresh" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberedStoreFresh.olean" "$numberedStoreFresh"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberedStoreFreshBoundary.lean"
echo "root ADR 0352 I5: every stored row ID is below the next counter after an empty-store fold; initial union agreement is derived"

# Include IDs reserved for non-row objects in the modeled numbering events.
numberedEventStore=$root/experiments/pagination-proof/NumberedEventStore.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberedEventStore"; then
  echo "unproved or unchecked Lean declaration in $numberedEventStore" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberedEventStore.olean" "$numberedEventStore"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberedEventStoreBoundary.lean"
echo "root ADR 0352 I5: reserved-ID events preserve row freshness, payload order, counter sums, and initial union agreement"

# Reconstruct a bounded lookup window without assuming snapshot equality.
numberedWindowStore=$root/experiments/pagination-proof/NumberedWindowStore.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberedWindowStore"; then
  echo "unproved or unchecked Lean declaration in $numberedWindowStore" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberedWindowStore.olean" "$numberedWindowStore"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberedWindowStoreBoundary.lean"
echo "root ADR 0352 I5: lookup windows retain arbitrary table values, and reached fresh event snapshots are reconstructed"

# The four numberText flow-construction branches preserve the numbered rows.
numberTextOrder=$root/experiments/pagination-proof/NumberTextOrder.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberTextOrder"; then
  echo "unproved or unchecked Lean declaration in $numberTextOrder" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberTextOrder.olean" "$numberTextOrder"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberTextOrderBoundary.lean"
echo "root ADR 0352 I5: numberText ordinary, stanza, boxed-stanza and transparent controls preserve composed row order"

# The unsnoc classification of numberText and any sequence of its calls.
numberTextDispatch=$root/experiments/pagination-proof/NumberTextDispatch.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberTextDispatch"; then
  echo "unproved or unchecked Lean declaration in $numberTextDispatch" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberTextDispatch.olean" "$numberTextDispatch"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberTextDispatchBoundary.lean"
echo "root ADR 0352 I5: numberText dispatch by unsnoc and any sequence of calls and controls append the numbered rows in call order"

# numberOther's text, code, placed-figure, line-free and skipping branches.
numberOtherEvents=$root/experiments/pagination-proof/NumberOtherEvents.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberOtherEvents"; then
  echo "unproved or unchecked Lean declaration in $numberOtherEvents" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberOtherEvents.olean" "$numberOtherEvents"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberOtherEventsBoundary.lean"
echo "root ADR 0352 I5: numberOther branches without tables and wrapped figures keep row order, increasing IDs below the counter, and the counter sum"

# numberTable of a table that fits: consecutive placed IDs on either caption side.
numberTable=$root/experiments/pagination-proof/NumberTable.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$numberTable"; then
  echo "unproved or unchecked Lean declaration in $numberTable" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NumberTable.olean" "$numberTable"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NumberTableBoundary.lean"
echo "root ADR 0352 I5: numberTable places consecutive IDs from the counter with the caption above or below, and no space after a table"

# Tables and numberOther branches in one event sequence under sourceText.
placedEvents=$root/experiments/pagination-proof/PlacedEvents.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$placedEvents"; then
  echo "unproved or unchecked Lean declaration in $placedEvents" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PlacedEvents.olean" "$placedEvents"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/PlacedEventsBoundary.lean"
echo "root ADR 0352 I5: tables and numberOther branches keep placed IDs increasing below the counter, given headings with a line"

# Wrapped figures: the figure's ID, then its beside paragraphs, cut anywhere.
wrappedNumbering=$root/experiments/pagination-proof/WrappedNumbering.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$wrappedNumbering"; then
  echo "unproved or unchecked Lean declaration in $wrappedNumbering" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/WrappedNumbering.olean" "$wrappedNumbering"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/WrappedNumberingBoundary.lean"
echo "root ADR 0352 I5: a wrapped figure places its ID and then every beside line in order wherever the cut falls"

# narrowCount: the least grid cut over the exclusion and drop caps, the narrowed free prefix.
narrowCount=$root/experiments/pagination-proof/NarrowCount.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$narrowCount"; then
  echo "unproved or unchecked Lean declaration in $narrowCount" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/NarrowCount.olean" "$narrowCount"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/NarrowCountBoundary.lean"
echo "root ADR 0352 I5: the wrap cut is the least grid count over the exclusion and drop caps, or the whole narrowed free prefix"

# The exclusion lines and the free overlap of each line beside a wrapped figure.
exclusionGeometry=$root/experiments/pagination-proof/ExclusionGeometry.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$exclusionGeometry"; then
  echo "unproved or unchecked Lean declaration in $exclusionGeometry" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/ExclusionGeometry.olean" "$exclusionGeometry"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/ExclusionGeometryBoundary.lean"
echo "root ADR 0352 I5: exclusion lines round the length up, and a line overlaps exactly when its extent starts before the end"

# The length of a wrapped figure across the lines: image, caption and gap.
figureDepth=$root/experiments/pagination-proof/FigureDepth.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$figureDepth"; then
  echo "unproved or unchecked Lean declaration in $figureDepth" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/FigureDepth.olean" "$figureDepth"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/FigureDepthBoundary.lean"
echo "root ADR 0352 I5: a wrapped figure's depth holds its scaled image and caption, and its exclusion its image lines"

# headingBlockAligned: the pitch, grid lines and offset of headings and captions.
headingBlock=$root/experiments/pagination-proof/HeadingBlock.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$headingBlock"; then
  echo "unproved or unchecked Lean declaration in $headingBlock" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/HeadingBlock.olean" "$headingBlock"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/HeadingBlockBoundary.lean"
echo "root ADR 0352 I5: a heading or caption block rounds its pitch to the nearest, takes the fewest grid lines that hold it, and stays inside them"

# fitFigure and the written width of a figure that does not wrap.
fitFigure=$root/experiments/pagination-proof/FitFigure.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$fitFigure"; then
  echo "unproved or unchecked Lean declaration in $fitFigure" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/FitFigure.olean" "$fitFigure"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/FitFigureBoundary.lean"
echo "root ADR 0352 I5: a figure that does not wrap fits its room across the lines, narrower and in proportion when fitted"

# toSp and the frame of a figure turned onto its own page.
unitsFrame=$root/experiments/pagination-proof/UnitsFrame.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$unitsFrame"; then
  echo "unproved or unchecked Lean declaration in $unitsFrame" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/UnitsFrame.olean" "$unitsFrame"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/UnitsFrameBoundary.lean"
echo "root ADR 0352 I5: written lengths round to the nearest sp, and a turned page's grid lines fit across its type area"

# headingLines and the block of a heading at a paragraph style's pitch.
headingLinesProof=$root/experiments/pagination-proof/HeadingLines.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$headingLinesProof"; then
  echo "unproved or unchecked Lean declaration in $headingLinesProof" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/HeadingLines.olean" "$headingLinesProof"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/HeadingLinesBoundary.lean"
echo "root ADR 0352 I5: a heading takes its given or default least lines, and its block holds it at a paragraph style's pitch"

# The decimals of a written width.
decimalWidth=$root/experiments/pagination-proof/DecimalWidth.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$decimalWidth"; then
  echo "unproved or unchecked Lean declaration in $decimalWidth" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/DecimalWidth.olean" "$decimalWidth"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/DecimalWidthBoundary.lean"
echo "root ADR 0352 I5: a written decimal is its exact rational, and trailing zeros never change a width in sp"

# A figure turned onto a page of its own.
turnedFigure=$root/experiments/pagination-proof/TurnedFigure.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$turnedFigure"; then
  echo "unproved or unchecked Lean declaration in $turnedFigure" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/TurnedFigure.olean" "$turnedFigure"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/TurnedFigureBoundary.lean"
echo "root ADR 0352 I5: a turned figure stays within the turned page's length along, and with its caption within its lines across"

# The dimensions of style.toml.
styleDimension=$root/experiments/pagination-proof/StyleDimension.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$styleDimension"; then
  echo "unproved or unchecked Lean declaration in $styleDimension" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/StyleDimension.olean" "$styleDimension"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/StyleDimensionBoundary.lean"
echo "root ADR 0352 I5: a style dimension is its exact decimal in its unit, trailing zeros keep it, and a minus negates it in sp"

# The type area of the page.
pageArea=$root/experiments/pagination-proof/PageArea.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$pageArea"; then
  echo "unproved or unchecked Lean declaration in $pageArea" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PageArea.olean" "$pageArea"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/PageAreaBoundary.lean"
echo "root ADR 0352 I5: facing type areas mirror at the gutter, columns tile the type area, and every line of the grid lies in it"

# The sidenote column and the footnote separator.
sidenoteArea=$root/experiments/pagination-proof/SidenoteArea.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$sidenoteArea"; then
  echo "unproved or unchecked Lean declaration in $sidenoteArea" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/SidenoteArea.olean" "$sidenoteArea"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/SidenoteAreaBoundary.lean"
echo "root ADR 0352 I5: sidenote columns sit a gap beside the type area at the fore-edge, and the footnote separator takes the fewest lines that hold it"

# The running heads and folios of master pages.
runningHead=$root/experiments/pagination-proof/RunningHead.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$runningHead"; then
  echo "unproved or unchecked Lean declaration in $runningHead" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/RunningHead.olean" "$runningHead"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/RunningHeadBoundary.lean"
echo "root ADR 0352 I5: running heads anchor in the middle of their margin, step out one pitch a line, and fit when their outermost lines do"

# The hidden folios of a PDF with crop marks.
hiddenFolio=$root/experiments/pagination-proof/HiddenFolio.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$hiddenFolio"; then
  echo "unproved or unchecked Lean declaration in $hiddenFolio" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/HiddenFolio.olean" "$hiddenFolio"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/HiddenFolioBoundary.lean"
echo "root ADR 0352 I5: the hidden folio column sits gutter from the gutter, mirrored, and overlaps one mirrored page exactly when it overlaps the other"

# The check of a paragraph or heading rule.
ruleCheck=$root/experiments/pagination-proof/RuleCheck.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ruleCheck"; then
  echo "unproved or unchecked Lean declaration in $ruleCheck" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/RuleCheck.olean" "$ruleCheck"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/RuleCheckBoundary.lean"
echo "root ADR 0352 I5: a rule leaves the trim exactly when it passes a margin, and a passing rule on columns stays within half the gap"

# The order in which paragraph and heading rules are checked.
ruleOrder=$root/experiments/pagination-proof/RuleOrder.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$ruleOrder"; then
  echo "unproved or unchecked Lean declaration in $ruleOrder" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/RuleOrder.olean" "$ruleOrder"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/RuleOrderBoundary.lean"
echo "root ADR 0352 I5: the first rule problem in paragraph-before, paragraph-after, heading order is the one reported"















# The boundary inputs of PhysicalBoundary.hs on Physical.lean's paginate,
# against golem-layout's paginatePhysical (root ADR 0352).
pboundary=$root/experiments/pagination-proof/PhysicalBoundary.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|native_decide|implemented_by|extern)([^A-Za-z_]|$)' "$pboundary"; then
  echo "unchecked Lean declaration in $pboundary" >&2
  exit 1
fi
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages -package=base -package=containers -package=text \
  -package-id=golem-layout-0.1.0-inplace -package-id=golem-syntax-0.1.0-inplace \
  -package-id=golem-length-0.1.0-inplace -package-id=golem-doc-0.1.0-inplace \
  -package-id=golem-project-0.1.0-inplace \
  experiments/pagination-proof/PhysicalBoundary.hs) > "$tmp/physical-haskell"
LEAN_PATH="$tmp" "$lean" --run "$pboundary" "$tmp/physical-haskell" > "$tmp/physical-lean"
diff -u "$tmp/physical-haskell" "$tmp/physical-lean"
physicalInputs=$(grep -c '^in ' "$tmp/physical-lean")
wrapTrials=$(grep -c '^tw ' "$tmp/physical-lean")
echo "the $physicalInputs boundary inputs give the same pages in Physical.lean and golem-layout's paginatePhysical"
echo "the $wrapTrials trials beside a wrapped figure give the same parts in Physical.lean and trialParagraphPartLimit"

# The manuscripts of CausalBoundary.hs, a wrapped figure followed by
# paragraphs and stanzas, and wrapped figures in list items kept on a
# page, on the copies of causalFreeFlow's loops in Physical.lean
# (jobsFrom, itemJobs, paragraphs, parts, probeNext, probeChain, stanza,
# tryVerses and accept), against
# golem-typeset's layoutPdf (root ADR 0352).  CausalBoundary.lean is
# evaluated, not proved, so it may use partial.
cboundary=$root/experiments/pagination-proof/CausalBoundary.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|native_decide|implemented_by|extern)([^A-Za-z_]|$)' "$cboundary"; then
  echo "unchecked Lean declaration in $cboundary" >&2
  exit 1
fi
(cd "$root" && driverCheck experiments/pagination-proof/CausalBoundary.hs) > "$tmp/causal-haskell"
LEAN_PATH="$tmp" "$lean" --run "$cboundary" > "$tmp/causal-lean"
diff -u "$tmp/causal-haskell" "$tmp/causal-lean"
causalInputs=$(grep -c '^[0-9]' "$tmp/causal-lean")
echo "the $causalInputs manuscripts with a wrapped figure give the same pages in causalFreeFlow's loops of Physical.lean and golem-typeset"
# Each run of a figure places the lines of runLines (CausalBoundary.lean),
# proved by runJob_lines; the check stays as a guard on the copies.
LEAN_PATH="$tmp" "$lean" --run "$cboundary" premises > "$tmp/causal-premises" || {
  cat "$tmp/causal-premises" >&2
  exit 1
}
echo "every run of a figure places the lines of runLines in the $causalInputs manuscripts"

# Instantiate stanza's hold and display-row fallback before using its cursor.
LEAN_PATH="$tmp" "$lean" -o "$tmp/CausalBoundary.olean" "$cboundary"
# Root ADR 0483 retains the forced public result and consumes it in parts.
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/ForcedPrefix.lean"
causalStanza=$root/experiments/pagination-proof/CausalStanza.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$causalStanza"; then
  echo "unproved or unchecked Lean declaration in $causalStanza" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/CausalStanza.olean" "$causalStanza"
echo "causal stanza hold and display-row fallback preserve wrap cursor readiness"

# Connect no-break preprocessing and successive paragraph/stanza results.
causalParagraphs=$root/experiments/pagination-proof/CausalParagraphs.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$causalParagraphs"; then
  echo "unproved or unchecked Lean declaration in $causalParagraphs" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/CausalParagraphs.olean" "$causalParagraphs"
(cd "$root" && CAUSAL_MODE=controls driverCheck experiments/pagination-proof/CausalBoundary.hs) > "$tmp/causal-controls-haskell"
CAUSAL_MODE=controls LEAN_PATH="$tmp" "$lean" --run "$cboundary" > "$tmp/causal-controls-lean"
diff -u "$tmp/causal-controls-haskell" "$tmp/causal-controls-lean"
controlInputs=$(grep -c '^[0-9]' "$tmp/causal-controls-lean")
CAUSAL_MODE=controls LEAN_PATH="$tmp" "$lean" --run "$cboundary" premises > "$tmp/causal-controls-premises" || {
  cat "$tmp/causal-controls-premises" >&2
  exit 1
}
echo "causal paragraph cursor handoffs and $controlInputs repeated no-break boundary cases agree"

# Include entries of unsuccessful paragraphs calls, not only successful outputs.
causalCalls=$root/experiments/pagination-proof/CausalCalls.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$causalCalls"; then
  echo "unproved or unchecked Lean declaration in $causalCalls" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-causal-call-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/CausalCalls.olean" "$causalCalls"
echo "causal paragraph entries, including failed attempts, preserve wrap readiness"

# Follow every mutual stanza/accept recursion and the concrete model holds.
causalStanzaEntries=$root/experiments/pagination-proof/CausalStanzaEntries.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$causalStanzaEntries"; then
  echo "unproved or unchecked Lean declaration in $causalStanzaEntries" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-causal-stanza-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/CausalStanzaEntries.olean" "$causalStanzaEntries"
echo "root ADR 0352 I3: every modeled stanza and accept entry preserves wrap readiness"

# Follow both probe loops, including failed verse and paragraph trials.
causalProbeEntries=$root/experiments/pagination-proof/CausalProbeEntries.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$causalProbeEntries"; then
  echo "unproved or unchecked Lean declaration in $causalProbeEntries" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-causal-probe-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/CausalProbeEntries.olean" "$causalProbeEntries"
echo "root ADR 0352 I3: every modeled probe entry preserves wrap readiness"

# Relate the reached parts counter to the actual text length, not all states.
partsOffsetEntries=$root/experiments/pagination-proof/PartsOffsetEntries.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$partsOffsetEntries"; then
  echo "unproved or unchecked Lean declaration in $partsOffsetEntries" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-parts-offset-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/PartsOffsetEntries.olean" "$partsOffsetEntries"
echo "root ADR 0352 I5: every modeled parts entry preserves the text offset"

# Connect those reached offsets to the concrete breaker's numbering.
partsNumberedEntries=$root/experiments/pagination-proof/PartsNumberedEntries.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$partsNumberedEntries"; then
  echo "unproved or unchecked Lean declaration in $partsNumberedEntries" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-parts-numbered-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/PartsNumberedEntries.olean" "$partsNumberedEntries"
echo "root ADR 0352 I5: every reached concrete parts entry has sequential line IDs"

# Use those local entry guards for the modeled successful paragraph output.
partsNumberedOutput=$root/experiments/pagination-proof/PartsNumberedOutput.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$partsNumberedOutput"; then
  echo "unproved or unchecked Lean declaration in $partsNumberedOutput" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PartsNumberedOutput.olean" "$partsNumberedOutput" > "$tmp/parts-numbered-output"
printf '%s\n' true > "$tmp/parts-numbered-output-expected"
diff -u "$tmp/parts-numbered-output-expected" "$tmp/parts-numbered-output"
echo "root ADR 0352 I5: successful modeled paragraph output preserves its prefix and sequential line IDs; 24 direct boundaries pass"

# The breaker of causalFreeFlow's parts keeps the paragraph's first ID (premise hb of I5_parts_lines).
partsFirstIds=$root/experiments/pagination-proof/PartsFirstIds.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$partsFirstIds"; then
  echo "unproved or unchecked Lean declaration in $partsFirstIds" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/PartsFirstIds.olean" "$partsFirstIds"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/PartsFirstIdsBoundary.lean"
echo "root ADR 0352 I5: the breaker of parts numbers a re-broken paragraph from an unchanged first ID, so I5_parts_lines holds without hb"

# The premise JobsLines of jobsFrom, with figures, for the flows between the figures of causalFreeFlow.
sh "$root/experiments/pagination-proof/check-jobs-steps-shape.sh"
jobsSteps=$root/experiments/pagination-proof/JobsSteps.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsSteps"; then
  echo "unproved or unchecked Lean declaration in $jobsSteps" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsSteps.olean" "$jobsSteps"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsStepsBoundary.lean"
echo "root ADR 0352 I5: jobsFrom places the lines and figures of its pieces in order, its pieces but the runs derived for any flows"

# What the run of a figure (runJob) places, whatever flows precede the figure.
sh "$root/experiments/pagination-proof/check-jobs-runs-shape.sh"
jobsRuns=$root/experiments/pagination-proof/JobsRuns.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRuns"; then
  echo "unproved or unchecked Lean declaration in $jobsRuns" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRuns.olean" "$jobsRuns"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsBoundary.lean"
echo "root ADR 0352 I5: a run of a figure places its prefix's lines and figures, the figure and lines numbered on from the text, given the premises of the paragraphs beside it"

# The paragraphs beside a figure numbered from the table the loop hands on.
sh "$root/experiments/pagination-proof/check-jobs-runs-aligned-shape.sh"
jobsRunsAligned=$root/experiments/pagination-proof/JobsRunsAligned.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsAligned"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsAligned" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsAligned.olean" "$jobsRunsAligned"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsAlignedBoundary.lean"
echo "root ADR 0352 I5: the paragraphs beside a figure add lines numbered on from the text where the table they read agrees with the cursor"

# The table a paragraph beside a figure hands on moves the next first id by
# the lines it placed.
sh "$root/experiments/pagination-proof/check-jobs-runs-advance-shape.sh"
jobsRunsAdvance=$root/experiments/pagination-proof/JobsRunsAdvance.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsAdvance"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsAdvance" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsAdvance.olean" "$jobsRunsAdvance"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsAdvanceBoundary.lean"
echo "root ADR 0352 I5: a paragraph beside a figure moves the next paragraph's first id by the lines it placed"

# The paragraphs beside a figure under an invariant of the table they hand on;
# golem-typeset's paragraph keeps it.
sh "$root/experiments/pagination-proof/check-jobs-runs-next-shape.sh"
jobsRunsNext=$root/experiments/pagination-proof/JobsRunsNext.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsNext"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsNext" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsNext.olean" "$jobsRunsNext"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsNextBoundary.lean"
echo "root ADR 0352 I5: golem-typeset's paragraph beside a figure keeps the invariant of the table it hands on"

# The invariant holds when a run of golem-typeset starts: its indices are
# those besideParagraphs selects and the figure's id is its first id.
sh "$root/experiments/pagination-proof/check-jobs-runs-start-shape.sh"
jobsRunsStart=$root/experiments/pagination-proof/JobsRunsStart.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsStart"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsStart" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsStart.olean" "$jobsRunsStart"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsStartBoundary.lean"
echo "root ADR 0352 I5: the invariant of the table holds when golem-typeset's run of a figure starts"

# The loop over the figures hands the table from one run to the next; the
# premise ha of each run follows from the first id of the next unit.
sh "$root/experiments/pagination-proof/check-jobs-runs-outer-shape.sh"
jobsRunsOuter=$root/experiments/pagination-proof/JobsRunsOuter.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsOuter"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsOuter" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsOuter.olean" "$jobsRunsOuter"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsOuterBoundary.lean"
echo "root ADR 0352 I5: the loop over the figures hands on the table and gives each run its premise ha from the first id of the next unit"

# The table a run returns gives the unit after the figure the length of the
# text the run leaves (the premise hnext of the loop over the figures).
jobsRunsAfter=$root/experiments/pagination-proof/JobsRunsAfter.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsAfter"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsAfter" >&2
  exit 1
fi
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsAfter.olean" "$jobsRunsAfter"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsAfterBoundary.lean"
echo "root ADR 0352 I5: the table a run of a figure returns gives the unit after it the length of the text"

# The loop over the figures sees the figures left, and the equations of the
# table it takes (hstart, hitem, houtside, hrest, hafter, h0) follow from the
# flow numberComposedFlow numbers.
jobsRunsGuard=$root/experiments/pagination-proof/JobsRunsGuard.lean
jobsRunsFlow=$root/experiments/pagination-proof/JobsRunsFlow.lean
for f in "$jobsRunsGuard" "$jobsRunsFlow"; do
  if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$f"; then
    echo "unproved or unchecked Lean declaration in $f" >&2
    exit 1
  fi
done
sh "$root/experiments/pagination-proof/check-jobs-runs-flow-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsGuard.olean" "$jobsRunsGuard"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsFlow.olean" "$jobsRunsFlow"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsFlowBoundary.lean"
echo "root ADR 0352 I5: the first ids the loop over the figures reads are those of the flow numberComposedFlow numbers"

# nuFlow is a sequence (root ADR 0882) and the models read and extend a
# list: |<>, Seq.viewr and toList give the list of the models.
flowSequence=$root/experiments/pagination-proof/FlowSequence.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$flowSequence"; then
  echo "unproved or unchecked Lean declaration in $flowSequence" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-flow-sequence-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/FlowSequence.olean" "$flowSequence"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/FlowSequenceBoundary.lean" > "$tmp/flow-sequence-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/flow-sequence-axioms"; then
  echo "a theorem of $flowSequence depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c -E 'depends on axioms|does not depend on any axioms' "$tmp/flow-sequence-axioms")" -eq 4 ]
echo "root ADR 0352 I5: the flows numberComposedFlow collects in a sequence are, as a list, those of the models"

# Every table the loop over the figures reaches has the keys of the first
# one, so typed is needed only of the first table, and the units classified
# at the table the loop holds are those classified at the first table.
jobsRunsKeys=$root/experiments/pagination-proof/JobsRunsKeys.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsKeys"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsKeys" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-keys-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsKeys.olean" "$jobsRunsKeys"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsKeysBoundary.lean"
echo "root ADR 0352 I5: the tables the loop over the figures reaches keep the keys of the first one"

# The run of a figure and the call of its paragraphs as runJob and paragraph
# give them: what the run reads besides the table, the controls, the holds
# and the line counts of the value a paragraph stores are those of Flow/Build.hs.
jobsRunsBase=$root/experiments/pagination-proof/JobsRunsBase.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsBase"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsBase" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-base-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsBase.olean" "$jobsRunsBase"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsBaseBoundary.lean"
echo "root ADR 0352 I5: the run of a figure reads its base and its calls as runJob and paragraph give them"

# The stanza beside a figure as tryVerses and stanza give it: the verse
# lines numbered from the table the verse lines before them left, and the
# table of the accepted trials handed on.
jobsRunsVerses=$root/experiments/pagination-proof/JobsRunsVerses.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsVerses"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsVerses" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-verses-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsVerses.olean" "$jobsRunsVerses"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsVersesBoundary.lean"
echo "root ADR 0352 I5: the stanza beside a figure numbers its verse lines and hands on its table as tryVerses and stanza do"

# The classes and the kinds of the units read of one copy of the units, and
# the first table read of the keys composeBeside gives the wrapped figures.
jobsRunsUnits=$root/experiments/pagination-proof/JobsRunsUnits.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsUnits"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsUnits" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-units-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsUnits.olean" "$jobsRunsUnits"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsUnitsBoundary.lean"
echo "root ADR 0352 I5: the wrapped figures, the kinds of the units and the first table are read of one copy of the units"

# The flows of the wrapped figures copied from numberFigure, and the list
# item of each unit copied from itemOwners.
jobsRunsEmit=$root/experiments/pagination-proof/JobsRunsEmit.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsEmit"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsEmit" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-emit-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsEmit.olean" "$jobsRunsEmit"
sh "$root/experiments/pagination-proof/check-jobs-runs-ids-shape.sh"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsEmitBoundary.lean" > "$tmp/jobs-runs-emit-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-emit-axioms"; then
  echo "a theorem of $jobsRunsEmit depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c 'depends on axioms' "$tmp/jobs-runs-emit-axioms")" -eq 4 ]
echo "root ADR 0352 I5: the flows of the wrapped figures and the list items of the units are those of numberFigure and itemOwners"
echo "root ADR 0352 I5: the flows of the units take the ids numberComposedFlow gives them, a figure not wrapped one and a heading one for each line"

# The list item of a figure the loop reads, the retention markBookParts and
# the value combined that paragraph stores, copied from causalFreeFlow.
jobsRunsInputs=$root/experiments/pagination-proof/JobsRunsInputs.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsInputs"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsInputs" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-inputs-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsInputs.olean" "$jobsRunsInputs"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsInputsBoundary.lean"
echo "root ADR 0352 I5: the item of a figure, the retention and the lines of combined are those of causalFreeFlow and paragraph"

# The keys itemOwners gives the flows, one flow at a time, against the
# copy's keys of the units: the lists the loop reads keep their lines.
jobsRunsOwners=$root/experiments/pagination-proof/JobsRunsOwners.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsOwners"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsOwners" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-owners-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsOwners.olean" "$jobsRunsOwners"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsOwnersBoundary.lean" > "$tmp/jobs-runs-owners-axioms"
if grep -v -e '^$' -e "depends on axioms: \[propext, Classical.choice, Quot.sound\]$" "$tmp/jobs-runs-owners-axioms"; then
  echo "a theorem of $jobsRunsOwners depends on other axioms" >&2
  exit 1
fi
echo "root ADR 0352 I5: the flows the loop reads keep their lines and figures under the keys of itemOwners"

# The loop with its decisions read at the table, as jobsFrom and itemJobs
# read them (keyAt, nextIn), returns what the copy with itemOf returns.
jobsRunsDecide=$root/experiments/pagination-proof/JobsRunsDecide.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsDecide"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsDecide" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-decide-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsDecide.olean" "$jobsRunsDecide"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsDecideBoundary.lean" > "$tmp/jobs-runs-decide-axioms"
if grep -v -e '^$' -e "depends on axioms: \[propext, Classical.choice, Quot.sound\]$" "$tmp/jobs-runs-decide-axioms"; then
  echo "a theorem of $jobsRunsDecide depends on other axioms" >&2
  exit 1
fi
echo "root ADR 0352 I5: the loop whose decisions read the keys of itemOwners at the table returns what the copy returns"

# The values of the table are golem-typeset's: the value paragraph stores
# is combined, with no function that sets a number of lines on a value.
jobsRunsValues=$root/experiments/pagination-proof/JobsRunsValues.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsValues"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsValues" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-values-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsValues.olean" "$jobsRunsValues"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsValuesBoundary.lean" > "$tmp/jobs-runs-values-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-values-axioms"; then
  echo "a theorem of $jobsRunsValues depends on other axioms" >&2
  exit 1
fi
echo "root ADR 0352 I5: the loop holds with the table's values golem-typeset's and the value paragraph stores combined"

# In free placement the FContinued of a wrapped figure is the paragraph's
# beside it: the loop's decisions read only the keys of the FWrapped flows,
# and hcont keeps the items together under the owner of each FContinued.
jobsRunsSide=$root/experiments/pagination-proof/JobsRunsSide.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsSide"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsSide" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-side-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsSide.olean" "$jobsRunsSide"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsSideBoundary.lean" > "$tmp/jobs-runs-side-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-side-axioms"; then
  echo "a theorem of $jobsRunsSide depends on other axioms" >&2
  exit 1
fi
echo "root ADR 0352 I5: the loop holds with golem-typeset's keys of the FContinued flows in free placement"

# golem-typeset's jobs are every wrapped figure, so the loop's guard carries
# that every wrapped figure after the figure before is left (GW); with it the
# loop holds with the flows before a figure, the rest of an item and the
# first id it reads computed on golem-typeset's keys in free placement.
jobsRunsSideLoop=$root/experiments/pagination-proof/JobsRunsSideLoop.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsSideLoop"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsSideLoop" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-sideloop-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsSideLoop.olean" "$jobsRunsSideLoop"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsSideLoopBoundary.lean" > "$tmp/jobs-runs-sideloop-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-sideloop-axioms"; then
  echo "a theorem of $jobsRunsSideLoop depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c 'depends on axioms' "$tmp/jobs-runs-sideloop-axioms")" -eq 3 ]
echo "root ADR 0352 I5: the loop holds with golem-typeset's keys of every flow in free placement"

# golem-typeset's jobs are the figures numberFigure gives an FWrapped, so
# every wrapped figure of the copy is a figure of the loop (hall); and the
# run of a later figure of a list item reads all the flows between it and
# the figure before (itemJobs), which are the copy's flows of the item.
jobsRunsItemJobs=$root/experiments/pagination-proof/JobsRunsItemJobs.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsItemJobs"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsItemJobs" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-itemjobs-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsItemJobs.olean" "$jobsRunsItemJobs"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsItemJobsBoundary.lean" > "$tmp/jobs-runs-itemjobs-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-itemjobs-axioms"; then
  echo "a theorem of $jobsRunsItemJobs depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c 'depends on axioms' "$tmp/jobs-runs-itemjobs-axioms")" -eq 4 ]
echo "root ADR 0352 I5: every wrapped figure is a figure of the loop, and a later figure of an item reads golem-typeset's flows"

# The loop holds with golem-typeset's jobs as its figures (hall and hinc
# from the entries of figures), and with the unit that owns the FContinued
# of a wrapped figure among the paragraphs besideParagraphs takes beside it,
# the units between which numberOther gives no flows (hsd, hgap and hsdW).
jobsRunsBeside=$root/experiments/pagination-proof/JobsRunsBeside.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsBeside"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsBeside" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-beside-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsBeside.olean" "$jobsRunsBeside"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsBesideBoundary.lean" > "$tmp/jobs-runs-beside-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-beside-axioms"; then
  echo "a theorem of $jobsRunsBeside depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c 'depends on axioms' "$tmp/jobs-runs-beside-axioms")" -eq 3 ]
echo "root ADR 0352 I5: the loop holds with golem-typeset's jobs and the paragraphs besideParagraphs takes beside a figure"

# The paragraph carries the lines and breaks it committed (partsC), stores
# combined of them and the part composed after them, its rows are
# numberedLines of the part, and the numbering reads length (cLines c): the
# loop holds with no premise on the lines committed, the rows or the
# numbering of a value.
jobsRunsCommitted=$root/experiments/pagination-proof/JobsRunsCommitted.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsCommitted"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsCommitted" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-committed-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsCommitted.olean" "$jobsRunsCommitted"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsCommittedBoundary.lean" > "$tmp/jobs-runs-committed-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-committed-axioms"; then
  echo "a theorem of $jobsRunsCommitted depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c 'depends on axioms' "$tmp/jobs-runs-committed-axioms")" -eq 7 ]
echo "root ADR 0352 I5: the loop holds with the lines the paragraph committed, its rows numberedLines of the part and the numbering reading length (cLines c)"

# A verse line after the first gives no flow of its own: flow' of numberText
# adds its lines to the stanza before it.  The copy keeps a flow for each
# unit and joins the stanzas after it (joinStanzas); the loop on the flows
# joined, keyed by itemOwners, holds as on the copy's.
jobsRunsStanza=$root/experiments/pagination-proof/JobsRunsStanza.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$jobsRunsStanza"; then
  echo "unproved or unchecked Lean declaration in $jobsRunsStanza" >&2
  exit 1
fi
sh "$root/experiments/pagination-proof/check-jobs-runs-stanza-shape.sh"
LEAN_PATH="$tmp" "$lean" -o "$tmp/JobsRunsStanza.olean" "$jobsRunsStanza"
LEAN_PATH="$tmp" "$lean" "$root/experiments/pagination-proof/JobsRunsStanzaBoundary.lean" > "$tmp/jobs-runs-stanza-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/jobs-runs-stanza-axioms"; then
  echo "a theorem of $jobsRunsStanza depends on other axioms" >&2
  exit 1
fi
[ "$(grep -c 'depends on axioms' "$tmp/jobs-runs-stanza-axioms")" -eq 12 ]
echo "root ADR 0352 I5: the loop holds on golem-typeset's flows with each verse line after the first in the stanza before it"

# Bridge modules for root ADR 0352 milestone 1 (CaptionBreakBridge,
# AlloyManuscriptBridge, CausalWrapBridge, SeparatorFreeHold).  Each module
# introduces no new assumptions and has no placeholders; every theorem's axiom
# closure is checked to lie within Lean's propext, Classical.choice, and Quot.sound.
for bridgeMod in CaptionBreakBridge AlloyManuscriptBridge CausalWrapBridge SeparatorFreeHold; do
  bridgeFile=$root/experiments/pagination-proof/$bridgeMod.lean
  if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|implemented_by|extern|native_decide)([^A-Za-z_]|$)' "$bridgeFile"; then
    echo "unproved or unchecked Lean declaration in $bridgeFile" >&2
    exit 1
  fi
  LEAN_PATH="$tmp" "$lean" -o "$tmp/$bridgeMod.olean" "$bridgeFile"
done
cat <<'EOF' > "$tmp/check-bridge-axioms.lean"
import CaptionBreakBridge
import AlloyManuscriptBridge
import CausalWrapBridge
import SeparatorFreeHold
#print axioms CaptionBreakBridge.hsScanFuel_eq
#print axioms CaptionBreakBridge.hsPass_eq
#print axioms CaptionBreakBridge.hsRun_eq_compared
#print axioms CaptionBreakBridge.I1_hs_breaks_match_history
#print axioms CaptionBreakBridge.I1_hs_breaks_deterministic
#print axioms CaptionBreakBridge.I1_hs_compared_total
#print axioms CaptionBreakBridge.I2_hs_caption_diagnostic_bridge
#print axioms CaptionBreakBridge.I2_hs_caption_figure_bridge
#print axioms AlloyManuscriptBridge.refinement_input_bounds
#print axioms AlloyManuscriptBridge.I3_manuscript_figure_order_bridge
#print axioms AlloyManuscriptBridge.I3_manuscript_recto_kept_bridge
#print axioms AlloyManuscriptBridge.I2_manuscript_tall_figure_distinguished
#print axioms AlloyManuscriptBridge.I3_manuscript_keep_none_bridge
#print axioms AlloyManuscriptBridge.I3_manuscript_need_bridge
#print axioms AlloyManuscriptBridge.I4_manuscript_placeAll_terminates
#print axioms AlloyManuscriptBridge.I5_manuscript_text_preserved
#print axioms CausalWrapBridge.spec_cursor_ready
#print axioms CausalWrapBridge.I3_causal_wrap_stanza_safe
#print axioms CausalWrapBridge.I3_causal_wrap_probe_safe
#print axioms CausalWrapBridge.I5_stanza_join_keeps_wrapped
#print axioms CausalWrapBridge.I3_I5_causal_wrap_bridge
#print axioms WholePagination.SeparatorFreeHold.I3_hold_need_settled_fits
#print axioms WholePagination.SeparatorFreeHold.settleNeed_fits
#print axioms WholePagination.SeparatorFreeHold.I3_free_separator_hold_together
#print axioms WholePagination.SeparatorFreeHold.I3_free_separator_hold_one_column
#print axioms WholePagination.SeparatorFreeHold.free_hold_uniq_of_chain
#print axioms WholePagination.SeparatorFreeHold.I3_free_separator_hold_no_error
#print axioms WholePagination.SeparatorFreeHold.I5_free_separator_post_preserves_pages
EOF
LEAN_PATH="$tmp" "$lean" "$tmp/check-bridge-axioms.lean" | \
  awk '/^'\''/ { if (buf != "") print buf; buf = $0; next } { sub(/^ +/, " "); buf = buf $0 } END { if (buf != "") print buf }' \
  > "$tmp/bridge-axioms"
if grep -v -E -e '^$' -e "does not depend on any axioms$" \
    -e "depends on axioms: \[(propext|Classical\.choice|Quot\.sound)(, (propext|Classical\.choice|Quot\.sound))*\]$" \
    "$tmp/bridge-axioms"; then
  echo "a bridge theorem depends on unexpected axioms" >&2
  exit 1
fi
[ "$(grep -c -E 'depends on axioms|does not depend on any axioms' "$tmp/bridge-axioms")" -eq 28 ]
echo "root ADR 0352 milestone 1 bridges: 28 theorems checked in CaptionBreakBridge, AlloyManuscriptBridge, CausalWrapBridge, and SeparatorFreeHold"


# The values of the evaluation of Golem.Layout.KnuthPlass (badness,
# fitness, line demerits, cumulative widths, the demerits of the chosen
# breaks and the ratio, overflow, glyph expansion and target of each line,
# with lines of different widths and glyphs that expand) on Pagination.lean's
# definitions, and the pass, the breaks and the demerits of captionCompared,
# the breaker of Pagination.lean on that evaluation, against golem-layout's
# breaker (root ADR 0352, condition 2).
values=$root/experiments/pagination-proof/CaptionValues.lean
if grep -En '(^|[^A-Za-z_])(sorry|admit|axiom|partial|unsafe|native_decide|implemented_by|extern)([^A-Za-z_]|$)' "$values"; then
  echo "unchecked Lean declaration in $values" >&2
  exit 1
fi
(cd "$root" && cabal exec -v0 -- "$runghc" -f "$ghc" -hide-all-packages -package=base -package=text \
  -package-id=golem-layout-0.1.0-inplace \
  experiments/pagination-proof/CheckCaptionAssembly.hs --values) > "$tmp/caption-values"
sed -n 's/^out //p' "$tmp/caption-values" > "$tmp/caption-haskell"
LEAN_PATH="$tmp" "$lean" --run "$values" "$tmp/caption-values" | sed -n 's/^out //p' > "$tmp/caption-lean"
diff -u "$tmp/caption-haskell" "$tmp/caption-lean"
captions=$(grep -c '^in obs' "$tmp/caption-values")
echo "the evaluation and the breaks of $captions inputs are the same in Pagination.lean and golem-layout"

# The caption rows of the table of boundary inputs, in the advances of
# two real fonts (CaptionFonts.hs): the breaks of captionCompared, the
# grid lines of the caption and the figure of fitCaptionedFigure, or
# G07038, against golem-typeset (root ADR 0352, invariants 1 and 2).
(cd "$root" && driverCheck experiments/pagination-proof/CaptionFonts.hs) > "$tmp/caption-fonts"
sed -n 's/^out //p' "$tmp/caption-fonts" > "$tmp/caption-fonts-haskell"
LEAN_PATH="$tmp" "$lean" --run "$values" "$tmp/caption-fonts" | sed -n 's/^out //p' > "$tmp/caption-fonts-lean"
diff -u "$tmp/caption-fonts-haskell" "$tmp/caption-fonts-lean"
fonts=$(grep -c '^in fig' "$tmp/caption-fonts")
echo "the breaks, the grid lines and the figures of $fonts captions in real fonts are the same in Pagination.lean and golem-typeset"
if ! wait "$wholeOrderPid"; then
  cat "$tmp/whole-order" >&2
  exit 1
fi
echo "the footnote lines of the grid mode come in the manuscript's order"
if ! wait "$wholeRulesPid"; then
  cat "$tmp/whole-rules" >&2
  exit 1
fi
echo "the rules of the ruled blocks of the grid mode are placed with their blocks in one column"
echo "42 Alloy commands have checked Lean counterparts, all 42 on the transcription"
