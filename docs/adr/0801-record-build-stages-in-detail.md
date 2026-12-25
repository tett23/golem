# ADR 0801: 評価と組版の段ごとの時間を詳しい計測で記録する

Status: accepted-pending

## 文脈

原稿の評価や組版の一部をキャッシュするか、並行にするかを決めるには、その処理が全体の何割を占めるかを知る必要がある。
原稿の評価は、ファイルごとに評価する S0 と、目次、章番号、参照を解く S1 に分かれる。
続く S2 は、ページ番号が定まるまで組版と改ページを繰り返す。

しかし、[root ADR 0683](0683-build-profiler.md) の `golem build --timings` は、これらの段を分けて記録しない。
`evaluate` の区間は、原稿の読み込みから S1 の終わりまでを一つにまとめる。
`pdf.layout` の区間も、S2 の繰り返しの全体を一つにまとめる。

さらに、今の記録は経過時間だけを持つ。
ほかのプログラムが CPU を使っているマシンでは、経過時間に順番待ちが混じり、処理の重さを比べられない。

## 調査した事項

コミット `9654ef2c1` のコードと、それに仮の計測を入れたリリースビルドで調べた。
仮の計測は、段の前後で CPU 時間と命令数を読むもので、マージしない。

### 今の記録で分からないこと

マニュアル（608 ページ）を `--timings` 付きで組んだ JSON は、`evaluate`、`bibliography`、`target` と、その下の `pdf.prepare`、`pdf.write` を持っていた。
`pdf.prepare` の直下には、`pdf.fonts`、`pdf.intent`、`pdf.layout`、`pdf.halftone`、`pdf.embed` があった。
`evaluate` と `pdf.layout` に子はなかった。

経過時間は、マシンの負荷で大きく変わった。
CPU の空きが 0% のマシンで同じマニュアルを二回組むと、対応表を書かない回は 179 秒、`--source-map` で対応表を書く回は 284 秒かかり、CPU 時間は 45 秒と 65 秒だった。

ページの描画と対応表の時間も、名前から読み取れない。
ページの描画は `pdf.prepare` の自己時間に入る。
[`writePdfTarget`](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-driver/src/Golem/Driver.hs) は、対応表の `layout-map.json` を `pdf.write` の区間の中で作る。

### 段に分けて分かったこと

仮の計測で段を分けると、大きい処理が今の区間の中に隠れていた。
次の表は、マニュアルを一つの Capability（`-N1`）で組んだときの命令数である。
この組みかたでは、値を最後まで作る処理を足していない。

| 処理 | 命令数（十億） |
| --- | ---: |
| 読み込みと構文解析 | 10.3 |
| 読み込みの後から組版の前まで | 26.9 |
| S2 の全体 | 108.3 |
| ページの描画 | 47.6 |
| フォントの埋め込み | 12.2 |
| 対応表の作成と書きだし | 152.8 |

対応表の行には、印刷用の PDF のバイト列を作る処理も入っている。
対応表に PDF のハッシュを書くため、先にバイト列が要るからである。

S2 は三周した。
単位の組み立ては、一周目が 42.4、二周目が 4.0、三周目が 3.9 だった。
流れの組み立てとページ割り付けの和は、一周目が 26.1、二周目が 15.2、三周目が 15.3 だった。

### 遅延評価による漏れ

S0 の仕事の一部は、S0 の区間の外で行われる。
S0 の結果を最後まで作らない計測では、S0 の区間は 0.68 だった。
結果を区間の中で最後まで作り、結果をたどるだけの費用を引くと、1.74 だった（単位はどちらも十億命令）。

結果をたどる費用は、無視できない大きさになる。
S0 の結果を作りながらたどると 3.21、作り終えた結果をもう一度たどると 1.47 だった。
仮の計測は値を `show` で文字列にしてたどったので、この費用は、たどりかたで変わる。

### 計測の仕組み

[`observeSpan`](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Timings.hs) は、計測の指定がないとき、渡された処理をそのまま動かす。
開いている区間は、一つのビルドに一つのスタックで持つ。
単位の組み立ては [`mapConcurrently`](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs) で並列に動くので、ワーカーの中で区間を開くと、このスタックの入れ子が崩れる。

CPU 時間は、GHC の標準のライブラリの `System.CPUTime.getCPUTime` で読める。
この関数は、[テストの支援のモジュール](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-test-support/src/Golem/TestSupport/TimeLimit.hs) が使っている。
返す値はプロセス全体の CPU 時間であり、並列のワーカーと GC の分を含む。

## 実装すること

`golem build` に `--timings-detail` を足す。
このオプションは `--timings FILE` と一緒に使い、段の内訳と CPU 時間を持つ詳しい記録を `FILE` に書く。

`--timings-detail` のない `--timings FILE` は、[root ADR 0683](0683-build-profiler.md) のまま変えない。
区間、JSON の形、追加の評価をしない決まりを、そのまま守る。

この ADR は、[root ADR 0683](0683-build-profiler.md) に別の計測のしかたを足すもので、既存の計測の決定を置きかえない。
[root ADR 0683](0683-build-profiler.md) が禁じる「計測のための追加の評価」は、`--timings-detail` を付けたビルドに限って行う。
出力先の検査、排他的な公開、失敗の扱い、GC 統計は、[root ADR 0683](0683-build-profiler.md) の決定を詳しい記録にも使う。

採択と同じ変更で、仕様書の「ビルドの計測」の節と、CLI の一覧の `golem build` の行を直す。

## CLI の呼び出しとヘルプ

```sh
golem build [--timings FILE [--timings-detail]] [既存のビルドオプション]
golem build --target pdf --timings ../print.json --timings-detail
golem build --target pdf --source-map --timings ../map.json --timings-detail +RTS -T -N1 -RTS
golem build --help
```

ヘルプには、`--timings` の行の後に次の行を加える。

```text
  --timings-detail 評価と組版の段ごとの時間と CPU 時間も --timings の JSON に書く（ビルドは遅くなる）
```

`--timings` のない `--timings-detail` は、ビルドの前に使い方の誤りとして終了コード 2 で拒む。
`--timings-detail` を二度以上書いたときも、同じように拒む。

## 型とデータ構造

詳しい記録の `schema` は `golem.build.timings.v2` とする。
`v1` を読むプログラムは、`--timings-detail` を付けない限り `v2` を受け取らない。

```text
Report = {schema: "golem.build.timings.v2", golemVersion: Text,
          profile: "dev" | "prod", result: "ok" | "error",
          root: Span, rts: RtsDelta | null}
Span = {phase: Phase, targets: [Target],
        elapsedNs: Nat, selfNs: Nat,
        cpuNs: Nat, selfCpuNs: Nat, children: [Span]}
Phase = v1 の Phase
      | "evaluate.load" | "evaluate.extensions" | "evaluate.assets"
      | "evaluate.static" | "evaluate.s0" | "evaluate.s1"
      | "layout.round" | "layout.compose" | "layout.flow" | "layout.paginate"
      | "pdf.draw" | "pdf.serialize" | "pdf.sourceMap"
      | "measure.walk"
```

`RtsDelta` と `Target` は `v1` と同じである。
キーは上の順、子は実行した順に並べる。

`cpuNs` は、区間の始めと終わりで読んだプロセス全体の CPU 時間の差である。
`selfCpuNs` は、`cpuNs` から直下の子の `cpuNs` の和を引いた値である。
並列の処理では、`cpuNs` が `elapsedNs` より大きくなりうる。

## アルゴリズム

### 区間の境界

詳しい記録は、`v1` の区間に次の区間を子として足す。

| 区間 | 親 | 計測する処理 |
| --- | --- | --- |
| evaluate.load | evaluate | 原稿と設定の読み込みと、構文解析 |
| evaluate.extensions | evaluate | Emet の関数の読み込みと、プラグインの読み込み |
| evaluate.assets | evaluate | 画像や表などの素材と、文献の読み込み |
| evaluate.static | evaluate | S0 の前に行う静的な検査 |
| evaluate.s0 | evaluate | 全ファイルの S0 |
| evaluate.s1 | evaluate | 本のフィルタと S1 |
| layout.round | pdf.layout | S2 の一周 |
| layout.compose | layout.round | 単位の組み立て（文字の組み立てと行分割） |
| layout.flow | layout.round | 組み立てた単位を本文の流れに並べる処理 |
| layout.paginate | layout.round | ページ割り付け |
| pdf.draw | pdf.prepare | 割り付けたページの描画 |
| pdf.serialize | pdf.write | PDF のバイト列の作成 |
| pdf.sourceMap | pdf.write | `layout-map.json` の作成と書きだし |

`layout.round` は、周ごとに一つ作る。
何周目かは、`pdf.layout` の子の並びの順で表す。

表のどの区間にも入らない処理は、親の `selfNs` と `selfCpuNs` に残る。
内訳から漏れた仕事は、この値で見つけられる。

### 値を最後まで作る区間

`--timings-detail` を付けたビルドでは、表の区間のそれぞれが、結果を最後まで作ってから終わる。
こうすると、後の区間が前の区間の仕事を引き受けない。

最後まで作る処理は、値の全部のフィールドを評価する `NFData` の `rnf` で行う。
`show` は、文字列を作る費用が加わるので使わない。
ファイルに書きながら PDF のバイト列を作るビルドでは、`pdf.serialize` の区間でバイト列をメモリに作り終えてから、ファイルに書く。

`rnf` で評価すると、ふだんのビルドが使わない値も計算することがある。
この計算で例外や終わらない処理に当たる値は、最後まで作る対象から外す。
外した値は、実装のコメントに理由とともに書く。

### たどる費用の見せかた

値を最後まで作る区間には、その値をたどる費用が混じる。
この費用を示すため、区間の終わった直後に同じ値をもう一度 `rnf` でたどり、`measure.walk` の区間に記録する。
`measure.walk` は、対象の区間の次の兄弟として置く。

読む人は、対象の区間の値から次の `measure.walk` の値を引いて、正味の時間を見積もる。
JSON では引き算をしない。
二度目のたどりは一度目より速いことがあり、差は見積もりだからである。

`pdf.serialize` と `pdf.sourceMap` の結果はバイト列なので、`measure.walk` を置かない。

### 並列の処理

区間は、並列の処理を呼び出す側で、始める前に開き、すべてのワーカーが終わった後に閉じる。
ワーカーの中では区間を開かない。
使った CPU の数の平均は、`cpuNs` を `elapsedNs` で割って見積もる。

## 案の比較

### 命令数

命令数は、記録に入れない。
CPU 時間より負荷の影響が小さく、仮の計測では同じ組みかたの二回の差が約 1% だった。
しかし、仮の計測が使った `proc_pid_rusage` は macOS の関数であり、ほかの OS には別の実装が要る。
OS によって項目があったりなかったりする記録は、マシンをまたいで比べられない。
命令数が要る調査では、macOS の `/usr/bin/time -l` など、OS の道具でビルド全体の値を測る。

### 記録の形

`v1` に項目を足す案は採らない。
`v1` の記録は追加の評価をしない約束なので、同じ版の名前で意味の違う時間を混ぜることになる。

`--timings` をいつも詳しい記録に変える案も採らない。
値を最後まで作るとビルドが遅くなり、ふだんのビルドに近い経過時間を測る手段がなくなる。

### 遅延評価の扱い

追加の評価をせずに区間だけを細かくする案は採らない。
S0 の区間が実際の仕事の半分より小さく出ることを、調査で確かめたからである。

## 実装しないこと

段落ごと、単位ごとの計時は行わない。
このため、行分割と文字の組み立ては `layout.compose` の中で分かれない。

Emet の関数やプラグインの一つずつの計測は行わない。
HTML、EPUB、ゲラだけに固有の処理の内訳、LSP、Wasm 版、Aleph の画面での計測も扱わない。

速さの合否の判定と、CI の予算は加えない。
キャッシュ、並行化、そのほかの高速化は、この ADR では決めない。

## 不変条件

- I1: 計測が成功したとき、`--timings-detail` を付けたビルドと付けないビルドで、成果物の全バイト、diagnostic の内容と順序、終了コードが一致する。
- I2: 詳しい記録のどの区間でも、`elapsedNs` は `selfNs` と直下の子の `elapsedNs` の和に等しく、`cpuNs` は `selfCpuNs` と直下の子の `cpuNs` の和に等しい。
- I3: `layout.round` の数は、S2 が実際に行った周の数に等しい。
- I4: `measure.walk` の直前の兄弟は、値を最後まで作る区間である。
- I5: `--timings-detail` のないビルドは、CPU 時間の読み取り、計測のための `rnf`、`measure.walk` の処理を一度も呼ばない。
- I6: `--timings-detail` のない `--timings` の記録は、`schema` が `golem.build.timings.v1` で、この ADR が足す区間と項目を持たない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 評価のエラーで S0 の前に止まる本 | 行わなかった段の区間がない | I1, I2 |
| 一周で定まる本 | `layout.round` が一つ | I3 |
| 二周で定まる本 | `layout.round` が二つ | I3 |
| 周の上限まで定まらない本 | 上限の数の `layout.round` と、`error` の結果 | I1, I3 |
| 子の CPU 時間の和が親と同じ | `selfCpuNs` は 0 | I2 |
| 子の CPU 時間の和が親を 1 ns 超える | 計測の失敗とし、記録を公開しない | I2 |
| `--source-map` なし | `pdf.sourceMap` がない | I1, I2 |
| `--timings` だけ | `v1` の記録 | I5, I6 |
| どちらのオプションもなし | 記録を書かない | I5 |

## 受けいれ条件

- A1: 配布するバイナリでマニュアルを組んだ一つの JSON から、読み込み、S0、S1、S2 の各周の三つの処理、ページの描画、PDF のバイト列の作成、対応表の CPU 時間を読み取れる。
- A2: マニュアルの詳しい記録で、`evaluate` と `pdf.layout` の `selfCpuNs` が、それぞれの `cpuNs` の 10% 以下である。
- A3: この変更の前と後のバイナリで、計測を指定せずにマニュアルを交互に五回ずつ組み、CPU 時間の中央値の増えかたが 2% 以内である。

## テスト設計

最初に `root ADR 0801 I1: build with detailed timings` を書き、オプションがないために失敗することを確かめる。
このテストは、印刷用と画面用の PDF、対応表の有無、dev と prod、成功と評価の失敗を組み合わせ、全出力ファイル、標準出力、標準エラー出力、終了コードを比べる。

`root ADR 0801 I2: nested cpu spans` は、偽の時計と偽の CPU 時間で、和の一致、0、1 ns の超過、CPU 時間の逆行を確かめる。
`root ADR 0801 I3: one span for each round` は、一周、二周、上限で終わる本の区間の数を確かめる。
`root ADR 0801 I4: walk spans` は、`measure.walk` の位置を JSON の全体で確かめる。
`root ADR 0801 I5: disabled detail` は、呼ぶと失敗する計測関数を渡して、ふだんのビルドと `--timings` だけのビルドを通す。
`root ADR 0801 I6: v1 report` は、偽の時計で作った `v1` の JSON の全バイトを、変更前の期待値と比べる。

`root ADR 0801 A1: detailed CLI report` は、小さい本を CLI で組み、表の区間と親子の関係を確かめる。
CLI の誤りのテストは、`--timings` のない指定と、二度の指定が終了コード 2 になることを確かめる。

A1 のマニュアルでの確かめと、A2 と A3 は、リリースビルドのバイナリで測る。
結果は `docs/benchmarks/` に、コミット、マシン、CPU の空きとともに記録する。

## トレードオフ

段ごとの仕事を、遅延評価の漏れを除いて比べられるようになる。
その代わり、詳しい記録を付けたビルドは遅く、メモリも多く使いうる。
ふだんのビルドの経過時間を知りたいときは、`--timings` だけを使う。

CPU 時間には、GC の時間が入る。
GC は区間の仕事と関係なく起こりうるので、短い区間の CPU 時間はばらつく。
短い区間を比べるときは、繰り返して測った中央値を使う。

`NFData` のインスタンスを、評価と組版の型に足すことになる。
型に項目を足す変更では、インスタンスも合わせて保つ手間が増える。

## 参考文献

- [root ADR 0683](0683-build-profiler.md)
- [root ADR 0662](0662-galley-output.md)
- [root ADR 0663](0663-layout-source-map.md)
- [root ADR 0251](0251-reuse-the-compositions-of-unchanged-units-between-fixpoint-rounds.md)
- [ビルドの処理](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-driver/src/Golem/Driver.hs)
- [原稿の評価](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-evaluate/src/Golem/Evaluate.hs)
- [S2 の処理](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs)
- [計測の仕組み](https://github.com/tett23/golem/blob/9654ef2c1df8c3e8f3c36bddbc7f0c46599a4605/modules/golem-typeset/src/Golem/Typeset/Timings.hs)
