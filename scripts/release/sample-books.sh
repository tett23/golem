#!/bin/sh
# Builds the sample books of samples/ to PDF and puts their PDFs and a
# README made from samples/books.tsv into golem-samples-<tag>.zip (root
# ADR 0716).
#
# Usage: sample-books.sh [--keep-going] SAMPLES GOLEM TAG OUT
#        sample-books.sh --check SAMPLES
#
#   SAMPLES  the directory of the sample books (samples/ of the repository)
#   GOLEM    the golem that builds them
#   TAG      the tag of the release, or the commit of a nightly build; the
#            README links to the manuscripts of the books at it
#   OUT      the directory to write golem-samples-<TAG>.zip into
#
# A sample book is a directory under SAMPLES with manifest.toml.
# SAMPLES/books.tsv has a row for each book of the zip, and
# SAMPLES/books-excluded.tsv (path and reason; it may be absent) the
# directories that are left out of it. Every row of books.tsv must be a
# book; every book must have a row there, or be a directory of
# books-excluded.tsv or under one; every row of books-excluded.tsv must be a
# directory; and no path is in both (root ADR 0781). A book with a row is
# built even under an excluded directory. --check checks the two lists
# alone: it runs nothing and writes no zip. Without it, the script runs every SAMPLES/*/prepare.sh and SAMPLES/*/prepare-fonts.sh in
# the order of their paths, then `GOLEM build --target pdf --profile prod` in each book,
# in the order of books.tsv. A book fails when golem ends with a code that
# is not 0 or when its build/pdf/ has not exactly one PDF besides the
# sheets that its production.json names (root ADR 0847). Without
# --keep-going, the first book that fails stops the script with no zip.
# With --keep-going, every book is built, the zip has the books that were
# built, its README lists the paths of those that failed, the paths go to
# $GITHUB_STEP_SUMMARY when it is set, and the script ends with 1.
#
# The zip is the same bytes for the same input: every file in it has the
# time 1980-01-01 00:00 UTC and the mode 644, and its entries are in the
# order of their names, with no directory entry and no extra field.
#
# Exit codes: 0 the zip is made, or with --check the lists are right; 1 no book, a list that differs, a
# preparing script or a book that fails; 2 a usage error.
set -eu

usage() {
  echo "usage: sample-books.sh [--keep-going] SAMPLES GOLEM TAG OUT" >&2
  echo "       sample-books.sh --check SAMPLES" >&2
  exit 2
}

KEEP_GOING=0
CHECK=0
case ${1:-} in
  --keep-going)
    KEEP_GOING=1
    shift
    ;;
  --check)
    CHECK=1
    shift
    ;;
esac
if [ "$CHECK" = 1 ]; then
  [ $# -eq 1 ] || usage
  SAMPLES=$1
else
  [ $# -eq 4 ] || usage
  SAMPLES=$1 GOLEM=$2 TAG=$3 OUT=$4
  case $TAG in
    '' | *[!A-Za-z0-9._-]*)
      echo "sample-books: the tag must be letters, digits, '.', '_' and '-': $TAG" >&2
      exit 2
      ;;
  esac
fi
[ -d "$SAMPLES" ] || {
  echo "sample-books: no directory $SAMPLES" >&2
  exit 2
}
SAMPLES=$(cd "$SAMPLES" && pwd)
if [ "$CHECK" = 0 ]; then
  case $GOLEM in
    /*) ;;
    */*) GOLEM=$(pwd)/$GOLEM ;;
  esac
  mkdir -p "$OUT"
  OUT=$(cd "$OUT" && pwd)
  NAME=golem-samples-$TAG
  ZIP=$OUT/$NAME.zip
  rm -f "$ZIP"
fi

WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
LIST=$SAMPLES/books.tsv
EXCLUDED=$SAMPLES/books-excluded.tsv
TAB=$(printf '\t')

# 1. the rows of books.tsv and of books-excluded.tsv against the
# directories with manifest.toml (root ADR 0781 I5)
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
if [ -f "$EXCLUDED" ]; then
  if [ "$(sed -n 1p "$EXCLUDED")" != "path${TAB}reason" ]; then
    echo "sample-books: the first line of $EXCLUDED is not path and reason" >&2
    exit 1
  fi
  bad=$(awk -F '\t' 'NR > 1 && (NF != 2 || $1 == "" || $2 == "") { print NR }' "$EXCLUDED")
  if [ -n "$bad" ]; then
    echo "sample-books: these lines of $EXCLUDED do not have two columns that are not empty: $bad" | tr '\n' ' ' >&2
    echo >&2
    exit 1
  fi
  sed 1d "$EXCLUDED" | cut -f 1 | LC_ALL=C sort -u >"$WORK/excluded"
else
  : >"$WORK/excluded"
fi
(cd "$SAMPLES" && find . -name manifest.toml -type f) |
  sed -e 's|^\./||' -e 's|/manifest\.toml$||' | LC_ALL=C sort >"$WORK/books"
if [ ! -s "$WORK/listed" ] && [ ! -s "$WORK/books" ]; then
  echo "sample-books: no sample book to attach: $SAMPLES has no manifest.toml and $LIST no row" >&2
  exit 1
fi
LC_ALL=C comm -23 "$WORK/listed" "$WORK/books" >"$WORK/no-manifest"
# the books without a row, but those at an excluded path or under one
LC_ALL=C comm -13 "$WORK/listed" "$WORK/books" | awk -v list="$WORK/excluded" '
  BEGIN { while ((getline line < list) > 0) excluded[line] = 1 }
  {
    p = $0
    while (!(p in excluded) && match(p, /\/[^\/]*$/)) p = substr(p, 1, RSTART - 1)
    if (!(p in excluded)) print
  }' >"$WORK/no-row"
LC_ALL=C comm -12 "$WORK/listed" "$WORK/excluded" >"$WORK/both"
while IFS= read -r p; do
  [ -d "$SAMPLES/$p" ] || printf '%s\n' "$p"
done <"$WORK/excluded" >"$WORK/no-directory"
if [ -s "$WORK/no-manifest" ] || [ -s "$WORK/no-row" ] || [ -s "$WORK/both" ] || [ -s "$WORK/no-directory" ]; then
  while IFS= read -r p; do
    printf 'sample-books: %s is in %s but has no manifest.toml\n' "$p" "$LIST" >&2
  done <"$WORK/no-manifest"
  while IFS= read -r p; do
    printf 'sample-books: %s has manifest.toml but no row in %s\n' "$p" "$LIST" >&2
  done <"$WORK/no-row"
  while IFS= read -r p; do
    printf 'sample-books: %s is in both %s and %s\n' "$p" "$LIST" "$EXCLUDED" >&2
  done <"$WORK/both"
  while IFS= read -r p; do
    printf 'sample-books: %s is in %s but is not a directory\n' "$p" "$EXCLUDED" >&2
  done <"$WORK/no-directory"
  exit 1
fi
[ "$CHECK" = 0 ] || exit 0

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
  (cd "$SAMPLES/$p" && "$GOLEM" build --target pdf --profile prod) </dev/null >&2 || code=$?
  reason=
  if [ "$code" -ne 0 ]; then
    reason="golem build ended with $code"
  else
    n=0
    # the first "pdf" of production.json is the book, the others its parts
    : >"$WORK/parts"
    production=$SAMPLES/$p/build/pdf/production.json
    [ ! -f "$production" ] || grep -o '"pdf": *"[^"]*"' "$production" | sed -e 1d -e 's/^"pdf": *"//' -e 's/"$//' >"$WORK/parts"
    for f in "$SAMPLES/$p"/build/pdf/*.pdf; do
      [ -f "$f" ] || continue
      ! grep -Fqx -- "${f##*/}" "$WORK/parts" || continue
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
