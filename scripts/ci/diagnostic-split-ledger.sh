#!/bin/sh
# Checks the ledger of the diagnostic codes root ADR 0547 split
# (docs/diagnostics/migrations/root-adr-0547.md, root ADR 0744) against the
# audit and the catalog of docs/diagnostics/:
#
# - I1: the codes of the table 候補 are the codes of the headings `### ` of
#   the section 候補 of the audit, each once, each with one of the four
#   ways of 0547 (分割, 採択済み, 統合を維持, 発生条件が無くなった).
# - I4: every code of the catalog has one section. For each row of the
#   table 組 (the old code, the code a cause moved to, its state), the state
#   is 使用中, 廃止 or 作らなかった; a code of 使用中 or 廃止 has a section
#   in that state, and a code of 作らなかった has none. When the old code
#   and the code it moved to are both in use, the section of the old code
#   writes the code.
# - I6: the rows of the table 組 whose old code is a notice are the rows of
#   the table notice の組.
#
#   diagnostic-split-ledger.sh
#
# Each violation is one line on stderr, `diagnostic-split-ledger: ...`, and
# the exit code is 1. Exit code 2: the ledger, the audit or the catalog
# cannot be read. GOLEM_ROOT sets the root of the repository (the tests use
# it).
set -u
ROOT=${GOLEM_ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}
cd "$ROOT" || exit 2

LEDGER=docs/diagnostics/migrations/root-adr-0547.md
AUDIT=docs/audits/2026-11-17-diagnostic-cause-audit.md
DIR=docs/diagnostics

cannot() {
  printf 'diagnostic-split-ledger: %s\n' "$*" >&2
  exit 2
}
[ -f "$LEDGER" ] || cannot "no ledger: $LEDGER"
[ -f "$AUDIT" ] || cannot "no audit: $AUDIT"
ls "$DIR"/*.md >/dev/null 2>&1 || cannot "no catalog in $DIR"

WORK=$(mktemp -d) || cannot "no temporary directory"
trap 'rm -rf "$WORK"' EXIT

# rows SECTION: the cells of the rows of the table of the section `## SECTION`
# of the ledger whose first cell is a code, separated by tabs
rows() {
  awk -v want="## $1" '
    /^## / { here = ($0 == want); next }
    here && /^\| *[GE][0-9][0-9][0-9][0-9][0-9] *\|/ {
      line = $0
      sub(/^\| */, "", line)
      sub(/ *\| *$/, "", line)
      n = split(line, cells, / *\| */)
      out = cells[1]
      for (i = 2; i <= n; i++) out = out "\t" cells[i]
      print out
    }
  ' "$LEDGER"
}

# the catalog: code, state, severity, file of each section
for f in "$DIR"/*.md; do
  awk -v file="$f" '
    function flush() { if (code != "") print code "\t" state "\t" sev "\t" file }
    /^## [GE][0-9][0-9][0-9][0-9][0-9]$/ { flush(); code = substr($0, 4); state = ""; sev = ""; next }
    /^## / { flush(); code = ""; next }
    code != "" && /^- 状態: / { state = substr($0, length("- 状態: ") + 1) }
    code != "" && /^- 重大度: / { sev = substr($0, length("- 重大度: ") + 1) }
    END { flush() }
  ' "$f"
done >"$WORK/catalog"

FOUND=0
ng() {
  printf 'diagnostic-split-ledger: %s\n' "$*" >&2
  FOUND=1
}

# I4: one section for a code
cut -f1 "$WORK/catalog" | sort | uniq -d >"$WORK/dup"
while read -r c; do ng "$c has two or more sections in the catalog"; done <"$WORK/dup"

# I1: the candidates
awk '/^## / { here = ($0 == "## 候補"); next } here && /^### [GE][0-9][0-9][0-9][0-9][0-9]$/ { print $2 }' "$AUDIT" | sort >"$WORK/audit"
[ -s "$WORK/audit" ] || cannot "no candidates in $AUDIT"
rows 候補 >"$WORK/cand"
cut -f1 "$WORK/cand" | sort >"$WORK/ledger"
uniq -d "$WORK/ledger" | while read -r c; do printf 'diagnostic-split-ledger: the candidate %s is in the ledger twice\n' "$c" >&2; done
[ -z "$(uniq -d "$WORK/ledger")" ] || FOUND=1
comm -23 "$WORK/audit" "$WORK/ledger" >"$WORK/missing"
while read -r c; do ng "the candidate $c of the audit is not in the ledger"; done <"$WORK/missing"
comm -13 "$WORK/audit" "$WORK/ledger" | sort -u >"$WORK/extra"
while read -r c; do ng "$c is in the ledger but not a candidate of the audit"; done <"$WORK/extra"
TAB=$(printf '\t')
while IFS=$TAB read -r c way _; do
  case $way in
    分割 | 採択済み | 統合を維持 | 発生条件が無くなった) ;;
    *) ng "the candidate $c has a way that is none of the four: $way" ;;
  esac
done <"$WORK/cand"

# section CODE: the lines of the section of CODE
section() {
  file=$(awk -F "$TAB" -v c="$1" '$1 == c { print $4; exit }' "$WORK/catalog")
  [ -n "$file" ] && awk -v h="## $1" '$0 == h { p = 1; next } /^## / { p = 0 } p' "$file"
}
field() { awk -F "$TAB" -v c="$1" -v i="$2" '$1 == c { print $i; exit }' "$WORK/catalog"; }

# I4 and I6: the pairs
rows 組 >"$WORK/pairs"
rows 'notice の組' | cut -f1,2 | sort >"$WORK/notices"
: >"$WORK/notice-pairs"
while IFS=$TAB read -r old new state _; do
  case $state in
    使用中 | 廃止)
      got=$(field "$new" 2)
      if [ -z "$got" ]; then
        ng "$old -> $new: $new has no section in the catalog"
      elif [ "$got" != "$state" ]; then
        ng "$old -> $new: the ledger has $state, the catalog $got"
      fi
      ;;
    作らなかった)
      [ -z "$(field "$new" 1)" ] || ng "$old -> $new: the ledger has 作らなかった, but the catalog has a section"
      ;;
    *) ng "$old -> $new: a state that is none of 使用中, 廃止 and 作らなかった: $state" ;;
  esac
  if [ "$state" = 使用中 ] && [ "$(field "$old" 2)" = 使用中 ] && ! section "$old" | grep -qF "$new"; then
    ng "$old -> $new: the section of $old does not write $new"
  fi
  [ "$(field "$old" 3)" = お知らせ ] && printf '%s\t%s\n' "$old" "$new" >>"$WORK/notice-pairs"
done <"$WORK/pairs"
sort "$WORK/notice-pairs" -o "$WORK/notice-pairs"
comm -23 "$WORK/notice-pairs" "$WORK/notices" | while IFS=$TAB read -r old new; do
  printf 'diagnostic-split-ledger: %s -> %s: %s is a notice, but the pair is not in the table notice の組\n' "$old" "$new" "$old" >&2
done
comm -13 "$WORK/notice-pairs" "$WORK/notices" | while IFS=$TAB read -r old new; do
  printf 'diagnostic-split-ledger: %s -> %s: the pair is in the table notice の組, but %s is not a notice of a pair\n' "$old" "$new" "$old" >&2
done
[ -z "$(comm -3 "$WORK/notice-pairs" "$WORK/notices")" ] || FOUND=1

exit "$FOUND"
