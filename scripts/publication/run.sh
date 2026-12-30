#!/bin/sh
# Common publication runner for Aleph, Docker, and GitHub Actions (root ADR 0677).
# Copies verified inputs from --input (/book) to a temporary workspace, runs
# build, lint (panini), and preflight as independent steps, and writes relative-path
# outputs and deterministic JSON reports to --output (/out).
set -eu

INPUT_DIR="/book"
OUTPUT_DIR="/out"
PUB_FILE="publication.toml"
GOLEM_BIN="${GOLEM_BIN:-golem}"
PANINI_BIN="${PANINI_BIN:-panini}"
REQUIRE_PANINI=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --input)
      INPUT_DIR="$2"
      shift 2
      ;;
    --output)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --publication)
      PUB_FILE="$2"
      shift 2
      ;;
    --golem)
      GOLEM_BIN="$2"
      shift 2
      ;;
    --panini)
      PANINI_BIN="$2"
      shift 2
      ;;
    --require-panini)
      REQUIRE_PANINI=1
      shift 1
      ;;
    *)
      printf 'unknown option: %s\n' "$1" >&2
      exit 2
      ;;
  esac
done

abs_dir() {
  CDPATH= cd -- "$1" 2>/dev/null && pwd -P
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    openssl dgst -sha256 "$1" | awk '{print $NF}'
  fi
}

file_size() {
  wc -c < "$1" | tr -d ' '
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

[ -d "$INPUT_DIR" ] || { printf 'input directory missing: %s\n' "$INPUT_DIR" >&2; exit 2; }
mkdir -p "$OUTPUT_DIR"

INPUT_ABS=$(abs_dir "$INPUT_DIR")
OUTPUT_ABS=$(abs_dir "$OUTPUT_DIR")

case "$OUTPUT_ABS" in
  "$INPUT_ABS"|"$INPUT_ABS"/*)
    printf 'output directory must not overlap input directory\n' >&2
    exit 2
    ;;
esac
case "$INPUT_ABS" in
  "$OUTPUT_ABS"/*)
    printf 'input directory must not be inside output directory\n' >&2
    exit 2
    ;;
esac

# Reject any symlink in input or output (prevents escaping /book or /out).
if find "$INPUT_ABS" -type l | grep -q .; then
  printf 'symbolic links are not permitted in input: %s\n' "$INPUT_ABS" >&2
  exit 1
fi
if find "$OUTPUT_ABS" -type l | grep -q .; then
  printf 'symbolic links are not permitted in output: %s\n' "$OUTPUT_ABS" >&2
  exit 1
fi

case "$PUB_FILE" in
  /*|*..*)
    printf 'publication path must be project-relative without ..: %s\n' "$PUB_FILE" >&2
    exit 2
    ;;
esac

[ -f "$INPUT_ABS/$PUB_FILE" ] || { printf 'missing publication file: %s\n' "$PUB_FILE" >&2; exit 1; }
LOCK_DIR=$(dirname "$PUB_FILE")
PUB_NAME=$(basename "$PUB_FILE")
if [ "$LOCK_DIR" = "." ]; then
  LOCK_PREFIX=""
else
  LOCK_PREFIX="$LOCK_DIR/"
fi
# A publication with output has a lock of its own (root ADR 0848). Which of the
# two golem reads is known after the build, when a lock that was missing is there.
LOCK_REL="${LOCK_PREFIX}publication.lock.json"
EDITION_LOCK_REL="${LOCK_PREFIX}${PUB_NAME%.*}.edition.lock.json"
if [ ! -f "$INPUT_ABS/$LOCK_REL" ] && [ ! -f "$INPUT_ABS/$EDITION_LOCK_REL" ]; then
  printf 'missing %s or %s (locks must not be created during CI run)\n' "$LOCK_REL" "$EDITION_LOCK_REL" >&2
  exit 1
fi

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/golem-pub.XXXXXX")
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM

# Copy project inputs without following symlinks and strip non-public ticket replies if any.
(cd "$INPUT_ABS" && find . -type f | sort | while IFS= read -r rel; do
  clean=${rel#./}
  case "$clean" in
    build/*|.git/*|.golem/redlines/*/replies/*) continue ;;
  esac
  mkdir -p "$WORK_DIR/$(dirname "$clean")"
  cp "$INPUT_ABS/$clean" "$WORK_DIR/$clean"
done)

# Verify suite.lock.toml if present before running steps.
SUITE_LOCK_REL=""
if [ "$LOCK_DIR" != "." ] && [ -f "$WORK_DIR/$LOCK_DIR/suite.lock.toml" ]; then
  SUITE_LOCK_REL="$LOCK_DIR/suite.lock.toml"
elif [ -f "$WORK_DIR/suite.lock.toml" ]; then
  SUITE_LOCK_REL="suite.lock.toml"
fi
if [ -n "$SUITE_LOCK_REL" ]; then
  if ! "$GOLEM_BIN" suite-lock verify --lock "$WORK_DIR/$SUITE_LOCK_REL" >&2; then
    exit 1
  fi
fi
# 1) Step: build (PDF + EPUB)
BUILD_STATUS="passed"
set +e
(cd "$WORK_DIR" && "$GOLEM_BIN" build --publication "$PUB_FILE" --target pdf --target epub --format json > "$OUTPUT_ABS/build.json" 2> "$OUTPUT_ABS/build.stderr.log")
BUILD_RC=$?
set -e
if [ "$BUILD_RC" -ne 0 ]; then
  BUILD_STATUS="failed"
fi
for lock in "$LOCK_REL" "$EDITION_LOCK_REL"; do
  if [ -f "$WORK_DIR/$lock" ] && [ ! -f "$INPUT_ABS/$lock" ]; then
    rm -f "$OUTPUT_ABS/build.json" "$OUTPUT_ABS/build.stderr.log"
    printf 'missing %s (locks must not be created during CI run)\n' "$lock" >&2
    exit 1
  fi
done

# The outputs of an edition are in its folder (root ADR 0848). build/ of the
# input is not copied, so that there is one folder at most.
BUILD_DIR="$WORK_DIR/build"
for record in "$WORK_DIR"/build/editions/*/edition.json; do
  [ -f "$record" ] || continue
  BUILD_DIR=$(dirname "$record")
done

BUILD_OUTPUTS_JSON=""
append_output() {
  list_var="$1"
  rel_path="$2"
  full_path="$OUTPUT_ABS/$rel_path"
  [ -f "$full_path" ] || return 0
  sz=$(file_size "$full_path")
  h=$(sha256_file "$full_path")
  entry=$(printf '{"path":"%s","length":%s,"sha256":"%s"}' "$(json_escape "$rel_path")" "$sz" "$h")
  eval "cur=\$$list_var"
  if [ -z "$cur" ]; then
    eval "$list_var=\$entry"
  else
    eval "$list_var=\$cur,\$entry"
  fi
}

if [ -d "$BUILD_DIR/pdf" ]; then
  mkdir -p "$OUTPUT_ABS/pdf"
  for f in "$BUILD_DIR/pdf"/*.pdf; do
    [ -f "$f" ] || continue
    bn=$(basename "$f")
    cp "$f" "$OUTPUT_ABS/pdf/$bn"
    append_output BUILD_OUTPUTS_JSON "pdf/$bn"
  done
fi
if [ -d "$BUILD_DIR/epub" ]; then
  mkdir -p "$OUTPUT_ABS/epub"
  for f in "$BUILD_DIR/epub"/*.epub; do
    [ -f "$f" ] || continue
    bn=$(basename "$f")
    cp "$f" "$OUTPUT_ABS/epub/$bn"
    append_output BUILD_OUTPUTS_JSON "epub/$bn"
  done
fi
if [ -z "$BUILD_OUTPUTS_JSON" ] && [ "$BUILD_STATUS" = "passed" ]; then
  BUILD_STATUS="failed"
fi
if [ -s "$OUTPUT_ABS/build.json" ]; then
  append_output BUILD_OUTPUTS_JSON "build.json"
fi

# 2) Step: lint (panini)
LINT_STATUS="skipped"
if command -v "$PANINI_BIN" >/dev/null 2>&1; then
  set +e
  (cd "$WORK_DIR" && "$PANINI_BIN" --format json > "$OUTPUT_ABS/lint.json" 2> "$OUTPUT_ABS/lint.stderr.log")
  LINT_RC=$?
  set -e
  if [ "$LINT_RC" -eq 0 ]; then
    LINT_STATUS="passed"
  else
    LINT_STATUS="failed"
  fi
else
  printf '{"status":"skipped","reason":"panini not available"}\n' > "$OUTPUT_ABS/lint.json"
  if [ "$REQUIRE_PANINI" -eq 1 ]; then
    LINT_STATUS="failed"
  fi
fi
LINT_OUTPUTS_JSON=""
append_output LINT_OUTPUTS_JSON "lint.json"

# 3) Step: preflight
PREFLIGHT_STATUS="passed"
set +e
(cd "$WORK_DIR" && "$GOLEM_BIN" preflight --publication "$PUB_FILE" --format json > "$OUTPUT_ABS/preflight.json" 2> "$OUTPUT_ABS/preflight.stderr.log")
PRE_RC=$?
set -e
if [ "$PRE_RC" -ne 0 ]; then
  PREFLIGHT_STATUS="failed"
fi
PREFLIGHT_OUTPUTS_JSON=""
append_output PREFLIGHT_OUTPUTS_JSON "preflight.json"

PUBLISHABLE="true"
if [ "$BUILD_STATUS" != "passed" ] || [ "$PREFLIGHT_STATUS" != "passed" ] || [ "$LINT_STATUS" = "failed" ]; then
  PUBLISHABLE="false"
fi

cat > "$OUTPUT_ABS/report.json" <<EOF
{
  "publishable": $PUBLISHABLE,
  "steps": [
    {"kind": "build", "result": "$BUILD_STATUS", "outputs": [$BUILD_OUTPUTS_JSON]},
    {"kind": "lint", "result": "$LINT_STATUS", "outputs": [$LINT_OUTPUTS_JSON]},
    {"kind": "preflight", "result": "$PREFLIGHT_STATUS", "outputs": [$PREFLIGHT_OUTPUTS_JSON]}
  ]
}
EOF

# Remove empty stderr logs so outputs stay clean and deterministic.
for log in build.stderr.log lint.stderr.log preflight.stderr.log; do
  if [ -f "$OUTPUT_ABS/$log" ] && [ ! -s "$OUTPUT_ABS/$log" ]; then
    rm -f "$OUTPUT_ABS/$log"
  fi
done

if [ "$PUBLISHABLE" != "true" ]; then
  exit 1
fi
