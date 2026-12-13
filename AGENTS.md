# AGENTS.md

Golem の変更の進め方と約束ごとは [CONTRIBUTING.md](./CONTRIBUTING.md) にある。

## README

- README.md には、概要と文書への案内、導入、最初の使い方、開発の手順だけを書く。
- コマンド、オプション、記法、設定、diagnostics、出力の振る舞いのような、仕様書（docs/specifications.md、docs/markup.md、docs/diagnostics.md、docs/<モジュール>/specifications.md）が書く内容は README に書かず、仕様書へリンクする。
- 仕様を変える ADR を実装するときは、仕様書を更新し、README は直さない（[root ADR 0704](docs/adr/0704-keep-the-specification-out-of-the-readme.md)）。
