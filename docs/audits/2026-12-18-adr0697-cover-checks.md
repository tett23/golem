# 本体表紙とブックカバーの検証記録 (2026-12-18)

この記録は、`origin/main`（`42dd4f5dd`）の Golem と `origin/main`（`24e99b3`、`shem 0.1.0-rc13`）の shem を用いて、[root ADR 0697](../adr/0697-build-book-covers-and-dust-jackets.md) の受けいれ条件 A2 と A3 を確かめた結果である。
この記録で用いた一時ファイルは `/private/tmp/adr0697-check/` に置き、リポジトリには含めない。

## 環境と方法

Golem は `.worktrees/impl-suite-head-checks` からビルドした `golem` 実行ファイルを用いた。
shem は `/Users/tett23/repositories/src/github.com/tett23/shem` の `origin/main`（`24e99b3`、`v0.1.0-rc13`）を `/private/tmp/shem-head` に切り出してビルドした。
shem 側の `cargo test --test cli_and_pdf cover_preview` は 5 件すべて合格した（`adr0112_a3_golem_finishing_fixture` を含む）。

## A2: 物理寸法、矩形の関係、パネル境界の絵柄

270 mm × 165 mm の用紙に対して、右綴じカバー（`front-flap` 20 mm、`front` 100 mm、`spine` 5 mm、`back` 100 mm、`back-flap` 30 mm、仕上がり左上 `(7 mm, 9 mm)`、塗り足し 3 mm）の各パネル境界の両側に異なる CMYK 色を置いた 1 ページ PDF（`artwork.pdf`）を作成し、`golem cover` で `pp-gloss` と `pp-matte` を出力した。
`shem cover-preview --finishing finishing.json --dpi 72` で `--box trim` と `--box bleed` を PNG 化し、寸法と境界両側の RGB 画素値を確かめた。

| 項目 | 実測結果 |
| --- | --- |
| `--box trim` の PNG 寸法 | `723 × 426` px（255 mm × 150 mm、72 dpi） |
| `--box bleed` の PNG 寸法 | `740 × 443` px（261 mm × 156 mm、72 dpi） |
| 境界 `front-flap \| front`（20 mm） | 左 `(0, 255, 255)` / 右 `(255, 0, 255)` |
| 境界 `front \| spine`（120 mm） | 左 `(255, 0, 255)` / 右 `(255, 255, 0)` |
| 境界 `spine \| back`（125 mm） | 左 `(255, 255, 0)` / 右 `(0, 0, 0)` |
| 境界 `back \| back-flap`（225 mm） | 左 `(0, 0, 0)` / 右 `(127, 127, 127)` |

また、`CoverSpec.hs` に `qpdf --check` と `qpdf --json` による `MediaBox` / `BleedBox` / `TrimBox` の座標・包含関係の検査テストと、パネル境界絵柄の PDF 生成・寸法検査テストを追加した。

## A3: shem での仕上げ範囲と塗り足しの比較、PP 切り替え時の製版データ一致

同じ入力で `finish` を `pp-gloss` と `pp-matte` に切り替えて `golem cover` を実行した。

| 確認項目 | 実測結果 |
| --- | --- |
| `pp-gloss` の `jacket.pdf` SHA-256 | `a3367d88090578b05521ff417c15297a91a57cc1b7dc9f8e5cff792111c516c1` |
| `pp-matte` の `jacket.pdf` SHA-256 | `a3367d88090578b05521ff417c15297a91a57cc1b7dc9f8e5cff792111c516c1`（完全一致） |
| `cover-preview --box bleed` と `shem render --box bleed` | PNG バイト列が完全一致 |
| `--pp` 指定時の背中央画素（RGB） | 無加工 `(255, 255, 0)`、グロス PP `(255, 255, 72)`、マット PP `(255, 255, 45)` |

A1・A2・A3 をすべて満たすため、[root ADR 0697](../adr/0697-build-book-covers-and-dust-jackets.md) を `accepted` に更新する。
