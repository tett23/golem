# 言語サーバーがシートだけを組む時間（2026-12-31）

[root ADR 0830](../adr/0830-build-only-the-open-sheet-in-the-language-server.md) の受けいれ条件 A2 と A3 を確かめた。
空いた M1 Max で一文を直した後にシートを組む時間は、5 枚のシートで 0.75 秒から 1.16 秒だった（それぞれ 5 回の中央値）。
目標は 30 ページまでのシートで 2.5 秒以内なので、5 枚とも満たした。

## 計測条件

- マシン：Mac Studio（Apple M1 Max、10 コア、64 GB）、macOS 27.0。
- 混み具合：CPU の空きが 30 秒の平均で 70% 以上になることが 3 回続いてから始めた。測っているあいだの 1 分の load average は 4 から 8 だった。
- golem：[ADR 0830](../adr/0830-build-only-the-open-sheet-in-the-language-server.md) の実装の枝を、[golem の PR 1922](https://github.com/tett23/golem/pull/1922) で main に入る前にビルドしたもの。main に入った後のビルドでは測っていない。
- 手順：aleph の LSP クライアントで `golem lsp` にシートを開き、フォントを許可して一度組ませた。続けて、本文に文を足して `golem/sheetPdf` を求めることを 5 回繰り返した。スクリプトは、[aleph の計測の記録](https://github.com/tett23/aleph/tree/e72a0d2fc8274905917b372016b0083253fec56a/docs/benchmarks/2026-12-31-sheet-preview-under-load)にある `measure.sh` と `time.ts` である。

「組版」は、直した本文を送り始めてから応答を受けるまでの壁時計の時間である。
ADR の目標は要求を受けてから PDF を書き終えるまでなので、この値はそれより少し長く出る。
「CPU 時間」は、そのあいだに `golem lsp` が使った CPU の時間である。

## 結果

各回の値は [2026-12-31-sheet-pdf-time.txt](2026-12-31-sheet-pdf-time.txt) にある。

| 本とシート | ページ | 組版 | CPU 時間 |
| --- | ---: | ---: | ---: |
| logic `05-relations.gm` | 12 | 0.75 秒 | 0.88 秒 |
| law-philosophy `chapters/07.gm` | 25 | 1.07 秒 | 1.29 秒 |
| regex-engine `chapters/03-automata.gm` | 14 | 0.88 秒 | 1.04 秒 |
| マニュアル `chapters/02-basics.gm` | 11 | 0.83 秒 | 1.01 秒 |
| chemistry `chapters/05.gm` | 8 | 1.16 秒 | 1.25 秒 |

サーバーを起動してから最初の応答までの時間は、chemistry で 29.9 秒、マニュアルで 3.0 秒、ほかの 3 冊で 1.0 秒から 1.5 秒だった。
この時間は本の全体を評価する時間を含み、ADR の目標には含まれない。

## 測っていないこと

- 見出し、ラベル、`@import` を直したとき。本の全体を評価しなおすので、この表より長くかかる。
- 30 ページを超えるシート。ADR が目標の外に置いている。
