# パッケージの分け方の見直し

この文書は、`modules/` の 35 のパッケージの分け方が合理的かを調べ、見直しの案を並べたものである。
きっかけは、数式と TikZ の計画（[math-and-tikz-plan.md](math-and-tikz-plan.md)）で依存の図を描いたときに、テストだけが持つ golem-* の依存が図と食い違ったことである。
メンテナーは、2026-12-02 に、二つのことを述べた。
一つは、テストだけが別の golem-* のパッケージに依存するのはまずいということである。
もう一つは、テストのために本体のコードを変えるのは筋が悪いということである。
この二つは、これまでの ADR のいくつかの決定とぶつかる（「ずれ」の節）。
ここに書く案は、どれも着手するときに ADR で決める。

調べた版は origin/main の bd5c66de0 である。
数は、`.cabal` の stanza を読んで `common` の `import` を展開するスクリプトと、`src` の `import` の行をパッケージに対応づけるスクリプトで出した。
スクリプトはコミットしていない。
フラグで切り替えるソースの置き場（`src-plugins`、`src-no-plugins`）は、行数に含めた。

## 結論

分け方の骨組みは合理的である。
依存に循環は無く、層は根の小さなパッケージから実行ファイルへ一方向に積み上がっている。
分けたパッケージの多くは、分けた理由を ADR に持っている（「分けた理由」の節）。
数百行の小さなパッケージ（golem-length、golem-color、golem-epub、golem-lint、golem-text、golem-fmt）も、役目が一つに絞られていて、まとめる理由は見つからなかった。

一方で、骨組みの外に、次の五つのずれがある。

1. テストだけが持つ golem-* の依存があり、その一部は ADR が意図して決めた。
2. テストのためだけにある本体のコードがあり、その一部も ADR が意図して決めた。
3. 使っていない依存の宣言がある。
4. 同じものを表す型が、二つのパッケージに別々にある。
5. golem-typeset に依存が集まっている。手で書いた 3000 行を超えるモジュールも、三つのパッケージに一つずつある。

3 は、ADR の決定に触れずに直せる。
1 と 2 は、メンテナーの二つの方針に合わせるなら、これまでの ADR を変えることになる。
4 は、数式と TikZ の計画の golem-drawing とまとめて決めるのがよい。
5 は、まずモジュールの単位で分けることを勧める。

## 今の分け方

### 層

次の図は、ライブラリの依存の深さ（根からの最長の距離）ごとに、パッケージを並べたものである。
矢印は描かず、層だけを示す。
golem-cli は実行ファイルだけのパッケージで、その実行ファイルが golem-driver を使う。
golem-wasm は、小さなライブラリ（`Golem.Wasm.Frame`）と、golem-driver を使う実行ファイルを持つ。

```mermaid
graph TB
  subgraph d8["深さ 8"]
    driver[golem-driver]
    lsp[golem-lsp]
  end
  subgraph d7["深さ 7"]
    evaluate[golem-evaluate]
  end
  subgraph d6["深さ 6"]
    emet[golem-emet]
    lint[golem-lint]
    plugin[golem-plugin]
    typeset[golem-typeset]
  end
  subgraph d5["深さ 5"]
    epub[golem-epub]
    eval[golem-eval]
    layout[golem-layout]
    layoutspec[golem-layout-spec]
    preflight[golem-preflight]
  end
  subgraph d4["深さ 4"]
    html[golem-html]
    project[golem-project]
    text[golem-text]
  end
  subgraph d3["深さ 3"]
    assemble[golem-assemble]
    docgen[golem-doc-gen]
  end
  subgraph d2["深さ 2"]
    doc[golem-doc]
    fmt[golem-fmt]
    pdf[golem-pdf]
  end
  subgraph d1["深さ 1"]
    bibliography[golem-bibliography]
    geometry[golem-geometry]
    parser[golem-parser]
    svg[golem-svg]
  end
  subgraph d0["深さ 0"]
    syntax[golem-syntax]
    length[golem-length]
    color[golem-color]
    font[golem-font]
    numerals[golem-numerals]
    regex[golem-regex]
    unicode[golem-unicode]
    fixtures[golem-fixtures]
    testsupport[golem-test-support]
    wasm[golem-wasm]
  end
  d8 ~~~ d7 ~~~ d6 ~~~ d5 ~~~ d4 ~~~ d3 ~~~ d2 ~~~ d1 ~~~ d0
```

### 大きさと依存の集まり

ライブラリの行数が大きいのは、golem-typeset（14952 行）、golem-emet（13382 行）、golem-layout（11232 行）、golem-project（8106 行）、golem-parser（7979 行）である。
golem-evaluate の 18179 行のうち 15996 行と、golem-emet と golem-parser の 6000 行台のモジュールは、スクリプトが生成したものである。

ライブラリで依存される数が多いのは、golem-syntax（22）、golem-doc（11）、golem-length（10）、golem-parser（9）、golem-project（9）である。
どれも型や位置を配る根の側のパッケージなので、依存が集まるのは自然である。

依存する側で多いのは golem-typeset で、ライブラリで 17 のパッケージに依存し、17 のすべてから実際に import している。
import の件数は、golem-layout から 41、golem-project から 22、golem-pdf から 15 が多い。
golem-driver は、既定のフラグで 16 のパッケージ（golem-plugin を含む）に依存するが、ライブラリは 2208 行で、各パッケージを束ねる役目である。

### 分けた理由

分けた理由が ADR にあるパッケージは次のとおりである。

| パッケージ | ADR | 理由 |
| --- | --- | --- |
| golem-length | [root ADR 0114](../adr/0114-sp-in-a-length-package.md) | 長さの置き場を golem-syntax から分け、golem-font が sp を持てるようにする |
| golem-assemble、golem-bibliography、golem-numerals | [root ADR 0173](../adr/0173-rc4-refactoring.md) | golem-doc を IR と ABI に絞り、文書の組み立て、参考文献、数の表記を責務で分ける |
| golem-typeset | [root ADR 0192](../adr/0192-split-pdf-typesetting-from-golem-driver.md) | 責務で分ける。golem-driver の `src` の半分以上が PDF の組版だったことがきっかけである |
| golem-evaluate | [root ADR 0434](../adr/0434-split-evaluation-from-golem-driver.md) | golem-lsp が評価だけを使うのに、golem-driver を通して HarfBuzz まで依存していたのを解く |
| golem-unicode | [root ADR 0411](../adr/0411-segment-graphemes-and-words-in-haskell.md) | 書記素の分割を、依存の無いパッケージに置く |
| golem-geometry | [root ADR 0437](../adr/0437-paths-and-the-box-model.md) | パスの型を、golem-length だけに依存するパッケージに置く |
| golem-color | [root ADR 0474](../adr/0474-centralize-color-conversions-with-a-fixed-approximation.md) | CMYK から RGB への変換の重複をまとめる |
| golem-doc-gen | [root ADR 0191](../adr/0191-semantic-ir-generator-module.md)、[root ADR 0197](../adr/0197-move-generator-properties-to-golem-doc-gen.md) | テストのための IR の生成器を、テストだけが使うパッケージにまとめる |
| golem-test-support | [root ADR 0028](../adr/0028-shared-test-support-package.md) | テストの補助を共有する |
| golem-preflight | [golem-cli ADR 0006](../golem-cli/adr/0006-preflight.md) | 入出力を持たない純粋な検査にする |

golem-layout-spec は、ページの幾何の計算を golem-layout から分けたもので、[golem-layout-spec ADR 0001](../golem-layout-spec/adr/0001-page-geometry.md) の実装のときに作られた。
分けた理由を述べた文は、ADR に見つからなかった。
ほかのパッケージは、それぞれの最初の ADR で作られたと推測するが、分けた理由を述べた ADR は確かめていない。

### テストの依存の今の決まり

テストの依存には、すでに決まりと検査がある。

- golem-test-support と golem-doc-gen は、テストだけが使うパッケージである。`scripts/ci/test-only-deps.sh` が、この二つにライブラリが依存しないことを CI で検査する（root [ADR 0191](../adr/0191-semantic-ir-generator-module.md) の 100-103 行）。
- golem-test-support は golem-* に依存しない（[root ADR 0087](../adr/0087-test-support-dependencies-and-shared-fixtures.md) の 28 行）。
- テストのフォントは、`../golem-font/test/fonts/` を相対パスで読む（root [ADR 0028](../adr/0028-shared-test-support-package.md) の 85 行）。golem-driver、golem-cli、golem-layout、golem-typeset、golem-test-support の五つのパッケージがこの読み方をする。

## ずれ

### テストだけが持つ golem-* の依存

ライブラリの依存を推移的にたどっても届かないのに、テストだけが依存している golem-* のパッケージを調べた。
テストだけが使うと決めた golem-test-support と golem-doc-gen は除いた。
実行ファイルだけの golem-cli も除いた。

| パッケージ | テストだけの依存 | 使っている箇所 | 決めた ADR |
| --- | --- | --- | --- |
| golem-layout | golem-font | `test/NoBreakShapeSpec.hs`。実際のフォントでシェイピングする | [root ADR 0314](../adr/0314-check-no-break-widths-with-harfbuzz.md) の 64 行 |
| golem-lsp | golem-typeset | `test/PositionEnumSpec.hs` の `Golem.Typeset.pagesJson` | root [ADR 0434](../adr/0434-split-evaluation-from-golem-driver.md) の 95 行と 148 行（変えないと決めた） |
| golem-lsp | golem-driver | 宣言だけで、テストのどこからも import していない | 無し |

golem-layout と golem-lsp の golem-typeset は、ADR が意図して残した依存である。
これらの依存は、ライブラリの依存の図には現れないので、図と実際にビルドに要るものが食い違う。
golem-layout のテストは、純粋なパッケージのテストなのに、HarfBuzz と FreeType の C のビルドを要する。
golem-font を sofer に置き換えるときには、golem-layout のテストも作り直しになる。

### テストのためだけにある本体のコード

`src` のうち、テストからしか使われないものを二つの方法で探した。
一つは、モジュールの単位で、`src` のほかのファイルからも実行ファイルからも使われず、テストからだけ使われるものを探す方法である。
もう一つは、注釈に「for tests」「for the tests」と書かれたものを `rg` で探す方法である。
golem-test-support と golem-doc-gen は、パッケージごとテストのためにあると決めたものなので、除いた。

見つかったものは次のとおりである。

- **`Golem.Typeset.Internal`**：golem-typeset のテストが使い、ライブラリがほかに公開しない関数（`composeEnv`、`paraLook`、`emptyAssumed`、`dropCapMetrics`、`openingIndent`、`fitItems` など）を公開するモジュールである。[root ADR 0436](../adr/0436-check-no-break-s1-through-the-product-shaping.md) の 66 行が、テストのための公開のモジュールとして置くと決めた。
- **注釈に「for tests」とある関数**：`golem-typeset/src/Golem/Typeset/Flow.hs` の 738-741 行（`flowLines`）と 4486 行、`golem-typeset/src/Golem/Typeset/Draw.hs` の 85、91、96、100、108、155 行、`golem-typeset/src/Golem/Typeset/FontProvider.hs:53`、`golem-driver/src/Golem/Driver.hs` の 1073、1088、1102、1117 行、`golem-pdf/src/Golem/Pdf/Writer.hs:942`（`structureText`）、`golem-regex/src/Golem/Regex.hs:562`、`golem-plugin/src/Golem/Plugin.hs:255`、`golem-preflight/src/Golem/Preflight/View.hs:15`。

注釈に書かれていないテストのためのコードは、この調べでは見つからない。
モジュールの中の export のうちテストからだけ使われるものも、まだ数えていない。

`structureText` は、golem-pdf の中の `Document`（書き出す前の PDF）を受け取り、golem-pdf が公開していない関数をいくつも使う（`Writer.hs:948-970`）。
golem-typeset の `renderPdfStructure` と golem-driver の `pdfStructure` を通って、テストに届く。
そのため、この関数をテストの側へ移すには、PDF のバイト列から構造木を読み直す関数をテストの側に書く必要がある。
golem-test-support は golem-* に依存しないので、golem-pdf の型を使う関数は置けない。

環境変数 `GOLEM_DEBUG_PLUGIN_FUEL`（`golem-plugin/src/Golem/Plugin.hs:321`）は、仕様書（`docs/specifications.md:10415`）と開発者向けのマニュアルに書かれた機能であり、テストのためのコードではない。

### 使っていない依存の宣言

golem-layout-spec は、`.cabal` のライブラリで golem-pdf に依存すると宣言しているが、`src` にも `test` にも golem-pdf の import は無い。
この宣言のため、golem-layout-spec を作るのに要る golem-* のパッケージが、11 で済むところ 13 になっている。
テストでは、golem-lsp の test-suite が golem-driver を宣言だけしている（前の節の表）。
golem-typeset の test-suite の golem-unicode も、宣言だけである。

### 同じものを表す型

描画の型が、golem-svg と golem-geometry に別々にある。
golem-svg は `Point = (Rational, Rational)`、`FillRule`、`LineCap`、`LineJoin` を持ち（`golem-svg/src/Golem/Svg.hs` の 75、78、81、103 行）、golem-geometry も `Point = (Sp, Sp)`、`FillRule`、`LineCap`、`LineJoin` を持つ（`golem-geometry/src/Golem/Geometry.hs` の 37、60、64、68 行）。
構成子の名前も違う（`CapButt` と `ButtCap` など）。
`Point = (Rational, Rational)` は、`golem-typeset/src/Golem/Typeset/Box.hs:116` にもある。
golem-pdf にも、SVG の図を描くための別の型がある（`golem-pdf/src/Golem/Pdf/Drawing.hs:27-47`）。
`Anchor` という型も、golem-layout（`Japanese.hs:337`）と golem-layout-spec（`LayoutSpec.hs:42`）に一つずつある。

ただし、root [ADR 0437](../adr/0437-paths-and-the-box-model.md) の 73 行は、SVG の図版の表し方（golem-svg の `Segment` と golem-pdf の `PathSeg`）を、図版の座標系と書き出しの桁数を保つために変えないと決めている。
座標の型も、golem-svg は有理数、golem-geometry は sp で、精度が違う。

CMYK から RGB への変換は、golem-html と golem-pdf にも同じ名前の関数があるが、どちらも golem-color の関数を呼ぶだけで、root [ADR 0474](../adr/0474-centralize-color-conversions-with-a-fixed-approximation.md) のとおりにまとまっている。

### golem-typeset への依存の集まりと、大きなモジュール

golem-typeset は、PDF の組版の流れ（ページ分割、回り込み、フレーム）と、PDF への描画と、色や陰影の変換を一つのパッケージに持つ。

手で書いたモジュールで 3000 行を超えるのは、次の三つで、三つのパッケージに一つずつある。

- `golem-typeset/src/Golem/Typeset/Flow.hs`：6339 行
- `golem-project/src/Golem/Project/Style.hs`：5036 行
- `golem-eval/src/Golem/Eval/File.hs`：4326 行

### golem-project から golem-assemble への依存

golem-project は、`style.toml` を読むために、golem-assemble のモジュールを 13 件 import している。
内訳は、参考文献のスタイル（`BibliographyStyle` 4 件、`BibliographyFormats` 2 件、`BibliographyNames` 2 件）、番号の書式（`Formats` 2 件、`ListMarkers` 1 件、`Numbering` 1 件）、`Golem.Assemble` 1 件である。
設定を読むパッケージが、文書を組み立てるパッケージに依存する向きは、逆に見える。
番号の書式と参考文献のスタイルの型を、より根の側（golem-numerals や golem-bibliography）に置けば向きが揃う可能性があるが、確かめていない。

### テストの置き場

golem-evaluate には test-suite が無い。
root [ADR 0434](../adr/0434-split-evaluation-from-golem-driver.md) の 141 行が、golem-evaluate に新しいテストのスイートを作らず、移した関数のテストを golem-driver のテストに残すと決めた。
手で書いた部分（生成したモジュールを除いて約 2200 行）は、golem-driver、golem-lsp、golem-cli のテストを通して確かめている。

golem-driver のテストは 30211 行あり、テストの最も大きな置き場である。
全体を通すテストを置く場所としては筋が通るが、下のパッケージの振る舞いが、そのパッケージのテストではなく golem-driver のテストだけで確かめられていることがある。

## 見直しの案

### 案 1：宣言だけの依存を外す

次の宣言を外す。
どれも使っていない依存なので、本体のコードと ADR の決定に触れない。

- golem-layout-spec のライブラリの golem-pdf。
- golem-lsp の test-suite の golem-driver。
- golem-typeset の test-suite の golem-unicode。

あわせて、「宣言した golem-* の依存は、そのパッケージのソースで使う」を決まりにし、`scripts/ci/test-only-deps.sh` を広げて CI で検査する。

### 案 2：テストだけの golem-* の依存を外す

golem-layout のテストの golem-font と、golem-lsp のテストの golem-typeset を外す。
テストは、ライブラリが両方に依存しているパッケージへ移すか、記録したフィクスチャで確かめる。
golem-layout の実際のフォントのテストは、golem-typeset へ移せる。
golem-lsp の `PositionEnumSpec.hs` は、golem-lsp と golem-typeset の両方にライブラリで依存するパッケージが無いので、移す先が無い。
記録したフィクスチャで確かめる形にするか、テストの目的から見直す必要がある。

この案は、root [ADR 0314](../adr/0314-check-no-break-widths-with-harfbuzz.md) の 64 行と、root [ADR 0434](../adr/0434-split-evaluation-from-golem-driver.md) の 95 行と 148 行の決定を変えるので、それぞれのステータスに記録する。
あわせて、「テストだけの golem-* の依存は、golem-test-support と golem-doc-gen のほかに置かない」を決まりにし、`scripts/ci/test-only-deps.sh` で検査する。
テストのフォントを相対パスで読む root [ADR 0028](../adr/0028-shared-test-support-package.md) の決定は、パッケージの依存を増やさないので、この案では変えない。

### 案 3：テストのための本体のコードを外す

`Golem.Typeset.Internal` と、注釈に「for tests」とある関数を、テストのための公開から外す。
テストは、製品が公開する入り口（PDF のレイアウト、PDF のバイト列、プレーンテキスト）を通して確かめるように書き直す。
`structureText` のように、書き出す前の内部の型を読む関数は、そのままではテストの側に移せない。
PDF のバイト列から構造木を読み直す関数をテストの側に書くか、テストの目的から見直す必要がある。
その関数を golem-test-support に置くなら、golem-pdf の型に頼らずに書く（root [ADR 0087](../adr/0087-test-support-dependencies-and-shared-fixtures.md)）。

root [ADR 0436](../adr/0436-check-no-break-s1-through-the-product-shaping.md) は、製品の組み方と同じ環境でテストすることを理由に `Internal` を置いた。
同じことを公開の入り口で確かめられるかを、関数ごとに ADR で確かめる。
対象が多いので、パッケージごとに分けて行う。

### 案 4：描画と幾何の型を一つにする

golem-svg の `Point`、`FillRule`、`LineCap`、`LineJoin` と golem-geometry の型を、一つにまとめる。
これは root [ADR 0437](../adr/0437-paths-and-the-box-model.md) の 73 行の「変えない」という決定を変える案である。
図版の座標系と書き出しの桁数を、まとめた型でどう保つかが未決事項になる。
数式と TikZ の計画の golem-drawing（描画の結果の型を一つにまとめるパッケージ）と範囲が重なるので、その段 0 の決定と一緒に決めるのがよい。
`Anchor` の二つは、意味が同じかを確かめてから決める。

### 案 5：大きなモジュールを分ける

パッケージを分ける前に、`Flow.hs` を役目ごとのモジュール（ページ分割、回り込み、フレーム、脚注と傍注など）に分ける。
`Style.hs` と `File.hs` も同じである。
モジュールに分けた後で、パッケージのあいだの境目がはっきりすれば、golem-typeset を「流れ」と「描画」に分けるかを検討する。
今の import の件数（golem-layout から 41、golem-pdf から 15）だけでは、パッケージに分けるほどの境目があるとは言えない。

### 案 6：golem-project と golem-assemble の向き

golem-project が golem-assemble に依存する理由を調べ、番号の書式と参考文献のスタイルの型を根の側に移せるかを確かめる。
移せるなら、golem-project の依存の閉包が小さくなる。

### 見直さないもの

小さなパッケージをまとめることは勧めない。
golem-length、golem-color、golem-epub、golem-lint、golem-text、golem-fmt は、それぞれ役目が一つで、依存も少ない。
まとめると、要らない依存がまとめた先の全体に広がる。

## 進め方

案 1 は、ADR の決定に触れず、本体のコードも変えないので、最初に行える。
案 2 と案 3 は、これまでの ADR の決定を変えるので、メンテナーの二つの方針をどこまで既存のコードに当てはめるかを先に決める。
案 3 は、テストを書き直す量が多いので、パッケージごとに分けて行う。
案 4 は、数式と TikZ の計画の段 0 と一緒に決める。
案 5 と案 6 は、調べる量が多いので、それぞれ別の調査の後に ADR にする。
