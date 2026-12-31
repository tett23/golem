# ADR 0878: `sist02` と `vancouver` の引用の番号に、文献の中の位置を添える

Status: accepted-pending

## 文脈

`[cite a page=12]` は「文献 a の 12 ページ」を指す（[root ADR 0266](0266-citation-locators-and-multiple-keys.md)）。
しかし、文献の様式に `sist02` か `vancouver` を選ぶと、書いた位置は、エラーも警告も無く消える。
この ADR は、二つの様式で位置をどう組むかを決める。

## 調査した事項

### 今の動き

位置が消えるのは、引用の書式に `{locator}` が無いためである。

- [`sist02.toml` の 9 行め](https://github.com/tett23/golem/blob/112e76df6aee81514809c920aced4a8ba0ea5bc7/modules/golem-project/data/bibliography/sist02.toml#L9) と [`vancouver.toml` の 9 行め](https://github.com/tett23/golem/blob/112e76df6aee81514809c920aced4a8ba0ea5bc7/modules/golem-project/data/bibliography/vancouver.toml#L9): `citation = ['[{number}]']`
- [`ieee.toml` の 10 行め](https://github.com/tett23/golem/blob/112e76df6aee81514809c920aced4a8ba0ea5bc7/modules/golem-project/data/bibliography/ieee.toml#L10): `citation = ['[{number}', ', {locator}', ']']`

同梱の七つの様式のうち、`{locator}` が無いのはこの二つだけである。
二つの宣言を写し、書式だけを `ieee` と同じにした本を組んだ（コミット `3534e1ad8`）。

| 引用 | 今の二つの様式 | 写した `sist02` | 写した `vancouver` |
| --- | --- | --- | --- |
| `[cite a page=12]` | `[1]` | `[1, p. 12]` | `[1, p. 12]` |
| `[cite a page=112...115]` | `[1]` | `[1, p. 112-115]` | `[1, p. 112-5]` |
| `[cite a chapter=3]` | `[1]` | `[1, chapter 3]` | `[1, chapter 3]` |
| `[cite a section=2]` | `[1]` | G03166 | G03166 |

### SIST 02 の定め

読んだ SIST の資料には、本文の番号に位置を添える書き方の定めが無い。

- SIST 08 の 5.9 (a) は、本文中では「参照文献の一連番号又は参照文献の著者名等を用いた参照記号を該当箇所に記載する」とだけ書く。
- SIST の質問と回答の Q31 は、雑誌の記事の一部を特に指定して参照する表記法を、SIST 02 では規定していないと書く。単行本では、一覧の総ページ数の代わりに参照したページを書くと答える。

一覧のページは、SIST 02 の 4.3.12 が、数字の前に `p.` を付け、範囲も `p. 1231-1243` とすると定める。

### Vancouver の定め

ICMJE の推奨は、本文の引用を「Arabic numerals in parentheses」で示すとだけ書き、位置には触れない。
NLM の見本のページには、一覧の例だけがあり、本文の番号の例は無い。
*Citing Medicine* の本文は、公開しているサイトがブラウザーの検査のページを返すので読めず、定めの有無は未確認である。

広く使われる形は、文献管理ソフトが共有する CSL の様式で確かめた（コミット `aacbd108c`）。
名前に NLM か Vancouver を含む様式を十個読むと、位置を組むのは、UCL University College と Universitat Oberta de Catalunya の二つだった。
どちらも、番号、コンマ、位置の順に組み、後者は直接の引用の例として `(1, p. 260)` を示す。
ほかの八つと SIST 02 の様式は、位置を組まない。

## 比べた案

| 案 | 欠点 |
| --- | --- |
| 1. `[1, p. 12]` と組む | 定めの無い形を、様式の名前で出す |
| 2. 位置を書いたらエラーにする | ページを示したい書き手は、宣言を写して直すことになる |
| 3. 警告だけを出し、位置を組まない | 書いた情報が読み手に届かない |
| 4. `[1] p. 12` のように、括弧の外に置く | 読んだ様式に例が無い |

案 1 を採る。
書いた位置を失わず、位置を組む様式と `ieee` の形にそろうためである。
投稿先が位置を認めなければ、書き手は位置を書かなければよい。

## 実装すること

`sist02` と `vancouver` の引用の書式を、次のとおりにする。

```toml
citation = ['[{number}', ', {locator}', ']']
```

ラベル、範囲の書き方、引用の並べ方は変えない。
ページのラベルは範囲でも `p.` のままとし、`vancouver` は、一覧と同じく範囲の終わりの数を縮める。
`page` と `chapter` のほかの位置は、ラベルの宣言が無いので、ほかの同梱の様式と同じく G03166 のエラーになる。

仕様書の同梱の様式の表に、二つの様式の位置の形は Golem が決めたもので、SIST 02 と ICMJE の推奨には定めが無いことを書く。
[文献スタイルの調査](../research/bibliography-styles.md) に、この ADR で読んだ資料を足す。

## 実装しないこと

- 書き手が自分で宣言した様式に `{locator}` が無いとき、diagnostic を出すこと。同じく黙って消えるが、すべての様式に関わるので、別に決める。
- `vancouver` の番号の括弧を、ICMJE の推奨の丸括弧に変えること。

## 不変条件

- I1: 位置を書いた `[cite]` は、同梱のどの様式でも、位置の値が出力に出るか、エラーになる。
- I2: 位置の無い引用の印は、この ADR の前と等しい。
- I3: 参考文献の一覧は、引用に位置があってもなくても等しい。

| 入力 | 期待（`sist02`、`vancouver`） | 不変条件 |
| --- | --- | --- |
| `[cite a]` | `[1]`、`[1]` | I2 |
| `[cite a page=12]` | `[1, p. 12]`、`[1, p. 12]` | I1, I3 |
| `[cite a page=112...115]` | `[1, p. 112-115]`、`[1, p. 112-5]` | I1 |
| `[cite a section=2]` | G03166、G03166 | I1 |
| `[cites: [cite a page=12]\|[cite b]]` | `[1, p. 12], [2]`、同じ | I1, I2 |

## 受けいれ条件

- A1: 二つの様式を選んだ本の PDF、HTML、EPUB、プレーンテキストで、`[cite a page=12]` の印が `[1, p. 12]` になる。

## テスト設計

- I1: golem-driver のテストで、同梱の七つの様式と、26 種類の位置のすべてを組み合わせる。
- I2、I3、A1: 位置のある原稿と無い原稿を組み、印と一覧を比べる。表の行は、期待する文字列と比べる。

## トレードオフ

位置を書いた今の原稿は、紙面の字が増え、改行と改ページが変わりうる。
`section` などの位置を書いた原稿は、エラーで止まるようになる。
範囲の書き方の設定（`page-range`）は一覧と引用で分けられないので、`vancouver` の範囲は `p. 112-5` と縮む。

## 参考文献

- [SIST 02:2007「参照文献の書き方」](https://warp.ndl.go.jp/20220119/20220113214833/jipsti.jst.go.jp/sist/handbook/sist02_2007/sist02.htm)
- [SIST 08](https://warp.ndl.go.jp/20220119/20220113214833/jipsti.jst.go.jp/sist/handbook/sist08_2010/sist08.htm)
- [SIST の質問と回答](https://warp.ndl.go.jp/20220119/20220113214833/jipsti.jst.go.jp/sist/qa/answer.html)
- [ICMJE, Preparing a Manuscript for Submission to a Medical Journal](https://www.icmje.org/recommendations/browse/manuscript-preparation/preparing-for-submission.html)
- [NLM, Samples of Formatted References](https://www.nlm.nih.gov/bsd/uniform_requirements.html)
- CSL の様式: [UCL University College](https://github.com/citation-style-language/styles/blob/aacbd108c10dcefc7a0bf8c3280fd26fcb472eff/ucl-university-college-vancouver.csl)、[Universitat Oberta de Catalunya](https://github.com/citation-style-language/styles/blob/aacbd108c10dcefc7a0bf8c3280fd26fcb472eff/universitat-oberta-de-catalunya-vancouver.csl)、[SIST 02](https://github.com/citation-style-language/styles/blob/aacbd108c10dcefc7a0bf8c3280fd26fcb472eff/sist02.csl)
- [Citing Medicine, 2nd edition](https://www.ncbi.nlm.nih.gov/books/NBK7256/)（読めなかった。ほかの資料は 2026-12-31 に読んだ）
