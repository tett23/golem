# ADR 0604: 見本の関数とプラグインを extensions/ にまとめ、くの字点の命令を足す

Status: accepted-pending

## 文脈

[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md) は、利用者が足す見本の Emet と wasm を、リポジトリの直下の `extensions/` に一つのディレクトリとしてまとめると決めた。
しかし、それより前に作った見本は、別の場所にある。

- `functions/`: Emet の関数の見本（数、日付、奥付、文字の加工）と、その README。
- `plugins/`: Rust で書いたプラグインの見本、プラグインの SDK、作った `.wasm`、作るためのスクリプト（[root ADR 0106](0106-sample-plugins-in-rust.md)）。

利用者が見本を一か所で見られるように、メンテナーは、2026-12-07 に、これらも `extensions/` にまとめると決めた。
README には、各見本で何ができるかと、自分で関数やプラグインを作るときの案内を書く。

同じ日に、メンテナーは、くの字点の命令を足すと決めた。
くの字点（〳〵、〴〵）は、縦組みで繰り返しを表す二字の記号である。
キーボードからの入力が難しいので、インラインの命令で書けるようにする。

## 調査した事項

手元の main（c3905a71d）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。

- `functions/` には、`numbers.emet`、`dates.emet`、`colophon.emet`、`text.emet` と `README.md` がある。
  README は、関数には配布の仕組みが無いので、ファイルをプロジェクトに写して使うと書いている。
- `plugins/` は Cargo のワークスペースで、`auto-tcy`、`bar-chart`、`first-ruby`、`glossary`、`kansuji`、`lookup`、`sou-ruby`、`tsv-table` の八つのプラグイン、共有のクレート `ruby-common`、SDK の `golem-plugin-sdk`、`build.sh`、`rustc-wrapper.sh` と、作った `.wasm` の `plugins/wasm/` を持つ（[root ADR 0106](0106-sample-plugins-in-rust.md)）。
- `plugins/build.sh` は、`--remap-path-prefix` でワークスペースのパスを `/golem/plugins` に置き換えて `.wasm` を作る（0106 の 89 行）。
  そのため、置き換えた先の文字列が同じなら、ワークスペースの場所を移しても `.wasm` のバイト列は変わらない。
- `plugins/` のパスは、`.github/workflows/ci.yml`、`.github/workflows/release.yml`、`scripts/ci/test.sh`、`scripts/test.sh`、`scripts/plugin-licenses.sh`、`scripts/wasm/run.mjs`、golem-driver、golem-plugin、golem-project、golem-cli、golem-lsp のテスト、`README.md`、`docs/specifications.md`、利用者のマニュアルの第 10 章が参照している。
- `examples/emet-generative-art/` は、Emet の図を使った本のプロジェクトの見本である。`examples/driver/` の各ディレクトリと `modules/golem-plugin/test/plugins/` は、テストの入力である。
- `〳`（U+3033）、`〴`（U+3034）、`〵`（U+3035）は、分離禁止文字（JLReq の cl-08）として扱われ、分離禁止文字どうしのあいだでは改行しない（`docs/specifications.md` の 8081 行と 8082 行）。
  くの字点の入力のための命令はまだ無い。

## 実装すること

### extensions/ の構成

`functions/` と `plugins/` の中身を `extensions/` に移し、`functions/` と `plugins/` は消す。
`extensions/` の構成は、次のとおりとする。

- `extensions/` の直下に、すべての Emet の見本（`.emet`）を置く。0602 と 0603 の見本、`functions/` の四つのファイル、この ADR の `kunoji.emet` である。
- `extensions/` の直下に、作った `.wasm` を置く。今の `plugins/wasm/<名前>.wasm` は `extensions/<名前>.wasm` になる。Emet を wasm にコンパイルできるようになったら、その `.wasm` も同じく直下に置く。
- Rust のプラグインのクレート、`ruby-common`、`golem-plugin-sdk` は、`extensions/<名前>/` のディレクトリに置く。Cargo のワークスペースの `Cargo.toml`、`Cargo.lock`、`rust-toolchain.toml`、`build.sh`、`rustc-wrapper.sh` は `extensions/` の直下に置く。
- ライセンス文は、今と同じく、見本ごとのファイル名で直下に置く。

これは、0603 の「サブディレクトリは作らない」を置き換える。
Rust のクレートだけはディレクトリを持ち、Emet と `.wasm` は直下に並べる。

`build.sh` の `--remap-path-prefix` の置き換え先は、`/golem/plugins` のまま変えない。
そのため、移した後に作る `.wasm` のバイト列は、移す前と同じになる。

`examples/emet-generative-art/` とテストの入力は移さない。
README から `examples/emet-generative-art/` を案内する。

参照しているすべてのファイル（CI、リリース、スクリプト、テスト、README、仕様書、マニュアル）のパスを `extensions/` に直す。

### README

`extensions/README.md`（日本語）と `extensions/README.en.md`（英語）に、同じ内容を書く。
`functions/README.md` の内容は、ここに移す。
README には、次の節を置く。

1. このディレクトリについて: 見本は Golem に組み込まれておらず、利用者が選んでプロジェクトに足すものであること。Emet の関数とプラグインの違い（関数は社内で使うもの、プラグインは配るもの）。
2. 見本の一覧: 見本ごとに、何ができるか、原稿での書き方の例、必要な設定（`@import`、`[[filters]]`、`[plugins]`、`[data]` など）、ライセンス。
3. 使い方: Emet の見本をプロジェクトに写して読み込む手順と、プラグインの `.wasm` を指定する手順。
4. 自分で作るときの案内: Emet のインラインとブロックの命令の書き方、Emet のフィルタの書き方、Rust と SDK でプラグインを作る手順（`build.sh` を含む）、それぞれの詳しい説明があるマニュアルの章。
5. 作り直し: 絵文字の短縮名の表と `.wasm` を作り直す手順。

### くの字点（`extensions/kunoji.emet` の `kunoji`）

```text
いよいよ[kunoji]
さまざま[kunoji voiced]
```

`kunoji` は、くの字点の二字を返すインラインの命令である。
引数が無ければ `〳〵`（U+3033 と U+3035）を返す。
位置引数 `voiced` を書けば、濁点の付いた `〴〵`（U+3034 と U+3035）を返す。
ほかの位置引数は、G02352 のエラーとし、何も返さない。

二字のあいだで改行しないことは、本体の分離禁止文字の決まりで守られる。
くの字点は縦組みのための記号なので、横組みで使う場合の字形はフォントに任せる。
`kunoji` は、0602 と 0603 の見本と同じく、ファイルの読み込みとドライバの作用を使わずに書く。

### 新しい diagnostic

- G02352（エラー）: `kunoji` の位置引数が `voiced` でない。

### ステータスの記録

採択したら、次の ADR のステータスに、この ADR を記録する。

- [root ADR 0106](0106-sample-plugins-in-rust.md): 見本のプラグインの置き場所（`plugins/`）を置き換える（`kind` は `replace`）。
- [root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md):「見本の置き場所」のサブディレクトリの決まりを置き換える（`kind` は `replace`）。

## 実装しないこと

- 見本の関数とプラグインの中身を変えること。移すだけにする。
- `examples/emet-generative-art/` とテストの入力を移すこと。
- 縦組みと横組みで、くの字点の字形を切り替えること。

## 不変条件

- I1: `[kunoji]` の出力は、地の文 `〳〵` を書いたときの出力と等しい。
- I2: `[kunoji voiced]` の出力は、地の文 `〴〵` を書いたときの出力と等しい。
- I3: `[kunoji]` と `[kunoji voiced]` の二字のあいだには、改行の機会が無い。
- I4: `voiced` でない位置引数を持つ `kunoji` は、G02352 を一つ出し、何も出力しない。
- I5: `extensions/build.sh --check` は、移す前の `plugins/wasm/` と同じバイト列の `.wasm` を作る。
- I6: 移した後、リポジトリの中に `functions/` と `plugins/` を指すパスは残らない（テストの入力の `modules/golem-plugin/test/plugins/` を除く）。
- I7: `extensions/README.md` と `extensions/README.en.md` は、同じ数と順の見出しを持ち、見本の一覧には `extensions/` の直下のすべての `.emet` と `.wasm` が載る。
- I8: 移す前と後で、見本とテストの入力の PDF、HTML、EPUB の出力は等しい。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `いよいよ[kunoji]` | `いよいよ〳〵` と同じ出力 | I1 |
| `さまざま[kunoji voiced]` | `さまざま〴〵` と同じ出力 | I2 |
| 行末で二字目が次の行にあふれる位置の `[kunoji]` | 二字を同じ行に置く | I3 |
| `[kunoji foo]` | 何も出さず、G02352 が一つ | I4 |
| 移した後の `extensions/build.sh --check` | 差が無い | I5 |
| `plugins/` と `functions/` を grep | テストの入力のほかに当たらない | I6 |
| 二つの README の見出し | 同じ数と順 | I7 |
| 既存の見本、golden、見た目の参照 | 移す前と同じ出力 | I8 |

## 受けいれ条件

なし。
I1 から I8 は、自動のテストで確かめる。

## テスト設計

- I1 から I4: `extensions/kunoji.emet` を読み込む golem-driver のテストで、境界の表の入力を確かめる。I3 は、行長を変えて二字目があふれる位置に置く。
- I5: CI の `plugins/build.sh --check` の段を `extensions/build.sh --check` に変え、移す前のハッシュと比べる。
- I6: 移した後に `git grep` で古いパスを探すテストを、`scripts/ci/test.sh` に足す。
- I7: 二つの README の見出しと、見本の一覧のファイル名を比べるテストを、`scripts/ci/test.sh` に足す。
- I8: 既存の golden、見た目の参照、決定性のハッシュが変わらないことを、既存のテストで確かめる。

## トレードオフ

見本が一か所に集まり、利用者は `extensions/` だけを見ればよくなる。
その代わりに、`plugins/` と `functions/` のパスを参照していた手順や外部の記事は、新しいパスに読み替える必要がある。

Rust のクレートだけディレクトリを持つので、`extensions/` の直下にはディレクトリも並ぶ。
その代わりに、Emet と `.wasm` は直下に並び、利用者が使うファイルを見つけやすい。

## 参考文献

- [root ADR 0106](0106-sample-plugins-in-rust.md)
- [root ADR 0133](0133-third-party-licenses-of-sample-plugins.md)
- [root ADR 0138](0138-host-independent-crate-metadata-for-plugins.md)
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)
- [root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md)
- [JLReq: Requirements for Japanese Text Layout](https://www.w3.org/TR/jlreq/)
