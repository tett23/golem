#!/bin/sh
# root ADR 0679: verify manuscript conversion Lean proofs and run model checks.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
check="$root/experiments/line-breaking-proof/check.sh"

# root_adr0679_a1_proofs: all 12 theorems build without sorryAx or unapproved axioms.
out=$(sh "$check" --complete "$here")
echo "$out"

case "$out" in
  *"summary: 82 declarations, 0 holes in the source, 0 declarations depend on sorryAx"*)
    ;;
  *)
    echo "NG: root_adr0679_a1_proofs: unexpected check summary" >&2
    exit 1
    ;;
esac

# Verify all 12 named theorems exist in Conversion.lean.
for thm in \
  progress \
  partition \
  preambleOnlyInLatex \
  escapeReadsBack \
  dropPrefix \
  markReadsBack \
  rawAtOffset \
  conversionContract \
  nextConsumes \
  scanTrace \
  parseRefines \
  sourcePreserved; do
  if ! grep -Eq "^theorem[[:space:]]+$thm\b" "$here/Conversion.lean"; then
    echo "NG: root_adr0679_a1_proofs: missing theorem $thm" >&2
    exit 1
  fi
done

echo "ok: root_adr0679_a1_proofs: all 12 theorems verified without sorryAx"

sh "$here/model.sh"
