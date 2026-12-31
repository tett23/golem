# golem

## Overview

Golem は、コマンドラインと CI で動く組版システムである。
原稿は `.gm` のテキストで書き、同じ入力から常に同じバイト列の PDF、EPUB、HTML、テキストを出力する。

Golem の振る舞いと計画は、次の文書に分けて書いている。

- 仕様：[docs/specifications.md](./docs/specifications.md) と [docs/markup.md](./docs/markup.md)
- 文字を表示する部品に段落スタイルと文字スタイルを適用する設計原則：[組版の自由](./docs/specifications.md#組版の自由)
- 用語：[docs/glossary.md](./docs/glossary.md)
- どのバージョンで何を扱うか：[docs/roadmap.md](./docs/roadmap.md)
- 互換の約束：[docs/compatibility.md](./docs/compatibility.md)

互換は 1.0.0 から守り、1.0.0 より前は互換を壊すことがある。

マニュアルは二つあり、どちらも Golem 自身で組んで、リリースのアセットに添えている（[docs/adr/0022](./docs/adr/0022-manual-as-typesetting-sample.md)、[docs/adr/0024](./docs/adr/0024-manual-audiences-and-policy.md)）。

- 使い手のマニュアル：PDF（`golem-manual-<タグ>.pdf`）と HTML（`golem-manual-<タグ>-html.tar.gz`）。原稿は [`manual/`](./manual/)。
- 開発者のマニュアル：PDF（`golem-dev-manual-<タグ>.pdf`）と HTML（`golem-dev-manual-<タグ>-html.tar.gz`）。原稿は [`manual-dev/`](./manual-dev/)。

リリースの前のものは、CI の `build` ジョブの成果物（`manual` と `manual-dev`）で読める。
マニュアルの読み手と書き方の方針は [docs/manual-policy.md](./docs/manual-policy.md) にある。

関数とプラグインには、それぞれ見本がある。
本を作る人が自分の本のために書く関数（Emet の `.emet`）の見本と、プログラムを書く技術者が作って配るプラグインの見本は、どちらも [`extensions/`](./extensions/) にある（[root ADR 0604](docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)）。
見本の一覧と使い方、自分で関数やプラグインを作るときの案内は [extensions/README.md](./extensions/README.md)（英語は [extensions/README.en.md](./extensions/README.en.md)）にある。

## Installation

[GitHub Releases](https://github.com/tett23/golem/releases) から、プラットフォームに合うアーカイブを取得する。

| アーカイブ | 対象 |
|---|---|
| `golem-<タグ>-x86_64-linux.tar.gz` | Linux の x86-64（musl で完全に静的にリンクしており、ディストリビューションを問わない） |
| `golem-<タグ>-aarch64-linux.tar.gz` | Linux の aarch64（同上） |
| `golem-<タグ>-aarch64-macos.tar.gz` | macOS 14 以降の Apple Silicon |
| `golem-<タグ>-wasm32-wasi.tar.gz` | PDF の組版だけを行う WebAssembly の reactor モジュール `golem.wasm`（下の「wasm の版」） |

表にないプラットフォームでは、別の手段を使う。
Windows では、WSL2 の上で Linux のアーカイブを使う。
x86-64 の macOS 向けの配布物はないので、[CLI のビルド](#cli-のビルド) の手順でソースからビルドする。

アーカイブは、`SHA256SUMS` で検証してから展開する。
次の例は x86-64 の Linux の場合である。

```bash
TAG=v0.1.0
curl -LO "https://github.com/tett23/golem/releases/download/$TAG/golem-$TAG-x86_64-linux.tar.gz"
curl -LO "https://github.com/tett23/golem/releases/download/$TAG/SHA256SUMS"
sha256sum --ignore-missing -c SHA256SUMS
tar -xzf "golem-$TAG-x86_64-linux.tar.gz"
```

macOS では、`sha256sum` の代わりに `shasum -a 256 --ignore-missing -c SHA256SUMS` を使う。
ビルドの来歴も、GitHub CLI の `gh attestation verify golem-$TAG-x86_64-linux.tar.gz --repo tett23/golem` で検証できる。

展開したら、ディレクトリの `golem` を、`PATH` にあるディレクトリに置く。

```bash
install -m 755 "golem-$TAG-x86_64-linux/golem" "$HOME/.local/bin/golem"
golem --version
```

macOS の実行ファイルは公証を受けていない。
ブラウザで取得したアーカイブから展開した `golem` には `com.apple.quarantine` の属性が付き、Gatekeeper が初回の起動を拒む。
その場合は、属性を外してから起動する。

```bash
xattr -d com.apple.quarantine golem
```

`curl` で取得した場合は、この属性は付かない。

`golem new` はフォントを HTTPS で取得し、ルート証明書を OS の証明書のストアから読む。
ca-certificates の入っていない最小構成のコンテナでは、ca-certificates を入れるか、環境変数 `SSL_CERT_FILE` で証明書のファイルを指定する。

アーカイブには、実行ファイルのほかに次のものが入っている。

- `THIRD_PARTY_LICENSES/`：実行ファイルに静的にリンクしたライブラリと同梱したデータのライセンス。
- `BUILDINFO`：ビルドしたコミットと環境の記録。
- `share/golem/editors/`：エディタが `.gm` と `.emet` を色付けするための TextMate と tree-sitter の構文の定義。
  使い方は、同じディレクトリの `README.md`（[tools/editors/README.md](./tools/editors/README.md)）にある。
- `share/golem/grammars/`：Golem に入っていない言語のコードを色分けするための文法。
  使い方は、[extensions/README.md](./extensions/README.md) にある。

見本のプラグイン（`<名前>.wasm`）に入るクレートと Rust の標準ライブラリのライセンスは、リリースに添えた `golem-plugins-licenses-<タグ>.tar.gz` にある（[docs/adr/0133](./docs/adr/0133-third-party-licenses-of-sample-plugins.md)）。

### Aleph のフォントの外部承認

Golem のプロジェクトを開いて編集する GUI のアプリの Aleph は、フォントの埋め込みと同梱を確かめるために、`golem build --font-approval` を外部プロセスとして起動する（[root ADR 0591](./docs/adr/0591-build-with-externally-approved-font-inputs.md)、[root ADR 0593](./docs/adr/0593-distribute-font-approval-cli.md)）。
このオプションを持つ配布物は、まだリリースしていない。
`v0.1.0-rc4` までのアーカイブの `golem` は外部承認に対応しておらず、Aleph は互換性の問題を示して出力を止める。
最初の対応リリースは、リリースの検査を通ったアーカイブのタグとしてここに記録する。

対応リリースのアーカイブは、上の手順どおりに展開し、`~/.local/bin/golem` に置く。
Aleph で使うには、Aleph の設定で、この実行ファイルを Golem の実行ファイルとして選ぶ。
Aleph が設定のほかに実行ファイルを探す場所と順は、[Aleph の仕様書の「Golem と shem」の節](https://github.com/tett23/aleph/blob/main/docs/specifications.md#golem-と-shem) にある（[root ADR 0772](./docs/adr/0772-correct-how-aleph-picks-the-golem-binary-in-readme.md)）。
置いた実行ファイルが外部承認に対応しているかは、次の二つで確かめる。

```bash
golem --version
golem build --help | grep -e --font-approval -e --staging-dir
```

一つ目は `golem` とバージョン（タグから先頭の `v` を除いた文字列）を表示し、二つ目は `--font-approval` と `--staging-dir` の行を表示する。
Aleph が起動した実行ファイルとアーカイブの中身が同じかは、Aleph の設定の画面に出るパスが `~/.local/bin/golem` であることを確かめ、`shasum -a 256 ~/.local/bin/golem` の値をアーカイブの `golem` の値と比べて確かめる。

### wasm の版

`golem-<タグ>-wasm32-wasi.tar.gz` の `golem.wasm` は、同じ版の `golem build --target pdf` と同じ手順で PDF を組む WebAssembly の reactor モジュールである（[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
エクスポート、入力の枠と結果の枠、ネイティブの `golem` との違い、動かせる実行環境の版は、[仕様書の「golem-wasm」の節](./docs/specifications.md#golem-wasm) にある。
ホストの例は [scripts/wasm/run.mjs](./scripts/wasm/run.mjs) にあり、アーカイブの `README` にも使い方を書いている。

## Usage

`golem new` でプロジェクトを作り、そのディレクトリで `golem build` を実行すると、出力が `build/` に書かれる。

```bash
golem new mybook
cd mybook
golem build
```

コマンドとオプションの一覧は [仕様書の「CLI」の節](./docs/specifications.md#cli) にある。
原稿の記法は [docs/markup.md](./docs/markup.md) に、`manifest.toml` と `style.toml` の設定は [docs/specifications.md](./docs/specifications.md) にある。
diagnostic のコード（`G01001` など）の意味と直し方は [docs/diagnostics/](./docs/diagnostics/diagnostics.md) にあり、`golem explain <コード>` でも表示できる。

## Development

変更の進め方と約束ごとは [CONTRIBUTING.md](./CONTRIBUTING.md) にある。
最大常駐を条件にする変更は、[ヒープの測定手順](./docs/heap-measurement.md) に従って確かめる。

### Git フックの有効化

クローン直後に、リポジトリ同梱の Git フックを有効にする。

```bash
git config core.hooksPath .githooks
```

`core.hooksPath` はクローンごとのローカル設定であり、リポジトリには保存されないため、クローンのたびに実行が必要になる。
フックは [adr-guard](https://github.com/tett23/adr-guard) の v0.14.0 以降を呼び出すので、あらかじめインストールしておく（[ADR 0680](docs/adr/0680-update-adr-guard-to-v0.14.0.md)）。
ソースからは `cargo install --git https://github.com/tett23/adr-guard --tag v0.14.0` で入る。

ADR はコミット後に変更しない規約であり、変更が必要な場合は新しい連番の ADR を作成する（詳細は [CLAUDE.md](./CLAUDE.md)）。
`.githooks/pre-commit` は、次のものを含むコミットを拒否する。

- コミット済みの ADR（`docs/adr/` と `docs/<モジュール>/adr/` の配下）への変更、削除、リネーム。
  例外はステータスの行（行頭が `Status:` の行）で、この行だけは変更できる（`--allow-status`）。
  ただし、ステータスの変更は許された状態遷移に限る（[docs/adr/0387](./docs/adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md)）。
  リンクを付ける、外す、リンク先を変えるだけの変更も許す（`--allow-links`）。
  ADR の参照に限らず、画像のリンク先とリンクの参照定義の行（`[1]: URL`）も含む。
  リンクのテキスト、画像の追加と削除、自動リンク（`<URL>`）と本文の URL の変更は拒否する。
- ステータスの行の数が一つでない ADR。
  ADR は、行頭が `Status:` のステータスの行をちょうど一つ持たねばならない。
  コードブロックの中の行も数えるので、ADR の本文には行頭が `Status:` の行を書かない。
  無い ADR と二つ以上ある ADR はフックが拒否し、`adr-guard check-status` で一覧にできる。
- 監査の記録（`docs/audit/`、`docs/audits/`）と性能計測の記録（`docs/benchmarks/`、`docs/benchmark/`）のうち、コミット済みのものの変更、削除、移動。
  記録には `--allow-status` と `--allow-links` の例外も適用されない。

ADR の参照の書き方にも、決まりがある。
文書の中の ADR の参照（`ADR 0001` の形）には、ADR のファイルへのリンクを付ける。
リンクのない参照は `adr-guard links` で一覧にでき、`adr-guard links --fix` で直せる。
モジュールの ADR は `golem-driver ADR 0015` のようにモジュールの名前（`docs/adr ADR 0003` のようにディレクトリでもよい）で修飾して参照し、修飾子もリンクのテキストに含める。
修飾子がリンクの外にある参照、リンク先が修飾子の ADR と異なるリンク、対象の無い修飾子付きの参照も `adr-guard links` が報告する。
同じディレクトリの ADR の番号の重複は `adr-guard check-numbers` で一覧にでき、`adr-guard renumber` で直せる。

`.githooks/pre-push` は、仕様を変えたのにマニュアルを変えていないブランチの push を止める（`scripts/manual/check-updated.sh`、[docs/adr/0024](./docs/adr/0024-manual-audiences-and-policy.md)）。
止めるのは、`docs/markup.md` か `docs/specifications.md` を変えたのに `manual/` と `manual-dev/` のどちらも変えていないブランチと、`CONTRIBUTING.md` か `CONTRIBUTING.en.md` を変えたのに `manual-dev/` を変えていないブランチである。
マニュアルの変わらない変更では、コミットのメッセージの末尾に `Manual: unchanged` のトレーラーを書く。
`main` への push とブランチの削除は検査しない。

フックと同じ検査は、CI の `adr` ジョブでも、adr-guard の v0.14.0 の action に `allow-status: true` と `allow-links: true` を付けて行う。
この action は、ADR の参照のリンクと番号の重複も検査する。

`.githooks/pre-push` は、ビルドがリンクする wasmtime が固定した版と違うときも push を止める（`scripts/check-local-wasmtime.sh`、[docs/adr/0418](./docs/adr/0418-stop-a-push-when-the-local-wasmtime-is-not-the-pinned-one.md)）。
手元のテストが CI と違う版の wasmtime で走るのを防ぐためである。
照合は、push するチェックアウトの `scripts/fetch-wasmtime.sh --expected` の一行と、ビルドがリンクする wasmtime の `VERSION` の一行を比べる。
ビルドがリンクする wasmtime は、`cabal.project.local` の `extra-lib-dirs` のうち `third_party/wasmtime/lib` で終わる最初のものの親のディレクトリであり、そのような行がなければチェックアウト自身の `third_party/wasmtime` である。
メインのチェックアウトから `cabal.project.local` を写した worktree では、メインのチェックアウトの wasmtime を比べる。
二つの一行が違うとき、`VERSION` がないとき、`--expected` が失敗したとき（対応しないプラットフォーム）は、push を止める。
照合は、一回の push に一度行い、push する ref がどれもブランチの削除のときは行わない。
照合はネットワークに出ず、ファイルを書かず、飛ばす仕組みもない。
止まったときは、標準エラーに示されたコマンドで wasmtime を取り直す。
wasmtime の版を上げるブランチを worktree から push するときは、その worktree で `scripts/fetch-wasmtime.sh` を走らせ、`cabal.project.local` の `extra-include-dirs` と `extra-lib-dirs` をその worktree の `third_party/wasmtime` に向ける。

### 固定しているネイティブライブラリ

出力の決定性を保つため、次のライブラリはバージョンを固定して使う。
バージョンを上げるときは ADR を作成する。

| ライブラリ | バージョン |
|---|---|
| emet | コミット e28b64ae |
| mimoid | コミット fb775e01 |
| sofel | v1.0.0-rc6 の後のコミット aa174521 |
| wasmtime | 48.0.12 |
| zlib | 1.3.2 |
| hyph-utf8（欧文の八つの言語のハイフネーションのパターン） | コミット 5684c0f |
| wasm のツールチェーン（ghc-wasm-meta の 9.10 の flavour） | ghc-wasm-meta のコミット 8079eb96、GHC 9.10.3.20260731、wasi-sdk（clang 21.1.8）、cabal 3.14.2.0 |
| cborg（wasm の版だけ） | 上流のコミット 6ef2791c |

固定の仕方は、ライブラリごとに違う。

- sofel は `scripts/fetch-sofel.sh` で固定した版のヘッダーと静的ライブラリを用意し、golem-font にリンクする。 [root ADR 0581](docs/adr/0581-use-sofel-for-shaping-and-font-processing.md)
  言語を指定しないシェイピングは、実行環境のロケールによらず同じグリフと配置を使う。 [root ADR 0585](docs/adr/0585-keep-shaping-language-independent-of-process-locale.md)
- emet は `scripts/fetch-emet.sh` で固定したコミットのヘッダーと静的ライブラリを用意し、golem-emet にリンクする（[root ADR 0659](docs/adr/0659-embed-tett23-emet.md)）。
- zlib は Hackage の `zlib-clib` 1.3.2 を同梱するバージョンとして使う（`cabal.project` で固定）。
- wasmtime はプラットフォームごとの C API の配布物を `scripts/fetch-wasmtime.sh` で取得する（SHA-256 を検証し、`third_party/wasmtime` に置く。`third_party/wasmtime/VERSION` の名前と SHA-256 がスクリプトのものと一致しなければ取り直す）。
- wasm の版（`golem.wasm`）のツールチェーンは、ghc-wasm-meta の配布物を `scripts/fetch-ghc-wasm.sh` で x86-64 の Linux と arm64 の macOS の向けだけ取得する（各アーカイブの SHA-256 と、`autogen.json` の SRI の値を 16 進に直したものを検証し、`third_party/ghc-wasm` に置く、[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)）。

wasm の版だけは、ネイティブの版と違うパッケージを使う（[docs/adr/0202](./docs/adr/0202-packages-that-do-not-build-for-wasm.md)）。
32 ビットで組めない cborg 0.2.10.0 の代わりに、上流のコミット 6ef2791c を `cabal.project.wasm` の `source-repository-package` で使う。

ライセンスの文書のうち、ビルドの環境から取れないものはリポジトリに置く。
`licenses/` には、配布物の `THIRD_PARTY_LICENSES/` に写すライセンスの文書のうち、ビルドの環境から取れないもの（`libwasmtime.a` に入った Rust のクレートなどの文書と、Alpine のパッケージが入れない文書と、wasi-sdk の配布物が持たない文書の `licenses/wasi-sdk/`）を置く（[docs/adr/0007](./docs/adr/0007-third-party-licenses.md)）。
`licenses/plugins/` には、見本のプラグインに入るものの著作権の表示とライセンスの文書を `scripts/plugin-licenses.sh` で生成して置く（[docs/adr/0133](./docs/adr/0133-third-party-licenses-of-sample-plugins.md)）。

### ビルドとテスト

GHC 9.10.3 と cabal-install 3.18.2.0 を ghcup で入れる。
`mise.toml` は ghcup の `bin` を `PATH` に加える。
`mise.toml` は、リリースノートを書く Claude Code のバージョンも固定する（`mise install` で入る）。
C と C++ のコンパイラも必要である。

最初に wasmtime と sofel を用意する。
スクリプトはライブラリの絶対パスを `cabal.project.local` に書き込む。
sofel の配布物がないターゲットで組むには Rust のビルド環境を使う。
ネイティブビルドでは、sofel と wasmtime が持つ Rust の例外処理シンボルを区別するため、macOS は `llvm-objcopy`、Linux は `objcopy` または `llvm-objcopy` を使う。

```bash
scripts/fetch-wasmtime.sh
scripts/fetch-sofel.sh
scripts/fetch-emet.sh
sh scripts/latex-import-wasm.sh
```

最後のコマンドは、`golem import latex` の wasm のモジュールを組み、初めて動かすときは wasm の道具（展開後に約 4 GB）を取る（[root ADR 0883](docs/adr/0883-run-latex-import-in-an-unprivileged-wasm.md)）。

見本の本をビルドする場合は、必要なフォントと画像も用意する。

```bash
sh samples/prepare.sh
```

その後にビルドし、テストする。

```bash
cabal build all
```

```bash
cabal test all
```

依存のバージョンは `cabal.project.freeze` で固定している。
このファイルを消してビルドすると、依存のバージョンが変わりうる。

golem のパッケージは `-Werror` でビルドするので、warning が一つでもあるとビルドが止まる（[docs/adr/0245](./docs/adr/0245-keep-the-warnings-of-ci-at-zero.md)）。
手元で warning を見ながら作業するときは、自分の `cabal.project.local` に次を書けば止まらない。

```
package *
  ghc-options: -Wwarn
```

この `cabal.project.local` は CI に持ちこめない。
`scripts/ci/werror.sh` が、`cabal.project.local` の `-Wwarn` を見つけて失敗する。

#### golden

golden（出力を固定したファイル）は tasty-golden で比べる。
tasty-golden は、golden のファイルがなければ作ってテストを通す。
CI は環境変数 `TASTY_NO_CREATE=true` を付けてテストを走らせるので、golden が欠けていると失敗する。
手元でも同じ条件で確かめるには、この変数を付ける。

```bash
TASTY_NO_CREATE=true cabal test all
```

出力を意図して変えたときは、パッケージを指定して `--accept` を付け、golden を書き直す。
`--accept` は tasty-golden を使うテストのスイートだけが受け付ける（`golem-cli-test`、golem-driver の `golem-driver-pdf-test`、`golem-driver-page-test`、`golem-driver-output-test`、`golem-driver-cli-test`、`golem-fmt-test`、`golem-font-test`、`golem-layout-test`、`golem-lsp-test`、`golem-pdf-test`、`golem-svg-test`）。
golem-driver と golem-font はほかのスイートも持ち、そちらは `--accept` を拒むので、スイートの名前まで指定する。
書き直したファイルの差分を読み、意図した変更だけであることを確かめてからコミットする。

```bash
cabal test golem-driver:golem-driver-output-test --test-options=--accept
```

#### 見た目の回帰テスト

見た目の回帰テストは、24 の入力の PDF を shem で 72 dpi の画像に描き、ページごとの SHA-256 を `scripts/visual/pages/` の参照と比べる（[docs/adr/0094](./docs/adr/0094-visual-regression-page-hashes-at-72-dpi.md)）。
入力には、機能を組み合わせた二冊の fixture（`examples/driver/complex-vertical` と `complex-horizontal`）を含む（[docs/adr/0175](./docs/adr/0175-complex-typesetting-fixture.md)）。
二冊は、出力の golden と決定性の検査（`scripts/determinism.sh` と `scripts/env-determinism/check.sh`）の入力でもある。
二冊の参照や golden を書き直すプルリクエストは、説明に、変わったページと変わった理由を書く（`CONTRIBUTING.md`）。

手元で動かすには、PDF のページを画像にするラスタライザ [shem](https://github.com/tett23/shem) が要る。
`scripts/visual/fetch-shem.sh` が、固定した版の shem を shem の release から取り、SHA-256 を確かめて `third_party/shem/` に入れる（[docs/adr/0093](./docs/adr/0093-fetch-shem-pinned-by-version-and-sha256.md)）。
取ったアーカイブは `third_party/downloads/` に残り、次からはその SHA-256 を照合して使う（[docs/adr/0243](./docs/adr/0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md)）。

```bash
scripts/visual/fetch-shem.sh
```

shem の配布物があるのは macOS の aarch64 と、Linux の x86-64 と aarch64 だけである。
ほかの環境（x86-64 の macOS など）では、shem の固定した版のタグを `cargo build --release` でビルドし、実行ファイルのパスを環境変数 `SHEM` に入れる。
`SHEM` の shem も、`shem --version` が固定した版でなければ使われない。

`scripts/visual/run.sh` が、入力を組み、shem を取り、比べるまでを続けて行う。
PDF の見た目を意図して変えたときは、golden と同じく `--accept` を付けて参照を書き直し、どのページが変わったかを参照の差分で確かめてから、同じプルリクエストに入れる。

```bash
GOLEM="$(cabal list-bin -v0 golem)" scripts/visual/run.sh
GOLEM="$(cabal list-bin -v0 golem)" scripts/visual/run.sh --accept
```

#### 生成したモジュール

生成したモジュールは、生成のもとと一緒にコミットする。
パーサーは `modules/golem-parser/grammar/Golem.hpeg` から生成し、生成物をコミットする。
文法を変えたら生成し直す。
同じスクリプトが、ラベルを外した文法（`modules/golem-parser/test/StrippedGrammar.hs`）も生成する。
テストは、二つの文法が同じ入力を受理することを確かめる（[golem-parser ADR 0007](./docs/golem-parser/adr/0007-grammar-label-safety.md)）。
`%nomemo-repeat` の行を外した文法（`modules/golem-parser/test/MemoAllGrammar.hs`）も生成し、テストは、二つのパーサーが同じ構文木と構文エラーを返すことを確かめる（[golem-parser ADR 0015](./docs/golem-parser/adr/0015-disable-memoization-of-text-and-whitespace-repetitions.md)）。

コードの色分けの文法（`modules/golem-highlight/grammar/*.hpeg`）からは、言語ごとのパーサー（`modules/golem-highlight/src/Golem/Highlight/Grammar/`）を生成する（[root ADR 0856](./docs/adr/0856-colour-code-with-peg-hs-grammars.md)）。
実行時に読む文法（`modules/golem-highlight/grammar/data/*.hpeg`）は、テキストのまま同じ場所のモジュール（`Data<言語>.hs`）に埋め込む（[root ADR 0873](./docs/adr/0873-read-colouring-grammars-at-run-time.md)）。

```bash
scripts/gen-parser.sh
```

golem-evaluate が埋め込む `VERSION` と `docs/diagnostics/` の文書も、`scripts/gen-embedded.sh` で生成したモジュール（`modules/golem-evaluate/src/Golem/Evaluate/Version/Embedded.hs` と `modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs`）をコミットする（[docs/adr/0434](./docs/adr/0434-split-evaluation-from-golem-driver.md)）。
golem-layout が埋め込む分綴のパターン（`modules/golem-layout/data/hyphenation/` の `.pat.txt` と `.hyp.txt`）も、同じスクリプトで生成したモジュール（`modules/golem-layout/src/Golem/Layout/Hyphenation/<言語>/Embedded.hs`）をコミットする（[root ADR 0779](./docs/adr/0779-embed-hyphenation-patterns-without-template-haskell.md)）。
これらのファイルを変えたら、同じ変更で生成し直す。
golem のパッケージは、Template Haskell を使わない（[root ADR 0779](./docs/adr/0779-embed-hyphenation-patterns-without-template-haskell.md)）。

```bash
sh scripts/gen-embedded.sh
```

#### 組版の見本

[examples](examples/README.md) から、golem-driver がテストに使うプロジェクトを開ける。
各プロジェクトは、`manifest.toml` のあるディレクトリを Aleph で開くか、必要なフォントを用意してからそのディレクトリで `golem build` を実行する。

[samples](samples/README.md) には、組版の結果を人が見るための見本の本を置く。
リリースには、見本の本の PDF をまとめた zip を添える。
見本の本の一覧と zip の作り方は、[仕様書](docs/specifications.md#組版の見本) にある。

#### パブリックドメインの fixture

見本の本の『テンペスト』と『蟹工船』（`samples/tempest/` と `samples/kanikosen/`）と、テストの fixture の `examples/driver/pd/` の十冊は、`scripts/fixtures/fetch-public-domain.sh` が原文を取得して作る。
原文の変換は `modules/golem-fixtures` の実行ファイル `golem-fixtures` が行う。
このパッケージはリリースの配布物に入らない（[docs/adr/0023](./docs/adr/0023-fixture-converters-without-python.md)）。

```bash
GOLEM=$(cabal list-bin golem) scripts/fixtures/fetch-public-domain.sh
```

十冊はフォントをコミットしない。
そのディレクトリで `golem build` を実行する前に、`scripts/fixtures/copy-fonts.sh` で『蟹工船』と『テンペスト』のフォントを写す（[docs/adr/0026](./docs/adr/0026-ten-public-domain-fixtures.md)）。

十冊をどこまで組むかは、環境変数で決まる。
golem-driver のテストは十冊をエラーなしに検査し、環境変数 `GOLEM_PD_BOOKS` が `1` ならすべてのターゲットに組む。
`0` や `yes` などほかの値は、付けていないのと同じに扱う（[docs/adr/0074](./docs/adr/0074-test-switches-by-environment-variables.md)）。
CI の `build` ジョブは `GOLEM_PD_BOOKS=1` を付けてテストを走らせ、十冊をすべてのターゲットに組む（[docs/adr/0058](./docs/adr/0058-run-skipped-checks-in-ci.md)）。
手元では、変数を付けたときだけ組む。
組まずに検査だけで済ませた冊数は、テストの結果の後に標準エラー出力へ一行で出る。

```bash
scripts/fixtures/copy-fonts.sh
GOLEM_PD_BOOKS=1 cabal test golem-driver --test-options='-p 0026'
```

#### 外部ツールを使うテスト

いくつかのテストは、外部ツールを使う。
CDDL のスキーマへの適合の検査は、Rust の `cddl` クレートの CLI（0.10.7）を使う。
`PATH` にあるか `GOLEM_CDDL` で指定した場合だけ実行され、CI では必ず実行する。

```bash
cargo install cddl --version 0.10.7 --locked
```

ほかに、PDF の構造の検査は qpdf を、プラグインの配布のテストは openssl を使う。
プラグインを読み込むテストは、wat で書いたテスト用のプラグインを WABT の `wat2wasm` で wasm に直す（[root ADR 0495](./docs/adr/0495-no-src-code-only-for-tests.md)）。
これらの外部ツールがないと、それを使うテストは `SKIP` と表示されて飛ばされる。
tasty は `SKIP` を通ったテストとして数えるので、飛ばした数はテストのスイートの最後に、ツールごとに標準エラー出力へ一行で出る（`3 tests skipped: qpdf is not installed (GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes them failures)` の形）。

`GOLEM_REQUIRE_EXTERNAL_TOOLS=1` を付けると、ツールがないことがテストの失敗になる。
値は `1` だけが有効であり、`0` や `yes` などは付けていないのと同じに扱う（[docs/adr/0074](./docs/adr/0074-test-switches-by-environment-variables.md)）。
CI はこれを付けて実行する。
この振る舞いを持つテストの補助は、テストスイートだけが使うパッケージ `modules/golem-test-support` にある（[docs/adr/0028](docs/adr/0028-shared-test-support-package.md)）。

### CLI のビルド

`golem` コマンドの実行ファイルは、`golem-cli` パッケージの `exe:golem` である。
wasmtime を取得したあとで、次のコマンドを実行すると、実行ファイルを `~/.local/bin` に置く。

```bash
GOLEM_COMMIT=$(git rev-parse HEAD) cabal install exe:golem --installdir="$HOME/.local/bin" --install-method=copy --overwrite-policy=always
```

`GOLEM_COMMIT` は、どのソースからビルドしたかを実行ファイルに埋め込む環境変数で、付けなくてもビルドできる（[root ADR 0800](docs/adr/0800-keep-the-last-good-pdfs-outside-build.md)）。

`--installdir` を変えれば、ほかのディレクトリにも置ける。
そのディレクトリを `PATH` に加えておけば、`golem` で呼び出せる。

インストールせずに使う場合は、`cabal build exe:golem` でビルドし、`cabal list-bin golem` で実行ファイルのパスを調べる。
`cabal run golem -- --help` のように、`cabal run` から呼び出してもよい。

sofel、wasmtime、zlib は静的にリンクする。
macOS でビルドした実行ファイルは OS 標準のライブラリだけに依存するので、同じアーキテクチャの macOS であれば、実行ファイルだけをコピーして使える。

Golem のバージョンの正本はリポジトリの根の `VERSION` である。
バージョンを変えるときは、`VERSION` と全パッケージの cabal ファイルの `version` を一緒に書き換える（手順は [CONTRIBUTING.md](./CONTRIBUTING.md) の「タグとリリース」）。

### マニュアル

マニュアルの原稿は、使い手のマニュアルの `manual/` と、開発者のマニュアルの `manual-dev/` の二つの Golem のプロジェクトである（[docs/adr/0024](./docs/adr/0024-manual-audiences-and-policy.md)）。
書き方の方針は [docs/manual-policy.md](./docs/manual-policy.md) にある。
次のスクリプトで組める。

```bash
GOLEM="$(cabal list-bin golem)" sh scripts/manual/build.sh             # 二冊とも
GOLEM="$(cabal list-bin golem)" sh scripts/manual/build.sh manual-dev  # 一冊だけ
```

このスクリプトは、プロジェクトごとに、組む前の準備、組版、ライセンスの写しを順に行う。
`GOLEM` を省くと、`PATH` にある `golem` を使う。

1. 奥付の版とコミットのハッシュを `common/build-info.gm` に書く（`scripts/manual/build-info.sh`）。
2. マニュアルの書体（Noto Serif JP、Noto Sans JP、Source Serif 4、Source Sans 3、Source Code Pro。どれも SIL Open Font License 1.1）を、バージョンを固定した配布元から取得して SHA-256 を検査し、`fonts/` に置く（`scripts/manual/fetch-fonts.sh`。二回目からは検査だけを行う）。
3. `golem build --target pdf --target html` で組み、出力を `build/` に書く。
   エラー、警告、notice のどれか一つでも出れば失敗し、マニフェストに `silence-notices` があれば組む前に失敗する。
4. 組めたら、プロジェクトの `LICENSE`（CC0 1.0）を `build/html/LICENSE` に、`fonts/LICENSE-*`（SIL Open Font License 1.1 の全文）を `build/html/fonts/` に写す。
   組んだ HTML はフォントのファイルをそのまま含むので、その隣にライセンスの文書を置くためである（[docs/adr/0082](./docs/adr/0082-manuals-under-cc0.md)）。

プロジェクトに `LICENSE` がなければ、組む前に失敗する。

`build-info.gm` は生成物で、Git では管理しない。
マニュアルを `golem check` や LSP で開く前に、一度 `sh scripts/manual/build-info.sh manual`（開発者のマニュアルは `manual-dev`）を実行する。
実行しないと、奥付の `@import` の先がないエラー（G03002）になる。
Git のリポジトリの外で組むときは、環境変数 `GOLEM_MANUAL_COMMIT` と `GOLEM_MANUAL_TAG` で値を渡す。
スクリプトのテストは `scripts/manual/test.sh` にある。

#### 図の原稿と輪郭

二つのマニュアルの SVG の図は、`manual/images/src/` と `manual-dev/images/src/` の SVG が原稿である。
SVG を直したら、`sh scripts/manual/outline-figures.sh` で、文字を輪郭にした一つ上の `images/` の SVG を作り直し、両方をコミットする（`sh scripts/manual/outline-figures.sh manual workflow` のように、マニュアルと図を選べる）。
このスクリプトは Inkscape 1.x を使うので、図を直すときだけ Inkscape を入れておく（`INKSCAPE` で実行ファイルを選べる）。
組むときには実行しないので、マニュアルを組むだけなら Inkscape は要らない。
輪郭の SVG が原稿から作られたことは、`sh scripts/manual/check-figures.sh` で確かめられる（CI も確かめる）。

原稿の SVG の書き方には、輪郭を作る手順から来る制約がある。
Inkscape に渡す前に、`scripts/manual/outline-prepare.sh` が原稿の写しを直し、輪郭の文字を Chromium が原稿を描く位置に置く。
このため、原稿の `text` の要素は一行に書いて中に `halt` の `tspan` のほかに要素を置かず、`dominant-baseline` と `writing-mode` を決める CSS の規則も一行に書く。
縦書きの文字列に、隣り合う全角の約物を置かない（置くとスクリプトが止まる）。
原稿を開いて確かめるブラウザーは Chromium の系統のものにする（Safari では縦書きが輪郭と違って描かれる）。

図の隣り合う約物は、本文と同じ空きで組む（[docs/adr/0239](./docs/adr/0239-decide-the-conditions-of-the-outlined-figure-check-and-the-punctuation-of-figure-sources.md)）。
原稿の `<style>` に `text { text-spacing-trim: space-all; }` と `tspan.halt { font-feature-settings: "halt"; }` を一行ずつ置き、半角に詰める約物を `<tspan class="halt">（</tspan>` のように一字ずつ包む。

包む字は、本文の既定のアキ量のセットから決まる（[docs/adr/0241](./docs/adr/0241-derive-the-punctuation-of-figure-sources-from-the-default-aki-set.md)）。
隣り合う二つの約物では、前の字の後ろと後ろの字の前の墨の外の空きの和から、本文の最適の空きを引いた量を詰める。

- 詰める量が 0 なら包まない。
- 詰める量が後ろの字の前の空きと等しければ後ろの字を、前の字の後ろの空きと等しければ前の字を包む。
- 中点類は包まない。

どの字を包むかは `scripts/manual/check-figures.sh` が確かめ、どちらの字を包んでも本文と同じ空きにならない組と、縦書きの中の隣り合う約物はエラーにする。
既定のアキ量のセットの値は、golem-layout のテストが書く `modules/golem-layout/test/golden/default-aki-set.tsv` から読む。
既定のアキ量のセットを変えたら、`cabal test golem-layout:golem-layout-test --test-options=--accept` でこのファイルを書き直し、`check-figures.sh` が失敗すれば図の原稿を直して輪郭を作り直す。

### 整形と検査

Haskell のコードは fourmolu 0.21.0.0 で整形し（設定は `fourmolu.yaml`）、hlint 3.10 で検査する。
どちらも CI の `format` ジョブで検査する。
CI の hlint は、GHC でビルドせず、hlint のリリースの x86-64 Linux 向けの配布物を `scripts/ci/fetch-hlint.sh` で取得して使う（[docs/adr/0009](./docs/adr/0009-ci-speed.md)）。

文書とマニュアルの原稿の表記（一文ごとの改行、ダッシュと中黒、用語）は、textlint で検査する（[docs/adr/0036](./docs/adr/0036-textlint-for-documents.md)）。
Node を入れてから `sh scripts/ci/textlint.sh` を実行する。
初めての実行で、`tools/textlint/package-lock.json` が固定したパッケージを `tools/textlint/node_modules/` に入れる。
`TEXTLINT_ARGS=--fix` を付けると、直せる違反を直す。
文書はファイルごとに並べて検査し、何も報告しなかったファイルを `tools/textlint/.cache/` に覚えて、文書も規則も変わらなければ次から検査を省く（[docs/adr/0258](./docs/adr/0258-textlint-per-file-jobs-and-a-cache-of-clean-results.md)）。
規則と、止めた規則の理由は [tools/textlint/README.md](./tools/textlint/README.md) にある。

Golem のビルドとテストは Node を使わない。
エディタ向けの構文の定義のテスト（`tools/editors/test.sh`）は、textlint と同じく Node を使う。

### CI

プルリクエストと `main` への push で走る CI は、二つのワークフローからなる。
`.github/workflows/docs.yml` は ADR とドキュメントを、`.github/workflows/ci.yml` はコードを検査する（[docs/adr/0021](./docs/adr/0021-docs-workflow-and-ci-gate.md)）。

ほかに、決まった時刻か決まった変更で走るワークフローがある。

- 夜間に `main` で走る `.github/workflows/race.yml` と `.github/workflows/enum.yml` と `.github/workflows/browser.yml` と `.github/workflows/wasm-tests.yml`。
- 毎日一回 wasmtime のアドバイザリと action の固定を照合する `.github/workflows/advisories.yml`。
- Alloy のモデルを変えたときと週に一度走る `.github/workflows/models.yml` と、そのモデルの重いコマンドを夜間に走らせる `.github/workflows/models-nightly.yml`。

CI の時間は `sh scripts/ci/ci-critical-path.sh` で測る。
ローカルの再利用ワークフローを再帰的に展開し、直列のジョブは足し、並列のジョブと matrix の脚は最も長い時間を使う。
呼出元の時間と子の時間は二重に数えず、ランナーの順番待ちは含めない。
外部の再利用ワークフロー、読めない呼出先、循環、対応しない実行済みか実行中のジョブがあれば、理由を出して計測を中止する。
`--needs` は呼出元の依存関係、`--graph` は展開した依存グラフを表示する（[root ADR 0472](./docs/adr/0472-count-reusable-workflows-in-ci-timing.md)）。
保存したジョブの JSON も引数に渡せる。
API の入力は changes ジョブの `GITHUB_WORKFLOW_SHA` の記録、古い実行では最初のマージ版の checkout のログから、実行版を確定する。
PR の `headSha` は実行版と異なることがあるため代用しない。
`workflow_revision` を持つ保存入力は該当コミットを Git の履歴から読む。
API の計測では不足するコミットを同じリポジトリの origin から取得する。
保存入力に同じ版の `workflow_files` もあれば、その内容を使い、Git オブジェクトの取得は不要である。
どちらの指定もない保存入力は `--workflow FILE` のファイルを使う。

#### どのジョブを走らせるか

変更が README、CONTRIBUTING、調査記録など、ビルドやテストが読まないと確認した文書だけなら、CI はビルドとテストを省く（[root ADR 0681](docs/adr/0681-docs-only-ci.md)）。
文書、ADR、監査とベンチマークの記録の検査は続ける。
`scripts-linux` は action の固定を確かめ、Node の準備とスクリプトのテストを省く。
コード、設定、ビルドやテストが読む文書（たとえば `docs/diagnostics/` の文書）が一つでも変わると、CI はビルドとテストを実行する。

プルリクエストでは、ベース側のスクリプトが分岐点からヘッドまでの差分を分類する。
既存ブランチへの push では、push の前後のコミットを比べる。
ファイルを移動した場合は、移動元と移動先の両方を調べる。
変更を分類できないときも、ビルドとテストを実行する。

`main` の保護の規則が必須とする検査は、`ci`、`adr`、`manual`、`textlint` の四つである。
同じプルリクエストに新しいコミットを push すると、走っている前の実行は取り消される。

CI の所要時間の記録は `docs/ci-timings/` に置き、`scripts/ci/timings.sh` で作る。
`ci.yml` のステップ「qpdf is installed」と「epubcheck is installed」の結果（`conclusion`）を、実行ごとに数えるには、`scripts/ci/step-timeouts.sh <日時> <回数>` を使う（[docs/adr/0230](./docs/adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)）。

#### 文書のワークフロー（docs.yml）

- `adr`：コミット済みの ADR と記録（`docs/audit/`、`docs/audits/`、`docs/benchmarks/`、`docs/benchmark/`）が変更されていないこと、文書の中の ADR の参照にリンクがあること、各 ADR がステータスの行をちょうど一つ持つこと、ステータスの変更が許された状態遷移であることを検査する。
- `manual`：プルリクエストで、`docs/markup.md` か `docs/specifications.md` を変えたのに `manual/` も `manual-dev/` も変えていないこと、`CONTRIBUTING.md` か `CONTRIBUTING.en.md` を変えたのに `manual-dev/` を変えていないことを検査する（`scripts/manual/check-updated.sh`）。
  `main` への push では省く。
- `textlint`：`tools/textlint/` の規則のテストを実行し、`docs/` の文書（ADR と記録を除く）、README.md、CONTRIBUTING.md、変更で加わった ADR、二つのマニュアルの原稿の表記を textlint で検査する（`scripts/ci/textlint.sh`、[docs/adr/0036](./docs/adr/0036-textlint-for-documents.md)）。
  何も報告しなかったファイルのキーをキャッシュに保つ（[docs/adr/0258](./docs/adr/0258-textlint-per-file-jobs-and-a-cache-of-clean-results.md)）。
- `anchors`：`docs/diagnostics/` の文書か `modules/golem-evaluate/src/Golem/Evaluate/Explain.hs` を変えたプルリクエストと `main` への push で、GitHub の API が描いた `docs/diagnostics/` の各文書の HTML に、その文書のすべての diagnostic のコードの見出しの `id`（`user-content-g01017` の形）があることを確かめる（`scripts/ci/github-anchors.sh`）。
  API から引けないフォークのコミットは飛ばし、`main` への push で確かめる（[docs/adr/0235](./docs/adr/0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)）。

#### コードのワークフロー（ci.yml）

`ci.yml` のジョブは次のとおりである。

##### `changes`

`changes` は、次のことを確かめ、変更のパスから、ビルドが要るかと、macOS でのスクリプトのテストが要るかを決める。

- ビルドが読む `docs/` の下の文書が一覧にあること。
- 全パッケージが `-Werror=incomplete-patterns` でビルドされること（`scripts/ci/incomplete-patterns.sh`、[docs/adr/0027](./docs/adr/0027-exhaustive-command-dispatch-by-types.md)）。
- 全パッケージのすべてのコンポーネントが `-Werror` でビルドされること（`scripts/ci/werror.sh`、[docs/adr/0245](./docs/adr/0245-keep-the-warnings-of-ci-at-zero.md)）。
- `unsafePerformIO` の使用が一覧のとおりであること（`scripts/ci/unsafe-io.sh`、[docs/adr/0034](./docs/adr/0034-fewer-unsafe-perform-io.md)）。
- `modules/` のプログラムが実行中に capability の数を変えないこと（`scripts/ci/rts-capabilities.sh`）。
- すべてのテストのスイートが、(`x86_64`, `aws`)、(`x86_64`, `azure`)、(`aarch64`, `azure`) のアーキテクチャと実行機のクラウドの組のそれぞれに、時間の上限を一つずつ持つこと（`scripts/ci/suite-limits.sh --check`、[ADR 0292](./docs/adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)、[root ADR 0532](./docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md)）。
- プラグインの ABI のバージョンが直前のリリースからの ABI の変更に合っていること（`scripts/ci/abi-version.sh`、[docs/adr/0052](./docs/adr/0052-plugin-abi-version-bump-rule.md)。直前のリリースが `v1.0.0` 以降なら、ABI の変更の予告と patch の規則も）。
- プラグインの ABI のバージョンが `Golem.Doc.IR`、`Golem.Plugin`、CDDL の三か所で一致すること（`scripts/ci/abi-version-agree.sh`、[root ADR 0738](./docs/adr/0738-design-and-validate-ir-and-plugin-abi.md)）。
- 直前のリリースが `v1.0.0` 以降なら、diagnostic のコードが 1.x の約束を守っていること（`scripts/ci/diagnostic-codes.sh`、[docs/adr/0174](./docs/adr/0174-compatibility-promises-for-1-0.md)）。

スクリプトのテストは `scripts-linux` に分け、ビルドがその終わりを待たないようにしている（[docs/adr/0097](./docs/adr/0097-ci-same-path-before-build-and-env-check-runner.md)）。

##### `scripts-linux`

`scripts-linux` は、スクリプトのテストを `ubuntu-24.04` で実行する。
対象は、`scripts/ci/`、`scripts/manual/`、`scripts/env-determinism/`、`scripts/visual/` のスクリプトと、手でだけ動くスクリプト（`scripts/gen-vertical-orientation.sh`、`scripts/fixtures/` の二本、`scripts/plugin-licenses.sh`、`scripts/wasmtime-advisories.sh`）と、`scripts/gen-embedded.sh` のテスト（`scripts/ci/test.sh`、`scripts/manual/test.sh`、`scripts/env-determinism/test.sh`、`scripts/visual/test.sh`、`scripts/test.sh`、[docs/adr/0078](./docs/adr/0078-tests-for-release-and-hand-run-scripts.md)、[docs/adr/0093](./docs/adr/0093-fetch-shem-pinned-by-version-and-sha256.md)）である。
`scripts/ci/test.sh` は、`modules/` の Haskell のソースの `unsafe` の FFI の呼び出しが `scripts/ci/unsafe-ffi.tsv` の一覧のとおりであることと、どの `foreign import` も `safe` か `unsafe` を書くことも確かめる（[root ADR 0435](./docs/adr/0435-call-long-ffi-functions-safely.md)）。
ワークフローのすべての action がコミットの SHA と版の注釈で指定されていることも、`scripts/ci/actions-pins.sh check` で確かめる（[docs/adr/0296](./docs/adr/0296-pin-every-github-action-by-commit-sha.md)）。
`changes` の判定を待つ。
文書だけの変更では action の固定を確かめ、スクリプトのテストを省く（[root ADR 0681](docs/adr/0681-docs-only-ci.md)）。

##### `build` と `build-outputs`

`build` は、x86-64 と aarch64 の Linux でビルドとテストを行う。
出力を作るランナーは、`build` と同じ手順を走らせるジョブ `build-outputs` に分ける（[root ADR 0814](./docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。
10 分で終わらないテストのスイートは `scripts/ci/suite-timeout.sh` が止めて失敗にする。
終わったスイートは、かかった秒を標準エラーに一行で書き、その秒が `scripts/ci/suite-limits.tsv` のアーキテクチャと実行機のクラウド（`scripts/ci/runner-cloud.sh`）の組ごとの上限を超えれば失敗にする。
上限は、直近の `main` への push の 20 回の中央値 m から `max(10, ceil(2 × m))` で決める（[ADR 0292](./docs/adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)、[root ADR 0532](./docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md)）。

行の帯の区間を調べる `golem-geometry-test` は、頂点数ごとに 80 個の多角形を両方の塗り規則と 55 通りの帯で検査する。
80 個を選んだ CI の結果は、[行の帯の区間の列挙テストの計測記録](docs/benchmarks/2026-12-05-strip-interval-test-samples.md) にある。

ビルドの後に、生成物と出力を確かめる。
生成したパーサーが文法と一致すること、`scripts/gen-embedded.sh` で生成した golem-driver、golem-evaluate、golem-layout のモジュールが `VERSION`、`docs/diagnostics/` の文書、分綴のパターンと一致すること（[docs/adr/0203](./docs/adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)、[root ADR 0779](./docs/adr/0779-embed-hyphenation-patterns-without-template-haskell.md)）を確かめる。
`scripts/determinism.sh` の出力を作り、その中で `manual/` と `manual-dev/` を notice も含めて diagnostic を一つも出さずに組む。

x86-64 では、さらに次のことを行う。

- EPUB が epubcheck を通ることを確かめる。
- 組んだ二つのマニュアルの PDF と HTML を成果物 `manual` と `manual-dev` として上げる。
- 見た目の回帰テストの 24 の PDF を `scripts/visual/build.sh` で組んで成果物 `visual-pdfs` として上げる（[docs/adr/0095](./docs/adr/0095-visual-job-in-ci.md)）。
- `outputs` が、すべてのパッケージのソースの tarball を `cabal sdist all` で作る。
  `.cabal` の `extra-source-files`、`extra-doc-files`、`data-files` のワイルドカードがチェックアウトのファイルに一つも当たらなければ、`cabal install` と同じく失敗する（[docs/adr/0452](./docs/adr/0452-check-the-file-lists-of-the-packages-with-cabal-sdist-in-ci.md)）。
- 実行の環境を変えても出力が変わらないことを `scripts/env-determinism/check.sh` で確かめる。
  プルリクエストでは `--quick` で小さな入力だけを検査し、`main` への push とリリースではすべての入力を検査する（[docs/adr/0029](./docs/adr/0029-environment-variation-determinism-test.md)、[docs/adr/0038](./docs/adr/0038-env-determinism-quick-on-pull-requests.md)）。

ジョブは、アーキテクチャごとに複数のランナーに分かれる（[docs/adr/0140](./docs/adr/0140-ci-split-test-runners-and-visual-pdfs-first.md)、[docs/adr/0155](./docs/adr/0155-split-aarch64-test-runner.md)）。
x86-64 では同じコミットを八つのランナーでビルドする。
`tests-driver-a` と `tests-driver-b` が golem-driver のテストのスイートを二つに分けて、`tests-rest-a`、`tests-rest-b`、`tests-rest-c` がそのほかのスイートを三つに分けて（振り分けは `scripts/ci/test-suites.sh` が `.cabal` から決める）受け持つ（[docs/adr/0416](./docs/adr/0416-shorten-the-build-of-the-pull-request-ci.md)、[docs/adr/0457](./docs/adr/0457-split-the-tests-rest-runner-in-two.md)）。
`tests-driver-a` は golem-driver-pdf-test、golem-driver-cli-test、golem-driver-global-test を、`tests-driver-b` は golem-driver-page-test、golem-driver-output-test、golem-driver-parallel-test を走らせる。
`tests-rest-a` は golem-emet-test、golem-parser-test、golem-typeset-test を走らせる。
`tests-rest-c` は golem-layout-test、golem-pdf-test、golem-test-support-test を走らせ、`tests-rest-b` は残りを受け持つ（[root ADR 0536](docs/adr/0536-shorten-the-rest-b-ci-critical-path.md)）。
rest の各脚は、`scripts/ci/run-rest-suites.sh` が一覧の順に一つずつ `cabal test --jobs=1 TARGET` を呼ぶ。
途中で失敗しても残りを実行し、一つでも失敗したら脚を失敗にする（[root ADR 0481](./docs/adr/0481-run-rest-test-suites-one-at-a-time.md)）。
driver の両脚は、従来どおり一覧を一度の `cabal test` に渡す。
`env` は環境を変える検査を受け持つ（[docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
aarch64 でも、x86-64 と同じ分け方のテストのランナーがスイートを受け持つ。

`build-outputs` は、x86-64 の `outputs` と `outputs-checks`、aarch64 の `outputs` の三つのランナーで走る。
x86-64 の `outputs` は、ほかのジョブが使う成果物（`editors-lsp`、`parser-fmt-manuscripts`、`sample-papers` の golem、`wasm-compare` が比べるネイティブの一覧、`verapdf` の PDF、`visual` の見た目の回帰テストの PDF）を作る。
`outputs-checks` は、そのほかの出力の手順（epubcheck、決定性の検査の出力、マニュアル）を受け持つ。
aarch64 の `outputs` は、決定性の検査の出力を受け持つ。
成果物を使うジョブは `build-outputs` を待ち、`build` のテストを待たない。

ランナーは、自分が使うものだけを組む（`scripts/ci/build-targets.sh`、[docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
テストのランナーは自分が走らせるテストのスイートを、出力と環境の検査のランナーは実行ファイルの `golem` だけを組む。
`tests-rest-a` は `peg-hs` も、`tests-rest-b` はテストのスイートが組まない `golem` のほかの、ネイティブで組める実行ファイルも組む。
GHC と cabal は一つのキャッシュから戻し、戻ったときは `haskell-actions/setup` を走らせない（[root ADR 0816](./docs/adr/0816-skip-the-haskell-setup-when-ghc-is-cached.md)）。
`build`、`build-outputs`、`cache-dist` は、ジョブ `native-deps` がアーキテクチャごとに一度だけ組んだ emet と sofel を、SHA-256 を照合してから使う（[root ADR 0815](./docs/adr/0815-share-emet-and-sofel-with-every-job-that-builds-golem.md)）。
`dist-newstyle` を保存するジョブ `cache-dist` は、保存するキャッシュがすべてを含むよう `cabal build all` で組む。
`ci` は `cache-dist` を待たないので、`cabal build all` はプルリクエストの CI の時間に入らない（[docs/adr/0416](./docs/adr/0416-shorten-the-build-of-the-pull-request-ci.md)）。
ビルドの計画を読む検査（`scripts/ci/test-only-deps.sh` と `scripts/ci/doc-deps.sh`）がどのランナーでもすべての部品を見るよう、計画を `cabal build all` のものに作り直し、組んだときの計画と要素の一覧が等しいことを `scripts/ci/same-plan.sh` で確かめる。

テストの道具は、ビルドと並べて入れる。
テストのラッパーは、すべての `cabal` のコマンドが同じ設定を読むように `cabal.project.local` に書き、qpdf と epubcheck はビルドの裏で入れる（[docs/adr/0037](./docs/adr/0037-ci-build-job-speedup.md)）。
qpdf は apt で入れ、止まったダウンロードを 30 秒で切って 3 回まで取り直す。
apt のミラーが遅いときのために、`apt-get update` と `install` の組も 80 秒で切り、3 回まで繰り返す。
二回目と三回目の前には、`dpkg --configure -a` で中断した dpkg の状態を戻す（[root ADR 0522](./docs/adr/0522-retry-the-apt-install-of-qpdf-in-ci.md)）。
epubcheck は apt を使わず、配布元（w3c/epubcheck）の release の zip（5.4.0）を `ci.yml` に書いた SHA-256 で検査して `scripts/ci/epubcheck-install.sh` で入れ、ランナーにもとからある Java 17 で動かす。
zip は版と SHA-256 をキーにキャッシュする（[docs/adr/0062](./docs/adr/0062-epubcheck-from-release-with-cache.md)）。
テストのランナーは、WABT の release の tarball（1.0.42）を、`ci.yml` に書いたアーキテクチャごとの SHA-256 で検査して `scripts/ci/wabt-install.sh` で入れ、`wat2wasm` を `/usr/local/bin` に置く（[root ADR 0495](./docs/adr/0495-no-src-code-only-for-tests.md)）。
`PATH` にもとからあるディレクトリに置くので、`PATH` は変わらない。

`env` は日本語のロケールを作り、ロケールを変えたシェイピングを検査する。
マニュアルのフォントはキャッシュか `scripts/manual/fetch-fonts.sh` で取る。
cabal は `PATH` をすべてのパッケージの設定に含めるので、`cabal build` より前に `PATH` を変えるのは、どのランナーでも同じディレクトリを足す GHC の手順だけとし、epubcheck は `cabal build` の後で `PATH` に足す（[docs/adr/0097](./docs/adr/0097-ci-same-path-before-build-and-env-check-runner.md)）。

`dist-newstyle` は、`main` への push とプルリクエストで GHC がモジュールをコンパイルしたときに、アーキテクチャごとに一つ動くジョブ `cache-dist` が保存する。
プルリクエストのキーは、`main` の族の後に `pr-<番号>-` とコミットのハッシュを続けたもので、`main` のキー（族の後にコミットのハッシュ）と前の部分で区別できる。
プルリクエストの次の push は、自分の最新の `dist-newstyle` を戻し、それが無ければ `main` の最新を戻す（[docs/adr/0045](./docs/adr/0045-split-x86-build-and-pull-request-cache.md)、[docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
プルリクエストのキャッシュは、ワークフロー `pr-caches.yml` が消す（[docs/adr/0228](./docs/adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) の I1 を [docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md) が置き換えた）。

##### `determinism`

`determinism` は、出力のハッシュを二つのアーキテクチャで比べる（[docs/adr/0071](./docs/adr/0071-determinism-check-compares-diagnostics.md)）。
比べるのは、決まった入力（`scripts/determinism.sh`。二つのマニュアル、機能を組み合わせた二冊の fixture（[docs/adr/0175](./docs/adr/0175-complex-typesetting-fixture.md)）と、diagnostics を出す `scripts/env-determinism/diagnostics/` を含む）の出力のハッシュと、マニュアルのほかの入力の diagnostics（標準出力と標準エラー出力のハッシュ）と終了コードである。

コミットをまたいだ出力の変化も見つける。
x86-64 の一覧からマニュアルの行を除いたものを、コミットした `scripts/determinism/hashes.txt` と `scripts/ci/determinism-hashes.sh` で比べる。
意図して出力を変えるプルリクエストとリリースのプルリクエストは、`scripts/determinism.sh --no-manuals` の出力で `hashes.txt` を書き直す（[docs/adr/0173](./docs/adr/0173-rc4-refactoring.md)）。

##### `visual`

`visual` は見た目の回帰テストである。
`build-outputs` を待ち、その x86-64 の `outputs` が上げた成果物 `visual-pdfs` を使う（ジョブの上限は 40 分、[root ADR 0814](./docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。

`visual-pdfs` を取り寄せ、固定した版の shem で 72 dpi の PPM に描き、ページごとの SHA-256 が `scripts/visual/pages/` の参照と一致することを `scripts/visual/check.sh` で確かめる。
shem は、shem のアーカイブを `third_party/downloads` に `scripts/visual/fetch-shem.sh` のハッシュをキーにキャッシュし、`fetch-shem.sh` を 10 分の上限で実行して取る。
戻したアーカイブは SHA-256 を照合してから展開する（[docs/adr/0243](./docs/adr/0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md)）。
比べる手順の上限は実時間の 600 秒である。

失敗したときは、`scripts/visual/report.sh` がジョブの要約に、shem が読めなかった PDF と、変わったページ（違う画素の数と矩形）を書く。
変わったページの前と後の画像と差分の画像、このコミットの参照の一覧は、成果物 `visual-diff` として上げる。
前の画像は、ベースのコミットか、その 20 個までの first-parent の祖先の `ci.yml` の push の実行の成果物 `visual-pdfs` から描くので、このジョブはトークンに `actions: read` を持つ（[docs/adr/0093](./docs/adr/0093-fetch-shem-pinned-by-version-and-sha256.md)、[docs/adr/0094](./docs/adr/0094-visual-regression-page-hashes-at-72-dpi.md)、[docs/adr/0095](./docs/adr/0095-visual-job-in-ci.md)、[docs/adr/0096](./docs/adr/0096-before-and-after-images-of-changed-pages.md)）。

##### `release-scripts`

`release-scripts` は、`VERSION` と全パッケージのバージョンの一致を検査する。
さらに、`mise.toml` に固定した版の Claude Code を、`notes` と同じ版と SHA-256 で固定した mise で入れて、`scripts/release/` のスクリプトのテスト（`scripts/release/test.sh`）を `GOLEM_REQUIRE_CLAUDE=1` で実行する（[docs/adr/0058](./docs/adr/0058-run-skipped-checks-in-ci.md)）。
テストは、リリースのときだけ動くスクリプト（アーカイブの作成と検査、GMP の版と取得、macOS のビルド）も、偽のコマンドでネットワークを使わずに動かす（[docs/adr/0078](./docs/adr/0078-tests-for-release-and-hand-run-scripts.md)）。

##### `scripts-macos`

`scripts-macos` は、macOS 15 のランナーで、`PATH` をシステムの道具（BSD 版の `awk`、`sed`、`find`、`grep`）だけにして、`scripts/` の下の六本のテスト（`scripts/ci/test.sh`、`scripts/manual/test.sh`、`scripts/env-determinism/test.sh`、`scripts/release/test.sh`、`scripts/test.sh`、`scripts/visual/test.sh`）を、`scripts/ci/run-all.sh` で同時に、600 秒の期限を付けて実行する（[docs/adr/0079](./docs/adr/0079-shell-tests-on-macos.md)、[docs/adr/0154](./docs/adr/0154-scripts-macos-tests-at-once-with-deadline.md)）。
`scripts/`、`.github/`、`tools/`、`mise.toml` のどれも変えないプルリクエストでは省く（[root ADR 0817](./docs/adr/0817-run-the-macos-script-tests-only-for-script-changes.md)）。

##### `format`

`format` は、fourmolu と hlint で検査する。

##### `plugins`

`plugins` は、`extensions/` の Rust のクレート（見本のプラグインと、それを書く補助のクレート `golem-plugin-sdk`）のテストを実行する。
コミットした `extensions/*.wasm` が、`extensions/rust-toolchain.toml` の版のツールチェーンでソースから作ったバイト列と一致することを `extensions/build.sh --check` で確かめる（[docs/adr/0106](./docs/adr/0106-sample-plugins-in-rust.md)、[root ADR 0604](./docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)）。
`licenses/plugins/` が、依存のクレートとツールチェーンから作り直したものと一致することを `scripts/plugin-licenses.sh --check` で確かめる（[docs/adr/0133](./docs/adr/0133-third-party-licenses-of-sample-plugins.md)）。

##### `editors`

`editors` は、`tools/editors/` のエディタ向けの構文の定義を `tools/editors/test.sh` で検査する（[docs/adr/0170](./docs/adr/0170-emet-editor-support.md)、[docs/adr/0231](./docs/adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。
確かめるのは次のことである。

- 生成した tree-sitter のパーサーが `grammar.js` と一致すること。
- tree-sitter と TextMate の文法のテスト。
- 二つの形式が同じ見本で同じ分類になること。
- テストの原稿と二つのマニュアルのすべての `.gm` と `.emet` を tree-sitter が誤りなく読むこと。

テストの道具は `tools/editors/package-lock.json` で固定し、tree-sitter の実行ファイルの SHA-256 を照合する。
あわせて、`tools/editors/helix/test.sh` で、`tools/editors/README.md` の Helix の手順のとおりに Helix 25.07.1 が二つの文法を作り、パーサーと強調の問い合わせを見つけることを確かめる。
Helix は版とアーカイブの SHA-256 で固定する。
文書だけの変更では `editors` を省く。

##### `editors-lsp`

`editors-lsp` は、ヘッドレスの Neovim 0.12.6 で、golem lsp とエディタの文法を `tools/editors/nvim/test.sh` で確かめる（[docs/adr/0231](./docs/adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。
確かめるのは、位置の符号化、diagnostic の列の丸め、notice の severity と quickfix と `silence-notices`、空白の semantic tokens とその強調のグループ、`style.toml` と `preflight.toml` の補完の一覧と選んだ後の行、`tools/editors/README.md` の nvim-treesitter を使わない手順である。
各テストの期待を反転すると失敗することも `--self-test` で確かめる。
`build-outputs` を待ち、その x86-64 の `outputs` が上げた成果物 `golem-linux-x86_64` を使う（[root ADR 0814](./docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。
Neovim は `tools/editors/fetch-nvim.sh` が版とアーカイブの SHA-256 で固定する。

##### `wasm` と `wasm-compare`

`wasm` は、PDF の組版を wasm の reactor モジュールにした `golem.wasm` を組む（[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)、[docs/adr/0202](./docs/adr/0202-packages-that-do-not-build-for-wasm.md)）。
`build` と同じく `changes` の `build` が真のときに、`build` と同時に走る。
`wasm-compare` は、`golem.wasm` がネイティブの `golem` と同じ PDF と diagnostics を返すことを確かめる（[root ADR 0814](./docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。

組む手順は次のとおりである。
ghc-wasm-meta の 9.10 の flavour のツールチェーンを `scripts/fetch-ghc-wasm.sh` で取る。
sofel の WASI 用のヘッダーと静的ライブラリは `scripts/fetch-sofel.sh --wasm` で用意する。
`cabal.project.wasm.freeze` の版が `cabal.project.freeze` と一致することを `scripts/ci/wasm-freeze.sh` で確かめてから、`cabal.project.wasm` で `golem-wasm` を組む。
組んだ直後の `golem.wasm` に例外処理の古い形の命令がないことを `scripts/wasm/legacy-eh.sh` で確かめる（Node で `--no-experimental-wasm-legacy-eh` を付けて検証する、[docs/adr/0238](./docs/adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)）。

組んだ `golem.wasm` は、二つの方法で確かめる。
一つめは `wasm` が、二つめは `wasm-compare` が受け持つ。
`setup-node` の Node LTS の `node:wasi` で `scripts/wasm/run.mjs` から動かし、エクスポートとインポート、読めない入力の枠、`[plugins]` を書いたマニフェスト（G06106）、同じインスタンスと新しいインスタンスでの繰り返しを確かめる。
`wasm` は、`scripts/wasm/compare.sh` で入力ごとの PDF と diagnostics の JSON と終了コードの SHA-256 の一覧を作り、`golem.wasm` とともに成果物 `golem-wasm` として上げる。
`wasm-compare` は、`wasm` と `build-outputs` を待ち、この一覧を、`build-outputs` の x86-64 の `outputs` がネイティブの `golem` で作った一覧 `wasm-native-list` と `diff` で比べる。

キャッシュは三つに分ける。
ツールチェーンと wasm の cabal の store と索引は一つのキャッシュ、ネイティブの GHC で組んだ `alex` と `happy` は別のキャッシュ、`dist-wasm` はコミットごとのキャッシュに置く。
`dist-wasm` を保存するのは `main` への push だけで、プルリクエストは `main` の `dist-wasm` を戻して変わったパッケージだけを組み、保存しない。
ビルドに関わる変更のあるプルリクエストごとに走らせる頻度は変えない（[docs/adr/0219](./docs/adr/0219-frequency-of-the-wasm-job-and-its-uncached-runs.md)）。
最後の `Times` のステップは、ツールチェーンのキャッシュが外れた理由（ツールチェーンを替えた、プロジェクトか freeze が `main` と違う、どれも同じなのに外れた）を `scripts/ci/wasm-cache.sh` で一行に書き、三つめ（キャッシュが消された）では `::notice::` の注釈を出してジョブは通す。
注釈を warning にしないのは、後述の `ci` ジョブの warning の検査でマージを止めないためである（[docs/adr/0427](./docs/adr/0427-warning-gate-and-jobs-without-logs.md)）。
ツールチェーンか freeze を替えるプルリクエストの最初の実行は 5 分を超えてよい（CONTRIBUTING の「GitHub Actions」）。

##### `verapdf`

`verapdf` は、`build-outputs` の x86-64 の `outputs` が上げる成果物 `conformance-pdfs` の PDF を、veraPDF で PDF/A-2a と PDF/UA-1 として検証する（`scripts/ci/verapdf.sh`、[docs/adr/0183](./docs/adr/0183-tagged-pdf-and-pdf-a.md)）。
`visual` と同じく `build-outputs` を待ち、`build` のテストを待たない（ジョブの上限は 20 分、[docs/adr/0244](./docs/adr/0244-take-verapdf-off-the-critical-path-of-ci.md)、[root ADR 0814](./docs/adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。

##### `caches`

`caches` は、`main` への push で、`build` と `wasm` が終わった後に（どちらかが失敗しても）走り、`main` の古い `dist-` のキャッシュを消す（[docs/adr/0228](./docs/adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md)）。
`gh cache list` で `main` の `dist-` のキャッシュの一覧を取り、三つの族（x86-64 と aarch64 の `dist-newstyle`、`dist-wasm`）のそれぞれで作った日時のいちばん新しいもの一つを残し、ほかの `dist-` のキャッシュを `scripts/ci/stale-dist-caches.sh` が選んで `gh cache delete` で消す。
消したキーと、消す前と後のキャッシュの量をジョブの要約に書く。
`ci.yml` でトークンに書き込みの権限（`actions: write`）を持つのはこのジョブだけで、`actions/checkout` のほかにアクションを使わず、ビルドもテストも走らせない。
失敗するとジョブは失敗になるが、`ci` はこのジョブを待たない。

##### `ci`

`ci` は、依存するジョブの結果を `scripts/ci/gate.sh` で検査する。
`changes` が成功してビルドは不要と判定した場合に限り、ビルドやテストを行うジョブの省略を認める。
`scripts-macos` だけは、`changes` が成功してスクリプトのテストは不要と判定した場合の省略も認める（[root ADR 0817](./docs/adr/0817-run-the-macos-script-tests-only-for-script-changes.md)）。
必要なジョブが失敗、中断または省略になると `ci` も失敗する。
別の step で、同じ実行の終わったジョブ（省かれたもの、step を一つも走らせずに取り消されたもの、`ci` 自身を除く）のログを読み、`scripts/ci/warnings-allowed.tsv` にない warning がないことを確かめる（`scripts/ci/job-logs.sh`、`scripts/ci/log-warnings.sh`、[docs/adr/0245](./docs/adr/0245-keep-the-warnings-of-ci-at-zero.md)、[docs/adr/0427](./docs/adr/0427-warning-gate-and-jobs-without-logs.md)）。
ジョブの一覧は全ページを取得し、取得が利用上限に達したら最大 60 分待つ（[Golem ADR 0349](./docs/adr/0349-retry-ci-job-list-on-rate-limit.md)）。
step を一つも走らせずに取り消されたジョブは、ジョブの一覧の `steps` が空のものである。
あるジョブのログが取れなくても残りのジョブのログを読み、すべてを読んだ後で、取れないログがあるか、読むジョブが一つも無ければ失敗する。

#### 定期に走るワークフロー

`docs.yml` と `ci.yml` のほかのワークフローは、次のとおりである。
夜間の `race.yml`、`enum.yml`、`browser.yml`、`wasm-tests.yml`、`models-nightly.yml`、`debug-rts-nightly.yml` は、毎日一回 `main` で起動し、前回の成功した実行から `main` が変わっていれば走る（判定は `scripts/ci/race-needed.sh`）。
`workflow_dispatch` で手で起動すると、判定せずに走らせる。
権限は `contents: read` と `actions: read` だけである。

`debug-rts-nightly.yml` は、見張りを使う 8 つのスイートと Haskell のスレッド一覧を確かめるスイートを debug の RTS で走らせる（[root ADR 0529](./docs/adr/0529-add-a-ninth-suite-that-checks-the-thread-list.md)）。

##### `models.yml` と `models-nightly.yml`

- `models.yml` の `models`：`docs/*/models/` を変えたプルリクエストと `main` への push と週に一度、版と SHA-256 で固定した Alloy 6.2.0 の jar で、モデルのコマンドを一つずつ並べて走らせ、解の有無が同じディレクトリの `expected.txt` のとおりであることを確かめる（`scripts/models/check.sh`、上限は 30 分、[docs/adr/0235](./docs/adr/0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)）。
- `models-nightly.yml` の `prepare`、`nightly`：`scripts/ci/race-needed.sh` に `models-nightly.yml` を渡して判定し、`expected.txt` には重すぎるコマンドを挙げた同じディレクトリの `nightly.txt` のコマンドを、一つのジョブに一つずつ同時に走らせ、解の有無が `nightly.txt` のとおりであることを確かめる（`scripts/models/check.sh -f nightly.txt`）。
  一つのコマンドの上限は 5.5 時間（`TIMEOUT=19800`）で、時間切れは失敗にせず、注釈とジョブの要約に書く。
  結果の違いと Alloy の失敗だけを失敗にする（[docs/adr/0242](./docs/adr/0242-run-the-heavy-commands-of-the-alloy-models-every-night.md)）。

##### `advisories.yml`

`advisories.yml` は、毎日一回と `workflow_dispatch` で走り、固定したものを上流と照合する。
プルリクエストでは走らない。
権限は `contents: read` だけである。

- `wasmtime`：固定した wasmtime の版を bytecodealliance/wasmtime のリポジトリのアドバイザリと `scripts/wasmtime-advisories.sh` で照合する。
  当たるアドバイザリがあるか、読めないアドバイザリがあれば失敗し、スケジュールの実行の失敗の通知がメンテナーに届く（[docs/adr/0157](./docs/adr/0157-check-wasmtime-pin-against-advisories.md)、[docs/adr/0166](./docs/adr/0166-read-wasmtime-advisory-ranges-as-written.md)）。
- `actions`：ワークフローで固定した action を上流と照合する。
  `scripts/ci/actions-pins.sh verify` で注釈のタグが固定したコミットを指すことを、`latest` で固定した版が上流のいちばん新しい版で、Node 24 以降か composite で動くことを確かめる。
  外れれば失敗し、メンテナーが `update` で書き換えたプルリクエストを出す（[docs/adr/0296](./docs/adr/0296-pin-every-github-action-by-commit-sha.md)）。

##### `race.yml`

`race.yml` の `race` は、並行の競合を探すテスト（`golem-driver-parallel-test`、`golem-font-race-test`、`golem-font-test` の並行のテスト）を `GOLEM_RACE_TESTS=40` で走らせる（[docs/adr/0075](./docs/adr/0075-race-search-repetitions.md)）。

`GOLEM_RACE_TESTS` は、競合を探すテストの回数に掛ける数である（1 以上の整数。未設定なら 1）。
プルリクエストの CI は設定せず、今の回数で走らせる。

`race` は、競合を探すテストの後に、同じコミットの `golem` を組み、プルリクエストの CI が走らせない二つのテストを走らせる（[root ADR 0415](./docs/adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md)）。
どちらの段も `!cancelled()` を持ち、前の段が落ちても走る。

- rc4 との比較：`gh release download` で v0.1.0-rc4 の `golem-v0.1.0-rc4-x86_64-linux.tar.gz` と `SHA256SUMS` を取り、`SHA256SUMS` と、`race.yml` に固定した SHA-256 の両方で照合してから展開する。
  その後、`experiments/syntax/*-release.mjs` の四つに、rc4 の `golem` と、このコミットで組んだ `golem` を渡し、[ADR 0341](./docs/adr/0341-revise-retire-listing-src.md) から [ADR 0343](./docs/adr/0343-revise-retire-table-src.md) の I3 と I4、[ADR 0344](./docs/adr/0344-revise-retire-legacy-style-formats.md) の I3 から I5 の rc4 の側を確かめる。
  v1.0.0 のリリースの後は、この段を消してよい。
- 端末のテスト：ランナーの ruby で `modules/golem-cli/test/repl/terminal.rb` を走らせ、PTY の上の `golem repl emet` を確かめる（[ADR 0348](./docs/adr/0348-revise-emet-expression-repl.md) の R4 の端末の部分と R7）。
  ランナーに ruby が無ければ、段は失敗する。
  段の名前と失敗のメッセージは、[root ADR 0415](./docs/adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md) が決めたとおり `root ADR 0348 I4, I7: ` で始まる（I4 と I7 は、[ADR 0348](./docs/adr/0348-revise-emet-expression-repl.md) の不変条件の 4 番目と 7 番目、R4 と R7 を指す）。

`race.yml` が落ちたら、落ちたテストの名前と、ログに出たシードとサイズ（tasty-hedgehog が `--hedgehog-replay` に渡す形で書く）と、実行の URL と head のコミットを添えて issue を立てる。
手元では、`GOLEM_RACE_TESTS=40 cabal test golem-driver-parallel-test` のように同じ回数で試し、`--hedgehog-replay` で落ちた例を再現する。

##### `enum.yml`

`enum.yml` の `enum` は、`scripts/ci/race-needed.sh` に `enum.yml` を渡して判定し、不変条件を小さな入力のすべてで確かめるテストを、範囲ごとの段（step）で走らせる（[docs/adr/0204](./docs/adr/0204-pagination-invariants-by-exhaustive-small-inputs.md)、[docs/adr/0208](./docs/adr/0208-widen-lightweight-formal-methods.md)）。
段ごとに、すべてを調べる上限と、その一つ上の段から抜き取る入力の数を環境の変数で渡し、すべての段の和を 60 分以内に収める（ジョブの上限は 90 分）。
範囲の段はどれも `!cancelled()` を持ち、前の段が落ちても走る。

`enum` は、時間を量る段と範囲の段の和の 60 分を、実行ごとに判定する（[root ADR 0415](./docs/adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md)）。
時間を量る段と範囲の段は、`shell: sh scripts/ci/enum-budget.sh step {0}` で走り、それぞれの始めと終わりの時刻（`date +%s`）を `$RUNNER_TEMP/enum-steps.tsv` に書き残す。
ジョブの最後の段は、`if: ${{ !cancelled() }}` で走り、`scripts/ci/enum-budget.sh judge` が、各段の書き残した時刻から和を数え、3600 秒を超えたらジョブを失敗にする。
ちょうど 3600 秒は通り、すべての段を省いた実行（main が変わっていない）は和が 0 で通る。
判定は GitHub の API を読まない。

範囲の段の前の段（`scripts/ci/enum-timings.sh`）は、時間を量る。
範囲ごとのテストを上限の変数を渡さずにプルリクエストと同じ設定で走らせ、範囲ごとの壁時計の時間と和を予算（範囲ごとに 10 秒、和で 30 秒）と並べた表にして、ジョブの要約とログに書く（[ADR 0281](./docs/adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md)）。
範囲の時間は、`cabal list-bin` で求めたテストの実行ファイルを直接走らせた時間で、`cabal test` の起動の時間を含まない。
時間が予算を超えても、この段は落ちない。
`workflow_dispatch` の入力 `timings` を付けて起動すると、この段だけを四つのジョブで走らせ（範囲の段は走らせない）、後の `medians` のジョブが四つの表の範囲ごとと和の中央値を予算と並べて要約に書く（`enum-timings.sh --median`）。
予算と比べるのは、この中央値である（[ADR 0286](./docs/adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md)）。

範囲の段と、プルリクエストの CI が同じテストを調べる範囲は、次のとおりである。

- 改ページの段：golem-layout のテスト（「pagination invariants」の「every input」のうち「keep options」でないもの）を `GOLEM_ENUM_DEPTH=5` と `GOLEM_ENUM_PAGINATION_SAMPLES=5000000` で走らせる。
  プルリクエストの CI は、同じテストを要素 3 個まで調べ、抜き取らない。
- 段落の分け方の段：golem-layout のテスト（「pagination invariants」の「keep options」の「every input」）を `GOLEM_ENUM_KEEP_DEPTH=4` と `GOLEM_ENUM_KEEP_SAMPLES=5000000` で走らせ、要素 4 個までのすべての入力と、要素 5 個の入力の抜き取りを調べる。
  プルリクエストの CI は、同じテストを要素 3 個まで調べ、抜き取らない（[ADR 0304](./docs/adr/0304-check-the-keep-options-up-to-4-elements-and-draw-5-every-night.md)）。
- 行分割の段：golem-layout のテスト（「line breaking invariants on every small input」）を `GOLEM_ENUM_LINES_DEPTH=3` と `GOLEM_ENUM_LINES_SAMPLES=5000000` で走らせる。
  本文の中のコードの 18 の部品の並びも、同じ部品の数と行の幅まで調べる（抜き取らない）。
  プルリクエストの CI は、同じテストを部品 2 個まで 4 字までの行で調べ（正規形と縦組みと R7 は部品 1 個まで。行の調整の `"balanced"` と伸びの上限は毎晩だけ）、抜き取らない（[docs/adr/0209](./docs/adr/0209-line-breaking-invariants-by-exhaustive-small-inputs.md)、コードの並びは [golem-layout ADR 0034](./docs/golem-layout/adr/0034-line-breaks-between-japanese-characters-in-inline-code.md) と [golem-layout ADR 0045](./docs/golem-layout/adr/0045-break-inline-code-after-hyphens-and-full-stops-to-avoid-loose-lines.md)）。
  `[lang fr]` の区間と R1 は、[ADR 0276](./docs/adr/0276-hyphenate-words-by-the-patterns-of-their-language.md) と [ADR 0282](./docs/adr/0282-record-what-the-implementations-of-adr-0274-and-0275-decided.md) が毎晩に移したものを、[ADR 0286](./docs/adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) の量り方でプルリクエストに戻した。
- 引用の印の段と語の途中の境目の段：引用の印の段は、golem-layout のテスト（「GOLEM_ENUM_CITE_DEPTH」）を `GOLEM_ENUM_CITE_DEPTH=3` で走らせ、語の途中の境目の段は、golem-layout のテスト（「GOLEM_ENUM_JOINED_DEPTH」）を `GOLEM_ENUM_JOINED_DEPTH=3` で走らせる。
  プルリクエストの CI は、どちらも部品 2 個まで調べる（[docs/adr/0277](./docs/adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)、[ADR 0280](./docs/adr/0280-breaks-between-latin-word-boxes-follow-the-joined-word.md)）。
- 行の調整の順の段：golem-layout のテスト（「order of JLReq」の「every small input」）を `GOLEM_ENUM_LINES_DEPTH=3` で走らせ、三つの順を 5 字までの行で調べる。
  プルリクエストの CI も、三つの順を 4 字までの行で調べる。[ADR 0286](./docs/adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) の量り方でプルリクエストに戻した（[docs/adr/0278](./docs/adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
- 表の列の幅の段：golem-layout のテスト（「GOLEM_ENUM_TABLE_DEPTH」）を `GOLEM_ENUM_TABLE_DEPTH=5` で走らせ、`columnWidths` を幅 5 まで列 4 個まで、`tableColumnWidths` を幅 4 まで列 3 個まで調べる。
  プルリクエストの CI は、それぞれ幅 4 まで列 3 個までと、幅 3 まで列 3 個まで調べる（[ADR 0295](./docs/adr/0295-column-widths-of-tables-by-exhaustive-small-inputs.md)）。

2026-11-10 にブランチで起動した四回の実行（[ADR 0281](./docs/adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md) の 8）では、段の時間は次のとおりだった。

| 段 | 一回目 | 二回目 | 三回目 | 四回目 |
|---|---|---|---|---|
| 改ページ | 17 分 21 秒 | 12 分 18 秒 | 12 分 16 秒 | 12 分 19 秒 |
| 行分割 | 30 分 4 秒 | 20 分 45 秒 | 20 分 56 秒 | 25 分 49 秒 |
| 改行しない範囲 | 28 秒 | 20 秒 | 19 秒 | 20 秒 |
| 引用の印 | 5 分 11 秒 | 3 分 44 秒 | 3 分 45 秒 | 3 分 53 秒 |
| 境目 | 2 分 8 秒 | 1 分 30 秒 | 1 分 30 秒 | 1 分 54 秒 |
| 行の調整の順 | なし | なし | なし | 10 秒 |
| 時間を量る段を含めた和 | 55 分 42 秒 | 38 分 59 秒 | 39 分 8 秒 | 44 分 54 秒 |

四回とも、改ページの段では保持の設定の列挙が I6 の違反で落ちた。
行分割の段では、初めの三回は抜き取りが I4 の違反で 1 分ほどで止まった。
四回目は、その違反を直した後で、すべて通った。
段の和は、どの回も 60 分に収まった。
時間を量る段の和（プルリクエストの設定）は、ランナーによって 22.48 秒から 28.91 秒であった。

保持の設定の段を分けた後（[ADR 0304](./docs/adr/0304-check-the-keep-options-up-to-4-elements-and-draw-5-every-night.md)）に、ブランチで毎晩の設定のまま起動した四回の実行（42837473529、42848615465、42859556574、42869707002）では、段の時間は次のとおりだった。

| 段 | 一回目 | 二回目 | 三回目 | 四回目 |
|---|---|---|---|---|
| 時間を量る段 | 34 秒 | 35 秒 | 31 秒 | 24 秒 |
| 改ページ | 9 分 43 秒 | 9 分 46 秒 | 8 分 25 秒 | 6 分 46 秒 |
| 保持の設定 | 2 分 18 秒 | 2 分 20 秒 | 2 分 1 秒 | 1 分 38 秒 |
| 行分割 | 36 分 59 秒 | 37 分 22 秒 | 32 分 55 秒 | 26 分 12 秒 |
| 行の調整の順 | 15 秒 | 15 秒 | 14 秒 | 11 秒 |
| 改行しない範囲 | 14 秒 | 14 秒 | 12 秒 | 25 秒 |
| 引用の印 | 6 分 9 秒 | 6 分 12 秒 | 5 分 46 秒 | 4 分 30 秒 |
| 境目 | 4 分 10 秒 | 4 分 14 秒 | 3 分 43 秒 | 2 分 57 秒 |
| 表の列の幅 | 13 秒 | 12 秒 | 11 秒 | 9 秒 |
| 和 | 60 分 35 秒 | 61 分 10 秒 | 53 分 58 秒 | 43 分 12 秒 |

初めの三回は、[ADR 0305](./docs/adr/0305-leave-soft-hyphens-in-or-next-to-a-no-break-range-out-of-i8.md) を入れる前のコミットで、改行しない範囲の段が I8 の違反で落ちた。
四回目は、[ADR 0305](./docs/adr/0305-leave-soft-hyphens-in-or-next-to-a-no-break-range-out-of-i8.md) を入れた後のコミットで、すべて通った。
保持の設定の段の中央値は 2 分 10 秒、段の和の中央値は 57 分 17 秒だった。
60 分の予算は、段の和の中央値ではなく、実行ごとの和で判定する（[root ADR 0415](./docs/adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md)）。
一回目と二回目は、行分割の段が 37 分ほどかかり、和が 60 分を超えた。
今は判定の段があるので、このような実行は失敗で終わる。

`enum.yml` が落ちたら、表示された最も小さい入力と、実行の URL と head のコミットを添えて issue を立てる。
手元では `GOLEM_ENUM_DEPTH=5 GOLEM_ENUM_PAGINATION_SAMPLES=5000000 cabal test golem-layout-test --test-option=-p --test-option='/pagination invariants/&&/every input/&&!/keep options/'`、`GOLEM_ENUM_KEEP_DEPTH=4 GOLEM_ENUM_KEEP_SAMPLES=5000000 cabal test golem-layout-test --test-option=-p --test-option='/pagination invariants/&&/keep options/&&/every input/'`、`GOLEM_ENUM_LINES_DEPTH=3 GOLEM_ENUM_LINES_SAMPLES=5000000 cabal test golem-layout-test --test-option=-p --test-option='/line breaking invariants on/'` で同じ入力を調べる。

##### `browser.yml`

`browser.yml` の `prepare`、`chromium`、`safari` は、`scripts/ci/race-needed.sh` に `browser.yml` を渡して判定して走る（[docs/adr/0234](./docs/adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)、[docs/adr/0239](./docs/adr/0239-decide-the-conditions-of-the-outlined-figure-check-and-the-punctuation-of-figure-sources.md)）。
ビルドはしない。

- `prepare`：成果物 `golem-wasm`、`wasm-native-list`、`manual`、`manual-dev`、`golem-linux-x86_64` のそろった最新の成功した `main` の `ci.yml` の実行からそれらを取り、`scripts/browser/fixtures/` と figures の fixture の HTML を組んで、成果物 `browser-inputs` として上げる。
  偽の WebDriver のサーバーに対する `scripts/browser/test/unit.test.mjs` もここで走る。
- `chromium`（`ubuntu-24.04`）：版と SHA-256 で固定した `chrome-headless-shell` と Deno と wasmtime の C API で、次の検査を走らせる（[docs/adr/0238](./docs/adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)）。
  HTML の検査、輪郭の SVG の文字の検査（この検査だけ `--font-render-hinting=none` で起動し、起動の引数を版の表に書く）、`scripts/browser/test/` の手で書いたページの検査、Deno、wasmtime の C API（`scripts/wasm/run-wasmtime.sh`）、Chromium の `golem.wasm` の一覧の比べ合わせと、`run-wasmtime.c` と `run.mjs` の `call` が同じ結果の枠を返すことの確かめと、入力の枠の上限を 64 バイトにしてビルドした `run-wasmtime.c` が 65 バイトの入力の枠を `golem_alloc` の前に終了コード 3 で止めることの確かめである（[docs/adr/0289](./docs/adr/0289-bound-the-input-and-the-memory-of-the-wasmtime-host.md)）。
- `safari`（`macos-15`）：`sudo safaridriver --enable` の後に、同じ検査を Safari で走らせ、macOS、像、Safari、`browserVersion` の版の表をジョブの要約に書く。
  輪郭の SVG の文字の検査では縦書きの文字列を判定に含めず、その数と差の最大を要約に書き、横書きの文字列は中心と大きさの差の上限を CSS の 8 画素にする。
  Safari の版は固定しない。

どの検査も前の検査の失敗で止まらず、`safari` の失敗も再実行も無視もしない。

##### `wasm-tests.yml`

`wasm-tests.yml` の `prepare`、`native`、`wasm`、`skips` は、`scripts/ci/race-needed.sh` に `wasm-tests.yml` を渡して判定して走り、`golem.wasm` のパッケージのテストのスイートと `golem-test-support-test`（`scripts/ci/test-suites.sh wasm`、[root ADR 0415](./docs/adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md)）を wasm32 とネイティブの両方で走らせる（[docs/adr/0293](./docs/adr/0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)）。
`ci.yml` のキャッシュを戻すだけで、保存しない。

- `wasm`：スイートを `cabal.project.wasm-tests` で wasm32 に向けて組み、`scripts/wasm/run-suite.sh` で一つずつ Node の `node:wasi` で走らせる（`scripts/wasm/run-tests.mjs`）。
  スイートごとに空の `/tmp` を用意して後に消し、除外するテストの式が 65,536 バイトを超えれば、スイートを起動せずに失敗する（[docs/adr/0307](./docs/adr/0307-preopen-a-temporary-directory-at-tmp-for-the-wasm-tests.md)）。
  `scripts/wasm/test-failures.tsv` のテストを除いたテストが通るか SKIP になること、一覧のテストがそれだけで走らせると落ちることを確かめ、スイートごとの時間と OK、FAIL、SKIP の数をジョブの要約に書く。
  組めなかったスイートも要約に書き、ジョブを失敗にする。
- `native`：同じスイートをネイティブの GHC で、外部の道具（qpdf、cddl、pdfinfo、pdftoppm、wat2wasm）を `PATH` に置かずに走らせる。
- `skips`：wasm32 の SKIP がネイティブの SKIP に含まれること、一覧のテストがネイティブで通ることを `scripts/wasm/check-skips.sh` で確かめる。

#### プルリクエストのキャッシュのワークフロー（pr-caches.yml）

`pr-caches.yml` は、プルリクエストのキャッシュを、リポジトリのキャッシュの上限の下に保つ（[docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
`ci.yml` の実行が終わったとき（`workflow_run`）と、プルリクエストが閉じたとき（マージを含む、`pull_request_target`）に走り、`scripts/ci/pr-caches.sh` が選んだキャッシュを `gh cache delete` で消す。
消すのは次のものである。

- 開いていないプルリクエストの ref（`refs/pull/N/merge`）のキャッシュのすべて。`main` のキャッシュは消さない。
- 開いているプルリクエストの `dist-` のキャッシュのうち、アーキテクチャごとに作った日時の最も新しいもの以外。
- 合計が 9 GB（10^9 バイト）を超えていれば、開いているプルリクエストの `dist-` のキャッシュを、作った日時の古いものから、9 GB 以下になるまで。

二つの契機は、どちらも既定のブランチの定義で走るので、プルリクエストはこのワークフローを書き換えられない。
ワークフローは何もチェックアウトせず、`pr-caches.sh` を既定のブランチから API で取る。
トークンに `actions: write` を与えるのは、このワークフローのジョブと、`main` への push だけで走る `ci.yml` の `caches` だけで、プルリクエストで走る `ci.yml` のジョブには与えない。

#### リリースのワークフロー（release.yml）

`.github/workflows/release.yml` は、`v` で始まるタグの push、`workflow_dispatch`、週に一度の `schedule`（月曜の 15:17 UTC）で動く（[docs/adr/0004](./docs/adr/0004-binary-distribution-and-release.md)、[root ADR 0781](./docs/adr/0781-restore-the-release-workflow.md)）。
`workflow_dispatch` では、配布物を作って検査し、そのコミットのリリースノートを書くところまでを行い、リリースは作らない。
`schedule` では、`main` の配布物を作って検査し、`ci`、`determinism`、`notes`、`release` は走らせない。
リリースノートを書く AI の API キーは、リポジトリの秘密情報 `ANTHROPIC_API_KEY` に置く。

- `ci`：`ci.yml` を再利用可能なワークフローとして呼ぶ。
  呼び出したワークフローは呼ぶジョブの権限までしか持てないので、`ci.yml` のジョブが求める権限（`visual`、`wasm`、`editors-lsp`、`verapdf` の `actions: read` と、`main` への push でだけ走る `caches` の `actions: write`）を与える。
  `actions: write` を受け取るのは `caches` だけで、タグの push では `caches` は走らない。
  ほかのジョブが `actions: write` を求めないことと、ジョブが求めない権限を与えないことは、`scripts/ci/test.sh` が確かめる（[ADR 0287](./docs/adr/0287-keep-actions-write-of-the-ci-call-in-release-yml-for-the-caches-job-alone.md)）。
- `version`：`scripts/release/check-version.sh` で `VERSION` とタグを検査し、タグのコミットが `main` に含まれることを確かめる。
  タグの push では、`scripts/release/check-patch.sh` で、タグが patch（`X` と `Z` が 1 以上）かを決め、patch なら基準のリリース（同じ `X.Y` のプレリリースでない最新のタグ）を `patch` ジョブに渡す。
  patch なのに基準のリリースがなければ失敗する（[docs/adr/0174](./docs/adr/0174-compatibility-promises-for-1-0.md)、[docs/adr/0212](./docs/adr/0212-patch-release-check-on-the-inputs-of-the-previous-release.md)）。
- `build`：Linux の二つのアーキテクチャでは Alpine のコンテナの中で musl に静的にリンクして、macOS では `macos-15` でビルドし、アーカイブを作る。
  `THIRD_PARTY_LICENSES/` を決めたリンクマップも成果物として上げる。
- `smoke`：アーカイブを別のランナーと、`alpine` と `debian:stable-slim` のコンテナの中で展開して動かす。
  `golem new` の雛形と sample のビルドが diagnostics を一つも出さない（notice も含む）こと、`golem new --no-fonts` が置くべきフォントの一覧のほかに何も書かないことを確かめる（[docs/adr/0080](./docs/adr/0080-release-smoke-checks-diagnostics.md)）。
- `wasm`：`ci.yml` の `wasm` と同じ手順で `golem.wasm` を組み、`scripts/wasm/run.mjs` の検査を通し、x86-64 の Linux のアーカイブの `golem` と PDF と diagnostics が一致することを `scripts/wasm/compare.sh` で確かめてから、`scripts/release/package-wasm.sh` で `golem-<タグ>-wasm32-wasi.tar.gz`（`golem.wasm`、`LICENSE`、`THIRD_PARTY_LICENSES/`、`README`）を作る。
  `THIRD_PARTY_LICENSES/` は `scripts/release/licenses.sh --wasm` が作り、wasm の GHC の GMP の版は `scripts/release/gmp-version.sh` を `GMP_GHC=wasm32-wasi-ghc` で動かして調べる（[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
  作ったアーカイブは、`scripts/release/check-wasm-archive.sh` で、`golem.wasm`、`LICENSE`、`README`、[ADR 0199](docs/adr/0199-pdf-typesetting-as-wasm-reactor.md) の 8 の挙げる文書と `.sha256` を持つことを確かめる（[docs/adr/0230](./docs/adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)）。
- `patch`：タグが patch のときだけ、x86-64 の Linux のアーカイブの `golem` で、基準のリリースの木の見た目の回帰テストの入力を組み、その木の参照と比べ、基準のリリースに `scripts/determinism/hashes.txt` があれば PDF の行を除いて比べる（`scripts/release/check-patch-output.sh`）。
  入力は基準のリリースのものなので、patch の前にマニュアルや fixture の原稿を直しても結果は変わらない。
  `release` ジョブはこのジョブを待つ（[docs/adr/0212](./docs/adr/0212-patch-release-check-on-the-inputs-of-the-previous-release.md)）。
- `determinism`：三つの配布物と CI のビルドの、`scripts/determinism.sh` の出力を比べる。
- `notes`：`mise.toml` で固定した Claude Code を、版と SHA-256 で固定した mise（[docs/adr/0085](./docs/adr/0085-pin-mise-version-in-workflows.md)）で `jdx/mise-action` を使って入れ、`scripts/release/write-notes.sh` でリリースノートを書き、`notes.md` を成果物として上げる。
  権限は `contents: read` だけである（[docs/adr/0044](./docs/adr/0044-release-workflow-hardening.md)）。
- `release`：タグの push のときだけ、下書きのリリースを作る。
  添えるのは、`SHA256SUMS`、来歴の証明、GMP のソース、x86-64 の Linux の配布物で組んだ二つのマニュアルの PDF と HTML（`golem-manual-<タグ>` と `golem-dev-manual-<タグ>`）、二つのリファレンスの HTML（`golem-reference-<タグ>` と `golem-reference-dev-<タグ>`、[docs/adr/0832](./docs/adr/0832-write-the-online-reference-in-gm.md)）、コミットした見本のプラグイン（`extensions/*.wasm`、[docs/adr/0106](./docs/adr/0106-sample-plugins-in-rust.md)）、そのライセンスの文書のアーカイブ（`golem-plugins-licenses-<タグ>.tar.gz`、[docs/adr/0133](./docs/adr/0133-third-party-licenses-of-sample-plugins.md)）、`notes` が書いたリリースノートである。
  その後に、下書きの `SHA256SUMS` を下ろして `dist/` のファイルと照らし、上げたアーカイブのそれぞれに `gh attestation verify` を走らせる（[docs/adr/0230](./docs/adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)）。
  Node と Claude Code は入れない。

## License

[MIT](./LICENSE) © tett23

ただし、二つのマニュアルの `manual/` と `manual-dev/`（`fonts/` を除く）と、そこから組んだ PDF と HTML は、[CC0 1.0](./manual/LICENSE) で公開している（[docs/adr/0082](./docs/adr/0082-manuals-under-cc0.md)）。
マニュアルの PDF に埋め込んだフォントと、HTML と一緒に配るフォントは、SIL Open Font License 1.1 のままである。
