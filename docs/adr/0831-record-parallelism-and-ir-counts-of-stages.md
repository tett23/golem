# ADR 0831: 段ごとの並列数と中間表現の数を詳しい計測に記録する

Status: accepted-pending

## 文脈

プレビューと本組を速くするには、段ごとに、仕事が並列に動いているかと、どの中間表現をいくつ処理したかを知る必要がある。
[root ADR 0801](0801-record-build-stages-in-detail.md) の `golem build --timings FILE --timings-detail` は、段ごとの経過時間と CPU 時間を記録する。
使った CPU の数の平均は、読む人が `cpuNs` を `elapsedNs` で割って見積もる。

しかし、この値が低くても理由は分からない。
同時に動かせる仕事が足りないときも、仕事はあるのにほかのプログラムが CPU を使っているときも、同じ値になる。
前者は golem を直すべきで、後者は計測の環境の問題である。

GC の時間も段に分かれていない。
`rts` の `gcCpuNs` はビルド全体の値で、GHC の統計を `+RTS -T` で有効にしないと取れない。

さらに、時間だけでは、処理の回数が多いのか、一回が重いのかが分からない。
S2 は周を重ねるので、同じ中間表現を何度も作り直しているかを数で知りたい。

## 調査した事項

コミット `a1a98315b62eadde12c2da2b1dcf01ae231162b3` に試作を入れたリリースビルドで調べた。
マシンは Apple M1 Max（10 コア）で、GHC は 9.10.3 である。
試作は枝 `poc/timings-parallelism` にある。

### OS のスレッドの状態

macOS と Linux は、プロセスのスレッドが CPU で動いていたか、CPU の空きを待っていた時間の累計を持つ。
macOS では `proc_pid_rusage` が返す `ri_runnable_time`、Linux では `/proc/self/task/<TID>/schedstat` の一つ目と二つ目の数である。

休まず計算するスレッドを起こす C のプログラムで、1 秒あまりの間の増えかたを測った。
どちらの OS でも、この累計を経過時間で割った値は、CPU が足りないときも、起こしたスレッドの数に一致した。
CPU 時間を経過時間で割った値は、OS が割り当てた分にとどまった。

| OS | スレッド | 動ける時間 ÷ 経過時間 | CPU 時間 ÷ 経過時間 |
| --- | ---: | ---: | ---: |
| macOS（10 コア） | 1 | 0.99 | 0.08 |
| macOS（10 コア） | 4 | 3.97 | 0.36 |
| macOS（10 コア） | 10 | 9.84 | 0.71 |
| macOS（10 コア） | 30 | 29.80 | 1.39 |
| Linux | 1 | 1.00 | 0.99 |
| Linux | 4 | 4.01 | 1.03 |
| Linux | 16 | 15.84 | 1.02 |

macOS の計測は、load average が約 270 のマシンで行った。
Linux の計測は、CPU が 2 個の仮想マシンの `linux/amd64` のコンテナで行った。

### Haskell のスレッドの標本

計測中だけ動く標本取りのスレッドで `GHC.Conc.listThreads` と `threadStatus` を数える案も試した。
一回の標本にかかる時間は、止まっているスレッドが 10 個で 4.4 µs、1,000 個で 168 µs、10,000 個で 13,705 µs だった。
単位の組み立ては単位ごとにスレッドを起こすので、大きい本ではスレッドの数が数千になる。

spark の数を返す `GHC.Conc.numSparks` は、呼んだスレッドのいる Capability の分だけを返す。
ほかの Capability の分を足す公開の関数はない。

### マニュアルの並列数

マニュアル（576 ページ）を、`--source-map` を付けて組んだ。
次の表の「使えた」は CPU 時間を、「求めた」は動ける時間を、経過時間で割った値である。

| 区間 | `-N1` 使えた | `-N1` 求めた | 既定 使えた | 既定 求めた |
| --- | ---: | ---: | ---: | ---: |
| `build`（全体） | 0.28 | 1.15 | 0.49 | 2.71 |
| `evaluate` | 0.34 | 1.38 | 0.56 | 1.77 |
| `layout.compose`（三周の計） | 0.20 | 1.10 | 0.58 | 3.73 |
| `layout.flow`（三周の計） | 0.24 | 1.10 | 0.42 | 2.52 |
| `layout.paginate`（三周の計） | 0.23 | 1.11 | 0.23 | 1.29 |
| `pdf.draw` | 0.32 | 1.09 | 0.71 | 4.87 |
| `pdf.serialize` | 0.45 | 1.45 | 0.90 | 4.09 |
| `pdf.sourceMap` | 0.33 | 1.05 | 0.30 | 1.20 |

`-N1` では、「求めた」が 1.0 から 1.5 の間に収まった。
既定では、並列に動く処理を持つ `layout.compose`、`pdf.draw`、`pdf.serialize` で「求めた」が大きくなった。
`layout.paginate` と `pdf.sourceMap` は既定でも 1.3 以下で、並列に動かせる仕事がほとんどない。
`layout.flow` の既定の値には、並列の GC が入っている。
この区間の CPU 時間の 57% は GC だった。
「使えた」が「求めた」より小さい分は、CPU の空きを待った時間である。
この計測は、ほかの作業で混んだマシン（load average は 200 あまり）で行った。

### マニュアルの中間表現の数

S2 の三周の数は次のとおりだった。

| 周 | 組み直した単位 | 使い回した単位 | 新しく組んだ行 | 使い回した行 | 番号を付けた行 | 最適化した区間 | 使い回した区間 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 4,818 | 0 | 16,644 | 0 | 18,436 | 28 | 0 |
| 2 | 687 | 4,131 | 3,153 | 13,504 | 18,450 | 23 | 5 |
| 3 | 530 | 4,288 | 2,996 | 13,661 | 18,450 | 0 | 28 |

最適化した区間と使い回した区間の数は、[root ADR 0822](0822-reuse-grid-pagination-between-s2-rounds.md) が別の方法で確かめた値（28 区間のうち、二周目に 5 区間、三周目に全体を再利用）と一致する。
行の番号付けは、行を使い回した周でも全部の行で行われている。

出力の側では、描画が 359,118 個の描画の命令と 418,263 個のグリフを作り、PDF の内容のストリームは 1,955,267 個の演算子になった。
対応表は 418,263 項目だった。

### 費用と出力

計測を付けない `-N1` のビルドを、変更の前と後のバイナリで交互に 3 回ずつ動かした。

| 指標 | 変更の前 | 変更の後 | 増減 |
| --- | ---: | ---: | ---: |
| 割り当て量の最小（GB） | 52.43 | 52.43 | 0.00% |
| 命令数の最小（十億） | 284.05 | 284.15 | +0.03% |

命令数は同じバイナリでも最大 4.5% ばらついたので、割り当て量も並べる。
PDF、`layout-map.json`、`pages.json` の SHA-256 は、変更の前と後、計測の有無、`-N1` と既定のすべてで一致した。

## 実装すること

`--timings-detail` の記録に、段ごとの並列数、GC の時間、中間表現の数を足す。
コマンドラインの形は変えない。
`--timings-detail` のない `--timings` の記録は、[root ADR 0683](0683-build-profiler.md) の `v1` のまま変えない。

採択と同じ変更で、仕様書の「段の内訳」の節を直す。

## 型とデータ構造

記録の `schema` は `golem.build.timings.v3` とし、`v2` は書かない。
[root ADR 0801](0801-record-build-stages-in-detail.md) の `v2` は持つキーを決めているので、キーを足した記録に同じ名前を付けない。

```text
Report = {schema: "golem.build.timings.v3", golemVersion: Text,
          profile: "dev" | "prod", result: "ok" | "error",
          capabilities: Nat, root: Span, rts: RtsDelta | null}
Span = {phase: Phase, targets: [Target],
        elapsedNs: Nat, selfNs: Nat, cpuNs: Nat, selfCpuNs: Nat,
        runnableNs: Nat | null, gcElapsedNs: Nat | null, gcCpuNs: Nat | null,
        parallelism: Decimal | null, runnableParallelism: Decimal | null,
        ir: [IrCount], children: [Span]}
IrCount = {kind: Text, processed: Nat, made: Nat, reused: Nat}
Phase = v2 の Phase | "measure.count"
```

キーは上の順に並べる。
`capabilities` は、同時に動ける Haskell のスレッドの数の上限（`-N` の値）である。

### 並列数

- `runnableNs` は、プロセスの OS のスレッドが、CPU で動いていたか、CPU の空きを待っていた時間の和である。
- `parallelism` は、`cpuNs` を `elapsedNs` で割った値である。実際に動いていた CPU の数の平均を表す。
- `runnableParallelism` は、`runnableNs` を `elapsedNs` で割った値である。動こうとしていたスレッドの数の平均を表す。

二つの商は、小数第 2 位に丸めて書く。
二つを並べて読むと、並列数が低い理由を見分けられる。

| `parallelism` | `runnableParallelism` | 読みかた |
| --- | --- | --- |
| 低い | 低い | 同時に動かせる仕事が足りない |
| 低い | 高い | 仕事はあり、OS が CPU を割り当てていない |
| 高い | 高い | 仕事が並列に動いている |

`runnableParallelism` は、`capabilities` の近くで頭打ちになる。
Capability を待つ Haskell のスレッドは、OS のスレッドとしては動こうとしていないからである。
頭打ちのときは、コアの多いマシンでさらに速くなる見込みがある。

### GC の時間

`gcElapsedNs` と `gcCpuNs` は、GHC の `RTSStats` の `gc_elapsed_ns` と `gc_cpu_ns` の、区間の始めと終わりの差である。
仕事だけの並列数は、`cpuNs` から `gcCpuNs` を引いた値を、`elapsedNs` から `gcElapsedNs` を引いた値で割って見積もる。

### 中間表現の数

`processed` は段の入力に含まれる数、`made` は段が新しく作って結果に入れた数、`reused` は前の周かキャッシュの値をそのまま結果に入れた数である。
三つとも、その段の入力と結果に含まれる値の数である。
遅延評価で実際に評価した回数ではない。
途中で作って捨てた値は、数に入らない。

| 区間 | `processed` | `made` と `reused` |
| --- | --- | --- |
| `evaluate.s0` | なし | `document.node` |
| `evaluate.s1` | `document.node` | `document.node` |
| `layout.compose` | `document.node`、`unit`、`item` | `unit`、`composition`、`item`、`line`、`line.box`、`line.glue`、`line.penalty` |
| `layout.flow` | `composition`、`line` | `setLine`、`flow`、`lineBox` |
| `layout.paginate` | `flow`、`lineBox` | `pageInterval`、`page`、`column`、`slot` |
| `pdf.draw` | `page`、`column`、`slot`、`setLine` | `page`、`content`、`mark`、`glyph` |
| `pdf.serialize` | `page`、`content`、`mark`、`glyph` | `pdf.operator` |
| `pdf.sourceMap` | `sourceRun` | `sourceRun` |

`composition` は、単位を一つ組んだ結果である。
その `made` が組み直した単位の数、`reused` が使い回した単位の数になる。
ほかの種類の意味は、仕様書の「段の内訳」に書く。

## アルゴリズム

### 時間の読み取り

`runnableNs` と GC の時間は、CPU 時間と同じく、区間の始めと終わりに一度ずつ読む。
標本取りのスレッドは作らない。

値を取れない環境と、終わりの値が始めより小さい区間では、その項目だけを `null` にする。
Linux では、終わったスレッドの時間が `/proc` から消えるので、累計が減ることがある。
この二つは見積もりに使う値なので、ビルドの計測の全体を失敗にはしない。

OS の値を読む C の関数は、実行ファイルのモジュール golem-cli に置く。
macOS と Linux のほかでは、値がないことを返す。
組版のライブラリは C の関数を持たず、Wasm 版の golem は影響を受けない。

### GHC の統計

golem の `main` は、`build` に `--timings-detail` があるときだけ、RTS の設定に `-T` を足して GHC を始める。
GHC の統計は、始めた後の公開の関数では有効にできないからである。
ほかのコマンドと、`--timings-detail` のないビルドの設定は変えない。

### 数えかた

数は、段の区間と `measure.walk` が終わった後に、`measure.count` の区間の中で数える。
数え終えたら、対象の段の区間の `ir` に入れる。
こうすると、数える時間が、どの段の時間にも、親の `selfNs` にも混じらない。

段は、数える関数を渡すだけにする。
計測しないビルドは、その関数を呼ばない。

`pdf.operator` は、PDF のオブジェクトをもう一度作り、ページの内容のストリームを読んで数える。
このため、`pdf.serialize` の後の `measure.count` は、`pdf.serialize` と同じくらいの時間がかかる。

## 案の比較

### 動ける仕事の数えかた

Haskell のスレッドの標本を取る案は採らない。
標本の費用がスレッドの数とともに増え、標本を取るスレッドも Capability を一つ使う。
OS が CPU を割り当てていないことは、Haskell のスレッドの状態からは分からない。

spark の数は、全部の Capability の和を取れないので記録しない。
spark を評価するスレッドが動こうとしていれば、`runnableNs` に入る。

`mach` の `thread_info` でスレッドの状態の標本を取る案も採らない。
累計があれば、標本の間の動きを取りこぼさない。

### OS による違い

[root ADR 0801](0801-record-build-stages-in-detail.md) は、OS によってあったりなかったりする命令数を記録に入れないと決めた。
`runnableNs` は、golem を動かす macOS と Linux の両方で同じ意味の値を取れるので、記録に入れる。
Windows では `null` になる。

### 商を書くか

割り算を読む側に任せる案は採らない。
並列数は、この記録で一番に読みたい値であり、道具を使わずに JSON から読めるようにする。
元の値も残すので、ほかの割り算もできる。

### 数を実際の評価の回数にするか

評価のたびに増やすカウンターを処理の中に置く案は採らない。
純粋な関数に副作用を入れることになり、計測しないビルドにも費用がかかる。
結果に含まれる数は、同じ入力なら毎回同じになり、変更の前後で比べられる。

## 実装しないこと

- 構文木（AST）の節、図版、フォントの埋め込みの数は数えない。
- `alignment = "free"` の本と、回り込みのフレームがある本の `pageInterval` は数えず、0 とする。
- HTML、EPUB、ゲラだけに固有の段、LSP、Wasm 版、Aleph の画面では記録しない。
- 並列数と数の合否の判定、CI の予算は加えない。

## 不変条件

- I1: 詳しい記録のどの区間でも、`parallelism` と `runnableParallelism` は、`cpuNs` と `runnableNs` を `elapsedNs` で割って小数第 2 位に丸めた値で、割れないときは `null` である。
- I2: `runnableNs`、`gcElapsedNs`、`gcCpuNs` は、区間の始めと終わりの値の差で、値が取れないときと逆行したときは `null` であり、計測は失敗しない。
- I3: `--timings-detail` のないビルドは、スレッドの時間を読まず、数を数えず、GHC の統計を有効にしない。
- I4: 段が作った数と使い回した数の和は、それを入力にする次の段の `processed` に等しい。
- I5: `composition` は、組み直した単位を `made` に、使い回した単位を `reused` に分ける。
- I6: `ir` は、Capability の数によらず同じである。
- I7: `ir` が空でない段は、直後に `measure.count` を持つ（間に入るのは `measure.walk` だけである）。

[root ADR 0801](0801-record-build-stages-in-detail.md) の I1 から I6 は、`v2` を `v3` に読み替えて引き続き成り立つ。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 経過時間が 0 の区間 | 二つの商は `null` | I1 |
| CPU 時間が 0 の区間 | `parallelism` は `0.00` | I1 |
| 商が 1.049 と 1.995 | `1.05` と `2.00` | I1 |
| スレッドの時間が取れない環境 | `runnableNs` と `runnableParallelism` は `null` | I2 |
| 終わりの値が始めより小さい | その項目だけが `null` | I2 |
| `--timings` だけ | `v1` の記録で、`rts` は `null` | I3 |
| 二つの段落のうち一つがページを参照する本 | 二周目の `composition` は `made` が 1、`reused` が 1 | I5 |
| `-N1` と `-N4` | 同じ `ir` | I6 |

## 受けいれ条件

- A1: macOS と Linux のコマンドの記録で、`runnableNs`、`gcElapsedNs`、`gcCpuNs` が数である。
- A2: リリースビルドでマニュアルを組んだ記録で、`-N1` の `layout.compose` の `runnableParallelism` が 1.2 以下、既定の値がその 2 倍以上である。
- A3: 計測を付けないマニュアルのビルドで、変更の前と後の割り当て量の差が 1% 以内である。
- A4: Wasm 版のビルドが通る。

## テスト設計

`root ADR 0831 I1` と `I2` は、偽の時計で一つの区間を作り、表の値を JSON と型で確かめる。
`I3` は、呼ぶと失敗する時計を渡して `--timings` だけのビルドを通し、コマンドの記録の `rts` が `null` であることも確かめる。
`I4` と `I5` は、二周する小さい本をライブラリで組み、段の間の数を比べる。
`I6` と `I7` と `A1` は、コマンドで組んだ記録で確かめる。

[root ADR 0801](0801-record-build-stages-in-detail.md) のテストは、`schema`、キーの順、`measure.count` の並びを `v3` に合わせて直す。
A2 と A3 はリリースビルドで測り、結果を `docs/benchmarks/` に記録する。
A4 は CI の `wasm` ジョブで確かめる。

## トレードオフ

混んだマシンでも、並列化を直すべき段を記録だけで選べるようになる。
S2 の周ごとに、組み直しと使い回しの数も分かる。

その代わり、詳しい記録を付けたビルドは、数える分だけさらに遅くなる。
マニュアルでは、`measure.count` の CPU 時間の和は `-N1` で 3.4 秒、既定で 3.5 秒だった。

`runnableNs` は、ディスクを待つスレッドを含まない。
ファイルの読み書きを待つ段は、並列にできる仕事が足りない段と同じ見えかたをする。
GC の間に止まっている Capability も動こうとしていないので、GC の長い段では `gcElapsedNs` も合わせて読む。

数える関数は、中間表現の型を変えるときに合わせて直す必要がある。

## 参考文献

- [root ADR 0683](0683-build-profiler.md)
- [root ADR 0801](0801-record-build-stages-in-detail.md)
- [root ADR 0822](0822-reuse-grid-pagination-between-s2-rounds.md)
- [root ADR 0251](0251-reuse-the-compositions-of-unchanged-units-between-fixpoint-rounds.md)
- [計測の仕組み](https://github.com/tett23/golem/blob/a1a98315b62eadde12c2da2b1dcf01ae231162b3/modules/golem-typeset/src/Golem/Typeset/Timings.hs)
- [起動時の RTS の設定](https://github.com/tett23/golem/blob/a1a98315b62eadde12c2da2b1dcf01ae231162b3/modules/golem-cli/cbits/startup.c)
- [GHC.Stats（base 4.20.2）](https://hackage.haskell.org/package/base-4.20.2.0/docs/GHC-Stats.html)
- [GHC.Conc（base 4.20.2）](https://hackage.haskell.org/package/base-4.20.2.0/docs/GHC-Conc.html)
- [Linux の schedstat の文書](https://docs.kernel.org/scheduler/sched-stats.html)
- macOS SDK の `sys/resource.h`（`struct rusage_info_v4` の `ri_runnable_time`）
