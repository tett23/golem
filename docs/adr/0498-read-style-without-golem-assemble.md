# ADR 0498: golem-project が golem-assemble に依存せずに設定を読むようにする

Status: accepted-pending

## 文脈

golem-project は、`manifest.toml` と `style.toml` を読み、検査するパッケージである。
golem-assemble は、評価した原稿から文書を組み立てるパッケージである。
今は、設定を読む golem-project が、文書を組み立てる golem-assemble に依存しており、依存の向きが逆に見える（[docs/research/package-structure-review.md](../research/package-structure-review.md)）。
この向きのため、golem-project に依存するパッケージ（golem-layout、golem-layout-spec、golem-preflight など）が、golem-assemble と golem-doc にも届く。

メンテナーは、2026-12-02 に、見直しの案をすべて採ると決めた。
この ADR は、その案 6（golem-project と golem-assemble の向き）を決める。

## 調査した事項

origin/main（[38f9a6e](https://github.com/tett23/golem/commit/38f9a6ec6a155a17f7b51fe55a0b861c589f422f)）で、次のことを確かめた。

### golem-project が使う golem-assemble のもの

golem-project の `src` は、golem-assemble のモジュールを 13 件 import する。
使うものと、その定義が依存するものは次のとおりである。

| golem-assemble のモジュール | golem-project が使うもの | 定義の依存 |
| --- | --- | --- |
| `Golem.Assemble.Formats`（12 行） | 番号の表記と書式 | golem-numerals の `Golem.Numerals.Format` と `Golem.Numerals.Notation` を再 export するだけ |
| `Golem.Assemble.Numbering`（75 行） | `TitlePiece` | base と text だけ |
| `Golem.Assemble`（[Assemble.hs#L113](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-assemble/src/Golem/Assemble.hs#L113)） | `NoteNumbering`（四つの構成子だけの型） | 無し |
| `Golem.Assemble.ListMarkers` の 1-125 行 | `NumberFormat`、`parseNumberFormat`、`parseNumberFormatLegacy` | golem-numerals と golem-syntax の `tshow` |
| `Golem.Assemble.BibliographyStyle`（334 行） | 参考文献のスタイルの型と値 | golem-doc の `LocatorLabel` と `locatorLabelName`（233 行の `bibliographyLocatorNames` だけ） |
| `Golem.Assemble.BibliographyFormats`（158 行） | `parseBibliographyPiece`、`bibliographyPieceFields` | golem-numerals、golem-bibliography の `EntryPart` |
| `Golem.Assemble.BibliographyNames`（256 行） | `parseInitialFormat`、`nameListProblems` | `BibliographyStyle`、golem-numerals、golem-unicode の `graphemeClusters` |

根拠は、golem-project の [Style.hs#L186-L190](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-project/src/Golem/Project/Style.hs#L186-L190)、[Manifest.hs#L63](https://github.com/tett23/golem/blob/38f9a6ec6a155a17f7b51fe55a0b861c589f422f/modules/golem-project/src/Golem/Project/Manifest.hs#L63)、`Bibliography.hs`、`Bibliography/Builtin.hs`、`BibliographyRequirements.hs` の import と、golem-assemble の各モジュールの import である。

`Golem.Assemble.ListMarkers` の 127-168 行（`ListSite`、`listSites`、`listNumberDiagnostics`）は、golem-assemble の `Book` と golem-doc の IR に依存し、golem-project は使わない。

### 移し先

- golem-numerals は、base と text だけに依存する。
- golem-bibliography は、golem-syntax と、golem-* でないライブラリに依存する。`EntryPart` を持つ。
- `scripts/ci/doc-deps.sh` は、golem-bibliography と golem-numerals のライブラリが golem-doc に届かないことを検査する（[root ADR 0173](0173-rc4-refactoring.md) の実装、コミット b5974a6f8）。
  そのため、`BibliographyStyle` を golem-bibliography に移すには、golem-doc の `LocatorLabel` に頼らない形にする必要がある。

### 依存を入れた経緯

golem-project が golem-assemble に依存するようになったのは、[root ADR 0173](0173-rc4-refactoring.md) で golem-doc を分けたときである（コミット b5974a6f8、0173 の 264 行の表）。
それまで golem-project は golem-doc に依存しており、分けたときに golem-doc を golem-assemble に置き換えた。
当時の用途は `NoteNumbering` と `ListMarkers` だけだった（0173 の 130 行）。
この向きを意図して選んだ理由の記述は、見つからなかった。
その後、番号の書式と参考文献のスタイルの import が加わった。

### 影響を受ける import

移すものを、golem-project のほかに import しているパッケージは、golem-driver、golem-epub、golem-evaluate、golem-html、golem-text、golem-typeset である（モジュールごとに 1 から 2 件）。
`Golem.Assemble` は多くのパッケージが import するが、`NoteNumbering` を使う箇所は確かめていない。

## 実装すること

### 番号の書式

次のものを golem-numerals に移す。

- `TitlePiece`（`Golem.Assemble.Numbering` の全体）。
- `NoteNumbering`。
- `Golem.Assemble.ListMarkers` の 1-125 行（番号の書式の型、読み取り、書き出し）。golem-syntax の `tshow` は、golem-numerals の中で同じことをする式に置き換え、golem-numerals の依存を増やさない。

`Golem.Assemble.Formats`（再 export だけのモジュール）は消し、使う箇所は golem-numerals のモジュールを直に import する。
`Golem.Assemble.ListMarkers` には、文書に依存する 127-168 行だけを残す。

### 参考文献のスタイル

`Golem.Assemble.BibliographyStyle`、`Golem.Assemble.BibliographyFormats`、`Golem.Assemble.BibliographyNames` を golem-bibliography に移す。
golem-bibliography は、golem-numerals と golem-unicode に依存するようになる。
`bibliographyLocatorNames` は、golem-doc の `LocatorLabel` から作らずに、golem-bibliography の中で名前の一覧として持つ。
golem-doc の `LocatorLabel` の名前の一覧と、golem-bibliography の一覧が等しいことは、両方に依存する golem-assemble のテストで確かめる。

### 依存と import

ライブラリの依存を次のとおり変える（[root ADR 0493](0493-use-every-declared-golem-dependency.md) の決まりのとおり、使うものだけを宣言する）。

| パッケージ | 外す | 足す |
| --- | --- | --- |
| golem-project | golem-assemble | golem-numerals、golem-bibliography |
| golem-bibliography | 無し | golem-numerals、golem-unicode |
| golem-driver | 無し | golem-numerals |
| golem-epub | 無し | golem-numerals |
| golem-evaluate | 無し | golem-numerals |

golem-driver は `Golem.Assemble.Formats` を、golem-epub と golem-evaluate は `Golem.Assemble.Numbering` を使っており、移した後は golem-numerals を直に import するためである。
golem-html、golem-text、golem-typeset は、すでに golem-numerals に依存する。
移したものを import していたパッケージは、移し先のモジュールを直に import する。
golem-assemble に、移したものを再 export する互換のモジュールは残さない。

テストは次のとおり扱う。

- 移す関数だけを使うテストのファイルは、移し先のパッケージのテストに移す。
- 移さない関数と一緒に使うテストのファイルは、今の場所に残し、import だけを直す。
- golem-project のテストの `BibliographyExamplesSpec.hs` は、移さない `Golem.Assemble.BibliographyRanges` と `Golem.Assemble.BibliographyRecords` と、golem-project の両方を使う。
  golem-project が golem-assemble に依存しなくなると、テストだけの依存になる（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md) に反する）ので、両方をライブラリの閉包に持つ golem-driver の test-suite の golem-driver-output-test に移す。
  このテストが読む素材（`data/bibliography/*.toml` と `test/fixtures/bibliography/`）は golem-project に置いたまま、golem-driver のテストから `../golem-project/` の相対パスで読む（[root ADR 0028](0028-shared-test-support-package.md) のフォントと同じ読み方）。
- golem-project の test-suite の依存から、golem-assemble を外す。

### 文書とステータス

仕様書のパッケージの構成と、モジュールの名前が出る箇所を直す。
採択したら、[root ADR 0173](0173-rc4-refactoring.md) に `{"part":"130 行の表と、パッケージの依存の表の golem-project の行","by":["docs/adr/0498-read-style-without-golem-assemble.md"],"kind":"replace"}` を記録する。

## 実装しないこと

関数と型の振る舞いは変えない（移して、モジュールの名前を変えるだけである）。
golem-assemble の残りの責務と、`ListSite` などの文書に依存する部分は動かさない。
golem-doc の `LocatorLabel` は動かさない。
出力は変えない。

## 不変条件

- I1: golem-project のライブラリの依存の閉包に、golem-assemble と golem-doc が含まれない。
- I2: golem-bibliography と golem-numerals のライブラリの依存の閉包に、golem-doc が含まれない（`scripts/ci/doc-deps.sh` の検査のとおり）。
- I3: golem-bibliography の場所の名前の一覧は、golem-doc の `LocatorLabel` のすべての値の `locatorLabelName` と、同じ順で等しい。
- I4: この ADR の前と後で、すべてのフィクスチャの PDF、HTML、EPUB、プレーンテキストの出力と、`golem check` の diagnostic は同じである。
- I5: 移した関数の既存のテストは、名前を変えずに、移し先か、今の場所か、golem-driver のテストで通る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| golem-project の `plan.json` の閉包 | golem-assemble と golem-doc が無い | I1 |
| golem-bibliography と golem-numerals の閉包 | golem-doc が無い | I2 |
| `LocatorLabel` のすべての値と、golem-bibliography の一覧 | 同じ順で等しい | I3 |
| 既存のフィクスチャとゴールデン | 変わらない | I4 |
| 番号の書式と参考文献のスタイルの既存のテスト | 移し先で通る | I5 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0498 I1 と I2 は、`scripts/ci/doc-deps.sh` を広げて、golem-project の閉包に golem-assemble と golem-doc が無いことも確かめ、その検査のテストを `scripts/ci/test.sh` に足す。
I3 は、golem-assemble のテストに、名前を `root ADR 0498 I3:` で始めるテストを足す。
一覧から一つを消す変異で、このテストが落ちることを、実装のプルリクエストで確かめる。
I4 は、既存のゴールデンと visual のテストが変わらないことで確かめる。
I5 は、移したテストが移し先の test-suite で通ることで確かめる。

## トレードオフ

golem-bibliography の依存が、golem-numerals と golem-unicode の分だけ増える。
どちらも golem-doc に届かないので、[root ADR 0173](0173-rc4-refactoring.md) の分け方は保たれる。

場所の名前の一覧を golem-bibliography と golem-doc に二つ持つことになる。
二つが食い違えば I3 のテストが落ちるので、黙ってずれることはない。

## 参考文献

- [docs/research/package-structure-review.md](../research/package-structure-review.md)
- [root ADR 0173](0173-rc4-refactoring.md)
- [root ADR 0493](0493-use-every-declared-golem-dependency.md)
