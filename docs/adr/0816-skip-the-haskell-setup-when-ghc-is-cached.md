# ADR 0816: GHC と cabal がキャッシュから戻ったとき、`haskell-actions/setup` を飛ばす

Status: accepted-pending

## 文脈

CI は GHC をキャッシュから戻しているのに、外のサーバーの不調で落ちることがある。
GHC が戻った後も `haskell-actions/setup` が ghcup を呼び、ghcup がネットワークからメタデータを取るためである。

[root ADR 0009](0009-ci-speed.md) は、GHC が戻れば setup はほとんど何もしないと見て、この手順を毎回走らせる形にした。
この ADR は、要るものがすべてキャッシュから戻ったとき、setup を走らせない形に変える。

## 調査した事項

失敗の記録は [2026-12-25 の調査](../research/2026-12-25-ci-speed-investigation.md) による。

- 変更と関係のない失敗 8 回のうち 3 回が、ghcup のメタデータの取得の 503 だった。
  三つとも、GHC はキャッシュから戻っていた。
- `windows.yml` も、同じ取得の失敗で 3 回落ちた。

`ci.yml` が使う setup の v2.13.1 では、GHC の有無によらず ghcup が動く。

- [`setup-haskell.ts`](https://github.com/haskell-actions/setup/blob/9f3ac506801e8cf9661c4418b85eac599d33e426/src/setup-haskell.ts) は、はじめに配布の経路を足す `addGhcupReleaseChannel` を呼ぶ。
- 続いて [`installer.ts`](https://github.com/haskell-actions/setup/blob/9f3ac506801e8cf9661c4418b85eac599d33e426/src/installer.ts) の `resetTool` が `ghcup unset` を、`isInstalled` が `ghcup whereis` と `ghcup set` を呼ぶ。
- setup は、ghcup の実行ファイルの置き場所と `~/.cabal/bin` を `PATH` に足し、cabal の設定に `store-dir` を書く。

GHC のキャッシュのキーは二種類ある。

- `-slim` の付くキーは、`ci.yml` の `build` と `cache-dist`、`wasm-tests.yml`、`debug-rts-nightly.yml`、`parser-fmt-proofs.yml` が使う。
  後の三つは戻すだけで、保存しない。
- `parser-fmt-proofs.yml` が戻すのは、モデル `tables/Table` と `eval/Eval` の脚だけである。
  版は `env` に置かず、`9.10.3` と `3.18.2.0` を手順に直に書いている。
- `-slim` の付かないキーは、`budget.yml`、`enum.yml`、`race.yml` が使う。

2026-12-25 の API の応答では、`-slim` のキャッシュは x86-64 が 153,439,424 バイト、arm64 が 157,753,284 バイトで、リポジトリの合計は 8,449,715,616 バイトだった。

手元の macOS の cabal 3.18.2.0 で、`CABAL_DIR` を渡して `cabal user-config init` を走らせた。
その後の `cabal path` は、設定、取得したパッケージ、store の場所として、それぞれ `$CABAL_DIR` の下の `config`、`packages`、`store` を返した。
Linux の実行機では確かめていない。
この cabal の実行ファイルは 102,164,600 バイトで、gzip で縮めると 21,351,730 バイトだった。
Linux の実行ファイルの大きさは確かめていない。

### 見積もり

1 ジョブあたり 5〜8 秒短くなる見込みである。
これは過去の記録からの計算で、CI では試していない。

## 実装すること

この ADR は、[root ADR 0814](0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md) を入れ、その後の 20 回がそろってから入れる。
[root ADR 0815](0815-share-emet-and-sofel-with-every-job-that-builds-golem.md) と [root ADR 0817](0817-run-the-macos-script-tests-only-for-script-changes.md) とは順を問わず、間を空けなくてよい。
測るものが手順の秒と件数で、互いに混ざらないからである。

### cabal を GHC と同じキャッシュに入れる

- `ci.yml` の `build`、`build-outputs`（[root ADR 0814](0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）、`cache-dist` で、GHC のキャッシュが外れたとき、setup の後に cabal の実行ファイルを `$GHC_DIR/bin/cabal` へ写す。
  シンボリックリンクはたどり、実体を写す。
- キャッシュのキーの末尾の `-slim` を `-slim-cabal-${{ env.CABAL_VERSION }}` にする。
  一つのキャッシュが戻れば、GHC と cabal の両方がそろう。

### setup を飛ばす

- 上のジョブの `haskell-actions/setup` に `if: steps.ghc.outputs.cache-hit != 'true'` を付ける。
- 「GHC on the PATH」の手順を、cabal を使うどの手順よりも前に置く。
- キャッシュが戻ったときは、設定のファイルが無ければ `cabal user-config init` で作る。
  `CABAL_DIR` は今と同じ `$HOME/.cabal` とする（[root ADR 0201](0201-pin-cabal-dir-in-ci.md)）。
- cabal の場所を確かめる手順は、キャッシュの当たり外れによらず走らせる。
- 「GHC on the PATH」の後に、`ghc --numeric-version` が `GHC_VERSION` に、`cabal --numeric-version` が `CABAL_VERSION` に等しいことを確かめる手順を足す。
  キャッシュの当たり外れによらず走らせ、違えば失敗にする。
- `steps.setup.outputs.cabal-store` を `~/.cabal/store` に替える。
- キャッシュが戻ったときも、setup が足すのと同じディレクトリを、同じ順で `PATH` に足す。
  `PATH` が変わると、cabal がすべてのパッケージを設定し直すためである（[root ADR 0097](0097-ci-same-path-before-build-and-env-check-runner.md)）。

### 同じキーを読むほかのワークフローを合わせる

`wasm-tests.yml`、`debug-rts-nightly.yml`、`parser-fmt-proofs.yml` も、新しいキーで戻し、同じ条件で setup を飛ばす。
古いキーを読み続けると、保存する側が無くなり、毎回 GHC を入れ直すことになるからである。

`parser-fmt-proofs.yml` には `env` で `GHC_VERSION` と `CABAL_VERSION` を置き、直に書いた版をこれに替える。
呼び出される側のワークフローは、呼び出す側の `env` を受け継がないからである。
二つの値が `ci.yml` と等しいことは、`scripts/ci/test.sh` で検査する。
setup を飛ばすのは `tables/Table` と `eval/Eval` の脚だけで、GHC のキャッシュを戻さない `grammar` の脚と `nightly-cli` のジョブは今のままとする。

`README.md` の CI の節と `manual-dev/part2/11-ci-jobs.gm` も直す。

## ステータスの行

採択したら、次の ADR のステータスの行に、この ADR を記録する。

| ADR | 種類 | 変わる部分 |
| --- | --- | --- |
| [0009](0009-ci-speed.md) | `replace` | 「3. GHC をキャッシュする」の、キャッシュが戻っても setup を走らせること |
| [0141](0141-smaller-ghc-and-hackage-index-caches.md) | `replace` | GHC のキャッシュのキーと中身 |
| [0201](0201-pin-cabal-dir-in-ci.md) | `supplement` | setup を飛ばしたときの、cabal の設定の作り方と確かめる手順の条件 |

## 実装しないこと

- `windows.yml` を変えること。
  setup が choco の置き場所も調べるので、別の確かめが要る。
  したがって、同じ取得による Windows の失敗は残る。
- `budget.yml`、`enum.yml`、`race.yml`、`release.yml` を変えること。
- `wasm` ジョブで、alex と happy を組むときだけ走る setup を変えること。
- setup の失敗を再試行すること。

## 不変条件

- I1: 上のジョブで GHC のキャッシュが戻ったとき、`haskell-actions/setup` も ghcup も走らない。
- I2: キャッシュの当たり外れによらず、`cabal build` の前の `ghc` と cabal の版は `GHC_VERSION` と `CABAL_VERSION` に等しい。
- I3: キャッシュの当たり外れによらず、cabal の設定、取得したパッケージ、store の場所は `$HOME/.cabal` の下の `config`、`packages`、`store` である。
- I4: キャッシュの当たり外れによらず、`cabal build` の前の `PATH` は同じである。
- I5: `-slim-cabal-` のキーを読むワークフローは、保存する `ci.yml` と同じ形のキーと、同じ `GHC_VERSION`、`CABAL_VERSION` を使う。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| GHC のキャッシュが戻る | setup を飛ばし、版と場所の確かめが通る | I1、I2、I3 |
| GHC のキャッシュが外れる | setup が走り、cabal を写して保存する | I2、I3 |
| `CABAL_VERSION` だけを変える | キーが変わり、setup が走る | I2 |
| 戻った GHC のディレクトリに cabal が無い | 版の確かめで失敗する | I2 |
| setup の `if` を消したワークフロー | 検査が失敗 | I1 |
| `wasm-tests.yml` のキーだけが古いワークフロー | 検査が失敗 | I5 |
| `parser-fmt-proofs.yml` の `CABAL_VERSION` だけが違うワークフロー | 検査が失敗 | I5 |
| `parser-fmt-proofs.yml` の `grammar` の脚 | キャッシュを戻さず、setup が走る | I2 |

## 受けいれ条件

- A1: I1、I3、I5 の構造の検査が通る。
- A2: 実装のプルリクエストで、キャッシュが外れた実行と、その次に戻った実行の両方が成功し、I2、I3、I4 をログで確かめる。
- A3: 戻った実行の `cabal build` が、変わっていないパッケージを設定し直さない。
- A4: 新しいキャッシュを保存した後も、[root ADR 0228](0228-keep-the-ci-caches-under-the-10-gb-limit.md) の予算を満たす。
- A5: 下の「導入後に測ること」の記録がある。

A4 と A5 は結果を待たずに `accepted` にし、issue で追う（[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。

## 導入後に測ること

マージの後の `ci.yml` の全体の実行 50 回で、GHC のキャッシュが戻ったジョブのログを調べる。
そのログに ghcup の起動が一つでもあれば、「setup を飛ばせば ghcup は動かない」という前提が誤りである。
そのときは、起動した手順を特定し、この ADR を直す新しい ADR を書く。

ghcup の取得による失敗の件数は、参考として数える。
元の頻度が 87 回のうち 3 回なので、50 回で 0 件でも、失敗が無くなった証明にはならない。

短縮は、マージの直前と後の 20 回ずつで、GHC のキャッシュの復元から cabal の場所の確かめまでの秒の中央値を比べる。
減りが 3 秒に満たなければ、時間の見積もりは誤りとして `docs/ci-timings/` に記録する。
目的は失敗を無くすことなので、その場合も変更は残す。

## テスト設計

- I1、I3、I5 の構造の検査を `scripts/ci/test.sh` に置き、名前を `root ADR 0816 I<番号>: ` で始める。
- `scripts/ci/test.sh` の [root ADR 0201](0201-pin-cabal-dir-in-ci.md) の検査は、setup と確かめる手順の `if` が同じことを求める。
  `CABAL_DIR` を渡す手順と確かめる手順は、常に走ることを求める形に直す。
- I2 と I4 は、実際の実行機でしか確かめられないので、A2 で確かめる。

## トレードオフ

- setup がしていた `PATH` と設定の用意を、`ci.yml` が持つことになる。
  setup の版を上げるときは、二つの経路の違いを確かめ直す必要がある。
- キャッシュに cabal の実行ファイルが加わり、大きくなる。
  macOS の値から見て、縮めた大きさで一つのアーキテクチャあたり 20 MB ほどと推測する。
- キーを替えた最初の実行では、setup が走る。
  ghcup の不調がそのときに重なれば、今と同じく落ちる。

## 参考文献

- [2026-12-25 の CI の調査](../research/2026-12-25-ci-speed-investigation.md)
- [haskell-actions/setup v2.13.1 のソース](https://github.com/haskell-actions/setup/tree/9f3ac506801e8cf9661c4418b85eac599d33e426)
