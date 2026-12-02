# ADR 0494: テストだけが持つ golem-* の依存を置かない

Status: superseded [{"part":"不変条件の I1","by":["docs/adr/0505-treat-golem-length-as-a-utility-package.md"],"kind":"supplement"}]

## 文脈

パッケージの分け方を見直したとき（[docs/research/package-structure-review.md](../research/package-structure-review.md)）、ライブラリの依存を推移的にたどっても届かないのに、テストだけが依存している golem-* のパッケージが見つかった。
こうした依存は、ライブラリの依存の図に現れないので、図と実際にビルドに要るものが食い違う。
純粋なパッケージのテストが、C のライブラリ（HarfBuzz と FreeType）のビルドを要することにもなる。

メンテナーは、2026-12-02 に、テストだけが別の golem-* のパッケージに依存するのはまずいと述べ、見直しの案をすべて採ると決めた。
この ADR は、その案 2（テストだけの golem-* の依存を外す）を決める。
二つの依存は、これまでの ADR が意図して残したものなので、この ADR はその決定を変える。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、次のことを確かめた。

### テストだけの依存

テストだけが使うと決めた golem-test-support（[root ADR 0028](0028-shared-test-support-package.md)）と golem-doc-gen（[root ADR 0191](0191-semantic-ir-generator-module.md)）を除くと、テストだけが持つ golem-* の依存は次の三つである。

- golem-layout の test-suite の golem-font。
  `test/NoBreakShapeSpec.hs` が、実際の書体を HarfBuzz でシェイピングして語の送りを作り、[root ADR 0314](0314-check-no-break-widths-with-harfbuzz.md) の H1 と S1 を確かめる（[NoBreakShapeSpec.hs](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-layout/test/NoBreakShapeSpec.hs)）。
  0314 は、実書体の依存をテストに限ると決めた（0314 の 64 行）。
- golem-lsp の test-suite の golem-typeset。
  `test/PositionEnumSpec.hs` の U2 だけが、golem-typeset の `pagesJson` を確かめる（[PositionEnumSpec.hs#L52-L67](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-lsp/test/PositionEnumSpec.hs#L52-L67)）。
  U2 が確かめるのは golem-typeset の関数で、golem-lsp の関数は使わない。
  [root ADR 0434](0434-split-evaluation-from-golem-driver.md) は、golem-lsp のテストが golem-typeset を直に使うことを変えないと決めた（0434 の 95 行と 148 行）。
- golem-lsp の test-suite の golem-driver。
  宣言だけで、使っていない。
  [root ADR 0493](0493-use-every-declared-golem-dependency.md) が外す。

### 移し先

- golem-typeset のライブラリは、golem-layout、golem-font、golem-syntax に依存する。
- golem-typeset の test-suite には、[root ADR 0436](0436-check-no-break-s1-through-the-product-shaping.md) の `NoBreakProductSpec.hs` がある。
  その I1 は、0314 の 1814 の入力で、S1 が製品のシェイピング（役割ごとの OpenType の機能を通したもの）で成り立つことを、三つの書体で確かめる（[NoBreakProductSpec.hs#L392-L425](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/test/NoBreakProductSpec.hs#L392-L425)）。
  0436 は、0314 のテストが機能を渡さずに HarfBuzz を呼ぶので、製品の送りでは確かめていないことを理由に、このテストを足した（0436 の 15 行）。
  したがって、0314 の S1 は、0436 の I1 がより強い形で確かめている。
  ただし、書体が一つ違う。
  0314 の S1 は Source Han Sans のサブセットを使い、0436 の I1 は使わずに Noto Serif JP を使う（[NoBreakShapeSpec.hs#L42](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-layout/test/NoBreakShapeSpec.hs#L42)、[NoBreakProductSpec.hs#L42-L44](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/test/NoBreakProductSpec.hs#L42-L44)）。
  0436 の「実装しないこと」は、0314 の今の検査を消さずに残すと決めている（0436 の 121 行）。
  仕様書（`docs/specifications.md` の 7717-7724 行）は、二つのテストと書体を書いている。
- 0314 の H1（Source Sans Pro の `AV` がペアの調整を持つこと）は、機能を渡さない HarfBuzz の送りで、試験の入力が幅の補正を通ることを確かめる前提の検査である（0314 の 65 行）。
  製品の送りで同じ前提を確かめるのは、0436 の I2 である（Source Sans Pro のペアのカーニングを、対照つきで確かめる）。
- layout の `test/NoBreakEnum.hs` の `realProbe` は、`NoBreakShapeSpec.hs` だけが使う。

### 今の検査

`scripts/ci/test-only-deps.sh` は、ライブラリと実行ファイルが golem-test-support と golem-doc-gen に依存しないこと、golem-test-support が golem-* に依存しないことを、cabal の解いた計画（`plan.json`）で確かめる（[test-only-deps.sh](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/scripts/ci/test-only-deps.sh)）。
test-suite が、自分のパッケージのライブラリの閉包に無い golem-* に依存することは、確かめていない。

## 実装すること

### golem-layout のテスト

`test/NoBreakShapeSpec.hs` を消し、golem-layout の test-suite から golem-font の依存を外す。
`test/NoBreakEnum.hs` の `realProbe` は、使う箇所が無くなるので消す。
0314 の S1 は、0436 の I1 が golem-typeset で確かめ続ける。
0436 の I1 の書体に Source Han Sans のサブセットを足し、0314 が確かめていた書体を落とさない。
0314 の H1 は、支える検査（機能を渡さない送りの S1）が無くなるので、移さずに消す。
製品の送りでの同じ前提は、0436 の I2 が確かめ続ける。
仕様書の 7717-7724 行を、golem-typeset のテストだけを書く形に直す。

### golem-lsp のテスト

`test/PositionEnumSpec.hs` の U2 を、golem-typeset の test-suite に移し、golem-lsp の test-suite から golem-typeset の依存を外す。
U2 の名前と中身は変えない。

### 決まりと検査

次のことを決まりにする。

- 各パッケージの各 test-suite が依存する golem-* のパッケージは、そのパッケージ自身か、そのパッケージのライブラリ（ライブラリが無ければ実行ファイル）の依存の閉包に含まれるか、golem-test-support か golem-doc-gen である。

`scripts/ci/test-only-deps.sh` を広げて、この決まりを `plan.json` で確かめる。
決まりに反する組があれば、test-suite と依存の組ごとに一行を標準エラーに書き、終了コード 1 で終わる。

仕様書の「テストと開発だけに使うパッケージ」の節、`CONTRIBUTING.md` のテストの依存の段落、リポジトリの `CLAUDE.md` に、この決まりを書く。

### ステータスの記録

採択したら、次のステータスを記録する。

- [root ADR 0314](0314-check-no-break-widths-with-harfbuzz.md) に `{"part":"実装すること の golem-layout のテストと、トレードオフ","by":["docs/adr/0494-no-golem-dependency-only-in-tests.md"],"kind":"replace"}`。
- [root ADR 0436](0436-check-no-break-s1-through-the-product-shaping.md) に `{"part":"実装しないこと の 0314 の検査を残すこと","by":["docs/adr/0494-no-golem-dependency-only-in-tests.md"],"kind":"replace"}`。
- [root ADR 0434](0434-split-evaluation-from-golem-driver.md) に `{"part":"実装すること の golem-lsp と、実装しないこと の golem-lsp のテストの依存","by":["docs/adr/0494-no-golem-dependency-only-in-tests.md"],"kind":"replace"}`。

## 実装しないこと

テストのフォントを `../golem-font/test/fonts/` から相対パスで読むこと（[root ADR 0028](0028-shared-test-support-package.md) の 85 行）は変えない。
パッケージの依存を増やさないためである。
テストのために本体のコードを変えることはしない（[root ADR 0495](0495-no-src-code-only-for-tests.md)）。
golem-test-support と golem-doc-gen の扱いは変えない。

## 不変条件

- I1: どのパッケージの test-suite も、golem-test-support と golem-doc-gen のほかに、そのパッケージのライブラリ（無ければ実行ファイル）の依存の閉包に無い golem-* に依存しない。
- I2: 広げた検査は、I1 に反する test-suite と依存の組ごとに、標準エラーにちょうど一行を書いて、終了コード 1 で終わり、反するものが無ければ終了コード 0 で終わる。
- I3: 移した 0311 の U2 は、移す前と同じ入力で、同じ期待を確かめる。0436 の I1 は、0314 の S1 が使った書体（Source Han Sans のサブセットを含む）をすべて確かめる。
- I4: この ADR の実装の後の origin/main で、広げた検査は終了コード 0 で終わる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| test-suite の依存がすべてライブラリの閉包にある | 終了コード 0 | I1, I2 |
| test-suite が golem-test-support と golem-doc-gen だけを足す | 終了コード 0 | I1, I2 |
| test-suite がライブラリの閉包に無い golem-* を一つ持つ | 終了コード 1、一行 | I2 |
| 二つのパッケージの test-suite が、それぞれ一つずつ持つ | 終了コード 1、二行 | I2 |
| ライブラリが無く実行ファイルだけのパッケージの test-suite | 実行ファイルの閉包で判定する | I1, I2 |
| 0493 を実装した後、golem-layout と golem-lsp を直す前の origin/main | 終了コード 1、二行 | I2 |
| 直した後の origin/main | 終了コード 0 | I4 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0494 I1 と I2 を名前に入れたテストを、`scripts/ci/test.sh` に足す。
テストは、`scripts/ci/testdata/test-only-deps/` に境界の表の行ごとの `plan.json` を置き、終了コードと標準エラーの行を確かめる。
I3 は、移した U2 と、Source Han Sans のサブセットを足した 0436 の I1 が、golem-typeset の test-suite で通ることで確かめる。
I4 は、CI で検査を動かして確かめる。
この ADR は 0493 の後に実装する。
テストは、テストを移す前に書き、検査が二行を出して落ちることを確かめる。

## トレードオフ

0314 の S1 を golem-layout のテストから外すので、golem-layout だけを変えたときに、実書体での S1 の破れに気づくのは golem-typeset のテストを動かしたときになる。
CI はすべてのパッケージのテストを動かすので、プルリクエストでは気づける。

golem-lsp の U2 を golem-typeset に移すと、テストの置き場が、確かめる関数の持ち主と一致する。

## 参考文献

- [docs/research/package-structure-review.md](../research/package-structure-review.md)
- [root ADR 0028](0028-shared-test-support-package.md)
- [root ADR 0191](0191-semantic-ir-generator-module.md)
- [root ADR 0311](0311-enumerate-source-position-conversions.md)
- [root ADR 0314](0314-check-no-break-widths-with-harfbuzz.md)
- [root ADR 0434](0434-split-evaluation-from-golem-driver.md)
- [root ADR 0436](0436-check-no-break-s1-through-the-product-shaping.md)
- [root ADR 0493](0493-use-every-declared-golem-dependency.md)
