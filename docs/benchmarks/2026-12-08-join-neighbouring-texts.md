# 隣り合う地の文を一度に結んだ後の長い段落の check

[root ADR 0617](../adr/0617-join-neighbouring-texts-in-one-pass.md) の受けいれ条件 A1、A2、A3 を確かめた記録である。
直した golem は、実装のコミット b5b5f583c60479e0c3235e70d3bafb0ddf1739cd と同じソースから作った。
比べる golem（base）は、実装のブランチと main の merge base である 9e33ea26f088d71a30c635a35b2414d4b41d07af から作った。
どちらも macOS arm64 で GHC 9.10.3 を使い、`cabal build exe:golem` で作った。

## 長い段落の時間とメモリ（A1、A2）

入力は ADR の「計測」と同じ形にした。
プロジェクトは examples/driver/languages の manifest.toml と style.toml に、samples のフォント（NotoSerifJP-Regular.otf を fonts/ja.otf、SourceSerif4-Regular.otf を fonts/latin.otf）を入れたものである。
本文 languages.gm は、1024 文字の行（`abcdefg ` を 128 回）を n 行並べた一つの段落である。
入力の形は、行をふつうの改行で区切った body、各行の末尾に `[= "x"]` を足した expr、各行の末尾に `\#` を足した escape の三つである。
各入力のプロジェクトで `/usr/bin/time -l -o t.txt <golem> check` を一回ずつ動かし、すべて終了コード 0 で終わった。
最大常駐メモリは `maximum resident set size` のバイト数を 10⁶ で割った MB である。

| 入力 | n | 直した golem | base |
| --- | ---: | --- | --- |
| body | 2000 | 0.66s、245.9MB | 2.32s、3005.7MB |
| body | 4000 | 1.38s、277.3MB | 未計測 |
| expr | 2000 | 0.98s、276.3MB | 5.38s、5797.0MB |
| expr | 4000 | 1.79s、348.6MB | 未計測 |
| escape | 2000 | 0.86s、246.9MB | 4.35s、5787.6MB |
| escape | 4000 | 1.35s、279.4MB | 未計測 |

A1 は満たした。
n=4000 の最大常駐メモリは、三つの入力のどれでも 1GB 以下（最大は expr の 348.6MB）だった。

A2 も満たした。
n=2000 から n=4000 にしたときの最大常駐メモリの増え方は、body で 1.13 倍、expr で 1.26 倍、escape で 1.13 倍で、どれも 1.5 倍以下だった。

base は、メモリが 6GB に近づくので n=2000 だけを測った。

時間の値は参考にとどまる。
計測のマシンでは、ほかの処理が並んで動いていた。
直した golem をもう一度、load average が約 120 のときに同じ六つの入力で動かすと、時間は 1.45s から 3.25s に延びたが、最大常駐メモリは表の値との差が 1.1MB 以内だった。

## inspect の出力（A3）

examples/driver と samples の下の Git が追う `.gm` の 84 本について、`golem inspect <file> --as ir` と `golem inspect <file> --as cbor` を、直した golem と base で動かした。
各ファイルは、そのファイルから上にたどって最初に manifest.toml のあるディレクトリで動かした。
168 回のそれぞれで、終了コード、標準出力のバイト数、標準出力の SHA-256、標準エラー出力の SHA-256 を記録した。

A3 は満たした。
168 回のすべてで、四つの値が二つの golem の間で一致した。
記録は [2026-12-08-join-neighbouring-texts-a3.tsv](2026-12-08-join-neighbouring-texts-a3.tsv) にある（ハッシュは先頭の 16 桁）。
終了コードが 1 だったのは、examples/driver/epub-forms の 3 本の 6 回で、二つの golem で同じだった。

この二つの出力は、出どころの表を含まない。
表が変わらないことは、ADR のとおり I1 から I3 のテストで確かめている。
