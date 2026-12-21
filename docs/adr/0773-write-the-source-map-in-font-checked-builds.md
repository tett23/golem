# ADR 0773: フォントを確かめてから書くビルドでも `--source-map` に従って対応表を書く

Status: accepted-pending

## 文脈

`golem build` には、フォントを確かめてから成果物を書く経路が二つある。
この ADR では、二つの経路と、どちらも通らないビルドを次の名前で呼ぶ。

- 許可を経るビルド: `golem build --font-approval --staging-dir DIR`。フォントの計画を外部の呼び出し側に許可させてから、指定の作業先にだけ成果物を書く（[root ADR 0591](https://github.com/tett23/golem/blob/main/docs/adr/0591-build-with-externally-approved-font-inputs.md)）。
- ktav で確かめるビルド: `--font-approval` を付けず、`manifest.toml` の `[font-licenses]` に `check = "ktav"` を書くか `--check-font-licenses` を付けた `golem build`。出力する各フェイスを ktav に問い合わせてから `build/` に書く（[root ADR 0592](https://github.com/tett23/golem/blob/main/docs/adr/0592-use-ktav-font-permissions-in-standalone-builds.md)）。
- 確かめないビルド: 上の二つのどちらにも当たらない `golem build`。

`golem build --source-map` は、印刷用 PDF の隣に組版結果と原稿の対応表 `layout-map.json` を書く（[root ADR 0663](https://github.com/tett23/golem/blob/main/docs/adr/0663-layout-source-map.md)）。
`--source-map` は、許可を経るビルドとも ktav で確かめるビルドとも同時に指定でき、指定を拒む diagnostic も出ない。
しかし、この二つのビルドは `--source-map` を受け取っても使わず、`layout-map.json` を書かない。

この欠落は Aleph の表示に現れている。
Aleph は Golem を `--font-approval --staging-dir` で呼び、`--source-map` を付けて組む（[`font_output.rs:604-610`](https://github.com/tett23/aleph/blob/814ba6e/src-tauri/src/font_output.rs#L604-L610)、[`font_output.rs:575`](https://github.com/tett23/aleph/blob/814ba6e/src-tauri/src/font_output.rs#L575)）。
Aleph の「仕上がり」の表示は、ポインタの位置を版の画素に直すときに PDF の隣の `layout-map.json` を読む（[aleph ADR 0323](https://github.com/tett23/aleph/blob/main/docs/adr/0323-show-ink-coverage-under-the-pointer-in-the-page-preview.md)）。
そのため、Aleph の手の確認では、「仕上がり」の表示でインキ量の浮き札が「仕上がり表示の位置を版に合わせられません。通常の表示に切り替えてください」となった（[tett23/aleph#575](https://github.com/tett23/aleph/pull/575)）。
ktav で確かめるビルドは Aleph の経路ではないが、同じオプションの同じ渡し忘れなので、この ADR でまとめて直す。

## 調査した事項

`main` の `2479fd9d0` のコードと、`~/.local/bin/golem`（`golem --version` は `golem 0.1.0-rc4`）と `~/.local/bin/ktav` の動作を確かめた。
これらのバイナリを作ったコミットは確かめていない。

### `--source-map` の値の行き先

`golem build` を処理する分岐は、`--source-map` の値を `sourceMap` として受け取る（[`Main.hs:514`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L514)）。
確かめないビルドの分岐とスナップショットのビルドの分岐は、この値を `WriteTargets tgs sourceMap` で渡す（[`Main.hs:524`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L524)、[`Main.hs:529`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L529)）。
`WriteTargets` の真偽値は、`BuildOptions` の `optSourceMap` になる（[`BuildCommand.hs:22`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/shared/Golem/Cli/BuildCommand.hs#L22)）。
`defaultOptions` の `optSourceMap` は `False` である（[`Driver.hs:378-379`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L378-L379) の 11 番目の値。フィールドの順は [`Driver.hs:354-376`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L354-L376)）。

一方、許可を経るビルドの分岐は `runApprovedBuild dir tgs profile marks quiet verbose fmt galley publication timingsPath` を呼び、`sourceMap` を渡さない（[`Main.hs:530`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L530)）。
`runApprovedBuild` の型にも `--source-map` に当たる引数は無い（[`Main.hs:566-567`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L566-L567)）。
`runApprovedBuild` は `defaultOptions "."` から `BuildOptions` を作り、`optSourceMap` を設定しない（[`Main.hs:585-596`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L585-L596)）。

同じく、ktav で確かめるビルドの分岐は、`--check-font-licenses` か `[font-licenses]` の設定で選ばれる（[`Main.hs:526`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L526)）。
この分岐は `(defaultOptions ".") {optTargets = …, optProfile = profile, optMarks = marks, optNoNotices = quiet, optVerbose = verbose, optTimings = obs}` を `buildWithKtav` に渡し、`optSourceMap` を設定しない（[`Main.hs:528`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L528)）。

### ドライバの書き出し

二つのビルドは、どちらも `buildWithFontApprovalAndPublish` を通って PDF を確かめないビルドと同じ `buildCore` で組む。
許可を経るビルドは `buildWithFontApproval` からこれを呼ぶ（[`Driver.hs:549`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L549)）。
ktav で確かめるビルドは `buildWithKtav` からこれを呼ぶ（[`FontLicense.hs:98`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L98)）。
`buildWithFontApprovalAndPublish` は、`--galley` でないとき `buildCore` で組む（[`Driver.hs:587`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L587)）。
`buildCore` は印刷用 PDF を書くとき、`pages.json` に続けて `sourceMapArtifact` の結果を同じディレクトリに書き、書いたファイルの一覧に加える（[`Driver.hs:2223-2233`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L2223-L2233)）。
`sourceMapArtifact` は `optSourceMap` が偽のとき何も返さない（[`Driver.hs:2257-2260`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-driver/src/Golem/Driver.hs#L2257-L2260)）。

ktav で確かめるビルドは、一時の作業先に組んだ `build/` を、`preparePublication` でプロジェクトの `build/` に入れ替える（[`FontLicense.hs:199-218`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Golem/Cli/FontLicense.hs#L199-L218)）。
入れ替えはファイルを選ばずに作業先の `build/` ごと行うので、作業先に書いた `layout-map.json` もプロジェクトの `build/` に移る。
したがって、ドライバも公開の処理も、二つのビルドで対応表を書ける。
書かない原因は、CLI が二つの分岐で `optSourceMap` を渡さないことだけである。

### 再現

`golem new repro` で作ったプロジェクトを、`~/.local/bin/golem` で組んだ。
確かめないビルドは、`golem build --target pdf --source-map` が終了コード 0 で終わり、`build/pdf/` に `layout-map.json`、`pages.json`、PDF の三つを書いた。

許可を経るビルドは、`golem build --target pdf --source-map --font-approval --staging-dir <空の作業先>` を子プロセスで起動し、`font-plan` の `planId` に `approved: true` を返して組んだ。
このビルドは終了コード 0 で終わり、`build-complete` の `files` は `['build/pdf/urn-uuid-37d7834c-1ea3-4cb9-8d67-8dcb65fa574c.pdf', 'build/pdf/pages.json']` だった。
作業先にも `build/pdf/` の PDF と `pages.json` だけがあり、`layout-map.json` は無かった。

ktav で確かめるビルドは、`build/` を消してから `golem build --target pdf --source-map --check-font-licenses --ktav ~/.local/bin/ktav` で組んだ。
このビルドは終了コード 0 で終わり、`build/pdf/` には PDF と `pages.json` だけがあり、`layout-map.json` は無かった。
同じ結果は、`manifest.toml` に `[font-licenses]` と `check = "ktav"` を足し、`--check-font-licenses` を付けずに組んだときも得た。
どちらの指定でも ktav の分岐を通ることは、`--ktav /nonexistent/ktav` を渡すと `G08126` の「ktav を起動できません」で失敗することで確かめた。

許可を経るビルドと、`--check-font-licenses` で ktav で確かめるビルドの PDF と `pages.json` は、確かめないビルドのものと同じバイト列だった。
SHA-256 は、PDF が `5422563f7d6fb9b8f4033e28baa255de7e5f940805b740d000c094938ec6ea8c`、`pages.json` が `9ed44d8a775c67242b4dfa7eb2b4b188a851e594df8b48cd8489c154e5d30651` で、`--source-map` を付けずに許可を経たビルドでも同じ値だった。
二つのビルドの `layout-map.json` が確かめないビルドのものと同じバイト列になるかは、まだ書かれないため確かめていない。

### 仕様と既存の検査

仕様書の「組版結果と原稿の対応表」の節は、`--source-map` を付けると印刷用 PDF の隣に `layout-map.json` を書くと定め、二つのビルドを除いていない（[`specifications.md:9257`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/docs/specifications.md#L9257)）。
`--galley` と `--source-map` の組み合わせは、どの経路でも `galleyRefusal` が終了コード 2 で拒む（[`Main.hs:515`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L515)、[`Main.hs:970`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/app/Main.hs#L970)）。
許可を経るビルドの CLI の検査（[`CommandsSpec.hs:71-118`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/test/CommandsSpec.hs#L71-L118)）と、偽の ktav を使う ktav で確かめるビルドの検査（[`CommandsSpec.hs:194-212`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/test/CommandsSpec.hs#L194-L212)）は、どちらも `--source-map` を付けた場合を試していない。
`--source-map` の検査は `LayoutMapSpec.hs` にあり、確かめないビルドだけを試している（[`LayoutMapSpec.hs:36-70`](https://github.com/tett23/golem/blob/2479fd9d0bea5f9fd5aae1061eabc6d80c346a11/modules/golem-cli/test/LayoutMapSpec.hs#L36-L70)）。

## 実装すること

`runApprovedBuild` は `--source-map` の値を受け取り、作る `BuildOptions` の `optSourceMap` に設定する。
`Main.hs:530` の呼び出しは、`sourceMap` を `runApprovedBuild` に渡す。
`Main.hs:528` で `buildWithKtav` に渡す `BuildOptions` にも、`optSourceMap = sourceMap` を足す。
ドライバ（`buildWithFontApproval`、`buildWithFontApprovalAndPublish`、`buildCore`）と `buildWithKtav` は変えない。

この変更で、許可を経るビルドは、作業先の `build/` の下の印刷用 PDF の隣に `layout-map.json` を書く。
書いた `layout-map.json` は、`build-complete` の `files` に作業先からの相対パスで載る。
計画を許可しなかったビルド（[root ADR 0591](https://github.com/tett23/golem/blob/main/docs/adr/0591-build-with-externally-approved-font-inputs.md) I2）や、許可の後に入力が変わったビルド（同 I4）は、PDF と同じく `layout-map.json` も作業先に残さない。

同じく、ktav で確かめるビルドは、プロジェクトの `build/` の下の印刷用 PDF の隣に `layout-map.json` を書く。
ktav が出力を許さなかったビルドは、PDF と同じく `layout-map.json` も新しく書かない。

仕様書は、同じ変更で次の二か所を直す。

- 「組版結果と原稿の対応表」の節に、`--font-approval --staging-dir` のビルドでは作業先の印刷用 PDF の隣に、ktav で確かめるビルドでは `build/` の印刷用 PDF の隣に、`layout-map.json` を書くことを足す。
- 「外部からフォントの使用を確認するビルド」の節に、`--source-map` を付けると `build-complete` の `files` に `layout-map.json` が載ることを足す。

## 実装しないこと

`--galley` と `--source-map` を一緒に拒む規則は変えない。
`layout-map.json` の形と中身（[root ADR 0663](https://github.com/tett23/golem/blob/main/docs/adr/0663-layout-source-map.md)）も変えない。
Aleph の側の変更と、Aleph の「仕上がり」の表示の確かめ直しは、Aleph で行う。

## 不変条件

- `I1`: 許可を経るビルドで `--source-map` を付けて計画を許可し、ビルドが成功したとき、作業先に書いた印刷用 PDF それぞれの隣に `layout-map.json` があり、画面用 PDF の隣には無い。
- `I2`: I1 の `layout-map.json` は、どれも `build-complete` の `files` に作業先からの相対パスで載る。
- `I3`: 同じプロジェクトと同じ `--target`、`--profile`、`--marks` で、許可を経るビルドが作業先に書く `layout-map.json`、PDF、`pages.json` は、確かめないビルドが `--source-map` を付けて `build/` に書くものとそれぞれ同じバイト列である。
- `I4`: 許可を経るビルドで、作業先の PDF と `pages.json` のバイト列は `--source-map` の有無で変わらず、`--source-map` を付けないときは `layout-map.json` を書かない。
- `I5`: 許可を経るビルドで計画を許可しなかったときは、`--source-map` を付けても、作業先に `layout-map.json` を残さない。
- `I6`: ktav で確かめるビルドで `--source-map` を付け、ktav がすべてのフェイスを許して成功したとき、`build/` の印刷用 PDF それぞれの隣に、確かめないビルドが同じ引数で書くものと同じバイト列の `layout-map.json` がある。
- `I7`: ktav で確かめるビルドで、ktav がフェイスを一つでも許さなかったときは、`--source-map` を付けても、`build/` に `layout-map.json` を新しく書かない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `--target pdf --source-map` を許可 | 作業先の `build/pdf/` に `layout-map.json` があり、`files` に載る | I1, I2 |
| `--target pdf` を許可（`--source-map` なし） | 作業先に `layout-map.json` は無い。PDF と `pages.json` は `--source-map` ありと同じバイト列 | I4 |
| `--target pdf --target html --source-map` を許可 | `layout-map.json` は PDF の隣の一つだけで、HTML の出力先には無い | I1, I2 |
| `--target pdf-screen --source-map` を許可 | 作業先に `layout-map.json` は無い | I1 |
| `--target pdf --source-map` を許可したビルドと、確かめないビルド | `layout-map.json`、PDF、`pages.json` がそれぞれ同じバイト列 | I3 |
| `--target pdf --source-map` を拒否 | 作業先に `layout-map.json` は無く、成功で終わらない | I5 |
| `--target pdf --source-map` で、別の `planId` を返す | 作業先に `layout-map.json` は無く、成功で終わらない | I5 |
| `check = "ktav"` で `--target pdf --source-map`、ktav が許す | `build/pdf/layout-map.json` があり、確かめないビルドのものと同じバイト列 | I6 |
| `--check-font-licenses --target pdf --target html --source-map`、ktav が許す | `layout-map.json` は `build/pdf/` の一つだけ | I6 |
| `build/` の無いプロジェクトで、`check = "ktav"` と `--target pdf --source-map`、ktav が許さない | `build/` に `layout-map.json` は無く、成功で終わらない | I7 |
| `--galley --source-map` に `--font-approval --staging-dir DIR` か `--check-font-licenses` を足す | 今と同じく終了コード 2 で拒む | なし（既存の規則） |

## 受けいれ条件

- `A1`: golem-cli のテストに I1 から I7 のテストを足し、既存のテストとともに通る。
- `A2`: `golem new` で作ったプロジェクトを、`golem build --target pdf --source-map --font-approval --staging-dir DIR` で組んで許可すると、作業先の `build/pdf/layout-map.json` ができ、`build-complete` の `files` に `build/pdf/layout-map.json` が載る。
- `A3`: 同じプロジェクトを `golem build --target pdf --source-map --check-font-licenses` で組むと、ktav が許したとき `build/pdf/layout-map.json` ができる。

## テスト設計

許可を経るビルドのテストは `modules/golem-cli/test/LayoutMapSpec.hs` に置き、子プロセスに計画への応答を送る手順は `CommandsSpec.hs:71-118` の許可のテスト（`approvalCase`）と同じにする。
ktav で確かめるビルドのテストは、偽の ktav を用意する `CommandsSpec.hs:194-212` の `checkedFixture` を使う。
テストの名前は次のとおりとする。

- `root_adr0773_i1_i2_approved_build_writes_the_map_next_to_the_print_pdf`: `--target pdf --target html --source-map` を許可し、作業先の `layout-map.json` の場所と `files` を確かめる。`--target pdf-screen --source-map` も許可し、`layout-map.json` が無いことを確かめる。
- `root_adr0773_i3_approved_map_equals_the_unchecked_map`: 同じプロジェクトを、許可を経るビルドと確かめないビルドで組み、三つのファイルのバイト列を比べる。
- `root_adr0773_i4_source_map_does_not_change_the_pdf_in_approved_builds`: `--source-map` の有無で許可を経るビルドを二度組み、PDF と `pages.json` のバイト列と、`layout-map.json` の有無を比べる。
- `root_adr0773_i5_rejected_plan_leaves_no_map`: 拒否と、別の `planId` の応答で、作業先に `layout-map.json` が無く、終了コードが 0 でないことを確かめる。
- `root_adr0773_i6_ktav_checked_build_writes_the_map`: 偽の ktav が許す設定で、`check = "ktav"` と `--check-font-licenses` のそれぞれで組み、`build/pdf/layout-map.json` があることと、確かめないビルドのものとのバイト列の一致を確かめる。
- `root_adr0773_i7_ktav_refusal_writes_no_map`: `build/` の無いプロジェクトを、偽の ktav が許さない設定で組み、`build/` に `layout-map.json` が無く、終了コードが 0 でないことを確かめる。

A1 は、`cabal test golem-cli-test` が通ることで確かめる。
A2 と A3 は手で確かめる。
A2 は、`golem new` のプロジェクトで、計画の `planId` に `approved: true` を返す小さなスクリプトから golem を起動し、作業先の一覧と `build-complete` の行を記録する。
A3 は、同じプロジェクトで `build/` を消してから組み、`build/pdf/` の一覧を記録する。

## トレードオフ

`runApprovedBuild` に真偽値の引数を一つ足し、`buildWithKtav` に渡すレコードに一つ足す方法は、変更が `Main.hs` の二か所に収まる。
その代わり、`Main.hs` には `BuildOptions` を別々に組み立てる箇所が残り、新しいオプションを足すたびに同じ渡し忘れが起こりうる。
三つの経路の `BuildOptions` を `BuildMode` から作る一つの関数に寄せれば渡し忘れは減るが、`--galley` と出力先の扱いも組み直すことになり、この不具合の直しより範囲が広い。
そのため、この ADR は値を渡すだけにとどめる。

二つのビルドで `--source-map` を付けると、組版の後に対応表を作る時間がかかる。
この時間は、確かめないビルドで `--source-map` を付けたときと同じである。

## 参考文献

- [root ADR 0591: 外部で検査したフォント入力を Golem の出力に固定する](https://github.com/tett23/golem/blob/main/docs/adr/0591-build-with-externally-approved-font-inputs.md)
- [root ADR 0592: 単体の Golem ビルドで ktav のフォント許可を使う](https://github.com/tett23/golem/blob/main/docs/adr/0592-use-ktav-font-permissions-in-standalone-builds.md)
- [root ADR 0663: 組版結果から原稿の文字位置とページと段の対応表を出す](https://github.com/tett23/golem/blob/main/docs/adr/0663-layout-source-map.md)
- [aleph ADR 0323: ページのプレビューで、ポインタの下のインキ量と版を出す](https://github.com/tett23/aleph/blob/main/docs/adr/0323-show-ink-coverage-under-the-pointer-in-the-page-preview.md)
- [tett23/aleph#575: Record the partial manual check of ADR 0323 A2](https://github.com/tett23/aleph/pull/575)
