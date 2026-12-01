# ADR 0493: 宣言した golem-* の依存を、そのコンポーネントのソースで使う

Status: accepted-pending

## 文脈

パッケージの分け方を見直したとき（[docs/research/package-structure-review.md](../research/package-structure-review.md)）、`.cabal` で宣言しているのに、ソースのどこからも import していない golem-* の依存が三つ見つかった。
使っていない依存の宣言は、依存の図を実際より大きく見せ、パッケージを作るのに要るものを増やす。
メンテナーは、2026-12-02 に、見直しの案をすべて採ると決めた。
この ADR は、その案 1（宣言だけの依存を外す）を決める。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、次のことを確かめた。

- golem-layout-spec のライブラリは golem-pdf に依存すると宣言している（[golem-layout-spec.cabal#L23](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-layout-spec/golem-layout-spec.cabal#L23)）。
  `src` にも `test` にも、golem-pdf のモジュールの import は無い。
  この宣言のため、golem-layout-spec を作るのに要る golem-* のパッケージは、11 で済むところ 13 になっている（調べもののスクリプトによる。コミットしていない）。
- golem-lsp の test-suite は golem-driver に依存すると宣言している（[golem-lsp.cabal#L67](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-lsp/golem-lsp.cabal#L67)）。
  `test` に golem-driver のモジュールの import は無い。
- golem-typeset の test-suite は golem-unicode に依存すると宣言している（[golem-typeset.cabal#L128](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/golem-typeset.cabal#L128)）。
  `test` に golem-unicode のモジュールの import は無い。
  golem-typeset のライブラリは golem-unicode に依存し、使っている。
- 依存の検査には、テストだけが使うパッケージ（golem-test-support と golem-doc-gen）にライブラリと実行ファイルが依存しないことを確かめる `scripts/ci/test-only-deps.sh` がある（[test-only-deps.sh](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/scripts/ci/test-only-deps.sh)、[root ADR 0191](0191-semantic-ir-generator-module.md)、[root ADR 0087](0087-test-support-dependencies-and-shared-fixtures.md)）。
  この検査は cabal の解いた計画（`plan.json`）を読み、ソースの import は見ない。
  宣言した依存を使っているかを確かめる検査は無い。

## 実装すること

### 宣言を外す

次の三つの宣言を外す。

- golem-layout-spec のライブラリの golem-pdf。
- golem-lsp の test-suite の golem-driver。
- golem-typeset の test-suite の golem-unicode。

### 決まりと検査

次のことを決まりにする。

- 各パッケージの各コンポーネント（ライブラリ、test-suite、実行ファイル）が `build-depends` に宣言した golem-* のパッケージは、そのコンポーネントのソース（`hs-source-dirs` の下。フラグで切り替える置き場を含む）のどれかのファイルが、そのパッケージのモジュールを少なくとも一つ import する。

この決まりを確かめる検査を CI に足す。
検査は、各 `.cabal` の `common` の `import` を展開して、コンポーネントごとの宣言とソースの置き場を読み、各パッケージの公開のモジュールの名前と、ソースの `import` の行を突き合わせる。
検査はシェルスクリプト（`scripts/ci/` の下）で書き、Python を使わない。
宣言を使っていないコンポーネントがあれば、パッケージ、コンポーネント、依存の名前を一行ずつ標準エラーに書き、終了コード 1 で終わる。

仕様書の「テストと開発だけに使うパッケージ」の節（`docs/specifications.md` の 788 行から）と、`CONTRIBUTING.md` のテストの依存の段落（163-168 行）に、この検査を書く。

## 実装しないこと

golem-* でない依存（`text`、`containers` など）は検査しない。
テストだけが持つ golem-* の依存（ライブラリの依存の閉包に無いもの）は、この ADR では扱わない（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）。
パッケージの分け方は変えない。

## 不変条件

- I1: 検査は、宣言したどの golem-* の依存も、そのコンポーネントのソースのどれかのファイルが import しているとき、そのときに限り、終了コード 0 で終わる。
- I2: 宣言を使っていないコンポーネントと依存の組ごとに、標準エラーにちょうど一行を書く。
- I3: 検査は、`common` の `import` で入る依存と、フラグで切り替えるソースの置き場の import も数える。
- I4: この ADR の実装の後の origin/main で、検査は終了コード 0 で終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 宣言した依存をどれも使っているパッケージ | 終了コード 0、標準エラーは空 | I1 |
| ライブラリが宣言だけの依存を一つ持つ | 終了コード 1、一行 | I1, I2 |
| test-suite と実行ファイルが、それぞれ宣言だけの依存を持つ | 終了コード 1、二行 | I1, I2 |
| `common` の `import` で入る依存を使っていない | 終了コード 1、一行 | I2, I3 |
| フラグで切り替える置き場（`src-plugins`）だけが使う依存 | 終了コード 0 | I1, I3 |
| 修飾した import（`import qualified Golem.X as X`、`import Golem.X qualified as X`） | 使っていると数える | I1 |
| 注釈の中にだけ `import Golem.X` がある | 使っていると数えない | I1 |
| 自分のパッケージのライブラリへの test-suite の依存 | 使っていると数える（テストが自分のモジュールを import する） | I1 |
| 名前の頭が同じ別のモジュール（`Golem.Doc` と `Golem.DocGen`） | パッケージを取り違えない | I1 |
| 読めない `.cabal` | 終了コード 2 | I1 |
| 今の origin/main（三つを外した後） | 終了コード 0 | I4 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0493 I1 から I3 を名前に入れたテストを、`scripts/ci/test.sh` に足す。
テストは、`scripts/ci/testdata/` の下に小さな `.cabal` とソースの組を置き、境界の表の行ごとに検査を動かして、終了コードと標準エラーの行を確かめる。
I4 は、CI で検査を動かして確かめる。
テストは、宣言を外す前に書き、今の origin/main で I4 の検査が三つの行を出して落ちることを確かめる。

## トレードオフ

検査は import の行を読むだけなので、CPP の `#if` の中の import は、有効か無効かによらず数える。
今のソースには CPP の中の import がある（golem-driver の `Driver.hs`）が、どれも golem-* のものではない。
無効な枝の import だけで使っている依存があっても、検査は見落とす。

## 参考文献

- [docs/research/package-structure-review.md](../research/package-structure-review.md)
- [root ADR 0087](0087-test-support-dependencies-and-shared-fixtures.md)
- [root ADR 0191](0191-semantic-ir-generator-module.md)
