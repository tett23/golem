#!/bin/sh
# Generate and guard versioned product metadata for Golem / Aleph / peg-hs (root ADR 0672).
# Prevents out-of-order jobs from overwriting newer commits and records suite lock + example hashes.
set -eu

PRODUCT=""
COMMIT=""
COMMIT_SEQ=""
SUITE_SHA256=""
EXAMPLES_DIR=""
CHECK_RESULT=""
MODE="dev"
TAG=""
OUT_DIR=""
FEATURES=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --product) PRODUCT="$2"; shift 2 ;;
    --commit) COMMIT="$2"; shift 2 ;;
    --commit-seq) COMMIT_SEQ="$2"; shift 2 ;;
    --suite-sha256) SUITE_SHA256="$2"; shift 2 ;;
    --examples-dir) EXAMPLES_DIR="$2"; shift 2 ;;
    --check-result) CHECK_RESULT="$2"; shift 2 ;;
    --mode) MODE="$2"; shift 2 ;;
    --tag) TAG="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --features) FEATURES="$2"; shift 2 ;;
    *) printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
done

[ -n "$PRODUCT" ] && [ -n "$COMMIT" ] && [ -n "$COMMIT_SEQ" ] && [ -n "$OUT_DIR" ] || {
  printf 'missing required options (--product, --commit, --commit-seq, --out)\n' >&2
  exit 2
}

case "$MODE" in
  dev) UNRELEASED="true" ;;
  release)
    [ -n "$TAG" ] || { printf 'release mode requires --tag\n' >&2; exit 2; }
    UNRELEASED="false"
    ;;
  *) printf 'invalid --mode: %s\n' "$MODE" >&2; exit 2 ;;
esac

case "$CHECK_RESULT" in
  passed|failed) ;;
  *) printf 'invalid --check-result: %s\n' "$CHECK_RESULT" >&2; exit 2 ;;
esac

mkdir -p "$OUT_DIR"
MANIFEST="$OUT_DIR/product.json"

# Out-of-order guard (I2): refuse overwriting if existing commitSeq is newer.
if [ -f "$MANIFEST" ]; then
  PREV_SEQ=$(sed -n 's/.*"commitSeq"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$MANIFEST" | head -n 1)
  if [ -n "$PREV_SEQ" ] && [ "$COMMIT_SEQ" -lt "$PREV_SEQ" ]; then
    printf 'refusing out-of-order publish: commitSeq %s < existing %s\n' "$COMMIT_SEQ" "$PREV_SEQ" >&2
    exit 1
  fi
fi

# Do not overwrite a passing release/dev manifest with a failed run; report failure instead.
if [ "$CHECK_RESULT" = "failed" ]; then
  printf '{"product":"%s","failedCommit":"%s","commitSeq":%s,"checkResult":"failed"}\n' \
    "$PRODUCT" "$COMMIT" "$COMMIT_SEQ" > "$OUT_DIR/last-failure.json"
  exit 1
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

EXAMPLES_JSON=""
if [ -n "$EXAMPLES_DIR" ] && [ -d "$EXAMPLES_DIR" ]; then
  EXAMPLES_JSON=$(cd "$EXAMPLES_DIR" && find . -type f | sort | while IFS= read -r f; do
    rel=${f#./}
    h=$(sha256_file "$rel")
    printf '{"path":"%s","sha256":"%s"}\n' "$rel" "$h"
  done | paste -sd ',' -)
fi

cat > "$MANIFEST" <<EOF
{
  "product": "$PRODUCT",
  "mode": "$MODE",
  "unreleased": $UNRELEASED,
  "tag": "$TAG",
  "commit": "$COMMIT",
  "commitSeq": $COMMIT_SEQ,
  "suiteSha256": "$SUITE_SHA256",
  "checkResult": "$CHECK_RESULT",
  "requiredFeatures": "$FEATURES",
  "examples": [$EXAMPLES_JSON]
}
EOF
