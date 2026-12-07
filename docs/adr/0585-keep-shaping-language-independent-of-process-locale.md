# ADR 0585: シェイピングの言語をプロセスのロケールから補わない

Status: accepted-pending

## 文脈

Golem の組版結果は、プロセスのロケールによらず同じバイト列になる（[root ADR 0002](0002-determinism.md)、[root ADR 0029](0029-environment-variation-determinism-test.md)）。
一方で、sofel への移行は、シェイピングの言語を従来と同じ規則で渡すと定めた（[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)）。
`Golem.Font` の `ShapeRequest` は、言語を指定しないときに空文字を持つ。
sofel に渡す C ラッパーは、空の言語をプロセスの `LC_CTYPE` で補っていた。
組版は空の言語を渡すので、同じ原稿とフォントでも使うグリフが変わる。

## 調査した事項

- Linux x86-64 で、`scripts/env-determinism/check.sh --only locale-eucjp --input <入力名>` を実行した。『春と修羅』と『牛山ホテル』の PDF は、基準の `C.UTF-8` から `ja_JP.eucJP` に切り替えると変わった。『平将門』では一致した。CPU 数、`SOURCE_DATE_EPOCH`、プロジェクトの配置パスを個別に変えた比較は 3 本とも一致した。複数の条件を同時に変えた試験を 2 回実行しても、同じ 2 本に差分が出た。 [実機試験](https://github.com/tett23/golem/actions/runs/47561687300)
- 2 本の PDF を qpdf で比較した。両方で、U+0027（ASCII のアポストロフィ）に対応する CID が `0008` から `F62A` に変わった。描画命令と埋め込んだ CFF フォントも変わった。
- macOS arm64 で、現行の C ラッパーと sofel の revision `e07b6b9906723a46490c7dde8c38f5f8a0b9b75d` を使い、2 本と同じ Noto Serif JP Regular で `'CURTAIN` を組んだ。暗黙言語の場合、`C.UTF-8` の横組みは先頭グリフが `0008`、advance が 169 であり、`ja_JP.eucJP` と `ja_JP.UTF-8` では `43FF` と 205 になった。空の言語を補わない試作では、3 ロケールと 2 方向でグリフ、クラスタと配置がすべて修正前の `C.UTF-8` と一致した。この短文に言語 `c`、`ja`、`en`、`und` を明示した比較 24 件も、3 ロケールと 2 方向で試作の前後に差がなかった。
- Linux x86-64 の試作で、空の言語を補う処理を外した。『春と修羅』『牛山ホテル』『平将門』は、日本語の EUC-JP と UTF-8 のロケールおよび複数条件の同時変更で、変更前の基準 PDF とバイト単位で一致した。環境を変える完全な検査の 140 比較と、golem-font の 99 件のテストが通過した。 [試作の実行](https://github.com/tett23/golem/actions/runs/47562540474)

## 実装すること

`Golem.Font` では、`ShapeRequest` の空の言語を sofel のシェイピング計画に言語指定なしで渡す。
空でない言語には既存の言語の読み取りと渡し方を使う。
この規則は、[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) の「実装すること」のうち、シェイピングに渡す言語の空文字の扱いを置き換える。

## 実装しないこと

マニフェストの言語や文字体系から OpenType の言語を補う。
OpenType の明示言語の解釈や、フォントの選択、スケール、方向、機能を変更する。

## 不変条件

- I1: 空の言語を指定し、フォントのインスタンス、文字列、スクリプト、方向、機能を固定して `shapeUnits` を呼ぶと、プロセスの `LC_CTYPE` によらず同じグリフ、クラスタと配置を得る。
- I2: 空でない言語を `shapeUnits` に渡した場合は、その言語を使った従来のグリフ、クラスタと配置を得る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| Noto Serif JP Regular と U+0027 を含むラテン文字列、空の言語、単独の `C.UTF-8` および日本語ロケールのプロセス | 両プロセスで同じグリフ、クラスタと配置 | I1 |
| 同じ文字列、明示言語 `ja` と `en` | それぞれ以前の明示言語で得たグリフ、クラスタと配置 | I2 |

## 受けいれ条件

- A1: Linux の完全な環境を変える検査で、『春と修羅』と『牛山ホテル』を含むすべての入力の出力が一致する。
- A2: 現行の基準ロケールで作った 2 本の PDF と、修正後に同じロケールで作った 2 本の PDF がそれぞれバイト単位で一致する。

## テスト設計

I1 と I2 は、別プロセスにロケールを渡して実際のフォントで確かめる。
I1 では、テスト対象のロケールが使えることを確かめてから比較する。
A1 は Linux の CI と同じ構成で `GOLEM_REQUIRE_LOCALES=1 GOLEM_REQUIRE_FONTS=1 GOLEM=/abs/path/to/golem sh scripts/env-determinism/check.sh` を実行する。
A2 は変更前後を同じ Linux ランナー条件で実行し、両方の PDF の SHA-256 と `cmp` の終了コードを記録する。

## トレードオフ

空の言語には sofel の既定が使われる。
日本語ロケールで暗黙に適用されていた言語別のグリフ置換は、明示した言語で選べる。
固定のタグを一つ渡す方法では、空の言語に Golem 固有のタグを割り当てる必要がある。

## 参考文献

- [root ADR 0002](0002-determinism.md)
- [root ADR 0029](0029-environment-variation-determinism-test.md)
- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- [実機試験](https://github.com/tett23/golem/actions/runs/47561687300)
