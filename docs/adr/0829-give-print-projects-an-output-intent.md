# ADR 0829: 印刷用の雛形に出力インテントを入れ、作った直後に入稿の検査まで通す

Status: accepted-pending

## 文脈

メンテナーは、印刷用のプロジェクトを `golem new` で作ったら、何も編集せずに、本番プロファイル（`--profile prod`）のビルドがトンボ付きで一度でエラーなく終わることを求めた。
そのために、ICC プロファイルと塗り足しを `golem new` が設定することも求めた。

塗り足しは、すでに雛形にある。
[golem-pdf ADR 0010](../golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md) が、日本語の雛形に `bleed = "3mm"`、英語の雛形に `bleed = "0.125in"` を書くと決めた。

足りないのは、出力インテントである。
出力インテントとは、想定する印刷の色の条件を表す ICC プロファイルを PDF に埋め込んだものである。
Golem は、`style.toml` の `[color]` の `intent` が指すファイルをこれに使う。
雛形には `intent` がないので、作った直後のプロジェクトは `golem preflight`（入稿の前の検査）で G09014 のエラーになる。

雛形に `intent` を書かないことは、[golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) の決定である。
その理由は、「出力インテントの ICC プロファイルは Golem が持たず、印刷所ごとに違うので、雛形に書けない」ことだった。
理由の前半は、再配布できるプロファイルが見つかったので成り立たなくなった。
後半は今も成り立つが、既定を書いて変え方を示せば、利用者は印刷所の指定に合わせて差し替えられる。

## 調査した事項

### 今の雛形のビルドとプリフライト

2026-12-29 に、`golem 0.1.0-rc4` と表示する手元のバイナリで、日本語と英語の雛形をフォント付きで作り、編集せずに組んだ。
このバイナリは main の最新のコミットから作ったものではない。

| 実行したコマンド | 日本語 | 英語 |
| --- | --- | --- |
| `golem build --profile prod --marks japanese` | 終了コード 0 | 終了コード 0 |
| `golem build --profile prod --marks western` | 終了コード 0 | 終了コード 0 |
| `golem build --profile prod --marks none` | 終了コード 0 | 終了コード 0 |
| `golem preflight` | 終了コード 1、G09014 が 1 件 | 終了コード 1、G09014 が 1 件 |

つまり、このバイナリでは、トンボ付きの本番のビルドは今の雛形でも通り、止まるのはプリフライトだけである。

### 出力インテントを足した雛形

同じ二つのプロジェクトの写しに `samples/icc/` のファイルを置き、`style.toml` の末尾に `[color]` と `intent = "icc/JapanColor2011Coated.icc"` を足した。
日本語と英語のそれぞれで、`--marks` の三つの値ごとに `golem build --profile prod` と `golem preflight` を `--format json` で動かした。
12 回とも終了コードは 0 で、diagnostics の一覧は空（`[]`）だった。
プリフライトの要約は、どれも「エラー 0、警告 0」だった。

出力インテントを足すと、PDF は大きくなる。
日本語の雛形の PDF は、124,638 バイトから 1,758,396 バイトになった（どちらも `--marks japanese`）。

### ICC プロファイルの許諾

`samples/icc/JapanColor2011Coated.icc` は 1,979,304 バイトで、SHA-256 は `73202ea802e57a63a0be05ed993fde8e4d51cc436120e6c47815ce785ff42916` である。
添えてある [`samples/icc/LICENSE-JapanColor2011Coated.txt`](https://github.com/tett23/golem/blob/4a65cadcac7b0a4ea8a3b498d38f86030d78683a/samples/icc/LICENSE-JapanColor2011Coated.txt) は、ICC の登録簿のページを出典として、許諾を次のようにまとめている。

- 制限なしに使用、埋め込み、交換、共有ができる。
- X-Rite の書面による許可なしに、改変も、単体での販売も、商用の製品の一部としての販売もできない。

この ADR の起案では登録簿のページを開かず、この文書だけを根拠にした。

### 本体への埋め込み

C のソースにアセンブラの `.incbin` 指令を書き、Haskell の `foreign import ccall "&..."` で先頭と末尾のアドレスを受け取る小さなプログラムを試した。
macOS で、Golem と同じ GHC 9.10.3 と cabal 3.18.2.0 のパッケージとしてビルドでき、取り出したバイト列の SHA-256 は上の値と一致した。
`.incbin` のパスは、cabal の `include-dirs` に書いたディレクトリから解決された。
Linux と Windows でのビルドは未確認である。

この試しで、ICC プロファイルだけを変えてもう一度ビルドすると、実行ファイルには古いバイト列が残った。
プロファイルを `extra-source-files` に書いていても、cabal は C のソースを組み直さなかった。

### 出力インテントがあるときの、フォントにない字の扱い

`intent` のある PDF では、フォントにない字の G08100 が dev のビルドでもエラーになる（[golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）。
日本語の雛形の章にハングルを二字足し、`golem build --target pdf --profile dev` で組んで確かめた。
`intent` のない雛形は警告を出して PDF を書き、`intent` を足した雛形はエラーで止まって PDF を書かなかった。
prod では、どちらもエラーで止まった。

### Aleph の新規作成

Aleph（Golem の原稿を書く GUI のアプリケーション）には、プロジェクトを作る操作が二つある。
どちらも `golem new <名前> --no-fonts` を呼ぶ。

- ツリーからの新規作成（[`app/ui/tree.ts`](https://github.com/tett23/aleph/blob/42478ee3a75bea702bb1c84b1f47d365b284aa42/app/ui/tree.ts) の `newProjectIn`）は、作る先のフォルダで直接呼ぶ。
- ワークスペースのルートの初期化（[`src-tauri/src/project_init.rs`](https://github.com/tett23/aleph/blob/42478ee3a75bea702bb1c84b1f47d365b284aa42/src-tauri/src/project_init.rs)）は、一時フォルダで呼び、できた通常のファイルをすべてバイト列のまま写す。

Aleph が同梱する golem は、`tools.versions` で v0.1.0-rc4 に固定されている。

## 実装すること

### 印刷用の雛形

`--screen` を付けない雛形を、印刷用の雛形とする。
今も `--screen` の有無が、塗り足しとプリフライトの設定を印刷用と画面用に分けているからである（[root ADR 0327](0327-screen-preflight-and-template.md)）。
引数と対話の問いは足さない。

`golem new` は、印刷用の雛形に次の二つのファイルを加える。
言語が日本語でも英語でも同じものを書く。

- `icc/JapanColor2011Coated.icc`
- `icc/LICENSE-JapanColor2011Coated.txt`

`style.toml` の末尾には、出力インテントの設定と、その変え方の注釈を書く。
日本語の雛形では次のとおりとする。

```toml
# 印刷の色の条件（出力インテント）です。コート紙のオフセット印刷向けの Japan Color 2011 Coated です。
# 上質紙や新聞用紙に刷るときや、印刷所の指定があるときは、その ICC プロファイルを icc/ に置き、次の行を書き換えます。
[color]
intent = "icc/JapanColor2011Coated.icc"
```

英語の雛形では次のとおりとする。

```toml
# The printing condition (output intent): Japan Color 2011 Coated, for offset printing on coated paper in Japan.
# For uncoated paper or newsprint, or when your printer names another condition, put its ICC profile in icc/ and change the line below.
[color]
intent = "icc/JapanColor2011Coated.icc"
```

塗り足しの値と `preflight.toml` は変えない。
`--screen` の雛形は、書くファイルも中身も変えない。

### プロジェクトへの写し

ICC プロファイルは、プロジェクトの中に写す。
Golem が持つプロファイルを名前で指す方式は採らない。
写しがあれば、プロジェクトのファイルだけで出力インテントが決まり、Golem の版を上げても変わらない。
差し替えも、印刷所のファイルを隣に置いてパスを書き換えるだけで済み、`intent` に名前という二つめの書き方を足さずに済む。

### Golem の本体への埋め込み

ICC プロファイルと許諾の文書は、Golem の実行ファイルに埋め込む。
`golem new` は、`--no-fonts` を付けたときも、ネットワークにつながらないときも、二つのファイルを書く。
フォントと同じくネットワークから取得する方式は採らない。
`--no-fonts` で呼ぶ Aleph では取得が起きず、`intent` の指すファイルが欠けるからである。

埋め込みは、golem-driver の `cbits` に置く C のソースの `.incbin` で行う。
ICC プロファイルのパスは、cabal の `include-dirs` に書く `data` から解決する。
このソースは、[`Golem.Driver.New`](https://github.com/tett23/golem/blob/4a65cadcac7b0a4ea8a3b498d38f86030d78683a/modules/golem-driver/src-plugins/Golem/Driver/New.hs) と同じくプラグインのフラグを付けたときだけ組み、wasm の成果物には入れない。
許諾の文書はテキストなので、今の埋め込みの仕組みである `scripts/gen-embedded.sh`（[root ADR 0203](0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)）で Haskell のモジュールにする。
ICC プロファイルにこの仕組みを使わないのは、テキストのファイルだけを扱い、バイナリを扱えないからである。
Template Haskell は、root [ADR 0203](0203-generated-modules-instead-of-template-haskell-in-golem-driver.md) が置き換えたものなので使わない。

ICC プロファイルの正本は、`modules/golem-driver/data/icc/` に置く。
見本の本が使う `samples/icc/` の二つのファイルは残し、正本とバイトが同じことをテストで確かめる。
正本は、cabal の `extra-source-files` に書く。
C のソースの注釈には、正本の SHA-256 を書く。
プロファイルを変えるときは、この注釈も変えて C のソースを組み直させる。
注釈を変え忘れて古いバイト列が残ったときは、埋め込んだバイト列を正本と比べる I1 のテストが失敗する。

配布するアーカイブの `THIRD_PARTY_LICENSES/` には、許諾の文書を入れる（[root ADR 0007](0007-third-party-licenses.md)）。

### 既存のファイルとの衝突と失敗

二つのファイルは、雛形のほかのファイルと同じ規則で書く（[root ADR 0273](0273-golem-new-in-a-directory-without-a-project.md)）。
書くパスにすでにエントリがあれば G03132 とし、何も書かない。
途中の要素の `icc` は、`fonts` と同じ規則で調べる。
フォントの取得に失敗したときも、二つを含めて何も書かない。

### Aleph での結果

Aleph のコードは変えない。
二つの操作はどちらも `golem new` の作ったファイルをすべて使うので、同梱する golem をこの実装の入った版に上げれば、同じ雛形になる。

フォントは、今と同じく Aleph が共有ライブラリから写す。
共有ライブラリに雛形のフォントがなければ、PDF のビルドは G08002 で止まる。

### 作った直後のビルドの検査

CI に、雛形を編集せずに組む検査を足す。
検査は `scripts/ci/new-print-project.sh` に書き、`ci.yml` の `build` ジョブの、マニュアルのプリフライトのステップの次で動かす。
このジョブは、雛形と同じフォントを `scripts/manual/fetch-fonts.sh` で `manual/fonts` に取得している。
スクリプトは、日本語と英語の雛形を `golem new --no-fonts` で作り、取得済みのフォントとライセンスの文書を `fonts/` に写す。
`--marks` の三つの値ごとに、`golem build --profile prod` と `golem preflight` を `--format json` で動かし、終了コードが 0 で diagnostics の一覧が `[]` であることを求める。

リリースの前の [`scripts/release/smoke.sh`](https://github.com/tett23/golem/blob/4a65cadcac7b0a4ea8a3b498d38f86030d78683a/scripts/release/smoke.sh) にも、フォントを取得して作った日本語と英語のプロジェクトを `--profile prod --marks japanese` で組む検査とプリフライトを足す。

golem-driver の [`CliSpec`](https://github.com/tett23/golem/blob/4a65cadcac7b0a4ea8a3b498d38f86030d78683a/modules/golem-driver/test/CliSpec.hs) にある、雛形に出力インテントがないことを G09014 で確かめるテストは、雛形に正しい出力インテントがあることを確かめるテストに改める。
golem-cli の `CommandsSpec` のうち、雛形のファイルの一覧を固定するテストと、雛形の G09014 を求めるテストも改める。
雛形の `style.toml` の golden（`new-ja-style.toml` と `new-en-style.toml`）には、`[color]` を足す。

### 文書と ADR のステータス

次の文書を、実装と同じ変更で直す。

- `docs/specifications.md` の `golem new` の節
- 利用者のマニュアルの第 1 章と第 6 章（G09014 が出る様子を示す手順）
- 開発者のマニュアルの CLI の章（雛形が `intent` を持たないという記述）
- `docs/diagnostics/` の G09010 と G09014 の「主な原因」と、そこから作る `golem explain` の文面。どちらも雛形が設定を書かないとしており、G09010 の記述は今の雛形とも合っていない
- `docs/diagnostics/` の G03132。検査するパスに `icc/` の二つのファイルを、途中の要素に `icc` を足す

この ADR を採択するとき、次の ADR のステータスの行に、この ADR が置き換えた部分を足す。

- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)：雛形の `style.toml` に `intent` を書かないこと
- [root ADR 0273](0273-golem-new-in-a-directory-without-a-project.md)：雛形が書くパスの一覧と、I4 の新しく作るディレクトリの一覧。`icc` を加える
- [golem-pdf ADR 0010](../golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)：雛形のプリフライトに G09014 が残ること

## 型とデータ構造

ICC プロファイルは UTF-8 のテキストではないので、雛形のファイルの中身を `Text` から `ByteString` に変える。
テキストのファイルは、`templateFilesFor` が UTF-8 に変換して返す。

```haskell
templateFilesFor :: Bool -> Language -> Text -> [(FilePath, ByteString)]
createProject :: FilePath -> [(FilePath, ByteString)] -> Maybe (Fetcher, [FontSource]) -> IO (Either NewError Plan)
```

## 実装しないこと

- 上質紙、新聞用紙、英語圏の印刷条件の ICC プロファイルを同梱すること。用紙や印刷条件を選ぶ引数を足すこと。
- Japan Color 2001 Coated を同梱すること。見本の本の扱いで、再配布できないものとしているためである。
- トンボの既定を変えること。トンボは出力の設定であり、`--marks` で選ぶ（[golem-pdf ADR 0004](../golem-pdf/adr/0004-crop-marks-and-bleed.md)）。
- プリフライトの検査や重大度を緩めること。
- 端まで届く図版や背景が塗り足しまで伸びているかを調べる検査を足すこと。`bleed` は塗り足しの幅を決めるだけなので、図版を塗り足しまで伸ばす指定は、今と同じく書き手が行う。
- すでにあるプロジェクトを書き換えること。

## CLI の呼び出しとヘルプ

呼び出し方は変えない。
ヘルプは、`--screen` の説明だけを次のように改め、付けないときが印刷用であることを示す。

```
使い方: golem new DIR [--language ja|en] [--no-fonts] [--screen]

  プロジェクトを作る

オプション:
  --language ja|en         雛形の言語（既定は ja）
  --no-fonts               フォントを取得しない
  --screen                 画面で読む本の雛形を作る（既定は印刷用で、塗り足しと出力インテントを設定する）
  -h,--help                このヘルプを表示する
```

作った直後に組む例は次のとおりである。

```sh
golem new mybook
cd mybook
golem build --target pdf --profile prod --marks japanese
golem preflight --marks japanese
```

## 不変条件

- `I1`: どの言語でも、印刷用の雛形は、正本とバイトが同じ `icc/JapanColor2011Coated.icc` と `icc/LICENSE-JapanColor2011Coated.txt` を書く。
- `I2`: どの言語でも、印刷用の雛形の `style.toml` の `intent` は、同じ雛形が書く ICC プロファイルのパスと等しい。
- `I3`: どの言語でも、`--screen` の雛形のパスの一覧と中身は、`id` を同じにすれば、この変更の前と等しい。
- `I4`: 二つのファイルを書くかどうかと中身は、`--no-fonts` の有無で変わらず、二つのファイルのための取得は起きない。
- `I5`: `golem new` が G03131、G03132、G03133 か、フォントの取得の失敗で終わるとき、二つのファイルも書かれない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 日本語と英語、`--screen` なし | 二つのファイルと、それを指す `intent` を書く | I1, I2 |
| 日本語と英語、`--screen` あり | `icc/` も `[color]` も書かず、変更の前と同じ中身を書く | I3 |
| `--no-fonts` あり、ネットワークなし | 二つのファイルを書く | I1, I4 |
| 空の `icc/` がすでにある | その中に二つのファイルを書く | I1 |
| `icc` が通常のファイルか、ディレクトリを指さないリンクである | G03132 とし、何も書かない | I5 |
| `manifest.toml` がすでにある | G03131 とし、何も書かない | I5 |
| 引数がディレクトリでない | G03133 とし、何も書かない | I5 |
| `icc/JapanColor2011Coated.icc` がすでにある | G03132 とし、何も書かない | I5 |
| フォントの取得に失敗する | 何も書かない | I5 |

## 受けいれ条件

- `A1`: 日本語と英語の印刷用の雛形にフォントだけを置き、`golem build --profile prod` を `--marks` の `japanese`、`western`、`none` で動かすと、どれも終了コード 0 で PDF を書き、diagnostics の一覧が空である。
- `A2`: A1 と同じ六つの組み合わせで、`golem preflight` が終了コード 0 で終わり、diagnostics の一覧が空である。
- `A3`: `samples/icc/` の二つのファイルは、正本とバイトが同じである。
- `A4`: macOS と Linux のリリースのアーカイブの `THIRD_PARTY_LICENSES/` に、ICC プロファイルの許諾の文書がある。
- `A5`: wasm の成果物に、ICC プロファイルの先頭の 128 バイト（ヘッダー）が現れない。

## テスト設計

- I1 から I5 は、golem-driver のテストで確かめ、名前を `root ADR 0829 I1: …` の形にする。I3 は、変更の前の `--screen` の雛形を golden として固定し、固定の UUID で作った中身と比べる。I4 と I5 は、呼び出しを記録する偽の取得の関数を渡して確かめる。
- 既存の `NewPlanSpec` は、雛形のパスの種類の直積をすべて調べる。`icc` の組をこの直積に加えると入力が数十倍に増えるので、`icc` とその下の二つのファイルは、引数の種類とだけ組み合わせる別の列挙で調べる。
- A1 と A2 は、CI の検査と `smoke.sh` で確かめる。CI の検査は六つの組み合わせをすべて動かし、`smoke.sh` は配布するバイナリで日本式のトンボの組み合わせを動かす。
- A3 は、正本と `samples/icc/` を比べるテストで確かめる。
- A4 は、アーカイブを作るスクリプトのテストで確かめる。
- A5 は、CI の `wasm` ジョブで `golem.wasm` のバイト列を調べて確かめる。

## トレードオフ

作った直後のプロジェクトは、検査を緩めずにプリフライトまで通るようになる。
そのかわり、出力インテントが合っていない本でも G09014 は出なくなる。
既定はコート紙向けなので、上質紙や新聞用紙に刷る本では差し替えが要る。
英語の雛形でも、既定は日本の印刷条件であり、英語圏の印刷所の条件とは限らない。
差し替えの要否を Golem は判定できないので、`style.toml` の注釈とマニュアルで知らせる。

下書きの PDF は、今より止まりやすくなる。
今の雛形では、フォントにない字は dev で警告になり、PDF を書く。
出力インテントがあると同じ字が dev でもエラーになり、PDF を書かない。
PDF/X-4 がフォントにない字を許さないためなので、この検査は緩めない。
画面用の PDF（`--target pdf-screen`）は今と同じく dev で書けるので、下書きの確認はそちらで続けられる。

印刷用の PDF は、プロファイルの分だけ大きくなる。
今回の計測では、日本語の雛形で約 1.6MB 増えた。
Golem の実行ファイルも約 2MB 増える。

印刷用の PDF には、クリックできる本文のリンクが書かれなくなる。
出力インテントのある PDF は PDF/X-4 を宣言し、その本文にはリンクの注釈を置かないからである（[root ADR 0350](0350-omit-page-link-annotations-from-pdf-x-4.md)）。
画面用の PDF のリンクは残る。

## 参考文献

- [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md)
- [golem-pdf ADR 0004](../golem-pdf/adr/0004-crop-marks-and-bleed.md)
- [golem-pdf ADR 0010](../golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)
- [golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)
- [root ADR 0203](0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)
- [root ADR 0007](0007-third-party-licenses.md)
- [root ADR 0273](0273-golem-new-in-a-directory-without-a-project.md)
- [root ADR 0327](0327-screen-preflight-and-template.md)
- [root ADR 0350](0350-omit-page-link-annotations-from-pdf-x-4.md)
- [Japan Color 2011 Coated の許諾の文書](https://github.com/tett23/golem/blob/4a65cadcac7b0a4ea8a3b498d38f86030d78683a/samples/icc/LICENSE-JapanColor2011Coated.txt)
