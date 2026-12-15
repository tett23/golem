#!/bin/sh
# Builds the sample books of samples/ to PDF and puts their PDFs and a
# README made from samples/books.tsv into golem-samples-<tag>.zip (root
# ADR 0716).
#
# Usage: sample-books.sh [--keep-going] SAMPLES GOLEM TAG OUT
#
#   SAMPLES  the directory of the sample books (samples/ of the repository)
#   GOLEM    the golem that builds them
#   TAG      the tag of the release, or the commit of a nightly build; the
#            README links to the manuscripts of the books at it
#   OUT      the directory to write golem-samples-<TAG>.zip into
#
# A sample book is a directory under SAMPLES with manifest.toml. The paths
# of the rows of SAMPLES/books.tsv must be exactly those directories. The
# script runs every SAMPLES/*/prepare.sh and SAMPLES/*/prepare-fonts.sh in
# the order of their paths, then `GOLEM build --target pdf` in each book,
# in the order of books.tsv. A book fails when golem ends with a code that
# is not 0 or when its build/pdf/ has not exactly one PDF. Without
# --keep-going, the first book that fails stops the script with no zip.
# With --keep-going, every book is built, the zip has the books that were
# built, its README lists the paths of those that failed, the paths go to
# $GITHUB_STEP_SUMMARY when it is set, and the script ends with 1.
#
# The zip is the same bytes for the same input: every file in it has the
# time 1980-01-01 00:00 UTC and the mode 644, and its entries are in the
# order of their names, with no directory entry and no extra field.
#
# Exit codes: 0 the zip is made; 1 no book, a list that differs, a
# preparing script or a book that fails; 2 a usage error.
set -eu

usage() {
  echo "usage: sample-books.sh [--keep-going] SAMPLES GOLEM TAG OUT" >&2
  exit 2
}

KEEP_GOING=0
if [ "${1:-}" = --keep-going ]; then
  KEEP_GOING=1
  shift
fi
[ $# -eq 4 ] || usage
SAMPLES=$1 GOLEM=$2 TAG=$3 OUT=$4
case $TAG in
  '' | *[!A-Za-z0-9._-]*)
    echo "sample-books: the tag must be letters, digits, '.', '_' and '-': $TAG" >&2
    exit 2
    ;;
esac
[ -d "$SAMPLES" ] || {
  echo "sample-books: no directory $SAMPLES" >&2
  exit 2
}
SAMPLES=$(cd "$SAMPLES" && pwd)
case $GOLEM in
  /*) ;;
  */*) GOLEM=$(pwd)/$GOLEM ;;
esac
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
NAME=golem-samples-$TAG
ZIP=$OUT/$NAME.zip
rm -f "$ZIP"

WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
LIST=$SAMPLES/books.tsv
TAB=$(printf '\t')

# 1. the rows of books.tsv against the directories with manifest.toml
if [ -f "$LIST" ]; then
  if [ "$(sed -n 1p "$LIST")" != "path${TAB}title${TAB}contents${TAB}checks" ]; then
    echo "sample-books: the first line of $LIST is not path, title, contents and checks" >&2
    exit 1
  fi
  bad=$(awk -F '\t' 'NR > 1 && (NF != 4 || $1 == "" || $2 == "" || $3 == "" || $4 == "") { print NR }' "$LIST")
  if [ -n "$bad" ]; then
    echo "sample-books: these lines of $LIST do not have four columns that are not empty: $bad" | tr '\n' ' ' >&2
    echo >&2
    exit 1
  fi
  sed 1d "$LIST" | cut -f 1 >"$WORK/rows"
else
  : >"$WORK/rows"
fi
LC_ALL=C sort "$WORK/rows" >"$WORK/listed"
dups=$(LC_ALL=C uniq -d "$WORK/listed")
if [ -n "$dups" ]; then
  printf 'sample-books: a path is in more than one row of %s: %s\n' "$LIST" "$dups" >&2
  exit 1
fi
(cd "$SAMPLES" && find . -name manifest.toml -type f) |
  sed -e 's|^\./||' -e 's|/manifest\.toml$||' | LC_ALL=C sort >"$WORK/books"
if [ ! -s "$WORK/listed" ] && [ ! -s "$WORK/books" ]; then
  echo "sample-books: no sample book to attach: $SAMPLES has no manifest.toml and $LIST no row" >&2
  exit 1
fi
LC_ALL=C comm -23 "$WORK/listed" "$WORK/books" >"$WORK/no-manifest"
LC_ALL=C comm -13 "$WORK/listed" "$WORK/books" >"$WORK/no-row"
if [ -s "$WORK/no-manifest" ] || [ -s "$WORK/no-row" ]; then
  while IFS= read -r p; do
    printf 'sample-books: %s is in %s but has no manifest.toml\n' "$p" "$LIST" >&2
  done <"$WORK/no-manifest"
  while IFS= read -r p; do
    printf 'sample-books: %s has manifest.toml but no row in %s\n' "$p" "$LIST" >&2
  done <"$WORK/no-row"
  exit 1
fi

# 2. the preparing scripts, in the order of their paths
for s in "$SAMPLES"/*/prepare.sh "$SAMPLES"/*/prepare-fonts.sh; do
  [ -f "$s" ] && printf '%s\n' "$s"
done | LC_ALL=C sort >"$WORK/prepare"
while IFS= read -r s; do
  printf 'sample-books: running %s\n' "${s#"$SAMPLES"/}" >&2
  if ! sh "$s" </dev/null >&2; then
    printf 'sample-books: %s failed\n' "${s#"$SAMPLES"/}" >&2
    exit 1
  fi
done <"$WORK/prepare"

# 3, 4 and 5. each book, in the order of books.tsv; its PDF as
# <path with / as ->.pdf
STAGE=$WORK/stage/$NAME
mkdir -p "$STAGE"
: >"$WORK/failed"
: >"$WORK/built"
while IFS= read -r p; do
  printf 'sample-books: building %s\n' "$p" >&2
  code=0
  (cd "$SAMPLES/$p" && "$GOLEM" build --target pdf) </dev/null >&2 || code=$?
  reason=
  if [ "$code" -ne 0 ]; then
    reason="golem build ended with $code"
  else
    n=0
    for f in "$SAMPLES/$p"/build/pdf/*.pdf; do
      [ -f "$f" ] || continue
      n=$((n + 1))
      pdf=$f
    done
    [ "$n" -eq 1 ] || reason="build/pdf/ has $n PDFs, not one"
  fi
  if [ -n "$reason" ]; then
    printf 'sample-books: %s: %s\n' "$p" "$reason" >&2
    printf '%s\n' "$p" >>"$WORK/failed"
    [ "$KEEP_GOING" = 1 ] || exit 1
    continue
  fi
  cp "$pdf" "$STAGE/$(printf '%s' "$p" | tr / -).pdf"
  printf '%s\n' "$p" >>"$WORK/built"
done <"$WORK/rows"

# 6. the README, in the order of the rows
{
  printf '# Golem の見本の本（%s）\n\n' "$TAG"
  printf 'この zip は、Golem の %s で組んだ見本の本の PDF を集めたものである。\n' "$TAG"
  printf '原稿は zip に入れず、本ごとのリンクの先の GitHub のディレクトリに置く。\n'
  sed 1d "$LIST" | while IFS="$TAB" read -r p title contents checks; do
    grep -Fqx -- "$p" "$WORK/built" || continue
    printf '\n## %s\n\n' "$title"
    printf '%s\n' "- PDF: \`$(printf '%s' "$p" | tr / -).pdf\`" \
      "- 内容: $contents" \
      "- 確かめられること: $checks" \
      "- 原稿: https://github.com/tett23/golem/tree/$TAG/samples/$p"
  done
  if [ -s "$WORK/failed" ]; then
    printf '\n## 組めなかった本\n\n'
    printf '次の本は組めなかったので、この zip に入っていない。\n\n'
    sed 's/^/- /' "$WORK/failed"
  fi
} >"$STAGE/README.md"

# 7. the zip, the same bytes for the same input
(
  cd "$WORK/stage"
  find "$NAME" -type f -exec chmod 644 {} +
  find "$NAME" -type f -exec env TZ=UTC touch -t 198001010000.00 {} +
  find "$NAME" -type f | LC_ALL=C sort | TZ=UTC zip -q -X -D "$WORK/$NAME.zip" -@
)
mv "$WORK/$NAME.zip" "$ZIP"
printf '%s\n' "$ZIP"

if [ -s "$WORK/failed" ]; then
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    {
      printf '## 組めなかった見本の本\n\n'
      sed 's/^/- `/; s/$/`/' "$WORK/failed"
    } >>"$GITHUB_STEP_SUMMARY"
  fi
  echo "sample-books: some books failed; the zip has the others" >&2
  exit 1
fi
