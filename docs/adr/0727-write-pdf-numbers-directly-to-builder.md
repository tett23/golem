# ADR 0727: Golem.Pdf.Writer の固定小数点 Builder 直接書出しと pageStream の線形化

Status: accepted

## 文脈

[性能調査](../research/2026-12-16-typesetting-performance-profile.md) において、`manual` の PDF ビルド（`cca3d8940`）は合計 31.75 GB のヒープを割り当て、GC CPU 時間が 11.332 秒（user CPU 時間の 23.5%）に達した。
また、[`writePdfTarget`](../../modules/golem-driver/src/Golem/Driver.hs#L1723) が `missingGlyphs view` を評価する時点で `writePdf` の直列化が強制されるため、`target.self` が 22.024 秒（19.2%）を占めている。

## 調査した事項

[`Golem.Pdf.Writer`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L461-L487) の数値出力関数 [`num`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L461-L462)、[`edgeRule`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L469-L474)、[`ratio`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L486-L487) は、すべて `B.byteString . TE.encodeUtf8 . spToPt` または `showRational4` を使っている。
そのため、PDF ストリーム内の全座標、罫線、グリフ位置（`Tm` 演算子）ごとに `Rational` から `Text` を構築し、さらに `TE.encodeUtf8` で `ByteString` を割り当ててから `Builder` に渡す二重の中間アロケーションが発生している。

一方、[`Golem.Pdf.Number`](../../modules/golem-pdf/src/Golem/Pdf/Number.hs#L35-L51) では、すでに [root ADR 0254](0254-write-glyph-codes-without-printf.md) により `hex4` と `decimal10` が `Text` や `printf` を経由せず `B.Builder` を直接返すよう実装されている。
加えて、[`pageStream`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L494-L514) の `go` は遅延の `foldl` でサンクを蓄積し、かつ `Tagged l ms` ごとに `B.intDec (length ls)` を呼んでいるため、タグ付き PDF（PDF/UA）でタグ数 $M$ に対して $O(M^2)$ の長さを計算している。

## 実装すること

PDF に書き出すバイト列を 1 バイトも変えずに、数値直列化の中間割り当てと `pageStream` の二次時間を解消する。

1. `Golem.Pdf.Number` に `spToPtBuilder :: Sp -> B.Builder` と `showRational4Builder :: Rational -> B.Builder` を追加する。
   小数点以下 4 桁への半偶数丸めと末尾の不要な 0 および小数点の削除（[golem-pdf ADR 0001](../golem-pdf/adr/0001-deterministic-pdf-writer.md) と [root ADR 0103](0103-unit-conversion.md)）を整数演算のみで直接 `B.Builder` へ書き出す。
   `Sp` は 65536 分の 1 pt の整数であるため、分子の `Integer`（または `Int64` 範囲に収まる場合の高速経路）から `Text` を介さずに直接 ASCII バイト列を生成する。
2. `Writer.hs` の `num`、`edgeRule`、`ratio`（および `exactPosition` 等）を新しい `Builder` 関数へ置き換える。
3. `pageStream` の `go` について、現在位置の `mcid :: !Int` をカウンタ引数として持ち、正格な `foldl'`（または末尾再帰）で走査することで `length ls` を $O(1)$ にし、サンクの蓄積をなくす。

## 実装しないこと

PDF の数値精度（小数点以下 4 桁、半偶数丸め）や出力書式そのものは変更しない。
また、`Golem.Length` の公開 `Text` API（`ptText` や `showRationalDigits`）の削除や仕様変更は行わない。

## 不変条件

- I1: 任意の `Sp` と `Rational` について、`spToPtBuilder` と `showRational4Builder` が生成するバイト列は `TE.encodeUtf8 (spToPt x)` および `TE.encodeUtf8 (showRational4 r)` と全バイト一致する。
- I2: 任意の `[Content]` 列に対して、新しい `pageStream` が返す `(ByteString, [LeafId])` は変更前と全バイトおよびリストの全要素で一致する。
- I3: `pageStream` の実行時間はタグ付き要素数 $M$ に対して線形時間である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `0`、負値、整数 pt（`65536` sp）、`0.00005` の境界（半偶数丸め） | 既存の `TE.encodeUtf8 . spToPt` と全バイト一致 | I1 |
| `Int64` 範囲を超える大きな `Rational` | オーバーフローせず既存の `showRational4` と全バイト一致 | I1 |
| 空の `[Content]`、ネストした `Moved`、多数の `Tagged` | 変更前とストリームおよび `[LeafId]` が一致 | I2, I3 |

## 受けいれ条件

- A1: `golem-pdf`、`golem-typeset`、`golem-driver` の全既存テストと、決定論ハッシュ検査（`scripts/determinism/`）がすべて通過する。
- A2: `manual` の `golem build --target pdf --timings` において、総ヒープ割り当て量（`rts.allocatedBytes`）、GC CPU 時間、および `target.self` が変更前より有意に減少する。

## テスト設計

`root ADR 0727 I1: builder number parity` で `0`、負値、半偶数丸めの境界（`q` が偶数と奇数の両側）、巨大な値を含むプロパティテスト（QuickCheck または網羅テスト）を行い、既存の `TE.encodeUtf8 . spToPt` と `showRational4` のバイト列と比較する。
`root ADR 0727 I2: pageStream parity` で `Artifact`、`Tagged`、空マーク、入れ子 `Moved` を含むテストケースで出力の完全一致を検証する。
`root ADR 0727 A1: determinism and pdf bytes` で `manual` の PDF 出力バイト列が変更前と一致することを確認する。

## トレードオフ

`Int64` 高速経路と `Integer` フォールバック経路を分ける場合は実装が数行増えるが、既存の `Text` 変換関数との同値テストで正しさを担保できる。
一方で、出力バイト列が同一であるため、既存の PDF/X-4 や PDF/A-2a の検証結果には一切影響しない。

## 参考文献

- [性能調査（2026-12-16）](../research/2026-12-16-typesetting-performance-profile.md)
- [`Golem.Pdf.Writer`](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs#L461-L514)
- [`Golem.Pdf.Number`](../../modules/golem-pdf/src/Golem/Pdf/Number.hs#L1-L51)
- [root ADR 0254](0254-write-glyph-codes-without-printf.md)
- [golem-pdf ADR 0001](../golem-pdf/adr/0001-deterministic-pdf-writer.md)
