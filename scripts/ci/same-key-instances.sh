#!/bin/sh
# Checks that the instances of SameKey written by hand are the ones listed in
# scripts/ci/same-key-instances.txt, each with the reason it is not derived
# (root ADR 0898 I5).
#
#   same-key-instances.sh [ROOT]
#
# An instance is FILE:HEAD, HEAD being the text from after the word instance
# to its where or its end, with the spaces as one, for the Haskell files under
# ROOT/modules/*/src, ROOT/modules/*/src-* and ROOT/modules/*/app. An instance
# of a deriving clause or of a standalone deriving of the class is not written
# by hand: it compares every field of every constructor. A deriving newtype or
# via is, as FILE: and the clause: what it compares is written elsewhere. An
# instance that is not listed, or a listed one that is gone, is written to
# stderr, and the exit code is 1. A line of the list is FILE:HEAD, then # and
# the reason; blank lines and lines that start with # are skipped.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=${1:-$HERE/../..}
ROOT=$(cd "$ROOT" && pwd)
LIST=$ROOT/scripts/ci/same-key-instances.txt
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT

(cd "$ROOT" && find modules \( -path 'modules/*/src/*' -o -path 'modules/*/src-*/*' -o -path 'modules/*/app/*' \) -name '*.hs' -exec grep -l SameKey {} +) | LC_ALL=C sort >"$WORK/files"
while read -r f; do
  LC_ALL=C awk -v file="$f" '
    # a declaration: a line that starts at the margin, and the indented and blank lines after it
    function done_(  head, h) {
      if (decl == "") return
      gsub(/[ \t]+/, " ", decl)
      gsub(/\{-# *(OVERLAPPING|OVERLAPPABLE|OVERLAPS|INCOHERENT) *#-\} */, "", decl)
      if (decl ~ /^instance / && decl ~ /[^A-Za-z0-9_]SameKey[^A-Za-z0-9_]/) {
        head = substr(decl, 10)
        sub(/ where( .*)?$/, "", head)
        sub(/ $/, "", head)
        # the class of the head, not of its context
        h = head; sub(/^.*=> /, "", h)
        if (h ~ /^([A-Z][A-Za-z0-9_]*\.)*SameKey /) print file ":" head
      } else if (decl ~ /deriving (newtype|via)[^A-Za-z0-9_]/ || decl ~ /deriving .* via /) {
        rest = decl
        while (match(rest, /deriving (newtype )?(\([^)]*\)|[A-Za-z0-9_.]+)( via [^ ]+)?/)) {
          h = substr(rest, RSTART, RLENGTH)
          if (h ~ /[^A-Za-z0-9_]SameKey/ && (h ~ /deriving newtype/ || h ~ / via /)) print file ":" h
          rest = substr(rest, RSTART + RLENGTH)
        }
      }
      decl = ""
    }
    {
      line = $0
      sub(/\r$/, "", line)
      # the comments: blocks, which may nest and span lines, and to the end of the line; pragmas stay
      out = ""
      while (line != "") {
        two = substr(line, 1, 2)
        if (depth > 0) {
          if (two == "{-") { depth++; line = substr(line, 3) }
          else if (two == "-}") { depth--; line = substr(line, 3) }
          else line = substr(line, 2)
        } else if (two == "{-" && substr(line, 1, 3) != "{-#") { depth = 1; line = substr(line, 3) }
        else if (line ~ /^--+([^!#$%&*+.\/<=>?@\\^|~:-]|$)/) line = ""
        else { out = out substr(line, 1, 1); line = substr(line, 2) }
      }
      if (out ~ /^[^ \t]/) done_()
      decl = decl " " out
      if (decl ~ /^ [^ \t]/ && out ~ /^[^ \t]/) decl = out
    }
    END { done_() }
  ' "$ROOT/$f"
done <"$WORK/files" | LC_ALL=C sort >"$WORK/found"

sed -e '/^#/d' -e '/^[[:space:]]*$/d' -e 's/[[:space:]]*#.*$//' "$LIST" | LC_ALL=C sort >"$WORK/listed"
status=0
LC_ALL=C comm -23 "$WORK/found" "$WORK/listed" >"$WORK/new"
LC_ALL=C comm -13 "$WORK/found" "$WORK/listed" >"$WORK/gone"
while IFS= read -r line; do
  printf 'same-key-instances: not in scripts/ci/same-key-instances.txt: %s\n' "$line" >&2
  status=1
done <"$WORK/new"
while IFS= read -r line; do
  printf 'same-key-instances: listed and not in the sources: %s\n' "$line" >&2
  status=1
done <"$WORK/gone"
exit "$status"
