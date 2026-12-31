# ADR 0865: 描く字を、行ごとの連続した配列に置く

Status: superseded-pending [{"part":"不変条件 I1","by":["docs/adr/0868-join-glyph-runs-across-boxes.md"],"kind":"replace"}]

## 文脈

golem は、組んだ行を PDF に描くとき、字を一つずつ Haskell の値にする。
この値は、字形の番号、位置、元の文字、原稿の範囲を持つ。
対応表（`layout-map.json`）を書くビルドは、[root ADR 0823](0823-release-per-page-glyph-records-after-compaction.md) により、この値をページごとに要約して捨てる。
ユーザーマニュアル（576 ページ、以下「マニュアル」）では、描く字は 418,263 個ある。

それでも、字ごとの値を作る費用は残る。
要約した対応表のまとまりも、全ページを描き終えるまで残り、ガベージコレクタが何度もたどる。
そこで、本 ADR は、描く字を行ごとの連続した配列に置くことを決める。

字をまとめても、字ごとの原稿の範囲（以下「字の範囲」）は失えない。
v3 の GUI は、ページの上の操作を原稿へ書き戻すために、字の範囲を引くからである。

## 用語

- **素の箱**: 字形を並べるだけで描ける箱。
- **一般の経路**: 字を一つずつ値にして描く、今の経路。

## 調査した事項

### 試作の構造

試作は、golem の枝 `poc/manual-preview-20s` にある次の三つのコミットである。
コードを読んで、次のことを確かめた。

- [`234adfcfc`](https://github.com/tett23/golem/commit/234adfcfcd8b57aae8732cf301213c90cf48092d) は、素の箱の字を [`GlyphBuf`](https://github.com/tett23/golem/blob/234adfcfcd8b57aae8732cf301213c90cf48092d/modules/golem-pdf/src/Golem/Pdf/GlyphBuf.hs#L28) に置く。
  字形、符号、位置、文字の終わりを、それぞれ一つの配列に持つ。
- 同じコミットの [`SourceTable`](https://github.com/tett23/golem/blob/234adfcfcd8b57aae8732cf301213c90cf48092d/modules/golem-typeset/src/Golem/Typeset/PlainRun.hs#L117) は、行の文字から字の範囲を引く表である。
  原稿で隣り合う文字は一つの行にまとめ、先頭からの距離で位置を求める。
- [`plainBox`](https://github.com/tett23/golem/blob/234adfcfcd8b57aae8732cf301213c90cf48092d/modules/golem-typeset/src/Golem/Typeset/PlainRun.hs#L174) は、箱が素の箱でなければ `Nothing` を返し、箱は一般の経路で描かれる。
- [`000988542`](https://github.com/tett23/golem/commit/0009885426ce76289e551453fc42e857dcc08cdc) は、対応表のためのページごとのまとまりを、[`PageRuns`](https://github.com/tett23/golem/blob/0009885426ce76289e551453fc42e857dcc08cdc/modules/golem-preflight/src/Golem/Preflight/PageRuns.hs#L28) の配列に詰める。
- [`83f3fa441`](https://github.com/tett23/golem/commit/83f3fa441efe53f1fb22b5ffb4af85a19f4cc25e) は、テストの型の注釈だけを直す。

### 計測

2026-12-30 に Apple M1 Max で測った。
ほかのビルドで CPU が埋まっていたので、時間ではなく、`/usr/bin/time -l` の実行命令数（G は 10 億）で比べる。

| 版 | マニュアルの命令数（G） | 最大の常駐メモリー |
| --- | --- | --- |
| 基準 | 244.5 から 256 | 約 5 GB |
| 描く字を配列に置く | 約 203 | 約 3 GB |

PDF、対応表、`pages.json` のハッシュは、どれも基準と一致した。

原稿に一対一の元がない字は、マニュアルで 31,771 字（7.6%）、『蟹工船』で 270 字（0.4%）、『数理論理学』で 21,202 字（32.7%）あった。
番号、目次、数式の記号などである。

### 確かめていないこと

三つのコミットのそれぞれが減らした命令数、素の箱にならなかった箱の割合、Linux と Windows と wasm32 での費用は、未確認である。

## 決定

### 実装すること

- 行の中で隣り合う素の箱の字を、一つの `GlyphBuf` に置く。一般の経路で描く箱が挟まれば、その前と後で分ける。
- 次のどれかに当てはまる箱は、一般の経路で描く。
  - 色のグリフ、輪郭、外字、合成した斜体か太字を使う箱。
  - 位置か大きさが 32 ビットの整数に、字形の番号か符号が 16 ビットの整数に収まらない箱。
  - 横組みの音声記号のように、字を組にして置く箱。
  - 字の範囲の表が、箱の文字の数と合わない箱。
- 字の範囲は `SourceTable` に置き、文字の単位で引けるようにする。
- 対応表のためのまとまりは、ページごとに `PageRuns` の配列に詰める。
  数が 32 ビットに収まらないページは、値を切り詰めず、今と同じリストで持つ。

### 実装しないこと

- 対応表の形式は変えない。
- 字のまとまりを、箱をまたいで一つにしない。
  この変更は [root ADR 0868](0868-join-glyph-runs-across-boxes.md) で決める。
- SIMD の命令は使わない。

## 型とデータ構造

```haskell
-- 行の字。i 番目の字は、各配列の i 番目にある。
data GlyphBuf = GlyphBuf
  { gbGlyph, gbCode :: !(Vector Word16)
  , gbX, gbY :: !(Vector Int32)      -- ページの上の原点（sp）
  , gbTextEnd :: !(Vector Int32)     -- gbText の中の終わり（バイト）
  , gbPart :: !(Vector Word8)        -- 合字のまとまりの中の順番
  , gbRun :: !(Vector Int32)         -- 書体、大きさ、変形の表の行
  , gbText :: !Text                  -- 続けて、書体、大きさ、変形の表を持つ
  }

-- 行の文字から原稿の範囲を引く表。
data SourceTable = SourceTable
  { stByte :: !(Vector Int32)        -- 行の文字の中の始まり
  , stKind :: !(Vector Word8)        -- 書いたまま、一つのトークン、元がない
  , stFile, stFrom, stTo :: !(Vector Int32)
  }
```

## 不変条件

- I1: 配列を使う PDF は、一般の経路だけで描いた PDF とバイト単位で同じである。
- I2: 配列を使う `layout-map.json` と `pages.json` は、一般の経路だけで作ったものとバイト単位で同じである。
- I3: 行のどの文字についても、`SourceTable` から引いた範囲は、箱の `SrcSpan` から直に求めた範囲と等しい。
- I4: 原稿に元がない文字の範囲は「無い」であり、近くの文字の範囲を返さない。
- I5: 配列の要素の型に収まらない数を含む箱は、一般の経路で描く。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の行 | 字が 0 個で、描く命令が無い | I1, I2 |
| 一字の行 | 一般の経路と同じ | I1, I3 |
| 二文字が一つの合字になる | 二文字の範囲を引ける | I3 |
| 素の箱の間に絵文字の箱がある行 | 絵文字の箱だけを一般の経路で描き、`GlyphBuf` は二つになる | I1, I2 |
| 原稿で隣り合わない二つの箱 | 表の行を分け、それぞれの範囲を返す | I3 |
| 自動の番号と本文が並ぶ行 | 番号の範囲は「無い」 | I4 |
| 位置が 2,147,483,647 sp | 配列に置く | I5 |
| 位置が 2,147,483,648 sp | 一般の経路で描く | I5 |

## 受けいれ条件

- A1: 不変条件の表の行が、期待のとおりになる。
- A2: マニュアル、『蟹工船』、『数理論理学』、`samples/golem-suite-slides` の PDF、`layout-map.json`、`pages.json`、diagnostic が、変更の前とバイト単位で同じである。
- A3: マニュアルの命令数が、続けて測った変更前の 90% 以下になる。
  90% は、試作の 79% から 83% に、数 % の揺れを見込んで置いた値である。
- A4: `golem-pdf`、`golem-preflight`、`golem-typeset`、`golem-driver` のテストと、wasm32 のビルドが CI で通る。

## テスト設計

- `root ADR 0865 I3, I4`: 書いたままの文字、トークン、元がない文字を混ぜた箱の列を生成し、文字ごとの範囲を `SrcSpan` から求めたものと比べる。
  試作の [`PlainRunSpec`](https://github.com/tett23/golem/blob/83f3fa441efe53f1fb22b5ffb4af85a19f4cc25e/modules/golem-typeset/test/PlainRunSpec.hs) が、この形である。
- `root ADR 0865 I5`: `toInt32` に、上限、上限の次、下限、下限の前を渡す。
- I1 と I2 は、A2 の 4 冊の出力を変更の前後で比べて確かめる。
  二つの経路を切り替える入り口は、[root ADR 0495](0495-no-src-code-only-for-tests.md) に反するので置かない。
- A3 は、手で計って記録する。

## 採らなかった案

- **字ごとの値のまま、読まれない項目だけを作らない**: 割り当ての減りは 0.1% 以下だった。
- **ページごとに要約して捨てる今の処理だけで済ませる**: 字を一つずつ値にする費用が残る。
  表の基準は、この処理を含む。
- **字の範囲を行ごとに一つにまとめる**: 配列は小さくなるが、字から原稿へ戻れなくなる。

## トレードオフ

字を描く経路が二つになるので、字の描き方を変えるときは、素の箱の条件と一般の経路の両方を確かめる必要がある。

## 参考文献

- [root ADR 0495: テストのためだけの本体のコードを置かない](0495-no-src-code-only-for-tests.md)
- [root ADR 0663: 組版結果から原稿の文字位置とページと段の対応表を出す](0663-layout-source-map.md)
- [中間表現を減らしてプレビューを速くする試行（2026-12-30）](../research/2026-12-30-ir-optimization-trials.md)
