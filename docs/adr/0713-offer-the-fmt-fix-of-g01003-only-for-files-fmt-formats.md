# ADR 0713: G01003 の「golem fmt で LF に直す」を、golem fmt が整形するファイルにだけ付ける

Status: accepted-pending

## 文脈

G01003 は、改行に使えない CR を含むファイルを読んだときの diagnostic である。
この diagnostic には、修正案「golem fmt で LF に直す」が付く。
しかし、`golem fmt` は `manifest.toml` と `style.toml` を整形しない。
TOML のファイルにこの修正案を付けると、利用者は直らないコマンドを勧められる。

[golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md) は、`style.toml` には修正案を付けないと決めた（0009 の 179 行目）が、`manifest.toml` と、ほかの道から読む `style.toml` には触れていない。
[root ADR 0685](0685-read-manuscripts-with-crlf.md) の実装（PR #1575）で TOML の読み込みを `readTomlFile` にまとめたので、修正案の付き方を一か所で決められるようになった。

## 調査した事項

- 修正案は、`readSourceBytes` が付ける（[golem-syntax の `Read.hs` の 48〜50 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-syntax/src/Golem/Syntax/Read.hs#L48-L50)）。`readTomlFile` は `readFileWith readSourceBytes` なので、TOML にも同じ修正案が付く（[golem-parser の `Read.hs` の 95 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-parser/src/Golem/Parser/Read.hs#L95)）。
- 修正案を外しているのは、golem-evaluate の `style.toml` の読み込みだけである（[`Evaluate.hs` の 223 行目と 679〜681 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-evaluate/src/Golem/Evaluate.hs#L679-L681)、注釈は「golem fmt does not format style.toml」）。
- 修正案が残る読み込みは、`manifest.toml`（golem-project の `Project.hs` の 129 行目）、`--style` で渡したファイル（golem-driver の `Driver.hs` の 213 行目）、`golem kinsoku --snapshot-stdin` の `style.toml`（golem-cli の `Main.hs` の 605 行目）である。この三つで修正案が残ることは、コードを読んで確かめた（動かしてはいない）。
- 引数なしの `golem fmt` が整形するのは、原稿、`.emet`、`@table` が読む表だけで、TOML は入らない（golem-cli の `Main.hs` の 735〜744 行目）。
- docs/diagnostics.md の 1350 行目は、「原稿のファイルの diagnostic には、修正案『golem fmt で LF に直す』が付く」と書く。

## 実装すること

G01003 の修正案「golem fmt で LF に直す」は、原稿と `.emet` の diagnostic にだけ付ける。
どちらも引数なしの `golem fmt` が整形するファイルである（`.emet` は golem-emet の `Parse.hs` の 37 行目で `readSourceBytes` を使い、今も修正案が付く）。
`@table` が読む表の G01003 の扱いは、この ADR では変えない。
`manifest.toml` と `style.toml` は、どの道から読んでも修正案を付けない。
そのため、修正案は、各呼び出し元で外すのではなく、`readTomlFile` で付けないようにする。
`readTomlFile` は修正案を付けず、各呼び出し元で外す今の処理（`noFix`）は消す。

## 実装しないこと

- `golem fmt` に TOML の整形を足すこと。
- G01003 の本文の文言を変えること。

## 不変条件

- I1: `manifest.toml` と `style.toml` から出た G01003 は、修正案を持たない。
- I2: 原稿と `.emet` から出た G01003 は、修正案「golem fmt で LF に直す」を持つ。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| CR を含む `manifest.toml` | 修正案なし | I1 |
| CR を含む `style.toml`（プロジェクトから） | 修正案なし | I1 |
| CR を含む `--style` のファイル | 修正案なし | I1 |
| 単独の CR を含む原稿 | 修正案あり | I2 |
| CR を含む `.emet` | 修正案あり | I2 |

## 受けいれ条件

- A1: docs/diagnostics.md の G01003 の節が、修正案の付くファイルを、この ADR へのリンクとともに書いている。

## テスト設計

golem-project と golem-driver のテストに `root_adr0713_i1_toml_has_no_fix` を、golem-parser のテストに `root_adr0713_i2_source_has_fix` を足す。
I1 は、表の三つの道でそれぞれ確かめる。
A1 は、文書の差分で確かめる。

## トレードオフ

ファイルの種類で決めるので、将来 `golem fmt` が TOML を整形するようになったら、この ADR を改める必要がある。

## 参考文献

- [golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md)
- [root ADR 0685](0685-read-manuscripts-with-crlf.md)
