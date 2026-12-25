# ADR 0683: golem build の処理時間と GC 統計を成果物から分けて記録する

Status: superseded [{"part":"CLI の呼び出しとヘルプ、型とデータ構造、計測のための追加の評価","by":["docs/adr/0801-record-build-stages-in-detail.md"],"kind":"supplement"}]

## 文脈

組版が遅いとき、原稿の評価、フォントの読み込み、ページの組版、PDF の書き出しのどこから調べるかを、一度のビルドで判断したい。
同じ原稿から作る成果物や diagnostic に、その実行でしか得られない時間やメモリの統計が混じると、出力の差分を検査できなくなる。

## 調査した事項

コミット `13acde283` の [CLI](../../modules/golem-cli/app/Main.hs) では、`--profile` はビルドの用途を選ぶ。
[仕様書](../specifications.md) と [root ADR 0002](0002-determinism.md) は成果物を決める入力を限定し、時計の参照を禁じている。
[ドライバー](../../modules/golem-driver/src/Golem/Driver.hs) の `buildCore` はプロジェクトを評価してから各ターゲットの出力可否を決める。
`writeTargetsChecked` は `pdf` と `pdf-screen` の同時指定で `writePdfTarget` を一度だけ呼ぶ。
[PDF の準備](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs) では、フォントの読み込み、組版、網点の処理、フォントの埋め込みが別々の IO 操作になっている。

[root ADR 0306](0306-measure-the-residency-of-forcing-a-table-by-heap-profiles.md) は、主 GC の時点で観測する最大常駐量が標本の取り方で変わる例を記録している。
`root ADR 0590`（ローカルの `13acde283`、`docs/adr/0590-select-rts-capabilities-before-cli-startup.md`）は CLI の起動前に Capability 数を決める。
`起動処理`（ローカルの `13acde283`、`modules/golem-cli/cbits/startup.c`）は RTS オプションを安全なものに限定する。
GHC 9.14.1 で GHC.Stats を読む小さなプログラムを `-threaded -rtsopts=some` でリンクして `+RTS -T -RTS` を渡すと、`getRTSStatsEnabled` は真を返し、下記の四つのカウンターを読み取れた。

## 実装すること

ネイティブ CLI の `golem build` に、実行した処理の経過時間を階層別に記録するプロファイラを追加する。
指定時だけ IO 層で `GHC.Clock.getMonotonicTimeNSec` を使って単調時計を読み、ビルド後に独立した JSON ファイルを一つ作る。
採択時には root [ADR 0002](0002-determinism.md) の「入力の外から値を持ち込まない」のうち、計測専用の時計の参照に限って例外を記録する。
成果物、diagnostic、文書 ID、インスタンス ID、キャッシュキー、フォント承認の計画には、計測の指定、出力先、測定値を一切渡さない。

## CLI の呼び出しとヘルプ

`--timings FILE` は一度だけ指定でき、通常のターゲット、プロファイル、diagnostic 形式と組み合わせられる。
次の例では、プロジェクトの親ディレクトリに新しいファイルを作る。

```sh
golem build [--timings FILE] [既存のビルドオプション]
golem build --target pdf --profile prod --timings ../print.json
golem build --target pdf --target pdf-screen --format json --timings ../both.json
golem build --target epub --timings ../epub.json +RTS -T -RTS
golem build --help
```

ヘルプには次の一行を加える。

```text
  --timings FILE   ビルドの処理時間と取得できた GC 統計をプロジェクト外の新規 JSON ファイルに書く
```

相対パスは起動時の作業ディレクトリから解決する。
親ディレクトリは既存のものに限り、リンクを解決した親がプロジェクトまたは承認用の作業ディレクトリと同じか、その配下なら拒む。
値の欠落、重複、空文字、標準出力を意味する `-`、禁止した出力先、既存のファイルやリンクはビルド前に使い方の誤りとして終了コード 2 で拒む。
出力先に原稿や既存のレポートを上書きしない。

通常のビルド結果と diagnostic を確定した後、同じ親に一時ファイルを書き、既存の宛先を置換しない操作で公開する。
宛先が検査後に作られた場合も上書きせず、一時ファイルは片付ける。
計測そのもの、計測ファイルの作成、公開のいずれかに失敗したら標準エラー出力に理由を一行書き、元の終了コードが 0 のときだけ 1 に変える。
既に作成した成果物は残し、通常の JSON diagnostic や承認プロトコルに計測用のメッセージを挿入しない。

## 型とデータ構造

次の疑似コードは UTF-8 の JSON に書く項目を示す。
時間はナノ秒、容量はバイトの非負整数で表し、統計を取得できない場合は `rts` を `null` にする。

```text
Report = {schema: "golem.build.timings.v1", golemVersion: Text,
          profile: "dev" | "prod", result: "ok" | "error",
          root: Span, rts: RtsDelta | null}
Span = {phase: Phase, targets: [Target], elapsedNs: Nat,
        selfNs: Nat, children: [Span]}
RtsDelta = {allocatedBytes: Nat, gcs: Nat, majorGcs: Nat, gcCpuNs: Nat}
Target = "html" | "epub" | "text" | "markdown" | "pdf" | "pdf-screen"
Phase = "build" | "evaluate" | "plan" | "bibliography" | "web.prepare"
      | "target" | "pdf.prepare" | "pdf.fonts" | "pdf.intent"
      | "pdf.layout" | "pdf.halftone" | "pdf.embed" | "pdf.write" | "approval"
```

共通処理の `targets` は空配列にし、ターゲット固有の処理には対象を重複なく上の列挙順で入れる。
`result` は計測ファイルの公開前に確定したビルドの成否を表す。
原稿、パス、フォント名、引数の原文、環境変数、壁時計の日時を記録しない。
キーは上記の順、子は実行順に並べ、末尾に LF を一つ置く。

## アルゴリズム

### 時間を帰属させる境界

`build` はオプション検査後のビルド処理の開始から結果確定までとし、diagnostic の表示と計測ファイルの書き込みを含めない。
ドライバーが実行した次の区間だけを記録する。
同じ処理を複数回呼んだときは、呼び出しごとに子を一つ作る。

| 区間 | 計測する処理 |
| --- | --- |
| evaluate | `evaluateProjectWithBookChecks` によるプロジェクトの読み込みと評価 |
| plan | 評価成功後のスタイル、フォント、各出力の可否の確認から出力処理に入るまで |
| bibliography | 出力用の `loadBibliography` |
| web.prepare | HTML、EPUB、Markdown が使う図版や設定の共通準備 |
| target | 一つの出力処理全体、または二つの PDF をまとめて作る処理全体 |
| pdf.prepare | `preparePdfOutputs` の開始から戻りまで |
| pdf.fonts、pdf.intent | フォントの読み込みと出力インテントの読み込み |
| pdf.layout、pdf.halftone | `layoutPrintPdf` または `layoutPdf` と、実行した網点処理 |
| pdf.embed | 実際に行ったフォントのサブセット化と埋め込み |
| pdf.write | 準備した印刷用または画面用 PDF を書く処理 |
| approval | 外部のフォント承認を待つ区間 |

二つの PDF を同時に作る場合、共通の `target` の下に `pdf.prepare` を一つ置く。
その子にフォント、インテント、組版、網点、埋め込みを置き、埋め込みの結果を再利用したときは二度目の区間を作らない。
各 `pdf.write` は `pdf.prepare` と同じ深さに置き、書き出した側だけを対象とする。
HTML などの出力処理にも `target` を一つずつ置く。
承認待ちは待ち始めた時点の区間の子とし、組版時間に含めない。

### 遅延評価と並列処理

時計の読み取りは既存の IO 操作の前後に限る。
純粋な式を計測のために再実行したり、`show` や `deepseq` で追加評価したりしない。
後続の書き出しで初めて評価される値の時間は書き出し側に含まれるため、各区間はその処理を待った経過時間を示す。
並列処理は呼び出し元で開始から合流までを一つの区間とし、各ワーカーの実行時間を加算しない。

各ビルド専用のスタックに区間の開始値と終了した子を保持する。
`elapsedNs` は終了値から開始値を引いた値、`selfNs` はそこから直下の子の経過時間の合計を引いた値とする。
子の重複、時計の逆行、差の負値は計測失敗として扱い、不正なレポートを公開しない。
通常の diagnostic による失敗では開始済みの区間を閉じ、未実行の工程を省いて `error` の結果を記録する。
割り込みや未処理例外は握りつぶさず、中断したビルドのレポートを公開しない。

### GC 統計

GHC の RTS 統計が有効な場合だけ、ビルド前後の `GHC.Stats` の `allocated_bytes`、`gcs`、`major_gcs`、`gc_cpu_ns` の差を記録する。
統計の読み取りができない場合やカウンターが減った場合は四項目をまとめて取得不能とする。
統計はプロセス全体の観測値であり、割り当て量には GC の標本間の未反映分があり得る。
GC の CPU 時間を区間の経過時間から差し引かない。
計測のために GC を起動したり、RTS の並列度やヒープ設定を変えたりしない。

## 実装しないこと

初版では関数別サンプリング、ヒープの生存グラフ、段落ごとの計時、Emet やプラグインの内部計測、Aleph の画面、Wasm 版の計測を扱わない。
速度の合否判定や CI の予算を導入しない。
計測を省略したビルドでは時計や RTS 統計を読まず、計測用の木を作らない。

## 不変条件

- I1: 計測ファイルの公開が成功したとき、同じ入力の通常実行と計測実行で成果物の全バイト、diagnostic の内容と順序、終了コードが一致する。
- I2: 各区間の自己時間と直下の子の経過時間の合計は、その区間の経過時間に等しい。
- I3: 一回の共有処理に対応する区間は一つで、未実行の処理に対応する区間は存在しない。
- I4: 同じビルド結果、区間列、時計列、統計列から同じ JSON バイト列を得る。
- I5: 計測の成功、失敗、中断のいずれでも計測処理は既存の宛先を書き換えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 子なしで開始値と終了値が同じ | 経過時間と自己時間は 0 | I2 |
| 親 100 ns、直下の子 40 ns と 60 ns | 自己時間は 0 | I2 |
| 親 100 ns、直下の子の合計 101 ns | レポートを公開せず計測失敗 | I2 |
| 印刷用と画面用を同時指定 | 共有の組版が一つ、成功時の書き出しが二つ | I1, I3 |
| 評価中の diagnostic で停止 | error、出力区間なし | I1, I3 |
| 統計なし、または有効で GC が 0 回 | null と 0 回を区別 | I4 |
| 検査後に宛先を別の処理が作成 | 既存の内容を保持 | I5 |

## 受けいれ条件

- A1: メンテナーが通常の配布バイナリで、印刷用 PDF のフォント読み込み、組版、埋め込み、書き出しの経過時間を一つの JSON から読み取れる。
- A2: 計測を指定しない経路は計測用の時計、統計取得、ファイル出力を一度も呼ばない。

## テスト設計

最初に `root ADR 0683 I1: build with timings` で通常ビルドと計測ビルドを別の同一内容の作業先で実行し、オプション未実装で失敗することを確認する。
全ターゲット、dev と prod、human と json、成功、評価失敗、フォント承認と拒否を含め、全出力ファイルと標準出力、標準エラー出力、終了コードを照合する。
`root ADR 0683 I2: nested spans` は偽時計で表の三つの境界と時計の逆行を検査する。
`root ADR 0683 I3: shared PDF layout` は単独と同時指定、埋め込みの再利用、未実行区間、並列ワーカーの完了順の入れ替えを検査する。
`root ADR 0683 I4: report bytes` は固定した時計と統計で JSON の全バイトを比較し、本文やパスの混入、統計の無効化と逆行を検査する。
`root ADR 0683 I5: exclusive report` はリンク、既存ファイル、公開直前の競合、書き込み失敗と割り込みを再現し、部分ファイルと既存の内容を検査する。
`root ADR 0683 A1: CLI report` は上の PDF の例とヘルプを実行し、区間の親子関係と計測単位を照合する。
配布対象の GHC ごとに EPUB の例も実行し、通常の起動設定で四つの統計値を取得できることを確認する。
`root ADR 0683 A2: disabled observer` は呼ぶと失敗する計測関数を注入して通常ビルドを通す。

## トレードオフ

IO 境界での計測は標準のビルドで使え、純粋な組版コードへの時計の混入を避けられる。
一方で、遅延評価を含むため行分割器単体の CPU 時間や、個々の処理が保持するヒープ量は求められない。
その切り分けには対象を絞ったベンチマークやヒーププロファイルを併用する。

## 参考文献

- [root ADR 0002](0002-determinism.md)
- [root ADR 0306](0306-measure-the-residency-of-forcing-a-table-by-heap-profiles.md)
- `root ADR 0590`（ローカルの `13acde283`、`docs/adr/0590-select-rts-capabilities-before-cli-startup.md`）
- [ビルドの処理](../../modules/golem-driver/src/Golem/Driver.hs)
- [PDF の準備と組版](../../modules/golem-typeset/src/Golem/Typeset/Draw.hs)
