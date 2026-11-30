# rest のスイートを直列にした後のプルリクエストの CI の時間（2026-12-01）

[root ADR 0457](../adr/0457-split-the-tests-rest-runner-in-two.md) の A1 に従い、tests-rest の脚を分けた後のプルリクエストの CI の時間を、[root ADR 0472](../adr/0472-count-reusable-workflows-in-ci-timing.md) の方法で測った。
対象は、[root ADR 0481](../adr/0481-run-rest-test-suites-one-at-a-time.md) を実装した後の、`build` を省かなかった成功した直近 20 回である。
中央値は 1914.5 秒で、予算 300 秒を 1614.5 秒超える。
予算の値は変えていない。

## 入力と再現方法

2026-12-01 に、`scripts/ci/ci-critical-path.sh` を引数なしで動かし、GitHub の API から直近 20 回を読んだ。
20 回の作成時刻は 2026-11-28T11:26:48Z から 2026-11-29T05:21:29Z である。
[今回の入力](2026-12-01-pull-request-ci-after-adr-0481/) は、ジョブの時刻、実行のメタデータ、実行した版（`workflow_revision`）、照合に使った changes ジョブの ID（`workflow_revision_job`）を持つ。
`workflow_files` には、実行した版の `ci.yml` と、そこから呼ぶ `parser-fmt-proofs.yml` の内容を保存した。
このため、一時的なマージコミットを後で取得できなくても、保存した入力だけで再計測できる。

```sh
sh scripts/ci/ci-critical-path.sh docs/ci-timings/2026-12-01-pull-request-ci-after-adr-0481/*.json
```

保存した入力からの再計測は、API から読んだ計測と 20 回すべての秒と中央値が一致した。
20 回の実行した版は、どれも `git rev-parse --verify` で 40 桁のハッシュと一致した。
また、どの版も、0481 を実装したコミット [6fdf8d3d0d68b33595dc36cd4bce4b4236124c7a](https://github.com/tett23/golem/commit/6fdf8d3d0d68b33595dc36cd4bce4b4236124c7a) を祖先に持つ（`git merge-base --is-ancestor`）。
どの版の `scripts/ci/test-suites.sh` も、tests-rest-a のスイートを golem-emet-test、golem-parser-test、golem-typeset-test としている。

## 結果

表の「最長の証明」は、再利用ワークフロー `parser-fmt-proofs` のジョブのうち最も長いものの秒である。
「最長の build の脚」は、`build` の matrix の脚のうち最も長いものの秒と脚である。
ランナーを待った時間は数えていない。

| 実行 | 実行した版 | 最も長い道の秒 | 最長の証明の秒 | 最長の build の脚の秒 |
| --- | --- | --- | --- | --- |
| [46228798896](https://github.com/tett23/golem/actions/runs/46228798896) | `ac0105a8534abc9ba4a4095c3824a0e99299e685` | 3346 | 3280 | 406（ubuntu-24.04, tests-rest-b） |
| [46214859820](https://github.com/tett23/golem/actions/runs/46214859820) | `123f92f6bd740e70db8a3ee58f0ab79ac8f21d92` | 2480 | 2438 | 361（ubuntu-24.04-arm, tests-rest-b） |
| [46205863160](https://github.com/tett23/golem/actions/runs/46205863160) | `1f420df4b0ecdf55e893737c84f7e4fccdf73e5a` | 1977 | 1907 | 362（ubuntu-24.04-arm, tests-rest-b） |
| [46200564317](https://github.com/tett23/golem/actions/runs/46200564317) | `3baf4d5b92a27f4060d7d242439b7cc0b26235e4` | 2323 | 2282 | 345（ubuntu-24.04-arm, tests-rest-b） |
| [46195508118](https://github.com/tett23/golem/actions/runs/46195508118) | `e24b313aa50d763cd7c3372140cac78d22a0d432` | 2245 | 2182 | 358（ubuntu-24.04-arm, tests-rest-b） |
| [46186599047](https://github.com/tett23/golem/actions/runs/46186599047) | `eeaa62319117e979104e3e4cadc19034fc97502d` | 2161 | 2115 | 345（ubuntu-24.04-arm, tests-rest-b） |
| [46181635526](https://github.com/tett23/golem/actions/runs/46181635526) | `60fd98a682feefc9b2699ce1a79f057928b4cfeb` | 1806 | 1760 | 349（ubuntu-24.04-arm, tests-rest-b） |
| [46175030546](https://github.com/tett23/golem/actions/runs/46175030546) | `020819448ce4b9cb553f7a78c2c396c682dc1ef5` | 2143 | 2096 | 403（ubuntu-24.04, tests-rest-b） |
| [46168086249](https://github.com/tett23/golem/actions/runs/46168086249) | `482e6c04fb5b5435ad4c29bc30e1e5e0f1d8a529` | 2117 | 2060 | 415（ubuntu-24.04, tests-rest-b） |
| [46163020943](https://github.com/tett23/golem/actions/runs/46163020943) | `0a14d34c206779fdd4b6e847567768d61f7f08ea` | 1956 | 1903 | 356（ubuntu-24.04-arm, tests-rest-b） |
| [46161063326](https://github.com/tett23/golem/actions/runs/46161063326) | `8644f8984f71da4a6d36cf11ca0454271d435271` | 992 | 923 | 399（ubuntu-24.04-arm, tests-rest-b） |
| [46161061346](https://github.com/tett23/golem/actions/runs/46161061346) | `d6088d0a74bd641128a428c8c2dd90277eb98144` | 999 | 949 | 414（ubuntu-24.04-arm, tests-rest-b） |
| [46153615734](https://github.com/tett23/golem/actions/runs/46153615734) | `a3794229d3ae350863b4a9bab1687416c8d1a0d6` | 1966 | 1925 | 354（ubuntu-24.04, tests-rest-b） |
| [46145141465](https://github.com/tett23/golem/actions/runs/46145141465) | `3b5b626a9d711b68b1a12d6f6f63f16ffc80466f` | 1873 | 1834 | 366（ubuntu-24.04-arm, tests-rest-b） |
| [46142713608](https://github.com/tett23/golem/actions/runs/46142713608) | `328dc3d636b970fdd8a5d972c133b6b42995a805` | 1412 | 1349 | 355（ubuntu-24.04-arm, tests-rest-b） |
| [46142155949](https://github.com/tett23/golem/actions/runs/46142155949) | `17531b8e39b7616b26ab166aaa11da46cfc759c3` | 1861 | 1815 | 351（ubuntu-24.04-arm, tests-rest-b） |
| [46139921170](https://github.com/tett23/golem/actions/runs/46139921170) | `70cef78554f77854f89de946ce89d14899917d07` | 936 | 870 | 366（ubuntu-24.04-arm, tests-rest-b） |
| [46139921047](https://github.com/tett23/golem/actions/runs/46139921047) | `ecc6efcbba2be58ccc99320565f2ce9534185c86` | 1405 | 1336 | 693（ubuntu-24.04, tests-rest-b） |
| [46139920286](https://github.com/tett23/golem/actions/runs/46139920286) | `d0f04a61e7a968440ca2c3279c269387a8a9e31d` | 928 | 888 | 415（ubuntu-24.04, tests-rest-b） |
| [46139919961](https://github.com/tett23/golem/actions/runs/46139919961) | `55b087107e32fb859e45cf33722cc1c992d6fcbf` | 998 | 931 | 424（ubuntu-24.04, tests-rest-b） |

20 回の最も長い道の秒は 928 から 3346 で、中央値は 1914.5 秒である。
最長の証明は、20 回すべてで `parser-fmt-proofs / prove (grammar)` だった。
その秒は 870 から 3280 で、中央値は 1868.5 秒である。
最も長い道の秒は、どの回も最長の証明の秒より 39 から 70 秒長いだけである。
一方、最長の build の脚の秒は、どの回も最長の証明の秒の 6 割に満たない。
このため、20 回すべてで、最も長い道は文法の証明のジョブを通ると読める。

最長の build の脚は、20 回すべてで tests-rest-b だった。
その秒は 345 から 693 で、中央値は 364 秒である。
したがって、証明のジョブを除いても、20 回すべてで、この脚だけで予算の 300 秒を超える。

## 前の計測との比べ

[0472 の訂正した計測](2026-11-27-ci-critical-path-at-execution-revisions.md) は、0457 の実装の直後の 20 回で中央値 864 秒だった。
今回の中央値は、それより 1050.5 秒長い。
その 20 回のうち証明のジョブのあった 12 回の最長の証明は 743 秒から 1197 秒だった（[root ADR 0472](../adr/0472-count-reusable-workflows-in-ci-timing.md) の調査）。
今回は 20 回すべてに証明のジョブがあり、最長の証明は 870 秒から 3280 秒だった。
証明のジョブが長くなった原因は、この記録では調べていない（未確認）。

## 残る予算超過

0457 の A1 の条件（中央値が 300 秒以下）は満たしていない。
予算の値、検査を走らせるイベント、証明の範囲は変更していない。
0457 の「測る」の節のとおり、最も長い道を短くする次の手は、新しい ADR で決める。
その候補は、文法の証明のジョブを短くするか最も長い道から外すことと、tests-rest-b の脚を短くすることである。
