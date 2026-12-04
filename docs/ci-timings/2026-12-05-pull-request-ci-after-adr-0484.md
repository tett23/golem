# 文法の証明を夜間に移した後のプルリクエスト CI の時間（2026-12-05）

[root ADR 0484](../adr/0484-run-the-grammar-proof-only-at-night.md) の A1 として、文法の証明を夜間に移した後のプルリクエスト CI を、[root ADR 0472](../adr/0472-count-reusable-workflows-in-ci-timing.md) の方法で測った。
最も長い道の中央値は 556.5 秒で、予算 300 秒を 256.5 秒超えた。
[root ADR 0481 後の 20 回の計測](2026-12-01-pull-request-ci-after-adr-0481.md) の中央値は 1914.5 秒だった。

## 入力と再現方法

[root ADR 0536](../adr/0536-shorten-the-rest-b-ci-critical-path.md) の [PR #1448](https://github.com/tett23/golem/pull/1448) の変更前の計測で保存した、成功した直近 20 回のプルリクエストの CI を使った。
対象の changes ジョブの開始時刻は、2026-12-03T10:08:21Z から 2026-12-03T23:46:24Z までである。
どの回も初回の実行で `ci` が成功し、`build` の 12 脚がすべて実行されて成功した。

20 回の changes ジョブのログにある `workflow_revision` の値を、その時点の計測記録と照合した。
どの実行も、ログが示す `refs/remotes/pull/番号/merge` の版を使った。
すべての版について、`git merge-base --is-ancestor` で [PR #1265 のマージコミット](https://github.com/tett23/golem/commit/1e9340390) を祖先に持つことを確かめた。

[保存した入力](2026-12-05-pull-request-ci-after-adr-0484/) に、ジョブの開始と終了の時刻、実行した版、根拠の changes ジョブ ID を収めた。
`workflow_files` に、その版の `ci.yml` とローカルの呼び出し先を収めた。
保存した入力から、次のコマンドで 20 回の秒と中央値を再現できる。

```sh
sh scripts/ci/ci-critical-path.sh docs/ci-timings/2026-12-05-pull-request-ci-after-adr-0484/*.json
```

各回の経路には、`ci-critical-path.sh --graph` の依存関係を使った。
matrix では最も長く実行された脚の時間を取り、各ジョブに、依存先までの通算時間が最大の経路をつないだ。
依存経路の版をそろえて求めた時間は、保存した入力から再計測した時間と全 20 回で一致した。
表の経路には、計測で 0 秒の節点を省き、実際に時間を足したジョブの名前を並べた。

## 結果

| 実行 | 実行した版 | 秒 | 最も長い道を通るジョブ |
| --- | --- | ---: | --- |
| [47230384405](https://github.com/tett23/golem/actions/runs/47230384405) | `65b582a1ec1cbf1182d89bf89b6b0d0da2623762` | 588 | `changes` → `parser-fmt-proofs / prove (eval/Eval)` → `ci` |
| [47221063975](https://github.com/tett23/golem/actions/runs/47221063975) | `31aa1b36e11273ae717fc8c6ba4f3fb8df7bd06b` | 547 | `changes` → `parser-fmt-proofs / prove (tables/Table)` → `ci` |
| [47219440358](https://github.com/tett23/golem/actions/runs/47219440358) | `b8c7308e109e8a6bc3b8b579800acd5beb81b25b` | 460 | `changes` → `parser-fmt-proofs / prove (tables/Table)` → `ci` |
| [47175979275](https://github.com/tett23/golem/actions/runs/47175979275) | `37dcf8ae3182e65d88181efb71b527f9451f4f16` | 557 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `sample-papers` → `ci` |
| [47145214541](https://github.com/tett23/golem/actions/runs/47145214541) | `f5ca08c626e67bb48af5552622ea00f4d825425b` | 556 | `changes` → `parser-fmt-proofs / prove (eval/Eval)` → `ci` |
| [47116242485](https://github.com/tett23/golem/actions/runs/47116242485) | `2697e2031ecd5592210b41b23dd2471755a8d3f9` | 703 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (arguments)` → `ci` |
| [47112737948](https://github.com/tett23/golem/actions/runs/47112737948) | `38207f856a78684bce7ec4cd9e67e993ea9bc3aa` | 723 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (manuscripts)` → `ci` |
| [47111401633](https://github.com/tett23/golem/actions/runs/47111401633) | `22934214c380bdec96221a4af13b674b1fe9b73e` | 539 | `changes` → `parser-fmt-proofs / prove (tables/Table)` → `ci` |
| [47106825131](https://github.com/tett23/golem/actions/runs/47106825131) | `0b0f8015f09cf8fcdb15f6b70064f9fa646dacb4` | 617 | `changes` → `parser-fmt-proofs / prove (eval/Eval)` → `ci` |
| [47102330382](https://github.com/tett23/golem/actions/runs/47102330382) | `83c1413c43032dcbe300e0a6ec167ba23200c24d` | 495 | `changes` → `parser-fmt-proofs / prove (tables/Table)` → `ci` |
| [47100202366](https://github.com/tett23/golem/actions/runs/47100202366) | `920559fc38afab4a69f4c2e2dba71b6eb67e771b` | 602 | `changes` → `parser-fmt-proofs / prove (eval/Eval)` → `ci` |
| [47099465002](https://github.com/tett23/golem/actions/runs/47099465002) | `2feff81b839b3105ad32467fc94e237f3c6e1bc6` | 522 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (arguments)` → `ci` |
| [47097694175](https://github.com/tett23/golem/actions/runs/47097694175) | `da1a66bb515b500517447847892d061f32dcdff8` | 598 | `changes` → `parser-fmt-proofs / prove (eval/Eval)` → `ci` |
| [47096214004](https://github.com/tett23/golem/actions/runs/47096214004) | `de1285c2e410c36659b826f2e86d5bc624d7f7ff` | 646 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (arguments)` → `ci` |
| [47093791223](https://github.com/tett23/golem/actions/runs/47093791223) | `ca44dd9d3817073b5728c568d9d98717975ea548` | 598 | `changes` → `parser-fmt-proofs / prove (eval/Eval)` → `ci` |
| [47092443251](https://github.com/tett23/golem/actions/runs/47092443251) | `6d357ed4c7bd57bf03605ec4777b43723b90ed83` | 501 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (manuscripts)` → `ci` |
| [47091279180](https://github.com/tett23/golem/actions/runs/47091279180) | `11769cf544a293805900aae25c003a6425a4adc6` | 523 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (arguments)` → `ci` |
| [47090205898](https://github.com/tett23/golem/actions/runs/47090205898) | `b3c67c30c6245f9819f7050b9b27fa964c7f5e04` | 495 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (manuscripts)` → `ci` |
| [47087583004](https://github.com/tett23/golem/actions/runs/47087583004) | `aaf08fae3dddb5dc4c92122652b2c9690d94b913` | 588 | `changes` → `parser-fmt-proofs / prove (tables/Table)` → `ci` |
| [47083035644](https://github.com/tett23/golem/actions/runs/47083035644) | `1d7b53ca9fdca8cb38a5c06749bdd13c32593db3` | 525 | `changes` → `build (ubuntu-24.04-arm, tests-rest-b)` → `parser-fmt-manuscripts (arguments)` → `ci` |

最も長い道は 460 秒から 723 秒で、20 回とも 300 秒を超えた。
11 回は `parser-fmt-proofs` を通った。
そのうち 6 回は `prove (eval/Eval)`、5 回は `prove (tables/Table)` を通った。
残り 9 回は `build (ubuntu-24.04-arm, tests-rest-b)` を通った。
20 回とも `prove (grammar)` は実行されなかった。

A2 の夜間実行 [46910914635](https://github.com/tett23/golem/actions/runs/46910914635) と手動実行 [46458516948](https://github.com/tett23/golem/actions/runs/46458516948) は、いずれも `prove (grammar)` を含む四つのモデルが通った。
