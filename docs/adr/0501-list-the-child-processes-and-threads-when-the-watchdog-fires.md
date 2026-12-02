# ADR 0501: 見張りが止めるときに、子のプロセスとスレッドの状態を書く

Status: accepted-pending

## 文脈

[root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md) の見張り（`watchTests`）は、テストが上限を超えると、走っているテストの名前と、Haskell のランタイムが最後にスレッドを走らせてからの秒数を書いて、`abort()` する。
この二つで、ランタイムが止まったのか、テストだけが止まったのかを見分けられる。

しかし、テストが子のプロセスを待って止まったときは、この二つでは原因を分けられない。
golem-cli-test は、aarch64 の CI で、子の `golem` を起動するテストで二度止まった。
二度めは見張りが働き、ランタイムは生きていた。
止まった原因の候補は、子が終わらないことと、子は終わったのにテストの側が終わりの知らせ（終了の状態か、パイプの終わり）を受け取らないことの二つである。
今の見張りの出力からは、どちらかを決められない。

メンテナーは、2026-12-02 に、見張りが止めるときに子のプロセスとスレッドの状態を書くと決めた。
CI で core を残す案と、テストの側で子に時間の上限を付ける案も挙げたが、取らなかった。
見張りに足せば、見張りを付けたスイートすべてで、止まったときに同じ証拠が残るからである。

## 調査した事項

origin/main（[0b36334](https://github.com/tett23/golem/commit/0b363345d3cd48ed80304f50508316f67d5071b8)）で、次のことを確かめた。

### 止まった実行

| 実行 | 日付 | ジョブ | スイート | 止まったテスト | 見張り |
| --- | --- | --- | --- | --- | --- |
| 46144917352 | 2026-11-28 | `build (ubuntu-24.04-arm, tests-rest-b)` | golem-cli-test | `golem nope` | 無かった。`suite-timeout.sh` が 600 秒で止めた |
| 46753363878 | 2026-12-01 | `build (ubuntu-24.04-arm, tests-rest-b)` | golem-cli-test | `golem build --nope` | 300 秒で止めた |

46753363878 で見張りが書いた行は次の三つである。
ほかに走っているテストの行（`is also running`）は無かった。

```text
watchdog: "golem-cli (ADR 0004)/exit codes/golem build --nope" has run for more than 300 seconds of wall-clock time
watchdog: the Haskell runtime last ran a thread 0.0 seconds ago
watchdog: aborting the process
```

ランタイムは生きており、一本のテストのスレッドだけが待ったまま止まっていた。

### 止まったテスト

- 二つのテストは、どちらも空の一時ディレクトリを作り、子の `golem` を `readCreateProcessWithExitCode` で起動し、標準出力と標準エラーを読み切って、終了の状態を受け取る（[Main.hs#L45-L48](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-cli/test/Main.hs#L45-L48)）。
  どちらの引数も誤りで、`golem` はすぐに終了コード 2 で終わるはずの経路である。
- 子の `golem` もテストのバイナリも、`-threaded` で `-N` を付ける（[golem-cli.cabal#L21](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-cli/golem-cli.cabal#L21)、[#L60](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-cli/golem-cli.cabal#L60)）。
- `abort()` の core は、CI に残らない。

### 見張りの今の出力

- 0117 の見張りは、走っているテストの名前と始まった時刻を C の表に持つ。
  ランタイムの心拍（0.1 秒ごとに C の時刻を書き換える Haskell のスレッド）も持つ。
- 見張りの `fire` は、上限を超えたテスト、ほかに走っているテスト、走っているテストが無いこと、心拍の最後の時刻からの秒数を書いてから、`abort()` する（[golem_watchdog.c#L55-L86](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-test-support/cbits/golem_watchdog.c#L55-L86)）。
- `fire` は見張りのスレッドで、表のロックを持ったまま走る。
  出力は `write(2)` で直に書く。
- 見張りのテストは、golem-test-support-test が自分を子のプロセスとして、環境変数 `GOLEM_WATCHDOG_CHILD` の値ごとのスイートで走らせる（[test/Main.hs#L422-L432](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-test-support/test/Main.hs#L422-L432)）。
  子は `env = Just [("GOLEM_WATCHDOG_CHILD", mode)]` で起動するので、`PATH` を持たない。
  親は `readCreateProcessWithExitCode` で子の標準エラーを読み切り、子が 10 秒以内に終わることを確かめる（[test/Main.hs#L435-L452](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-test-support/test/Main.hs#L435-L452)）。
- golem-test-support-test は `-threaded` を持たない。

### Linux の /proc

Linux では、`/proc/<pid>/stat` がプロセスの名前、状態（`R`、`S`、`D`、`Z` など）、親のプロセスの番号を持つ。
名前の欄は `(` と `)` で囲まれ、中に空白や `)` を含みうる。
`/proc/<pid>/wchan` は、スレッドが眠っているカーネルの関数の名前を持ち、走っているスレッドや読む権限の無いときは `0` を返す。
`/proc/<pid>/task/<tid>/` は、スレッドごとに同じものを持つ。
GitHub Actions の Ubuntu の実行機で、同じ利用者のプロセスの `stat` と `wchan` を読めるかは、未確認である。

## 実装すること

### 書く行

見張りは、0117 の行を書いた後、`watchdog: aborting the process` の行の前に、次の行を書く。

`/proc/self/stat` を開けるとき（Linux）は、次の順に書く。

1. 親のプロセスの番号がこのプロセスである子のプロセスごとに、次の三つを続けて書く。
   - 子の行：`watchdog: child <pid> (<名前>) state <状態> wchan <wchan>`
   - その子の各スレッド（`/proc/<pid>/task/` の各項目）の行：`watchdog: child <pid> thread <tid> (<名前>) state <状態> wchan <wchan>`
   - スレッドが 64 を超えたときのまとめの行：`watchdog: <数> more threads of <pid> are not listed`
2. 子が 64 を超えたときは、64 の子の後に、まとめの行 `watchdog: <数> more child processes are not listed` を書く。
3. 子が無いときは、`watchdog: no child process` を一行書く。
4. このプロセスの各スレッド（`/proc/self/task/` の各項目）の行：`watchdog: thread <tid> (<名前>) state <状態> wchan <wchan>`。
   64 を超えたときは、まとめの行 `watchdog: <数> more threads of this process are not listed` を書く。

読めないファイルの値は、`?` と書く。

`/proc/self/stat` を開けないとき（macOS など）は、`watchdog: no /proc, so the processes are not listed` を一行書き、子とスレッドの行を書かない。

この行で、次の三つを見分ける。

- 子の状態が `Z`：子は終わったが、テストの側が終了の状態を受け取っていない。
- 子が `S` か `D` で、生きている：子が終わっていない。
  子の `wchan` と子のスレッドの行が、子がどこで待つかを示す。
- 子が無い：子はまだ起動されていないか、終わって終了の状態も受け取られた。
  テストの側が、パイプの終わりか、ほかの何かを待っている。
  このプロセスのスレッドの行が、IO マネージャーのスレッドがどこで眠っているかを示す。

### 書き方

- `/proc` は、`open`、`read`、`close` と、ディレクトリの項目を読む `getdents64` のシステムコールで、スタックの上の固定の大きさのバッファーに読む。
  `malloc` を呼ばない。
  ランタイムやほかのスレッドが `malloc` のロックを持ったまま止まっていても、見張りが止まらないためである。
- `stat` は、最後の `)` の後ろから欄を数えて、状態と親のプロセスの番号を読む。
  名前は、最初の `(` と最後の `)` の間を書く。
- 行は、0117 と同じく `write(2)` で直に書く。
- C のソースは、libc と pthread と Linux のシステムコールの番号だけを使う。
  Linux でないときは、`#ifdef __linux__` で `/proc` を読む部分を外し、上の一行だけを書く。
- golem-test-support のパッケージの依存は変えない。

### 文書

- `docs/specifications.md` の golem-test-support の段落の見張りの記述に、書く行を足す。
- `CONTRIBUTING.md` と `CONTRIBUTING.en.md` の見張りの記述に、子のプロセスとスレッドの行を足す。

### ステータスの記録

採択したら、[root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md) のステータスを `superseded [{"part":"見張りの補助","by":["docs/adr/0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md"],"kind":"supplement"}]` にする。

## 実装しないこと

- 止まりの原因の修正。この ADR の行で、次に止まったときに原因を決める。
- CI で core を残すこと。
- テストの側で子に時間の上限を付けること。
- カーネルのスタック（`/proc/<pid>/task/<tid>/stack`）を読むこと。root でないと読めないことが多い。
- 孫のプロセスを書くこと。止まったテストが起動するのは子だけである。
- 0117 の行の形と順序を変えること。

## 不変条件

以下の n は、見張りが止める時点で、このプロセスを親に持つ子のプロセスの数である。

- I1: `/proc/self/stat` を開けるとき、`watchdog: child <pid> (` で始まる子の行はちょうど min(n, 64) 行あり、n が 0 のときに限り `watchdog: no child process` の行がちょうど一行ある。
- I2: 子の行の `<pid>` は、テストが起動した子の pid のどれかである。眠っている子の状態は `S`、終わって終了の状態を受け取られていない子の状態は `Z` である。
- I3: `/proc/self/stat` を開けるとき、`watchdog: thread ` で始まる行が一行以上ある。
- I4: `/proc/self/stat` を開けないとき、`watchdog: no /proc, so the processes are not listed` がちょうど一行あり、`watchdog: child ` と `watchdog: thread ` で始まる行は無い。
- I5: 0117 の行はすべて今のとおりに出て、この ADR の行はそれらの後、`watchdog: aborting the process` の前にある。見張りは今のとおり `abort()` する。
- I6: n が 64 を超えるときに限り、`watchdog: <n - 64> more child processes are not listed` がちょうど一行ある。
- I7: 各子の行の後には、その子のスレッドの行が続き、すべての子の行と子のスレッドの行の後に、このプロセスのスレッドの行が続く。

スレッドの上限の 64 は、テストで確かめない。
64 を超えるスレッドを持つ子を、テストで決まった形に作れないためである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| Linux、子が無い | `no child process` が一行、子の行は無い、`thread` の行が一行以上 | I1, I3, I5 |
| Linux、眠っている子が一つ | その pid の子の行が一つ、状態は `S`、その後に子のスレッドの行、その後にこのプロセスのスレッドの行 | I1, I2, I5, I7 |
| Linux、終わったが受け取っていない子が一つ | その pid の子の行が一つ、状態は `Z` | I1, I2 |
| Linux、子が 64 | 子の行が 64、まとめの行は無い | I1, I6 |
| Linux、子が 65 | 子の行が 64、`1 more child processes are not listed` が一行 | I1, I6 |
| macOS | `no /proc` の行が一行、`child` と `thread` の行は無い | I4, I5 |

## 受けいれ条件

- A1: この ADR を実装した後、GitHub Actions の `ubuntu-24.04-arm` の実行機で、golem-test-support-test の見張りのテストを走らせる。眠っている子の行の `wchan` が、`?` でも `0` でもない関数の名前で書かれることを、ログで確かめる。`?` か `0` になるときは、そのことをプルリクエストに書き、`wchan` を外すかを決め直す。

## テスト設計

golem-test-support-test の `GOLEM_WATCHDOG_CHILD` に、次の子のスイートを足す。
どれも上限 3 秒の `watchTests` で走らせる。

- `child`：子を一つ起動し、`threadDelay` で 60 秒待つテスト。
- `zombie`：すぐに終わる子を一つ起動し、終了の状態を受け取らずに `threadDelay` で 60 秒待つテスト。
- `children64`、`children65`：子をそれぞれ 64、65 起動し、`threadDelay` で 60 秒待つテスト。

子の起動の仕方は、次のとおりにする。

- 眠る子は `/bin/sleep 20`、すぐに終わる子は `/bin/true` を、絶対パスで起動する。
  子のスイートは `PATH` を持たないからである。
- 子の `std_in`、`std_out`、`std_err` は `NoStream` にし、`close_fds` を `True` にする。
  子が親の標準エラーのパイプを受け継ぐと、親の `readCreateProcessWithExitCode` がパイプの終わりを待ち、10 秒の確かめに落ちるからである。
- 子のスイートは、起動した子の pid を、`watchTests` で包む前に標準エラーへ一行ずつ書く。
  テストは、この pid と子の行の pid を照らす（I2）。
- 待つのは `threadDelay` で、`waitForProcess` を使わない。
  golem-test-support-test は `-threaded` でないので、`waitForProcess` が唯一の OS スレッドを塞ぎ、心拍が止まるおそれがあるからである。

テストは、名前に `root ADR 0501` と不変条件の番号を入れ、境界の表の行ごとに子のスイートを走らせて、標準エラーの行を確かめる。
Linux でだけ確かめる行と、macOS でだけ確かめる行は、`System.Info.os` で分ける。
今の `waits` の子のスイートで、子が無いときの行（I1、I3、I5）を確かめる。
テストを先に書き、今の見張りで落ちることを確かめてから、C のソースを直す。

## トレードオフ

見張りの出力は、スレッドの数だけ長くなる。
`-N` のスイートは、CPU の数に応じて数十のスレッドを持つが、一度止まったときに数十行が増えるだけである。

`getdents64` を直に呼ぶのは Linux だけの書き方で、ほかの Unix では `/proc` を読まない。
macOS では、止まったときにこの行の証拠は残らない。
止まったのは、これまでどれも aarch64 の Linux である。

`sleep 20` の子は、子のスイートが `abort()` した後も、20 秒まで孤児として残る。
テストの時間には響かない。

## 参考文献

- [root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md)
- proc(5)、Linux man-pages
