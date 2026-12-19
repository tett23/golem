# ADR 0745: sofel で CFF2 可変フォントを CFF へ変換して PDF に埋め込む

Status: proposed

## 文脈

[golem-font ADR 0003](../golem-font/adr/0003-reject-cff2-fonts-in-pdf.md) は、PDF が CFF2 の輪郭を埋め込めないため、CFF2 の可変フォントを `G08019` として拒んでいる。
同 ADR が当時試した HarfBuzz 14.6.0 の `HB_SUBSET_FLAGS_DOWNGRADE_CFF2` では、`SourceSerif4Variable-Roman.otf` の「b」のグリフが崩れたため、変換による受け入れは見送られた。

しかし、その後 Golem はシェイピングとフォント処理を `sofel` へ移行し（[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)）、現在は `sofel v1.0.0-rc4` を使用している（[root ADR 0633](0633-update-sofel-to-v1.0.0-rc4.md)）。
[root ADR 0358](0358-font-instance-selection.md) も、変換前後で使うすべてのグリフの描画比較を通した後に CFF2 を受け付ける道を示している。

この ADR は、`sofel` の軸固定および CFF2 から CFF への変換機能を用いて、CFF2 可変フォントを PDF に安全に埋め込む設計と、描画一致の検証ゲートを定める。

## 調査した事項

最新 `main`（`90c4c2ad4`）で次の事実を確認した。

- `scripts/fetch-sofel.sh`（8〜9 行目）は `sofel v1.0.0-rc4`（コミット `fd98015e8fb2399c91abb00666a9c2ee04f02b70`）に固定している。
- `third_party/sofel/aarch64-apple-darwin/include/sofel.h`（4198 行目、4200 行目）は、`SOFEL_SUBSET_FLAGS_DOWNGRADE_CFF2`（`0x4000u`）と `SOFEL_SUBSET_FLAGS_PDF_REQUIRED_TABLES`（`0x80000000u`）をすでに定義している。
- 同ヘッダー（4325 行目、4338 行目、4340 行目）は、`sofel_subset_input_pin_all_axes_to_default`、`sofel_subset_input_pin_axis_to_default`、`sofel_subset_input_pin_axis_location` を宣言している。
- `modules/golem-font/cbits/golem/golem_font.c`（832〜855 行目）の `golem_font_subset` は `pin_axes(f, input)` と `SOFEL_SUBSET_FLAGS_RETAIN_GIDS` を呼ぶが、`SOFEL_SUBSET_FLAGS_DOWNGRADE_CFF2` をまだ渡していない。
- `modules/golem-font/src/Golem/Font.hs`（192 行目）は `fontIsCff2 :: !Bool` を公開し、`modules/golem-typeset/src/Golem/Typeset/FontProvider.hs`（97 行目、307 行目、322 行目、376 行目）は CFF2 を `G08019` で拒み、入力形式の文字列を `"cff2"` と返している。
- `modules/golem-pdf/src/Golem/Pdf/Writer.hs`（380 行目、1813〜1820 行目）は、`CffProgram !ByteString` を受け取り、`Subtype /CIDFontType0C` で書き出す経路をすでに持つ。
- `modules/golem-font/test/fonts/SourceSerif4Variable-Roman.otf` がリポジトリに存在する。
- `sofel v1.0.0-rc4` の `SOFEL_SUBSET_FLAGS_DOWNGRADE_CFF2` で変換した全グリフが描画一致するかは、この ADR 執筆時点では未確認である。

## 実装すること

### 1. サブセット時の軸固定と CFF2 から CFF への変換

`modules/golem-font/cbits/golem/golem_font.c` の `golem_font_subset` において、`f->cff2` が真であるフォントに限り、サブセットフラグへ `SOFEL_SUBSET_FLAGS_DOWNGRADE_CFF2` を追加する。
フラグは `SOFEL_SUBSET_FLAGS_RETAIN_GIDS | SOFEL_SUBSET_FLAGS_DOWNGRADE_CFF2` とし、PDF 必須テーブル要件の扱い（`SOFEL_SUBSET_FLAGS_PDF_REQUIRED_TABLES` の要否）は実装時に整合確認する。

軸の固定は既存の `pin_axes(f, input)` をそのまま使い、既定座標および `instance`/`axes`（[root ADR 0358](0358-font-instance-selection.md)）で指定された同一座標をシェイピング、計測、サブセットで共有する。

### 2. 変換結果の検査と埋め込みプログラムの切替

`golem_font_subset` が返したバイト列をそのまま信用せず、PDF へ渡す前に次の二点を検査する。

- 出力 sfnt が `CFF ` テーブルを持ち、`CFF2` テーブルを持たないこと。
- `fvar`、`gvar`、`HVAR`、`MVAR`、`avar` などの可変テーブルが残っていないこと。

検査を満たしたサブセットバイト列は、`Golem.Pdf.Writer.FontProgram` の `CffProgram` として埋め込み、`CIDFontType0` および `FontFile3 /Subtype /CIDFontType0C` で出力する。
CFF2 入力を `TrueTypeProgram`（`CIDFontType2`、`FontFile2`）として埋め込む経路は絶対に選ばない。

### 3. `G08019` の扱いと入力形式申告

`FontProvider` は、CFF2 フォントを無条件に拒む処理を撤去し、変換と検査に成功したフォントを受理する。
ただし、`sofel_subset` が失敗した場合、または変換後のバイト列が `CFF ` を持たないか `CFF2` を残している場合の防御エラーとして `G08019` を残す。
`G08019` のメッセージは「変換に失敗したため PDF に埋め込めません」という趣旨へ更新する。

`lfFaceFile` が元ファイルの形式を `"cff2"` と報告する振る舞い（[golem-font ADR 0003](../golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)）は維持する。
プリフライトの埋め込みフォント検査（[root ADR 0676](0676-font-integrity-preflight.md)）は、PDF に埋め込まれた後の `CIDFontType0C` バイト列を対象に検証する。

### 4. 有効化の検証ゲート

`FontProvider` の無条件拒否を外す前に、`SourceSerif4Variable-Roman.otf` を含むテストフォントで、次のグリフ一致検証を回帰テストとして通す。

- 既定座標および非既定座標（例: `wght = 650`）の両方について、使用する全グリフの輪郭または高解像度ラスタ画像を、変換前（元の CFF2）と変換後（サブセット CFF）で比較して一致すること。
- 過去に崩れた「b」を明示的に含め、曲線制御点や閉じパスの反転や欠落がないことを確認する。
- 生成した PDF からテキスト抽出（`ToUnicode`）が元文字列と一致すること。

もし `sofel v1.0.0-rc4` の変換で一グリフでも不一致が見つかった場合は、有効化を止め、`tett23/sofel` 側の修正と版更新後に同じゲートを再実行する。

## 実装しないこと

- PDF に `CFF2` のテーブルをそのまま `/OpenType` 等で埋め込むこと（PDFKit 等の互換性がないため）。
- サブセット時に失敗した場合に `TrueTypeProgram` へ黙ってフォールバックすること。
- HTML および EPUB 向けに CFF2 を事前変換すること（ブラウザーと読書環境の扱いは [root ADR 0746](0746-variable-font-instances-in-html-and-epub.md) で検討する）。

## 不変条件

- I1: PDF へ埋め込まれる変換済み CFF2 フォントのサブセットは、`CFF ` テーブルを持ち、`CFF2` および可変テーブル（`fvar`、`gvar`、`HVAR`、`MVAR`、`avar`）を持たない。
- I2: CFF2 フォントから生成した PDF において、シェイピング、幅計測、サブセット変換に渡す軸座標は各軸で一致する（[root ADR 0358](0358-font-instance-selection.md) 連携）。
- I3: 変換および検査に成功した CFF2 フォントは `CffProgram`（`CIDFontType0`、`CIDFontType0C`）として埋め込まれ、`TrueTypeProgram` にならない。
- I4: 変換前（CFF2）と変換後（CFF）で、使用する全グリフの描画結果が許容誤差内で一致し、欠落や形状崩壊がない。
- I5: 変換が失敗したか出力テーブル検査に落ちた CFF2 フォントは `G08019` のエラーとなり、壊れた PDF を書き出さない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `SourceSerif4Variable-Roman.otf`（既定座標、`"b"` を含む ASCII と句読点） | `CFF ` のみで埋め込まれ、全グリフの描画と抽出文字列が一致する | I1, I2, I3, I4 |
| `SourceSerif4Variable-Roman.otf`（`axes = { wght = 650 }`） | 軸座標が固定された CFF として埋め込まれ、描画が元の CFF2 の同座標と一致する | I1, I2, I3, I4 |
| `axes` の値が範囲外の CFF2 フォント | `G08112` を報告し、PDF を書かない | I2 |
| `sofel_subset` が失敗するか壊れた出力を返す擬似入力 | `G08019` を報告し、PDF を書かない | I5 |
| CFF 静的フォント、TrueType 可変フォント | 従来の埋め込み経路とバイト列が変わらない | I3 |

## 受けいれ条件

- A1: `SourceSerif4Variable-Roman.otf` の既定座標と非既定座標で、`golem build --target pdf` が `G08019` なしで完了し、`CIDFontType0C` として埋め込まれた PDF を出力する。
- A2: native および wasm32 の両ターゲットで、同じ CFF2 入力から同一のサブセット変換結果を得る（[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) I1）。
- A3: 生成した PDF を `golem preflight` と `pdftotext`（または同等検査）にかけ、フォント整合エラーなしとテキスト抽出一致を確認する。

## テスト設計

テスト名は `root ADR 0745` と各番号で始める。

- `golem-font`: `root ADR 0745 I1, I4` として、`SourceSerif4Variable-Roman.otf` の全 ASCII グリフ（特に `"b"`）と追加記号を既定座標と非既定座標でサブセット化し、出力テーブル構成と `sofel` 描画結果の画素比較（変換前 CFF2 対変換後 CFF）を検査する。
- `golem-driver`: `root ADR 0745 I2, I3, I5, A1, A3` として、PDF 埋め込みの `/Subtype /CIDFontType0C`、テキスト抽出一致、範囲外軸の `G08112`、変換失敗時の `G08019` を検査する。
- `root ADR 0745 A2`: wasm32 テストスイートまたは決定性比較で native との一致を確かめる。
- 既存の [golem-font ADR 0003](../golem-font/adr/0003-reject-cff2-fonts-in-pdf.md) の `G08019` を無条件に期待するテストは、この ADR の採択および実装時に新しい仕様に合わせて更新し、失敗系（`I5`）のテストを残す。

## トレードオフ

CFF2 から CFF への変換を有効にすると、静的版や TrueType 版を持たないフォントも PDF に直接使える。
その代わり、変換ロジックの不具合が特定グリフの静かな崩壊につながるリスクを伴うため、テーブル検査と全使用グリフ描画比較の回帰テストを維持する必要がある。

`G08019` のコード番号を残して意味を「変換失敗時」に狭めるため、既存の diagnostic のコード体系を壊さずに安全弁を保てる。

## 参考文献

- [golem-font ADR 0003](../golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)
- [golem-font ADR 0001](../golem-font/adr/0001-shaping-and-metrics.md)
- [root ADR 0358](0358-font-instance-selection.md)
- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- [root ADR 0633](0633-update-sofel-to-v1.0.0-rc4.md)
- [root ADR 0676](0676-font-integrity-preflight.md)
- `third_party/sofel/aarch64-apple-darwin/include/sofel.h`（4198〜4340 行目）
- `modules/golem-font/cbits/golem/golem_font.c`（832〜855 行目）
- `modules/golem-pdf/src/Golem/Pdf/Writer.hs`（380 行目、1813〜1820 行目）
