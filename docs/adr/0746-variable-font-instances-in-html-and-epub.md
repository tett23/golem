# ADR 0746: HTML と EPUB の `fonts = "embed"` における可変フォント座標の扱いを決める

Status: accepted

## 文脈

[root ADR 0358](0358-font-instance-selection.md) は、フォントの役割に `instance` と `axes` を指定し、PDF ではその座標でシェイピング、計測、およびサブセットを固定すると定めた。
`docs/roadmap.md`（75 行目）と `docs/specifications.md`（6801〜6803 行目）は、HTML と EPUB が役割の `instance` と `axes` を使わず、`fonts = "embed"` では元のフォントファイルをそのまま同梱すると記している。

しかし、その後 [root ADR 0582](0582-inline-glyph-and-font-controls.md) と [root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md) が導入され、HTML と EPUB にはすでに `font-variation-settings` を出力する経路が実装されている。
そのため、役割レベルの `instance`/`axes` を含む全体の方式を「CSS `font-variation-settings`」にするか「`sofel` による静的フォント生成」にするかを明示的に決定し、仕様書と実装の食い違いを解消する必要がある。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を確認した。

- `modules/golem-driver/src/Golem/Driver.hs`（1812〜1847 行目）は、`hasWebAxisDefaults` を定義し、`hcApplyFontDefaults = embed && hasWebAxisDefaults style` として `HtmlConfig` へ渡している。
  ここで `sideHasAxisDefaults` は、`fontSideInstance` の名前付きインスタンスまたは軸指定の有無を見る。
- `modules/golem-html/src/Golem/Html.hs`（1896〜1924 行目）は、`hcInlineFontAxes` で解決した座標を `font-variation-settings: ...` としてインラインの `span` の `style` 属性へ出力する。
- `docs/specifications.md`（4141〜4147 行目）は、`fonts = "embed"` では役割の既定座標、名前付きインスタンス、原稿の軸指定を順に反映し、HTML と EPUB の `font-variation-settings` に書くと記している。
- 一方、`docs/specifications.md`（6801〜6803 行目）は「HTML と EPUB は、`instance` と `axes` を使わない」と記しており、同一文書内で記述が食い違っている。
- `modules/golem-html/src/Golem/Html.hs`（593〜596 行目）は、`hcEmbedFonts` が真のとき、元のフォントファイルをそのまま出力パッケージへ同梱する。
- [root ADR 0361](0361-epub-byte-determinism.md) および [root ADR 0421](0421-epub-determinism-per-version-and-fonts-outside-the-project.md) は、同一入力からの EPUB のバイト列決定性を要求している。

## 比較した方式

`fonts = "embed"` で可変フォントの座標を HTML と EPUB に届ける三案を比較した。

| 観点 | 案 A: 元フォント同梱と CSS `font-variation-settings` | 案 B: `sofel` で静的インスタンス化して同梱 | 案 C: 役割は静的化、インラインのみ CSS |
| --- | --- | --- | --- |
| 既存実装（[root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md)）との整合 | 高い（同じ座標解決と CSS 出力を統一利用できる） | 低い（インライン指定の組み合わせごとに別ファイルが必要になる） | 中程度（二つの仕組みが併存し、合成規則が複雑になる） |
| ファイル容量（特に EPUB） | 小さい（可変フォント 1 ファイルのみ同梱） | 大きい（座標の組ごとにフォントファイルが複製される） | 中〜大（役割数と座標組数に応じて増える） |
| インライン `[font-axes]` との合成 | 自然に上書きと復帰ができる（[root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md) I2） | 静的化済みフォント上では軸が存在せず上書きできない | 静的化で失われた軸はインラインで変更できない |
| 古い読書環境での表示 | `font-variation-settings` 非対応環境では既定座標で描かれる | 静的フォントとして期待どおりの太さと幅で描かれる | 役割の既定は固定表示されるが、インライン変更は有効にならない |
| CFF2 フォントの扱い | そのまま同梱できる（[golem-font ADR 0003](../golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)） | 変換品質検証（[root ADR 0745](0745-embed-cff2-variable-fonts-via-sofel.md)）への依存が生じる | 役割に CFF2 を置くと変換への依存が生じる |
| 決定性（[root ADR 0361](0361-epub-byte-determinism.md)） | CSS の軸タグ昇順と有理数表記で決定的 | サブセット出力のバイト安定性に依存 | 両方の管理が必要 |

## 実装すること

### 1. 案 A（CSS `font-variation-settings`）への統一

`fonts = "embed"` の HTML と EPUB では、**元の可変フォントファイルを 1 回だけ同梱し、解決した軸座標を CSS の `font-variation-settings` で指定する方式（案 A）** を採る。
役割レベルの `instance` および `axes` は、インラインの `span` に重複出力するだけでなく、役割に対応する CSS 規則へも一貫して出力する。
インラインの `[font-axes]` は、[root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md) の規則どおり外側の値を上書きし、範囲終了で元の役割値へ戻す。

### 2. 座標解決と検証の統一

`fonts = "embed"` では、対象となる役割のフォントファイルに対して PDF と同じく `fvar` テーブルで名前付きインスタンスおよび軸範囲を解決する。
解決できない名前、軸、範囲外の値は、HTML および EPUB 単独ビルドでも PDF と同じく `G08110`、`G08111`、`G08112` として報告し、対象の HTML および EPUB の出力を止める。
`fonts = "generic"` の振る舞いは [root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md) のまま維持し、変更しない。

### 3. CSS 出力の決定性

`font-variation-settings` の軸の並びは、軸タグの辞書順（`sortOn fst coords`）とする。
数値は `showRationalDigits 16` により浮動小数の桁ゆらぎを含まない固定形式（末尾の不要な 0 を含めない十進表記）で書く。
これにより、HTML および EPUB のバイト列の決定性（[root ADR 0361](0361-epub-byte-determinism.md)）を保つ。

### 4. 文書と仕様の整合

採択後、`docs/specifications.md`（6801〜6803 行目）の「HTML と EPUB は、`instance` と `axes` を使わない」という古い記述を改め、4141〜4147 行目の記述およびこの ADR に統一する。
また、`docs/roadmap.md`（75 行目）の項目を更新する。

## 実装しないこと

- 役割ごとの静的フォントファイルの事前生成と複数同梱（案 B および案 C）。
- `font-variation-settings` 非対応の古い電子書籍リーダーに対する自動フォールバック画像の生成。
- `fonts = "generic"` における名前付きインスタンス解決（[root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md) の範囲外）。

## 不変条件

- I1: `fonts = "embed"` の HTML と EPUB は、同じ可変フォントファイルを複数座標で使っても 1 ファイルだけ同梱する。
- I2: 役割の `instance`/`axes` で解決した座標は、PDF に渡す座標と各軸で一致し、CSS の `font-variation-settings` に軸タグ辞書順で出力される。
- I3: インラインの `[font-axes]` の内側では同名軸が上書きされ、範囲の終了で役割の既定座標に戻る。
- I4: `fonts = "embed"` で未知の `instance`、未知の軸、範囲外の値を指定すると、PDF と同じく `G08110`、`G08111`、`G08112` が出力される。
- I5: 同一入力から HTML と EPUB を繰り返しビルドすると、`font-variation-settings` の文字列を含め同一のバイト列になる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[fonts.body]` に `instance = "Bold"` と `axes = { wght = 650 }` | 同梱フォントは 1 ファイルで、CSS に解決座標がタグ順で出力される | I1, I2, I5 |
| 役割 `wght = 400` の中に `[font-axes axes="wght=700": …]` | 内側のみ `"wght" 700` になり、外側で `400` に戻る | I2, I3 |
| 二つの役割が同一可変フォントを別座標で参照する | パッケージ内のフォントファイルは 1 つで、役割ごとの CSS が異なる座標を持つ | I1, I2 |
| `fonts = "embed"` に存在しない `instance` を指定 | HTML/EPUB ビルドでも `G08110` を出し、該当出力を止める | I4 |
| `fonts = "generic"` に `axes = "wght=650"` を指定 | フォントファイルの有無によらず CSS に `"wght" 650` のみ出力する（[root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md) 維持） | I5 |

## 受けいれ条件

- A1: 同じプロジェクトの `golem build --target html` と `golem build --target epub` で、`font-variation-settings` の内容と同梱フォント数が一致する。
- A2: `docs/specifications.md` の 4141〜4147 行目と 6801〜6803 行目の食い違いが解消されている。
- A3: `fonts = "embed"` の HTML と EPUB で、[root ADR 0361](0361-epub-byte-determinism.md) のバイト列決定性チェックが通る。

## テスト設計

テスト名は `root ADR 0746` と各番号で始める。

- `golem-html` および `golem-epub`: `root ADR 0746 I1, I2, I3, A1` として、役割の `instance`/`axes` とインライン `[font-axes]` を組み合わせた入力で、CSS 出力の軸順序と値、インライン復帰、同梱ファイル数 1 を検査する。
- `golem-driver`: `root ADR 0746 I4` として、HTML/EPUB 単独ビルドで未知 `instance`、未知軸、範囲外値が `G08110`、`G08111`、`G08112` になることを検査する。
- `root ADR 0746 I5, A3`: 既存決定性テストに可変フォント座標付き HTML/EPUB 出力を含めて一致を確かめる。
- `root ADR 0746 A2`: `docs/specifications.md` の修正後、`close-reading` で矛盾解消を確かめる。

## トレードオフ

`font-variation-settings` を解釈しない古い EPUB リーダーでは、指定座標ではなくフォントの既定座標で表示される。
その代わり、EPUB 容量の肥大化を防ぎ、インライン `[font-axes]` の自然な重ね書きと `root ADR 0599` の既存アーキテクチャをそのまま保てる。

なお、静的インスタンスの同梱を強く求める配信先が将来現れた場合は、別 ADR でオプトイン設定（例: 出力プロファイル単位の静的化）として切り出せる。

## 参考文献

- [root ADR 0358](0358-font-instance-selection.md)
- [root ADR 0361](0361-epub-byte-determinism.md)
- [root ADR 0421](0421-epub-determinism-per-version-and-fonts-outside-the-project.md)
- [root ADR 0582](0582-inline-glyph-and-font-controls.md)
- [root ADR 0599](0599-resolve-inline-font-axes-for-web-font-modes.md)
- [root ADR 0745](0745-embed-cff2-variable-fonts-via-sofel.md)
- [golem-font ADR 0003](../golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)
- `modules/golem-driver/src/Golem/Driver.hs`（1812〜1847 行目）
- `modules/golem-html/src/Golem/Html.hs`（593〜596 行目、1896〜1924 行目）
- [docs/specifications.md](../specifications.md)（4141〜4147 行目、6801〜6803 行目）
- [docs/roadmap.md](../roadmap.md)（75 行目）
