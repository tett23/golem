# ADR 0626: 参考文献の DOI の URL を、URL として組む

Status: accepted-pending

## 文脈

参考文献の書式で、DOI は `https://doi.org/{DOI}` と書くよう仕様書が勧めている（[root ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md)）。
2026-12-08 の目視で、論文の見本の参考文献の一覧に、和字のあいだが大きく割れた行があった（「日 本 語 教 育」）。
割れた行は、どれも DOI の URL の直前の行だった。

`URL` の欄は、URL として組まれる（[golem-doc ADR 0005](../golem-doc/adr/0005-bibliography-fields.md)）。
URL は、改行してよい位置を持ち、PDF と HTML でリンクになる。
しかし、書式の中で `https://doi.org/` と `{DOI}` をつないだ文字列は、URL として扱われない。
この ADR は、そのような文字列も URL として組む。

## 調査した事項

論文の見本（discourse-politeness）を `golem build --target pdf` で組み、2 ページめの右の段の、宇佐美（2015）の行の字の位置を測った。
行の長さは 225pt で、和字のあいだは 15.2pt（1.52 字）空いていた。
次の行の DOI の URL は 215.7pt あり、途中で改行できない一つの語として組まれていた。
そのため、DOI の前の行は、収まりきらない URL を次の行へ送った残りの字を、行の長さいっぱいに配っていた（行の伸ばし方は [root ADR 0274](0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md) が決める）。

書式の差し込みは、欄の名前が `URL` のときだけ URL の部品（`EntryUrl`）になる（[Formats.hs#L64-L69](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-bibliography/src/Golem/Bibliography/Formats.hs#L64-L69) の `bibliographyEntryParts`）。
`https://doi.org/` は書式の文字、`{DOI}` は `DOI` の欄なので、どちらも普通の文字の部品になる。
URL の部品は、PDF では `url` の文字スタイルとリンクにし（[Flow/Heads.hs#L674-L676](https://github.com/tett23/golem/blob/e675027a1c990d9c721030dbc53a0162c8b5ddf7/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L674-L676)）、行分割で URL の改行の位置を持つ。

同じ見本の書式を `{URL}` に替えると、DOI の URL は途中で改行され、前の行の和字のあいだは 2.5pt と 1.57pt になった。

## 実装すること

- 書式の一つの片を差し込んだ結果の中で、`http://` か `https://` で始まる一続きの文字列（以下、片の URL）を、一つの URL の部品にする。
  `http://` と `https://` の大文字と小文字は区別しない。
  片の URL は、書式の文字と `URL` のほかの欄の値をまたいでいてもよい。
- 片の URL は、次のどれかの直前で終わる。
  - 空白、または片の終わり。
  - 和字（漢字、仮名）と、全角の約物（`）`、`。`、`、` など）。
  - `URL` の欄の値。
- 片の URL の末尾の `.`、`,`、`;`、`:` は、URL に含めず、普通の文字の部品にする。
- 片の URL の前後の文字は、今のとおり普通の文字の部品にする。
- 片の URL の一部に文字スタイル（`styles` の欄ごとの指定）が当たっているときは、その文字スタイルは URL の部品の全体には当てず、`url` の文字スタイルを当てる。
- `URL` の欄は、今のとおり、値の全体を一つの URL の部品にし、前後の書式の文字とつながない。
- URL の部品は、今の `URL` の欄と同じく、PDF と HTML と EPUB でリンクになり、行分割で URL の改行の位置を持つ。
- `docs/specifications.md` の参考文献の書式の節に、上の規則を書く。
  同じ節の「URL のリンクと媒体ごとの文字のエスケープは既存の扱いを保つ」の文に、片の URL もリンクになることを書き足す。
- 採択のときに、[golem-doc ADR 0005](../golem-doc/adr/0005-bibliography-fields.md) の「URL の改行」の節に、この ADR を補足（`supplement`）として記録する。
  0005 は URL の部品を `URL` の欄に限ったので、この ADR はその範囲を広げる。

## 実装しないこと

- `https://` の無い DOI（`10.20721/…`）を URL にすること。
  それは URL ではないので、リンクにも改行の位置にもしない。
- 参考文献の一覧の外の本文の中の URL の扱いを変えること。

## 不変条件

- I1: 書式の片を差し込んだ結果に、`URL` の欄の値の外で `http://` か `https://`（大文字と小文字を区別しない）で始まる片の URL があれば、それはちょうど一つの URL の部品になり、その部品は上の終わりの規則で決まる位置で終わる。
- I2: URL の部品と普通の文字の部品の文字をつなぐと、差し込んだ結果の文字列に等しい。
- I3: `URL` の欄の値の外に `http://` も `https://` も（大文字と小文字を区別せずに）含まない片の部品は、この ADR の前と同じである。
- I4: `URL` の欄の値は、前後の書式の文字によらず、値の全体がちょうど一つの URL の部品になる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `pieces = ["https://doi.org/{DOI}"]`、DOI が `10.1/x` | `https://doi.org/10.1/x` が一つの URL の部品 | I1, I2 |
| `pieces = ["{URL}"]` | 値の全体が URL の部品（今と同じ） | I3, I4 |
| `pieces = ["{URL}/"]` | 値の全体が URL の部品で、`/` は普通の文字 | I2, I4 |
| `pieces = ["DOI: {DOI}"]`、DOI が `10.1/x` | すべて普通の文字（今と同じ） | I3 |
| `pieces = ["（https://doi.org/{DOI}）"]` | 括弧は普通の文字、その内側が URL の部品 | I1, I2 |
| `pieces = ["https://doi.org/{DOI}."]` | 末尾の `.` は普通の文字 | I1, I2 |
| `pieces = ["https://doi.org/{DOI}。"]` | 末尾の `。` は普通の文字 | I1, I2 |
| `pieces = ["HTTPS://doi.org/{DOI}"]` | URL の部品 | I1 |
| `pieces = ["http:// {DOI}"]`（空白を含む） | `http://` だけが URL の部品 | I1, I2 |
| DOI が空で、片が省かれる | 何も組まない（今と同じ） | I3 |

## 受けいれ条件

- A1: 論文の見本を組み、DOI の前の行の和字のあいだが割れていないことを目で確かめる。

## テスト設計

テスト名は `root ADR 0626` と、確かめる番号で始める。

- I1 から I4: golem-bibliography のテストで、境界の表の書式と欄から部品を作って確かめる。
  I2 は、書式の文字と欄の値を Hedgehog で作って確かめる。
- 論文の見本の DOI の行が途中で改行されることを、golem-driver のテストで確かめる。
- 片の URL が HTML の出力でリンク（`<a href>`）になることを、golem-driver のテストで確かめる。
- A1: 手で確かめる。

## トレードオフ

書式の文字に `https://` を書いた片は、書き手が URL のつもりでなくても URL になる。
そのような書き方は考えにくいので、受け入れる。
その代わりに、仕様書が勧める DOI の書き方が、`URL` の欄と同じく改行されリンクになる。

## 参考文献

- [root ADR 0480](0480-complete-bibliography-sorting-and-conditional-formats.md)
- [golem-doc ADR 0005](../golem-doc/adr/0005-bibliography-fields.md)
- [root ADR 0274](0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)
