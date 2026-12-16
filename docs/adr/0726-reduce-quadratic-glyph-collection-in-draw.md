# ADR 0726: Golem.Typeset.Draw のグリフ集計と重複除去を準線形時間にする

Status: accepted

## 文脈

[性能調査](../research/2026-12-16-typesetting-performance-profile.md) の `golem build --timings` 計測において、`pdf.embed` は小規模案件で 47.4% から 71.3%、`samples/regex-engine` で 32.8%（7.661 秒）、`manual` で 17.3%（19.857 秒）を占めた。
実態として、[`renderPdfOutputsTimed`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L319-L336) では `writeDocumentViewWith` の結果が遅延評価され、`pdf.embed` の区間でページ描画 `drawn` の強制と全グリフ集計が初めて実行されている。

## 調査した事項

[`writeDocumentViewWith`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L895-L899) には、計算量と中間割り当ての大きな箇所が三つ存在する。

1. `uses` の構築（[895 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L895)）は全ページの全グリフ使用を巨大なリスト内包表記で展開し、`Map.fromListWith (<>)` でリスト結合を繰り返している。
2. `used` の構築（[897 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L897)）は `g \`notElem\` map fst entries` を実行しており、フォントごとのユニークグリフ数 $G$ に対して $O(G^2)$ の線形探索となっている。
3. 色スウォッチ集計（[968 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L968)）は全ページの全グリフ色に対して `Data.List.nub`（$O(N^2)$）を呼んでいる。

## 実装すること

出力する PDF のバイト列と `View` の順序と内容を一切変えずに、`Golem.Typeset.Draw` のグリフ集計と重複除去を $O(N \log N)$ 以下へ置き換える。

1. [897 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L897) の `entries` から `IntSet`（または `Set Int`）を一度構築し、`g \`notElem\` map fst entries` を `IntSet.notMember g entrySet` に置き換える。
2. [968 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L968) の `nub` を既存の `nubOrd`（`Data.Containers.ListUtils`）へ置き換える（先頭出現順を保つ）。
3. [895 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L895) と [899 行](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L899) の `uses` と `firstUses` について、ページ単位の `parPages` 評価内でページごとの局所 `Map` へ正格に畳み込み、最後にページ順を保って統合することで巨大中間リストの生成をなくす。

## 実装しないこと

`ToUnicode` マップの割り当て規則（[`toUnicodeOf`](../../modules/golem-typeset/src/Golem/Typeset/TextLayer.hs#L33)）や、フォントのサブセット化アルゴリズム自体は変更しない。
また、出力 PDF のバイト列を変えるような順序変更は行わない。

## 不変条件

- I1: 任意のページ群とグリフ使用列に対して、新しい `uses`、`used`、`firstUses` のマップのキー集合、要素リストの順序、値は変更前と一致する。
- I2: 色スウォッチ集計 `used'` の要素と順序は変更前の `nub` の結果と一致する。
- I3: フォントごとのユニークグリフ数 $G$ とページ総グリフ数 $N$ に対して、`used` と `used'` の構築が二次時間にならない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| グリフ使用が 0 件の空文書 | 空のマップと空のリスト | I1, I2 |
| 同一グリフが異なるクラスタで複数回現れる場合 | 先頭（逆順走査後は最後尾）優先と `entries` の順序が一致 | I1 |
| 数千種類のユニークグリフを含む日本語文書 | 変更前と全要素一致し線形対数時間で完了 | I1, I3 |

## 受けいれ条件

- A1: `golem-typeset` および `golem-driver` の全既存テストが通過し、`manual` と `complex-vertical` の PDF 出力バイト列が変更前と一致する。
- A2: `golem build --target pdf --timings` において `pdf.embed` の所要時間と総ヒープ割り当て量が変更前より減少する。

## テスト設計

`root ADR 0726 I1: glyph map equivalence` で、ランダムおよび境界の `PageDrawn` 列（空、単一グリフ、複数クラスタ重複、数千グリフ）に対して変更前ロジックと新ロジックの `uses`、`used`、`firstUses` の完全一致を検証する。
`root ADR 0726 I2: swatch nubOrd equivalence` で色スウォッチ列の重複除去の順序一致を検証する。
`root ADR 0726 A1: output byte parity` で代表プロジェクトの PDF 出力バイト一致を確認する。

## トレードオフ

ページ単位で局所 `Map` を構築するとページ数分の小さなマップ結合が増えるが、数千ページ規模でない限り全グリフ分の巨大タプルリスト生成とリスト連結よりも割り当てと GC 負荷が小さくなる。

## 参考文献

- [性能調査（2026-12-16）](../research/2026-12-16-typesetting-performance-profile.md)
- [`Golem.Typeset.Draw`](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs#L895-L968)
- [`Golem.Typeset.TextLayer`](../../modules/golem-typeset/src/Golem/Typeset/TextLayer.hs#L33)
