#!/bin/sh
# Checks that every diagnostic code of the documents of docs/diagnostics/
# has its anchor in the HTML that GitHub renders of its file
# (docs/adr/0235), the anchor that the URL of golem explain points to
# (https://github.com/tett23/golem/blob/main/docs/diagnostics/01.md#g01017):
#
#   github-anchors.sh COMMIT
#
# For each docs/diagnostics/*.md of the working tree with a heading of a
# code, fetches the file of COMMIT rendered by the API of GitHub
# (Accept: application/vnd.github.html) and, for each heading "## G<digits>"
# or "## E<digits>" of the file, looks for id="user-content-g<digits>"
# (or e<digits>) in it. A heading of another level, or with more than the
# code ("## G01017（説明）"), is not a code. The codes without their id are
# written on stderr, and the exit code is 1: a file over the size that
# GitHub renders (1 MB) has no id at all.
#
# A commit the API does not give (a pull request from a fork) fails, unless
# GITHUB_ANCHORS_SKIP_UNREACHABLE=1: then the check is skipped, said on
# stdout, and the push to main checks it. GH chooses the gh to run (for the
# tests), GITHUB_REPOSITORY the repository (tett23/golem unless set), and
# GOLEM_ROOT the root with docs/diagnostics/ (this repository unless set).
set -eu
[ $# -eq 1 ] || {
  echo "usage: github-anchors.sh COMMIT" >&2
  exit 2
}
COMMIT=$1
case "$COMMIT" in
  "" | *[!0-9a-f]*) echo "github-anchors: not a commit: $COMMIT" >&2; exit 2 ;;
esac
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=${GOLEM_ROOT:-$(cd "$HERE/../.." && pwd)}
DIR=$ROOT/docs/diagnostics
[ -d "$DIR" ] || { echo "github-anchors: no $DIR" >&2; exit 1; }
GH=${GH:-gh}
REPO=${GITHUB_REPOSITORY:-tett23/golem}
TMP=$(mktemp -d)
trap 'rm -rf "${TMP:?}"' EXIT

TOTAL=0
MISSING=0
for md in "$DIR"/*.md; do
  [ -f "$md" ] || continue
  name=docs/diagnostics/${md##*/}
  sed -n 's/^## \([GE][0-9][0-9]*\)$/\1/p' "$md" >"$TMP/codes"
  [ -s "$TMP/codes" ] || continue
  if ! $GH api "repos/$REPO/contents/$name?ref=$COMMIT" -H 'Accept: application/vnd.github.html' >"$TMP/html"; then
    if [ "${GITHUB_ANCHORS_SKIP_UNREACHABLE-}" = 1 ]; then
      echo "github-anchors: skipped: the API does not give $name of $COMMIT (a pull request from a fork); the push to main checks it"
      exit 0
    fi
    echo "github-anchors: cannot fetch $name of $COMMIT rendered by GitHub" >&2
    exit 1
  fi
  while IFS= read -r code; do
    lower=$(printf '%s' "$code" | tr 'GE' 'ge')
    if ! grep -qF "id=\"user-content-$lower\"" "$TMP/html"; then
      echo "github-anchors: no id=\"user-content-$lower\" for $code in the HTML of $name of GitHub" >&2
      MISSING=$((MISSING + 1))
    fi
    TOTAL=$((TOTAL + 1))
  done <"$TMP/codes"
done
[ "$TOTAL" -gt 0 ] || { echo "github-anchors: no heading of a code in $DIR" >&2; exit 1; }
[ "$MISSING" -eq 0 ] || exit 1
echo "github-anchors: $TOTAL codes, each with its id in the HTML of GitHub"
