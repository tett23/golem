# ADR 0716: 『蟹工船』と『テンペスト』を samples に移し、見本の本の PDF を zip にしてリリースに添える

Status: superseded [{"by":["docs/adr/0781-restore-the-release-workflow.md"],"part":"不変条件の I4 のうち、一覧の食い違いの判定"},{"by":["docs/adr/0781-restore-the-release-workflow.md"],"part":"見本の本の一覧（`samples/books-excluded.tsv` を足し、`monet-catalog` を zip から外す）"}]

## 文脈

Golem のリポジトリには、組版のプロジェクトを置く場所が二つある。
`examples/` には、golem-driver のテストと CI が読むプロジェクトを置く（[root ADR 0578](0578-publish-driver-workspaces-under-examples.md)）。
`samples/` には、論文、図録、数式の教科書、履歴書など、組版の結果を人が見るためのプロジェクトを置く。
しかし、今の `samples/` の中身は、リポジトリを clone した人にしか届かない。
リリースを取った人は、Golem で組んだ本の見本を手にできない。

『蟹工船』と『テンペスト』は、`examples/driver/` にあるが、性格は `samples/` の本に近い。
二冊はパブリックドメインの作品を一冊まるごと組んだもので、『蟹工船』は縦組みの小説、『テンペスト』は横組みの戯曲として、人が読める形に組める（`style.toml` の `writing-mode` がそれぞれ `vertical` と `horizontal`）。
そこで、二冊を `samples/` に移し、`samples/` の本の PDF と、その案内をまとめてリリースに添える。

## 調査した事項

この節の事実は、main のコミット `1bb7a04519f4524a16e114efef664ec8fca34b9b` で確かめた。

- `examples/driver/kanikosen/` は、原稿 `kanikosen.gm`、`manifest.toml`、`style.toml`、`fonts/` の Noto Serif JP とそのライセンスを持つ。`examples/driver/tempest/` は、原稿 `tempest.gm`、`manifest.toml`、`style.toml`、`fonts/` の Source Serif とそのライセンスを持つ（`git ls-tree -r --name-only origin/main examples/driver/kanikosen examples/driver/tempest`）。
- 二冊の原稿は、[scripts/fixtures/fetch-public-domain.sh](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/scripts/fixtures/fetch-public-domain.sh#L31-L59) が Project Gutenberg と青空文庫の原文から作り、`examples/driver/` の下に書く（[root ADR 0023](0023-fixture-converters-without-python.md)）。同じスクリプトの 91 行は、二冊の原稿を旧パスで `golem fmt` に渡す。
- `examples/driver/single-page/` は、『蟹工船』の抜粋を組む左右固定モードの見本である（[root ADR 0400](0400-single-page-layout-with-fixed-left-and-right.md)）。
- `examples/prepare.sh` は、`examples/driver/` の下の複数の例へ、『蟹工船』の `fonts/` からフォントを写す。
- `examples/driver/kanikosen` か `examples/driver/tempest` の文字列を含むファイルは、記録（`docs/ci-timings/`）とコミット済みの ADR を除いて 92 あった（`git grep -l` で数えた）。内訳は、`experiments/pagination-proof/` が 47、golem-driver のテストが 14、`experiments/syntax/` が 6、golem-typeset と golem-font のテストが 4 ずつ、`.github/workflows/` が 3（`ci.yml`、`browser.yml`、`release.yml`）、golem-cli のテストが 2、`scripts/` が 9、`samples/` が 3 である。
- 文字列 `examples/driver/kanikosen` を含まずに二冊を指すものもある。`examples/prepare.sh` は `$driver/kanikosen` と書き、`ci.yml` は `../kanikosen/fonts/` と書き、`experiments/parser-fmt-proof/tables/check.mjs` は `driver/kanikosen` と書く。
- これとは別に、プロジェクトの名前 `"kanikosen"`、`"tempest"` で `examples/driver/` の下を引くテストがある。例: [BuildSpec.hs](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/modules/golem-driver/test/BuildSpec.hs#L176-L183)、[VisualSubsetSpec.hs](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/modules/golem-driver/test/VisualSubsetSpec.hs#L165-L169)、[LabelSafetySpec.hs](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/modules/golem-parser/test/LabelSafetySpec.hs#L51)。
- `samples/` の下で `manifest.toml` を持つディレクトリは 16 ある。`emet-generative-art`、`math/` の 7 冊、`monet-catalog` とその下の `binding-examples/` の 2 冊、`papers/` の 4 冊、`resumes` である。
- `samples/` の本のうち、組む前に準備が要るものがある。
  - [samples/math/prepare-fonts.sh](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/samples/math/prepare-fonts.sh) は、`samples/math/fonts/` を各冊に写す。
  - [samples/papers/prepare-fonts.sh](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/samples/papers/prepare-fonts.sh) は、`scripts/manual/fetch-fonts.sh` でマニュアルのフォントを取得して各冊に写す。
  - [samples/resumes/prepare-fonts.sh](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/samples/resumes/prepare-fonts.sh) は、『蟹工船』の Noto Serif JP を写す。
  - [samples/monet-catalog/prepare.sh](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/samples/monet-catalog/prepare.sh) は、『蟹工船』と `emet-generative-art` のフォントを写し、`gallery-records.json` の 46 点の図版を美術館のサーバーから取得して SHA-256 を照らす。ICC プロファイルは、環境変数 `ICC_PROFILE` があるときだけ写す。
- CI が組む `samples/` の本は、`papers/` の 4 冊だけである（ジョブ `sample-papers`、[scripts/ci/sample-papers.sh](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/scripts/ci/sample-papers.sh)）。`resumes` は決定性の検査で組む（`scripts/determinism.sh`）。
- [release.yml](https://github.com/tett23/golem/blob/1bb7a04519f4524a16e114efef664ec8fca34b9b/.github/workflows/release.yml#L456-L530) のジョブ `release` は、x86-64 の Linux の配布物の `golem` で二つのマニュアルを組み、`dist/` のファイルを `SHA256SUMS` に載せて、下書きのリリースに添える。

## 実装すること

### 見本の本

`samples/` の下で `manifest.toml` を持つディレクトリを、一つの**見本の本**とする。
見本の本の中に、別の見本の本があってもよい（`samples/monet-catalog/binding-examples/unbound/` など）。
見本の本を組むのに要るファイルのうち、コミットしていないもの（フォントや図版）は、今の準備のスクリプトが用意する。

### 二冊の移動

`examples/driver/kanikosen/` を `samples/kanikosen/` に、`examples/driver/tempest/` を `samples/tempest/` に移す。
ディレクトリの中の相対の配置は変えない。
`examples/driver/single-page/` は [root ADR 0400](0400-single-page-layout-with-fixed-left-and-right.md) の見本なので `examples/driver/` に残す。
`examples/prepare.sh` は、フォントの写し元を新しい場所にする。

移動に合わせて、旧パスを参照するものをすべて新しいパスにする。
対象は、テスト、`experiments/`、`scripts/`、CI の workflow、`samples/` の準備のスクリプト、`scripts/fixtures/fetch-public-domain.sh` の書き出し先、現行の文書（`docs/specifications.md`、`README.md`、`manual-dev/`、`examples/` と `samples/` の README）である。
プロジェクトの名前で `examples/driver/` の下を引くテストは、二冊の名前だけ `samples/` を引くようにする。
見た目の回帰テスト、決定性の検査、構造のゴールデンでは、出力の名前と既存の参照値を変えない。
記録（`docs/audits/`、`docs/benchmarks/`、`docs/ci-timings/`）とコミット済みの ADR は、旧パスのまま残す。

### 見本の本の一覧

`samples/books.tsv` に、見本の本ごとに一行を書く。
列はタブで区切り、順に次のとおりとする。
一行目は列の名前の行である。

| 列 | 中身 |
| --- | --- |
| `path` | `samples/` からの見本の本のディレクトリのパス（例: `math/category`） |
| `title` | 本の題 |
| `contents` | どんな内容の本か。一文で書く |
| `checks` | その PDF で何を確かめられるか。一文で書く |

一覧は、zip の README の元になる。
見本の本を足したり消したりするときは、同じ変更で一覧も直す。

### リリースの zip

リリースに、見本の本の PDF と README をまとめた `golem-samples-<タグ>.zip` を添える。
zip には原稿を入れない。
README から、そのタグの GitHub の原稿のディレクトリへリンクする。

zip を作るのは、新しいスクリプト `scripts/release/sample-books.sh` である。
呼び出しは `sh scripts/release/sample-books.sh [--keep-going] <samples のディレクトリ> <golem> <タグ> <出力のディレクトリ>` とし、次の順に動く。
リリースでは、`<samples のディレクトリ>` にリポジトリの `samples/` を渡す。

1. `<samples のディレクトリ>/books.tsv` の `path` の集まりと、`<samples のディレクトリ>` の下で `manifest.toml` を持つディレクトリの集まりを比べる。どちらも空なら、添える本がないと標準エラーに書き、終了コード 1 で終わる。違えば、片方にしかないパスを標準エラーに書き、終了コード 1 で終わる。
2. `<samples のディレクトリ>` の直下のディレクトリにある準備のスクリプト（`*/prepare.sh` と `*/prepare-fonts.sh`）を、パスの順にすべて動かす。
3. 見本の本ごとに、そのディレクトリで `<golem> build --target pdf` を動かす。
4. 終了コードが 0 でない本と、`build/pdf/` の PDF がちょうど一つでない本を、標準エラーに書く。一冊でもあれば、zip を作らずに終了コード 1 で終わる。
5. 各本の PDF を、zip の `golem-samples-<タグ>/<名前>.pdf` に入れる。`<名前>` は、`path` の `/` を `-` に替えたものである（`math/category` は `math-category.pdf`）。
6. zip の `golem-samples-<タグ>/README.md` を、一覧から作る。README は、一覧の行の順に、本ごとに、PDF のファイルの名前、題、内容、確かめられること、原稿へのリンク `https://github.com/tett23/golem/tree/<タグ>/samples/<path>` を書く。
7. 同じ入力から同じバイト列の zip を作る。そのために、zip に入れる各ファイルの時刻を `touch` で 1980-01-01 00:00 UTC にし、名前で整列した一覧を `zip -@` に渡す。`-X` で余分な属性を、`-D` でディレクトリのエントリーを入れない。

release.yml には、ジョブ `samples` を足す。
`samples` は `version` と `build` の後に ubuntu-24.04 で走り、x86-64 の Linux の配布物を展開して、その `golem` で上のスクリプトを動かし、zip を成果物として上げる。
`samples` は、タグの push でも `workflow_dispatch` でも走るので、タグを打つ前に見本の本が組めることを確かめられる。
ジョブ `release` は、`needs` と `if` の条件に `samples` の成功を足す。
`release` は zip を `dist/` に下ろし、`SHA256SUMS` に載せ、`gh release create` の引数に足して、下書きのリリースに添える。

### 夜間のビルド

見本の本が組めなくなったことをリリースの前に知るため、新しい workflow `samples-nightly.yml`（名前は `Samples nightly`）で、見本の本を毎晩組む。
起動は、ほかの夜間の workflow と同じく、一日一回の `schedule` と `workflow_dispatch` とし、PR では走らせない。
`schedule` の起動では、前に成功した実行から main が変わっていなければ組まない（`scripts/ci/race-needed.sh`、[root ADR 0075](0075-race-search-repetitions.md)）。
組む `golem` は、`browser.yml` と同じく、main の最後に成功した `ci.yml` の成果物 `golem-linux-x86_64` を使う（[root ADR 0234](0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)）。
その `golem` で `scripts/release/sample-books.sh --keep-going` を動かし、`<タグ>` には main のコミットのハッシュを渡す。
README のリンクは、そのコミットの原稿のディレクトリを指す。
できた zip は、リリースと同じ形式のまま、この workflow の成果物として上げる。

`--keep-going` は、組めない本があっても止まらずに残りの本を組む。
手順 4 で組めない本があれば、組めた本だけで zip を作り、README の末尾に組めなかった本のパスを並べ、終了コード 1 で終わる。
組めなかった本のパスは、ジョブの要約（`$GITHUB_STEP_SUMMARY`）にも書く。
手順 1 の一覧の食い違いでは、`--keep-going` でも zip を作らない。
リリースでは `--keep-going` を使わない。

`Samples nightly` は、`ci-failure.yml` が見張る workflow に足す。
組めない本があって失敗したジョブは、ほかの夜間の workflow と同じく、issue `ci-failure` になる（[root ADR 0706](0706-report-scheduled-ci-failures-and-budgets-in-issues.md)）。
issue からたどれる実行の要約に、組めなかった本のパスが出る。
zip の成果物は、ジョブが失敗しても上げる。

## 実装しないこと

- `examples/driver/pd/` の十冊など、ほかの fixture の移動。
- 見本の本の組版と原稿の変更。論文の見本の題、著者、要旨を本文の段の上に一段で組む変更は、段抜きの組版を決める別の ADR で扱う。
- zip に原稿、フォント、図版を入れること。
- PR の CI で `samples/` のすべての本を組むこと。CI のジョブ `sample-papers` はそのままにする。
- `monet-catalog` の ICC プロファイルと、RIP（Golem suite の Shem が PDF を版ごとの画像に分ける処理）で作る加工版の PDF。zip には golem が組んだ PDF だけを入れる。

## 不変条件

`scripts/release/sample-books.sh` の入力は、`<samples のディレクトリ>` の木と `<golem>` と `<タグ>` である。
出力は、`<出力のディレクトリ>/golem-samples-<タグ>.zip` と終了コードである。

- I1: zip を作ったとき、zip のエントリーの集まりは、一覧の各行の `golem-samples-<タグ>/<名前>.pdf` と `golem-samples-<タグ>/README.md` からなり、ほかのエントリーはない。
- I2: zip の各 PDF は、その本の `build/pdf/` の PDF と同じバイト列である。
- I3: zip の README は、一覧の各行について、PDF の名前、`title`、`contents`、`checks`、原稿へのリンクを、一覧の行の順に含む。
- I4: 見本の本が一冊も無いか、一覧の `path` の集まりと `manifest.toml` を持つディレクトリの集まりが違えば、`--keep-going` の有無によらず、スクリプトの終了コードは 0 でなく、`<出力のディレクトリ>` に zip はない。`--keep-going` を渡さないときは、組むときの終了コードが 0 でない本か、PDF がちょうど一つでない本があるときも同じである。
- I5: 同じ入力を二度渡すと、二つの zip のバイト列は一致する。
- I7: `--keep-going` で、一覧が食い違わず、組めない本が k 冊（k ≥ 1）あるとき、終了コードは 0 でなく、zip は組めた本の PDF と README だけを持ち、README は組めなかった k 冊のパスを含む。組めない本が無ければ、`--keep-going` の有無で zip は等しい。
- I6: 記録、コミット済みの ADR、この検査のスクリプトを除いて、git が追跡するファイルに `driver/kanikosen` と `driver/tempest` の文字列がない。`examples/driver/` からの相対パス（`ci.yml` の `../kanikosen/fonts/` など）は、移動の後の `samples/` の中の相対パスと見分けられないので、この検査では探さず、A1 で確かめる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `manifest.toml` を持つディレクトリも一覧の行も無い | 終了コード 1、zip なし（添える本がない） | I4 |
| 見本の本が一冊 | PDF 一つと README の二つのエントリー | I1, I2, I3 |
| 見本の本の中に別の見本の本がある（`a` と `a/b`） | `a.pdf` と `a-b.pdf` の両方が入る | I1 |
| 一覧にあって `manifest.toml` の無いパス | 終了コード 1、そのパスが標準エラーに出る | I4 |
| `manifest.toml` があって一覧に無いディレクトリ | 終了コード 1、そのパスが標準エラーに出る | I4 |
| 二冊のうち一冊が終了コード 1 で終わる | 終了コード 1、zip なし、その本のパスが標準エラーに出る | I4 |
| `build/pdf/` に PDF が二つある本 | 終了コード 1、zip なし | I4 |
| `build/` に PDF のほかの中間ファイルがある本 | 中間ファイルは zip に入らない | I1 |
| 同じ入力で二度動かす | 二つの zip が `cmp` で一致する | I5 |
| `--keep-going` で、三冊のうち一冊が終了コード 1 で終わる | 終了コード 1、二冊の PDF と README の zip、README にその本のパス | I7 |
| `--keep-going` で、すべての本が組める | `--keep-going` の無いときと同じ zip | I7 |
| `--keep-going` で、一覧と `manifest.toml` が食い違う | 終了コード 1、zip なし | I4 |
| 移動の後のリポジトリ | 旧パスの文字列が記録と ADR の外にない | I6 |

## 受けいれ条件

- A1: 移動の後に、golem-driver、golem-typeset、golem-font、golem-parser、golem-cli のテストと CI がすべて通り、見た目の回帰テストと決定性の検査の参照値が変わらない。
- A2: この PR のブランチで release.yml を `workflow_dispatch` で動かすと、ジョブ `samples` が `golem-samples-<タグ>.zip` を成果物に上げる。
- A3: 次のタグのリリースの下書きに `golem-samples-<タグ>.zip` があり、`SHA256SUMS` に載っている。
- A4: A3 の zip の README のリンクから、そのタグの原稿のディレクトリを開ける（手で確かめる）。
- A5: マージの後に `samples-nightly.yml` を `workflow_dispatch` で動かすと、zip を成果物に上げる。`scripts/ci/test-ci-failure-workflow.sh` が、`Samples nightly` を `ci-failure.yml` の見張る workflow に含むことを確かめる。

## テスト設計

I1 から I5 と I7 は、リリースのスクリプトのテスト `scripts/release/test.sh` に足すテストで確かめる。
CI のジョブ `release-scripts` がこのテストを動かす。
テストは、`manifest.toml` を持つ小さな木と一覧を一時ディレクトリに作り、`<samples のディレクトリ>` にその木を、`<golem>` に偽のスクリプトを渡す。
偽のスクリプトは、カレントディレクトリの `build/pdf/` に本ごとに違う固定のバイト列の PDF を書き、`build/` に中間ファイルを書き、指定した本では終了コード 1 を返すか PDF を二つ書く。
テストの名前は `root ADR 0716 I1: …` の形にし、境界の表の各行を一つずつ確かめる。

I6 は、`scripts/ci/test.sh` に `git grep` の検査を足して確かめる。
除く対象は、`docs/audits/`、`docs/benchmarks/`、`docs/ci-timings/` と、`docs/adr/` と `docs/*/adr/` の ADR と、`scripts/ci/test.sh` 自身である。

A1 は PR の CI で確かめる。
A2 は、この PR のブランチで release.yml を `workflow_dispatch` で動かして確かめる。
A3 と A4 は、次のリリースのときに確かめる。
A5 は、マージの後に main で確かめる。
`workflow_dispatch` は既定のブランチの workflow の定義しか起動できないからである。

## トレードオフ

リリースのワークフローが、見本の本を組む分だけ長くなる。
`samples/` の本は PR の CI で組まないので、本を壊した PR はそのままマージされうる。
壊れた本は、遅くとも翌朝の `Samples nightly` の issue で分かり、リリースでは `samples` のジョブがリリースを止める。
PR ごとにすべての本を組めば、マージの前に分かるが、数式の 7 冊と図録の図版の取得が、すべての PR の CI に加わる。

リリースは、マニュアルのフォントの配布元と、`monet-catalog` の図版を持つ美術館のサーバーにも依存する。
取得はどちらも SHA-256 を照らすので、中身が変わればリリースは止まる。

zip に原稿を入れないので、zip だけでは組み直せない。
原稿を入れると、フォントと図版の再配布の条件を本ごとに確かめる必要があり、zip も大きくなる。
原稿はタグの GitHub のディレクトリにあるので、README のリンクからたどれる。

一覧を手で書くので、`manifest.toml` の題と一覧の `title` が食い違いうる。
`manifest.toml` から題を読めば食い違わないが、内容と確かめられることは `manifest.toml` に無いので、一覧はどのみち要る。
一覧と `manifest.toml` のディレクトリの対応だけは、スクリプトが確かめる（I4）。

『蟹工船』と『テンペスト』を `samples/` に移すと、テストの入力が `examples/` と `samples/` の二か所に分かれる。
プロジェクトの名前で `examples/driver/` の下を引くテストは、二冊の名前だけを `samples/` に振り分けることになる。
それでも、二冊は見本として人が読む本なので、`samples/` に置くほうが置き場所の意味に合う。

## 参考文献

- [root ADR 0578: golem-driver のワークスペースを examples に置く](0578-publish-driver-workspaces-under-examples.md)
- [root ADR 0023](0023-fixture-converters-without-python.md)
- [root ADR 0400](0400-single-page-layout-with-fixed-left-and-right.md)
