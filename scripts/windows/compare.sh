#!/bin/sh
# Compares the outputs of Linux and Windows of one run (root ADR 0668 I1):
#
#   compare.sh LINUX WINDOWS
#
# LINUX and WINDOWS are the directories that scripts/windows/outputs.ps1
# wrote: list.tsv and files/. The lists are not trusted: each is recomputed
# from its files, and a list that does not match its own files fails. Then
# the two lists must be equal. An empty list, a missing or extra path, a
# different length, a different SHA-256, or a different exit code fails;
# for a file of both, the first differing byte is shown with both hashes.
# Nothing is converted before the comparison.
set -eu
[ $# -eq 2 ] || { echo "usage: compare.sh LINUX WINDOWS" >&2; exit 2; }
LINUX=$1
WINDOWS=$2
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
status=0

# recompute DIR OUT: the list of DIR from its files, with its exit lines
recompute() {
  (
    cd "$1/files"
    find . -type f | sed 's|^\./||' | while IFS= read -r f; do
      printf '%s\t%s\t%s\n' "$f" "$(wc -c < "$f" | tr -d ' ')" "$(sha256sum "$f" | cut -d' ' -f1)"
    done
  ) > "$TMP/files"
  grep '^exit/' "$1/list.tsv" >> "$TMP/files" || true
  LC_ALL=C sort "$TMP/files" > "$2"
}

for side in LINUX WINDOWS; do
  eval "dir=\$$side"
  if [ ! -s "$dir/list.tsv" ] || [ -z "$(grep -v '^exit/' "$dir/list.tsv" || true)" ]; then
    echo "compare: the list of $side is missing or has no output" >&2
    exit 1
  fi
  recompute "$dir" "$TMP/$side"
  LC_ALL=C sort "$dir/list.tsv" > "$TMP/$side.listed"
  if ! cmp -s "$TMP/$side" "$TMP/$side.listed"; then
    echo "compare: the list of $side does not match its files:" >&2
    diff "$TMP/$side.listed" "$TMP/$side" >&2 || true
    status=1
  fi
done
[ "$status" = 0 ] || exit 1

if cmp -s "$TMP/LINUX" "$TMP/WINDOWS"; then
  printf 'compare: %s entries are the same on Linux and Windows\n' "$(wc -l < "$TMP/LINUX" | tr -d ' ')"
  exit 0
fi
echo "compare: Linux and Windows differ (< Linux, > Windows):" >&2
diff "$TMP/LINUX" "$TMP/WINDOWS" >&2 || true
cut -f1 "$TMP/LINUX" | grep -v '^exit/' > "$TMP/l.paths" || true
cut -f1 "$TMP/WINDOWS" | grep -v '^exit/' > "$TMP/w.paths" || true
LC_ALL=C comm -12 "$TMP/l.paths" "$TMP/w.paths" | while IFS= read -r f; do
  if ! cmp -s "$LINUX/files/$f" "$WINDOWS/files/$f"; then
    first=$(cmp "$LINUX/files/$f" "$WINDOWS/files/$f" 2>&1 | head -n 1 || true)
    printf 'compare: %s: %s; Linux %s, Windows %s\n' "$f" "$first" \
      "$(sha256sum "$LINUX/files/$f" | cut -d' ' -f1)" \
      "$(sha256sum "$WINDOWS/files/$f" | cut -d' ' -f1)" >&2
  fi
done
exit 1
