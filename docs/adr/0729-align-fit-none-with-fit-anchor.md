# ADR 0729: fit = "none" でも fit-anchor の基準点に揃える

Status: proposed

## 文脈

[root ADR 0527](0527-images-as-the-content-of-frames.md) は画像をフレームの中身にできるようにし、その挙動を InDesign に合わせると決めた。
同 ADR は、InDesign で合わせ方を使わずに置いたとき（`fit = "none"`）に、`fit-anchor` によらず左上を揃えると定めた（0527 の A1 で未確認事項として記録）。

しかし、InDesign 2027（`22.0.1.10`）での実測（[Acrobat DC と InDesign 2027 を使う受けいれ条件の監査記録 (2026-12-17)](../audits/2026-12-17-acrobat-indesign-checks.md)）により、`fittingOnEmptyFrame = NONE` でも `fittingAlignment` に従って揃うことが分かった。
そのため、`fit = "none"` でも `fit-anchor` に従って画像を揃えるように 0527 の仕様を改める。

## 調査した事項

- [Acrobat DC と InDesign 2027 を使う受けいれ条件の監査記録 (2026-12-17)](../audits/2026-12-17-acrobat-indesign-checks.md) および InDesign 2027（`22.0.1.10`）での追加検証により、200×200 pt の矩形 `[50, 50, 250, 250]` に 300×150 px（72 ppi）の PNG を `fittingOnEmptyFrame = NONE`（`1852796517`）で配置したとき、`geometricBounds` が `fittingAlignment` に応じて次のとおりになることを確かめた。
  - `TOP_LEFT_ANCHOR`: `[50, 50, 200, 350]`（左上揃え）
  - `TOP_CENTER_ANCHOR`: `[50, 0, 200, 300]`（上中央揃え）
  - `CENTER_ANCHOR`（既定）: `[75, 0, 225, 300]`（中央揃え）
  - `BOTTOM_RIGHT_ANCHOR`: `[100, -50, 250, 250]`（右下揃え）
- Golem の現在の実装（`modules/golem-typeset/src/Golem/Typeset/Flow/Geometry.hs` の `fitImageRect`、396〜399 行目）では、`FitNone -> (0, 0)` と固定されており、`fit-anchor` を無視している。
- `samples/` 配下で `fit` を指定しているフレーム（`samples/resumes/style.toml` と `samples/golem-suite-slides/style.toml`）はすべて `fit = "fill-proportionally"` を指定しており、既定の `"none"` に依存する既存サンプルはない。

## 実装すること

### 合わせ方の規則

- `fit = "none"` のとき、画像は 100% の大きさで、`fit-anchor` で選んだ基準点（既定は `"center"`）をフレームの外接矩形の同じ基準点に合わせて置く。
- `fitImageRect`（`Geometry.hs` 396〜399 行目）から `FitNone -> (0, 0)` の分岐を取り除き、`fitAnchorFractions anchor` を使う。
  `FitCenter` は引き続き `fit-anchor` によらず `(1 / 2, 1 / 2)` とする。

### 文書とステータス

- [仕様書](../specifications.md) の「フレーム」（10327 行目）にある「ただし、`"none"` は `fit-anchor` によらず左上を、`"center"` は中心をそろえる。」を「ただし、`"center"` は `fit-anchor` によらず中心をそろえる。」に改める。
- [使い手のマニュアル第 5 章](../../manual/chapters/05-style.gm)（1405 行目）で、`fit-anchor` の対象に `"none"` も含まれることが分かるように記述を改める。
- この ADR が採択されたら、[root ADR 0527](0527-images-as-the-content-of-frames.md) のステータスに、既存の要素を残したまま次の要素を足す。

```text
{"part":"合わせ方","by":["docs/adr/0729-align-fit-none-with-fit-anchor.md"],"kind":"replace"}
```

## 実装しないこと

- `fit = "center"` の挙動の変更（InDesign 2027 でも `CENTER_CONTENT` は `fittingAlignment` によらず中央揃えであるため、現状どおり `fit-anchor` によらず中心を揃える）。
- `fit-anchor` の既定値（`"center"`）の変更。

## 不変条件

- I1: `"none"` では、画像は 100% の大きさで、`fit-anchor` で選んだ基準点（既定は `"center"`）がフレームの外接矩形の同じ基準点と 1sp 以内で一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `"none"` と既定の `fit-anchor`（`"center"`） | 画像の中心と外接矩形の中心が一致する | I1 |
| `"none"` と `fit-anchor = "top-left"` | 画像の左上と外接矩形の左上が一致する | I1 |
| `"none"` と `fit-anchor = "bottom-right"` | 画像の右下と外接矩形の右下が一致する | I1 |
| フレームと同じ大きさの画像、`"none"` | 外接矩形とちょうど重なる | I1 |

## 受けいれ条件

- A1: InDesign 2027 の実測（`TOP_LEFT`、`TOP_CENTER`、`CENTER`、`BOTTOM_RIGHT`）と同じ基準点に Golem の `"none"` が揃うことを、`fitImageRect` の単体テストで確認する。
- A2: [仕様書](../specifications.md) と [使い手のマニュアル第 5 章](../../manual/chapters/05-style.gm) が新しい仕様と一致している。

## テスト設計

`modules/golem-driver/test/FrameImagesSpec.hs` の `root ADR 0527 I1` テスト（105〜107 行目および 127〜128 行目）を、`root ADR 0729 I1` に付け直し、各 `FitAnchor` に対して `fitAnchorFractions` で決まる基準点が外接矩形と 1sp 以内で一致することを検証する。
同じファイルに `root ADR 0729 A1` として、`fit-anchor` が `"top-left"`、`"center"`（既定）、`"bottom-right"` のときの配置座標を比較するテストを追加する。

## トレードオフ

InDesign の実際の挙動と一致するため、InDesign の利用者が期待するとおり `fit-anchor`（既定は `"center"`）で `"none"` の配置位置を制御できる。
一方で、従来の `"none"` の左上揃えを期待して `fit-anchor` を省略していた場合は中央揃えに変わるため、左上揃えにするには `fit-anchor = "top-left"` の明示が必要になる。

## 参考文献

- [root ADR 0527](0527-images-as-the-content-of-frames.md)
- [Acrobat DC と InDesign 2027 を使う受けいれ条件の監査記録 (2026-12-17)](../audits/2026-12-17-acrobat-indesign-checks.md)
