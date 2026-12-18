# LaTeX + TikZ マイグレーション見本

`manuscript.tex` を `golem import latex` で `chapters/01.gm` へ変換し、Golem で組版する見本である。変換済みの `chapters/01.gm` を同梱しているため、フォントを準備すればそのまま組版できる。

## 元のファイルは消えない

`golem import latex` は入力ファイルを読み取るだけで、削除も変更も行わない。`migrate.sh` は変換前後の `manuscript.tex` を比較し、バイト列が一致することを確かめる。

## 構成

| ファイル | 役割 |
|---|---|
| `manuscript.tex` | `\documentclass`、見出し、数式、`tikzpicture` を含む元の LaTeX 原稿 |
| `figure-alts.json` | `--figure-alt` に渡す図の代替文配列 |
| `chapters/01.gm` | `golem import latex` で生成した Golem 原稿 |
| `manifest.toml` | `[syntax] math = true` を有効にしたプロジェクト定義 |
| `style.toml` | 本文と数式のフォント、版面を定めるスタイル定義 |
| `prepare.sh` | 組版に必要なフォントを `fonts/` に揃えるスクリプト |
| `migrate.sh` | `manuscript.tex` を保持したまま変換または一致検証を行うスクリプト |

## 手順

1. リポジトリのルートから `sh examples/prepare.sh examples/migration-latex-tikz`（またはこのディレクトリで `sh prepare.sh`）を実行してフォントを揃える。
2. 変換を試す場合は `sh migrate.sh` を実行する。`chapters/01.gm` が既にある場合は一時ファイルへ変換して一致を確かめ、`--force` を渡すと上書き再生成する。
3. `golem build --target pdf` を実行して PDF を生成する。Aleph ではこのディレクトリを選ぶと開ける。
