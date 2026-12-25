# ADR 0815: emet と sofel を `native-deps` で一度だけ組み、`cache-dist` にも配る

Status: accepted-pending

## 文脈

[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) は、emet と arm 版の sofel を `native-deps` で一度だけ組み、`build` の各脚へ配ると決めた。
x86-64 の sofel を外したのは、公開済みのアーカイブを取れたからである。
その後、固定した版がアーカイブの無いコミットになり、x86-64 のすべての脚が sofel をソースから組むようになった。

`cache-dist` は、もともと配る先に入っていない。
この ADR は、共有の範囲を両方のアーキテクチャと `cache-dist` に広げる。

## 調査した事項

次は、[2026-12-25 の調査](../research/2026-12-25-ci-speed-investigation.md) と、コミット `0e556463e` で確かめた。

- [`fetch-sofel.sh`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/scripts/fetch-sofel.sh#L37) の `ASSET_SHA` は、すべての対象で空である。
- [`native-deps`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/.github/workflows/ci.yml#L181-L229) の x86-64 の行は `with_sofel: false` である。
- x86-64 の `build` の 10 の脚は、sofel に 48〜49 秒ずつ、合計で 1 回あたり 515 秒を使う。
- `cache-dist` の二つの脚は、合計で emet に 177 秒、sofel に 88 秒を使う。
- `fetch-sofel.sh` と `fetch-emet.sh` は、取ったソースのアーカイブを、`fetch-wasmtime.sh` と同じ `third_party/downloads` に置く。
- `third_party/downloads` のキャッシュ `downloads-build-…` は、三つの取得のスクリプトのハッシュをキーに持つ。
  [`cache-dist`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/.github/workflows/ci.yml#L1083-L1107) が `main` への push で保存し、`native-deps`、`build`、`budget.yml`、`debug-rts-nightly.yml` が戻す。
- `wasm` ジョブは `--wasm` を付けて `wasm32-wasip1` 向けに組むので、`native-deps` の成果物を使えない。

### 見積もり

次の値は過去の記録からの計算で、CI では試していない。
実行の合計は、1 回あたり、x86-64 の sofel の共有で約 470 秒、`cache-dist` の共有で約 270 秒減る。
470 秒は、`build` の 515 秒から、x86-64 の `native-deps` の延び約 50 秒を引いた値である。
したがって、`native-deps` も含めた合計の減りは約 740 秒になる。
順番待ちが無いと置いた最長の経路の中央値は、753 秒から 724 秒になる。
この 29 秒は x86-64 の sofel の共有によるもので、`cache-dist` の共有では変わらない。

全体の中央値は、両方を入れて 1322 秒から 1219 秒になる。
計算の揺れの幅が約 100 秒あるので、確かな見込みは実行の合計の減りである。

## 実装すること

この ADR は、[root ADR 0814](0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md) を入れ、その後の 20 回がそろってから入れる。
[root ADR 0816](0816-skip-the-haskell-setup-when-ghc-is-cached.md) と [root ADR 0817](0817-run-the-macos-script-tests-only-for-script-changes.md) とは順を問わず、間を空けなくてよい。
測るものが手順の秒と件数で、互いに混ざらないからである。

### ビルドを共有する

- `native-deps` の行列から `with_sofel` を消し、x86-64 と arm64 のどちらでも emet と sofel を組んで配る。
- [`native-deps.sh pack`](https://github.com/tett23/golem/blob/0e556463e3fe63d75223d5c7a9797fd79c9b7308/scripts/ci/native-deps.sh) の `--with-sofel` を無くし、sofel を必ず入れる。
- `cache-dist` の `needs` を `[changes, native-deps]` にする。
  `build` と同じく、成果物を取り寄せ、`native-deps.sh unpack` で照合して展開してから、`fetch-sofel.sh` と `fetch-emet.sh` を呼ぶ。
- `README.md` の CI の節と `manual-dev/part2/11-ci-jobs.gm` を直す。

### アーカイブのキャッシュを分ける

`cache-dist` は、展開済みの emet と sofel を受け取ると、そのアーカイブを取らなくなる。
今のキャッシュのままでは、版を上げた後に、wasmtime だけが入ったキャッシュが保存され、`native-deps` が毎回アーカイブを取り直す。
そこで、キャッシュを二つに分ける。

| キャッシュ | キーに入れるハッシュ | 保存するジョブ | 戻すジョブ |
| --- | --- | --- | --- |
| `downloads-build-…` | `fetch-wasmtime.sh` | `cache-dist` | `build`、`build-outputs`、`cache-dist` |
| `downloads-native-…` | `fetch-sofel.sh`、`fetch-emet.sh` | `native-deps` | `native-deps` |

- どちらも、保存は `main` への push でキャッシュが外れたときだけにする。
- `native-deps` は `downloads-build-…` を戻さず、wasmtime も取らないので、`downloads-native-…` には emet と sofel のソースのアーカイブだけが入る。
  `cache-dist` は `downloads-native-…` を戻さないので、`downloads-build-…` には wasmtime だけが入る。
- `budget.yml` と `debug-rts-nightly.yml` は三つとも自分で取るので、二つのキャッシュを同じ場所に戻す。
  アーカイブの名前は違い、使う前に SHA-256 で照合するので、重ねてよい。
- `scripts/ci/test.sh` の、キャッシュのキーと保存するジョブの検査を、この表に合わせて直す。

`ASSET_SHA` が両方のアーキテクチャで固定され、`fetch-sofel.sh` がアーカイブを取るようになっても、この形のまま動く。
そのときは `native-deps` の中のビルドが取得に替わるだけなので、配り方は変えない。

## ステータスの行

採択したら、[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) に `replace` を記録する。
対象は、「実装すること」の 1 の、共有する sofel を arm 版に限ることと、成果物を使う側を `build` の各脚に限ることである。
[root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md) には、sofel のビルドの共有を両方のアーキテクチャに広げる `supplement` を記録する。
[root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) には、`build` のアーカイブのキャッシュを二つに分け、`native-deps` も保存することの `supplement` を記録する。

## 実装しないこと

- 展開した `third_party/` の木を `actions/cache` に入れること（[root ADR 0243](0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md) I6）。
- `cache-dist` を `ci` の `needs` に入れること（[root ADR 0416](0416-shorten-the-build-of-the-pull-request-ci.md) I3、[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) I5）。
- 取得のスクリプトを試す `emet` ジョブと、`wasm` ジョブを変えること。
- sofel のアーカイブを公開すること。

## 不変条件

- I1: `native-deps` のどの脚の成果物も、emet と sofel の両方を含み、`SHA256SUMS` がその全部のファイルを載せる。
- I2: `ci.yml` で、ネイティブ向けに `fetch-sofel.sh` か `fetch-emet.sh` を呼ぶジョブは、`native-deps`、取得を試す `emet`、または `native-deps` を `needs` に持って先に `native-deps.sh unpack` を通すジョブである。
- I3: 照合に失敗した成果物は展開せず、非ゼロで終わる（[root ADR 0749](0749-share-emet-sofel-builds-and-rebalance-ci-legs.md) I2 を `cache-dist` にも当てる）。
- I4: `downloads-native-…` のキーは `fetch-sofel.sh` と `fetch-emet.sh` のハッシュだけで決まり、`native-deps` だけが、`main` への push で外れたときに保存する。
- I5: `downloads-build-…` のキーは `fetch-wasmtime.sh` のハッシュだけで決まる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| emet と sofel がそろった木の `pack` | 両方が成果物と `SHA256SUMS` に載る | I1 |
| sofel が無い木の `pack` | 非ゼロで終わる | I1 |
| `cache-dist` の `needs` から `native-deps` を外したワークフロー | 検査が失敗 | I2 |
| `cache-dist` で `unpack` より前に `fetch-sofel.sh` を呼ぶワークフロー | 検査が失敗 | I2 |
| 1 バイト変えた sofel の成果物 | 展開せず、非ゼロで終わる | I3 |
| sofel の版を上げた後の、最初の `main` への push | `native-deps` がアーカイブを取り、保存する | I4 |
| その次の実行 | `native-deps` はアーカイブを取らない | I4 |
| sofel の版だけを上げる変更 | `downloads-build-…` のキーは変わらない | I5 |
| プルリクエストで `downloads-native-…` が外れる | 取るだけで、保存しない | I4 |

## 受けいれ条件

- A1: I1 から I5 のテストが通る。
- A2: 実装のプルリクエストのログで、`build`、`build-outputs`、`cache-dist` のどの脚も、sofel と emet をコンパイルしていない。
- A3: マージの後の `main` への push の次の実行で、`native-deps` が emet と sofel のアーカイブを取らない。
- A4: 下の「導入後に測ること」の記録がある。

A3 と A4 は結果を待たずに `accepted` にし、issue で追う（[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。

## 導入後に測ること

実装をマージする直前と後の、成功して `build` を省かなかったプルリクエストの 20 回ずつで、次を比べる。

- sofel と emet の手順の秒を、`native-deps`、`build`、`build-outputs`、`cache-dist` の全部の脚で足した値の中央値。
- x86-64 の `native-deps` の実行の秒の中央値。

手順の合計の減りが、見積もりの 740 秒の半分の 370 秒に満たなければ、見積もりは誤りと判断し、外れた理由を `docs/ci-timings/` の記録に書く。
x86-64 の `native-deps` の中央値の延びは、約 50 秒と見込む。
100 秒を超えて延びたら、共有の費用が見込みの倍を超えたと判断し、x86-64 の sofel の共有を戻す ADR を書く。
最長の経路の中央値は、ほかの変更と実行ごとの違いで動くので、判定に使わない。

## テスト設計

- I1 と I3 は、`scripts/ci/test.sh` の `native-deps.sh` の項目に足す。
- I2、I4、I5 は、`ci.yml` の構造の検査として同じファイルに置く。
- 名前は `root ADR 0815 I<番号>: ` で始める。

## トレードオフ

- x86-64 の `native-deps` は約 50 秒延び、計算では中央値 156.5 秒になる。
  `build` は arm64 の `native-deps`（中央値 139 秒）も待つので、始まりの遅れは約 25 秒で済む見込みである。
- `native-deps` の一つの失敗が、`cache-dist` も止める。
  キャッシュの保存が一回抜けるだけで、`ci` の判定は `native-deps` の失敗で既に落ちている。
- `cache-dist` の始まりが遅れ、次の push が新しい `dist-newstyle` を取れないことがある。

## 参考文献

- [2026-12-25 の CI の調査](../research/2026-12-25-ci-speed-investigation.md)
