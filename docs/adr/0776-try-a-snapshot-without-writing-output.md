# ADR 0776: `--snapshot-stdin` の試し組みに、成果物を書かない `--no-output` を足す

Status: accepted-pending

## 文脈

`golem build --snapshot-stdin` は、エディタがまだ保存していない原稿と設定を標準入力から読み、PDF を dev で組んで diagnostics を返す試し組みである（[root ADR 0674](0674-frame-overflow-severity.md)、[root ADR 0675](0675-custom-kinsoku.md)）。
試し組みは、組んだ PDF をプロジェクトの `build/pdf/` に書く。
そのため、保存前の内容の PDF が、前のビルドの成果物を置き換える。
Aleph のスタイルパネルは diagnostics だけを使い、この PDF を開かない（[style-panel-model.ts:103-136](https://github.com/tett23/aleph/blob/079ea463b8b56536304012a09c9dc879ff11d2be/app/style-panel-model.ts#L103-L136)）。

さらに、試し組みは、フォントの使用を確かめてから書くビルド（[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)、[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)）の指定を黙って無視する。
この ADR は、成果物を書かない試し組みと、試し組みでのフォントの検査の扱いを決める。

## 調査した事項

コードは `c2393f890` を読み、[8b67d9a7a](https://github.com/tett23/golem/commit/8b67d9a7a99b7aa81cbea145d421d487b136ce85) をビルドした golem を動かした。

### 今の試し組みが書くものと消すもの

- `--profile prod` で作った後に試し組みをすると、`build/pdf/` の PDF の SHA-256 が変わった。
- 試し組みは、プロジェクトのフォルダの直下と `build/pdf/` にあった `.DS_Store` を消した（[Driver.hs:507-508](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L507-L508)）。
- `build/pdf` がシンボリックリンクだと G08013、`build` が通常のファイルだと G08104 を出し、終了コード 1 で終わった。

### 黙って無視する指定

次の指定を試し組みに足すと、どれも終了コード 0 で終わり、`build/pdf/` に PDF を書いた。

| 足した指定 | 結果 |
| --- | --- |
| `--font-approval --staging-dir DIR`、または `--staging-dir DIR` だけ | 計画を出さず、許可を待たず、`DIR` は空のまま |
| 必ず失敗する ktav と、`--check-font-licenses` か `manifest.toml` の `check = "ktav"` | ktav を呼ばない |

原因は、`--snapshot-stdin` の分岐が、フォントの検査の指定を見ないことである（[Main.hs:524](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Main.hs#L524)）。
`--font-approval` は、試し組みが終わりまで読む標準入力（[Main.hs:1033](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Main.hs#L1033)）から許可を読む（[Main.hs:576](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Main.hs#L576)）ので、今の形のまま二つを同時に働かせることはできない。

### `golem check` との違い

`golem check` は、出力を作らずに、構文、評価、文書構造までを検査する（[specifications.md:14886](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/docs/specifications.md?plain=1#L14886)）。
フレームから一字あふれる同じ原稿で、試し組みは G07139 を一件出し、`golem check` は `[]` を出した（終了コードはどちらも 0）。

### 書かずに組む経路

ドライバには、PDF をファイルに書かずに組む経路がある（[Driver.hs:2205](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L2205)）。
`golem preflight` がこの経路を使い（[Driver.hs:1360](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L1360)）、動かしても `build/` はできなかった。
この経路は、`pdf` の出力先を検査せず（[Driver.hs:1590](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L1590)）、G08136 も出さない（[Driver.hs:939](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-driver/src/Golem/Driver.hs#L939)）。
ほかの diagnostics がファイルに書く経路と一致することは、コードから読んだだけで、動かして確かめてはいない。

## 案の比較

| 案 | 判断 |
| --- | --- |
| (a) `--snapshot-stdin` に `--no-output` を足す | 採る |
| (b) `--snapshot-stdin` を、いつも書かないように変える | [root ADR 0674](0674-frame-overflow-severity.md) が dev の試し組みでプレビューを作ると決めているので採らない |
| (c) `--no-output` を、すべての `golem build` で使えるようにする | HTML などに書かない経路が無いので採らない |
| (d) 試し組みをフォントの検査に通す | 標準入力の取り決めを変え、編集のたびに ktav を動かすことになるので採らない |

## 実装すること

- `golem build --snapshot-stdin` に `--no-output` を足す。`--snapshot-stdin` だけのときと同じ入力を同じように組み、diagnostics だけを返す。プロジェクトのフォルダの中には、何も書かず、何も消さない。
- 終了コードは、エラーの diagnostic があれば 1、無ければ 0 とする。diagnostics は、`--no-output` の無い試し組みと同じものを、同じ順で、`revision` の事実を付けて出す。ただし、書く先の状態だけで決まる G08013、G08104、G08136 と、書き込みの失敗は出さない。
- `--snapshot-stdin` の無い `--no-output` を、使い方の誤りとして拒む。理由の文では、保存した原稿を検査する `golem check` を挙げる。
- `--no-output` と `--source-map` の組を拒む。対応表は成果物なので、指定が無駄になるためである。`--timings` はプロジェクトの外に書くので、一緒に使える。
- `--snapshot-stdin` と、`--font-approval`、`--staging-dir`、`--check-font-licenses` のどれかの組を、`--no-output` の有無によらず拒む。
- 上の三つの拒否は、標準入力を読む前に、標準エラー出力に理由を一行書き、終了コード 2 で終わる。
- ディスクか標準入力の `manifest.toml` に `check = "ktav"` があれば、`--no-output` の無い試し組みは、組まずに G08126 を `manifest.toml` の先頭に出し、終了コード 1 で終わる。文では `--no-output` を付けるよう勧める。コマンドの使い方ではなく本の設定によるので、diagnostic とする。
- `check = "ktav"` があっても、`--no-output` の試し組みは ktav を呼ばずに組む。[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md) の I1 が求めるのは出力計画に載るフェイスの判定で、書かない試し組みには出力計画が無い。
- `docs/specifications.md` の試し組みの段落（[specifications.md:10377-10381](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/docs/specifications.md?plain=1#L10377-L10381)）とコマンドの表、`docs/diagnostics/08.md` の G08126 に、上の扱いを書く。

## 実装しないこと

- フォントの検査を求めない試し組みが、`--no-output` の無いときに書くものを変えること。

## CLI の呼び出しとヘルプ

エディタは `golem build --target pdf --profile dev --format json --snapshot-stdin --no-output` を起動し、下書きの JSON を標準入力に書く。

`golem build --help` には、使い方の行に `[--no-output]` を、オプションの一覧に次の行を足す。

```text
  --no-output              成果物を書かずに diagnostics だけを出す（--snapshot-stdin と使う）
```

## 不変条件

- I1: `--no-output` のビルドの前後で、成功、失敗、拒否のどれでも、プロジェクトのフォルダの全ファイルの一覧とバイト列は同じである。
- I2: フォントの検査を求めず、`build/pdf/` に書ける本では、同じ入力の試し組みの diagnostics と終了コードは、`--no-output` の有無で変わらない。
- I3: この ADR が使い方の誤りとして拒むオプションの組は、標準入力を読まず、何も書かずに終了コード 2 で終わる。
- I4: `check = "ktav"` の本で、`--no-output` の無い試し組みは、何も書かずに G08126 と終了コード 1 で終わる。
- I5: フォントの検査を求めず、`--no-output` も付けない試し組みの成果物と diagnostics は、この変更の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `build/` が無く、diagnostic も無い本 | `build/` は無いまま、`[]` と終了コード 0 | I1, I2 |
| `prod` で作った `build/pdf/` と `.DS_Store` がある | どちらも残る | I1 |
| フレームにちょうど収まる、一字あふれる | G07139 は無い、一件ある | I2, I5 |
| 標準入力の `style.toml` が TOML として読めない、標準入力が JSON でない | G03006、理由の一行。どちらも終了コード 1 | I1, I2 |
| `build/pdf` がシンボリックリンク | `--no-output` では G08013 を出さない | I1 |
| `--no-output` だけ | 終了コード 2 | I1, I3 |
| `--snapshot-stdin --font-approval --staging-dir DIR` | 計画を出さず、`DIR` は空、終了コード 2 | I3 |
| `check = "ktav"` がディスクだけ、標準入力だけにある | どちらも G08126 と終了コード 1 | I4 |
| `check = "ktav"` と `--no-output` | ktav を呼ばずに組む | I1 |

## 受けいれ条件

- A1: `check = "ktav"` の本で、必ず失敗する ktav を渡しても、`--snapshot-stdin --no-output` は組版の diagnostics を返し、ktav を呼ばない。
- A2: [aleph ADR 0333](https://github.com/tett23/aleph/blob/main/docs/adr/0333-run-the-style-panel-trial-without-writing-output.md)（提案中）を実装した Aleph のスタイルパネルで、試し組みの diagnostics が出て、`build/` が変わらない。

## テスト設計

- I1 から I5 は `modules/golem-cli/test/FrameSnapshotSpec.hs` に置き、表の行ごとに、全ファイルの SHA-256、標準エラー出力、終了コードを比べる（`root_adr0776_i1_…` など）。I3 は、標準入力を開いたままにして、読まずに終わることも確かめる。
- A1 は、呼ばれたことを記録する偽の ktav を使い、`root_adr0776_a1_…` として自動で確かめる。A2 は macOS の Aleph で手で確かめる。

## トレードオフ

- `--font-approval` などを付けた試し組みは、今は動くが、終了コード 2 で止まるようになる。検査したと誤解させたまま PDF を書くより、止めるほうを選ぶ。
- `check = "ktav"` の本では、`--no-output` を知らない Aleph のスタイルパネルは、試し組みの diagnostics を出せなくなる。
- 許可の済んでいないフォントでも、`--no-output` の試し組みは組める。そのフォントを含むファイルはできず、成果物を書くビルドの検査は変わらない。

## 参考文献

なし
