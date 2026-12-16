#!/bin/sh
# Self-tests for scripts/release/product-manifest.sh and manual-dev/examples/ir-cbor (root ADR 0672).
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
ROOT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)
GEN="$SCRIPT_DIR/product-manifest.sh"

TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/golem-0672-test.XXXXXX")
cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT INT TERM

# 1. root_adr0672_i1_examples: manual-dev/part1/06-ir.gm embeds test inputs directly via @listing
EX_DIR="$ROOT_DIR/manual-dev/examples/ir-cbor"
IR_DOC="$ROOT_DIR/manual-dev/part1/06-ir.gm"
for f in heading.gm cbor-diag.txt cbor-hex.txt plugin-io.json abi-mismatch.txt; do
  [ -s "$EX_DIR/$f" ] || { printf 'FAIL: missing example %s\n' "$f" >&2; exit 1; }
  grep -q "@listing examples/ir-cbor/$f" "$IR_DOC" || {
    printf 'FAIL: %s is not referenced via @listing in 06-ir.gm\n' "$f" >&2
    exit 1
  }
done

# 2. root_adr0672_i2_order: out-of-order completion does not overwrite newer commit
OUT="$TMP_ROOT/out"
"$GEN" --product golem --commit c222222 --commit-seq 2 --suite-sha256 "$(printf '%064d' 0)" \
  --examples-dir "$EX_DIR" --check-result passed --mode dev --out "$OUT"

BEFORE=$(cat "$OUT/product.json")
if "$GEN" --product golem --commit c111111 --commit-seq 1 --suite-sha256 "$(printf '%064d' 0)" \
  --examples-dir "$EX_DIR" --check-result passed --mode dev --out "$OUT" 2>/dev/null; then
  printf 'FAIL: older commitSeq 1 overwrote commitSeq 2\n' >&2
  exit 1
fi
AFTER=$(cat "$OUT/product.json")
[ "$BEFORE" = "$AFTER" ] || { printf 'FAIL: product.json changed after rejected older job\n' >&2; exit 1; }

# Failed run writes last-failure.json without overwriting product.json
if "$GEN" --product golem --commit c333333 --commit-seq 3 --suite-sha256 "$(printf '%064d' 0)" \
  --examples-dir "$EX_DIR" --check-result failed --mode dev --out "$OUT" 2>/dev/null; then
  printf 'FAIL: failed check-result should exit non-zero\n' >&2
  exit 1
fi
[ -f "$OUT/last-failure.json" ] || { printf 'FAIL: last-failure.json missing\n' >&2; exit 1; }
AFTER_FAIL=$(cat "$OUT/product.json")
[ "$BEFORE" = "$AFTER_FAIL" ] || { printf 'FAIL: product.json overwritten by failed run\n' >&2; exit 1; }

printf 'PASS: root_adr0672_i1_examples, root_adr0672_i2_order\n'
