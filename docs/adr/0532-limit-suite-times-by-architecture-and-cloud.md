# ADR 0532: テストのスイートの時間の上限を、アーキテクチャとクラウドの組ごとに決める

Status: accepted-pending

## 文脈

[root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md) は、テストのスイートごとに、アーキテクチャ（`uname -m`）ごとの時間の上限を置いた。
上限は、main への直近 20 回の push の、そのアーキテクチャとスイートの秒の中央値の 2 倍である。

2026-12-03 に、golem-driver-page-test が、プルリクエストの CI の x86_64 で上限 176 秒を二度超えた（PR #1413 の 181 秒と、PR #1421 の 195 秒）。
計測すると、x86_64 の実行機には AWS と Azure の二種類があり、Azure の実行機ではスイートが約 1.6 倍遅かった（[調査の記録](../research/2026-12-03-suite-times-by-cloud.md)）。
二種類を混ぜた中央値は、表を作った 20 回にどちらが多かったかで決まる。
今の 176 秒は中央値 88 秒の 2 倍で、AWS の回が過半だった時期の値である。
そのため、遅い Azure の実行機に当たると、テストを足していなくても上限を超えうる。

メンテナーは、2026-12-03 に、上限をアーキテクチャとクラウドの組ごとに決めると決めた。

## 調査した事項

origin/main（[4c9ef75](https://github.com/tett23/golem/commit/4c9ef75554daec2d7fc4a3e1d3442756dff76bed)）と、main の CI の直近 25 回で、次のことを確かめた。

- `scripts/ci/suite-timeout.sh` は、上限の表の行を、`uname -m` のアーキテクチャとスイートの名前で引く（[suite-timeout.sh#L23-L28](https://github.com/tett23/golem/blob/4c9ef75554daec2d7fc4a3e1d3442756dff76bed/scripts/ci/suite-timeout.sh#L23-L28)）。
- `scripts/ci/suite-limits.sh --fetch` は、ジョブの名前からアーキテクチャを決める（`ubuntu-24.04-arm` なら aarch64、ほかは x86_64、[suite-limits.sh#L74](https://github.com/tett23/golem/blob/4c9ef75554daec2d7fc4a3e1d3442756dff76bed/scripts/ci/suite-limits.sh#L74)）。
  `--check` は、各スイートに x86_64 と aarch64 の行がちょうど一つずつあることを確かめる（同じファイルの 48 行）。
- ジョブのログの先頭には、実行機のクラウドとリージョンが、`2026-12-03T01:41:39.1750187Z Cloud: Azure` のような行で書かれる（ジョブ 143937633727 のログ、`gh api repos/tett23/golem/actions/jobs/143937633727/logs`）。
- main の直近の、テストのジョブのログが取れた 14 回では、x86_64 の golem-driver-page-test は、AWS の実行機で 85〜90 秒（6 回）、Azure の実行機で 111〜156 秒（8 回）だった。
  aarch64 の実行機は、どれも Azure だった（[調査の記録](../research/2026-12-03-suite-times-by-cloud.md)）。
- ジョブの中で実行機のクラウドを知る方法は、確かめていない（未確認）。
  候補は、`/sys/class/dmi/id/sys_vendor`（AWS なら `Amazon EC2`、Azure なら `Microsoft Corporation` と見込む）である。

## 実装すること

### クラウドを知る

- 実装の最初に、CI のジョブで `/sys/class/dmi/id/sys_vendor` と `/sys/class/dmi/id/product_name` を表示し、AWS と Azure の実行機で値を確かめる。
  確かめた値を、この ADR の実装のプルリクエストに書く。
- `scripts/ci/runner-cloud.sh` を足し、`aws`、`azure`、`other` のどれかを一行で出す。
  確かめた値で `sys_vendor` を判定し、読めないか、知らない値なら `other` とする。
  `RUNNER_CLOUD` があれば、その値が `aws`、`azure`、`other` のどれかならそれを出し、ほかの値なら `other` を出す（テストと手元の実行のため）。
- `sys_vendor` で区別できないとわかったら、この ADR を修正する ADR を書く。

### 上限の表

- `scripts/ci/suite-limits.tsv` の行を、`ARCHITECTURE<タブ>CLOUD<タブ>SUITE<タブ>SECONDS` の四つの欄にする。
  `CLOUD` は `aws` か `azure` とする。
- 表は、各スイートについて、(x86_64, aws)、(x86_64, azure)、(aarch64, azure) の三つの組の行をちょうど一つずつ持つ。
  aarch64 の aws の行は、実行機が無いので置かない。
- 表の先頭の注記と、`suite-timeout.sh` と `suite-limits.sh` の注記の表の形を、四つの欄に直す。

### 上限を引く

- `suite-timeout.sh` は、`uname -m` のアーキテクチャ a、`runner-cloud.sh` のクラウド c、スイート s の行を引く。
- (a, c, s) の行が無いとき（c が `other` のときを含む）は、同じ a と s の行のうち最も大きい上限を使う。
  最も緩い上限で見張るためである。
- a と s の行がどの組にも無ければ、0292 の L3 のとおり、スイートを起動せずに失敗にする。

### 表を作る

- `suite-limits.sh --fetch N` は、各行を `<アーキテクチャ><タブ><クラウド><タブ><ログの行>` の形で書く。
  クラウドは、そのジョブのログの `Cloud:` の行の値を小文字にしたもの（`AWS` は `aws`、`Azure` は `azure`）とする。
  `Cloud:` の行が無いか、`AWS` でも `Azure` でもないジョブの行は、クラウドを `other` として書き、表を作るときには使わない。
- 表を作るモード（`suite-limits.sh [--previous TABLE] < LINES`）は、組 (a, c) とスイート s ごとに、入力の秒の中央値 m から `max(10, ceil(2 × m))` を求める。
  N は今のとおり、main への push の実行の数とし、組ごとの数ではない。
- ある組とスイートの秒が入力に 5 個に満たなければ、その行は、`--previous` の表の同じ行の値と、入力から求めた同じ a と s のほかの組の値のうち、最も大きいものとする。
  どれも無ければ、その行を書かずに、標準エラーにその組とスイートを書いて失敗する。
- 実装の時点の main の直近 20 回で、`--previous` に今の表を渡して、表を作り直す。

### 伸びたスイートと新しいスイート

- `--set ARCH CLOUD SUITE SECONDS [TABLE]` は、(ARCH, CLOUD, SUITE) の行を `max(10, ceil(2 × t))` にする（[root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)）。
- プルリクエストの CI は、x86_64 では一つのクラウドでしか走らない。
  そのため `--set` は、同じ ARCH と SUITE のほかの組の行も、今の表のその行と今の行の比 r（ほかの組の値 ÷ 指定した組の値）を使い、`max(その行の今の値, ceil(2 × t × r))` に改める。
  ほかの組の行が無ければ、指定した行だけを改める。
- 新しいスイートを足すプルリクエスト（0292 の「4. 表を改める規則」）は、CI が走った組の行をその秒から同じ式で求め、走らなかった組の行は同じ値とする。

### 文書

- 仕様書のスイートの時間の上限の節（`docs/specifications.md` の 969、974、977、985、991 行の付近）の、表の形、行が無いときの失敗、`--check`、`--set` の引数、`--fetch` の行を、組ごとの形に直し、`other` の扱いを書く。
- [調査の記録](../research/2026-12-03-suite-times-by-cloud.md) を残す。

### ステータスの記録

採択したら、次の ADR のステータスを次のとおりにする。

- [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)：今の要素を残したまま、次の要素を足す。
  `{"part":"実装すること の 1. 上限の表、2. 上限を超えたスイートを失敗にする、3. 表を作る、4. 表を改める規則","by":["docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md"],"kind":"replace"}` と、`{"part":"不変条件 の L3、L4","by":["docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md"],"kind":"replace"}`
- [root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)：`accepted` から `superseded [{"part":"実装すること","by":["docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md"],"kind":"replace"},{"part":"不変条件 の G1、G2","by":["docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md"],"kind":"replace"}]` にする。

## 実装しないこと

- 実行機のクラウドを選ぶこと（GitHub Actions の `runs-on` では選べない）。
- 中央値の 2 倍という式を変えること。
- CPU の型で上限を分けること。

## 不変条件

- I1: `suite-timeout.sh` が使う上限は、(`uname -m`, `runner-cloud.sh`, スイート) の行があればその行の値であり、無ければ同じアーキテクチャとスイートの行の最大である。どの組の行も無ければ、スイートを起動せずに失敗する。
- I2: `runner-cloud.sh` は、`aws`、`azure`、`other` のどれか一つだけを出す。
- I3: `suite-limits.sh --check` は、各スイートに三つの組の行がちょうど一つずつあり、ほかの行が無いときだけ通る。
- I4: `--fetch` が書く行のクラウドは、そのジョブのログの `Cloud:` の行が `AWS` なら `aws`、`Azure` なら `azure`、それ以外か行が無ければ `other` である。
- I5: 表を作るモードで、組とスイートの秒が 5 個以上なら、その行は中央値の 2 倍（0292 の L5）であり、5 個に満たなければ、`--previous` の行と同じアーキテクチャとスイートのほかの組の値の最大である。
- I6: `--set a c s t` の後の表は、(a, c, s) の行が `max(10, ceil(2 × t))` になり、同じ a と s のほかの組の行が `max(今の値, ceil(2 × t × r))` になることだけが前の表と違う。(a, c, s) の行が無ければ、表を変えずに失敗する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| x86_64、`RUNNER_CLOUD=aws`、(x86_64, aws, s) が 176 | 上限 176 | I1 |
| x86_64、`RUNNER_CLOUD=other`、(x86_64, aws, s) が 176、(x86_64, azure, s) が 280 | 上限 280 | I1 |
| x86_64、`RUNNER_CLOUD=azure`、(x86_64, azure, s) は無く、(x86_64, aws, s) が 176 | 上限 176 | I1 |
| s の行がどの組にも無い | 起動せずに失敗 | I1 |
| `RUNNER_CLOUD=gcp` | `other` | I2 |
| `sys_vendor` が無い | `other` | I2 |
| 一つのスイートの (x86_64, azure) の行が無い表 | `--check` が落ちる | I3 |
| (aarch64, aws) の行がある表 | `--check` が落ちる | I3 |
| `Cloud: Azure` のジョブのログ | 行のクラウドは `azure` | I4 |
| `Cloud:` の行が無いジョブのログ | 行のクラウドは `other`、表には使わない | I4 |
| ある組の秒が 4 個 | `--previous` とほかの組の最大 | I5 |
| ある組の秒が 5 個 | 中央値の 2 倍 | I5 |
| `--set x86_64 aws s 100`、(x86_64, azure, s) が 280 で (x86_64, aws, s) が 176 | aws は 200、azure は max(280, ceil(200 × 280 ÷ 176)) = 319 | I6 |

## 受けいれ条件

- A1: 実装のプルリクエストの CI で、AWS と Azure の x86_64 の実行機の `sys_vendor` の値と、`runner-cloud.sh` の出力を記録する。

## テスト設計

`scripts/ci/test.sh` に、`RUNNER_CLOUD` と小さい表で `suite-timeout.sh` を走らせるテストと、`runner-cloud.sh`、`--check`、`--fetch` の行の読み取り、表を作るモード、`--set` のテストを、`root ADR 0532 I1` から `I6` の名前で足す。
A1 は、実装のプルリクエストの CI の記録で確かめる。

## トレードオフ

上限の表の行が、スイートごとに二つから三つに増える。
その代わりに、速い AWS の実行機では上限が厳しいまま保たれ、遅くなったことに気づける。
遅い Azure の実行機では、テストを足していないのに上限を超えることがなくなる。

## 参考文献

- [root ADR 0292](0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)
- [root ADR 0301](0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)
- [調査の記録](../research/2026-12-03-suite-times-by-cloud.md)
