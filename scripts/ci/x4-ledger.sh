#!/bin/sh
# Checks acceptance criterion A1 of golem-pdf ADR 0017: the PDF/X-4 rule
# ledger under docs/golem-pdf/x4-ledger/ is closed with --require-resolved, the clause-rule index
# has no sentence left without a rule, and each of the 86 decisions maps to
# ledger rows.
#
#   x4-ledger.sh [--require-resolved] [ROOT]
#
# The rule tables are the *.tsv files of the ledger directory but five
# tables that are not rows of rules: decisions.tsv (the decisions to rows),
# limits.tsv (the fixed limits), spot-name-patterns.tsv and
# process-color-words.tsv (the spot-name recommendation of 6.4.3.4), and
# icc-registry-names.tsv (the names of the ICC registry, golem-pdf ADR 0021).
#
# A rule table has the header
#   識別子 根拠 種類 字句の規則 適用の条件 合格の条件 失敗の例 実装の規則名 状態 正の行 備考
# and every row has these 11 columns. A row is closed when:
#   - its identifier is not empty and no other row of any table has it;
#   - 種類 is ファイルの規則, 勧告, ファイル外の要件, 書き手の義務 or 読み手の義務;
#   - 字句の規則 is はい or いいえ; 実装の規則名 is not empty; 根拠 is not -;
#   - 状態 is 確定, 判定不能:<reason> with the reason 実行が要る, 鍵が要る,
#     リソースの上限を超えた, 読めない 登録簿の一覧に無い (golem-pdf ADR 0021)
#     or 判定の根拠が未確定 (golem-pdf ADR 0024), 対象外, or 参照;
#   - 対象外 is the state of the three kinds outside the file
#     (ファイル外の要件, 書き手の義務, 読み手の義務) and only of them;
#   - a row that is 確定 or 判定不能 has 適用の条件, 合格の条件 and 失敗の例;
#   - a row that is 参照 has no 合格の条件 (-) and its 正の行 names a row
#     that is not 参照 itself (D-086: the row it points to carries the rule).
# The index docs/golem-pdf/research/pdf-x-4-clause-rule-index.tsv has no row
# whose Coverage is partial or none, and every token of its LedgerRows is a
# ledger identifier or @TABLE.tsv, a rule table of the ledger.
# decisions.tsv has the rows D-001 to D-086 once each; every identifier in
# its 台帳の行 is a ledger row, and a row without ledger rows (-) says in
# 合わせ方 where the decision lives.
# limits.tsv, spot-name-patterns.tsv and process-color-words.tsv exist and
# have rows. icc-registry-names.tsv exists, has the header 参照名 確かめた日付,
# and each of its rows has a name not written twice and a date that is
# 未確認 or YYYY-MM-DD; the golem-pdf tests check that the names are those
# of the checker (golem-pdf ADR 0021 I7).
#
# Each problem is a line on stderr; the exit code is 1 when there is one and
# 2 when the repository cannot be read.
set -eu
resolved=0
if [ "${1:-}" = --require-resolved ]; then
  resolved=1
  shift
fi
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "${1:-$HERE/../..}" && pwd) || exit 2
LEDGER=$ROOT/docs/golem-pdf/x4-ledger
INDEX=$ROOT/docs/golem-pdf/research/pdf-x-4-clause-rule-index.tsv
[ -d "$LEDGER" ] && [ -f "$INDEX" ] || {
  printf 'x4-ledger: %s or %s is missing\n' "$LEDGER" "$INDEX" >&2
  exit 2
}
for f in decisions.tsv limits.tsv spot-name-patterns.tsv process-color-words.tsv icc-registry-names.tsv; do
  [ -f "$LEDGER/$f" ] || {
    printf 'x4-ledger: %s is missing\n' "$f" >&2
    exit 2
  }
done
WORK=$(mktemp -d "${TMPDIR:-/tmp}/x4-ledger.XXXXXX")
trap 'rm -rf "${WORK:?}"' EXIT

TABLES=
for f in "$LEDGER"/*.tsv; do
  case ${f##*/} in
    decisions.tsv | limits.tsv | spot-name-patterns.tsv | process-color-words.tsv | icc-registry-names.tsv) ;;
    *) TABLES="$TABLES $f" ;;
  esac
done

status=0
# shellcheck disable=SC2086
LC_ALL=C awk -F '\t' -v work="$WORK" -v resolved="$resolved" '
  BEGIN {
    header = "識別子\t根拠\t種類\t字句の規則\t適用の条件\t合格の条件\t失敗の例\t実装の規則名\t状態\t正の行\t備考"
    kinds["ファイルの規則"] = 1; kinds["勧告"] = 1
    outside["ファイル外の要件"] = 1; outside["書き手の義務"] = 1; outside["読み手の義務"] = 1
    reasons["実行が要る"] = 1; reasons["鍵が要る"] = 1; reasons["リソースの上限を超えた"] = 1; reasons["読めない"] = 1; reasons["登録簿の一覧に無い"] = 1; reasons["判定の根拠が未確定"] = 1
    bad = 0
  }
  function fail(msg) { printf "x4-ledger: %s:%d: %s\n", file, FNR, msg > "/dev/stderr"; bad = 1 }
  FNR == 1 {
    file = FILENAME; sub(/.*\//, "", file)
    tables[file] = 1
    if ($0 != header) fail("the header is not the 11 columns of golem-pdf ADR 0017")
    next
  }
  {
    if (NF != 11) { fail("the row has " NF " columns, not 11"); next }
    id = $1
    if (id == "" || id == "-") fail("the identifier is empty")
    if (id in where) fail("the identifier " id " is also at " where[id])
    where[id] = file ":" FNR
    if (!($3 in kinds) && !($3 in outside)) fail(id ": 種類 " $3 " is not one of the five kinds")
    if ($4 != "はい" && $4 != "いいえ") fail(id ": 字句の規則 is neither はい nor いいえ")
    if ($8 == "") fail(id ": 実装の規則名 is empty")
    if ($2 == "" || $2 == "-") fail(id ": 根拠 is empty")
    state = $9
    if (state ~ /^判定不能:/) {
      reason = substr(state, length("判定不能:") + 1)
      if (!(reason in reasons)) fail(id ": the reason " reason " is not a known reason")
      if (resolved && reason == "判定の根拠が未確定") fail(id ": pending evidence")
      state = "判定不能"
    }
    if (state != "確定" && state != "判定不能" && state != "対象外" && state != "参照") fail(id ": 状態 " $9 " is not closed")
    if (state == "対象外" && !($3 in outside)) fail(id ": 対象外 is only for the kinds outside the file, not " $3)
    if (($3 in outside) && state != "対象外" && state != "参照") fail(id ": the kind " $3 " is outside the file but the row is " $9)
    if (state == "確定" || state == "判定不能") {
      if ($5 == "" || $5 == "-") fail(id ": 適用の条件 is empty")
      if ($6 == "" || $6 == "-") fail(id ": 合格の条件 is empty")
      if ($7 == "" || $7 == "-") fail(id ": 失敗の例 is empty")
    }
    if (state == "参照") {
      if ($6 != "-") fail(id ": a 参照 row has a 合格の条件")
      if ($10 == "" || $10 == "-") fail(id ": a 参照 row has no 正の行")
      else pointers[id] = $10 "\t" file ":" FNR
    }
    states[id] = state
  }
  END {
    for (id in pointers) {
      split(pointers[id], p, "\t")
      if (!(p[1] in states)) { printf "x4-ledger: %s: %s points to %s, which is not a row\n", p[2], id, p[1] > "/dev/stderr"; bad = 1 }
      else if (states[p[1]] == "参照") { printf "x4-ledger: %s: %s points to %s, which is 参照 itself\n", p[2], id, p[1] > "/dev/stderr"; bad = 1 }
    }
    for (id in states) print id > (work "/ids")
    for (t in tables) print t > (work "/tables")
    exit bad
  }
' $TABLES || status=1
[ -f "$WORK/ids" ] || exit 1

# the index
LC_ALL=C awk -F '\t' -v ids="$WORK/ids" -v tables="$WORK/tables" '
  BEGIN {
    while ((getline l < ids) > 0) known[l] = 1
    while ((getline l < tables) > 0) table["@" l] = 1
    bad = 0
  }
  FNR == 1 {
    for (i = 1; i <= NF; i++) { if ($i == "Coverage") cov = i; if ($i == "LedgerRows") rows = i }
    if (!cov || !rows) { print "x4-ledger: the index has no Coverage or LedgerRows column" > "/dev/stderr"; exit 1 }
    next
  }
  {
    where = "pdf-x-4-clause-rule-index.tsv:" FNR " (" $1 " " $2 ")"
    if ($cov == "partial" || $cov == "none") { print "x4-ledger: " where ": the sentence has " $cov " coverage" > "/dev/stderr"; bad = 1 }
    if ($rows == "" || $rows == "-") { print "x4-ledger: " where ": no ledger row" > "/dev/stderr"; bad = 1; next }
    n = split($rows, tok, ",")
    for (i = 1; i <= n; i++) {
      t = tok[i]
      if (substr(t, 1, 1) == "@") { if (!(t in table)) { print "x4-ledger: " where ": " t " is not a rule table" > "/dev/stderr"; bad = 1 } }
      else if (!(t in known)) { print "x4-ledger: " where ": " t " is not a ledger row" > "/dev/stderr"; bad = 1 }
    }
  }
  END { exit bad }
' "$INDEX" || status=1

# the decisions
: >"$WORK/evidence"
LC_ALL=C awk -v evidence="$WORK/evidence" -F '\t' -v ids="$WORK/ids" -v resolved="$resolved" '
  BEGIN { while ((getline l < ids) > 0) known[l] = 1; bad = 0 }
  FNR == 1 {
    if ($0 != "決定\t判定\t台帳の行\t合わせ方\t判定根拠\t従来との差\t根拠の詳細\t保留する行") { print "x4-ledger: decisions.tsv: unexpected decision review header" > "/dev/stderr"; bad = 1 }
    next
  }
  {
    if (NF != 8) { printf "x4-ledger: decisions.tsv:%d: %d columns, not 8\n", FNR, NF > "/dev/stderr"; bad = 1; next }
    if ($1 in seen) { printf "x4-ledger: decisions.tsv:%d: %s twice\n", FNR, $1 > "/dev/stderr"; bad = 1 }
    seen[$1] = 1
    if ($4 ~ /^([[:space:]]*|-|未記入)$/) { printf "x4-ledger: decisions.tsv:%d: %s has no 合わせ方\n", FNR, $1 > "/dev/stderr"; bad = 1 }
    if ($5 == "Acrobat") {
      n = split($7, fields, " ")
      if (n < 3 || $7 !~ /^(矛盾|記述なし):[^ ]/ || fields[n-1] !~ /^evidence\/[A-Za-z0-9_-]+\.md$/ ||
          length(fields[n]) != 64 || fields[n] !~ /^[0-9a-f]+$/ || $6 !~ /^(維持|変更)$/ || $3 == "-") {
        print "x4-ledger: incomplete evidence for " $1 > "/dev/stderr"; bad = 1
      } else print $1, fields[n-1], fields[n] > evidence
    } else if (($5 != "規格" && $5 != "保留" && $5 != "対象外") ||
        ($5 == "保留" ? $6 != "保留" : $6 != "維持") ||
        $7 ~ /^([[:space:]]*|-|未記入)$/ || ($3 == "-" && $5 != "対象外")) {
      print "x4-ledger: invalid decision review for " $1 > "/dev/stderr"; bad = 1
    }
    if (resolved && $5 == "保留") {
      print "x4-ledger: pending evidence for " $1 > "/dev/stderr"; bad = 1
    }
    if ($8 == "") { print "x4-ledger: empty scope for " $1 > "/dev/stderr"; bad = 1 }
    if ($8 != "-") {
      m = split($8, held, ",")
      for (j = 1; j <= m; j++) {
        if ($5 != "保留" || held[j] == "" || !index("," $3 ",", "," held[j] ",") || (($1 SUBSEP held[j]) in used)) {
          print "x4-ledger: invalid held rule for " $1 > "/dev/stderr"; bad = 1
        }
        used[$1, held[j]] = 1
      }
    }
    if ($3 == "-") next
    n = split($3, tok, ",")
    for (i = 1; i <= n; i++) if (!(tok[i] in known)) { printf "x4-ledger: decisions.tsv:%d: %s names %s, which is not a ledger row\n", FNR, $1, tok[i] > "/dev/stderr"; bad = 1 }
  }
  END {
    for (i = 1; i <= 86; i++) {
      d = sprintf("D-%03d", i)
      if (!(d in seen)) { print "x4-ledger: decisions.tsv: " d " is missing" > "/dev/stderr"; bad = 1 }
    }
    for (d in seen) if (d !~ /^D-0[0-8][0-9]$/ || d > "D-086" || d == "D-000") { print "x4-ledger: decisions.tsv: " d " is not a decision" > "/dev/stderr"; bad = 1 }
    exit bad
  }
' "$LEDGER/decisions.tsv" || status=1

# The evidence path is a single file relative to the ledger. Never read
# arbitrary paths supplied in the table, or follow a link out of the tree.
while read -r decision relative expected; do
  record="$LEDGER/$relative"
  if [ -L "$LEDGER/evidence" ] || [ -L "$record" ] || [ ! -f "$record" ]; then
    echo "x4-ledger: missing evidence for $decision" >&2
    status=1
    continue
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    digest=$(sha256sum <"$record")
  else
    digest=$(shasum -a 256 <"$record")
  fi
  if [ "${digest%% *}" != "$expected" ]; then
    echo "x4-ledger: evidence hash mismatch for $decision" >&2
    status=1
  fi
  LC_ALL=C awk -F '[|]' -v id="$decision" '
    function trim(v) { sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v); return v }
    /^\|/ {
      key = trim($2); value = trim($3)
      if (key ~ /^(決定|OS|Acrobat|プロファイル|プロファイルの版|解析設定|条件|変更点)$/) {
        if (NF != 4 || meta[key]++ || !length(value) || value == "-") bad = 1
        if (key == "決定" && value != id) bad = 1
        if (key == "プロファイル" && value != "PDF/X-4 への準拠を確認") bad = 1
        count++
      }
      if (key ~ /^(陽性対照|陰性対照|対象)$/) {
        a = trim($4); b = trim($5)
        if (NF != 6 || runs[key]++ || length(value) != 64 || value !~ /^[0-9a-f]+$/ ||
            a != b || a !~ /^(エラー .+|警告 .+|指摘なし)$/) bad = 1
        if ((key == "陽性対照" && a !~ /^エラー /) || (key == "陰性対照" && a ~ /^エラー /)) bad = 1
        hash[key] = value
      }
    }
    END {
      if (bad || count != 8 || !runs["対象"] || !runs["陽性対照"] || !runs["陰性対照"] ||
          hash["陽性対照"] == hash["陰性対照"]) exit 1
    }
  ' "$record" || {
    echo "x4-ledger: incomplete or inconsistent controls for $decision" >&2
    status=1
  }
done <"$WORK/evidence"

# the names of the ICC registry (golem-pdf ADR 0021)
LC_ALL=C awk -F '\t' '
  BEGIN { bad = 0; rows = 0 }
  FNR == 1 {
    if ($0 != "参照名\t確かめた日付") { print "x4-ledger: icc-registry-names.tsv: the header is not 参照名 確かめた日付" > "/dev/stderr"; bad = 1 }
    next
  }
  {
    rows++
    if (NF != 2) { printf "x4-ledger: icc-registry-names.tsv:%d: %d columns, not 2\n", FNR, NF > "/dev/stderr"; bad = 1; next }
    if ($1 == "") { printf "x4-ledger: icc-registry-names.tsv:%d: the name is empty\n", FNR > "/dev/stderr"; bad = 1 }
    if ($1 in seen) { printf "x4-ledger: icc-registry-names.tsv:%d: %s twice\n", FNR, $1 > "/dev/stderr"; bad = 1 }
    seen[$1] = 1
    if ($2 != "未確認" && $2 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) { printf "x4-ledger: icc-registry-names.tsv:%d: the date %s is neither 未確認 nor YYYY-MM-DD\n", FNR, $2 > "/dev/stderr"; bad = 1 }
  }
  END {
    if (rows == 0) { print "x4-ledger: icc-registry-names.tsv has no rows" > "/dev/stderr"; bad = 1 }
    exit bad
  }
' "$LEDGER/icc-registry-names.tsv" || status=1

for f in limits.tsv spot-name-patterns.tsv process-color-words.tsv; do
  [ "$(wc -l <"$LEDGER/$f")" -ge 2 ] || {
    printf 'x4-ledger: %s has no rows\n' "$f" >&2
    status=1
  }
done
exit $status
