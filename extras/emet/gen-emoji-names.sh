#!/bin/sh
# 使い方: gen-emoji-names.sh <gemoji の db/emoji.json> > emoji-names.emet
set -eu

COMMIT=fadaeaf1f1a9be82b321316a6c5502e43138b2f6

if [ $# -ne 1 ]; then
  echo "usage: $0 <emoji.json>" >&2
  exit 1
fi

# 検査。誤りがあれば、メッセージを stderr に出して終わる。
if ! jq -e -r '
  [.[] | .aliases[]] as $a
  | ($a | map(select(test("^[a-z0-9_+-]+$") | not))) as $bad
  | ($a | group_by(.) | map(select(length > 1) | .[0])) as $dup
  | ([.[] | .emoji | select(contains("\"") or contains("\\"))]) as $esc
  | if ($bad | length) > 0 then "invalid alias character: " + ($bad | join(" ")) + "\n" | halt_error(1)
    elif ($dup | length) > 0 then "duplicate alias: " + ($dup | join(" ")) + "\n" | halt_error(1)
    elif ($esc | length) > 0 then "emoji contains a quote or backslash\n" | halt_error(1)
    else true end
' "$1" >/dev/null; then
  exit 1
fi

cat <<EOT
-- 絵文字の短縮名と絵文字の表（root ADR 0602）。
-- GitHub の gemoji（https://github.com/github/gemoji、MIT ライセンス、extras/emet/gemoji-LICENSE）の
-- db/emoji.json（コミット $COMMIT）から、
-- extras/emet/gen-emoji-names.sh で作った。手で直さない。

pub emojiNames :: List (String, String)
emojiNames = [
EOT
jq -r '[.[] | .emoji as $e | .aliases[] | "  (\"" + . + "\", \"" + $e + "\")"] | join(",\n")' "$1"
echo "]"
