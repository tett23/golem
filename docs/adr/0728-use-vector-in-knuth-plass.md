# ADR 0728: Golem.Layout.KnuthPlass の Vector 化による O(1) DP 参照

Status: proposed

## 文脈

[性能調査](../research/2026-12-16-typesetting-performance-profile.md) において、`pdf.layout` は `manual` で 37.749 秒（全体の 32.9%）、`complex-horizontal` で 1.486 秒（32.6%）、`samples/regex-engine` で 5.268 秒（22.5%）を占めた。
段落行を分割する [`breakParagraph`](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L473-L664) は、文書中のすべての段落、脚注、傍注、表セルに対して複数パス実行されるため、内部の配列参照コストが直接積算される。

## 調査した事項

[`breakParagraph`](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L496-L506) は入力リスト `items :: [Item]` とその累積和リスト `prefix :: [Totals]` を、配列ではなく `Map.fromList (zip [0 ..] ...)` に格納している。
そのため、行分割候補の判定 `isBreak`、改行後のスキップ `after`、ノード評価の `sumsTo`、行組み立ての `at`（[498〜664 行](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L498-L664)）のすべての参照が `Data.Map.!` による $O(\log N)$ の木探索とポインタ追跡になっている。

さらに、[`Totals`](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L500-L505) の生成には遅延の `scanl` が使われており、累積和の各要素がサンクとして残りやすい。

## 実装すること

`breakParagraph` の探索結果と選択される改行位置を一切変えずに、`items` と累積和 `prefix` の参照構造を連続配列へ置き換える。

1. `arr` を `Data.Vector.Vector Item`（`V.fromList items`）へ変更し、`at i` を `V.unsafeIndex arr i`（境界内保証がある箇所）または安全な添字参照へ置き換えて $O(1)$ 化する。
2. `prefix` を `scanl'`（正格版）または `V.scanl'` で構築した `Data.Vector.Vector Totals`（各フィールドを正格化した `Totals`）へ変更し、`sumsTo i` を $O(1)$ 化する。
3. 要素数 `n` は `V.length arr` から取得し、既存の `passes`、`evaluate`、`activeNodes` のアルゴリズムとタイブレーク規則は変更しない。

## 実装しないこと

Knuth-Plass 法の悪さ（badness）計算式、デメリッツ計算、パス 1 からパス 4 のフォールバック条件、および `Sp` 型（`Integer`）の表現変更は本 ADR の対象外とする。

## 不変条件

- I1: 任意の `Params`、行幅関数 `lineWidth`、および `[Item]` 列に対して、新しい `breakParagraph` が返す `Breaks`（選択されたパス、各行のアイテム列、過密判定）は変更前と一致する。
- I2: 添字 `i` に対する `at i`（`0 <= i < n`）および `sumsTo i`（`0 <= i <= n`）は、変更前の `Map.!` と常に同じ値を返し、境界外アクセスを起こさない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の `[Item]` または単一 `Box` | 変更前と同じ `Breaks`、境界エラーなし | I1, I2 |
| パス 1 からパス 4（過密行）まで遷移する長い段落 | 選択パスと全行の分割位置が変更前と一致 | I1, I2 |
| 強制改行ペナルティや伸縮フィラーを含む段落 | 変更前と同じ `Breaks` を返す | I1 |

## 受けいれ条件

- A1: `golem-layout`（列挙テストを含む）、`golem-typeset`、`golem-driver` の全既存テストが通過する。
- A2: `manual` および `complex-horizontal` の PDF 出力バイト列が変更前と一致し、`golem build --target pdf --timings` における `pdf.layout` の所要時間が改善する。

## テスト設計

`root ADR 0728 I1: vector breakParagraph parity` で空段落、短い段落、長い段落、強制改行、パス 4 過密行を含む入力群に対し、変更前（`Map` 版参照実装）と新実装の `Breaks` の一致を検証する。
`root ADR 0728 I2: index bounds` で `n = 0` および `sumsTo n` を含む全添字境界が安全に評価されることを確認する。
`root ADR 0728 A1: suite and pdf parity` で既存テストと代表文書の出力一致を確認する。

## トレードオフ

`golem-layout` パッケージに `vector` パッケージへの依存（既存の他パッケージですでに使用中）が必要になるが、標準的なコンテナであり依存の増加は最小限である。
`V.unsafeIndex` を使う場合は `0 <= i < n`（`sumsTo` は `0 <= i <= n`）の不変条件に依存するため、境界の検証をテストで固定する。

## 参考文献

- [性能調査（2026-12-16）](../research/2026-12-16-typesetting-performance-profile.md)
- [`Golem.Layout.KnuthPlass`](../../modules/golem-layout/src/Golem/Layout/KnuthPlass.hs#L473-L664)
