# ADR 0781: 配布物を作れなくなったリリースのワークフローを直し、週に一度動かして壊れたことに気づく

Status: accepted-pending

## 文脈

Golem の次のリリースは v1.0.0 である（メンテナーの決定、2026-12-22）。
しかし、`.github/workflows/release.yml`（以下、リリースのワークフロー）は、今の `main` から配布物を作れない。
最後に成功した実行は 2026-11-08 の v0.1.0-rc4 であり、その後に sofel、emet、見本の本が入った。
リリースのワークフローは、`v` で始まるタグの push と `workflow_dispatch` でしか動かない（[root ADR 0004](0004-binary-distribution-and-release.md)）。
そのため、入れた変更が配布の手順を壊しても、プルリクエストの CI は成功した。

この ADR は、`main` で壊れている所の直し方と、次に壊れたときに気づく方法を決める。

## 調査した事項

`main` のコミット `22a95e26a` を読み、過去の実行のログと手元の macOS で確かめた。
golem の全体のビルドと、リリースのワークフローの起動はしていない。

### ライセンスの対応の規則に sofel と emet が無い

2026-12-15 の `workflow_dispatch` の [実行 49442963664](https://github.com/tett23/golem/actions/runs/49442963664) では、三つのプラットフォームの `build` がどれも同じ理由で失敗した。
実行ファイルのリンクは終わり、その後の `link-components.sh` が `libsofel_capi.a` を知らずに止まった。

```text
link-components: no component for these archives (add a rule to link-components.sh, docs/adr/0007):
  /src/third_party/sofel/x86_64-unknown-linux-musl/lib/libsofel_capi.a
```

`main` の [link-components.sh](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/release/link-components.sh#L161-L185) にも、sofel と emet の規則は無い。
`libwasmtime.a`、`libsofel_capi.a`、`libemet.a` を含む ld64 の形のリンクマップを手で作って渡すと、sofel と emet の二つを挙げて終了コード 1 で終わった。

二つの規則を写しに足すと、macOS のライセンスの収集は終わりまで進んだ。
この確かめでは、`licenses.sh` に、手で作ったリンクマップ、別の作業ツリー（コミット `c2393f890`）の `plan.json`、本物の `libwasmtime.a`（50.0.1）の `nm`、`strings`、`ar` の出力を渡した。
sofel の Rust の文書だけは代わりのファイルを置いた。
終了コードは 0 で、wasmtime のクレートと C のオブジェクトの照合も通った。

### emet を用意する段が無い

golem-emet は、`libemet.a` をリンクし、`emet.h` を読む（[golem-emet.cabal](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-emet/golem-emet.cabal#L40)、[golem_emet.c](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/modules/golem-emet/cbits/golem_emet.c#L4)）。
どちらもリポジトリに無く、`scripts/fetch-emet.sh` が作る（[root ADR 0659](0659-embed-tett23-emet.md)）。
`ci.yml` は `build` と `wasm` のジョブでこのスクリプトを動かすが、リリースの側はどこでも動かさない。

- [build-macos.sh](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/release/build-macos.sh#L24-L25) と [build-linux.sh](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/release/build-linux.sh#L65-L66) は、`fetch-wasmtime.sh` と `fetch-sofel.sh` だけを呼ぶ。
- リリースのワークフローの [`wasm` ジョブ](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/.github/workflows/release.yml#L316) は、`fetch-sofel.sh --wasm` だけを呼ぶ。
- Linux の `build` は Alpine のコンテナの中で動き、コンテナに rustup が無い。sofel は、[コンテナの外で musl の向けに作ってから](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/.github/workflows/release.yml#L119)、コンテナの中で使い回している。

emet は、emet と mimoid のコミット、二つのソースの SHA-256、Rust 1.100.0 で固定した静的ライブラリとして入る。
配布物に足すデータのファイルは無い。

### emet のライセンスの文書が足りない

`licenses.sh` は、emet と mimoid の `LICENSE` を写す（[licenses.sh](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/release/licenses.sh#L311-L319)）。
しかし、次のものが欠けている。

- `libemet.a` に入る Rust 1.100.0 の標準ライブラリの文書。sofel の分は 1.99.1 のもので、二つの版の `COPYRIGHT-library.html` は内容が違う（SHA-256 が一致しない）。
- emet の `src/packed/builtins/Unicode-LICENSE.txt`。emet は Unicode 17.0.0 の `CaseFolding.txt` から作った表を持つ。`fetch-emet.sh` はこの文書を取り出さない。
- `THIRD_PARTY_LICENSES/README` の一覧の emet と mimoid の項目。上の手元の実行で作った README にも、二つの項目は無かった。
- `check-wasm-archive.sh` が確かめる文書の一覧の emet と mimoid の項目。

emet の `Cargo.lock` にある依存は mimoid のクレートだけで、crates.io のクレートは無い。

`BUILDINFO` は wasmtime と GMP の版を書くが、sofel と emet の版を書かない（[package.sh](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/scripts/release/package.sh#L68-L80)）。
README の固定したライブラリの表も、emet、mimoid、sofel の行が今の固定より古い。

### 見本の本の一覧が食い違う

リリースのワークフローの `samples` ジョブも、今の `main` では失敗する。
`sample-books.sh` は、`samples/books.tsv` の行と、`samples/` の下で `manifest.toml` を持つディレクトリが一致しないと、本を組む前に止まる（[root ADR 0716](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md) の I4）。
手元で動かすと、行の無いディレクトリを 18 個挙げて終了コード 1 で終わった。
`release` ジョブは `samples` の成功を条件にするので、このままではリリースを作れない。

18 のディレクトリは、二つの種類に分かれる。

- 人が読む本が 6 つある。`emet-book`、`golem-suite-slides`、`regex-engine`、`vertical/audio-drama`、`vertical/magazine`、`vertical/play` である。
- `emet-book` の部品が 12 ある。`cover/` の下の 2 つは表紙とカバーであり、`examples/` の下の 10 は本文が引く例である。例には、`check` の diagnostics を見せるための `examples/ch13/noimport` のように、組むためのものでないプロジェクトが含まれる。

この食い違いを毎晩見つけるはずの `samples-nightly.yml` は、一度も成功していない。
一つの成果物を `gh run download -n` で取ると、ファイルは `-D` のディレクトリの直下に置かれる。
しかし、[次の段](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/.github/workflows/samples-nightly.yml#L64-L70) は `ci/golem-linux-x86_64/` の下を探す。
そのため、[実行 50948845540](https://github.com/tett23/golem/actions/runs/50948845540) などは、本を組む前に `find` の失敗で終わった。

一覧を直しても、`monet-catalog` は組めない。
手元の写しで 6 冊の行を足し、12 の部品を無視させて `sample-books.sh --keep-going` を動かすと、24 冊のうち `monet-catalog` だけが失敗した。
失敗は `icc/JapanColor2001Coated.icc` が無いという G08006 のエラーである。
この ICC プロファイルは再配布できず、`prepare.sh` は環境変数 `ICC_PROFILE` があるときだけ写す（[README](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/samples/monet-catalog/README.md#L60-L70)）。
リリースのワークフローは `ICC_PROFILE` を渡さない。
この確かめに使った golem は、[root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) を入れた手元のビルドである。

### 壊れていなかった所

- `smoke.sh --offline` は、手元の macOS で、[root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) を入れた golem を仮のアーカイブに詰めて動かし、成功した。`--deps` の検査、フォントの取得、決定性の出力は含まない。
- `licenses/ghc-libffi/`、`licenses/wasi-sdk/`、`licenses/wasmtime-v50.0.1/` の版は、今の GHC、`fetch-ghc-wasm.sh`、`fetch-wasmtime.sh` の版と一致する。
- `licenses/alpine/musl/` の版 1.2.6 は、2026-12-15 の実行が入れた `musl-dev` 1.2.6-r3 と一致する。
- `notes` ジョブは、2026-12-15 の実行で成功した。
- Windows の配布物は無い。[root ADR 0004](0004-binary-distribution-and-release.md) が対象から外している。

### リリースのワークフローにかかる時間

`ci` を除いたジョブの時間の和は、v0.1.0-rc4 の [実行 42529741450](https://github.com/tett23/golem/actions/runs/42529741450) の `build`、`smoke`、`wasm` で 4,851 秒（約 81 分）だった。
最も長いジョブは macOS の `build` で、同じ実行で 27 分、2026-12-15 の実行で 35 分だった。
どちらの実行も emet のビルドを含まない。
`workflow_dispatch` の実行では、これに加えて、`ci` の中で夜間だけの文法の証明も走る（[parser-fmt-proofs.yml](https://github.com/tett23/golem/blob/22a95e26a28d63637f7709bf3b1bc9136aaeb898/.github/workflows/parser-fmt-proofs.yml#L28)）。
Golem は公開のリポジトリであり、v0.1.0-rc4 の実行の課金の対象の時間は 0 だった（`gh api repos/tett23/golem/actions/runs/42529741450/timing`）。

## 実装すること

### emet を用意する

- `build-macos.sh` と `build-linux.sh` は、`fetch-sofel.sh` の次に `fetch-emet.sh` を呼ぶ。
- Linux の `build` ジョブは、sofel と同じく、コンテナの外で `fetch-emet.sh --target <アーキテクチャ>-unknown-linux-musl` を動かす。コンテナの中の `fetch-emet.sh` は、その結果を使う。
- `wasm` ジョブは、`fetch-emet.sh --wasm` を動かす。
- リリースの側で emet を作る三か所（macOS、コンテナの外の Linux、`wasm`）では、`GOLEM_EMET_LICENSES=1` を付ける。
- `build` ジョブの、取得したアーカイブのキャッシュのキーに `scripts/fetch-emet.sh` のハッシュを足す。

### ライセンスの文書をそろえる

- `link-components.sh` に、`third_party/sofel/<向け>/lib/libsofel_capi.a` を `sofel`、`third_party/emet/<向け>/lib/libemet.a` を `emet` に対応させる規則を足す。ほかの場所にある同じ名前のアーカイブは、今と同じく誤りにする。
- `fetch-emet.sh` は、emet の `Unicode-LICENSE.txt` を用意したディレクトリに置く。この文書の無いディレクトリは作り直す。
- `fetch-emet.sh` は、`GOLEM_EMET_LICENSES=1` のとき、固定した Rust の標準ライブラリの文書を `rust/` に置く。すでに用意したディレクトリに `rust/` だけが無いときも置く。形は `fetch-sofel.sh` の `GOLEM_SOFEL_LICENSES=1` と同じである。
- `licenses.sh` は、`emet/` に `LICENSE`、`Unicode-LICENSE.txt`、`rust/` を、`mimoid/` に `mimoid-LICENSE` を写す。一つでも無ければ失敗する。
- `licenses.sh` が書く `README` の一覧に、emet と mimoid の項目を足す。
- `check-wasm-archive.sh` は、emet と mimoid のこれらの文書も確かめる。
- `BUILDINFO` に、`sofel:` と `emet:` の行を足す。値は、それぞれの用意したディレクトリの `VERSION` の中身である。

### 見本の本の一覧を直す

- リリースに添えないディレクトリの一覧 `samples/books-excluded.tsv`（以下、除く一覧）を足す。列は `path` と `reason` の二つで、一行目は列の名前とする。行のパスと、その下にあるディレクトリは、`books.tsv` に行がなくてよい。
- 除く一覧には、`emet-book/cover`、`emet-book/examples`、`monet-catalog` の三行を書く。
- `books.tsv` には、「調査した事項」に挙げた 6 冊（`emet-book`、`golem-suite-slides`、`regex-engine`、`vertical/` の 3 冊）の行を足し、`monet-catalog` の行を消す。`monet-catalog/binding-examples/` の 2 冊の行は残す。除く一覧の行の下にあっても、`books.tsv` に行のある本は組む。
- `samples/README.md` に、二つの一覧の使い分けを書く。
- `sample-books.sh` に、一覧だけを確かめる `--check` を足す。`scripts/release/test.sh` は、本物の `samples/` に `--check` を動かす。このテストは、プルリクエストの `release-scripts` ジョブで走る。
- `samples-nightly.yml` は、成果物を `ci/golem-linux-x86_64/` に取る。

### 週に一度リリースのワークフローを動かす

- リリースのワークフローに `schedule` を足し、週に一度、月曜の 15:17 UTC に `main` で動かす。
- `schedule` の実行では、`ci` と `notes` を省く。`ci` の検査は `main` への push のたびに走っており、`notes` は AI の API を使うからである。`ci` を `schedule` で呼ぶと、夜間だけの証明も二重に走る。`ci` を要する `determinism` も走らない。`release` は、今の条件のままタグの push でだけ走る。
- `ci-failure.yml` の見張るワークフローに `Release` を足す。失敗したジョブは、ほかの定期の CI と同じく issue になる（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)）。

`schedule` でもタグの push でも、`build`、`smoke`、`wasm`、`samples` の手順は同じにする。
定期の実行だけの近道を作ると、確かめたものと配布するものが違ってしまうからである。

### 文書を直す

- `docs/specifications.md` の「配布」と「見本の本の zip」の節に、この ADR の内容を書く。
- `CONTRIBUTING.md` と `CONTRIBUTING.en.md` のリリースの手順で、タグを付ける前に、そのコミットで `workflow_dispatch` の実行が成功したことを確かめると定める。
- `README.md` の「リリースのワークフロー」の節に `schedule` を足し、固定したライブラリの表の emet、mimoid、sofel の行を今の固定に直す。
- [root ADR 0004](0004-binary-distribution-and-release.md) と [root ADR 0716](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md) のステータスの行に、この ADR が変えた部分を記録する。

## 実装しないこと

- `VERSION` を 1.0.0 に上げることと、v1.0.0 のタグを付けること。
- Windows と x86-64 の macOS の配布物を作ること。
- プルリクエストの CI で、配布物をビルドすること。
- `schedule` の実行で、出力の決定性を CI の出力と比べること。
- リンクマップを使わないライセンスの集め方に変えること。
- sofel、emet、wasmtime の版を上げること。

## CLI の呼び出しとヘルプ

`sample-books.sh` に次の呼び出しを足す。
今の呼び出しは変えない。

```console
$ sh scripts/release/sample-books.sh --check samples
```

二つの一覧が正しければ、何も出さずに終了コード 0 で終わる。
食い違えば、今と同じ文を標準エラーに書き、終了コード 1 で終わる。
どちらの場合も、準備のスクリプトと golem を動かさず、zip を作らない。

`fetch-emet.sh` の引数は変えない。
環境変数 `GOLEM_EMET_LICENSES` を足す。

## 不変条件

- I1: `link-components.sh` は、`third_party/sofel/<向け>/lib/libsofel_capi.a` を `sofel` に、`third_party/emet/<向け>/lib/libemet.a` を `emet` に対応させる。対応の付かないアーカイブが一つでもあれば、終了コードは 1 である。
- I2: `licenses.sh` が成功したとき、`THIRD_PARTY_LICENSES/` の直下のどのディレクトリにも、`README` の一覧にその名前で始まる項目がある。
- I3: `licenses.sh` は、emet の `LICENSE`、`Unicode-LICENSE.txt`、`rust/COPYRIGHT-library.html`、`rust/licenses/`、`mimoid-LICENSE` のどれか一つでも無ければ、ネイティブでも `--wasm` でも 0 でない終了コードで終わる。
- I4: `scripts/` の直下の `fetch-*.sh` のうち、`ci.yml` の `build` ジョブが動かすものの集合は、`build-macos.sh` が動かす集合とも、`build-linux.sh` が動かす集合とも等しい。`ci.yml` の `wasm` ジョブが動かす集合は、リリースのワークフローの `wasm` ジョブが動かす集合と等しい。
- I5: `sample-books.sh` は、次のどれかのパスがあれば、そのパスを標準エラーに書き、zip を作らずに終了コード 1 で終わる。この判定は `--check` の有無によらない。
  - `books.tsv` に行があり、`manifest.toml` の無いパス。
  - `manifest.toml` を持ち、`books.tsv` に行が無く、除く一覧のどの行のパスとも一致せず、その下にもないパス。
  - 除く一覧に行があり、ディレクトリの無いパス。
  - 二つの一覧の両方に行のあるパス。
- I6: リリースのワークフローの `ci` と `notes` の `if` は `schedule` で偽になり、`release` の `if` はタグの push のほかで偽になる。

I5 は、[root ADR 0716](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md) の I4 のうち、一覧の食い違いの判定を置き換える。
見本の本が一冊も無いときに失敗することなど、I4 の残りは変えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| sofel と emet を含む ld64 と GNU ld のリンクマップ | `sofel` と `emet` の行が一つずつ出る | I1 |
| `third_party/` の外の `libemet.a` | 終了コード 1、そのパスが標準エラーに出る | I1 |
| すべての文書がある | 終了コード 0、README に `emet/` と `mimoid/` の項目がある | I2, I3 |
| emet の `rust/licenses/` が空 | 0 でない終了コード | I3 |
| `ci.yml` の `build` にだけ `scripts/fetch-x.sh` を足した写し | テストが落ちる | I4 |
| 除く一覧が無く、すべての本に行がある | 終了コード 0 | I5 |
| どちらの一覧にも無い本 `a` | 終了コード 1、`a` が標準エラーに出る | I5 |
| 除く一覧の `a` と、行の無い `a/b` | 終了コード 0、どちらも組まない | I5 |
| 除く一覧の `a` と、`books.tsv` の `a/b` | 終了コード 0、`a/b` だけを組む | I5 |
| 除く一覧の `a` と、行の無い `ab` | 終了コード 1、`ab` が標準エラーに出る | I5 |
| 二つの一覧の両方にある `a` | 終了コード 1、`a` が標準エラーに出る | I5 |
| 除く一覧にあって、ディレクトリの無い `x` | 終了コード 1、`x` が標準エラーに出る | I5 |
| `ci` の `if` を消した写し | テストが落ちる | I6 |

## 受けいれ条件

- A1: I1 から I6 のテストが、プルリクエストの CI で通る。
- A2: 本物の `samples/` に対する `sample-books.sh --check` が、終了コード 0 で終わる。
- A3: 実装のブランチの `workflow_dispatch` で、リリースのワークフローの `version`、`ci`、`build`、`smoke`、`wasm`、`determinism`、`samples`、`notes` がすべて成功する。
- A4: A3 の三つのネイティブのアーカイブに、`THIRD_PARTY_LICENSES/sofel/`、`THIRD_PARTY_LICENSES/emet/rust/`、`THIRD_PARTY_LICENSES/mimoid/` と、`sofel:` と `emet:` の行のある `BUILDINFO` が入っている。
- A5: マージの後に `samples-nightly.yml` を `workflow_dispatch` で動かすと、`books` ジョブが成功する。

## テスト設計

- I1: `scripts/release/test.sh` の `link-components.sh` のテストに、二つの形のリンクマップの場合を足す。
- I2 と I3: 同じファイルの `licenses.sh` のテストを、ネイティブと `--wasm` の両方で広げる。`check-wasm-archive.sh` のテストの文書の一覧にも、emet と mimoid の文書を足す。
- I4 と I6: `scripts/ci/test.sh` で、ワークフローとスクリプトのファイルを読んで比べる。境界の表の「テストが落ちる」の行は、書き換えた写しで確かめる。
- I5: `scripts/release/test.sh` の `sample-books.sh` のテストに、表の行を足す。[root ADR 0716](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md) の I4 を確かめるテストのうち、一覧の食い違いを確かめるものは、この ADR の I5 の名前に付け直す。
- `fetch-emet.sh` の `Unicode-LICENSE.txt` と `rust/` は、`scripts/test-fetch-emet.sh` に足す。
- `build-macos.sh` の今のテストは、呼び出しの順を固定の文字列と比べるので、`fetch-emet` の行を足す。
- `ci-failure.yml` と `schedule` の一致は、今の `scripts/ci/test-ci-failure-workflow.sh`（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md) の I1）が確かめる。
- A3 から A5 は、実装した人が `gh workflow run` で起動し、`gh run view` と `gh run download` で結果を読む。
- テストの名前は `root ADR 0781 I1: …` の形にする。

## トレードオフ

週に一度の実行では、壊れてから気づくまでに最長で一週間かかる。
毎晩動かせば一日で気づくが、使う時間は 7 倍になる。
プルリクエストごとに動かせばマージの前に気づくが、macOS の `build` だけで 27 分から 35 分かかる。
これは、`main` の CI の全体の時間（2026-12-22 までの 40 回のうち成功した 35 回の中央値で約 20 分）より長い。
しかし、これまでに壊れた形のうち、用意のスクリプトの呼び忘れは I4 のテストが、見本の本の一覧の食い違いは `--check` のテストが、プルリクエストで見つける。
ライセンスの対応の規則の欠けと、組めなくなった本は、週に一度の実行が見つける。

`schedule` の実行は出力の決定性を比べないので、macOS の配布物の出力だけが変わる誤りは、タグの前の `workflow_dispatch` まで見つからない。
`ci` も呼べば比べられるが、`main` への push で済んだ検査をもう一度走らせることになる。
タグの push の実行でも `determinism` が成功しなければ `release` は走らないので、出力の違う配布物がリリースに載ることはない。

定期の CI の失敗の issue は、2026-12-22 に 15 件が開いたままである。
その中で、リリースのワークフローの issue が見落とされるおそれがある。
それでも、issue の題にワークフローの名前が入るので、別の知らせ方は作らない。

除く一覧の行の下に人が読む本を足すと、`books.tsv` への書き忘れを検査が見つけない。
除くディレクトリを一つずつ書けば見つけられるが、`emet-book` の例を足すたびに行が要る。
書き忘れても zip にその PDF が入らないだけなので、下をまとめて除く。

『水面の庭』（`monet-catalog`）の PDF は、リリースの zip に入らなくなる。
リポジトリの試験用の ICC プロファイル（`golem-test-cmyk.icc`）を代わりに使って組めるかは確かめていないが、このプロファイルは実在の印刷機を表さないので、印刷に使う本の見本にならない。
ICC プロファイルを GitHub の秘密情報に置く方法は、手元で zip を作り直せなくなるので採らない。

emet の Rust の文書を足すと、sofel の文書と多くが重なり、配布物が大きくなる。
しかし、二つの Rust の版は文書の内容が違うので、片方だけを置くことはしない。

## 未確認のこと

- musl に静的にリンクした golem が、`libemet.a`、`libsofel_capi.a`、`libwasmtime.a` の三つを一緒にリンクできること。`ci.yml` は glibc でしか確かめていない。A3 で確かめる。
- 三つのプラットフォームと wasm で、`build` の後の段がすべて通ること。2026-12-15 の実行は `build` で止まり、`smoke`、`wasm`、`samples`、`determinism` は走らなかった。A3 で確かめる。
- `schedule` で起動した実行のジョブの振る舞い。`workflow_dispatch` では確かめられないので、I6 のテストと最初の定期の実行で確かめる。

## 参考文献

- [root ADR 0004: 実行ファイルの配布とリリースの自動化](0004-binary-distribution-and-release.md)
- [root ADR 0007](0007-third-party-licenses.md)
- [root ADR 0199](0199-pdf-typesetting-as-wasm-reactor.md)
- [root ADR 0230](0230-check-the-release-workflow-and-ci-history-by-scripts.md)
- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- [root ADR 0659: Golem の Emet を tett23/emet の埋め込みに替え、Golem のライブラリを emet のソースの prelude で渡す](0659-embed-tett23-emet.md)
- [root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)
- [root ADR 0716: 『蟹工船』と『テンペスト』を samples に移し、見本の本の PDF を zip にしてリリースに添える](0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md)
