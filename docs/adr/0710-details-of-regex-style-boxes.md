# ADR 0710: 正規表現スタイルの箱の細部を決める

Status: superseded [{"part":"照合の記録（CLI は足さないこと）","by":["docs/adr/0736-cli-expose-regex-matches-and-anchor.md"],"kind":"replace"}]

## 文脈

[root ADR 0661](0661-regex-style-boxes.md) は、正規表現スタイルに一致した列を、決めた字数幅の箱に組むと決めた。
その実装（PR #1582）は、ADR が書いていない次の五点を実装の側で決めた。

1. 箱の幅の誤りの diagnostic のコード。0661 は「箱がない場合の幅指定と 0 以下の値は設定の位置で diagnostic を出す」と書き（0661 の 29 行目）、コードを決めていない。
2. 照合の記録 `regex-matches-v1` を、CLI として出すか、ライブラリの関数として出すか。
3. 記録の段落の識別子の形。
4. ルビの親文字の中に収まる列を箱にするか。0661 が除くのは、ルビの境界をまたぐ列だけである（同 46 行目）。
5. フォントが二字を一つの合字にしたときに、内側の送りを足すか。0661 は合字に触れていない。

この ADR は、実装の決定を 0661 の補足として記録する。

## 調査した事項

- 1: 箱の幅が 0 以下のときと、箱の無い組に `box-width` が当たるときは G03338 になる（[`Checks.hs` の 1226〜1236 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-project/src/Golem/Project/Style/Checks.hs#L1226-L1236)）。位置は `box-width` を書いた側である。テストは `modules/golem-project/test/Main.hs` の 2793 行目の `root_adr0661_settings`。
- 2: `regexMatchesV1 :: [(Text, ByteString)] -> Evaluated -> RegexMatches` はライブラリの関数である（[`RegexMatches.hs` の 72 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-driver/src/Golem/Driver/RegexMatches.hs#L72)）。製品の経路からは呼ばず、`scripts/ci/test-only-code-allow.tsv` の 17 行目に 0661 を根拠として載せている。
- 3: 段落の識別子は `原稿名#n` で、`n` は原稿の中で照合した段落を 0 から数えた番号である（同 77〜78 行目、docs/specifications.md の 5026〜5029 行目）。
- 4: 親文字の字を一つでも含む列は箱にしない（[`RegexStyle.hs` の 450 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-eval/src/Golem/Eval/RegexStyle.hs#L450)、docs/specifications.md の 4989 行目）。
- 5: 合字にした字のあいだには、内側の送りを足さない（docs/specifications.md の 5010 行目）。

## 実装すること

### 箱の幅の誤り

`box-width` が 0 以下のときと、箱の無い組に `box-width` が当たるときは、G03338 のエラーとし、`box-width` を書いた位置に出す。

### 照合の記録

`regex-matches-v1` は、[root ADR 0663](0663-layout-source-map.md) の `anchor-v1` と同じく、ライブラリの関数として出し、CLI は足さない。
記録を使うのは Aleph などの外の道具で、`golem` を呼ぶよりライブラリを読むほうが入力の版を揃えやすいからである。
段落の識別子は `原稿名#n` とし、`n` はその原稿で照合した段落を 0 から数える。
注の本文の段落は、注を置いた段落の後に数える。

### ルビと合字

ルビの親文字の字を一つでも含む列は、境界をまたがなくても箱にしない。
親文字の中だけを箱にすると、読みの幅と箱の幅のどちらで親文字を割り付けるかが決まらないからである。
フォントが二字を一つの合字にしたときは、字形のあいだが無いので、内側の送りを足さない。

## 実装しないこと

- `regex-matches-v1` を出す CLI。
- 親文字の中だけを箱にする組み方。

## 不変条件

- I1: `box-width` が 0 以下であることと、箱の無い組に当たることの、それぞれの条件ごとに、G03338 がちょうど一つ、`box-width` を書いた位置に出る。
- I2: `regexMatchesV1` の段落の識別子は、どれも `原稿名#n` の形で、同じ原稿の中で `n` は 0 から欠けずに増える。
- I3: 親文字の字を含む一致の列は、箱にならない。
- I4: 合字になった二字のあいだの送りは 0 である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `box-width = 0` | G03338 一つ | I1 |
| 箱の無い組の `box-width = 3` | G03338 一つ | I1 |
| 箱の無い組の `box-width = 0` | G03338 二つ | I1 |
| `box-width = 1` | diagnostic なし | I1 |
| 二つの原稿で三つの段落が一致 | `a#0`、`a#1`、`b#0` | I2 |
| 親文字の中だけに収まる一致 | 箱なし | I3 |
| 親文字の境界をまたぐ一致 | 箱なし | I3 |
| 合字になる二字の一致 | 二字のあいだの送りは 0 | I4 |

## 受けいれ条件

- A1: 仕様書の正規表現スタイルの箱の節が、この ADR へのリンクとともに、上の決定を書いている。

## テスト設計

既存の `root_adr0661_settings`、`RegexBoxSpec.hs`、`RegexStyleSpec.hs` のうち上の性質を確かめるテストを、`root_adr0710_i1_…` から `root_adr0710_i4_…` に付け直す。
I2 の欠けの無い番号と I4 の合字の送りを確かめるテストが無ければ足す。
A1 は、仕様書の差分で確かめる。

## トレードオフ

ライブラリの関数にすると、外の道具は Haskell から呼ぶか、Golem の内部を組み込む必要がある。
親文字の中を箱にしないので、ルビの付いた語の一部を揃える組み方はできない。

## 参考文献

- [root ADR 0661](0661-regex-style-boxes.md)
- [root ADR 0663](0663-layout-source-map.md)
