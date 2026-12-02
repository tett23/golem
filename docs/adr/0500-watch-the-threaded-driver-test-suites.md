# ADR 0500: golem-driver の driver-suite の四つのテストのスイートに見張りを付ける

Status: accepted-pending

## 文脈

[root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md) は、Haskell のランタイムの外で実時間を測る見張り（`watchTests`）を作り、golem-driver-parallel-test に付けた。
0117 は、ほかの `-threaded` のスイート（当時は golem-lsp、golem-font、golem-plugin、golem-parser）には、止まりを観測したら同じ補助を当てると決めた（0117 の「実装しないこと」）。
`CONTRIBUTING.md` も、見張りは止まりを観測したスイートに当てると書く。
その後、golem-emet-test（[root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)）と golem-cli-test にも見張りが付いた。
golem-driver の四つのスイート（golem-driver-pdf-test、golem-driver-page-test、golem-driver-output-test、golem-driver-cli-test）は、0117 の後に golem-driver のテストを分けてできた（[root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md)）。

2026-12-01 に、golem-driver-output-test が CI で止まった。
見張りが無いため、ランタイムが止まったのか、テストだけが止まったのかが、ログからわからなかった。
メンテナーは、2026-12-02 に、止まった一つだけでなく、golem-driver の `-threaded` の四つのスイートに見張りを付けると決めた。
四つは同じ共通の節 `driver-suite` で同じ RTS の設定を持ち、同じ止まり方をしうるからである。

## 調査した事項

### 止まった実行

origin/main（[0b36334](https://github.com/tett23/golem/commit/0b363345d3cd48ed80304f50508316f67d5071b8)）の時点の CI の記録で、次のことを確かめた。

- 止まったのは、実行 46725515330 のジョブ 142923160550（`build (ubuntu-24.04-arm, tests-driver-b)`、PR #1343、ブランチ adr-0495-plugin）である。
- スイートは二つのテストの名前を出した。
  一つめの `root ADR 0380 I1: evaluated upright AB occupies two unrotated boxes` は通った。
  二つめの `root ADR 0380 I1: one-character warichu keeps an empty first line in normal evaluation` の名前は、スイートが始まってから 0.3 秒後に出た。
  その後、スイートは何も出さなかった。
  `scripts/ci/suite-timeout.sh` が、10 分後に「golem-driver-output-test: did not finish in 600 seconds」と書いて止めた。
- 同じ実行の x86 のジョブ（142923160335）は通った。
  arm のジョブの 2 回目の試行（142932404462）では、スイートは 54 秒、そのテストは 0.03 秒で通った。
- 0207 の golem-emet-test も、最初のほうのテストで止まり、その後は何も出さなかった。
  0207 では二つめのテストの名前が出る前に、ここでは出た後に止まった点が違う。
  0207 が結び付けた aarch64 の GHC の不具合（[#28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001)）と同じものかは、この記録からは決められない。

### 手元での再現の試み

macOS（10 コア）で、再現を試みた時点の origin/main（[e80ba3e](https://github.com/tett23/golem/commit/e80ba3ef618872499df8945117c73fb813781624)）のバイナリを繰り返し走らせた。

| 条件 | 回数 | 止まった回数 |
| --- | --- | --- |
| そのテストだけ、8 プロセスを同時に、20 秒で打ち切る | 2400 | 0 |
| そのテストを含む 4 つのテストの群、同じ条件 | 2400 | 0 |
| 最初の 20 のテスト、`+RTS -N4`、6 プロセスを同時に、60 秒で打ち切る | 2400 | 0 |
| スイート全体、4 プロセスを同時に、180 秒で打ち切る | 120 | 0 |

止まりは再現しなかった。

### コード

- そのテストは、原稿 `[warichu: 字]` を構文解析し、評価し、組版する。
  そのうち割注の分け方（`splitWarichu`）は、有限の走査と `minimumBy` だけの純粋な関数である（[Warichu.hs#L15-L24](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-layout/src/Golem/Layout/Warichu.hs#L15-L24)）。
  0207 は構文解析のテストを同時に走らせたときの止まりを #28001 に結び付けており、このテストも構文解析を通る。
- 四つのスイートは、共通の節 `driver-suite` で `-threaded "-with-rtsopts=-N"` を付ける（[golem-driver.cabal#L87-L90](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-driver/golem-driver.cabal#L87-L90)）。
- 四つのスイートの `main` は、どれも `defaultMainReportingSkips` を見張りなしで呼ぶ（[OutputMain.hs#L28-L29](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-driver/test/OutputMain.hs#L28-L29) など）。
  golem-driver-parallel-test は、`driver-suite` を取り込まずに自分で `-threaded` を付け、`watchTests` で包む（[ParallelMain.hs#L15](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/modules/golem-driver/test/ParallelMain.hs#L15)）。
  golem-driver-global-test は `-threaded` を付けない。
- `scripts/ci/suite-limits.tsv` の四つのスイートの上限（スイート全体の秒数）は、44 秒から 186 秒である（golem-driver の行は [L8-L13](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/scripts/ci/suite-limits.tsv#L8-L13) と [L49-L54](https://github.com/tett23/golem/blob/0b363345d3cd48ed80304f50508316f67d5071b8/scripts/ci/suite-limits.tsv#L49-L54) で、四つのほかに global と parallel を含む）。
  `suite-timeout.sh` は、スイートを 600 秒で止める。

### 一つのテストの時間

実行 46725515330 の 2 回目の試行の三つのジョブ（arm の tests-driver-a と tests-driver-b、x86 の tests-driver-b）のログから、tasty が出す時間（`OK (…s)`）の最大を、スイートごとに取った。
最大は、arm の tests-driver-b の 50.08 秒だった。
ほかのジョブの最大は、49.63 秒と 21.55 秒だった。

## 実装すること

### 見張り

- 四つのスイートの `main` で、`defaultMainReportingSkips` に渡す木の全体を `watchTests 300` で包む。
- 300 秒は、0117 の基の値（`GOLEM_RACE_TESTS` が 1 のときの値）と 0207 の値と同じである。
  0117 は、この値を [ADR 0091](0091-cpu-time-limits-in-pdf-and-svg-tests.md) の実時間の上限に合わせて選んだ。
  CI のログの一つのテストの時間は、長くて約 50 秒で、300 秒に 6 倍の余裕がある。
  `-N` で同時に走ると一つのテストの実時間は延びるが、上限に近づけば、見張りが名前と心拍の行を出して止める。
- 一つのテストが 300 秒を超えるか、最後のテストの後にプロセスが 300 秒終わらないときに、見張りが止める（0117 のとおり）。
  600 秒の `suite-timeout.sh` より先に見張りが働くので、CI のログに名前と心拍の行が残る。

### 検査

- `scripts/ci/driver-watchdog.sh` を足す。
  この検査は、`modules/golem-driver/golem-driver.cabal` で `import: driver-suite` を持つスイートの `main-is` を読み、そのファイルの `main =` の行が `watchTests 300` を含むかを確かめる。
  含まないスイートがあれば、スイートの名前を一行ずつ標準エラーに書き、終了コード 1 で終わる。
- `.github/workflows/ci.yml` で、`scripts/ci/test-only-deps.sh` を走らせるのと同じジョブに、この検査のステップを足す。

### 文書

- `CONTRIBUTING.md`（372-379 行）と `CONTRIBUTING.en.md`（302-308 行）の見張りの記述に、四つのスイートを足す。
- 同じ箇所の「見張りは、止まりを観測したスイートに当てる」の文に、同じ共通の節で同じ RTS の設定を持つスイートには、まとめて当てることを足す。
- `docs/specifications.md` の golem-test-support の段落（809-812 行）に、四つのスイートを足す。

## 実装しないこと

- 止まりの原因の修正。原因を決められていない。次に止まったときの見張りの出力で決める。
- 0207 の回避（`NumThreads 1`）をこれらのスイートに当てること。原因がわからないうちに当てると、ほかの原因を隠すおそれがある。
- golem-driver-global-test への適用。`-threaded` でない。
- `driver-suite` を取り込まずに `-threaded` を付けるスイートを、検査の対象にすること。今は golem-driver-parallel-test だけで、すでに見張りを付けている。
- `suite-timeout.sh` と `suite-limits.tsv` の変更。

## 不変条件

- I1: `modules/golem-driver/golem-driver.cabal` で `import: driver-suite` を持つどのスイートも、`main-is` のファイルの `main =` の行が `watchTests 300` を含む。
- I2: 検査は、I1 を満たさないスイートごとに、その名前を標準エラーにちょうど一行書き、そのときに限り終了コード 1 で終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 今の origin/main（四つとも見張りなし） | 終了コード 1、四行 | I1, I2 |
| 四つとも `watchTests 300` で包んだ後 | 終了コード 0、標準エラーは空 | I1, I2 |
| `driver-suite` を取り込む一つのスイートだけ、`main` が `watchTests` を呼ばない | 終了コード 1、一行 | I1, I2 |
| `main` が `watchTests 60` を呼ぶ | 終了コード 1、一行 | I1, I2 |
| `driver-suite` を取り込まないスイート（golem-driver-global-test） | 検査の対象にしない | I1 |

## 受けいれ条件

- A1: 四つのスイートのどれか一つで、上限を一時的に 2 秒にし、2 秒を超えるテストがある状態で走らせる。見張りがテストの名前と心拍の行を出し、`watchdog: aborting the process` を書いて、正常でない終了コードで終わることを手で確かめる。確かめた後、上限を 300 に戻す。

## テスト設計

`scripts/ci/test.sh` に、名前に `root ADR 0500 I1` と `I2` を入れたテストを足す。
テストは、`scripts/ci/testdata/driver-watchdog/` に小さな `.cabal` と `main` のソースの組を置き、境界の表の行ごとに `driver-watchdog.sh` を動かして、終了コードと標準エラーの行を確かめる。
テストと検査を先に書き、今の origin/main で検査が四つのスイートを挙げて落ちることを確かめてから、`main` を直す。
A1 は、テスト設計の手順のとおり手で確かめ、結果をプルリクエストに書く。

## トレードオフ

見張りは、テストの始まりと終わりに C の表を書き換え、1 秒ごとに表を読む。
四つのスイートのテストは数百あるが、0117 のとおり、表の書き換えはロックを短く取るだけで、時間はほとんど増えない。

見張りは止まりを防がない。
次に止まったとき、CI の失敗は 600 秒ではなく 300 秒ほどで出て、原因を分ける行が残る。

検査は `main =` の行の文字だけを見る。
`main` を複数の行に分けて書くと、包んでいても検査が落ちる。
そのときは、検査に合わせて一行で書く。

## 参考文献

- [root ADR 0091](0091-cpu-time-limits-in-pdf-and-svg-tests.md)
- [root ADR 0117](0117-watchdog-outside-the-runtime-for-threaded-tests.md)
- [root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)
- [root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md)
- [GHC issue #28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001)
