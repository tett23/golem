# Markdown + Mermaid マイグレーション見本

`manuscript.md` を `golem import markdown` で `chapters/01.gm` へ変換し、Golem で組版する見本である。変換済みの `chapters/01.gm` を同梱しているため、フォントを準備すればそのまま組版できる。

## 元のファイルは消えない

`golem import markdown` は入力ファイルを読み取るだけで、削除も変更も行わない。`migrate.sh` は変換前後の `manuscript.md` を比較し、バイト列が一致することを確かめる。

## 構成

| ファイル | 役割 |
|---|---|
| `manuscript.md` | 見出し、箇条書き、太字と斜体、数式、Mermaid を含む元の Markdown 原稿 |
| `figure-alts.json` | `--figure-alt` に渡す図の代替文配列 |
| `chapters/01.gm` | `golem import markdown --dialect zenn` で生成した Golem 原稿 |
| `manifest.toml` | `[syntax] math = true` を有効にしたプロジェクト定義 |
| `style.toml` | 本文と数式のフォント、版面を定めるスタイル定義 |
| `prepare.sh` | 組版に必要なフォントを `fonts/` に揃えるスクリプト |
| `migrate.sh` | `manuscript.md` を保持したまま変換または一致検証を行うスクリプト |

## 手順

1. リポジトリのルートから `sh examples/prepare.sh examples/migration-markdown-mermaid`（またはこのディレクトリで `sh prepare.sh`）を実行してフォントを揃える。
2. 変換を試す場合は `sh migrate.sh` を実行する。`chapters/01.gm` が既にある場合は一時ファイルへ変換して一致を確かめ、`--force` を渡すと上書き再生成する。数式ブロックを変換するため `--dialect zenn` を使う。
3. `golem build --target pdf` を実行して PDF を生成する。Aleph ではこのディレクトリを選ぶと開ける。
