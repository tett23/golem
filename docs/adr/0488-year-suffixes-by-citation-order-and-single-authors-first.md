# ADR 0488: 年の接尾辞を引用の順に付け、同じ第一著者では単著を先に並べる

Status: accepted-pending

## 文脈

[root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md) は、`year-suffix = true` のとき、同じ著者の同じ年の文献に、文献キーの順で `a`、`b` を付けると決めた（0470 の 265 行）。
また、一覧の `sort` の `author` は、第一著者の名前の並べ替えのキーで比べると決めた（0470 の 156 行）。
第一著者のキーが同じ文献どうしは、`sort` の次のキーで並び、全部等しければ入力の順を保つ。

四つ目の見本の論文（`samples/papers/unsupervised-proofreading`）では、同じ年の Kudo の単著と、Kudo と Richardson の共著が、題の順で、共著、単著の順に並んだ。
メンテナーは、2026-12-01 に、次の二つを決めた。

- 年の接尾辞は、文献キーの順ではなく、本文に出た順に付ける。
- 同じ第一著者の文献は、単著を共著より先に並べる。

この ADR は、この二つを実装に入れる。

## 調査した事項

origin/main（[9b913ef](https://github.com/tett23/golem/commit/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2)）で、次のことを確かめた。

- 接尾辞は `bibliographyYearSuffixes` が付ける（[BibliographySort.hs#L67-L77](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographySort.hs#L67-L77)）。
  同じ組の文献キーを `Set.toAscList` で並べ、その順に `a`、`b` を付ける。
  `z` の次は `aa` である（[BibliographySortSpec.hs#L49](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/test/BibliographySortSpec.hs#L49)）。
- 組は、著者の並び全体（姓と名の値）と年で作る（[Evaluate.hs#L267-L274](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-evaluate/src/Golem/Evaluate.hs#L267-L274)）。
  そのため、Kudo の単著と、Kudo と Richardson の共著は、別の組になり、接尾辞が付かない。
- 仕様書は、接尾辞について「同じ組の文献にキーの順で `a`、`b` を付ける」「引用しない文献は、この割り当てに加えない」と書く（[specifications.md#L9542-L9545](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/docs/specifications.md#L9542-L9545)）。
- 一覧の文献には、本文で最初に引用した順の番号が付く（[Assemble.hs#L1010-L1026](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble.hs#L1010-L1026) の `numberCitations`）。
  一つの印の中の文献は、印に書いた順に数える（同 1014 行の注釈）。
  この番号は、`sort` の `citation` のキーとして使われている（[BibliographySort.hs#L52](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographySort.hs#L52)）。
  接尾辞の組を作る呼び出しの側（Evaluate.hs の 267 行）は、この番号を捨てて文献キーだけを `bibliographyYearSuffixes` に渡す。
- 一覧の並べ替えは、宣言したキーで比べる安定な並べ替えである（[BibliographySort.hs#L41-L53](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographySort.hs#L41-L53)）。
  `author` のキーは、第一著者だけを使い（[Evaluate.hs#L289-L291](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-evaluate/src/Golem/Evaluate.hs#L289-L291) の `firstAuthor`）、名前を小文字にして発音区別符号を除いたキーで比べる（[BibliographySort.hs#L59-L62](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographySort.hs#L59-L62)）。
- [root ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md) の `author-year` の引用の並べ替えは、一覧の `author` と同じ比較を使う（0480 の 101 行と 102 行）。
  仕様書は、`citation-sort = "author-year"` を「第一著者のキー、年、入力順で一つの印の文献を並べる」と書く（[specifications.md#L9531-L9537](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/docs/specifications.md#L9531-L9537)）。
- 0470 と 0480 の決定を固定するテストがある。
  - `root ADR 0470 I4: same-author-year groups receive suffixes in key order`（[BibliographySortSpec.hs#L41](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/test/BibliographySortSpec.hs#L41)）。
  - 接尾辞の割り当てが入力の順に依らないことを確かめるテスト（同 54 行）。
  - `root ADR 0480 I4` の引用の並べ替えのテスト（[BibliographyCitationsSpec.hs#L52](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/test/BibliographyCitationsSpec.hs#L52)）。
- 見本の `style.toml` は `sort = ["author", "year", "title"]` を宣言し、README は、このキーの順で共著が単著より先に並ぶと書く（[style.toml#L57](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/samples/papers/unsupervised-proofreading/style.toml#L57)、[README.md#L33](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/samples/papers/unsupervised-proofreading/README.md#L33)）。

## 実装すること

### 年の接尾辞

`year-suffix = true` のとき、同じ組の文献に、本文で最初に引用した順に `a`、`b` を付ける。
最初に引用した順は、`sort` の `citation` のキーと同じ番号で決める。
一つの印の中の文献は、印に書いた順に数える。
`citation-sort` が印の中の文献を並べ替えても、この番号は変えない。
組の作り方（著者の並び全体と数値年）と、接尾辞を付ける文献の範囲（一つの一覧で引用する文献）は変えない。

`bibliographyYearSuffixes` は、文献キーと組に加えて引用の順の番号を受け取り、呼び出しの側（Evaluate.hs の 267 行）は番号を渡す。

### 著者の比較

`sort` の `author` のキーは、第一著者だけでなく、著者の並び全体で比べる。
各著者を今の第一著者と同じ並べ替えのキーにして、キーの列を辞書式の順で比べる。

1. 一人目から順に各著者のキーを比べ、最初に違うキーで順を決める。
2. 一方のキーの列が、もう一方のキーの列の真の頭の部分なら、短い列を先にする。

そのため、同じ第一著者の文献では、単著が共著より先に並ぶ。
共著どうしは、二人目の著者のキーで並ぶ。
キーの列が等しい文献は、今のとおり、`sort` の次のキーで並び、全部等しければ入力の順を保つ。
著者の無い文献のキーは、今のとおり空とする。

`author-year` の引用の並べ替えも、一覧の `author` と同じ比較を使うので、同じく変わる（root [ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md) の 102 行）。

### 文書とテスト

仕様書の、接尾辞の段落（9542 行から 9545 行）、`citation-sort = "author-year"` の段落（9531 行から 9537 行）、`sort` の `author` の説明を、この ADR のとおりに直す。
見本の論文の README の、共著が先に並ぶと書いた箇所を直す。

今あるテストのうち、0470 I4 の接尾辞の順のテスト（BibliographySortSpec.hs の 41 行と 54 行）と、0480 I4 の引用の並べ替えのテストは、この ADR の決定に合わせて直し、名前を `root ADR 0488 I<番号>` に付け直す。

採択したら、次の二つを記録する。

- root [ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md) のステータスに `{"part":"年の接尾辞の順（不変条件 I4 の境界の行）と sort の author の比較（I9）","by":["docs/adr/0488-year-suffixes-by-citation-order-and-single-authors-first.md"],"kind":"replace"}` を足す。
- root [ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md) のステータスに `{"part":"author-year の著者のキーの比較（I4）","by":["docs/adr/0488-year-suffixes-by-citation-order-and-single-authors-first.md"],"kind":"replace"}` を足す。

## 実装しないこと

接尾辞の組の作り方は変えない。
Kudo の単著と共著のように、著者の並びが違う文献には、接尾辞を付けない。
`author` のほかの並べ替えのキー（`year`、`title` など）は変えない。
G03306 の判定（第一著者の並べ替えのキーの有無）は変えない。

## 不変条件

- I1: `year-suffix = true` の一覧で、同じ組の二つの文献 p と q について、p を q より先に引用していれば、p の接尾辞の番号（`a` を 1、`z` を 26、`aa` を 27 とする）は q の番号より小さい。
- I2: 接尾辞を付ける文献の集合と、付く接尾辞の番号の集合（1 から組の大きさまで）は、この ADR の前と同じである。
- I3: 引用の印と一覧の項目で、同じ文献には同じ接尾辞が付く。
- I4: `sort` の `author` は、二つの文献の著者のキーの列を、辞書式の順（短い頭の部分が先）で比べる。
- I5: 第一著者の並べ替えのキーが違う二つの文献の順は、この ADR の前と同じである。
- I6: `citation-sort = "author-year"` の印の中の文献は、I4 と同じ比較、年、書いた順で並ぶ。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 同じ組の二件、キーは `b` と `a`、`b` を先に引用 | `b` に `a`、`a` に `b` | I1, I3 |
| 同じ組の二件、キーの順と引用の順が同じ | 今と同じ | I1, I2 |
| 同じ組の三件、引用の順が 2、3、1 | 引用の順に `a`、`b`、`c` | I1 |
| 同じ組の 27 件 | 27 件目に引用した文献が `aa` | I1, I2 |
| 一つの印に `[cite b a]` と書いた同じ組の二件 | `b` に `a`、`a` に `b` | I1 |
| 組の一件だけを引用 | 接尾辞なし | I2 |
| Kudo の単著と、Kudo と Richardson の共著、同じ年 | 単著が先、接尾辞なし | I4, I2 |
| 共著が二件で、二人目が Richardson と Matsumoto | Matsumoto の共著が先 | I4 |
| 著者の並びが等しい二件 | `sort` の次のキーで並ぶ | I4 |
| 著者の無い文献と、著者のある文献 | 今と同じ | I4, I5 |
| 第一著者が Abe と Kudo | 今と同じ | I5 |
| 第一著者が `Müller` と `Muller`（キーが等しい）で、二人目が違う | 二人目のキーで並ぶ | I4 |
| `author-year` の印に、Kudo の共著と単著 | 単著が先 | I6 |
| 同じ文献が二つの一覧に出る | 接尾辞は一覧ごとに決まる | I2 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0488 I1 から I6 を名前の先頭に置いたテストを、golem-assemble と golem-driver に足す。
I1 と I2 は、組の大きさが 1 から 4 の文献と、その引用の順の並びをすべて列挙して確かめ、27 件の組を一つ加える。
I4 と I5 は、著者が 0 人から 3 人の短い並びを列挙して、比較の結果を確かめる。
I3 と I6 は、表の入力で本を組み、引用の印と一覧の項目を比べる。
組を作り番号を渡す golem-evaluate の部分は、golem-driver のテストで通しで確かめる。
テストは、実装の前に書いて落ちることを確かめる。

## トレードオフ

接尾辞が引用の順で決まるので、本文で引用の順を入れ替えると、一覧の接尾辞も変わる。
同じ原稿からは同じ出力になるので、決定性は保たれる。
第一著者が同じで著者の並びが違う文献の順は、`sort` の次のキーより前に、著者の並びで決まるようになる。
二人目より後の漢字かかなの著者に `golem-sort-key` が無いと、その著者は符号位置の順で比べられ、警告は出ない。
警告を二人目より後に広げるかは、利用者の報告を見て決める。

## 参考文献

- [root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md)
- [root ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md)
