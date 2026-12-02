# ADR 0495: テストのためだけの本体のコードを置かない

Status: superseded-pending [{"part":"決まり","by":["docs/adr/0502-allow-the-public-names-that-adrs-decide.md"],"kind":"supplement"},{"part":"製品の関数を公開して確かめ直すもの の ほかの候補","by":["docs/adr/0502-allow-the-public-names-that-adrs-decide.md"],"kind":"supplement"},{"part":"不変条件 の I1","by":["docs/adr/0502-allow-the-public-names-that-adrs-decide.md"],"kind":"supplement"}]

## 文脈

パッケージの分け方を見直したとき（[docs/research/package-structure-review.md](../research/package-structure-review.md)）、本体（`src`）に、テストのためだけの関数やモジュールがあることが分かった。
メンテナーは、2026-12-02 に、テストのために本体のコードを変えるのは筋が悪いと述べ、見直しの案をすべて採ると決めた。
この ADR は、その案 3（テストのための本体のコードを外す）を決める。

メンテナーは、同じ日に、次のことも決めた。

- 製品の経路で使っている関数を、定義したモジュールから公開して、テストから直に呼ぶことは許す。
  禁じるのは、製品の経路に無いコード（テストのための切り替え、誤りの差し込み、テストのための別の入り口、テストの道具）と、テストのために名前を集める窓口のモジュールである。
- 製品の誤りを差し込んで検査が働くかを確かめるテストは、検査を担う製品の関数に、壊れた入力を与えて確かめる。
- 製品の出力に出ない内部の数や切り替えを見るテストは、それを担う製品の関数を公開して、その関数で確かめる。
- テスト用のプラグインを wat から wasm に直す関数は、本体から消し、テストの側で外部の `wat2wasm` を呼ぶ。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、`src` の公開のもののうち、製品の経路から使われず、テストからだけ使われるものと、注釈に「for tests」「for the tests」とあるものを調べた。
調べを受け持ったエージェントが `git grep -w` で使う箇所を数え、精読を受け持ったエージェントが読み直した。

### テストのためだけのもの（製品の経路に無い）

| もの | 場所 | 使うテスト |
| --- | --- | --- |
| `Golem.Typeset.Internal`（名前を集める窓口） | golem-typeset | `NoBreakProductSpec`、`DropCapsSpec`、`OpeningIndentSpec`、`FitCharactersSpec` |
| `emptyAssumed` | `Internal.hs` | `NoBreakProductSpec` |
| `flowLines` | golem-typeset の [Flow.hs#L740](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L740) | golem-driver の `Support.hs`（`verseLines`）と `StylesSpec`、`ParagraphSpec` など |
| `composedTables` | [Flow.hs#L4465](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L4465) | golem-driver の `ForceTableSpec`（[root ADR 0299](0299-force-a-composed-table-without-turning-it-into-a-string.md)） |
| `renderPdfStructure`、`renderPdfLeafTexts`、`pdfStructure`、`pdfLeafTexts` | [Draw.hs#L86-L94](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L86-L94)、golem-driver の [Driver.hs#L1109-L1133](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-driver/src/Golem/Driver.hs#L1109-L1133) | `TaggedPdfSpec`、`NotesSpec`、`NestedFiguresSpec` など（[root ADR 0183](0183-tagged-pdf-and-pdf-a.md)、[root ADR 0227](0227-draw-the-glyphs-of-a-box-in-the-order-of-its-text.md)） |
| `renderPdfWithTree`、`renderPdfWithDests`、`renderPdfAllWith`、`Tamper`、`pdfWithTree`、`pdfWithDests` | [Draw.hs#L99-L151](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L99-L151)、[Driver.hs#L1135-L1165](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-driver/src/Golem/Driver.hs#L1135-L1165) | `TaggedPdfSpec`（G07107、[root ADR 0216](0216-drawn-content-missing-from-the-structure-tree-is-an-error.md)）、`InsideLinksSpec`（G07120、[root ADR 0267](0267-pdf-bookmarks-and-links-inside-the-document.md)） |
| `renderPdfAllReusing`、`layoutPdfWith :: Bool -> ...`（使い回しの切り替え） | [Draw.hs#L158](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L158)、[Flow.hs#L756](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L756) | `ReuseSpec`（[root ADR 0251](0251-reuse-the-compositions-of-unchanged-units-between-fixpoint-rounds.md)） |
| `layoutPdfUnnumbered`（脚注のページごとの番号付けの切り替え） | [Flow.hs#L766-L775](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L766-L775) | `PageNoteNumbersSpec`（[root ADR 0383](0383-page-local-note-numbers.md) I1）、`ReferencesSpec`（[root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md) I5、番号を付ける前の状態を見る） |
| `unmemoisedFontProvider` | [FontProvider.hs#L56](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/FontProvider.hs#L56) | `ShapingMemoSpec`（[root ADR 0253](0253-memoise-run-shaping-and-shorten-the-memo-key.md)） |
| `watToWasm` と C の `golem_wat2wasm` | golem-plugin の [Plugin.hs#L256](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-plugin/src/Golem/Plugin.hs#L256) と `cbits` | golem-plugin、golem-driver、golem-lsp のテストの 11 ファイル |

`structureText`（golem-pdf の [Writer.hs#L948](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L948)）は、製品の `renderPdfAll` が組の値として作るが、製品の `renderPdf` はその値を捨てる（[Draw.hs#L75](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L75)、[#L730-L732](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L730-L732)）。
そのため、`renderPdfStructure` を消すと、`structureText` と、それだけが使う `leafTexts`（[Writer.hs#L988](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L988)）もテストのためだけのものになる。
golem-pdf のテストも `structureText` を使う（`modules/golem-pdf/test/Main.hs` の 889 行と 907 行）。

### 製品の経路にあるもの（公開してテストから呼んでよい）

| もの | 場所 | 使うテスト |
| --- | --- | --- |
| `composeEnv`、`paraLook` | `Flow.hs` | `NoBreakProductSpec`（[root ADR 0436](0436-check-no-break-s1-through-the-product-shaping.md) I1〜I3） |
| `dropCapMetrics` | `Flow.hs` | `DropCapsSpec`（[root ADR 0465](0465-drop-caps.md) I4） |
| `openingIndent`、`Indent` | `Flow.hs` | `OpeningIndentSpec`（[root ADR 0469](0469-opening-indent-in-html-and-epub.md)） |
| `fitItems` | golem-layout の `Japanese.hs` が定義して公開する | `FitCharactersSpec`（[root ADR 0466](0466-fit-characters.md)） |
| `matchesCounting` | golem-regex の [Regex.hs#L563](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-regex/src/Golem/Regex.hs#L563)（`matches` が呼ぶ） | golem-regex のテスト（手順の数の上限） |
| `memoWith` | golem-typeset の `Memo.hs`（シェイピングのメモが使う） | `MemoSpec` |
| `orphanLeaves` | golem-pdf の [Writer.hs#L847](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L847)（G07107 の検査） | golem-pdf のテスト |

`emptyAssumed` と同じ値（`Assumed Map.empty Map.empty Map.empty Map.empty`）は、`Flow.hs` の中に直に四か所書かれている。
そのうち二か所は消す `flowLines` と `composedTables` の中にあり、残るのは 2424 行と 3991 行である。
`Golem.Typeset.Flow` は、golem-typeset の `other-modules` にあり、パッケージの外から import できない。

G07107 の diagnostic（位置、重大度）は、すでに公開している golem-typeset の [Draw.hs#L396-L401](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L396-L401) の `orphanErrors` が、予備の位置、単位の位置の表、孤立した葉の一覧から作る。
golem-driver のテストが、`orphanErrors` を直に呼んで確かめている（`TaggedPdfSpec.hs` の 391-396 行）。
G07120 の検査は [Draw.hs#L637-L641](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L637-L641) が `pdLinks` と目次の項目から作り、行き先の無いリンクが何か所あっても、最初の元の位置に、か所の数を書いた G07120 を一つ返す。
G07120 の検査が使うリンクの行き先の型（`LinkDest`）は golem-layout にあり、golem-pdf は golem-layout に依存しない。

### そのほか

- PDF のバイト列を読む補助（`drawnGlyphs`、`pdfObjects`、`inflateAll`、`toUnicodeEntries`、`extractedText` など）は、golem-driver のテストにある。構造木（`/StructTreeRoot`）を読む補助は、無い。
- golem-test-support は golem-* に依存しない（[root ADR 0087](0087-test-support-dependencies-and-shared-fixtures.md) の 28 行）。
  外部のツールを呼ぶ補助（`Golem.TestSupport.ExternalTool`）は、ツールが無ければテストを SKIP とし、CI が設定する `GOLEM_REQUIRE_EXTERNAL_TOOLS=1` のときは失敗とする。
- 0436 の「製品の環境で確かめる」の節（52 行から）は、`composeEnv` などをテストのための公開のモジュールから export すると決めた（66 行）。
  0465、0466、0469 が、同じモジュールに関数を足した。
- 0251 のテスト設計（84 行）は、使い回しの有無をテストだけが使う `layoutPdfWith` で切り替えると決めた。
  0251 の I2〜I4（二周めに組み直す単位）のテストは、シェイピングの呼び出しを数える書体の提供者で、使い回しを有効にした組みと無効にした組みの回数を比べている（`ReuseSpec.hs` の 77-139 行）。
  使い回しは一つの組みの中の周のあいだのもので、製品はつねに使い回すので、使い回さない製品の組みは無い。
- 脚注の番号の付け方は、`style.toml` で本の通し、ファイルごと、章ごと、ページごとから選べる（`NoteNumbering`）。
- `watToWasm` は、仕様書（`docs/specifications.md:11219`）、開発者向けのマニュアル（`manual-dev/part2/12-purity.gm`）、`scripts/ci/test.sh` の FFI の検査、[root ADR 0235](0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)（マニュアルの WAT の例の検査）、[root ADR 0034](0034-fewer-unsafe-perform-io.md) に出てくる。

## 実装すること

### 決まり

次のことを決まりにする。

- `src` に、製品の経路に無いコードを置かない。
  製品の経路に無いコードとは、テストのための切り替え（引数、フラグ、環境変数）、誤りの差し込み、テストのための別の入り口、テストのための別の実装、テストの道具である。
- テストのために名前を集める窓口のモジュール（`Internal` など）を置かない。
- 製品の経路で使っている関数は、定義したモジュールから公開して、テストから直に呼んでよい。
- golem-test-support と golem-doc-gen は、テストだけが使うパッケージなので、この決まりの対象にしない。

リポジトリの `CLAUDE.md` と、`CONTRIBUTING.md` のテストの節に、この決まりを書く。
仕様書の `Golem.Typeset.Internal` と `emptyAssumed` を書いた段落（`docs/specifications.md` の 7721 行）も直す。

### 製品の関数を公開して確かめ直すもの

- **公開の仕方**：`Golem.Typeset.Flow` と `Golem.Typeset.Fonts`（`loadFonts` と `codeInput` を定義する）を `exposed-modules` に移し、下に挙げる関数を、定義したモジュールから公開する。
  [root ADR 0497](0497-split-flow-style-and-file-by-responsibility.md) で `Flow.hs` を分けた後は、定義した分けたモジュールから公開する。
- **ほかの候補**：上の表のほかにも、`src` で定義と export だけをされ、テストからだけ使われる公開の名前がある（`callFunctionCounted`、`programSize`、`checkPdfX`、`contentStream`、`decodeDocument`、`citeItem`、`figureChecks`、`templateFiles` など。粗い走査で 109 件の候補が出た）。
  I1 の検査を報告だけの形で動かして一覧を作り、パッケージごとのプルリクエストで、次のどれかに分けて直す：製品の経路の関数を呼ぶテストに直して公開をやめる、製品が使っていないなら関数ごと消す、製品の経路で使っているのに検査が見落としたなら検査を直す。
  一覧が空になってから、I1 の検査を CI で落ちる形にする。
- **組版の環境**：`composeEnv` と `paraLook` を、定義したモジュールから公開する。
  `emptyAssumed` を製品の側で定義し、`Flow.hs` に直に書いた残りの二か所をこれに置き換える。
  `NoBreakProductSpec` は、これらを定義したモジュールから import する。
- **ドロップキャップと字下げ**：`dropCapMetrics`、`openingIndent`、`Indent` を、定義したモジュールから公開する。
  `DropCapsSpec` と `OpeningIndentSpec` は、今の入力の表のまま、そこから import する。
- **字取り**：`FitCharactersSpec` は、golem-layout が公開する `fitItems` を golem-layout から import する（golem-typeset のテストは、すでに golem-layout に依存する）。
- **流れと行**：`flowLines` を消す。
  `flowLines` が中で呼んでいる製品の関数（`checkedGeometry`、`loadFonts`、`loadFigures`、`codeInput`、`buildFlow` と、`Built` の欄）を公開し、golem-driver のテストの補助は、それらを組み合わせて、`emptyAssumed` のもとの流れ（`FlowAt`）と行を取る。
- **表**：`composedTables` を消す。
  `composedTables` が中で呼んでいる製品の関数（`composeTable`、`flowEnv`、`flowUnits` と、`Unit` などの引数の型）を公開し、`ForceTableSpec` はそれらを呼ぶ。
- **シェイピングのメモ**：`unmemoisedFontProvider` を消す。
  0253 の I1（メモの有無で結果が同じ）は、製品が使う `memoWith` の今のテスト（`MemoSpec` の「a memoised function gives the values of the function」など）で確かめる。
- **使い回し**：`renderPdfAllReusing` と `layoutPdfWith` の切り替えを消す。
  0251 の I2〜I4 は、数える書体の提供者と製品の `layoutPdf` で、二周めのシェイピングの回数を、無効にした組みとの比ではなく、索引の行と参照の段落の分の絶対の回数として確かめる。
  0251 の I1（使い回しの有無で結果が同じ）は、使い回さない製品の組みが無くなるので、直に比べることをやめる。
  I1 が守ろうとした性質は、I2〜I4 と、何周も組み直すフィクスチャのゴールデン（0251 の 91 行）で支える。
- **脚注のページごとの番号**：`layoutPdfUnnumbered` を消す。
  製品は、ページを組んでから、ページごとに脚注の番号を付け直す。
  この二つの段（番号を付け直す前の組みを作る段と、付け直す段）を、製品が順に呼ぶ関数として公開する。
  0383 の I1（番号を付け直しても、ページ、行の幅、注の行の幅が変わらない）と、[root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md) の I5 の三つ（番号を付ける前の状態）は、この二つの関数で確かめる。

### 検査を担う製品の関数で確かめるもの

`renderPdfWithTree`、`renderPdfWithDests`、`renderPdfAllWith`、`Tamper`、`pdfWithTree`、`pdfWithDests` を消す。

- **G07107**：描いた葉が構造木に無いことの検査は、golem-pdf の `orphanLeaves` のテストで確かめる（今もある）。
  その結果から diagnostic（コード、重大度、位置）を作る `orphanErrors` は、今の golem-driver のテストで確かめ続ける。
- **G07120**：[Draw.hs#L637-L641](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L637-L641) の検査を、リンクの一覧と目次の項目と行き先の一覧から diagnostic の一覧を返す、golem-typeset の名前の付いた関数にして、製品はそれを呼ぶ。
  その関数を公開し、テストで、行き先の無いリンクを与えて確かめる。
- 「エラーがあれば PDF を書かない」は、エラーの種類によらない製品の振る舞いであり、入力から作れるほかのエラーのテストで確かめる。

### PDF のバイト列から確かめるもの

`renderPdfStructure`、`renderPdfLeafTexts`、`pdfStructure`、`pdfLeafTexts` を消す。
製品の `renderPdfAll` の組から、構造木の文字列と葉のテキストを外し、`structureText` と `leafTexts` も消す。
golem-pdf のテストの `structureText` を使う二つは、書き出した PDF のバイト列を、golem-pdf のテストの中で読み直す形に直す。

- **構造木**：golem-driver のテストの補助に、PDF のバイト列から構造木（`/StructTreeRoot` と、その下の要素、言語、代替の文字、ID、属性、葉のテキスト）を読み、今の構造木のゴールデンと同じ形の文字列にする関数を書く。
  構造木のテストは、この補助で確かめる。
- **葉のテキスト（0227 の R1）**：0227 の R1 は、葉ごとに、PDF から取り出した文字と、箱の文字の順の文字列を比べる。
  テストの補助は、PDF のバイト列から、葉（MCID）ごとの文字を、ToUnicode と ActualText から取り出す。
  葉ごとの期待の文字列は、フィクスチャごとのゴールデンとしてコミットし、初めに作るときは、今の `pdfLeafTexts` の箱の文字の順の文字列から作る。
  フィクスチャを変えるか足したときは、期待の文字列を手で確かめて書く。
  PDF の字と、製品の中の箱の字という独立の二つを比べることはできなくなり、R1 は弱まる。

### テスト用のプラグイン

`watToWasm` と C の `golem_wat2wasm` を golem-plugin から消す。
テスト用のプラグインは、テストの側で、`Golem.TestSupport.ExternalTool` を通して、版を固定した `wat2wasm`（WABT）で wasm に直す。
CI の実行機に `wat2wasm` を入れ、版を固定する。
手元に `wat2wasm` が無ければ、プラグインのテストは、`ExternalTool` の今の振る舞いのとおり SKIP になり、飛ばした数がスイートの終わりに出る。
仕様書、開発者向けのマニュアル、`scripts/ci/test.sh` の FFI の検査、マニュアルの WAT の例の検査（0235）を、同じプルリクエストで直す。

### ステータスの記録

採択したら、次のステータスを記録する（`kind` はどれも `replace`、`by` はこの ADR）。

| ADR | `part` |
| --- | --- |
| [root ADR 0436](0436-check-no-break-s1-through-the-product-shaping.md) | `製品の環境で確かめる の Golem.Typeset.Internal` |
| [root ADR 0465](0465-drop-caps.md) | `テストのための公開の dropCapMetrics` |
| [root ADR 0466](0466-fit-characters.md) | `テストのための公開の fitItems` |
| [root ADR 0469](0469-opening-indent-in-html-and-epub.md) | `テストのための公開の openingIndent` |
| [root ADR 0251](0251-reuse-the-compositions-of-unchanged-units-between-fixpoint-rounds.md) | `テスト設計 の layoutPdfWith と I1 のテスト` |
| [root ADR 0383](0383-page-local-note-numbers.md) | `テストのための layoutPdfUnnumbered` |
| [root ADR 0470](0470-bibliography-styles-by-name-and-by-declaration.md) | `I5 のテストの layoutPdfUnnumbered` |
| [root ADR 0253](0253-memoise-run-shaping-and-shorten-the-memo-key.md) | `テストのための unmemoisedFontProvider` |
| [root ADR 0299](0299-force-a-composed-table-without-turning-it-into-a-string.md) | `テストのための composedTables` |
| [root ADR 0183](0183-tagged-pdf-and-pdf-a.md) | `テストのための構造木の文字列` |
| [root ADR 0227](0227-draw-the-glyphs-of-a-box-in-the-order-of-its-text.md) | `テストのための葉のテキスト` |
| [root ADR 0216](0216-drawn-content-missing-from-the-structure-tree-is-an-error.md) | `テストのための誤りの差し込み` |
| [root ADR 0267](0267-pdf-bookmarks-and-links-inside-the-document.md) | `テストのための誤りの差し込み` |
| [root ADR 0235](0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md) | `WAT から wasm への変換` |
| [root ADR 0034](0034-fewer-unsafe-perform-io.md) | `watToWasm` |

## 実装しないこと

製品の振る舞いと出力は変えない。
確かめる性質は、0251 の I1 の直の比べと、0227 の R1 の独立の二つの比べのほかは減らさない（製品の関数のテストか、PDF のバイト列のテストに移す）。
テストのためだけの golem-* の依存は足さない（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）。
`matchesCounting`、`memoWith`、`orphanLeaves` は、製品の経路にあるので変えない。
今ある、パッケージの名前のモジュールが中身を再 export する窓口は、この ADR では変えない。

## 不変条件

- I1: `src` の公開の名前は、どれも、`src` のどこか（定義したモジュールの中の、定義の本体のほかの箇所を含む）か実行ファイルで使われている（golem-test-support と golem-doc-gen を除く）。
- I2: この ADR の前と後で、すべてのフィクスチャの PDF、HTML、EPUB、プレーンテキストの出力と diagnostic は同じである。
- I3: 移したテストは、移す前と同じ入力で、同じ性質を確かめる。
- I4: PDF のバイト列から読み直した構造木の文字列は、コミット済みの構造木のゴールデンと等しい。
- I5: golem-test-support と golem-doc-gen を除く `src` に、名前が `Internal` で終わるモジュールと、ほかのモジュールの名前を集めて再 export するだけのテストのためのモジュールは無い。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 公開しているが `src` のどこでも使われない関数を足したパッケージ | I1 の検査が落ちる | I1 |
| 定義したモジュールの中だけで使う公開の関数 | I1 の検査は通る | I1 |
| 同じ名前の関数が二つのパッケージにある | パッケージごとに数える | I1 |
| 描いた葉の一つが構造木に無い | `orphanLeaves` がその葉を返し、`orphanErrors` が G07107 を一つ返す | I3 |
| 行き先の無いリンクが二つある | G07120 の関数が、最初の元の位置に、2 か所と書いた G07120 を一つ返す | I3 |
| 正しい構造木と行き先 | diagnostic は空 | I3 |
| 本文の段落 100 と索引の印と `[ref ... page]` を持つ本 | 二周めのシェイピングの回数が、索引の行と参照の段落の分だけ | I3 |
| 脚注の番号を本の通しにした組みと、ページごとにした組み | ページの分かれ目が同じ | I3 |
| 既存の構造木のゴールデンの PDF | 読み直した文字列がゴールデンと等しい | I4 |
| 既存のフィクスチャ | 出力は前と同じ | I2 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

I1 と I5 は、`scripts/ci/` に検査を置き、`root ADR 0495 I1`、`I5` を名前に入れたテストを `scripts/ci/test.sh` に足す。
I1 の検査は、各パッケージの公開のモジュールの export の一覧を読み、名前ごとに、同じパッケージの `src` と、そのパッケージに依存するパッケージ（逆向きの閉包）の `src` と実行ファイルに、語として現れるかを数える。
数えるときは、export の一覧の行、型注釈の行、定義の左辺、注釈、再 export だけの行を除く。
検査は名前の語の一致で数えるので、同じ名前の別の関数を使用と数えることがある。
I2 は、既存のゴールデンと visual のテストが変わらないことで確かめる。
I3 と I4 は、移したテストと新しい補助のテストに、元の ADR の番号と `root ADR 0495 I3`、`I4` を名前に入れる。
外す作業はパッケージごとに分け、一つのプルリクエストで一つのパッケージを扱う。

## トレードオフ

構造木を PDF のバイト列から読み直す補助を、テストの側に新しく書く。
この補助が今の `structureText` と同じ文字列を作れるかは、まだ試していない。
作れないところがあれば、ゴールデンを作り直し、その差を実装のプルリクエストに書く。

テスト用のプラグインを作るのに、外部の `wat2wasm` が要るようになる。
今の変換は wasmtime のものなので、WABT の `wat2wasm` が今のテストの WAT（[root ADR 0156](0156-wasmtime-49-0-5.md) の大きな `br_table` など）をすべて通すかは、まだ確かめていない。

製品の関数を公開すると、パッケージの公開の面が広がる。
公開してよいのは製品の経路で使う関数だけなので、テストのためだけの関数が混ざることは無い。

## 参考文献

- [docs/research/package-structure-review.md](../research/package-structure-review.md)
- [root ADR 0087](0087-test-support-dependencies-and-shared-fixtures.md)
- [root ADR 0436](0436-check-no-break-s1-through-the-product-shaping.md)
- [root ADR 0494](0494-no-golem-dependency-only-in-tests.md)
