#!/bin/sh
# Checks that a project for print that golem new made builds with crop
# marks and passes golem preflight as it is (root ADR 0829 A1, A2).
#
#   new-print-project.sh GOLEM FONTS
#
# GOLEM is the executable, and FONTS the directory with the fonts of the
# templates and their license documents (manual/fonts, which
# scripts/manual/fetch-fonts.sh fills). For the Japanese and the English
# template, it runs golem new --no-fonts, puts in place the files that
# golem new names, and edits nothing. Then, for each value of --marks,
# golem build --profile prod and golem preflight, both with --format json,
# must exit with 0 and write the empty list of diagnostics, and the build
# must write a PDF. Anything else is written to stderr, and the exit code
# is 1.
set -eu
[ $# -eq 2 ] || { echo "usage: new-print-project.sh GOLEM FONTS" >&2; exit 2; }
fail() {
  printf 'new-print-project: %s\n' "$*" >&2
  exit 1
}
[ -x "$1" ] || fail "no executable $1"
[ -d "$2" ] || fail "no directory $2"
GOLEM=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
FONTS=$(cd "$2" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT

# clean PROJECT ARG...: golem ARG... --format json in PROJECT exits with 0
# and writes no diagnostic
clean() {
  p=$1
  shift
  (cd "$WORK/$p" && "$GOLEM" "$@" --format json) 2>"$WORK/err" || fail "golem $* in $p: $(cat "$WORK/err")"
  [ "$(cat "$WORK/err")" = "[]" ] || fail "golem $* in $p wrote diagnostics: $(cat "$WORK/err")"
}

for language in ja en; do
  (cd "$WORK" && "$GOLEM" new --no-fonts --language "$language" "$language") 2>"$WORK/new.err" ||
    fail "golem new --language $language: $(cat "$WORK/new.err")"
  # the lines "  <project>/fonts/<file> (<URL>)" of the files to place
  sed -n "s|^  $language/fonts/\([^ ]*\) (.*|\1|p" "$WORK/new.err" >"$WORK/files"
  [ -s "$WORK/files" ] || fail "golem new --no-fonts --language $language names no font to place: $(cat "$WORK/new.err")"
  mkdir -p "$WORK/$language/fonts"
  while IFS= read -r file; do
    cp "$FONTS/$file" "$WORK/$language/fonts/" || fail "no $file in $FONTS"
  done <"$WORK/files"
  for marks in japanese western none; do
    rm -rf "${WORK:?}/${language:?}/build"
    clean "$language" build --profile prod --marks "$marks"
    [ -n "$(find "$WORK/$language/build/pdf" -name '*.pdf' 2>/dev/null)" ] ||
      fail "golem build --profile prod --marks $marks in $language wrote no PDF"
    clean "$language" preflight --marks "$marks"
    echo "$language, --marks $marks: built and passed"
  done
done
