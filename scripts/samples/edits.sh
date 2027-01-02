# The edits of four books, one after another, each over the one before: the
# 16 states that root ADR 0896 compares. Read by book-pdf.sh with a dot:
# edit BOOK NAME, in the folder of the book, for the names of $names; BOOK is
# manual, kanikosen, logic or slides. An edit that changes nothing is an
# error: the text that it looks for has gone from the book.
# The Perl substitutions have $1 of their own, and the names are words.
# shellcheck shell=sh disable=SC2016,SC2034
replace() { # FILE SUBSTITUTION: once, and it must change the file
  before=$(cksum <"$1")
  perl -CSD -Mutf8 -0pi -e "$2" "$1" || return 1
  [ "$before" != "$(cksum <"$1")" ] || { echo "edits: no change: $1 $2" >&2; return 1; }
}
PARA='追加した段落です。本の途中に段落を一つ足すと、その後ろの行が下へ送られます。送られた行が次の改ページで吸収されるかどうかを見るための、三行ほどの長さの段落です。追加した段落です。'
names="none same char same-char para-add para-del heading char-early char-late style lines char-after figure para-early back-lines char-last"
edit() {
  case $1 in
    manual) a=chapters/03-markup.gm; early=chapters/01-first-book.gm; late=appendices/c-style.gm; lines='s/^lines = 31$/lines = 30/m'; back='s/^lines = 30$/lines = 31/m'; style='s/(\[paragraph-styles\.memo\]\n(?:.*\n)*?indent = )"2zw"/$1"3zw"/'
      mid='s/どちらも、横組みでは普通の本文と同じです。/どちらも、横組みではごく普通の本文と同じです。/'; at='s/(空きは隣り合う字のあいだにだけ入れ)/'"$PARA"'\n\n$1/'; del='s/空きは隣り合う字のあいだにだけ入れ.*\n//' ;;
    kanikosen) a=kanikosen.gm; early=$a; late=$a; lines='s/^lines = 16$/lines = 15/m'; back='s/^lines = 15$/lines = 16/m'; style='s/^size = "B6"/size = "B6"\n/m; s/\z/\n[paragraph-styles.body]\nfirst-line-indent = "0zw"\n/'
      mid='s/(# 五\n.*?)。/$1です。/s'; at='s/\n\@nonumber\n# 五\n/\n　'"$PARA"'\n\n\@nonumber\n# 五\n/'; del='s/(# 五\n\n.*\n).*\n/$1/' ;;
    logic) a=05-relations.gm; early=01-propositional.gm; late=09-appendix.gm; lines='s/^lines = 30$/lines = 29/m'; back='s/^lines = 29$/lines = 30/m'; style='s/(\[paragraph-styles\.theorem\]\n(?:.*\n)*?indent = )"1zw"/$1"2zw"/'
      mid='s/(\n[ぁ-ん一-龥][^\n]*?)。/$1です。/'; at='s/(\n## )/\n'"$PARA"'\n$1/'; del='s/\n[ぁ-ん一-龥][^\n]*。\n\n/\n/' ;;
    slides) a=slides.gm; early=$a; late=$a; lines='s/^lines = 17$/lines = 16/m'; back='s/^lines = 16$/lines = 17/m'; style='s/(\[paragraph-styles\.lead\]\nline-pitch = )"36pt"/$1"34pt"/'
      mid='s/# 処理の流れ/# 処理のおもな流れ/'; at='s/(# このスライドの原稿\n)/$1\n短い段落を足します。\n/'; del='s/\n短い段落を足します。\n//' ;;
  esac
  case $2 in
    none|same) ;;
    char) replace $a "$mid" ;;
    same-char) case $1 in manual) replace $a 's/ごく普通の/ごく普段の/' ;; slides) replace $a 's/おもな流れ/おもの流れ/' ;; kanikosen) replace $a 's/(# 五\n.*?)た/$1だ/s' ;; *) replace $a 's/(\n[ぁ-ん一-龥][^\n]*?)で/$1て/' ;; esac ;;
    para-add) replace $a "$at" ;;
    para-del) replace $a "$del" ;;
    heading) case $1 in kanikosen) replace $a 's/\n\@nonumber\n# 五\n/\n# 四の続き\n\n短い章です。\n\n\@nonumber\n# 五\n/' ;; slides) replace $a 's/(\n\@style kicker\n01 )/\n# 足した見出し\n\n短い本文です。\n\@page-break\n$1/' ;; *) replace $a 's/\n## /\n## 足した見出し\n\n短い本文です。\n\n## /' ;; esac ;;
    char-early) case $1 in slides) replace $early 's/# 今日の話/# 今日のお話/' ;; kanikosen) replace $early 's/(# 一\n.*?)。/$1です。/s' ;; *) replace $early 's/(\n[ぁ-ん一-龥][^\n]*?)。/$1です。/' ;; esac ;;
    char-late) case $1 in slides) replace $late 's/# 入稿できる PDF/# そのまま入稿できる PDF/' ;; kanikosen) replace $late 's/(# 附記\n.*?)。/$1です。/s' ;; *) replace $late 's/(\n[ぁ-ん一-龥][^\n]*?)。/$1です。/' ;; esac ;;
    style) replace style.toml "$style" ;;
    lines) replace style.toml "$lines" ;;
    back-lines) replace style.toml "$back" ;;
    char-after) case $1 in slides) replace $a 's/# 構成するリポジトリ/# 全体を構成するリポジトリ/' ;; kanikosen) replace $a 's/(# 三\n.*?)。/$1です。/s' ;; *) replace $a 's/(\n## .*\n\n[ぁ-ん一-龥][^\n]*?)。/$1です。/' ;; esac ;;
    figure) case $1 in manual) replace $early 's/wrap=end width=12zw/wrap=end width=13zw/' ;; *) replace $a 's/\z/\n/' ;; esac ;;
    para-early) case $1 in manual) replace $early 's/(\n\@label install\n)/\n'"$PARA"'\n$1/' ;; kanikosen) replace $early 's/\n\@nonumber\n# 二\n/\n　'"$PARA"'\n\n\@nonumber\n# 二\n/' ;; slides) replace $early 's/(# 今日のお話\n)/$1\n短い段落を足します。\n/' ;; *) replace $early 's/(\n## )/\n'"$PARA"'\n$1/' ;; esac ;;
    char-last) case $1 in slides) replace $a 's/# 処理のおもの流れ/# 処理の流れ/' ;; kanikosen) replace $a 's/(# 十\n.*?)。/$1です。/s' ;; *) replace $late 's/です。/。/' ;; esac ;;
  esac
}
