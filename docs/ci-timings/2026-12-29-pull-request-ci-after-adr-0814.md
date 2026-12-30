# 成果物を作る脚を分けた後のプルリクエスト CI の時間（2026-12-29）

[root ADR 0814](../adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md) の A4 として、成果物を作る脚を `build-outputs` に分けた後のプルリクエスト CI を測った。
最も長い道の中央値は 684.5 秒だった。
ADR の表の「850 秒以下」に当たるので、見積もりと合うと判断し、次の ADR の実装に進む。
予算の 300 秒は、まだ 384.5 秒超えている。

## 入力と再現方法

後の値には、[PR #1862](https://github.com/tett23/golem/pull/1862) を 2026-12-25T19:16:05Z にマージした後の、成功したプルリクエストの CI 20 回を使った。
文書だけを変えて `build` を省いた実行は、`scripts/ci/ci-critical-path.sh` の決まりのとおり除いた。
前の値には、同じ決まりで選んだ、マージの直前の 20 回を使った。

前の 20 回には、PR #1862 自身の実行 [51830746135](https://github.com/tett23/golem/actions/runs/51830746135) が入っている。
この実行だけは、前の表の中で、分けた後のワークフローで動いた。

[保存した入力](2026-12-29-pull-request-ci-after-adr-0814/) に、ジョブの開始と終了の時刻、実行した版、その版の `ci.yml` とローカルの呼び出し先を収めた。
次のコマンドで、秒と中央値を再現できる。

```sh
sh scripts/ci/ci-critical-path.sh docs/ci-timings/2026-12-29-pull-request-ci-after-adr-0814/after/*.json
sh scripts/ci/ci-critical-path.sh docs/ci-timings/2026-12-29-pull-request-ci-after-adr-0814/before/*.json
```

「秒」は、順番待ちを除いた最も長い道の時間である。
「順番待ちを含む秒」は、`changes` の開始から最後のジョブの終了までの時間で、判定には使わない。
経路には、実際に時間を足したジョブだけを、脚の名前と秒をつけて並べた。

## 結果

| | 前の 20 回 | 後の 20 回 |
| --- | ---: | ---: |
| 最も長い道の中央値 | 1678 秒 | 684.5 秒 |
| 最も長い道の幅 | 669〜3281 秒 | 637〜1588 秒 |
| 順番待ちを含む時間の中央値 | 3380.5 秒 | 1567.5 秒 |

前の値は混み具合で動くので、前後の差は効果の大きさを示さない。

### 後の 20 回

| 実行 | 実行した版 | 秒 | 順番待ちを含む秒 | 最も長い道を通るジョブと秒 |
| --- | --- | ---: | ---: | --- |
| [51843736236](https://github.com/tett23/golem/actions/runs/51843736236) | `2f891928e` | 647 | 1417 | changes 27 → native-deps (ubuntu-24.04) 169 → build (ubuntu-24.04-arm, tests-rest-d) 421 → ci 30 |
| [51844371563](https://github.com/tett23/golem/actions/runs/51844371563) | `e45f7feb5` | 658 | 2292 | changes 39 → native-deps (ubuntu-24.04-arm) 171 → build-outputs (ubuntu-24.04, outputs-checks) 330 → verapdf 89 → ci 29 |
| [51857665207](https://github.com/tett23/golem/actions/runs/51857665207) | `faca2571e` | 722 | 1162 | changes 29 → native-deps (ubuntu-24.04) 142 → build (ubuntu-24.04, tests-rest-d) 512 → ci 39 |
| [51871957193](https://github.com/tett23/golem/actions/runs/51871957193) | `ab13ef89b` | 998 | 1718 | changes 32 → native-deps (ubuntu-24.04-arm) 180 → build (ubuntu-24.04, tests-driver-a) 736 → ci 50 |
| [51885142444](https://github.com/tett23/golem/actions/runs/51885142444) | `3c5856407` | 1299 | 1942 | changes 38 → wasm 1197 → wasm-compare 20 → ci 44 |
| [51886709844](https://github.com/tett23/golem/actions/runs/51886709844) | `2848339ad` | 683 | 2758 | changes 36 → native-deps (ubuntu-24.04) 171 → build (ubuntu-24.04, tests-rest-d) 432 → ci 44 |
| [51889632070](https://github.com/tett23/golem/actions/runs/51889632070) | `9779d97df` | 718 | 2925 | changes 46 → native-deps (ubuntu-24.04-arm) 181 → build (ubuntu-24.04, tests-driver-b) 460 → ci 31 |
| [51891335278](https://github.com/tett23/golem/actions/runs/51891335278) | `0eb32cf54` | 1154 | 3525 | changes 39 → wasm 1034 → wasm-compare 15 → ci 66 |
| [51894570583](https://github.com/tett23/golem/actions/runs/51894570583) | `80a286c58` | 814 | 1739 | changes 37 → native-deps (ubuntu-24.04) 176 → build-outputs (ubuntu-24.04, outputs) 332 → wasm-compare 232 → ci 37 |
| [51901654004](https://github.com/tett23/golem/actions/runs/51901654004) | `c63a5c7f4` | 809 | 815 | changes 38 → wasm 694 → wasm-compare 12 → ci 65 |
| [51927292118](https://github.com/tett23/golem/actions/runs/51927292118) | `9ea496556` | 668 | 677 | changes 28 → native-deps (ubuntu-24.04-arm) 182 → build (ubuntu-24.04, tests-rest-d) 428 → ci 30 |
| [51931060495](https://github.com/tett23/golem/actions/runs/51931060495) | `3a70028fc` | 637 | 705 | changes 33 → native-deps (ubuntu-24.04-arm) 174 → build-outputs (ubuntu-24.04, outputs-checks) 324 → verapdf 71 → ci 35 |
| [51934390574](https://github.com/tett23/golem/actions/runs/51934390574) | `e8d7d1bbd` | 661 | 671 | changes 37 → native-deps (ubuntu-24.04-arm) 181 → build-outputs (ubuntu-24.04, outputs-checks) 330 → verapdf 88 → ci 25 |
| [51940650092](https://github.com/tett23/golem/actions/runs/51940650092) | `3aff194ac` | 680 | 686 | changes 32 → native-deps (ubuntu-24.04) 178 → build (ubuntu-24.04, tests-rest-d) 443 → ci 27 |
| [51942588957](https://github.com/tett23/golem/actions/runs/51942588957) | `594eeb297` | 770 | 782 | changes 28 → native-deps (ubuntu-24.04-arm) 163 → build-outputs (ubuntu-24.04, outputs-checks) 455 → parser-fmt-manuscripts (arguments) 80 → ci 44 |
| [51991998237](https://github.com/tett23/golem/actions/runs/51991998237) | `05b0f1421` | 674 | 1157 | changes 37 → native-deps (ubuntu-24.04) 176 → build-outputs (ubuntu-24.04, outputs-checks) 348 → verapdf 75 → ci 38 |
| [52435920769](https://github.com/tett23/golem/actions/runs/52435920769) | `d39119f6d` | 662 | 677 | changes 31 → native-deps (ubuntu-24.04-arm) 166 → build-outputs (ubuntu-24.04, outputs-checks) 344 → parser-fmt-manuscripts (arguments) 93 → ci 28 |
| [52440221564](https://github.com/tett23/golem/actions/runs/52440221564) | `76d097300` | 686 | 2407 | changes 30 → native-deps (ubuntu-24.04) 182 → build (ubuntu-24.04, tests-driver-b) 437 → ci 37 |
| [52442154397](https://github.com/tett23/golem/actions/runs/52442154397) | `0663202ca` | 676 | 2616 | changes 33 → native-deps (ubuntu-24.04-arm) 169 → build (ubuntu-24.04, tests-driver-b) 443 → ci 31 |
| [52442501093](https://github.com/tett23/golem/actions/runs/52442501093) | `b97d258ce` | 1588 | 1720 | changes 37 → native-deps (ubuntu-24.04-arm) 185 → build (ubuntu-24.04, tests-driver-a) 1302 → ci 64 |

850 秒を超えた実行は 4 回ある。
二回は `wasm`（1197 秒と 1034 秒）、残りの二回は `build (ubuntu-24.04, tests-driver-a)`（736 秒と 1302 秒）が最も長い道に入った。
どちらのジョブも、ほかの多くの実行では最も長い道に入らない。
この四回で時間が延びた理由は調べていない。

### 前の 20 回

| 実行 | 実行した版 | 秒 | 順番待ちを含む秒 | 最も長い道を通るジョブと秒 |
| --- | --- | ---: | ---: | --- |
| [51753785004](https://github.com/tett23/golem/actions/runs/51753785004) | `c88f3f120` | 2598 | 6493 | changes 807 → wasm 1749 → ci 42 |
| [51753876420](https://github.com/tett23/golem/actions/runs/51753876420) | `2f228e834` | 1604 | 2949 | changes 32 → verapdf 1545 → ci 27 |
| [51761403615](https://github.com/tett23/golem/actions/runs/51761403615) | `1e1cad1d5` | 1644 | 4486 | changes 43 → visual 1563 → ci 38 |
| [51761472963](https://github.com/tett23/golem/actions/runs/51761472963) | `386c08f99` | 1342 | 2664 | changes 39 → wasm 1247 → ci 56 |
| [51767791607](https://github.com/tett23/golem/actions/runs/51767791607) | `192cb9ed8` | 1414 | 4271 | changes 35 → visual 1344 → ci 35 |
| [51777731013](https://github.com/tett23/golem/actions/runs/51777731013) | `2015da9f1` | 1464 | 2782 | changes 37 → editors-lsp 1395 → ci 32 |
| [51778318151](https://github.com/tett23/golem/actions/runs/51778318151) | `c6d0ea319` | 1217 | 3227 | changes 41 → visual 1140 → ci 36 |
| [51778370157](https://github.com/tett23/golem/actions/runs/51778370157) | `8ad0cad4c` | 2079 | 3810 | changes 34 → visual 1997 → ci 48 |
| [51781297665](https://github.com/tett23/golem/actions/runs/51781297665) | `4945f1e96` | 2323 | 3877 | changes 35 → wasm 2261 → ci 27 |
| [51781462530](https://github.com/tett23/golem/actions/runs/51781462530) | `539982a17` | 1772 | 3161 | changes 35 → wasm 1710 → ci 27 |
| [51784037515](https://github.com/tett23/golem/actions/runs/51784037515) | `2ec2bd110` | 1984 | 4522 | changes 41 → wasm 1914 → ci 29 |
| [51793672635](https://github.com/tett23/golem/actions/runs/51793672635) | `79e52561d` | 1226 | 2509 | changes 33 → editors-lsp 1158 → ci 35 |
| [51798097594](https://github.com/tett23/golem/actions/runs/51798097594) | `0c19eb4e5` | 1010 | 2603 | changes 31 → native-deps (ubuntu-24.04-arm) 182 → build (ubuntu-24.04, tests-rest-d) 682 → parser-fmt-manuscripts (arguments) 76 → ci 39 |
| [51799260145](https://github.com/tett23/golem/actions/runs/51799260145) | `2c43f81fd` | 3275 | 4488 | changes 32 → visual 3196 → ci 47 |
| [51799290932](https://github.com/tett23/golem/actions/runs/51799290932) | `1bb9a355f` | 3281 | 4194 | changes 38 → verapdf 3215 → ci 28 |
| [51799366930](https://github.com/tett23/golem/actions/runs/51799366930) | `cc1304292` | 2853 | 4158 | changes 35 → editors-lsp 2768 → ci 50 |
| [51803363970](https://github.com/tett23/golem/actions/runs/51803363970) | `13338d71b` | 1069 | 3534 | changes 32 → verapdf 1003 → ci 34 |
| [51814058326](https://github.com/tett23/golem/actions/runs/51814058326) | `ea4fe8cb3` | 1712 | 2527 | changes 37 → wasm 1609 → ci 66 |
| [51830746135](https://github.com/tett23/golem/actions/runs/51830746135) | `6dc4427ca` | 669 | 2054 | changes 27 → native-deps (ubuntu-24.04-arm) 168 → build-outputs (ubuntu-24.04, outputs-checks) 344 → verapdf 76 → ci 54 |
| [51831047260](https://github.com/tett23/golem/actions/runs/51831047260) | `9b3d9dc0a` | 1720 | 2853 | changes 701 → wasm 971 → ci 48 |
