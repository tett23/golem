# ADR 0817: スクリプトを変えないプルリクエストでは `scripts-macos` を省く

Status: accepted-pending

## 文脈

`scripts-macos` は、シェルスクリプトを macOS の BSD の道具で確かめるジョブである（[root ADR 0079](0079-shell-tests-on-macos.md)）。
今は、文書だけの変更を除くすべてのプルリクエストで走る。
同時に動かせる macOS の実行機は少なく、同じアカウントのほかのリポジトリとも分け合うので、順番待ちが長い。

一方で、BSD の道具での違いは、主にスクリプトを変えたときに生まれる。
この ADR は、スクリプトに関わるファイルを変えないプルリクエストで、このジョブを省く。

## 調査した事項

時間と件数は [2026-12-25 の調査](../research/2026-12-25-ci-speed-investigation.md)、ジョブの中身はコミット `0e556463e` で確かめた。

- `scripts-macos` の実行の中央値は 489 秒で、順番待ちは最大 4726 秒だった。
  成功した全体の実行 63 回のうち 11 回で、最後に終わったジョブだった。
- 期間中に `scripts-macos` が落ちた 2 回は、どちらも `scripts-linux` も落ちた。
- 2026-12-11 から 12-25 までの変更 297 件のうち、ビルドが要るものは 244 件である。
  そのうち 96 件は、`scripts/`、`.github/`、`tools/` のどれも変えていない。
- [`scripts-macos`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/.github/workflows/ci.yml#L1507-L1523) は六本のテストを走らせる。
  `scripts/release/test.sh` は [`release-scripts`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/.github/workflows/ci.yml#L1476-L1500) が、残りの五本は [`scripts-linux`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/.github/workflows/ci.yml#L134-L176) が、Linux でも走らせる。
- macOS だけで走る項目は、`safari-versions` の 3 件である（[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)）。

### 手元で確かめたこと

`origin/main`（`0c25761af`）の木を macOS 27 に写し、CI と同じ `PATH` と `GOLEM_SCRIPT_TEST_SCOPE=macos` で六本を走らせた。

| テスト | 木の全体での件数 | 失敗 |
| --- | ---: | ---: |
| `scripts/ci/test.sh` | 1805 | 0 |
| `scripts/manual/test.sh` | 362 | 0 |
| `scripts/env-determinism/test.sh` | 47 | 0 |
| `scripts/release/test.sh` | 671 | 0 |
| `scripts/test.sh` | 229 | 0 |
| `scripts/visual/test.sh` | 190 | 0 |

次に、`scripts/`、`.github/`、`tools/` だけを残した木で走らせると、`scripts/env-determinism/test.sh` のほかの五本が落ちた。
したがって、テストは下の条件に無いファイル（`modules/`、`docs/`、`samples/`、`experiments/`、`licenses/` など）も読む。

### 見積もり

次の値は過去の記録からの計算で、CI では試していない。
この案だけを入れると、順番待ちを含む全体の中央値は 1322 秒から 1180 秒になる。
順番待ちが無いと置いた最長の経路は変わらない。
`main` への push では省かないので、90 パーセンタイルもほとんど変わらない。

## 実装すること

この ADR は、[root ADR 0814](0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md) を入れ、その後の 20 回がそろってから入れる。
[root ADR 0815](0815-share-emet-and-sofel-with-every-job-that-builds-golem.md) と [root ADR 0816](0816-skip-the-haskell-setup-when-ghc-is-cached.md) とは順を問わず、間を空けなくてよい。
測るものが手順の秒と件数で、互いに混ざらないからである。

### アルゴリズム（変更の分類）

- `scripts/ci/needs-script-tests.sh` を足す。
  `needs-build.sh` と同じく、`--null` を付けて NUL で区切ったパスを標準入力で受け、どれかが次に当たれば `true`、すべて外れれば `false` を書く。
  - `scripts/`、`.github/`、`tools/` の下のファイル
  - `mise.toml`
- 入力が空のとき、または読み取りの途中で終わったときは `true` を書く。
- 改名は、移動元と移動先の両方を調べる。

パスの集め方は [root ADR 0681](0681-docs-only-ci.md) と同じで、`changed-paths.sh` の出力を使う。

テストが読むほかのファイルは、条件に足さない。
その中身の誤りは、Linux で走る同じ項目が見つけるからである。
足せば、省けるプルリクエストがほとんど無くなる見込みである。
調査で数えた 96 件がこれらを変えていたかは、集計していない。
`experiments/ci-wait/` も今はテストが読むが、[root ADR 0814](0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md) が消すので、条件に関わらない。

### ジョブの条件

- `changes` に出力 `scripts` を足す。
  プルリクエストでは、ベース側にある判定のスクリプトを使って決める。
  ベース側にスクリプトが無いとき、比べられないとき、プルリクエスト以外のイベントのときは `true` とする。
- `scripts-macos` の `if` を、`build` と `scripts` の両方が `true` のときに走る形にする。
- `gate.sh` は、`changes` が成功し、`scripts` が明示の `false` のときに限り、`scripts-macos` の `skipped` を認める。
  文書だけの変更で省く今の条件も残す。
- `scripts/ci/test.sh` の、`scripts-macos` の `if` が `build` と同じ文字列であることを求める検査を、新しい `if` に直す。
- `README.md` の CI の節、`CONTRIBUTING.md`、`manual-dev/part2/11-ci-jobs.gm` を直す。

## ステータスの行

採択したら、次の ADR のステータスの行に、この ADR を記録する。

| ADR | 種類 | 変わる部分 |
| --- | --- | --- |
| [0079](0079-shell-tests-on-macos.md) | `replace` | `scripts-macos` を飛ばす条件 |
| [0681](0681-docs-only-ci.md) | `replace` | I2 のうち `scripts-macos` の実行の条件と、I3 で省略を認める条件 |

[root ADR 0395](0395-bring-the-pull-request-ci-under-five-minutes.md) は、`scripts-macos` を毎晩に移す案とやめる案を、順番待ちを除いた最長の経路が縮まないとして採らず、検査を減らさないと決めた。
この ADR は検査の項目を減らさないが、省いたプルリクエストでは、失敗に気づくのがマージの後になる。

同じ ADR は、テストの脚を毎晩に移す案も退けた。
省いたテストの失敗がマージの後に見つかり、壊れた `main` をほかのプルリクエストが元にするという、[root ADR 0291](0291-run-the-tests-of-every-package-on-every-change.md) の理由による。
この害は `scripts-macos` にもあるが、次の理由で小さいと見て受け入れる。

- 省くプルリクエストでも、macOS だけの 3 件を除く同じ項目が Linux で走る。
- 調査の期間に、`scripts-macos` だけが落ちた失敗は 0 件だった。
- 毎晩ではなく `main` への push のたびに走るので、壊した変更がすぐに分かる。

## 実装しないこと

- `main` への push で `scripts-macos` を省くこと。
- 六本のテストの中身と、`GOLEM_SCRIPT_TEST_SCOPE` の分担を変えること（[root ADR 0748](0748-zero-test-skips-and-macos-scripts-split.md)）。
- `scripts-linux` と `release-scripts` の条件を変えること。

## 不変条件

- I1: プルリクエストで上のパスのどれかが変われば、`scripts` は `true` である。
- I2: プルリクエスト以外のイベントと、判定できないときは、`scripts` は `true` である。
- I3: プルリクエストの判定は、ベース側のスクリプトだけで決まり、そのプルリクエストが変えた判定のスクリプトによらない。
- I4: `scripts` が `false` でなく、文書だけの変更でもないとき、`scripts-macos` の `skipped` で `gate.sh` は失敗する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `modules/` だけの変更 | `false` | なし |
| `modules/` と `scripts/ci/test.sh` の変更 | `true` | I1 |
| `scripts/a.sh` から `modules/a.sh` への改名 | `true` | I1 |
| `mise.toml` だけの変更 | `true` | I1 |
| `scripts-old/a.sh` だけの変更 | `false` | なし |
| 空の入力、読み取りの途中で終わった入力 | `true` | I2 |
| `main` への push で `modules/` だけの変更 | `true` | I2 |
| 判定のスクリプトを `false` しか返さない形に変えるプルリクエスト | `true` | I1、I3 |
| `scripts=false` で `scripts-macos` が `skipped` | `gate.sh` が成功 | I4 |
| `scripts=true` か空で `scripts-macos` が `skipped` | `gate.sh` が失敗 | I4 |
| `scripts=false` で `scripts-macos` が `failure` | `gate.sh` が失敗 | I4 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: 実装の後、スクリプトを変えないプルリクエストの `scripts-macos` が省かれ、`ci` が成功する。
- A3: 下の「導入後に測ること」の記録がある。

A3 は結果を待たずに `accepted` にし、issue で追う（[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。

## 導入後に測ること

導入から 30 日のあいだの `main` への push で、`scripts-linux` と `release-scripts` が通り、`scripts-macos` だけが落ちた実行を集める。
再実行で通ったものは除き、原因のプルリクエストが `scripts-macos` を省いていたものを、実行の数ではなく、原因のプルリクエストの数で数える。
2 件以上あれば、「スクリプトを変えなければ macOS だけの失敗はほとんど起きない」という前提が誤りである。
そのときは、省く条件をやめて元に戻す ADR を書く。
1 件なら、原因のパスを条件に足す ADR を書く。

あわせて、同じ 30 日にビルドが要ったプルリクエストのうち、省いた割合を記録する。
調査の割合は 244 件中 96 件（39%）である。
20% に満たなければ、見積もりは誤りとして `docs/ci-timings/` に記録する。
省くことの害は増えないので、その場合も条件は残す。

## テスト設計

- 分類と `gate.sh` の各行を `scripts/ci/test.sh` に置き、名前を `root ADR 0817 I<番号>: ` で始める。
- I3 は、偽のリポジトリで、ベースと先頭の判定のスクリプトが違う場合を作って確かめる。

## トレードオフ

- テストには、見本や文書を含む木の全体を読む項目がある。
  そのため、スクリプトを変えないプルリクエストでも、BSD の道具だけで落ちる失敗を作ることはできる。
  気づくのは `main` への push のときで、それまでは `main` が壊れた状態になる。
- 省く条件がもう一つ増え、`changes` と `gate.sh` が複雑になる。
- 順番待ちを含まない予算（[root ADR 0392](0392-budget-the-pull-request-ci-at-five-minutes.md)）には、この変更の利点は現れない。

## 参考文献

- [2026-12-25 の CI の調査](../research/2026-12-25-ci-speed-investigation.md)
