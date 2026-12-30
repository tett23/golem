#!/bin/sh
# Builds the HTML of the reference
# (docs/adr/0832-write-the-online-reference-in-gm.md): reference/, for those
# who make books, and reference-dev/, for those who write programs.
#
#   build.sh [PROJECT...]     PROJECT is reference or reference-dev; both by default
#
# GOLEM chooses the golem to run, as in scripts/manual/build.sh. For each
# project it
#
#   1. checks that a chapter of the manifest imports each file of generated/,
#      the files that ReferenceTablesSpec of golem-driver writes,
#   2. runs golem lint, which reports a variable that no source uses
#      (G05002) and a label without a reference (G05004),
#   3. runs golem build --target html, and
#   4. copies the LICENSE of the project (CC0 1.0) to build/html/LICENSE.
#
# A line of output of golem fails it, as an exit code that is not 0 does. A
# manifest with silence-notices fails before golem runs.
#
# For the tests: GOLEM_REFERENCE_ROOT is the folder that holds the projects
# (the root of the repository by default).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=${GOLEM_REFERENCE_ROOT:-$HERE/../..}
ROOT=$(cd "$ROOT" && pwd)
GOLEM=${GOLEM:-golem}
[ $# -gt 0 ] || set -- reference reference-dev
for project in "$@"; do
  case "$project" in
    reference | reference-dev) ;;
    *) echo "usage: build.sh [reference|reference-dev]...; unknown: $project" >&2; exit 2 ;;
  esac
done

fail() {
  echo "build: $1 (docs/adr/0832)" >&2
  exit 1
}

# imported PROJECT_DIR FILE: a chapter of the manifest has a line @import FILE
imported() {
  # the names of the chapters have no spaces
  for chapter in $(grep -o '"[^"]*\.gm"' "$1/manifest.toml" | tr -d '"'); do
    if [ -f "$1/$chapter" ] && awk -v file="$2" '$1 == "@import" && $2 == file { found = 1 } END { exit !found }' "$1/$chapter"; then
      return 0
    fi
  done
  return 1
}

OUT=$(mktemp "${TMPDIR:-/tmp}/golem-reference.XXXXXX")
trap 'rm -f "$OUT"' EXIT

# golem_silent PROJECT ARGUMENT...: golem with the arguments, in the project
golem_silent() {
  project=$1
  shift
  CODE=0
  (cd "$ROOT/$project" && "$GOLEM" "$@") >"$OUT" 2>&1 || CODE=$?
  if [ "$CODE" -ne 0 ] || [ -s "$OUT" ]; then
    cat "$OUT" >&2
    fail "golem $* of $project/ exited with $CODE and wrote the output above; a reference must pass without any"
  fi
}

for project in "$@"; do
  DIR=$ROOT/$project
  [ -f "$DIR/manifest.toml" ] || fail "$project/manifest.toml is missing"
  if grep -qE '^[[:space:]]*silence-notices[[:space:]]*=' "$DIR/manifest.toml"; then
    fail "$project/manifest.toml has silence-notices; a reference must build without notices, not hide them"
  fi
  [ -f "$DIR/LICENSE" ] || fail "$project/LICENSE is missing; the HTML carries the license of the reference"
  for file in "$DIR"/generated/*; do
    [ -e "$file" ] || continue
    name=generated/${file##*/}
    imported "$DIR" "$name" || fail "no chapter of $project/manifest.toml imports $name"
  done
  golem_silent "$project" lint
  rm -rf "$DIR/build"
  golem_silent "$project" build --target html
  cp "$DIR/LICENSE" "$DIR/build/html/LICENSE"
done
