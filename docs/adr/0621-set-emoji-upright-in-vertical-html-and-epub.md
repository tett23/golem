# ADR 0621: 縦組みの HTML と EPUB で、絵文字を正立にする

Status: accepted-pending

## 文脈

縦組みの本の HTML を WebKit で開くと、絵文字の一部が横に倒れる。
2026-12-08 の目視で、❤️ と 1️⃣ が倒れ、😀 と 🇯🇵 は正立した。
[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の受けいれ条件 A1（縦組みでも崩れていないことを目で確かめる）を、これは満たさない。

PDF では、絵文字を正立の一つの箱に入れる（[root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)）。
しかし、HTML と EPUB の絵文字の向きを決めた ADR は無い。
この ADR は、縦組みの HTML と EPUB でも、絵文字を正立にする。

## 調査した事項

縦組みで `[targets.html]` を持ち、本文が `ハート❤️番号1️⃣笑顔😀旗🇯🇵` だけの本を `golem build` で組んだ。
`build/html/chapters/01.html` の 9 行めは `<p>ハート❤️番号1️⃣笑顔😀旗🇯🇵</p>` で、絵文字に要素も class も付かない。
`style.css` の縦組みの規則は `body.vertical { writing-mode: vertical-rl; … }` だけで、`text-orientation` の指定が無い（[Html.hs#L2182-L2183](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-html/src/Golem/Html.hs#L2182-L2183)）。
そのため `text-orientation` は既定の `mixed` になり、向きは閲覧環境が一字ずつ決める。

`mixed` では、UAX #50 の向きが R の字は横に倒れる。
1️⃣ はクラスタの先頭の `1` が R なので倒れる（[Orientation/Table.hs](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-layout/src/Golem/Layout/Orientation/Table.hs)）。
❤️ の U+2764 は UAX #50 では U なのに WebKit で倒れた。
WebKit がなぜそう決めるのかは、確かめていない。

`[upright: …]` のための `.upright { text-orientation: upright; }` は、`[upright: …]` か割注を使った本でだけ CSS に入る（[Html.hs#L2107-L2111](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-html/src/Golem/Html.hs#L2107-L2111)）。
絵文字には付かない。

PDF の側は、RGI_Emoji のクラスタを `isEmojiCluster`（golem-unicode の `Golem.Unicode.FontMatch`）で見分け、正立の箱にしている。

## 実装すること

この節と不変条件で、包む範囲は、縦組みの本の HTML と EPUB の XHTML の本文の字のうち、次の除く範囲の外にあるものである。
本文の字には、段落、見出し、リスト、定義リスト、表のセル、図版と表とコードのキャプション、注、ルビの親字の字を含む。
除く範囲は、コードブロック、インラインのコード、`[upright: …]` の中、縦中横の中である。
コードは字をそのまま見せるものであり、ほかの二つはすでに向きが決まっているためである。

- 包む範囲の RGI_Emoji のクラスタ（`isEmojiCluster` が真のもの）を、一つずつ `<span class="emoji">` で包む。
  横組みの本では包まない。
- 縦組みの本で、包んだ絵文字が一つでもあれば、`style.css` に `.emoji { text-orientation: upright; -epub-text-orientation: upright; }` の一つの規則を足す。
  HTML と EPUB で同じ規則を使う。
  今の `body.vertical` の規則が `-epub-writing-mode` を HTML にも書くのと同じである（[Html.hs#L2183](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-html/src/Golem/Html.hs#L2183)）。
- `docs/specifications.md` の「HTML と EPUB のフォント」の節に、縦組みの絵文字を正立にすることを書く。

## 実装しないこと

- 絵文字のフォントを HTML と EPUB に埋め込むこと。
  フォントは、[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) のとおり閲覧環境に任せる。
- RGI_Emoji に無い記号（単独の ✍、☺ など、テキスト表示が既定の字）を包むこと。
  それらの向きは、ほかの字と同じく閲覧環境の `mixed` に任せる。

## 不変条件

- I1: 縦組みの本の HTML と EPUB の XHTML で、包む範囲の RGI_Emoji のクラスタはどれも、`span.emoji` の中にある。
- I2: 横組みの本の HTML と EPUB には `span.emoji` が無く、出力は今と同じバイト列である。
- I3: 縦組みの本で `span.emoji` が一つでもあるときに限り、`style.css` に `.emoji` の規則がある。
- I4: 包んでも、本文の字の並び（要素を除いた文字列）は変わらない。
- I5: どの `span.emoji` の中身も、ちょうど一つの RGI_Emoji のクラスタである。
- I6: 除く範囲（コードブロック、インラインのコード、`[upright: …]`、縦中横）の中には `span.emoji` が無い。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 縦組みで、絵文字の無い本文 | `span.emoji` も `.emoji` の規則も無い | I1, I3 |
| 縦組みで、😀 が一つ | `<span class="emoji">😀</span>` と `.emoji` の規則 | I1, I3, I4 |
| 縦組みで、❤️、1️⃣、🇯🇵、👨‍👩‍👧‍👦 が隣り合う | 四つの `span.emoji`。ZWJ の並びも一つの span | I1, I4 |
| 縦組みで、単独の ✍（VS16 なし） | 包まない | I5 |
| 縦組みで、❤︎（VS15 つき） | 包まない | I5 |
| 縦組みで、インラインのコードの中の 😀 | 包まない | I6 |
| 縦組みで、コードブロックの中の 😀 | 包まない | I6 |
| 縦組みで、`[upright: 😀]` | 包まない | I6 |
| 縦組みで、縦中横の中の 😀 | 包まない | I6 |
| 縦組みで、見出しの中の 😀 | 包む | I1, I5 |
| 縦組みの EPUB で、😀 が一つ | XHTML に `span.emoji`、CSS に `.emoji` の規則 | I1, I3 |
| 横組みで、😀 が一つ | 包まず、今と同じ出力 | I2 |

## 受けいれ条件

- A1: 縦組みの本の HTML を Safari で開き、❤️、1️⃣、😀、🇯🇵 がどれも正立していることを目で確かめる。

## テスト設計

テスト名は `root ADR 0621` と、確かめる番号で始める。

- I1、I3 から I6: golem-html のテストで、境界の表の縦組みの行を HTML と EPUB の XHTML にし、要素と CSS を確かめる。
  Hedgehog で絵文字と和字を混ぜた文字列を作り、I1、I4、I5 を確かめる。
  RGI_Emoji のクラスタかの判定に `isEmojiCluster` を使うので、golem-html-test の build-depends に golem-unicode を足す。
  golem-unicode は golem-html のライブラリが直に依存しているので、[root ADR 0494](0494-no-golem-dependency-only-in-tests.md) の決まりに合う。
- I2: 横組みの境界の行と、既存の golden が変わらないことで確かめる。
- A1: 手で確かめる。

## トレードオフ

縦組みの本の HTML に、絵文字ごとの要素が増える。
その代わりに、閲覧環境の `mixed` の判断に依らず、PDF と同じく絵文字が正立する。

## 参考文献

- [root ADR 0549](0549-compose-pdf-fonts-by-unicode-class.md)
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)
- Unicode Standard Annex #50, Unicode Vertical Text Layout
- CSS Writing Modes Level 3, `text-orientation`
