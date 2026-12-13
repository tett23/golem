# golem

## Overview

Golem は、コマンドラインと CI で動く組版システムである。
原稿は `.gm` のテキストで書き、同じ入力から常に同じバイト列の PDF、EPUB、HTML、テキストを出力する。
EPUB は、zip の圧縮に使うライブラリ（zip-archive と zlib）の版も同じ Golem のビルドなら、本からの相対位置を保ってプロジェクトを移しても、ファイル全体がバイト単位で一致する（[Golem ADR 0361](docs/adr/0361-epub-byte-determinism.md)）。

Golem の振る舞いと計画は、次の文書に分けて書いている。

- 仕様：[docs/specifications.md](./docs/specifications.md) と [docs/markup.md](./docs/markup.md)
- 文字を表示する部品に段落スタイルと文字スタイルを適用する設計原則：[組版の自由](./docs/specifications.md#組版の自由)
- 用語：[docs/glossary.md](./docs/glossary.md)
- どのバージョンで何を扱うか：[docs/roadmap.md](./docs/roadmap.md)
- 互換の約束：[docs/compatibility.md](./docs/compatibility.md)

互換は 1.0.0 から守る。
Golem は 1.0.0 から、原稿の記法、設定、CLI、出力、プラグインの ABI、JSON の diagnostics、diagnostic のコードの互換を守る。
守る範囲と守らないもの、互換を壊してよい条件、廃止の手順は [docs/compatibility.md](./docs/compatibility.md) にある（[docs/adr/0174](./docs/adr/0174-compatibility-promises-for-1-0.md)）。
1.0.0 より前は、互換を壊すことがある。

マニュアルは二つあり、どちらも Golem 自身で組んで、リリースのアセットに添えている（[docs/adr/0022](./docs/adr/0022-manual-as-typesetting-sample.md)、[docs/adr/0024](./docs/adr/0024-manual-audiences-and-policy.md)）。

- 使い手のマニュアル：PDF（`golem-manual-<タグ>.pdf`）と HTML（`golem-manual-<タグ>-html.tar.gz`）。原稿は [`manual/`](./manual/)。
- 開発者のマニュアル：PDF（`golem-dev-manual-<タグ>.pdf`）と HTML（`golem-dev-manual-<タグ>-html.tar.gz`）。原稿は [`manual-dev/`](./manual-dev/)。

リリースの前のものは、CI の `build` ジョブの成果物（`manual` と `manual-dev`）で読める。
マニュアルの読み手と書き方の方針は [docs/manual-policy.md](./docs/manual-policy.md) にある。

関数とプラグインには、それぞれ見本がある。
`golem repl emet` で Emet の式を一つずつ試せる。
本を作る人が自分の本のために書く関数（Emet の `.emet`）の見本と、プログラムを書く技術者が作って配るプラグインの見本は、どちらも [`extensions/`](./extensions/) にある（[root ADR 0604](docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)）。
見本の一覧と使い方、自分で関数やプラグインを作るときの案内は [extensions/README.md](./extensions/README.md)（英語は [extensions/README.en.md](./extensions/README.en.md)）にある。

Golem が同梱する `@table` と `@import` の Emet 実装は、素材の読み込みや取り込みの登録を driver に要求する（[root ADR 0570](docs/adr/0570-use-typed-driver-effects-for-emet-commands.md)）。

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

見本のプラグイン（`<名前>.wasm`）に入るクレートと Rust の標準ライブラリのライセンスは、リリースに添えた `golem-plugins-licenses-<タグ>.tar.gz` にある（[docs/adr/0133](./docs/adr/0133-third-party-licenses-of-sample-plugins.md)）。

### Aleph のフォントの外部承認

Golem のプロジェクトを開いて編集する GUI のアプリの Aleph は、フォントの埋め込みと同梱を確かめるために、`golem build --font-approval` を外部プロセスとして起動する（[root ADR 0591](./docs/adr/0591-build-with-externally-approved-font-inputs.md)、[root ADR 0593](./docs/adr/0593-distribute-font-approval-cli.md)）。
このオプションを持つ配布物は、まだリリースしていない。
`v0.1.0-rc4` までのアーカイブの `golem` は外部承認に対応しておらず、Aleph は互換性の問題を示して出力を止める。
最初の対応リリースは、リリースの検査を通ったアーカイブのタグとしてここに記録する。

対応リリースのアーカイブは、上の手順どおりに展開し、`~/.local/bin/golem` に置く。
macOS の Aleph は、このパスの実行ファイルを起動する。
置いた実行ファイルが外部承認に対応しているかは、次の二つで確かめる。

```bash
golem --version
golem build --help | grep -e --font-approval -e --staging-dir
```

一つ目は `golem` とバージョン（タグから先頭の `v` を除いた文字列）を表示し、二つ目は `--font-approval` と `--staging-dir` の行を表示する。
Aleph が起動した実行ファイルとアーカイブの中身が同じかは、`shasum -a 256 ~/.local/bin/golem` の値をアーカイブの `golem` の値と比べて確かめる。

### wasm の版

`golem-<タグ>-wasm32-wasi.tar.gz` の `golem.wasm` は、同じ版の `golem build --target pdf` と同じ手順で PDF を組む WebAssembly の reactor モジュールである（[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
ファイルを読まず、プロジェクトのファイルをバイト列で受け取って、PDF と diagnostics の JSON を返す。
インポートは WASI（preview 1）の `wasi_snapshot_preview1` だけで、前もって開くディレクトリ（preopen）を要らない。

ネイティブの `golem` と比べると、できることが二つ少ない。
プラグインの機能はなく、`[plugins]` かプラグインのフィルタの `[[filters]]` を書いたプロジェクトは G06106 になる。
ビルドのオプション（プロファイル、トンボ、`--no-notices`、`--verbose`）は受け取らず、`golem build --target pdf` の既定で組む。

動かす実行環境は、wasm の標準化された例外処理に対応した版でなければならない。
`golem.wasm` は、wasm の例外処理の標準化された形（exnref の形）を使い、古い形（legacy exceptions）を使わないからである。
対応した最初の版は、Chrome 137、Firefox 131、Safari 18.4、Node 24.15、Deno 2.3.2、wasmtime 47 である。

Node の `node:wasi` で動くことは、CI で確かめている。
夜ごとの `.github/workflows/browser.yml` が、Deno 2.9.8 の `node:wasi` と、wasmtime 50.0.1 の C API のホスト（`scripts/wasm/run-wasmtime.c`）と、`browser_wasi_shim` を使う Chromium（Chrome for Testing 157.0.8103.50）と Safari（macOS のランナーのもの）でも、ネイティブの `golem` と同じ PDF と diagnostics を返すことを確かめている（[docs/adr/0234](./docs/adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)、[docs/adr/0238](./docs/adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)）。
Chromium と Safari では、ページの Worker の中で `golem.wasm` を動かす（[docs/adr/0309](./docs/adr/0309-run-golem-wasm-in-a-worker-of-the-browser-page.md)）。

エクスポートは C の ABI の次の五つと `hs_init` で、ホストは `_initialize` を一度、`hs_init(0, 0)` を一度呼んでから使う。

| 名前 | 型（C） | 働き |
|---|---|---|
| `golem_alloc` | `uint8_t *golem_alloc(uint32_t len)` | 入力のバッファを確保する |
| `golem_free` | `void golem_free(uint8_t *p)` | `golem_alloc` と結果のバッファを解放する |
| `golem_build_pdf` | `uint8_t *golem_build_pdf(const uint8_t *in, uint32_t len)` | 入力の枠を読んで組み、結果の枠を返す |
| `golem_result_len` | `uint32_t golem_result_len(const uint8_t *r)` | 結果の枠（と `golem_version` の値）の長さ |
| `golem_version` | `uint8_t *golem_version(void)` | `VERSION` の値（UTF-8） |

`golem_build_pdf` に渡す入力の枠は、プロジェクトのファイルを並べたものである。
入力の枠は、ファイルごとに、パスの長さ（`uint32` のリトルエンディアン）、パス（UTF-8）、中身の長さ（同じ）、中身を続けたものである。
パスはプロジェクトのルートからの相対パスで、`.` と `..` と空の区間を含まない正規化した形（`manifest.toml`、`fonts/NotoSerifJP-Regular.otf` など）とし、同じパスを二度書かない。

返る結果の枠は、状態の 1 バイト、PDF の長さと PDF、diagnostics の JSON の長さと JSON である（長さはどれも `uint32` のリトルエンディアン）。

- 状態 0 は組んだことを表し、エラーで PDF がなければ PDF の長さが 0 になる。
- 状態 1 は入力の枠を読めないことを表し、二つの長さはどちらも 0 である。

JSON は `golem build --target pdf --format json` が標準エラーに書くものと同じバイト列である。
ホストの例は [scripts/wasm/run.mjs](./scripts/wasm/run.mjs) にあり、アーカイブの `README` にも同じことを書いている。

アーカイブの `THIRD_PARTY_LICENSES/` には、`golem.wasm` にリンクしたもの（wasm の GHC の RTS と boot のパッケージ、sofel、hyph-utf8、zlib、wasi-sdk の wasi-libc と libc++、GMP など）のライセンスと、golem-unicode の注記（実装に倣った libgrapheme と、表の元にした Unicode のデータのライセンス）がある。
GMP のソースは、ネイティブのアーカイブと同じくリリースに添えている。

## Usage

最初に、`golem new` でプロジェクトを作る。

```bash
golem new mybook
```

コマンドは次のとおりである。

| コマンド | 内容 |
|---|---|
| `golem new DIR [--language ja\|en] [--no-fonts] [--screen]` | プロジェクトを作る（下に詳しく書く） |
| `golem plugin lock` | マニフェストのプラグインを取得し、ハッシュを `plugins.lock` に書く |
| `golem plugin fetch` | `plugins.lock` のとおりにプラグインを取得してキャッシュに置く |
| `golem build [--target html\|epub\|text\|markdown\|pdf\|pdf-screen] [--profile dev\|prod] [--marks japanese\|western\|none] [--no-notices] [-v\|--verbose]` | 出力を `build/` に書く。`--target` は何度でも書ける。`--target` を省くと、画面で読む PDF（`pdf-screen`）を除く四つのターゲットをすべて作り、マニフェストに `[targets.markdown]` があれば Markdown も作る。`--marks` は PDF に付けるトンボ（既定は none）。`--no-notices` はその実行に限り notice を出さない。`--verbose`（`-v`）は info も出す |
| `golem specimen [--capabilities]` | 標準入力で見本原稿と書体を受け、隔離して組んだ PDF を標準出力に写す。呼び出し元は `--capabilities` で対応と契約版を調べる。 [root ADR 0688](docs/adr/0688-isolate-typesetting-for-font-specimens.md) |
| `golem check [--profile dev\|prod] [--marks japanese\|western\|none] [--no-notices] [-v\|--verbose]` | 出力を書かずに検査する |
| `golem preflight [--rules FILE] [--marks japanese\|western\|none] [--format human\|json]` | PDF を prod で組み、書かずに入稿の前の検査（プリフライト）を行う。設定は `--rules` のファイル、なければ `preflight.toml`、それもなければ組み込みの `print`。PDF を組めた場合は SHA-256、組めなかった場合はエラー件数と未検査の項目を出す |
| `golem stats [--chars-per-line N] [--lines-per-page N]` | PDF を書き出さずに本文の文字数、ワード数、組版後の行数を数え、ページ数に換算する（[Golem ADR 0355](docs/adr/0355-manuscript-statistics.md)） |
| `golem lint [--profile dev\|prod] [--no-notices] [-v\|--verbose]` | lint の規則を適用する |
| `golem fmt [--check] [FILE...]` | 原稿を整形し、表ファイルの先頭に続く BOM をすべて取り除き、改行を直す。通常の実行では対象フォルダーの `.DS_Store` も片付ける。旧記法は書き換えない |
| `golem migrate [--rule NAME]... [--check] [FILE...]` | 旧記法の原稿を、名前の付いた規則で今の記法に書き換える。`--list` で規則を一覧する（[root ADR 0657](docs/adr/0657-migrate-notation-with-named-rules.md)） |
| `golem lsp` | 標準入出力で LSP を話す。ワークスペースフォルダーを登録するクライアントには、一つのプロセスで複数のプロジェクトの文書に、文書を含む最も深いプロジェクトから応える（[root ADR 0595](docs/adr/0595-serve-multiple-projects-in-one-lsp-process.md)）。位置の単位は、クライアントが対応していれば UTF-8、そうでなければ UTF-16 を使う。ファイルやフォルダの改名前に参照の編集を返す。登録したワークスペースでは、プロジェクトをまたぐ移動の章登録と参照編集も計画し、エディタの外で移し終えたファイルとフォルダの参照編集も返す。改名前の計画の版 2 は Markdown の相対リンクと画像参照も更新対象に含める（[root ADR 0687](docs/adr/0687-version-complete-workspace-rename-plans.md)）。ルビは補完とコードアクションで入力できる |
| `golem import aozora FILE --output OUTPUT` | 青空文庫のテキストを Golem 原稿に変換する |
| `golem import markdown INPUT --output OUTPUT` | Markdown を Golem 原稿に変換する。`-` は標準入力と標準出力 |
| `golem inspect FILE --as cst\|ast\|ir\|cbor` | 構文木と IR を表示する |
| `golem repl emet` | Emet の式を標準入力から一つずつ読み、値を表示する（[Golem ADR 0348](docs/adr/0348-revise-emet-expression-repl.md)） |
| `golem explain [CODE...]` | diagnostic のコードの説明を表示する（下に詳しく書く） |
| `golem kinsoku [PATH]` | `PATH`（省くと今のフォルダ）から親へたどって最も近いプロジェクトの、`style.toml` から解決した禁則（`kinsoku`）とぶら下げ（`hangingPunctuation`）を、一行の JSON で標準出力に書く。プロジェクトが無ければ `project` を `null` とし、既定値を書く |
| `golem --version` | バージョンを表示する（例：`golem 0.1.0`） |

ネイティブ版の `golem check`、`golem lsp`、`golem --version` は、既定で GHC の実行枠を最大 2 個使う。
`GHCRTS` か `+RTS … -RTS` に実行枠の数を指定できる。 [root ADR 0590](docs/adr/0590-select-rts-capabilities-before-cli-startup.md)

単体の `golem build` でフォントの埋め込みと同梱の許諾を検査するには、`manifest.toml` に次の設定を書く。
一回だけ検査する場合は `golem build --check-font-licenses` を使う。

```toml
[font-licenses]
check = "ktav"
```

このビルドは `PATH` 上の ktav を使う。
実行ファイルを指定する場合は `--ktav PATH` を渡す。
Aleph などで登録した個別許可は、Git で追跡する `.ktav/font-permissions.json` に保存する。
同じフォントと必要な文書を用意すれば、別マシンでもその許可を使える。
許諾を確認できない場合やフォントが差し替わった場合は、以前の成果物を保つ。[root ADR 0592](docs/adr/0592-use-ktav-font-permissions-in-standalone-builds.md)

Aleph などの呼び出し元が埋め込みと同梱の許諾を検査する場合は、`golem build --font-approval --staging-dir DIR --format json` を使う。Golem は標準出力に出力先ごとのフォントを通知し、標準入力で許可を受けた計画だけを `DIR` に生成する。公開する出力先への反映は呼び出し元が行う。[root ADR 0591](docs/adr/0591-build-with-externally-approved-font-inputs.md)

`golem check` は、原稿に書いた傍注や図版の回り込みが PDF の版面設定に合わない場合も報告する（[root ADR 0516](docs/adr/0516-static-checks-of-pdf-layout-settings.md)）。
一つの図版に独立した引数の誤りがいくつかあれば、まとめて報告する（[root ADR 0517](docs/adr/0517-check-every-figure-argument-independently.md)）。

命令の引数列と原稿内の式には通常コメント `%%注%%` を書ける（[Golem ADR 0339](./docs/adr/0339-comments-in-arguments-and-manuscript-expressions.md)）。
たとえば `[f %%理由%% x key=y]` と `[= 1+%%理由%%2]` のコメントは値に入らない。
既存の原稿で `%%注%%` を引数の値にしていた場合は `"%%注%%"` と書く。
`key=x%%注%%` を値にしていた場合は `key="x%%注%%"` と書く。
引用符不足のファイルは `golem fmt` でも自動修正されず、ほかの整形可能なファイルは整形される。

プリフライトの設定を読めない場合は、原因に応じて G09001 または G09100〜G09104 を出す（[Golem ADR 0321](./docs/adr/0321-preflight-rule-error-causes.md)）。
設定のエラーを検出した実行は PDF を組まず、終了コード 1 で終わる。

`golem lsp` は原稿の命令と式、プロジェクト直下の `style.toml`、`preflight.toml`、`manifest.toml` に入力候補を返す。
`@import … * as numbers` の `numbers` は、宣言と参照を LSP でまとめて改名できる（[root ADR 0552](docs/adr/0552-rename-manuscript-import-namespaces.md)）。
エディタは、改名する前に名前の範囲と表記を問い合わせられる（[root ADR 0553](docs/adr/0553-prepare-symbol-renames-in-lsp.md)）。
プロジェクトで付けた設定や変数の名前を参照し、定義への移動、改名、型や種類の表示ができる。
説明のある候補では、その説明と Emet の公開関数の署名も表示する（[Golem ADR 0347](docs/adr/0347-revise-complete-manifest-values-and-manuscript-expressions.md)）。
LSP の「型の定義へ移動」で、Emet の名前や原稿の関数呼び出しから、型の宣言を開ける（[root ADR 0554](docs/adr/0554-jump-to-lsp-type-definitions.md)）。

Emet では、使っていないパターン変数の名前を `_` で始める修正を LSP のコードアクションで選べる（[root ADR 0555](docs/adr/0555-offer-emet-code-actions.md)）。

`golem new` が作るプロジェクトは、版面の設定と、配布元から取得したフォントと、プリフライトの設定 `preflight.toml` を含む。
`--no-fonts` で作ったプロジェクトも、フォントを置く前から HTML、EPUB、プレーンテキストを作れる（PDF はフォントを置くまで作れない）。
`--screen` は塗り足しを省き、プリフライトに `based-on = "screen"` を設定する（[ADR 0327](./docs/adr/0327-screen-preflight-and-template.md)）。
`DIR` は空でなくてよく、`manifest.toml` と `style.toml` のないディレクトリ（Markdown の原稿のリポジトリなど）なら、ほかのファイルを残したまま作る。
雛形のファイルと同じパスに何かあれば何も書かず、既存の `.gitignore` は書き換えない（[docs/adr/0273](./docs/adr/0273-golem-new-in-a-directory-without-a-project.md)）。

マニフェストの `[metadata].language` は `ja-JP` や `en-US` のように書く。
`ja_JP` はどの出力形式でも G03119 になる。

奥付の `@printings` は、`style.toml` の `[printings]` に `format = "{date}  第{edition}版 第{printing}刷"` のように書くと、どの言語の本でも、その書式で発行の履歴を組む（[Golem ADR 0375](./docs/adr/0375-printings-format.md)）。

PDF の表、リスト項目、定義用語と説明、図版とキャプションを保つ単位は、`style.toml` の `[composition].keep-parts` で `"column"`（既定）、`"page"`、`"spread"` から選ぶ（[root ADR 0401](./docs/adr/0401-select-book-part-retention-units.md)）。
ページと見開きの中では段の間で分けられ、空の単位にも収まらないまとまりを分けると G07133 の notice を出す。
図版とキャプションは従来どおり分けず、一段に置く。
一段組みで表の見出しとデータ行を見開きへ分ける境界は、[ロードマップ](./docs/roadmap.md) に残す。

`golem explain` は、コードを省くと一覧を表示する。
複数のコードを渡すと、渡した順に空行一つで区切って標準出力に書く。
Golem のコードは大文字に直して同じになるものを、プラグインのコードは綴りが同じものを、最初のものだけ扱う。
未知のコードと形の誤ったコードは、正しいコードの説明の後に一つずつ一行で標準エラー出力に書き、終了コードを 2 にする。

プラグインは、`golem plugin lock` と `golem plugin fetch` で前もってキャッシュに置く。
ビルドはプラグインをキャッシュからだけ読み、ネットワークに接続しない。

### 原稿の段落

原稿の段落は、既定では改行ひとつで区切り、一行を一つの段落として読む（[docs/adr/0193](docs/adr/0193-line-paragraph-separator-by-default.md)）。
空行で段落を区切って書いた原稿は、`manifest.toml` の `[source]` に `paragraph-separator = "blank-line"` と書く。
章の配列の項目（`{ file = "...", paragraph-separator = "blank-line" }`）で、章ごとに変えられる。
`[source]` に `paragraph-separator` を書かなければ、notice の G03120 が出る。
`golem new` の雛形は `paragraph-separator = "line"` を書く。

原稿の独立した一行に `---` と書くと、区切りスタイル `default` を使う。
別の名前は `@separator 名前` で指定し、`[separators.名前]` を `style.toml` に定義する。
定義がない `default` は一行アキであり、`kind = "blank"` と `lines = 2` に替えれば二行アキ、`kind = "text"` と `text = "＊　＊　＊"` に替えれば約物、`kind = "rule"` に替えれば罫線になる（[root ADR 0398](docs/adr/0398-styled-separators-in-manuscripts.md)）。
PDF では約物と罫線の区切りを後続の最初の行と同じ段に置く。
空の段へ送っても保持できなければ、[G07134](docs/diagnostics.md#g07134) で生成を止める。

段落を分けずに行を改めるには、行の末尾に `\` を書く（強制改行、[docs/adr/0016](docs/adr/0016-hard-line-breaks.md)）。
段落の境界は、本体の束縛や段落スタイルの適用より前に決まり、`line-breaks = "keep"` でも別の段落を結合しない。
`@style` などの暗黙の本体は直後の一ブロックだけであり、複数の段落や生成ブロックを渡すには `:::` で囲む。
字下げした本体が複数ブロックになれば、G02290 で生成を止める（[root ADR 0473](docs/adr/0473-normalize-paragraph-blocks-before-body-binding.md)）。
図版の既存のキャプション本体も `:::` で囲めるが、`@figure` は字下げも囲みもない直後の段落をキャプションにはしない。

### フレーム

ページの任意の位置にフレームを置き、その中に文字を組むか、画像を一枚置ける（[root ADR 0438](docs/adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0527](docs/adr/0527-images-as-the-content-of-frames.md)）。
画像は、`fit` で選ぶ InDesign と同じ合わせ方（既定は合わせない）で置き、フレームの形で切り抜いて描く。
フレームの位置と形（矩形か閉じたパス）は `style.toml` の `[frames.名前]` に書き、マスターページの `frames` に挙げるか、原稿に `@frame 名前` と段落か図版一つを書いて置く。
矩形フレームは `position-anchor = { path = "guide", point = "corner" }` で名前を付けたパスの節点に合わせられる。
パスの節点には `incoming` と `outgoing` のハンドルを指定して、その前後の区間を三次ベジェ曲線にできる（[root ADR 0571](docs/adr/0571-name-path-anchor-points.md)）。
段落や図版を原稿の `@set` で内容の変数として宣言すると、複数の `@frame` に渡せる（[root ADR 0531](docs/adr/0531-content-variables-declared-by-set.md)）。
フレームの文字の行は、フレームの段落スタイルの `align` でそろう（[root ADR 0624](docs/adr/0624-align-the-lines-of-text-frames.md)）。
マスターページが置くフレームは `wrap = "around"` で本文を避けられる。
本文とフレームのあいだには `wrap-gap`（既定は 1 字）の空きを置く（[root ADR 0625](docs/adr/0625-keep-a-gap-around-wrapped-frames.md)）。
本文の行はフレームと空きの分だけ短くなり、表、コードブロック、図版はフレームを越えた位置に送られる（[root ADR 0456](docs/adr/0456-keep-every-block-off-around-frames.md)）。
HTML と EPUB は `@frame` の段落か画像をその位置の `aside` に書き、マスターページのフレームの文字と画像は書かない。
規則は [docs/specifications.md](docs/specifications.md) の「フレーム」の節にある。

### 原稿の変数

行頭の `@set x = "abc"` でファイル内の変数を宣言し、`[= x]` で参照する（[ADR 0391](docs/adr/0391-keep-the-at-sign-on-variable-declarations.md)）。
`@` の無い行頭の `set x = "abc"` は宣言にならず、本文になる。

### 数の表記

縦中横の外側は和文一字として扱い、既定では前後の和文との間に余分な四分アキを入れない。
`[tcy: 12]` と `[number-text 12 style=tcy]` に同じ外側の規則を使い、明示した字間とアキは保つ（[root ADR 0479](docs/adr/0479-treat-tate-chu-yoko-as-a-japanese-character.md)）。

`[number-text 0.10]` と `[number-text 0.1]` は、同じ有理数 1/10 を保持し、`0.1` と表示する。
`[number-text 0.10 style=tcy]` は、縦組みでは正規化した表記全体を縦中横にする（[root ADR 0478](docs/adr/0478-accept-rational-values-in-number-text.md)）。

`[number-text 17 style=tcy]` や `[number-text 17 style=kanji]` のように、書字方向に応じた数の表記を、一つの数ごとに指定できる。

本体の文法は、数の糖衣構文 `##…##` を持たず、`##6##` は地の文としてそのまま組む（[root ADR 0603](docs/adr/0603-move-sugar-syntax-into-emet-filters.md)）。
`##6##` を `[number-text 6]` と同じ意味にしたいときは、見本の Emet のフィルタ `extensions/number-sugar.emet` をプロジェクトに足す。

### 書体とスタイル

PDF を出力するには、`style.toml` の `[fonts.body]` に和文と欧文のフォントのファイルを書く。

横組みの PDF では、指定したフォントで国際音声記号（IPA）の上下の補助記号とタイバーを組める。 [仕様書の結合文字](docs/specifications.md#結合文字と異体字セレクタ)
IPA の字は和文でも欧文でもない字として扱い、IPA の語は役割の `ipa` のフォントで、語の中で改行せずに組む（[root ADR 0601](docs/adr/0601-typeset-ipa-as-a-class-of-its-own.md)）。

PDF では、任意の文字や文字種を別のフォントで組める。
各フォントの役割の `unicode-fonts` に、対象の文字とフォントを `{ match = ["char=？"], font = "fonts/alternate.otf" }` のように書く（[root ADR 0549](docs/adr/0549-compose-pdf-fonts-by-unicode-class.md)）。
役割に `display-name = "本文明朝と約物"` を加えると、`style.toml` の `font` の補完候補に表示名が添えられる。
省略時の表示名と補完で挿入する値には、`body` などの役割名を使う（[root ADR 0550](docs/adr/0550-name-composite-fonts-in-style-settings.md)）。

CFF の輪郭のフォントで、使う字の輪郭が CFF の表の外を参照していると、PDF を書かずに G08107 を出す（[Golem ADR 0357](docs/adr/0357-validate-embedded-cff.md)）。
参照を確かめきれない字は G08108、sofel が寸法を読めない字は G08109 とし、どちらも PDF を書かない（[Golem ADR 0390](docs/adr/0390-deterministic-and-exhaustive-cff-random.md)）。
字を別の二つのグリフで合成する形（seac）の字は、部品のグリフの輪郭も確かめ、seac の誤りは G08114 から G08117 として PDF を書かない（[root ADR 0420](docs/adr/0420-validate-the-seac-components-of-embedded-cff.md)）。
可変フォントは、役割の `instance` に名前付きインスタンスの名前を、`axes` に軸の座標（`{ wght = 650 }` など）を書けば、その座標で組み、PDF にはその座標に固定したフォントを埋め込む（[Golem ADR 0358](docs/adr/0358-font-instance-selection.md)）。
フォントにない名前、フォントにない軸、範囲の外の値は、PDF を書かずに G08110、G08111、G08112 を出す。

HTML と EPUB は、既定ではフォントのファイルを同梱せず、役割の `generic-family`（`serif`、`sans-serif`、`monospace`）から決まる総称の書体だけを CSS に書く（[Golem ADR 0423](docs/adr/0423-generic-font-families-for-html-and-epub.md)）。
フォントを同梱するには、`manifest.toml` の `[targets.html]` か `[targets.epub]` に `fonts = "embed"` を書く。
同梱するフォントには、役割の `ja-license` と `latin-license` に書いたライセンスの文書を `fonts/` に添える（[root ADR 0433](docs/adr/0433-bundle-font-licenses-with-embedded-fonts.md)）。
ライセンスの文書を同梱できなければ、dev と prod のどちらでも該当する出力をエラーにする。
フォントの役割の `ja-embedding` と `latin-embedding` に `allow` を置くと、埋め込みを許可する出力先を `pdf`、`html`、`epub` から指定できる。
許可していない出力先には、体裁ファイルの `fallback` または原稿の `[font-fallback html=:web-body: 本文]` で許可済みの役割を指定する。 [root ADR 0587](docs/adr/0587-select-fonts-by-output-embedding-permissions.md)
`fonts/` に写すファイルの名前が同じで中身が違えば、G03284 としてそのターゲットを書かない。

見出しは `[headings.<階層>]` の `font` の役割の書体と `size` の大きさで組み、行の格子にそろえて置く。
`font` が `[fonts]` にない役割を指す場合はエラーになる。
見出しを行取りの中の前、中央、後ろのどこに寄せるかは、`block-align` で選べる。
`[headings.<階層>]` の `paragraph-style` には段落スタイルの名前を書け、行送り、次の段落のスタイル、先頭の文字スタイル、行揃え、OpenType features、字取りを見出しに当てられる（[root ADR 0468](docs/adr/0468-paragraph-styles-for-headings-and-lists.md)）。
見出しの番号と題のあいだの区切りの文字列は `[headings.<階層>]` の `number-title-separator` で選べ、目次、柱、PDF のしおりもその区切りを使う（[Golem ADR 0372](docs/adr/0372-number-title-separator.md)）。
図版、コードブロック、表のキャプションの区切りは、段落スタイル `caption` の `number-title-separator` で選べる。
番号と題の並べ方は、同じ場所の `title-format` に `{title}（{number}）` のような書式で書け、`[metadata]`、`[vars]`、ファイルの変数も差し込める（[root ADR 0463](docs/adr/0463-title-formats-for-numbered-headings-and-captions.md)）。

文字と段落の見た目は、スタイルにまとめる。
文字の見た目は `[character-styles.<名前>]` の文字スタイル、段落の見た目は `[paragraph-styles.<名前>]` の段落スタイルにまとめる。
段落スタイルは原稿の `@style 名前` で付け、韻文は組み込みの段落スタイル `verse` で書く（`@style verse`）。
`[paragraph-styles.verse]` の `line-number-interval = 5` で、空行を除く原稿の 5 行目ごとに行番号を付ける（[root ADR 0384](docs/adr/0384-verse-line-numbers.md)）。
一つの章でだけ使う文字スタイルと段落スタイルは、その章のファイルの先頭に `@style-def paragraph letter indent=2zw` のように書けば、そのファイルにだけ適用される（`style.toml` と同じ名前なら、そのファイルの中でだけ上書きになる）。
`[warichu: 注記]` で小さい二行の割注を、`[upright: ABC]` で縦組みの正立欧文を書ける。
傍線の `side` で左右を選び、`[page.grid]` の `character-advance` で字形の大きさを変えずに字送りを指定する（[root ADR 0380](docs/adr/0380-extended-japanese-composition.md)）。
字下げなどの長さ、アキ量、行数を複数の欄で共有するときは、`style.toml` の `[values.length]`、`[values.aki]`、`[values.count]` に名前を付ける。
たとえば `[values.length]` の `indent = "1zw"` は、段落スタイルの `indent = "indent"` と原稿の `@style-def paragraph letter indent=indent` から参照できる（[ADR 0346](docs/adr/0346-revise-named-layout-values.md)）。

ルビの読みだけに当てる文字スタイルは、`[composition.ruby]` の `reading-style` で選ぶ。
文字スタイルが書かない書体と色は外側から引き継ぎ、大きさを書かなければ親文字の半分で組む（[Golem ADR 0369](docs/adr/0369-ruby-reading-style.md)）。
ルビは `[ruby とうきょう: 東京]` のように、読みを位置引数に、親文字を `:` の後に一つずつ書き、字ごとのルビ（`[ruby とう: 東][ruby きょう: 京]`）は隣り合うルビの組として熟語ルビの規則で組む（[root ADR 0511](docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
組み方は `[composition.ruby]` の `adjacent`（`"jukugo"` か `"separate"`）で選ぶ。
`[ruby とうきょう side=after other=Tokyo size=0.75zw overhang-side=start: 東京]` のように、個々のルビの側、大きさ、かける側、反対側の読みも選べる。
`side=before` は横組みの上と縦組みの右、`after` は反対側で、`other=` の読みは `side` の反対側に置く（[Golem ADR 0379](docs/adr/0379-extended-ruby-placement.md)）。
旧記法の `[ruby: 東/京|とう/きょう]` は G02304 になり、`golem migrate` で書き換えられる（[root ADR 0657](docs/adr/0657-migrate-notation-with-named-rules.md)）。

綴じない配布資料は、`[page]` の `layout = "single"` で左右固定にする。
`binding` を省き、版面の `position` には `top` と、`left` または `right` のちょうど一方を書く。
柱とノンブルの `top-left`、`bottom-right` などは物理的な左右を表し、`top-center` と `bottom-center` は版面の中央にそろう。
`layout` を省略すると既存の見開きモード `"facing"` になる（[root ADR 0400](docs/adr/0400-single-page-layout-with-fixed-left-and-right.md)）。

PDF の柱とノンブルに当てる文字スタイルは、マスターページの `running-head` と `folio` の `character-style` で別々に選ぶ。
書かなければ、本文の書体と版面の文字の大きさで組む（[Golem ADR 0364](docs/adr/0364-running-head-folio-style.md)）。

強調と書体の切り替えも、文字スタイルで組む。
`[strong: ...]`、`[bold: ...]`、`[italic: ...]`、`[code: ...]` は組み込みの文字スタイル `strong`、`bold`、`italic`、`code` の別名であり、`[character-styles.bold]` などの `font` の役割の書体で組む。
指定がなければ合成の太字と斜体で組み、役割が和文か欧文の片方しか持たない場合は、持たない側の文字を合成で組む。
和文も合成の斜体で傾く。

段落スタイルは、字下げ、行揃え、段落の前後の空きを決める。
段落の字下げは段落スタイルの `indent` と `first-line-indent`（負ならぶら下げ）で指定し、既定は 0 である。
行の終わりの側の字下げは `end-indent`、行揃えは `align`（`left`、`center`、`right`、均等配置の三つ、`fully-justified`、ノド側と小口側、各行の字のあいだを均等に空ける `distributed`）、段落の前後の追加のアキは `space-before` と `space-after` で指定する（[docs/adr/0189](./docs/adr/0189-paragraph-alignment-spacing-and-end-indent.md)）。
台本などで段落ごとの行送りを変えるには、`[page.grid]` を `alignment = "free"` にし、段落スタイルの `line-pitch` に寸法を書く。
`space-between` は同じスタイルの段落間、`space-before` と `space-after` は異なるスタイルの段落や非段落ブロックとの境界の追加のアキである。
自由な配置では、整数行のほか寸法で指定できる（[root ADR 0397](./docs/adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
これらの値やインデント、文字色はプロジェクトのスタイルにまとめ、Emet のブロック関数からそのスタイルを付けられる。
原稿でスタイル名を参照するときは `@style :quote` や `[color :accent: 本文]` と書く。
圏点の形のように候補が決まっている引数には `[kenten shape=Kenten.OpenSesame: 本文]` のように構築子を渡す。 [root ADR 0583](docs/adr/0583-type-closed-choices-and-style-symbols.md)
台本専用の固定値は設けない。
回り込み段落で保持条件を満たせず空の段へ強制配置した場合は、その配置を採用して残りの原稿へ進む（[root ADR 0483](docs/adr/0483-finish-forced-paragraph-placement-without-repeating-the-retry.md)）。

`next-style` は次の段落の段落スタイルを、`initial-style` は段落の先頭の一字の文字スタイルを決め、`opening-indent = "half"` は始め括弧類で始まる段落の字下げを PDF、HTML、EPUB で半角減らす（[ADR 0374](./docs/adr/0374-paragraph-style-controls.md)、[root ADR 0469](./docs/adr/0469-opening-indent-in-html-and-epub.md)）。
見出しでは、`[headings.<階層>]` の `paragraph-style` に結び付けた段落スタイルの `next-style` が、直後の段落に当たる（[root ADR 0468](docs/adr/0468-paragraph-styles-for-headings-and-lists.md)）。
段落と見出しのどちらから次スタイルが決まっても、`keep` で別の段落を結合せず、一段落一ブロックを保つ（[root ADR 0473](docs/adr/0473-normalize-paragraph-blocks-before-body-binding.md)）。
`fit-characters` は一行の段落を指定の字数分の幅に組み、字のあいだに同じ空きを配る（字取り、[root ADR 0466](./docs/adr/0466-fit-characters.md)）。
`drop-lines` は段落の先頭の一書記素を指定した行数の高さに組み、`drop-gap` はその字と本文の空きを指定する（ドロップキャップ、[root ADR 0465](./docs/adr/0465-drop-caps.md)）。
先頭の指定行数が通常の空段にも収まらない場合は、G07145 で PDF の生成を止める（[root ADR 0476](./docs/adr/0476-reject-drop-caps-that-cannot-fit-an-empty-column.md)）。

文字の詰めと送りも、スタイルで指定する。
文字スタイルと段落スタイルの `kerning`（`metrics`、`japanese-equal-width`、`none`）、`tracking`、`proportional-metrics`、`baseline-shift` で、カーニングの方式、トラッキング、プロポーショナルメトリクス、ベースラインシフトを指定する。
既定はフォントのペアカーニングを和文にも欧文にもかける `metrics` である（[docs/adr/0020](docs/adr/0020-indesign-character-features.md)）。
PDF で特定の二文字の間だけカーニングを指定するときは、原稿に `A[kern -0.05zw]V` のように書く（[root ADR 0551](docs/adr/0551-set-inline-pair-kerning.md)）。

原稿の語句は `[hide: 非公開の語句]` で、段落や図版は `@hide height=18mm` の本体に入れて伏せられる。伏せた範囲の命令を評価せず、黒い矩形を出力する。PDF のページ上の矩形は `@hide page=3 x=20mm y=30mm width=36mm height=8mm` で指定する。 [root ADR 0589](docs/adr/0589-hide-manuscript-and-pdf-content.md)

語句ごとの OpenType 機能は `[ot-features [= [Feature.Disable(FontTag.Tag("liga"))]]: office]` のように指定する。
可変フォントの座標は `[font-axes axes=[= [[FontTag.Tag("wght"), 650]]]: Example]` のように指定する。
一文字の異体字セレクタは `[ivs "U+E0100": 葛]`、PDF で CID キーの書体の字形を直接選ぶときは `[cid 1234 font=:body collection="Adobe-Japan1": 葛]` と書く。 [root ADR 0582](docs/adr/0582-inline-glyph-and-font-controls.md)
HTML と EPUB では、`fonts = "generic"` でも軸の数値を指定できる。
名前付きインスタンスを使う場合は `fonts = "embed"` でフォントを同梱する。 [root ADR 0599](docs/adr/0599-resolve-inline-font-axes-for-web-font-modes.md)
HTML と EPUB で異体字の表示を確認できない場合は、`[ivs "U+E0100" fallback="葛": 葛]` のように指定した代替文字を使う。
OpenType で代替字形を選ぶ `ot-features` にも `fallback` を指定できる。 [root ADR 0587](docs/adr/0587-select-fonts-by-output-embedding-permissions.md)

`[outline: 本文]` で、PDF の文字を輪郭のパスで描く。
アウトライン化した文字も PDF で検索とコピーができる。 [root ADR 0588](docs/adr/0588-outline-inline-text-in-pdf.md)

PDF では、縦中横とルビ（親文字と読みのまとまり）のトラッキングを、中の字の間には足さず、まとまりの後ろに一度だけ足す（[ADR 0370](docs/adr/0370-tracking-inline-boxes.md)）。
箱の中の字間は、`[composition.ruby]` の `base-tracking`、`reading-style` の文字スタイルの `tracking`、`[composition.tate-chu-yoko]` の `tracking` で別に決める（[root ADR 0507](docs/adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。
括弧類、句読点、中点類は、PDF で既定でフォントの全角の字形（`fwid`）で組み、全角の字形がなければ全角の字幅の箱の中に字形を置く。
文字スタイルと段落スタイルの `punctuation-width = "font"` で、フォントの字形のまま組む（[ADR 0302](docs/adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)）。
PDF の本文の横組みで約物にもプロポーショナルメトリクス（`palt`）を当てるには、`[fonts.body]` に `punctuation-proportional = true` と `features = ["palt"]` を指定する。
縦組みでは `palt` の代わりに `vpal` を指定する（[ADR 0378](docs/adr/0378-punctuation-proportional-features.md)）。

段落スタイルの `regex-styles = [{ pattern = '[0-9]+', style = "bold" }]` のような正規表現スタイルは、段落の中で正規表現に一致した文字に文字スタイルを当てる（InDesign の正規表現スタイル、[docs/adr/0015](./docs/adr/0015-regex-styles.md)）。
見出し、定義リストの用語、注の本文には、`body` の正規表現スタイルを当てる。
見出しと用語は一つずつ、注の本文は段落ごとに、別々の段落として照合する（[ADR 0368](docs/adr/0368-regex-style-scope.md)）。

文字の色はスウォッチの CMYK のプロセスカラーで書く。
共通モジュール `golem-color` は、呼出側が選んだ場合だけ、0 から 1 の符号化済み RGB を `v=max(r,g,b)`、`k=1-v`、`v=0` なら `c=m=y=0`、それ以外は `c=(v-r)/v`、`m=(v-g)/v`、`y=(v-b)/v` で CMYK に近似する。
8-bit と 16-bit は最後に偶数丸めし、透明度は保つ。
ICC を解釈せず、印刷色の一致と総インク量を保証しない（[仕様](docs/golem-color/specifications.md)、[root ADR 0474](docs/adr/0474-centralize-color-conversions-with-a-fixed-approximation.md)）。
画像や図版の RGB は、印刷用の PDF を作るという理由だけで CMYK に変換しない。
元の色を近似する色空間変換と、書き手が `[figures].color` で指定した CMYK スウォッチへの図版の色置換を区別する。
色置換は白黒の濃淡か一色の図版だけに当てはめ、多色の図版と、色を指定しない図版は元の色のまま書く（[root ADR 0408](docs/adr/0408-preserve-rgb-and-distinguish-explicit-figure-recoloring.md)）。

### 字間と言語

和欧間や括弧類の前後などの字間の空き（アキ）の量は、`[aki-sets.<名前>]` で文字のクラスの組ごとに定義したアキ量のセットを、段落スタイルの `aki-set` で選んで変えられる（既定は行末約物半角の `gyomatsu-yakumono-hankaku`）。
横組みの `１２３` や `￥１００` の内側など、分割禁止の字間は行の調整で伸ばさない（[ADR 0362](docs/adr/0362-unbreakable-spacing.md)）。
原稿の任意の位置には、`3[aki 四分]kg` のように固定の空きを置ける。
行の一部は `本文[fill]署名` のように行末に寄せられ、語句は `[distribute 5zw: 東京都]` のように指定した長さに均等に割り付けられる（[root ADR 0491](docs/adr/0491-fill-distribute-and-distributed-alignment.md)）。
長さとアキ量のゼロは、設定では `0` または `"0"` と書ける。
`@blank-line 0` は行アキを作らず、info の G02254 を出す（[Golem ADR 0345](./docs/adr/0345-revise-unitless-zero-in-length-fields.md)）。

原稿の一部の言語は `[lang en: “Tokyo”]` と、ブロックの言語は `@lang en` と書く。
PDF では引用符、ダッシュ、三点リーダーをその言語で欧文か和文として組み、英語のほかの言語では分綴しない。
HTML には `lang` を、EPUB には `lang` と `xml:lang` を、PDF には `/Lang` を書く（[docs/adr/0187](./docs/adr/0187-inline-language-switch.md)、[docs/adr/0432](./docs/adr/0432-write-the-html-target-in-the-html-syntax.md)）。
`[q: 東京]` は、位置の言語と入れ子の深さで選んだ引用符（日本語なら「」と『』、ほかの言語なら “” と ‘’）で囲み、`[q "❝❞": 東京]` は指定した引用符で囲む（[root ADR 0631](./docs/adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。

PDF の欧文の語の分け方は、三つの方法で変えられる（[ADR 0272](./docs/adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。

- 語を分けてよい位置は、`in[shy]com[shy]pre` のようにソフトハイフン（`[shy]` か U+00AD）で指定できる。
- 行を分けない範囲は、組み込みの文字スタイル `no-break` で `[style no-break: 100 円]` と書く。
- 語の分け方の例外は、`style.toml` の `[composition.hyphenation-exceptions]` と原稿のファイルの `@hyphenation-exceptions` に言語ごとに書く。

EPUB は `[targets.epub].page-map` に原稿の SHA-256 と本文位置を持つ JSON 対応表を指定した場合だけ、固定ページ版の表示ノンブルをページ一覧に載せる（[Golem ADR 0386](docs/adr/0386-page-list-and-page-colors.md)）。
`[figures].color` は単色図版の色を独立に指定する。
白黒の濃淡は白を白、黒を指定色、灰色をその中間の濃度にし、写真などの多色画像は元の色を保持する（[root ADR 0403](docs/adr/0403-include-grayscale-tones-in-single-color-figures.md)）。
取り込む PDF の図版の色を判定できないか、指定色に置き換えられない場合は、G08113 で生成を止める（[root ADR 0425](docs/adr/0425-classify-colors-of-imported-pdf-figures.md)）。
対応範囲は [仕様書の「単色図版の色」](docs/specifications.md#単色図版の色) を参照。

### リスト、図版、コード、表

PDF のリストは項目の印をぶら下げ、入れ子のリストを外の項目の本文の始まりから下げる。
箇条書きの印と番号付きリストの番号の書式は、`[lists]` の `bullets` と `numbers` で入れ子の深さごとに変えられる。
同じ表の `marker-style` で、印だけに文字スタイルを指定できる。
番号の表記は `{n:kanji}` のように名前で選ぶ。
文字の波括弧は `\{` と `\}` で書く（[ADR 0344](./docs/adr/0344-revise-retire-legacy-style-formats.md)）。

PDF の図版の取り込みは、展開の合計と、ページの内容のストリームを改行でつないだ長さを、別々に 256 MiB までとする（[ADR 0359](./docs/adr/0359-imported-content-separators.md)）。
同じストリームを何度も名指しするページで、そのストリームを一度だけ書いて呼ぶときも、呼び出しの行と改行を含めたページの内容を 256 MiB までとする（[ADR 0409](./docs/adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)）。

図版のキャプションは組み込みの段落スタイル `caption` の `font` と `size` で組み、本文より小さいキャプションも行の格子を崩さずに置く。

閉じたパスの塗りには、`style.toml` の `[gradients.名前]` か原稿の `@style-def gradient` に定義したグラデーションを使える。
`@path` の `fill="gradient:名前"` で参照する。 [パスのグラデーション塗り](docs/specifications.md#パスのグラデーション塗り)
Emet のブロックコマンドは、パスと塗りを持つ図版を `Layout.Drawing` として返せる。 [Emet のレイアウト IR の図版](docs/specifications.md#emet-が返すレイアウト-ir-の図版)
印刷用 PDF では、`@figure` の `halftone=press` で濃淡を網点に変えられる。
`style.toml` の `[halftones.press]` に CMYK の版ごとの線数、角度、原点を書く。
モアレの条件に当たると notice を出し、PDF を生成する。 [図版のハーフトーン変換](docs/specifications.md#図版のハーフトーン変換)

コードブロックは組み込みの段落スタイル `code` で組み、書体は `[fonts.code]` の役割、背景の色と内側の余白は `[paragraph-styles.code]` の `background` と `padding` で指定する（[golem-driver ADR 0017](./docs/golem-driver/adr/0017-pdf-code-blocks.md)）。
PDF では空白とタブ（幅は空白 2 字分）を残し、長い行は折り返す。

技術書のためには、コードブロックに行番号などを付けられる。
```` ```haskell numbers=10 file="src/Main.hs" highlight=12 diff=true callouts=true ```` のように開始の行（と `@listing`）に書くキーワード引数で、行番号、ファイル名、強調、差分、注釈の印（①）を付けられ、`@caption` で付けたキャプションにはリスト番号が振られる。
`@listing` で取り込むファイルのパスは、`@listing src/Main.hs` のように最初の位置引数に一つ書く（[ADR 0341](docs/adr/0341-revise-retire-listing-src.md)）。
`@listing src/Main.hs lines="1...3, 5...7"` は指定した行を順に取り込み、コードブロックの `highlight=1...3,5...7` は指定した行を強調する（[ADR 0342](docs/adr/0342-revise-retire-dash-line-ranges.md)）。
色分け、強調と差分の背景、折り返した印、改ページの続きの表示は `style.toml` の `[code]` と `[code.colors]` で、枠は `[paragraph-styles.code]` の `border` で指定する（[golem-driver ADR 0023](./docs/golem-driver/adr/0023-code-block-book-features.md)）。

CSV や TSV の表は `@table data/sizes.csv` のように書き、ファイルのパスを最初の位置引数に置く（[ADR 0343](docs/adr/0343-revise-retire-table-src.md)）。
表には `@caption` でキャプションを付けて表番号（既定 `表{chapter}-{n}`）を振り、`@column-widths 8zw auto` で列の幅を指定できる。
キャプションを表の上と下のどちらに置くかは `[tables]` の `caption-position` で決める（[docs/adr/0262](./docs/adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
表の罫は、`style.toml` の `[table-styles.名前]` に定義した表のスタイルで、表の上下と左右の縁、見出しの下、本体の行のあいだ、列のあいだ（縦の罫）ごとに選べ、`@style 名前` か `[tables]` の `table-style` で表に当てる（[root ADR 0526](./docs/adr/0526-table-styles-with-vertical-rules.md)）。

旧 `@table-style` からの移行には `golem migrate` を使う（[root ADR 0657](docs/adr/0657-migrate-notation-with-named-rules.md)）。
同じ表に旧指定と新指定を書いた箇所は、使う罫の指定を確認して一つにする。
旧 `@style` でセルの段落スタイルを指定した表は、書体や大きさを一つずつ確認し、全表で共通にする値を `[paragraph-styles.table]` に書く。
この切り替えは実装を含む開発版から有効で、配布版には v1.0.0 で初めて入る。 [root ADR 0573](./docs/adr/0573-switch-style-and-index-syntax-on-main-before-v1.md)

### 注、索引、リンク

脚注と章末の注、横組みの傍注は、表とコードのキャプションでも番号と本文を保つ。
HTML、EPUB とテキストでは、ルビの親文字に置いた注の本文も出力する。
PDF のルビ内の注の配置は未対応である（[root ADR 0482](docs/adr/0482-fix-note-loss-as-a-default-output-compatibility-exception.md)）。

傍注は組み込みの段落スタイル `sidenote` の `font` と `size` で組み、`[sidenotes]` には傍注の領域の幅、版面との間隔、置く側（`side`）、本文側の印と、その「※」の文字スタイル（`marker-style`）を書く。
PDF の図版、表、コードブロックのキャプションと傍注の本文は、段落スタイル `caption` と `sidenote` の字下げ、`space-between`、`line-breaks` も当てて、部品の幅で組む（[ADR 0367](./docs/adr/0367-caption-sidenote-paragraphs.md)）。
キャプションの字下げは、そのキャプションを含むファイルのスタイルから引く。
字下げが行の幅を使い切り、1 字分も残らないキャプションは G07127、傍注は G07128 とし、dev では警告、prod ではエラーにする（[ADR 0389](./docs/adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)）。
PDF のページ下の脚注の前には、`[notes.rule]` に `length`、`weight`、`space-before`、`space-after` を書けば区切り線を引ける（[golem-driver ADR 0024](./docs/golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。
本文の注の印の大きさは、`[notes]` の `mark-style` が指す文字スタイル（既定は `note-mark`）の `size` で指定する（[ADR 0344](./docs/adr/0344-revise-retire-legacy-style-formats.md)）。
`[notes]` に `mark-shape = "flat"` を書くと、縦組みの PDF の印の漢数字を平字（上下の外枠を 50% にした漢数字）で組む（[ADR 0381](./docs/adr/0381-compressed-note-marks.md)）。
脚注の印、区切りの領域と脚注本文の一行が空の段にも収まらなければ、PDF のビルドは [G07125](./docs/diagnostics.md#g07125) で止まる。
PDF の脚注と章末の注の本文は `[notes]` の `body-style` の段落スタイルで、章末の注の一覧の見出しは `heading-style` の段落スタイルで組める（[ADR 0366](./docs/adr/0366-note-body-styles.md)）。
脚注だけの上書きは `[notes.footnote]` の `body-style`、章末注の上書きは `[notes.chapter-end]` の `body-style` と `heading-style` で指定する（[root ADR 0404](docs/adr/0404-separate-footnote-and-chapter-end-styles.md)）。
`[note]` と別に、どの出力でも章の終わりの一覧に出す注 `[endnote: 本文]` を書ける（[root ADR 0412](docs/adr/0412-a-separate-channel-for-endnotes.md)）。
番号と印は `[endnotes]` で決め、一覧は見出し「後注」で、章に脚注の一覧があればその後に置く。
注には `[note label=名前: 本文]` のようにラベルを付け、`[ref-number 名前]` で印の番号を、`[ref-page 名前]` で印のあるページを参照できる（[root ADR 0422](docs/adr/0422-references-to-notes.md)）。

注の番号をページごとに振る場合、HTML、EPUB、テキストは警告して本の通し番号で生成する。
PDF の章末注一覧で番号が重なる場合も警告し、PDF のページ別番号を保つ（[root ADR 0402](docs/adr/0402-define-page-local-note-fallback-diagnostics.md)）。

`@no-page-break 3` で、改ページの際に前の段落の末尾 3 行を次の段落と同じ段に送る。
前に 1 行しか残らなければ段落全体を送る（[Golem ADR 0376](docs/adr/0376-no-page-break-lines.md)）。

PDF の索引は、`[index]` の `columns` と `column-gap` で、一段組みの本でも二段のように版面と異なる段数で組める（[docs/adr/0025](docs/adr/0025-index-columns.md)）。
索引の項目には、`[index reading=くみはん range=begin: 組版]` と `range=end` でページの範囲を、`see=組版` で「（組版を見よ）」「（組版をも見よ）」の参照を書ける。
副項目は `sub` と `sub-reading` に、参照先の副項目は `see-sub` に書く（[root ADR 0511](docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
索引に `/` を書くと、そのまま一字になる（[root ADR 0544](docs/adr/0544-retire-index-slash-migration-diagnostics-at-v1.md)）。
旧記法で段を区切った原稿は、`golem migrate --rule index-levels-0511` で名前付きの段へ変換する（[root ADR 0657](docs/adr/0657-migrate-notation-with-named-rules.md)）。
開発用ビルドはこの実装を含む時点で切り替わり、配布物は v1.0.0 から切り替わる（[root ADR 0573](docs/adr/0573-switch-style-and-index-syntax-on-main-before-v1.md)）。
続くページは「5–6」のように範囲にまとめ、項目は「あ」「か」のような行の見出しの下に並べる（見出しは `[index]` の `section-headings = false` で外せる。[docs/adr/0265](./docs/adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。

PDF/X-4 ではリンクの文字としおりを保ち、本文のクリック領域を省く。
外部の URL へのリンクは `[link "https://www.w3.org/TR/jlreq/": 日本語組版処理の要件]` と書き、出力インテントのない PDF ではリンクの注釈に、HTML と EPUB では `a` 要素になる。
リンクは見た目を変えない（[docs/adr/0182](./docs/adr/0182-external-links.md)）。

文書の中の参照も、行先へのリンクになる。
PDF は、目次の項目の並びから閉じたしおりを作り、相互参照、注の印と注の側の印、目次の項目、索引のページ番号、参考文献を指す引用の番号を、文書の中の行先へのリンクにする。
HTML と EPUB では、`[ref-number]` と `[ref-title]` もラベルの行先へのリンクになる（[ADR 0267](./docs/adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。

### 図形を単体の SVG に書き出す

`golem svg` では、マニフェストを用意せずに原稿のパスや Emet の図形を書き出せる。 [root ADR 0584](docs/adr/0584-export-standalone-svg-drawings.md)

```sh
golem svg diagram.gm --width 120mm --height 80mm -o diagram.svg
golem svg art.emet --entry tide --style paint.toml -o tide.svg
```

Emet では、引数なしで `Layout.Drawing` を返す公開ブロック関数を指定する。
`-o` を省くと SVG を標準出力に書く。

### Emet の図を図版として置く

`@figure` の本体の先頭で `Layout.Drawing` を返す Emet のブロックコマンドを呼ぶと、PDF の図版にキャプションと図番号を付けられる。
ラベルを付けた図版は相互参照できる。 [root ADR 0586](docs/adr/0586-place-emet-drawings-and-export-figure-svgs.md)

```golem
@import functions/gallery.emet * as gallery

# 作品

@label meridian
@figure width=80mm
:::
@gallery.meridian "白地に細い黒線が重なる。"

子午線の習作。
:::
```

同じ原稿から一図版を選ぶか、プロジェクトのすべての Emet 図版を図版ごとの SVG に書き出せる。

```sh
golem svg manifest.toml --figure meridian -o meridian.svg
golem svg manifest.toml --figures --out-dir build/svg
```

### 顔文字、AA、絵文字の短縮名

`extensions/` には、顔文字を一塊のインラインで組む `kaomoji`、AA を縮めて収める図にする `aa`、`:tada:` のような短縮名を絵文字にする `emoji` の Emet の関数がある。
使うファイルをプロジェクトの `functions/` に写して取り込む。 [root ADR 0602](docs/adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)

```golem
@import functions/kaomoji.emet { kaomoji }
@import functions/emoji.emet { emoji }

[kaomoji alt="喜ぶ顔": ヽ(°∀°)ノ] [emoji: 完成しました :tada:]
```

短縮名の表の作り直し方は [extensions/README.md](extensions/README.md)（英語は [extensions/README.en.md](extensions/README.en.md)）にある。

### くの字点

`extensions/kunoji.emet` の `kunoji` は、くの字点の二字を返すインラインの命令である。
`[kunoji]` は `〳〵` を、`[kunoji voiced]` は濁点の付いた `〴〵` を返し、二字のあいだでは行を分けない。
ほかの位置引数を書くと、G02352 のエラーになり、何も返さない。 [root ADR 0604](docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)

```golem
@import functions/kunoji.emet { kunoji }

いよいよ[kunoji]、さまざま[kunoji voiced]
```

### PDF の出力と入稿

どの PDF もタグ付き PDF で、`manifest.toml` の `[targets.pdf]` に `pdfa = "2a"` と `pdfua = "1"` を書けば PDF/A-2a と PDF/UA-1 に準拠させる。
CI がその PDF を veraPDF で検証する（[docs/adr/0183](docs/adr/0183-tagged-pdf-and-pdf-a.md)）。
タグ付き PDF の構造の木では、相互参照は `Reference` になる。
ルビの親文字の中の `[ref-number]` と `[ref-title]` も `Reference` になる。
ルビの参照は、親文字の `RB` の中に置く（[Golem ADR 0360](docs/adr/0360-ruby-base-references.md)）。
読みを振らない字はルビの外に書くので、その参照はルビの外の参照になる（[Golem ADR 0393](docs/adr/0393-references-in-ruby-segments-without-readings.md)、[root ADR 0511](docs/adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。

画面で読む PDF は `golem build --target pdf-screen` で作り、`build/pdf-screen/` に書く（[root ADR 0431](docs/adr/0431-plain-pdf-1-7-target.md)）。
画面で読む PDF は、入稿する PDF と組版を共有する PDF 1.7 で、出力インテント、塗り足し、トンボを持たず、リンクを押せ、スウォッチの色を HTML と同じ sRGB で書く。
`--target pdf --target pdf-screen` で、入稿する PDF と画面で読む PDF を一度のビルドで作る。
`[figures]` の `color` で色を置き換えた図版のうち、PDF の図版は入稿する PDF と同じ CMYK のまま書き、SVG、PNG、JPEG の図版は HTML と同じ sRGB で書く（[root ADR 0445](docs/adr/0445-keep-the-cmyk-recoloring-of-pdf-figures-in-pdf-screen.md)）。
`manifest.toml` の `[targets.pdf-screen]` に `pdfua = "1"` を書けば、画面で読む PDF に PDF/UA-1 を宣言する。

Web やブログで表示する Markdown は `golem build --target markdown` で作り、`build/markdown/` に、原稿のファイルごとに GitHub Flavored Markdown のファイルを書く（[root ADR 0606](docs/adr/0606-markdown-output-target.md)）。
図版の画像は HTML と同じものを同じ相対パスで写し、ルビ、圏点、言語の指定は Markdown の中の HTML の要素で書く。
`manifest.toml` に `[targets.markdown]` を書けば、`--target` を省いた `golem build` も Markdown を作る。

反対に、Markdown の原稿は `golem import markdown INPUT --output OUTPUT` で Golem の原稿に変換する（[root ADR 0607](docs/adr/0607-import-markdown-as-golem-source.md)）。
Markdown は CommonMark 0.31.2 と GFM の表、取り消し線、タスクリスト、拡張の自動リンク、脚注の規則で読む。
取り消し線、HTML、入れ子の引用のように Golem に無い要素は、文字だけにする、形を変える、落とす、のどれかにし、箇所ごとに G10002 から G10010 の警告を出す。
`INPUT` と `OUTPUT` に `-` を書けば、標準入力から読み、標準出力に書く。

入稿する PDF は `golem build --target pdf --profile prod` で作る。
特色や加工版は `style.toml` の `[[plate]]` に宣言し、スウォッチの `plates` で版ごとの濃度を指定する。
版を宣言した入稿用 PDF の隣に `plates.json` が出る。
Shem で版別の TIFF を作るときは、PDF と `plates.json` を一緒に渡す。 [root ADR 0660](docs/adr/0660-print-plate-contract.md)
prod の PDF ビルドがエラーで書けなければ、前の `build/pdf/` と `pages.json` を片付ける。dev では前の結果を残す（[ADR 0326](./docs/adr/0326-discard-stale-pdf-after-build-errors.md)）。
通常の `golem build` は、プロジェクトのルートと今回選んだ出力フォルダーにある通常の `.DS_Store` を片付ける（[ADR 0329](./docs/adr/0329-output-path-file-diagnostic.md)）。
出力フォルダーと同じパスがリンクなら G08013、通常のファイルなら G08104 を出し、上書きしない。
`golem preflight` の要約の SHA-256 は、この PDF と一致する。
入稿前には `golem preflight --marks japanese` で PDF/X-4 の要件を調べる。
違反や検査できない箇所には、ISO 15930-7:2010 の条項と PDF 内の位置が示される。
[PDF/X-4 の検査器](docs/golem-pdf/specifications.md#pdfx-4-のファイルの要件の検査器) は規格を優先し、規定が矛盾するか欠ける場合に限って、対照試料で確かめた Acrobat の結果を使う。
根拠が定まらない条件は判定を保留する。
入稿の最終確認には商用のプリフライト（Acrobat や pdfToolbox など）を使う（[golem-pdf ADR 0016](docs/golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md)）。

トンボは、PDF の用途に合わせて選ぶ。

- 日本の印刷所に入稿する PDF は、`style.toml` の `[page]` に `bleed = "3mm"` を書き、`golem build --target pdf --marks japanese` で作る。
  塗り足しのない日本式のトンボはエラー（G07002）になる。
- 欧文の一重のトンボは `--marks western` で付ける。
- 閲覧用の PDF は `--marks` を付けずに作る。

見開きモードでトンボを付けた PDF には、ノンブルのないページのノドの側に隠しノンブルが入る。
左右固定モードでは隠しノンブルを入れない。
隠しノンブルの書体と色は `[hidden-folio]` の `character-style` で選ぶ（[Golem ADR 0365](docs/adr/0365-hidden-folio-style.md)）。
中綴じの本では `style.toml` の `[hidden-folio]` に `enabled = false` を書く（[golem-driver ADR 0021](docs/golem-driver/adr/0021-hidden-folios.md)）。
トンボの有無は PDF のインスタンス ID に入るので、閲覧用と入稿用の PDF は区別できる。

フォントの埋め込みと異体字には、次の決まりがある。
フォントの OS/2 の `fsType` が埋め込みかサブセット化を禁じている場合はエラーになる（[golem-driver ADR 0016](docs/golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。
原稿の異体字セレクタ（IVS）は PDF では字形の選択に使い、ToUnicode には基底の文字だけを書く（[golem-pdf ADR 0006](docs/golem-pdf/adr/0006-cid-system-info.md)）。

PDF と同じ `build/pdf/` には、各ページの最初の行が原稿のどのファイルの何行何列から始まるかを LSP の位置で表す `pages.json` も書く。

印刷用 PDF では、直接置いた PNG と JPEG の実効解像度がカラーで 300 ppi、グレースケールで 600 ppi、二値で 1200 ppi 未満なら G07151 で知らせる（[root ADR 0548](docs/adr/0548-report-low-image-resolution-in-print-pdf-builds.md)）。
エディタが改ページの位置の印を出すためのものである（[docs/adr/0195](./docs/adr/0195-page-start-positions-of-pdf.md)）。

### diagnostics と終了コード

diagnostics は `--format json` で JSON にできる。
diagnostic のコード（`G01001` など）の意味と直し方は [docs/diagnostics.md](docs/diagnostics.md) にまとめてある。
コードは `G` と、段階の 2 桁と番号の 3 桁からなる 5 桁の数字である（[docs/adr/0061](./docs/adr/0061-five-digit-diagnostic-codes.md)）。
関数を書く言語 Emet のコードは `E` で始まる（[docs/adr/0160](./docs/adr/0160-emet-function-language-core.md)）。

組み込み、Emet、プラグインのコマンド名は、評価の前に検査する。外側のコマンドに誤りがある場合も、中に書いたコマンドの名前を確認する。
選んだターゲットで、評価前に確定する見出しや注、行アキ、コードの書体も検査する。

組み込みと Emet のコマンドでは、引数の数や散文スロット、本体の有無のうち、原稿から決まるものを評価の前に検査する。
引数の展開で個数が決まるときは、展開後の評価で検査する。 [root ADR 0515](./docs/adr/0515-command-signature-table-and-static-arity-checks.md)

原稿から Emet のコマンドを呼ぶとき、位置引数が足りなければ、`golem check` と LSP は不足した引数が何番目かを宣言順に一つずつ表示する。
引数の展開がなければ静的パスで、あれば展開後に検査する（[root ADR 0565](./docs/adr/0565-preserve-missing-positional-argument-diagnostics.md)）。
組み込みコマンドのシグネチャにないキーワード引数には、書いたキーか、キーを作った展開の位置に G02339 を出す。
すでに専用のコードで報告している引数には、そのコードを使う（[root ADR 0545](./docs/adr/0545-reject-unknown-built-in-keyword-arguments.md)、[root ADR 0567](./docs/adr/0567-preserve-dedicated-keyword-diagnostics.md)）。

原稿に直接書いたスウォッチ、文字スタイル、圏点の形と、prod の校正用のコメントは、評価の前に検査する。 [root ADR 0518](./docs/adr/0518-static-checks-of-literal-values-and-names.md)
目次の深さと、改ページや行アキを指定する命令の引数も、原稿に直接書いた値を評価の前に検査する。
リンクの URL を引用符で囲んで直接書いた場合も、評価の前に検査する。
引用の位置や表示形式、前後に添える文字についても、原稿に直接書いた値を評価の前に検査する。
数の表記と、見出しや番号付きリストの番号についても、原稿に直接書いた値を評価の前に検査する。
コードの行番号や範囲の指定も、原稿に書いた値を評価の前に検査する。
表の読み込み形式、セルの読み方、列幅を原稿に直接書いた場合も、評価の前に検査する。
原稿に直接書いた言語タグと、アキの量も、評価の前に検査する。
ラベル、注の名前、索引の範囲と、ファイルのパスの書き方も、評価の前に検査する。
段落に直接当てたスタイルが原稿の改行を保つときは、行頭と行末のエスケープした空白も評価の前に検査する。
原稿の並びから続く行アキを判定できるときは、まとめられる行アキと、どれも 0 行のときの通知も評価の前に出す。
意味論 IR に入る数が、原稿に直接書いた値だけで範囲を超えると分かる場合も、評価の前に検査する。
原稿に直接書いたフレーム名と区切りスタイル名も、評価の前に `style.toml` と照合する。
段落スタイル名とチャネル名を直接書いた場合も、評価の前に定義と照合する。
変数名、名前空間、取り込む名前の予約語と、ファイルの冒頭にない設定も、評価の前に検査する。 [root ADR 0519](./docs/adr/0519-static-checks-of-declarations-and-imports.md)

終了コードは、成功が 0、エラーの diagnostic があれば 1、使い方の誤りが 2 である。

### 原稿の分量を調べる

プロジェクトのディレクトリで `golem stats` を実行すると、本文の文字数、ワード数、組版後の行数、400 字詰め原稿用紙でのページ数が分かる。
40 字×32 行のページに換算するには `golem stats --chars-per-line 40 --lines-per-page 32` を実行する。
組版後の行数を調べるため、プロジェクトで指定した書体を使う。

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
| sofel | v1.0.0-rc4 |
| wasmtime | 50.0.1 |
| zlib | 1.3.2 |
| hyph-utf8（欧文の八つの言語のハイフネーションのパターン） | コミット 5684c0f |
| wasm のツールチェーン（ghc-wasm-meta の 9.10 の flavour） | ghc-wasm-meta のコミット 8079eb96、GHC 9.10.3.20260731、wasi-sdk（clang 21.1.8）、cabal 3.14.2.0 |
| cborg（wasm の版だけ） | 上流のコミット 6ef2791c |
| skylighting、skylighting-core（wasm の版だけ） | Hackage の 0.15.0.1 に `scripts/wasm/patches/` の差分を当てたもの |

固定の仕方は、ライブラリごとに違う。

- sofel は `scripts/fetch-sofel.sh` で固定した版のヘッダーと静的ライブラリを用意し、golem-font にリンクする。 [root ADR 0581](docs/adr/0581-use-sofel-for-shaping-and-font-processing.md)
  言語を指定しないシェイピングは、実行環境のロケールによらず同じグリフと配置を使う。 [root ADR 0585](docs/adr/0585-keep-shaping-language-independent-of-process-locale.md)
- zlib は Hackage の `zlib-clib` 1.3.2 を同梱するバージョンとして使う（`cabal.project` で固定）。
- wasmtime はプラットフォームごとの C API の配布物を `scripts/fetch-wasmtime.sh` で取得する（SHA-256 を検証し、`third_party/wasmtime` に置く。`third_party/wasmtime/VERSION` の名前と SHA-256 がスクリプトのものと一致しなければ取り直す）。
- wasm の版（`golem.wasm`）のツールチェーンは、ghc-wasm-meta の配布物を `scripts/fetch-ghc-wasm.sh` で x86-64 の Linux の向けだけ取得する（各アーカイブの SHA-256 と、`autogen.json` の SRI の値を 16 進に直したものを検証し、`third_party/ghc-wasm` に置く、[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)）。

wasm の版だけは、ネイティブの版と違うパッケージを使う（[docs/adr/0202](./docs/adr/0202-packages-that-do-not-build-for-wasm.md)）。
32 ビットで組めない cborg 0.2.10.0 の代わりに、上流のコミット 6ef2791c を `cabal.project.wasm` の `source-repository-package` で使う。
`network` に依存する `xml-conduit` を外すために、Hackage の `skylighting` 0.15.0.1 と `skylighting-core` 0.15.0.1 に `Skylighting.Parser` と `Skylighting.Loader` を除く差分（`scripts/wasm/patches/`）を当てたものを、`scripts/fetch-wasm-packages.sh` で `third_party/wasm-packages/` に置いて使う。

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
```

その後にビルドし、テストする。

```bash
cabal build all
```

```bash
cabal test all
```

`[cites: [cite a page=5]|[cite b page=7]]` は、文献ごとの頁を一つの引用の印にまとめる（[root ADR 0385](docs/adr/0385-bibliography-and-citation-styles.md)）。
各スロットには単一キーの `cite` を一つ置き、同じキーを二度書くと、そのキーの位置で G02147 になる。

引用の引数を扱うライブラリ API の `Golem.Eval.CitationArgument.decodeCitationArgument` は、位置の 26 種類と文字列の前置き・後置きを型付きの値に変換する。
通常の `cite` は、この API で位置と文字列の前置き・後置きを読む。
`validateCitationLocatorArguments` は、名前と値の位置を持つ引数列について、位置の種類の競合と重複、未知の引数名、不正な位置の値を入力順に検査する。
通常の CLI も同じように検査し、引数名と値の位置で誤りを報告する。

参考文献の宣言の差し込み片を扱うライブラリ API は、golem-bibliography の `Golem.Bibliography.Formats` にある（[root ADR 0470](docs/adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
通常の CLI の一覧にも `sort` と `label` を適用し、PDF、HTML、EPUB の二行目以降は `hanging-indent` で字下げする。
差し込み片のテストは `cabal test golem-assemble-test --test-options='-p /0470/'` で実行する。
宣言向けの書誌データは `Golem.Bibliography.Csl.decodeCslRecords` で読み、編者、DOI、名前の並べ替えのキーなどを保持する。
書誌データの読み取りのテストは `cabal test golem-bibliography-test` で実行する。
スタイル宣言の型は `Golem.Bibliography.Style`、TOML の読み取りと書式の検査は `Golem.Project.Bibliography` にある。
宣言のテストは `cabal test golem-project-test --test-options='-p /0470/'` で実行する。
`parseStyle` は、未選択の宣言も含めて必須キーを検査する（[root ADR 0475](docs/adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)）。
著者のキーで並べる宣言では、名前を表示しなくても `names.author.part-delimiter` が必要になる（[root ADR 0480](docs/adr/0480-complete-bibliography-sorting-and-conditional-formats.md)）。
本と言語別の宣言を合成した後にも不足を検査し、明示した空文字列は有効な区切りとして扱う。
名前の先頭と末尾の保持、二人のときの区切り、言語別の上書き、引用全体の囲みを扱う API もある。
二度目以降の注の書式を選ぶ API は、選んだ種類、全体の二度目の書式、全体の通常の書式の順に調べ、呼出側から最初の注番号を受け取る。
通常の CLI は、選んだ自作の宣言から引用と一覧の共通の出力を作る。
名前の書式、文献ごとの言語、引用全体の囲み、引用の年順と著者年順、同著者同年の接尾辞、宣言で選ぶ位置ラベルとその前後の配置と区切り、前置きと後置きを扱い、PDF、HTML、EPUB、テキストで使う。
`[cite キー form=year]` は、著者と年のスタイルでは `citation-year` で組み、番号と注のスタイルでは通常の引用と同じになる。
種類ごとの `citation` と `citation-year` で通常の引用と年だけの引用を上書きできる。
選んだ種類の表で項目を省くと全体の書式を使い、明示した空配列ではその書式の片を出力しない。
片には、欄が無い場合だけ組む `{!DOI}{URL}` などの条件と、数の文字列を英語の序数にする `{edition:ordinal-en}` を書ける。
`ordinal-en` を書いた欄の JSON 数値は、固定幅整数に切り詰めずに十進の文字列にして使い、整数でない値はそのまま書く。
係数の桁数と指数の絶対値の和が 1024 を超える値は、10 の累乗を展開せず、指数の形のまま書く。
同じ片の配列にある、その欄の通常の差し込みと不在条件も同じ値を読み、表記を書かない差し込みには序数の接尾辞を付けない。
`citation-mode = "note"` の宣言を選ぶと、通常の CLI は、書き手の注の外の引用を `note-channel` の注にし、注の本文に `citation` の書式で文献を組む。
書き手の注の中の引用は、新しい注を作らず、その場で組む。
同じ文献を別の注で二度目から引くと `subsequent` の書式になり、`{first-note}` は、その文献を最初に引用した注の番号になる。
最初の注の識別情報は、PDF のページ別脚注では確定した番号に変わり、ほかの媒体とチャネルでは S1 の番号のままである。
この経路では、実際の注番号が指定した数の表記の範囲外なら PDF の生成を中止する。
S1 の注に含まれる引用を、注のチャネルと位置と番号、注内の出現順とともに読み出す API もあり、同じ原稿位置と内容の引用を区別する。
同じ原稿を複数回使って注番号を振り直す場合も、文書の出現順で区別する。
この読み出しは、最初の注を決めたり、原稿や出力を変えたりしない。
解決済みの文献と最初の注の指定を呼出側から渡し、この出現順で注ごとの引用の表を作る API もある。

`formatBibliographyCitationMark` は、解決済みの文献を受け取り、一つの印の並べ替えと個別の書式、前置きと後置き、全体の囲みを共通に組む。
最初の注やチャネルは、この API では選ばない。

ライブラリの `prepareBibliographyNotes` は、注モードの引用印を S1 の前に未採番の注へ包む。
元からある注は保持する。
注ごとの引用の片の表は通常の CLI が作り、PDF、HTML、EPUB、テキストが注内の出現順を使って片を選ぶ。
PDF のルビの親文字の中の引用の字面は未接続である。
IEEE、Vancouver、SIST 02、Unified Style Sheet for Linguistics、APA、Chicago の二つ（`chicago-notes-bibliography`、`chicago-author-date`）の同梱宣言は `modules/golem-project/data/bibliography/` にあり、同じ読み手を使って選び、別名に写した宣言と同じ文字列を組む。
IEEE の三つの一次資料例とほかの三つのスタイルの一例ずつ、IEEE の著者名の六人と七人の境界を照合している。
APA の三例は研究文書に記録した二次資料の文字列と照合し、名前の二十人と二十一人の境界、斜体の範囲、0.5 インチの字下げは APA の公式資料で確かめている。
Chicago の二つは Widener University の案内（二次資料）の書誌例と照合し、注の本文の書式は確かめていない。
`samples/papers/` の四つの見本の論文は、CI の `sample-papers` のジョブが診断なしで組めることを確かめる。
差し込み片の `renderBibliographyFragments` は、欄の値と句読点を分け、値の欄名を保持する。
`renderBibliographyFragmentsWith` は値を引く関数に数の表記も渡し、月名と数の月を選べるようにする。
`bibliographyEntryParts` が欄ごとの文字スタイルを付け、HTML、EPUB、PDF はスタイルを、テキストはその中の文字を出す。
名前の書式と文献の並べ替えは `Golem.Bibliography.Names` と `Golem.Assemble.BibliographySort` にあり、解決済みのオプションとキーを受け取る。
部分宣言の上書きは `overlayBibliographyStyle` が行い、省略されたキーの既定値を追加しない。
`bibliographyTypeFor` は文献種別の宣言を選び、その種別の宣言が無いときは明示した `types.default` を使う。
`applyBibliographyNames` は、呼出側の明示したオプションに、宣言で書いた名前のキーだけを重ねる。
数で渡したページ範囲は、`Golem.Assemble.BibliographyRanges` が明示した `full` または `minimal` と区切り文字列で組む。
ラテン文字のソートキーは `Golem.Unicode.Latin` が Unicode 17.0.0 の表から作る。
`authorNeedsSortKeyWarning` は、一覧に載せるか、著者順で並べるか、並べ替えのキーがあるかと第一著者の姓から、警告が必要かを返す。
姓の漢字・かなの判定は `Golem.Unicode.Script` が Unicode 17.0.0 の Script の表を使って行う。
一次資料の書誌例 4 件と、その例を組む宣言は `modules/golem-project/test/fixtures/bibliography/` にある。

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

```bash
scripts/gen-parser.sh
```

golem-driver が埋め込む `VERSION` と golem-evaluate が埋め込む `docs/diagnostics.md` も、`scripts/gen-embedded.sh` で生成したモジュール（`modules/golem-driver/src/Golem/Driver/Version/Embedded.hs` と `modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs`）をコミットする（[docs/adr/0434](./docs/adr/0434-split-evaluation-from-golem-driver.md)）。
どちらかのファイルを変えたら、同じ変更で生成し直す。
golem-font に依存するパッケージは、wasm で組むために Template Haskell を使わない（[docs/adr/0203](./docs/adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)）。

```bash
sh scripts/gen-embedded.sh
```

#### 組版の見本

[examples](examples/README.md) から、golem-driver がテストに使うプロジェクトを開ける。
各プロジェクトは、`manifest.toml` のあるディレクトリを Aleph で開くか、必要なフォントを用意してからそのディレクトリで `golem build` を実行する。

#### パブリックドメインの fixture

テストの fixture の『テンペスト』と『蟹工船』、`examples/driver/pd/` の十冊は、`scripts/fixtures/fetch-public-domain.sh` が原文を取得して作る。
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
cabal install exe:golem --installdir="$HOME/.local/bin" --install-method=copy --overwrite-policy=always
```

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

変更が `docs/` の下のファイル、`tools/textlint/` の下のファイル、リポジトリの根の Markdown のファイルだけの場合、`build`、`determinism`、`visual`、`format`、`release-scripts`、`scripts-macos`、`plugins`、`editors-lsp`、`verapdf` は省かれる（[docs/adr/0009](./docs/adr/0009-ci-speed.md)、[docs/adr/0036](./docs/adr/0036-textlint-for-documents.md)）。
ただし、ビルドやテストが読む文書（今は `docs/diagnostics.md`）を変えた場合はビルドする（[docs/adr/0021](./docs/adr/0021-docs-workflow-and-ci-gate.md)）。
判定は `scripts/ci/needs-build.sh` が行い、プルリクエストの変更のパスは分岐点からの差分で取る（`scripts/ci/changed-paths.sh`）。
ファイルの移動は、移動元と移動先の両方を変更のパスとして数える（[docs/adr/0070](./docs/adr/0070-changed-paths-without-rename-detection.md)）。
`adr` と `textlint` は、変更のパスにかかわらず常に走る。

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
- `anchors`：`docs/diagnostics.md` か `modules/golem-evaluate/src/Golem/Evaluate/Explain.hs` を変えたプルリクエストと `main` への push で、GitHub の API が描いた `docs/diagnostics.md` の HTML に、すべての diagnostic のコードの見出しの `id`（`user-content-g01017` の形）があることを確かめる（`scripts/ci/github-anchors.sh`）。
  API から引けないフォークのコミットは飛ばし、`main` への push で確かめる（[docs/adr/0235](./docs/adr/0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)）。

#### コードのワークフロー（ci.yml）

`ci.yml` のジョブは次のとおりである。

##### `changes`

`changes` は、次のことを確かめ、変更のパスからビルドが要るかを決める。

- ビルドが読む `docs/` の下の文書が一覧にあること。
- 全パッケージが `-Werror=incomplete-patterns` でビルドされること（`scripts/ci/incomplete-patterns.sh`、[docs/adr/0027](./docs/adr/0027-exhaustive-command-dispatch-by-types.md)）。
- 全パッケージのすべてのコンポーネントが `-Werror` でビルドされること（`scripts/ci/werror.sh`、[docs/adr/0245](./docs/adr/0245-keep-the-warnings-of-ci-at-zero.md)）。
- `unsafePerformIO` の使用が一覧のとおりであること（`scripts/ci/unsafe-io.sh`、[docs/adr/0034](./docs/adr/0034-fewer-unsafe-perform-io.md)）。
- `modules/` のプログラムが実行中に capability の数を変えないこと（`scripts/ci/rts-capabilities.sh`）。
- すべてのテストのスイートが、(`x86_64`, `aws`)、(`x86_64`, `azure`)、(`aarch64`, `azure`) のアーキテクチャと実行機のクラウドの組のそれぞれに、時間の上限を一つずつ持つこと（`scripts/ci/suite-limits.sh --check`、[ADR 0292](./docs/adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)、[root ADR 0532](./docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md)）。
- プラグインの ABI のバージョンが直前のリリースからの ABI の変更に合っていること（`scripts/ci/abi-version.sh`、[docs/adr/0052](./docs/adr/0052-plugin-abi-version-bump-rule.md)。直前のリリースが `v1.0.0` 以降なら、ABI の変更の予告と patch の規則も）。
- 直前のリリースが `v1.0.0` 以降なら、diagnostic のコードが 1.x の約束を守っていること（`scripts/ci/diagnostic-codes.sh`、[docs/adr/0174](./docs/adr/0174-compatibility-promises-for-1-0.md)）。

スクリプトのテストは `scripts-linux` に分け、ビルドがその終わりを待たないようにしている（[docs/adr/0097](./docs/adr/0097-ci-same-path-before-build-and-env-check-runner.md)）。

##### `scripts-linux`

`scripts-linux` は、スクリプトのテストを `ubuntu-24.04` で実行する。
対象は、`scripts/ci/`、`scripts/manual/`、`scripts/env-determinism/`、`scripts/visual/` のスクリプトと、手でだけ動くスクリプト（`scripts/gen-vertical-orientation.sh`、`scripts/fixtures/` の二本、`scripts/plugin-licenses.sh`、`scripts/wasmtime-advisories.sh`）と、`scripts/gen-embedded.sh` のテスト（`scripts/ci/test.sh`、`scripts/manual/test.sh`、`scripts/env-determinism/test.sh`、`scripts/visual/test.sh`、`scripts/test.sh`、[docs/adr/0078](./docs/adr/0078-tests-for-release-and-hand-run-scripts.md)、[docs/adr/0093](./docs/adr/0093-fetch-shem-pinned-by-version-and-sha256.md)）である。
`scripts/ci/test.sh` は、`modules/` の Haskell のソースの `unsafe` の FFI の呼び出しが `scripts/ci/unsafe-ffi.tsv` の一覧のとおりであることと、どの `foreign import` も `safe` か `unsafe` を書くことも確かめる（[root ADR 0435](./docs/adr/0435-call-long-ffi-functions-safely.md)）。
ワークフローのすべての action がコミットの SHA と版の注釈で指定されていることも、`scripts/ci/actions-pins.sh check` で確かめる（[docs/adr/0296](./docs/adr/0296-pin-every-github-action-by-commit-sha.md)）。
`needs` も条件も持たず、文書だけの変更でも走る（[docs/adr/0097](./docs/adr/0097-ci-same-path-before-build-and-env-check-runner.md)）。

##### `build`

`build` は、x86-64 と aarch64 の Linux でビルドとテストを行う。
10 分で終わらないテストのスイートは `scripts/ci/suite-timeout.sh` が止めて失敗にする。
終わったスイートは、かかった秒を標準エラーに一行で書き、その秒が `scripts/ci/suite-limits.tsv` のアーキテクチャと実行機のクラウド（`scripts/ci/runner-cloud.sh`）の組ごとの上限を超えれば失敗にする。
上限は、直近の `main` への push の 20 回の中央値 m から `max(10, ceil(2 × m))` で決める（[ADR 0292](./docs/adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)、[root ADR 0532](./docs/adr/0532-limit-suite-times-by-architecture-and-cloud.md)）。

行の帯の区間を調べる `golem-geometry-test` は、頂点数ごとに 80 個の多角形を両方の塗り規則と 55 通りの帯で検査する。
80 個を選んだ CI の結果は、[行の帯の区間の列挙テストの計測記録](docs/benchmarks/2026-12-05-strip-interval-test-samples.md) にある。

ビルドの後に、生成物と出力を確かめる。
生成したパーサーが文法と一致すること、`scripts/gen-embedded.sh` で生成した golem-driver と golem-evaluate のモジュールが `VERSION` と `docs/diagnostics.md` と一致すること（[docs/adr/0203](./docs/adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)）を確かめる。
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
x86-64 では同じコミットを七つのランナーでビルドする。
`tests-driver-a` と `tests-driver-b` が golem-driver のテストのスイートを二つに分けて、`tests-rest-a` と `tests-rest-b` がそのほかのスイートを二つに分けて（振り分けは `scripts/ci/test-suites.sh` が `.cabal` から決める）受け持つ（[docs/adr/0416](./docs/adr/0416-shorten-the-build-of-the-pull-request-ci.md)、[docs/adr/0457](./docs/adr/0457-split-the-tests-rest-runner-in-two.md)）。
`tests-driver-a` は golem-driver-pdf-test、golem-driver-cli-test、golem-driver-global-test を、`tests-driver-b` は golem-driver-page-test、golem-driver-output-test、golem-driver-parallel-test を走らせる。
`tests-rest-a` は golem-emet-test、golem-parser-test、golem-typeset-test を、`tests-rest-b` はそのほかのスイートを走らせる。
rest の両脚は、`scripts/ci/run-rest-suites.sh` が一覧の順に一つずつ `cabal test --jobs=1 TARGET` を呼ぶ。
途中で失敗しても残りを実行し、一つでも失敗したら脚を失敗にする（[root ADR 0481](./docs/adr/0481-run-rest-test-suites-one-at-a-time.md)）。
driver の両脚は、従来どおり一覧を一度の `cabal test` に渡す。
`outputs` は、ほかのジョブが待つ成果物（`editors-lsp` の golem、見た目の回帰テストの PDF（`visual` を待たせないよう最初に組む）、`wasm` と比べるネイティブの一覧、`verapdf` の PDF）を作る。
`outputs-checks` は、そのほかの出力の手順（epubcheck、決定性の検査の出力、マニュアル）を、`env` は環境を変える検査を受け持つ（[docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
aarch64 では五つのランナーでビルドし、x86-64 と同じく `tests-driver-a`、`tests-driver-b`、`tests-rest-a`、`tests-rest-b` がテストのスイートを、`outputs` が決定性の検査の出力を受け持つ。

ランナーは、自分が使うものだけを組む（`scripts/ci/build-targets.sh`、[docs/adr/0395](./docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
テストのランナーは自分が走らせるテストのスイートを、出力と環境の検査のランナーは実行ファイルの `golem` だけを組む。
`tests-rest-a` は `peg-hs` も、`tests-rest-b` はテストのスイートが組まない `golem` のほかの、ネイティブで組める実行ファイルも組む。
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
`changes` だけを待って `build` と同時に始まり、`build` の x86-64 の `outputs` が成果物 `visual-pdfs` を上げるのを `scripts/visual/wait-pdfs.sh` で待つ（上限は 60 分、ジョブは 75 分。`outputs` が上げずに終わると失敗する、[docs/adr/0099](./docs/adr/0099-visual-job-waits-only-for-visual-pdfs.md)）。
成果物は既定で 30 秒ごとに問い合わせる。
見つからなければ初回と以降 4 間隔ごとに生成元のジョブを確認する。
GitHub API が利用上限を返したときは、応答に従って待ってから再試行する（[ADR 0333](./docs/adr/0333-wait-for-ci-artifacts-with-fewer-api-requests.md)）。
集約ジョブの警告検査でも、ジョブ一覧の取得が利用上限に達したら最大 60 分待つ（[Golem ADR 0349](./docs/adr/0349-retry-ci-job-list-on-rate-limit.md)）。
全ページを取得してから各ジョブのログを検査する。

待ち終えた後の取り寄せは、`actions/download-artifact` ではなく `scripts/ci/download-artifact.sh` で行う（[docs/adr/0442](./docs/adr/0442-download-the-waited-artifacts-with-retries-checked-by-digest.md)、[docs/adr/0446](./docs/adr/0446-pick-the-newest-artifact-of-a-name-across-attempts.md)）。
`wait-pdfs.sh` が見つけた直後の成果物を `actions/download-artifact` が見つけられずに失敗したことがあり、このスクリプトは取れるまで取り直す。
一覧の API で、この実行の同じ名前の期限切れでない成果物のうち `created_at` がいちばん新しいものを選び、その zip を取り寄せて、SHA-256 が成果物の `digest` と一致したら展開する。
上げる側のジョブを再実行した実行では、前の試行の成果物が同じ名前で一覧に残るので、いちばん新しいものを選ぶ。
選んだ成果物の id と `created_at` と、名前の一致した成果物の数は標準エラーに書く。
成果物がない、選んだ成果物に `digest` がない、取り寄せが 404 か利用上限で失敗した、のどれかなら、5 秒おきに 12 回まで取り直す。
いちばん新しいものが二つ以上あるとき、SHA-256 が一致しないとき、取り寄せがほかの理由（401 や 403 など）で失敗したときは、取り直さずに失敗する。
成果物の zip を取り寄せるには、トークンに `actions: read` が要る。
`wasm`、`editors-lsp`、`verapdf` も同じスクリプトで取り寄せる。

上がった `visual-pdfs` を取り寄せ、固定した版の shem で 72 dpi の PPM に描き、ページごとの SHA-256 が `scripts/visual/pages/` の参照と一致することを `scripts/visual/check.sh` で確かめる。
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
`needs` も条件も持たず、文書だけの変更でも走る。

##### `editors-lsp`

`editors-lsp` は、ヘッドレスの Neovim 0.12.6 で、golem lsp とエディタの文法を `tools/editors/nvim/test.sh` で確かめる（[docs/adr/0231](./docs/adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。
確かめるのは、位置の符号化、diagnostic の列の丸め、notice の severity と quickfix と `silence-notices`、空白の semantic tokens とその強調のグループ、`style.toml` と `preflight.toml` の補完の一覧と選んだ後の行、`tools/editors/README.md` の nvim-treesitter を使わない手順である。
各テストの期待を反転すると失敗することも `--self-test` で確かめる。
`changes` だけを待ち、`build` の x86-64 の `outputs` が上げる成果物 `golem-linux-x86_64` を `scripts/visual/wait-pdfs.sh` で待ち、`visual` と同じく `scripts/ci/download-artifact.sh` で取り寄せる（トークンに `actions: read` を持つ）。
Neovim は `tools/editors/fetch-nvim.sh` が版とアーカイブの SHA-256 で固定する。

##### `wasm`

`wasm` は、PDF の組版を wasm の reactor モジュールにした `golem.wasm` を組み、ネイティブの `golem` と同じ PDF と diagnostics を返すことを確かめる（[docs/adr/0199](./docs/adr/0199-pdf-typesetting-as-wasm-reactor.md)、[docs/adr/0202](./docs/adr/0202-packages-that-do-not-build-for-wasm.md)）。
`build` と同じく `changes` の `build` が真のときに、`build` と同時に走る。

組む手順は次のとおりである。
ghc-wasm-meta の 9.10 の flavour のツールチェーンを `scripts/fetch-ghc-wasm.sh` で取り、`skylighting` の差分を `scripts/fetch-wasm-packages.sh` で当てる。
sofel の WASI 用のヘッダーと静的ライブラリは `scripts/fetch-sofel.sh --wasm` で用意する。
`cabal.project.wasm.freeze` の版が `cabal.project.freeze` と一致することを `scripts/ci/wasm-freeze.sh` で確かめてから、`cabal.project.wasm` で `golem-wasm` を組む。
組んだ直後の `golem.wasm` に例外処理の古い形の命令がないことを `scripts/wasm/legacy-eh.sh` で確かめる（Node で `--no-experimental-wasm-legacy-eh` を付けて検証する、[docs/adr/0238](./docs/adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)）。

組んだ `golem.wasm` は、二つの方法で確かめる。
`setup-node` の Node LTS の `node:wasi` で `scripts/wasm/run.mjs` から動かし、エクスポートとインポート、読めない入力の枠、`[plugins]` を書いたマニフェスト（G06106）、同じインスタンスと新しいインスタンスでの繰り返しを確かめる。
`scripts/wasm/compare.sh` で入力ごとの PDF と diagnostics の JSON と終了コードの SHA-256 の一覧を作り、`build` の x86-64 の `outputs` がネイティブの `golem` で作って上げる一覧 `wasm-native-list` を `scripts/visual/wait-pdfs.sh` で待ち、`visual` と同じく `scripts/ci/download-artifact.sh` で取り寄せて（トークンに `actions: read` を持つ）、`diff` で比べる。
`golem.wasm` と一覧は成果物 `golem-wasm` として上げる。

キャッシュは三つに分ける。
ツールチェーンと wasm の cabal の store と索引は一つのキャッシュ、ネイティブの GHC で組んだ `alex` と `happy` は別のキャッシュ、`dist-wasm` はコミットごとのキャッシュに置く。
`dist-wasm` を保存するのは `main` への push だけで、プルリクエストは `main` の `dist-wasm` を戻して変わったパッケージだけを組み、保存しない。
ビルドに関わる変更のあるプルリクエストごとに走らせる頻度は変えない（[docs/adr/0219](./docs/adr/0219-frequency-of-the-wasm-job-and-its-uncached-runs.md)）。
最後の `Times` のステップは、ツールチェーンのキャッシュが外れた理由（ツールチェーンを替えた、プロジェクトか freeze が `main` と違う、どれも同じなのに外れた）を `scripts/ci/wasm-cache.sh` で一行に書き、三つめ（キャッシュが消された）では `::notice::` の注釈を出してジョブは通す。
注釈を warning にしないのは、後述の `ci` ジョブの warning の検査でマージを止めないためである（[docs/adr/0427](./docs/adr/0427-warning-gate-and-jobs-without-logs.md)）。
ツールチェーンか freeze を替えるプルリクエストの最初の実行は 5 分を超えてよい（CONTRIBUTING の「GitHub Actions」）。

##### `verapdf`

`verapdf` は、`build` の x86-64 の `outputs` が上げる成果物 `conformance-pdfs` の PDF を、veraPDF で PDF/A-2a と PDF/UA-1 として検証する（`scripts/ci/verapdf.sh`、[docs/adr/0183](./docs/adr/0183-tagged-pdf-and-pdf-a.md)）。
`visual` と同じく `changes` だけを待って `build` と同時に始まり、Nix の導入と veraPDF の取得を終えてから、`conformance-pdfs` が上がるのを `scripts/visual/wait-pdfs.sh` で待つ（上限は 60 分、ジョブは 75 分。`outputs` が上げずに終わると失敗する）。
待ち終えたら、`visual` と同じく `scripts/ci/download-artifact.sh` で取り寄せる（トークンに `actions: read` を持つ）。
`build` の全体を待たないので、CI の臨界経路にない（[docs/adr/0244](./docs/adr/0244-take-verapdf-off-the-critical-path-of-ci.md)）。

##### `caches`

`caches` は、`main` への push で、`build` と `wasm` が終わった後に（どちらかが失敗しても）走り、`main` の古い `dist-` のキャッシュを消す（[docs/adr/0228](./docs/adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md)）。
`gh cache list` で `main` の `dist-` のキャッシュの一覧を取り、三つの族（x86-64 と aarch64 の `dist-newstyle`、`dist-wasm`）のそれぞれで作った日時のいちばん新しいもの一つを残し、ほかの `dist-` のキャッシュを `scripts/ci/stale-dist-caches.sh` が選んで `gh cache delete` で消す。
消したキーと、消す前と後のキャッシュの量をジョブの要約に書く。
`ci.yml` でトークンに書き込みの権限（`actions: write`）を持つのはこのジョブだけで、`actions/checkout` のほかにアクションを使わず、ビルドもテストも走らせない。
失敗するとジョブは失敗になるが、`ci` はこのジョブを待たない。

##### `ci`

`ci` は、`ci.yml` のほかのジョブ（`caches` を除く）がすべて成功したか、省かれたことを確かめる（`scripts/ci/gate.sh`）。
別の step で、同じ実行の終わったジョブ（省かれたもの、step を一つも走らせずに取り消されたもの、`ci` 自身を除く）のログを読み、`scripts/ci/warnings-allowed.tsv` にない warning がないことを確かめる（`scripts/ci/job-logs.sh`、`scripts/ci/log-warnings.sh`、[docs/adr/0245](./docs/adr/0245-keep-the-warnings-of-ci-at-zero.md)、[docs/adr/0427](./docs/adr/0427-warning-gate-and-jobs-without-logs.md)）。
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
  段の名前と失敗のメッセージは、[root ADR 0415](./docs/adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md) が決めたとおり `root ADR 0348 I4, I7: ` で始まる（I4 と I7 は、ADR 0348 の不変条件の 4 番目と 7 番目、R4 と R7 を指す）。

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
四回目は、ADR 0305 を入れた後のコミットで、すべて通った。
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

`.github/workflows/release.yml` は、`v` で始まるタグの push と `workflow_dispatch` で動く（[docs/adr/0004](./docs/adr/0004-binary-distribution-and-release.md)）。
`workflow_dispatch` では、配布物を作って検査し、そのコミットのリリースノートを書くところまでを行い、リリースは作らない。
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
  添えるのは、`SHA256SUMS`、来歴の証明、GMP のソース、x86-64 の Linux の配布物で組んだ二つのマニュアルの PDF と HTML（`golem-manual-<タグ>` と `golem-dev-manual-<タグ>`）、コミットした見本のプラグイン（`extensions/*.wasm`、[docs/adr/0106](./docs/adr/0106-sample-plugins-in-rust.md)）、そのライセンスの文書のアーカイブ（`golem-plugins-licenses-<タグ>.tar.gz`、[docs/adr/0133](./docs/adr/0133-third-party-licenses-of-sample-plugins.md)）、`notes` が書いたリリースノートである。
  その後に、下書きの `SHA256SUMS` を下ろして `dist/` のファイルと照らし、上げたアーカイブのそれぞれに `gh attestation verify` を走らせる（[docs/adr/0230](./docs/adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)）。
  Node と Claude Code は入れない。

## License

[MIT](./LICENSE) © tett23

ただし、二つのマニュアルの `manual/` と `manual-dev/`（`fonts/` を除く）と、そこから組んだ PDF と HTML は、[CC0 1.0](./manual/LICENSE) で公開している（[docs/adr/0082](./docs/adr/0082-manuals-under-cc0.md)）。
マニュアルの PDF に埋め込んだフォントと、HTML と一緒に配るフォントは、SIL Open Font License 1.1 のままである。
