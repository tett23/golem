#!/bin/sh
# Checks the table of the output formats of the specification against the
# ADRs it rests on (root ADR 0684 I4).
#
#   output-formats.sh [ROOT]
#
# The table is the first one after the heading "### 出力形式と対応範囲" of
# ROOT/docs/specifications.md, with the columns 形式, 選び方, 根拠, 機械で
# 確かめる範囲 and 手で確かめる事項. For each row:
#   - the column 根拠 links at least one ADR (a path under docs/ that has
#     /adr/ or starts with adr/);
#   - every ADR it links exists and has a status of accepted,
#     accepted-pending, superseded or superseded-pending: a format that rests
#     on a proposal alone is not a current output;
#   - when one of them is accepted-pending or superseded-pending, the column
#     手で確かめる事項 is not なし, so that what is left to check is told apart
#     from what is checked.
#
# Each problem is a line on stderr; the exit code is 1 when there is one and
# 2 when the specification cannot be read or has no table.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "${1:-$HERE/../..}" && pwd) || exit 2
DOCS=$ROOT/docs
SPEC=$DOCS/specifications.md
[ -r "$SPEC" ] || { echo "output-formats: $SPEC cannot be read" >&2; exit 2; }

# the rows of the table, without the header and the separator
ROWS=$(awk '
  /^### 出力形式と対応範囲$/ { inside = 1; next }
  inside && /^#/ { exit }
  inside && /^\|/ { seen++; if (seen > 2) print; next }
  inside && seen > 0 && !/^\|/ { exit }
' "$SPEC")
[ -n "$ROWS" ] || { echo "output-formats: no table under ### 出力形式と対応範囲 in $SPEC" >&2; exit 2; }

problems=0
problem() {
  printf 'output-formats: %s\n' "$1" >&2
  problems=$((problems + 1))
}

NL='
'
OLDIFS=$IFS
IFS=$NL
for row in $ROWS; do
  IFS=$OLDIFS
  format=$(printf '%s\n' "$row" | awk -F'|' '{ gsub(/^ +| +$/, "", $2); print $2 }')
  basis=$(printf '%s\n' "$row" | awk -F'|' '{ print $4 }')
  manual=$(printf '%s\n' "$row" | awk -F'|' '{ gsub(/^ +| +$/, "", $6); print $6 }')
  links=$(printf '%s\n' "$basis" | grep -oE '\]\((adr|[a-z0-9-]+/adr)/[^)]*\.md\)' | sed 's/^](//; s/)$//' || :)
  if [ -z "$links" ]; then
    problem "$format: the column 根拠 links no ADR"
    IFS=$NL
    continue
  fi
  pending=false
  for link in $links; do
    file=$DOCS/$link
    if [ ! -f "$file" ]; then
      problem "$format: $link does not exist"
      continue
    fi
    status=$(grep -m 1 '^Status:' "$file" | sed 's/^Status: *//')
    case "$status" in
      accepted-pending* | superseded-pending*) pending=true ;;
      accepted* | superseded*) ;;
      *) problem "$format: $link is ${status:-without a status}, not an accepted ADR" ;;
    esac
  done
  if [ "$pending" = true ] && [ "$manual" = なし ]; then
    problem "$format: an ADR of the column 根拠 is not implemented yet, but 手で確かめる事項 is なし"
  fi
  IFS=$NL
done
IFS=$OLDIFS

[ "$problems" -eq 0 ] || exit 1
