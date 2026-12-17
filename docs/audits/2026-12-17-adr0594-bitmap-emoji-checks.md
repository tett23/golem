# [root ADR 0594](../adr/0594-draw-bitmap-emoji-in-pdf.md)（カラー絵文字のビットマップ描画）のローカル実測監査記録 (2026-12-17)

この記録は、`origin/main`（`427c3e833`）からビルドした `golem` 実行ファイルを用い、macOS の PDFKit によるテキスト抽出およびレンダリング画像の確認によって、[root ADR 0594](../adr/0594-draw-bitmap-emoji-in-pdf.md) の A1・A2 を確かめた結果である。
この記録で用いた一時ファイルは `/private/tmp/claude/adr0594-check/` に置き、リポジトリには含めない。

## 環境と方法

検証には `origin/main`（`427c3e833`）相当の `golem` 実行ファイルを使用し、`NotoSerifJP-Regular.otf`、`SourceSerif4-Regular.otf`（`samples/math/fonts/`）、および `modules/golem-driver/test/fixtures/colour-fonts/` の `NotoColorEmoji-subset.ttf`（CBDT）と `sbix-strikes.ttf`（sbix）で A5（20 字 × 20 行、12 pt、行送り 18 pt）の PDF と閲覧用 PDF を組んだ。
テキスト抽出と画像レンダリング（倍率 2.0、839 × 1190 px）には macOS PDFKit（Swift 6.4.4）を使用した。

## 1. Noto Color Emoji のカラー描画とコピー（A1）

`海😀👩🏽‍💻👨‍👩‍👧‍👦🇯🇵1️⃣海` を `golem build --target pdf --target pdf-screen` で組んだ（`cbdt-h`）。

| 確認項目 | `pdf` | `pdf-screen` |
| --- | --- | --- |
| `G08100` 診断 | 0 件 | 0 件 |
| PDFKit 抽出文字列 | `海😀👩🏽‍💻👨‍👩‍👧‍👦🇯🇵1️⃣海` | `海😀👩🏽‍💻👨‍👩‍👧‍👦🇯🇵1️⃣海` |
| カラーピクセル数（839 × 1190 px） | 1,048 px | 1,048 px |

単体、肌色修飾子付き、ZWJ の並び、旗の絵文字、キーキャップの 5 種の絵文字すべてがカラーで描画され、元の Unicode 列がそのまま抽出された。

## 2. sbix fixture の横組み・縦組み配置と透明部分（A2）

`sbix-strikes.ttf` を `U+1F3FB..U+1F3FF` に割り当て、横組み（`sbix-h`）、縦組み（`sbix-v`）、および背景色付き横組み（`sbix-bg`、`cmyk = [20, 0, 0, 0]`）で `海🏻海🏼海🏿海` を組んだ。

| 試料 | カラーピクセル数 | 所見 |
| --- | --- | --- |
| `sbix-h` | 587 px | 横組みの行内にカラーで配置 |
| `sbix-v` | 660 px | 縦組みで正立し、1 em の箱内に配置 |
| `sbix-bg` | — | PNG グリフ（`🏻`・`🏿`）の透明部分が水色背景を透過していることを確認 |

## 3. 残件（A3 後半）

[root ADR 0594](../adr/0594-draw-bitmap-emoji-in-pdf.md) の A3 のうち PDF/X-4 プリフライト（および `root ADR 0644` の平坦化を含む Acrobat DC プリフライト）は、`modules/golem-driver/test/PdfSpec.hs` および [2026-12-17 の Acrobat・InDesign 監査記録](2026-12-17-acrobat-indesign-checks.md) で確認済みである。
A3 後半「同じ入力の PDF を macOS と Linux で比べる」は macOS ローカル単体では Linux 側の PDF と直接比較できないため未実施であり、[root ADR 0594](../adr/0594-draw-bitmap-emoji-in-pdf.md) は `superseded-pending` を維持する。
