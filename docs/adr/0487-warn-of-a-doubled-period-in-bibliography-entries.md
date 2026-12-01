# ADR 0487: 文献の項目で欄の値の後にピリオドが重なるときに警告を出す

Status: accepted-pending

## 文脈

文献の書式は、欄の値の後に続ける区切りを、書式の文字列の側に書く（[root ADR 0475](0475-complete-bibliography-declarations-and-citation-delimiters.md) の 214 行）。
そのため、欄の値が `.` で終わり、続く書式の文字列が `.` で始まると、出力に `..` が出る。
名を `J.` のように頭文字で書いた著者が、この形になる。

[root ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md) は、出力した後の句読点を自動で直さないと決めている（0480 の 129 行と 154 行）。
メンテナーは、2026-12-01 に、`..` を自動で一つにまとめず、diagnostic を出して原稿の側で直させると決めた。
この ADR は、その diagnostic を足す。

## 調査した事項

origin/main（[9b913ef](https://github.com/tett23/golem/commit/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2)）で、次のことを確かめた。

- 名の書式で `initials = false` なら、名は書かれたまま使う（[BibliographyNames.hs#L83-L100](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographyNames.hs#L83-L100) の 94 行）。
  `initials = true` なら、名を `.` で分け、頭文字を `initial-format` で組み直す（同 93 行から 100 行）。
  `initial-format` が `.` で終わらなければ、名の値は `.` で終わらない。
  `'{i}.'` なら、名の値は `.` で終わる（apa と ieee の値、[apa.toml#L32](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/data/bibliography/apa.toml#L32)）。
- 同梱の chicago-author-date の書式は、著者の後の区切りを `'. {year}'` のように次の文字列の頭に書く（[chicago-author-date.toml#L60](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/data/bibliography/chicago-author-date.toml#L60)）。
  unified-linguistics と sist02 も、同じ形の文字列を持つ。
- 同梱の vancouver の書式は、著者が 7 人以上のとき、著者の値の後に `', et al.'` を付け、その後に `'. '` を続ける（[vancouver.toml#L27-L31](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/data/bibliography/vancouver.toml#L27-L31)）。
  そのため、名の書き方によらず `et al.. ` になる（コードの読みによる。実行では未確認）。
- 項目は、欄（`BibliographyField`）と書式の文字列（`BibliographyLiteral`）の列として組まれる（[BibliographyFormats.hs#L70](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographyFormats.hs#L70)、[BibliographyRecords.hs#L106-L130](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-assemble/src/Golem/Assemble/BibliographyRecords.hs#L106-L130)）。
- 調べを受け持ったエージェントが、名が `J.` と `John Q.` の文献で、558e77eaa で組んだ golem を動かした。
  558e77eaa から 9b913ef までのあいだに、BibliographyNames.hs、BibliographyRecords.hs、Evaluate.hs を変えたコミットは無い（`git log 558e77eaa..9b913efa5 -- <三つのファイル>` が 0 件）。
  - chicago-author-date は `Smith, J.. 2020.` と `Doe, John Q.. 2020.` を出した。
  - unified-linguistics と sist02 も、`Smith, J..` を出した。
  - apa、vancouver、ieee は、`..` を出さなかった（著者は 7 人より少ない）。
  - `..` について、diagnostic は出なかった。
  - この結果は、エージェントの報告であり、コマンドの出力は ADR に写していない（未確認）。
- 同梱の見本の論文 `samples/papers/honorifics` のテキストの出力に、`Watts, Richard J.. 2003.` がある。
  文献の名は `"given": "Richard J."` である（[references.json#L213](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/samples/papers/honorifics/references.json#L213)）。
- 見本の論文の CI（`scripts/ci/sample-papers.sh`）は、`check` と `build` で diagnostic が一つでも出ると失敗する（[sample-papers.sh#L3](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/scripts/ci/sample-papers.sh#L3)、[#L32](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/scripts/ci/sample-papers.sh#L32)）。
- 文献の警告 G03306 は golem-evaluate が出し、位置はファイルの先頭である（[Evaluate.hs#L310](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-evaluate/src/Golem/Evaluate.hs#L310)）。
  文献のデータ（CSL-JSON）の項目には、ファイルの中の位置が無い。
  G03307 は、どこにも使われていない（`git grep -l G03307` が 0 件）。
- 仕様書は、文献の diagnostic を本文に書いている（[specifications.md#L703](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/docs/specifications.md#L703)）。

## 実装すること

文献の一覧の項目と、注に出す文献の書式を組むとき、欄の値が `.` で終わり、その直後の書式の文字列が `.` で始まる箇所ごとに、警告 G03307 を出す。
出力は変えない。
`..` は、そのまま出す。

G03307 の数は、一つの本の評価で、一覧の項目ごとと、注に出す文献の出現ごとに数える。
同じ文献を三つの注で引けば、注について三つ出す。
出力の形式（PDF、HTML、EPUB、テキスト）の数では増やさない。

diagnostic の文は `文献 <キー> の <欄> が「.」で終わり、続く書式の文字列が「.」で始まるので、「..」と出力します` とする。
位置は、G03306 と同じ位置とする。
文献のデータの項目に、ファイルの中の位置が無いためである。

同梱の vancouver の書式の `et-al` を `', et al'` に直す。
続く `'. '` と合わせて、出力は `et al. ` になり、G03307 は出ない。

`docs/diagnostics.md` に G03307 を足し、直し方として次の二つを書く。

- 文献の欄の値から、末尾の `.` を除く（名なら `"given": "J"` のように書く）。
- 名の書式で `initials = true` を使い、`initial-format` を `.` で終わらない値（`'{i}'` など）にする。

仕様書の参考文献の節に、G03307 の条件と、出力を変えないことを書く。

見本の論文 `samples/papers/honorifics` の文献は、名を `"Richard J"` に直す。
出力は `Watts, Richard J. 2003.` になり、見本の CI は diagnostic なしで通る。

## 実装しないこと

`..` を一つにまとめる自動の修正はしない（root [ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md) のとおり）。
本文の引用の印（`author-year` の印など）は、この ADR では検査しない。
欄の後の書式の文字列のほかの `..`（書式の文字列どうし、欄どうし、書式の文字列の後の欄）は扱わない。
`.` のほかの句読点（`,,` や `.,` など）の重なりは扱わない。
同梱の書式の文字列は、vancouver の `et-al` のほかは変えない。

## 不変条件

- I1: 一つの本の評価で数えた、値が `.` で終わる欄の直後に `.` で始まる書式の文字列がある箇所の数と、G03307 の数は等しい。
- I2: G03307 の有無にかかわらず、出力の文字列はこの ADR の前と同じである。ただし、vancouver の `et-al` を変えた分は除く。
- I3: 同梱の書式のどれかで、名に `.` を含まない文献を組むとき、G03307 は出ない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 名 `J.`、chicago-author-date | `Smith, J.. 2020.` と G03307 を一つ | I1, I2 |
| 名 `John`、chicago-author-date | `Smith, John. 2020.`、G03307 なし | I1, I3 |
| 名 `J.`、apa（著者の後が ` (`） | G03307 なし | I1 |
| 名 `J.`、`initials = true`、`initial-format = '{i}'` | G03307 なし | I1 |
| 名 `J.`、`initials = true`、`initial-format = '{i}.'`、chicago の文字列 | G03307 を一つ | I1 |
| 著者 7 人、vancouver | `et al. `、G03307 なし | I1, I3 |
| 書名が `.` で終わり、次の文字列が `. ` | G03307 を一つ | I1 |
| 欄の値が `.` 一字 | G03307 を一つ | I1 |
| 欄の値が `..` で終わる | G03307 を一つ | I1 |
| 欄の値が全角の `．` か `…` で終わる | G03307 なし | I1 |
| 項目の最後の欄が `.` で終わる | G03307 なし | I1 |
| 差し込みの無い欄の文字列が省かれ、隣が変わる | 省いた後の列で数える | I1 |
| 同じ文献が一覧に一つ、注に二つ出て、どれも `..` | G03307 を三つ | I1 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0487 I1 から I3 を名前の先頭に置いたテストを、golem-assemble と golem-driver に足す。
I1 は、欄と書式の文字列の短い列を列挙し、数えた箇所と G03307 の数を比べる。
I2 は、表の入力で、出力の文字列が変更の前のゴールデンと同じであることを確かめる。
I3 は、同梱の書式のすべてで、名に `.` を含まない著者 1 人と 7 人の文献を組み、G03307 が出ないことを確かめる。
テストは、実装の前に書いて落ちることを確かめる。

## トレードオフ

`..` は警告だけで出力に残るので、警告を読まないと誤りが紙面に残る。
自動で直すと、利用者が意図した `..`（省略の点など）も消すおそれがあり、root [ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md) の決定とも食い違う。
名の末尾の `.` を除く直し方は、文献の元のデータと表記が変わる。
頭文字を正しく組みたいときは、`initials = true` を勧める。
見本の論文で名のデータを直すのは、見本の文献の書き方を変えずに済ませるためである。
G03307 の位置は文献のデータの項目を指さないので、利用者は文のキーで文献を探す。

## 参考文献

- [root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md)
- [root ADR 0475](0475-complete-bibliography-declarations-and-citation-delimiters.md)
- [root ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md)
