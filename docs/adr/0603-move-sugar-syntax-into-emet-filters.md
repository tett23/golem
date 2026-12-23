# ADR 0603: 糖衣構文を本体から外し、利用者が足す Emet のフィルタで書く

Status: superseded [{"part":"見本の置き場所","by":["docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md"],"kind":"replace"},{"part":"実装すること の 見本のフィルタ","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"},{"part":"実装すること の 見本のフィルタ の ドライバの作用を使わない形、および テスト設計 の ドライバの作用を使わないことの型検査","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"replace"},{"part":"実装すること の 新しい diagnostic","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"},{"part":"不変条件 の I2","by":["docs/adr/0608-fix-the-sample-sugar-filters-to-match-0603.md"],"kind":"supplement"},{"part":"実装しないことのうち、パーサーの段で記法を足す仕組み","by":["docs/adr/0785-declare-math-delimiters-in-plugins.md"],"kind":"supplement"}]

## 文脈

Golem の本体は、数の糖衣構文 `##…##` を組み込みの構文として持つ（[golem-parser ADR 0011](../golem-parser/adr/0011-number-shorthand.md)、[golem-parser ADR 0014](../golem-parser/adr/0014-number-shorthand-with-an-explicit-style.md)、[root ADR 0478](0478-accept-rational-values-in-number-text.md)）。
`令和##6##年` のように、本文の中の数を `[number-text 6]` と同じ意味にする記法である。
この記法は、和文の縦組みの数の表記のためのもので、ほかの言語の原稿には要らない。
それでも本体の文法にあるので、`##` の直後に数字が続く位置の `#` は、どの原稿でもエスケープが要る。

一方で、利用者が自分の原稿に合わせた糖衣構文を作りたいという要望がある。
例えば、`漢字((かんじ))` をルビにする、`:tada:` を絵文字にする、といった記法である。

メンテナーは、2026-12-07 に、次のことを決めた。

- 利用者の糖衣構文は、Emet のフィルタで書く。マニュアルにその書き方を書く。
- 数の糖衣構文 `##…##` は、和文に寄りすぎているので本体から外す。
- 見本として、数の糖衣構文、ルビ、絵文字の三つの Emet のフィルタを書く。
- 利用者が足す見本の Emet と、あとで作る wasm は、利用者が見つけやすいように一つのディレクトリにまとめ、日本語と英語の README を付ける。

## 調査した事項

手元の main（3554b437b）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。

- `pub filter` の関数は、一つのファイルの評価済みの文書を受け取り、書き換えた文書を返す（`docs/specifications.md` の 11625 行）。
  `manifest.toml` の `[[filters]]` に `function` と `filter` を書くと、ビルドのたびに宣言の順に当たる。
- フィルタが受け取るのは、パーサーと評価が済んだ後の文書である。
  そのため、フィルタは、パーサーが先に読む記号（`[`、`]`、`@`、`%`、`\` など）を使う記法を作れない。
  また、LSP の補完や表示と `golem fmt` は、フィルタが作る記法を知らない。
- `##…##` を扱うコードは、golem-parser（`grammar/Golem.hpeg`、`AST.hs`、`CST.hs`、`Convert.hs`）、golem-eval（`File/Inline.hs`、`File/Block.hs`）、golem-driver（`PageMap/Alignment.hs`）にある。
- G02078 は、`##…##` の中身の誤りだけに使うコードである（`docs/diagnostics.md` の G02078 の節）。
- `docs/markup.md` は、`##` の直後に ASCII の数字が続く位置の `#` を、`\##1##` のようにエスケープすると書いている（145 行）。
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) は、利用者が足す Emet のファイルを `extras/emet/` に置くこと、絵文字の短縮名の表 `emoji-names.emet`、Emet の関数から警告を出す組み込みを決めている。

## 実装すること

### 数の糖衣構文を本体から外す

本体の文法から `##…##` を外す。
`##` は、ほかの文字と同じ地の文として読む。
`##` の直後に数字が続く位置の `#` のエスケープの決まりも外す（`\#` は、今と同じく `#` そのものを表す）。
G02078 は使わなくなる（`docs/diagnostics.md` の状態を「廃止」にする）。
`[number-text …]` の命令は変えない。

`##…##` を使っていた原稿は、そのままでは `##6##` のような文字列として組まれる。
これを避ける方法は二つある。
一つは、本文を `[number-text 6]` に書き換えることである。
もう一つは、見本の数の糖衣構文のフィルタ（下の「見本のフィルタ」）をプロジェクトに足すことである。
この変更は v1.0.0 の互換を壊す変更として、リリースノートに書く。

### 見本の置き場所

利用者が足す見本は、リポジトリの直下の `extensions/` の一つのディレクトリにまとめる。
[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) が `extras/emet/` に置くと決めた三つの命令（`kaomoji.emet`、`aa.emet`、`emoji.emet`）、短縮名の表 `emoji-names.emet`、gemoji のライセンス文も、`extensions/` に置く。
この ADR の三つのフィルタも `extensions/` に置く。
Emet を wasm にコンパイルできるようになったら、各見本の wasm も同じ `extensions/` に置く。
サブディレクトリは作らない。

`extensions/` には、`README.md`（日本語）と `README.en.md`（英語）を置く。
二つの README は同じ内容を書く。
書く内容は、見本ごとの用途、プロジェクトへの写し方、`@import` と `[[filters]]` への書き方、ライセンス、短縮名の表の作り直し方である。
0602 が `extras/emet/README.md` に書くとした表の作り直し方も、ここに書く。

### 見本のフィルタ

`extensions/` に、次の三つのフィルタを置く。
利用者は、使うファイルをプロジェクトに写し、`manifest.toml` の `[[filters]]` に書く。
三つとも、[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の命令と同じく、ファイルの読み込みとドライバの作用を使わずに書き、あとで wasm のプラグインとして配れる形にする。

三つのフィルタは、文書の中の地の文（`Text` のインライン）だけを書き換える。
コードブロック、`[code: …]`、[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の `Unit` と `TextArt`、リンクの宛先、ルビと縦中横の中身は書き換えない。
一つの記法は、一つの `Text` の中で閉じていなければならない。
記法の途中に別のインラインの命令があると、その記法は書き換えない。

#### 数（`extensions/number-sugar.emet` の `number-sugar`）

`##N##` を `[number-text N]` に、`##N:S##` を `[number-text N style=S]` に書き換える。
`N` と `S` の形は、外す前の本体と同じにする（先頭に 0 を付けない ASCII の数字、小数、英小文字で始まる表記名）。
`##` の直後に ASCII の数字が続くのに形が合わないときは、その文字列を残し、G02350 の警告を出す。

#### ルビ（`extensions/ruby-sugar.emet` の `ruby-sugar`）

`親文字((よみ))` をルビにする。
親文字は、`((` の直前に続く漢字（Unicode の Han の文字と、`々`、`〆`、`ヶ`）の連なりのうち、最も長いものとする。
`((` の直前に漢字が無いときは、その文字列を残し、G02351 の警告を出す。
読みが空（`(())`）のときも、その文字列を残し、G02351 の警告を出す。

#### 絵文字（`extensions/emoji-sugar.emet` の `emoji-sugar`）

`:名前:` を絵文字にする。
名前の表と、`:名前:` として読む条件（前後が英数字でない位置の `:`）は、[root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の `emoji` と同じにし、`extensions/emoji-names.emet` を共有する。
表に無い名前は、その文字列を残し、G02348 の警告を出す（0602 と同じコード）。

### マニュアル

利用者のマニュアルに、糖衣構文を Emet のフィルタで足す節を足す。
節には、フィルタの書き方、`[[filters]]` への書き方、三つの見本の使い方、フィルタで作れない記法（パーサーが先に読む記号を使う記法）、LSP と `golem fmt` が糖衣構文を知らないことを書く。
数の糖衣構文の節（`docs/markup.md` と利用者のマニュアル）は、本体の構文から見本のフィルタの説明に移す。

### 新しい diagnostic

- G02350（警告）: 数の糖衣構文の形が合わない。
- G02351（警告）: ルビの糖衣構文に親文字か読みが無い。

### ステータスの記録

採択したら、0602 のステータスに、置き場所を置き換える変更を記録する。

```text
superseded-pending [{"part":"実装すること の Emet の関数として配る三つの命令 の置き場所","by":["docs/adr/0603-move-sugar-syntax-into-emet-filters.md"],"kind":"replace"}]
```

数の糖衣構文を外すので、[golem-parser ADR 0011](../golem-parser/adr/0011-number-shorthand.md)、[golem-parser ADR 0014](../golem-parser/adr/0014-number-shorthand-with-an-explicit-style.md)、[root ADR 0478](0478-accept-rational-values-in-number-text.md) の糖衣構文の部分も、この ADR が置き換える。

## 実装しないこと

- パーサーの段で利用者が記法を足す仕組み。必要になったら、別の ADR で決める。
- `golem fmt` で `##…##` を `[number-text …]` に書き換える移行の道具。
- フィルタが作る記法の、LSP の補完、色分け、整形。

## 不変条件

- I1: 本体は、`##…##` を特別な構文として読まない。`##6##` を含む原稿を、フィルタなしで組んだ出力の地の文には、`##6##` がそのまま現れる。
- I2: 数の糖衣構文のフィルタを当てた原稿の出力は、同じ位置を `[number-text …]` で書いた原稿の出力と等しい。
- I3: ルビの糖衣構文のフィルタは、`((` の直前の最長の漢字の連なりを親文字、`((` と `))` のあいだを読みとする `Ruby` を一つ作り、それ以外の文字を変えない。
- I4: 絵文字の糖衣構文のフィルタの置き換えは、0602 の `emoji` の命令と同じ結果になる。
- I5: 三つのフィルタは、コードブロック、`[code: …]`、`Unit`、`TextArt`、リンクの宛先、ルビと縦中横の中身を変えない。
- I6: 形が合わない記法は、一つごとに、決まったコード（G02350、G02351、G02348）の警告を一つ出し、その文字列を変えない。
- I7: `##` を含まない原稿で、フィルタを当てないときの出力は、この ADR の実装の前と等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| フィルタなしの `令和##6##年` | 地の文に `令和##6##年` | I1 |
| 数のフィルタありの `令和##6##年` | `令和[number-text 6]年` と同じ出力 | I2 |
| 数のフィルタありの `##17:tcy##` | `[number-text 17 style=tcy]` と同じ出力 | I2 |
| 数のフィルタありの `##012##` | そのまま残り、G02350 が一つ | I6 |
| ルビのフィルタありの `東京((とうきょう))` | 親文字 `東京`、読み `とうきょう` のルビ | I3 |
| ルビのフィルタありの `新しい東京((とうきょう))` | 親文字は `東京`（`い` で止まる） | I3 |
| ルビのフィルタありの `かな((よみ))` | そのまま残り、G02351 が一つ | I6 |
| ルビのフィルタありの `漢字(())` | そのまま残り、G02351 が一つ | I6 |
| 絵文字のフィルタありの `完成 :tada:` | `[emoji: 完成 :tada:]` と同じ出力 | I4 |
| フィルタありで、コードブロックの中の `##6##` と `東京((とうきょう))` | 変わらない | I5 |
| `##` を含まない既存の見本と golden | 実装の前と同じ出力 | I7 |

## 受けいれ条件

なし。
I1 から I7 は、自動のテストで確かめる。

## テスト設計

- I1: golem-parser と golem-eval のテストで、`##6##` が地の文として読まれ、G02078 が出ないことを確かめる。今の `##…##` のテスト（`NumberStyleShorthandSpec` など）は、この ADR の I2 のテストに移す。
- I2 から I6: `extensions/` の三つのフィルタを読み込む golem-driver のテストで、境界の表の入力を確かめる。
- I7: 既存の golden、見た目の参照、決定性のハッシュが変わらないことを、既存のテストで確かめる。`##…##` を使う見本（`docs/markup.md` の例を含む）は、数のフィルタを足すか `[number-text …]` に書き換えて、出力が変わらないことを確かめる。
- 三つのフィルタが、ファイルの読み込みとドライバの作用を使っていないことを、Emet の型検査のテストで確かめる。

## トレードオフ

本体の文法が小さくなり、`##` のエスケープが要らなくなる。
その代わりに、`##…##` を使っていた利用者は、フィルタを足すか、原稿を書き換える必要がある。

糖衣構文をフィルタで作るので、利用者は Golem を直さずに自分の記法を足せる。
その代わりに、フィルタの記法は LSP と `golem fmt` に知られず、パーサーが先に読む記号も使えない。

## 参考文献

- [golem-parser ADR 0011](../golem-parser/adr/0011-number-shorthand.md)
- [golem-parser ADR 0014](../golem-parser/adr/0014-number-shorthand-with-an-explicit-style.md)
- [root ADR 0478](0478-accept-rational-values-in-number-text.md)
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)
