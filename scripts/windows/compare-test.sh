#!/bin/sh
# Tests of scripts/windows/compare.sh (root ADR 0668 I1). Run on Linux:
#
#   sh scripts/windows/compare-test.sh
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
COMPARE=$ROOT/scripts/windows/compare.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
failures=0

# side DIR: a directory as outputs.ps1 writes it, from the files already in
# DIR/files, with one exit line
side() {
  (
    cd "$1/files"
    find . -type f | sed 's|^\./||' | while IFS= read -r f; do
      printf '%s\t%s\t%s\n' "$f" "$(wc -c < "$f" | tr -d ' ')" "$(sha256sum "$f" | cut -d' ' -f1)"
    done
    printf 'exit/sample\t0\n'
  ) | LC_ALL=C sort > "$1/list.tsv"
}

# fresh NAME: two sides with the same text file and the same ZIP
fresh() {
  for s in linux windows; do
    d=$TMP/$1/$s
    mkdir -p "$d/files/sample/build/text" "$d/zip"
    printf 'line one\nline two\n' > "$d/files/sample/build/text/a.txt"
    printf 'chapter\n' > "$d/zip/c.xhtml"
    touch -t 202601010000 "$d/zip/c.xhtml"
    (cd "$d/zip" && TZ=UTC zip -q -X "$d/files/sample/book.epub" c.xhtml)
    rm -r "$d/zip"
  done
}

expect() {
  want=$1 name=$2
  shift 2
  code=0
  sh "$COMPARE" "$@" > "$TMP/out" 2>&1 || code=$?
  if { [ "$want" = pass ] && [ "$code" = 0 ]; } || { [ "$want" = fail ] && [ "$code" = 1 ]; }; then
    echo "ok: $name"
  else
    echo "FAILED: $name (exit $code)"
    cat "$TMP/out"
    failures=$((failures + 1))
  fi
}

fresh same
side "$TMP/same/linux"
side "$TMP/same/windows"
expect pass "root_adr0668_i1_raw: the same bytes pass" "$TMP/same/linux" "$TMP/same/windows"

# only the newlines differ: CRLF is another output, not converted
fresh newline
printf 'line one\r\nline two\r\n' > "$TMP/newline/windows/files/sample/build/text/a.txt"
side "$TMP/newline/linux"
side "$TMP/newline/windows"
expect fail "root_adr0668_i1_raw: only the newlines differ" "$TMP/newline/linux" "$TMP/newline/windows"
grep -q 'sample/build/text/a.txt: .*differ' "$TMP/out" || { echo "FAILED: the first differing byte is not shown"; cat "$TMP/out"; failures=$((failures + 1)); }

# only the time of the entry in the ZIP differs
fresh zip
d=$TMP/zip/windows
rm "$d/files/sample/book.epub"
mkdir "$d/zip"
printf 'chapter\n' > "$d/zip/c.xhtml"
touch -t 202601010002 "$d/zip/c.xhtml"
(cd "$d/zip" && TZ=UTC zip -q -X "$d/files/sample/book.epub" c.xhtml)
rm -r "$d/zip"
side "$TMP/zip/linux"
side "$d"
expect fail "root_adr0668_i1_raw: only the time in the ZIP differs" "$TMP/zip/linux" "$d"

# a file that only one side has (root_adr0668_i2_missing)
fresh extra
printf 'x' > "$TMP/extra/windows/files/sample/build/text/b.txt"
side "$TMP/extra/linux"
side "$TMP/extra/windows"
expect fail "root_adr0668_i2_missing: a missing file on one side" "$TMP/extra/linux" "$TMP/extra/windows"

# a missing file on Windows side (root_adr0668_i2_missing)
fresh missing
rm "$TMP/missing/windows/files/sample/build/text/a.txt"
side "$TMP/missing/linux"
side "$TMP/missing/windows"
expect fail "root_adr0668_i2_missing: Windows output missing" "$TMP/missing/linux" "$TMP/missing/windows"

# a list that does not match its own files
fresh forged
side "$TMP/forged/linux"
side "$TMP/forged/windows"
printf 'changed\n' > "$TMP/forged/windows/files/sample/build/text/a.txt"
cp "$TMP/forged/linux/list.tsv" "$TMP/forged/windows/list.tsv"
expect fail "root_adr0668_i1_raw: a list that its files do not match" "$TMP/forged/linux" "$TMP/forged/windows"

# an empty list on both sides
mkdir -p "$TMP/empty/linux/files" "$TMP/empty/windows/files"
: > "$TMP/empty/linux/list.tsv"
: > "$TMP/empty/windows/list.tsv"
expect fail "root_adr0668_i1_raw: empty lists" "$TMP/empty/linux" "$TMP/empty/windows"

# another exit code
fresh exit
side "$TMP/exit/linux"
side "$TMP/exit/windows"
sed 's/^exit\/sample\t0$/exit\/sample\t1/' "$TMP/exit/windows/list.tsv" > "$TMP/exit/l" && mv "$TMP/exit/l" "$TMP/exit/windows/list.tsv"
expect fail "root_adr0668_i1_raw: another exit code" "$TMP/exit/linux" "$TMP/exit/windows"

[ "$failures" = 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"
