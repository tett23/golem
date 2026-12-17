# [root ADR 0588](../adr/0588-outline-inline-text-in-pdf.md)（文字のアウトライン描画とテキスト層）のローカル実測監査記録 (2026-12-17)

この記録は、`origin/main`（`427c3e833`）からビルドした `golem` 実行ファイルを用い、macOS の PDFKit によるテキスト抽出および同解像度レンダリング画像の比較によって、[root ADR 0588](../adr/0588-outline-inline-text-in-pdf.md) の A1・A2 を確かめた結果である。
この記録で用いた一時ファイルは `/private/tmp/claude/adr0588-check/` に置き、リポジトリには含めない。

## 環境と方法

検証には `origin/main`（`427c3e833`）相当の `golem` 実行ファイルを使用し、`NotoSerifJP-Regular.otf` と `SourceSerif4-Regular.otf`（`samples/math/fonts/`）で A5（16 字 × 20 行、10 pt、行送り 16 pt）の横組み・縦組み PDF を組んだ。
テキスト抽出には macOS PDFKit（Swift 6.4.4、`PDFDocument` の `PDFPage.string` および `PDFPage.selection(for: bounds)?.string`）を使用した。
画像比較には `PDFPage.draw(with: .mediaBox, to: ctx)` を倍率 2.0（839 × 1190 px）で PNG 化し、指定なし（`*-plain`）と指定あり（`*-outline`）のピクセル差分を計測した。

## 1. 縦組み・横組みでの字の位置・行分割・描画画像比較（A1）

次の 4 種類の原稿を組んだ。

- `h-plain` / `h-outline`: 横組みで `和文と欧文Officeを続けます。`、`左右[kern +0.5zw]試験`、`和文 欧文`、および複数行にまたがる `これは長い日本語とEnglishを含む行をまたぐアウトラインのテストです。`
- `v-plain` / `v-outline`: 縦組みで `和文と欧文Officeを続けます。`、`左右[kern +0.5zw]試験`、`和文 欧文`

| 比較組 | 画像サイズ | 差分ピクセル数（割合） | 最大チャネル差 | 平均差 | 行分割 |
| --- | --- | --- | --- | --- | --- |
| `h-plain` vs `h-outline` | 839 × 1190 px | 8,363（0.8376%） | 218 | 0.5105 | 一致（全 6 行） |
| `v-plain` vs `v-outline` | 839 × 1190 px | 3,952（0.3958%） | 239 | 0.2372 | 一致（全 3 行） |

差分はフォント描画とパス描画のラスタライズ時の輪郭アンチエイリアスの違いによるものであり、字の配置と行分割は横組み・縦組みともに一致している。
また、`modules/golem-driver/test/PdfSpec.hs` のテストが PDF 内容ストリームでのパス描画と非文字フォントリソース化を検証している。

## 2. macOS PDFKit によるテキスト抽出（A2）

`PDFPage.string` と `PDFPage.selection(for: bounds)?.string` の結果を以下に示す。両者はすべての試料で一致した。

| 試料 | PDFKit 抽出文字列 | 所見 |
| --- | --- | --- |
| `h-plain`（対照） | `和文と欧文 Office を続けます。\n左右 試験\n和文 欧文\nこれは長い日本語と English を含む\n行をまたぐアウトラインのテストで\nす。` | 通常描画では和欧文境界と手動カーニング位置に空白が入る |
| `h-outline` | `和文と欧文Officeを続けます。\n左右試験\n和文 欧文\nこれは長い日本語とEnglishを含む\n行をまたぐアウトラインのテストで\nす。` | 和欧文境界・手動カーニングの空白なし、原稿の空白は保持、行またぎの重複・欠落なし |
| `v-plain`（対照） | `和文と欧文 Office を続けます。\n左右 試験\n和文 欧文` | 通常描画では和欧文境界と手動カーニング位置に空白が入る |
| `v-outline` | `和文と欧文Officeを続けます。\n左右試験\n和文 欧文` | 和欧文境界・手動カーニングの空白なし、原稿の空白は保持 |

Poppler（`pdftotext`）による抽出確認は、`modules/golem-driver/test/PopplerSpec.hs` に自動テストを追加し、CI の Linux 環境で継続して検証する。
