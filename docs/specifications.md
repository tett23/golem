# Golem 仕様書

Golem は CLI で動作する統合組版システムである。
原稿とレイアウトの両方をプレーンテキストで表現し、書籍の組版にバージョン管理と CI/CD を持ち込む。
実装言語は Haskell とする。

この文書は、Golem の今の振る舞いを定める。
目的、ユーザーに強いるワークフロー、意図的に採用しなかったもの、設計原則、モジュール構成に続けて、原稿の読み方、`style.toml` などの設定、各出力の中身、CLI、配布とリリースの手順、CI の検査まで、使い手とコントリビューターから見える振る舞いを書く。
この文書には今の振る舞いだけを書き、どのバージョンで何を扱うかの予定は [docs/roadmap.md](roadmap.md) に書く。
原稿の記法の定義と、モジュールの内部の設計は、この文書ではなく次の文書に置く。

- 言語仕様：`markup.md`
- 各モジュールの仕様書：`docs/<モジュール名>/specifications.md`
- 各モジュールの設計決定と実装ステップ：同じディレクトリの `adr/` に、連番の ADR として置く
- 特定のモジュールに属さない横断的な決定：`docs/adr/`

CI の `adr` ジョブは SHA で固定した adr-guard v0.14.0 を使う（[ADR 0680](adr/0680-update-adr-guard-to-v0.14.0.md)）。

ADR と記録には、次の決まりがある。

- ADR はコミット後、ステータスの行と、リンクを付ける、外す、リンク先を変えるだけの変更を除いて変更しない（[docs/adr/0032](adr/0032-update-adr-guard-to-v0.8.2.md)）。
- ADR は、行頭が `Status:` のステータスの行をちょうど一つ持つ（[docs/adr/0011](adr/0011-update-adr-guard-to-v0.8.0.md)、[docs/adr/0387](adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md)）。
- ステータスの行は `Status: <トークン>` の形で、トークンは `proposed`、`accepted-pending`、`accepted`、`rejected`、`discarded`、`deprecated`、`superseded [<変更の JSON 配列>]`、`superseded-pending [<変更の JSON 配列>]` のいずれかである（[docs/adr/0387](adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md)）。
- 新しい ADR は `Status: proposed` でコミットする。pre-commit と CI の `adr` ジョブは、ステータスの状態遷移を検査し、許されない遷移を拒否する（[docs/adr/0387](adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md)）。
- 同じディレクトリの ADR に同じ番号を付けない（[docs/adr/0194](adr/0194-update-adr-guard-to-v0.10.0.md)）。
- 監査の記録（`docs/audit/`、`docs/audits/`）と性能計測の記録（`docs/benchmarks/`、`docs/benchmark/`）も、コミット後は変更しない（[docs/adr/0011](adr/0011-update-adr-guard-to-v0.8.0.md)、[docs/adr/0012](adr/0012-update-adr-guard-to-v0.8.1.md)）。

以後の ADR が最大常駐を条件にするときは、[ヒープの測定手順](heap-measurement.md) に従う（[Golem ADR 0306](adr/0306-measure-the-residency-of-forcing-a-table-by-heap-profiles.md)）。
測定結果はコミット後に変えない記録とし、共通の手順は `docs/heap-measurement.md` に置く。

## 目的

Golem が目指すのは、CLI で動き CI/CD に載る InDesign である。
LaTeX の再実装ではない。
InDesign の本質は、内容とレイアウトが分離され、レイアウトが第一級の対象として操作、再利用、バージョン管理できることにある。
Golem はこの性質をプレーンテキストの上で実現する。

### 解決する問題

既存の三つの手段は、それぞれ次の問題を抱える。

- **Markdown**：フローレイアウト用であり、書籍組版に必要な語彙（ページ、フレーム、ルビ、禁則、改ページ制約）を持たない。
- **TeX / LaTeX**：テキスト置換マクロの上に構築されており、エラー位置の崩壊と場当たりなエスケープ規則を構造的に抱える。
- **InDesign**：GUI 操作の産物であり、同じ入力から同じ出力が再現される保証がなく、CI に載らない。

### 成果物

同一の原稿から次の四つを生成する。

- 商業入稿に耐える印刷用 PDF（PDF/X-4、ISO 15930-7:2010）。`--target pdf-screen` で選んだときだけ、同じ組版から画面で読むための PDF も作る（「画面で読む PDF」の節）
- EPUB
- HTML
- プレーンテキスト（縦書きと横書きの二変種。横書きはブログ等への転載用）

これらは完全に同じ見た目にはならないし、それを目指さない。
かわりに次の**媒体契約**を不変条件として固定する。

- 意味内容は全媒体で同一とする。
- 提示と、ページという概念に由来する派生物（ページ番号、柱[^running-head]、脚注の配置、相互参照の実現形）は媒体ごとに分岐する。

### 出力形式と対応範囲

Golem が今書き出す出力形式と、その選び方、根拠の ADR、確かめている範囲は、次の表のとおりである（[root ADR 0684](adr/0684-publication-output-formats.md)）。
表は、出力ターゲットと、同じターゲットで書く規格への適合宣言を、一つの行に一つずつ挙げる。
一つの PDF が複数の適合宣言を含められるので、行の数は書き出すファイルの数と一致しない。
選び方の列が書く適合宣言と、自動で確かめる範囲と、手で確かめる事項は、列を分けて書く。
手で確かめる事項の列には、まだ人が実機で確かめていない事項を書き、残る事項が無ければ「なし」と書く。
宣言を書いても、宣言した規格へのすべての点での適合を保証するわけではない。

| 形式 | 選び方 | 根拠 | 自動で確かめる範囲 | 手で確かめる事項 |
| --- | --- | --- | --- | --- |
| PDF 1.6 | `--target pdf`（`--target` を省いたビルドにも含む）。`style.toml` の `[color]` に `intent` が無ければ、出力インテントも適合宣言も書かない | [golem-pdf ADR 0002](golem-pdf/adr/0002-pdf-x-4.md)、[golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md) | テストがヘッダーの `%PDF-1.6` と、出力インテントが無いことを確かめる | なし |
| PDF/X-4 | `pdf` のターゲットに、`style.toml` の `[color]` の `intent` を書く（「PDF/X-4 と出力インテント」の節） | [golem-pdf ADR 0002](golem-pdf/adr/0002-pdf-x-4.md)、[golem-pdf ADR 0016](golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md) | golem-pdf の検査が、出力しうる要素について ISO 15930-7:2010 の要件を確かめる | なし |
| PDF/A-2a | `[targets.pdf]` の `pdfa = "2a"`。`intent` が要る（「PDF/A と PDF/UA の宣言」の節） | [root ADR 0183](adr/0183-tagged-pdf-and-pdf-a.md) | CI の `verapdf` ジョブが veraPDF で PDF/A-2a として検証する | なし |
| PDF/UA-1 | `[targets.pdf]` か `[targets.pdf-screen]` の `pdfua = "1"`。`intent` は要らない | [root ADR 0183](adr/0183-tagged-pdf-and-pdf-a.md)、[root ADR 0431](adr/0431-plain-pdf-1-7-target.md) | CI の `verapdf` ジョブが veraPDF で PDF/UA-1 として検証する | 支援技術での読み上げ（[ロードマップ](roadmap.md#手で確かめる項目) の「タグ付き PDF の読み上げ」） |
| PDF 1.7 | `--target pdf-screen`（「画面で読む PDF」の節） | [root ADR 0431](adr/0431-plain-pdf-1-7-target.md) | テストがヘッダーの `%PDF-1.7` と、出力インテントが無いことを確かめる | 閲覧ソフトでの見え方（[ロードマップ](roadmap.md#手で確かめる項目) の「画面で読む PDF の見え方」） |
| PDF 2.0 | `[targets.pdf]` か `[targets.pdf-screen]` の `pdf-version = "2.0"`（「PDF 2.0」の節） | [root ADR 0686](adr/0686-select-pdf-2-0-output.md) | テストがヘッダーの `%PDF-2.0` と、組版が既定の版と同じことを確かめる | なし |
| EPUB 3.3 | `--target epub`。EPUB の版を選ぶ指定は無い | [golem-epub ADR 0001](golem-epub/adr/0001-epub-packaging.md)、[root ADR 0361](adr/0361-epub-byte-determinism.md)、[root ADR 0421](adr/0421-epub-determinism-per-version-and-fonts-outside-the-project.md) | CI が epubcheck で検証し、決定性の検査が同じ入力から同じバイト列を得ることを確かめる | 読書環境での見え方（[ロードマップ](roadmap.md#手で確かめる項目) の「EPUB の読書環境での見え方」） |
| HTML | `--target html` | [golem-html ADR 0001](golem-html/adr/0001-xhtml-serializer.md)、[root ADR 0432](adr/0432-write-the-html-target-in-the-html-syntax.md) | ブラウザーの検査（`.github/workflows/browser.yml`）が HTML として読めることを確かめる | なし |
| プレーンテキスト | `--target text`。縦書きと横書きの変種は `[targets.text]` の `variants` で選ぶ | [golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md) | テストが変種ごとの出力を確かめる | なし |

EPUB のパッケージ文書には、EPUB 3.3 の規定どおり `version="3.0"` と書く。
この値は EPUB 3.0 向けの出力を意味しない。

表の行は、採択した ADR だけを根拠にする。
採択した ADR とは、ステータスが `accepted`、`accepted-pending`、`superseded [...]`、`superseded-pending [...]` の ADR である。
提案だけがある形式と、出力の処理がまだ無い形式は、表に載せず、[ロードマップ](roadmap.md) に書く。
根拠の ADR の実装が残る形式では、手で確かめる事項の列を「なし」にせず、残る確かめを書く。
CI の `changes` ジョブは、`scripts/ci/output-formats.sh` でこの表を検査する。
根拠の列が ADR へのリンクを持たない行、リンク先の ADR が無いか採択されていない行、実装の残る ADR を根拠にしながら手で確かめる事項が「なし」の行があると、検査は失敗する。

### PDF/X-4 と出力インテント

Golem は、出力しうる要素について ISO 15930-7:2010 の要件を検査する。
プリフライトは書き出す前の PDF のオブジェクトを検査し、CI は書き出した PDF の構造を qpdf で確かめ、同じ規則で検査する（[golem-pdf ADR 0016](golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md)）。
入稿前の最終確認は商用のプリフライトで行う。

golem-pdf は、プリフライトとは別に、完成した PDF のバイト列をファイルの要件のすべてに照らす検査器を持つ（[golem-pdf ADR 0017](golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md)）。
プリフライトは、Golem が書く PDF の回帰を組版の中で検査し、違反と未検査だけを報告する。
一方、検査器は、ほかのアプリケーションが書いた PDF も対象にし、規則の台帳の規則ごとに適合、違反、非該当、判定不能のどれかを決め、不適合、判定不能、ファイルの要件に適合のどれかを結論にする。
二つは同じ規則の実装を使い、プリフライトの未検査は検査器の判定不能に当たる。
検査器は、台帳を ADR で固定するまでコマンドを持たない。
規則の台帳と判定の仕方は、[golem-pdf の仕様](golem-pdf/specifications.md#pdfx-4-のファイルの要件の検査器) に記す。

PDF に PDF/X-4 の出力インテント[^intent]を書くのは、`style.toml` の `[color]` に `intent`（ICC プロファイルのパス）があるときだけである（[golem-pdf ADR 0002](golem-pdf/adr/0002-pdf-x-4.md)、[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。
`intent` があるときは、次の三つを書く。

- **カタログの `OutputIntents`**：`S` を `GTS_PDFX` とした辞書を置く（PDF/A では二つめを足す。次の「PDF/A と PDF/UA の宣言」）。
  `DestOutputProfile` には、`intent` のファイルのバイト列を、`N` を 4 としたストリームとして埋め込む。
  `OutputConditionIdentifier` は、`intent` のパスが `JapanColor2001Coated` を含めば `JC200103`、含まなければファイル名から拡張子を除いたものとする。
  この識別子を、ここでは印刷条件の識別子と呼ぶ。
  出力インテントには、印刷条件の識別子に応じて、次の表の `RegistryName`、`OutputCondition`、`Info` も書く（[golem-pdf ADR 0018](golem-pdf/adr/0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)）。

  | 印刷条件 | `RegistryName` | `OutputCondition` | `Info` |
  | --- | --- | --- | --- |
  | ICC の登録簿にある（`JC200103` だけ） | `http://www.color.org` | `Japan Color 2001 Coated` | 書かない |
  | 登録簿に無い（ほかのすべて） | 書かない | 印刷条件の識別子 | 印刷条件の識別子 |

  `OutputConditionIdentifier`、`OutputCondition`、`Info` は、PDF のテキスト文字列で書く。
  印字できる ASCII の文字だけなら PDFDocEncoding のリテラル文字列、それ以外の文字を含めば BOM を付けた UTF-16BE の 16 進文字列である。
- **カタログの `Metadata`**：XMP のメタデータのストリームである。
  `pdfxid:GTS_PDFXVersion` を `PDF/X-4`、`pdf:Trapped` を `False` とし、題名、関係者の名前、日時、文書 ID とインスタンス ID、Producer を書く（[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)、[golem-pdf ADR 0005](golem-pdf/adr/0005-producer.md)）。
- **文書情報辞書の `Trapped` と `GTS_PDFXVersion`**：`Trapped` を `False`、`GTS_PDFXVersion` を `PDF/X-4` とする。

`intent` がないときは、この三つをどれも書かない。
その PDF は PDF/X-4 の要件を満たさないので、`golem preflight` の `pdf-x` の検査は、欠けた要件を一つずつ並べず、出力インテントがないことの G09014 を一つだけ出す（「golem preflight」の節）。
`intent` のファイルがないときは G08006 のエラーとし、PDF を書かない（「style.toml」の節、[golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)）。

`intent` があるときは、PDF/X-4 の要件のために、次の二つの診断をエラーとし、PDF を書かない（[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）。

- フォントにない字の G08100 は、dev でもエラーとする（「フォントにない字」の節）。
- フォントの `W`、`W2`、`DW2` に書く寸法（グリフの送り、縦の送り、縦の原点の 1000/unitsPerEm 倍）が有限の小数にならないときは、G08134 とする。この G08134 は `--force-print G08134` で通せて、そのときは次の `intent` が無いときと同じ値を書く（「[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)」の節）。`intent` が無いときは、その値を小数点以下 6 桁に丸めて書く。

フォントの埋め込みの形と、書く寸法の求め方は、[golem-pdf の仕様書](golem-pdf/specifications.md) の「フォントの埋め込み」の節にある。
名前キーの CFF は、どの PDF でも CID キーの CFF に直して埋め込み、使う字のグリフの seac の部品がフォントに無いときは G08115 のエラーとする（[golem-pdf ADR 0020](golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md)）。

`pdf` のターゲットの PDF では、各ページの `TrimBox` と `BleedBox` とフォントの埋め込みを `intent` の有無によらず書く。
版を指定しない `pdf` では、版を 1.6 とし、文書情報辞書に `Title`、日時、`Producer` を書く。
画面で読むための `pdf-screen` のターゲットは、`intent` があっても出力インテントを書かず、既定の版を 1.7 とする（「画面で読む PDF」の節）。

Golem が内蔵する sRGB の ICC プロファイルは、ヘッダーの版を v4.2 とする（[golem-pdf ADR 0018](golem-pdf/adr/0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)）。
このプロファイルは、プロファイルの無い RGB の画像、PDF の図版の DeviceRGB、SVG の図版に付ける（「色」の節）。
ISO 15930-7:2010 は、印刷に使う ICC プロファイルに ISO 15076-1:2005（ICC v4.2）までの版を求める。
利用者が渡した ICC プロファイル（`intent` と、画像に埋め込まれたもの）は、版を変えずに埋め込む。
その版が v4.2 より新しければ、`golem preflight` が G09014 で知らせる。

### PDF の題と言語

すべての PDF のカタログに、`manifest.toml` の `[metadata]` の `language` を `/Lang` として書き、`/ViewerPreferences << /DisplayDocTitle true >>` を書く（[docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)）。
閲覧ソフトは、ファイルの名前の代わりに題を表示する。
どちらも閲覧と読み上げにだけ働き、印刷の結果は変えない。

### タグ付き PDF

すべての PDF をタグ付き PDF にする（[docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)）。
カタログに `/MarkInfo << /Marked true >>` と `/StructTreeRoot` を書く。
ページの内容はすべて、構造の要素の印付きの内容（`/<型> << /MCID n >> BDC` と `EMC`）か、アーティファクト（`/Artifact << /Type /Pagination >>` か `/Layout`）にする。

MCID は、ページごとに 0 から内容のストリームの順に振る。
一つの葉が二つのページに分かれれば、ページごとに別の MCID になり、構造の要素の子は `/Pg` を持つ `MCR` になる。
`StructTreeRoot` は、`ParentTree`（ページの `StructParents` の番号から、MCID ごとの構造の要素を引く数の木）、`ParentTreeNextKey`、`Note` の `ID` を引く `IDTree` を持つ。
構造の要素のオブジェクトは、今のオブジェクトの並びの後、文書情報辞書の前に、構造の木の前順で振る。

構造の木は、意味論 IR から、ISO 32000-1 の標準の構造の型だけで作る。
標準でない型を使わないので、`RoleMap` は書かない。
IR の要素は、次の構造の要素にする。

| IR の要素 | 構造の要素 |
| --- | --- |
| 文書の全体 | `Document`。縦組みの本は、属性 `/A << /O /Layout /WritingMode /TbRl >>` を持つ |
| 段落 | `P`。行を保つ段落スタイルの段落も一つの `P` |
| 引用 | `BlockQuote`、その段落ごとの `P`（[root ADR 0696](adr/0696-typeset-quoted-and-fenced-prose.md)） |
| 見出し（段 n） | `Hn`。見出しの番号と題を含む |
| 箇条書き、番号付きの箇条書き | `L`（`/A << /O /List /ListNumbering /Disc >>`、番号付きは `/Decimal`）、項目は `LI`、行頭の記号と番号は `Lbl`、項目のブロックは `LBody` |
| 定義リスト | `L`（`/ListNumbering /None`）、組は `LI`、用語は `Lbl`、説明のブロックは `LBody` |
| 表 | `Table`、行は `TR`、見出しの行のセルは `TH`（`/A << /O /Table /Scope /Column >>`）、ほかのセルは `TD`。キャプション（表番号を含む）は `Caption` で、`[tables]` の `caption-position` が `"above"` なら最初の子、`"below"` なら最後の子とし、読む順を組んだ順に合わせる（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)） |
| コードブロック | `Div`。キャプション（リスト番号を含む）は `Caption`、ファイル名と、コードの一行ずつ（折り返した行を含む）は `P` の中の `Code` |
| 可視の区切り | `Div`。約物の文字はその葉に置き、罫線は `Layout` のアーティファクトにする（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)） |
| 図版 | `Div` の中に、`Figure` とキャプションの `Caption`。`Figure` は `/Alt` に `alt` を、`/A << /O /Layout /BBox [...] /Placement /Block >>` に最初に描いたページの矩形を持つ |
| 目次（`@toc`） | `TOC`、項目は `TOCI`。`TOCI` の中の `Reference` の中に見出しへの `Link` を置き、`Link` が項目の題と番号とページ番号を含む（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)） |
| 索引（`@index`） | `Index`、見出しの文字と項目の行は `P`。ページ番号は、項目の行の `P` の中の `Reference` の中の `Link`（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)） |
| 参考文献（`@bibliography`） | `L`（`/ListNumbering /None`）、項目は `LI`、番号は `Lbl`、項目の文は `LBody` の中の `BibEntry` |
| プラグインのチャネルの一覧 | `Div`、項目は `P` |
| ルビ（読みのあるまとまり一つ。熟語をグループに組み直した場合はグループ全体） | `Ruby`、親文字は `RB`、読みは `RT`。親文字の中の `[ref-number]` と `[ref-title]` は、`RB` の中に原稿の順に並ぶ `Reference` で、その参照の文字だけを持つ（文字は相互参照の行と同じく、その中の `Link` に入る）。参照の前後の親文字の字は `RB` の直下に残り、読みは `Reference` に入らない（[ADR 0360](adr/0360-ruby-base-references.md)） |
| 脚注、傍注、章末の注 | 本文の注の印は `Reference`、その直後に `Note`。`Note` は `ID`（`note-1` から文書の順）、注の側の印の `Lbl`、注の本文の段落ごとの `P` を持つ。脚注と章末の注では、本文の印は `Reference` の中の注の本文への `Link`、注の側の印は `Lbl` の中の本文の印への `Link` である（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)） |
| 相互参照（`[ref-number]`、`[ref-title]`、`[ref-page]`）、引用の印（`[cite]`） | `Reference`（[docs/adr/0215](adr/0215-ref-number-and-ref-title-as-reference.md)）。相互参照の文字と、`@bibliography` のある本の引用の文献ごとの番号は、その中の `Link`（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)） |
| 外部のリンク（`[link]`、[docs/adr/0182](adr/0182-external-links.md)） | `Link`。リンクの文字と、行ごとのリンクの注釈の `OBJR` を持つ |
| 言語の区間（`[lang]`、[docs/adr/0187](adr/0187-inline-language-switch.md)） | `/Lang` を持つ `Span`。`@lang` を付けたブロックは、その要素が `/Lang` を持つ |
| 下線と打ち消し線を引いた範囲（線の基準の文字スタイルの適用、[ADR 0270](adr/0270-underline-and-strikethrough.md)） | 属性 `/A << /O /Layout /TextDecorationType /Underline >>`（打ち消し線では `/LineThrough`）を持つ `Span`。両方を引いた範囲は、下線の `Span` の中に打ち消し線の `Span` を置く。縦組みの傍線も `/Underline` とする |
| 文字スタイル `code`（と、それに行き着く文字スタイル） | `Code` |
| ほかの文字スタイル、色、圏点の親文字、縦中横、数 | 親の構造の要素の中身のまま |

PDF/X-4 では、上表の `Link` は文字を保持する `Span` になり、注釈への参照を持たない（[ADR 0350](adr/0350-omit-page-link-annotations-from-pdf-x-4.md)）。

表の対応には、次の補いがある。

- 隣り合うルビの組は、組の各ルビを一つの `Ruby` にする（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
- 読みを振らない字はルビの外に書くので `Ruby` を作らず、その中の `[ref-number]` と `[ref-title]` は、本文の中の参照と同じく、`Reference` の中の `Link` になる。その `Reference` は `Ruby` の中に置かず、字が入る親の構造の要素の中に、原稿の順に置く。リンクの矩形は、その参照の字を描いた位置から求める（[ADR 0393](adr/0393-references-in-ruby-segments-without-readings.md)）。
- `RP` は使わない。
- 章末の注の `Note` も、本文の注の印の直後に置く。
- プラグインと `.gm` の関数が返したブロックも、同じ対応で構造の要素にする。

読む順は、構造の木で決まる。
構造の木の順は IR の順であり、読む順は構造の木の順である。
葉と葉のあいだの、内容のストリームに描く順は変えない。
一つの葉の中の字形は、原稿の字の順に内容のストリームに描く。
書体が変わるたびに字形の連なりを分ける（[ADR 0227](adr/0227-draw-the-glyphs-of-a-box-in-the-order-of-its-text.md)）。
書体と合成の太字と斜体と回す字形かどうかが同じ字形が続けば、一つの連なりにまとめる。

構造の要素にしないものは、アーティファクトにする。

| 描くもの | 種類 |
| --- | --- |
| 柱、ノンブル、隠しノンブル、トンボ | `Pagination` |
| ページをまたいだ表の二ページめからの見出しの行 | `Pagination`。最初の見出しの行だけを `TH` にする |
| ページをまたいだコードブロックの続きの表示 | `Pagination` |
| 罫（段落と見出しの罫、表の罫、注と可視の区切りの線）、コードの背景と枠、強調と差分の帯、行の中のコードの背景 | `Layout` |
| コードの行番号と折り返した印、目次の項目のリーダー、圏点の印、章末の注の一覧の見出し | `Layout` |

`Pagination` には `/Subtype` を書かない。

描いた印付きの内容は、どれも構造の木の葉である（[docs/adr/0216](adr/0216-drawn-content-missing-from-the-structure-tree-is-an-error.md)）。
すべてのページを描いた後、PDF を書く前に、描いた葉のうち構造の木にないもの（孤立した葉）を調べる。
孤立した葉が一つでもあれば、PDF ごとに一つの G07107 のエラーを出し、PDF を書かない。
孤立した葉は Golem の誤りでしかできず、dev と prod、`pdfa` と `pdfua` の宣言によらずエラーとする。
`--force-print G07107` で通したときは、孤立した葉を、描いた順に `Document` の最後の `P` にする（「[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)」の節）。
位置は、最初に描いた孤立した葉の原稿の位置（本文の葉はそのブロック、脚注と傍注の葉はその注）で、引けないときは `manifest.toml` の先頭である。

リンクの注釈は、`/StructParent` と、プレーンテキストのリンクの書き方の文字（散文スロットを書いたリンクは `表示の文字（URL）`、省いたリンクは URL）の `/Contents` を持つ。
文書の中のリンクの注釈の `/Contents` は、リンクの元の描いた文字である。
目次の項目では、番号、区切り、題、ページ番号の文字を並べたもので、リーダーを含めない（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。
行をまたぐリンクも一つの `Link` になり、行ごとの注釈の `OBJR` を行の順に持つ。
文書の中のリンクの `Link` の親は、`Reference` か、`Note` の `Lbl` である。
注釈のあるページの辞書は `/Tabs /S` を持つ。
しおりは構造の木の外にあり、構造の木を変えない。

取り込んだ PDF の図版は、`Figure` の印付きの内容の中に、ページの中身の Form として描く。
取り込んだ PDF の図版の内容のストリームからは、アーティファクトの印付きの内容と、`MCID` を持つ印付きの内容の、印の演算子（`BMC`、`BDC`、`EMC`）を取り除く。
中の内容は残すので、図版の見た目は変わらない。

### PDF/A と PDF/UA の宣言

`manifest.toml` の `[targets.pdf]` の `pdfa` と `pdfua` で、PDF/A-2a（ISO 19005-2）と PDF/UA-1（ISO 14289-1）を宣言する（[docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)）。

```toml
[targets.pdf]
pdfa = "2a"
pdfua = "1"
```

`pdfa` に書ける値は `"2a"` だけ、`pdfua` に書ける値は `"1"` だけである。
文字列でない値と、`pdfa` のほかの値は G03137、`pdfua` のほかの値は G03001 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
二つは別々に書ける。

二つの宣言は、出力インテントの要否が違う。
PDF/A は PDF/X-4 の上にだけ書くので、`pdfa` には `style.toml` の `[color]` の `intent` が要る。
ないときは G03113 とし、PDF を書かない。
`pdfua` だけを書いた本は、出力インテントを要しない。

宣言した本は、PDF を組む前に次のことを検査し、どれもエラーとして PDF を書かない。
HTML、EPUB、プレーンテキストは書く。
dev と prod の両方で同じである。

- すべてのターゲットと `check` で、マニフェストの `language` が言語のタグの形に合わなければ、値の位置に G03119 を出す。通った値の綴りは出力に保つ（[Golem ADR 0324](adr/0324-manifest-language-form.md)）。
  形だけを調べ、登録簿は調べない。
- `pdfua` を書いた本で、最初の見出しが 1 の段でないか、見出しが前の見出しより二つ以上深ければ G07103 とする。
  浅くなる向きには、いくつ段を戻ってもよい。
- `pdfa` を書いた本で、PDF に描く字が Unicode の私用領域の字に対応づけられれば G07104 とする。

`pdfa = "2a"` の PDF には、PDF/X-4 の PDF に次のものを足す。

- カタログの `OutputIntents` の二つめに、`S` を `GTS_PDFA1` とした出力インテントを置く。
  `DestOutputProfile`、`OutputConditionIdentifier`、`RegistryName`、`OutputCondition`、`Info` は、`GTS_PDFX` の出力インテントと同じにする（[golem-pdf ADR 0018](golem-pdf/adr/0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)）。
- XMP に `pdfaid:part`（`2`）と `pdfaid:conformance`（`A`）を書き、PDF/A が定義しない `pdf:Trapped` と `pdfxid:GTS_PDFXVersion` を、PDF/A の拡張スキーマ（`pdfaExtension:schemas`）で定義する。
  値の型は `Text`、分類は `internal` である。

`pdfua = "1"` の PDF には、XMP に `pdfuaid:part`（`1`）を書く。
`pdfa` もある PDF では、`pdfuaid:part` も拡張スキーマで定義する。
`intent` のない PDF にも、`pdfua` があれば XMP（題名、日時、文書 ID とインスタンス ID、Producer）を書く。

インスタンス ID は入力全体のハッシュから作るので、宣言を変えればインスタンス ID も変わる。
文書 ID はマニフェストの `id` から作るので、宣言によらない（「識別子」の節）。
`pdf` のターゲットの PDF の版（1.6）、フォント、色、画像の書き方は、宣言によらない。

宣言した PDF の要件のうち、Golem が検査するものは限られる。
`golem preflight` の G09014 は、PDF/A-2a の PDF にも PDF/X-4 の要件を検査する。
PDF/A と PDF/UA の要件を Golem の中で一般に検査することはしない。

PDF/A と PDF/UA への適合は、CI の `verapdf` ジョブが確かめる。
`verapdf` ジョブは、宣言した本の PDF を veraPDF で PDF/A-2a と PDF/UA-1 として検証する。
`ci` ジョブはこのジョブも待つので、適合しない PDF を組む変更はマージできない。

検証する PDF は、`build-outputs` の x86-64 の `outputs` のランナーが組む。
このランナーは、蟹工船、The Tempest、figures、言語を切り替える `languages`（[ADR 0187](adr/0187-inline-language-switch.md)）の fixture と、構造の要素をすべて含む `conformance` の fixture（横組みと縦組みの二通り）の写しに、検証用の出力インテントと `pdfa = "2a"`、`pdfua = "1"` を足して組み（`scripts/ci/conformance-pdfs.sh`）、成果物 `conformance-pdfs` として上げる。
出力インテントには、`scripts/ci/testdata/conformance/golem-test-cmyk.icc`（Golem のために作った小さな CMYK のプロファイル）を使う。
`style.toml` に `intent` がある本では、写しの `intent` をこのプロファイルに替える。

`verapdf` ジョブは、veraPDF を、版を固定した nixpkgs から Nix で取得し、ストアのパスが `ci.yml` の `VERAPDF_STORE_PATH` と違えば検証の前に失敗する。
`scripts/ci/verapdf.sh` は、まずタグのない PDF（`scripts/ci/testdata/verapdf/untagged.pdf`）が PDF/UA-1 に適合しないことを確かめ、次にすべての PDF を `-f 2a` と `-f ua1` で検証し、どれかが適合しなければ、その PDF と規則の番号を書いて失敗する。

画面で読む PDF（次の「画面で読む PDF」の節）も、PDF/UA-1 への適合を同じジョブで確かめる（[root ADR 0431](adr/0431-plain-pdf-1-7-target.md)）。
`conformance-pdfs.sh` は、`conformance` の fixture の横組みと縦組みの写しに `[targets.pdf-screen]` の `pdfua = "1"` を足して `--target pdf-screen` で組み、出力先のディレクトリの `screen/` に置く。
`verapdf.sh` は、`screen/` の PDF を `-f ua1` だけで検証する。
画面で読む PDF は PDF/A を宣言しないので、`-f 2a` では検証しない。

### PDF 2.0

`manifest.toml` の `[targets.pdf]` と `[targets.pdf-screen]` で、`pdf-version = "2.0"` を出力ごとに選べる（[root ADR 0686](adr/0686-select-pdf-2-0-output.md)）。
同じターゲットで `pdfa` または `pdfua` が有効なら、版を指定した位置にエラーを出す。
`pdf` で印刷用の `intent` が有効な場合も同じ位置にエラーを出す。

PDF 2.0 では `%PDF-2.0` をヘッダーに書き、最初のトレーラの二つの `ID` に同じ値を入れる。
この値は、入力、ターゲットと版を区別するインスタンス ID である。
Catalog の `Metadata` には UTF-8 の XMP を書き、題、関係者、日時、Producer、文書 ID とインスタンス ID を含める。
タグは PDF 1.7 の既定の名前空間で扱う。

### 名前付き PDF

`manifest.toml` の `[pdf-outputs.<name>]` は、同じ本から書き出す PDF の設定を名前で区別する（[root ADR 0689](adr/0689-build-multiple-named-pdf-outputs.md)）。
`from` に `"pdf"` または `"pdf-screen"` を指定する。
名前は小文字の英字で始め、小文字の英字、数字、ハイフンを使う。
`con`、`prn`、`aux`、`nul`、`com1` から `com9`、`lpt1` から `lpt9` は予約名とする。

省いた項目は `from` で指定したターゲットから継承する。
`pdf-version` は `"2.0"` で版を選び、`"default"` で元のターゲットの既定版に戻す。
`pdfa` と `pdfua` は `"none"` でそれぞれの宣言を解除する。
`from = "pdf"` では `intent = "none"` で印刷用の出力インテントを解除する。
`from = "pdf-screen"` には `pdfa = "2a"` や `intent` を指定できない。
版と適合宣言の組み合わせは、継承と解除を適用してから検査する。

`golem build --target pdf:<name>` は、指定した PDF を `build/pdf-outputs/<name>/` に書く。
同じ名前を複数回指定すると一つにまとめ、未定義の名前があれば書き出しの前にエラーにする。
従来のターゲットと同時に選べる。
名前付き PDF を作るには、個別に `--target` で選ぶ。
組版の入力が同じ出力は評価と組版を共有する。
名前と解決した設定をインスタンス ID の入力に加え、文書 ID は同じ本の出力で共有する。

元のターゲットが `pages.json` を書く場合は、PDF と同じ名前付きディレクトリに書く。
前回の成果物を dev で残し、prod で片付ける規則は名前ごとに適用する。
同じ名前で組み直したときは、前の出力を新しい出力で置き換える。
Windows で権限の拒否か共有の違反が出たときは、最大 4 回まで 100、200、400、800 ミリ秒の間隔でやり直し、それでも移せないときは前の出力を残して G08143 とする（[root ADR 0715](adr/0715-replace-named-pdf-outputs-on-windows.md)）。
共有する組版が成功していれば、ある名前の書き出しに失敗しても、ほかの出力の書き出しを続ける。
ただし、[フォントを確かめるビルド](#外部からフォントの使用を確認するビルド) は全体を一つの計画として許可を受けるので、一つでも作れなければ、どの出力も書かない（[root ADR 0775](adr/0775-list-named-pdfs-in-the-font-plan.md)）。
書き出しの失敗は出力名を添えて報告し、ビルドは非ゼロで終わる。
`golem preflight --target pdf:<name>` は、その名前の設定を解決して PDF の版と適合宣言を検査する。

### 画面で読む PDF

`pdf-screen` のターゲットは、PDF/X-4 の制約を持たない、画面で読むための PDF を書く（[root ADR 0431](adr/0431-plain-pdf-1-7-target.md)、[root ADR 0445](adr/0445-keep-the-cmyk-recoloring-of-pdf-figures-in-pdf-screen.md)）。
電子配布、校正の回覧、ウェブでの公開に使う PDF を、入稿の PDF と同じビルドで作るためである。
`--target pdf-screen` で選んだときだけ作り、`--target` を省いたビルドでは作らない。
`--target pdf --target pdf-screen` は、二つの PDF を一度に作る。
出力は `build/pdf-screen` に、`pdf` と同じ名前の PDF を一つ書き、`pages.json` は書かない。
ページの割り付けは `pdf` と同じなので、エディタは `build/pdf/pages.json` を読めば足りる。

`pdf-screen` は、組版の結果（ページの割り付け、行、図版の位置）を `pdf` と共有し、書き出し方だけを変える。
二つを選んだビルドも、組版を一度だけ行い、その diagnostics を一度だけ出す。
`pdf` との違いは次の表のとおりである。

| 項目 | `pdf` | `pdf-screen` |
| --- | --- | --- |
| 既定の版 | 1.6 | 1.7 |
| 出力インテント | `intent` があれば `OutputIntents`、`GTS_PDFXVersion`、`Trapped` を書く | `intent` があっても書かない |
| ページの寸法 | `MediaBox`、`TrimBox`、`BleedBox`。`--marks` があればトンボを、`[page]` の `bleed` が 0 より大きければ塗り足しを描く | `pdf` の `TrimBox` の大きさの `MediaBox` を原点に置き、`TrimBox` と `BleedBox` を書かない。塗り足しに伸びた背景と図版は仕上がりの寸法で切れる。トンボ、隠しノンブル、Separation の色空間を書かない |
| リンク | `intent` があればリンクの注釈を書かず、構造の Link を Span にする | ページのリンクの注釈と文書内の行き先を書き、構造の Link を Link のまま書く |
| スウォッチの文字、罫線、背景 | DeviceCMYK | HTML と EPUB と同じ `cmykToRgb` の sRGB を ICCBased の色空間 `GolemSRGB` で書く |
| `[figures]` の `color` で色を置き換えた PDF の図版 | DeviceCMYK | `pdf` と同じ DeviceCMYK。透明のグループの色空間も同じ |
| `[figures]` の `color` で色を置き換えた SVG の図版 | DeviceCMYK に塗り直した PDF のページ | HTML の SVG と同じ色の sRGB の描画 |
| `[figures]` の `color` で色を置き換えた PNG と JPEG の図版 | DeviceCMYK の画像 | HTML の PNG と同じ画素の sRGB の画像。透明度は HTML の PNG のアルファと同じ値の SMask |
| PDF/UA の宣言 | `[targets.pdf]` の `pdfua` | `[targets.pdf-screen]` の `pdfua` |
| 絵文字のカラーグリフ（「PDF のカラーグリフ」の節） | `[targets.pdf]` の `color-glyphs = "flatten"` なら DeviceCMYK で soft mask を持たない。既定では sRGB で、画像で描くものは soft mask を持つ | `color-glyphs` によらず sRGB で、画像で描くものは soft mask を持つ |
| インスタンス ID | 入力全体のハッシュ | 入力全体に `target pdf-screen` を足したもののハッシュ |

スウォッチの色の各成分は、`cmykToRgb` の 0 から 255 の整数を 255 で割り、内容のストリームのほかの数と同じ小数第四位までの桁で書く。
`cmykToRgb` は golem-html の関数の写しを golem-pdf に置き、二つの写しが同じ値を返すことをテストで確かめる。
色を指定しない文字は、`pdf` と同じく色を設定せずに描く。
画像の元の色、透明の扱い（不透明度と描画モード）、タグ、`/Lang`、`DisplayDocTitle`、しおり、文書 ID は、`pdf` と変えない。
ただし、`pdf` で `color-glyphs = "flatten"` にした絵文字のカラーグリフの色と透明は、表のとおり `pdf-screen` と違う（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
`[figures]` の `color` で置き換えた PDF の図版の色だけは、PDF の閲覧ソフトが DeviceCMYK を画面の色に変えるので、同じページのスウォッチの文字と少し違って見えることがある。

`manifest.toml` の `[targets.pdf-screen]` は、画面で読む PDF の設定の表である。
書いても、`--target` を省いたビルドのターゲットは変わらない（[golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md)）。
書けるキーは `pdfua` と `pdf-version` である。
`pdfua` は `[targets.pdf]` と同じく `"1"` だけを受け付ける。
`pdfua = "1"` を書けば、XMP に `pdfuaid:part`（`1`）を書いて PDF/UA-1 を宣言し、`pdfua` を書いた `pdf` と同じく G07103 を検査する。
`pdfa` を含むほかのキーは G03136、`"1"` でない `pdfua` の文字列は G03001 とし、PDF を書かない。
`intent` の無い PDF/A を作らないという [docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md) の決定に合わせるためである。
`[targets.pdf-screen]` だけのマニフェストも、出力ターゲットのある本として G03138 にしない。

PDF に固有の検査は、`pdf-screen` だけを選んだビルドでは次のように扱う。

| 検査 | `pdf-screen` だけを選んだとき |
| --- | --- |
| レイアウトの diagnostics（版面、傍注、柱の変数、注の番号など） | `pdf` と同じに出す |
| 本文のフォントの欠け（G08002） | `pdf` と同じに出し、PDF を書かない |
| 出力インテントの ICC プロファイルの欠け（G08006） | 出さない |
| トンボの diagnostics（`--marks`、G07002、G07173 など） | 出さない（トンボを描かない） |

`pdf` と `pdf-screen` の両方を選んだビルドは、`pdf` の検査をそのまま行い、G08006 とトンボのエラー（G07002 など）では `pdf` だけを止める。
警告の G07173 は、どちらも止めない。
prod のビルドでエラーのために `pdf-screen` の PDF を書けなければ、`pdf` と同じく前の `build/pdf-screen` を片付ける（[root ADR 0326](adr/0326-discard-stale-pdf-after-build-errors.md)）。
`golem preflight` は、今までどおり `pdf` の PDF だけを検査する。
決定性の検査（`scripts/determinism.sh`）は、`pdf` の入力を `--target pdf --target pdf-screen` で組み、二つの PDF のハッシュを並べる。

## 処理の流れ

この文書の各節が前提にする処理の流れと、その中心となる語をここで定める。
ほかの語は、用語集（[glossary.md](glossary.md)）にまとめている。

Golem が扱う単位は**プロジェクト**である。
プロジェクトは、本の構成を書く**マニフェスト**（`manifest.toml`。章の順、メタデータ、出力する形式）、スタイルとレイアウトを定義する `style.toml`、原稿のファイル（`.gm`）、図版、フォントから成る。

原稿は、次の図の順に処理される。

```mermaid
flowchart TD
    src["原稿（.gm）"] -->|構文解析| cst["CST"]
    cst -->|空白とコメントを除く| ast["AST"]
    manifest["manifest.toml"] --> eval
    ast --> eval["評価（S0）"]
    plugin["プラグイン"] -.-> eval
    eval -->|全ファイルを集める| assemble["文書構造の確定（S1）"]
    assemble --> ir["意味論 IR"]
    ir --> text["プレーンテキスト"]
    ir --> html["HTML"]
    html --> epub["EPUB"]
    stylefile["style.toml"] --> layoutir["レイアウト IR"]
    eval -.->|原稿の形の表| layoutir
    ir --> layout["行分割と改ページ（S2）"]
    layoutir --> layout
    font["フォント"] --> layout
    layout --> pdf["PDF"]
```

各段階は、次のことを行う。

1. 原稿を構文解析し、**CST**（具象構文木）を作る。CST は空白とコメントまで含めて原稿を失わずに保持し、整形と LSP が使う。
2. CST から空白とコメントを取り除き、意味だけを残した **AST**（抽象構文木）を作る。エスケープした文字は、`\` を除いた文字に印を付けて残す。評価は、表のセルの `|` のようにエスケープで意味の変わる箇所を読んでから、エスケープした文字を地の文に戻す（[golem-parser ADR 0010](golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md)）。
3. AST を評価し、**意味論 IR** を作る。意味論 IR は、式やコマンドの評価が済んだ文書の表現であり、位置や大きさの情報を持たない。すべての出力はここから分かれる。
4. Web 経路（HTML、EPUB）とテキスト経路は、意味論 IR をそのまま出力の形式に写す。
5. PDF 経路は、`style.toml` から作る**レイアウト IR**（版面[^type-area]、フレーム、マスターページ[^master]などの幾何の定義）に、評価が返す原稿の形の表（原稿の `@path` の座標）を足し、意味論 IR と合わせて、行分割と改ページを行ってから PDF を書く（「パスと線のスタイル」の節）。

評価で決まる値は、決まる時期によって三つの段階に分かれる。
**S0** は一つのファイルの中で決まる値、**S1** は全ファイルを集めて初めて決まる文書構造（目次や章番号）、**S2** はレイアウトの後に決まるページ番号である。
詳細は「目次と文書構造の参照」の節で定める。

どの段階で見つかった誤りも、原稿の位置と符号を付けた **diagnostic** として報告する。

## Golem が強いるワークフロー

原稿、マニフェスト、スタイルとレイアウトの定義（`style.toml`）のすべてをリポジトリで管理し、push のたびに CI が成果物をビルドする。
このワークフローが成立する根拠は出力の**決定性**にある。
同じ入力からバイト単位で同じ PDF が生成されるとき、そしてそのときに限り、出力の差分は変更の影響と一致する。

シェイピングの要求を表す `ShapeRequest` で言語が空なら、golem-font は sofel に言語の指定なしで渡す。
フォントとシェイピングの入力が同じとき、実行環境のロケールを変えても、グリフ、クラスタ、配置は変わらない。
言語を明示したときは、指定された言語を使う。 [root ADR 0585](adr/0585-keep-shaping-language-independent-of-process-locale.md)

決定性が可能にするのはビジュアルリグレッションテストである。
スタイル定義を一箇所変えたとき、数百ページの中で崩れたページだけが差分として検出される。
GUI の組版ツールでは人間が全ページを目視するしかなく、この安全網は原理的に持てない。
Golem が既存ツールに対して構造的に優位に立てるのはこの一点であり、決定性は他のあらゆる設計判断に優先するハード制約である。

ただし、ページ画像の差分を取る仕組みは、Golem 自身には持たせず外部のツールを使う。
Golem の責務は、差分が意味を持つ決定的な出力を作るところまでである。
差分の仕組みを自前で持つかどうかと、その時期は、[docs/roadmap.md](roadmap.md) の GUI の項目に書く。

著者や編集者への恩恵は副次的に得られる。
CI が生成した最新のゲラを URL で共有すれば、関係者は常に現在の状態を参照できる。

## 意図的に採用しなかったもの

次のものは、検討の上で落とした。
それぞれの根拠は対応する ADR に記録する。

- **DVI 出力**：DVI のフォントモデルは OpenType のグリフの置換と配置（GSUB と GPOS）を表現できず、モダンな組版と両立しない。PDF を直接生成する。
- **Markdown のインライン記法**：強調などのインライン要素はすべて角括弧のコマンド記法で書く。行指向の軽量記法はブロック層（見出し、リスト、定義リスト）に限って残す。
- **マクロ**：構文 `[!` と `@!` の予約のみ行い、実装しない。予約された記法を書くと [G01100](diagnostics/01.md#g01100) になる（[ADR 0115](adr/0115-reserved-syntax-code.md)）。導入する場合も hygienic な AST 変換[^hygienic]に限り、テキスト置換型は採らない。
- **雑誌級のレイアウトエンジン**：レイアウト IR はフレーム間制約（レベル 3）[^frame-levels]まで表現できる型を持つが、今のエンジンは単一フローと除外領域（レベル 1、図版の回り込み）のみ実装する。エンジンは未実装の制約に遭遇したらエラーで停止し、黙って無視しない。
- **ユーザー定義の lint / fmt ルールと lint の抑制**：ルールは処理系が固定し、個別の箇所で警告を止める手段も持たない。ユーザー拡張を許すと、ルールの妥当性をめぐる合意コストが処理系の外に漏れ出すためである。notice の抑制（`silence-notices` と `--no-notices`）は lint の警告の抑制ではない。lint の規則が出す notice は、誤検知の余地のある規則に限る（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[root ADR 0647](adr/0647-report-paragraphs-starting-with-a-number-and-a-period.md)）。
- **数式の組版**：行の中の数式は `[math: 式]`、独立した行の数式と TikZ の図は、`@math` を前に置いたコードブロックで書く（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)）。TikZ の図は `[math alt="…": 図]` で行の中にも置ける（[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。
  数式は組み込みの TeX の部分集合で読み（[root ADR 0639](adr/0639-math-notation-ir-and-packages.md)、[root ADR 0703](adr/0703-port-the-math-parser-and-evaluator.md)）、有効にする設定は無い。
  `$…$` と `$$…$$` は、区切りを宣言したプラグインを使う本でだけ数式として読む（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。
- **ソースファイルのプリアンブル**：初期の設計にあった `--- ... ---` によるファイル先頭のメタデータは廃止した。メタデータはマニフェストに一元化する。ただし、`[source]` のキーの上書き（`@manifest`）と、文字スタイルと段落スタイルの定義（`@style-def`）に限り、ファイルの先頭のブロックコマンドで書ける（[docs/adr/0014](adr/0014-in-file-settings.md)）。
- **総ルビ**：全漢字への自動ルビ振りは組み込まない。将来のプラグイン（コンパイル時評価と辞書引き）に委ねる。

## 設計原則

Golem の設計は、次の十二の原則に従う。

### 幾何の隔離

意味論 IR は幾何情報を一切持たない。
EPUB と HTML はリフローであり、位置情報が意味論に混入した時点で破綻するためである。
幾何は専用のレイアウト IR に隔離し、PDF 経路だけがそれを読む。

原稿に書くパス（`@path`）も、この隔離を保つ（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。
パスの座標は評価の時にレイアウト IR に移り、意味論 IR にはパスの番号だけが残る（「パスと線のスタイル」の節の「原稿のパス」）。

### 広い型、狭い実装

型は将来の表現力まで先取りして設計し、実装は当面の用途に絞り、未使用の機能は縮退させる。
色、フレーム、内容とレイアウトの結合、行分割、マクロの五つの決定がいずれもこのパターンに従っている。

### 緩い規則より厳しい規則

入力が仕様に反するとき、Golem は推測で補って組まず、誤りとして止める。
緩い規則は壊れた出力を生み、壊れうる設計を後に残すためである。
同じ理由で、Golem は書き手の入力と違う出力を黙って作らない。
入力を変えて組む場合は、diagnostic でそのことを知らせる。

### 構文解釈の安定

パースはコマンド表[^command-table]に依存しない。
プラグインの導入が既存文書の構文解釈を変えると、同じ入力から同じ出力という前提が崩れるためである。

### コマンドのシグネチャの固定

組み込みのコマンド（インラインのコマンドとブロックコマンド）は、引数と散文スロット（インラインのコマンドの `:` の後の本文）の役割を、その数や中の字で変えない（[root ADR 0508](adr/0508-fixed-command-signatures.md)）。
役割が数や字で変わると、書き手は引数の意味を数を数えて読むことになり、区切りの字が地の文の字と重なってエスケープの例外が増えるためである。
加えて、Emet の型には依存型が無いので、「数が n なら、この引数の型と役割はこれ」というシグネチャを書けず、Emet の関数とプラグインがそのコマンドを上書きできなくなる。

組み込みのコマンドのシグネチャは、次の五つを満たす。

1. **役割の固定**：位置引数、キーワード引数、散文スロットのそれぞれの位置の役割は、引数や散文スロットの数によらず決まっている。ある位置の引数の意味は、ほかの引数の有無や数で変わらない。
2. **省ける引数**：省ける位置引数と散文スロットは、末尾に置く。省いたときは、その位置の役割の既定値として扱い、省いたかどうかで、ほかの位置の役割を変えない。
3. **同じに扱う並び**：数が決まらない並び（可変長の位置引数、数が決まらない散文スロット）は、末尾に一つだけ置き、要素を同じ役割として扱う。要素の数は、要素ごとの処理の回数だけを変え、要素の役割を変えない。
4. **字で分けない**：散文スロットと引数の文字列を、中の字で分けて、役割の違う値を取り出さない。役割の違う値は、別の引数か、名前の付いたキーワード引数か、別のコマンドにする。同じ役割の値の並びを一つの文字列に区切って書くこと（表の `align` の `,`、行の範囲の `,` など）は、この原則の対象にしない。
5. **上書きできる**：シグネチャは、Emet の型と、Emet の関数の引数の写し方の制約（[root ADR 0162](adr/0162-calling-emet-functions-from-gm.md) の「引数の写し方」と「キーワード引数」）の中で書ける形にする。たとえば、省けるキーワード引数は、Emet ではリテラルの既定値を持つ引数として受け取れる値にする。二つのキーワード引数を一緒に書くか書かないかのような、引数のあいだの制約は、型ではなく評価の diagnostic で確かめる。

新しく足す組み込みのコマンドと、組み込みのコマンドの引数を変える ADR は、この原則に従う。
その ADR は、コマンドのシグネチャを書き、1 から 5 を満たすことを示す（CONTRIBUTING.md の「ADR」の節）。
原則に従うかは ADR のレビューで確かめ、組み込みのコマンドの表から自動では検査しない。
1 と 4 は、評価の中身を読まないと確かめられないためである。

ルビは読み一つの位置引数と親文字一つの散文スロットを取り、索引は副項目と参照先の副項目を名前の付いたキーワード引数に取って、1 と 4 に従う（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。

Emet の関数とプラグインのコマンドには、この原則を強いない。
使い手のマニュアルの Emet とプラグインの章と、開発者のマニュアルのプラグインの章は、組み込みのコマンドと同じ原則に従うことを勧める。

### diagnostics の決定性

決定性は出力のバイト列だけの約束ではない。
同じ入力からは、同じ diagnostics（コード、メッセージ、位置、並びの順）を得る。
どの diagnostic になるかは入力だけで決まり、近似の誤差、計算の順序、マシン、実行の環境に左右されない。
同じバージョンの Golem で毎回同じ結果になっても、どの diagnostic になるかを仕様の言葉で書けない判定は、この原則に反する。
判定に近似を使ってよいのは、近似が判定の結果を変えないことを示せる場合に限る（[golem-eval ADR 0006](golem-eval/adr/0006-exact-power-limit-before-range.md)）。
書き手と CI は diagnostic のコードで誤りを引き、直し方を決めるので、コードが揺れれば、出力が揺れるのと同じく変更の影響を読めなくなる。

### 一つのコードに一つの原因

異なる原因の誤りを、一つの diagnostic のコードにまとめない。
書き手はコードから原因を引いて直し方を決めるので、一つのコードが複数の原因を持つと、コードを見ても何を直せばよいかが決まらず、書き手を迷わせるためである。
原因が違えば、メッセージを変えるだけでなく、コードを分ける。

監査で見つかった、複数の原因を持つコードは、v1.0.0 の前に分けた（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
旧コードから、原因が移った先のコードを引く台帳は [docs/diagnostics/migrations/root-adr-0547.md](diagnostics/migrations/root-adr-0547.md) にある。
`scripts/ci/diagnostic-split-ledger.sh` は、台帳が監査の候補をすべて扱うこと、台帳の状態がカタログと合うこと、使用中の旧コードの節が使用中の移り先を書くこと、notice の旧コードの組を台帳が挙げることを CI で確かめる（[root ADR 0744](adr/0744-split-multi-cause-diagnostic-codes-for-v1.md)）。

### もぐらの数がわからないもぐら叩きをさせない

一回の実行で判定できる独立した誤りは、その実行ですべて報告する。
ある箇所で誤りを見つけても、同じ原稿の続きや、ほかのファイルを検査できる限り処理を続ける。
一つの誤りから生じた派生エラーを重ねて、直すべき箇所の数を水増ししない。

一件直して再実行するたびに次の一件が初めて分かると、書き手は残りの作業量を見積もれない。
仕事で原稿を扱う人が、定時までに修正を終えられるか、残業が必要かを判断できるようにする。

### 組版の自由

文字を表示するすべての部品で、原則として段落に段落スタイルを、段落中の文字に文字スタイルを当てられるようにする。
本文のほか、柱、ノンブル、番号や印など、組版時に生成する文字にもこの原則を適用する。
Golem は、ある文字に当てられるスタイルのキーを狭めず、特定の文字のための専用の欄でスタイルの代わりをしない。
専用の欄は欄の数だけ仕様と実装を増やし、書き手がすでに使っているスタイルの仕組みを、その文字にだけ使えなくするためである。
処理系が文字の位置を決める箇所（注の印の高さなど）も、スタイルを当てた結果の書体と大きさから位置を求める。
この原則に反する今の箇所は [docs/roadmap.md](roadmap.md) に挙げる（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。

### 入力の色を自動で印刷色へ変換しない

Golem は、RGB の入力の見た目を保つ目的で、その入力を CMYK に自動変換しない。
共通の色計算モジュールは、呼出側が CMYK を必要として明示的に選ぶ場合に限り、符号化済み RGB の三成分を固定の近似式で CMYK に換算できる（[root ADR 0474](adr/0474-centralize-color-conversions-with-a-fixed-approximation.md)）。
PDF の出力インテントが CMYK であることだけを理由に、RGB の画像や図版を CMYK 化しない。
既存の ICC プロファイルを保持し、プロファイルのない RGB に sRGB を付ける処理は、色空間の変換とは区別する。
HTML と EPUB では、CMYK の指定色から RGB の近似色を求める。

書き手が `[figures].color` で選んだ CMYK の色への図版の色置換は、元の見た目を保つための色空間変換とは区別する。
この場合は、明示した色と元の濃淡から描画色を決め、元の RGB に近い CMYK は推定しない。
多色の図版の元の色と、色を指定しない図版の元の色を保つ（[root ADR 0408](adr/0408-preserve-rgb-and-distinguish-explicit-figure-recoloring.md)）。

### スタイルの記法の原則

`style.toml` と原稿でスタイルを書く記法は、パスとボックス（[root ADR 0437](adr/0437-paths-and-the-box-model.md)）を前提にし、次の六つの原則に従う（[root ADR 0743](adr/0743-style-notation-principles-with-paths-and-boxes.md)）。
スタイルの記法を足す ADR と変える ADR は、この六つと、下の表の八つの項目に合うことを確かめる。

1. **値の出どころの一意性**：ある要素のスタイルの値の出どころは、既定値、`style.toml` の定義、ファイル局所の再定義、明示したインライン指定の、固定の優先順位だけで決まる。選択子の文字数や出現順による詳細度の競争は持たない。
2. **層ごとの継承の明示**：スタイルは「文書既定」「ページとボックス（版面、段、テキストフレーム、傍注領域）」「段落」「文字」「パスと線の描画」の五つの層に分かれる。キーが下の層へ継承されるかどうかは、キーごとにスキーマと仕様書で決める。
3. **単一のボックス寸法基準**：ボックスの寸法は、外接矩形とパスの形状を基準とする一つの定義で測る。`Rect` は閉じたパスの特例である。余白、囲み罫、中身の配置領域のどれを指すかはキーの名前と型で分け、`box-sizing` のような切り替えは持たない。
4. **明示キーと未知要素の拒否**：新しい記法は、短縮記法で関係するキーを黙って既定値へ戻さない。複合値は表か名前付き引数で書く。未知のキー、範囲外の値、無効な参照は、黙って無視せず誤りにする。
5. **厳密な数と単位**：寸法と座標は整数の `Sp` か有理数で扱い、浮動小数を経る式や暗黙の単位の換算を持たない。相対単位（`zw` など）を何に対して解決するかは、スキーマごとに決める。
6. **意味論と幾何の隔離**：意味論 IR は、ページやボックスの幾何を持たない（「幾何の隔離」）。

`based-on` の鎖のいまの規則は、原則 4 の前からあり、そのまま残る。
`underline` と `strikethrough` は子の値が親の表を置き換え（[docs/adr/0270](adr/0270-underline-and-strikethrough.md)）、`features` は親の並びの後ろにつなぐ。

次の CSS の仕組みは、Golem の記法に持ち込まない。

| 持ち込まない CSS の仕組み | Golem で採る原則 | 理由 |
| --- | --- | --- |
| 詳細度（specificity）と `!important` によるカスケード | 固定の優先順位だけを使い、上書きする箇所を明示する | 値の出どころが追えず、HTML の出力でも詳細度の競合が不具合を招くため |
| 継承する属性としない属性の暗黙の混在 | 五つの層ごとに、継承の有無をスキーマで明示する | 書き手が `inherit` や `initial` を手当てしないと、意図せず崩れるため |
| `content-box` と `border-box` の二重の寸法 | パスと外接矩形に基づく一つの基準と、用途別のキーを使う | 同じ `width` が設定しだいで別の意味になり、パスの形状と合わないため |
| 短縮プロパティによる暗黙のリセット（`border`、`font`） | 表か名前付き引数で、キーを一つずつ変える | 書いていない属性が黙って既定値へ戻り、差分が読めなくなるため |
| 未知のプロパティと無効な値の黙殺 | 未知のキーと不正な値を、すべて誤りにする | 書き損じが黙って別の見た目になるのを防ぐため（[golem-project ADR 0002](golem-project/adr/0002-style-toml.md)） |
| 浮動小数による `calc()` と、描画の時の丸めのゆらぎ | 有理数の演算と、`Sp` への一度だけの最近接偶数丸め | ネイティブと wasm で同じ結果を保つため |
| インラインの `style` 属性のような、任意の幾何の混入 | 幾何を隔離し、レイアウト IR へ分ける | 意味論 IR から HTML、EPUB、PDF を破綻なく作るため |
| `box` という一語に別の概念を押し込むこと | レイアウトのボックス、段落の囲み、行ボックスを別の語で呼ぶ | diagnostics と仕様書の誤読を防ぐため |

この原則のうち、次の二つは検査で保つ。
`style.toml` のスキーマのどの表に未知のキーを足しても、どの列挙のキーに集合の外の値を書いても、読み込みは黙って成功しない。
意味論 IR を持つ `golem-doc` のライブラリは `golem-geometry`、`golem-layout`、`golem-typeset` に依存せず、`scripts/ci/doc-deps.sh` が CI で検査する。
評価が返す意味論 IR には、パスのデータを持つ形（`PathDeclared`、`PathPainted`）がどの深さにも残らない。

### CI の時間

プルリクエストの CI は、版によらず常に 5 分以内に保つ。
CI を待つ時間は変更を一つ入れるたびにかかるので、CI が遅いと開発そのものが遅くなる。
測るのは、プルリクエストの `ci.yml` の成功した実行のうち `build` を省かなかった直近 20 回の時間の中央値で、ランナーの順番待ちは含めない（[ADR 0392](adr/0392-budget-the-pull-request-ci-at-five-minutes.md)、計測のコマンドは `scripts/ci/ci-critical-path.sh`）。
この時間が 300 秒を超えたら、ほかの作業より先に CI を改善する（CONTRIBUTING.md）。

ローカルの再利用ワークフローも同じ依存グラフに展開し、呼出元の前後の依存を保つ。
直列の子は時間を足し、並列の子と matrix の脚は最も長い時間を使い、呼出元の時間を二重に加えない。
matrix の呼出元が違う子の時間は混ぜない。
省いたジョブは 0 秒で、ランナーの待ち時間は数えない。
外部の再利用ワークフロー、読めない呼出先、循環、グラフに対応しない実行中か実行済みのジョブがあれば、理由を出して計測を中止する。
`--needs` は既存の呼出元の依存関係、`--graph` は展開したグラフの JSON を表示する。
API の入力は changes ジョブの `GITHUB_WORKFLOW_SHA` の記録を使い、古い実行では最初のマージ版の checkout のログを使って、実行版を `workflow_revision` に確定する。
PR の head のコミットを、実行したマージ版の代わりに使わない。
同じリポジトリの再利用ワークフローの版とも照合し、確定できなければ計測を止める。
保存入力に `workflow_files` があれば、該当する YAML の内容を一時ディレクトリに展開して使う。
パスは `.github/workflows/` の直下の YAML に限り、ディレクトリの外へ書かない。
この欄がない場合は実行版を Git のローカルの履歴から読み、API の計測で不足するコミットは、同じリポジトリの origin から取得する。
`GH_TOKEN` があれば、この取得だけをそのトークンで認証する。
チェックアウトは認証情報を残さず、ランナーからの認証の無い取得を github.com が 403 で拒んだためである。
トークンは環境変数で git に渡し、コマンドの引数に置かない。
版とファイルの指定のない保存入力は、`--workflow FILE` または既定のファイルを使う（[root ADR 0472](adr/0472-count-reusable-workflows-in-ci-timing.md)）。

予算の一覧（`docs/budgets.md`）の予算は、ワークフロー `.github/workflows/budget.yml` が、毎日一回の `schedule` と、手で始める `workflow_dispatch` で確かめる（[root ADR 0706](adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。
確かめるのは、固定したコミットの dotfiles の `bin/budget-check` で、超えた予算は、ラベル `budget-violation`、題 `予算違反: <名前> (docs/budgets.md)` の issue になる。
同じ題の開いた issue があれば、そこにコメントを足し、issue は自動では閉じない。
ジョブは三つで、トークンを分ける。
`collect` は、読み出しのトークンで、`ci-critical-path.sh --collect` が数える直近の実行のジョブの応答と、キャッシュの使用量の応答をファイルに書く。
`--collect` は、各実行を、その実行版の `.github/workflows/` の YAML とともに `<実行の番号>.json` に書くので、読むときに Git の履歴は要らない。
`measure` は、トークンを持たずに、`enum.yml` と同じキャッシュで golem-layout-test を組み、予算の一覧の計測のコマンドを動かす。
このとき、`ci-critical-path.sh` は環境変数 `GOLEM_CI_JOBS_DIR` の指すディレクトリの `*.json` を、`scripts/ci/cache-usage.sh` は環境変数 `GOLEM_CACHE_USAGE` の指すファイルを読み、`gh` を呼ばない。
環境変数を置かない手元では、どちらも今のとおり `gh` で読む。
`report` だけが issue の書き込みの権限を持ち、計測の結果のファイルから issue を書く。

CI は、検査を減らさずに時間を縮める（[ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md)）。
`build` のランナーは、自分が使うものだけを組む（`scripts/ci/build-targets.sh`）。
テストのランナーは自分が走らせるテストのスイートを、出力と環境の検査のランナーは実行ファイルの `golem` だけを組む。
`tests-rest-a` は生成したパーサーを確かめるための `peg-hs` も、`tests-rest-b` は `golem` のほかの、ネイティブで組める実行ファイルも組む（[ADR 0457](adr/0457-split-the-tests-rest-runner-in-two.md)）。
これらも組むのは、これらを組むテストのスイートがなく、`ci` が待つジョブで `-Werror` のコンパイルを確かめるためである（[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md)）。
新しく足した実行ファイルも、`tests-rest-b` で組む。
`build`、`build-outputs`、`cache-dist` は、GHC と cabal の実行ファイルを一つのキャッシュに保存する（[root ADR 0816](adr/0816-skip-the-haskell-setup-when-ghc-is-cached.md)）。
キャッシュが戻ったときは `haskell-actions/setup` を走らせず、ghcup も動かさない。
そのときは、setup が足すのと同じディレクトリを同じ順で `PATH` に足し、cabal の設定のファイルが無ければ `cabal user-config init` で作る。
キャッシュの当たり外れによらず、cabal の設定、取得したパッケージ、store が `~/.cabal` の下にあることと、GHC と cabal の版が `GHC_VERSION` と `CABAL_VERSION` に等しいことを確かめる。
`wasm-tests.yml` の `native`、`debug-rts-nightly.yml` の `suites`、`parser-fmt-proofs.yml` の `prove` は、同じキャッシュを戻すだけで保存せず、戻ったときは同じ手順で setup を飛ばす。
emet と sofel は、ジョブ `native-deps` がアーキテクチャごとに一度だけ組み、`SHA256SUMS` を付けた成果物で `build`、`build-outputs`、`cache-dist` に配る（[root ADR 0815](adr/0815-share-emet-and-sofel-with-every-job-that-builds-golem.md)）。
受け取るジョブは、`scripts/ci/native-deps.sh unpack` で照合してから展開し、照合に失敗すれば展開せずに失敗する。
取得したアーカイブのキャッシュは二つに分け、どちらも `main` への push でキャッシュが外れたときだけ保存する（[root ADR 0815](adr/0815-share-emet-and-sofel-with-every-job-that-builds-golem.md)）。
`downloads-build-` は `scripts/fetch-wasmtime.sh` のハッシュをキーに持ち、`cache-dist` が保存する。
`downloads-native-` は `scripts/fetch-sofel.sh` と `scripts/fetch-emet.sh` のハッシュをキーに持ち、`native-deps` が保存する。
`cabal build all` を組んで `dist-newstyle` を保存するのは、アーキテクチャごとに一つ動くジョブ `cache-dist` で、`ci` はこのジョブを待たない（[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) の I3）。
ビルドの計画を読む検査は、どのランナーでも `cabal build all` の計画を読み、組んだときの計画と要素の一覧が等しいことを `scripts/ci/same-plan.sh` で確かめる。
出力を作るランナーは、`build` と同じ手順を走らせるジョブ `build-outputs` に分ける（[root ADR 0814](adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。
`build` の行列には、出力を作る脚を置かない。
`build-outputs` の行列は、x86-64 の `outputs` と `outputs-checks`、aarch64 の `outputs` の三つの脚だけを持ち、ジョブの名前は `build-outputs (<runner>, <part>)` である。
x86-64 の `outputs` は、ほかのジョブが使う成果物（`golem-linux-x86_64`、`wasm-native-list`、`conformance-pdfs`、`visual-pdfs`）を上げ、`outputs-checks` はそのほかの手順を受け持つ。
aarch64 の `outputs` は、決定性の検査の出力を上げる。
同じ実行の成果物を取り寄せるジョブは、それを上げるジョブを `needs` に持ち、GitHub の API に問い合わせて待つ手順を持たない。
`determinism`、`visual`、`editors-lsp`、`verapdf`、`parser-fmt-manuscripts`、`sample-papers` の `needs` は、`changes` と `build-outputs` である。
`wasm-compare` の `needs` は `changes`、`build-outputs`、`wasm` で、`wasm` が上げる一覧と `wasm-native-list` を `scripts/wasm/compare.sh --check` で比べる。

golem-driver のテストのスイートは、どちらのアーキテクチャでも二つのランナーに分け、どのスイートもちょうど一つのランナーで走る（[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) の I2）。
振り分けは `scripts/ci/test-suites.sh` の `driver-a` と `driver-b` が決め、`driver-a` に挙げないスイートは `tests-driver-b` で走る。

| ランナー | スイート |
| --- | --- |
| `tests-driver-a` | golem-driver-pdf-test、golem-driver-cli-test、golem-driver-global-test |
| `tests-driver-b` | golem-driver-page-test、golem-driver-output-test、golem-driver-parallel-test |

golem-driver に属さないテストのスイートは、どちらのアーキテクチャでも三つのランナーで、各スイートを一度ずつ走らせる（[root ADR 0536](adr/0536-shorten-the-rest-b-ci-critical-path.md)）。
振り分けは `scripts/ci/test-suites.sh` が決め、`REST_A` と `REST_C` に挙げないスイートは `tests-rest-b` で走る。
golem-typeset-test は、golem-pdf-test と golem-layout-test と同じランナーで走らせると上限の 10 秒を超えたので、`tests-rest-a` に置く（[ADR 0457](adr/0457-split-the-tests-rest-runner-in-two.md) の割り当ての入れ替え）。
生成したパーサーと文法の照合（`scripts/gen-parser.sh`）と、埋め込んだモジュールの照合（`scripts/gen-embedded.sh`）は、`peg-hs` を組む `tests-rest-a` でだけ走る（[ADR 0457](adr/0457-split-the-tests-rest-runner-in-two.md) の I6）。

| ランナー | スイート |
| --- | --- |
| `tests-rest-a` | golem-emet-test、golem-parser-test、golem-typeset-test |
| `tests-rest-b` | golem-driver に属さないスイートのうち、`tests-rest-a` と `tests-rest-c` のほかのすべて |
| `tests-rest-c` | golem-layout-test、golem-pdf-test、golem-test-support-test |

rest の各脚では、`scripts/ci/run-rest-suites.sh` が `test-suites.sh` の一覧と終了コードを受け取ってから、一覧の順に各対象を `cabal test --jobs=1 TARGET` で一つずつ実行する（[root ADR 0481](adr/0481-run-rest-test-suites-one-at-a-time.md)）。
一覧の取得が失敗したら、スイートを実行せず失敗する。
空の一覧なら成功し、一つ以上のスイートが失敗しても残りを実行して終了コード 1 を返す。
未知の脚と引数の過不足は、実行前に終了コード 2 で拒む。
driver の両脚は、従来どおり一覧を一度の `cabal test` に渡す。

テストのラッパーは `cabal.project.local` から使い、スイートごとの上限、手順の 20 分の上限、試験用の環境変数を保つ。
rest のテストの後にも、ビルド済みの計画との要素の一覧を `scripts/ci/same-plan.sh` で照合する。
直列化後も、CI 全体の 300 秒の予算と 20 回の測定は残る（[root ADR 0457](adr/0457-split-the-tests-rest-runner-in-two.md)）。
直列化の後の 20 回の中央値は 1914.5 秒で、予算を超えている（[記録](ci-timings/2026-12-01-pull-request-ci-after-adr-0481.md)）。

文法の証明は、プルリクエストの CI では動かさず、夜間と手で始めた実行だけで動かす（[root ADR 0484](adr/0484-run-the-grammar-proof-only-at-night.md)）。
パーサーと整形処理の証明のワークフロー `.github/workflows/parser-fmt-proofs.yml` は、`ci.yml` からの呼出し、毎日一回の `schedule`、手で始める `workflow_dispatch` で動き、`arguments/Arguments`、`tables/Table`、`grammar` のモデルを確かめる（[root ADR 0351](adr/0351-prove-parser-formatter-round-trips.md)）。
このうち、15〜55 分かかる文法のモデル `grammar` は、`schedule` と `workflow_dispatch` の実行と、真偽値の入力 `grammar`（既定は偽）を真にして呼んだときだけ確かめる。
`ci.yml` はこの入力を渡さずに呼ぶので、プルリクエストの CI はほかの二つのモデルだけを確かめる。
失敗した夜間の実行は、メンテナーへの知らせになる。
夜間の実行が失敗したら、その日のマージから原因を探し、直すまで文法の入力を変える新しいプルリクエストを出さない。
文法の証明の入力（`modules/golem-parser/grammar/Golem.hpeg` と `experiments/parser-fmt-proof/grammar/`）を変えるプルリクエストでは、作業者がそのブランチで `workflow_dispatch` を一度動かし、結果をプルリクエストの本文に書く。
CI は、`workflow_dispatch` を動かすことと、その結果を本文に書くことを強制しない。

文法の証明のうち、文法と証明のモデルの形が合うかだけは、プルリクエストの CI で確かめる（[root ADR 0795](adr/0795-check-the-grammar-model-shape-on-pull-requests.md)）。
`ci.yml` の x86-64 の `tests-rest-a` の脚が、`experiments/parser-fmt-proof/grammar/check-deferred.mjs` を動かし、`Golem.hpeg` の規則がモデルの期待する形と合わなければ CI を失敗させる。
この検査は Lean を使わず、証明の `.lean` を読まない。
そのため、形が合っていて証明だけが壊れる変更は、`workflow_dispatch` か夜間の実行で分かる。

ページ分割の証明の検査（`experiments/pagination-proof/check.sh`）は、ワークフロー `.github/workflows/pagination-proof.yml` が、毎日一回の `schedule` と、手で始める `workflow_dispatch` で動かす（[root ADR 0485](adr/0485-run-the-pagination-proof-at-night.md)）。
`ci.yml` はこのワークフローを呼ばないので、プルリクエストの CI では動かない。
ジョブは、Lean 4.7.0 と GHC 9.10.3 を用意し、`cabal build all` で全パッケージを組んでから `check.sh` を動かし、120 分で打ち切る。
失敗した夜間の実行は、メンテナーへの知らせになり、その日のマージから原因を探して直す。
この知らせは、失敗したジョブごとの issue である。
ワークフロー `.github/workflows/ci-failure.yml` は、`on.schedule` を持つすべてのワークフローの、`main` の上の `schedule` と `workflow_dispatch` の実行が終わるたびに動き、実行全体が `cancelled` でなければ、固定したコミットの dotfiles の `bin/report-ci-failure --run` で、失敗したジョブをラベル `ci-failure`、題 `定期の CI の失敗: <ワークフローのファイル名>/<ジョブの名前>` の issue にする（[root ADR 0706](adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。
同じ題の開いた issue があれば、そこにコメントを足す。
省いたジョブは失敗に数えない。

行分割の Lean の証明（`experiments/line-breaking-proof/`）は、改ページの検査と分けて、`ci.yml` のジョブ `line-breaking-proof` が確かめる（[root ADR 0670](adr/0670-staged-line-breaking-proofs.md)）。
ジョブは、Lean 4.7.0 を用意し、`test.sh` で検査のスクリプトを確かめ、`model.sh` でモデルと実装の結果を比べてから、`check.sh --complete` を動かし、15 分で打ち切る。
`model.sh` は、`model-cases.txt` の段落（空段落、行長ちょうど、禁則、強制の分割、単独の長い箱）をモデルで分け、分割点と成功した段階を、その段落の欄に書いた値と比べる。
golem-layout のテスト `root_adr0670_a1_model` は、同じ段落の欄を実装の `breakParagraph` の結果と比べる。
`check.sh` は、`modules.txt` の順に各モジュールを `lean -o` で組み、取り込み先を同じ出力のディレクトリで検査する。
組めなかったモジュールとそれを取り込むモジュールは未確認と報告し、検査は失敗する。
続いて、注釈と文字列の外の `sorry`、`admit`、`sorryAx` を、ファイル、行、完全修飾の宣言名で挙げる。
Lean の環境から、各宣言の参照先と `#print axioms` と同じ公理の閉包を取り出し、`sorryAx` に依存する宣言を、穴を持つ宣言への参照の経路とともに挙げる。
許す公理は、Lean の公理（`propext`、`Classical.choice`、`Quot.sound`）、`axioms.txt` に挙げた承認済みの公理と、`--complete` を付けないときだけの `sorryAx` である。
ほかの公理は、どちらの段でも失敗にする。
指示者が承認した設計は `approved.txt` に、命題と定義の指紋（型と値のハッシュ）と予定の依存関係の辺として記録する。
`check.sh` は、承認した命題と、それらが使う定義の指紋を Lean の環境から取り出して比べ、違えば失敗する。
承認した定理のあいだの実際の依存は、承認していない補助の定理を通るものも含めて `uses` の行に挙げ、予定にない辺があれば失敗する。
命題、定義または予定の依存関係を変えるには、新しい承認で `approved.txt` を書き換える。
`--complete` を付けない `check.sh` は、穴と `sorryAx` への依存を挙げるだけで失敗にしない。
`check.sh --complete` は、穴、`sorryAx` への依存と未確認のモジュールのどれかがあれば失敗する。
命題、定義と予定の依存関係は [Lean の依存関係](lean-dependencies.md) に書く。

四つのスイート golem-driver-pdf-test、golem-driver-page-test、golem-driver-output-test、golem-driver-cli-test は、一つだった golem-driver-test を領域ごとに分けたもので、テストの名前と数は分ける前と同じである（[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) の I1）。
四つは、共通の stanza `driver-suite` の設定と依存を読み、テストを助けるモジュール（`Support` と、ほかのモジュールが読む `PdfSpec`、`LinkSpec` などの `*Spec` のモジュール）を、それぞれの `other-modules` に挙げて組む。
テストを助けるモジュールをパッケージの内部のライブラリにしないので、テストだけの依存の検査（`scripts/ci/test-only-deps.sh`）は変わらない。

プルリクエストの実行が走らせる検査は、[ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md) の実装の前のコミット（`e5dcfc660`）と等しい。
ただし、そのコミットの golem-driver-test は、分けた後の四つのスイートに読み替える。
`scripts/ci/ci-checks.sh` が `ci.yml` から `cabal build` の後の手順とそれを走らせるアーキテクチャ、`cabal test` のスイート、`ci` が待つジョブを一覧にし、`scripts/ci/test.sh` がそのコミットで作った一覧（`scripts/ci/testdata/ci-checks/before-0395.txt`）と比べる（[ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md) の A1）。

プルリクエストも、GHC がモジュールをコンパイルしたときに `dist-newstyle` を保存する（[ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md)、[ADR 0228](adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) の I1 を置き換えた）。
キーは、`main` の族（キーからコミットのハッシュを除いた前の部分）の後に `pr-<番号>-` とコミットのハッシュを続けたものである（[ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md) の I4）。
保存するジョブ `cache-dist` のキーと条件は、[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) の前に保存していた `tests-driver` のランナーと同じである（[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md) の I3）。
同じプルリクエストの次の push は、`restore-keys` の前方一致で自分の最新のものを戻し、それが無ければ `main` の最新を戻す。
ワークフロー `pr-caches.yml` は、`ci.yml` の実行が終わったときとプルリクエストが閉じたときに、`scripts/ci/pr-caches.sh` が選んだキャッシュを消す。
次の番号は [ADR 0395](adr/0395-bring-the-pull-request-ci-under-five-minutes.md) の不変条件の番号で、I2 の「族ごと」と同じ日時の扱いは、ADR の調査の「一組（約 970 MB）」に合わせてこの仕様が決めたものである。

- I1: 開いていないプルリクエストの ref（`refs/pull/N/merge`）のキャッシュはすべて消し、`refs/heads/main` のものは消さない。
- I2: 開いているプルリクエストの `dist-` のキャッシュは、族ごとに作った日時の最も新しいものだけを残す。日時が同じものは ID の大きいほうを残す。
- I3: 残りの合計が 9 GB（10^9 バイト）を超えれば、開いているプルリクエストの `dist-` のキャッシュを作った日時の古いものから、合計が 9 GB 以下になる最小の個数だけ消す。

`pr-caches.yml` の契機（`workflow_run` と `pull_request_target`）は既定のブランチの定義で走るので、プルリクエストはこのワークフローを書き換えられない。
ワークフローは何もチェックアウトせず、`pr-caches.sh` を既定のブランチから API で取る。
`actions: write` は、このワークフローのジョブと `ci.yml` の `caches`（`main` への push だけで走る）にだけ与える。

### Windows のネイティブの検査

ワークフロー `.github/workflows/windows.yml` は、golem を Windows x64 と Linux x64 でそれぞれネイティブに組み、同じ入力からの出力をバイト列で照合する（[root ADR 0668](adr/0668-native-windows-ci.md) のうち Golem の分）。
プルリクエスト、`main` への push、毎日一回の `schedule`、手で始める `workflow_dispatch` で動く。
変更の分類は `ci.yml` の changes ジョブと同じで、文書だけの変更ではビルドとテストを省く。
suite のほかの製品、検査用のロック（[root ADR 0665](adr/0665-suite-lock.md)）、配布の条件は、まだこのワークフローに含めない。

`native` ジョブは、`windows-latest` と `ubuntu-24.04` で同じ手順を PowerShell 7 から動かす。
Windows では、WSL、Wine、コンテナーとクロスビルドを使わない。
GHC 9.10.3 と Cabal 3.18.2.0 で `golem` と golem-cli-test を組み、ランナーのイメージの版、GHC のターゲットとリンカー、rustc の版をログに残す。
チェックアウトの前に Git の改行の変換を止めるので、両 OS のファイルは同じバイト列になる。

Windows の wasmtime と sofel は、`scripts/windows/fetch-deps.ps1` が用意する。
wasmtime は、`scripts/fetch-wasmtime.sh` と同じ版の MSVC 向けの配布物を SHA-256 で確かめて使う。
sofel は、`scripts/fetch-sofel.sh` と同じコミットのソースを、同じ版の Rust で `x86_64-pc-windows-msvc` 向けに組む。
GHC の MinGW のリンカーは Rust の静的ライブラリが使う MSVC の C ランタイムをリンクできないので、二つとも DLL とし、golem は各 DLL を作ったときの import library でリンクする。
組んだ `golem.exe` は、PE の AMD64 であることを確かめ、依存する DLL を一覧にしたうえで、DLL だけを置いた場所からシステムだけの PATH で `golem --version` を動かす。

`native` ジョブは、`scripts/windows/outputs.ps1` で二つの入力から出力を作り、成果物として残す。
一つは [root ADR 0682](adr/0682-bibtex-to-csl-json.md) の I3 の入力を `golem import bibtex` で変換した CSL-JSON で、もう一つは `examples/driver/sample` を `html`、`epub`、`text` の対象へ組んだ出力である。
入力は、名前に空白、日本語、補助平面の文字を含む作業場所へ写してから組む。
一覧の各行は、相対パス、長さ、元のバイト列の SHA-256 と、golem の各実行の終了コードである。
改行、時刻、ZIP の順序は、比較の前に加工しない。

`compare` ジョブは、`scripts/windows/compare.sh` で両 OS の一覧をそれぞれのファイルから計算し直し、二つが等しいことを確かめる。
一覧とファイルの食い違い、空の一覧、片方だけのファイル、長さか SHA-256 の違い、終了コードの違いは、どれも失敗にする。
違いがあれば、最初に違うバイトの位置と両方のハッシュを示す。
比較の前に、`scripts/windows/compare-test.sh` が、改行だけ、ZIP の中の時刻だけが違う負例で比較が失敗することを確かめる（[root ADR 0668](adr/0668-native-windows-ci.md) の `root_adr0668_i1_raw`）。

### パスの描画のベンチマーク

SVG の図版のパスを PDF に描く速さは、`scripts/bench/path-drawing/` の本で測る（[ADR 0439](adr/0439-benchmark-path-drawing.md)）。
本は、1 ページに図形を 1,000 個描く図版を 10 ページ持つ。
図形は直線の多角形と三次のベジェ曲線の閉じた形を半々とし、どれも塗りと線を持つ。
図形は `.emet` のブロックコマンドが作り、SVG の文字列を `data:image/svg+xml,` の `source` の図版として返す。
乱数は、`.emet` の中で線形合同法を `%` と掛け算と足し算で書いて作り、シード値は `manifest.toml` の `[vars]` の `seed` から取る。
同じ `seed` からは、同じ PDF ができる。

`scripts/bench/path-drawing/measure.sh` は、`cabal build exe:golem --disable-tests` で今のコミットの `golem` を作り、毎回 `build/` を消してから `golem build --target pdf` を 5 回走らせ、壁時計の時間の中央値をミリ秒で標準出力の最後の行に出す。
本の和文のフォント（`fonts/ja.otf`）はコミットせず、無ければスクリプトが『蟹工船』（`samples/kanikosen/`）の Noto Serif JP を写す。
記録は `docs/benchmarks/` に置く。
予算の値はまだ決めておらず、CI でも測らない。
CI のランナーの時間のばらつきが大きいためである（[ADR 0181](adr/0181-footnote-heavy-layout-time.md)）。

## モジュール構成

### 依存の図

モジュールの依存の関係を次に示す。
矢印は、元のモジュールが先のモジュールを使うことを表す。
図を読みやすくするため、次の矢印を省いている。

- golem-syntax への矢印：golem-syntax は golem-regex、golem-font、golem-svg、golem-length、golem-geometry、golem-numerals、golem-unicode、golem-fixtures、golem-test-support を除くすべてのモジュールが使うので、golem-parser からの矢印だけを示す。
- golem-length への矢印：golem-length も、golem-syntax と同じく使うモジュール（golem-doc、golem-driver、golem-eval、golem-evaluate、golem-geometry、golem-html、golem-layout、golem-layout-spec、golem-pdf、golem-preflight、golem-project、golem-typeset）が多いので、矢印を省く。
- ほかの依存を通して届く依存の矢印。

```mermaid
flowchart TD
    cli["golem-cli<br/>golem コマンド"]
    lsp["golem-lsp<br/>LSP サーバー"]
    wasm["golem-wasm<br/>PDF を組む wasm の reactor モジュール"]
    driver["golem-driver<br/>パイプラインの束ねと書き出し"]
    evaluate["golem-evaluate<br/>プロジェクトの評価"]
    lint["golem-lint<br/>lint の規則"]
    fmt["golem-fmt<br/>CST の整形"]
    plugin["golem-plugin<br/>wasm のランタイム、取得とロックファイル"]
    project["golem-project<br/>マニフェスト、style.toml、import の解決"]
    regex["golem-regex<br/>正規表現スタイルの照合器"]
    parser["golem-parser<br/>PEG パーサー"]
    eval["golem-eval<br/>式とファイルの評価、プラグインと<br/>Emet の関数の呼び出し"]
    emet["golem-emet<br/>関数の言語 Emet"]
    doc["golem-doc<br/>意味論 IR とプラグインの ABI"]
    assemble["golem-assemble<br/>文書構造（S1）の集約"]
    bibliography["golem-bibliography<br/>参考文献"]
    numerals["golem-numerals<br/>数の表記（最下層）"]
    syntax["golem-syntax<br/>diagnostic とソース位置（最下層）"]
    length["golem-length<br/>長さの型と単位の変換（最下層）"]
    unicode["golem-unicode<br/>書記素と語の分割、文字クラス<br/>ラテン文字のキー（最下層）"]
    geometry["golem-geometry<br/>パスと矩形、閉じたパスの内側"]
    preflight["golem-preflight<br/>プリフライトの設定と検査"]
    subgraph pdfpath["PDF 経路"]
        typeset["golem-typeset<br/>PDF の組版と描画"]
        layoutspec["golem-layout-spec<br/>レイアウト IR"]
        layout["golem-layout<br/>行分割、禁則、改ページ"]
        font["golem-font<br/>シェイピング、サブセット化、埋め込み"]
        pdf["golem-pdf<br/>PDF/X-4 の決定的な直列化"]
        svg["golem-svg<br/>SVG の図版の読み込み"]
    end
    subgraph webpath["Web 経路"]
        html["golem-html<br/>HTML、XHTML と CSS"]
        epub["golem-epub<br/>EPUB のパッケージ"]
    end
    subgraph textpath["テキスト経路"]
        text["golem-text<br/>プレーンテキスト（縦書きと横書き）"]
    end
    subgraph markdownpath["Markdown"]
        markdown["golem-markdown<br/>Markdown の出力と取り込み"]
    end
    assemble --> doc
    assemble --> bibliography
    assemble --> numerals
    assemble --> unicode
    cli --> driver
    cli --> lsp
    cli --> markdown
    doc --> parser
    driver --> epub
    driver --> evaluate
    driver --> markdown
    driver --> text
    driver --> typeset
    emet --> eval
    evaluate --> bibliography
    evaluate --> emet
    evaluate --> lint
    evaluate --> plugin
    epub --> html
    eval --> project
    fmt --> parser
    html --> assemble
    html --> bibliography
    layout --> project
    layoutspec --> project
    lint --> eval
    lsp --> evaluate
    lsp --> fmt
    lsp --> preflight
    markdown --> assemble
    markdown --> bibliography
    pdf --> geometry
    svg --> geometry
    wasm --> driver
    plugin --> eval
    preflight --> pdf
    preflight --> project
    project --> assemble
    project --> geometry
    project --> regex
    text --> assemble
    text --> bibliography
    typeset --> font
    typeset --> html
    typeset --> layout
    typeset --> layoutspec
    typeset --> preflight
    typeset --> svg
    parser --> syntax
```

PDF 経路のモジュールだけが、レイアウト IR、シェイピング[^shaping]、フォントのサブセット化[^subset]を扱う。
プラグイン[^wasm]は wasm のモジュールとして配布し、取得した配布物のハッシュをロックファイルに記録する。

### 依存の少ないモジュール

いくつかのモジュールは、依存を小さく保つ。

- golem-length は長さの型 `Sp`、単位の変換、長さと十進の数の表記を持ち、golem のどのパッケージにも依存しない（[docs/adr/0114](adr/0114-sp-in-a-length-package.md)）。
- golem-font は長さを持たず、位置と寸法をフォントの単位で返すので、golem-length に依存しない。
- golem-markdown は、Markdown の出力（[root ADR 0606](adr/0606-markdown-output-target.md)）と取り込み（[root ADR 0607](adr/0607-import-markdown-as-golem-source.md)）を持つ。
  取り込みは、ソフトな改行を空白にするかを文字クラスで決めるので、golem-unicode に依存する。
  golem-cli は取り込みのコマンドだけを持ち、解析と変換は golem-markdown にある。
- golem-unicode は base、containers、text だけに依存し、golem のどのパッケージにも依存しない（[docs/adr/0411](adr/0411-segment-graphemes-and-words-in-haskell.md)）。
  UAX #29 の拡張書記素クラスタの分割（`Golem.Unicode.Grapheme`）と語の境界（`Golem.Unicode.Word`）、一般カテゴリが L か N かの判定（`Golem.Unicode.Category`）、JLReq の文字クラス（`Golem.Unicode.CharClass`）を持つ。
  ラテン文字のソートキーは `Golem.Unicode.Latin` が作り、golem-assemble が名前の並べ替えに使う（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
  `Golem.Unicode.Script` は Unicode 17.0.0 の Script が Han、Hiragana、Katakana のいずれかに当たるかを判定する。
  golem-assemble の `authorNeedsSortKeyWarning` は、その判定を使って、著者順の一覧に載る第一著者の姓に並べ替えのキーが必要かを返す。
  これらは Haskell の純粋な関数であり、FFI を使わないので、wasm でもそのまま組める。
  分割の規則は libgrapheme 3.0.0 の実装に倣い、字の性質の表は Unicode 17.0.0 のデータから `scripts/gen-unicode-segmentation.sh` が生成する。
  golem-html と golem-unicode のライブラリが golem-layout と golem-project に依存しないことは、`scripts/ci/test.sh` が `.cabal` を読んで確かめる。
- golem-geometry は base、text、golem-length だけに依存し、パスと矩形の型、パスのデータの読み込み、曲線を折れ線に直すことと、閉じたパスの内側の区間を持つ（[root ADR 0437](adr/0437-paths-and-the-box-model.md)、「パスとボックスモデル」）。
  計算は整数と有理数だけで行う。
  golem-geometry のライブラリが base、text、golem-length だけに依存することは、`scripts/ci/test.sh` が `.cabal` を読んで確かめる。
  golem-pdf、golem-project、golem-layout、golem-layout-spec、golem-svg、golem-typeset が golem-geometry に依存する。
- golem-regex は base、text、containers、array だけに依存する正規表現の照合器である（[docs/adr/0015](adr/0015-regex-styles.md)）。
- golem-svg は base、bytestring、containers、text と、golem-color、golem-geometry だけに依存し、SVG の図版を PDF に描ける形に読む（[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)、[root ADR 0496](adr/0496-share-the-paint-types-of-paths.md)、仕様は [golem-svg の仕様書](golem-svg/specifications.md)）。
  golem-pdf は golem-svg に依存せず、golem-typeset が golem-svg の描画を golem-pdf の描画に直す。

### golem-eval の値の核

golem-eval は、式文脈の評価、ファイル内の評価、プラグインと Emet の関数の呼び出しを一つのパッケージに持つ（[root ADR 0615](adr/0615-keep-golem-eval-one-package-and-fence-its-value-core.md)）。
その中の七つのモジュールを、値の核とする。
値の核は、`Golem.Eval.Value`、`Golem.Eval.Builtin`、`Golem.Eval.LiteralChecks`、`Golem.Eval.Number`、`Golem.Eval.Functions`、`Golem.Eval.Expr`、`Golem.Eval.Analysis` である。
値の核は、`.gm` の式と Emet の関数が共有する値の意味を持つ。

値の核とファイルの評価の境は、import の向きで決まる。
値の核のモジュールは、golem-eval の中では値の核のモジュールだけを import する。
golem-emet と golem-plugin のライブラリは、golem-eval のうち値の核のモジュールだけを import し、ファイルの評価（`Golem.Eval.File.*` など）を使わない。
golem-lint、golem-evaluate、golem-lsp、golem-driver、golem-cli と、テストスイートは、この境の制限を受けない。
Emet の関数の表（`FunctionTable`）は、golem-evaluate が golem-emet の `functionNamespaces` で埋めるので、golem-eval は golem-emet に依存しない。

この境は、`scripts/ci/test.sh` の `eval_value_core` が `.cabal` とソースの import の行を読んで確かめる。
値の核にモジュールを足すときは、関数の中の一覧も変える。

### golem-doc と、そこから分けたモジュール

golem-doc は意味論 IR とプラグインの ABI（`schema/golem-doc.cddl`）だけを持つ。
文書構造（S1）の集約は golem-assemble、参考文献の読み込みと書式は golem-bibliography、漢数字、丸数字、番号の書式は golem-numerals が持つ（[ADR 0173](adr/0173-rc4-refactoring.md)）。

依存の向きは、次のように決まっている。
golem-numerals は golem のどのパッケージにも依存せず、golem-bibliography は golem-syntax、golem-numerals、golem-unicode だけに依存する（[root ADR 0498](adr/0498-read-style-without-golem-assemble.md)）。
golem-doc はこの三つに依存せず、golem-bibliography と golem-numerals は golem-doc に依存しない。
`manifest.toml` と `style.toml` を読む golem-project は、golem-assemble と golem-doc に依存しない（[root ADR 0498](adr/0498-read-style-without-golem-assemble.md)）。
golem-project が読む番号の書式（`Golem.Numerals.ListMarkers`）、見出しと図表の題の書式と注の番号を振り直す範囲（`Golem.Numerals.Numbering`）は golem-numerals が、参考文献のスタイルの宣言（`Golem.Bibliography.Style`、`Golem.Bibliography.Formats`、`Golem.Bibliography.Names`）は golem-bibliography が持つ。
golem-assemble の `Golem.Assemble.ListMarkers` は、文書のリストの項目と、書式で書けない番号の診断だけを持つ。
この向きは、cabal が解決した計画を読む `scripts/ci/doc-deps.sh` が CI の `build` ジョブで確かめる。

参考文献の宣言の差し込み片は、golem-bibliography の `Golem.Bibliography.Formats` が読み、値を引く関数を受けて展開する（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
使える差し込みの名前は呼出側が渡し、数の表記と括弧のエスケープは共通の書式の処理を使う。
必須の値が無い片は句読点ごと省き、`?` のある差し込みは値だけを省く。
数として読めない値には数の表記を当てず、そのまま書く。

`renderBibliographyFragmentsDeferring` は、欄の値とリテラルの断片を分け、欄名を保持する。
片を省く規則と数の表記は一つの関数だけが持ち、書式の解釈を二重に持たない。
値を引く関数には、差し込みで明示した数の表記も渡す。
呼出側は、`{month}` に月名を、`{month:kanji}` に数の月を返せる。
必須の値が無いかどうかも、その差し込みの表記で選んだ値で判定する。
`bibliographyEntryParts` は、断片の欄名に対応する文字スタイルを `EntryStyled` にし、句読点はスタイルの外に保つ。
`URL` の欄は `EntryUrl` を保ち、文字スタイルの中でも従来の URL の扱いを使う。
HTML と EPUB は欄の文字スタイルを `cs-` のクラスにし、PDF は `CharStyle` のインラインにする。
テキストは文字スタイルの中の文字を出す。

宣言向けの書誌データは、golem-bibliography の `decodeCslRecords` で読み、`recordText`、`recordNames`、`recordDate` から欄を引く（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
編者と DOI などの欄、名前ごとの `golem-sort-key` も保持する。
既定の書式が `recordEntry` で引く項目の形、読み込む順、不正な文字の検査は従来と同じである。

`[bibliography]` の名前と宣言の構造は、`Golem.Project.Bibliography` が読み、`Style` の `stBibliography` に保持する（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
宣言の型 `Golem.Bibliography.Style` は、キーの省略と空の値を区別し、言語ごとの部分的な上書きも保持する。
書式の誤りは値ごとの G03304、無いスタイルの選択は G03303、決まった名前の再定義は G03305 にする。
キーの型の誤りは G03142、範囲の誤りは G03143 にする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

宣言の必須キーと名前の省略の検査は `Golem.Project.BibliographyRequirements` が行う（[root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)）。
`parseStyle` は、未選択の宣言と基礎の宣言も検査し、必須キーの不足を G03166 にする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
名前の表では、`max` のない表の省略の指定（`use-first`、`use-last`、`et-al`）と、`max` を超える保持数の合計を G03144、`max` のある表に無い `use-first` と `et-al` を G03166、範囲の外の数を G03143 にする。
引用のロケーターにラベルが要るのに参考文献のスタイルを宣言していなければ、その引用の位置で G03166 とする。
書いた文献種別の差し込みが名前を参照するときは、一覧の有無によらず、その名前の書式も検査する。
必須キーを検査する API は、`sort` が `author` を含む宣言と `citation-sort = "author-year"` の型付きの宣言について、名前の表示や書誌データの明示したキーによらず、`names.author.part-delimiter` を必須にする（[root ADR 0480](adr/0480-complete-bibliography-sorting-and-conditional-formats.md)）。
ソートだけのために名前の表示用の設定を要求せず、区切りの空文字列も保持する。
通常の CLI は、実際に使う文献について本の言語の並べ方と文献の言語の名前の設定を合成した後にも必須キーを検査する。
実際に一覧で使う文献種別と位置ラベルの検査は、`bibliographyRequiredChecks` に使用状況を渡す API である。
通常の CLI は、実際に使う文献種別と位置ラベルの不足も検査し、自作の宣言による引用と一覧を組む。

`resolveBibliographyNames` と `resolveBibliographyShortNames` は、必須キーを検査してから、ほかのスタイルの値を借りずに名前のオプションを作る。
`max` の省略は人数の上限なし、`use-last` の省略は 0、`pair-delimiter` の省略は `last-delimiter` と同じにする。
上限を超えたときは、先頭と末尾の名前をそれぞれ通常の `delimiter` で組み、その間に `et-al` の文字列を一度だけ入れる。
元の第一著者だけを姓先にする書式では、末尾の名前だけを残しても、その名前を第一著者として組み直さない。

`bibliographyForLanguages` は、本の言語で引用全体の並べ方や囲みを、各文献の言語で個々の名前や差し込みを解決する API である。
言語タグの ASCII の大文字小文字を区別せず、`ja`、`ja-JP` のように粗い指定から細かい指定へ重ねる。
このため、一つのスタイルの `languages` に、`en` と `EN` のように ASCII の英小文字にすると同じになるキーが二つ以上あれば、どちらを重ねるかが決まらないので、そのキーのすべてを G03165 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`joinBibliographyCitations` は、個々の引用を区切りで連結し、文字列の `citation-prefix` と `citation-suffix` で全体を一度だけ囲む。
空の引用しかなければ囲みも出さず、値を原稿や HTML として読み直さない。

名前の書式は golem-bibliography の `Golem.Bibliography.Names` が、解決済みのオプションを受けて組む（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
姓名の順、頭文字、名前の列の区切りと人数の上限を扱い、頭文字には書記素クラスタを使う。
省略を示す接尾の文字列は、前の空きや区切りも含め、呼出側が指定する。
この API は、宣言で省略したキーの既定値を決めない。

`bibliographyEditorLabel` は、明示した単数と複数のラベルから編者の人数に合うものを返し、編者がいなければ値を返さない。

文献の並べ替えは `Golem.Assemble.BibliographySort` が、項目とそのキーを一緒に動かす安定ソートで行う。
著者のキーは、明示した読み、無ければ指定の区切りでつないだ姓と名から作り、小文字にしてラテン文字の正準分解による発音区別符号を除く。
`author` のキーは、文献の著者ごとのキーを書いた順に並べた列であり、列を辞書式の順で比べる（[root ADR 0488](adr/0488-year-suffixes-by-citation-order-and-single-authors-first.md)）。
`bibliographyYearSuffixes` は、文献キー、引用の順の番号、組を受け取り、2 件以上がある同著者同年の組に、番号の小さい順に `a`、`b` などの年の接尾辞を割り当てる。
同じ文献キーが何度か現れるときは、最も小さい番号を使う。

ページ範囲の数の終端は、`Golem.Assemble.BibliographyRanges.formatBibliographyRange` が組む。
0 以上の二つの終端と、方式と区切り文字列を呼出側が渡す。
`full` は終端を略さず、`minimal` は同じ桁数の昇順の範囲で共通する上の桁を終端から省く（`284-7` など）。

ラテン文字の表は Unicode 17.0.0 の `UnicodeData.txt` と `Scripts.txt` から `scripts/gen-unicode-latin.sh` で作り、両入力の SHA-256 を固定する。

部分宣言の上書きは、`overlayBibliographyStyle` と `overlayBibliographyNames` が行う。
明示した空文字列、空配列、`false`、ゼロは上書きの値として保ち、書かなかったキーは引き継ぐ。
種類ごとの書式、名前の書式、言語の表は、キーごとに重ねる。

一次資料の書誌例は、`modules/golem-project/test/fixtures/bibliography/` の TOML 宣言と CSL-JSON を読み、差し込み片と名前と範囲の API で組んで照合する。
IEEE、NLM、SIST の論文の 3 例と、Mouton の Heller の章の 1 例を対象にする。
対照用の宣言の名前の上限は、各書誌例の人数を明示した値である。

### golem-evaluate と golem-driver

プロジェクトの評価は golem-evaluate が、書き出しは golem-driver が持つ（[root ADR 0434](adr/0434-split-evaluation-from-golem-driver.md)）。
golem-evaluate は、評価の結果の型 `Evaluated` と、評価の関数（`evaluateProject`、`evaluateProjectWith`、`evaluateLoose`）と、評価の結果の補助（`docStyles`、`localStylesOf`、`runningVars`、`assetRefs`、`metadataValues` など）を `Golem.Evaluate` に持つ。
プラグイン、関数、柱の変数、詩の行番号、lint、diagnostic の説明は、`Golem.Evaluate.Plugins`、`Golem.Evaluate.Functions`、`Golem.Evaluate.ProjectVars`、`Golem.Evaluate.Verse`、`Golem.Evaluate.Lint`、`Golem.Evaluate.Explain` にある。
golem-driver は golem-evaluate に依存し、評価した本から PDF、HTML、EPUB、プレーンテキスト、page-map を書き出し、プリフライトを組み立てる。
`Golem.Driver` は、golem-evaluate の評価の関数と型と補助を export し直すので、golem-cli と golem-wasm は `Golem.Driver` からそのまま使える。
移した下位のモジュールは、`Golem.Evaluate.*` の名前でだけ見える。

golem-lsp のライブラリは、golem-driver ではなく golem-evaluate に依存する。
そのため、golem-lsp のライブラリを組むのに、組版のパッケージは要らない。
golem-evaluate のライブラリは golem-driver、golem-typeset、golem-font、golem-layout、golem-html、golem-epub、golem-pdf に届かない。
golem-lsp のライブラリは、golem-pdf を除くこれらに届かず、golem-pdf には golem-preflight を通して届く。
この向きも、`scripts/ci/doc-deps.sh` が確かめる。

### golem-emet と golem-evaluate

golem-emet は関数を書く言語 Emet（`.emet`）の読み込み、型の検査、評価、整形を持ち、数の演算を golem-eval と共有する（[docs/adr/0160](adr/0160-emet-function-language-core.md)、仕様は [golem-emet の仕様書](golem-emet/specifications.md)）。
また、golem-emet は `tett23/emet` の静的ライブラリを `Golem.Emet.Embed` として包み、`golem` パッケージの prelude（`golem::types`、`golem::inline`、`golem::block`、`golem::layout`、`golem::pdf`、`golem::file`、`golem::setting`、`golem::prelude`）と `allowed_effects` の制限（`GolemSetting` などのホストエフェクトのみを許可）、ならびに `@inline`、`@block`、`@filter`、戻り値型による公開種別判定（`resolveExportKind`）、および名前付き引数と `@default` 既定値解決（`callEntryNamed`）を提供する（[root ADR 0659](adr/0659-embed-tett23-emet.md)、[root ADR 0730](adr/0730-update-emet-pin-and-embed-export-conventions.md)）。
さらに、`golem migrate` は `.emet` ファイルも対象とし、規則 `emet-tett23-0731` により、旧記法の `.emet` を同梱の Emet（`tett23/emet`）の記法に書き換える（[root ADR 0731](adr/0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md)、[root ADR 0802](adr/0802-keep-migrated-emet-loadable.md)）。
文字列、文字リテラル、コメントの中は、書き換えも検査もしない。
書き換えるのは次のとおりである。

- `pub inline`、`pub block`、`pub filter` を、`@inline`、`@block`、`@filter` の行と `pub` の行にする。引数の既定値は `@defaults(…)` に移す。
- `Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting` の `import Golem.X` のうち、最初の行を `import golem_host` にし、残りの行を消す。既に `import golem_host` があれば、すべて消す。行末のコメントは残す。
- `import Golem.X` のあるファイルの、旧ライブラリの公開の型と構築子の修飾名を、今の名前にする。`Inline.Text` は `Text` に、`Layout.Item` は `DrawingItem` に、`Inline.Span` は `InlineSpan` に、`Block.PathFill` は `Fill` に、`Setting.Kanji` は `SettingKanji` に、`Pdf.Fill` は `PdfFill` になる。
- `import Golem.X` のあるファイルの `Setting.writingMode` と `Setting.verticalNumbers` を、`(setting::writingMode ())` と `(setting::verticalNumbers ())` にする。ほかの小文字で始まる修飾名は変えない。

三項演算子 `? :` は、同梱の Emet でも同じ記法なので変えない。
次の構文は書き換えず、位置と直し方を示した `G03403` で拒否し、どのファイルも変えない。

- `Varargs`、`pub fn`、`pub book`。
- `import Golem.X` のあるファイルの、大文字で始まる修飾名のうち、旧ライブラリの公開の型でも構築子でもないもの。
- 書き換えた後の名前と同じ名前の型か構築子の宣言。
- `import Golem.X` のあるファイルの `import golem::x`。
- `as` や括弧の付いた `import Golem.…` と、上の六つのほかのモジュールの `import Golem.…`。

型の違い（`Nat` と `Int`、`IndexMark` の引数など）は直さず、次の `golem build` が Emet の誤りとして示す。
旧 `Golem.Emet` 固有 diagnostic コード（`E01105`、`E02103`、`E05104`、`E05109`）は `tett23/emet` の `emet/E0xxxx` 体系へ対応づけて通常組版の切り替え後に新規送出を停止し、Haskell 実装撤去時に番号を再利用禁止のまま廃止する（境界コード `G03003`、`G03401`〜`G03403`、`E06130`〜`E06134` は Golem 境界として存続する）。
さらに、`extensions/recipes.toml` と `extensions/recipes/` にある実用レシピの目録を `Golem.Emet.Recipes` で読み込み、ID の重複、依存の循環、領域外のパス、SHA-256 の不一致を検査した上で重複なく複製する（[root ADR 0669](adr/0669-emet-recipes.md)）。
golem-emet は golem-doc にも依存し、意味論 IR を `.emet` のデータ型に写す（[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)）。
golem-evaluate は golem-emet に依存し、関数の要求を処理するハンドラを持ち、`.gm` が使う関数の表を golem-emet から作る（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)、[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)、[root ADR 0434](adr/0434-split-evaluation-from-golem-driver.md)）。
関数の表の型は golem-eval が持ち、golem-eval は golem-emet に依存しない。

golem-driver は、リポジトリの根の `VERSION` を、golem-evaluate は `docs/diagnostics/` の文書を、`scripts/gen-embedded.sh` が生成してコミットしたモジュール（`Golem.Driver.Version.Embedded` と `Golem.Evaluate.Explain.Embedded`）で埋め込む（[ADR 0203](adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)、[root ADR 0434](adr/0434-split-evaluation-from-golem-driver.md)）。
golem-layout は、分綴のパターンと例外のファイル（`data/hyphenation/` の `.pat.txt` と `.hyp.txt`）を、同じスクリプトが生成してコミットした言語ごとのモジュール（`Golem.Layout.Hyphenation.<言語>.Embedded`）で埋め込む（[root ADR 0779](adr/0779-embed-hyphenation-patterns-without-template-haskell.md)）。
生成したモジュールが元のファイルとバイト単位で一致することは、golem-driver と golem-layout のテストと、CI の `build` ジョブが確かめる。
golem のどのパッケージも、Template Haskell を使わない（[root ADR 0779](adr/0779-embed-hyphenation-patterns-without-template-haskell.md)）。
golem-font に依存するパッケージで使うと、wasm で組めない。
wasm の GHC は Template Haskell の splice を評価するときに依存のパッケージを読み込み、golem-font が import する例外処理のタグ `__c_longjmp` を扱えないためである。

golem-html は golem-project に依存せず、golem-driver が `style.toml` の値を golem-html の設定の型に直す（[ADR 0090](adr/0090-html-settings-conversion-stays-in-driver.md)）。

### テストと開発だけに使うパッケージ

`modules/` には、図に含めない開発用のパッケージが三つある。

`modules/golem-fixtures` は、テストの fixture の原文を Golem の原稿に変換する開発用の実行ファイルなので、図に含めない。
golem の実行ファイルはこのパッケージに依存せず、このパッケージはリリースの配布物にも入らない（[docs/adr/0023](adr/0023-fixture-converters-without-python.md)）。
青空文庫の変換の `aozora-prose` と `aozora-verse` は、行の頭か途中の `［＃地付き］` を注記の位置の `[fill]` に、`［＃地からN字上げ］` を注記の位置の `[fill]` と行末の `[aki Nzw]` にする（[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)）。
`［＃ここから地付き］` から `［＃ここで地付き終わり］` までと、`［＃ここから地からN字上げ］` から `［＃ここで字上げ終わり］` までは、範囲の各行の頭に `[fill]` を置き、字上げでは行末に `[aki Nzw]` を置く。
N は全角の数字も半角の数字も読む。
地付きの行が行の長さを超えて折り返すときは、最初の行だけが寄る。
`aozora`（Classic）は、[docs/adr/0026](adr/0026-ten-public-domain-fixtures.md) のとおり、これらの注記を捨てる。

`modules/golem-test-support` は、テストスイートだけが使うテストの補助のパッケージなので、図に含めない。
二つ以上のパッケージのテストが使う、次のような補助を持つ。

- `Golem.TestSupport.ExternalTool`：外部ツールを使うテストの補助。
- `Golem.TestSupport.Parallel`：いくつもの capability で動作を同時に走らせる補助。
- `Golem.TestSupport.TimeLimit`：golem-pdf と golem-svg のテストの時間の上限を、プロセスの CPU 時間と実時間の二つで測る補助（[docs/adr/0091](adr/0091-cpu-time-limits-in-pdf-and-svg-tests.md)）。
  上限の `hangLimits` は、ネイティブでは CPU 時間 60 秒、実時間 300 秒である（[docs/adr/0091](adr/0091-cpu-time-limits-in-pdf-and-svg-tests.md)）。
  wasm32 では、CPU 時間 600 秒、実時間 1200 秒である。
  どちらの値を使うかは、実行のときの環境の変数ではなく、コンパイルのときに `wasm32_HOST_ARCH` で決める（[docs/adr/0388](adr/0388-widen-the-time-limits-of-tests-on-wasm32.md)）。
- `Golem.TestSupport.Watchdog`（`watchTests`）：`-threaded` のテストのスイートが止まったときに、Haskell のランタイムの外の POSIX のスレッドで実時間を測り、走っていたテストの名前を書いてプロセスを止める補助。
  golem-driver-parallel-test がこれを使う（[docs/adr/0117](adr/0117-watchdog-outside-the-runtime-for-threaded-tests.md)）。
  wasm32 にはスレッドがないので、見張りを始めずにテストを走らせ、止まったスイートは `wasm-tests.yml` がプロセスの外から 1800 秒で打ち切る。
  見張りは、tasty の `withResource` のリソースを作る処理と片づける処理も包み、そのあいだを「最後のテストが終わってからの時間」に数えない（[root ADR 0528](adr/0528-let-the-watchdog-watch-the-acquisition-of-resources.md)）。
  リソースを作り終えるか片づけ終えると、その時から数え直す。
  リソースを作る処理と片づける処理には見張りの上限を当てず、時間の上限はスイートの打ち切りだけである。
  見張りが止めるときにリソースを作っているか片づけている最中なら、テストの行の後、ランタイムの心拍の行の前に、リソースごとに `watchdog: a resource of the group "<グループ>" is being acquired or released, for <秒> seconds` の行を書く。
  `<グループ>` は、リソースを包む `testGroup` の名前を、外側から `/` でつないだものである。
  見張りがプロセスを止めるときは、走っていたテストの名前とランタイムの心拍の行の後、`watchdog: aborting the process` の行の前に、子のプロセスとスレッドの行を書く（[docs/adr/0501](adr/0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md)）。
  Linux では、このプロセスを親に持つ子のプロセスごとに、`watchdog: child <pid> (<名前>) state <状態> wchan <wchan>` の行と、その子の各スレッドの `watchdog: child <pid> thread <tid> (<名前>) state <状態> wchan <wchan>` の行を書く。
  子の後に、このプロセスの各スレッドの `watchdog: thread <tid> (<名前>) state <状態> wchan <wchan>` の行を書く。
  `<状態>` は `/proc/<pid>/stat` の状態の文字（`S`、`Z` など）、`<wchan>` は `/proc/<pid>/wchan` の値で、スレッドが眠っているカーネルの関数の名前か、走っているスレッドでは `0` である。
  子が無いときは、子の行の代わりに `watchdog: no child process` を一行書く。
  子、一つの子のスレッド、このプロセスのスレッドは、それぞれ 64 までを書く。
  超えた数は、64 の行の直後に、`watchdog: <数> more child processes are not listed`（子）、`watchdog: <数> more threads of <pid> are not listed`（その子のスレッド）、`watchdog: <数> more threads of this process are not listed`（このプロセスのスレッド）の行で書く。
  `<名前>`、`<状態>`、`<wchan>` の値を読めないときは `?` と書く。
  子の `stat` を読めないときは、その子の行を書かない。
  `/proc/self/stat` を開けないとき（macOS など）は、`watchdog: no /proc, so the processes are not listed` の一行だけを書く。
  golem-test-support の cabal のフラグ `debug-rts`（既定は無効）を有効にすると、見張りは、子のプロセスとスレッドの行の後、`watchdog: aborting the process` の行の前に、Haskell のスレッドの一覧を書く（[root ADR 0520](adr/0520-dump-every-thread-when-the-watchdog-fires-in-ci.md)）。
  見張りは、`rts_pause` で Haskell のランタイムを止め、`watchdog: the Haskell threads, by printAllThreads of the debug RTS:` の行を書き、debug の RTS の `printAllThreads` でスレッドごとの番号、状態、止まっている理由を書く。
  `rts_pause` が 10 秒で戻らないときは、一覧の代わりに `watchdog: the Haskell threads are not listed: the runtime did not pause in 10 seconds` を書いて止める。
  `-threaded` でないスイートでは、ランタイムを止められないので、一覧の代わりに `watchdog: the Haskell threads are not listed: the runtime is not threaded, and cannot be paused` を書く。
  フラグを無効にした見張りの動きと出力は、フラグが無かったときと同じである。
  `printAllThreads` は debug の RTS にだけあるので、フラグを有効にしたときは、見張りを使うスイートを `-debug` でリンクする（[root ADR 0523](adr/0523-run-the-debug-rts-suites-only-at-night.md)）。
  そのため、見張りを使うスイートを持つ四つのパッケージ（golem-cli、golem-driver、golem-emet、golem-test-support）は、どれも同じ名前のフラグ `debug-rts`（既定は無効）を持つ。
  フラグを有効にすると、そのパッケージの見張りを使う test-suite の節（`scripts/ci/debug-rts.sh suites` の 9 つ）にだけ `ghc-options: -debug` が付き、ライブラリと実行ファイルの節（golem-cli の golem など）には付かない。
  9 つは、`watchTests` を呼ぶ 8 つのスイート（golem-cli-test、golem-driver-cli-test、golem-driver-output-test、golem-driver-page-test、golem-driver-parallel-test、golem-driver-pdf-test、golem-emet-test、golem-test-support-test）と、golem-test-support-debug-rts-test である（[root ADR 0529](adr/0529-add-a-ninth-suite-that-checks-the-thread-list.md)）。
  `scripts/ci/test.sh` は、Cabal の各 `test-suite` の `main-is` を調べ、この 9 つが夜間の一覧と一致することを確かめる。
  golem-test-support-debug-rts-test（`-threaded`、`-N`）は、フラグを有効にしたときは、上限を 2 秒にして眠るテストで一覧が出ることと、`rts_pause` が戻らないときに一覧なしで止まることを確かめる（0520 の I1）。
  フラグを無効にしたときは、同じテストで一覧が出ないことを確かめる（0520 の I2）。
  ほかの test-suite は、フラグを有効にした golem-test-support をリンクできないので、フラグを有効にしたビルドでは組まない。
  フラグを有効にするのは、毎晩のワークフロー `.github/workflows/debug-rts-nightly.yml` だけで、プルリクエストの CI、ローカルの開発、リリースの成果物は有効にしない。
  このワークフローは、毎晩（`main` が前の成功から変わった日）と手での起動（`workflow_dispatch`）で、x86-64 と aarch64 の実行機で動く。
  `scripts/ci/debug-rts.sh config` が書く各パッケージの `flags: +debug-rts` の行を `cabal.project.local` に足し、9 つのスイートだけを組む。
  組んだ後に、`scripts/ci/debug-rts.sh check` が、`+RTS --info` の `RTS way` で、golem が debug の RTS でないことと、9 つのスイートが debug の RTS でリンクされたことを確かめる。
  スイートは、`SUITE_LIMITS` を空にして、スイートの時間の上限（`scripts/ci/suite-limits.tsv`）なしで走らせる。見張りの 300 秒は残り、スイートの打ち切りは `SUITE_TIMEOUT` で 1200 秒にする（[root ADR 0705](adr/0705-lift-the-suite-stop-of-the-debug-rts-nightly.md)）。プルリクエストの CI は `SUITE_TIMEOUT` を渡さず、打ち切りは既定の 600 秒のままである。
  失敗した脚は、`.github/workflows/ci-failure.yml` が `定期の CI の失敗: debug-rts-nightly.yml/<ジョブの名前>` の `ci-failure` の issue にする（[root ADR 0706](adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)、[dotfiles ADR 0166](https://github.com/tett23/dotfiles/blob/master/docs/adr/0166-accept-adrs-with-measured-conditions.md)）。
  テストの出力と各スイートのログは、ワークフローの成果物 `debug-rts-<実行機>` として 30 日残る。
  止まりを捕まえたら、スレッドの一覧を [docs/research/2026-12-03-watchdog-hang-haskell-threads.md](research/2026-12-03-watchdog-hang-haskell-threads.md) に足す。
  golem-cli-test も木の全体を `watchTests 300` で包む（aarch64 の CI で一度止まったため。[docs/adr/0117](adr/0117-watchdog-outside-the-runtime-for-threaded-tests.md) の「実装しないこと」）。
  golem-driver の共通の節 `driver-suite` を取り込む四つのスイート（golem-driver-pdf-test、golem-driver-page-test、golem-driver-output-test、golem-driver-cli-test）も、木の全体を `watchTests 300` で包む（aarch64 の CI で golem-driver-output-test が一度止まり、四つは同じ RTS の設定を持つため。[docs/adr/0500](adr/0500-watch-the-threaded-driver-test-suites.md)）。
  CI の `scripts/ci/driver-watchdog.sh` が、四つの `main =` の行に `watchTests 300` があることを確かめる。
  golem-emet-test も木の全体を `watchTests 300` で包み、aarch64 の GHC の不具合（GHC の issue #28001）を避けるために、`localOption (NumThreads 1)` でテストを一つずつ走らせる（[docs/adr/0207](adr/0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)）。
  golem-cli-test と golem-driver-pdf-test も、同じ形の `watchTests 300 (localOption (NumThreads 1) tests)` でテストを一つずつ走らせる（[root ADR 0521](adr/0521-run-the-hanging-suites-one-test-at-a-time.md)）。
  二つのスイートを一つずつ走らせるのは、CI でテストのスレッドが一本だけ戻らずに止まったためである。
  止まりの原因は決まっておらず、同じ GHC の不具合の系統と見ている。
  GHC の不具合が直った版を使うか、[root ADR 0520](adr/0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) の証拠で原因が分かったら、ADR で `NumThreads 1` を外す。
  `scripts/ci/test.sh` が、二つのファイルにこの形があることを確かめる。
- `Golem.TestSupport.CssCascade`：段落スタイルのアキのテストのために、`style.css` のカスケードを評価する小さな評価器（[docs/adr/0217](adr/0217-html-spaces-of-paragraph-styles-redefined-in-files.md)）。
  golem-html-test と golem-driver-page-test がこれを使い、評価器そのもののテストは golem-test-support-test が持つ（[docs/adr/0248](adr/0248-move-the-css-cascade-of-the-tests-into-golem-test-support.md)）。

golem-test-support の依存は、次のように限る。
このパッケージは、golem のパッケージ（`modules/` の golem-\*）に、直接にもほかのパッケージを通しても依存しない。
Hackage のパッケージには依存してよいが、`cabal.project.freeze` で版を固定してあり、いずれかのテストスイートがすでに依存しているものに限る（[docs/adr/0087](adr/0087-test-support-dependencies-and-shared-fixtures.md)）。
golem の実行ファイルはこのパッケージに依存せず、このパッケージはリリースの配布物にも入らない。
リポジトリのライブラリと実行ファイルがこのパッケージに依存しないことと、このパッケージが golem のパッケージに依存しないことは、cabal が解決した計画を読む `scripts/ci/test-only-deps.sh` が CI の `build` ジョブとリリースの `package.sh` で確かめる（[docs/adr/0028](adr/0028-shared-test-support-package.md)、[docs/adr/0087](adr/0087-test-support-dependencies-and-shared-fixtures.md)）。

`modules/golem-doc-gen` は、意味論 IR の hedgehog の生成器を持つ、テストスイートだけが使うパッケージなので、golem-test-support と同じく図に含めない（[ADR 0191](adr/0191-semantic-ir-generator-module.md)）。
`Golem.DocGen` の一つのモジュールが `genDocument`、`genInline`、`genExpr`、`genInt64` を公開し、golem-driver-cli-test がこれを使う。
ライブラリは golem-doc、golem-length、golem-parser、golem-syntax に依存する。

生成器を使う性質のテストは、golem-doc-gen が持つ。
golem-doc の CBOR と CDDL の性質のうち生成器を使う五つは、golem-doc のテストでなく golem-doc-gen のテストが持つ（[ADR 0197](adr/0197-move-generator-properties-to-golem-doc-gen.md)）。
golem-doc のテストは、golem-doc に依存する golem-doc-gen に依存できないからである（cabal の依存の解決がパッケージの循環として退ける）。
golem-doc-gen のテストは、`BlockBody` と `InlineF` の構成子の種類を `_` を使わない `case` で数え、生成した文書のうち、どの種類も少なくとも 1% に現れることを hedgehog の `cover` で求める。
IR に構成子を足すと、このテストがコンパイルできなくなるか、生成器がその構成子を作るまで落ちる。

golem-doc-gen の依存の検査は、golem-test-support と一部だけ同じである。
リポジトリのライブラリと実行ファイル（golem-test-support と golem-doc-gen のものを除く）がこのパッケージに届かないことも、`scripts/ci/test-only-deps.sh` が確かめる。
golem のパッケージに依存しないことの検査は golem-test-support だけに当て、golem-doc に依存する golem-doc-gen には当てない。

どのパッケージのどのコンポーネント（library、executable、test-suite、benchmark）も、`build-depends` に宣言した golem-\* のパッケージを、そのコンポーネントのソースで使う（[root ADR 0493](adr/0493-use-every-declared-golem-dependency.md)）。
使うとは、`hs-source-dirs` の下（フラグで切り替える置き場を含む）のどれかの Haskell のファイルが、そのパッケージのライブラリの `exposed-modules` のモジュールを少なくとも一つ import することである。
宣言は、コンポーネントが `import` で取り込む `common` の節のものも数え、`if` のどの枝のものも数える。
CI の `changes` ジョブの `scripts/ci/used-deps.sh` が、`.cabal` とソースの `import` の行を突き合わせて確かめる。
宣言を使っていないコンポーネントがあれば、パッケージ、コンポーネント、依存の名前を一行ずつ標準エラーに書き、終了コード 1 で終わる。
注釈の中の `import` は数えず、CPP の `#if` の中の `import` は、枝が有効か無効かによらず数える。
golem-\* でない依存（`text`、`containers` など）は確かめない。

テストだけが持つ golem-\* の依存は置かない（[root ADR 0494](adr/0494-no-golem-dependency-only-in-tests.md)）。
どのパッケージのどの test-suite も、依存してよい golem-\* のパッケージは、そのパッケージ自身、そのパッケージのライブラリ（ライブラリが無ければ実行ファイル）の依存の閉包にあるもの、golem-test-support、golem-doc-gen に限る。
こうした依存はライブラリの依存の図に現れず、純粋なパッケージのテストが C のライブラリのビルドを要することにもなるからである。
`scripts/ci/test-only-deps.sh` が、cabal が解決した計画で、test-suite が直に依存する golem-\* のパッケージを確かめ、決まりに反する test-suite と依存の組ごとに標準エラーに一行を書き、終了コード 1 で終わる。

golem-length は、テストと開発だけに使うパッケージではなく、ユーティリティのパッケージである（[root ADR 0505](adr/0505-treat-golem-length-as-a-utility-package.md)）。
どのパッケージのライブラリ、実行ファイル、test-suite も、ADR なしで golem-length に直に依存してよい。
そのため、test-suite が golem-length に依存することは、ライブラリの依存の閉包に golem-length が無くても、上の決まりに反しない。
ユーティリティのパッケージのライブラリは、ほかの golem-\* のパッケージに依存しない（[docs/adr/0114](adr/0114-sp-in-a-length-package.md)）。
`scripts/ci/test-only-deps.sh` が、ユーティリティのパッケージのライブラリ（`lib` と `lib:*`）から辿った依存の閉包を確かめ、ほかの golem-\* のパッケージがあれば、その組ごとに標準エラーに一行を書き、終了コード 1 で終わる。
ユーティリティのパッケージの test-suite の依存は、この検査の対象にしない。
ユーティリティのパッケージは今は golem-length だけで、足すには新しい ADR で決める。

### warning を出さないビルド

`modules/` のすべてのパッケージのすべてのコンポーネント（library、executable、test-suite、benchmark）は、`ghc-options` に `-Werror` を持ち、GHC の warning を一つでも出せばビルドに失敗する（[ADR 0245](adr/0245-keep-the-warnings-of-ci-at-zero.md)）。
`common warnings` を持つパッケージはそこに、持たない golem-cli は各コンポーネントに書く。
依存するパッケージ（Hackage のものと、`source-repository-package` の peg-hs）には付けず、`cabal.project` と `cabal.project.wasm` の `ghc-options` にも書かない。

CI の `changes` ジョブの `scripts/ci/werror.sh` が、次のものを見つけて失敗する。

- `-Werror` を持たないコンポーネント。
- `-Werror` の後の `-Wwarn` と `-Wno-error`（`=` の付いたものも含む）。
- `modules/` の Haskell のファイルの `OPTIONS_GHC` の `-Wwarn`、`-Wno-error`、`-Wno-` で始まる警告の無効化。
- `cabal.project`、`cabal.project.wasm`、`cabal.project.local` の `ghc-options` の `-Wwarn` と `-Wno-error`。
- すべての warning を消す `-w`。
  コンポーネントの `ghc-options`（取りこむ `common` の節を含む）、`OPTIONS_GHC`、三つの `cabal.project` のどこにあっても、`-Werror` との前後によらず失敗にする（[ADR 0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。

peg-hs の生成器が書くモジュール（`Golem.Parser.Generated`、golem-parser のテストの `StrippedGrammar` と `MemoAllGrammar`、`Golem.Emet.Generated`）は、生成器が書く `-Wno-unused-imports` と `-Wno-unused-top-binds` を持つので、`OPTIONS_GHC` の検査から外す。
CI の `build` ジョブが、これらが `scripts/gen-parser.sh` の出力と一致することを確かめる。

warning は、CI のログでも見つける。
CI の `ci` ジョブは、`gate.sh` の step の後に、同じ実行の終わったジョブ（省かれたもの、step を一つも走らせずに取り消されたもの、`ci` 自身を除く）のログを読み、許可の一覧にない warning があれば失敗する（[ADR 0245](adr/0245-keep-the-warnings-of-ci-at-zero.md)、[ADR 0427](adr/0427-warning-gate-and-jobs-without-logs.md)）。
step を一つも走らせずに取り消されたジョブ（`conclusion` が `cancelled` で、ジョブの一覧の `steps` が空のもの）は、何も走らせていないので warning を出しようがなく、GitHub にもログが無い。
除いたジョブの ID と名前は、読まないジョブの一覧として step のログに書く。
`cancelled` 以外の `conclusion` で `steps` が空のジョブは除かない。
ジョブの一覧は `gh api` で取る。
各ログは、`scripts/ci/job-logs.sh` が同じ API から `curl` で取る（`gh api` は端末のエスケープシーケンスを含む出力を書かない）。
あるジョブのログが取れないときは、そのジョブの ID と名前を書き、残りのジョブのログを取って検査を続ける。
読むジョブが一つも無ければ、検査は失敗する。
すべてのジョブを読み終えた後で、取れないログが一つでもあれば、検査は失敗する。
`release.yml` は `ci.yml` を呼ぶので、同じ検査が走る。
ほかのワークフローのログは検査しない。

`scripts/ci/log-warnings.sh` は、時刻の前置きを除いた行のうち、次の行を warning とする。

- `##[warning]` で始まる行。
- GHC と C のコンパイラーの `FILE:LINE:COLUMN: warning:` の行。
- `awk`、`gawk`、`sed`、`grep`、`find`、`ld` の `warning` の行。
- cabal の `Warning: [` の行。
- `DeprecationWarning` か `ExperimentalWarning` を含む行。
- `npm warn` で始まる行。

行の頭の形だけを当てるので、golem の diagnostic（`warning[G03010]`）とテストの名前は warning にならない。
許可の一覧 `scripts/ci/warnings-allowed.tsv` は、一行に、`grep -E` の正規表現、直せない理由、上流の URL をタブで区切って書き、golem の外から来る warning だけを載せる。

CI は、変更が確認済みの文書だけであればビルドとテストを省く（[root ADR 0681](adr/0681-docs-only-ci.md)）。
`changes` は、プルリクエストでは分岐点からヘッドまでの差分をベース側の判定器で調べ、既存ブランチへの push では push 前後の差分を調べる。
変更パスは NUL で区切り、移動は移動元と移動先の両方を調べる。
ビルドやテストの入力、空の差分、取得できない差分、未分類のパスと分類対象外のイベントではビルドとテストを実行する。

文書だけの変更でも、文書、ADR、記録、テストスイートの時間予算の設定と action の固定を検査する。
`scripts-linux` は Node の準備とスクリプトのテストを省き、`editors` はジョブを省く。
`ci` は `changes` が成功してビルド不要と判定した場合に限り、ビルドとテストのジョブの省略を受け入れる。

`scripts/`、`.github/`、`tools/` の下のファイルと `mise.toml` のどれも変えないプルリクエストでは、`scripts-macos` を省く（[root ADR 0817](adr/0817-run-the-macos-script-tests-only-for-script-changes.md)）。
`changes` が、ベース側の `scripts/ci/needs-script-tests.sh` で判定し、出力 `scripts` に `true` か `false` を書く。
プルリクエスト以外のイベント、ベース側に判定器が無いとき、差分が空か取得できないときは `true` である。
`ci` は、`changes` が成功して `scripts` が `false` のときも、`scripts-macos` の省略だけを受け入れる。

CI の `build` ジョブを実行するときは、`scripts/ci/test-suites.sh` が挙げるすべてのテストスイートを走らせる（[ADR 0291](adr/0291-run-the-tests-of-every-package-on-every-change.md)）。
2026-11-10 の CI の実行の時間は、`build` のランナーのうち最も遅いもので決まり、そのランナーは多くの実行で `outputs`（今は `build-outputs` の脚）か `env` だった。
このとき、テストのスイートを省いて縮むのは、`tests-rest` が最後に終わったときの二番めのランナーとの差だけで、`main` への push の 15 回では 1 回、プルリクエストの 14 回では 7 回（差の中央値は 21 秒）だった（[記録](ci-timings/2026-11-10-the-build-runners-that-finish-last.md)）。
テストは、`build-depends` に現れないほかのパッケージのファイル（フォント、フィクスチャ、`VERSION` など）も相対のパスで読むので、省く規則には、テストが読むファイルの一覧と、その一覧の検査が要る。

CI の `build` ジョブのテストのスイートには、スイートの全体の時間の上限がある（[ADR 0292](adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md)）。
上限は、アーキテクチャ（`uname -m` の値、`x86_64` と `aarch64`）と実行機のクラウド（`aws` と `azure`）の組ごと、スイートごとに、`scripts/ci/suite-limits.tsv` に一行ずつ書く（[root ADR 0532](adr/0532-limit-suite-times-by-architecture-and-cloud.md)）。
行は、アーキテクチャ、クラウド、スイートの名前、秒の四つの欄をタブで区切ったものである。
表は、各スイートについて、(`x86_64`, `aws`)、(`x86_64`, `azure`)、(`aarch64`, `azure`) の三つの組の行をちょうど一つずつ持つ。
組を分けるのは、`x86_64` の実行機に AWS と Azure の二種類があり、Azure の実行機ではスイートが約 1.6 倍遅いためである（[調査の記録](research/2026-12-03-suite-times-by-cloud.md)）。
`aarch64` の実行機は Azure だけなので、(`aarch64`, `aws`) の行は置かない。

実行機のクラウドは、`scripts/ci/runner-cloud.sh` が `aws`、`azure`、`other` のどれか一つを一行で出す。
`/sys/class/dmi/id/sys_vendor` が `Amazon EC2` なら `aws`、`Microsoft Corporation` なら `azure` で、ファイルが読めないか、ほかの値なら `other` である。
この二つの値は、2026-12-03 に CI の AWS と Azure の実行機で確かめた。
環境の変数 `RUNNER_CLOUD` が空でなければ、その値が `aws`、`azure`、`other` のどれかならそれを出し、ほかの値なら `other` を出す（テストと手元の実行のため）。

上限の秒は、直近の `main` への push の 20 回の、その組とスイートの秒の中央値 m から、`max(10, ceil(2 × m))` で求める。
偶数個の中央値は、中央の二つの平均とする。
20 回は `main` への push の実行の数で、組ごとの数ではない。
テストのラッパー `scripts/ci/suite-timeout.sh` は、`uname -m` のアーキテクチャ、`runner-cloud.sh` のクラウド、スイートの行の上限を使う。
その行が無いとき（クラウドが `other` のときを含む）は、同じアーキテクチャとスイートの行のうち最も大きい上限を使い、最も緩い上限で見張る。
ラッパーは、壁時計で量ったスイートの秒が上限を超えたら、`<スイート>: finished in <秒> seconds, over its limit of <上限> seconds (scripts/ci/suite-limits.tsv)` を標準エラーに書き、スイートが通っていても失敗にする。
スイートが落ちていれば、スイートの終了コードのままにする。
表にそのアーキテクチャとスイートの行がどの組にもなければ、スイートを走らせずに失敗にする。
600 秒で止まらないスイートを止める時間切れは、上限によらず働く。
環境の変数 `SUITE_LIMITS` で表の場所を変えられ、空にすると上限を当てない（手元でラッパーを使うとき）。
CI の `changes` ジョブの `scripts/ci/suite-limits.sh --check` は、`scripts/ci/test-suites.sh` が展開するすべてのスイートについて、三つの組のそれぞれにちょうど一行があり、ほかの組の行とスイートのない行がないことを確かめる。
目的は、行の数に比例する探索のような、時間が桁で変わる後退を見つけることである。
そのため、golem-syntax の 10 万行の位置の往復のテストも、時間切れはほかと同じ 30 秒とし（[ADR 0073](adr/0073-time-bounds-in-tests.md)）、探索の後退はこのスイートの上限で見つける。
`enum.yml` と `race.yml` など、`build` ジョブの外で走るスイートと、手元の `cabal test` には上限を当てない。

上限を超えたら、まず性能の後退かどうかを調べ、後退なら直す。
テストを足したことによる正当な増加なら、そのプルリクエストで、増えたスイートの行だけを、そのプルリクエストの CI の秒 t から求め直す（[ADR 0301](adr/0301-make-the-suite-limits-follow-a-suite-that-grew-by-added-tests.md)、[root ADR 0532](adr/0532-limit-suite-times-by-architecture-and-cloud.md)）。
中央値は伸びる前の値に引かれ、伸びた後の値が過半になるまで上限が伸びに追いつかないからである。
`scripts/ci/suite-limits.sh --set ARCH CLOUD SUITE SECONDS [TABLE]` は、表の (ARCH, CLOUD, SUITE) の行を `max(10, ceil(2 × t))` に書き換える。
プルリクエストの CI は、`x86_64` では一つのクラウドでしか走らない。
そのため `--set` は、同じ ARCH と SUITE のほかのクラウドの行も、その行の今の値 ÷ 指定した行の今の値を r として、`max(その行の今の値, ceil(2 × t × r))` に書き換え、ほかの行を変えない。
表に (ARCH, CLOUD, SUITE) の行がちょうど一つなければ、表を変えずに失敗する。
プルリクエストの説明には、前と後の上限と、使った秒とクラウドを書く。
クラウドは、CI のジョブのログの先頭の `Cloud:` の行で読める。
伸びた後の `main` への push が 20 回たまったら、`sh scripts/ci/suite-limits.sh --fetch 20 | sh scripts/ci/suite-limits.sh --previous scripts/ci/suite-limits.tsv` で表全体を作り直してもよい。
この作り直しは任意の手順である。
新しいスイートを足すプルリクエストは、CI が走った組の行を、プルリクエストの CI の秒から `max(10, ceil(2 × t))` で求め、走らなかった組の行を同じ値として、三つの組の行を足す。

`--fetch N` は、`gh run list` で `main` への push の成功した実行のうちテストを走らせた直近の N 回を選び、テストのランナーのログを API から `curl` で取って、`finished in` の行を `<アーキテクチャ><タブ><クラウド><タブ><ログの行>` の形で書く。
クラウドは、そのログの最初の `Cloud:` の行の値が `AWS` なら `aws`、`Azure` なら `azure` で、その行が無いか、ほかの値なら `other` である。
表を作るモード（`suite-limits.sh [--previous TABLE] < LINES`）は、クラウドが `other` の行を使わない。
組とスイートの秒が入力に 5 個以上あれば、その行は中央値から求める。
5 個に満たない行と、入力にあるスイートの `--previous` の行のうち入力に秒が無い組の行は、`--previous` の同じ行の値と、入力の秒が 5 個以上ある同じアーキテクチャとスイートのほかのクラウドの値のうち、最も大きいものとする。
どれも無ければ、表を書かずに、その組とスイートを標準エラーに書いて失敗する。

### プロジェクトのファイルの読み方

golem-project は、プロジェクトのファイルの読み方を表す値 `Files` を持つ（[ADR 0199](adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
`Files` は、パスの解決、バイト列の読み込み、バイト数の三つの関数を持つレコードである。
マニフェスト、章と import のファイル、`style.toml`、`plugins.lock`、図版、表、書誌、関数、フォント、出力インテントは、`Files` を通して読む。
書き込み（`build/` の掃除と書き出し）は `Files` を通さない。

`Files` には、ディスクのルートの下から読む `diskFiles` と、パスとバイト列の表から読む `memoryFiles` がある。

- `diskFiles` のパスの解決は、ルートの外を指すシンボリックリンクを退ける今までの規則（`resolveInRoot`）である。
- `memoryFiles` は、パスを `normalizeRelative` で正規化して表のキーと比べ、表にないパスはファイルがないものとする。
  表にシンボリックリンクはないので、リンクをたどる処理はない。

golem-driver の `buildPdfInMemory` は、表のファイルから `golem build --target pdf` と同じ手順で PDF を組み、何も書き込まずに、PDF のバイト列と diagnostics を返す。
PDF と diagnostics の JSON は、同じファイルを `golem build --target pdf --format json` で組んだものと同じになる。

### フォント見本を隔離して組む

`golem specimen --capabilities` は、見本専用の経路を使えるかを標準出力の JSON 一行で返す。[root ADR 0688](adr/0688-isolate-typesetting-for-font-specimens.md)
契約版 1 の値は `version` に、入出力の制約を確立できたかは `available` に入る。
対応するネイティブ macOS 版は、標準入力、標準出力、標準エラー出力を残す。
ほかの継承ファイル記述子は起動時に閉じる。
その後、原稿を受け取る前に、ファイル、通信、子プロセスへのアクセスを OS の Seatbelt で拒否する。
この経路には非推奨の macOS API が必要で、OS が設定を拒否した場合や、ほかの実行環境では `available` が偽になる。

`golem specimen` の標準入力は `GSP1` に続く三つの欄である。
各欄は 4 バイトのビッグエンディアンの長さと、その長さのバイト列である。
順に UTF-8 の原稿、和文フォント、欧文フォントを渡す。
原稿は 256 KiB までで、フォントは各 32 MiB までとする。
使わないフォント欄は長さを 0 にし、少なくとも一つのフォントを渡す。

見本の設定は組み込みのマニフェストと組版設定で固定する。
ファイルの読み込みは、原稿と入力フォントを加えたメモリ上の表に限る。
呼び出し元は、その表に渡すフォントを選び、入力と出力のファイルを自分の領域に置く。
組版の成功時は PDF を標準出力、診断の JSON 配列を標準エラーに書く。
制約を確立できない場合や入力、組版のエラーでは、標準出力に PDF を書かずに終了コード 1 を返す。

### プラグインのない版

golem-evaluate と golem-driver の cabal は、どちらもプラグインの機能を外すフラグ `plugins` を持つ（[ADR 0199](adr/0199-pdf-typesetting-as-wasm-reactor.md)、[root ADR 0434](adr/0434-split-evaluation-from-golem-driver.md)）。
フラグを偽にするのは wasm のビルドだけで、`cabal.project.wasm` は二つのパッケージのフラグをともに外す。
golem-cli と golem-lsp は、フラグを使わない。

golem-evaluate のフラグは、組むプラグインのモジュールを変える。

- 既定は真で、golem-plugin に依存し、`src-plugins/` の `Golem.Evaluate.Plugins` を組む。
- 偽のときは golem-plugin に依存せず、`src-no-plugins/` の `Golem.Evaluate.Plugins` を組む。

golem-driver のフラグは、`golem new` を組むかどうかだけを決める。
真なら golem-plugin に依存して `src-plugins/` の `Golem.Driver.New` を組み、偽なら組まない。
`golem new` が書く ICC プロファイルも、真のときだけ、`cbits/japan_color_2011_coated.c` が `data/icc/` から実行ファイルに埋め込む（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）。

二つの `Golem.Evaluate.Plugins` は同じ名前と型を export し、`Golem.Evaluate` と `Golem.Evaluate.Functions` が使う golem-plugin の型と値（`HostContext`、`defaultCacheDir`、`maxDataBytes`）も、このモジュールを通して取り込む。
プラグインのない版は、`HostContext` を同じ形の型として、`maxDataBytes` を同じ値として持つ。

プラグインのない版で組んだプロジェクトに `[plugins]` もプラグインのフィルタの `[[filters]]` もなければ、プラグインのある版と同じく、プラグインなしで `.emet` のフィルタだけを掛ける。
どちらかがあれば、`manifest.toml` の先頭に G06106 のエラーを一つ出す。

### golem-wasm

golem-wasm は、PDF の組版を、ファイルを読まない wasm の reactor モジュール（`golem.wasm`）にする（[ADR 0199](adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
ライブラリは、入力と結果のバイト列の枠を読み書きする純粋なモジュール `Golem.Wasm.Frame` だけを持ち、`base` と `bytestring` だけに依存する。
ネイティブでも組み、テストする。
実行ファイル `golem-wasm` は wasm32 の向けにだけ組み（`if !arch(wasm32)` で `buildable: False`）、`foreign export ccall` の関数を C の ABI で出す。

エクスポートは `golem_alloc`、`golem_free`、`golem_build_pdf`、`golem_result_len`、`golem_version` の五つと `hs_init` に限る。
ホストは、`_initialize` を一度、`hs_init(0, 0)` を一度呼んでから使う。
`golem_alloc(len)` は入力のバッファを確保し、`golem_build_pdf(in, len)` は入力の枠を読んで組み、結果の枠のバッファを返す。
`golem_version()` は `VERSION` の値を UTF-8 で返す。
このモジュールが渡すバッファは、どれも直前の 4 バイトに長さを持つ。
`golem_result_len(p)` はその長さを返し、`golem_free(p)` はどのバッファも解放する。

#### 入力の枠と結果の枠

入力の枠は、ファイルの並びである。
ファイルごとに、パスの長さ（`uint32` のリトルエンディアン）、パス（UTF-8）、中身の長さ（同じ）、中身を続ける。
パスはプロジェクトのルートからの相対パスで、空でなく、`normalizeRelative` の結果と一致しなければならない（空のパスは [ADR 0225](adr/0225-refuse-the-empty-path-in-the-input-frame-of-golem-wasm.md)）。
空のパスは `normalizeRelative` の結果と一致するが、ファイルを指さないので断る。
`Golem.Wasm.Frame` は、golem-project に依存しないように、この規則を写して持つ。

結果の枠は、状態の 1 バイト、PDF の長さと PDF、diagnostics の JSON の長さと JSON である（長さはどれも `uint32` のリトルエンディアン）。

- 状態 0 は組んだことを表し、error の diagnostic があって PDF がなければ、PDF の長さは 0 である。
- 状態 1 は入力の枠を読めないことを表し、PDF と JSON の長さは 0 である。
  読めない枠は、長さが足りない枠と、パスが UTF-8 でないか、空であるか、正規化されていないか、二度現れる枠である。
  これはホストの誤りなので、diagnostic にはしない。

組むのは golem-driver の `buildPdfInMemory` で、JSON は `renderJson` が書くもの、つまり `golem build --target pdf --format json` が標準エラーに書くものと同じバイト列である。
入口はプロファイル、トンボ、`--no-notices`、`--verbose` を受け取らず、`golem build --target pdf` の既定と同じに組む。

#### wasm のビルド

wasm のビルドは、別の cabal のプロジェクトのファイル `cabal.project.wasm` で行う。
`packages:` には golem-wasm と、その依存の golem のパッケージだけを並べ、golem-evaluate と golem-driver のフラグ `plugins` を外し、テストを組まない。
ツールチェーンは、ghc-wasm-meta（コミット `8079eb96`）の 9.10 の flavour の配布物（GHC `9.10.3.20260731`、wasi-sdk、libffi-wasm、cabal 3.14.2.0、Template Haskell を評価する Node）で、`scripts/fetch-ghc-wasm.sh` が x86-64 の Linux の向けだけを、SHA-256 と `autogen.json` の SRI の値（16 進に直したもの）で確かめて `third_party/ghc-wasm/` に取る。

Hackage のパッケージの版は `cabal.project.freeze` と同じにする。
`cabal.project.wasm.freeze` は、`cabal.project.freeze` から wasm の GHC の boot のパッケージと、cborg、`skylighting`、`skylighting-core` を除いたものである。
boot のパッケージの版は wasm の GHC のものになる（`time` は 1.14 で、ネイティブの freeze は 1.12.2）ので、wasm の freeze に書かない。
二つの freeze の両方にあるパッケージの版が一致することを、`scripts/ci/wasm-freeze.sh` が確かめる。

cborg、`skylighting`、`skylighting-core` は、この比べから外す（[ADR 0202](adr/0202-packages-that-do-not-build-for-wasm.md)）。
cborg は、32 ビットで組める上流のコミット `6ef2791c` を使う。
`skylighting-core` 0.15.0.1 と `skylighting` 0.15.0.1 は、`scripts/fetch-wasm-packages.sh` が Hackage のアーカイブを SHA-256 で確かめて `third_party/wasm-packages/` に展開し、`Skylighting.Parser` と `Skylighting.Loader`、その再エクスポート、`xml-conduit` の依存を除く `scripts/wasm/patches/` の差分を当てる。

golem-font は、wasm に向けて組むときに sofel の `wasm32-wasip1` の静的ライブラリをリンクする。 [root ADR 0581](adr/0581-use-sofel-for-shaping-and-font-processing.md)
wasm の例外処理で使う命令は、[root ADR 0238](adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md) の検査に従う。
古い形（`try`、`catch`、`catch_all`、`delegate`、`rethrow`）の命令は使わない。
このため、`golem.wasm` を動かす実行環境は、標準化された例外処理に対応した版でなければならない。
対応した最初の版は、Chrome 137、Firefox 131、Safari 18.4、Node 24.15、Deno 2.3.2、wasmtime 47 である。

ビルドの中で動く道具は、ネイティブのものと wasm の GHC のものを使い分ける。
`toml-parser` が使う `alex` と `happy` は、ネイティブの GHC で組んだ `alex` 3.5.4.2 と `happy` 2.2（`cabal.project.freeze` の版）を `PATH` に置いて使う。
cabal 3.14.2.0 は、`build-tool-depends` の `alex` と `happy` も wasm の GHC で組んで store に `alex.wasm` と `happy.wasm` を置くが、それは wasm のモジュールで、cabal は `alex` と `happy` として使わないので、ビルドの中で動くのは `PATH` のものだけである。
`hsc2hs` は、`wasm32-wasi-cabal` が `--with-hsc2hs` で渡す wasm の GHC のものを使う。

ページ分割のテストは、罫線付きの段落、コード、段の切り替え、改ページ、表、回り込む図版の境界を列挙する（[root ADR 0539](adr/0539-enumerate-pagination-controls-and-placed-items.md)）。
プルリクエストでは 1,400 入力、夜間のページ分割のワークフローでは 33,270 入力を検査する。
表を次の段に続けて見出しが再び現れた場合も、見出しの元の識別子を一度だけ数える。

#### wasm32 で走らせるテストのスイート

`golem.wasm` のパッケージのテストのスイートは、夜ごとの `.github/workflows/wasm-tests.yml` が wasm32 でも走らせる（[ADR 0293](adr/0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)）。
wasm32 の `Int` は 32 ビットなので、ネイティブで通る断言が wasm32 で落ちたところが、`Int` の幅に依るコードの候補になる。
走らせるスイートは、`cabal.project.wasm` の `packages:` にある golem のパッケージのすべてのスイートと、golem-test-support の `golem-test-support-test` で、`scripts/ci/test-suites.sh wasm` が求める（[root ADR 0415](adr/0415-fix-the-medium-findings-of-the-conformance-audit-of-2026-11-18.md)）。
`golem-test-support-test` は、wasm32 のテストの時間の上限（[ADR 0388](adr/0388-widen-the-time-limits-of-tests-on-wasm32.md) の I2）を確かめる。
`-threaded` で組む `golem-test-support-par-test` は走らせない。
組むのは `cabal.project.wasm-tests` で、`cabal.project.wasm` と `cabal.project.wasm.freeze` を取りこみ、テストを組む。
テストだけが使う golem-test-support と golem-doc-gen を `packages:` に足す。
`skylighting` と `skylighting-core` のテストは組まない。
wasm32 には threaded の実行時システムがないので、`-threaded` と `-N` は wasm32 では付けない。
golem-pdf のテストは、wasm32 で組めない uuid を、ほかのターゲットでだけ使い、uuid と比べるテストは wasm32 では組まない。
golem-pdf のテストは、`Int` に収まらない PDF のオブジェクトの番号を `Int64` で書き、`Int` のリテラルは wasm32 の `Int` に収める（[ADR 0300](adr/0300-build-the-suites-of-golem-driver-and-golem-pdf-on-wasm32.md)）。
共通の stanza `driver-suite` を読む四つのスイートと golem-driver-global-test は、ライブラリと同じくフラグ `plugins` のときだけ golem-plugin に依る。
golem-plugin か `Golem.Driver.New` を使うテスト（プラグインと `golem new` のテスト）は golem-driver-cli-test と golem-driver-global-test にあり、そのフラグのときだけ組む（[ADR 0300](adr/0300-build-the-suites-of-golem-driver-and-golem-pdf-on-wasm32.md)、[ADR 0416](adr/0416-shorten-the-build-of-the-pull-request-ci.md)）。
`cabal.project.wasm` は `plugins` を外すので、wasm32 ではそれらのテストを組まない。
golem-font のテストの C のファイルは、ライブラリと同じく wasm の例外処理で `setjmp.h` を読む。

スイートは、`scripts/wasm/run-tests.mjs` が Node の `node:wasi` で一つずつ動かす。
リポジトリの根を `/` に preopen し、実行ごとに作る空の一時ディレクトリを `/tmp` に preopen する（[ADR 0307](adr/0307-preopen-a-temporary-directory-at-tmp-for-the-wasm-tests.md)）。
一時ディレクトリはスイートが返った後と trap の後に消す。
環境の変数は `GOLEM_TEST_PACKAGE_DIR=/modules/<パッケージ>` と `TASTY_NO_CREATE=true` だけを渡し、標準入力は `/dev/null` とする。
スイートの `main` は、最初に golem-test-support の `enterPackageDirectory` を呼ぶ。
wasm32 では `GOLEM_TEST_PACKAGE_DIR` があればそこへ移り、ネイティブでは何もしない。
テストのパッケージのディレクトリからの相対のパスは、ネイティブの `cabal test` と同じに解決される。

`scripts/wasm/test-failures.tsv` は、wasm32 で落ちることがわかっているテストの一覧である。
一行に、スイート、tasty のテストの名前（グループの名前と自身の名前を `.` でつないだもの）、理由、扱いを、タブで区切って書く。
扱いは `product`（製品のコードが `Int` の幅に依る）か `test`（テストやテストの環境がホストに依る）である。
`scripts/wasm/run-suite.sh` は、一覧のテストを tasty の `-p` で除いて走らせ、ほかのテストが通るか SKIP になることを確かめる。
次に一覧のテストを一つずつ走らせ、落ちることを確かめる。
一覧を除く `-p` の式が 65,536 バイトを超えたときは、スイートを起動せず、その名前と式の長さを出してジョブを落とす（[ADR 0307](adr/0307-preopen-a-temporary-directory-at-tmp-for-the-wasm-tests.md)）。
一覧にないテストが落ちたとき、一覧のテストが通ったとき、一覧のテストがスイートにないときは、ジョブが落ちる。
同じスイートを、ネイティブの GHC で外部の道具（qpdf、cddl、pdfinfo、pdftoppm、wat2wasm）を `PATH` に置かず、`GOLEM_REQUIRE_EXTERNAL_TOOLS` を渡さずに走らせる。
wasm32 で SKIP になったテストはこのときの SKIP に含まれ、一覧のテストはネイティブで通ることを、`scripts/wasm/check-skips.sh` が確かめる。
組めなかったスイートは、ジョブの要約に書き、ジョブを落とす。
ジョブは `ci.yml` の `wasm` のジョブのキャッシュ（ツールチェーンと wasm の cabal の store、`dist-wasm`）を戻すだけで、保存しない。

#### golem.wasm の検査

CI の `wasm` ジョブは、組んだ直後の `golem.wasm` に古い形の例外処理の命令がないことを `scripts/wasm/legacy-eh.sh` で確かめる（[ADR 0238](adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md) の I1）。
このスクリプトは、モジュールを Node で二度検証し、既定の Node では正しく、`--no-experimental-wasm-legacy-eh` を付けた Node では正しくないとき 1 で終わる。
既定の Node でも正しくないモジュールは、別の誤りとして 2 で終わる。
同じジョブは、`golem new` の ICC プロファイルが `golem.wasm` に入っていないことを、プロファイルの先頭の 128 バイト（ヘッダー）を探す `scripts/wasm/lacks-profile.sh` で確かめる（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）。
その後、`golem.wasm` を Node の `node:wasi` で動かす。

`scripts/wasm/compare.sh` の入力には、不正な cmap の部分表を持つ `broken-cmap` がある。
kanikosen を写し、NotoSerifJP-Regular.otf の SHA-256 を確かめてから、Macintosh の format 6 の部分表の `entryCount`（ファイルの先頭から 30205 バイトめからの 2 バイト）を `FF FF` にしたものである。
SHA-256 が違えば、`compare.sh` は失敗する。
golem-font のテストが、このフォントの `num_charmaps` が元のフォントより一つ少ないことを確かめる。

`compare.sh` は、入力ごとの組版を `COMPARE_TIMEOUT` 秒（既定は 600 秒）で止め、止めた入力の終了の状態を `exit timeout` と書く。
止まらない入力で、CI のジョブが時間切れまで待たないためである。

`scripts/ci/test.sh` は、止めた入力のホストの子が残らないことを、偽のホストが作業の場所に書いた子の PID に `kill -0` を送って確かめる（[ADR 0303](adr/0303-check-only-the-processes-a-test-started.md)）。
PID が書かれていなければ、断言は失敗する。
`pgrep -P` がテスト自身の子を一覧できない環境では、`compare.sh` も子を見つけられないので、この断言は `SKIP` になる。
テストのスクリプト（`scripts/**/test*.sh`、`scripts/ci/test-suites.sh`、`tools/editors/**/test.sh`）は、プロセスの状態をそのテストが起動したプロセスの PID でだけ調べる。
`-P` を伴わない `pgrep`、`pkill`、`killall` と、すべてのプロセスを並べる `ps` を使う行があれば、`scripts/ci/test.sh` が `ファイル:行` を出して失敗する。

夜ごとの `.github/workflows/browser.yml` は、同じ `golem.wasm` をほかの実行環境で動かす。
Deno の `node:wasi`（`scripts/wasm/run.mjs` をそのまま `deno run` で動かす）と、wasmtime 48.0.12 の C API と、`browser_wasi_shim` を使う Chromium と Safari（`scripts/wasm/browser/run.html`）で動かし、`scripts/wasm/compare.sh` の `--deno`、`--wasmtime`、`--browser` の一覧を同じコミットのネイティブの一覧と比べる（[ADR 0234](adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)、[ADR 0238](adr/0238-build-golem-wasm-with-the-standard-exception-handling-and-run-it-under-wasmtime.md)）。
ブラウザのページは `scripts/wasm/browser/worker.js` の module Worker で `golem.wasm` を動かし、PDF の SHA-256、長さ、状態、diagnostics を受け取る（[ADR 0309](adr/0309-run-golem-wasm-in-a-worker-of-the-browser-page.md)）。
夜ごとの Safari の専用ランナーでは、打ち切りが WebContent のプロセスを入力の数だけ残さないことを確かめる。
この検査に限り、実行前後の WebContent の PID の差を読み取る（[ADR 0303](adr/0303-check-only-the-processes-a-test-started.md) の例外）。

wasmtime のホストは、`scripts/fetch-wasmtime.sh` が取る C API にリンクする C のプログラム `scripts/wasm/run-wasmtime.c` である。
`golem.wasm` を一度だけコンパイルして直列化し、入力ごとに、`run.mjs frame` が書く入力の枠を `golem_build_pdf` に渡して結果の枠を書き、`run.mjs result` がそれを読む（`scripts/wasm/run-wasmtime.sh`）。
WASI には引数 `golem.wasm` だけを渡し、ディレクトリを開かず、環境変数を渡さない。
wasmtime の CLI は、メモリにバイト列を書いて渡す手段がないので使わない。
同じ `chromium` のジョブで、正規化されていないパスの入力の枠、ファイルのない入力の枠、kanikosen の入力の枠に、`run-wasmtime.c` と `run.mjs` の `call` が同じバイト列の結果の枠を返すことを `cmp` で確かめる（I5）。
ホストは、2^32 − 1 バイト（`golem_alloc` の `Word32` で表せる最大の長さ）を超える入力の枠を読んだ時点で読むのをやめ、`golem_alloc` を呼ばずに、標準エラーに `run-wasmtime: the input frame is larger than 4294967295 bytes` と書いて終了コード 3 で終わる（[ADR 0289](adr/0289-bound-the-input-and-the-memory-of-the-wasmtime-host.md)）。
標準出力には何も書かない。
上限は、コンパイルのときのマクロ `RUN_WASMTIME_MAX_INPUT` で小さくできる。
`golem_alloc` と `golem_build_pdf` に渡す長さは、`uint32_t` のビットの並びのまま `i32` に入れる。
空でない入力の枠に `golem_alloc` が 0 を返したときは、`run-wasmtime: golem_alloc could not allocate <長さ> bytes` と書いて終了コード 3 で終わる。
`engine()` は memory64 を切って engine を作るので、`golem.wasm` の線形メモリは wasm32 の 2^16 ページ（4 GiB）を超えて伸びない。
wasmtime 48.0.12 の既定では memory64 が有効であり（C API のヘッダー `wasmtime/config.h` の文書は既定を偽と書くが、既定の設定は 64 ビットのメモリを持つモジュールを受け付ける）、上限は既定ではなくホストの設定で保つ。
memory64 を切ったホストは、memory64 を有効にしてコンパイルした `golem.cwasm` を読まない。
fuel、epoch、store の limiter は置かない。
ホストが動かすのはリポジトリ自身のビルドした `golem.wasm` だけであり、時間は `chromium` のジョブの時間切れと `compare.sh` の `COMPARE_TIMEOUT` が縛る。
同じジョブで、上限を 64 バイトにしてビルドしたホストに、kanikosen の入力の枠の先頭 64 バイトを渡すと終了コードが 3 でないこと、65 バイトを渡すと終了コードが 3 で標準出力が空で、標準エラーが上限の文であることを確かめる。

#### Int の幅

wasm32 の GHC の `Int` は 32 ビットであり、ネイティブのビルド（x86-64、aarch64）の `Int` は 64 ビットである。
`golem.wasm` の PDF と diagnostics は、`Int` の幅に依らない（[ADR 0247](adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)）。

幅に依らないように、値を次のように持つ。

- 取りこむ PDF の object の番号、ASCII85 の組の値、内容のストリームの形を数える状態、PNG の IHDR の幅と高さ、PNG のチャンクの長さは、どのターゲットでも 64 ビットの整数で求める。
- `ICCBased` の `/N` は、大きさを限らない整数のまま持つ。
- `printings` の版と刷と、`[page.grid]` などの整数の上限は、どのターゲットでも 2147483647 である（「関係者と刷」と「style.toml」の節）。

`scripts/wasm/compare.sh` の入力には、golem-driver の fixture `int-width` から作る六つの入力がある。
`Int` の幅で値が変わる箇所を通る入力で、ASCII85 の内容のストリームを二つずつ二度指す PDF の図版と `@number 2147483648`、`4294967297 0 R` を持つ PDF の図版、`/N 4294967299` の `ICCBased` を持つ PDF の図版、IHDR の幅が 2 の 31 乗の PNG、チャンクの長さが 2 の 31 乗の PNG、`edition` が 2147483648 の `printings` である。
`golem.wasm` は `golem preflight` を持たないので、`ICCBased` の入力は、`/N` の値がプリフライトの診断を変えることを確かめない。

### 出力の経路

処理は `parse → eval → 意味論 IR → 各バックエンド` の順に流れ、分岐点は意味論 IR である（「処理の流れ」の節を参照）。

PDF 経路と Web 経路は対称ではない。
行分割器とフォントエンジンは PDF 経路専用であり、Web 経路はリフローのため一行も使わない。
Web 経路では行分割もシェイピングも読者側のエンジンが行う。
ルビの配置は、`style.toml` の `[composition.ruby]` を CSS の `ruby-align` に写して表す（[golem-layout ADR 0009](golem-layout/adr/0009-ruby-placement.md)）。
`"1:2:1"` は `space-around`、`"0:1:0"` は `space-between`、`"center"` は `center`、`"start"` は `start` になり、モノルビの `<ruby>` には `class="mono"` を付ける。
隣の文字へのかけは、CSS で作者が指定できないので表さず、読者の環境に任せる。

HTML と EPUB は並列のバックエンドではなく親子である。
EPUB の実体は XHTML+CSS にパッケージングを加えたものなので、共通の書き出しの上に薄い層として EPUB を載せる。
golem-html は、ページごとに一つの本文を、文字列ではなく要素の木（要素、属性、文字、文字の参照）として作り、その木を二つの書き方で書き出す（[root ADR 0432](adr/0432-write-the-html-target-in-the-html-syntax.md)）。
HTML のターゲットは HTML Living Standard の HTML の書き方で、EPUB は XHTML（XML の書き方）で書く。
二つの書き方は、同じ要素、同じ属性、同じ並びを書き、次の点だけが違う。

| 点 | HTML のターゲット | EPUB（XHTML） |
| --- | --- | --- |
| ページの拡張子と目次のページ | `.html`、`index.html` | `.xhtml`（目次のページは作らず、ナビゲーション文書の `nav.xhtml` を作る） |
| XML の宣言 | 書かない | 書く |
| `<html>` の名前空間 | 書かない | `xmlns`、`xmlns:epub` |
| 言語（根、区間、ブロック） | `lang` だけ | `lang` と `xml:lang` |
| HTML の空要素（`br`、`col`、`meta`、`link`、`img` など） | `<br>` のように `/` を付けない | `<br/>` |
| 注の参照、脚注、後注、目次の意味の印 | `role="doc-noteref"`、`role="doc-footnote"`、`role="doc-endnote"`、`role="doc-toc"` | `epub:type`（`noteref`、`footnote`、`endnote`、`toc`） |
| 改ページの `span` | 書かない | page-map の位置に書く |
| インラインの SVG の `xmlns` | 書かない | 書く |
| インラインの SVG の中の空要素 | `/>` で閉じる | `/>` で閉じる |
| 文字の参照 | `&amp; &lt; &gt; &quot;` と、アキの前後の `&#x2060;` | 同じ |
| 本の中のリンクの先の拡張子 | `.html` | `.xhtml` |

HTML のターゲットは、`epub:type` を同じ意味の DPUB-ARIA の `role` に置き換えて書き、EPUB には `role` を足さない（改ページの `span` の `role="doc-pagebreak"` のほか）。
インラインの SVG の要素は外来の要素なので、HTML の書き方でも空のものを `/>` で閉じる。
古い `.xhtml` の名前から `.html` への転送のページは作らない。
HTML のページが HTML として読めることは、ブラウザーの検査（`.github/workflows/browser.yml`）が `.html` を `text/html` で配って確かめ、EPUB の本文が整形式の XML であることは、golem-html のテストと epubcheck で確かめる。

テキスト経路は、意味論 IR からテキストノード（見出しと本文）を抽出するだけの最軽量のバックエンドである。
ルビは「漢字（かんじ）」のように全角丸括弧で読みを併記し、圏点、強調、色は出力しない。
数の表記は縦書き版で漢数字、横書き版で算用数字に解決する。

レイアウト IR は意味論 IR と並ぶ第二の入力であり、これもバージョン管理の対象である。
結合は内容主導を基本とし、レイアウト側から内容ストリームを参照する逆向きの結合点を型として用意する（CLI 用途では縮退する）。

### インターフェースの定め方

モジュール間のインターフェースは、実装に先立って ADR で定め、モジュールを並行して実装できるようにする。
ADR は下の層から順に作る（ソース位置と diagnostic、CST と AST、意味論 IR、style.toml とレイアウト IR、レイアウトの出力とフォント処理と PDF の直列化）。
ADR はコミット後に変更できないので、上の層を先に固めると、下の層の変更に追随できなくなるためである。

意味論 IR の正典は CDDL[^cddl] で記述する。
プラグインとの ABI[^abi] も同じ CDDL を使い、Haskell の型は CDDL との往復のテストで一致を保証する。
意味論 IR とプラグインの ABI を別々に定義すると、二つが次第にずれていくためである。

Golem のパーサーは PEG で記述する。
汎用 PEG ライブラリ自体は別リポジトリで開発し、本リポジトリのスコープ外とする。

## プロジェクトの構成と import

一冊の本は、複数のソースファイルと、プロジェクトルートに置くマニフェスト `manifest.toml` から成る。
スタイルとレイアウトの定義は、プロジェクトルートの `style.toml` に書く（「style.toml」の節を参照）。

ファイルをまたぐ操作には、性質の違う二つがある。
一つは章を並べて一冊にする内容の合成であり、順序に意味があり、取り込んだ内容は出力に現れる。
もう一つは共通の変数を使えるようにする定義の取り込みであり、出力には何も現れない。
Golem はこの二つを別の仕組みで扱う。

### 内容の合成

内容の合成はマニフェストに書く。
どの章ファイルをどの順で並べるかはマニフェストの章の配列で表し、章をさらにファイルに分ける場合は配列を入れ子にする。
章の配列の各項目には、そのファイルに使うマスターページを指定できる（例：`{ file = "chapters/01.gm", master = "body" }`）。
章の項目の `body-frame` は、そのファイルのページのうち `@master` で切り替えていないページのマスターフレームを、マスターページの `body-frame` より優先して決める（例：`{ file = "chapters/01.gm", body-frame = "main" }`。「マスターフレーム」の節、[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）。

マニフェストの値に原因のある diagnostic は、`manifest.toml` の先頭ではなく、原因の値の始まり（長さ 0 の位置）に出す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
章のパスの誤り（G03002、G03003、G03004）は、その章の項目の値（文字列の項目ならその文字列、表の項目なら `file` の値）の始まりに出す。
配列の要素に原因があれば、その要素の始まりに出す。
値の位置を引けないときだけ、`manifest.toml` の先頭に出す。

ソースファイルが別のソースファイルの内容を取り込む記法は持たない。
このため内容の循環は構造上起こりえず、各ソースファイルは単独で検査、コンパイルできる単位になる。
この単位は、インクリメンタルコンパイル、章単位の並列ビルド、LSP の基礎になる。
コードリストのような Golem 以外のファイルは、内容の合成ではなく専用のコマンドで取り込む。

### ページの番号の数え方

章の項目の `page-numbering` は、そのファイルからセクションを始める（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
セクションは、ノンブルの数え方を共有するページの並びである。
`page-numbering` は表であり、`style` と `start` の二つのキーを持つ。

| キー | 値 | 省いたとき | 意味 |
| --- | --- | --- | --- |
| `style` | 数の表記の名前（「style.toml」の表記の表） | 表記を決めない | セクションのノンブルの表記 |
| `start` | 1 以上の整数 | 前のページの番号に 1 を足して続ける | セクションの最初のページの番号 |

`arabic` は、省いたときと同じく表記を決めない数として扱う。
空の表 `page-numbering = {}` は、表記を変えずに改ページだけをするセクションである。
`page-numbering` は、ファイルを指す表の形の項目にだけ書ける。

```toml
chapters = [
  { file = "front/preface.gm", page-numbering = { style = "lower-roman" } },
  "front/toc.gm",
  { file = "chapters/01.gm", page-numbering = { style = "arabic", start = 1 } },
  "chapters/02.gm",
]
```

`page-numbering` を書かないページも、どれかのセクションに属する。
最初のセクションより前のページは、表記を決めず 1 から数える暗黙のセクションに属する。
`page-numbering` を一つも書かない本は、今までと同じ番号になる。

`page-numbering` を持つ項目のファイルは、新しいページから始める。
`start` が奇数なら改丁（`@page-break recto` と同じ規則）、偶数なら次の偶数ページから（`@page-break verso` と同じ規則）とする。
`start` を省いたら、今のページが空でなければ次のページから続け、空なら何もしない。
送った図版と続く脚注は、この改ページの前に置く。
改ページは `start` の偶奇に合わせるので、どのページでも、ノンブルの番号の偶奇と通し番号の偶奇は等しい。

セクションの最初のページは、この改ページが開いたページである。
ファイルの最初が改丁の見出しで、改ページの後に白ページができる場合も、最初のページは改ページが開いたページ（白ページ）である。
同じページを最初のページとするセクションが二つ以上あれば、後のセクションがそのページから始まり、前のセクションはページを持たない。

ページを指す値はページラベルである。
ページ p のページラベルは、次のように決める。

1. p 以前に最初のページを持つセクションのうち最後のものを p のセクションとする。
2. p がセクションの最初のページなら番号を `start`（`start` がなければ前のページの番号に 1 を足した数）、そうでなければ前のページの番号に 1 を足した数とする。
3. 表記をセクションの `style` とする。

目次、索引、チャネルの一覧、`[ref-page]` は、ページラベルを一つの規則で書く。
表記を決めていないラベルは表記の決まっていない数として組み、縦組みでは `[numbers]` の表記（相互参照では `ref-page`）、横組みでは算用数字になる。
表記を決めたラベルは、その表記で書いた文字列として組む。
縦組みの中のローマ数字は、ほかの欧文と同じく回転して組む。
マスターページの `folio` の `format` の飾りは、目次、索引、相互参照には使わない。
diagnostics の事実（`pdf-pages`）、`pages.json`、プリフライトの報告のページは、通し番号のままとする。

`page-numbering` の値の誤りは、マニフェストを読むときの誤りなので、どのターゲットでも出る。

- `style` が数の表記の名前でなければ、`style` の値の位置で G03121 とし、書ける名前を添える。
- `start` が 0 なら、`start` の値の位置で G03122 とする。
- 負の `start` は G02103、整数でない値と表でない値は G03137、未知のキーは G03136 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 同じファイルを章の配列に二度並べ、二つの項目の `page-numbering` が異なれば、二つ目の項目の `page-numbering` の値の位置（二つ目にないときは一つ目の値の位置）で G03123 とし、もう一つの値を関連する位置として添える。

PDF をターゲットに含むときは、組んだページについても検査する。

- ページを持たないセクション（後のセクションが同じページから始まった場合と、本がそのセクションの改ページの後に終わった場合）を、そのセクションの `page-numbering` の値の位置で警告 G07109 とする。
- セクションの表記でそのセクションのページの番号を書けなければ（`circled` の 51 ページなど）、セクションごとに書けない最初のページについて一つだけ、`style` の値の位置で G07110 とし、PDF を書かない。
  ノンブルを描かないページも、ページラベルとして書くので検査する。

HTML、EPUB、プレーンテキストはページを持たないので、`page-numbering` はこの三つの出力を変えない。

### 出力ターゲットとプラグインの宣言

マニフェストは、本の構成に加えて、出力ターゲット（PDF、画面で読む PDF、EPUB、HTML、プレーンテキスト、Markdown）ごとの設定（ISBN、PDF/A と PDF/UA の宣言、HTML と EPUB のフォントの同梱、プレーンテキストの縦書きと横書き）を持つ。
`golem build` は、`--target` で絞らなければ四つのターゲットをすべて生成する（[golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md)）。
画面で読む PDF（`pdf-screen`）は、`--target pdf-screen` で選んだときだけ作り、マニフェストの `[targets.pdf-screen]` があっても、`--target` を省いたビルドでは作らない（[root ADR 0431](adr/0431-plain-pdf-1-7-target.md)、「画面で読む PDF」の節）。
Markdown（`markdown`）は、マニフェストに `[targets.markdown]` があれば `--target` を省いたビルドでも作り、無ければ `--target markdown` で選んだときだけ作る（[root ADR 0606](adr/0606-markdown-output-target.md)、「Markdown の出力」の節）。
プレーンテキストの設定がなければ、縦書きと横書きの両方を生成する。

出力は、プロジェクトルートの `build` の下のターゲットごとのディレクトリ（`build/html` など）に、前の出力を消してから書く（[root ADR 0429](adr/0429-clear-the-target-output-before-writing.md)）。
書くターゲットは、選んだターゲットのうち、そのターゲットだけを止めるエラー（G07001 と G07155 から G07159 の版面の誤り、G08014 など）で外れなかったものである。
書き込みのときに消すのは書くターゲットの出力フォルダーだけで、選んでいないターゲットと、エラーで外れたターゲットのフォルダーは、書き込みのときには調べず、消さず、書かない。
エラーで書けなかったときの片付けは、PDF は prod のビルドの片付け（[root ADR 0326](adr/0326-discard-stale-pdf-after-build-errors.md)）に、EPUB は「EPUB の固定ページ対応表」の節に従う。
`build` か書くターゲットの出力フォルダーがシンボリックリンクなら、どのターゲットの出力フォルダーも消さず書かずに G08013 のエラーとする（[docs/adr/0035](adr/0035-security-hardening.md)、[ADR 0329](adr/0329-output-path-file-diagnostic.md)）。
同じパスに通常のファイルがあれば、同じくどのターゲットの出力フォルダーも消さず書かずに G08104 のエラーとする（[ADR 0329](adr/0329-output-path-file-diagnostic.md)）。
`golem build` はプロジェクトのルート、`build` と今回選んだターゲットの出力フォルダーにある通常の `.DS_Store` を取り除く。
`golem fmt` はプロジェクトのルートと整形対象の親フォルダーにある通常の `.DS_Store` を取り除く。
検査だけのコマンドは取り除かず、リンク、隠しフォルダー、プロジェクト外には入らない（[ADR 0329](adr/0329-output-path-file-diagnostic.md)）。

使うプラグインは人がマニフェストに宣言し、配布物のハッシュは処理系がロックファイル `plugins.lock` に書き出す。
ロックファイルは手で編集せず、リポジトリにコミットする。
同じ入力から同じ出力を得るには、使うプラグインのバイト列まで入力の一部として固定する必要があるためである。
宣言の形式と取得の手順は「プラグイン」の節で定める。

フィルタとプラグインの宣言の誤りも、原因の値の始まりに出す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
`.emet` に無いフィルタの名前（G03141）は `[[filters]]` か `[[book-filters]]` の項目の `filter` の値に、`function` のパスの誤り（G03002、G03003）は `function` の値に出す。
プラグインのファイルが無いこと（G06104）と、パスとデータの誤り（G03003）は、`[plugins.<名前>]` のその値に出す。
プラグインのフィルタの失敗（G06009、G06100）は、`[[filters]]` の項目の `plugin` の値に出す。

### Markdown の出力

`markdown` のターゲットは、Web やブログで表示するための GitHub Flavored Markdown（GFM）を書く（[root ADR 0606](adr/0606-markdown-output-target.md)）。
マニフェストの `[targets.markdown]` はキーを持たない表で、ほかのキーは G03136 とする。
`[targets.markdown]` だけのマニフェストも、出力ターゲットのある本として G03138 にしない。
`[targets.markdown]` が無い本では、`--target` を省いたビルドの出力は、このターゲットが無かったときと変わらない。

出力は、原稿のファイルごとに一つの Markdown のファイルを、`build/markdown/` の下に、原稿と同じ相対パスで拡張子を `.md` に替えて書く。
空の原稿のファイルは空のファイルになり、ほかのファイルは改行（LF）で終わる。
図版の画像は、HTML の出力と同じ画像（`web` の画像、プラグインが作った画像、色を置き換えた画像、文字で描いた図の SVG を含む）を、HTML の出力と同じ相対パスで `build/markdown/` の下に写す。
組み方向は横書きとし、縦書きの本でも、数の表記と注の番号はプレーンテキストの横書きの変種と同じにする。
同じプロジェクトと同じ `golem` からは、同じバイト列の Markdown と同じ画像が出る。

ブロックは、空行を一つはさんで並べ、段落は一行に書く。
各ブロックの書き方は次のとおりである。

| IR | Markdown |
| --- | --- |
| 段落 | 一行。字下げはしない |
| 強制改行 | 行末の `\` |
| 見出し | 階層の数の `#`（六を超える階層は六つ）と、プレーンテキストと同じ番号と題 |
| 箇条書きと番号付きのリスト | `- ` と `N. `。番号は各項目の番号で、表示はリストの最初の項目の番号から始まる。入れ子と項目の二つめ以降のブロックは、項目の本文の始まりまで空白で下げる |
| 定義リスト | 用語を `**` で囲んだ項目と、空行の後に下げた説明からなる箇条書き。用語が複数あれば行末の `\` でつなぐ |
| 表 | GFM の表。見出しの行の無い表は、空のセルの見出しの行を持つ。揃えは区切りの行の `:` で表す。セルの中の改行は `<br>` とする。GFM の表には結合が無いので、結合されるセルは空のセルにする（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。キャプションは、プレーンテキストと同じく `[tables] caption-position` の位置の段落にする |
| コードブロック | 中身の最も長いバッククォートの連なりより一つ長い（三つ以上の）フェンスに、言語の名前を付ける。キャプションとファイル名はフェンスの前の段落にし、差分の印と丸数字はプレーンテキストと同じく行に書く |
| 図版（画像） | `![代替テキスト](画像のパス)` の段落と、その後のキャプションの段落 |
| 図版（Emet の図） | 代替テキストの段落 |
| 目次 | 番号と題の箇条書き。各項目は、その見出しを持つ Markdown のファイルへのリンクにする |
| 参考文献と、プラグインの一覧の出力 | プレーンテキストと同じ項目の箇条書き |
| 索引 | 出力しない |
| 区切り | テキストの区切りはその文字の段落、罫線の区切りは `---` |
| テキストフレーム | 中のブロックをそのまま並べる |
| 改ページ、ページの制御、パス、マスターページ、ページを隠す指定 | 出力しない |
| 黒塗りのブロック | `[黒塗り]` の段落 |

インラインは次のとおりに書く。
Markdown に無いものは HTML の要素で書き、CSS は書かない。

| IR | Markdown |
| --- | --- |
| 文字 | 下のエスケープの規則で書く |
| ルビ | `<ruby>親文字<rp>（</rp><rt>読み</rt><rp>）</rp></ruby>`。反対側のルビは書かない |
| 圏点 | HTML と同じ `class`（`kenten kenten-<形>`）を持つ `<span>` |
| 文字スタイルの `strong` と `bold` | `**` で囲む |
| 文字スタイルの `italic` | `*` で囲む |
| 文字スタイルの `code` | 中身の最も長いバッククォートの連なりより一つ長いバッククォートで囲む。中身の両端がバッククォートのときと、両端が空白のときは、内側に空白を一つずつ足す |
| そのほかの文字スタイル、色、フォントの指定、縦中横、正立欧文 | 中身だけ |
| 割注 | 全角の括弧で囲んだ中身 |
| 数 | 横書きの数の文字列 |
| 相互参照 | 解決した文字を、参照先を持つ Markdown のファイルへのリンクにする。見出しへのアンカーは付けない |
| ページ番号への参照（`[ref-page]`） | 出力しない |
| 脚注、章末の注、傍注 | GFM の脚注。参照は `[^ラベル]`、定義は注を置いたファイルの末尾の `[^ラベル]: 本文` で、二つめ以降の段落は四つの空白で下げる。ラベルは、脚注では注の番号、傍注では `s` と番号、章末の注では `e` と番号とする |
| 索引の印、一覧の項目の印 | 出力しない |
| 引用の印 | プレーンテキストと同じ文字 |
| 校正のコメント | dev のビルドでだけ、プレーンテキストと同じ文字 |
| アキ、詰め、行の中の寄せ、均等割り付け | プレーンテキストと同じ |
| 黒塗り | `[黒塗り]` |
| リンク | `[文字](URL)`。文字が URL と同じで、URL がスキームを持ち空白と山括弧を含まなければ `<URL>` |
| 言語 | `<span lang="言語">` |
| 読みを持つ単位 | HTML と同じ `role="img"` と `aria-label` を持つ `<span>` |

文字は、Markdown の記法として読まれないように書く。

- 文字の中の `` \ ` * _ [ ] < > # + - . ! | ~ & `` の前に `\` を置く。
- HTML の要素の中の文字は、`&`、`<`、`>`、`"` を文字参照にし、ほかの上の記号の前に `\` を置く。属性の値は文字参照だけにし、表のセルの中では `|` も `&#124;` にする。
- 段落、見出し、セルの両端の空白とタブは、`&#32;` と `&#9;` の文字参照にする。行頭の `=` と、行頭の数字に続く `.` と `)` の前には `\` を置く。
- 表のセルの中では、インラインのコードとリンクの行先の `|` を `\|` とする。
- リンクの行先は、空白か山括弧を含めば `<` と `>` で囲み、そうでなければ `(`、`)`、`\` の前に `\` を置く。リンクの行先と画像のパスは、書いている Markdown のファイルからの相対パスで書く。

### diagnostics の抑制

マニフェストの `[diagnostics]` の表は、diagnostics の扱いを決める（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[docs/adr/0104](adr/0104-info-severity.md)）。

- `silence-notices` に並べたコードの notice は、`golem build`、`golem check`、`golem lint`、LSP のどれにも出ない。
- `silence-info` に並べたコードの info は、`--verbose` を付けた `golem build`、`golem check`、`golem lint` にも、LSP にも出ない。

```toml
[diagnostics]
silence-notices = ["G02062", "G04007"]
silence-info = ["G07047"]
```

`silence-notices` に並べられるのは notice のコードだけであり、`silence-info` に並べられるのは info のコードだけである。
ほかのコードは、その要素の位置でエラー（G03024）とする。
もう一方の一覧に書くコードは G03159、形の誤ったコードと文字列でない要素は G03158 とし、位置は同じくその要素である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
メッセージは、コードがもう一方の一覧に書けるときに、その一覧の名前を添える。
値が配列でない場合は G03137、`[diagnostics]` の未知のキーは G03136 とする。
すべての notice とすべての info を抑制する値は設けない。

### 関数に許す要求

マニフェストの `[functions.requires]` の表は、`.emet` の関数に許す要求を並べる（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)、「関数の要求」の節）。
キーは要求の種類で、今の種類は関数が読むファイルの `file`（プロジェクトのルートからの相対パスの配列）だけである。
要求 `command` と `setting` は、ここに書かずに使える（「関数の要求」の節）。
ほかのキーは G03101、`[functions]` の未知のキーは G03136、配列でない値は G03137 とする。

### プロジェクト全体の変数

マニフェストの `[vars]` の表は、プロジェクト全体の変数を宣言する（[docs/adr/0185](adr/0185-project-wide-variables.md)）。
どのファイルからも `@import` なしで、予約した名前空間 `vars` を通して読める（「本文からの参照」の節）。
値は TOML の値で書き、式は書けない。
値は dev と prod のどちらのプロファイルでも同じである。

```toml
[vars]
product = "Golem"
version = "0.1.0"
edition_count = 3

[vars.author]
short = "tett23"
```

TOML の型は、式の値に次のように写す。

| TOML | 式の値 |
| --- | --- |
| 文字列 | 文字列 |
| 整数 | 整数（0 以上なら自然数） |
| 真偽値 | 真偽値 |
| ローカルの日付（`2026-11-06`） | `2026-11-06` の形の文字列（`meta.date` と同じ） |
| 配列 | 配列（要素も同じ規則で写す） |
| 表 | 連想配列（`vars.author.short` で引く） |

表にない型と、識別子の形でないキーは誤りとする。
浮動小数点数、時刻、日時（ローカルの時刻、ローカルの日時、時差つきの日時）は、配列の要素と表の中の値も含めて G03109 とする。
浮動小数点数を拒むのは、TOML の読み込みが `Double` を経るので、書いた値と違う有理数になりうるためである。
キーは、表の中のキーも含めて、式の識別子の形（`[a-zA-Z_][a-zA-Z0-9_]*`）でなければ G03110 とする。
`meta` と違い、キーの `-` を `_` に直さず、書いたとおりの名前で引く。
二つのコードの位置は、誤った値かキーである。
`[vars]` が表でない場合は G03137 とする。

### 定義の取り込み

定義の取り込みはソースファイルに `@import` で書く。
取り込めるのは、`@set` で定義した変数と、`.emet` の関数である（「関数の言語 Emet」の節）。
パスの拡張子が `.emet` なら関数の取り込み、そうでなければ変数の取り込みとする。
名前色やスタイルは `style.toml` に置き、`@import` では扱わない。

`@import` の書き方は、名前空間つきの取り込みと名前を並べた取り込みの二つである（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。

```
@import common/values.gm * as values
@import functions/book.emet { tax-included, word-table, total }
```

名前空間つきの取り込み（`@import パス * as 名前空間`）で取り込んだ定義は、`as` で付けた名前空間を通してのみ参照できる（例：`[= values.price]`）。
名前を並べた取り込み（`@import パス { 名前, 名前, … }`）は、並べた名前を名前空間なしで参照できるようにする（例：`[= total(xs)]`、`[tax-included 1000]`、`@word-table`）。
並べる名前は `.gm` から使うときの名前で、`.emet` からは `pub inline` と `pub block` のコマンドの名前（文字列で名前を書いたものはその名前）と `pub fn` の関数の名前を、変数のファイルからは `@set` の変数の名前を並べる。
一つの名前が二つ以上の種類で公開されていれば、その名前を並べると、公開されたすべての種類を取り込む。
並べた名前は、`@import` を書いたファイルの中で、`@import` の行より後で見える。
同じファイルで、同じパスを二つの形の両方で取り込んでよい。

名前の並びは `{` で始め `}` で終え、項目を `,` で区切る。
`{`、`}`、`,` の前後の空白は、あってもなくてもよい。
パスの後ろの語を、語の境目と、語の中の `{`、`}`、`,` で区切った字句の並びが、`{`、項目、（`,`、項目）の繰り返し、`}` の順でなければ G03009 とする。
項目の形は、後の別名の段落で定める。
名前のない並び（`{ }`）、最後の名前の後の `,`、`,` のない名前の並び（`{ a b }`）、二つの形を混ぜたもの（`* { a }`、`{ a } as ns`）、`*` だけのものも G03009 である。
`*` のない `@import パス as 名前空間` は G03295（エラー）とし、メッセージで `@import パス * as 名前空間` と書くよう示す。
`golem migrate` の規則 `import-star-0451` は、この形を `* as` の形に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)、「[migrate](#migrate)」の節）。

名前の並びの各項目は、名前一つか、`元の名前 as 別名` である（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。

```
@import functions/book.emet { tax-included as tax, total }
@import common/values.gm { price as base_price }
```

`元の名前 as 別名` は、取り込む先が公開する元の名前の定義を、取り込む側のファイルで別名で参照できるようにする。
別名を付けた項目は、元の名前を取り込まない。
たとえば、`{ toc2 as toc }` の後の `@toc` は上書き（後に述べる）により取り込んだ関数を呼び、`{ toc as mytoc }` の後の `@toc` は組み込みの目次のままである。
別名の無い項目の別名は元の名前とし、元の名前と同じ別名を書いた項目（`{ total as total }`）は、別名の無い項目と同じ意味である。
同じ並びで、同じ元の名前に別々の別名を付けてもよい（`{ total as sum, total as amount }`）。

項目の字句は、位置で読む。
項目の一つ目の字句は、`as` であっても元の名前である。
二つ目の字句が `as` なら別名の印で、`,` か `}` なら項目は元の名前だけで終わる。
別名の印の後の三つ目の字句は、`as` であっても別名であり、その後の字句は `,` か `}` でなければならない。
この形にならない並びは G03009 である。
たとえば、`{ a b }`、`{ a as }`、`{ a as b as c }`、`{ as as }` は G03009 である。
一方、`{ as }` は元の名前 `as` の項目、`{ as as b }` は元の名前 `as` と別名 `b` の項目、`{ a as as }` は元の名前 `a` と別名 `as` の項目、`{ a, as }` は二つの項目である。
`as` の前後には空白を置き、空白の無い `fooasbar` は一つの名前の字句になる。

別名は、元の名前の定義を使う場所の名前の規則に従わなければならない。
インラインのコマンドとブロックコマンドでは `.gm` のコマンドの名前の規則（英小文字で始まり、英小文字、数字、`-` だけからなる）、式（式の関数と変数）では式の名前の規則（英字か `_` で始まり、英字、数字、`_` だけからなる）である。
元の名前が二つ以上の使う場所で公開されていれば、そのすべての規則に従わなければならない。
従わない別名は G02278（エラー）とし、その別名には後の検査（重なり）を当てず、取り込まない。

検査は、名前によって次のように当てる。

| 検査 | 当てる名前 |
| --- | --- |
| 取り込む先が公開していない（G02276） | 元の名前 |
| 別名の形（G02278） | 別名 |
| 予約語（G02275） | 別名 |
| 重なり（G02270 から G02274、G02277）と上書き | 別名 |
| 使う場所（インライン、ブロック、式） | 元の名前の定義の種類 |

一つの項目の検査は、別名の G02275、元の名前の G02276、別名の G02278、重なりの順に調べ、当たった検査の後の検査はしない。
G02276 は元の名前の位置で、ほかの diagnostic は別名の位置で報告する。
予約語を別名だけで調べるので、取り込む先が予約語の名前（`pub fn meta` など）を公開していても、予約語でない別名を付ければ取り込める。
取り込む先を読み込めないとき（読み込めなかった `.emet` と、プロジェクトの外のファイルの評価（後に述べる）での変数のファイル）は、使う場所が分からないので、G02278 を調べない。
組み込みのコマンドの名前で決まる前処理と短縮記法（後に述べる）は、別名で決まる。
そのため、`{ my-code as code }` の `[code …]` は前処理を受け、`{ code as c }` の `[c …]` は受けない。
`golem fmt` は、項目を `元の名前 as 別名`（`as` の前後に空白を一つ）に整える。
元の名前と別名が同じ項目は、`golem migrate` の規則 `import-alias-0458` が `元の名前` に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
以下の重なり（G02270 から G02274、G02277）と上書きの記述の「並べた名前」は、別名を付けた項目では別名を指す。

名前を並べて取り込んだ名前は、使う場所ごとに、次の相手と重なればエラーにする。
使う場所は、インラインのコマンド、ブロックコマンド、式（式の関数と変数）の三つで、別々に調べる。
たとえば、変数 `toc` は式で使う名前なので、ブロックコマンド `@toc` とは重ならない。

| 重なる相手 | 調べる場所 | コード |
| --- | --- | --- |
| 上書きできない組み込みのコマンドの名前（`@import`、`@set`、`@frame`、属性など。「プラグイン」の節の「種類」の表） | ブロック | G02270 |
| プロジェクトが宣言したプラグインのコマンドの名前（`overrides` と `block-overrides` で上書きを宣言したプラグインのコマンドを含む） | インライン、ブロック | G02271 |
| 同じファイルのほかの `@import` が並べた名前 | 三つとも | G02272 |
| 同じ並びの中で前に書いた名前 | 三つとも | G02273 |
| 同じファイルで `@set` した変数の名前 | 式 | G02274 |
| 組み込みの式の名前（関数の `join` と定数の `pi`、`e` など） | 式 | G02277 |

並べた名前が予約語（`doc`、`meta`、`vars`、`true`、`false`、`nil`）なら G02275 とし、この名前のほかの検査はしない。
予約語でなく、取り込む先にその名前（別名を付けた項目では元の名前）が公開されていなければ G02276 とし、この名前の重なりは調べない。
それ以外の名前は、重なる相手の種類ごとに、表のコードを一つずつ出す。
どの diagnostic も、`@import` の行のその名前の位置で報告する（別名を付けた項目では、G02276 は元の名前の位置、ほかは別名の位置）。
G02272 は、重なる名前を並べたどちらの `@import` にも出し、G02274 は `@set` と `@import` のどちらが先に書かれていても出す。
そのため、`@import` の行の順を入れ替えても、diagnostic の集合は変わらない。

重なった名前は、次のとおりに扱う。
組み込みの名前、プラグインのコマンド、`@set` の変数と重なった名前は、その使う場所には取り込まず、名前空間なしの参照は組み込みの名前、プラグインのコマンド、`@set` の変数を指す。
ほかの `@import` と重なった名前は、その使う場所の名前空間なしの呼び出しと参照を、何も出力しないものとして扱う。
どちらの定義を呼ぶかが `@import` の行の順で変わらないようにするためである。
その呼び出しと参照は、式、インラインのコマンド、ブロックコマンドの一つごとに G02280 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

並べた名前が、その使う場所で上書きできる組み込みのコマンド（「プラグイン」の節の「種類」の表）と同じなら、エラーにしない（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
その名前の呼び出しは、`@import` を書いたファイルの中で、`@import` の行より後で、組み込みのコマンドの代わりに取り込んだ関数を呼ぶ。
`@import` の行より前の呼び出しと、ほかのファイルの呼び出しは、組み込みのコマンドを呼ぶ。
上書きできないインラインのコマンドは `hide` と `math` だけであり、G02270 は、この二つと、ブロックの上書きできない名前だけで出る（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)）。
たとえば、`pub inline "index"` と `pub block "index"` の両方を公開する `.emet` から `{ index }` を並べると、`[index …]` と `@index` のどちらも取り込んだ関数を呼ぶ。
`{ frame }` を並べると、G02270 が一つ出て、`@frame` は組み込みのままである。

上書きしたファイルでは、上書きした名前の組み込みのコマンドを使えない（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
たとえば、ブロックの `note` を上書きしたファイルでは、`@note` で注の本文を定義できないので、名前で引く `[note x]` はいつも G02137 になる。
上書きした名前のほかのコマンドは組み込みのままであり、組み込みに戻すには、取り込みに別名を付ける（`{ note as n }`）。

名前を探す順は、使う場所ごとに次のとおりである。

1. 上書きを宣言したプラグインのコマンド（`overrides` か `block-overrides`）
2. 名前を並べた取り込みが上書きした、上書きできる組み込みのコマンドの名前
3. 組み込みのコマンド（ブロックでは、ファイルの設定と属性も）
4. プラグインのコマンド
5. 名前空間つきの関数
6. 名前を並べて取り込んだ、ほかの名前の関数

同じ組み込みのコマンドを、上書きを宣言したプラグインと名前を並べた取り込みの両方が上書きすると、G02271 になり、その名前は取り込まれない。
そのため 1 と 2 は同時には成り立たず、その呼び出しはプラグインのコマンドを呼ぶ。
2 の名前には、何も出力しない呼び出しとして取り込んだ名前（読み込めなかった `.emet` から並べた名前と、G02272 になった名前）も含む。
これらの名前の呼び出しは組み込みのコマンドを呼ばず、何も出力しない。
書き手が上書きを意図して並べた名前で、組み込みのコマンドの出力が黙って出ないようにするためである。

上書きした名前の呼び出しは、組み込みのコマンドの名前で決まる前処理と短縮記法を、組み込みのコマンドと同じく受ける。
上書きした名前の中から元の組み込みのコマンドを呼ぶ書き方はない。
名前空間つきの取り込み（`* as`）では、名前空間を通して呼ぶので上書きは起きない。

`.emet` のどれかの読み込みか型の検査に誤りがあるときは、`.emet` から並べたすべての名前の G02276、G02278 と重なりの検査をしない。
`.emet` の公開する名前が分からず、確かめられないことを報告しないためである。
それらの名前は、三つの使う場所に呼べない名前として入れる。
その名前空間なしの呼び出しと参照は、何も出力せず、式、インラインのコマンド、ブロックコマンドの一つごとに G02279 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
別名を付けた項目では、別名を呼べない名前として入れ、元の名前は取り込まない（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。

プロジェクトの外のファイル（マニフェストの届かないファイル）の評価は、変数のファイルの取り込みを解かず、そこで変数のファイルを指す `@import` を、読み込めなかった `.emet` を指す `@import` と同じく扱う（[root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)）。
名前を並べた取り込みでは、予約語の検査（G02275）だけを行い、G02276、G02278 と重なりの検査をしない。
別名を付けた項目では、別名を呼べない名前として入れ、元の名前は取り込まない。
並べた名前の名前空間なしの式での参照（`[= price]`）と、名前空間つきの取り込みの名前空間を通した式での参照（`[= v.price]`）は、その参照を含む式を評価せず、式ごとに G02281 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
`.emet` から取り込んだ名前の呼び出しと参照も、式、インラインのコマンド、ブロックコマンドの一つごとに G02281 とする。
その参照を含む式で `@set` した変数は定義されないので、その変数の参照は G02002 になる。
変数のファイルの名前のコマンドの形の呼び出し（`[price …]`、`@v.price`）は、プロジェクトの評価と同じ diagnostic にする。

import には次の規則を適用する。

- **解決の段階**：import は AST の段階で解決し、テキストとして展開しない。
  diagnostic のソース位置をファイルごとに保つためである。
- **循環**：評価に先立って import のグラフを作り、循環があればコンパイルエラーとする。
  エラーには循環の全経路と各 import 文の位置を示す。
  自分自身の import は長さ 1 の循環として扱う。
- **ファイルの同一性**：ファイルはプロジェクトルートからの正規化パスで同一性を判定する。
  書き方の違い、大文字と小文字の違い、シンボリックリンクによって同じファイルが別物と扱われると、循環の検出漏れや二重評価が起きるためである。
  評価も、変数のファイルの公開する変数を、`@import` の行が取り込みのグラフで指すファイルから引くので、`./`、`..`、シンボリックリンクを含む書き方によらず同じ変数を引く（[root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)）。
  大文字と小文字だけが異なる二つのパスは、書いたパスで比べてエラー（G03004）とし、どのファイルシステムでも同じ結果にする（[golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)）。
- **参照できる範囲**：プロジェクトルートの外、絶対パス、URL は import できない。
  外部のコードはプラグインの配布機構を通してのみ取り込む。
  決定性と隔離のためである。
- **共通の依存**：複数のファイルが同じファイルを import した場合、そのファイルは一度だけ評価し、結果を共有する。
  評価は純粋なので、結果は正規化パスをキーに再利用できる。

名前のスコープは、次の三種類ある。

- **`@set` の変数**：ファイル単位で有効である。他のファイルからは、名前空間つきの取り込みの名前空間を通して見えるか、名前を並べた取り込みで並べた名前として見える。
- **マニフェストの `[vars]` の変数**：予約した名前空間 `vars` を通して、どのファイルからも `@import` なしで見える（[docs/adr/0185](adr/0185-project-wide-variables.md)）。
  `vars` は名前空間なので、`@set` の変数とも `meta` とも名前が重ならない。
- **相互参照のラベル**（章、節、図などへの参照先）：文書全体で一つの名前空間を持つ。
  ページ番号への参照や目次は、ファイルをまたいで参照先を解決する必要があるためである。
  ラベルの重複はコンパイルエラーとする。

## 原稿の読み方

原稿の読み方を決める設定は、マニフェストの `[source]` に書く（[docs/adr/0013](adr/0013-paragraph-separator.md)）。
今の設定は、段落の区切り方を選ぶ `paragraph-separator` だけである（「段落内の改行」の節を参照）。

```toml
chapters = [
  "chapters/01.gm",
  { file = "chapters/02-en.gm", paragraph-separator = "blank-line" },
]

[source]
paragraph-separator = "line"
```

| キー | 値 | 既定 | 意味 |
|---|---|---|---|
| `paragraph-separator` | `"blank-line"` か `"line"` | `"line"` | `blank-line` は空行で段落を区切る空行の様式、`line` は改行ひとつで段落を区切る改行の様式 |

ファイルごとに変えられる設定は、`[source]` のキーに限る。
章の配列の項目にも `[source]` のキーを書け、その章のファイルにだけ適用される。
ファイルの先頭の `@manifest paragraph-separator=line` でも、そのファイルにだけ適用される値を書ける（[docs/adr/0014](adr/0014-in-file-settings.md)）。
一つのファイルに適用される値は、ファイルの中の上書き（`@manifest`）、章の項目、`[source]`、既定の順で、最初に見つかったものとする。
`@import` でだけ参照されるファイルには、そのファイルの `@manifest` か `[source]` の値が適用され、取り込む側には及ばない。

`@manifest` のキーのうち、`manifest.toml` にあるが上書きできないキー（`title` など）は G02164、`manifest.toml` のどのキーでもないキーは G02050、不正な値は G02051 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`manifest.toml` のキーは、表の中のキー（`[targets.pdf]` の `isbn` など）も含めた、すべてのキーの末尾の名前であり、書き手が名前を決めるキー（`[vars]` の変数の名前など）は含まない。
`@manifest` と `@style-def` の引数の誤りは原因ごとのコードとし、位置引数の数の誤りだけを G02052 とする（[docs/adr/0132](adr/0132-setting-command-codes-by-cause.md)）。

既定は改行の様式である（[docs/adr/0193](adr/0193-line-paragraph-separator-by-default.md)）。
日本語の原稿は、一つの段落を一行に書き、改行で段落を区切ることが多いためである。
`[metadata]` の `language` からは推定しない。
言語を変えただけで段落の数が変わるのを避けるためである。
英語の本も、`paragraph-separator` を書かなければ改行の様式になる。

`[source]` に `paragraph-separator` を書いていないプロジェクトには、notice の G03120 を `manifest.toml` の先頭に出す（[docs/adr/0193](adr/0193-line-paragraph-separator-by-default.md)）。
原稿の読み方が既定に依ることを、既定が変わったことを知らない書き手に知らせるためである。
章の項目かファイルの中の上書きで、すべての原稿の値が決まっていても、`[source]` に書いていなければ出す。
判定を `manifest.toml` だけで決めるためである。
`golem new` の雛形の `manifest.toml` は、`[source]` に `paragraph-separator = "line"` を書く。

未知のキーは G03136、値の型の誤りは G03137、不正な値は G03001 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
同じファイルを章の配列に二度並べ、項目の `[source]` のキーで適用される値が異なる場合は G03139 とし、二度めの項目の値の始まりに出す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

### 黒塗り

`[hide width=6zw: 非公開の語句]` はスロットを一つの黒い矩形に置き換える。
幅の既定値は `4zw` で、行送り方向の寸法はその場所の文字サイズである。
`@hide height=18mm` は本体を黒い矩形に置き換える。
行送り方向は `height` で指定し、文字が進む方向の寸法は `width` を省くと段の幅にする。
スロットと本体の命令は評価せず、本文、診断の抜粋、図版のリソースにも含めない。
HTML と EPUB とタグ付き PDF には読み上げ用の「黒塗り」を付け、プレーンテキストには `[黒塗り]` を出す（[root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)）。

`@hide page=3 x=20mm y=30mm width=36mm height=8mm` は PDF の指定ページの矩形を隠す。
ページ番号は成果物の先頭から数え、原点は仕上がり範囲の左上とする。
座標と寸法を絶対長さで指定し、命令に本体を付けない。
Golem は、交差した描画項目を出力する前に除き、その上に黒い矩形を描く。
交差やリソースの共有関係を確定できない指定と、ページ座標を使う原稿を PDF 以外に出力する指定はエラーになる。
エラーになった出力の既存ファイルはそのまま残る。

### 続けて書いたブロックコマンドと本体

空行を挟まずに続けて書いたブロックコマンドの行（まとまり）は、一つのコマンドとして読む（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。
まとまりのコマンドは、評価がその位置でその名前を解いた先によって、次の種類に分かれる。

| 種類 | コマンド |
| --- | --- |
| 本体を受け取るコマンド | `.emet` の `pub block` のうち最後の引数が `Blocks` のもの（名前空間つきの呼び出し、名前を並べて取り込んだ呼び出し、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md) の上書きを含む）、プラグインのブロックコマンド（`block-overrides` の上書きを含む）、組み込みの `@note`、`@endnote`、`@frame`、`@style`、`@lang`、内容の変数を宣言する `@set 名前` |
| 明示した本体だけを受け取るコマンド | 組み込みの `@figure`。既存のキャプション本体は字下げか `:::` で渡し、暗黙の直後の段落は受け取らない |
| 属性 | `@label`、`@number`、`@nonumber`、`@notoc`、`@toc-title`、`@caption`、`@column-widths`、`@math` |
| 出すだけのコマンド | 本体を受け取らず、属性でもないコマンド（式の変数を宣言する `@set 名前 = 式`、`@import`、`@toc`、`@index`、`@bibliography`、`@channel`、`@printings`、`@table`、`@listing`、最後の引数が `Blocks` でない `pub block` など） |
| 解いた先が分からない名前 | 呼べない名前として取り込んだ名前（読み込めない `.emet` から並べた名前、G02272 の名前）、読み込めない `.emet` の名前空間つきの名前 |

`.emet` の `pub block` が `Inlines` を取るときは、コマンド名と引数の後ろに `:` と空白を書き、行末までを一つの散文スロットとして渡せる（[root ADR 0693](adr/0693-accept-inline-prose-in-emet-block-commands.md)）。
`Inlines -> Blocks -> Blocks` のコマンドでは、同じ行の散文と次の行の本体を別々の引数として渡す。
宣言と散文スロットの数が合わなければ G02122 とし、出力を作らない。

```golem
@recipe.box: 次の段落は [strong: 校正] の例です。
  二度目の校正で、行末を確かめます。
```

まとまりは、次の順に読む。

1. ファイルの設定（`@manifest` など）をまとまりから抜き、G02049 とする。
2. 改ページの仲間（`@page-break`、`@column-break`、`@no-page-break`、`@need-lines`、`@page-lines`、`@columns`、`@blank-line`、`@separator`）をまとまりから抜き、まとまりの前に置く。内容の変数を宣言する `@set` と、内容の変数を渡す `@frame` より後に書いたものは本体に入る。
3. `@note` か `@endnote` があれば、その外側（前）の属性、`@style`、`@lang` を G02013 として除く。
4. 同じ属性か、同じ `@style` か `@lang` を二度以上書けば、先に同じものがある二つ目以降の行のそれぞれに G02012 を出す。エラーの後の評価では、`@style` も含めて、最後に書いたものを残す（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
5. 残ったコマンドを書いた順に c1、…、cn とし、後のコマンドほど内側にある一つのコマンドとして評価する。

各コマンド ci は、一つ内側の結果を受け取り、自分の結果を返す。
本体を受け取るコマンドは、ci+1 から cn までとまとまりの本体を、自分の本体として受け取る。
属性は、内側の結果の最初のブロックに付く。
出すだけのコマンドは、cn ならその出力が結果になり、cn でなければ書いた位置で評価して出力を前に置く。
解いた先が分からない名前は、出すだけのコマンドとして扱い、何も出力しない。
本体を受け取るコマンドの本体が無いときは、そのコマンドの本体の無いときの diagnostic になる。
属性の内側の結果が空で、まとまりに本体も無いときは、G02010 とする。

G02011 は、まとまりごとに一つ出す。
G02011 の判定では、明示した本体だけを受け取る組み込みの `@figure` も、出すだけのコマンドと同じに数える。
出すだけのコマンドを cn でない位置に置き、その外側に属性があるとき、または cn が出すだけのコマンドで、まとまりの本体が直後の一つのブロックのときである。

cn が出すだけのコマンドで、まとまりの本体が `:::` で囲んだブロックのときは G02123 とし、囲んだ中はふつうのブロックとして順に組む。
組み込みの `@toc`、`@index`、`@bibliography`、`@channel`、`@table`、`@listing`、`@import`、`@path` の下に字下げした本体を書いたときは、G02097 とし、本体を組まない（[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)）。
`@import` のほかは、そのコマンドも何も出力しない。
設定と改ページの仲間を抜いた後にコマンドが残らないまとまりに、`:::` で囲んだブロックがあるときも G02123 とする。
G02011 と G02123 では、解いた先が分からない名前を出すだけのコマンドとして数え、ほかのまとまりと同じ規則で出す（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
入れ子のまとまりにも、同じ規則を当てる。
プラグインの読み込みに誤りがあって未知になった名前（G02282）も、出すだけのコマンドとして数える。

本体を受け取るコマンドの本体は、結果の置き方で二つに分かれる（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
改ページの仲間と `---` を本体に書いたときの扱いは、この種類で決まる。

| 種類 | コマンド | 本体の中の改ページの仲間 |
| --- | --- | --- |
| 結果をその場に置く本体 | `@style`、`@lang`、`.emet` のブロック関数、プラグインのブロックコマンド | 誤りにせず、結果の同じ順の位置に残す |
| 入れ物を作る本体 | `@frame`、`@set 名前`、`@note`、`@endnote`、図版のキャプション | 一つごとに報告して捨てる。コードは、`@frame` と `@set 名前` では G02256、`@note` と `@endnote` では G02141 である。キャプションでは、`@page-break` と `@column-break` が G02059、`@no-page-break`、`@need-lines`、`@page-lines`、`@columns` が G02071、`@blank-line` が G02093、区切りが G02159 である |

結果をその場に置く本体の改ページの仲間は、置かれた位置が最上位でなければ（箇条書きの項目の中など）、ファイルの評価の最後の検査が G02059、G02071、G02093、G02159 にする。
入れ物を作る本体では、改ページの仲間を単独のブロックとして書いても、段落の前に置いて同じまとまりにしても、同じく報告する。

まとまりの本体は、次の三つの書き方のどれかで書く。

1. 字下げした本体：cn の行の後に 2 つ深く字下げして書き、cn の本体になる。c1 から cn−1 のどれかが字下げした本体を持てば、まとまりはそのコマンドで分かれる。cn が字下げした本体を持てば、直後のブロックはまとまりに含めず、ふつうのブロックとして組む。
2. 直後の一つのブロック：cn の行のすぐ次の行から書いた一つのブロックで、見出しも含む。
3. `:::` で囲んだブロック：cn の行のすぐ次の行の `:::` だけの行から、`:::` だけの行までのブロックである。

段落の区切りは、ファイルの段落の様式が決まった後、本体の束縛とスタイル適用より前に共通の処理で決める（[root ADR 0473](adr/0473-normalize-paragraph-blocks-before-body-binding.md)）。
改行の様式の通常の改行は段落を分け、空行の様式の空行のない本文は一段落になる。
強制改行は、一つの `Paragraph` ブロックの中の `LineBreak` として保つ。
`line-breaks = "keep"` は、一段落の内部の改行だけを保持し、別の段落を結合しない。
正規化した各段落にも原稿の位置を保ち、リストの項目や表のセルを周囲のブロック列に取り出さない。
空行を挟まずに段落の行に続くディスプレイの数式も、この処理が段落の中に入れる（「段落の中のディスプレイの数式」の節、[root ADR 0783](adr/0783-keep-a-paragraph-through-display-math.md)）。

暗黙の本体は、正規化した直後の一ブロックだけである。
後続の段落はふつうのブロックとして一度ずつ評価する。
字下げした本体が正規化後に複数ブロックになった場合と、一ブロックの本体に渡す関数やプラグインの出力が複数ブロックになった場合は、本体の範囲に G02290 を一つ出し、成果物を生成しない。
複数のブロックを渡すには `:::` で囲む。
この囲みは段落を結合せず、Emet とプラグインにも段落ごとのブロックを渡す。
空の生成結果の扱いは、それぞれのコマンドの規則を保つ。

`next-style` は、各ブロックを順に評価した結果の最後のブロックで決める。
最後が段落なら、その段落スタイルの `next-style` を使う。
最後が見出しなら、その階層の `paragraph-style` に結び付けた段落スタイルの `next-style` を使う（[root ADR 0468](adr/0468-paragraph-styles-for-headings-and-lists.md)）。
空の出力は直前の状態を保つ。
次スタイルが無い場合と、最後が段落でも見出しでもない場合は、既定の本文へ戻る。
いずれも、正規化した段落の境界は変えない。

`:::` の文法は次のとおりである。

- 開く行は、ブロックコマンドの行（`@set` の行を含む）のすぐ次にある、そのコマンドと同じ字下げの `:::` だけの行である。行末の空白は無視する。
- 開いた中では、開いた行と同じ字下げの `:::` だけの行が段落を終え、閉じる行になる。その行がブロックコマンドの行のすぐ次にあれば、入れ子の開く行になる。コードブロックの中の行は、閉じる行として数えない。字下げの深い段落の続きの行の `:::` は、段落の本文である。
- 閉じる行が無いまま、ファイルか外側の本体が終われば G01030（エラー）とし、位置は開いた行である。開いた中は、そこまでを本体として読む。
- 正規化と評価の後にも一ブロックだけで、受け手の検査に誤りがなく、囲みを除いて同じ一ブロックを渡せる場合だけ G01031（情報）とする。位置は開いた行である。複数段落、未知の名前、本体を受け取らないコマンド、設定、複数ブロックの生成結果、囲みを除くとキャプションにならない `@figure` には出さない。本体を数えるために二度評価しない。
- 開く行の位置でも閉じる行の位置でもない `:::` だけの行は、段落の本文である。

文法は、規則の引数の字下げに、`:::` の中かを表す値（2 の 20 乗）を足して渡す。
同じ字下げの段落の続きの行は、この値があるときだけ `:::` の行で終わり、字下げを深くした規則（本体、リストの項目、定義）にはこの値を渡さない。
構文木では `:::` の囲みが `NDiv` の節点、`:::` が `KDivMark` の字句になり、AST ではまとまりの本体の `Fenced` になる。
`golem fmt` は三つの書き方をそのまま残し、`:::` の中を字下げしない本体として整形する。
LSP は、`:::` の囲みを折りたたみの範囲として返し、`:::` を区切りの記号（`keyword`）として色付けする。

### 出力に書けない文字

XML 1.0 の `Char` に当たらない文字を、**出力に書けない文字**と呼ぶ（[docs/adr/0042](adr/0042-control-characters-and-glob-metacharacters.md)）。
U+0000 から U+001F のうちタブ、改行、復帰以外と、U+FFFE、U+FFFF、サロゲートの符号位置である。
U+007F と C1 制御文字（U+0080 から U+009F）は XML が許すので、含めない。
Golem は、出力に書けない文字を出力の側で置き換えず、読み込みの段階でエラーにする。
置き換えると、入力と出力が黙って食い違うためである。

- 原稿の本文、見出し、リスト、表のファイルのセル、`@listing` のファイル、`@import` で取り込んだ値などの文字列にあれば、評価の段階で G02089 とする。golem-eval が golem-doc の IR の文字列を作った後に、IR の文字列を一つずつ検査する。位置はその文字を含む文字列であり、表のセルとコードブロックでは `@table` と `@listing` のブロックである。
- `manifest.toml` の文字列の値（`[metadata]` のすべての文字列と、ほかのテーブルの文字列）にあれば、golem-project がスキーマの検査の前に G03028 とする。位置はその値の TOML の位置であり、メッセージはキーの経路と文字の符号位置（`U+0001` の形）を述べる。TOML の文字列に生の制御文字は書けないので、これに当たるのは `\u0001` のようなエスケープである。
- 参考文献の CSL-JSON のファイルの文字列かオブジェクトのキーにあれば、ファイルを読むときに G03108 とし、そのファイルの項目を一つも使わない。引用されているかどうか、Golem が読むフィールドかどうかを問わず、ファイル全体を検査する。位置は `manifest.toml` の `bibliography` のそのファイルの値（配列なら、その要素）の始まりで、ファイルの中の場所は JSON Pointer で示す（「参考文献」の節、[docs/adr/0159](adr/0159-unwritable-characters-in-csl-json.md)、[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。

原稿と `manifest.toml` では、一つの文字列に複数あれば最初の一つを述べ、文字列ごとに一つ出す。
CSL-JSON のファイルでは、ファイルごとに一つ出す。
ターゲットを問わず、プレーンテキストと PDF でもエラーにする。
XML の出力だけで拒むと、ターゲットによって同じ原稿が通ったり止まったりするためである。
dev と prod の両方でエラーであり、LSP も同じく出す。
読み込みで拒むので、HTML、EPUB、XMP の XML の文字を置き換える処理（`<`、`>`、`&`、`"`）に出力に書けない文字が届くことはない。

## メタデータ

書名、著者、発行日などのメタデータは、マニフェストの `[metadata]` に書く。
メタデータは意味内容の一部なので、媒体契約に従い全媒体で同一とする。
処理系はこれを各ターゲットの形式（PDF の XMP、EPUB のパッケージ文書、HTML の meta 要素）に写像する。
文字列の値に出力に書けない文字があれば G03028 とする（「出力に書けない文字」の節、[docs/adr/0042](adr/0042-control-characters-and-glob-metacharacters.md)）。

```toml
[metadata]
id = "urn:uuid:3f6c..."
title = "Golem 入門"
title-reading = "ゴーレムにゅうもん"
language = "ja"
date = 2026-10-11
edition = "1.0"
publisher = "..."
publisher-person = "佐藤 一郎"

[[metadata.creators]]
name = "山田 太郎"
reading = "やまだ たろう"
role = "author"

[[metadata.contributors]]
name = "鈴木 花子"
role = "editor"

[[metadata.contributors]]
name = "株式会社〇〇印刷"
role = "printer"

[[metadata.printings]]
edition = 1
printing = 1
date = 2026-10-16

[targets.pdf]
isbn = "978-..."

[targets.epub]
isbn = "978-..."
```

`id` は本の識別子であり、必須とする。
プロジェクトを作るときに一度だけ生成し、以後は変えない。
書名と著者の読み（`title-reading`、`reading`）は任意の項目であり、EPUB では電子書店での並べ替えや検索に使われる。

`[targets.html]` と `[targets.epub]` の `fonts` は、フォントを同梱するか（`"embed"`）、総称の書体だけを指定するか（`"generic"`、既定）を決める（「フォント」の節の「HTML と EPUB のフォント」、[ADR 0423](adr/0423-generic-font-families-for-html-and-epub.md)）。

### EPUB の固定ページ対応表

`[targets.epub]` の `page-map` に JSON ファイルのパスを指定すると、対応する固定ページ版のページ一覧を EPUB のナビゲーション文書に書く（[ADR 0386](adr/0386-page-list-and-page-colors.md)）。
指定を省くとページ一覧を作らない。
リフロー後の画面番号は推定しない。

```toml
[targets.epub]
page-map = "fixed-pages.json"
```

対応表の `sources` はプロジェクトルートからの原稿パスと、小文字の 16 進数 64 桁の SHA-256 の対応であり、文書を構成するすべての原稿を含める。
`pages` は固定ページの物理順の配列で、`page` は正の整数の物理ページ、`label` は表示ノンブルである。
`file`、`line`、`character` は原稿の本文位置を表し、行と UTF-16 の列は 0 から数える。
この三つをすべて省いたページと、本文の文字に一意に対応しないページは一覧から除く。
元の AST の文字、エスケープ、式の区間を、出力の文字列に照合する。
式の結果や数の表記など文字ごとの対応がない部品は、その部品の先頭を指す。
同じ原稿位置を本文に複数回展開した場合や、式の出力の境界を一意に定められない場合は、対応しない位置として扱う。
原稿の SHA-256 が一致しない対応表、範囲外の位置、逆順の位置はエラーにする。
対応表を読めないとき（G03272 から G03277）は、前のビルドの `build/epub` を消し、EPUB を書かない（[root ADR 0429](adr/0429-clear-the-target-output-before-writing.md)）。
前のビルドの EPUB が、古い対応表のまま成功した成果物として残らないためである。
本文位置は XHTML の空のページ区切り要素に解決し、ページ一覧からその ID にリンクする。
HTML とプレーンテキストにはページ一覧を出さない。

```json
{
  "sources": {"chapter.gm": "0000000000000000000000000000000000000000000000000000000000000000"},
  "pages": [
    {"page": 1, "label": "i", "file": "chapter.gm", "line": 0, "character": 0},
    {"page": 2, "label": "ii"}
  ]
}
```

上のハッシュは形式を示す仮の値であり、使うときは実際の原稿の SHA-256 に置き換える。

### 関係者と刷

`creators` は主たる著作者（著者、訳者など）を、`contributors` はそのほかの関係者（編集者、印刷所、製本所、装丁者など）を書く表の配列である（[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)）。
どちらも項目のキーは `name`（必須）、`reading`（任意）、`role`（必須）である。
この区別は、EPUB の `dc:creator` と `dc:contributor` の区別にそのまま対応する。

`role` は次の表の語で書く。
表は Golem が持つ閉じた語彙であり、MARC relator の符号は出力の形式が求める場所でだけ Golem が内部で使う。

| 語 | 奥付の項目 | MARC relator の符号 | 出力のメタデータ |
| --- | --- | --- | --- |
| `author` | 著者 | `aut` | 書く |
| `translator` | 訳者 | `trl` | 書く |
| `editor` | 編集 | `edt` | 書く |
| `illustrator` | 挿絵 | `ill` | 書く |
| `book-designer` | 装丁 | `bkd` | 書く |
| `cover-designer` | カバーのデザイン | `cov` | 書く |
| `typesetter` | 組版 | `cmt` | 書く |
| `printer` | 印刷所 | `prt` | 書かない |
| `binder` | 製本所 | `bnd` | 書かない |

発行所は `publisher` に、発行人（奥付に発行者として載せる個人）は文字列のキー `publisher-person` に書く。
`publisher` がなくても `publisher-person` だけを書ける。

`printings` は版と刷の履歴であり、項目のキーは `edition`（1 以上の整数）、`printing`（1 以上の整数）、`date`（TOML の日付）で、どれも必須とする。
最後の項目を、この出力の版と刷（現在の刷）とする。
刷の番号は飛んでもよい。
`edition`（自由な文字列）と `date` は `printings` とは独立の値であり、出力の日時は `printings` ではなく `date` から作る。

次のどれもエラーとし、位置は誤った値とする。
`role` の誤りは G03137、`printings` の順と日付の誤りは G03140、ほかは G03001 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- `role` が表の語でない。表の符号（`aut` など）を書いた場合は、語を示すメッセージにする。
- `role = "publisher"`。
- `publisher-person` が空の文字列か、改行を含む。
- `name` が空の文字列である。
- `printings` の `edition` か `printing` が 1 より小さい。
- `printings` の `edition` か `printing` が 2147483647（2 の 31 乗から 1 を引いた数）より大きい。どのターゲットでも同じ上限であり、wasm32 の `Int` に収まる範囲である（[ADR 0247](adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)）。
- `printings` の項目が、（`edition`、`printing`）の辞書式の順で狭義に増えていない。
- `printings` の `date` が、前の項目の `date` より前である。

出力のメタデータへの写し方は次のとおりである。

- **EPUB**：`creators` を `dc:creator` に、`contributors` を `dc:contributor`（`id` は `contributor1` からの連番）に書き、役割を表の符号にして `refines` の `role`（`scheme="marc:relators"`）で、読みを `file-as` で付ける。
- **PDF**：XMP を書く場合、`creators` を `dc:creator`（`rdf:Seq`）に、`contributors` を `dc:contributor`（`rdf:Bag`）に、名前だけを並べる。
- **HTML**：書かない。

役割が `printer` と `binder` の項目は、`creators` と `contributors` のどちらに書いても、EPUB と XMP に書かない。
印刷所と製本所は紙の本の製造の記録であり、電子書籍と PDF の文書の書誌ではないためである。
連番の `id` は、書く項目だけで振る。
`publisher-person` と `printings` も、出力のメタデータに書かない。

媒体ごとに異なるのは ISBN などの識別子だけであり、これはターゲットの節に書く。
紙の本と電子書籍では ISBN が別の番号になるためである。

### 日時

成果物に書き込む日時（PDF の作成日時と更新日時、XMP の日時、EPUB の更新日時など）は、すべてマニフェストの `date` から作る。
ビルドした時刻は使わない。
環境変数 `SOURCE_DATE_EPOCH` も読まない。
日時の情報源をリポジトリの中の一箇所に限ることで、同じ入力から同じバイト列を得るためである。
日時は、著者が版を改めるときに `date` を書き換えることで更新する。

### 識別子

成果物に書き込む識別子は、乱数を使わずすべて導出する。

- **文書 ID**（XMP の DocumentID と PDF のトレーラー `/ID` の第一要素）：マニフェストの `id` から名前ベースの UUID（v5）で導出する。
  文書 ID は同じ文書の版をまたいで変わらない値なので、本の識別子から作る。
- **インスタンス ID**（XMP の InstanceID と `/ID` の第二要素）：入力全体のハッシュから導出する。
  入力全体とは、全ソースファイル、マニフェスト、`style.toml`、`plugins.lock`、使ったフォントのバイト列、出力を変える CLI のオプション（`--marks` と `--profile`）、Golem のバージョンである。
  `style.toml` はマニフェストの直後に置き、ないときは空のバイト列とする。
  CLI のオプションは、ソースファイルの後に `options marks=<値> profile=<値>` の形の一つの要素として置き、既定の値も省かない（[golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md)）。
  Golem の版は `golem-` に `VERSION` の内容を続けた文字列とし、入力の末尾に加える（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)）。
  画面で読む PDF（`pdf-screen`）のインスタンス ID は、CLI のオプションの要素の直後に `target pdf-screen` の一つの要素を足した入力から作る（[root ADR 0431](adr/0431-plain-pdf-1-7-target.md)）。
  `pdf` を選ばないビルドはトンボを描かないので、`--marks` を受け付けても使わず、オプションの要素を `marks=none` とする。
  同じ本の `pdf` と `pdf-screen` は別のファイルなので、文書 ID は同じで、インスタンス ID は異なる。
- **EPUB の識別子**：電子版の ISBN があればそれを使い、なければマニフェストの `id` を使う。

PDF の Producer には Golem のバージョンを書く。
Producer は `Golem ` に `VERSION` の内容を続けた文字列（例：`Golem 0.1.0-rc1`）とし、文書情報辞書の `Producer` と XMP の `pdf:Producer` の両方に書く（[golem-pdf ADR 0005](golem-pdf/adr/0005-producer.md)）。
Git のコミットやビルドの環境は含めない。
このため Golem を更新すると出力のバイト列は変わるが、処理系も入力の一部なので決定性には反しない。

### 本文からの参照

原稿のファイル内変数は、コードブロックの外の行頭の `@set 名前 = 式` で宣言し、`[= 名前]` で参照する（[ADR 0391](adr/0391-keep-the-at-sign-on-variable-declarations.md)）。
`@` の無い行頭の `set 名前 = 式` は宣言にならず、ほかの段落の行と同じく本文として読む。
参照には `@` を付けず、`[= @名前]` は G01020 になる。

行頭の `@set 名前` に本体を付けると、段落の列か図版一つを **内容の変数** として宣言する（[root ADR 0531](adr/0531-content-variables-declared-by-set.md)）。
宣言の位置では出力に何も書かず、`@frame フレーム名 名前` の二つ目の引数で値を使う。
本体が複数の段落なら、字下げするか `:::` で囲む。
式の変数と同じく宣言の位置で評価（S0）し、名前の規則、有効範囲、取り込み、名前の重複の扱いも共通とする。
本文に `[= 名前]` で埋め込むと G02008 になる。

内容の変数の本体には、フレームの本体と同じ段落と図版の規則を当てる（「フレームを置く」の節）。
本体が無ければ G02336 になる。
段落にラベル、注の印、索引の印があれば、印ごとに G02335 を出してその印を除く。
図版と段落を混ぜるか、図版を二つ以上書いたときは、宣言から値を作らない。

`@set` の後に変数の名前が無いか、二つ以上の語を書いたとき（`@set`、`@set a b`）は、G02183 を `set` の名前の位置に出し、何も宣言しない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
名前の有無の誤りなので、プラグインの読み込みに誤りがあるときも G02282 にしない。

メタデータは、式文脈[^contexts]から読み取り専用の名前空間 `meta` で参照できる（例：`[= meta.title]`）。
奥付のように、メタデータを本文に並べるページをマニフェストと二重に書かずに済ませるためである。
メタデータはマニフェストだけで決まり評価の前に確定しているので、`meta` はファイル内評価（S0）の値であり、見出しの中でも使える。
`meta` は `doc` と同じく予約語であり、import の名前空間には使えない。

マニフェストの `[vars]` の値は、式文脈から読み取り専用の名前空間 `vars` で参照できる（例：`[= vars.product]`、`[= vars.author.short]`、[docs/adr/0185](adr/0185-project-wide-variables.md)）。
`meta` と同じく評価の前に決まるので、S0 の値であり、見出しの中でも使える。
`[vars]` がなければ、`vars` は空の名前空間である。
`[vars]` にないキーを引くと G02002 になる。
`vars` は `doc`、`meta` と同じく予約語であり、`@set` の名前にも import の名前空間にも使えない（G02023）。
`vars.` を付けずにキーを読む手段はない。
`@set product = "x"` と `[vars]` の `product = "y"` があれば、`[= product]` は `x`、`[= vars.product]` は `y` である。
`.emet` の関数は `vars` を直接読まず、引数として受け取る（`[= book.total(vars.prices)]`）。

`meta` が持つ値は次のとおりである。
マニフェストのキーの `-` は、`meta` では `_` になる。
マニフェストにない値はキーもなく、引くと G02002 になる。

- `id`、`title`、`language`、`date`（`2026-10-16` の形の文字列）と、あれば `title_reading`、`edition`、`publisher`、`publisher_person`
- `creators`：`creators` の名前の配列
- `roles.<役割>`：`creators` と `contributors` のうち役割が `<役割>` である項目の名前の配列。
  `<役割>` は役割の語の `-` を `_` にしたもの（`meta.roles.cover_designer`）である。
  `creators` を先に、それぞれマニフェストの順に並べ、印刷所と製本所も含む（[docs/adr/0033](adr/0033-colophon-contributors-and-printings.md)）
- `printing`：現在の刷の連想配列であり、`edition`、`number`、`year`、`month`、`day` を整数で、`date` を `2026-10-16` の形の文字列で持つ
- `printings`：`printings` の全項目を、`printing` と同じ形の連想配列の配列にしたもの

配列は本文に直接埋め込めないので、組み込み関数 `join(配列, 区切り)` で文字列にする（`[= join(meta.roles.editor, "、")]`）。

発行の履歴は、ブロックコマンド `@printings` で組む。
`printings` の全項目を、マニフェストの順に、一項目を一つの段落にして組み、`@style` などの属性はすべての段落に適用される。

書式を省いた段落は `2026年10月16日　初版第1刷発行` の形であり、版の番号が 1 なら「初版」、2 以上なら `第2版` のように番号を入れた形とする。
既定の書式では年、月、日と版、刷の番号を数の値として組むので、縦組みでは漢数字になる。
年は一字ずつの漢数字（`kanji-digits`、二〇二六）とし、ほかは `[numbers]` の `vertical` の既定に従う。

`style.toml` の `[printings]` に `format` を書くと、どの言語の本でも、その書式で一項目を一つの段落にして組む（[Golem ADR 0375](adr/0375-printings-format.md)）。
書式は、欄とリテラルの文字を書いた順に並べ、リテラルの空白（U+0020、U+3000、タブ）も書いたとおりに段落の文字に残す。
欄は `{year}`、`{month}`、`{day}`、`{date}`、`{edition}`、`{printing}` の六つであり、それぞれ年、月、日、`YYYY-MM-DD` の形の日付、版の番号、刷の番号になる。
欄の値は、桁をゼロで埋めない十進数字の文字として組み（4 月は `4`）、数の値にしないので、縦組みでも漢数字にならない。
`{date}` だけは、月と日を二桁にそろえる。
文字としての波括弧は `{{` と `}}` で書く。
ほかの書式と同じく `\{`、`\}`、`\\` のエスケープも書ける。
`[lists]` の `numbers` と柱の書式では `{{` と `}}` は旧記法のエラー（G03250、G03252）であるが、`[printings]` の `format` では今の書き方とする（「差し込みのある書式」の節、[ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)）。
書式を読むときの誤りは、どれも G03006 とする。
未知の欄、表記つきの欄（`{edition:kanji}` など）、空の欄 `{}`、対応しない波括弧、誤ったエスケープ、改行を含む書式がこれに当たる。

`@printings` の誤りは、原因ごとに一つのコードとし、どれもエラーである（[docs/adr/0056](adr/0056-printings-diagnostic-codes-by-cause.md)）。

- 引数を書いた場合は G02096（`@printings は引数を取りません`）とする。
- 本体を書いた場合は G02097（`@printings は本体を持てません`、位置は本体の最初のブロック）とする。
- 書式を指定しない日本語でない本（`language` の主の副タグが `ja` でない本）では G02076 とする（[ADR 0308](adr/0308-tell-a-japanese-book-by-the-primary-subtag-of-its-language.md)）。
- `printings` のない本では G02098 とする。

四つは互いに独立に判定し、当たるものをすべてこの順に出す。
どれか一つでもあれば、`@printings` は何も組まない。

## 決定性

同じ入力からバイト単位で同じ出力を得るために（「Golem が強いるワークフロー」の節）、Golem は出力を決めるものを限り、それを CI で確かめる。

### 出力を決めるもの

出力は、ファイルの入力、Golem のバージョン、出力を変える CLI のオプション（`--marks` と `--profile`）だけで決まる（[golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md)）。
CLI のオプションは呼び出しに明示されるので、同じオプションで呼べば CI と手元で同じ出力が得られる。
今後 CLI に出力を変えるオプションを加えるときは、インスタンス ID の入力に加える。

PDF、HTML、プレーンテキストに加え、EPUB もファイル全体のバイト一致を保証する（[Golem ADR 0361](adr/0361-epub-byte-determinism.md)）。
EPUB の一致の条件は、同じ Golem のバージョンと、同じ設定、原稿、素材である（[Golem ADR 0421](adr/0421-epub-determinism-per-version-and-fonts-outside-the-project.md)）。
本からの相対位置を保ってプロジェクトを別のディレクトリに移しても、素材の列挙順や組んだ時刻が変わっても、EPUB は一致する。
zip には、`mimetype`、`META-INF/container.xml`、パッケージ文書、ナビゲーション文書、`style.css`、本文の章（本の順）、素材（出力先の相対パスの順）をこの順に収め、どのエントリにも時刻 0 を書く。
`mimetype` は圧縮せず、ほかのエントリは deflate で縮むときだけ deflate で収める。
EPUB の識別子と更新日時（`dcterms:modified`）はマニフェストから作り、絶対パスや組んだ時刻は書かない。
`cabal.project.freeze` が EPUB を作る圧縮器（zip-archive、zlib、同梱の C の zlib である zlib-clib）の版を固定するので、同じバージョンの Golem の配布物は同じ圧縮器で EPUB を作る。
そのため、一致の条件はバージョンで言える。
異なるバージョンの間の一致は保証しない。
圧縮器の版を変えると、同じ入力からでも EPUB のバイト列が変わりうるので、圧縮器の版を変えるのは minor のバージョンに限る（[docs/compatibility.md](compatibility.md)）。

ロケールを出力に影響させないため（[ADR 0002](adr/0002-determinism.md)）、Golem が書くテキストは、ロケールの文字コードによらず UTF-8 である。
対象は、HTML とプレーンテキストの出力、`golem new` のひな形、`plugins.lock`、標準出力と標準エラーに書く diagnostics や説明である。

CFF の CharString の演算子 `random` の値も、出力を変えないように決める（[Golem ADR 0390](adr/0390-deterministic-and-exhaustive-cff-random.md)）。
sofel の FreeType 相当のグリフの寸法の問い合わせは、CFF の乱数のシードを 0 にして、問い合わせごとに状態を初期化する。
寸法はフォントのバイト列、可変フォントの座標、グリフ番号から決まる。 [root ADR 0581](adr/0581-use-sofel-for-shaping-and-font-processing.md)

### 固定する依存

シェイピングとフォントの処理に使う sofel、プラグインの実行に使う wasmtime、PDF の圧縮に使う zlib はバージョンを固定する。
これらのバージョンによって、グリフの配置、プラグインの処理結果、圧縮後のバイト列が変わりうるためである。
使っているバージョンは README に記載し、バージョンを上げるときは ADR を作成する。

#### wasmtime のアドバイザリの照合

固定した wasmtime の版は、`.github/workflows/advisories.yml` が毎日一回、`scripts/wasmtime-advisories.sh` で bytecodealliance/wasmtime のリポジトリのアドバイザリと照合する（[ADR 0157](adr/0157-check-wasmtime-pin-against-advisories.md)）。
パッケージ（`wasmtime`、`wasmtime-wasi`、`cranelift-codegen` など）の版は、固定した版の `licenses/wasmtime-v<バージョン>/MANIFEST.tsv` から引く。
範囲と修正版は、次のように読む。

- 範囲（`vulnerable_version_range`）は、末尾の `(excluding …)` を除く版として切り離し、残りをカンマ、`&&`、`and` で比較の項目に分け、版の順に並べてから、下限で区間を開き上限で閉じる並びとして読む。
- 上限のない区間に入ったときだけ修正版（`patched_versions`）を読み、区間の下限以上で固定した版以下の修正版が同じ系列にあるか、修正版の最大であれば、直った版として当たりにしない（[ADR 0166](adr/0166-read-wasmtime-advisory-ranges-as-written.md)）。

照合の結果は、終了コードで表す。
当たるアドバイザリがあれば終了コード 1、一覧にないパッケージ、ほかのエコシステム、読めない範囲や修正版があれば終了コード 2 で、ワークフローは失敗する。
当たったアドバイザリが Golem に届くかは判定せず、照合から外す一覧も持たない。
当たったときは、ADR を書いて wasmtime の版を上げる。

プルリクエストの CI では照合しない。
結果がコミットではなく、上流がアドバイザリを公開した時刻で変わるためである。

#### action の固定

ワークフローの action は、すべてコミットの SHA と、そのコミットを指すいちばん細かい版のタグの注釈で指定する（`actions/checkout@<40 桁の SHA> # v7.0.1` の形、[ADR 0296](adr/0296-pin-every-github-action-by-commit-sha.md)）。
このリポジトリの reusable workflow（`./.github/workflows/ci.yml`）だけは `./` で書く。
同じリポジトリの action は、パスが違っても、どのファイルでも同じ SHA と注釈で指定する。
プルリクエストの CI の `scripts-linux` ジョブは、`scripts/ci/actions-pins.sh check` でこの形を確かめ、外れた行の `ファイル:行` を出して失敗する。

`.github/workflows/advisories.yml` の `actions` ジョブは毎日一回、`verify` で注釈のタグが固定したコミットを指すことを、`latest` で固定したコミットが `v` と数字とドットだけからなる版のタグのうちいちばん大きな版のコミットであり、その `runs.using` が `node24` 以上の Node か `composite` であることを照合する。
照合が失敗したら、`scripts/ci/actions-pins.sh update` で書き換えたワークフローをプルリクエストで入れる。

#### shem の固定

テストにだけ使う道具として、見た目の回帰テストで PDF のページを画像にするラスタライザ shem（[tett23/shem](https://github.com/tett23/shem)）も版を固定する（[ADR 0093](adr/0093-fetch-shem-pinned-by-version-and-sha256.md)）。
golem の実行ファイルと配布物には含めず、テストと CI からコマンドとして呼ぶ。
`scripts/visual/fetch-shem.sh` が、shem の GitHub の release から、固定した版（v0.1.0-rc9）のアーカイブを取り、スクリプトに書いた SHA-256 と一致したときだけ `third_party/shem/` に入れる。
release の `SHA256SUMS` は読まない。

アーカイブは、macOS の aarch64 と、Linux の x86-64 と aarch64 の三つである。
`third_party/shem/VERSION` にはアーカイブの名前と SHA-256 を空白で区切って書き、スクリプトの値と一致すればネットワークに接続しない。
入れる前に `shem --version` が `shem <固定した版>` を出すことを確かめ、出なければ終了コード 1 で終わる。
`fetch-shem.sh --expected` は、期待する `VERSION` の中身を出力する。

アーカイブのない環境（x86-64 の macOS など）では、取らずに終了コード 1 で終わり、標準エラーで環境変数 `SHEM` を案内する。
`SHEM` は、固定した版のタグから自分でビルドした shem のパスである。
`SHEM` の shem も、`--version` が固定した版でなければ使わない。

shem の版上げは、見た目の回帰テストの参照を変えうる。
shem は、同じ版なら環境によらず同じ画素を出すと約束している。
同じ入力の画素を変える shem の変更はマイナーバージョンを上げるので、マイナーバージョンを上げるときは、同じ変更で見た目の回帰テストの参照を作り直す。
パッチバージョンを上げるときは、shem の画素のために変わる参照を変えない。
古い版と新しい版のどちらかが pre-release の識別子（`-rc3` など）を持つ版上げは、マイナーバージョンを上げるときと同じに扱い、参照を作り直してよい（[ADR 0100](adr/0100-raise-shem-to-v0-1-0-rc3-and-pre-release-bumps.md)）。

そのプルリクエストは、PDF を古い版と新しい版の両方で描き、ページの SHA-256 が違うページを入力ごとに説明に挙げる（なければ「なし」と書く）。
違うページがあれば、shem のリリースノートの「変更」を引き、前後の画像を見てから参照を受け入れる。
版上げが Golem の入力（固定した版の名前を書いた開発者のマニュアルの本文など）を変えたために変わるページの参照は、版上げの種類によらず直してよい。
直してよいのは、古い版と新しい版で同じ SHA-256 になるページに限る。

Golem の Writer が shem の読まない演算子やリソースを書くようになるときは、先に shem を直してリリースし、固定した版を上げる。
この順は、`scripts/visual/pdf-subset.txt` の検査で保つ（[ADR 0294](adr/0294-draw-images-and-figures-in-the-visual-regression-test.md)）。
この一覧は、見た目の回帰テストの入力の PDF が使い、固定した shem が読む種類を、一行に一つずつ書く。
種類は、ページと Form XObject の内容の演算子、ストリームのフィルタ、色の空間（`Indexed` と Separation の基の色の空間を含む）、XObject の `Subtype`、フォントの `Subtype` である。
golem-driver のテストは、`scripts/visual/build.sh --list` の入力を `build.sh` と同じように組み、PDF からこれらの種類を数える。
マニュアルは、`scripts/manual/fetch-fonts.sh` が取るフォントの代わりに、fixture の CFF の OpenType のフォントで組む。
一覧にない種類を使う入力があればテストは落ち、どの入力も使わない種類が一覧にあってもテストは落ちる。
これで、Writer が shem の読まないものを書き始めたことが、shem で描く前に golem-driver のテストで見つかる。
一覧に種類を足すのは、それを読む shem の版を固定する変更の中だけである。

### 式の評価と diagnostics

式の評価は、x86-64 と aarch64 の両方の CI でテストし、結果が一致することを確かめる。
式の言語の数は自然数、整数、有理数であり、浮動小数点数を持たず、演算はすべて正確に行う（[ADR 0101](adr/0101-rational-numbers-in-expressions.md)）。
行数、番号、桁数のように負にならない量を受け取る箇所は自然数を求め、式は評価の前に型を推論して、S0 で値の決まる負の数（G02103）と整数でない数（G02104）を評価の前に見つける。
`doc` を参照する式の値は S1 の評価で調べる（[ADR 0102](adr/0102-natural-number-type.md)、[docs/markup.md](markup.md) の「数の規則」）。

diagnostics も決定性の対象である（「設計原則」の「diagnostics の決定性」）。
同じ入力からは同じ diagnostics を得て、並びの順はコードの順、ファイルの順、位置の順に固定する（[ADR 0002](adr/0002-determinism.md)、[golem-syntax ADR 0003](golem-syntax/adr/0003-diagnostic-order.md)）。
x86-64 と aarch64 の間でも、diagnostics と終了コードが同じであることを CI の `determinism` ジョブが確かめる（[ADR 0071](adr/0071-determinism-check-compares-diagnostics.md)）。

### 実行の環境を変える検査

実行の環境を変えて出力の一致を確かめる検査 `scripts/env-determinism/check.sh` がある（[ADR 0029](adr/0029-environment-variation-determinism-test.md)）。
決まった入力を基準の環境で組み、タイムゾーン、ロケール、`SOURCE_DATE_EPOCH`、`HOME`、`XDG_*`、`PATH`、umask、プロジェクトの置き場所、ファイルの時刻、どこからも参照しないファイル、capability の数（`GHCRTS=-N1` と `-N2`、[docs/adr/0050](adr/0050-run-golem-on-every-processor.md)）を一つずつ変えて組み直し、`build/` の下のファイル、終了コード、標準出力、標準エラー出力（`--format json` の diagnostics）が一致することを確かめる。

小さな入力は、`scripts/determinism` の式、`sample`（HTML、EPUB、テキストと、B6 の縦組みの PDF）、diagnostics を出す入力と、機能を組み合わせた二冊（`complex-vertical` と `complex-horizontal`、四つのターゲット、[ADR 0175](adr/0175-complex-typesetting-fixture.md)）であり、プルリクエストの `--quick` でも検査する。
すべての変化を同時に当てる `combined` は、『テンペスト』、『蟹工船』、十冊のパブリックドメインの本、二つのマニュアルにも当てる。
`combined` は capability を二つにして組む。
EPUB は zip のファイル全体のバイト列を比べる（[Golem ADR 0361](adr/0361-epub-byte-determinism.md)）。

### コミットをまたいだ出力の変化

決定性の検査は、コミットをまたいだ出力の変化も見る（[ADR 0173](adr/0173-rc4-refactoring.md)）。
`scripts/determinism.sh --no-manuals` の一覧を `scripts/determinism/hashes.txt` としてコミットし、CI の `determinism` ジョブが、x86-64 の一覧からマニュアルの行を除いたものをこれと比べる（`scripts/ci/determinism-hashes.sh`）。
違えば、違う行を書いて失敗する。
マニュアルを除くのは、奥付に組んだコミットのハッシュが入り、一覧がコミットごとに変わるからである。

意図して出力を変えるプルリクエストは、同じプルリクエストで `hashes.txt` を書き直す。
`VERSION` を上げると PDF の Producer とインスタンス ID が変わるので、リリースのプルリクエストも書き直す。

### 組版の見本

golem-driver のテストに使う Golem プロジェクトは、`examples/driver/` に置く。
各ディレクトリを `manifest.toml` から開くための準備は、[見本の案内](../examples/driver/README.md) に書く。
単体の図版やフォントなど、プロジェクトを構成しない資材は、`modules/golem-driver/test/fixtures/` に置く（[root ADR 0578](adr/0578-publish-driver-workspaces-under-examples.md)）。

組版の結果を人が見るためのプロジェクトは、`samples/` に置く。
`samples/` の下で `manifest.toml` を持つディレクトリを、一つの**見本の本**とする（[root ADR 0716](adr/0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md)）。
見本の本の中に、別の見本の本があってもよい（`samples/monet-catalog/binding-examples/unbound/` など）。
見本の本を組むのに要るファイルのうち、コミットしていないフォント、図版、ICC プロファイルの写しは、`samples/` の直下のディレクトリにある準備のスクリプト（`prepare.sh` と `prepare-fonts.sh`）が用意する。

『蟹工船』（`samples/kanikosen/`）と『テンペスト』（`samples/tempest/`）は、パブリックドメインの作品を一冊まるごと組んだ見本の本であり、golem-driver などのテストの入力も兼ねる。
テストは、プロジェクトの名前で引く本のうち、この二冊だけを `samples/` から、ほかの本を `examples/driver/` から読む。
二冊の原稿は、`scripts/fixtures/fetch-public-domain.sh` が Project Gutenberg と青空文庫の原文から作る（[root ADR 0023](adr/0023-fixture-converters-without-python.md)）。
`examples/driver/` の本と `pd/` の十冊は、二冊の `fonts/` からフォントを写して組む（`examples/prepare.sh`、`scripts/fixtures/copy-fonts.sh`）。

見本の本の一覧は、二つある（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。
`samples/books.tsv` は、リリースの zip に PDF を入れる本の一覧である。
`samples/books-excluded.tsv` は、zip に入れないディレクトリの一覧である（以下、**除く一覧**）。

`books.tsv` はタブで区切った表で、一行目は列の名前の行 `path`、`title`、`contents`、`checks` であり、二行目からは見本の本ごとに一行を持つ。
`path` は `samples/` からの見本の本のディレクトリのパス、`title` は本の題、`contents` はどんな内容の本かを書いた一文、`checks` はその PDF で何を確かめられるかを書いた一文である。
`books.tsv` は、リリースに添える見本の本の zip の README の元になる（「[見本の本の zip](#見本の本の-zip)」の節）。

除く一覧もタブで区切った表で、一行目は列の名前の行 `path` と `reason` であり、二行目からは除くディレクトリごとに一行を持つ。
`path` は `samples/` からのディレクトリのパス、`reason` は zip に入れない理由を書いた一文である。
行のパスにある見本の本と、その下にある見本の本は、`books.tsv` に行がなくてよい。
除く一覧の行の下にあっても、`books.tsv` に行のある本は zip に入れる（`monet-catalog/binding-examples/` の二冊など）。
除くのは、『Emet プログラミング入門』の表紙とカバー（`emet-book/cover`）、同じ本の本文が引く例（`emet-book/examples`）、再配布できない ICC プロファイルが要る『水面の庭』（`monet-catalog`）である。

見本の本を足したり消したりするときは、同じ変更で、二つの一覧のどちらかも直す。
二つの一覧とディレクトリの食い違いは、`sample-books.sh --check` が見つける（「[見本の本の zip](#見本の本の-zip)」の節）。

### 見た目の回帰テスト

一覧はハッシュなので、出力が変わったことは分かるが、どう変わったかは分からない。
コミットをまたいで PDF の見た目が変わったことは、見た目の回帰テストが見つける（[ADR 0094](adr/0094-visual-regression-page-hashes-at-72-dpi.md)）。
このテストは Golem 自身の開発のためのもので、利用者のためのページ画像の差分（「Golem が強いるワークフロー」の節）とは別である。

入力は 28 の PDF であり、次のものからなる。

- `sample`（`scripts/determinism.sh` と同じ B6 の縦組み）
- `figures`
- 機能を組み合わせた二冊の `complex-vertical` と `complex-horizontal`（[ADR 0175](adr/0175-complex-typesetting-fixture.md)）
- v1.0.0 向けの複雑な組版 fixture の二冊 `complex-vertical-multicol` と `complex-mixed-direction`（[root ADR 0747](adr/0747-complex-typesetting-fixtures-for-v1.md)）
- 塗り足しを省いた見た目の回帰テスト用の『蟹工船』と『テンペスト』
- 原稿に設定した 3mm の塗り足しを使い、`--marks japanese` で組んだ『蟹工船』（[root ADR 0826](adr/0826-add-bleed-for-japanese-marks-in-sample-books.md)）
- 和文と欧文の両方で使う引用符やダッシュを言語を切り替える範囲の内と外に置いた `languages`（[ADR 0187](adr/0187-inline-language-switch.md)）
- 目で見て確かめる見た目の見本の二冊 `specimens-horizontal` と `specimens-vertical`
- `specimens-vertical` の `[page]` に `bleed = "3mm"` を足して `--marks japanese` で組み、すべてのページに隠しノンブルを入れたもの（[ADR 0233](adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)）
- テキストフレームの見本 `specimens-frames`（マスターページが置く飾りの文と回り込むフレーム、`@frame` の引用、円と星形の閉じたパスのフレーム。[root ADR 0437](adr/0437-paths-and-the-box-model.md) の A1 と [root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md) の A1）
- ノンブルと柱を一つのフレームに並べる見本の二冊 `specimens-frame-markup-horizontal` と `specimens-frame-markup-vertical`（左綴じの横組みと、横組みのフレームを置く右綴じの縦組み。[root ADR 0809](adr/0809-place-folios-and-running-heads-in-master-frames.md) の A1 から A3）
- パブリックドメインの十冊
- 二つのマニュアル

見本の二冊は、ADR ごとに見出しを立て、見出しの下にその ADR の番号を書く。
見本の見た目のうち、人の判断を要るもの（二倍ダッシュが一本の線に見えるか、点の丸さ、波線のつながりなど）は、参照を受け入れるときに一度だけ人が見て、その後はこのテストが変わらないことを守る。
罫が字面に接しないこと、表の前後の空き、段落の罫線の位置、段組みの脚注の位置、縮めた図版と回した図版、番号付きリストの本文の行頭のような幾何の性質は、golem-driver のテストが組んだ結果の矩形で確かめる。

マニュアルは、奥付がコミットごとに変わらないように、`GOLEM_MANUAL_COMMIT` を 0 が 40 個の文字列に、`GOLEM_MANUAL_TAG` を `v0.0.0-visual` にして組む。
`scripts/visual/build.sh` が、各プロジェクトを一時的なディレクトリに写して組み、リポジトリの `build/` には書かない。
入力の一覧は `build.sh --list` が出す。

`scripts/visual/check.sh` が、各 PDF を shem で 72 dpi の PPM に描き、ページごとの SHA-256 を `scripts/visual/pages/<入力>.txt` の参照と比べる。
PDF は、プロセッサの数（`getconf _NPROCESSORS_ONLN`、取れなければ 1）を上限に同時に、大きい（バイト数の多い）ものから、同じ大きさなら入力の名前の順に描き始め、各 shem には `--jobs 1` を渡す（[ADR 0168](adr/0168-render-visual-pdfs-side-by-side-with-shem-jobs-1.md)）。
違いの行は、描き終えた順によらず、入力の一覧の順に書く。
参照の一行は `<SHA-256>  page-<番号>` で、行はページの順（`LC_ALL=C`）に並べる。
比べるのはバイト列の完全な一致で、閾値はない。
Golem と shem の出力はどちらも決定的なので、同じ PDF からは同じ一覧ができる。

違いは `changed`、`added`、`removed`（ページ）、`unlisted`、`stale`（参照のファイル）、`unreadable`（shem が読めなかった PDF。shem の標準エラーの一行を続ける）、`missing`（PDF がない）の行で標準出力に書き、終了コード 1 で終わる。
`unreadable` は、Golem の Writer が shem の読む部分集合の外を書いたことを意味するので、参照を書き直しても通らない。

意図して見た目を変えたときは、`scripts/visual/run.sh --accept`（`build.sh`、`fetch-shem.sh`、`check.sh --accept` を続けて行う）で参照を書き直し、同じ変更に入れる。
`--accept` は、PDF がない入力、ページが一つもない入力、`unreadable` の入力があれば、どの参照も書かずに失敗する。

画像と図版は、shem が中身を描く（画像の XObject の標本と、SVG と PDF の図版の Form の内容。shem v0.1.0-rc9 から）。
shem は ICC のプロファイルを使わず、拡大した小さい画像を双一次で補間するので、描いた色と見え方はビューアのものと同じとは限らない。

このテストが見つけない変化もある。
PDF の Producer とインスタンス ID は画像に現れないので、`VERSION` だけを変えても参照は変わらない。

CI では、`build-outputs` の x86-64 の `outputs` のランナーが PDF を組んで成果物 `visual-pdfs` として上げ、`visual` ジョブが x86-64 で描いて比べる（[ADR 0095](adr/0095-visual-job-in-ci.md)、[ADR 0140](adr/0140-ci-split-test-runners-and-visual-pdfs-first.md)）。
`build-outputs` が失敗すると、`visual` は省かれ、`ci` は失敗する（[root ADR 0814](adr/0814-run-the-jobs-that-make-outputs-apart-from-the-tests.md)）。
集約ジョブの警告検査は、ジョブ一覧の取得が利用上限に達したら最大 60 分待つ（[Golem ADR 0349](adr/0349-retry-ci-job-list-on-rate-limit.md)）。
全ページを取得してから各ジョブのログを検査する。
比べる手順の実時間の上限は 600 秒で、shem が止まらなくなったことだけを見つけるためのものである。

比べる手順が失敗したときだけ、`scripts/visual/report.sh` が、変わったページの前と後の画像（150 dpi の PNG、最初の 100 ページ）と `shem diff` の差分の画像、`check.sh --accept` が書くはずの参照の一覧を成果物 `visual-diff` として上げ、変わったページの表（違う画素の数と矩形は 72 dpi で数える）をジョブの要約に書く（[ADR 0096](adr/0096-before-and-after-images-of-changed-pages.md)）。
前の画像は、ベースのコミットから first-parent の祖先を 20 個までたどって最初に見つかった成果物 `visual-pdfs` から描き、ページの SHA-256 がベースのコミットの参照と一致するときだけ使う。
違う画素の数は合否に使わない。

### マニュアルと fixture の出力の検査

CI は、見た目の回帰テストのほかに、組んだ出力の中身を道具で確かめる。
CI の `build-outputs` の x86-64 の `outputs-checks` のランナーは、二冊のマニュアルを組んだ後、それぞれのプロジェクトで `golem preflight --rules ../scripts/ci/manual-preflight.toml` を走らせ、終了コードが 0 であることを確かめる（[ADR 0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
この設定は `based-on = "none"` で、フォントの埋め込み（`font-embedding`、G09019）、特色の色空間（`spot-colors`、G09020）、透明（`transparency`、G09109、[golem-pdf ADR 0025](golem-pdf/adr/0025-omit-the-soft-mask-of-opaque-images.md)）だけをエラーにする。

同じランナーは、`scripts/ci/new-print-project.sh` で、`golem new` の印刷用の雛形が編集なしで組めることを確かめる（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）。
日本語と英語の雛形を `--no-fonts` で作り、マニュアルのために取得したフォントを写す。
`--marks` の三つの値ごとに、`golem build --profile prod` と `golem preflight` の終了コードが 0 で、診断が一つもないことを求める。

同じランナーは、`scripts/ci/pdf-fonts.sh` で二冊の PDF の書体を確かめる。
`pdf-fonts.sh` は、PDF のフォントの辞書の `BaseFont` を `qpdf --json` で読み、サブセットの印（六つの大文字と `+`）を除いた名前を、並べ替えて一度ずつ書く。
書体の名前を引数に与えると、それ以外の書体があれば失敗する。
CI は、そのマニュアルの `fonts/` の OpenType のファイルの名前（`.otf` を除いたもの）を与える。

同じランナーは、`scripts/ci/pdf-text.sh` で、開発者のマニュアルの PDF の文字列を Poppler の `pdftotext` で取り出し、原稿のコードに `\|` と書いた箇所が `|` と表示されることを確かめる（[ADR 0233](adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)）。
`pdf-text.sh` は、`--has` に与えた文字列を含む行がないときと、`--lacks` に与えた文字列を含む行があるときに失敗する。
CI は、`\|` と書いた四つの箇所の前後の文字列を `--has` に、`\|` を `--lacks` に与える。

テストのランナーは qpdf と Ubuntu の `poppler-utils` を一緒に入れ、golem-driver のテストが Poppler で Golem の PDF を読む（[ADR 0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
`apt-get update` と `apt-get install` の組には `timeout -k 5 80` をかけ、失敗すれば二回目と三回目の前に `sudo dpkg --configure -a` を走らせて再試行する。
全体の上限は 300 秒で、二回目か三回目で成功すると何回目かを標準エラーに一行書く。 [root ADR 0522](adr/0522-retry-the-apt-install-of-qpdf-in-ci.md)
`pdftoppm` で figures の fixture を 72 dpi の画像にし、tRNS を持つ PNG の透明の画素が白になり、半透明の画素が色と白をアルファで混ぜた値から 2 以内になることを確かめる。
`pdfinfo -url` で、横組みと縦組みの PDF のリンクの注釈の URL とページが原稿のとおりであることを確かめる。
Poppler は CI で走らせるだけで、Golem にはリンクせず、`golem` から呼ばない。

golem-driver のテストは、ほかのツールが書き出した図版の fixture（`modules/golem-driver/test/fixtures/figures-external/`）も置いて組む（[ADR 0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
fixture は、六つのツール（Inkscape、LibreOffice Draw、Chromium の印刷、matplotlib、pdfTeX、LuaTeX）の PDF と、Inkscape と draw.io の SVG である。
fixture ごとに、置けるか、[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md) の表のどの理由で拒むか、G08011 になるかを期待として持つ。
置いた PDF は `qpdf --check` を通り、置ける PDF の fixture は、元のページと、それを等倍で置いた図の範囲を同じ画素の数で `pdftoppm` にかけ、色のチャンネルの差の平均が 5 以下であることを確かめる。
閾値は、fixture で測った最大の 2.56 の二倍ほどである。
Illustrator の fixture は今はなく、ファイルがなければテストはその行を飛ばす（fixture を加える予定は [docs/roadmap.md](roadmap.md) の「Adobe の製品で確かめる見た目」）。

x86-64 の `outputs-checks` のランナーは、`sample`、`bibliographies`、`languages` に加えて `epub-forms` の EPUB を epubcheck にかける。
`epub-forms` は、引用と `@bibliography` を別のファイルに置き、`@toc depth=1` で階層 3 までの見出しを持ち、見本のプラグイン `glossary` のチャネルを使う。
プラグインは `extensions/glossary.wasm` を `plugins.lock` の SHA-256 の名前でキャッシュに置いて読み、URL からは取得しない。

### ブラウザーでの HTML の検査

HTML は、夜ごとの `.github/workflows/browser.yml` が、版と SHA-256 で固定した Chrome for Testing の `chrome-headless-shell`（`scripts/browser/fetch-chromium.sh`）と、macOS のランナーの Safari で開いて確かめる（[ADR 0234](adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)）。
Chromium は Chrome DevTools Protocol で、Safari は `safaridriver` の W3C WebDriver で操り、どちらのクライアントも Node の組み込みだけで書く（`scripts/browser/cdp.mjs`、`scripts/browser/webdriver.mjs`）。
ブラウザーは、検査のページを `127.0.0.1` のサーバー（`scripts/browser/serve.mjs`）から開く。
サーバーは、URL のパスが root を出るファイルも、実のパス（シンボリックリンクをたどった先）が root の実のパスの下にないファイルも返さず、404 を返す（[ADR 0288](adr/0288-serve-no-file-whose-real-path-leaves-the-root-of-the-browser-checks.md)）。
root の下を指すリンクは返し、実のパスを求められないリンク（先のないもの、権限のないもの）は 404 とする。
検査は二つのブラウザで同じ関数で走り、同じ基準を当てる（例外は、下の Chromium の起動の引数と Safari の縦書きである）。

確かめるのは、技術書のコードブロックの選択とコピーに行番号と差分の印が入らないこと、`pre` の `white-space` とコードの書体、縦組みのダッシュの墨が縦に長いこと、圏点の十の形の `text-emphasis-style`、段落の罫線が段落の前後にあること、tRNS の透明の画素でページの背景が見えること、二冊のマニュアルのすべてのページで画像とスタイルシートと書体が読み込まれ、`#` のリンクの先があることである（`scripts/browser/html-checks.mjs`）。
行の中の TikZ の図については、横組みと縦組みの本で、図の墨の下端の位置を直前の字の墨から測り、図の原稿から決まる位置との差が字の大きさの 5% 以下であることも確かめる（[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。
縦組みの位置は、全角の字の中央から字の大きさの 0.3 倍だけ左を図のベースラインとして測る。
Chromium では、加えてコンソールの誤りと読み込みの失敗がないことを確かめる。
WebDriver にはそれを受け取る命令がないので、Safari では確かめない。

開発者のマニュアルの輪郭の SVG の文字は、原稿の SVG を同じブラウザで描いた文字と比べ、墨の外接矩形の中心の差が CSS の 1 画素以下、大きさの差が CSS の 2 画素以下であることを確かめる（`scripts/browser/svg-text.mjs`、[ADR 0239](adr/0239-decide-the-conditions-of-the-outlined-figure-check-and-the-punctuation-of-figure-sources.md)）。
この検査の Chromium だけは、`--font-render-hinting=none` で起動する（`scripts/browser/browsers.mjs` の `chromiumArgs`）。
輪郭のパスはヒンティングを受けないためである。
`chromium` のジョブは、この起動の引数を版の表に書く。

Safari では、縦書きの文字列を測るが判定には含めず、その数と差の最大をジョブの要約に書く。
Safari は、SVG の縦書きの正立の字を Chromium と Inkscape と違う量で送るためである。

Safari の横書きの文字列は、中心と大きさの差の上限を CSS の 8 画素として判定する（`scripts/browser/svg-text.mjs` の `SAFARI`）。
Safari は、Chromium に合わせた輪郭から、横書きの文字列を最大で 5.5 画素離して描く。
8 画素の上限は、`halt` が当たらずに約物が全角のまま残る誤り（20px の字で 20 画素）や、別のフォントで描かれた図を見つけるためのものである。

Safari の版は固定せず、ランナーの像に従う。
`safari` のジョブは、macOS の版、像の版、Safari の版、WebDriver の `browserVersion` の表をジョブの要約に書き、検査が失敗しても表を残す（`scripts/browser/safari-versions.sh`）。

## 目次と文書構造の参照

目次には二つの側面がある。
一つは出力される目次であり、媒体ごとに形が変わる。
PDF では章題とページ番号の一覧、EPUB では必須のナビゲーション文書とリンク、HTML ではリンクの一覧、プレーンテキストでは章題の一覧になる。
もう一つはデータとしての目次であり、本文中で別の章の題や番号を参照したり、柱に章題を出したりするのに使う。

### 評価の階層

データとしての目次は全章の見出しを集めないと決まらないが、見出し自体も式を含みうる。
見出しが目次の値（章の数など）を参照すると、見出しを集めた結果に見出しが依存する循環が生じる。
これを防ぐため、評価を三つの階層に分け、各階層の値は下の階層の値にだけ依存できるとする。
S0 と S1 のあいだには、階層ではない本のフィルタの段がある。

- **S0 ファイル内評価**：変数、import した定義、見出しの文字列。そのファイルと import 先だけで決まる。
- （段）**本のフィルタ**：S0 の結果のすべての章を受け取り、書き換える Emet の関数（`pub book`）。S0 の値だけから決まり、S1 と S2 の値を読まない（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。
- **S1 文書構造**：目次、章番号、ラベルから引く章題と番号。全ファイルの S0 の結果（本のフィルタがあれば、その出力）から決まる。
- **S2 レイアウト後**：ページ番号（DeferredRef）。レイアウトの結果から決まる。

見出しは S1 の入力なので、S0 だけで評価できなければならない。
見出しの中で S1 または S2 の値を参照した場合はコンパイルエラーとする。
S0 はソースファイルごとに独立して評価し、S1 は各ファイルが出す見出しの索引を集めて決める。
このためソースファイルの独立性は保たれ、見出しの索引が変わったときだけ、その値を参照するファイルを評価し直せばよい。

### ラベルと相互参照

見出しなどのブロックには、直前の行のブロックコマンド[^block-command]でラベルを付ける。

```
@label intro
# はじめに

詳しくは第[ref-number intro]章「[ref-title intro]」を参照。
```

`@label` は直後のブロックに付き、直後にブロックがない場合はコンパイルエラーとする。
ラベルや見出しの属性を指定するブロックコマンドが連続した場合は、それらがまとめて次のブロックに付く。
章を参照するときは、題名ではなくラベルで指す。

番号を持つのは `@nonumber` のない見出し、`@nonumber` のない図版、`@nonumber` のない、キャプションのあるコードブロックであり（[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)）、題を持つのは見出し、図版（代替テキスト）、キャプションのあるコードブロック（キャプション）である。
番号を持たない要素を `[ref-number ...]` で参照した場合と、題を持たない要素を `[ref-title ...]` で参照した場合は、コンパイルエラーとする（[golem-doc ADR 0003](golem-doc/adr/0003-document-diagnostic-codes.md)）。
題名を識別子にすると、題を直すたびに参照が壊れるためである。

注には、`@label` ではなく、注のコマンドの名前付き引数 `label` でラベルを付ける（[root ADR 0422](adr/0422-references-to-notes.md)）。
注のラベルは、ブロックのラベルと同じ名前の集まりに入る。
注は番号を持ち、題を持たない。
規則は「脚注」の節の「注のラベルと参照」に書く。

ルビの親文字の中の `[ref-number]` と `[ref-title]` も、ほかの場所と同じく番号と題に置き換える（[ADR 0360](adr/0360-ruby-base-references.md)）。
親文字の中にはルビを置けないので、ルビのある題を親文字の中に写すときは、そのルビの親文字だけを写す。

ページ番号への参照は、テキストではなく表記の決まっていない数（Number）に解決する。
ページ番号も数なので、縦書きと横書きでの表記の使い分けをほかの数と同じ経路で行う。
このとき、ページ番号の表記の幅が行の幅を変え、それが改ページを変え、改ページがページ番号を変えるという循環が生じうる。
そこでレイアウトを、ページ番号が変わらなくなるまで繰り返す。
上限の回数までに収束しなければコンパイルエラーとする。
繰り返しの過程は入力だけで決まるので、決定性は保たれる。

日常的な参照は `[ref-number ...]`、`[ref-title ...]` のようなコマンドで書く。
計算に使う場合は、予約された読み取り専用の名前空間 `doc` を式文脈から参照する（例：`[= doc.chapters.count]`）。
`doc` は予約語であり、import の名前空間には使えない。
式の評価の前の解析は、`doc` の名前の型を次の表で決める（[ADR 0102](adr/0102-natural-number-type.md)、[docs/markup.md](markup.md) の「評価の前の解析」）。

| 名前 | 型 |
| --- | --- |
| `doc.chapters.count` | 自然数 |

### 見出しの属性と番号

見出しには次の属性を付けられる。
属性もラベルと同じく、見出しの直前の行のブロックコマンドで指定する。

- **短い題**：目次と柱には、本文の見出しより短い題を使えるようにする。
  指定がない場合は見出しの題を使う。
  柱には、マスターページの柱の内容が `heading.<階層>.short` か `heading.<階層>.numbered`（書式では `{heading.<階層>.short}` などの差し込み）のときに短い題が出る（[golem-driver ADR 0014](golem-driver/adr/0014-running-heads.md)、[golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)）。
- **番号の指定**：その見出しの番号を明示する。
- **番号からの除外**：序文やあとがきのように、章番号を振らない見出しを指定する。
- **目次からの除外**：目次に載せない見出しを指定する。

見出しの階層は 1 から 6 である（[ADR 0188](adr/0188-headings-beyond-level-3.md)）。
原稿では行頭の `#` から `######` で書き、`#######` 以上で始まる行は G01012 とする。
意味論 IR の見出しの階層も 1 から 6 であり、プラグインが 0 か 7 以上の階層の見出しを返せば、不変条件の違反とする。
HTML と EPUB の本文は、階層 l の見出しを `<h{l}>` で書く。

見出しの番号は階層ごとに数える。
番号は 1 から始まり、番号を指定しない見出しは、同じ階層の直前の番号に 1 を加えた番号になる。
階層 l の見出しは、l より深い階層の数を 0 に戻す。
階層 2 の見出しの後に階層 4 の見出しを置けば、階層 3 の数は 0 のままである。
番号を指定した見出しのあとは、その番号から数え続ける。
番号からの除外を指定した見出しは、番号を消費しない。
番号からの除外を指定した階層 l の見出しの後、階層の数が l 以下の次の見出しの前までにある、階層 l より深い見出しは、番号の指定がなければ番号を持たず、番号を消費しない（[root ADR 0648](adr/0648-leave-headings-under-unnumbered-chapters-unnumbered.md)）。
そうした見出しに番号を指定したときは、その番号を持ち、上の階層の数は番号からの除外を指定した見出しの前の数のままとする。

番号の表記（「第 1 章」か「1.」か）はスタイルで決める。
見出しの文字列は自由に付けてよく、処理系は文字列の中身を検査しない。

番号と題のあいだの区切りは、スタイルの `number-title-separator` に文字列で書く（[Golem ADR 0372](adr/0372-number-title-separator.md)）。
見出しの区切りは、その階層の `[headings.<階層>]` に書く。
図版、コードブロック、表のキャプションの区切りは、段落スタイル `caption` に書く。
`caption` のキーは `based-on` をたどって決まるので、`[paragraph-styles.body]` に書いた区切りはキャプションに届くが、見出しには届かない。
原稿の `@style-def paragraph caption` に書いた区切りは、そのファイルのキャプションに当たる。
区切りは、番号と題の両方が空でないときに、そのあいだに一度だけ置く。
番号か題の少なくとも一方が空なら、区切りを置かない。
空文字列を書けば、番号のすぐ後に題が続く。
書いた区切りは、番号の文字列が空白で終わるときにも置く。
値が文字列でなければ、`[headings.<階層>]` でも段落スタイルでも `@style-def` でも G03142 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

`number-title-separator` を書かない見出しとキャプションの区切りは、本の言語で決まる（[golem-html ADR 0002](golem-html/adr/0002-heading-number-spacing.md)）。
`manifest.toml` の `[metadata] language` の主の副タグ（最初の `-` の前を英小文字にしたもの）が `ja` なら全角の空白（U+3000）、それ以外の言語なら半角の空白（U+0020）である。
この既定の区切りは、番号の文字列が空白（U+0020、U+3000、タブ）で終わるときには足さない。
`number = "Chapter {n}: "` のように書式の末尾に区切りを書けば、その区切りがそのまま使われる。

この規則は、見出し、図版のキャプション、コードブロックのキャプション（[golem-driver ADR 0042](golem-driver/adr/0042-listing-caption-number-separator.md)）、表のキャプション（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）、目次の項目（PDF の目次、本文の `@toc`、HTML の目次のページ、EPUB のナビゲーション文書、PDF のしおり）、柱の `heading.<l>.numbered` の、すべての出力に適用される。
目次の項目と柱は、元の見出しの階層の区切りを使う。
HTML の見出しとキャプションでは、区切りを `<span class="number">` の外に、題の前のテキストとして書く。
番号を持たない見出しと、番号のないキャプションには区切りを置かない。
傍注の番号とリストの印の後の空きは、この規則によらない。

番号と題の並べ方は、スタイルの `title-format` に、差し込みのある書式として書ける（[root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)）。
キーを書く場所と、キーの決まり方は `number-title-separator` と同じである。
見出しの書式はその階層の `[headings.<階層>]` に、キャプションの書式は段落スタイル `caption` に書き、`caption` の書式は `based-on` をたどって決まる。
原稿の `@style-def paragraph caption` に書いた書式は、そのファイルのキャプションに当たる。
`title-format` を書いた見出しとキャプションは、番号を持つとき、上の番号と区切りと題の代わりに書式を組む。
番号を持たない見出しとキャプションは、書式を書いても題だけを組み、`title-format` を書かなければ上の規則のとおりに組む。

書式は、文字、エスケープ（`\{`、`\}`、`\\`）、差し込みからなり、差し込みは次のとおりである。

| 差し込み | 値 |
| --- | --- |
| `{number}` | 番号の表記（`number` の書式で組んだもの） |
| `{title}` | 題。見出しとキャプションでは原稿の題で、ルビなどのインラインを保つ。目次の項目、PDF のしおり、柱では短い題 |
| `{separator}` | `number-title-separator` の値。書いていなければ、本の言語で決まる既定の区切り |
| `{meta.<キー>}` | `manifest.toml` の `[metadata]` の値。キーは柱の書式と同じ `title`、`title_reading`、`edition`、`publisher`、`date`、`language`、`id` である |
| `{set.<名前>}`、`{set.<名前空間>.<名前>}` | 見出しかキャプションのあるファイルが公開する変数か、そのファイルが取り込んだ変数。決まりは柱の書式と同じ |
| `{vars.<名前>}` | `manifest.toml` の `[vars]` の変数 |

`{separator}` は、番号の文字列が空白で終わるときにも、書いた位置にそのまま置く。
書式を書いたときは、題が空でも、番号が空白で終わっても、区切りを省く上の規則を当てない。
書式が `{number}` と `{title}` を含むかは検査しない。
`title-format` は、柱の書式の旧記法の `{{` と `}}` を受け付けない。
書式として読めない値は G03296 とする。
文字列でない値は G03142 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
差し込みの名前の末尾の `?` は、値が無いときに空の文字列にする。
`?` の無い差し込みに値が無ければ、diagnostic を出し、その差し込みを空の文字列として組む。
柱と違って、題の行を描かないことはしない。

`{meta.*}`、`{vars.*}`、`{set.*}` は、評価（S0）の後に、ファイルと階層ごとに値の文字の片で置き換える。
置き換えた書式は、`{number}`、`{title}`、`{separator}` と文字の片の並びであり、書式として読み直さないので、変数の値が波括弧を含んでも差し込みにならない。
`?` の無い `{vars.<名前>}` の名前が `[vars]` に無ければ G03297 とする。
`{vars.<名前>}` の値が文字列でも数でもなければ G03298 とする。
`?` の無い `{meta.<キー>}` のキーが `[metadata]` に無ければ G03299 とする。
G03297 から G03299 は、`style.toml` と `@style-def` を読んだところで、書いた値の差し込みごとに出す。
`?` の無い `{set.*}` の変数が、見出しかキャプションのファイルに無ければ G02283 とする。
`{set.*}` の値が文字列でも数でもなければ G02284 とする。
G02283 と G02284 は、S0 の評価の後に、どのターゲットのビルドと `golem check` でも検査し、書式を組む見出しとキャプションの一つごと、名前ごとに一つ出す。
目次や柱が同じ見出しを組み直しても、同じ見出しについて重ねて出さない。

書式は、見出し、図版のキャプション、コードブロックのキャプション、表のキャプション、目次の項目（PDF の目次、本文の `@toc`、HTML の目次のページ、EPUB のナビゲーション文書、PDF のしおり）、柱の `heading.<l>.numbered` に当て、プレーンテキストの出力にも当てる。
目次の項目と柱は、元の見出しの階層の書式と、元の見出しのファイルの変数を使う。
HTML では、書式を当てたどの箇所（見出し、三つのキャプション、本文の `@toc`、目次のページ）でも、`{number}` の出るたびに番号を `<span class="number">` に入れる。
`{title}` の位置には題のインラインを書き、書式のほかの部分はテキストとして書く。
EPUB のナビゲーション文書では、番号をテキストとして書く。

### 目次の出力

目次は見出しが自動で送られるチャネルであり（「チャネル」の節を参照）、出力する位置はブロックコマンド `@toc` で指定し、載せる見出しの深さは引数で指定する（例：`@toc depth=2`）。
`depth` は 1 から 6 の整数で、既定は 2 であり、ほかの値は G02025 とする（[ADR 0188](adr/0188-headings-beyond-level-3.md)）。
HTML の本文の `@toc` とナビゲーション文書は項目を階層で入れ子にし、HTML の本文の `@toc` は項目に `toc-<階層>` の class を付ける。
目次ページは、マニフェストに並べた前付けのファイルに書く。
`@toc` は文書に一つだけ置け、章ごとの小目次は扱わない（小目次の予定は [docs/roadmap.md](roadmap.md) の「目次の拡張」）。

EPUB のナビゲーション文書と HTML の目次のページ（`index.html`）は、`@toc` があればその `depth` 以下の階層の見出しだけを載せ、なければ `@notoc` のない見出しをすべて載せる（[golem-epub ADR 0002](golem-epub/adr/0002-nav-and-toc-depth.md)）。
載せる見出しが一つもなければ、ナビゲーション文書にはナビゲーション文書そのものへのリンクを一つ置き、目次のページは空の一覧になる。

HTML、EPUB、プレーンテキストの目次は、ページを持たないので、リンクの一覧と題の一覧のままである。

#### 目次の項目の組み方

PDF の目次は、章題とページ番号の一覧である（[golem-driver ADR 0009](golem-driver/adr/0009-pdf-toc-page-numbers.md)）。
項目は、番号、区切り（上に述べた番号と題のあいだの区切り）、短い題であり、階層 l の項目を段落スタイル `toc-<l>` の段落として組む（[ADR 0264](adr/0264-paragraph-styles-for-toc-entries.md)）。

`toc-<l>` は組み込みの段落スタイルで、`body` を親にし、`size = "1zw"`、`indent = "<l − 1>zw"`、`first-line-indent = "0zw"`、`end-indent = "0zw"` を持つ。
組み込みの定義のままでは、項目を本文の役割と版面の文字の大きさ fs で組み、階層 l の項目のすべての行を (l − 1) 字下げする。
利用者は、ほかの組み込みのスタイルと同じく、同じ名前の表か、`@toc` を書いたファイルの `@style-def` で上書きする。
書体と大きさは `font` と `size`、字下げは `indent`、`first-line-indent`、`end-indent`、項目の前後とあいだの空きは `space-before`、`space-after`、`space-between`、罫線は `rule-before` と `rule-after` で決め、本文の段落と同じ意味を持つ。
リーダーの字は、項目の段落スタイルの見た目で組む。

ページ番号は、ページラベルを書いた inline を組み込みの文字スタイル `toc-page-number`（キーなし）で包み、項目の段落スタイルの見た目の上に組む。
行の終わりの側には、ページ番号のための幅 R を予約し、項目の行 k を、段の行長から、行 k の字下げ（`indent`、一行めは `first-line-indent` を足す）、`end-indent`、R を引いた長さで組む。
W は、ページ番号 999 を、階層 l の項目の見た目に `toc-page-number` を重ねて組んだ幅の、`@toc` の `depth` 以下の階層 l の最大である。
R は W に二字分（2 × fs）を足した幅である。
ページ番号は、項目の最後の行に、`end-indent` によらず行の終わり（横組みでは版面の右端、縦組みでは版面の下端）にそろえて置く。

題の終わりとページ番号のあいだは、二分（fs ÷ 2）の空きを両側に取り、三点リーダー（…）を並べたリーダーで埋める。
リーダーの終わりは、ページ番号が W に収まる限り、階層によらずどの項目でも同じ位置になるので、上下（縦組みでは左右）の項目の点がそろう。
`style.toml` の `[toc]` の `leader` を `"none"` にすると、リーダーを描かず、ページ番号の位置はそのままにする。

ページ番号は見出しのページのページラベルであり、相互参照、索引と同じ規則で書く（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)、「プロジェクトの構成と import」の節）。
表記を決めていないラベルはほかの数と同じく `Number` として組み、横組みでは算用数字、縦組みでは `[numbers]` の `vertical` の表記になる。
表記を決めたラベル（前付けの `lower-roman` など）は、その表記で書いた文字列として組む。
マスターページの `folio` の `format` の飾りは使わない。
予約の幅 W はページラベルによらず 999 の幅とし、`xxviii` のように W より広いラベルは、リーダーを縮めて置く。

目次の階層 l の項目の行の長さ（段の行長から、最も大きい行の字下げ、`end-indent`、R を引いた長さ）が `toc-<l>` の一字に満たなければ、PDF をターゲットに含むときに、その階層の項目があれば階層ごとに一つ、エラー（G07117）とし、PDF を書かない。
位置は、`style.toml` に `toc-<l>` の表を書いていればその表、書いていなければ `@toc` の位置である。
`toc-<l>` の段落スタイルの字下げの検査（G07025）は、G07117 が代わりに検査するので行わない。

HTML の本文の `@toc` と目次のページの項目には、`toc-<l>` を書いた本で、`toc-<l>` の `font` を `nav.toc li.toc-<l> { font-family: ...; }` として書き、大きさ、字下げ、空き、罫線は書かない。
EPUB のナビゲーション文書とプレーンテキストには何も書かない。

目次の行分割は、題、番号、版面の寸法と予約の幅だけで決まり、実際のページ番号によらない。
そのため、目次のページ番号が目次の行数とページ数を変えることはなく、後ろのページの番号も動かさない。
見出しのページは、S2 の繰り返しが収束した後に、最終回のページから一度だけ求める。

### 写した題から除くもの

本文のほかの場所に写す題（PDF と HTML と EPUB の目次の項目、見出しとキャプションのあるコードブロックと表を `[ref-title]` で参照した写し）からは、索引の印とチャネルの項目を、文字スタイル、色、圏点、ルビの親文字の入れ子の中も含めて除く（[docs/adr/0126](adr/0126-glossary-plugin.md)、[docs/adr/0145](adr/0145-title-copies-drop-anchor-inlines.md)）。
除くのは文書構造（S1）の一か所で、見出しの情報の題と、見出しとコードブロックと表のラベルの題を作るときである。
印は書いた場所の一か所にだけ残るので、PDF の索引と一覧のページは見出しのページになり、HTML と EPUB の印の `id` と一覧のリンクも見出しの一か所だけになる。
脚注と傍注は除かない。

### リスト番号と表番号

キャプション（`@caption`）を付けたコードブロックには、リスト番号を振る（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。
数え方は図番号と同じく、階層 1 の見出しで数え直し、文書構造（S1）で決める。
図番号とは別に数え、キャプションのないコードブロックは数えない。
`@nonumber` を付けたコードブロックも数えず、番号を消費しない（[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)）。
キャプションのないコードブロックへの `@nonumber` は、属性をすべて当てた後で判定してエラー（G02134、位置は `@nonumber` の行）とする。

表記は `style.toml` の `[code]` の `number`（既定 `リスト{chapter}-{n}`）で決める。
章の外のコードブロックに `{chapter}` を使う書式を当てると、図版と同じくエラー（G04004）とする。
`@nonumber` のコードブロックは番号を持たないので、章の外でも G04004 にならない。
`@label` を付けたキャプションのあるコードブロックは、`[ref-number ...]` で番号の書式から最初の差し込みの前の文字と最後の差し込みの後の文字を除いた形の番号を、`[ref-title ...]` でキャプションを参照できる（[root ADR 0641](adr/0641-theorems-and-number-formats.md)）。

キャプション（`@caption`）を付けた表には、表番号を振る（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
数え方はリスト番号と同じく、階層 1 の見出しで数え直し、文書構造（S1）で決める。
図番号ともリスト番号とも別に数え、キャプションのない表と `@nonumber` を付けた表は数えず、番号を消費しない。
リストの項目と定義リストの説明の中の表も数える。
キャプションのない表への `@nonumber` は、コードブロックと同じく属性をすべて当てた後で判定してエラー（G02134）とする。

表記は `style.toml` の `[tables]` の `number`（既定 `表{chapter}-{n}`）で決める。
差し込みを含まない書式は G03006、`[tables]` の未知のキーは G03136 とする。
書式の表記で表せない番号は G04100 とし、その表は番号の文字列なしで組む（[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
章の外の表に `{chapter}` を使う書式を当てると、図版とコードブロックと同じくエラー（G04004）とする。

`@label` を付けた番号のある表は、`[ref-number ...]` で番号の書式から最初の差し込みの前の文字と最後の差し込みの後の文字を除いた形の番号を、`[ref-title ...]` でキャプション（索引の印とチャネルの項目を除いたもの）を参照できる（[root ADR 0641](adr/0641-theorems-and-number-formats.md)）。
番号のない表への `[ref-number]` は G04005、キャプションのない表への `[ref-title]` は G04006 である。
表のキャプションを置く側（`[tables]` の `caption-position`）は、表番号と `[ref-number]` と `[ref-title]` を変えない。

## style.toml

`style.toml` は、本の見た目を決める設定のファイルである。
持つ設定は次のとおりである。

- 本文中で「スタイルで決める」とした事項（見出しの番号の表記、注の配置、強調の表現、数の表記など）
- レイアウト IR（判型、版面、マスターページ、フレーム、書字方向）
- フォント
- 色のスウォッチ[^swatch]

原稿の `---` と `@separator 名前` は、意味論 IR に名前と原稿の位置を持つ `Separator` として残す。
プラグインと Emet のフィルタをすべて適用した後、組み立ての前に `[separators.名前]` の定義で解決する。
定義のない `default` は一行アキに展開する。
`blank` も行アキへ展開し、`text` と `rule` の解決値は組版のデータとして保持する（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。

区切りの表には、`kind = "blank"` と正の整数 `lines`、または `kind = "text"` と空でない一行の `text`、または `kind = "rule"` と任意の罫線の表を書く。
`text` は `character-style`、`rule` は `rule` の表を使える。
可視の区切りは `align`、`space-before`、`space-after` も持ち、一行を占める。
`function` と `command` の組は、引数のない公開 Emet ブロック関数で内容を生成する。
これらのキーと `kind` は併用できない。
`function` は `.emet` で終わる相対パスであり、`..` で外に出るパスと絶対パスは、`style.toml` を読むときに G03003 とする。
`function` の `.emet` が無ければ G03002、シンボリックリンクを解決した実体がプロジェクトのルートの外なら G03003、`command` のコマンドが `.emet` に無ければ G03141、そのコマンドが引数を取れば G03170 とする。
位置は、G03002 と G03003 では `function` の値の始まり、G03141 と G03170 では `command` の値の始まりとする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`rule` の区切りの `length` が版面の行長より長ければ G03143 とする。
定義の詳細と例は [root ADR 0398](adr/0398-styled-separators-in-manuscripts.md) に記す。

PDF では可視の区切りと後続ブロックの最初の部分を同じ段へ置き、段の先頭へ送った区切りは消さない。
後続ブロックの最初の部分は、そのブロック自身の分け方で前の段に残せる最小の部分である。
段落では `keep-first-lines` と `keep-last-lines` で分けたときの最初の部分であり、`keep-all-lines` の段落と二つの和より短い段落は分けられないので全体である。
連続する可視の区切りは、後続の通常のブロックまでまとめて保持する。
本の末尾と明示した改ページの直前では、可視の区切りを残して後ろのアキを捨てる。
空の段へ送っても、区切りの連続、後ろのアキ、後続ブロックの最初の部分を同じ段に置けない場合は、G07134 で PDF の生成を止める。
たとえば 3 行の段で、前後のアキが 0 の区切りの後に既定の値の 3 行の段落が続くと、段落を 2 行と 1 行に分けられないので、区切りと段落で 4 行を要し、G07134 になる。
区切りと後続ブロックの間に書いた `@need-lines` は保持の対象に含めない。
区切りから数えた行と `@need-lines` の行数の和が段の行数を超える場合は、区切りと後続ブロックの最初の部分を同じ段に置き、守れなかった `@need-lines` を G07160 の警告で報告する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
段落スタイルの間隔は可視の区切りとの境界へ足さず、明示した `@blank-line` と区切りが求める行アキの大きい方を使う。
HTML と EPUB は可視の区切りを独立した要素として出し、罫線の線種と色、約物の文字スタイルを反映する。
罫線は `<svg>` の `<line>` で描き、線の端を `0` と `100%` に置くので、長さを指定しない罫線は行長いっぱいに引く。
自由な配置では、区切りの一行と行数指定のアキを版面の `line-pitch` で表し、本文の段落スタイルの行送りを上書きしても変えない。
プレーンテキストは `text` の文字列か `rule` の `---` を一行に書き、前後の指定行数を空行として出す。
Emet の区切り関数が返すブロック列は、それぞれ通常の方法で出力する。

`style.toml` は一つのファイルであり、今はほかのファイルを取り込む機能を持たない（予定は [docs/roadmap.md](roadmap.md) の「`style.toml` の分割」）。
次は、縦組みの B6 判の本の `style.toml` の例である。

```toml
[page]
size = "B6"
binding = "right"
writing-mode = "vertical"
bleed = "3mm"

[page.grid]
font-size = "13Q"
characters = 42
lines = 16
line-pitch = "22H"
columns = 1
column-gap = "2zw"
position = { top = "18mm", gutter = "20mm" }

[fonts.body]
ja = "fonts/NotoSerifJP-Regular.otf"
latin = "fonts/SourceSerif4-Regular.otf"
features = ["palt"]

[fonts.heading]
ja = "fonts/NotoSansJP-Bold.otf"
latin = "fonts/SourceSans3-Bold.otf"

[character-styles.term]
font = "heading"
color = "accent"

[paragraph-styles.body]
first-line-indent = "1zw"
regex-styles = [
  { pattern = '(?<=第)[0-9]+(?=章)', style = "bold" },
]

[paragraph-styles.quote]
font = "heading"
size = "0.9zw"
space-between = 1
indent = "2zw"

[paragraph-styles.section]
rule-before = { weight = "0.5pt", space-before = "1zw", space-after = "0.5zw" }

[paragraph-styles.verse]
indent = "2zw"
first-line-indent = "-2zw"

[paragraph-styles.caption]
size = "11Q"

[paragraph-styles.sidenote]
font = "body"
size = "11Q"

[headings.1]
font = "heading"
size = "20Q"
number = "第{n:kanji}章"
page-break = "recto"

[headings.2]
number = "{1}.{n}"
lines = 3
rule-after = { space-before = "0.25zw", style = "thick-thin", weight = "1pt" }

[composition]
kinsoku = "strict"
hanging-punctuation = true
kenten = "sesame"
tolerance = 200
protrusion = true
expansion = { limit = 20, step = 5 }
explicit-hyphen-penalty = 50
number-unit-penalty = 10000

[composition.hyphenation-exceptions]
en = ["ta-ble", "pro-ject", "Golem"]

[composition.ruby]
mono-align = "center"
group-align = "1:2:1"
base-spacing = "1:2:1"
overhang = "0.5zw"
overhang-onto = "kana"

[numbers]
vertical = "kanji"

[character-styles.note-mark]
size = "0.65zw"

[notes]
placement = "page-foot"
numbering = "chapter"
mark-format = "*{n}"
mark-style = "note-mark"

[notes.rule]
length = "10zw"
weight = "0.3pt"
space-before = "1zw"
space-after = "0.5zw"
style = "solid"
color = "accent"

[sidenotes]
side = "outside"
width = "14zw"
gap = "2zw"
marker = "number"

[figures]
number = "図{chapter}-{n}"

[tables]
number = "表{chapter}-{n}"
caption-position = "above"

[toc]
leader = "dots"

[index]
columns = 2
column-gap = "2zw"
section-headings = true

[color]
intent = "icc/JapanColor2001Coated.icc"

[color.swatches]
accent = { cmyk = [0, 80, 100, 0] }

[masters.body]
running-head = { position = "top-outside", content = "heading.1.short" }
folio = { position = "bottom-outside", format = "{n}" }
```

### 組版の設定（`[composition]`）

`[composition]` は、本文の組み方（行分割の許容度、禁則、数と単位のあいだの分割、句読点のぶら下げ、欧文の字幅の伸縮と行の端の突き出し、分綴の例外、圏点の形など）を決める。
語に書かれたハイフンとダッシュの後の分割の罰則（`explicit-hyphen-penalty`）は「行分割」の節で、ルビの配置（`[composition.ruby]`）は「ルビの配置」で述べる。

`keep-parts` は、表、リスト項目、定義用語と説明、図版とキャプションを保つ単位である。
`"column"`（既定）、`"page"`、`"spread"` を指定する。
分割候補、空の単位で保てない場合の通知と現在の制限は「表、リスト、図版、定義リストのまとまり」で定める。

`balance-columns` は、段組みの流れが終わるページ（本の最後のページ、原稿の改ページと改丁で閉じるページ、段の数が変わる前のページ）で、段の高さをそろえるかを決める（[root ADR 0654](adr/0654-balance-column-heights-before-page-breaks.md)）。
値は真偽値で、既定は `true` である。
型の違う値は G03142 とする。
段が一つの段の集まりでは何もしない。

`page-breaking`、`page-shortfall`、`figure-distance-weight` は、改ページの選び方を決める（「改ページ」の節、[root ADR 0655](adr/0655-choose-page-breaks-by-dynamic-programming.md)）。

- `page-breaking`（既定は `"optimal"`）：改ページの選び方として `"optimal"`（動的計画法）または `"greedy"`（先頭から順に詰める）を指定する。選択肢に無い文字列は G03006、型の違う値は G03142 とする。
- `page-shortfall`（既定は 2）：一つのページを満ちる位置より何行まで早く閉じてよいかを 0 以上の整数で指定する。型の違う値は G03142、負の整数は G02103 とする。`0` のときは先頭から順に詰める。
- `figure-distance-weight`（既定は 10）：送った図版の距離のコストの重みを 0 以上の整数で指定する。型の違う値は G03142、負の整数は G02103 とする。
- `balance-spreads`（既定は `true`）：見開きの左右のページの行の数の差と、見開きの単位の図版の距離をコストに入れるかを決める（[root ADR 0656](adr/0656-optimise-page-breaks-per-spread.md)）。型の違う値は G03142 とする。`false` のときはページ単位で測る。
- `spread-mismatch-weight`（既定は 4）：見開きの左右のページの本文の行の数の差のコストの重みを 0 以上の整数で指定する（[root ADR 0656](adr/0656-optimise-page-breaks-per-spread.md)）。型の違う値は G03142、負の整数は G02103 とする。

`pretolerance`、`tolerance`、`emergency-stretch` は、PDF の行分割の三つの段階の値である（「行分割」の節、[golem-layout ADR 0001](golem-layout/adr/0001-knuth-plass-line-breaking.md)）。

- `pretolerance`（既定は 100）：パターンの分綴を使わない一つ目の段階の許容度。負の値なら、この段階を飛ばす。
- `tolerance`（既定は 200）：パターンの分綴を加えた二つ目の段階と、緊急の伸びを加えた三つ目の段階の許容度。
- `emergency-stretch`（既定は 0）：三つ目の段階で各行に加える伸びの量。0 以下なら、三つ目の段階を飛ばす。

`kinsoku` は、行頭禁則の文字の範囲を決める（「行分割」の節）。
値は `strict`（既定）か `loose` である。

`nested-kagi` は、入れ子のかぎ括弧を PDF で小かぎで組むかを決める（[root ADR 0632](adr/0632-set-nested-kagi-brackets-in-short-glyphs.md)）。
値は `"normal"`（既定）か `"short"` である。
ほかの値は G03006 とし、位置はその値とする。
組み方は「入れ子のかぎ括弧」の節で定める。

書籍ごとに禁則を足し引きするときは、`[kinsoku-sets.<名前>]` に名前付きの集合を定義し、`[composition]` の `kinsoku-set` で本の集合を選ぶ（[root ADR 0675](adr/0675-custom-kinsoku.md)）。

```toml
[kinsoku-sets.book]
start-add = ["★"]
start-remove = ["ー"]
end-add = ["※"]
end-remove = []

[composition]
kinsoku = "strict"
kinsoku-set = "book"
```

集合は、行頭禁則に足す字（`start-add`）と除く字（`start-remove`）、行末禁則に足す字（`end-add`）と除く字（`end-remove`）の四つの配列を持ち、省いた配列は空である。
配列の要素は、改行を含まない一つの拡張書記素の文字列であり、正規化せず、原稿に書いた字のままで照合する。
集合の名前は `[a-z][a-z0-9-]*` に一致するものに限り、`none` は解除のために予約する。
段落スタイルの `kinsoku-set` は、`based-on` の継承の後に本の選択を置き換え、`"none"` は集合を使わずに `kinsoku` の強さだけに戻す。
`kinsoku-set` を書かない段落スタイルは本の選択に従い、本の選択も無ければ禁則は `kinsoku` の強さのとおりである。

名前の形の誤り、`[kinsoku-sets.none]` の定義、定義の無い集合の参照は G03395、同じ側の追加と除去に同じ字を書いたものは G03396、要素の誤りは G03397 とし、それぞれ値の位置で報告する。

`number-unit-penalty` は、アラビア数字と、その後の仮名か漢字とのあいだの分割の候補の罰点である（「行分割」の節、[ADR 0275](adr/0275-keep-numbers-with-the-units-after-them.md)）。
値は −9999 から 10000 までの整数で、既定は 10000 である。
範囲の外の値は G03143、整数でない値は G03142 とし、位置はその値とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

`hanging-punctuation` を `true` にすると、行末の句点と読点を版面の外にぶら下げる（[golem-layout ADR 0002](golem-layout/adr/0002-japanese-composition.md)）。
既定は `false` である。
ただし、囲みを持つ段落（「段落スタイルの囲み」）では、`hanging-punctuation` の値によらず、句読点をぶら下げない（[ADR 0279](adr/0279-no-hanging-punctuation-inside-paragraph-boxes.md)）。
囲みの中で行が届いてよい端は、版面の端ではなく囲みの内側の端だからである。

`expansion` は、欧文のグリフの幅を行ごとに伸び縮みさせる（[golem-layout ADR 0005](golem-layout/adr/0005-microtypography.md)）。
`limit` は伸縮の限度、`step` は伸縮の刻みで、どちらも千分率の整数である。
`expansion` を省けば伸縮しない。

伸縮の量は刻みの整数倍に丸める（[golem-layout ADR 0029](golem-layout/adr/0029-expansion-steps-never-overflow-the-line.md)）。
縮める行は刻みに切り上げ、伸ばす行は刻みに切り捨てる。
限度も、刻みの整数倍に切り捨てた値として使う。
たとえば `limit = 22, step = 5` の限度は 20 である。
`step` が `limit` より大きい設定と、`step` が 0 以下の設定では伸縮しない。
行分割の判定と行のはみ出しの量（`lineOverflow`）も、この切り捨てた限度で数える。
そのため、はみ出す行でない行は行長の外に出ない。
切り上げで縮みすぎた分は、グルーが伸びて受け持つ。
伸びるグルーのない行は、刻み一つ分より少ない量だけ行長に足りないまま残る。

PDF では、伸縮した行の欧文のグリフを水平の比率（`Tz`）で描く（[golem-pdf ADR 0015](golem-pdf/adr/0015-scaled-glyph-run-restores-horizontal-scaling.md)）。
その比率は、後に描く字と図版に残さない。

`protrusion` を `true` にすると、欧文の行の端のハイフン、ダッシュ、句読点、引用符を、版面の外に少し出す（[golem-layout ADR 0005](golem-layout/adr/0005-microtypography.md)、[golem-layout ADR 0014](golem-layout/adr/0014-protrusion-amount.md)）。
出す量は、行の端になる字の送りに字ごとの表の比（千分率）を掛け、1000 で割って切り捨てた値である。
この字の送りは、トラッキングと語の中のカーニングを含まない。
欧文の語の箱の端の字では、語を組む書体（語の最初の字で選ぶシェイピング）でのその字だけの送りを使う（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md)）。
パターンの分綴で行末に足したハイフンも、原稿に書いたハイフンと同じ量だけ出す。

`[composition.hyphenation-exceptions]` は、本の分綴の例外の一覧であり、InDesign の文書の中の辞書にあたる（[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
キーは BCP 47 の言語のタグ、値は語の配列である。
語には、分けてよい位置に `-`（U+002D）を書く。
`-` のない語は分綴しない。
例外を引く規則は「原稿の中の言語」の「分綴」の節に書く。
この一覧は `@style-def` では書けない。
原稿のファイルごとの一覧は、ファイルの設定の `@hyphenation-exceptions` で書く。

分綴の例外の誤りは次のとおりである。
G03126 から G03130 の位置はその値であり、どれもエラーとしてビルドを止める。

| 誤り | コード |
| --- | --- |
| キーが言語のタグの形でない（IANA の登録簿は見ない） | G03126 |
| 語に、字（一般カテゴリが L）と `-` のほかの字がある。空の語もこれにあたる | G03127 |
| `-` が語の端にあるか、二つ続く | G03128 |
| 同じキーの中に、小文字にして `-` を除くと同じになる語がある。二つ目から報告する | G03129 |
| 大文字と小文字だけが違うキーが二つある。後のキーを報告する | G03130 |
| 値が配列でないか、文字列でない要素がある。ほかの値の型の誤りと同じ扱いである | G03142 |

一つの語に二つの誤りがあれば、G03127、G03128、G03129 の順で最初のものだけを出す。

`kenten` は、形を省いた圏点（`[kenten: ...]`）の形である（[golem-driver ADR 0019](golem-driver/adr/0019-pdf-kenten-shapes.md)）。
取れる値は `sesame`、`open-sesame`、`dot`、`open-dot`、`circle`、`open-circle`、`double-circle`、`open-double-circle`、`triangle`、`open-triangle` の十で、既定は `sesame` である。
ほかの値は G03006 とする。
形の一覧と字は [docs/markup.md](markup.md) の「圏点」にある。

### 版面と段組み

版面は、日本語組版の流儀に従い、文字の大きさ、一行の字数、一ページの行数、行送り、段数で定義する。
`[page.grid]` では、それぞれ `font-size`、`characters`、`lines`、`line-pitch`、`columns` に書く。
`character-advance` に正の寸法を書くと、字形の大きさを保ったまま和文の文字枠の送りを変える（[root ADR 0380](adr/0380-extended-japanese-composition.md)）。
省略時の送りは `font-size` と同じであり、0 以下は G03143 とする。
版面の一行の長さは `(characters - 1) × character-advance + font-size` で、最後の字の後ろの送りは加えない。
欧文の語の内部の比例幅は変えない。
HTML と EPUB は、欧文の文字クラスでない書記素（空白を除く）を指定した送りのインライン枠に入れ、字形の大きさは変えない。
インラインのコードと、コードの文字スタイルの中は枠に入れない。
字数と行数を整数で決めるので、行頭と行末が字送りの格子にそろう。
余白は、版面をページのどこに置くか（`position`）から決まる従属的な値である。

`[page]` の `writing-mode` は、本全体の書字の方向を決める（[golem-project ADR 0002](golem-project/adr/0002-style-toml.md)、[root ADR 0490](adr/0490-test-the-writing-mode-of-a-frame.md)）。
値は `vertical`（縦組み）か `horizontal`（横組み）で、書かなければ `horizontal` である。
本の行は、この方向で組む。
テキストフレームだけは、自分の `writing-mode` で別の方向に組める（「フレーム」の節）。

`[page]` の `layout` は `"facing"`（既定）と `"single"` をとる（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
`facing` は見開きを前提とし、`binding` と `position` の `top`、`gutter` で版面を置く。
`single` は綴じない資料の左右固定モードであり、縦組みでも横組みでも、仕上がりを正立させたときの物理的な左右を使う。
左右固定モードは文書全体に適用し、本文、段、傍注、柱、ノンブルの横方向の配置をページの偶奇では反転しない。
印刷機の片面印刷、PDF ビューアーの表示方法、面付けを指定するものではない。
HTML と EPUB のレイアウトには反映しないが、スタイルの設定検査はすべての出力で行う。
左右固定モードのプリフライトは、天、地、左、右の順に端を検査し、横方向の端を「左」「右」と表示する。
距離、しきい値、重大度は見開きモードと同じである。

左右固定モードの `[page.grid].position` には `top` と、`left` または `right` のちょうど一方を書く。
`left` は仕上がりの左端から版面の左端まで、`right` は仕上がりの右端から版面の右端までの距離である。
版面の幅と高さを字数、行数、文字の大きさ、行送り、段数、段間から求め、反対側の余白は残りとする。
負の余白と仕上がりからのはみ出しは G07156 とし、ちょうど収まる場合は許す（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`single` に `binding` や `gutter`、`facing` に版面の `left` や `right` を書くと G03144 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
左右固定モードの `left` と `right` の重複と不足も G03144 とする。
見開きモードで `gutter` が無ければ G03166 とする。
位置の必須検査は `[page.grid]` がある場合に行い、従来どおりそのテーブルを省ける出力では省いてよい。

`[page.grid]` の `characters`、`lines`、`columns` と、見出しのスタイルの `lines` は、2147483647（2 の 31 乗から 1 を引いた数）以下の整数とする。
それより大きい値は、その値の位置で G03143 とする。
この上限はどのターゲットでも同じであり、wasm32 の `Int` に収まる範囲である（[ADR 0247](adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)）。

`[page.grid]` の `columns` が 2 以上なら、版面は段組みになる（[docs/adr/0018](adr/0018-multi-column-layout.md)）。
版面を段数で等しい幅に分け、段のあいだに `column-gap` の段間を空ける。
既定の格子モードでは、各段に `lines` の数の行を置く格子があり、隣り合う段の行の位置はそろう。
`alignment = "free"` では、版面の寸法は変えず、段落ごとの行送りとアキで行を配置するため、隣り合う段の行の位置はそろわない（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。

本文は、一本の流れのまま、ページの段を読む順にたどる。
最後の段の次は、次のページの最初の段である。
段を読む順は、横組みでは左の段から右の段へ、縦組みでは上の段から下の段へであり、綴じの方向によらない。
段の高さは、流れの途中のページと改段の前の段ではそろえず、`[composition]` の `balance-columns` が `true`（既定）のとき、本の最後のページ、原稿の改ページと改丁で閉じるページ、段の数が変わる前のページでそろえる（[root ADR 0654](adr/0654-balance-column-heights-before-page-breaks.md)）。
そろえるページに置いた要素の集まりと順を変えず、本文の高さの上限 `h` を小さいほうから順に試し、孤立行と寡婦行、見出しと後の段落、表と図版、脚注の規則を守ってすべての要素がそのページの段に収まり、新しい diagnostic が出ない最小の `h` で段に置き直す。
`h` の候補は、格子モードでは本文の行数を段の数で割った切り上げから段の行数まで、自由な配置ではそのページの本文の各行と各ブロックの下端の段の始まりからの高さとする。
格子モードでは、置き直すと後のページの組み方や、後のページへ持ち越す行アキ、図版、脚注が変わる `h` は使わない。
`@need-lines` は、`h` ではなく、そろえないときの段の残りで判定する。
脚注の位置は段の終わりのまま変えず、段に脚注があるときは `h` と段の残りの小さいほうを本文の上限とする。
`balance-columns = false` のときは段の高さをそろえず、本の最後のページや改丁の前のページでは後ろの段が空のまま残る。

本文の行、見出し、図版、表、目次、索引、参考文献は、どれも一段の行長で組み、段の中に置く。
索引は、`[index]` がなければ本の全体と同じ段数で組む（「索引の段組み」）。
脚注の本文は、注の印を含む行が置かれた段の下部に、段の行長で置く。
柱とノンブルは、段の数によらずページに一度だけ描く。

段組みの版面では、次の二つを使えない。

- 傍注の領域（`[sidenotes]`）：段組みの版面には設けられず、`pageGeometry` で G07157 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 回り込ませる図版（`wrap`）：図版の位置で G07026 とする。

ページを持たない出力は、段組みを出力しない。
HTML と EPUB は版面の段組みを出力せず、CSS の `columns` も `column-count` も書かない。
プレーンテキストも段組みを出力しない。

#### 原稿の途中の段組みの切り替え

原稿の `@columns` は、その位置から後の内容を、`style.toml` で名前を付けた段組みで組む（[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md)）。
論文の題と要旨を一段で組み、その下（縦組みでは左）から本文を二段で組む体裁が、この仕組みで組める。
段組みの形は `style.toml` にだけ書き、原稿には名前だけを書く。

名前を付けた段組みは、`[column-sets.<名前>]` の表に書く。

```toml
[column-sets.body]
columns = 2
column-gap = "2zw"
```

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `columns` | 1 以上 2147483647 以下の整数 | なし（必須） | 段数 |
| `column-gap` | 0 以上の寸法 | `[page.grid]` の `column-gap` | 段間の最小。`zw` は版面の文字の大きさを一字とする |

名前の形はフレームの名前と同じであり、形の誤った名前と、表の知らないキーは G03006 とする。
`columns` が無いか、範囲の外か、整数でないこと、`column-gap` が寸法として読めないか負であることは G03399 とする。
G03399 の位置は、`columns` が無いときはその表の名前、ほかはその値である。

二段以上の段組みの段の行長は、版面の行長と同じく、字送りの格子の整数の字数で決める。
版面の文字の領域の幅を `W`、版面の文字の大きさを `f`、字送りを `a`、段数を `n`、段間の最小を `g` とし、長さはすべて sp で扱う。

```
c = floor((W − (n − 1) × g − n × f) ÷ (n × a)) + 1   段の字数
L = (c − 1) × a + f                                 段の行長
G = floor((W − n × L) ÷ (n − 1))                    段間
```

段の字数 `c` は、`n` 段と最小の段間が `W` に収まる最大の字数である。
段間 `G` は、最初の段の行頭と最後の段の行末を版面の両端にそろえるように広げた値であり、`g` 以上になる。
割り切れない余りの sp（`n − 1` 未満）は、最後の段の行末の後ろに残す。
一段の段組みの行長は `W` とし、上の式を当てない。
行の位置は版面の行の格子のままであり、どの段組みの段も版面と同じ行送りで行を置く。

`L` が版面の文字の大きさの 8 字分に満たない段組みは、その段組みの `columns` の値の位置で G07156 とする。
傍注の領域（`[sidenotes]`）のある本で二段以上の段組みを定義したものは、版面の段組みと同じく、その段組みの `columns` の値の位置で G07001 とする。
二つの検査は `style.toml` だけで決まるので、`golem check` も報告する[^check-pdf]。

ブロックコマンド `@columns <名前>` は、その位置から後の内容を `[column-sets.<名前>]` の段組みで組み、引数の無い `@columns` は版面の段組み（`[page.grid]` の `columns` と `column-gap`）に戻す。
内容をその時点で組んでいる段組みを、**今の段組み**と呼ぶ。
今の段組みは、本の始まりでは版面の段組みであり、次の `@columns` まで続き、ソースファイルの境をまたいで続く。
`@columns` は本体を持たない。
引数が二つ以上あるか本体を書いたものは G02821、名前が `[column-sets]` に無いものは G03398 とし、どちらもその `@columns` を捨てて無いものとして組む。
`@columns` は改ページの仲間に入り（「続けて書いたブロックコマンドと本体」の節）、文書の最上位にだけ置ける。

PDF は、`@columns` の位置で次のように段組みを切り替える。
二つの段組みは、段数、段の行長、段間（二段以上では `L` と `G`、一段では `W`）がすべて等しいとき、等しいとする。

- 今の段組みと切り替え先の段組みが等しければ、何もしない。
- 今の段組みが一段なら、`@columns` の前の内容を置いた行の後から、そのページの残りの行を切り替え先の段に分け、最初の段から組む。残りの行が無ければ、次のページの最初から分ける。
- 今の段組みが二段以上なら、今のページを閉じ、次のページの最初から切り替え先の段組みで組む。今のページの残りの段は空のまま残す。ただし、今のページにまだ何も置いていなければ、ページを閉じずに、そのページの最初から切り替え先の段組みで組む。
- 切り替えのページでは、切り替え先のどの段も、行の番号が `min(版面の行数, 切り替える前の段の行数 − 脚注の行数)` より小さい行だけを使う（「索引の段組み」の節と同じ）。
- 縦組みでは、段は上から下に並び、切り替えの行より左の残りの行を段に分ける。
- 次のページからは、ページの全体の行を今の段組みの段に分ける。切り替えた段組みは、次の `@columns` か本の終わりまで続く。
- `[composition]` の `balance-columns` が `true`（既定）のとき、二段以上の段組みから段数が変わる前のページと、二段以上の段組みで終わるページの段の高さをそろえる（[root ADR 0654](adr/0654-balance-column-heights-before-page-breaks.md)）。柱とノンブルは、切り替えによらずページに一度だけ描く。

一段の段組みから切り替えるとき、PDF は、切り替えの前後のブロックの間の空きを、切り替えの前に一段の幅で取る（[root ADR 0819](adr/0819-keep-spaces-before-a-column-switch.md)）。
切り替えの前に最後に置くブロックを A、切り替えの後に最初に置くブロックを B とし、A と B の間に並ぶ空きの和を**境の空き**と呼ぶ。
境の空きには、段落スタイル、図版、数式などの `space-between`、`space-before`、`space-after` から決まる空き、`@blank-line` の行アキ、可視の区切りの前後の空きを数える。
`@blank-line` は、`@columns` の前に書いたものも後に書いたものも数える。
空きの量は、切り替えの無い所と同じ規則で決める（「行アキ」の節）。
A と B の間に改ページか改丁があれば、境の空きは無いものとする。

境の空きが 0 なら、上の切り替えの位置のまま切り替える。
境の空きが 0 より大きければ、次の順で決める。

1. 待つ図版と続きの脚注を、切り替えの前に置く。
2. 今の段の先頭にいれば、境の空きを捨て、その位置から切り替え先の段組みで組む。
3. 境の空きと B の最初の部分の和が、切り替え先の段が使える残りの行に入れば、境の空きを取り、その後の行を段に分ける。切り替え先のどの段も、空きの後の同じ行から始まる。
4. 入らなければ、境の空きを捨て、次のページの最初から切り替え先の段組みで組む。

B の最初の部分は、B のうち次の段と分けられない部分である。
見出しと定義リストの用語では、その後のブロックのうち離さない部分も数える。
B が図版なら、図版の大きさを数える。
B が回した図版か見開きの図版なら、後のページへ送って待たせるので、大きさの代わりに版面の一行を数える。
空きの後に一行も残らなければ、どの B も入らない。
格子への配置では行数で、自由な配置では実寸で比べる。
捨てた `@blank-line` ごとに info の G07047 を出し、ほかの空きを捨てても diagnostic を出さない。

`@columns` が続けて並ぶときは、最初の切り替えの前に境の空きを取り、二つ目からの切り替えでは取らない。
`@columns` の後の `@need-lines` は、切り替え先の段で、空きを取った後の残りの行について判定する。
二段以上の段組みからの切り替えでは、次のページの段の先頭に来た空きを捨てる。

本文の段を使うほかの規則（改段、表と図版とコードブロックの幅、脚注の行長、マスターページの `wrap = "around"` のフレーム）は、その行が属する段組みの段を「段」とする。
二段以上の段組みで回り込ませる図版（`wrap`）は、段組みの版面と同じく G07026 とする。
HTML、EPUB、プレーンテキストは段組みを出力せず、`@columns` は何も出力しない。
`@columns` の名前と引数は、どの出力でも同じく検査する。

### 縦組みの数の表記

明示した縦中横の意味論 IR は、文字列と数値を共通の `Tcy` ノードで表す（[root ADR 0479](adr/0479-treat-tate-chu-yoko-as-a-japanese-character.md)）。
中身は原綴りを保つ `TcyLiteral Text` か、正確な値を保つ `TcyNumber Rational` である。
`[number-text 1 style=tcy]` は `TcyNumber` の IR を作る。
`Number` の `StyleTcy` は許さず、生成時に `TcyNumber` へ変える。
表記を省いた `Number` が本の設定から縦中横に決まった場合も、出力へ渡す箱は同じにする。

縦中横の箱は、外側の文字クラスと禁則の判定では通常の漢字一字として扱う。
既定では和文と縦中横の間、および縦中横どうしの間に和欧混植の四分アキを入れない。
外側の欧文や約物との間は、和文一字に隣接する既存の規則を使う。
中身の数字や約物のクラスを、外側の空きや改行制御へ漏らさない。
明示したトラッキングとアキ、注の呼出印を前の字に付ける規則は保つ。
HTML と EPUB は中身を根拠に空白や余白を加えず、既存の `letter-spacing` を保つ。

横組みの PDF では、文字列の `TcyLiteral` は既存の一字分の箱、`TcyNumber` は通常の数値の文字列として出す。
テキストは文字列の原綴りと、数値に対する既存の整数の漢数字の規則を保つ。

`number-text` は自然数、整数、有理数を受け付け、縦中横を明示しない `Number` は正確な有理数と任意の表記を持つ（[root ADR 0478](adr/0478-accept-rational-values-in-number-text.md)）。
`[number-text 0.10 style=tcy]` と `[number-text 0.1 style=tcy]` は、位置を除く全フィールドが同じ IR を作る。
既約な分子は符号付き 64 ビット整数、分母は 1 以上 9223372036854775807 以下に限り、範囲外は G02091 とする。
引用符付きの文字列は数値へ変換しない。
`0.10` と `0.1` はともに `0.1`、`1.0` は `1` となり、原綴りを保存しない。
非整数は、有限小数を正確に、循環小数を有効数字 17 桁へ丸めて表示し、IR の値は丸めない。
非整数は `kanji`、`kanji-digits`、自動の表記でも算用数字を使い、個別の `style=tcy` か本の固定の `vertical = "tcy"` で表記全体を縦中横にする。
個別の `style` が本の既定より優先し、`auto` と `auto-digits` は非整数を縦中横にしない。
横組みと非整数のテキストは正規化した算用数字、整数の縦組みのテキストは従来の漢数字とする。

以下の表は整数の値に適用する。
`[numbers]` の `vertical` は、縦組みの数のうち表記を決めていないものの表記を決める（[golem-parser ADR 0011](golem-parser/adr/0011-number-shorthand.md)）。
表記を決めていない数とは、`style` 引数のない `[number-text ...]`、ページ番号、リストの `{n}` である。

| 値 | 縦組みの表記 |
| --- | --- |
| `kanji` | 位取りをする漢数字（既定） |
| `kanji-digits` | 数字を一字ずつ漢数字にする |
| `tcy` | 算用数字の縦中横 |
| `auto` | 0 以上 99 以下の数は縦中横、ほかは位取りをする漢数字 |
| `auto-digits` | 0 以上 99 以下の数は縦中横、ほかは数字を一字ずつ漢数字にする |

`auto` と `auto-digits` は本の既定にだけ使え、`[number-text ...]` の `style` には書けない。
縦中横を持たない出力では、この表の表記を次のように置き換える。

- プレーンテキストには縦中横がないので、縦中横になる数は位取りをする漢数字で書く。
- HTML と EPUB のリストの番号は CSS のカウンターで書くので、`auto` は位取りをする漢数字、`auto-digits` は一字ずつの漢数字になる。

`[numbers]` の `ref-page` は、縦組みの PDF で `[ref-page ...]` のページ番号の表記を決める（[docs/adr/0118](adr/0118-ref-page-numerals-in-vertical-text.md)）。
値は `vertical` の五つと `sideways` であり、`sideways` は算用数字を横に倒して組む。
省けば `vertical` と同じ表記になる。
ほかの値は G03006 になる。
横組み、HTML、EPUB、プレーンテキストでは、`ref-page` は何も変えない。
索引、目次、チャネルの一覧のページ番号は、`ref-page` によらず `vertical` に従う。

`ref-page` と `vertical` が決めるのは、表記を決めていないページラベルの表記である（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
セクションの `style` で表記を決めたページラベルは、その表記で書いた文字列として組み、`sideways` などの指定を適用しない。

本体の文法は、数の糖衣構文 `##…##` を持たない（[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)）。
行の途中の `令和##6##年` の `##6##` は地の文としてそのまま組み、`##` の前の `#` のエスケープも要らない。
行頭の `#` は、ほかの行と同じく見出しの始まりとして読む。
数の糖衣構文の中身の誤りに使った G02078 は廃止した。
`##N##` の記法は、見本の Emet のフィルタ `extensions/number-sugar.emet` を足したプロジェクトでだけ使える。

### 差し込みのある書式

`style.toml` には、差し込みを `{` と `}` で囲む書式が五つある（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)、[Golem ADR 0375](adr/0375-printings-format.md)）。

- `[notes]` の `mark-format`
- `[lists]` の `numbers`
- 柱の書式
- 番号の書式（`[headings.<階層>]`、`[figures]`、`[code]`、`[tables]` の `number` と、マスターページの `folio` の `format`）
- `[printings]` の `format`（「本文からの参照」の節の発行の履歴）

五つの書式は golem-numerals の一つの関数で読み、差し込みの名前の表だけを書式ごとに渡す。
書式は、文字、エスケープ、差し込みからなる。

- エスケープは、原稿と同じくバックスラッシュとする。`\{` は `{`、`\}` は `}`、`\\` は `\` を書く。`\` の後にほかの字を書くか、`\` で書式が終わると誤りである。
- 差し込みは `{` と `}` で囲む。エスケープしない `{` で閉じていないもの、エスケープしない `}` で対応のないものは誤りである。
- 数を書く差し込みは `{<数>}` か `{<数>:<表記>}` とする。`<表記>` は「数の表記の登録表」の名前であり、`{<数>}` の表記は書式ごとに決まる。

ただし、`style.toml` の基本の文字列（`"..."`）では、TOML の規則で `\{` を書けない。
リテラル文字列（`'...'`）で `'\{{n}\}'` と書くか、基本の文字列で `"\\{{n}\\}"` と書く。
正規表現スタイルの `pattern` と同じ注意である。

書式ごとの差し込める数、`{<数>}` の表記、誤りのコードは次のとおりである。

| 書式 | 数 | `{<数>}` の表記 | 誤りのコード |
| --- | --- | --- | --- |
| `[notes]` の `mark-format` | `n`（注の番号） | `arabic` | G03006 |
| `[lists]` の `numbers` | `n`（項目の番号） | 本の数の表記 | G03022 |
| 見出しの番号の書式 | `n`、`1` から `5`、`chapter` | `arabic` | G03006 |
| 図版、コードブロック、表、ノンブルの番号の書式 | `n`、`1`、`2`、`chapter` | `arabic` | G03006 |
| 柱の書式 | なし | なし | G03014 |
| `[printings]` の `format` | なし（欄はどれも文字の差し込み） | なし | 原因ごとに G03264 から G03271 |

`[printings]` の `format` だけは、`{{` と `}}` も今の書き方として文字の波括弧に読む（[Golem ADR 0375](adr/0375-printings-format.md)）。

`[printings]` の `format` の誤りは、原因ごとにコードを分ける（[ADR 0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。
改行は G03264、表にない欄（名前の空の `{:kanji}` を含む）は G03265、欄に付けた表記（`{edition:kanji}`、`{year:}`）は G03266、閉じていない `{` は G03267、対応する `{` のない `}` は G03268、空の差し込み `{}` は G03269、`\` の後の `{`、`}`、`\` のどれでもない字は G03270、書式の末尾の `\` は G03271 である。
二つ以上の誤りがあるときは、改行を先に、残りは書式の前から読んで最初に出会う誤りのコードを一つだけ出す。
ほかの書式の誤りのコードは、表のとおりである。

`[printings]` の `format` の G03267 と G03268 の文言は、文字の波括弧を `{{` と `}}` で書くよう勧める。
G03269 の文言は文字の波括弧の書き方に触れないが、diagnostic の一覧の G03267 から G03269 の直し方は、`[printings]` の `format` の文字の波括弧を `{{` と `}}` で書くよう勧める（[root ADR 0428](adr/0428-recommend-doubled-braces-for-the-empty-printings-field.md)）。
ほかの書式の、閉じていない `{` と対応する `{` のない `}` の文言（コードは表のとおり）は、`\{` と `\}` で書くよう勧める（[ADR 0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)）。

見出しの番号の書式の `{k}`（k は 1 から 5）は、その見出しの上の階層 k の今の番号である（[ADR 0188](adr/0188-headings-beyond-level-3.md)）。
k は、その見出しの階層より小さくなければならない。
そうでない `{k}` は値がつねに空になるので、G03006 とする。
たとえば、`[headings.1]` には `{1}` から `{5}` のどれも書けず、`[headings.3]` には `{1}` と `{2}` だけを書ける。
`{n:kanji}` も、この規則に従う差し込みの一つである。
見出しの番号の書式でも、`{n:circled}` や `{chapter:upper-roman}` を書ける。

番号の書式で表記で表せない番号（`circled` の 51 番など）は、算用数字やほかの表記で書かず、エラーとする（[ADR 0213](adr/0213-numbers-the-number-formats-cannot-write.md)）。
コードは番号の種類ごとに分かれる。

| 番号 | コード |
| --- | --- |
| 見出し | G04012 |
| 図版 | G04013 |
| コードブロック | G04014 |
| 表 | G04100（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)） |
| ノンブル | G07106 |

見出し、図版、コードブロック、表の番号は、文書の組み立てで、そのブロックの位置に報告し、どのターゲットも書かない。
一つの書式に表せない差し込みが二つあるときは、左から最初の差し込みについて一つだけ出す。

ノンブルの G07106 は、PDF をターゲットに含むときだけ出す。
マスターページごとに一つ、表せない最初のページのノンブルについて、`folio` の `format` の値の位置に報告し、PDF を書かない。
G07106 を出すのは、`format` に書いた表記で書けない場合に限る。
表記を書かない `{n}` がセクションの表記で書けない場合は、G07110 だけを出す（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。

### 数の表記の登録表

数の表記は、golem-numerals の一つの表（登録表）にまとめてある。
表記を足すときは、この表に一行を足すだけで済む。
各行は、表記の名前と、番号を書く規則のデータを持つ。
規則は、CSS Counter Styles Level 3 の `system` と同じ考え方の五種類（位取り、アルファベット、加法、固定、繰り返し）と、データで書けない表記のための関数である。
表せる番号の範囲は、行のデータから決まる。

| 名前 | 表記 | 規則 | 例（3 番、12 番） | 表せる番号 |
| --- | --- | --- | --- | --- |
| `arabic` | 算用数字 | 位取り | `3`、`12` | 0 以上 |
| `kanji` | 位取りをする漢数字 | 関数 | `三`、`十二` | 0 以上 |
| `kanji-digits` | 一字ずつの漢数字 | 関数 | `三`、`一二` | 0 以上 |
| `circled` | 丸数字 | 固定 | `③`、`⑫` | 1 から 50 |
| `lower-alpha` | ラテン文字の小文字 | アルファベット | `c`、`l` | 1 以上 |
| `upper-alpha` | ラテン文字の大文字 | アルファベット | `C`、`L` | 1 以上 |
| `lower-roman` | ローマ数字の小文字 | 加法 | `iii`、`xii` | 1 から 3999 |
| `upper-roman` | ローマ数字の大文字 | 加法 | `III`、`XII` | 1 から 3999 |
| `iroha` | 片仮名のイロハ順 | 固定 | `ハ`、`ヲ` | 1 から 47 |
| `aiueo` | 片仮名のアイウエオ順 | 固定 | `ウ`、`シ` | 1 から 46 |
| `asterisks` | U+002A を番号の数だけ並べる | 繰り返し | `***`、`************` | 1 以上 |
| `note-symbols` | JLReq の 4.2.2 の七つの記号の順 | 固定 | `‡`、表せない | 1 から 7 |

`note-symbols` の字は、JLReq の 4.2.2 の順と英語の文字名のとおり、U+002A（`*`）、U+2020（`†`）、U+2021（`‡`）、U+00B6（`¶`）、U+00A7（`§`）、U+2016（`‖`）、U+0023（`#`）である。

`kanji` と `kanji-digits` の名前と規則は、`[number-text ...]` の `style` と `[numbers]` の `vertical` の同じ名前と同じである。
CSS の `japanese-informal` とは、0 の字（`〇` と `零`）と範囲が違うので、名前を合わせない。

### 注の番号と置き場所

`[notes]` は、脚注と傍注の番号の振り方と、PDF の注の置き場所を決める。
`numbering` は、番号を 1 から振り直す範囲である（[golem-driver ADR 0018](golem-driver/adr/0018-footnote-marks-and-numbers.md)）。

| 値 | 意味 |
| --- | --- |
| `"chapter"` | マニフェストの章ごとに振る。`chapters` の配列の一つの項目が一つの章であり、入れ子の配列は全体で一つの章になる。既定 |
| `"file"` | ファイルごとに振る |
| `"book"` | 本の全体で通し番号にする |
| `"page"` | PDF の物理ページごとに振る（[ADR 0383](adr/0383-page-local-note-numbers.md)）。番号は改ページの後で決まる |

四つ以外の値は G03006 とする。
`"page"` の振り方は、「脚注」の節の「ページごとの注の番号」に書く。

章末の注（`[endnote]`）の番号と印は、`[notes]` ではなく `[endnotes]` で決める（[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
キーと既定は「章末の注（`[endnote]`）」の節に書く。

`placement` は PDF の注の置き場所であり、`"page-foot"`（ページ下、既定）か `"chapter-end"`（章末）をとる（[golem-driver ADR 0026](golem-driver/adr/0026-chapter-end-notes.md)）。
HTML、EPUB、プレーンテキストは、`placement` によらず注を章末にまとめる。

`[notes.rule]` は、PDF のページ下の脚注の前に引く区切り線を決める（[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。
この表がなければ区切り線を引かない。
`placement = "chapter-end"` のときに書いても誤りにはしないが、章末注には区切り線を引かないので効果はない。
値は、次の「罫線の指定」の形で書く。
脚注の区切り線では、各キーは次の意味を持つ。

| キー | 既定 | 脚注の区切り線での意味 |
| --- | --- | --- |
| `length` | なし（必須） | 区切り線の長さ。`zw` は版面の文字の大きさ（`[page.grid]` の `font-size`）を一字とする |
| `weight` | `"0.3pt"` | 区切り線の太さ |
| `space-before` | なし | 本文の最後の行の字面の下端から、区切り線の上端までの間隔の最小値 |
| `space-after` | なし | 区切り線の下端から、脚注の一行目の字面の上端までの間隔 |

`length` がなければ、`[notes.rule]` の表の位置で G03166 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`space-before` と `space-after` は、どちらか一方だけを書いてもよい。
`[notes.rule]` では、書かなかった側は 0 とする。
段落と見出しの罫線では、書かなかった側を書いた側と同じ値にする（「[段落の罫線](#段落の罫線)」、[root ADR 0649](adr/0649-mirror-the-unwritten-gap-of-a-rule.md)）。
`length` が、区切り線を引く行の行長（段組みでは段の行長）より長ければ、版面を計算できないエラー（G07158。[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）とする。
この検査は版面の段の行長と比べるので、索引の段（`[index]`）の行長は数えない。
そのため、索引の段の行長より長い区切り線は、切り詰めずにそのまま引く。
区切り線の位置は「脚注」の節に書く。

### 罫線の指定

罫線の指定は、`style.toml` で罫線を書くための共通の値の形である（[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。
今の使い手は、`[notes.rule]`、`[separators.名前.rule]` と、段落スタイルと見出しの `rule-before`、`rule-after`（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)、[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）である。
表のスタイルの罫（`[table-styles.名前]` の `frame-before` など）は、線のスタイルの形の表（`weight`、`color`、`style`、`dash`、`gap`）で書き、ほかのキーは G03136 である。
書かなかったキーは、この節の既定をとる（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)、「表のスタイル」の節）。
キーは次のとおりであり、`color`、`style`、`dash`、`gap` は [golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md) で加えた。

| キー | 型 | 意味 |
| --- | --- | --- |
| `length` | 寸法 | 罫線の長さ |
| `weight` | 寸法 | 罫線の太さ。既定は `"0.3pt"` |
| `space-before` | 寸法 | 罫線の前（横組みでは上、縦組みでは右）の間隔。区切りの罫線には書けない |
| `space-after` | 寸法 | 罫線の後（横組みでは下、縦組みでは左）の間隔。区切りの罫線には書けない |
| `color` | スウォッチの名前 | 罫線の色。既定はなし（色を設定せずに描く） |
| `style` | 文字列 | 線の種類（次の表）。既定は `"solid"` |
| `dash` | 寸法 | 破線の一つの線分の長さ。既定は `weight` の 3 倍 |
| `gap` | 寸法 | 破線の線分と線分のあいだ、点線の点と点のあいだの間隔。既定は線の種類による |
| `start-indent` | 寸法 | 段落と見出しの罫線だけ。段の行の始まりから罫線の始まりまでの距離。既定は `"0zw"`。負の値は段の外に出す |
| `end-indent` | 寸法 | 段落と見出しの罫線だけ。段の行の終わりから罫線の終わりまでの距離。既定はなし。負の値は段の外に出す |
| `keep-in-column` | 真偽値 | 段落と見出しの罫線だけ。段の端の罫線を段の中に収めるか。既定は `true` |

`style` の線の種類は、InDesign の線の種類のうち、罫線として意味のある 12 種である。

| `style` | InDesign の種類 | 形 | `gap` の既定 |
| --- | --- | --- | --- |
| `"solid"` | 実線 | 一本の線 | 書けない |
| `"thin-thin"` | 細線 - 細線 | 二本の線。線、間隔、線の比が 1:1:1 | 書けない |
| `"thick-thick"` | 太線 - 太線 | 二本の線。比が 2:1:2 | 書けない |
| `"thick-thin"` | 太線 - 細線 | 二本の線。比が 2:1:1 | 書けない |
| `"thin-thick"` | 細線 - 太線 | 二本の線。比が 1:1:2 | 書けない |
| `"thick-thin-thick"` | 太線 - 細線 - 太線 | 三本の線。比が 2:1:1:1:2 | 書けない |
| `"thin-thick-thin"` | 細線 - 太線 - 細線 | 三本の線。比が 1:1:2:1:1 | 書けない |
| `"triple"` | 三重線 | 三本の線。比が 1:1:1:1:1 | 書けない |
| `"dashed"` | 破線 | 線分の並び | `weight` の 2 倍 |
| `"dotted"` | 点線 | 丸い点の並び | `weight` の 2 倍 |
| `"japanese-dots"` | 和文の点線 | 四角い点の並び | `weight` と同じ |
| `"wavy"` | 波線 | 波の形の線 | 書けない |

値の検査は、区切りの罫線で受け付けないキーを除き、どの使い手でも同じである。
区切りの罫線には `space-before`、`space-after`、`start-indent`、`end-indent`、`keep-in-column` を書けず、区切りの表の整数行のアキを使う。
次の値は、その値の位置で G03006 とする。

- `length`、`weight`、`space-before`、`space-after`、`dash`、`gap` が寸法として読めない
- `weight`、`dash`、`gap` が `zw`
- `style` が表の値のどれでもない

`length`、`weight`、`dash`、`gap` が 0 以下か、`space-before` か `space-after` が負なら G03143、文字列で書いていなければ G03142 とする。
`dash` を書けるのは `"dashed"` のときだけであり、`gap` を書けるのは `"dashed"`、`"dotted"`、`"japanese-dots"` のときだけである。
ほかの線の種類に書けば G03144、未知のキーは G03136 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`color` が `[color.swatches]` にない場合は G03013 とする。

使い手ごとに決めるのは、`length` が必須か、間隔を何から測るか、`zw` をどの字の大きさで解決するかである。
`length`、`weight`、`space-before`、`space-after` の四つのキーの意味は、どの使い手でも同じである。

罫線は、長さ `L`、太さ `w` の帯の中に描き、帯の外には描かない。
帯の位置は使い手が決める。
帯の「前」は、横組みでは上、縦組みでは右である。
どの計算も sp の整数で行う。
線の種類ごとの描き方は次のとおりである。

- **実線**：帯の全体を一つの矩形で塗る。
- **多重線**：帯を表の比で前から順に線と間隔に分け、線の部分を塗る。比の和を U、前から j 番目の境目までの比の和を c_j とすると、境目の位置は `(c_j × w) div U` である。
- **破線**：両端を線分で終えるよう、線分と間隔の両方の長さを変える（InDesign の「線分と間隔を調整」）。線分の数 n は、`(L + g)` を `(d + g)` で割って四捨五入した値と 1 の大きいほうである（`d` は `dash`、`g` は `gap`）。`T = n × d + (n − 1) × g` とし、i 番目の線分を帯の始まりから `(i × (d + g) × L) div T` から `((i × (d + g) + d) × L) div T` まで塗る。
- **点線**：直径 `w` の丸い点を並べる。点の数 n は、`(L − w)` を `(w + g)` で割って四捨五入した値に 1 を足し、1 との大きいほうである。i 番目の点の中心は、帯の始まりから `w/2 + (i × (L − w)) div (n − 1)` にある。n が 1 なら帯の中央に一つ置く。
- **和文の点線**：一辺 `w` の四角い点を、点線と同じ規則で並べる。
- **波線**：太さ `t = w div 4`、振幅 `a = (w − t) div 2` の波を塗る。半周期の数 m は、`L` を `2 × w` で割って四捨五入した値と 1 の大きいほうである。各半周期の山と谷は一つの 3 次ベジエ曲線であり、制御点を半周期の長さ `h` の `h/3` と `2h/3`、中心線から `4a/3` に置く。

PDF では、罫線をすべて塗りで描く。
実線、多重線、破線、和文の点線は塗った矩形で描く。
点線の点は、四つの 3 次ベジエ曲線で書いた円（制御点は中心から半径の 0.5523 倍）で描く。
波線は、3 次ベジエ曲線の閉じた道で描く。
線を引く演算子（`S`）、線の端の形（`J`）、破線のパターン（`d`）は使わない。
ただし、パスに沿って引く線のうち、帯で描かない部分パス（「パスと線のスタイル」の節）は、これらを使って描く（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。

PDF の罫線の色は `color` で決まる。
`color` があれば、罫線をスウォッチの CMYK で DeviceCMYK として塗る。
`color` がなければ色を設定せずに描くので、PDF の既定の塗りの色（DeviceGray の黒）になる。

golem preflight は、罫線の太さとして、線の種類の最も細い部分の太さを検査する（G09018）。
その太さは、実線、破線、点線、和文の点線では `w`、多重線では最も細い線の太さ、波線では `t` である。
罫線の色のスウォッチは、総インキ量の検査（G09015）の対象になる。

### 索引の段組み

`[index]` は、PDF の索引だけを版面と異なる段数で組むための表である（[docs/adr/0025](adr/0025-index-columns.md)）。
`section-headings` は、索引の見出しを入れるかどうかを決める（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `columns` | 1 以上の整数 | 版面の段数（`[page.grid]` の `columns`） | 索引を組む段数 |
| `column-gap` | 寸法 | `[page.grid]` の `column-gap` | 索引の段間。`zw` は版面の文字の大きさを一字とする |
| `section-headings` | 真偽値 | `true` | 索引に見出し（`あ`、`か` など）を入れる。PDF、HTML、EPUB に適用される |

次の値は、その値の位置で G03025 とする（上限は [ADR 0247](adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)）。

- `columns` が、1 以上、2147483647（2 の 31 乗から 1 を引いた数）以下の整数でない
- `column-gap` が寸法として読めないか、負
- `section-headings` が真偽値でない

`[index]` の未知のキーは G03136 とする。
`[index]` の `columns` は、`@index` の位置の今の段組み（「原稿の途中の段組みの切り替え」の節）の段数と比べる（[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md)）。
`[index]` がない本と、`columns` が今の段組みの段数と等しい本は、今の段組みのまま索引を組む。
`@columns` を書かない本では、今の段組みは版面の段組みである。

索引の段の行長は、版面の文字の領域の幅 W を、`columns` の数の段と段間に等しく分けた値であり、sp に切り捨てる。

```
索引の段の行長 = (W − (columns − 1) × column-gap) ÷ columns
W = 版面の段数 × 版面の段の行長 + (版面の段数 − 1) × 版面の段間
```

W に傍注の領域は含めない。
索引のページの傍注の領域は、空のまま残る。
傍注の領域と版面の段組みの組を禁じる G07157 は、索引の段数を数えない。
索引の段の行長は字送りの格子の整数倍にそろえず、行の位置だけを版面の行の格子に置く。

索引の段の行長が版面の文字の大きさの 8 字分に満たない場合は、`[index]` の `columns` の値の位置で G07044 とする。
`golem check` も G07044 を報告する[^check-pdf]。
索引の段数を切り替える位置は、「索引」の節に書く。
索引の切り替えの規則の「版面の段組み」は、`@index` の位置の今の段組みと読み替え、索引の後は `@index` の前の段組みに戻す（[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md)）。

[^check-pdf]: `golem check` は四つのターゲットを検査するので、検査の対象はつねに PDF を含む（[golem-pdf ADR 0010](golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)）。

### 寸法の単位

寸法は、単位を付けた文字列で書く。
ただし、長さを取る欄では TOML の整数 `0` と、文字列の `"0"`、`"-0"` も絶対長のゼロとして読む（[Golem ADR 0345](adr/0345-revise-unitless-zero-in-length-fields.md)）。
アキ量の欄では同じ値をベタとして読む。
文字列の `"+0"`、`"00"`、`"0.0"` と TOML の浮動小数点は、従来のエラーにする。
単位は `mm`、`pt`、`Q`（級）、`H`（歯）、`in`（インチ。1in = 72pt = 25.4mm、[golem-project ADR 0010](golem-project/adr/0010-inch-unit.md)）、`zw`（全角一字分）である。
値の前後の空白は無視する。
数字は ASCII の数字だけで、全角の数字は数字として読まない。
負の値を書ける欄では、先頭に `-` を一つ書き、その直後に数を続ける（`-5mm`）。
`-` と数のあいだに空白を入れた `- 5mm` は、読めない寸法になる（[root ADR 0486](adr/0486-reject-a-space-after-the-minus-of-a-length.md)）。
処理系の内部では、寸法を整数の sp（1pt = 65536sp）に変換する。
変換では、数を正確な有理数で読み、sp に一度だけ、等距離なら偶数の側へ丸める。
絶対長のテストは、正負の半 sp の近くを含む 5 単位の 975 入力を調べる。
Lean のモデルは、正の分母で換算した値に対する符号付きの丸めの距離と、等距離のときの偶奇を証明する（[root ADR 0538](adr/0538-verify-length-and-heading-rounding.md)）。
`zw` は、その位置の文字の大きさが決まってから、同じ規則で sp にする。
単位の比と変換、長さの表記は、golem-length の `Golem.Length` に一つにまとめてある（[docs/adr/0103](adr/0103-single-place-for-unit-conversions.md)、[docs/adr/0114](adr/0114-sp-in-a-length-package.md)）。

処理系が長さを書くときも、等距離なら偶数の側へ丸める。
書き方は、書く先ごとに次のとおりである。

- diagnostic に書く長さは mm で、小数点以下 2 桁にし、末尾の 0 を残し、単位の前に空白を入れない（`0.06mm`、`3.00mm`）。負の値は絶対値を丸めてから `-` を付け、丸めた値が 0 なら符号を付けない。sp に丸める前の正確な長さ（G03029 の `size` の半分など）も、sp を経ずに同じ規則で書く（`Golem.Length` の `mmRationalText`。`mmText` は sp を正確な mm にしてこれで書く）。
- PDF の座標と寸法、HTML と EPUB の CSS の長さは、pt と em（CSS の `rem` を含む）で小数点以下 4 桁までにし、末尾の 0 を書かない（`8.5039pt`、`0.7143em`）。CSS の長さのゼロは単位なしの `0` と書く。

この丸めは、式の言語の `round` と `fixed`（0 から遠い方向への四捨五入）と違う。
式の関数は、書き手が値を決めるためのものなので、書き手の四捨五入の期待に合わせる。
長さの変換と表記は、処理系が測った値を伝えるためのものなので、偏りのない偶数への丸めを使う。

### 組版用の値の名前

`style.toml` の `[values.length]`、`[values.aki]`、`[values.count]` には、長さ、アキ量、行数に名前を付けて書く（[ADR 0346](adr/0346-revise-named-layout-values.md)）。
名前は英小文字で始まり、後には英小文字、数字、`-` を使う。
三つの表を通じて同じ名前を二度登録できない。
単位名とアキ量の組み込み名は、未参照でも宣言できない。
宣言の順序は問わず、右辺から別の宣言を参照できる。

```toml
[values.length]
indent = "1zw"

[values.aki]
half = "二分"

[values.count]
rows = 2
more = "rows + 1"

[paragraph-styles.quote]
indent = "indent"
keep-with-next = "more"
```

長さ、アキ量、行数を取る欄に、対応する種類の名前を引用符付きで書く。
原稿の `@style-def` の同じ欄にも名前を書ける。
`$` を付けた名前は値のエラーになる。
整数の 0 は欄の種類に従って長さのゼロ、ベタ、行数のゼロになり、`zw` は使用する欄の文字サイズで解決する。
参照先にも、欄が要求する正の値や単位などの条件を適用する。
行数の宣言と式は 0 以上 2147483647 以下とし、式は足し算を受け付ける。
`preflight.toml` は組版用の宣言を読まない。

名前の重複は G03254、名前の字面の誤りは G03255、宣言値の誤りは G03256、宣言の循環は G03162、`values` の表の形の誤りは G03163、未定義の参照は G03257、違う種類の参照は G03258 とする。
値の宣言の右辺の名前は使用箇所と同じく扱い、未定義の名前は G03257、種類違いは G03258 を、参照した値（右辺の文字列）の位置に出す（[ADR 0424](adr/0424-fix-the-low-findings-of-the-audit-that-need-an-adr.md)）。
参照先の宣言の値そのものの誤りは、参照先の宣言の値の位置に G03256 を出す。

### 判型と塗り足し

`[page]` の `size` は判型であり、仕上がりの寸法である（[golem-project ADR 0002](golem-project/adr/0002-style-toml.md)、[golem-project ADR 0005](golem-project/adr/0005-page-size-by-dimensions.md)）。
判型は、次の表の名前か、幅と高さの寸法か、パネルの幅の並びと高さで書く。

| 名前 | 幅 × 高さ |
|---|---|
| `"A4"` | 210mm × 297mm |
| `"A5"` | 148mm × 210mm |
| `"A6"` | 105mm × 148mm |
| `"B5"` | 182mm × 257mm |
| `"B6"` | 128mm × 182mm |
| `"四六判"` | 127mm × 188mm |
| `"菊判"` | 150mm × 220mm |
| `"新書判"` | 103mm × 182mm |
| `"mass-market"` | 4.25in × 6.875in（[golem-project ADR 0003](golem-project/adr/0003-mass-market-paperback-size.md)） |

表にない判型は、`size = { width = "148mm", height = "210mm" }` のように、`width` と `height` の二つの欄を持つテーブルで書く。
二つの欄はどちらも必須である。
折る紙では、`width` の代わりに `panels` を書ける（「[パネルと折り](#パネルと折り)」の節）。
単位は `mm`、`pt`、`Q`、`H`、`in` とし、幅と高さで単位が異なってもよい。
判型は文字の大きさに依存しない長さなので、`zw` は使えない。
インチの判型も `in` で書ける（[golem-project ADR 0010](golem-project/adr/0010-inch-unit.md)）。
たとえば 5.5in × 8.5in は `{ width = "5.5in", height = "8.5in" }` であり、`{ width = "396pt", height = "612pt" }` と同じ判型になる。

幅と高さは、組み方向や綴じの方向によらず、ページを正立させたときの横と縦の寸法である。
幅が高さより大きい横長の判型も書ける。
表の名前はどれも縦長の寸法なので、横長にするには寸法で書く。

判型の誤りは、読み込みの段階で G03017 とし、位置は `size` の値の位置とする。
`width`（`panels` を書かないとき）か `height` の欠けは G03152、0 以下か `zw` の寸法は G03153、`size` の表の未知のキーは G03136 とし、位置は同じである（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
誤りにあたるのは、表にない名前（`"148mm x 210mm"` のような文字列を含む）、欄の欠落、未知の欄、寸法として読めない値、`zw`、0 以下の値である。
読み込みで判型が確定するので、`golem check` と、PDF を含まないビルドでも検出する。
ただし、判型を使うのは PDF だけであり、HTML、EPUB、プレーンテキストは判型を読まない。

`[page]` の `bleed` は塗り足し[^bleed]の幅であり、既定は `0mm` である（[golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md)）。
`golem new` の雛形は、日本語で `bleed = "3mm"`、英語で `bleed = "0.125in"` を書く（[golem-pdf ADR 0010](golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)）。
塗り足しは文字の大きさに依存しない長さなので、`zw` で書くとエラー（G03006）とする。

塗り足しがあれば、PDF の MediaBox と BleedBox は、仕上がりの判型の外側に塗り足しの幅だけ広がる。
TrimBox は仕上がりの判型になる。
トンボ[^cropmarks]の有無と形は、`style.toml` ではなく `golem build` の `--marks` で選ぶ（CLI の節を参照）。
塗り足しは `--marks none` でも有効なので、トンボを付けずに塗り足しだけを含めた PDF も作れる。
今は版面の外に描くものがないので、塗り足しの領域は空のままになる。
EPUB と HTML は `bleed` を無視する。

### パネルと折り

カバーや帯のように折る紙では、判型の `size` に、`width` の代わりに `panels` を書ける（[root ADR 0797](adr/0797-draw-fold-marks-from-panel-widths.md)）。
パネル[^panel]とは、折りで区切られた一つの面である。

```toml
[page]
size = { panels = ["80mm", "127mm", "19mm", "127mm", "80mm"], height = "188mm" }
layout = "single"
bleed = "3mm"
```

`panels` は、仕上がりを正立させたときの、左から右へのパネルの幅の配列である。
パネルの数は決めない。
判型の幅は、パネルの幅を一つずつ sp に丸めてから足した和とする。
折りの位置は、隣り合うパネルの境とする。

`panels` は、左右固定モード（`layout = "single"`）でだけ使える。
見開きモードは偶数ページと奇数ページで左右を反転するので、一枚の紙の左からの位置を表せないためである。

`size` の書き誤りは、次の diagnostics とし、位置はどれも `size` の値とする。

| 書き方 | 診断 |
| --- | --- |
| `width` と `panels` の両方を書く | G03144 |
| `panels` があるのに、`layout` が `single` でない（省略を含む） | G03144 |
| `width` も `panels` も無い。`panels` が空である。`height` が無い | G03152 |
| パネルの幅か `height` が、0 以下か `zw` である。パネルは左から何番めかを示す | G03153 |
| `panels` が配列でない。寸法として読めない要素がある | G03017 |

`[page]` の `folds` は、折りの位置を手で決める。
書かなければ、`panels` の境をすべて折りにする。
`panels` も `folds` も無ければ、折りは無い。
`folds` は、どの書き方の判型でも、見開きモードでも使える。

```toml
folds = ["panels", "40mm"]     # 自動の位置に、左から 40 mm の折りを足す
folds = ["80mm", "207mm"]      # 自動をやめ、書いた位置だけにする
folds = []                     # 折りを無くす
```

`folds` は配列で、要素を次の形で書く。
要素の順は、折りの位置を変えない。

| 要素 | 意味 |
| --- | --- |
| `"panels"` | `panels` の境のすべて |
| `"40mm"` | 仕上がりの左端から 40 mm の、縦の折り。`{ x = "40mm" }` と同じ |
| `{ x = "40mm", pages = "odd" }` | 奇数ページだけの、縦の折り |
| `{ y = "30mm" }` | 仕上がりの上端から 30 mm の、横の折り |

表には、`x` と `y` のちょうど一方を書く。
`pages` は `"all"`（既定）、`"odd"`、`"even"` のどれかである。
奇数と偶数は、PDF の中で何枚めのページかで数え、ノンブルの数字とは関係しない。
位置には負の寸法も書ける。
見開きモードでも、`x` はどのページでも仕上がりの物理的な左端から測る。

`folds` の書き誤りは、次の diagnostics とし、位置は誤りのある要素（配列でない値と未知のキーでは、その値とそのキー）とする。

| 書き方 | 診断 |
| --- | --- |
| `x` と `y` を両方書く | G03144 |
| `x` も `y` も無い | G03166 |
| 表に未知のキーがある | G03136 |
| 配列でない。要素が文字列でも表でもない | G03142 |
| 寸法として読めない。`zw` で書く。`pages` が未知の値である | G03006 |

`[page]` の `fold-marks` は、折りトンボの線の形を決める。
文字列なら線種だけを、表なら次の三つを決め、書かなかったものは既定の値にする。
折りトンボの位置と描く条件は、CLI の「[トンボ](#トンボ)」の節にある。

```toml
fold-marks = "dashed"
fold-marks = { line = "dashed", length = "5mm", weight = "0.05mm" }
```

| キー | 値 | 既定 |
| --- | --- | --- |
| `line` | `"solid"` は実線。`"dashed"` は 1 mm の線と 0.5 mm の空きの繰り返しで、長さの端で切る。`"none"` は描かない | `"solid"` |
| `length` | 0 より大きく、13 mm 以下 | `"4mm"` |
| `weight` | 0 より大きく、2 mm 以下 | `"0.25pt"` |

範囲の外の値は G03143、`zw`、寸法として読めない値、未知の線種は G03006、未知のキーは G03136、文字列でも表でもない値は G03142 とする。

`panels` の要素と、`folds` の要素に書く文字列には、`[values.length]` の名前を書けない。
`folds` の表の `x` と `y`、`fold-marks` の `length` と `weight` には書ける。

出版の設定の `trim` は `width` と `height` だけをとり、`size` の全体を置き換える。
そのため、`trim` を使うビルドでは `panels` が消え、`folds` と `fold-marks` は残る。
ゲラは判型をゲラの用紙に置き換えるので、折りを持たない。
EPUB と HTML は、`panels`、`folds`、`fold-marks` を読み込みで検査するだけで、出力には使わない。

### 隠しノンブル

`[hidden-folio]` は隠しノンブル[^hiddenfolio]の設定である（[golem-driver ADR 0021](golem-driver/adr/0021-hidden-folios.md)）。
隠しノンブルは入稿用の PDF にだけ入れる。
つまり、`--marks japanese` か `--marks western` でトンボを付けた PDF に入れ、`--marks none`（既定）の PDF には入れない。
トンボのない PDF は画面で読むために使われ、仕上がりの線の内側にある数字がノドの側に見えてしまうからである。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `enabled` | 真偽値 | 見開きモードは `true`、左右固定モードは `false` | トンボを付けた PDF に隠しノンブルを入れるか |
| `pages` | `"unnumbered"` か `"all"` | `"unnumbered"` | 入れるページ |
| `size` | 寸法（`mm`、`pt`、`Q`、`H`、`in`） | 文字スタイルのサイズ、未指定なら `"6pt"` | 数字の大きさ |
| `gutter` | 寸法（`mm`、`pt`、`Q`、`H`、`in`） | `"1.5mm"` | ノドの仕上がりの線から、数字の列の中心線までの距離 |
| `character-style` | 文字スタイル名 | なし | 隠しノンブルの書体と色 |

隠しノンブルの `character-style` には文字スタイル名を指定する（[Golem ADR 0365](adr/0365-hidden-folio-style.md)）。
書体と色を隠しノンブルに適用する。
明示した `size` が文字スタイルのサイズより優先し、両方にサイズがなければ既定の 6pt を使う。
G03029 と G07050 の重なりの判定にも、この優先順位を適用したサイズを使う。

見開きモードで `[hidden-folio]` を書かない本は、すべてのキーが既定の値になり、トンボを付けた PDF には隠しノンブルが入る。
中綴じの本ではノドが見開きの中央に見えるので、`enabled = false` を書く。
左右固定モードでは隠しノンブルを描かず、`enabled = true` はトンボの有無によらず G03144 とする（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
明示した `false` は許し、ほかの値の型と範囲はモードによらず検査する。

`[hidden-folio]` の値の誤りは、`style.toml` を読むときに報告する。
`size` と `gutter` は文字の大きさに依存しない長さなので、`zw` で書くとエラー（G03006）とする。
寸法として読めない値と、`pages` の表にない値も G03006 とする。
0 以下の値は G03143、文字列でない値は G03142、未知のキーは G03136 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`gutter` が `size` の半分より小さい場合は、数字の列がノドの仕上がりの線を越えるので、エラー（G03029）とする（[golem-driver ADR 0041](golem-driver/adr/0041-hidden-folio-overlap-check-by-size.md)）。

G03029 は、`style.toml` をスキーマのとおりに読めた後の検査であり、`enabled`、`--marks`、ターゲットによらず検査する。
位置は `gutter` の値であり、`gutter` を書かず `size` だけを書いた場合は `size` の値である。
メッセージは、`gutter`、`size`、その半分を mm で示し、検査を通る `gutter` の下限と `size` の上限を 0.01mm の単位で示す。

隠しノンブルを入れるページは `pages` で決まる。
`pages = "unnumbered"` では、ノンブルを描かないページに入れる。
ノンブルを描かないページとは、白ページ、マスターページがないページ（マスターページを一つも定義しない本のすべてのページ）、マスターページが `folio` を持たないページである。
`folio` の `position` が `"frame"` のときは、全面の図版が覆うページと、その面の `markup` に `[folio]` が無いページも、ノンブルを描かないページである（[root ADR 0809](adr/0809-place-folios-and-running-heads-in-master-frames.md)）。
ノンブルを描くページは一つの関数（`pagesWithFolio`）で決め、隠しノンブルと、ノンブルの書式の検査（G07106）がそれを使う。
版面を基準に置くノンブルの描画は、その中の `drawsFolio` を使う。
`pages = "all"` では、すべてのページに入れる。

隠しノンブルの数字は、ページの通し番号を算用数字（ASCII の `0` から `9`）で書いたものである。
ノンブルの書式（`folio` の `format`）は使わず、縦組みの本でも算用数字とする。
隠しノンブルは前付けと本文を通して数えた番号であり、セクションの表記と番号（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）によらない。
たとえば、前付けを `lower-roman` にして本文を `start = 1` から数え直した本でも、本文の最初のページの隠しノンブルは、前付けのページ数に 1 を足した数になる。
製本で確かめるのは、ページの物理的な順だからである。

数字は、縦の列にしてノドの側に置く。
数字は二桁以上でも一字ずつ天から地へ縦に並べ、各字は正立させ、字の送りは `size` とする。
列の中心線は、ノドの側の仕上がりの線から `gutter` の距離に置く。
ノドの側は、綴じの方向とページの偶奇から決める。
各字は、字の送りの幅をこの中心線にそろえて置く。
列の全体（字の数 × `size`）の中央は、仕上がりの判型の高さの中央にそろえる。
位置は仕上がりの判型（TrimBox）に対して決まり、塗り足しとトンボがあれば、ページの内容とともに移して描く。

数字の書体は本文の役割の欧文のフォントとし、欧文のフォントがなければ和文のフォントとする。
色は本文の文字と同じ黒とし、黒ベタの上での白抜きは行わない。
隠しノンブルは、ページのほかのもの（本文、図版、罫、柱、ノンブル）の後に描く。
行の格子の外に描くので、改ページに影響しない。
隠しノンブルの有無と位置は、`style.toml`、`--marks`、収束した最終回のページの列だけで決まる。

数字の列の左右の範囲（中心線から `size` の半分ずつ）が、そのページの版面か傍注の領域に左右の方向で重なる場合は、エラー（G07050）とする。
G07050 と G03029 は、どちらも数字の列の幅を `size`（中心線から `size` の半分ずつ）として測る（[golem-driver ADR 0041](golem-driver/adr/0041-hidden-folio-overlap-check-by-size.md)）。
`pageGeometry` はフォントを読まないので、字の送りを使わない。
数字の送りが 1em を超える書体は通常ないので、この幅は実際の数字の幅より広く、検査は厳しい側に倒れる。
厳しい側に倒れても困らない。
ノドの余白が数ミリしかない判型の設定は、隠しノンブルが本文に重なるか、本文がノドに綴じ込まれる設定であり、どちらにしても入稿できないからである。

G07050 は `pageGeometry` で検査し、位置は `style.toml` の先頭とする。
`enabled = false` の場合と、トンボを付けない PDF の場合は検査しない。
`golem check` は、`--marks` に `japanese` か `western` を渡したときだけ G07050 を検査する。
HTML、EPUB、プレーンテキストはページを持たないので、`[hidden-folio]` を読み飛ばす。

### 引用符の既定（`[quotes]`）

`[quotes]` は、インラインのコマンド `[q]` が引数なしで置く引用符を、言語ごとに決める（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)、「原稿の中の言語」の「引用符（`[q]`）」の節）。
キーは `ja` や `fr` のような主の副タグ（「区間の言語の決め方」の節）であり、値は引用符の文字列の配列である。
配列の各要素は開きと閉じの二つの書記素からなる文字列で、外側の深さ（0）から順に並べる。

```toml
[quotes]
ja = ["「」", "『』"]
fr = ["«»", "“”"]
```

`[quotes]` に書いた言語はその配列を使い、書いていない言語は組み込みの表（`ja` は `「」`、`『』`、ほかの言語は `“”`、`‘’`）を使う。
キーは英小文字にして持ち、表を引く主言語も英小文字にする。
`[quotes]` が表でない、キーが副タグを含むか言語のタグとして読めない、値が配列でないか空の配列である、配列に文字列でない値か書記素がちょうど二つでない文字列がある、のどれかは G03164 とし、`style.toml` を読まない。

TOML は大文字と小文字を区別するので、`ja` と `JA` は別のキーとして読める。
しかし、英小文字にすると同じになるキーが二つ以上あれば、一方の配列が使われないので、G03165 とし、`style.toml` を読まない（[root ADR 0634](adr/0634-reject-quotes-keys-that-differ-only-in-case.md)）。
位置は、`style.toml` の中で後に書かれたキーである。
三つ以上が同じになるときは、二つ目以降のキーごとに一件ずつ報告する。
メッセージには、そのキーと、同じになるキーのうち最初に書かれたキーを書く。
G03165 は、同じ `style.toml` の値の検査のエラー（G03164 など）があれば、それと一緒に、ファイルの中の位置の順に報告する。
大文字のキーを一つだけ書くことはエラーではなく、`JA` だけの `[quotes]` は `ja` の配列として読む。
言語のタグとして読めないキーと、`ja-JP` のように副タグを含むキーは G03164 であり、G03165 の比べる対象に含めない。
値が誤っているキーは比べる対象に含める。

### 未知のキーとスキーマ

`style.toml` の未知のキーはエラーとする。
綴りを誤った設定が黙って無視されると、その誤りは出力の見た目の劣化としてしか現れないためである。
同じ理由で、見出しの `font` が `[fonts]` にない役割を指す場合もエラー（G03008）とする（[golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)）。

どのキーが未知かは、キーと列挙の値をデータとして書いたスキーマで決める（[docs/adr/0169](adr/0169-lsp-completion-in-style-and-preflight-toml.md)）。
スキーマは、LSP の補完の候補にも使う。
値の誤りと未知のキーが同じファイルにあれば、両方を報告し、ファイルの中の位置の順に並べる。

### 参照するファイルの検査

`style.toml` が指すファイル（`[fonts]` のフォントとそのライセンスの文書と、`[color]` の `intent` の ICC プロファイル）の存在は、`style.toml` を読むときには検査しない。
ファイルの存在は、そのファイルを使うターゲットのビルドと `golem check` でだけ検査する（[golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)）。
パスがプロジェクトの外を指すかは、どのターゲットのビルドと `golem check` でも検査する（下の G03279）。
LSP と `golem lint` はファイルを検査しないので、フォントを置く前でも原稿の diagnostics を出す。

PDF は、ファイルの欠けを次のエラーとし、PDF を書かない。

- 使う役割のフォントのファイルがなければ G08002 とする。
- ICC プロファイルがなければ G08006 とする。

ファイルの欠けとは別に、`[fonts]` に役割が一つもないか、本文の役割に `ja` も `latin` もなければ、PDF は G08007 のエラーとし、レイアウトに進まない（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。
G08007 は設定の欠けであり、ファイルを置いても直らないので、G08002 と分ける。

`fonts = "embed"` の HTML と EPUB は、欠けたフォントを同梱せず、`@font-face` も書かずに出力し、G03010 を報告する。
既定の `fonts = "generic"` の HTML と EPUB は、フォントを同梱しないので、ファイルの有無を調べない（「HTML と EPUB のフォント」、[ADR 0423](adr/0423-generic-font-families-for-html-and-epub.md)）。
ブラウザーは `font-family` の並びの残りで組むので、出力は読める。
G03010 は dev のプロファイルでは警告、prod のプロファイルではエラーであり、prod では HTML と EPUB を書かない。
プレーンテキストはファイルの欠けを検査しない。

パスがプロジェクトの外を指すときは、欠けとは別の原因として、どのターゲットでも、どのプロファイルでも G03279 のエラーとする（[ADR 0421](adr/0421-epub-determinism-per-version-and-fonts-outside-the-project.md)）。
プロジェクトの外とは、絶対パス、URL、プロジェクトルートの外に出るパス、プロジェクトの外のファイルを指すシンボリックリンクである。
先のファイルがないシンボリックリンクは、ないファイルとして扱う。
`[fonts]` のフォントは、PDF が使わない役割のものも検査する。
`[fonts]` の `ja-license`、`latin-license`、`ipa-license` のパスも、プロジェクトの外を指すかを、フォントを同梱しない出力を含め、どの出力でも検査する（[root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)）。
`intent` は、PDF を組まないビルドでも検査する。
G03279 があれば、どのターゲットも書かない。
プロジェクトの外のフォントは、別のマシンで同じ本を組めない原因になるので、HTML と EPUB でも、そのフォントを除いて出力することはせず、ビルドを止める。
G03279 を出したパスには、G08002、G08006、G03010、G03283 を出さない。

diagnostic の位置は `style.toml` の先頭とし、同じコードと同じパスの diagnostic は一つだけ出す。

### 文字スタイルと段落スタイル

文字の見た目は文字スタイル（`[character-styles.<名前>]`）に、段落の見た目は段落スタイル（`[paragraph-styles.<名前>]`）にまとめる（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)）。
考え方は Adobe InDesign の文字スタイルと段落スタイルに合わせる。
スタイルは、`based-on` で別のスタイルを引き継ぐ。
スタイルの定義は、`based-on` をたどった鎖の根から順に、子のキーが親のキーを上書きして決める。
スタイルの名前は、英小文字で始まり、英小文字、数字、`-` だけからなる。

文字スタイルのキーは次のとおりである。

- `based-on`
- `font`（フォントの役割）
- `size`
- `color`（スウォッチの名前）
- `synthetic-bold`、`synthetic-italic`
- `features`（「OpenType の機能」）
- `position`（「上付きと下付き」）
- `underline` と `strikethrough`（「下線と打ち消し線」）
- `no-break`（真偽値）
- 文字の送りの四つのキー（「文字の送り」）
- `punctuation-width`（「約物の字形」）
- `box`、`inner-tracking`、`box-width`（「正規表現スタイルの箱」）

コードの文字スタイルは、本文の中のコードの背景と余白のキー `background` と `padding` と、改行の印のキー `wrap-mark` も持つ（「本文の中のコード」）。

`font` の役割は、役割が持つ側（和文か欧文）の文字だけをその役割で組む。
役割が持たない側の文字は、外側の書体のまま組む。
文字スタイルの `size` は、PDF でその文字を組む大きさになり、`zw` は外側の文字の大きさを一字とする。

`synthetic-bold` が真なら、`font` の役割が持たない側の文字を合成の太字（輪郭を線で太らせる）にし、`font` がなければ両側を太らせる。
PDF の合成の太字の線の幅は、和文で文字の大きさの 1/80、欧文で 1/60 とする（[golem-driver ADR 0012](golem-driver/adr/0012-synthetic-bold-weight.md)）。
和文は画が多くすきまが狭いので、欧文と同じ幅ではふところが埋まるためである。
太字らしい太さが要る場合は、`[character-styles.bold]` の `font` で太字の書体を指定する。

`synthetic-italic` も、同じ規則で合成の斜体（字形を傾ける）をかける。
和文の書体は一般に斜体を持たないので、和文の斜体は字形がゆがむ。
それでも傾けるのは、強調が黙って消えることを避けるためである。

`no-break` が真の文字は改行しない範囲になり、その中では行を分けない（「行分割」の節、[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
文字スタイルを入れ子にしたときは、どれか一つの `no-break` が真なら真である。

段落スタイルのキーは次のとおりである。

| キー | 意味 |
| --- | --- |
| `based-on` | 引き継ぐスタイル。書かなければ `body` |
| `font`、`size` | 書体の役割と文字の大きさ |
| `line-breaks` | `"join"` か `"keep"` |
| `line-number-interval` | 韻文の原稿行番号を付ける間隔。1 以上の整数、省略時は付けない（「韻文の原稿行番号」） |
| `line-pitch` | `"auto"`（版面の行送り）か正の寸法。自由な配置の通常の段落に使う（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)） |
| `space-between` | 同じ段落スタイルの段落が続くときの追加のアキ。0 以上の整数行か、自由な配置では 0 以上の寸法 |
| `space-before`、`space-after` | 段落の前と後の追加のアキ。0 以上の整数行か、自由な配置では 0 以上の寸法 |
| `align` | 行揃え（「行揃え」） |
| `indent`、`first-line-indent`、`end-indent` | 字下げ（「字下げ」） |
| `aki-set` | アキ量のセットの名前 |
| `kerning`、`tracking`、`proportional-metrics`、`baseline-shift`、`punctuation-width`、`features` | 文字スタイルと同じキー |
| `rule-before`、`rule-after` | 段落の前と後に引く罫線（「段落の罫線」） |
| `keep-with-next`、`keep-all-lines`、`keep-first-lines`、`keep-last-lines`、`page-break` | 段落の分け方（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)） |
| `background`、`padding`、`border`、`border-width`、`border-style`、`border-sides`、`border-radius` | 段落の囲み（[ADR 0271](adr/0271-paragraph-backgrounds-and-borders.md)） |
| `line-adjustment`、`stretch-limit` | 行の調整（[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)、「行分割」の節） |
| `shrink-order`、`stretch-order` | 行の調整の順（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)、「行分割」の節） |
| `regex-styles` | 正規表現スタイル（「正規表現スタイル」） |
| `next-style`、`initial-style` | 次の段落の段落スタイルと、段落の先頭の一字の文字スタイル（「次の段落スタイルと先頭の文字スタイル」、[ADR 0374](adr/0374-paragraph-style-controls.md)） |
| `opening-indent` | 始め括弧類で始まる段落の字下げ。`"normal"`、`"half"`、`"tight"` のどれかで、`body` の既定は `"tight"`（「字下げ」、[ADR 0374](adr/0374-paragraph-style-controls.md)、[root ADR 0788](adr/0788-set-opening-brackets-half-an-em-down-by-default.md)） |
| `fit-characters` | 一行の段落を組む幅の字数。0 より大きい整数（「字取り」、[root ADR 0466](adr/0466-fit-characters.md)） |
| `drop-lines` | ドロップキャップの行数。0 より大きい整数（「ドロップキャップ」、[root ADR 0465](adr/0465-drop-caps.md)） |
| `drop-gap` | ドロップキャップの字と本文のあいだの空き。0 以上の寸法で、既定は 0（「ドロップキャップ」、[root ADR 0465](adr/0465-drop-caps.md)） |
| `number-title-separator` | 番号と題のあいだの区切りの文字列。段落スタイル `caption` のものを、図版、コードブロック、表のキャプションに使う（「見出しの属性と番号」の節、[Golem ADR 0372](adr/0372-number-title-separator.md)） |
| `title-format` | 番号のあるキャプションの題の書式。段落スタイル `caption` のものを、図版、コードブロック、表のキャプションに使う（「見出しの属性と番号」の節、[root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)） |

段落スタイルの `size` の `zw` は版面の文字の大きさを一字とし、版面の文字の大きさを超える値はエラー（G03011）とする。
`[page.grid]` の `alignment` は、既定の `"grid"`（格子への配置）か `"free"`（自由な配置）であり、文書全体に適用する（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
格子への配置では、段落の `line-pitch` は `"auto"`、段落間隔は整数行だけを使い、継承後に寸法が残れば G03144 とする。
自由な配置では、通常の段落の `line-pitch` と段落間隔を寸法で指定できる。
`zw` はその段落の文字の大きさを基準とし、整数の段落間隔は版面の行送りを一行として換算する。
行送りは内部単位 sp に丸めた後も正でなければならず、0 以下の行送りは G03143 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

自由な配置で、行送りが、その行送りで組む文字の大きさより小さいと、行の字面が重なるので、警告（G03308）を出す（[root ADR 0489](adr/0489-warn-when-a-line-pitch-is-smaller-than-the-size.md)）。
段落スタイルでは、sp にした行送りが、sp にしたその段落スタイルの文字の大きさより小さいときに出す。
見出しの階層では、結び付けた段落スタイルの sp にした行送りが、sp にした `[headings.<階層>]` の文字の大きさより小さいときに出す。
どちらも組版で使う値で比べ、`"auto"` は版面の行送りに、`zw` はその文字の大きさに換算し、継承した値も含める。
本文で使わない段落スタイルと見出しの階層でも、当たるものごとに一つ出す。
格子への配置、`[page.grid]` が無い入力、G03143 か G03144 になる行送り、`line-pitch` を書いた段落スタイルが継承の鎖に無い入力では出さない。
位置は、継承の鎖で `line-pitch` を書いた最も近い段落スタイルの `line-pitch` である。
警告を出しても、出力は変えない。

通常の段落には、リスト項目、定義リストの説明、Emet やプラグインが返した段落も含む。
実際のキャプション、注、表のセル、コード内部と、目次や索引などの専用の生成行には、段落の `line-pitch` を適用しない。
見出しには、`paragraph-style` で結び付けた段落スタイルの値を適用する（「見出しの体裁」の節、[root ADR 0468](adr/0468-paragraph-styles-for-headings-and-lists.md)）。
`caption`、`sidenote`、`table` のスタイルを通常の段落に付けた場合は適用する。
`code` の定義には `line-pitch` を書けない。
寸法の段落間隔は、既存の整数指定が適用される通常の段落と独立した生成行に使う。
部品の内部で適用する間隔を寸法で解決した場合は、使用箇所で G03144 とし、整数行を指定するよう案内する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

自由な配置では、本文行ごとに行送りと同じ長さの行ボックスを順に置き、その中心に文字の仮想ボディの中心を合わせる。
同じスタイルの段落間には `space-between`、異なるスタイルの境界には前の `space-after` と後の `space-before` を実寸に直して大きい方を入れる。
前後のアキは足さず、段の先頭と分割した段落の続きの先頭では落とす。
`line-breaks = "keep"` の原稿の行分けの間にも同じ段落の行送りを使い、`space-between` は入れない。

自由な配置でも版面の寸法は変えず、段の長さは版面の行数を L、行送りを P、文字の大きさを F として `(L - 1) × P + F` である。
行ボックス、段落間隔、脚注の予約量を整数 sp で数え、ちょうど収まる行は同じ段へ置く。
`"auto"` でも、自由な配置と格子への配置で収まる行数が同じになるとは限らない。
一行が空の段に収まらない場合は G07129、本文の最小のまとまりと脚注の最小のまとまりが収まらない場合は G07130、図版の配置に使える一行分の領域がない場合は G07131 とする。

HTML と EPUB では自由な配置の行送りと追加のアキを絶対単位の CSS に変換し、本文の既定の margin と重ねない。
ブラウザーの改行とページ分割が PDF と一致することは要求しない。
プレーンテキストは寸法を反映せず、従来の段落区切りを保つ。

#### 文字の送り

文字スタイルと段落スタイルは、文字の送りを決める次の四つのキーも持つ（[docs/adr/0020](adr/0020-indesign-character-features.md)）。
InDesign ではこれらは文字の属性であり、文字スタイルと段落スタイルの両方が持つので、Golem もそれに合わせる。
`body` はすべての段落スタイルの根なので、`[paragraph-styles.body]` に書けば本の全体の既定になる。
文字スタイルが書かないキーは、外側の値を引き継ぐ。

| キー | 型 | `body` の既定 | 意味 |
|---|---|---|---|
| `kerning` | `"metrics"`、`"japanese-equal-width"`、`"none"` | `"metrics"` | カーニングの方式 |
| `tracking` | 整数 | 0 | 文字ごとに足す空き。単位は文字の大きさの 1/1000。-1000 から 10000 まで |
| `proportional-metrics` | 真偽値 | `false` | 和文に `palt`（縦組みでは `vpal`）を適用する |
| `baseline-shift` | 符号付きの寸法 | `"0pt"` | 文字を、横組みでは上へ、縦組みでは右へずらす量。`zw` はその文字の大きさで数える |

カーニングの方式の意味は次のとおりである。

| 方式 | 欧文 | 和文 |
|---|---|---|
| `metrics` | フォントのペアカーニング | フォントのペアカーニング |
| `japanese-equal-width` | フォントのペアカーニング | カーニングをかけず、`palt` と `vpal` を止める |
| `none` | カーニングをかけない | カーニングをかけない |

`japanese-equal-width` は、和文の送りを字送りの格子にそろえたい本文のための方式である。
役割の `features` に `palt` があっても、`proportional-metrics` が真でも、和文を全角の送りで組む。
既定の `metrics` は和文にもペアカーニングをかけるので、和文のフォントがカーニングの情報を持つと、和文の送りが字送りの格子からずれる行が出る。
格子にそろえたい本は、`[paragraph-styles.body] kerning = "japanese-equal-width"` と書く。

`kerning = "optical"`（オプティカルカーニング）は今は実装していないので、エラー（G03021）とする（予定は [docs/roadmap.md](roadmap.md)）。
`tracking` の範囲の外の値、寸法として読めない `baseline-shift` など、四つのキーの値の誤りも G03021 とする。

PDF では、四つのキーを次のように扱う。

- 欧文のペアカーニングは、語の中にだけかかる。語間の空白をまたぐペアと、明示のハイフンで分けた部分のあいだのペアにはかからない。
- 和文のペアカーニングは、同じ見た目の和文の一字どうしで、どちらも約物（始め括弧類、終わり括弧類、句点類、読点類、中点類）でも分離禁止文字（`—`、`―`、`…`、`‥`、`〳`、`〴`、`〵`）でもない組にかける（[golem-driver ADR 0020](golem-driver/adr/0020-glyph-positioning-and-dash-kerning.md)、`―` は [golem-layout ADR 0016](golem-layout/adr/0016-ellipsis-before-full-stop.md)）。約物と分離禁止文字の前後の空きは JLReq の規則で決めるためである。二倍ダッシュ（`——`）や三点リーダーの並びの間も詰めない。欧文の語の中の `—` は語の全体でシェイピングするので、この規則の外にある。行末に来た字では、次の字とのカーニングを数えない。
- ペアの一方が別の見た目（別の文字スタイルなど）のときは、カーニングしない。
- 縦組みの段落の和文は、縦書きの方向でシェイピングして送りを測るので、`vpal` と `vkrn` が送りに入る。縦組みの中で回転して組む欧文は、横書きの方向で測る。
- トラッキングは、和文の一字、欧文の語の各文字（Unicode のスカラー値の数）、語間の空白に足す。二倍ダッシュの箱には、箱の後ろに一度だけ足す（[docs/adr/0172](adr/0172-continuous-double-dashes.md)）。ルビと縦中横は、それぞれを外から見て一つの箱として、箱の後ろに一度だけ足す（[ADR 0370](adr/0370-tracking-inline-boxes.md)）。ふつうの字も一つの箱として数えるので、ルビや縦中横の箱とその前後のふつうの字のあいだにも、一度だけ足す（[ADR 0414](adr/0414-record-what-the-implementations-of-adr-0370-and-0395-decided.md)）。トラッキングをかけた行の中で、ルビや縦中横の前後だけ字間が詰まらないようにするためである。トラッキングの値が異なるルビと縦中横の箱が隣り合うときは、先の箱の値を足す。外側のトラッキングは、親文字の間、読みの間、縦中横の中の字の間には足さない。箱の中の字の間には、外側のトラッキングとは別の値を足す（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。親文字の間には `[composition.ruby]` の `base-tracking` を、読みの間には `reading-style` の文字スタイルの `tracking`（書かなければ 0）を、縦中横の中の字の間には `[composition.tate-chu-yoko]` の `tracking` を足す。どれも隣り合う二字のあいだに足し、箱の中の最後の字の後ろには足さない。行末に来た箱の後ろにも足さない。注の印には、印の文字スタイルのトラッキングを、印の最後の字の後を除いて足す（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。行の最後の文字の後ろの空きは、行分割の幅にも描画にも入れない。版面の端をそろえることを優先するためである。
- 既定では、プロポーショナルメトリクスを JLReq の規則で前後の空きを決める約物（始め括弧類、終わり括弧類、句点類、読点類、中点類）には適用しない（[docs/adr/0053](adr/0053-no-palt-on-jlreq-punctuation.md)）。これらの約物の幅は全角を前提に空きを決めるためである。中点類には `・` のほかに `：` と `；` が入る。区切り約物（`？`、`！`）、ハイフン類、分離禁止文字、長音記号は除かない。フォントの役割の `punctuation-proportional` で、約物への適用を許せる（「フォント」の節の「役割と OpenType の機能」）。
- ベースラインシフトは、行分割にも行送りにも影響しない。縦組みで回転して組む欧文も、行の方向に直交する向き（右）にずらす。ルビと圏点は、親文字と同じ量だけずらす。
- 描画では、sofel が返す配置のずらし（GPOS の `XPlacement` と `YPlacement`）だけグリフを動かす（[golem-driver ADR 0020](golem-driver/adr/0020-glyph-positioning-and-dash-kerning.md)）。`palt` と `vpal` で縮めた箱の中で、字は正しい側に寄る。縦書きの方向のシェイピングでは、シェイピングでずらしから引く縦組みの原点を足し戻す。伸縮した行の欧文では、x のずらしにも水平比率をかける。ずらしは送りを変えないので、行分割と改ページは変わらない。

HTML と EPUB では、`cs-名前` と `ps-名前` の CSS に次のように書く。
値が `body` の既定と同じキーは書かない。

| キー | CSS |
|---|---|
| `kerning = "metrics"` | `font-kerning: normal` |
| `kerning = "japanese-equal-width"` | `font-kerning: normal` |
| `kerning = "none"` | `font-kerning: none` |
| `tracking` | `letter-spacing: 0.05em`（`tracking` ÷ 1000） |
| `proportional-metrics = true` | `font-feature-settings: "palt" 1`（縦組みの本では `"vpal" 1`） |
| `baseline-shift` | `vertical-align` に長さを書く。`zw` は `em`、絶対の寸法は `pt` |

HTML と EPUB の組み方は、CSS で書けないところで PDF と違う。

- CSS の `font-feature-settings` は字の種類で当て分けられないので、HTML と EPUB では `palt` と `vpal` が約物にも当たる（[docs/adr/0053](adr/0053-no-palt-on-jlreq-punctuation.md)）。
- CSS では、和文と欧文で別のカーニングを指定できない。`japanese-equal-width` は、欧文のカーニングを保つことを優先して `font-kerning: normal` とし、和文のカーニングは閲覧環境の既定に任せる。
- `letter-spacing` は行の最後の文字の後ろにも空きを足すが、PDF との差として受け入れる。
- ルビの読みと縦中横は、外側の `letter-spacing` を受け継がない（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。本のどこかのスタイルが 0 でない `tracking` を書くとき、`rt` に `letter-spacing: 0` を書く。`span.tcy` には、`[composition.tate-chu-yoko]` の `tracking` が 0 でないとき、または本のどこかのスタイルが 0 でない `tracking` を書くときに、その値を `letter-spacing` に書く。読みの字間は、`reading-style` の文字スタイルの `tracking` を `ruby > rt` の規則に書いて決める。`base-tracking` が 0 でないときは、セグメントごとの親文字を `span.ruby-base` に包み、その `letter-spacing` に書く。
- モノルビの `ruby` の要素はセグメントごとに分かれるので、セグメントをまたぐ親文字の字間は CSS で作れない。この差は PDF との差として受け入れる。
- `base-tracking` が 0 のときは親文字を `span` に包まないので、親文字の字の間には外側の `letter-spacing` が入る。この差も PDF との差として受け入れる。

プレーンテキストは、どのキーも使わない。

#### 二文字の間の手動カーニング

原稿の `[kern 量]` は、指定した位置のペアカーニングを手動の量に置き換える（[root ADR 0551](adr/0551-set-inline-pair-kerning.md)）。
量は正負を指定できる `zw` の十進数か単位のない `0` である。
命令の位置の文字サイズを 1 zw として、組版の寸法へ一度だけ丸める。
位置引数を一つ取り、散文スロットを取らない（G02340）。
キーワード引数ごとに G02339 を出す。

対象は同じ段落で隣り合う二つの拡張書記素クラスタ（Unicode 17.0.0）である。
命令を除いた文字列で境界を判定する。
前後の文字の書体、サイズ、色、文字スタイルは異なってもよい。
段落や明示の改行の前後、空白や `[aki]`、ルビ、縦中横、注の印などに接する位置、ルビの内部、拡張書記素クラスタの途中は G02341 になる。
一つの境界への二つ目以降の指定も G02341 になり、最初の指定を使う。
命令の形が不正なときは境界のエラーを重ねない。
コード中の `[kern 量]` はそのまま文字列として出力する。

印刷用と画面用の PDF では、指定した境界で欧文のシェイピングを分け、和文のペアカーニングを止める。
トラッキング、約物の処理、和欧間のアキは既存の規則に従って別に計測する。
調整量を含む送りを行分割と描画に使い、対象の二文字を同じ行に置く。
両端揃えで調整量は伸縮させない。
正の量は行の進行方向に字間を広げ、負の量は詰める。
調整後の次のクラスタへの送りが 0 未満になるときは、命令の位置に G07152 を出し、調整を使わない。

PDF のテキスト層と HTML、EPUB、プレーンテキストには、命令を除いた文字列を残す。
HTML、EPUB、プレーンテキストでは、命令による送りを表さない。

#### PDF の文字のアウトライン化

`[outline: 本文]` は、PDF と閲覧用 PDF でスロットの文字を輪郭のパスとして描く。
引数は取らず、スロットを一つ取る。
入れ子にした場合も、グリフを一度だけ変換する。 [root ADR 0588](adr/0588-outline-inline-text-in-pdf.md)

パスはシェイピング済みのグリフから取得し、元の配置、変形、色を使う。
複数の輪郭は非ゼロ巻き数規則でまとめて塗る。
パスに変換したグリフは、元のフォントを使うほかの文字のために必要な場合だけ、埋め込むサブセットに含める。
アウトライン化した範囲には、原稿の文字を検索とコピーに使うテキスト層を付ける。
HTML、EPUB、プレーンテキストではスロットを通常の本文として出力する。

カラーグリフやビットマップグリフの表示を単色のパスで再現できない場合は、命令の位置に G08128 を出し、命令を外したときと同じ描画を使う。
その描画は、カラーで描けるグリフではカラーの描画（「PDF のカラーグリフ」の節）であり、そのほかのグリフでは通常の文字の描画である。
ペイントや画像を読めないカラーグリフも、命令の中でパスにせず、通常の文字として描き、G08128 に加えて G08129 または G08131 を出す。
同じ範囲のほかのグリフは、パスに変換する。
輪郭を読み取れない場合は G08127 を出して、対象の PDF を更新しない（[root ADR 0598](adr/0598-warn-and-preserve-non-outline-glyphs.md)、[root ADR 0600](adr/0600-give-the-non-outline-glyph-warning-its-own-code.md)）。

#### 原稿中の字形とフォント機能

四つの命令はコロンに続く散文スロットを一つ取り、指定はその範囲にかかる。
範囲の境界は拡張書記素クラスタの途中には置けない。 [root ADR 0582](adr/0582-inline-glyph-and-font-controls.md)

| 記法 | 指定 |
| --- | --- |
| `[ivs "U+E0100": 葛]` | 一つの基底文字に指定の Unicode 異体字セレクタを付ける |
| `[cid 1234 font="body" collection="Adobe-Japan1": 葛]` | 指定書体の CID 1234 を描き、抽出や Web ではスロットの文字を使う |
| `[ot-features "smcp,-liga": office]` | スモールキャップを有効にし、標準の合字を止める |
| `[font-axes instance="Semibold" axes="wght=650,opsz=12": Example]` | 可変フォントのインスタンスを選び、二つの軸の値を重ねる |

`ivs` のセレクタは `U+FE00`–`U+FE0F` または `U+E0100`–`U+E01EF` である。
PDF は選ばれた書体の `cmap` format 14 で組を確認し、抽出には基底文字を残す。
プレーンテキストは、基底文字とセレクタを出す。

`cid` は 1 から 65535 の番号、明示したフォントの役割、その書体の CID 集合を取る。
PDF では明示した役割からフェイスを選び、CID キーの CFF にある指定の字形を使う。
字形を選ぶときは前後のシェイピングを分け、縦組みでも字形を置換しない。
PDF の抽出、HTML、EPUB とプレーンテキストは、原稿に書いたスロットの文字を使う。

`ot-features` はコンマで区切った機能指定を取る。
`salt=2` や `cv01=2` は代替字形、`ss03,ss07` は二つのスタイルセット、`swsh=2` はスウォッシュを選ぶ。
フォントの役割とスタイルの指定を引き継ぎ、内側では同じタグだけを上書きする。
`font-axes` は `instance` または `axes` を取る。
軸は四文字のタグと十進数を等号で結び、コンマで区切る。
`instance` は全座標を置き換え、`axes` は指定した軸だけを置き換える。
HTML と EPUB では、範囲内の機能を `font-feature-settings`、解決した座標を `font-variation-settings` に書く。

`fonts = "embed"` では、各範囲で使うフェイスについて、フォントの役割の既定座標、名前付きインスタンス、原稿の軸指定をこの順に反映する。
`fonts = "generic"` では、原稿の軸指定を外側から内側へ重ね、フェイスにある軸と値の範囲は閲覧環境に委ねる。 [root ADR 0599](adr/0599-resolve-inline-font-axes-for-web-font-modes.md)
汎用ファミリーで名前付きインスタンスを指定すると、ビルドと `golem check` の Web 検査は引数の位置に G08110 を出す。
ビルドでは対象の HTML と EPUB の出力を止める。
同時に指定された PDF は、フォントと座標を解決できれば出力する。

HTML と EPUB で指定の字形を表示できない場合に備えて、`ivs` と `ot-features` に代替文字を指定できる。
`ivs` は選んだフェイスの `cmap` format 14 を調べ、`ot-features` の明示的な代替字形は指定範囲に置換が適用されるかを調べる。
`fonts = "generic"` の場合は実際のフェイスを特定できない。
未対応か表示可否が不明な場合、`[ivs "U+E0100" fallback="葛": 葛]` のように指定した代替文字を出す。
代替文字を省くと、命令の位置に出力先と理由を示す警告 G08125 を出し、異体字シーケンスまたはスロットの本文を出す。 [root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)

#### Symbol と選択肢

`[style :em: 本文]` や `[color :accent: 本文]` の `:em` と `:accent` は `Symbol` である。
英字か `_` で始まり、英数字と `_` と `-` が続く名前は `:name` と書く。
ほかの名前は `:"本文の強調"` のように引用符で囲む。 [root ADR 0583](adr/0583-type-closed-choices-and-style-symbols.md)
参照先の名前空間は使用箇所で決まるので、同じ名前を文字スタイルとスウォッチに使える。

候補が決まっている引数には、`[kenten shape=Kenten.OpenSesame: 本文]` のように名前空間付きの構築子を渡す。
`@page-break BreakKind.BreakRecto` や `@table data.csv format=TableFormat.Csv` も同じ記法を使う。
索引の範囲は `IndexRange.Begin` と `IndexRange.End`、数字の書式は `NumberStyle` の構築子から選ぶ。
図版のキャプションの位置と揃えは `FigureCaptionPosition` と `FigureCaptionAlign` の構築子で指定する。
OpenType 機能の構築子は `Feature.Enable`、`Feature.Disable`、候補番号を取る `Feature.Select` である。
`FontTag.Tag("wght")` は 4 文字の軸タグを作り、`axes=[= [[FontTag.Tag("wght"), 650]]]` のように座標と対にする。
従来の文字列指定も、それに対応する構築子や参照として扱う。

#### 約物の字形

文字スタイルと段落スタイルは、和文の約物の字形を選ぶキー `punctuation-width` も持つ（[ADR 0302](adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)）。
値は `"full-width"` と `"font"` で、`body` の既定は `"full-width"` である。
`"full-width"` では、JLReq の規則で前後の空きを決める約物を、PDF でフォントの全角の字形（OpenType の `fwid`）で組む。
`"font"` では、Golem は `fwid` を足さず、フォントの既定の字形で組む。

文字の送りの四つのキーと同じく、文字スタイルが書かないキーは外側の値を引き継ぎ、`based-on` の子が書けば親の値を置き換える。
`caption`、`sidenote`、`table`、`code` にも書け、`@style-def` でも書ける。
二つの値のほかは G03021 とする。
HTML と EPUB では、`fwid` を約物だけに当てられないので、CSS に書かない。
どちらの値でも、役割と段落スタイルと文字スタイルの `features` に書いた幅の機能が当たる（「フォント」の節の「全角の字形と全角より狭い字形」）。

フォントの役割の `punctuation-proportional` を `true` にすると、これらの約物にもプロポーショナルメトリクスを当てられる（「フォント」の節の「役割と OpenType の機能」）。
`true` の役割で、`kerning` が `"japanese-equal-width"` でなく、横組みで `palt` が、縦組みで `vpal` が当たる約物には、`"full-width"` でも `fwid` を足さない。

#### 入れ子のかぎ括弧

`[composition]` の `nested-kagi` を `"short"` にすると、PDF で、入れ子のかぎ括弧を小かぎで組む（[root ADR 0632](adr/0632-set-nested-kagi-brackets-in-short-glyphs.md)）。
小かぎは、かぎ括弧の行送りの方向の画を短くした字形である。
Unicode では普通のかぎ括弧と同じ文字なので、原稿の字は変えず、PDF で描く字形だけを選び替える。
既定の `"normal"` では、入れ子の深さによらず、かぎ括弧をフォントの既定の字形で組む。
既定を `"normal"` にするのは、小かぎを持つフォントが Adobe-Japan1-4 以降の CID キーのフォントに限られるからである。

かぎ括弧の入れ子は、段落ごとに、本文の字の並びで決める。
文字スタイルなどの命令の中の字も、同じ段落の並びに数える。
ルビ（親字とルビの字）、割注、縦中横、コード、一塊のインライン（`Inline.Unit`）の中のかぎ括弧は、並びに数えず、小かぎにもしない。
注の本文は、本文の並びに数えず、その段落ごとに別の並びとして数える。

判定には、開きのかぎ括弧（`「` と `『`）のスタックを使う。
並びの字を前から順に読み、次のとおりに決める。

1. 開きのかぎ括弧は、そのときスタックが空でなければ小かぎで組む。どちらの場合も、その字をスタックに積む。
2. 閉じのかぎ括弧（`」` と `』`）は、スタックの一番上が対になる開きのかぎ括弧のときだけ、それを取り除く。取り除いた後のスタックが空でなければ、その閉じのかぎ括弧を小かぎで組む。
3. 一番上が対にならない閉じのかぎ括弧と、スタックが空のときの閉じのかぎ括弧は、普通の字形で組み、スタックを変えない。

この手順により、`「彼は『海』と言った」` では `『』` が小かぎになり、`（「東京」）` の `「」` は普通の字形のままになる。
`[cid]` で字形を指定したかぎ括弧（「原稿中の字形とフォント機能」）も並びの字として数えるが、その字形は `[cid]` の指定のままとする。

小かぎで組むかぎ括弧は、そのかぎ括弧を組むフェイス（役割の和文のフェイス）の次の CID の字形で描く。

| 字 | 横組み | 縦組み |
| --- | --- | --- |
| `「` | 12123 | 12133 |
| `」` | 12124 | 12134 |
| `『` | 12125 | 12135 |
| `』` | 12126 | 12136 |

描き方は `[cid]` と同じで、前後のシェイピングを分け、縦組みでも字形を置き換えない。
文字クラス、空き、禁則は、同じ位置の普通のかぎ括弧と同じである。
字の送りは、選んだ字形の送りである。
PDF の抽出の文字は原稿の字のままで、同じ字形が本文で別の文字も表すときは、`[cid]` と同じく `ActualText` を書く。

フェイスが小かぎを持たないときは、そのかぎ括弧を普通の字形で組み、その字の位置に警告 G08138 を出す。
小かぎを持たないフェイスとは、CID キーの CFF を持たないフェイス、CID 集合が Adobe-Japan1 でないか Supplement が 4 より小さいフェイス、表の CID の字形を収録していないフェイスである。
警告は、当たるかぎ括弧の一つずつに出し、ビルドと `golem check` の両方で出す。
`[q]` が置いたかぎ括弧（「引用符（`[q]`）」の節）は原稿に字が無いので、警告の位置は、開きのかぎ括弧ならその `[q]` の開きの `[` の 1 バイト、閉じのかぎ括弧なら閉じの `]` の 1 バイトとする。
HTML、EPUB、プレーンテキストは、`nested-kagi` によらず原稿のかぎ括弧の字をそのまま出し、G08138 も出さない。

#### OpenType の機能

文字スタイルと段落スタイルは、OpenType の機能の欄 `features` も持つ（[ADR 0268](adr/0268-opentype-features-on-character-styles.md)）。
値は機能の文字列の配列であり、スモールキャップ、分数、数字の形式、スタイルセットなどを、文字の範囲と段落に当てる。

```toml
[character-styles.small-caps]
features = ["smcp"]

[character-styles.abbr]
based-on = "small-caps"
features = ["c2sc"]

[paragraph-styles.table-cell]
features = ["tnum", "lnum"]

[character-styles.alt]
features = ["salt=2", "-liga"]
```

機能の文字列は、次の四つの形だけを受け付ける。
`tag` は英字と数字の 4 字である。

| 形 | 意味 | 正規の形 |
| --- | --- | --- |
| `tag` | 機能を有効にする（値 1） | `tag` |
| `+tag` | 機能を有効にする（値 1） | `tag` |
| `-tag` | 機能を止める（値 0） | `-tag` |
| `tag=N` | 機能を値 N で有効にする。`N` は 0 から 65535 までの十進の整数 | `N` が 0 なら `-tag`、1 なら `tag`、ほかは `tag=N` |

HarfBuzz が読めるほかの形（`kern[3:5]` のような範囲、`aalt=on` のような語の値）は受け付けない。
読めない要素はエラー（G03124）とし、その要素の位置に、誤りのある要素ごとに一つ、要素の順に出す。
誤りのある定義は、ほかの `style.toml` の誤りと同じく捨てる。
`@style-def` では配列を書けないので、`features="smcp,-liga"` のように `,` で区切った一つの文字列で書く。
空の要素（`features="smcp,"`）も G03124 とする。

`features` は、ほかのキーと違い、`based-on` の子が親の値を置き換えず、親の並びの後ろにつなぐ。
組み込みのスタイルと同じ名前の表と、`@style-def` で同じ名前の定義を重ねた場合も、元の定義の並びの後ろにつなぐ。
InDesign では機能の一つずつが文字の属性なので、子のスタイルでスモールキャップを有効にしても、親のオールドスタイル数字は残る。
親の機能を止めたい子は `-tag` を書く。
つないだ並びは、タグごとに最後の値だけを、その最後の位置に正規の形で残す。
たとえば、`["onum", "smcp"]` の親と `["-smcp", "salt=2"]` の子の並びは、`["onum", "-smcp", "salt=2"]` になる。
PDF での並べ方と、書体にない機能の扱いは「フォント」の節に書く。

HTML と EPUB では、`cs-名前` と `ps-名前` の CSS に `font-feature-settings` を一つだけ書く。
値は、そのスタイルの `based-on` の鎖の並びをつないでタグごとに最後の値を残した並びを、`"smcp" 1, "liga" 0, "salt" 2` の形にしたものである。
`proportional-metrics` が真なら、同じ宣言の最後に `"palt" 1`（縦組みの本では `"vpal" 1`）を加える。
`features` を書かないスタイルの CSS は、「文字の送り」の表のとおりである。
CSS の `font-feature-settings` は、外側の要素の値に足されず、内側の要素の値で置き換わる。
そのため、入れ子にした文字スタイルと、段落スタイルの中の文字スタイルでは、HTML と EPUB では内側のスタイルの並びだけが当たり、PDF と違う。
プレーンテキストは、`features` を使わない。

#### 上付きと下付き

文字スタイルは、上付きと下付きの欄 `position` も持つ（[ADR 0269](adr/0269-superscript-and-subscript.md)）。
値は `"normal"`、`"superscript"`、`"subscript"` のどれかで、書かなければ外側の値を引き継ぐ。
本文の根の値は `"normal"` であり、ほかの値は G03006 とする。
名前と値は InDesign の文字パネルの「位置」にそろえる。
`position` は段落スタイルには置かない。
原稿では、組み込みの文字スタイルで `[style superscript: 2]` と書く。

`position` が `"normal"` でない字の連なりを、添え字の範囲と呼ぶ。
添え字の範囲は、同じ `position` の字が続く最大の連なりであり、文字スタイルの入れ子で途中の見た目が変わっても切れない。
字の名目の大きさは、`position` を無視して `size` の規則（`zw` は外側の名目の大きさで数える）で決めた大きさである。
PDF は、範囲ごとに次の二つの方法のどちらかで組む。

- 書体の字形：範囲のすべての字が、その字を組む書体（和文の字は和文の書体、欧文の字は欧文の書体）の `sups`（下付きでは `subs`）で別の字形に置き換わるなら、範囲の字を名目の大きさで、機能の並びの最後に `sups` か `subs` を足してシェイピングし、ずらさない。置き換わるかは、字を一字ずつ、その機能のあるときとないときでシェイピングし、グリフ番号が違うかで決める。
- 合成：そうでなければ、名目の大きさ `s` の `⌊7s/12⌋` の大きさで組み、横組みでは上付きを `⌊s/3⌋` 上へ、下付きを `⌊s/3⌋` 下へずらす。縦組みでは、上付きを右へ、下付きを左へずらす（`baseline-shift` と同じ向き）。文字スタイルの `baseline-shift` は、この位置からさらにずらす。

合成の比の 7/12 と 1/3 は、InDesign の既定として知られる値であり、JLReq の 3.7.1 の「60% くらい」にも合う。
比は `style.toml` に書けない。

`position` は属性であり、同じ値を重ねても効果は重ならない。
`subscript` の中に `superscript` を入れると、内側は名目の大きさからの上付きになる。
書体の字形の方法で足す `sups` と `subs` は、書き手の `features` の後ろに置くので、書き手の `-sups` に勝つ。
`position` を書かずに `features = ["sups"]` だけを書けば、字形だけを選び、大きさと位置は変えない。
Golem が足す `sups` と `subs` には、書体にない機能の報告（G08103）を出さない。

行分割では、JLReq の 3.7.1 と 3.1.10 に従い、添え字の範囲の字を注の印と同じく扱う。
範囲の前と中では行を分けず、アキ量のセットの空きを入れず、範囲の中の語間の空白は伸び縮みしない。
範囲の前の空白でも行を分けない。
範囲の後ろには、範囲がないときに前の字と次の字のあいだに入る空きが入り、改行の規則もそのときと同じとする。
範囲の中の欧文の語は、ハイフネーションをかけない。
ずらした字は、行送りを変えない（JLReq の 2.4.2 と 4.5.1）。

縦組みでは、和文の字は縦組みの字形で立て、欧文の字は横に倒し、どちらも上の規則で縮めて右か左へずらす。
JLReq の 3.7.1 の、添え字の付いた文字列を 90 度回転する組み方は作らない。
短い添え字を縦中横にしたい書き手は、縦中横の記法で書く。

添え字の範囲のルビと圏点は、次のように組む。
読みの文字スタイルを指定しないルビは、外側の書体と色で、外側の大きさ（名目の大きさ）の半分で組み、`position` を引き継がない。
合成の範囲でも、縮めた親文字の大きさの半分にはせず、書体の上付きと下付きの字形も使わない。
読みの文字スタイルを指定したルビも、読みは `position` を引き継がず、大きさを名目の大きさから求める（文字スタイルが大きさを書かなければその半分、書けば名目の大きさで数えたその大きさ）。
読みは親文字の脇に置くので、親文字と同じだけずれる。
圏点は、添え字の範囲の字にも付け、字と同じ量だけずらす。

HTML と EPUB では、`position` が `"superscript"` に解決する文字スタイルの範囲を `<sup>`、`"subscript"` に解決する範囲を `<sub>` で出す。
組み込みの `superscript` と `subscript` は class を持たない `<sup>` と `<sub>` にし、ほかの名前の文字スタイルは `<sup class="cs-名前">` のように class を付ける。
正規表現スタイルで当てた文字スタイルも同じ要素にする。
大きさとずらしの CSS は書かず、ブラウザーと読書環境の既定に任せる。
ただし、`<sup>` の既定の `vertical-align: super` は、そのスタイルの `baseline-shift` を写した `vertical-align` で置き換わる。
そのため、`position` と `baseline-shift` を一緒に書いたスタイルは、HTML と EPUB で PDF と違う位置になる。
プレーンテキストは、添え字の範囲の字を原稿のまま出す。

利用者が `[character-styles.superscript]` か `[character-styles.subscript]` をすでに書いている本では、書いたキーを組み込みの定義に重ねるので、`position` が加わる。

#### 下線と打ち消し線

文字スタイルは、下線と打ち消し線の欄 `underline` と `strikethrough` も持つ（[ADR 0270](adr/0270-underline-and-strikethrough.md)）。
値は次のどれかであり、書かなければ外側の値を引き継ぐ。

- `true`：既定の線を引く。`{}` と同じである。
- 表：書いたキーの線を引く。
- `false`：外側の線を引かない。

`based-on` の鎖では、子が書いた値が親の値を置き換え、表のキーを親とつなぎ合わせない。
二つの欄は段落スタイルには置かず、組み込みの文字スタイルにも加えない。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `weight` | 寸法 | `"0.05zw"` | 線の太さ。0 より大きい |
| `offset` | 符号付きの寸法 | `"0pt"` | 線の位置（後述） |
| `side` | `"left"` か `"right"` | `"right"` | 縦組みの傍線を置く側（[root ADR 0380](adr/0380-extended-japanese-composition.md)） |
| `style` | 文字列 | `"solid"` | 線の種類。罫線の指定の 12 種 |
| `dash` | 寸法 | `weight` の 3 倍 | 破線の線分の長さ |
| `gap` | 寸法 | 線の種類による | 破線と点線の間隔 |
| `color` | スウォッチの名前 | 線を引く字の色 | 線の色 |

キーは罫線の指定と同じ関数で読み、同じ文言とコードを使う。
罫線の指定と違い、`weight`、`dash`、`gap` に `zw` を書け、`zw` は線の基準（次の段落）の大きさで数える。
値の誤りは次のとおりである。

- `length`、`space-before`、`space-after`、`start-indent`、`end-indent`、`keep-in-column` は書けず、未知のキーと同じく G03136 とする。
- 寸法として読めない `offset`、`true` と表のほかの値も G03006 とする。
- `color` が `[color.swatches]` にない場合は G03013 とする。

`@style-def` では表を書けないので、`underline=true` と `underline=false` だけを書ける。

入れ子の文字スタイルでは、線の太さと位置と色を、線の基準となるスタイルの適用で決める。
線の基準とは、`underline`（`strikethrough`）の値を書いた定義に `based-on` で行き着くスタイルの適用のうち、ある字を含む最も内側のものである。
線の基準の大きさ `s`、色、`baseline-shift` が、線の太さと位置と既定の色を決める。
線の基準より内側の文字スタイルの `size`、`baseline-shift`、`position` は、線を動かさない。
内側で `false` を書けばその範囲で線が切れ、別の表を書けばその範囲は内側の線の基準で引く。

線の位置は、線の基準の字面の枠から決める。
字面の枠は、横組みでは高さ `s` で基準線を上から 0.88 の位置に置いた枠、縦組みでは幅 `s` で行の中心線に中心を置いた枠であり、線の基準の `baseline-shift` だけずらす。

- 横組みの下線は、字面の枠の下端から `offset` だけ下に、線の上の縁を置く。
- 横組みの打ち消し線は、字面の枠の中心から `offset` だけ上に、線の中心を置く。
- 縦組みの下線（傍線）は、JLReq の 4.5.1 に従って字の右に引き、字面の枠の右端から `offset` だけ右に線の左の縁を置く。`side = "left"` なら、字面の枠の左端から `offset` だけ左に線の右の縁を置く。
- 縦組みの打ち消し線は、字面の枠の中心から `offset` だけ右に、線の中心を置く。

縦組みで、区画（次の段落）の中に右に読みか圏点を持つ箱があるときは、区画の全体の右の傍線を、その区画の読みと圏点の右端のうち最も右のものから `offset` だけ右に置く。
`side = "left"` の傍線は、読みと圏点で動かさない。
横組みの下線と打ち消し線は、ルビと圏点で動かさない。
線は行送りを変えず、行分割と改ページにも影響しない（JLReq の 2.4.2）。
版面の先頭と末尾の行の線が版面の外にはみ出しても、行の位置は変えない（JLReq の 4.5.1）。

線は区画ごとに引く。
区画とは、行ごとに、行に置いた箱のうち下線（打ち消し線）の値が等しい箱の連なりである。
値が等しいとは、解決した線の太さ、位置、側、種類、破線の長さ、色、線の基準の大きさと基準線のずらしがすべて等しいことである。
区画は、最初の箱の始まりから最後の箱の終わりまでとし、あいだのグルーを含む。
別々に当てた同じ文字スタイルが隣り合えば一つの区画になり、値の違う線が隣り合えば別の区画になる。
区画は行をまたがない。

線を引くかどうかは、箱の種類で決まる。

- 行末で捨てる空白と、線のある箱と線のない箱のあいだの空白には線を引かない。
- 行末のハイフンとぶら下げた約物は箱に含まれるので線を引く。
- ルビの親文字と縦中横の箱には線を引き、ルビの読みと圏点の字には引かない。
- 中身のない範囲は箱を作らないので、線を引かない。

区画の長さの帯に、罫線の線の種類の形を描き、破線と点線の割り付けは区画ごとに行う。
帯の「前」の縁は、横組みでは上、縦組みでは右である。

PDF では、行の内容を、本文の中のコードの背景、下線、行の字、打ち消し線の順に描く。
欧文の字のディセンダーを線で隠さず、色の付いた打ち消し線を字で隠さないためである。
線の色は、`color` があればそのスウォッチの CMYK を DeviceCMYK で塗り、なければ線の基準の字の色（文字スタイルの `color`）で塗り、字に色がなければ色を設定せずに塗る。
線の図形はアーティファクト（`/Artifact << /Type /Layout >>`）として描き、線を引いた範囲はタグ付き PDF の `Span` にする（「タグ付き PDF」の節）。
golem preflight は、線の最も細い部分の太さを罫線の太さに加えて細すぎる線（G09018）を調べ、線の色のスウォッチを総インキ量の検査（G09015）の対象にする。

HTML と EPUB では、`cs-名前` の CSS に次のように書く。

| Golem | CSS |
| --- | --- |
| `underline` | `text-decoration-line: underline` |
| `strikethrough` | `text-decoration-line: line-through` |
| 両方 | `text-decoration-line: underline line-through` |
| `style` | `text-decoration-style`。`"solid"` は書かず、`"dashed"` は `dashed`、`"dotted"` と `"japanese-dots"` は `dotted`、多重線の 7 種は `double`、`"wavy"` は `wavy` |
| `weight` | `text-decoration-thickness`（`zw` は `em`、絶対の寸法は `pt`） |
| `color` | `text-decoration-color`（スウォッチの RGB の近似）。書かなければ書かない |
| `offset`（下線） | `text-underline-offset`。0 なら書かない |
| 縦組みの本の下線 | `text-underline-position: left` か `right`。`side` に従う |

両方を書いたスタイルの線の種類、太さ、色は、下線の値を書く。
`dash` と `gap`、打ち消し線の `offset` は書かない。
CSS と PDF は、次の点で違う。

- `text-underline-offset` は書体が決める位置からの距離であり、Golem の字面の枠からの距離と一致しない。
- CSS の文字の飾りは子孫の要素で消せないので、`false` を写した CSS は書かず、HTML と EPUB では外側の線が消えない。
- 範囲の最後の空白にも、CSS は線を引く。

読書環境が `text-underline-position` の `left` と `right` を読むかは未確認である。
プレーンテキストは、線を出さず、字を原稿のまま出す。

#### 組み込みの文字スタイル

組み込みの文字スタイルは次の十である。

| 名前 | 定義 |
| --- | --- |
| `bold` | `synthetic-bold = true` |
| `italic` | `synthetic-italic = true` |
| `strong` | `based-on = "bold"` |
| `code` | `font = "code"`、`padding = "0.25zw"`、`wrap-mark = "⏎"` |
| `url` | キーなし |
| `note-mark` | `size = "0.5zw"` |
| `superscript` | `position = "superscript"` |
| `subscript` | `position = "subscript"` |
| `no-break` | `no-break = true` |
| `toc-page-number` | 目次のページ番号。キーなし（[ADR 0264](adr/0264-paragraph-styles-for-toc-entries.md)） |

原稿の `[strong: ...]`、`[bold: ...]`、`[italic: ...]`、`[code: ...]` は、これらを付ける `[style 名前: ...]` の別名である。
利用者が組み込みと同じ名前の表を書くと、書いたキーだけが組み込みの定義の同じキーを上書きする。
たとえば、`[character-styles.bold] font = "gothic"` は太字の書体を `gothic` の役割にし、`[character-styles.strong] based-on = "italic"` は `[strong: ...]` を斜体で表す。

`no-break` は改行しない範囲を指定する文字スタイルである（「行分割」の節、[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
`note-mark` は、PDF の本文の注の印に当てる既定の文字スタイルである（「脚注」の節、[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。

`url` は参考文献の URL を組む文字スタイルであり、書体、大きさ、色は周りの文字のまま組む（[golem-doc ADR 0005](golem-doc/adr/0005-bibliography-fields.md)）。
`url` には `[url: ...]` のような別名はなく、原稿では `[style url: ...]` と書く。
PDF では、`url` と、`based-on` をたどって `url` に行き着く文字スタイルの文字に、ハイフネーションをかけず、中の文字のあいだにアキ量のセットの空きを入れない。
`code` と違い、カーニングは止めず、`code` の役割の書体を読み込む理由にもならない。

`url` の文字のあいだで改行してよい位置は、空白と、`/`、`.`、`@`、`!`、`_`、`|`、`;`、`>`、`]`、`)`、`,`、`?`、`&`、`'`、`+`、`=`、`#`、`:` の後とする（LaTeX の url パッケージの `\UrlBreaks` と `\UrlBigBreaks`、[golem-layout ADR 0018](golem-layout/adr/0018-url-line-breaks.md)）。
ただし、次の位置では改行しない。

- `//` のような `/` の連なりは、最後の `/` の後でだけ改行する。そのため、`/` と `/` のあいだでは分かれない。
- `:` の次が `/` なら、`:` の後では改行しない。そのため、`https:` と `//` のあいだでは分かれない。
- `-` の前後と `%` の後では改行しない。

改行の罰点は、`/` の後を 0、ほかの字の後を 100 とする。
改行してもハイフンを描かない。

#### 韻文の原稿行番号

`line-breaks = "keep"` の段落スタイルに `line-number-interval` を指定すると、空でない原稿行を 1 から数え、指定値の倍数の行に番号を付ける（[root ADR 0384](adr/0384-verse-line-numbers.md)）。
値は 1 以上の整数で、省略時は番号を付けない。
空白だけの行は数えず、段落ごとに 1 から数え直す。
`based-on` で継承し、ファイル内の `@style-def paragraph` でも指定できる。

番号と半角空白を対象行の先頭に生成する。
PDF、HTML、EPUB、プレーンテキストで同じ原稿行に番号が付き、組版後に折り返す続きの行には重ねて付けない。
`line-breaks = "join"` の段落と表のセルには適用しない。
0 は G03143、負の整数は G02103 とする。
組み込みの段落スタイル `code` には書けない（G03144、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

#### `@style` の本体

`@style 名前` は本体を受け取るコマンドであり、対象が表なら表のスタイルを、`@path` なら線のスタイルを引く（[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)）。
表やパスをほかのブロックと本体に混ぜると G02013 になる（ブロックコマンドの出力の中での混在は、下の段落で扱う）。
本体の書き方は、ほかの本体を受け取るコマンドと同じである（「続けて書いたブロックコマンドと本体」の節）。
段落スタイルを引くときは、本体のブロックを書いた順に評価し、次のように当てる（[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)）。

- 本体の段落と、箇条書き、番号付きの箇条書き、定義リストの中の段落は、段落スタイルを渡して評価する。段落スタイルの行の扱い（`line-breaks = "keep"` など）も、本体の直下の段落と同じく当てる。
- `@lang` と属性の内側の段落も、段落スタイルを渡して評価する。
- `@printings` の段落と、`.emet` の関数とプラグインのブロックコマンドの結果の段落には、評価の後に段落スタイルを当てる。その段落には、段落スタイルの行の扱いを当てない。
- 段落と表を持たないブロック（コードブロック、図版、区切りなど）と見出しは、段落スタイルを当てずにそのまま出力する。
- `@frame` の中の段落と、`@note` と `@endnote` の本文には当てない。
- 本体の中に書いた `@style` の段落は、内側の段落スタイルを残す。

本体が `.emet` の関数かプラグインのブロックコマンドの呼び出し一つだけ（前に属性を書いたものを含む）のときは、その出力で引き先を決める。
本体にほかのブロックもあるときは、この規則を当てず、前の箇条書きのとおりに扱う（[root ADR 0635](adr/0635-apply-table-styles-to-tables-from-block-commands.md)）。

- 出力が表一つだけなら、名前を表のスタイルとして引き、その表に当てる。名前が無いときの扱いは「表のスタイル」の節にある。出力の表がすでに表のスタイルの名前を持っていても、`@style` の名前で上書きする。
- `:::` で囲んだ本体で、出力が表とほかのブロックを混ぜたもの、または表二つ以上なら、G02013 とし、出力のどのブロックにも `@style` を当てずに出力する。囲まない本体で出力が複数のブロックになれば、この規則より前に G02290 になる（「続けて書いたブロックコマンドと本体」の節）。
- 表を持たない出力には、上のとおり段落スタイルを当てる。

本体の評価の結果に、段落も表も一つも無ければ G02046 とし、本体のブロックはそのまま出力する。
改ページ、改ページの制御、`@blank-line`、区切りも、段落と表を持たないブロックとしてそのまま出力し、`@style` の外に書いたときと同じに扱う。
引数に展開（`*[...]`、`**[...]`）を書いた `@style` は、G02114 とし、本体を段落スタイルなしで出力する。
G02045 は使わない。

#### `@style` の名前付き引数

`@style 名前` の名前の後には、名前付き引数を書ける（[root ADR 0467](adr/0467-override-paragraph-style-keys-with-style-arguments.md)）。
名前付き引数のキーは、`@style-def paragraph` に書ける段落スタイルのキーから `based-on` を除いたものである。
値の書き方と検査は、`@style-def` に同じ値を書いたときと同じであり、誤りのコードも同じである（メッセージの先頭は `@style の値が不正です` になる）。

```
@style quote indent=4zw space-before=1
この段落だけ、字下げを四字にし、前を一行空ける。
```

名前付き引数の誤りは、次のとおりである。

- `based-on` と、段落スタイルのキーでない名前は、その引数ごとに、その位置で G02288 とする。
- 値の誤りは、`@style-def` と同じコードを、その引数の位置に出す。
- 語でも文字列でもない値は G02116 とする。
- 同じキーを二度書いた名前付き引数は、ほかのコマンドの名前付き引数と同じく G02077 とし、重なったキーは、最初に書いたものも含めて使わない。
- 名前付き引数だけを書き、名前を書かなかった `@style line-pitch="16pt"` は、G02161 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

誤りのある引数は使わず、誤りの無いキーだけで上書きする。
誤りの無いキーは、名前の段落スタイルを `based-on` に持つ一つの定義として、`@style-def` と同じく検査する。
たとえば、格子の本の `line-pitch` の寸法と、無い段落スタイルを指す `next-style` は、この検査の誤りになる。
この検査に誤りがあれば、その誤りを `@style` の位置に出し、名前付き引数のキーをすべて使わない。

名前付き引数を書いた `@style` の段落は、名前の段落スタイルを `based-on` に持ち、名前付き引数のキーを持つ、名前の無い段落スタイルで組む。
その段落の出力は、`@style-def paragraph t based-on=名前` に同じキーを書いて定義した `t` で組んだ段落の出力と等しい。
段落スタイルを引く `@style` の名前付き引数は、本体の段落すべてに当たる。
`line-breaks` を名前付き引数に書けば、段落の行の扱いもその値で決まる。

名前の無い段落スタイルは、名前と、名前付き引数のキーと値の表が等しければ、同じ段落スタイルとする。
値は、語で書いたか文字列で書いたかも含めて比べる。
同じ段落スタイルの段落が続くときの空き（`space-between`）と、違う段落スタイルの段落のあいだの空きは、この同じさで決める（「段落スタイルの前後の空き」の節）。
名前付き引数の無い `@style body` の段落と、`@style body line-pitch="16pt"` の段落は、別の段落スタイルである。

次の段落スタイル（`next-style`）は、名前付き引数より前に決まる。
名前付き引数の無い段落の段落スタイルは、前の段落の段落スタイルの `next-style` で決まり、前の段落の名前付き引数に `next-style` があれば、その値で決まる。

PDF は、名前の無い段落スタイルで段落を組む。
HTML と EPUB は、名前の無い段落スタイルに、本の文書を章の順に並べた中で最初に出た順に 1 から番号を振り、段落と表に class `ps-<名前>` と `pso-<番号>` を付ける。
`style.css` には、`p.ps-<名前>.pso-<番号>` の規則として、名前の無い段落スタイルの宣言を書く。
規則は、名前の段落スタイルの規則より後に置き、名前の段落スタイルの規則が扱う性質をすべて書く。
同じ名前の無い段落スタイルの段落のあいだの空きと、ほかの段落スタイルとのあいだの空きも、`p.ps-<名前>.pso-<番号>` を一つの段落スタイルとして書く。
表のセルの書体と大きさは、`table.ps-<名前>.pso-<番号>` のセルの規則として書く。
囲みを持つ名前の無い段落スタイルの段落を囲む `div` にも class `pso-<番号>` を付け、囲みの宣言を `div.box-<名前>.pso-<番号>` の規則として書く。
ファイルの中で段落スタイルを定義したページでは、そのファイルの段落スタイルで解いた宣言を `body.file-<n>` の下に書く。
番号は文書の順だけで決まるので、同じ入力からは同じ出力になる。
プレーンテキストの出力は変えない。

##### 意味論 IR

意味論 IR の段落の段落スタイルの参照（`Paragraph` の段落スタイルと、表の `tableStyle`）は、段落スタイルの名前と、名前付き引数のキーと値の表を持つ（`Golem.Doc.IR.StyleRef`）。
値は、書いたとおりの語か文字列である（`StyleWord` と `StyleString`）。
キーの無い参照は、今の参照と同じ形で表す。
CDDL では、キーの無い参照を名前の文字列で、キーのある参照を `[name: tstr, keys: [+ [key: tstr, value: [0 / 1, tstr]]]]` で書く（`style-ref`）。
キーはキーの名前の順に並べ、同じキーを二度書かない。
値の 0 は語、1 は文字列である。
`Golem.Doc.Validate` は、キーに `based-on` があれば違反とする。
フィルタのプラグインと Emet のフィルタが返した参照のキーに、段落スタイルのキーでない名前があれば、G02288 とする。
PDF と HTML は、読めないキーを使わない。

プラグインと Emet のフィルタは、この表を読める。
Emet の `Block` は、キーのある段落を `KeyedParagraph Symbol (List StyleKey) Inlines` で、キーのある段落スタイルの表を `KeyedTableBlock Table (List StyleKey)` で、キーのある定理ブロックを `KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines` で表す。
`StyleKey` は `StyleKey String StyleValue`、`StyleValue` は `StyleWord String` と `StyleString String` である。
キーの無い段落と表と定理ブロックは、それぞれ `Paragraph`、`TableBlock`、`TheoremBlock` で表す。

##### スタイルとレイアウトエンジンの境界、および Emet が返せるスタイル形式

v1.0.0 におけるスタイルとレイアウトの処理は、次の 4 段階の責務境界で分ける（[root ADR 0739](adr/0739-finalize-style-engine-and-emet-style-format.md)）。

1. **宣言と検証**（`golem-project` と `golem-eval`）: `style.toml` と `@style-def` が名前付きスタイル（段落、文字、表、線、グラデーション、正規表現）の正本定義を保持し、型、範囲、継承（`based-on`）を検証する。
2. **意味論 IR での参照**（`golem-doc`）: 意味論 IR は計算済みの寸法や色などの描画プロパティを直接持たず、スタイル名（`Symbol`）と明示的な上書きキー列（`style-ref`）だけを保持する。
3. **組版と配置**（`golem-typeset` と `golem-layout`）: 解決済みのスタイルを物理単位と格子制約へ変換し、行分割（Knuth-Plass）と改ページ（グリッドおよび自由配置）を行う。
4. **媒体描画**（`golem-driver`、`golem-pdf`、`golem-html`、`golem-epub`、`golem-text`）: レイアウト結果および意味論 IR を各媒体の表現へ変換する。

Emet 関数が原稿またはフィルタ経由で返せるスタイル表現は、`Golem.Emet.Embed.Prelude` の次の閉じた構成子に限る。
未検証の計算済み幾何値や `ParaStyleDef` 相当のスタイル定義レコードは返せない。

| Emet 側の構成子 | 意味論 IR 側の対応 | 検証責務 |
| --- | --- | --- |
| `CharStyle Symbol Inlines` | `inline-no-ruby` タグ `7` | `golem-project`、`golem-eval` の文字スタイル存在検査（G02018） |
| `Paragraph (Maybe Symbol) Inlines` | `block-body` タグ `10`（名前のみ） | 段落スタイル存在検査（G02047） |
| `KeyedParagraph Symbol (List StyleKey) Inlines` | `block-body` タグ `10`（`style-ref`） | キー名、重複、および値型の検査（G02288） |
| `KeyedTableBlock Table (List StyleKey)` | `block-body` タグ `14`（`table` の `style: style-ref / null`） | 表のセル段落スタイル存在検査（G02047）とキー検査（G02288） |
| `KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines` | `theorem-body`（タグ `38`） | 定理の段落スタイル存在検査（G02047）とキー検査（G02288） |
| `StyleKey String (StyleWord / StyleString)` | `[key: tstr, value: [0 / 1, tstr]]` | `StyleWord` を `0`、`StyleString` を `1` に写像し、重複キーを拒否する |

Emet のブロック関数およびフィルタが返した `Paragraph`、`TableBlock`、`TheoremBlock` は、すべて同じ段落スタイル存在検査（G02047）とキー検査（G02288）を受ける。
フィルタ経由では `G02047` と `G02288` を文書検査の段階で一度ずつ報告し、二重報告を避ける。

組み込みの `@style` の分岐は、`Golem.Emet.Host` の `BundledAction` の `ApplyStyle` と `HostRequest` の `ClassifyStyleTarget`、`ApplyStyleBranch`、`ReportDiagnostic` を介して `Golem.Evaluate.Bundled.withBundledCommands` から呼ばれる。
`ApplyStyle` は空行（G02010）、空本体（G02046）、表、パス、混在（G02013）、出力コマンド、段落の経路を判定する。
名前付き `@import` またはプラグインで `style` を上書きした場合、同梱の `ApplyStyle` 入口は実行されず、`next-style` が生成する暗黙の `@style` は引き続き組み込みの `ApplyStyle` を使う（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)、[root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)）。
意味論 IR の型は変わるが、9 はまだどのリリースにも含まれていないので、ABI のバージョンは、v0.1.0-rc4 の後に上げた 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

#### 段落の分け方と行の調整

段落の分け方の五つのキーは、段落を段とページでどう分けるかを決める（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）。
ほかのキーと同じく `based-on` で引き継ぎ、書いた値が勝つ。

| キー | 型 | 既定 | 意味 | InDesign |
| --- | --- | --- | --- | --- |
| `keep-with-next` | 0 から 5 の整数 | 0 | 段落の最後の行を、後に続くものの最初の部分と同じ段に置く。後が段落なら、その最初の少なくとも N 行を最初の部分とする。0 は連動しない | 次の段落と連動 |
| `keep-all-lines` | 真偽値 | `false` | 段落を段で分けない | 段落を分割しない |
| `keep-first-lines` | 1 以上の整数 | 2 | 段で分けるとき、前の段に残す最初の部分の最小の行数 | 段落の始めの行数 |
| `keep-last-lines` | 1 以上の整数 | 2 | 段で分けるとき、次の段に送る最後の部分の最小の行数 | 段落の終わりの行数 |
| `page-break` | `"any"`、`"column"`、`"page"`、`"recto"`、`"verso"` | `"any"` | 段落を、次の段、次のページ、次の奇数ページ、次の偶数ページから始める | 段落の開始位置 |

`line-breaks = "keep"` の段落（連）では、行の数を韻文の行の数とする。

五つのキーの誤りは、次のとおりである。

- 範囲の外の整数は G03143、真偽値でない値は G03142、表にない文字列は G03006 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 負の整数は G02103 とする。
- 組み込みの段落スタイル `code` には書けない（G03144）。

`@style-def` にも、同じキーを同じ検査で書ける。

五つのキーを当てる段落は、キーによって違う。
`keep-first-lines`、`keep-last-lines`、`keep-all-lines` は、改ページが段落として置くすべての段落（文書の最上位、リストの項目、定義リストの説明の段落）に当てる。
`keep-with-next` と `page-break` は、文書の最上位の段落にだけ当て、リストの項目、表のセル、注の本文、定義リストの中の段落には当てない。
HTML と EPUB の `style.css` には、既定でない値を `break-after: avoid`、`break-inside: avoid`、`orphans`、`widows`、`break-before` として書く。
プレーンテキストは何も出力しない。

回り込み段落の再試行で、正の採用行数の上限を超える強制配置が返った場合は、その配置と保持の未達情報を採用し、残りの原稿を既存の段送りと再改行へ渡す。
同じ状態で行数を減らす再試行は繰り返さない。
上限以下の結果の再試行と、空の段や見出しだけの段で入るだけ置く公開 API の規則は変えない（[root ADR 0483](adr/0483-finish-forced-paragraph-placement-without-repeating-the-retry.md)）。

行の調整の四つのキーは、行を詰めるか空けるかの選び方と順を決める（[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)、[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
これらも `based-on` で引き継ぎ、書いた値が勝つ。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `line-adjustment` | `"pull-in-first"`、`"balanced"` | `"pull-in-first"` | 行の調整で追い込みを優先するか、詰める行と空ける行を同じ式で量るか |
| `stretch-limit` | 0 以上の整数（千分率） | 書かなければ上限なし | 行のグルーを伸ばす比の上限 |
| `shrink-order` | グルーの種類の名前か名前の配列の配列 | `["word-space", "middle-dot", ["brackets", "comma"], "japanese-western"]` | 行を詰める段の順 |
| `stretch-order` | 同上 | `["word-space", "japanese-western", "between-characters"]` | 行を空ける段の順 |

四つのキーの誤りは、その値の位置で報告する。
表にない値と名前、空の内側の配列、同じ名前の重複は G03006、負の `stretch-limit` は G03143、整数でない `stretch-limit`、配列でない値、文字列でも文字列の配列でもない要素は G03142 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- `line-adjustment` と `stretch-limit`：表にない文字列、負の数、整数でない値
- `shrink-order` と `stretch-order`：配列でない値、文字列でも文字列の配列でもない要素、空の内側の配列、内側の配列の中の配列、グルーの種類の名前でない名前、同じキーに二度書いた名前（二度めの位置）

組み込みの段落スタイル `code` には書けない（G03144）。
`@style-def` にも、同じキーを同じ検査で書ける。
`@style-def` の `shrink-order` と `stretch-order` は、`shrink-order=word-space,comma` のように名前をコンマで区切った一つの値で書き、名前のそれぞれが一つの段になる。
一つの段に二つ以上の種類を置く順は、`style.toml` にだけ書ける。
四つのキーは HTML と EPUB には書き出さない。

#### 次の段落スタイルと先頭の文字スタイル

段落スタイルの `next-style` は、その段落スタイルの段落の直後の段落に当てる段落スタイルの名前である（[ADR 0374](adr/0374-paragraph-style-controls.md)）。
直後の段落が `@style` で段落スタイルを書いていなければ、その段落を `next-style` の段落スタイルで組む。
`@style` で書いた段落スタイルは、`@style body` も含めて、`next-style` に優先する。
`next-style` は直後の一段落にだけ当たり、その次の段落の段落スタイルは、直後の段落の段落スタイルの `next-style` で決まる。
段落スタイルを付けない段落は `body` の段落なので、`body` に `next-style` を書けば、その段落の直後の段落にも当たる。
`next-style` は自分の段落スタイルを指してもよく、指す先が循環しても誤りにならない。
各段落は直前の段落の `next-style` だけを見て、その先をたどらないためである。
`next-style` は、それだけでは段落を作らない。

直後の段落とは、ファイルの最上位のブロックを評価した結果で、段落の直後に来るブロックが段落であるときのその段落である。
変数の宣言のように何も出さないブロックは、間に数えない。
リスト、見出し、`@blank-line` などのブロックが間にあれば、前の段落の `next-style` は当たらない。
見出しの階層に `paragraph-style` を書いた場合は、その段落スタイルの `next-style` が見出しの直後の段落に当たる（[root ADR 0468](adr/0468-paragraph-styles-for-headings-and-lists.md)）。
段落の属性に `@page-break` などの改ページの命令を付けた場合も、命令のブロックが間に入るので当たらない。
`@style` の本体の段落はすべて書いた段落スタイルで組み、本体の後の段落に、その段落スタイルの `next-style` が当たる。
一行を一段落とする原稿では、`@style` の暗黙の本体は直後の一段落だけであり、続く行の段落は通常の後続段落として `next-style` に従う。
複数の段落へ同じ段落スタイルを当てる場合は、`:::` で本体を囲む（[root ADR 0473](adr/0473-normalize-paragraph-blocks-before-body-binding.md)）。
`next-style` の段落スタイルが改行を行の区切りにする（`line-breaks = "keep"`）なら、その段落の改行を行の区切りにする。
リストの項目、表のセル、キャプション、注の本文の段落には当てない。

段落スタイルの `initial-style` は、段落の先頭の一字に当てる文字スタイルの名前である（[ADR 0374](adr/0374-paragraph-style-controls.md)）。
一字は、基底の文字とその後に続く結合文字（一般カテゴリが Mn、Mc、Me の文字）の組とする（[golem-driver ADR 0036](golem-driver/adr/0036-combining-characters.md)）。
一字の数え方は、正規表現スタイルの対象の文字と同じである。
文字スタイル、圏点、色、リンク、言語の範囲の中の字と、ルビの親文字を数え、索引の印のように字を持たない要素は飛ばす。
縦中横、数、参照のように分けられない要素は一字として数え、要素の全体に当てる。
字のない段落には当てない。
`initial-style` の文字スタイルは、原稿で書いた文字スタイルと正規表現スタイルの外側に置く。
同じキーでは、内側のそれらが優先する。
これは、正規表現スタイルを原稿で書いた文字スタイルの外側に置くのと同じ規則である。
改行を行の区切りにする段落では、最初の行の先頭の一字にだけ当てる。
`initial-style` を当てる段落は、文書の最上位の段落と `@style` の本体の段落であり、リストの項目、表のセル、キャプション、注の本文の段落には当てない。
`initial-style` は意味の IR に文字スタイルとして置くので、PDF、HTML、EPUB で同じ字に当たる。

`next-style` と `initial-style` の既定はなく、書かなければ当てない。
どちらも `based-on` で引き継ぐ。
`next-style` が段落スタイルを、`initial-style` が文字スタイルを指さなければ、エラー（G03013）とする。
文字列でない値は、G03142 とする。
`@style-def` にも、同じキーを同じ検査で書ける。
`code` には書けない（G03144）。

#### 段落の罫線

`rule-before` と `rule-after` は、段落の前と後に罫線を引く（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。
InDesign の段落境界線にあたる。
前の罫線は段落の一行目の前に、後の罫線は最後の行の後に引く。
値は「罫線の指定」の表か `false` である。

`based-on` では表ごとに引き継ぎ、書けば親の表を置き換える。
`false` は親の罫線を引き継がないことを表し、`true` は G03006 とする。
組み込みの `caption`、`sidenote`、`table`、`code` には書けない（G03144、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`@style-def` には罫線の表を書けず、`true` は G03006、`solid` などの語は値の型の誤りとして G03142 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
リストの項目、表のセル、注の本文、定義リストの中の段落には罫線を引かない。

段落の罫線では、`length` は書かなくてよい。
書かなければ、段の行長から `start-indent` と `end-indent` を引いた長さになる。
`length` と `end-indent` を一緒に書く場合は G03144、求めた長さが 0 以下の場合は G03143 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
罫線は段の行の始まりから `start-indent` の位置から引き、段落の字下げには合わせない。

罫線と段落のあいだの間隔（前の罫線の `space-after`、後の罫線の `space-before`）を内側の間隔、罫線と前後の要素のあいだの間隔を外側の間隔と呼ぶ。
間隔は、段落の行が載る格子の行の字面（`[page.grid]` の `font-size` の高さ）から測る。
間隔（`space-before` と `space-after`）は `mm`、`pt`、`Q`、`H`、`in`、`zw` のどれでも書ける（[golem-driver ADR 0035](golem-driver/adr/0035-paragraph-rules-split-and-space-units.md)）。
0 は単位の無い整数の `0` でも書ける（[Golem ADR 0345](adr/0345-revise-unitless-zero-in-length-fields.md)）。

内側と外側の間隔のうち片方だけを書いた罫線は、書かなかった間隔を書いた間隔と同じ値にする（[root ADR 0649](adr/0649-mirror-the-unwritten-gap-of-a-rule.md)）。
書かなかった間隔を 0 にすると、内側だけを書いた罫線と次の行の字面のあいだに空きが残らないことがあるので、対称にする。
片側を 0 にしたいときは、0 を明示して両方を書く。
たとえば、`rule-after` の外側を空けないときは、内側の `space-before` に加えて `space-after = 0` を書く。
この規則は、段落スタイルと見出しの罫線の両方に、PDF の格子への配置と自由な配置、HTML と EPUB の CSS のすべてで当てはめる。
両方を書いた罫線と、どちらも書かない罫線の扱いは変わらない。
脚注の区切り線（`[notes.rule]`）は段落の罫線ではないので、この規則を当てはめず、書かなかった側を 0 とする（「[注の番号と置き場所](#注の番号と置き場所)」）。

罫線の `zw` を解決する字の大きさは、キーによって違う。

- 間隔の `zw` は、段落スタイルでも見出しでも、版面の文字の大きさ（`[page.grid]` の `font-size`）を一字として解決する。
- `length`、`start-indent`、`end-indent` の `zw` は、段落スタイル（見出しでは見出し）の文字の大きさで解決する。

#### 段落スタイルの囲み

段落スタイルの囲みは、段落の背景と囲み罫である（[ADR 0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
InDesign の段落の囲み罫と段落の背景色にあたり、コラムや注意書きを囲むのに使う。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `background` | スウォッチの名前か `false` | なし | 囲みの背景の色。`false` は引き継いだ背景を塗らない |
| `padding` | 寸法 | `"0.5zw"` | 囲みの内側の余白。`zw` は段落スタイルの文字の大きさを一字とする |
| `border` | スウォッチの名前か `false` | なし | 枠の色。`false` は引き継いだ枠を描かない |
| `border-width` | `mm`、`pt`、`Q`、`H`、`in` の寸法 | `"0.25pt"` | 枠の線の太さ |
| `border-style` | `"solid"`、`"dashed"`、`"dotted"` | `"solid"` | 枠の線の種類 |
| `border-sides` | `"before"`、`"after"`、`"start"`、`"end"` の配列 | 四つすべて | 枠を描く辺。前（横組みの上、縦組みの右）、後、行の始まりの側、行の終わりの側 |
| `border-radius` | 寸法 | `"0pt"` | 囲みの角の丸みの半径。0 は直角。`zw` は段落スタイルの文字の大きさを一字とする |

`background` か `border` を持つ段落スタイルを、囲みを持つ段落スタイルと呼ぶ。
ほかの五つのキーは、囲みを持たない段落スタイルでは効果がない。
七つのキーは、ほかのキーと同じく `based-on` で引き継ぎ、書いた値が勝つ。
`border-style` の破線の長さと間、点の間は、罫線の指定で `dash` と `gap` を書かない場合と同じく、太さから求める。

七つのキーの誤りは次のとおりである。

- 次の値はエラー（G03006）とする。
  - `border-style` の表のほかの値（多重線、`"japanese-dots"`、`"wavy"` を含む）
  - 空の配列か、同じ辺を二度含むか、表にない値を含む `border-sides`
  - `zw` の `border-width`
- 負の `border-width`、`padding`、`border-radius` は G03143、寸法として読めない `padding` と `border-radius` は G03006、宣言の無い値の名前は G03257 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- `background` と `border` のスウォッチが `[color.swatches]` にない場合は G03013 とする。
- 組み込みの `caption`、`sidenote`、`table` と、`toc-1` から `toc-6` には、七つのキーを書けない（G03144）。
- 囲みを持つ段落スタイルに `rule-before` か `rule-after` を書くと（`based-on` で引き継いだ場合を含む）、エラー（G03144）とする。

`@style-def` にも、同じキーを同じ検査で書ける。
`@style-def` の `border-sides` は、`border-sides=start,end` のように、辺をコンマで区切った一つの値で書く。

囲みは、文書の最上位の段落にだけ付ける。
リストの項目、表のセル、注の本文、定義リストの中の段落には付けない。
回り込む図版の脇には、囲みを持つ段落を組まない。
罫線を持つ段落と同じく図版の後から置き、図版の脇の残りの行は空ける。
`line-breaks = "keep"` の段落（連）も囲める。

文書の最上位で続く二つの段落は、次のすべてが成り立つとき、一つの囲みにまとめる。

- どちらも囲みを持つ。
- 解決した七つのキーの値が等しい。`padding` と `border-radius` は sp に直した値で比べる。
- 囲みの行の方向の範囲が sp で等しい。
- あいだに、段落の前後のアキ（`space-before`、`space-after`、`space-between`）と行アキのほかのブロックがない。
- 後の段落の `page-break` が `"any"` である。

段落スタイルの名前が違っても、設定が等しければまとめる。
まとめた囲みの中の段落のあいだの空きは、囲みの外と同じ規則で取る。
最初の段落の `space-before` と最後の段落の `space-after` は、囲みの外に置く。

囲みの行の方向の範囲は、段の行の始まりから段落スタイルの `indent` だけ進んだ位置から、行長の終わりから `end-indent` だけ戻った位置までである。
段落の行は、囲みの範囲の両端から `padding` だけ内側を行の領域として組み、`first-line-indent` はその領域の始まりに加える。
囲みを持つ段落と囲みの中の連は、`hanging-punctuation` の値によらず、`hanging-punctuation = false` のときと同じに組み、句読点を行の領域の外にぶら下げない（[ADR 0279](adr/0279-no-hanging-punctuation-inside-paragraph-boxes.md)）。
`protrusion` の突き出しは、囲みの中でも囲みの外と同じに行う。

格子への配置では、囲みの行と直交する方向の大きさは、行の格子の行の数で決まる。
段落の行は、囲みの外と同じく行の格子に載せる。
行送りを p、格子の字面の高さを h（`[page.grid]` の `font-size`）、`padding` を d とすると、囲みは最初の行の前と最後の行の後に k 行ずつ格子の行を足して占める。
k は、`(p − h)/2 + k × p ≥ d` を満たす最も小さい 0 以上の整数であり、一度の割り算で求める。
囲みの前の辺は、占めた最初の格子の行の上の空きの中央に、後の辺は、占めた最後の格子の行の下の空きの中央に置く。
そのため、行と直交する方向の内側の余白は d 以上 d + p 未満になり、行の方向の内側の余白は d に等しい。
`border-width` は領域の計算に数えず、線の中心を辺に置く。
前のアキは囲みの前の k 行の前に、後のアキは後の k 行の後に置く。
段の先頭では前のアキの空きを取らないが、囲みの前の k 行は取る。

自由な配置では、囲みの各分割部分の最初と最後の行の行送りと文字の大きさから、`padding` を満たす追加の長さを求める。
行ボックス内の前後の余白を差し引き、不足する量だけを整数 sp で追加し、格子の行数には切り上げない。
各部分の末尾にも必要な追加分を予約し、段の先頭でも padding は捨てない（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。

囲みは、中の段落の行のあいだで、段とページをまたいで分ける。
分け方は、中の段落の `keep-first-lines`、`keep-last-lines`、`keep-all-lines` に従う。
分けた部分（囲みの部分）は、それぞれ、配置方式に従って求めた前後の追加分を取り、背景を塗り、`border-sides` のすべての辺を描く。
追加分は、格子への配置では前後の k 行、自由な配置では各部分の最初と最後の行から求めた長さである。
囲みの部分は、少なくとも一行を持つ。
段の残りに、前の追加分、中の最初の部分、後の追加分が入らなければ、次の段から置く。
空の段に前の追加分、一行、後の追加分が入らなければ、エラー（G07121）とする。
囲みの中の行の注の本文は、段の下に置き、囲みの外にある。

PDF では、背景を、囲みの部分ごとに行の方向の範囲と囲みが占めた領域の矩形として、スウォッチの CMYK で塗り、その上に文字を描く。
枠は、`border-sides` の辺ごとに、辺に沿った帯（太さは `border-width`、中心は辺）を罫線の線の種類の図形として描く。
前と後の辺の帯は、行の方向に矩形の幅に太さを足した長さを持ち、始まりと終わりの辺の帯は、直交する方向に矩形の高さに太さを足した長さを持つ。
縦組みでは、前の辺が右、後の辺が左、始まりの辺が上、終わりの辺が下になる。
背景と枠はタグ付き PDF のアーティファクト（`/Layout`）であり、スウォッチは golem preflight の総インキ量の検査（G09015）の対象になる。

角の半径は、`border-radius` を sp に直した値を r、囲みの部分の矩形の幅を w、高さを h として、どの角も min(r, w/2, h/2) とする。
このように縮めることは誤りとしない。
丸める角は、次の二つを満たす角である。

- 分かれ目の辺（最初の部分の後の辺、最後の部分の前の辺、途中の部分の前と後の辺）の端にない。
- `border` を持つ囲みでは、角をはさむ二つの辺がどちらも `border-sides` にある。背景だけの囲みは、辺の選び方によらず、分かれ目でない角を丸める。

丸める角を一つでも持つ囲みの部分は、帯でなくパスで描く。
背景は、辺を直線で、丸める角を対称なクロソイド曲線対を近似する 2 本の三次ベジェ曲線で結んだパスとして塗る（[root ADR 0724](adr/0724-clothoid-rounded-corners.md)）。
角の頂点から各辺に沿った曲線の開始と終了の位置までの距離を r′ とし、前半 45 度の区間の制御点は、開始点から入側の辺に沿って a × r′（a = 2279759409/10000000000）と c × r′（c = 5792022212/10000000000）の位置に、終点（45 度の中点）は角の頂点から両辺の内側へ y × r′（y = 2103988894/10000000000）の位置に置き、後半 45 度の区間はその鏡像として置く。
パスの直線は、制御点を両端に置いた三次ベジェ曲線として書く。
枠は、描く辺とその両端の丸めた角のクロソイド曲線対をつないだパスを、太さ `border-width` の線（`S`）として描く。
`"dashed"` と `"dotted"` は、帯と同じ長さと間を `d` のダッシュの配列で与え、`"dotted"` は丸い線端（`1 J`）と長さ 0 のダッシュで点を描く。
描く辺が続かない場合は、続く辺ごとに一つのパスにし、四辺を描けば一つの閉じたパスにする。
丸める角を持たない部分は帯で描くので、`border-radius` を書かない本の PDF は変わらない。

HTML と EPUB では、一つの囲みにまとめた段落を `<div class="box box-<最初の段落の段落スタイルの名前>">` で包む。
`style.css` には、囲みを持つ段落スタイルごとに `div.box-<名前>` の規則を次のように書く。

- 背景は `background-color`（スウォッチの RGB の近似）に書く。
- 余白は `padding`（`zw` は `em`）に書く。
- 枠は、辺ごとに `border-block-start`、`border-block-end`、`border-inline-start`、`border-inline-end`（太さ、`solid`、`dashed`、`dotted`、色）に書く。
- 行の方向の範囲は、`margin-inline-start` と `margin-inline-end`（0 でない `indent` と `end-indent`）に書く。
- 丸める角ごとに `border-start-start-radius`、`border-start-end-radius`、`border-end-start-radius`、`border-end-end-radius` を書き、`border-radius` が 0 なら何も書かない。HTML には分かれ目がないので、分かれ目の角の規則は当てず、半径の縮め方は閲覧環境に任せる。

囲みの中の段落の CSS は、次のように変える。

- `padding-inline-start` と `padding-inline-end` は 0 にし、`text-indent` は残す。
- 囲みの中の最初の段落の `margin-block-start` と最後の段落の `margin-block-end` は 0 にする。最初の段落の前のアキと最後の段落の後のアキは、`div.box:has(> <段落の選択子>:first-child)` と `:last-child` の `margin-block-start` と `margin-block-end` に書く。
- 囲みの前の段落の後のアキと囲みの最初の段落の前のアキの組は、二つの段落の組と同じく大きいほうを、`<前の段落の選択子> + div.box:has(...)` の規則に書く。
- `pre` の規則は変えない。

EPUB の読書環境が論理的な指定（`border-block-start` など）を読むかは未確認である。
プレーンテキストには、罫線と同じく囲みを出力しない。

#### 組み込みの段落スタイル

組み込みの段落スタイルは次のとおりであり、段落スタイルを付けない段落は `body` で組む。

- `body`
- `verse`（`line-breaks = "keep"`、`space-between = 1`、`space-before = 1`、`space-after = 1`）
- `caption`
- `sidenote`
- `table`
- `code`
- 目次の項目の `toc-1` から `toc-6`（[ADR 0264](adr/0264-paragraph-styles-for-toc-entries.md)、「目次と文書構造の参照」の節）

`table` は、表のセルの段落スタイルの既定である（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
定義は `caption` と同じく `based-on = "body"` と 0 の字下げを持つので、既定では本文と同じ書体と大きさで組む。
`style.toml` にすでに `[paragraph-styles.table]` を書いた本では、その定義がすべての表のセルに当たる。

図版のキャプション、傍注の本文、表のセルには、段落スタイルの欄の一部だけを適用する。

- 図版のキャプションは、段落スタイル `caption` の `font` と `size` で組む。`space-before`、`space-after`、`align` はキャプションには適用されない（[golem-driver ADR 0010](golem-driver/adr/0010-caption-style.md)）。
- 傍注の本文も同じく、段落スタイル `sidenote` の `font` と `size` で組む（[golem-driver ADR 0011](golem-driver/adr/0011-sidenote-font.md)）。
- PDF のキャプションと傍注の本文には、ほかに `aki-set`、`line-adjustment`、`stretch-limit`、`shrink-order`、`stretch-order`、`kerning`、`tracking`、`proportional-metrics`、`baseline-shift`、`punctuation-width` を、どの出力でも `regex-styles` を適用する。
- キャプションと傍注の本文には、段落の組み方として、字下げ（`indent`、`first-line-indent`、`end-indent`）、`space-between`、`line-breaks` も適用する（[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)、[root ADR 0506](adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md)）。PDF の組み方はこの節の後の段落で、HTML と EPUB の CSS はこの節の終わりで定める。
- 図版、コードブロック、表のキャプションには、どの出力でも `caption` の `number-title-separator` を適用する（「見出しの属性と番号」の節、[Golem ADR 0372](adr/0372-number-title-separator.md)）。`sidenote` と `table` の `number-title-separator` は、どこにも適用しない。`title-format` も同じく、`caption` のものだけを適用する（[root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)）。
- 表のセルには、セルの段落スタイル `table` の同じ欄を適用し、`line-breaks`、`space-between`、`space-before`、`space-after`、`align`、字下げ、罫線、背景は適用しない（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。セルの揃えは列の揃えで決める。

ただし、`space-before`、`space-after`、`align` は、`@style caption` や `@style sidenote` を付けた原稿の段落には適用される。

`caption`、`sidenote`、`table` は、`body` の字下げを引き継がない（[golem-driver ADR 0043](golem-driver/adr/0043-caption-sidenote-do-not-inherit-indent.md)、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
組み込みの定義が `indent = "0zw"`、`first-line-indent = "0zw"`、`end-indent = "0zw"` を持ち、書いた値が引き継いだ値に勝つ `based-on` の規則により、`body` の字下げは及ばないからである。
`caption` と `sidenote` に字下げを書けば、キャプションと傍注の本文をその字下げで組む（[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)）。

`caption`、`sidenote`、`table` の三つに書けるキーと書けないキーは次のとおりである。

- 書けないキー：`rule-before`、`rule-after` と、囲みの七つのキー（`background`、`padding`、`border`、`border-width`、`border-style`、`border-sides`、`border-radius`）。`table` には、0 でない `indent`、`first-line-indent`、`end-indent` も書けない
- 書けるキー：`based-on`、`font`、`size`、`line-breaks`、`space-between`、`space-before`、`space-after`、`align`、`aki-set`、`regex-styles`、`kerning`、`tracking`、`proportional-metrics`、`baseline-shift`、`punctuation-width`、`number-title-separator`、`title-format`。`caption` と `sidenote` には、`indent`、`first-line-indent`、`end-indent` も書ける

`table` に 0 でない `indent`、`first-line-indent`、`end-indent` を書くと、`style.toml` でも `@style-def` でも G03144 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
値が 0（`"0zw"`、`"0mm"` など）なら組版は変わらないので、誤りとせず、効果がないことを notice（G03100）で知らせる。
G03100 の位置は、`style.toml` では値、`@style-def` ではそのキーの引数である。

キャプションと傍注の段落は、次のとおり組む（[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)）。
PDF のキャプション（図版、表、コードブロックのもの）と傍注の本文は、段落スタイル `caption` と `sidenote` の字下げ、`space-between`、`line-breaks` を、本文の段落と同じ順序で解決して組む。

- 行長は、部品の内幅である。図版のキャプションは、回り込む図版では図版の幅、一ページに回した図版では枠の長さ、ほかは段の行長、表のキャプションは段の行長、コードブロックのキャプションはブロックの始まりから段の終わりまでの長さ、傍注は傍注の領域の幅である。
- 各行の使える幅は、内幅から、その行の字下げと `end-indent` を引いた長さである。段落の最初の行の字下げは `indent` と `first-line-indent` の和、ほかの行の字下げは `indent` である。
- キャプションの段落は、段落ごとに行を改める。段落のあいだには、`space-between` の数の行を空ける。改行の様式の原稿では、キャプションの一行が一つの段落になる。
- `line-breaks = "keep"` なら、キャプションの原稿の改行と強制改行で行を分け、分けた各行に最初の行の字下げを掛ける。分けた行は一つの段落なので、あいだに `space-between` の行を空けない。`"join"` なら、強制改行の後の行に最初の行の字下げを掛けない。
- 傍注の本文は一つの段落で、強制改行を書けないので、`space-between` と `line-breaks` は傍注の組版を変えない。
- 空けた行を含めた行の数で、キャプションが占める行送りの数と、傍注の高さを決める。行の間隔は、キャプションと傍注の行送りである。
- `align` は、キャプションと傍注には適用しない。

キャプションの字下げ、`space-between`、`line-breaks` は、そのキャプションを含むファイルのスタイルの `caption` から引く（[ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)）。
ファイルのスタイルは、`style.toml` にそのファイルの `@style-def` を重ねたものであり、`@style-def` の無いファイルでは `style.toml` のスタイルである。
傍注の本文も、傍注を含むファイルのスタイルの `sidenote` で組む。

字下げが行の幅を使い切るキャプションと傍注は、diagnostic で知らせる（[ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)）。
部品の内幅を `w`、`indent`、`first-line-indent`、`end-indent` を `s`、`f`、`e`、文字の大きさを `z` とし、行の最も狭い幅 `m` を `w` − `s` − max(0, `f`) − `e` とする。
`w` が `z` 以上で `m` が `z` に満たないとき、字下げが行の幅を使い切るとする。
1 字分に満たない行には、全角の字が一字も収まらないためである。
負の `first-line-indent`（ぶら下げ）は最初の行を広げるだけなので、`m` に入れない。
`w` が `z` に満たないときは、字下げではなく部品そのものが 1 字分より狭いので、対象にしない。
下限を G07025 の 8 字分にしないのは、キャプションと傍注が本文より狭い部品に組むものであり、8 字分に満たない部品の幅そのものは誤りではないためである。
1 字分以上あっても、禁則、欧文の語、改行しない範囲で溢れる行は、今のとおり G07105 が報告する。

- キャプション（G07127）：PDF をターゲットに含む `golem build` が、レイアウトの中で、組む行が一つ以上ある図版、表、コードブロックのキャプション（番号だけのものを含む）を検査する。リストの中のコードブロックの内幅はレイアウトでしか求められないので、検査を一か所にまとめるため、すべてレイアウトの中で行う。置くキャプションごとに一度出し、位置はそのキャプションを持つブロック（`@figure`、表、コードブロック）である。`golem check` と LSP では出さない。
- 傍注（G07128）：傍注の領域の幅は `style.toml` だけで決まるので、`style.toml` と各ファイルのスタイルの `sidenote` を検査する。PDF をターゲットに含むビルドと `golem check` が報告し、LSP は出さない。一回のビルドで高々一度出し、位置は `style.toml` の先頭で、`style.toml` がなければ `manifest.toml` の先頭である。`[sidenotes]` の無い版面と、縦組みの版面では検査しない。

G07127 と G07128 の重大度はプロファイルで変わり、dev では警告、prod ではエラーとする。
書きかけの原稿では組んで結果を見られるようにし、入稿やデプロイのために組む本では、字下げの書き誤りを PDF を書く前に止めるためである。
dev では、二つのコードは PDF を書くかどうかを変えず、行の割り付けも、G07105、G07038 などのほかの diagnostic も変えない。
prod では、どちらかが出れば PDF を書かない。
G07128 は G07025 と違ってレイアウトを止めないので、prod でも、ほかにレイアウトを止める diagnostic が無ければレイアウトを行い、G07127 などのレイアウトの diagnostic を dev と同じに出す。
なるべく多くの誤りを一度に見つけるため、止めるのをできるだけ遅らせるのである。
`golem check` での G07128 の重大度は、`--profile` に従う。

HTML と EPUB でも、キャプション、傍注、表のセルの書体と大きさを CSS に書く。

- `caption` の `font` と `size` を `figcaption, table > caption` の CSS に、`sidenote` の `font` と `size` を `.sidenote` の CSS に書く。表のキャプションにも `caption` の書体と大きさを当てるのは、PDF でも表のキャプションを `caption` で組むためである（[root ADR 0506](adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md)）。
- 表のセルの段落スタイルの `font` と `size` は、`table` を `table:not([class]) th, table:not([class]) td` の CSS に、意味論 IR で指定したほかの段落スタイルを `table.ps-名前 th, table.ps-名前 td` の CSS に書く（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
- `sidenote` の `size` がなければ、HTML の傍注は本文の 0.85 倍の大きさにする。`size` が絶対の大きさで `[page.grid]` の `font-size` も絶対の大きさなら、その比を `em` で書き、`[page.grid]` がなければ `pt` で書く。

HTML と EPUB のキャプションと傍注にも、段落の組み方を CSS で当てる（[root ADR 0506](adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md)）。
EPUB の本文は HTML と同じ書き方で書くので、次のことは二つの出力に共通である。

- 図版、表、コードブロックのキャプションは、段落ごとに `span class="para"` の要素に分け、CSS の `figcaption .para, caption .para { display: block; }` で段落ごとに行を改める。この規則は、図版か、キャプションのある表かコードブロックを持つ本にだけ書く。分け方は PDF のキャプションの段落の列と同じで、図番号と区切り、または `title-format` の書式の字は、PDF と同じ段落の要素に入る。番号があって段落の無いキャプションは、番号だけの要素を一つ持つ。言語を持つ段落は、その要素に `lang` の属性を持つ。表とコードブロックのキャプションは一つの段落なので、要素も一つである。
- `caption` の字下げを、`figcaption .para, caption .para` の規則に、本文の段落スタイルと同じ変換（`indent` を `padding-inline-start` に、`first-line-indent` を `text-indent` に、`end-indent` を `padding-inline-end` に）で書く。`space-between` は、隣り合う段落の要素の `margin-block-start` に書く。
- `caption` が `line-breaks = "keep"` なら、キャプションの段落の要素の中の行を `.line` の要素に分ける。
- 傍注の本文は一つの段落なので、要素を分けず、`sidenote` の字下げだけを `.sidenote` の規則に同じ変換で書く。`sidenote` の `space-between` と `line-breaks` は、PDF と同じく傍注を変えない。
- `caption` と `sidenote` のキーが組み込みの値（字下げは 0、`space-between` は 0、`line-breaks` は `"join"`）のままなら、これらの規則を書かない。ファイルの `@style-def` が `caption` か `sidenote` の値を変えたときは、そのファイルのページに、`style.toml` と違う値の規則を書く。
- `space-before`、`space-after`、`align` は、PDF と同じく、キャプションと傍注に当てない。CSS の字下げと空きは PDF の行の格子に載らないので、ブラウザーと読書環境での見た目が PDF と同じになるとは限らない。

#### コードブロック

段落スタイル `code` は、コードブロック（```` ``` ```` と `@listing`）の書体、大きさ、背景、内側の余白を決める（[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。
コードブロックは常にこの段落スタイルで組む。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `font` | 役割の名前 | `"code"` | コードの書体の役割 |
| `size` | 寸法 | 版面の文字の大きさ | コードの文字の大きさ。`zw` は版面の文字の大きさを一字とする |
| `background` | スウォッチの名前か `false` | なし | 背景の色。書かなければ背景を塗らない |
| `padding` | 寸法 | `"0.5zw"` | 背景の内側の余白。`zw` はコードの文字の大きさを一字とする。上下と左右に同じ量を取る |

`code` は `body` を根にせず、`based-on` を持たない。
`body` の字下げ、正規表現スタイル、アキ量のセットを引き継がないためである。
書けるキーは上の四つと、下の枠の五つのキーだけである。
誤りは次のとおりである。

- ほかのキー（`based-on` を含む）を書くとエラー（G03144）とし、メッセージで書けるキーを示す。
- ほかの段落スタイルの `based-on` に `code` を書くとエラー（G03148）とする。
- 原稿の `@style code` はエラー（G02066）とする。
- `background` のスウォッチが `[color.swatches]` にない場合は G03013、`padding` が負の場合は G03143、寸法として読めない場合は G03006、宣言の無い値の名前の場合は G03257 とする。

ファイルの先頭の `@style-def paragraph code` も、同じキーに限って書ける。

技術書のための枠のキーとして、`code` には `border`（スウォッチの名前、既定なし）と `border-width`（`mm`、`pt`、`Q`、`H`、`in` の寸法、既定 `"0.25pt"`）も書ける（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。
`border-style`、`border-sides`、`border-radius` も、段落の囲みと同じ値で書ける（[ADR 0271](adr/0271-paragraph-backgrounds-and-borders.md)）。
`border-width` を `zw` で書く場合はエラー（G03006）、スウォッチがない場合は G03013 とする。

コードブロックの背景と枠は、段落の囲みと同じ規則と同じ描き方で描く（「段落スタイルの囲み」の PDF の説明）。
ただし、コードの行は本文と別の行送りを持ち、コードの行の全体と上下の `padding` を収める最も少ない数の格子の行を占め、その中央に置かれる。
改ページで分かれた部分ごとに閉じた矩形にし、分かれ目の角は直角にする。
三つのキー（`border-style`、`border-sides`、`border-radius`）を書かなければ、コードブロックの PDF は変わらない。
HTML と EPUB では `pre` に `border` を書き、`border-style`、`border-sides`、`border-radius` は `pre` に書かない。
コードブロックは、段落の囲みとまとめない。

`[code]` と `[code.colors]` の表は、技術書のためのコードブロックの機能を決める（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `number` | 書式 | `"リスト{chapter}-{n}"` | リスト番号の表記 |
| `line-numbers` | 真偽値 | `false` | `numbers` を書かないコードブロックに行番号を付けるか |
| `line-number-color` | スウォッチの名前 | なし | 行番号と折り返した印の色。なければ本文の文字の色 |
| `highlight` | スウォッチの名前 | なし | 強調する行の背景。なければ墨 15% の網 |
| `added`、`removed` | スウォッチの名前 | なし | 差分の追加した行と削除した行の背景。なければ塗らない |
| `wrap-mark` | 文字列 | `""` | 折り返した行の行末に描く印 |
| `continued` | 文字列 | `""` | 改ページで分かれたコードブロックの、分かれる側の末尾に描く文言 |

`[code.colors]` は、字句の種類からスウォッチの名前への表であり、PDF と HTML の色分けに使う。
字句の種類は、skylighting の `TokenType` を kebab-case にした名前（`keyword`、`data-type`、`comment`、`string` など 30 種）である。
表にない種類の字句と、`[code.colors]` を書かない本の字句は、本文の文字の色で組む。
既定を色なしにするのは、本文を墨一色で刷る本が多いためである。

ただし、強調の網の既定だけは、名前を持たないプロセスカラーの墨 15% とする。
強調には行番号や印のような別の手がかりがなく、色を設定しない本で強調が見えなくなるのを避けるためである。
`[code]` の未知のキーは G03136、真偽値でない `line-numbers` は G03142、`[code.colors]` の未知の字句の種類は G03136、差し込みを含まない `number` は G03006、`[color.swatches]` にないスウォッチは G03013 とする。

PDF では、コードブロックを次のように組む。

- 行の送りは、キャプションと同じく本文の行送りと文字の大きさの比を保つ。コードブロックは、コードの行の全体と上下の `padding` を収める最も少ない数の行の格子を占め、その中で行のまとまりを天地の中央に置く。後の本文は格子からずれない。
- `background` があれば、占めた格子の行の領域（最初の格子の行の上の空きから、最後の格子の行の下の空きまで、行の始まりから行長の終わりまで）を、スウォッチの CMYK で DeviceCMYK の矩形として塗り、その上に文字を描く。リストの項目の中では、項目の本文の始まりから塗る。文字は `padding` だけ内側から置く。
- 空白（U+0020）は詰めずに残し、`code` の役割の欧文のフォントの空白の送りで組む（欧文のフォントがなければ和文のフォント）。タブ（U+0009）は、行の文字の始まりから空白の送りの 2 倍ごとに置いたタブの位置のうち、次の位置まで進める。タブの幅は 2 に固定し、設定のキーは設けない。タブの幅 2 はコードブロックの中だけに当て、本文と `[code: ...]` のタブは変えない。
- 両端揃え、ハイフネーション、アキ量のセットの空き、禁則、ぶら下げ組、突き出し、字幅の伸縮、カーニング、正規表現スタイルを使わない。`code` の役割の `features` はシェイピングに渡す。
- 行長から左右の `padding` を引いた幅を超える行は、収まる最後のシェイピングのクラスタの後で折り返す。続きの行は、元の行の行頭の空白とタブの幅に空白の送りの 2 倍を足した位置から始め、その後に空白の送りの 8 倍が残らない場合は空白の送りの 2 倍の位置から始める。折り返した印は描かず、折り返した行のあるコードブロックごとに notice（G07030）を出す。
- 行長から左右の `padding` を引いた幅がコードの文字の大きさの 8 字分に満たない場合はエラー（G07043）とし、一行と上下の `padding` が一ページに収まらない場合はエラー（G07162）とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。`style.toml` だけで決まる最上位のコードブロックの行長の不足は、`golem check` も報告する[^check-pdf]。
- コードの行のあいだ（折り返した続きの行を含む）で改ページと段の改めをしてよい。ただし、分けたどの部分にもコードの行を 2 行以上置き、3 行以下のブロックは分けない（「改ページ」の「コードブロックの分け方」、[root ADR 0811](adr/0811-keep-two-code-rows-at-breaks.md)）。分けた部分ごとに格子の行を占め、背景を塗る。
- 背景、強調と差分の帯、枠のどれかを持つコードブロックの直後の行が、ルビか圏点をコードブロックの側（横組みの上、縦組みの右）に張り出し、その張り出しが背景に届く場合は、コードブロックとその行のあいだに空きの行を一行足す（[golem-driver ADR 0033](golem-driver/adr/0033-ruby-after-code-block.md)）。張り出しは、親文字の字面の端から読みの字面の枠の外側の端、または圏点の外側の端までの距離とし、行の全体で最大のものを取る。行送りを `p`、格子の字面の高さを `h`、枠の太さを `w`（枠がなければ 0）として、張り出しが `(p − h)/2 − w/2` を超えれば届くとする。対象の行は、コードブロックの直後の段落、見出し、定義リストの用語の最初の行と、前に空きの行のない表の見出しの行である。直後に空きの行か改ページがある場合と、直後が図版か別のコードブロックの場合は足さない。足した空きの行は段の先頭では空きを取らないので、コードブロックが段の終わりで終われば、直後の行は次の段の先頭に置く。
- 空行は、先頭と末尾のものも、中身のない一行として残す。
- 縦組みの本では、ほかの本文と同じく縦組みで組み、欧文は UAX #50 で回転する。タブの位置と折り返しは天からの距離で測る。

技術書の機能（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）は、PDF で次のように組む。
コードブロックの領域は、行の始まりの側から、内側の余白、行番号の列、差分の印の列、コードの列、内側の余白に分ける。
どの列も、コードの文字の大きさとコードの役割のフォントで組む。

- 行番号の列の幅は、そのコードブロックの最大の行番号を組んだ幅とし、各番号を列の終わりにそろえ、列の後に空白の送りの 2 倍を空ける。折り返した続きの行には番号を置かない。縦組みでも行の方向に置く。
- 差分の印の列の幅は空白の送りの 2 倍とし、`+` と `-` を列の始まりに置く。変わらない行には何も置かない。
- G07043 の行長の不足は、行長から左右の `padding`、行番号の列と空き、差分の印の列、`wrap-mark` の幅を引いた幅で検査する。
- `file` があれば、最初の部分の先頭に一行を足し、ファイル名をコードの列の始まりに置く。この行と最初のコードの一行は同じページに置き、改ページの後の部分には繰り返さない。
- キャプションは、リスト番号、区切り（「目次と文書構造の参照」の節の番号と題のあいだの区切り、[golem-driver ADR 0042](golem-driver/adr/0042-listing-caption-number-separator.md)）、キャプションを、背景の外のコードブロックの上に、段落スタイル `caption` の `font` と `size` で、行送りの比を保って組む。キャプションは行の格子の上から始め、最後の行の後からコードブロックの格子の行を占める。キャプションと最初のコードの一行が同じページに収まらなければ、キャプションごと次のページに送る。
- 強調する行と、`added` か `removed` の色を持つ差分の行は、その行（折り返した続きの行を含む）のコードの行送りの帯を背景の左右いっぱいに、背景の上、文字の下に塗る。強調と差分が重なれば強調の色で塗る。
- 言語の名前が skylighting の構文にあれば、HTML と同じく字句に分け、`[code.colors]` の表にある種類の字句の文字の色だけを変える。構文にない言語と、字句に分けるのに失敗した場合は、色を付けずに組み、diagnostic を出さない。
- 注釈の印は丸数字（① は U+2460、㉑ は U+3251、㊱ は U+32B1 から）で描き、同じ行の複数の印は空白の送り一つ分を空けて並べる。印を持つ行の行末の最大に空白の送りの 2 倍を足した位置から並べて、どの印もコードの列に収まれば、すべての印をその位置にそろえる。収まらなければ各行の行末から空白の送りの 2 倍の後に置き、それでも収まらない行は印の前で折り返し、続きの行の始まりの位置に置く。
- `wrap-mark` が空でなければ、次の行に続く各行の行末に、その文字列をコードの列の終わりにそろえて描き、その幅の分だけ折り返しの幅を狭める。
- `continued` が空でなければ、改ページで分かれたコードブロックの最後の部分のほかの各部分の末尾に一行を足し、その文字列をコードの列の終わりにそろえて描く。この行もその部分が占める格子の行に数え、コードの一行、この行、上下の `padding` が一ページに収まらなければ G07162 とする。

#### 本文の中のコード

本文の中のコードの見た目は、コードの文字スタイルの三つのキーで決める。
背景と余白は `background` と `padding` で決める（[golem-driver ADR 0029](golem-driver/adr/0029-inline-code-background.md)）。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `background` | スウォッチの名前か `false` | 段落スタイル `code` の `background` | 背景の色。`false` は背景を塗らない |
| `padding` | 寸法 | `"0.25zw"` | コードの前後に取る、行の方向の余白。`zw` はその文字スタイルの文字の大きさを一字とする |

改行の印は `wrap-mark`（文字列）で決める（[golem-layout ADR 0034](golem-layout/adr/0034-line-breaks-between-japanese-characters-in-inline-code.md)）。
既定は `"⏎"`（U+23CE）[^wrap-mark-default]であり、`""` を書けば印を描かない。

三つのキーは、文字スタイル `code` と、`based-on` をたどって `code` に行き着く文字スタイルにだけ書ける。
ほかの文字スタイルに書くとエラー（G03144）とする。
型は文字スタイルの全体に持たせ、実装をコードに絞る（「設計原則」の「広い型、狭い実装」）。
三つのキーは、ほかのキーと同じく `based-on` でキーごとに引き継ぐ。
ファイルの先頭の `@style-def character` にも、同じ条件で書ける。

`background` を書かなければ段落スタイル `code` の `background` を使い、そこにもなければ背景を塗らない。
`background = false` は、段落スタイルの背景を引き継がないことを表し、`true` はエラー（G03006）とする。
`background` のスウォッチが `[color.swatches]` にない場合は G03013、`padding` が負の場合は G03143、寸法として読めない場合は G03006、宣言の無い値の名前の場合は G03257 とする。
`color`（文字の色）と `background` は一緒に書ける。

`padding` は背景の有無によらず有効で、背景がなければコードの前後の空きとして見える。
そのため、余白の既定 `0.25zw` は、本文の中のコードを持つすべての本の行の分け方を変えうる。

[^wrap-mark-default]: ADR は既定を `"↩"`（U+21A9）としたが、二つのマニュアルのコードの書体（Noto Sans JP と Source Code Pro）がその字形を持たないので、ADR の定めに従い、Noto Sans JP が字形を持つ U+23CE を既定にした（[golem-layout ADR 0036](golem-layout/adr/0036-record-what-the-implementation-of-0034-decided.md)）。

PDF では、本文の中のコードの背景と余白を次のように扱う。

- 一つの `[code: ...]`（同じ背景と余白のコードの文字が続く範囲）の、空白でない最初の部品の前と空白でない最後の部品の後に、`padding` の幅を足す（[golem-layout ADR 0048](golem-layout/adr/0048-put-the-padding-of-inline-code-on-its-first-and-last-pieces-that-are-not-spaces.md)）。足した幅は箱の送りと行分割の幅に入り、箱の中の字は前の余白の分だけ後ろから描く。余白とコードの文字のあいだでは改行しない。空白だけのコードには余白を足さない。
- コードの最初か最後にある空白（引数の端の空白は読むときに除かれるので、バックスラッシュで残した空白）は、グルーのまま余白の外に残り、背景の外に置かれる。`[code: あ\ ]` は、`あ` の前後に余白を持つ背景の後に、塗らない空白が続く。HTML と EPUB では、端の空白も `<code>` の中にあるので、背景の内側に入る。
- コードの前後の空き（アキ量のセットの空き、和欧間の空き）は、端の文字のクラスで決め、余白の外に置く。ルビの読みは、コードの字にも余白にもかけない。
- 背景は、行ごとに、同じ背景を持つ箱の並びを一つの矩形で塗る。行の方向は、並びの最初の箱の始まり（前の余白を含む）から最後の箱の終わり（後の余白を含む）までで、並びの中の空白も塗る。行と直交する方向は、その行の字面（横組みでは行の大きさの字面の上端から下端、縦組みでは中心線から左右に行の大きさの半分）である。
- コードが空白か `/` の後で次の行に分かれた場合は、行ごとに別の矩形を塗る。前の余白は最初の行の始まりにだけ、後の余白は最後の行の終わりにだけあり、分かれた側は箱の端で切る。
- 背景はその行の文字より先に、スウォッチの CMYK を DeviceCMYK で塗る。ルビの読みと圏点は字面の外に描くので、背景と重ならない。
- 背景は、本文の段落、見出し、キャプション、表のセル、脚注、傍注の行の中のコードに適用される。柱とノンブルにも、`code` か、`based-on` をたどって `code` に行き着く文字スタイルを指定すれば、横組みの本文の行と同じ規則で背景を描く（[Golem ADR 0410](adr/0410-draw-decorations-of-running-heads-and-folios.md)）。
- 背景のスウォッチは、golem preflight の使ったスウォッチに入り、総インキ量の検査（G09015）の対象になる。

文字スタイル `code` と、`based-on` をたどって `code` に行き着く文字スタイルの文字は、PDF で本文と違う規則で行に分ける。
ハイフネーションとカーニングはかけない。
中の文字のあいだにはアキ量のセットの空きを入れず、前後の文字との空きは端の文字のクラスで決める。

欧文の字どうしのあいだで改行してよい位置は、空白、`/` の後、`_` の連なりの後、`-` と `.` の連なりの後に限る。
どこで改行しても、ハイフンを描かない。

- `/` の後の罰点は 0 である。
- `_` の連なりの後の罰点は 100 である。ただし、`_` の連なりのうち、空白で区切ったコードの最初と最後の連なりの後では改行しない（[golem-layout ADR 0031](golem-layout/adr/0031-line-breaks-after-low-lines-in-identifiers.md)）。
- 文字スタイル `code`（`url` でない）では、`-` か `.` が一字以上続いた連なり（`--`、`...`、`-.` も一つの連なり）の後でも、罰点 100 で改行できる（[golem-layout ADR 0045](golem-layout/adr/0045-break-inline-code-after-hyphens-and-full-stops-to-avoid-loose-lines.md)）。連なりの前と後に空白で区切った同じ並びの字があり、その二つの字がどちらも欧文の字で、`/` でも `_` でもなく、ともに数字（`0` から `9`）ではないときに限る。たとえば、`attest-build-provenance` は `attest-` と `build-` の後で改行できる。`-n`、`.wasm`、`foo.`、`a/-b` の `-` の後、`1.0.0`、`0.5zw`、`2026-11-09` では改行しない。連なりの後の字が和文の字のところは、次の段落の和文の改行の規則による。

隣り合う二つの字の少なくとも一方が和文の字であれば、本文と同じ禁則に当たらない限り、罰点 0 で改行できる（[golem-layout ADR 0034](golem-layout/adr/0034-line-breaks-between-japanese-characters-in-inline-code.md)）。
これは、和文の字どうしのあいだにも、和文と欧文の字の境にも当てる。
禁則は、段落の禁則の強さによる行頭禁則、行末禁則、分離禁止文字の連続である。
和文の字は、区間の言語で決めた字のクラスが欧文でない字である。
ASCII の字は、記号（`"`、`(`、`:`、`=` など）も含めてすべて欧文の字（JLReq の cl-27）として扱う。
欧文の区間の中の両用の字は欧文の字とし、禁則の判定だけは和文のクラスで行う。

`/` の後と `_` の連なりの後で、後の字が和文の字のところは、禁則に当たらなければ候補を一つだけ置く。
罰点は `/` の後が 0、`_` の後が 100 である。
`_` の後では、空白で区切ったコードの最初と最後の連なりの後という除外によらず候補を置く（`_あ`）。
後の字が行頭禁則の字であれば、`/` と `_` の後でも改行しない（`a/。`）。
コードの和文の字は、字（基底の字と後に続く結合文字）ごとの箱にし、箱の幅はその字の送りにトラッキングを足した値とする。
コードの中の改行でも、行の端に余白（`padding`）を足さない。
文字スタイル `url` には、この和文の改行を当てない。

本文の中のコードの空白は、コードの書体の空白の送りにトラッキングを足した固定の幅で組み、両端揃えのために伸び縮みさせない（[golem-layout ADR 0017](golem-layout/adr/0017-spaces-inside-inline-code.md)）。
空白の位置では改行でき、行末に来た空白は捨てる。
ただし、空白の後の字が行頭禁則の字か、前の字が行末禁則の字なら、その空白では改行しない（[golem-layout ADR 0038](golem-layout/adr/0038-kinsoku-across-spaces-of-inline-code.md)）。
段落の終わりと強制改行の前の空白も、語間の空白と同じく行分割の前に捨てる（[golem-layout ADR 0037](golem-layout/adr/0037-drop-spaces-of-code-before-the-end-of-a-paragraph.md)）。
行の不足は、行の中のほかのグルー（和文の字のあいだ、和欧間の空き、コードの外の語間の空白）が受け持つ。
コードだけでできた行のように伸びるグルーのない行は、両端揃えにせず、自然な幅のまま行頭に寄せる。
文字スタイル `url` の空白は、本文の語間の空白と同じく伸び縮みする。

空白でない候補（和文の字の前後、`/` の後、`_` の連なりの後、`-` と `.` の連なりの後）で改行した行の行末には、コードの文字スタイルの `wrap-mark` の印を描く。
空白で改行した行には描かない。
印は、コードの字の大きさの 3/5 の大きさで、コードの色の半分の色で描く（[golem-layout ADR 0042](golem-layout/adr/0042-draw-the-wrap-mark-of-inline-code-small-and-light.md)）。
印の幅は、候補の罰点の幅として行分割に入れ、印を描いた行も行長に収める。
印は PDF の構造木に入れない（アーティファクト）。
縦組みでは、字形の印は欧文の字だけからなるとき回転し、そのほかは正立で描く。
HTML と EPUB には印を出さない。

印の描き方は、`wrap-mark` の値によって変わる（[golem-layout ADR 0042](golem-layout/adr/0042-draw-the-wrap-mark-of-inline-code-small-and-light.md)）。
値がちょうど `"⏎"` のとき（既定も、利用者がそう書いた本も）、印は書体の字形でなく、細い線の `↵` の形の図形で描く。
図形は、一辺 W（コードの字の大きさの 3/5、sp で切り捨てる）の正方形に置き、線の太さはコードの字の大きさの 1/20（正方形の 1/12）とする。
正方形の左下を (0, 0)、右上を (1, 1) とし、横組みの向きで書くと、図形は次の部分からなる（t は線の太さ）。

- 縦の線：中心線 x = 0.82 の、y = 0.30 − t/2 から 0.80 までの長方形
- 横の線：中心線 y = 0.30 の、x = 0.12 + t から 0.82 + t/2 までの長方形
- 開いた矢じり：先端 (0.12, 0.30) から (0.36, 0.48) と (0.36, 0.12) への、太さ t の二本の線

各部分は、制御点を両端に置いた直線の辺の、塗った閉じたパス（`FilledPath`、[root ADR 0437](adr/0437-paths-and-the-box-model.md)）で描く。
座標は有理数で計算し、sp に変えるときに切り捨てるので、x86-64 と aarch64 で同じ座標になる。
横組みでは、正方形は印の位置から行の方向に W だけ取り、その中心をコードの字の基準線より (0.88 − 1/2) ×（コードの字の大きさ）だけ上に置く。
縦組みでは、正方形は印の位置から行の方向（下）に W だけ取り、行と直交する方向は行の中心線に中心を置き、図形を正方形の中心のまわりに時計回りに 90 度回して描く。
図形の印の幅は W である。

`"⏎"` でない値は、その文字列の字形で描き、字の大きさをコードの字の大きさの 3/5（sp で切り捨てる）とする。
印の幅は、その文字列の送りをその大きさで測った量である。
横組みでは、字形の印の仮想ボディの中心がコードの字の仮想ボディの中心と同じ高さに来るよう、基準線を (1 − 3/5) × (0.88 − 1/2) ×（コードの字の大きさ）だけ上げる。
縦組みの正立の字形の印は、原点を印の仮想ボディの上辺の中央に置く。
回転する字形の印は、その大きさのコードの回転した字と同じく、基準線を行の中心線から（印の字の大きさ）の 3/10 だけ左に置く。
行の方向の位置は印の位置のままで、印の前に空きを足さない。

印の色は、図形も字形も、コードの字の色のスウォッチの C、M、Y、K の各値を半分にして切り捨てた、名前を持たないプロセスカラーとする。
コードに色がなければ墨 50% で描き、色の付いた区間の中のコードでは、その区間の色を半分にする。
そのため、印の総インキ量はコードの色の総インキ量を超えない。
大きさの比（3/5）、線の太さ（1/20）、色の比（1/2）は固定の値であり、変えるキーはない。
コードブロックの `[code]` の `wrap-mark` は、この描き方によらず、その文字列の字形をコードの字の大きさで描く。

#### 字下げ

段落スタイルの字下げは、`indent`、`first-line-indent`、`end-indent` の三つのキーで決める（[docs/adr/0006](adr/0006-paragraph-indent.md)、[docs/adr/0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md)）。

- `indent`：すべての行の始まりの字下げ（InDesign の左インデント）。
- `first-line-indent`：最初の行に `indent` へ加える量（1 行目左インデント）。負ならぶら下げになる。
- `end-indent`：すべての行の終わりの側の字下げ（InDesign の右インデント）。負の値は書けず、G03143 とする。

始め括弧類で始まる段落の最初の行は、`opening-indent` でも変わる（この節の後の段落）。

`indent` と `first-line-indent` は行の始まりの側から測るので、縦組みでは天からの距離になる。
`end-indent` は、縦組みでは地からの距離になる。
`zw` は段落の文字の大きさを一字とする。

PDF の行長は、最初の行が「段の行長 − `indent` − `first-line-indent` − `end-indent`」、ほかの行が「段の行長 − `indent` − `end-indent`」である。
`opening-indent` で最初の行の始まりを変えた段落では、最初の行の `indent` と `first-line-indent` の和の代わりに、変えた後の始まりを引く。
回り込ませる図版の脇の行では、脇の行の長さから同じく引く。

字下げの誤りは次のとおりである。

- `indent` と `first-line-indent` の和が負になる段落スタイルはエラー（G03012）とする。
- 「段の行長 − `indent` − max(0, `first-line-indent`) − `end-indent`」が段落の文字の大きさの 8 字分に満たない段落スタイルは、PDF でエラー（G07025）とする。
- 回り込ませる図版の脇で、字下げを引くと行が残らない段落も、`end-indent` を引いた長さで判定する（G07028）。

G07025 は `style.toml` だけで決まるので、PDF をターゲットに含むビルドと `golem check`[^check-pdf] が報告し、位置は `style.toml` の先頭とする（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。
G07025 は、段落に字下げを掛ける段落スタイルだけを検査する（[golem-driver ADR 0043](golem-driver/adr/0043-caption-sidenote-do-not-inherit-indent.md)）。
字下げをしない `table`、段の行長でなく部品の内幅で組む `caption` と `sidenote`、G07043 が検査する `code`、G07117 が検査する `toc-1` から `toc-6` は除く。
`caption` と `sidenote` の字下げは、部品の内幅で G07127 と G07128 が検査する（[ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)、「組み込みの段落スタイル」の節）。
一つの段落スタイルの字下げが大きすぎるとき、それを `based-on` で引き継ぐほかの段落スタイルにも G07025 を出す。

`line-breaks = "keep"` の段落では、改行で区切った各行が、段落の始まりと同じく最初の行の字下げを受け、折り返した部分は `indent` の位置から始まる。
組み込みの `verse` は `indent = "2zw"`、`first-line-indent = "-2zw"` で、各行の折り返した部分をぶら下げる。

字下げと行揃え（`align`）は、文書の最上位の段落、`@style` の本体の段落、定義リストの説明の段落に適用される。
リストの項目の中の段落と、図版のキャプション、脚注と傍注の本文、表、見出し、目次、索引、参考文献には適用されない。
ただし、キャプションと傍注の本文には、どの出力でも `caption` と `sidenote` の字下げを適用する（[ADR 0367](adr/0367-caption-sidenote-paragraphs.md)、[root ADR 0506](adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md)、「組み込みの段落スタイル」の節）。
PDF のテキストフレームの段落には、行揃えだけを適用する（「フレームに文字を組む」の節、[root ADR 0624](adr/0624-align-the-lines-of-text-frames.md)）。

リストの項目の段落は、段落スタイルの字下げを受けず、リストの字下げで組む（[golem-driver ADR 0013](golem-driver/adr/0013-list-indents.md)）。
PDF では、項目の印を行の始まりにぶら下げ、項目の二行目以降、二つ目以降の段落、項目の中のコードブロックと定義リストの行を、本文の始まりにそろえる。
入れ子のリストは、外の項目の本文の始まりから下げる。
段落スタイルの `font`、`size`、`space-between` は、リストの項目の段落にも適用される。

字下げの既定は 0 である。
既定で一字下げると、段落の先頭に全角の空白を書いた既存の原稿が二字下がるためである。
`[paragraph-styles.body] first-line-indent = "1zw"` のように字下げを指定する場合は、原稿の先頭の全角の空白を消す。
全角の空白と併用すると二重に下がり、処理系はそれを指摘しない。

段落の先頭の始め括弧類の位置は、字下げの方法で変わる。
全角の空白で字下げした段落の先頭の始め括弧類は、全角の空白の直後に置かれる。
`first-line-indent` で字下げした段落の先頭の始め括弧類の位置は、次に書く `opening-indent` で決まる。
どちらの方法でも、既定のアキ量のセットは、折り返した行の行頭の始め括弧類の前を空けない。

段落スタイルの `opening-indent` は、始め括弧類で始まる段落の最初の行の、括弧の前の空きを決める（[ADR 0374](adr/0374-paragraph-style-controls.md)、[root ADR 0788](adr/0788-set-opening-brackets-half-an-em-down-by-default.md)）。
値は `"normal"`、`"half"`、`"tight"` のどれかで、`body` の既定は `"tight"` であり、`based-on` で引き継ぐ。
ほかの値は G03006、文字列でない値は G03142 とする。
`@style-def` にも、同じキーを同じ検査で書ける。

PDF の括弧の前の空きは、最初の行の字下げと、アキ量のセットの空きの和である。
アキ量のセットの空きは、`paragraph-start` と `opening` の組の規則が決め、既定のセットでは二分である（「アキ量のセット」の節）。
この空きは伸縮するので、行を詰めるときに 0 まで縮む。
`first-line-indent = "1zw"` で既定のセットなら、括弧の前の空きは次のとおりである。

| `opening-indent` | 最初の行の字下げ | アキ量のセットの空き | 括弧の前の空き |
| --- | --- | --- | --- |
| `"normal"` | 1 字 | 二分 | 1.5 字。行を詰めると 1 字まで縮む |
| `"half"` | 0.5 字 | 二分 | 1 字。行を詰めると 0.5 字まで縮む |
| `"tight"`（既定） | 0.5 字 | 置かない | 0.5 字。行を詰めても空けても変わらない |

最初の行の字下げは、値ごとに次の式で決める。
式では、`first-line-indent` を f、段落の文字の大きさの半分を h、アキ量のセットの `paragraph-start` と `opening` の組の最適の空きを a とする。

- `"normal"`：f をそのまま使う。
- `"half"`：`max(min(f, 0), f - h)` とする。f から h を引き、下限は 0 とする。f がはじめから負（ぶら下げ）なら、f をそのまま使う。たとえば f が `"0.25zw"` なら 0、`"-1zw"` なら `"-1zw"` になる。
- `"tight"`：f が 0 より大きければ `max(a, f - h)` とし、その段落では a の空きを置かない。f が 0 以下なら、`"normal"` と同じに組む。たとえば既定のセットで f が `"0.25zw"` なら 0.5 字、`"2zw"` なら 1.5 字になる。

どの値でも、二行目からの行の始まりは変えない。
縦組みと横組みは同じに扱う。

始め括弧類かどうかは、段落の先頭の字の分類（「アキ量のセット」の節の `opening`）で決める。
先頭の字は、文字スタイル、圏点、色、リンク、言語の範囲、ルビの親文字の中の字も数え、索引の印のように字を持たない要素は飛ばす。
`[aki]` で始まる段落は先頭の字が無いものとし、`opening-indent` を当てない。
`line-breaks = "keep"` の段落では、最初の行の字下げを受ける行のそれぞれを、その行の先頭の字で決める。

`opening-indent` は、文書の最上位の段落、`@style` の本体の段落、定義リストの説明の段落に当たる。
見出し、目次、索引、リストの項目、表、脚注の本文、フレームの中の段落、キャプション、傍注の本文には当たらない。

HTML と EPUB でも、`opening-indent` は、始め括弧類で始まる段落の最初の行の字下げを決める（[root ADR 0469](adr/0469-opening-indent-in-html-and-epub.md)、[root ADR 0788](adr/0788-set-opening-brackets-half-an-em-down-by-default.md)）。
HTML と EPUB にはアキ量のセットが当たらず、括弧の字形が全角の枠の中に持つ二分の余白が、PDF の既定のセットの二分に当たる。
そのため、`"half"` の字下げは PDF と同じ `max(min(f, 0), f - h)`、`"tight"` の字下げは余白の分を引いた `max(0, f - 1em)` とする。
f が `"1zw"` の `"tight"` なら字下げは 0 で、字形の余白が 0.5 字の空きになる。
自分のアキ量のセットで a を変えても、HTML と EPUB の字下げは変わらない。
括弧の字形に余白が無いフォントや、余白を詰める字形の機能を使うと、f が `"1zw"` の `"tight"` の括弧は天付きになる。

先頭の字が始め括弧類かどうかは、PDF と同じく、先頭の字とその字の区間の言語で決める。
`"half"` の段落と、f が 0 より大きい `"tight"` の段落のうち、始め括弧類で始まるものの `p` には、属性 `data-opening` を足す。
class ではなく属性で示すので、class の無い `p` を選ぶ `body` の規則は、そのまま当たる。
その段落スタイルの CSS には、`p.ps-<名前>[data-opening]`（`body` では `p[data-opening]`、ファイルの段落スタイルではファイルの class の下）の規則で、`text-indent` を書く。
`first-line-indent` が `zw` なら、出力の側で計算した `em` の値を書き、絶対の長さなら、CSS の `max(min(f, 0em), f - 0.5em)`（`"half"`）か `max(0em, f - 1em)`（`"tight"`）を書く。
`"normal"` の段落スタイルと、f が 0 以下の `"tight"` の段落スタイルには、`data-opening` も規則も書かない。
ブラウザーの `em` は段落の文字の大きさなので、半角分は PDF と同じ長さになる。
`line-breaks = "keep"` の段落は HTML では一つの `p` なので、`data-opening` は段落の先頭の字で決め、規則は最初の行（`> .line:first-child`）にだけ当たる。
リストの項目の中の段落は字下げを持たないので、`data-opening` を足さない。
脚注と後注の本文、キャプション、傍注の本文にも足さない。

プレーンテキストでは、`indent` と `first-line-indent` がどちらも `zw` で書かれている場合に限り、行の先頭に全角の空白を置く（[docs/adr/0049](adr/0049-plain-text-indent-after-hard-break.md)）。

- 段落の最初の行には、二つの和の整数部の数を置く。
- `line-breaks = "keep"` の段落では、`LineBreak` の後の各行にも同じ数を置く。
- それ以外の段落では、強制改行の後の行に `indent` の整数部の数を置く。

#### 行揃え

段落スタイルの `align` は段落の行揃えであり、値は `distributed` を除いて InDesign の行揃えの名前を kebab-case にしたものである（[docs/adr/0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md)）。
`distributed` は、InDesign の行揃えに無い値である（[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)）。
既定は `"left-justified"` である。

| 値 | 最後のほかの行 | 最後の行 | InDesign |
| --- | --- | --- | --- |
| `left` | 行の始まりに寄せる | 行の始まりに寄せる | 左揃え |
| `center` | 中央に置く | 中央に置く | 中央揃え |
| `right` | 行の終わりに寄せる | 行の終わりに寄せる | 右揃え |
| `left-justified` | 両端を揃える | 行の始まりに寄せる | 均等配置（最終行左揃え） |
| `center-justified` | 両端を揃える | 中央に置く | 均等配置（最終行中央揃え） |
| `right-justified` | 両端を揃える | 行の終わりに寄せる | 均等配置（最終行右揃え） |
| `fully-justified` | 両端を揃える | 両端を揃える | 両端揃え |
| `towards-spine` | ノドの側に寄せる | ノドの側に寄せる | ノド側に揃える |
| `away-from-spine` | 小口の側に寄せる | 小口の側に寄せる | 小口側に揃える |
| `distributed` | 書記素のあいだを均等に空ける | 書記素のあいだを均等に空ける | なし |

縦組みでは、`left` を天付き、`right` を地付きと読む。
ほかの値は G03006 とする。
揃えの基準は、字下げを引いた後の行の領域であり、`center` はその中央に置く。
ぶら下げた段落では、最初の行と折り返した行とで領域が違うので、中央の位置も行ごとに違う。

両端を揃えない行は、`left`、`center`、`right`、ノド側と小口側の揃えの段落の行と、均等配置の段落の最後の行である。
これらの行は自然な幅で組み、行の領域と内容の幅の差を置く。
`left` なら差を行の終わりの側に、`right` なら行の始まりの側に、`center` なら両側に半分ずつ置く。
差が奇数の sp なら、余りの 1sp を行の終わりの側に置く。

`left`、`center`、`right`、ノド側と小口側の揃えの段落は、LaTeX の `\raggedright` と同じ方法で行に分ける。
段落の中のグルーの伸びを 0 にし（縮みとアキ量のセットの詰めは残す）、各行の端に `filStretch` の伸びを足す。
どの行も不良度が 0 になるので、行分割は行の数とペナルティの和が最も小さい分け方を選ぶ。
字幅の伸縮は使わない。
禁則、ぶら下げ組、突き出し、ハイフネーションは使うが、伸びを使わない行では、分綴よりも次の行に送る分け方が選ばれやすい。

均等配置の三つの値は、最後のほかの行を両端揃えで組む。
`fully-justified` は、最後の行の段落の終わりのグルーの伸びを 0 にして、最後の行もほかの行と同じく行の領域いっぱいに伸ばす。
行の分け方は `left-justified` と同じである（[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。
伸びるグルーを持たない最後の行（欧文の一語だけの行など）は伸ばせないので、行の始まりに寄せる。
`line-breaks = "keep"` の段落は、改行で区切った一行ずつを単位として揃え、`fully-justified` は各単位の最後の行も伸ばす。

`distributed` の段落は、字形の伸縮を使わずに、`left-justified` と同じ方法で行に分ける。
そのうえで、行の長さから行の内容の自然な幅を引いた余りが 0 以上の行は、最後の行と強制改行の行も含めて、余りを書記素のあいだに均等に配る。
自然な幅は、行末のハイフンの幅とぶら下げた約物の突き出しを含めて、ほかの揃えの行の余りと同じく数える。
書記素と配り方は字取り（「字取り」の節）と同じで、PDF では字取りと同じ処理（`fitItems`）を行ごとに使う。
両端には空きを置かず、sp の余りは始めのあいだから 1 sp ずつ足し、書記素が一つの行は行の中央に置く。
字取りと違い、行末のハイフンは捨てずに一つの書記素として数え、ぶら下げた約物は突き出したまま、その約物を除く書記素で配る。
余りが負の行（行分けで縮めた行）は、`left-justified` と同じく縮めて組み、空きを配らない。
`[fill]` のある行は「行の中の寄せと均等割り付け」の節の規則で組み、書記素のあいだに空きを配らない。
欧文の語の中も、和文の字のあいだと区別せずに空ける。
`distributed` は、ほかの `align` の値と同じ箇所（段落と、`paragraph-style` で段落スタイルを結び付けた見出しと、PDF のテキストフレームの段落）で使い、`align` を使わない箇所（脚注、傍注、キャプションなど）では使わない。
`fit-characters` を持つ段落では `fit-characters` を先に当て、`distributed` は字取りに組んだ行を `left` と同じく置く。
HTML と EPUB では、`text-align: justify`、`text-align-last: justify`、`text-justify: inter-character` を書く。

`towards-spine` と `away-from-spine` は横組みの本で、行を、その行が置かれたページのノドの側か小口の側に寄せる。
行の分け方は `left` と同じである。
ページが決まった後に、ノドの側（柱と傍注と同じく `[page]` の `binding` とページの番号の偶奇から決める）が左なら、`towards-spine` を `left`、`away-from-spine` を `right` と同じ位置にずらす。
ノドの側が右なら逆にする。
ずらしても改ページは変わらず、二つのページにまたがる段落では、ページごとに寄せる側が変わる。
段組みの版面でも、段によらずページのノドの側に寄せる。

左右固定モードでは書字方向によらず、この二つを G03144 とし、G03118 を重ねない（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
未使用の段落スタイルと原稿内の `@style-def` も検査し、継承した禁止値はその値を書いた継承元の位置で一度だけ報告する。
見開きモードの縦組みの本でこの二つを書くと、エラー（G03118）とする。
縦組みの行は天から地へ進み、ノドと小口が行の方向に交わらないためである。
位置は `align` の値（`@style-def` ではそのキーの引数）とする。

#### ドロップキャップ

段落スタイルの `drop-lines = n` は、段落の先頭のテキストの一書記素を、n 行の高さのドロップキャップとして組む（[root ADR 0465](adr/0465-drop-caps.md)）。
`drop-lines` は 0 より大きい整数であり、0 以下の整数は G03143、整数でない値は G03142 とする。
字と本文のあいだの空きは、0 以上の寸法の `drop-gap` で指定し、既定は 0 である。

横組みの欧文の字は、キャップハイトの上端を一行目のキャップハイトの上端に、ベースラインを n 行目のベースラインにそろえる。
和文の字と縦組みの字は、仮想ボディの外側の辺を、一行目の仮想ボディの始まりの辺と n 行目の終わりの辺にそろえる。
書体は `initial-style` の文字スタイルのものを使い、`initial-style` が無ければ段落のものを使う。
`initial-style` の文字の大きさは使わない。

一行目から n 行目までの本文の幅は、字の送り幅と `drop-gap` の和だけ短くする。
回り込む図版の脇では、図版の分だけ短くした幅から、さらにこの和を引く。
段落の行が n 行より少なければ空の行を足す。
補った空行も含め、先頭 n 行のあいだでページと段を分けない（[root ADR 0476](adr/0476-reject-drop-caps-that-cannot-fit-an-empty-column.md)）。
`first-line-indent` と `opening-indent` は当てず、`indent` はどの行にも当てる。

現在の段に収まらなければ、同じページの次の段と次のページを、通常のページ分割の順に調べる。
回り込みを離れて行の幅が変わる場合は組み直す。
`@page-lines` による一時的な縮小や前から持ち越した注だけを理由に、生成を失敗にしない。
合法な `@page-lines` の拡張によって現在の段に収まる場合は、その段に置く。

通常の空段は、その段落の版面から既存の本文と持ち越した注を除き、`@page-lines` の一時的な調整を 0 にした段とする。
同じページの残りの段にも置けず、次のページの通常の空段にも置けない場合は、G07145 で PDF の生成を止める。
配置の判定には、段落自身の行送り、補った空行、必要な脚注と区切り、囲みの余白を含める。
一般の保持指定を満たせない場合と異なり、先頭 n 行を分割して生成を続けない。
脚注自体が配置できないなど、保持とは独立した失敗は既存のコードを保つ。
G07145 の後は、生成する対象に選ばれた印刷用 PDF と画面用 PDF、およびそれぞれのページ情報を残さない。
ほかの媒体の既存の成果物は、この PDF の失敗だけでは消さない。
HTML と EPUB だけを生成する場合は、PDF の容量を判定しない。

当てるのは、文書の最上位の段落と、結果をその場に置く本体（`@style` など）の中の段落と、PDF のテキストフレームの中の段落である（フレームは [root ADR 0510](adr/0510-drop-caps-in-text-frames.md)）。
リストの項目、表のセル、キャプション、注と、見出しには当てず、diagnostic も出さない。
フレームの中の段落の組み方は、「フレーム」の「フレームに文字を組む」の節に書く。
`line-breaks = "keep"` の段落では、最初の行の部分にだけ当てる。
始め括弧や引用符で始まる段落は、その字をドロップキャップにする。
ルビや縦中横など、テキストでないインラインで始まる段落はドロップキャップを組まず、段落ごとに一つ G07143 を出す。
フレームの中の段落にも、同じく出す。
空の段落はドロップキャップを組まず、diagnostic も出さない。

HTML と EPUB では、その段落スタイルの段落の `::first-letter` に、`initial-letter: <n>` と `margin-inline-end: <drop-gap>` を書く。
当てない段落と、テキストでないインラインで始まる段落には `data-no-drop` を付け、`:not([data-no-drop])` で規則から外す。
フレームの中の段落は、PDF でドロップキャップを組むかどうかによらず、`data-no-drop` を付ける（[root ADR 0510](adr/0510-drop-caps-in-text-frames.md)）。
HTML と EPUB にはフレームの位置と形が無いので、フレームの段落のドロップキャップは PDF との差として残る。
ブラウザーの組み方は PDF と同じにならない。

#### 字取り

段落スタイルの `fit-characters` は、一行の段落を、段落の文字の大きさの指定した字数分の幅に組む（[root ADR 0466](adr/0466-fit-characters.md)）。
この幅を、字取りの幅と呼ぶ。
値は 0 より大きい整数で、`based-on` で引き継ぐ。
0 と負の数は G03143、整数でない値は G03142 とする。
`@style-def` にも、同じキーを同じ検査で書ける。

空きを配る単位を、ここでは書記素と呼ぶ。
書記素は、和文の一字、欧文の語を分けた拡張書記素クラスタの一つずつ、語のあいだの空白、ルビ、縦中横、割注、`[distribute]` の箱のように分けない一まとまりである。
`[distribute]` の箱の中には、空きを配り直さない（「行の中の寄せと均等割り付け」の節、[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)）。
字取りの段落の `[fill]` は幅 0 で置き、G07147 とする。
約物のアキ量や和欧間のアキのような、ほかのアキは、その前の書記素（前に無ければ最初の書記素）の送り幅に含める。

書記素が二つ以上の段落では、字取りの幅から書記素の送り幅の和を引いた長さを、書記素のあいだに均等に配る。
段落の始めと終わりには空きを置かない。
配る長さを sp に丸めたときの余りは、始めのあいだから順に 1 sp ずつ足す。
書記素が一つなら、字を字取りの幅の中央に置き、奇数の sp の余りは字の後ろに置く。
字取りの行は伸び縮みせず、行の中で改行しない。

字取りの行は、段落の `align` に従って、字下げを引いた後の行の領域の中に置く。
`left`、`left-justified`、`fully-justified` は行の始まりに、`center` と `center-justified` は中央に、`right` と `right-justified` は行の終わりに寄せる。
`towards-spine` と `away-from-spine` は、ほかの段落と同じく、ページのノドの側か小口の側に寄せる。

書記素の送り幅の和が字取りの幅より大きい段落は、字取りをせず、字間を詰めずに `fit-characters` が無いときと同じく組む。
そのときは、段落ごとに警告の G07144 を出し、位置は段落とする。
段落の中に改行（行末の `\` か、`line-breaks = "keep"` の段落の二つ以上の行）があるときも、同じく字取りをせず、G07144 を一つ出す。
字の送り幅は組版でしか分からないので、G07144 はレイアウトの段階の diagnostic であり、PDF をターゲットに含むビルドと `golem check` で出す。
`golem check` はページを組まないので、`fit-characters` を持つ段落スタイルがあり、評価のエラーと PDF のレイアウトを止める diagnostic（G07001、G07155 など）が無いときだけ、フォントを読み、段落を組んで G07144 を決める。

PDF の `fit-characters` は、文書の最上位の段落と、結果をその場に置く本体（`@style` など）の中の段落に当たる。
リストの項目、表のセル、キャプション、注、フレームの中の段落には当てず、diagnostic も出さない。
見出しには、`paragraph-style` で結び付けた段落スタイルの `fit-characters` を当てる（「見出しの体裁」の節、[root ADR 0468](adr/0468-paragraph-styles-for-headings-and-lists.md)）。

`based-on` をたどって決まった段落スタイルが `drop-lines` と `fit-characters` の両方を持てば、エラーの G03301 とする。
位置はその段落スタイルの定義（`style.toml` では `[paragraph-styles.<名前>]` の見出しの表の名前、原稿では `@style-def`）で、両方を持つ段落スタイルごとに一つ出す。
エラーの後は、その段落スタイルの段落を、二つのキーが無いものとして組む。

HTML と EPUB では、`fit-characters` を持つ段落スタイルの段落に、`width: <n>em`、`text-align: justify`、`text-align-last: justify`、`text-justify: inter-character` を書く。
規則は `p.ps-<名前>`（`body` では `p`、ファイルの段落スタイルではファイルの class の下）に書く。
規則は段落スタイルの段落のすべてに当たるので、PDF と違い、リストの項目などの中の段落にも当たる。
ブラウザーの組み方は PDF と同じにならない。

#### 正規表現スタイル

段落スタイルの `regex-styles` は、正規表現スタイル（InDesign の正規表現スタイル、英語版の GREP スタイル）の並びである（[docs/adr/0015](adr/0015-regex-styles.md)）。
段落の中で正規表現に一致した文字に、文字スタイルを当てる。
値は `{ pattern = '正規表現', style = "文字スタイル" }` の表の配列である。
正規表現は、TOML のリテラル文字列（`'...'`）で書くと `\` をそのまま書ける。

`regex-styles` は一つのキーとして `based-on` で引き継ぐ。
子のスタイルが書かなければ親の並びを引き継ぎ、書けば親の並びを置き換え、`regex-styles = []` は引き継がないことを表す。
組み込みの段落スタイルは `regex-styles` を持たない。

正規表現の方言は、InDesign の方言（Boost の Perl 互換）の部分集合である。
使える構文は次のとおりである。

- 文字、エスケープした記号、`\t`、`\n`、`\xHH`、`\x{H...}`、`.`
- 文字クラス（範囲、POSIX の `[:alpha:]` など七つ）
- `\d`、`\w`、`\s`、`\l`、`\u` とその補集合、一般カテゴリーの `\p{...}`
- 欲張りと怠惰な量指定子、選択と群
- `^` と `$`（段落の先頭と末尾）、`\b`、`\B`
- 先読み、固定の長さの後読み、`\K`
- 先頭の `(?i)`

文字の分類は Unicode の一般カテゴリーと White_Space で決めるので、`\d` は全角の数字に、`\w` は漢字と仮名に、`\s` は全角の空白に一致する。

次の正規表現はエラー（G03015）とする。

- 部分集合の外の構文（後方参照、名前付きの群、所有的な量指定子、先頭でないフラグ、文字体系の `\p{Han}`、可変長の後読み、InDesign の `~` のメタ文字など）を含む
- 閉じていない括弧を含む
- 範囲の両端が逆転している

次の正規表現は、照合器の上限を超えるので、エラー（G03151）とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- 量指定子の展開を含めて 10000 命令を超える
- 繰り返しの回数に 65535 を超える数を書いた

`style` が文字スタイルにない場合はエラー（G03013）とする。
照合器は再実装したもの（golem-regex）である。
失敗した状態を記録するバックトラックで、一つの組の一つの段落の照合を、命令の数と段落の長さの積に比例する手順に収める（仕様は [golem-regex の仕様書](golem-regex/specifications.md)）。

正規表現スタイルは評価の最後に、一致した文字を意味論 IR の文字スタイル（`CharStyle`）で包んで当てる。
媒体はすべて、手で書いた `[style 名前: ...]` と同じに扱う。
HTML と EPUB では、静的な `<span class="cs-名前">`（組み込みの文字スタイルなら `<strong>`、`<b>`、`<i>`）になる。
フィルタのプラグインの後に当てるので、フィルタの返した文字も対象になり、フィルタからは正規表現スタイルの結果は見えない。

照合の対象は次のとおりである。
一致は段落ごとに求め、段落をまたがない。
ルビは親文字だけを照合する。
縦中横、数の表記、相互参照、`doc` を参照する式、文献の引用、注、傍注は、一字の置き換え文字として照合する。
索引の項目と校正のコメントは、照合の対象に入れない。

正規表現スタイルを当てる段落は、ブロックの種類で決まる。

- 見出し、定義リストの用語、注の本文の段落には、`body` の並びを当てる（[ADR 0368](adr/0368-regex-style-scope.md)）。
  見出しと用語は一つずつ、注の本文は段落ごとに、一つの段落として照合する。
  見出しの番号と注の印は、生成する文字である。
  見出しの番号は見出しの照合に、注の印は注の本文の照合に入れない。
  定義リストの用語と説明は、別々の段落として照合する。
  注を置いた段落では、注を一字の置き換え文字として照合し、注の本文はその段落と別々に照合する。
- 表とコードブロックのキャプション、目次、索引、参考文献には当てない。
  目次の項目と `[ref-title]` の写しは、見出しに当てた文字スタイルを、手で当てた文字スタイルと同じく写す。
- 傍注の本文には `sidenote` の、図版のキャプションには `caption` の並びを当てる。
- 表のセルには、セルの段落スタイル `table` の並びを、セルごとに一つの段落として当てる（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。

各組は、最左優先で重ならない一致を求め、空の一致は当てない。
同じ文字に複数の組が一致した場合は、並びの最初の組の文字スタイルを最も外側に、後の組を内側に置くので、後の組が勝つ。
原稿で手で当てた文字スタイル、色、圏点は正規表現スタイルの内側に置き直すので、手で当てた文字スタイルが勝つ。
ルビの親文字の途中で一致が切れる場合は、そのルビの親文字の中で文字スタイルを当てる。
PDF も、親文字のうち一致した字だけを文字スタイルで組む（[golem-layout ADR 0011](golem-layout/adr/0011-ruby-base-character-styles.md)）。

#### 正規表現スタイルの箱

正規表現スタイルは、一致した列を指定した字数の幅の箱に組める（[root ADR 0661](adr/0661-regex-style-boxes.md)、細部は [root ADR 0710](adr/0710-details-of-regex-style-boxes.md)）。
箱の指定は、正規表現スタイルの組と、組が参照する文字スタイルに書く。
組と文字スタイルのどちらも `box` を書かなければ、文字スタイルだけを当てる。

| キー | 書く場所 | 値 | 意味 |
| --- | --- | --- | --- |
| `box` | 組、文字スタイル | `"fit"`、`"tcy"` | 箱の種類。組の値が文字スタイルの値に優先する |
| `box-width` | 組、文字スタイル | 0 より大きい数 | 箱の幅。段落の本文の文字の大きさを一字とする。組、文字スタイル、既定値 1 の順に決める |
| `inner-tracking` | 文字スタイル | -1000 から 10000 までの整数 | 箱の中の隣り合う書記素のあいだに加える送り。文字の大きさの 1/1000 を単位とする |

`box` の誤った値と、範囲の外の `inner-tracking` は G03006 とする。
`box-width` が 0 以下の場合と、箱のない組に `box-width` が適用される場合はエラー（G03338）とする。
G03338 は適用される `box-width` を書いた組か文字スタイルの位置に出し、その組は箱を作らない。

箱にする列は、評価の後の段落で、すべての組の一致を求めてから決める。
対象は記号に限らず、正規表現で選べる任意の列である。
次の列は箱にしない。

- 置き換え文字として照合する要素（縦中横、数の表記、注など）か、文字の U+FFFC を含む列
- ルビの親文字の字を一つでも含む列。[root ADR 0661](adr/0661-regex-style-boxes.md) が除くのはルビの境界をまたぐ列だが、Golem は親文字の中に収まる列も箱にしない
- 書記素の途中で始まるか終わる列
- 原稿で書いたインライン（文字スタイル、色、圏点、リンク、言語の区間、強制改行など）の中の字を含む列と、字のあいだにカーニング、索引の項目、校正のコメントを挟む列

空の一致は、ほかの正規表現スタイルと同じく当てない。
箱の候補は、並びの後の組から前の組へ、同じ組の中では左から順に採る。
採った箱に一字でも重なる候補は丸ごと除き、隣り合うだけの候補は除かない。
箱にならなかった列にも組の文字スタイルは当て、文字スタイルの入れ子は箱の有無で変わらない。

箱は、意味論 IR の `Boxed` が種類、幅、内側の送りと箱の中の文字を持つ。
CBOR ではタグ 36 の `[36, span, kind, width, inner-tracking, inlines]` で、`kind` は `fit` が 0、`tcy` が 1、幅は有理数、内側の送りは整数か null である（`golem-doc.cddl`）。
幅が 0 以下の `Boxed` と、内側の送りが -1000 から 10000 の外の `Boxed` は妥当でない。
Emet の関数は箱を作る前に走るので、Emet の型は箱を持たない。
Emet に箱を渡すときは、箱の中の字の `Text` にする。

PDF では、箱を一つの分けられない箱として組み、箱の中では改行しない。
`fit` は、行の方向に幅の長さの箱を取る。
`tcy` は、縦組みでは縦中横と同じく一字の送りを取り、箱の字を横に並べて幅に収める。
横組みの `tcy` は `fit` として組む。
箱の自然な送りは、字形の送りの和に、隣り合う書記素のあいだごとの内側の送りを足した長さである。
内側の送りを書かなければ、`tcy` には `[composition.tate-chu-yoko]` の `tracking`（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）を、`fit` には 0 を使う。
フォントが二字を一つの合字にした場合は、字形のあいだがないので内側の送りを加えない。
自然な送りが幅を超えるときだけ、送りの方向の倍率を幅/自然な送り（1/1000 の単位で切り捨て）として縮め、超えないときは幅の中央に置く。
縦組みの `fit` は字形を立てて組み、縮めるときは字形も行の方向に縮める。
箱の後には外側の `tracking` を、行末を除いて一回だけ加える。
禁則と字間の空きでは、箱を縦中横と同じく一つの漢字として扱う。
PDF の抽出用の文字列（ToUnicode）は、箱に入れた元の列である。

HTML と EPUB では、箱を `<span class="box" data-box="fit">`（`tcy` では `data-box="tcy"`）にし、中に元の列を書く。
幅と内側の送りは HTML と EPUB に写さない。
プレーンテキストは、箱の中の字をそのまま書く。

`Golem.Driver.RegexMatches` が公開する `regexMatchesV1` は、正規表現スタイルの照合の記録（regex-matches-v1）を返す。
「原稿の範囲を指すアンカー」の `anchorV1` と同じく、ライブラリの関数として公開し、CLI のコマンドにはしない。
呼び出し側は、試行中の設定と原稿で本を評価した結果（`Evaluated`）と、[root ADR 0663](adr/0663-layout-source-map.md) の `inputs` と同じ論理名に試行中の内容を当てた一覧を渡す。
結果は、入力の SHA-256、評価の diagnostic、候補の列である。
入力の SHA-256 は、一覧の順に、論理名の UTF-8 のバイト数を 64 ビットのビッグエンディアンの整数で書き、論理名と内容の SHA-256 の 32 バイトを続けた列を連結し、その SHA-256 を小文字の十六進で書いたものである。

候補の列は、評価が箱を決めたときに記録したものであり、原稿の順、段落の順、開始の順、組の順に並ぶ。
各候補は、組の 0 始まりの添字、段落 ID、字の原稿の UTF-8 バイトの半開区間の列、文字スタイルを当てたか、箱にしたか、理由、組の箱の幅（箱のない組では無い）、箱を取った組の添字を持つ。
段落 ID は `原稿名#n` で、`n` はその原稿で照合した段落を 0 から数えた番号である。
注の本文の段落は、注を置いた段落の後に数える。
区間は原稿名とバイトの範囲を持ち、隣り合う字の範囲はつなぐ。
Golem が作った字のように原稿に戻せない字は、区間に入れない。
理由は、箱にした `boxed`、組に箱がない `no-box`、箱にしない列の `replacement`、`ruby`、`grapheme`、`manual`、重なりで除いた `overlap` のどれかである。
正規表現スタイルを持たない段落は照合せず、段落の番号にも数えない。
不正な正規表現（G03015）と未知の文字スタイル（G03013）は、評価と同じ diagnostic として返る。

### 表の番号とキャプションの位置

`[tables]` の表は、表番号の表記とキャプションの位置を決める（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `number` | 書式 | `"表{chapter}-{n}"` | 表番号の表記 |
| `caption-position` | `"above"`、`"below"` | `"above"` | 表のキャプションを置く側。`"above"` は表の前（横組みの上、縦組みの右）、`"below"` は表の後（横組みの下、縦組みの左） |
| `table-style` | 表のスタイルの名前 | `"default"` | `@style` を書かない表の表のスタイル（[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)） |
| `keep-first-rows` | 1 以上の整数 | `2` | PDF で表を分けるとき、分け目の前に置く本体の行の最小の数（[root ADR 0646](adr/0646-keep-two-body-rows-at-table-breaks.md)） |
| `keep-last-rows` | 1 以上の整数 | `2` | PDF で表を分けるとき、分け目の後に置く本体の行の最小の数（[root ADR 0646](adr/0646-keep-two-body-rows-at-table-breaks.md)） |

`caption-position` のほかの値は G03006、文字列でない値は G03142 とする。
`table-style` の名前が、組み込みの `default` でも `[table-styles]` のキーでもなければ、表の数によらずその値の位置に G03314 を一度だけ出し、既定の表のスタイルを `default` とする。
キャプションの位置は本ごとに一つであり、表ごとには変えられない。
`keep-first-rows` と `keep-last-rows` の値の誤りは、段落スタイルの `keep-first-lines` と同じコードとし、0 は G03143、負の値は G02103、整数でない値は G03142 とする。
二つの欄が分け目をどう決めるかは「[表、リスト、図版、定義リストのまとまり](#表リスト図版定義リストのまとまり)」の節で定める。

### リストの印と番号

`[lists]` は、箇条書きの印の字形と、番号付きリストの番号の書式を決める（[golem-driver ADR 0013](golem-driver/adr/0013-list-indents.md)）。
入れ子の深さごとに別の値を書ける。
`[lists]` は本に一つで、リストごとに変える原稿の記法はない。

```toml
[lists]
bullets = ["・", "◦", "▪"]
numbers = ["{n}.", "({n:lower-alpha})", "{n:lower-roman}"]
gap = "0.5zw"
```

- **bullets**：箇条書きの印の文字列の配列。一段目のリストに最初の要素、二段目に二つ目の要素を使い、入れ子が配列より深ければ最後の要素を使い続ける。既定は、PDF と、`[lists]` を書いた本の HTML と EPUB の `@counter-style` では `["•"]`（U+2022）、プレーンテキストでは `["・"]` であり、本の言語によらない（[golem-driver ADR 0044](golem-driver/adr/0044-default-bullet-u2022.md)）。`bullets` を書けば、すべての経路がその値を使う。U+2022 を持たない書体で組む本は、`bullets` で書体が持つ字に変える。
- **numbers**：番号付きリストの番号の書式の配列。深さの扱いは `bullets` と同じである。既定は、横組みの本で `["{n}."]`、縦組みの本で `["{n}、"]` である。
- **marker-style**：箇条書きの印と、書式で付けた前後の文字を含む番号に使う文字スタイル。省略すると項目の段落の見た目を引き継ぐ。PDF は指定を適用した幅で印を測り、項目本文は段落の見た目で組む。HTML と EPUB は、`[lists]` から作るリストの印の `::marker` に文字スタイルを当てる。読書環境は、そのうち `::marker` が受け付ける性質（色、書体、大きさなど）だけを適用する。どの経路でも、印の文字スタイルは項目本文に及ばない（[Golem ADR 0363](adr/0363-list-marker-style.md)）。
- **gap**：PDF の印と本文の間の空き。寸法で書き、`zw` はその段落の文字の大きさで数える。

入れ子の深さは、箇条書きと番号付きのどちらのリストも数える。

番号の書式は、「差し込みのある書式」の一つであり、数の差し込みをちょうど一つ含む。
差し込みの前後の文字は、そのまま印になる。
数の差し込みは `{n}` か `{n:<表記>}` である。
`{n}` は本の数の表記（横組みでは算用数字、縦組みでは `[numbers]` の `vertical` の表記）で、`{n:<表記>}` は「数の表記の登録表」の名前の表記で書く。
登録表の行はどれも使え、`{n:asterisks}` も書ける。

次の旧記法は、`style.toml` を読むときにエラーとし、ビルドを止める（[ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)）。
エラーは一つの書式の原因ごとに一つで、位置はその書式の値である。
一つの書式に両方の旧記法があれば、両方のエラーを出す。
G03251 のメッセージは、書式の最初の見本の書き換え先を示す。

| 書き方 | 代わりの書き方 | エラー |
| --- | --- | --- |
| `{{` と `}}` | `\{` と `\}` | [G03250](diagnostics/03.md#g03250) |
| `{1}`、`{一}`、`{①}`、`{a}`、`{A}`、`{i}`、`{I}`、`{イ}`、`{ア}` | `{n:arabic}`、`{n:kanji}`、`{n:circled}`、`{n:lower-alpha}`、`{n:upper-alpha}`、`{n:lower-roman}`、`{n:upper-roman}`、`{n:iroha}`、`{n:aiueo}` | [G03251](diagnostics/03.md#g03251) |

`[lists]` の値の誤りは、`style.toml` を読むときに G03022 とする。

- `bullets` か `numbers` が空の配列であるか、空の文字列を含む。
- `numbers` の書式が差し込みを含まないか、二つ以上含むか、表にない差し込みか表記を含むか、エスケープと括弧の誤りを含む。
- `gap` が寸法として読めないか、負である。

番号は `@number` に従う。
`@number N` のある項目を N とし、以後は N から数え続ける。
番号がその深さの書式で表せない（丸数字の 51 番、ローマ数字の 0 番など）項目があれば、PDF、HTML、EPUB、プレーンテキストのどれを組んでも、その項目の位置で G07029 とし、どのターゲットも書かない。

PDF の印の幅 M は、リストのすべての項目の印の幅の最大 w と空き G の和を、版面の文字の大きさ fs の全角の字の単位に切り上げた値である。
G は、`gap` があればその値とする。
`gap` がなければ、印の最後の文字が全角の字面の外に空きを持つ約物（`・`、`、`、`。`、閉じ括弧類）なら 0、ほかは `fs / 2` とする。
印の後に空白は置かず、印と本文の間の空きは M が決める。
番号は印の箱の始まりにそろえ、右揃えにはしない。
`{n}` の番号は本文の数と同じ表記で組み、縦組みでは 2 字までの算用数字を縦中横にする。
リストの字下げの後に残る本文の行長が fs の 8 字分に満たない項目は、PDF でエラー（G07027）とする。

HTML と EPUB は、`[lists]` を書いた本では、深さごとの `@counter-style`（`golem-ul-<深さ>`、`golem-ol-<深さ>`）を CSS に書き、`ul` と `ol` に深さの class（`list-<深さ>`）を付けて `list-style-type` を当てる。
CSS の `system` は、表記によって次のように選ぶ。

- 表記が `arabic`、`kanji`、`lower-alpha`、`upper-alpha`、`lower-roman`、`upper-roman` の深さは、CSS の `decimal`、`japanese-informal`、`lower-alpha`、`upper-alpha`、`lower-roman`、`upper-roman` を `system: extends` で引き継ぐ。
- ほかの表記（`circled`、`iroha`、`aiueo`、`kanji-digits`、`asterisks`、`note-symbols`）は、その深さの最大の番号までの記号を並べた `system: fixed` で書く。

プレーンテキストは、深さごとの印と書式で組んだ文字列を項目の前に置く。
`[lists]` を書かない本の HTML と EPUB は、深さごとの `@counter-style` も深さの class も書かない。

### アキ量のセット

和文の字間の空き（アキ）の量は、アキ量のセットで決める（[docs/adr/0019](adr/0019-aki-settings.md)）。
考え方は InDesign の文字組みアキ量設定に合わせ、文字のクラスの組ごとに、空きの最小、最適、最大を持つ。
アキ量のセットは PDF でだけ有効で、HTML と EPUB はブラウザーの既定で組む。

アキの量は、次のどれかで書く。

- 名前：`"ベタ"`（0）、`"全角"`（1）、`"二分"`、`"三分"`、`"四分"`、`"五分"`、`"六分"`、`"八分"`、`"二分四分"`（3/4）
- `zw` の小数：`"0.2zw"` など
- 百分率（小数を許す）：`"25%"` など

値は全角を 1 とする有理数として持ち、sp への変換は一度だけ丸める。
負の量は書けない。
名前と百分率は、アキの量を書く欄（アキ量のセットの規則と、原稿の `[aki]`）でだけ受け付け、`indent` などのほかの寸法の欄に書けばエラー（G03157）とする。

```toml
[aki-sets.wide-waou]
based-on = "gyomatsu-yakumono-hankaku"
rules = [
  { before = "japanese", after = "western", optimum = "三分", minimum = "四分", maximum = "二分" },
  { before = "western", after = "japanese", optimum = "三分", minimum = "四分", maximum = "二分" },
]

[paragraph-styles.body]
aki-set = "wide-waou"
```

`[aki-sets.<名前>]` の `based-on` は基準にするセット（書かなければ `gyomatsu-yakumono-hankaku`）、`rules` は基準のセットの規則の後に足す規則の配列である。
規則の `before` と `after` はクラスの名前かその配列、`optimum` は最適、`minimum` と `maximum` は最小と最大（書かなければ `optimum`）である。

クラスの名前は次のとおりである。

| 名前 | クラス |
| --- | --- |
| `opening` | 始め括弧類 |
| `closing` | 終わり括弧類 |
| `hyphen` | ハイフン類 |
| `dividing` | 区切り約物 |
| `middle-dot` | 中点類 |
| `full-stop` | 句点類 |
| `comma` | 読点類 |
| `inseparable` | 分離禁止文字 |
| `iteration` | 繰返し記号 |
| `prolonged-sound` | 長音記号 |
| `small-kana` | 小書きの仮名 |
| `ideographic-space` | 和字間隔 |
| `kana` | 平仮名と片仮名 |
| `ideograph` | 漢字等 |
| `western` | 欧文 |
| `japanese` | `western` 以外のすべて |

`before` には `paragraph-start`（段落の最初の文字の前）と `line-start`（段落の途中で改行した後の行頭の文字の前）も書ける。
`after` には `line-end`（改行する前の行末の文字の後ろ）も書ける。

規則は、`before` の各クラスと `after` の各クラスの組に空きを割り当て、後に書いた規則が同じ組の前の規則を上書きする。
基準のセットの規則は、子のセットの規則より前にある。
規則のない組の空きは 0 で、伸び縮みしない。
行頭と行末の空きは `optimum` の固定の量とし、行の伸縮の調整には使わない。
約物の空きは、約物の字形が全角の字幅の一部を占めるとして決める。
全角より狭い字形の約物も、箱と空きで全角の字幅を占める（「フォント」の節、[ADR 0302](adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)）。
アキ量のセットの誤りは次のとおりである（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
読めない量と負の量は G03020 とする。

- `minimum <= optimum <= maximum` でない規則は G03154 とする。
- 未知のクラスの名前と、`before` の `line-end`、`after` の `line-start` と `paragraph-start` は G03155 とする。
- 組み込みと同じ名前の節は G03156 とする。
- `[aki-sets]` の未知のキーは G03136 とする。

組み込みのセットは `gyomatsu-yakumono-hankaku`（行末約物半角）と `gyomatsu-yakumono-zenkaku`（行末約物全角）の二つである。
名前と考え方は InDesign の同名のセットに合わせ、値は [golem-layout ADR 0002](golem-layout/adr/0002-japanese-composition.md) の組み方から決めた。
組み込みのセットの値を変えたい場合は、`based-on` で引き継いだ別の名前のセットを作る。

既定の `gyomatsu-yakumono-hankaku` の主な空き（最小、最適、最大）は次のとおりである。

- 和欧間は (八分, 四分, 二分) である。ただし、和文の字と欧文の語のあいだに語間の空白を書いたときは、和欧間の空きを足さず、語間の空白だけを入れる（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md)）。
- 終わり括弧類と句読点の後ろと始め括弧類の前は (0, 二分, 二分)、中点類の前後は (0, 四分, 四分) である。
- 和文どうしの字間は (0, 0, 0.1zw) である。

段落の先頭の空きは、始め括弧類の前が (0, 二分, 二分)、中点類の前が (0, 四分, 四分) である。
ただし、`opening-indent` が `"tight"` で字下げのある段落では、始め括弧類の前のこの空きを置かず、括弧の前の空きを字下げだけで決める（「字下げ」の節、[root ADR 0788](adr/0788-set-opening-brackets-half-an-em-down-by-default.md)）。
行頭には規則が無いので、折り返した行の行頭の始め括弧類は天付きになる。

隣り合う約物の空きは、次のとおりである。

- 終わり括弧類、句点類、読点類と始め括弧類の間は二分、始め括弧類どうしは 0（ベタ）、終わり括弧類と中点類の間と、中点類と始め括弧類の間は四分である（[golem-layout ADR 0039](golem-layout/adr/0039-set-consecutive-opening-brackets-and-brackets-beside-middle-dots-as-jlreq.md)）。
- 句点類と読点類の後ろの中点類の前は二分四分、始め括弧類の後ろの中点類の前は四分、中点類どうしは二分、中点類の後ろの終わり括弧類と句読点の前は四分である（[golem-layout ADR 0040](golem-layout/adr/0040-put-a-quarter-em-after-a-middle-dot-before-closing-brackets-and-full-stops.md)）。

和字間隔（U+3000）の前後には、和文どうしの字間の (0, 0, 0.1zw) は当たらない。
和字間隔の前後は、句点類と読点類の後ろの二分と、中点類の前後の四分のほかは空けず、伸ばさない。
終わり括弧類の後ろと始め括弧類の前の二分と、和欧間の空きも置かない（[golem-layout ADR 0041](golem-layout/adr/0041-take-the-ideographic-space-out-of-japanese-characters-in-the-default-aki-set.md)）。

行末の約物の後ろの空きは 0 なので、`gyomatsu-yakumono-hankaku` では行末の終わり括弧類と句読点は半角になる。
`gyomatsu-yakumono-zenkaku` は、これに行末の終わり括弧類と句読点の後ろの二分と、行末の中点類の後ろの四分を足したものである。

空きの `zw` を解決する字の大きさは、前後の字で決まる。
前後の一方だけが約物ならその約物の大きさ、両方が約物なら大きいほうの大きさ、どちらも約物でなければ段落の文字の大きさとする。
行頭、行末、段落の先頭の空きは、その文字の大きさとする。

字のほかの箱は、次のクラスとして扱う。

- 欧文の単語の箱は、両端の引用符やダッシュを含めて欧文（`western`）として扱う。言語の区間の中の両用の文字（引用符、ダッシュ、三点リーダーなど）の扱いは、「原稿の中の言語」の節に書く。
- ルビの箱は、隣が約物のときだけ漢字（`ideograph`）として扱い、それ以外では空きを置かない。

原稿の `[aki]` は、行分割では書いた幅の空の箱として扱う（[golem-layout ADR 0012](golem-layout/adr/0012-aki-glue-marker.md)）。
箱と箱の間には分割の位置がないので、`[aki]` の前後では行を分けない。
`[aki]` の箱と隣の字の間にはセットの空きを置かず、`[aki]` の箱には行頭と行末の空きを付けない。
段落の先頭の `[aki]` の後の最初の字は、段落の先頭の字として扱う。
段落の先頭と末尾や強制改行の前後に書いた `[aki]` が行頭か行末に来たときは、隣の字の行頭と行末の空きを使わない。

段落スタイルの `aki-set` は、その段落を組むセットの名前である。
`body` の既定は `gyomatsu-yakumono-hankaku` で、ほかの段落スタイルは `based-on` から引き継ぐ。
`@style-def` でも `aki-set` を書けるが、セットそのものは `style.toml` にだけ定義できる。

段落でないものを組むセットは、次の段落スタイルから引く。

- 見出し、目次、索引、脚注の本文は `body` のセットで組む。
- 図版のキャプションは `caption` の、傍注の本文は `sidenote` の段落スタイルのセットで組む。
- 表のセルは、セルの段落スタイルのセットで組む。

行の調整の `line-adjustment`、`stretch-limit`、`shrink-order`、`stretch-order` も、アキ量のセットと同じ段落スタイルから引く（[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)、[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
ただし、目次の項目はその階層の `toc-1` から `toc-6` から、脚注と章末の注の本文、定義リストと箇条書きの段落は `body` から引く。

### スタイルの参照の誤り

スタイルがほかの名前を指す欄の誤りは、次のとおりである。

- 文字スタイルと段落スタイルの `font` が `[fonts]` にない役割を指す場合は、見出しの `font` と同じく G03008 とする。
- `based-on` が存在しないスタイルを指す場合は、エラー（G03013）とする。循環する場合は G03147、`body` に `based-on` がある場合は G03148 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 文字スタイルの `color` が `[color.swatches]` にない場合も G03013 とする。
- 段落スタイルの `aki-set` とアキ量のセットの `based-on` が存在しないセットを指す場合も G03013 とする。セットの `based-on` が循環する場合は G03147 とする。

### ファイルの中のスタイルの定義

文字スタイルと段落スタイルは、原稿のファイルの先頭の `@style-def` でも定義できる（[docs/adr/0014](adr/0014-in-file-settings.md)）。
`@style-def character 名前 key=value...` と `@style-def paragraph 名前 key=value...` の形で、一行に一つのスタイルを書く。
キーと値の検査、名前の規則（英小文字で始まり、英小文字、数字、`-` だけからなる）、diagnostic のコードは `style.toml` と同じである。
組版用の値の名前は、`style.toml` の宣言を参照する。

ファイルの中の定義は、そのファイルにだけ適用され、`@import` の先にも元にも及ばない。
`style.toml` と組み込みのスタイルと同じ名前を定義すると、そのファイルの中でだけ、書いたキーが `style.toml` の定義の同じキーを上書きする。
`based-on` はそのファイルから見た定義で解決する。
そのため、`body` を上書きすると、字下げなどを `body` から引き継ぐスタイルもそのファイルの中で変わる。

`@style-def` の誤りは次のとおりである。

- 同じファイルの中で同じ種類の同じ名前を二度定義するとエラー（G02053）とする。
- ファイルの先頭のほかに書いた `@style-def` はエラー（G02049）とする。
- 名前の誤り（G03146）、欄の誤り（G03006、G03136、G03142 から G03145）、参照の誤り（G03008、G03013、G03147、G03148）のある定義は捨てる。

出力は、ファイルの中の定義を次のように扱う。
HTML と EPUB では、ファイルの中のスタイルを持つ章の `<body>` に class `file-<n>`（`n` は章の順）を付ける。
そして、`style.toml` の定義と異なるスタイルの規則を、`style.css` の最後に `body.file-<n>` の下に、扱う性質をすべて書く。
PDF とプレーンテキストは、文書ごとに、`style.toml` にそのファイルの定義を重ねたスタイルで組む。

`@style-def regex 段落スタイル pattern="正規表現" style=文字スタイル` は、そのファイルの段落スタイルに正規表現スタイルの組を足す（[docs/adr/0015](adr/0015-regex-styles.md)）。
一行が一つの組である。
同じ段落スタイルに何行でも書け、書いた順に `style.toml` から見た並びの後に加わる（G02053 にはしない）。
足した組は、`regex-styles` を書かずにその段落スタイルを `based-on` で引き継ぐ段落スタイルにも及ぶ。
`@style-def paragraph` には `regex-styles` を書けず、未知のキーと同じく G03136 とする。

`@style-def regex` の誤りは次のとおりであり、誤りのある組だけを捨てる。

- 段落スタイルと文字スタイルは、組み込み、`style.toml`、同じファイルの `@style-def` のどれかの名前でなければならない（G03013）。
- `pattern` と `style` の欠けは G03166、未知のキーは G03136 とする。`box` と `box-width`（「正規表現スタイルの箱」）も書ける。
- 正規表現の誤りは G03015 とする。
- 箱の幅の誤りは G03338 とする。

Golem の文字列の中では `\` の後の文字はその文字になるので、正規表現の `\` は `\\` と書く（`pattern="\\d+"`）。

廃止した `[emphasis]`、`[verse]`、`[sidenotes]` の `font` と `size` はエラー（G03145）とし、メッセージで書き換え先を示す。
たとえば、`[verse]` の `indent = I`、`hang = H` は、`[paragraph-styles.verse]` の `indent = I + H`、`first-line-indent = -H` に書き換える。

### HTML と EPUB へのスタイルの写し方

HTML と EPUB では、スタイルを要素か class に対応させる。

- 組み込みの文字スタイルのうち `strong`、`bold`、`italic`、`code` は、`strong`、`b`、`i`、`code` の要素にする。
- ほかの文字スタイル（組み込みの `url` を含む）は、`cs-名前` の class にする。
- 段落スタイルは、`ps-名前` の class にする。

コードブロックは `<pre><code>` で出す。
`style.css` の `pre` と `code` の `font-family` は、`code` の役割の書体の並びと、その役割の `generic-family`（なければ `monospace`）にする（`code` の役割がなければ `monospace` だけ。`fonts = "generic"` では総称だけ。「HTML と EPUB のフォント」）。
`pre` には `white-space: pre-wrap`、`overflow-wrap: anywhere`、`tab-size: 2`、`hyphens: none`、`font-kerning: none` を書く。
`[paragraph-styles.code]` に `background` があれば、その RGB の近似の `background-color` と、`padding` を `em` にした `padding` も書く。
`code` の `size` があれば、キャプションと同じく `pre` の `font-size` を書く。
`code` を `based-on` で引き継ぐ文字スタイルの CSS には、`font-family`（最後に役割の `generic-family`、なければ `monospace`）と `hyphens: none` を書く（[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。

`no-break` が真の文字スタイルの CSS には、`white-space: nowrap` を書く（[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
強制改行の `br` は `nowrap` の中でも改行するので、PDF と同じになる。

本文の中のコードの背景と余白は、文字スタイル `code` の `code` の規則と、`code` を引き継ぐ文字スタイルの `cs-名前` の規則に書く（[golem-driver ADR 0029](golem-driver/adr/0029-inline-code-background.md)）。
書くのは、解決した背景のスウォッチの RGB の近似の `background-color`（背景がなければ書かない）と、`padding` を `em` にした `padding-inline`（背景の有無によらず書く）である。
縦組みの本でも行の方向になるよう、余白は `padding-inline` で書き、行と直交する方向の余白と `box-decoration-break` は書かない。
行をまたぐ `<code>` の分かれた側には、CSS の既定のとおり余白が付かず、PDF と同じ形になる。
ただし、網の行と直交する方向の範囲は、ブラウザーの行の内容の領域で決まり、PDF の字面とは一致しない。

技術書の機能を持つコードブロックは、次のように出す（[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。

- キャプションかファイル名のあるコードブロックは `<figure class="listing">` で包む。`<figcaption>` にリスト番号、区切り（「目次と文書構造の参照」の節の番号と題のあいだの区切り、[golem-driver ADR 0042](golem-driver/adr/0042-listing-caption-number-separator.md)）、キャプションを入れ、ファイル名を `<div class="code-file">` に入れて、どちらも `<pre>` の前に置く。
- 行番号、強調、差分、注釈の印のどれかを持つコードブロックは、各行を `<span class="line">`（強調は `hl`、追加と削除は `add` と `del` の class を足す）で包む。行番号を `<span class="ln" aria-hidden="true">`、差分の印を `<span class="dm" aria-hidden="true">`、注釈の印を `<span class="callout">①</span>` にする。
- そのようなコードブロックのある本の `style.css` には、`.ln` と `.dm` の `user-select: none`、行番号の右揃えの幅（最大の桁数の `ch`）、強調と差分の背景の色（スウォッチの RGB の近似、強調の既定は墨 15% の近似）を書く。
- `[code.colors]` があれば `code span.<短い class>` の `color` を書き、なければ字句の色を書かない。
- `wrap-mark` と `continued` は HTML と EPUB には出さない。

プレーンテキストには、キャプションの行、ファイル名の行、差分の印のついた行、行末に空白一つを空けた丸数字の注釈の印を出し、行番号、強調、色は出さない。

CSS に書くスタイルのキーは、文字スタイルの `font`、合成の太字と斜体、`color`、段落スタイルの `font`、行の字下げ、`space-between`、`space-before`、`space-after`、`align`、`end-indent` である。
自由な配置では、段落スタイルの `line-pitch` も、解決した pt の `line-height` として書く（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
`size` は、キャプションと傍注と表のセルのほかは CSS に書かない。
この一覧は文字スタイルと段落スタイルの CSS プロパティを対象とする。
可視の区切りは独立した要素の論理方向の幅と前後のアキを指定し、罫線の種類、長さ、太さ、色は要素内の SVG で描く。

段落スタイルの `align` と `end-indent` は、字下げと同じく、`body` では既定の値でないとき、ほかのスタイルでは `body` と値が違うときに書く（[docs/adr/0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md)）。
`align` は次のように写す。

- `left` は `text-align: start`、`center` は `text-align: center`、`right` は `text-align: end` とする。
- 均等配置の三つは、`text-align: justify` と `text-align-last`（`start`、`center`、`end`）とする。
- `fully-justified` は `text-align: justify; text-align-last: justify` とする。
- `towards-spine` と `away-from-spine` は、本の最初のページ（1 ページ）のノドの側で読み替える。左綴じの本では `towards-spine` を `text-align: left`、`away-from-spine` を `text-align: right` とし、右綴じの本では逆にする。

`end-indent` は `padding-inline-end` に書く。
既定の値の本には `text-align` を書かない。
そのため、`left-justified` の本文はブラウザーの既定のとおり行の終わりを揃えずに表示され、`body` に別の値を書いてほかのスタイルで `left-justified` に戻したときだけ両端を揃える。
`text-align-last` を読書環境が読むかは未確認である。

段落の前後のアキは、格子への配置では行の数を `em` にして書く。
自由な配置では、整数行を版面の行送り、寸法をその段落の文字の大きさで解決し、結果を pt で書く。
自由な配置の段落の既定の margin は 0 に戻し、指定したアキと二重に加算しない。
どちらの配置方式でも、隣り合う兄弟の要素のセレクターで指定する。

- 前のアキは `p.ps-<名前>`、後のアキは `p.ps-<名前> + :not(.ps-<名前>):not(.blank-line)` の `margin-block-start` に書く。
- `body` の前のアキは `p`、後のアキは `p:not([class]) + :not(p):not(.blank-line), p:not([class]) + p[class]` に書く。
- 後のアキを持つスタイルと前のアキを持つスタイルの組には、大きいほうの値を `p.ps-A + p.ps-B:not(.ps-A)`（`body` の後では `p:not([class]) + p.ps-B`、`body` の前では `p.ps-A + p:not([class]):not(.ps-A)`）に書き、前の二つの規則に勝たせる（[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。
- 前後のアキを持つスタイルでは、同じスタイルの段落のあいだの規則を `space-between` が 0 でも書く（`margin-block-start: 0`）。前のアキを持つスタイルごとに `div.blank-line + p.ps-<名前> { margin-block-start: 0; }` を書く。

ファイルの段落スタイルの規則（`body.file-<n>` で始まる規則）は、行揃え、`padding-inline-end`、前のアキ、同じスタイルの段落のあいだ、後のアキ、組、行アキの後の規則を、そのファイルの定義で書き直す。
既定の値の行揃えは `text-align: start; text-align-last: auto` と書く。

style.toml の前後のアキの規則のうち、段落スタイル S を含むものは、S を `@style-def` で改めたファイルのページに当てない（[docs/adr/0217](adr/0217-html-spaces-of-paragraph-styles-redefined-in-files.md)）。
S を含む規則とは、S の前のアキ、S の後のアキ、S を含む組、S の行アキの後の規則、S の同じスタイルの段落のあいだの規則である。
S を改めたファイルの番号が n₁、n₂、… なら、その規則のセレクターの前に `body:not(.file-n₁):not(.file-n₂)…` を付ける。
そのページでは、ファイルの規則が、そのファイルの定義と style.toml の定義を合わせたスタイルで空きを書き直す。
段落スタイルを改めたファイルのない本では、`body:not(...)` を付けた規則はない。

ただし、`body` の前のアキの規則 `p`、`body` の同じスタイルの段落のあいだの規則 `p + p`、`body` の行アキの後の規則 `div.blank-line + p` には付けない（[docs/adr/0236](adr/0236-record-what-implementations-decided-found-by-the-second-review-of-2026-11-08.md)）。
付けると詳細度が `p.ps-<名前>` の規則より高くなり、ほかのページでほかのスタイルの前のアキに勝つからである。
ファイルのページの `body` の段落には、ファイルの規則（`body.file-<n> p:not([class])`）がこの三つに勝つ。

段落スタイルと見出しの罫線は、前の罫線を `::before`、後の罫線を `::after` の擬似要素として書く（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。

- `content: ""`、`display: block`、`border-block-start`、`margin-block`（`space-before` と `space-after`）を書く。どちらも書かなければ両方を 0 にし、片方だけを書けば、書かなかった側にも同じ値を書く（[root ADR 0649](adr/0649-mirror-the-unwritten-gap-of-a-rule.md)）。
- `width` は、`length` があればその寸法とし、`start-indent` か `end-indent` を書けば書かず、どちらもなければ `100%` とする。
- `start-indent` と `end-indent` は `margin-inline-start` と `margin-inline-end` に書く。
- `length`、`start-indent`、`end-indent` の `zw` は `em` にする。
- `margin-block` の間隔の `zw` は、PDF と同じく版面の文字の大きさで解決し、`[page.grid]` の `font-size` が絶対的な寸法なら `pt` に換算して書く（[golem-driver ADR 0035](golem-driver/adr/0035-paragraph-rules-split-and-space-units.md)）。`[page.grid]` がないか、`font-size` が絶対的な寸法でない本では、間隔の `zw` を `rem` にする。
- `mm` などの間隔は `pt` に換算し、0 の間隔は `0` と書く。
- 線の種類は `border-style` に写し、`"solid"` と `"wavy"` は `solid`、`"dashed"` は `dashed`、`"dotted"` と `"japanese-dots"` は `dotted`、多重線は `double` とする（[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。
- 色はスウォッチの RGB の近似で書き、`color` がなければ書かない（文字の色になる）。

`keep-in-column`、`dash`、`gap` と行の格子への切り上げは、HTML と EPUB では使わない。
プレーンテキストには罫線を出力しない。

### 見出しの体裁

見出しの体裁は、階層ごとに `[headings.<階層>]` に書く。
階層は 1 から 6 であり、ほかの値は G03143（`見出しの段は 1 から 6 のどれかです`）とする（[ADR 0188](adr/0188-headings-beyond-level-3.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
書けるキーは、どの階層でも同じである。

`paragraph-style` に段落スタイルの名前を書くと、その階層の見出しに `line-pitch`、`next-style`、`initial-style`、`align`、`features`、`fit-characters` を当てる（[root ADR 0468](adr/0468-paragraph-styles-for-headings-and-lists.md)）。
`based-on` をたどって決まった値を使う。
`next-style` は見出しの次の段落に、`initial-style` は題の先頭の書記素に当たる。
そのほかの段落スタイルのキーは、見出しには当てない。
書体、大きさ、改ページ、罫線、囲み、番号と題の区切り、題の書式は、引き続き `[headings.<階層>]` で決める。
無い段落スタイルを指す値ごとに G03302 を一つ出し、その見出しは `paragraph-style` を省いたものとして組む。

HTML と EPUB の見出しには `ps-<名前>` の class を付け、見出しに当たるキーの CSS を `h<階層>.ps-<名前>` に書く。
本体の形の `@style` にリストを書くと、項目の段落のうち段落スタイルを持たないものに、そのスタイルを当てる。
項目が持つ段落スタイルを優先し、リストの中を字下げしない規則は保つ。

PDF では、見出しを `[headings.<階層>]` の `font` の役割の書体と `size` の大きさで組む。
`font` を省けば本文の役割になる。

本文より大きい見出しは、行の格子からずらさずに置く（行取り）。
見出しの行送りは、結び付けた段落スタイルに寸法の `line-pitch` があればその値とし、なければ本文の行送りと文字の大きさの比を保った値とする。
見出しは、その全体を収める最も少ない数の格子の行を占める。
`lines` を書いた見出しは、少なくともその数の格子の行を占める。
見出しの行送りを段落スタイルで変えず、大きさが版面の文字の大きさと同じで `lines` が 1 なら、見出しの各行は本文と同じ格子の位置に来る。
行取りの空きは、ページや段の先頭でも削らない。

見出しを行取りの領域のどこに置くかは、`[headings.<階層>]` の `block-align` で決める（[Golem ADR 0373](adr/0373-heading-block-alignment.md)）。
値は `start`、`center`、`end` のどれかで、既定は `center` とする。
ほかの値は G03006 とする。
行取りの領域の寸法から見出しの寸法を引いた値を、行送り方向の余りとする。
見出しの前の空きは、`start` なら 0、`center` なら余りの半分、`end` なら余りの全部であり、余りの残りが見出しの後の空きになる。
余りが負なら、前の空きも後の空きも 0 とする。
前と後は、横組みでは上と下、縦組みでは行が進む向きの始まりと終わり（右と左）を指す。
寄せ方を変えても、行取りの行数は変わらないので、後に続く本文の位置は変わらない。

`[headings.<階層>]` の `number-title-separator` は、その階層の見出しの番号と題のあいだの区切りの文字列である（[Golem ADR 0372](adr/0372-number-title-separator.md)）。
目次の項目と柱の `heading.<l>.numbered` も、この区切りを使う。
値が文字列でなければ G03142 とする。
書かなければ本の言語で決まる区切りを使い、段落スタイル `body` の区切りは引き継がない。

`[headings.<階層>]` の `title-format` は、その階層の番号のある見出しの題の書式である（「見出しの属性と番号」の節、[root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)）。
目次の項目と柱の `heading.<l>.numbered` も、この書式を使う。
段落スタイル `body` の書式は引き継がない。

見出しはページをまたいで分けず、一ページの行数を超える見出しはエラー（G07024）とする（[golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)）。
一ページには入るが、空の段の残りの行より多くの格子の行を占める見出しは、その段の頭に置いたまま、notice（G07100）で知らせる（[golem-layout ADR 0020](golem-layout/adr/0020-heading-taller-than-column.md)）。
その見出しは、段の残りの外にはみ出して組まれる。
この場面は、`@page-lines` で段の行数を減らしたときに起きる。

`[headings.<階層>]` にも、段落スタイルと同じ `rule-before` と `rule-after` を書ける（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。
`length` の `zw` は見出しの文字の大きさで解決する。
格子への配置では、間隔は見出しが占める格子の行の領域（最初の格子の行の字面の上端から、最後の格子の行の字面の下端まで）から測る。
自由な配置では、見出しの内部の行送りと文字の大きさから求めた実寸の字面を基準にする。
見出しの階層どうしは引き継がないので、`false` は書けるが効果はない。
HTML と EPUB の CSS は、`h1` から `h6` の罫線を、段落スタイルの罫線と同じく書く。

`[headings.<階層>]` には、段落スタイルの囲みと同じ七つのキーも書ける（[root ADR 0720](adr/0720-draw-boxes-around-headings.md)）。
見出しの帯や枠は、節の始まりの目印になり、見出しと本文の段落を見分けやすくする。

| キー | 型 | 既定 | 意味 |
| --- | --- | --- | --- |
| `background` | スウォッチの名前か `false` | なし | 見出しの囲みの背景の色 |
| `padding` | 寸法 | `"0.5zw"` | 見出しの字面と囲みの辺のあいだの余白。`zw` は見出しの文字の大きさ（`size`）を一字とする |
| `border` | スウォッチの名前か `false` | なし | 枠の色 |
| `border-width` | `mm`、`pt`、`Q`、`H`、`in` の寸法 | `"0.25pt"` | 枠の線の太さ |
| `border-style` | `"solid"`、`"dashed"`、`"dotted"` | `"solid"` | 枠の線の種類 |
| `border-sides` | `"before"`、`"after"`、`"start"`、`"end"` の配列 | 四つすべて | 枠を描く辺 |
| `border-radius` | 寸法 | `"0pt"` | 囲みの角の丸みの半径。`zw` は見出しの文字の大きさを一字とする |

値の型、既定、誤り（G03006、G03013）は、段落スタイルの囲み（「段落スタイルの囲み」の節）と同じである。
`background` か `border` を書いた階層を、囲みを持つ見出しと呼ぶ。
ほかの五つのキーは、囲みを持たない見出しでは効果がなく、diagnostic も出さない。
見出しの階層どうしは引き継がないので、`false` は書かないのと同じである。
見出しの `paragraph-style` が指す段落スタイルの囲みのキーは、見出しに当てない。
囲みを持つ見出しに `rule-before` か `rule-after` を書くと、段落スタイルの囲みと罫線の併用と同じく、エラー（G03006）とする。

PDF では、囲みの矩形を、行の方向には段の行長の全体とする。
行に直交する方向には、見出しの実寸の字面を `padding` だけ外へ広げた範囲とする。
実寸の字面は、罫線を自由な配置で測るときと同じく、見出しの内部の行送りと文字の大きさから求める。
最初の行の字面の始まりを t、最後の行の字面の終わりを b、`padding` を d とすると、囲みの矩形は t − d から b + d までである。
番号と題は、どちらも囲みの中に入る。
囲みは見出しの文字より先に描くので、文字を隠さない。
背景と枠の描き方と角の丸めは、段落の囲みと同じである。
見出しはページをまたいで分けないので、見出しの囲みに分かれ目はない。

見出しの囲みは、行取りを変えない。
見出しの占める格子の行の数と位置、後に続く本文の位置は、囲みのない見出しと同じである。
見出しの行取りの領域は、見出しが占める最初の格子の行の行ボックスの始まりから、最後の格子の行の行ボックスの終わりまでである。
囲みの矩形がこの領域に収まる（端が一致する場合を含む）ときは、何も知らせない。
はみ出すときは、はみ出したまま描き、notice（[G07170](diagnostics.md#g07170)）を一つ出す。
本の作り手は、`lines` を増やすか `padding` を減らして直す。

HTML と EPUB の CSS は、見出しの囲みを、段落スタイルの囲みと同じ宣言（`background-color`、`padding`、枠、角の丸み）として `h<階層>` の規則に書く。

PDF の格子への配置では、段落と見出しの罫線を、格子の行を単位とする罫線の領域に引く（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。
行の格子は変えない。
`p` を格子の行送り、`h` を格子の字面の高さ、`w` を太さ、`i` を内側の間隔、`o` を外側の間隔、`r` を領域の後の行（前の罫線では段落の一行目、後の罫線では次の要素の最初の行）のルビと圏点の張り出しとする。
片方だけを書いた間隔は、書かなかった側にも同じ値を入れてから式に当てる（[root ADR 0649](adr/0649-mirror-the-unwritten-gap-of-a-rule.md)）。
この節で間隔を「書かない」「未指定」と言うときは、両方の間隔を書かないことを指す。
張り出しは、コードブロックの直後の行と同じ関数で求める（[golem-driver ADR 0033](golem-driver/adr/0033-ruby-after-code-block.md)）。

- 段の中の罫線の領域の行の数は `k = max(0, ceil((i + w + o + r - (p - h)) / p))` である。罫線は段落の字面（前の罫線では一行目の字面を `r` だけ延ばした端）から `i` だけ離して引き、切り上げで余った距離は外側の間隔に入れる。どちらの間隔も書かなければ、距離 `k × p + (p - h)` から `r` を除いた範囲の中央に引く。
- 段の始まりの前の罫線と、段の終わりの後の罫線は、外側の間隔を数えず、`k = max(1, ceil((i + w + r) / p))` とする。段の終わりの後の罫線では `r` は 0 である。段の終わりで終わるかは、段の中の `k` で置いたときにまとまりの終わりが段の終わりに達するかで決める。
- 後の罫線を持つ罫線つきのまとまり（段落か見出し）の直後に、前の罫線を持つ罫線つきのまとまりが同じ段で続くと、二つの罫線を一つの領域に置く（[root ADR 0449](adr/0449-share-rule-areas-with-ruled-headings-in-both-placements.md)）。組み合わせは、段落と段落、段落と見出し、見出しと段落、見出しと見出しの四つである。`k = max(0, ceil((iA + wA + max(oA, oB) + wB + iB + rB - (p - h)) / p))` である。`rB` は後のまとまりの最初の行の張り出しで、後のまとまりが見出しなら見出しの最初の行の張り出しである。四つの間隔のどれも書かなければ、距離から `rB` を除いた範囲を三つに等しく分け、余りは真ん中に入れる。`space-between` の空きの行があれば、二つの領域は別に数える。

自由な配置では、行ボックスの先頭を x、行送りを p、文字の大きさを h とし、字面の始まりを `x + floor(p / 2) - floor(h / 2)`、終わりを始まりに h を足した位置とする。
隣接する行の字面のあいだの距離を g として、段内の罫線の追加量は `max(0, i + w + o + r - g)` sp とし、格子行へ切り上げない。
負の g も式のまま扱う。
間隔の指定があれば内側の間隔を保ち、余りを外側へ置く。
間隔が未指定なら、張り出しと線の太さを除いた距離の中央へ線を置き、奇数 sp の余りを外側へ置く。

二つの罫線が領域を共有する場合は、必要量 `iA + wA + max(oA, oB) + wB + iB + rB` から g を引いた非負の長さを追加する。
格子への配置と同じく、共有するのは段落と段落、段落と見出し、見出しと段落、見出しと見出しの四つの組み合わせである（[root ADR 0449](adr/0449-share-rule-areas-with-ruled-headings-in-both-placements.md)）。
g は、前のまとまりの最後の行の字面の終わりから、後のまとまりの最初の行の字面の始まりまでの距離であり、見出しの字面は見出しの実寸の字面とする。
指定した内側の間隔を保ち、余りは罫線のあいだへ置く。
すべての間隔が未指定なら、線の太さと張り出しを除いた距離を三つに分け、割り切れない sp は中央へ置く。
段落間のアキを挟む場合は領域を共有せず、各罫線の外側の境界をアキの領域の端とし、アキの長さを罫線の間隔へ流用しない。

段端では外側の間隔を捨て、対象の行の前の空きを `a = floor(p / 2) - floor(h / 2)`、後ろの空きを `b = p - h - a` とする。
先頭の追加量は `max(0, i + w + r - a)`、末尾は `max(0, i + w - b)` sp とし、行ボックス内の空きを二重に数えない。
間隔が未指定なら、追加後の字面と段端の距離から線の太さと張り出しを除いた中央へ線を置き、奇数 sp の余りは段端側へ置く。
段の中の追加量で置いた後の罫線が段の終わり（脚注があれば注の領域の始まり）を越えるなら、その罫線は段の終わりの後の罫線として末尾の追加量で数える。
最小一格子行の予約は行わない（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。

次の規則は両方の配置方式に適用する。

- `keep-in-column = false` の罫線は、版面の上端（縦組みでは右端）に接する段の始まりと、段の終わりで、本文側の領域を増やさずに版面の外の余白に引く（[golem-driver ADR 0040](golem-driver/adr/0040-rules-outside-column-only-at-type-area-edge.md)）。ページの途中から始まる段（版面と違う段数の索引の段）の始まりの前の罫線は、前の内容に重ならないよう、`keep-in-column = true` と同じく段の中に収める。行送りの方向には段間がないので、罫線が段間に入る位置はない。段の終わりの後の罫線は、その段に脚注があれば段の中に収める。組んだ一行目の張り出しを足すと余白を超える段落も、段の中に収める。版面の外に線の全体が収まり、内側の間隔も取れるときは、本文の側に追加の長さを取らない（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
- 自由な配置では、段の終わりの後の罫線を版面の外に引くのは、罫線を最後の行のすぐ後に置く位置が段の終わり以降にあるときだけである（[root ADR 0450](adr/0450-put-free-placement-rules-after-outside-the-column-end.md)）。その位置は、間隔を書いた罫線では最後の行の字面の終わりから `i` だけ離した位置、間隔を書かない罫線では最後の行の行ボックスの終わりと字面の終わりの遅いほうである。罫線が `keep-in-column = false` で、その段に脚注がなく、この位置が段の終わり以降にあり、罫線が段の終わりからはみ出す長さが版面の外の余白に収まるとき、罫線をこの位置に、段の領域を増やさずに引く。このとき、段の中の追加量で置く罫線よりも、この位置を先に取る。罫線を段の外に引いたら、その段を閉じ、続く内容（行、見出し、ブロック、図版、注）は次の段から置く。三つの条件のどれかが成り立たなければ、段の中の追加量か段の終わりの追加量で段の中に収める。
- 罫線は版面の外（余白）に出してよいが、仕上がりの線と、段組みの版面での段間の半分を超えると、版面を計算できないエラー（G07159。[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）とする。行の方向では `start-indent`、`end-indent`、`length` で出る量を左右（縦組みでは天地）の余白と比べ、行に直交する方向では `keep-in-column = false` の罫線の `i + w` を天地（縦組みでは左右）の余白と比べる。余白は奇数ページと偶数ページの狭いほうである。段間の半分と比べるのは行の方向の三つのキーだけで、行に直交する方向の罫線は段間と比べない（[golem-driver ADR 0040](golem-driver/adr/0040-rules-outside-column-only-at-type-area-edge.md)）。塗り足しには出さない。安全域は golem preflight の G09012 が検査する。
- 罫線は、罫線の指定の線の種類と色で、塗った矩形、円、曲線として描く。golem preflight には、種類「段落の罫線」と「見出しの罫線」の罫線として渡す。

`size` と `lines` を省いた見出しは、キーごとに次の既定の値で組む（[golem-driver ADR 0032](golem-driver/adr/0032-default-heading-styles.md)）。
本の言語（マニフェストの `language`）の主の副タグが `ja` の本と、ほかの言語の本とで、`lines` の既定が違う（[ADR 0308](adr/0308-tell-a-japanese-book-by-the-primary-subtag-of-its-language.md)）。
主の副タグは最初の `-` の前を英小文字にしたものであり、`JA` と `ja-JP` の本も日本語の本として扱う。
`zw` は版面の文字の大きさを一字とする。

| 階層 | `size` | `lines`（`ja`） | `lines`（ほかの言語） |
| --- | --- | --- | --- |
| 1 | `"1.5zw"` | 5 | 6 |
| 2 | `"1.25zw"` | 3 | 4 |
| 3 | `"1zw"` | 2 | 2 |
| 4 から 6 | `"1zw"` | 1 | 1 |

既定の `lines` が一ページの行数を超える版面では、既定の `lines` を一ページの行数に切り詰める。
書いた `lines` は切り詰めず、一ページの行数を超えれば G07024 とする。
見出しを本文と同じ大きさで、前後に空きを入れずに組むには、各階層に `size = "1zw"` と `lines = 1` を書く。

### 柱とノンブル

柱[^running-head]とノンブルは、マスターページ（`[masters.<名前>]`）の `running-head` と `folio` で置く（[golem-driver ADR 0014](golem-driver/adr/0014-running-heads.md)）。
`running-head` の `position` は柱の位置であり、`folio` の `position` と同じ値（`"top-outside"` など）をとる。
値は `top-` または `bottom-` に `outside`、`inside`、`center`、`left`、`right` を続けたものである（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。
`left` は版面の左端に左揃え、`right` は版面の右端に右揃え、`center` は版面の左右の中央に中央揃えで置く。
左右非対称の余白でも中央の基準は用紙でなく版面であり、複数行の柱の各行にも同じ揃えを適用する。
上下のアンカーは、天または地の余白の中央である。
左右固定モードでは `inside` と `outside` を含む位置を G03018 とし、未使用のマスターも検査する。
ほかの値は、`style.toml` を読むときに、その `position` の値の位置で G03018 とする（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。

`folio` と `running-head` の `position` には、`"frame"` も書ける（[root ADR 0809](adr/0809-place-folios-and-running-heads-in-master-frames.md)）。
`"frame"` の柱とノンブルは、マスターページが置くフレームの `markup` の `[folio]` と `[running-head]` の位置にだけ出す（「[ノンブルと柱を置くフレーム](#ノンブルと柱を置くフレーム)」の節）。
ノンブルと柱を並べるときや、ページの決まった位置に置くときに使う。
内容、書式、`character-style` は、どの `position` でも同じ書き方で書く。

柱の内容は、`content` に両方のページの値を一つ書くか、`even`（偶数ページ）と `odd`（奇数ページ）の両方に書く。
柱の偶数と奇数はページの通し番号で決め、ノンブルのラベルの値を使わない。
見開きモードのセクションの改ページは `start` の偶奇に合わせるので、通し番号の偶奇はノンブルの番号の偶奇と等しい（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。

ノンブルの `folio` の `format` の差し込みは、ページの通し番号ではなく、ページラベルの番号を書く（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)、「プロジェクトの構成と import」の節）。
表記を書かない `{n}` は、ページのセクションの表記で書き、表記を決めていないセクションでは算用数字で書く。
`{n:upper-roman}` のように表記を書いた差し込みは、セクションによらずその表記で書く。
白ページ、柱を描かないページ、`drawsFolio` の判定は、ページラベルでなく通し番号で決める。

左右固定モードの `page-numbering.start` はラベルの値だけを指定し、開始番号の偶奇を合わせる白ページを入れない。
セクションは、今のページが空ならそこで、内容があれば次のページで始まる。
明示した `@page-break recto` と `verso`、段落と見出しの `page-break` は、両モードともページの通し番号の偶奇を使い、必要なら白ページを入れる（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。

```toml
[masters.book]
# 偶数ページに書名、奇数ページに章の番号と短い題
running-head = { position = "top-outside", even = "title", odd = "heading.1.numbered" }

[masters.dictionary]
# 偶数ページにページの最初の項目、奇数ページに最後の項目
running-head = { position = "top-outside", even = "heading.2.short", odd = "heading.2.short.last" }
```

柱の内容の値は次のどれかとする。
l は 1 から 6 の整数であり、ほかの値は G03014 とする（[ADR 0188](adr/0188-headings-beyond-level-3.md)）。

| 値 | 柱に出すもの |
|---|---|
| `heading.<l>.short` | 階層 l の見出しの短い題（`@toc-title`、なければ見出しの題） |
| `heading.<l>.numbered` | 階層 l の見出しの番号の表記、区切り（「目次と文書構造の参照」の節の番号と題のあいだの区切りの規則による）、短い題。番号のない見出しは短い題だけ |
| `heading.<l>.short.last`、`heading.<l>.numbered.last` | 上と同じ。ページの中の見出しの選び方を「最後」にする |
| `title` | マニフェストの `metadata` の `title`（書名） |
| `none` | 何も出さない |

`.last` を付けない値は、そのページで始まった階層 l の見出しの最初のものを出し、なければページの始まりの時点で有効な階層 l の見出しを出す。
`.last` を付けた値は、そのページで始まった階層 l の見出しの最後のものを出し、なければページの終わりの時点で有効な階層 l の見出しを出す。

有効な見出しは、文書の順に見出しをたどって決める。
階層 l の見出しが現れるとそれが有効な見出しになり、l より上の階層の見出しが現れると階層 l の有効な見出しはなくなる。
章が変わった後に、前の章の最後の節の題を柱に出さないためである。

内容の値が正しくない場合は G03014 とする。
次の場合は G03149 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

- `content` と `even` または `odd` を一緒に書いた。
- `even` と `odd` の片方だけを書いた。
- どれも書かない。

柱に使う見出しの階層は内容の値で決めるので、見出しの側の `[headings.<階層>]` には `running-head` を書けない（G03019）。

柱は、見出しの短い題のインラインを保って組む（[root ADR 0791](adr/0791-keep-heading-inlines-in-running-heads.md)）。
ただし、柱は横書きで、ルビの読みを添える場所が無く、同じ題を何ページにも出すので、次のインラインは変えて写す。

| 見出しのインライン | 柱 |
|---|---|
| 正立、縦中横、表記を付けた数 | 横書きの普通の字 |
| ルビ | 親文字だけ |
| `[fill]` | 空白一つ |
| リンク、`[ref-number]`、`[ref-title]` | 中の字 |
| 脚注、傍注、章末注、索引の印、チャネル項目、引用、`[ref-page]`、改行 | 出さない |
| 数式、`tikz`、強調、圏点、色、文字スタイルなど、ほかのもの | そのまま |

この変換は、ほかのインラインの中にあるものにも、どの深さでも当てる。
見出しに書いた文字スタイルは、`running-head` の `character-style` の内側に当たる。
番号つきの柱は、番号と題をつないだ行か `title-format` の行の、題の位置にこのインラインを置く。
書名などの差し込みの値と書式の文字は、字のまま組む。

高い数式を持つ行も、ベースラインは字だけの行と同じ位置に置き、本文の版面とページは変わらない。
高い数式が版面や用紙の端に掛かっても、警告は出さない。

`content`、`even`、`odd` には、上の語彙の文字列のほかに、文字列の配列で柱の書式を書ける（[golem-driver ADR 0022](golem-driver/adr/0022-running-head-formats.md)）。
配列の各要素が柱の一行であり、配列の順に天から地へ重ねる。
文字列は語彙の名前、配列は書式と、値の型で読み方を分ける。
綴りを誤った語彙の名前が、固定の文言として黙って柱に出ないようにするためである。
`even` と `odd` の片方を文字列、もう片方を配列で書いてもよい。

```toml
[masters.body]
# 書名と章の番号と題を一行に並べる
running-head = { position = "top-outside", content = ["{meta.title}　{heading.1.numbered}"] }

[masters.book]
# 偶数ページに書名、奇数ページに章の題と節の題（節がなければ章の題だけ）
running-head = { position = "top-outside", even = ["{meta.title}"], odd = ["{heading.1.short}　{heading.2.short?}"] }

[masters.twoline]
# 書名の行と章の題の行を重ねる
running-head = { position = "top-outside", content = ["{meta.title}", "{heading.1.short}"] }
```

語彙の値は、読み込みで同じ意味の書式に直す。
`"heading.<l>.short"` などは `["{heading.<l>.short}"]` などと、`"title"` は `["{meta.title}"]` と同じ意味である。
`"none"` は書式では書かない。

柱の書式の各行は、「差し込みのある書式」の一つであり、文字、エスケープ、差し込みからなる。
差し込みは `{` と `}` で囲み、文字の `{` と `}` は `\{` と `\}` で書く。
柱の差し込みは数の差し込みではないので、表記を書けない。
旧記法の `{{` と `}}` は、`style.toml` を読むときにエラー（[G03252](diagnostics/03.md#g03252)）とし、ビルドを止める（[ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)）。
エラーは行ごとに一つで、位置はその行の値である。

| 差し込み | 値 |
|---|---|
| `{heading.<l>.short}` | 階層 l の見出しの短い題 |
| `{heading.<l>.numbered}` | 階層 l の見出しの番号の表記、元の見出しの階層の区切り（`[headings.<l>]` の `number-title-separator`、[Golem ADR 0372](adr/0372-number-title-separator.md)）、短い題。`[headings.<l>]` に `title-format` があれば、`{title}` を短い題にしたその書式（[root ADR 0463](adr/0463-title-formats-for-numbered-headings-and-captions.md)）。番号のない見出しは短い題だけ |
| `{heading.<l>.number}` | 階層 l の見出しの番号の表記だけ。番号のない見出しでは値がない |
| 上の三つの末尾に `.last` | ページの中の見出しの選び方を「最後」にする |
| `{meta.<キー>}` | マニフェストの `[metadata]` の値。キーは `title`、`title_reading`、`edition`、`publisher`、`date`、`language`、`id` |
| `{set.<名前>}` | そのページのファイルで `@set` した変数か、そのファイルが `@import ... { <名前> }` で並べて取り込んだ変数。`@import ... { <元の名前> as <名前> }` で別名を付けて取り込んだ変数は、別名で参照する（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)） |
| `{set.<名前空間>.<名前>}` | そのページのファイルが `@import ... * as <名前空間>` で取り込んだ変数 |
| `{vars.<名前>}` | マニフェストの `[vars]` の変数。表の中の値は `{vars.author.short}` と書く（[docs/adr/0185](adr/0185-project-wide-variables.md)） |

差し込みの l は、語彙の値と同じく 1 から 6 の整数であり、ほかの値は G03014 とする。
見出しの選び方は、上の語彙の値と同じである。
`meta.creators` は配列なので書けない。
著者名を柱に出す場合は、`@set` で文字列の変数を作る。
`@set` の変数は、そのページのファイル（マスターページを選ぶのに使うファイル）の変数である。
本の全体で同じ値を出したい場合は、マニフェストの `[vars]` に置き、`{vars.<名前>}` で出す。
変数の値は、文字列はそのまま、数は式文脈 `[= ...]` で本文に埋め込んだときと同じ文字列にする。

差し込みの値は、次の場合に「ない」とする。

- 有効な見出しがない。
- `number` で、見出しが番号を持たない。
- マニフェストにそのキーがない（`edition`、`publisher`、`title_reading`）。
- 値が空の文字列である。

差し込みの名前の末尾に `?` を付けると（`{heading.2.short?}`）、値がないときに空の文字列として扱う。
各行の柱は、次の順に決める。

1. `?` のない差し込みのうち、一つでも値がなければ、その行を描かない。
2. `?` を付けた差し込みのうち、値のないものは空の文字列にする。
3. できた文字列の先頭と末尾の空白（U+0020 と U+3000）を取り除く。
4. 取り除いた結果が空の文字列なら、その行を描かない。

題に式がある行では、値の有無、3 の空白の範囲、4 の空かどうかを、式を字にした文字列で判定する（[root ADR 0791](adr/0791-keep-heading-inlines-in-running-heads.md)）。
式を字にすると、数式は TeX の原文、`tikz` は `alt` になる。

すべての行を描かない場合は、柱を描かない。
3 の手順は、節の題がないときに章の題の後に全角の空白が残らないようにするためである。

柱の各行は、本文の行送り（`[page.grid]` の行送り）で重ね、アンカーの揃え（`outside` なら小口の側、`inside` ならノドの側、`center` なら中央）にそろえる。
行を重ねる向きは、版面との空きを変えないように決める。
天の位置では、最後の行（版面に最も近い行）のベースラインを一行の柱と同じ位置に置き、それより前の行を行送りずつ天の側へ置く。
地の位置では、最初の行のベースラインを一行の柱と同じ位置に置き、それより後の行を行送りずつ地の側へ置く。
描かない行は詰め、残った行を版面の側から順に置く。

書式の diagnostics は次のとおりである。

- 書式の誤りは G03014 とし、位置は誤りのある値とする。次のものが当たる。
  - 閉じていない `{`、対にならない `}`
  - `{`、`}`、`\` のほかの字が後に続く `\` と、書式の末尾の `\`
  - 空の差し込み `{}`、表にない差し込みと `{meta.creators}`、表記を書いた差し込み
  - 空の配列、空の文字列の要素、改行を含む要素、文字列でない要素
  - `{` を含む文字列の値（書式は配列で書く）
- `{set.<名前>}`（`?` なし）が、そのマスターページを使う章のファイルで定義されていない場合は G02067、参照する変数の値が文字列でも数でもない場合は G02068 とする。どちらも S0 の評価の後に章のファイルごとに検査し、位置はそのファイルの先頭とし、`style.toml` の先頭を関連する位置として添える。PDF をターゲットに含むビルドと `golem check`[^check-pdf] だけで検査する。
- `{vars.<名前>}`（`?` なし）の名前が `[vars]` にない場合は G03111、値が文字列でも数でもない場合（真偽値、配列、表）は G03112 とする（[docs/adr/0185](adr/0185-project-wide-variables.md)）。`manifest.toml` と `style.toml` を読んだところで検査するので、章のファイルを評価せずに決まり、章の数によらず書式の行と名前ごとに一度だけ出す。位置は `style.toml` の書式の行の値とする。`golem check`、`golem build`、LSP のどれでも出る。
- 描く柱の行の幅が、そのページの版面の幅を超える場合は G07051（警告）とする。柱は折り返さず、余白へ伸ばして組む。行の幅は式を組んだ幅で測り、同じ文字列の行には一つだけ出す。
- 書式の行の数の最大と行送りから、最も外側の行の字の外枠が仕上がりの判型の外に出る場合は G07052 とする。`style.toml` だけで決まるので `golem check` でも出る。

次のページには柱を描かない。

- 白ページ。ノンブルも描かない。
- `page-break = "recto"` の見出しを置いたページ。章の始まりのページ（章扉を含む）に柱を出さない、和文と欧文の書籍の慣習に合わせる。固定の文言だけの柱も描かない。
- 内容の値が `none` のページと、すべての行を描かないページ（有効な見出しがない、最初の章より前のページなど）。
- マスターページが `running-head` を持たないページ。

各ページには、そのページの内容が属する章のファイルのマスターページを使う。
ページのファイルは、そのページの最初の行を組んだファイルとする。
行を一つも置かないページは前のページのファイルを使い、最初のページに行がなければマニフェストの最初の章のファイルとする。
ページの最初の行より前にあって同じファイルにある `@master` のうち、最も近いものがあれば、そのページのマスターページはその `@master` の名前のマスターページとする（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）。
無ければ、ファイルのマスターページを使う。
ファイルのマスターページは、マニフェストの章の項目の `master` とする。
`master` のないファイルは、`body` という名前のマスターページがあればそれを、なければ名前の順で最初のマスターページを使う。
マスターページが一つもなければ、柱もノンブルも描かない。
前付けの目次のページなどで柱を消したい場合は、`running-head` のないマスターページを章の項目の `master` に指定する。

柱とノンブルは、マスターページの `running-head` と `folio` のそれぞれの `character-style` に書いた文字スタイルで組む（[Golem ADR 0364](adr/0364-running-head-folio-style.md)）。
文字スタイルは、本文の役割の書体と版面の文字の大きさの上に当てる。
書体、文字の大きさ、色のほか、合成の太字と斜体、トラッキング、ベースラインシフト、OpenType の機能も、段落の中の文字スタイルと同じく当たる。
文字スタイルの下線、取り消し線、背景も、柱とノンブルに描く（[Golem ADR 0410](adr/0410-draw-decorations-of-running-heads-and-folios.md)）。
柱とノンブルの下線、取り消し線、背景は、同じ文字スタイルと文字列を横組みの本文の一行に置いたときと同じものを、本文の行と同じ順（背景、下線、字、取り消し線）で描く。
縦組みの本でも柱とノンブルは横書きなので、これらも横組みの行の規則で描く。
背景の余白（`padding`）と、下線と取り消し線の位置、太さ、線種、色は、本文の行と同じ規則で決める。
ただし、背景の余白は字の前後に重ねて塗るだけで、柱とノンブルの字の位置も、行の高さと位置も変えない。
下線、取り消し線、背景は、柱とノンブルの字と同じく `Pagination` のアーティファクトとして描く。
golem preflight では、背景のスウォッチが使ったスウォッチに入って G09015 の対象になり、下線と取り消し線が本文の下線と取り消し線と同じく罫線の検査の対象になる。
隠しノンブル（[Golem ADR 0365](adr/0365-hidden-folio-style.md)）には、下線、取り消し線、背景を描かない。
`size` を `zw` で書けば、版面の文字の大きさを基準にする。
`character-style` を書かなければ、本文の役割の書体と版面の文字の大きさで、色を付けずに組む。
柱の文字スタイルはノンブルの見た目を変えず、ノンブルの文字スタイルは柱の見た目を変えない。
奇数ページと偶数ページの柱は、内容が違っても同じ文字スタイルで組む。
柱とノンブルの横の位置（中央や行末へのそろえ）と G07051 の柱の幅は、文字スタイルを当てた書体、文字の大きさ、OpenType の機能、トラッキングで測り、次の段落のアキ量のセットの空きも含める。
G07052 の柱の字の外枠は、文字スタイルを当てた文字の大きさで測る。
`character-style` に `[character-styles]` にない名前を書くと、`style.toml` を読むときに G03013 とする。
`size` を書くか `based-on` で引き継ぐ文字スタイルで組んだ柱とノンブルの文字は、G09003 の大きさの出どころを、`size` を書いた定義とする。
縦組みの本でも柱は横書きで描く。
柱は行の格子の外に描き、改ページに影響しない。

柱とノンブルの字と字のあいだには、段落スタイル `body` の `aki-set` のアキ量のセットの空きを入れる（[ADR 0651](adr/0651-set-running-heads-with-the-body-aki-set.md)）。
空きは、同じ字の並びを `body` の段落の一行に置いたときと同じ規則で決め、その最適の値をとる。
和欧間の空きのほか、括弧、句読点、中点類の空きもセットのとおりに入れ、本文と同じく括弧類と句読点は字幅を詰めてから空きを足す。
空きの長さは、柱とノンブルの文字スタイルを当てた文字の大きさで測る。
柱の各行とノンブルは、行分割も行の調整もしないので、空きを伸び縮みさせない。
たとえば既定のセットでは、柱の `第1章` の「第」と「1」、「1」と「章」のあいだに四分の空きが入る。
柱とノンブルの両端には、セットの段落の先頭、行頭、行末の空きを使わない。
端の括弧類と句読点は、端の側を詰めず、全角の字幅のまま組む。
柱とノンブルに、別のアキ量のセットを選ぶ欄はない。

#### 原稿でマスターページを選ぶ

ブロックコマンド `@master <名前>` は、それより後に最初の行を置くページのマスターページを、原稿の中で選ぶ（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）。
`@master` はページを分けず、本文の流れで場所を占めない。
ページの最初の行より前に書いた `@master` はそのページから、ページの途中に書いた `@master` は次のページから適用される。
そのページから変えたいときは、`@master` の前に `@page-break` を書く。
`@master` が適用されるのは、そのファイルの終わりまでであり、次のファイルには及ばない。
次のファイルのページは、そのファイルの `@master` が無ければ、マニフェストの規則のマスターページを使う。

`@master` の引数がマスターページの名前一つでないか、本体があるときは G02333 とし、名前が `[masters]` に無いときは G02334 とする。
どちらの `@master` も捨てる。
`@master` は意味論 IR の `MasterBlock`（CBOR のタグ 18）になり、プラグインと Emet も `MasterBlock` を作れる。
`[masters]` に無い名前の `MasterBlock` は、フィルターの後に G02334 として捨てる。
HTML、EPUB、プレーンテキストは、`@master` に何も書かない。
`master` は、名前を並べた取り込みとプラグインの `block-overrides` で上書きできる組み込みのブロックコマンドである（「プラグイン」の「種類」の節の表）。

#### マスターページの親

`[masters.<名前>]` の `based-on = "<親の名前>"` は、親のマスターページの項目を引き継ぐ（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）。
子は、自分に書かなかった `running-head`、`folio`、`body-frame` を親から引き継ぐ。
`frames` と `paths` は、親の項目の後に子の項目を続けたものとし、同じ名前が親と子の両方にあれば親の位置に一つだけ置く。
親は、さらに親を持てる。

`based-on` の名前が `[masters]` に無ければ、その値の位置に G03316 とする。
`based-on` をたどって自分に戻れば、その輪の各マスターページの `based-on` の位置に G03317 とし、輪の `based-on` を無いものとして扱う。

マスターページの項目の名前の検査（`frames` の G03289、`paths` の G03310、G03313、`folio` の書式と、柱とノンブルの文字スタイルの検査）は、`style.toml` に書いたマスターページごとに行う。
子が親から引き継いだ項目では繰り返さないので、一つの誤りは一度だけ報告される。

### HTML と EPUB が使う設定

EPUB と HTML は、`style.toml` の一部（フォント、文字スタイル、段落スタイル、区切りスタイル、色、番号の表記）を使い、版面とマスターページは無視する。
色は、印刷用の値を sRGB に近似して使う。
CSS を直接書く欄は設けない。
CSS を書けると、媒体契約の外で見た目を変える抜け道になるためである。

### ルビの配置

`[composition.ruby]` は、ルビの配置と親文字の字間を決める（[golem-layout ADR 0009](golem-layout/adr/0009-ruby-placement.md)）。
一つのルビのコマンドは、親文字一つと読み一つを持つ（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
組版と各出力は、隣り合うルビの組を作り、組に入るかどうかと親文字の字数で、ルビをモノルビとグループルビに分ける。

- 隣り合うルビの組：同じインラインの列の中で、あいだにほかのインラインを挟まずに隣り合う `Ruby` の並び。字を持たないものも含め、インラインを一つでも挟めば組を切り、文字スタイルや圏点などの入れ子をまたぐ `Ruby` は組にしない。空の読みのルビは組に入れず、個別の指定（`side`、`overhang-side`、`size`、`align`）と、`other=` を書いたかどうかが等しい `Ruby` だけを組にする。コメントは IR に残らないので、組を切らない。
- モノルビ：二つ以上の `Ruby` の組の各ルビ（熟語ルビの規則で組む）と、組にならない、一字の親文字に振るルビ
- グループルビ：組にならない、二字以上の親文字に振るルビ

`adjacent` が `"separate"` のときは組を作らず、`Ruby` を一つずつ組む。
見出しの題を目次と `[ref-title]` に写すときは、写した題の IR で組を作る。
写した題から索引の印が除かれるので、本文と写しで組が違いうる。

八つの欄はどれも省ける。
既定値は、JLReq が一般的な処理として示す組み方である。

| 欄 | 値 | 既定値 | 意味 |
|---|---|---|---|
| `mono-align` | `"center"`、`"start"` | `"center"` | モノルビが親文字より短いときの配置。中付きか肩付きか |
| `group-align` | `"1:2:1"`、`"0:1:0"`、`"center"`、`"start"` | `"1:2:1"` | グループルビが親文字より短いときの読みの配置 |
| `base-spacing` | `"1:2:1"`、`"0:1:0"`、`"center"` | `"1:2:1"` | ルビが親文字より長いときの、親文字の字間の空け方 |
| `overhang` | 寸法 | `"0.5zw"` | 片側で隣の文字にかける量の上限。`zw` は段落の文字の大きさで数える |
| `overhang-onto` | `"kana"`、`"none"` | `"kana"` | `"kana"` は仮名と約物の空きにかけ、`"none"` はかけない |
| `reading-style` | 文字スタイル名 | なし | 読みだけに当てる文字スタイル |
| `adjacent` | `"jukugo"`、`"separate"` | `"jukugo"` | `"jukugo"` は隣り合うルビの組を熟語ルビの規則で組み、`"separate"` は一つずつ組む（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)） |
| `base-tracking` | -1000 から 10000 の整数 | `0` | 親文字の隣り合う二字のあいだに足す空き。単位はその前の字の大きさの 1/1000 |

配置の値の意味は次のとおりである。

- `"1:2:1"` は、字の間に等しい空きを入れ、両端にその半分を置く。
- `"0:1:0"` は、最初と最後の字を両端にそろえ、残りを字の間に等しく配る。
- `"center"` は詰めて中央に置き、`"start"` は詰めて始まりの側にそろえる。

読みが一字のときは、`"1:2:1"` と `"0:1:0"` は `"center"` と同じ配置になる。
負の寸法は G03143、列挙にない値は G03006 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

ルビが親文字より長いときは、前後それぞれの許された幅まで読みをかけ、残りの分だけ親文字の字間を `base-spacing` で空ける（[Golem ADR 0379](adr/0379-extended-ruby-placement.md)）。
圏点のない平仮名、片仮名、小書きの仮名、長音記号には、その字の送りの半分までかける。
約物には、ルビと接する側の実際の空きまでかける。
隣のルビには、その読みの空いている場所の分だけかける。
行頭と行末では外側へのかけを 0 にし、親文字を行端にそろえる。
隣り合うルビの組で、各ルビの読みを親文字の幅に収められず、読みの総幅も親文字の総幅を超えるときは、一つのグループルビに組み直す。
読みを振らない字はルビの外に書くので、組に入らず、組み直しの対象にならない。
ルビの参照は一つの `Reference` になり、ルビの外の字の参照はルビの外の参照として扱う（[Golem ADR 0393](adr/0393-references-in-ruby-segments-without-readings.md)、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。

原稿の `[ruby]` は、読みを位置引数に、親文字を散文スロットに一つずつ書く（`[ruby とうきょう: 東京]`、[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
読みと `other=` には地の文と `[kenten]` を書け、ほかのインラインは G02043 とする。
位置引数が 0 か 2 以上なら G02304、散文スロットが 0 か 2 以上なら G02038 とし、両方が誤っていれば両方を出し、どちらかを出したルビは組まない。
ルビは `/` の字でスロットも引数も分けない。
`[ruby]` は、個々のルビの配置、大きさ、置く側とかける側を上書きできる。
`side=before`（既定）は横組みの上と縦組みの右、`side=after` は反対側に読みを置く。
反対側の読みは `[ruby とうきょう other=Tokyo: 東京]` のように `other=` に書き、`side` の側と反対側の両方に読みを置く。
両側の読みは別々に測り、長い方を収める共通の親文字の幅で組む。
空の `other=` は G02317、`side=both` は G02157 で原稿位置に報告し、`side=both` のメッセージは `other=` を示す。

`overhang-side` は `none`、`start`、`end`、`both`（既定）で、かけを許す側を選ぶ。
`size` は `6pt` や `0.75zw` のような正の寸法で、`zw` はルビの外側の大きさ（添え字の範囲では名目の大きさ）で数える。
読みの大きさは個々の `size` を優先し、書かなければ `reading-style` の大きさ、それもなければ外側の大きさの半分にする。
`align` は `start`、`center`、`1-2-1`、`0-1-0` で、読みの配置と親文字の字間の配り方を上書きする。
未知のキー、列挙にない値、正でない寸法は G02157 で原稿位置に報告する。
寸法の sp 値、または zw の分子と分母が意味 IR の int64 に収まらないときは G02091 とする。
読みの中の `[kenten]` は、その読みの外側に圏点を置く。
ルビの外側を `[kenten]` で囲むと、各側の読みの外側に圏点を置く。

HTML と EPUB は読みの側を `ruby-position`、配置を `ruby-align`、読みの大きさを `rt` の `font-size` で表す。
両側は入れ子の `ruby` にし、`side` の側の読みの `ruby` を反対側の読みの `ruby` で包む。
実際の配置とかけは閲覧ソフトのルビの処理に従う。
HTML と EPUB は、個別の指定の無い隣り合うルビの組を一つの `ruby` 要素にし、その中に各ルビの親文字と読みを並べる。
タグ付き PDF は、組の各ルビを一つの `Ruby` にし、組を一つのグループルビに組み直したときは組の全体を一つの `Ruby` にする。
テキスト出力は、組の親文字をつないだ後に、組の読みをつないで丸括弧に入れて書く。
両側ルビのテキスト出力では、ルビごとに、親文字の後に `side` の側と反対側の読みをそれぞれ丸括弧に入れて書く。

意味 IR のルビは、親文字、読みの文字列、反対側の読み（無ければ null）、配置情報を持つ（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
隣り合うルビの組は IR に持たず、組版と各出力が `adjacent` の欄に従って組を作る。
配置情報には側、かける側、寸法、配置、各読みの圏点を保持する。
形式は `modules/golem-doc/schema/golem-doc.cddl` の `ruby` と `ruby-options` に従う。

親文字の中に文字スタイルや色を書くと、PDF はその字だけを内側の設定で組む（[golem-layout ADR 0011](golem-layout/adr/0011-ruby-base-character-styles.md)）。
親文字の各字の送りはその字の書体と大きさで測り、隣のルビへのかけの余地も隣の親文字の各字で測る。
読みは、親文字の中の文字スタイルを受け継がない。
読みの位置は、親文字のうち最も大きい字に合わせる。
親文字の中ではペアカーニングと外側のトラッキングをかけず、親文字が大きくても行送りは広げない。

`base-tracking` は、親文字の隣り合う二字のあいだに、その前の字の大きさの 1/1000 を単位として足す空きである（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。
字は書記素のまとまりで数え、最後の字の後ろには足さない。
モノルビでは、一つのルビのコマンドの中のセグメントをまたいで、前のセグメントの最後の字と次のセグメントの最初の字のあいだにも足す。
この空きは、外側のトラッキングと同じく、行末に来たセグメントの後ろでは行分割の幅にも描画にも入れない。
読みの隣り合う二字のあいだには、`reading-style` の文字スタイルの `tracking` を読みの大きさで足し、一つのセグメントの読みの中だけに足す。
`reading-style` が無いか、その文字スタイルが `tracking` を書かなければ、読みの中には何も足さない。
外側のトラッキングは、読みの見た目が外側から引き継いでも、読みの中には足さない。
ルビの幅は、字間を足した親文字の送りの和と、字間を足した読みの送りの和を比べて決め、`base-spacing`、`mono-align`、`group-align` も字間を足した送りに当てる。
値が範囲の外にあるときと整数でないときは、トラッキングと同じく G03021 とする。

`reading-style` に文字スタイル名を書くと、読みだけにその文字スタイルを当てる（[Golem ADR 0369](adr/0369-ruby-reading-style.md)）。
文字スタイルが書かない書体、合成の太字と斜体、色は、ルビの外側から引き継ぐ。
文字スタイルが大きさを書かなければ、読みはルビの外側の大きさ（添え字の範囲では名目の大きさ）の半分で組み、書けばその大きさで組む。
大きさの `zw` は、半分にする前のルビの外側の大きさ（添え字の範囲では名目の大きさ）で数える。
PDF は、読みの各字の送りを、文字スタイルを当てた書体と大きさで測って配置する。
このため、親文字より大きな読みでは、親文字の占める幅も増える。
読みの文字スタイルは親文字に当たらないので、指定を変えても親文字の書体、大きさ、色は変わらない。
HTML と EPUB は、文字スタイルの宣言を `ruby > rt` の CSS に書き、大きさを書かない文字スタイルでは `font-size: 0.5em` とする。
`@style-def` で同じ名前の文字スタイルを定義したファイルでは、そのファイルの定義を当てる。
存在しない文字スタイルを指すと G03013 とする。

### 目次のリーダー

`[toc]` の `leader` は、PDF の目次のリーダーを `"dots"`（既定）か `"none"` で選ぶ（[golem-driver ADR 0009](golem-driver/adr/0009-pdf-toc-page-numbers.md)）。

### フレーム

フレームのレベル 2（名前の付いたフレームのあいだを利用者の決めた順に流すこと）と 3（フレームをまたぐ行の位置の合わせと見開きの制約）の型は無い（予定は [docs/roadmap.md](roadmap.md) の「フレーム」）。
`[frames]` の表は、テキストフレームを定義する表であり、レベル 2 と 3 のフレームとは別のものである。
テキストフレームの続きは `[frame-links]` で指定する（「フレーム」の節、[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0674](adr/0674-frame-overflow-severity.md)）。
レベル 2 と 3 のフレームを入れるときは、`[frames]` とは別のキーの名前を使う。

## 色

色は名前で指定する。
名前と CMYK 値の対応は、出力インテント（`style.toml` の `[color]` の `intent` に指定する ICC プロファイル）に束縛して定義する。
Golem が想定する出力インテントは、Japan Color 2001 Coated である。

スウォッチを HTML と EPUB に書く場合は、CMYK の値を RGB に近似する。
別に、共通の色計算モジュールには RGB から CMYK への固定の近似があるが、色指定のない図版や出力インテントによって自動的に呼ばない。
式と量子化は [golem-color の仕様書](golem-color/specifications.md) に定める（[root ADR 0474](adr/0474-centralize-color-conversions-with-a-fixed-approximation.md)）。

印刷用 PDF では、`cmyk` を指定した文字と罫線を DeviceCMYK で描く（[golem-driver ADR 0004](golem-driver/adr/0004-pdf-emphasis-and-character-styles.md)、[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。
色を指定しない文字は、色を設定せずに描く。
`plates` を指定したスウォッチの色空間は「特色と加工版」の節で定める。

トンボのレジストレーションの色には Separation の `All` を使う（[golem-pdf ADR 0007](golem-pdf/adr/0007-registration-crop-marks.md)）。
カラーグリフの sRGB については「PDF のカラーグリフ」の節を参照する。
レジストレーションの色を使えるのは golem-pdf の中のトンボだけであり、`style.toml` のスウォッチから使う手段はない。

しかし、写真などの画像の色は、ここまでの規則の例外とする。
図版の描画色を指定しない場合、Golem は画像の色を変換せず、ICC プロファイルを付けたまま PDF に埋め込む。
PDF の出力インテントが CMYK であることだけを理由に、RGB の画像や図版を CMYK にしない。
ICC プロファイルの保持と、プロファイルのない RGB への sRGB の付与は、色空間の変換ではない。
印刷用の色への変換は、印刷所の RIP[^rip] に任せる。
PDF/X-4 はこの形の画像を許している。
図版の明示的な色置換は、この色空間の変換とは区別する。
書き手が `[figures].color` で選んだ CMYK スウォッチで単色図版を描き直す場合は、元の一色か白黒の濃淡を、指定色へ置き換える。
HTML と EPUB の置き換えた色は、元の RGB からではなく、指定したスウォッチの CMYK から求めた RGB の近似色である。
多色の図版の色は保つ。
RGB に保存した白黒図版の明示的な置換も、元の見た目に近い CMYK を推定する処理ではない（[root ADR 0408](adr/0408-preserve-rgb-and-distinguish-explicit-figure-recoloring.md)）。

色を指定しない画像と図版は、次のように書く。

- プロファイルのない RGB の画像には、sRGB のプロファイルを付けて埋め込む。
- PDF の図版の DeviceRGB は、同じ考え方で、sRGB のプロファイルの ICCBased に置き換える（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)）。
- PDF の図版の DeviceCMYK は、変換せずにそのまま書くので、本の出力インテントの値として印刷される。
- SVG の図版の色も sRGB のまま、sRGB のプロファイルの ICCBased で書き、CMYK に変換しない（[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)）。

`[figures].color` を指定した図版は、対応する単色か白黒の濃淡をスウォッチの CMYK で直接描く（[root ADR 0403](adr/0403-include-grayscale-tones-in-single-color-figures.md)）。

### 特色と加工版

特色と加工版の名前、用途、代替色は、`style.toml` の `[[plate]]` に宣言する。 [root ADR 0660](adr/0660-print-plate-contract.md)
`name` は発注先と合意した名前を使い、空白と大文字小文字を含めて照合する。
`role` は `spot`、`white`、`varnish`、`op-varnish`、`high-uv`、`emboss`、`pseudo-emboss`、`foil`、`height` のいずれかとする。
`cmyk` は 0 から 65535 の整数を 4 成分並べる。
`role = "height"` には正の整数の `maxUm` を書き、濃度を 0 µm から指定した最大高さまでの比例値として扱う。

スウォッチの `plates` は、宣言した版名をキーとして 0 から 65535 の整数で濃度を指定する。
特色と加工版の色材は、文字、罫線、背景、パスの線と、[Emet の図版](#emet-が返すレイアウト-ir-の図版)（`Layout.Drawing` と `Pdf.Program`）の塗りと線に使える。 [root ADR 0792](adr/0792-paint-emet-drawings-on-their-plates.md)
[パスのグラデーション塗り](#パスのグラデーション塗り) と Emet の図版のグラデーションも、停止点のスウォッチの版で描く。 [root ADR 0793](adr/0793-shade-gradients-on-their-plates.md)
図版の単色化では、スウォッチの代替色を使う。
一つの版は `Separation`、複数の版は版名の UTF-8 のバイト順で並べた `DeviceN` で書く。
代替色は濃度で重み付けした各色の合計を成分ごとに 1 以下に収めた DeviceCMYK とする。
加工版を使うスウォッチには `overprint-stroke` と `overprint-fill` を明示する。
`overprint-mode` は 0 または 1 で、既定は 0 である。

Emet の図版では、塗りは塗りのスウォッチの `overprint-fill` に、線は線のスウォッチの `overprint-stroke` に従う。
`cmyk` のスウォッチのオーバープリントは、`overprint-mode` にも従う。
`Pdf.Program` の `FillColorSpace` と `StrokeColorSpace` で色空間だけを変えた後の色は、オーバープリントしない。
`Pdf.Program` の `FillStroke` と `FillStrokeEvenOdd` で、塗りと線の `cmyk` のスウォッチがどちらもオーバープリントし、`overprint-mode` が違うときは、同じパスを塗り、線の順に二度描く。

グラデーションの色空間は、停止点のスウォッチから次のとおり決める。

| 停止点のスウォッチ | 色空間 |
| --- | --- |
| すべて `cmyk` | DeviceCMYK |
| すべて `plates` で、版を合わせて一つ | その版の `Separation` |
| すべて `plates` で、版を合わせて二つ以上 | 版名の UTF-8 のバイト順の `DeviceN` |
| `cmyk` と `plates` が混ざる | シアン、マゼンタ、イエロー、ブラックに、版名の UTF-8 のバイト順の版を続けた `DeviceN` |

停止点のスウォッチに無い版の濃度は 0 とする。
混ざる場合の `cmyk` の停止点は 4 色の値だけを、`plates` の停止点は版の濃度だけを持ち、どの停止点も代替色に置き換えない。
この `DeviceN` は、属性の `Process` に DeviceCMYK と 4 色の名前を書く。

グラデーションは塗りなので、停止点のスウォッチの `overprint-fill` と `overprint-mode` に従う。
停止点の `overprint-fill` が違うか、どれも `true` で `overprint-mode` が違えば、G03435 とする。
色空間の版が 32 を超える場合も G03435 とし、`cmyk` と `plates` が混ざるときは 4 色も数に入れる。
参照の無いグラデーションの定義も検査する。
`overprint-stroke` は比べない。
`cmyk` だけのグラデーションは、オーバープリントしても、下のシアン、マゼンタ、イエロー、ブラックの版を抜き、下の特色の版だけを残す。
PDF の規格では、`overprint-mode = 1` の働きがシェーディングには適用されないので、値が 0 の版にも 0 を描く。
`overprint-mode = 1` の墨の文字が下の 4 色を残すのとは、結果が違う。

画面用 PDF では特色と加工版を代替色で描き、版を宣言した場合は G07168 で知らせる。

印刷用 PDF と同じフォルダーに書く `plates.json` は、`version`、`pdfSha256`、`plates` の順を持つ。
版の項目は `name`、`role`、`cmyk`、`maxUm` の順で、`maxUm` は高さ版以外では `null` とする。
版の配列は名前の UTF-8 のバイト順で、SHA-256 は小文字の十六進数で書く。
JSON に空白と末尾改行は加えない。
特色と加工版の分版には、同じハッシュの PDF とこの JSON を Shem に渡す。

## フォント

フォントはプロジェクトの中のファイルだけから読み込み、システムにインストールされたフォントは探さない。
システムのフォントはマシンごとに異なるので、探すと同じ入力から同じ出力が得られなくなるためである。

### 役割と OpenType の機能

フォントは `style.toml` で役割（本文、見出し、等幅など）ごとに指定する。
各役割には、和文と欧文で別のフォントを指定できる。
和文と欧文で別のフォントを組み合わせるのは、日本語組版の標準的なやり方である。
OpenType の機能（縦書き用の字形、プロポーショナルな字詰めなど）も、役割ごとに `features` で指定する。
縦書きの役割では、縦書き用の字形を既定で有効にする。

役割には、IPA の語のフォントを `ipa` で指定できる（[root ADR 0601](adr/0601-typeset-ipa-as-a-class-of-its-own.md)、「結合文字と異体字セレクタ」の節の IPA の語）。
値は、`ja` と `latin` と同じく、プロジェクトのルートからの相対パスである。
`ipa` のフォントは、役割の `instance` と `axes` で読み込む。
`ipa` のフォントは、IPA の語のほかの字には当たらない。
そのため、`ipa` だけを書いた役割は、本文の字を組むフォントを持たず、`ja` も `latin` も書かない役割と同じに扱う。

役割の `features` は、機能をそのままシェイピングに渡す。
ただし、役割の `punctuation-proportional` が既定の `false` なら、`palt` と `vpal` は JLReq の規則で前後の空きを決める約物に当てない（[docs/adr/0053](adr/0053-no-palt-on-jlreq-punctuation.md)）。
役割の `features` に書けるのは、文字スタイルの `features` と同じ四つの形（「style.toml」の節）だけであり、読めない要素は G03124 とする（[ADR 0268](adr/0268-opentype-features-on-character-styles.md)）。

役割の `punctuation-proportional` は、JLReq の規則で前後の空きを決める約物に `palt` と `vpal` を当てることを許す真偽値である（[ADR 0378](adr/0378-punctuation-proportional-features.md)）。
既定は `false` で、約物には `palt` と `vpal` を当てない。
`true` にしても、それだけでは機能を足さない。
`true` の役割の約物では、Golem は `-palt` と `-vpal` を足さず、役割、段落スタイル、文字スタイルの `features` に書いた `palt` と `vpal` や、`proportional-metrics` が足す `palt` と `vpal` がそのまま当たる。
さらに、横組みで `palt` が、縦組みで `vpal` が当たる約物には、Golem は `fwid` を足さない（「全角の字形と全角より狭い字形」）。
書き手が `features` に書いた幅の機能は、そのまま当たる。
`kerning = "japanese-equal-width"` の文字では、`true` の役割でも全角の送りを優先し、`-palt` と `-vpal` を足す。
この指定は PDF の計測と描画の両方のシェイピングに当たる。
HTML と EPUB は、この指定を使わず、`features` と `proportional-metrics` から作る CSS の機能の指定に従う。

縦書き用の字形がない文字のうち、UAX #50 の縦組みの向き（Vertical_Orientation）が R か Tr のもの（`U+2014` のダッシュなど）は、PDF では横組みの字形を時計回りに 90 度回転し、仮想ボディの中心を行の中心線にそろえて描く（[golem-driver ADR 0015](golem-driver/adr/0015-vertical-dashes.md)）。
ただし、フォントに縦書き用の字形があれば、R の文字でもその字形を正立で使う。

PDF の縦中横は、箱の文字列を横組みでシェイピングし、横組みの字として回転せずに左から右へベタで並べる（[golem-driver ADR 0045](golem-driver/adr/0045-draw-tate-chu-yoko-horizontally-in-pdf.md)）。
和文の書体の字面の枠の中心を箱の中心に置き、文字列の中心を行の中心線に置く。
送りの和 `W` が箱の大きさ `s` を超える文字列は、水平の比率 `⌊1000 × s / W⌋`（千分率）で縮めて一字分に収める。
一字の縦中横も同じ規則で描く。
縦中横は、外側のトラッキングを中の字の間に足さず、箱の後ろに一度だけ足す（[ADR 0370](adr/0370-tracking-inline-boxes.md)）。
中の字の間には、`[composition.tate-chu-yoko]` の `tracking` を足す（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。
値は -1000 から 10000 の整数で、単位は縦中横の大きさの 1/1000、既定値は 0 であり、範囲の外の値と整数でない値は G03021 とする。
空きは、隣り合う二つの書記素のまとまりのあいだに足し、最後のまとまりの後ろには足さない。
`[tcy]` で書いた縦中横、数の縦中横、注の印の縦中横のすべてに当て、`[upright]` には当てない。
空きを足した送りの和を `W` として上の縮めの規則に当てるので、箱の幅は一字のまま変わらない。
HTML と EPUB の縦中横は、CSS の `text-orientation` の既定の `mixed` に任せる。

`[upright: ABC]` は、縦組みの欧文を一つの書記素ごとに独立した文字枠へ入れ、回転せずに置く（[root ADR 0380](adr/0380-extended-japanese-composition.md)）。
字形を縮めずに枠の中央に置き、横組みでは普通の本文として組む。
HTML と EPUB は `text-orientation: upright` に写す。

`[warichu: 注記]` は、本文の半分の大きさで、行間のない 2 行の割注を組む（[root ADR 0380](adr/0380-extended-japanese-composition.md)）。
PDF は、各書記素をその書体の送りで測り、長い方の行幅が最小になる書記素境界で分ける。
同じ幅になる候補では、原稿の先頭に近い境界を選ぶ。
空の注は何も出さず、1 書記素の注は最初の行が空になる。
割注全体を一つの分けられない箱とし、2 行を本文の中心にそろえる。
HTML と EPUB は、半サイズの等幅枠を一書記素ずつに割り当て、同じ最小幅と同点時の規則で 2 行に分ける。
使用する書体の幅が異なるため、PDF と分割位置が異なる場合がある。
プレーンテキストでは、割注と正立欧文の中身を原稿の順に出す。
これら二つのコマンドの中身は地の文に限り、ほかのコマンドを含めると G02040 とする。
PDF の割注と正立欧文、HTML の割注と字送りは、書記素を golem-unicode の `Golem.Unicode.Grapheme` で分ける（[docs/adr/0411](adr/0411-segment-graphemes-and-words-in-haskell.md)）。

役割より細かく書体を変えたい場合は、`style.toml` に文字スタイルを定義し、本文から適用する。

文字スタイルと段落スタイルの `kerning` と `proportional-metrics`（「style.toml」の節）は、役割の `features` の後ろに機能を足して、PDF のシェイピングに渡す（[docs/adr/0020](adr/0020-indesign-character-features.md)）。
後ろの機能が前の同じ機能を上書きするので、役割の `features` に `palt` があっても、`kerning = "japanese-equal-width"` の文字では `-palt` が勝つ。
足す機能は次のとおりである。

- 欧文：`none` のときに `-kern` を足す。
- 和文：`none` のときに `-kern` と `-vkrn` を、`japanese-equal-width` のときに `-kern`、`-vkrn`、`-palt`、`-vpal` を足す。`japanese-equal-width` 以外で `proportional-metrics` が真なら、横組みで `palt` を、縦組みで `vpal` を足す。

ただし、役割の `punctuation-proportional` が `false` なら、JLReq の規則で前後の空きを決める約物（始め括弧類、終わり括弧類、句点類、読点類、中点類）には、カーニングの方式と `proportional-metrics` によらず、`palt` と `vpal` を足さずに `-palt` と `-vpal` を足す（[docs/adr/0053](adr/0053-no-palt-on-jlreq-punctuation.md)）。
役割の `features` の `palt` と `vpal` も、この `-palt` と `-vpal` が上書きする。
この既定の設定で約物に足す機能は、`metrics` で `-palt` と `-vpal`、`none` と `japanese-equal-width` で `-kern`、`-vkrn`、`-palt`、`-vpal` である。

### 機能の並び

PDF で字をシェイピングする機能の並びは、次の順につないだものである（[ADR 0268](adr/0268-opentype-features-on-character-styles.md)）。
後ろの機能が、前の同じタグの機能に勝つ。

1. 役割の `features`。
2. 段落スタイルの `features`。`based-on` の鎖の根から順に置く。
3. 文字スタイルの `features`。入れ子の外側から順に、各スタイルの中では `based-on` の鎖の根から順に置く。
4. Golem が足す機能。カーニングの方式、`proportional-metrics`、JLReq の約物の打ち消しと `fwid`（[ADR 0302](adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)）である。

つないだ並びは、タグごとに最後の値だけを、その最後の位置に正規の形で残してから sofel に渡す。
渡す機能の数に上限はない。
Golem が足す機能を最後に置くので、`features = ["palt"]` の文字スタイルでも、`kerning = "japanese-equal-width"` の和文は全角で組み、役割の `punctuation-proportional` が `false` なら、JLReq の約物には `palt` が当たらない。
約物の字形を半角の幅にする機能 `halt`、`vhal`、`chws`、`vchw` も、JLReq の規則で前後の空きを決める約物には当てない。
これらの機能は Golem の約物の空きと同じことを書体の側で行うので、重ねると空きが二重に詰まるためである。
並び（役割、段落スタイル、文字スタイル）がこれらを有効にしている字が約物のときだけ、4 の段で `-halt`、`-vhal`、`-chws`、`-vchw` のうち有効なものを足す。

機能の並びは見た目の一部である。
並びの違う字は別の箱になり、別々にシェイピングされるので、機能の境をまたいで合字とカーニングはかからない。
行分割の送りの計測と描画は、同じ並びでシェイピングするので、行分割の幅と描いた幅は一致する。
縦組みでも、`features` は書いたとおりに渡し、`palt` を `vpal` に読み替えない。
縦組みの中で回転して組む欧文と縦中横は、横書きの方向で同じ並びでシェイピングする。
ルビの読みは読みの文字スタイルと外側から引き継いだ機能で、圏点の字は役割の機能だけで、注の印は印の文字スタイルの機能で組む。

### 全角の字形と全角より狭い字形

JLReq の規則で前後の空きを決める約物には、`punctuation-width` が `"full-width"`（既定）なら、Golem が `fwid` も足す（[ADR 0302](adr/0302-full-width-glyphs-for-punctuation-and-boxes-for-narrower-ones.md)）。
Noto CJK の `“”‘’` のように全角でない字形を既定に持つフォントでも、全角の字形で組むためである。
ただし、役割の `punctuation-proportional` が `true` で、`kerning` が `"japanese-equal-width"` でなく、横組みで `palt` が、縦組みで `vpal` が当たる約物には足さない（[ADR 0378](adr/0378-punctuation-proportional-features.md)）。
役割、段落スタイル、文字スタイルの `features` をつないだ並びが、幅の機能 `fwid`、`hwid`、`pwid`、`twid`、`qwid` のどれかを値によらず含めば、Golem は `fwid` を足さず、書いた機能が当たる。
書体が `fwid` を持つかは調べない。
書体の持たない機能は字形に影響しないので、`fwid` を持たない書体の字形は変わらない。
Golem が足す `fwid` は、G08103 の対象にしない。

これらの約物の空きは全角を前提に決めるが、シェイピングした後の送り `a` が 1zw（その字の大きさ）より小さい字形もある。
`fwid` を持たない欧文のフォントの `“”‘’` や、`punctuation-width = "font"` か書いた機能で選んだ全角でない字形である。
この字形の箱の幅は、`a` と、1zw から前後の空きを引いた値の大きいほうとし、引いた空きは今のとおりアキ量のセットのグルーで戻す。
字形は箱の中に描き、始め括弧類は箱の終わりに、終わり括弧類、句点類、読点類は箱の始まりに、中点類は箱の中央に置く。
そのため、空白の隣や行の端でも、字形は次の字に重ならない。
縦組みでも同じ規則で、送りは行の方向の送り（横倒しの字形なら横の送り）とする。
送りが 1zw 以上の字形は、送りから前後の空きを引いた幅の箱に、前の空きの分だけ箱の始まりより前から描く。

PDF で、これらの約物の一字の字面（フォントの字形の枠の、行の方向の範囲）が同じ行の隣の字にかかれば、notice G07126 を出す。
字面がトラッキングを除いた箱の端から出た量が、その側の隣の箱とのあいだの空きより大きいときである。
行の端、ぶら下げた句読点、負のトラッキングだけによる重なりには出さない。
フォントのファイルとコードポイントの組ごとに一度、原稿の順で最初の約物に出す。

### 書体が持たない機能

PDF をターゲットに含む `golem build` は、有効にした機能を書体が持たないとき、G08103 で報告する。
書体が機能を持つとは、その書体の GSUB か GPOS の機能の一覧にそのタグがあることであり、用字系と言語系を問わない。
書体が機能を持たなければ字形は変わらないので、合成のスモールキャップは作らず、元の字形で組む。

報告の単位は、同じ見た目の字の連なり（ラン）である。
ランの字が使う書体（和文の字は和文の書体、欧文の字は欧文の書体）のどれもがその機能を持たないときに、報告する。
そのため、和文と欧文が混じったランで欧文の書体だけがスモールキャップを持つ場合は、報告しない。
止める機能（値 0）と、Golem が足す機能も報告しない。

G08103 は、フォントのファイルと機能のタグの組ごとに一つにまとめる。
位置は、その機能を有効にした `style.toml` の値のうち、ファイルの中で最初のものである。
`@style-def` だけがその機能を書いた場合は、その行を位置とする。
事実は `font`、`feature`、`pdf-pages`（その機能のランが現れたページ）である。

G08103 の重大度はプロファイルで変わり、dev では警告、prod ではエラーとする（PDF/X-4 でない出力の G08100 と同じ）。
dev では PDF を書く。
prod では PDF を書かず（前のビルドの PDF も消す）、ほかのターゲットは書く。
HTML、EPUB、プレーンテキストのターゲットと、`golem check`、LSP は報告しない。

### 文字や文字種ごとのフォント

印刷用 PDF と画面で読む PDF は、`[fonts.<役割>]` の `unicode-fonts` で文字や文字種ごとにフォントを指定できる（[root ADR 0549](adr/0549-compose-pdf-fonts-by-unicode-class.md)）。
配列の各要素には、一つ以上の文字の条件を `match` に、フォントのプロジェクト相対パスを `font` に書く。

```toml
[fonts.body]
ja = "fonts/NotoSerifJP-Regular.otf"
unicode-fonts = [
  { match = ["char=？"], font = "fonts/alternate.otf" },
  { match = ["emoji"], font = "fonts/NotoEmoji.ttf" },
  { match = ["gc=P"], font = "fonts/punctuation.otf" },
]
```

フォントは、Unicode 17.0.0 の拡張書記素クラスタごとに選ぶ。
配列を先頭から調べ、`match` の条件が一つでも一致する最初の指定を使う。
現在の役割に一致する指定がなければ、本文の役割でも同じ順に探す。
どちらの役割にも一致する指定がなければ、現在の役割の `ja` と `latin` から通常どおり選ぶ。

| 条件 | 一致する文字 |
| --- | --- |
| `char=？` | 全角の疑問符。一つの拡張書記素クラスタ全体を照合し、結合文字と異体字セレクタも比べる |
| `gc=P`、`gc=Nd` | クラスタ先頭の一般カテゴリが約物、十進数字。下位カテゴリと、`P` や `S` などのグループの略称を使える |
| `sc=Latn`、`sc=Hani` | クラスタ先頭の文字体系がラテン文字、漢字。文字体系の四文字の略称を使える |
| `U+3001`、`U+3001..U+3002` | クラスタ先頭の符号位置。範囲は両端を含む |
| `emoji` | Unicode Emoji 17.0 の `RGI_Emoji` に含まれるクラスタ。文字としての表示を選ぶ U+FE0E（VS15）を含まない |

`emoji` に一致しない U+FE0E のクラスタも、ほかの条件に一致すればその指定のフォントで組む。
そのクラスタを PDF でどう描くかは、「PDF のカラーグリフ」の節で定める、文字の表示を選んだクラスタの描き方に従う。

`char=` の後には一つの拡張書記素クラスタを書く。
一般カテゴリと文字体系の略称は大文字と小文字を区別する。
符号位置は `U+` に十六進数の四桁から六桁を続ける。
合わない条件の書き方や空の `match` は `style.toml` のエラーになる。

指定で選んだフォントの既定の軸座標で組む。
絵文字以外には既存のスタイルの OpenType の機能を使い、同じフォントとシェイピング条件が続く文字は一つのランにする。
文字の大きさ、色、縦組みでの向きも既存の規則で決める。
アキと禁則も、絵文字の箱（後に述べる）のほかは既存の規則で決める。
指定したフォントに必要な字形がなければ、現在の役割の `ja` と `latin` から選んだフォントでクラスタ全体を組み直す。
このとき後続の指定は試さない。
どちらのフォントでも組めなければ、PDF は既存の欠字の規則に従う（「フォントにない字」の節）。

いずれかの指定に一致した絵文字は、フォントの既定の軸座標と既定の OpenType の機能で横組みの字形に組む。
輪郭を持つか、PDF がカラーで描ける COLR のペイントかビットマップを持つ（「PDF のカラーグリフ」の節）一つのグリフに組めれば、一つの正立した箱に置く。
縦組みでは文字の大きさと同じだけ送り、横組みではシェイピングで得た量を使う。
ただし、横組みでカラーで描くグリフ（「PDF のカラーグリフ」の節）の送りが 1 em を超えれば、送りを 1 em とする（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
PDF のテキスト層には絵文字の元の文字列を入れ、表示セレクタや ZWJ も保持する。
従来のフォントでも、そのような一つのグリフに組めなければ、一つの .notdef を描き、クラスタ先頭の符号位置を欠字として報告する。

指定に一致した絵文字の箱は、アキと禁則を、中の字によらず、同じ位置に置いた漢字と同じに決める（[root ADR 0622](adr/0622-give-emoji-boxes-the-class-of-an-ideograph.md)）。
`1️⃣`、`#️⃣`、`©️` のように先頭が欧文の字の絵文字も同じである。
たとえば、`外1️⃣外` では 1️⃣ の前後にアキを置かず、`A1️⃣` では A と 1️⃣ のあいだで改行できる。
欧文の言語の区間の中では、同じ区間に置いた漢字と同じアキと改行の位置になる。
フォントに字形がなく従来のフォントで組み直した絵文字も、指定に一致していれば絵文字の箱として扱う。
指定に一致しない絵文字と、絵文字でないクラスタは、中の字のクラスでアキと禁則を決める。

印刷用 PDF と画面で読む PDF、およびそれらを対象とする `golem check` は、使用する役割と本文の役割に指定したフォントのファイルを検査する。
ファイルがなければ G08002 を出す。
プロジェクトの外を指すパスは、すべての出力と `golem check` で G03279 を出す。
HTML と EPUB は `unicode-fonts` のフォントを選択したり同梱したりしない。

### PDF のカラーグリフ

印刷用 PDF と画面で読む PDF は、COLR と CPAL のカラーグリフをカラーで描く（[root ADR 0596](adr/0596-draw-colr-glyphs-in-pdf.md)）。
どの役割のフォントの文字でも、シェイピングで選んだグリフが COLR のバージョン 0 か 1 のペイントを持てば、そのグリフを含むクラスタをカラーで描く。
ペイントは、シェイピングと同じフェイス、軸座標、グリフ ID から、CPAL の既定のパレット（最初のパレット、番号 0）の色で取る。
ペイントが前景色を参照する箇所には、その文字の色を使い、色を指定しない文字では黒を使う。
単色の輪郭も持つグリフでも、カラーのペイントを優先する。
OpenType SVG のグリフは、カラーで描かず、通常の文字として描く。

CBDT と sbix のビットマップのグリフは、フォントに収録された画像で描く（[root ADR 0594](adr/0594-draw-bitmap-emoji-in-pdf.md)）。
描く画像は、CBDT と sbix の PNG と、sbix の JPEG である。
sbix の `dupe` は、指す先のグリフの画像を使う。
同じグリフを描けるストライクが複数あれば、ppem の最も大きいストライクを使い、大きさが同じなら先のストライクを使う。
画像の原点と幅と高さ（画素）をそれぞれストライクの ppem で割り、文字の大きさを掛けた位置と大きさの箱を作る。
横組みの字と、縦組みで正立して組む字は、この箱に画像を正立して置く。
横組みの絵文字のカラーグリフは、さらに「横組みの絵文字を 1 em に収める」の節のとおりに収める。
縦組みで正立して組む字は、送り、幅、高さのどれかが 1 em を超える画像を、箱の中心を保って、最も大きいものが 1 em になるように縮める。
そのうえで、箱を行の幅の方向に動かして、箱の中心を行の中心線の上に置き、行の方向には動かさない（[root ADR 0629](adr/0629-place-colour-bitmap-glyphs-in-vertical-writing.md)）。
縦組みで横に倒して組む字は、画像を字と一緒に 90 度回し、横組みの箱を字の行列で写した位置と向きに置く（[root ADR 0629](adr/0629-place-colour-bitmap-glyphs-in-vertical-writing.md)）。
回した画像は縮めず、縦横の比と大きさは横組みと同じである。
PNG と JPEG の読み込み、アルファの soft mask、色の扱いは、図版の画像と同じ規則に従う。
同じ画像は、PDF に一度だけ書く。
画像を読めないビットマップのグリフは、カラーで描かず、通常の文字として描き、そのグリフの位置に G08131 を出す。

描き方は、グリフごとに、ベクトルか、ペイント全体の一枚の画像かを選ぶ。
次の条件をすべて満たすグリフは、パス、クリップ、sRGB の塗り、PDF のシェーディングでベクトルとして描く。
sRGB の色は、画像と同じく、文書の sRGB の ICC プロファイルを持つ ICCBased の色空間で書く。

- すべての色が不透明である。
- すべてのグループが source over で合成される。
- グラデーションが、線形か、一つの中心を持ち円を保つ変形の下にある放射状である。
- グラデーションの色の停止点が 0 から 1 の間にあり、端を延ばす方式が pad である。

条件を満たさないグリフ（半透明の色、円周方向のグラデーション、二つの円の放射状のグラデーション、repeat と reflect の延長、ほかの合成モード）は、ペイント全体を sRGB の画像に描き、アルファを soft mask として置く。
画像の画素は、印刷用 PDF では 600 dpi、画面で読む PDF では 300 dpi の格子とし、格子をグリフの原点にそろえる。
そのため、同じグリフを同じ大きさと向きで描けば同じ画像になり、PDF には同じ画像を一度だけ書く。
色は乗算済みのアルファで補間し、合成モードは COLR の定義に従う。
展開後の画素のデータが 2^29 バイトを超える画像は描かず、G08133 を出して PDF を更新しない。

カラーで描いたクラスタは、字幅、改行、縦組みの向きに、シェイピングの結果と組版の規則を使う。
ただし、横組みの絵文字のカラーグリフ（次の節で定める）の字幅は、1 em を超えない。
クラスタの元の文字列は、検索とコピーのためのテキスト層に一度だけ入れ、描画に使ったレイヤーのグリフは文字にしない。
カラーで描いたグリフは、そのことだけを理由にフォントの埋め込みのサブセットに入れない。
同じクラスタのカラーでないグリフは、輪郭のパスで描く。
その輪郭を読めなければ、クラスタ全体を通常の文字として描き、G08129 を出す。
glyf、CFF、CFF2 のどのテーブルも持たないフォントでは、この規則によらず、ビットマップを持たないグリフの輪郭を空とし、何も描かない（[root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)）。
CBDT や sbix だけのフォントは輪郭のテーブルを持たなくてよいので、そのようなフォントの `space` など、ビットマップを持たないグリフは、G08129 の理由にならない。
ビットマップを持つグリフは、そのフォントでもビットマップのグリフとして描く。
アウトライン化の命令の中のカラーグリフは、カラーのまま描き、G08128 を出す（[root ADR 0598](adr/0598-warn-and-preserve-non-outline-glyphs.md)）。
ページ座標の黒塗りは、クラスタの描画とテキスト層を一つの単位として取り除き、取り除いた描画だけが使う画像を PDF に書かない。

U+FE0E（VS15）を含む拡張書記素クラスタを、文字の表示を選んだクラスタと呼ぶ。
文字の表示を選んだクラスタも、フォントの選び方とシェイピングはほかのクラスタと同じであり、シェイピングで選んだグリフをそのまま描く（[root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)）。
フォントの cmap の format 14 が（基底の字、U+FE0E）の組に単色の字形を指していれば、シェイピングがその字形を選び、Golem はそれを通常の文字として描く。
選んだグリフにカラーで描けるグリフ（COLR のバージョン 0 か 1 のペイント、または CBDT か sbix の画像を持つグリフ）があれば、クラスタをカラーで描き、クラスタの位置に G08139 の notice を出す。
G08139 は、カラーで描いた文字の表示を選んだクラスタごとに一つずつ出し、同じフォントや同じ字でもまとめない。
文字の表示を選んだクラスタは、カラーで描いても通常の文字として描いても、U+FE0E を含む元の文字列をテキスト層に一度だけ入れる。
通常の文字として描いたクラスタでは、ToUnicode は「結合文字と異体字セレクタ」の節のとおり U+FE0E を除いた文字列にし、元の文字列はそのクラスタの ActualText に入れる。
カラーのグリフ自身が持つ glyf や CFF の輪郭は、単色の字形として使わない。
文字の字形を探すために、ほかのフォントでクラスタを組み直すこともしない。
OpenType SVG のグリフはカラーで描けるグリフに入らないので、通常の文字として描き、G08139 を出さない。
HTML、EPUB、プレーンテキストの出力は G08139 を出さない。

ペイントを読めないグリフは、カラーで描かない。
ペイントが自分を循環して参照する場合、変形、クリップまたはグループが閉じていない場合、有限でない座標を含む場合、Golem の知らない命令やグリフの中の画像を含む場合が、これに当たる。
このとき、クラスタを通常の文字として描き、そのグリフの位置に G08129 を出す。

カラーで描くグリフのフォントにも、埋め込みの可否の検査を通常の文字と同じく行う。
フォント検査付きビルド（`golem build --font-approval`）では、ベクトルで描くカラーグリフのフォントを、`[outline: …]` でパスに変換したグリフのフォントと同じく、そのことだけを理由に計画に載せない。
どちらも、そのグリフのためにフォントを埋め込まないからである。
画像として描くカラーグリフ（ビットマップのグリフを含む）があれば、計画のフォント項目で表せないので、G08132 を出して書き出しを止める。

#### 横組みの絵文字を 1 em に収める

横組みの絵文字のカラーグリフは、送りも描画も 1 em に収める（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
絵文字のカラーグリフは、`unicode-fonts` の指定に一致して一つの正立した箱に置き、カラーで描くグリフである。
U+FE0E を付けた `unicode-fonts` のクラスタを、文字の字形が無いためにカラーで描くもの（G08139）も含む。
U+FE0E を付けて通常の文字として描いたものと、`unicode-fonts` に一致しない文字の COLR のグリフ（欧文の書体の色の字など）は含まない。
描画の範囲は、CBDT と sbix では画像を置く矩形、COLR では塗りの外接矩形とする。
COLR v1 の塗りは ClipBox があればその中に切り抜き、COLR v0 の塗りは層のグリフの輪郭の範囲である。

送りは、行分割と行の長さの計算の前に決める。
シェイピングで得た送りが 1 em を超えれば 1 em とし、行分割、行の長さの計算、描画は同じ送りを使う。

描画は、送りか描画の範囲が 1 em を超えるときに動かす。
描画の範囲の幅か高さが 1 em を超えれば、大きいほうが 1 em になるように一様に縮め、収まっていれば縮めない。
そのうえで、描画の範囲の中心を、送りの幅の中央と、和文の字の仮想ボディの中心（ベースラインの 0.38 em 上）に置く。
送りも描画の範囲も 1 em を超えない絵文字のカラーグリフは、動かさない。

縦組みで正立して組む絵文字のカラーグリフは、この節の対象ではなく、送りも描画も前の節の縦組みの規則に従う。
縦組みで横に倒して組む絵文字のカラーグリフは、1 em に収めた横組みの箱を字の行列で写し、送りも 1 em を超えない。
絵文字の箱は縦組みでは正立するので、横に倒れうるのは、U+FE0E を付けたクラスタのうち、縦組みの向きの規則で横に倒す字だけである。
縦組みで横に倒して組むほかのカラーグリフ（`unicode-fonts` で選んだ算用数字など）は、絵文字のカラーグリフでないので 1 em に収めず、前の節のとおり横組みの箱を回して置く。

#### 入稿のための平坦化

`manifest.toml` の `[targets.pdf]` の `color-glyphs` は、印刷用 PDF の絵文字のカラーグリフの描き方を選ぶ（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
値は `"keep"`（既定）と `"flatten"` で、ほかの値と文字列でない値は G03137 とする。
`keep` は、ここまでの節のとおり、sRGB の色と soft mask のまま描く。
`[targets.pdf-screen]` には書けず、書けば未知のキーになる。

```toml
[targets.pdf]
color-glyphs = "flatten"
```

`flatten` は、絵文字のカラーグリフを CMYK にし、透明を無くして描く。
色は、[root ADR 0474](adr/0474-centralize-color-conversions-with-a-fixed-approximation.md) の固定の近似で sRGB から CMYK にする。
ベクトルで描くグリフは、パスと形のまま、塗りの色とグラデーションの停止点の色だけを CMYK にする。
画像で描くグリフ（CBDT、sbix、画像にした COLR）は、アルファを掛けた sRGB の画素を双線形で補間して 600 ppi の格子に置き、CMYK にしてから地の CMYK と合成し、soft mask の無い DeviceCMYK の画像にする。
格子は描画の範囲の左下の角にそろえ、画像は描画の範囲を覆い、描画の範囲で切り抜く。
PDF に書いた画像を読み直せないときは、その画像を元の sRGB と soft mask のまま残し、診断を出さない。

地の CMYK は、グリフの箱の下に最も後に塗ったものから決める。
グリフの箱は、送りの幅と、和文の字の仮想ボディの高さの矩形を、字の行列で写したものである。
箱の全体を覆うプロセスカラーの塗り（段落スタイルの囲みの `background`、コードブロックの背景、強調と差分の帯、行の中のコードの背景など）があれば、その色が地である。
`[paths.<名前>]` の `fill` はグラデーションだけを書けるので、パスの塗りは地にならず、G08141 になる。
箱にかかる塗りが何も無ければ、地は紙の白（0, 0, 0, 0）である。

地を一つに決められない絵文字のカラーグリフは、原因ごとのコードのエラーを、グリフごとに一つ出す。
ほかのエラーと同じく、組版を最後まで進めて診断を集め、PDF は書き出さない。

| 原因 | コード |
| --- | --- |
| プロセスカラーの塗りか線が、箱の一部にだけかかる | G08140 |
| 箱の下に、図版、グラデーションの塗り、ほかのグリフの描画が重なる | G08141 |
| 地がトンボのレジストレーションの色（`Separation All`）である | G08142 |

ほかのグリフの描画は、描いた字のインクの範囲で判定する。
先に描いた絵文字のカラーグリフは、インクの範囲ではなく、そのグリフの箱で判定する。
`flatten` では、ページ座標の黒塗りと同じく、字のランごとにインクの範囲を持たせて描く。
インクの範囲が分からない字のランは、どこにでもあるものとして G08141 にする。

`golem preflight` は、`[targets.pdf]` の `color-glyphs` の値で PDF を組んでから検査する。

### 合成フォントの表示名

`[fonts.<役割>]` の `display-name` には、`display-name = "本文明朝と約物"` のように合成フォントの表示名を指定できる（[root ADR 0550](adr/0550-name-composite-fonts-in-style-settings.md)）。
表示名は空白以外の文字を一つ以上含む一行の文字列とする。
改行、行や段落の区切り、制御文字を含む文字列と、文字列以外の値は設定のエラーになる。
省略した場合は役割名を使う。
フォントの指定を本文から受け継ぐ役割も独自の表示名を持つ。

見出し、段落スタイル、文字スタイルの `font` は役割名で参照する。
LSP は役割名を `font` の補完候補と挿入値に使い、表示名を候補の `CompletionItem.detail` に添える。
同じ表示名を複数の役割に付けても、候補は役割名で区別できる。

### 可変フォントのインスタンス

役割は、可変フォントを組むインスタンスを、名前付きインスタンスの名前と軸ごとの座標で指定できる（[Golem ADR 0358](adr/0358-font-instance-selection.md)）。
名前は `instance` に、座標は `axes` に、軸のタグと数の表で書く。

```toml
[fonts.body]
latin = "fonts/SourceSerifVariable-Roman.ttf"
instance = "Bold"
axes = { wght = 650 }
```

各軸の座標は、次の順に決まる。
まず、すべての軸をフォントの既定の座標とする。
次に、`instance` があれば、その名前付きインスタンスの座標に置き換える。
最後に、`axes` に書いた軸を、書いた値に置き換える。
`instance` も `axes` も書かない役割は、既定の座標で組む。
`instance` と `axes` は、役割の和文と欧文の両方のフォントに当てる。

名前付きインスタンスの名前は、`fvar` の表の各インスタンスのサブファミリー名を、`name` の表の英語の名前で引いたもの（`Bold`、`Semibold` など）である。
名前は大文字と小文字を区別し、書いたとおりに比べる。
同じ名前のインスタンスが二つ以上あれば、`fvar` の表で先のものを使う。
`axes` の値は、整数か小数で書く。
範囲は丸める前の値で比べる。
受け付けた値は、`fvar` の表と同じ 16.16 の固定小数点数のうち最も近い値に丸めて使う（ちょうど中間なら偶数の側）。

PDF が使う役割の、フォントにない名前、フォントにない軸、軸の最小と最大の外の値は、エラーとし、PDF を書かない。
フォントにない名前は G08110、フォントにない軸は G08111、範囲の外の値は G08112 であり、原因ごとにコードを分ける。
軸の最小と最大の値そのものは受け付ける。
可変でないフォントには名前付きインスタンスも軸もない。
そのため、`instance` を書いた役割は G08110 に、`axes` に軸を書いた役割は G08111 になり、両方を書けば両方を報告する。
これらのエラーは、役割とフォントのファイルの組ごとに、G08110 を先に出す。
G08111 と G08112 は、その後に軸ごとに一つずつ、軸のタグの文字の順に出す。
位置は、ほかのフォントのエラーと同じく `style.toml` の先頭である。
`golem build` の PDF、`golem check`、`golem preflight` が報告し、`golem check` もフォントのファイルを読んで確かめる。
`style.toml` の `instance` と `axes` の誤りは、原因ごとにコードを分ける（[ADR 0413](adr/0413-new-codes-for-font-axes-and-printing-formats.md)）。
`instance` が文字列でなければ G03260、`axes` が表でなければ G03261、`axes` の値が数でなければ G03262、`axes` の値が `nan` か `inf` であれば G03263 である。
位置は誤りの値である。

PDF では、シェイピング、グリフの寸法、埋め込むサブセットに、同じ座標を渡す。
sofel は、その座標でシェイピングし、送りと字面の枠を測る。
PDF のサブセットはすべての軸をその座標に固定する。
そのため、PDF に埋め込むフォントは、可変のデータ（`fvar`、`gvar`、`HVAR`、`MVAR`、`avar` などの表）を持たない。
`instance` も `axes` も書かない役割の可変フォントも、既定の座標に固定して埋め込む。
同じファイルを違う座標で使う役割は、座標ごとに別のフォントとして埋め込む。
既定の座標のフォントの PostScript 名は、ファイルの PostScript 名のままである。
ほかの座標のフォントの PostScript 名は、座標から作る Adobe Technical Note #5902 の形の名前（Source Serif Variable の Bold なら `SourceSerifRoman_700wght`）である。
名前で選んでも軸で書いても座標が同じなら、一つのフォントとして埋め込む。

CFF2 の輪郭の可変フォントは、PDF へ埋め込むときのサブセット時に、`sofel` で軸を固定したうえで CFF へ変換し、`CFF ` テーブルのみを持ち可変テーブル（`CFF2`、`fvar`、`gvar`、`HVAR`、`MVAR`、`avar`）を持たないことを確認してから `CIDFontType0C`（`CffProgram`）として埋め込む（[root ADR 0745](adr/0745-embed-cff2-variable-fonts-via-sofel.md)）。
変換が失敗したか、変換後のテーブル検査に落ちた場合は、TrueType へフォールバックせず G08019 のエラーとし、PDF を書かない。
`axes` の値が範囲の外の CFF2 のフォントは、G08112 を報告し、PDF を書かない。

`fonts = "embed"` の HTML と EPUB は、元の可変フォントファイルを 1 回だけ同梱し、役割の `instance` と `axes` を PDF と同じ `fvar` テーブルで解決して CSS の `font-variation-settings` に軸タグの辞書順で出力する（[root ADR 0746](adr/0746-variable-font-instances-in-html-and-epub.md)）。
インラインの `[font-axes]` は外側の座標を上書きし、範囲の終了で役割の座標へ戻す（[root ADR 0599](adr/0599-resolve-inline-font-axes-for-web-font-modes.md)）。
`fonts = "embed"` の HTML と EPUB 単独ビルドでも、解決できない名前、軸、範囲外の値は PDF と同じく G08110、G08111、G08112 を報告し、対象の HTML と EPUB の出力を止める。
数値は `showRationalDigits 16` の固定形式で出力し、HTML と EPUB のバイト列決定性を保つ。
`fonts = "generic"` の振る舞いは [root ADR 0599](adr/0599-resolve-inline-font-axes-for-web-font-modes.md) のとおりであり、名前付きインスタンスの解決は行わない。

### 埋め込めないフォント

ライセンスで埋め込みが禁止されているフォントを使った場合は、エラー（G08004）とする。
OS/2 の `fsType` は OpenType の仕様のとおりに読み、次のどれかに当たれば埋め込みを禁じているとみなす（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。

- ビット 1（制限付きのライセンス）が、ビット 2 とビット 3 なしに立っている。
- ビット 8（サブセット化の禁止）が立っている。Golem は常にサブセットを埋め込むので、サブセット化を禁じるフォントは埋め込めない。
- ビット 9（ビットマップの埋め込みだけを許す）が立っている。

読み込めないフォント（G08003）と埋め込めないフォント（G08004）は、パスごとにすべて報告する。

CFF2 の輪郭を持つフォント（可変の OpenType/CFF2）は、PDF のサブセット時に `sofel` で軸を固定して CFF へ変換して `CIDFontType0C` として埋め込む（[root ADR 0745](adr/0745-embed-cff2-variable-fonts-via-sofel.md)）。
変換に失敗したか、出力の sfnt に `CFF ` が無いか `CFF2` または可変テーブル（`fvar`、`gvar`、`HVAR`、`MVAR`、`avar`）が残っている場合はエラー（G08019）とし、TrueType へフォールバックせず PDF を書かない。
プリフライトの入力形式（G09003）では、変換前の元ファイルの形式として `cff2` を報告する（[golem-font ADR 0003](golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)）。
HTML と EPUB は CFF2 のフォントを事前変換せず、ファイルをそのまま同梱してブラウザーと読書環境に描かせる。

### フォントにない字

PDF をターゲットに含む `golem build` は、シェイピングの結果のグリフ番号が 0（.notdef）になった字を G08100 で報告する（[docs/adr/0081](adr/0081-missing-glyphs-warn-in-build.md)）。
対象は、原稿の文字、番号の文字列、柱、ノンブル、目次と索引の文字列、ルビ、圏点、数式の字、TikZ の図の中の字、[Emet の図版のラベル](#図版のラベル) の字のすべてである。
G08100 は符号位置とフォントのファイルの組ごとに一つにまとめ、その字を含む行のブロックの位置に出す。
メッセージと事実（`code-point`、`font`、`pdf-pages`、`count`）は、プリフライトの G09002 と同じである。

G08100 の重大度はプロファイルで変わり、dev では警告、prod ではエラーである。
dev では PDF を書く。
prod では PDF を書かず（前のビルドの PDF も消す）、ほかのターゲットは書く。
そのため、書きかけの原稿はフォントにない字が残っていても組んで確かめられ、入稿のために prod で組むときに止まる。

ただし、PDF/X-4 の出力（`style.toml` の `[color]` に `intent` があるときの `pdf` のターゲット）では、G08100 を dev でもエラーとし、PDF を書かない（[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)）。
PDF/X-4 は、フォントに無い字を .notdef のグリフで描くことを許さないためである。
`intent` の無い `pdf` のターゲットと、`pdf-screen` のターゲットでは、上の重大度のままである。

HTML、EPUB、Markdown のターゲットでは、TikZ の図の中の字だけを報告する（[root ADR 0804](adr/0804-draw-or-reject-what-tikz-nodes-say.md)）。
図の SVG には Golem が字形の輪郭を描くので、フォントに無い字は、読書環境によらず空の箱になる。
符号位置とフォントのファイルの組ごとに一つにまとめ、最初の図の位置に出し、事実に `code-point`、`font`、`count` を書く。
重大度は PDF と同じく dev では警告、prod ではエラーであり、prod ではこれらのターゲットを書かない。
PDF も同じビルドで組めば、同じ字を PDF の G08100 でも報告する。

図のほかの字は、これらのターゲットとプレーンテキストでは報告しない。
HTML と EPUB は、フォントを同梱するときもファイルを写すだけで、字を描くのは読書環境だからである（同梱しないときは、書体も読書環境が決める）。
プレーンテキストはフォントを使わない。
`golem check` と LSP は組版をしないので、報告しない。

### HTML と EPUB のフォント

HTML と EPUB は、既定ではフォントのファイルを同梱せず、CSS の総称の書体（明朝の系統、ゴシックの系統、等幅）だけを指定する（[ADR 0423](adr/0423-generic-font-families-for-html-and-epub.md)）。
電子書籍の多くは明朝かゴシック程度の指定で足り、フォントを同梱すると EPUB が大きくなり、フォントのライセンスの文書を添える必要も生じるためである。
どの書体で描くかは、読み手のブラウザーと読書環境が決める。

同梱するかは、`manifest.toml` の `[targets.html]` と `[targets.epub]` の `fonts` で、出力ごとに決める。
値は `"generic"`（既定）か `"embed"` である。
`"embed"` を書いた出力は、`[fonts]` のすべての役割のファイルを `fonts/` に写し、`@font-face` で指定する。
EPUB は、写したフォントを `package.opf` の manifest に載せる。
写したフォントには、そのライセンスの文書を添える（「フォントのライセンスの文書」）。
`fonts` は PDF とプレーンテキストを変えない。
値が `"generic"` と `"embed"` のどちらでもなければ、G03280 のエラーとする（文字列でない値を含む）。

```toml
[targets.html]
fonts = "embed"

[targets.epub]
```

総称の書体は、役割の `generic-family` で決める。
値は `"serif"`（明朝の系統）、`"sans-serif"`（ゴシックの系統）、`"monospace"` のどれかであり、ほかの値は G03281 のエラーとする（文字列でない値を含む）。
`system-ui` や `ui-serif` などのほかの総称は、どのフォントにも当たらないことがあるので、受け付けない。
`generic-family` だけを書き、`ja` も `latin` も書かない役割も書ける。
PDF は `generic-family` を使わないので、そのような役割は PDF では今までどおり G08007 と G08002 の規則に従う。

`font-family` の並びの最後の総称は、CSS の箇所ごとに次のとおりに決める。

| 箇所 | 最後の総称 |
| --- | --- |
| 本文（`body`） | `body` の役割の `generic-family`、なければ `serif` |
| 段落スタイル（`code` を除く。キャプション、傍注、表のセル、目次の項目を含む） | その `font` の役割の `generic-family`、なければ `serif` |
| 段落スタイル `code`（`pre` と `code` の規則） | その `font` の役割の `generic-family`、なければ `monospace` |
| `code` を継ぐ文字スタイル | その `font` の役割の `generic-family`、なければ `monospace` |
| ほかの文字スタイル | その `font` の役割の `generic-family`、なければ `body` の役割の `generic-family`、それもなければ `serif` |

`fonts = "generic"` の出力では、`font-family` の値は、`inherit` を除き、この表の総称ただ一つである。
`fonts = "embed"` の出力では、役割のファミリー（`golem-<役割>-latin`、`golem-<役割>-ja`）の並びの後に、この表の総称を一つ置く。
IPA の語のファミリーの並びは、この節の後の段落で決める。
`code` を継がない文字スタイルの並びには、その役割のファミリーの後に `body` の役割のファミリーを挟む。
ファイルの中で定義したスタイルの規則も、最後の総称は同じ表に従う（`body` の役割のファミリーは挟まない）。

IPA の語は、出力によらず `class="ipa"` の `span` 要素で囲む（[root ADR 0601](adr/0601-typeset-ipa-as-a-class-of-its-own.md)）。
`fonts = "embed"` の出力で、`ipa` を書いた役割があれば、その `ipa` のフォントを `golem-<役割>-ipa` のファミリーとして `@font-face` で指定する。
同じ出力は、`.ipa` の規則で、`body` の役割の `golem-body-ipa`、`golem-body-latin`、`golem-body-ja` の並び（あるものだけ）と、上の表の本文の総称を `font-family` に書く。
`body` でない役割の文字の中の IPA の語は、その役割の同じ並びを `span` 要素の `style` に書く。
`ipa` を書いた役割がないか、`fonts = "generic"` の出力では、`.ipa` の規則も `style` も書かず、IPA の語は外側のフォントをそのまま継ぐ。
`ipa` には、`ja-embedding` と `latin-embedding` のような埋め込みの許可のキーはない。
`ipa` のフォントは、許可のキーを書かない `ja` と `latin` のフォントと同じく、出力ごとの埋め込みの判定（「埋め込めないフォント」、[root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)）を受ける。
同じファイルを `ja` か `latin` に書いて許可を書いた役割があれば、その許可に従う。
埋め込めなければ、G08124 のエラーとする。

`fonts = "generic"` の出力は、フォントのファイルの有無を調べず、G03010 を出さない（`golem check` も同じ）。
ただし、パスがプロジェクトの外を指せば、出力によらず G03279 のエラーとする（「参照するファイルの検査」）。

縦組みの本の HTML と EPUB は、本文の絵文字を正立にする（[root ADR 0621](adr/0621-set-emoji-upright-in-vertical-html-and-epub.md)）。
CSS の `text-orientation` の既定の `mixed` では、閲覧環境が字ごとに向きを決め、❤️ や 1️⃣ が横に倒れることがあるためである。
そこで、本文の字のうち RGI_Emoji のクラスタ（ZWJ の並び、国旗、キーキャップ、異体字セレクター 16 つきのものを含む）を、一つずつ `class="emoji"` の `span` 要素で囲む。
本文の字には、段落、見出し、リスト、定義リスト、表のセル、キャプション、注、ルビの親字、割注、`upright` の塊（「一塊のインライン」）の字を含む。
コードブロック、インラインのコード（`code` を継ぐ文字スタイルを含む）、`[upright: …]`、縦中横の中の絵文字は囲まない。
`sideways` の塊は、塊ごと回して組むので、中の絵文字を囲まない。
異体字セレクター 15 つきの字や、単独の ✍ のようにテキスト表示が既定の字も、RGI_Emoji ではないので囲まない。

囲んだ絵文字が一つでもある本の `style.css` にだけ、`.emoji { text-orientation: upright; -epub-text-orientation: upright; }` の規則を書く。
横組みの本は絵文字を囲まず、この規則も書かない。
絵文字のフォントは同梱せず、閲覧環境に任せる。

### フォントの版とハッシュの固定

`[fonts.<役割>]` には、任意の欄として `ja-sha256`、`latin-sha256`、`ja-version`、`latin-version` を書ける（[root ADR 0718](adr/0718-carry-the-requested-font-in-missing-font-diagnostics.md)）。
`unicode-fonts` の各要素にも、同じく `sha256` と `version` を書ける。

- `*-sha256` と `sha256`: フォントのファイルの SHA-256 を 64 桁の小文字の 16 進の文字列で書く。形式が合わない場合は `style.toml` のエラー（G03006）になる。ファイルを読み込むときに SHA-256 を計算し、一致しなければ G08021 のエラーで停止する。
- `*-version` と `version`: 取得先での版の名前を書く文字列で、Golem は中身を解釈しない。

フォントのファイルが無く G03010 または G08002 を出すときは、足りないフォントごとに、そのパスを書いた値の位置で報告し、構造化した事実（`facts`）に `path`、`role`、`script`（`ja`、`latin`、`unicode` のどれか）と、書かれていれば `instance`、`version`、`sha256` をすべて文字列で持つ。

### フォントのライセンスの文書

`fonts = "embed"` の HTML と EPUB は、写したフォントごとに、そのライセンスの文書を `fonts/` に添える（[root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)）。
写したフォントの各コピーに著作権の表示とライセンスを添えるという SIL Open Font License 1.1 の条件を、配った出力が欠かないためである。
条文の解釈が割れうるとき（EPUB の中のフォントを埋め込みとみなせるか、など）も、添える側に倒す。

ライセンスの文書は、役割の `ja-license`、`latin-license`、`ipa-license` に、`ja`、`latin`、`ipa` のフォントごとに書く。
値は、`ja` と `latin` と同じく、プロジェクトのルートからの相対パスである。
ライセンスの文書の名前（`LICENSE-NotoSerifJP.txt`、`OFL.txt` など）はフォントの名前と一致しないので、名前で探すことはしない。
ライセンスの種類は判定せず、フォントの `name` の表からも読まない。

```toml
[fonts.body]
ja = "fonts/NotoSerifJP-Regular.otf"
ja-license = "fonts/LICENSE-NotoSerifJP.txt"
latin = "fonts/SourceSerif4-Regular.otf"
latin-license = "fonts/LICENSE-SourceSerif4.md"
```

ライセンスの文書を写すのは、`fonts = "embed"` の出力が、そのフォントを写すときだけである。
`fonts = "generic"` の出力はフォントを写さないので、ライセンスの文書も写さない。
PDF はフォントを文書に埋め込むので、ライセンスの文書を写さない。
プレーンテキストもフォントを使わないので、写さない。
フォントのファイルがなく（G03010）、そのフォントを写さないときは、そのライセンスの文書も写さず、調べない。

HTML のターゲットは、ライセンスの文書を、元のファイルの名前のまま `fonts/` に写す。
EPUB は、ライセンスの文書を、元のファイルの名前のままコンテナの `OEBPS/fonts/` に入れ、`package.opf` の manifest に挙げる。
manifest の型は、拡張子が `.md`（大文字と小文字を区別しない）なら `text/markdown`、それ以外（拡張子がないものを含む）は `text/plain` とする。
ライセンスの文書の型は、ほかのファイルの型を決める拡張子の表ではなく、この規則で決める。
どの文書からも参照しないが、manifest に挙げた EPUB が epubcheck 5.4.0 を通ることを、CI で確かめる（`examples/driver/font-licenses`）。

フォントとライセンスの文書は、どちらも `fonts/<ファイル名>` に写すので、二つのファイルが同じ出力の名前になりうる。
同じ出力の名前になるファイルの中身のバイト列が同じなら、一つだけ写す（二つの役割が同じ文書を指すときや、二つのフォルダの同じ中身の `OFL.txt` など）。
中身が違えば、G03284 のエラーとする。
フォントどうし、ライセンスの文書どうし、フォントとライセンスの文書のどの組も、同じ扱いである。
片方を黙って落とすと、別のフォントで組んだ出力や、別のフォントのライセンスを添えた出力ができるためである。
名前を付け替えてぶつかりを避けることはしない。

`fonts` はターゲットごとに決まるので、次の表の diagnostic（G03282 から G03284）も、`fonts = "embed"` のターゲットごとに検査し、そのターゲットだけを止める。
たとえば、HTML だけが `"embed"` で EPUB が `"generic"` の本では、HTML のライセンスの欠けは HTML だけを止め、EPUB は書く。

| 原因 | コード | 重大度と出力 | LSP |
| --- | --- | --- | --- |
| 写すフォントに、対応する `ja-license`、`latin-license`、`ipa-license` がない | G03282 | dev と prod のどちらでもエラーにし、そのターゲットを書かない | `style.toml` に警告を出す |
| `ja-license`、`latin-license`、`ipa-license` のファイルがない | G03283 | 同上 | 出さない |
| `fonts/` の出力の名前が同じで、中身が違う二つのファイルがある | G03284 | エラーで、dev でも prod でもそのターゲットを書かない | 出さない |

ライセンスの文書の欠落は、ビルドではプロファイルによらず対象の出力を止める。 [root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)
ファイルを見る G03283 と G03284 は、G03010 と同じく LSP では出さない。
LSP の G03282 は、フォントのファイルを調べず、`manifest.toml` のターゲットに `fonts = "embed"` の HTML か EPUB があるとき、パスを書いたフォントごとに出す。
`golem check` は、同じターゲットのビルドと同じコードを出す。
位置は、どれも `style.toml` の先頭である。

フォントの役割の `ja-embedding` と `latin-embedding` は、使用許諾に応じて各ファイルの埋め込みを制限する。
`allow` は `pdf`、`html`、`epub` の配列で、`pdf-screen` は `pdf` の許可を使う。
`fallback.html` のような出力先ごとの配列で、元のファイルを埋め込めないときに試す役割を順に指定する。
代替のファイルには同じ出力先の許可が必要であり、ファイル固有の制限も適用する。
同じファイルを複数の役割で使うと埋め込み許可を共有する。
許可が矛盾する場合、役割が未定義の場合、および代替の参照が循環する場合は設定のエラーとする。

`[font-fallback html=:web-body epub=:ebook-body: 本文]` は、範囲内で元のファイルを埋め込めないときに先に試す役割を出力先ごとに指定する。
範囲が重なったときは、同じ出力先の最も内側の指定を使う。
原稿と設定から使える候補がない場合は G08124 を出し、その出力を止める。
汎用フォントを使う出力では代替を選ばない。 [root ADR 0587](adr/0587-select-fonts-by-output-embedding-permissions.md)

### 読み込む役割

PDF は、本文の役割と、見出しの `font`、文字スタイルの `font`、段落スタイル（組み込みの `caption` と `sidenote` を含む）の `font` が指す役割のフォントだけを読み込む（[golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)、[ADR 0004](golem-driver/adr/0004-pdf-emphasis-and-character-styles.md)、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[golem-driver ADR 0011](golem-driver/adr/0011-sidenote-font.md)）。
使う役割のフォントだけを読み込むのは、使わない役割のフォントのライセンスでビルドを止めないためである。

コードの書体は役割 `code` で指定し、組み込みの段落スタイル `code` と文字スタイル `code` が既定でこの役割を指す（[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。
PDF は、本にコードブロックかコードの文字スタイルの文字があるときだけ、`code` の役割のフォントを読み込む。
`[fonts.code]` がないのに本にコードがあれば、本文の役割で組み、notice（G08008）を一つ出す。
これをエラーにしないのは、`golem new` の雛形がコードの書体を持たないので、コードを一つ書いただけで PDF が組めなくなるのを避けるためである。

二つの役割が同じバイト列のファイルを指す場合は、一つのフォントとして一度だけ埋め込む。
バイト列が異なるのに PostScript 名が同じフォントを使う場合は、エラー（G08005）とする。

### PDF への埋め込み

PDF に埋め込むフォントは、Type 0 のフォントと CIDFont で書き、文字のコードを `Identity-H`（縦組みでは `Identity-V`）とする（[golem-font ADR 0002](golem-font/adr/0002-subsetting-and-embedding.md)）。
CID-keyed の CFF のフォントは CID を文字のコードとし、CIDFont の `CIDSystemInfo` をフォントの CFF の ROS（Registry、Ordering、Supplement）とする。
それ以外のフォント（TrueType と、CID-keyed でない CFF）はグリフ ID を文字のコードとし、`CIDSystemInfo` を Adobe-Identity-0 とする（[golem-pdf ADR 0006](golem-pdf/adr/0006-cid-system-info.md)）。
輪郭が CFF のフォントは `CIDFontType0` とし、サブセットから CFF の表だけを取り出して、`FontFile3` に `/Subtype /CIDFontType0C` で埋め込む。
名前キーの CFF の表は、埋め込む前に CID キーの CFF に直す（[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)、[golem-pdf の仕様書](golem-pdf/specifications.md) の「フォントの埋め込み」の節）。
輪郭が TrueType のフォントは `CIDFontType2` とし、`FontFile2` に埋め込む（[golem-pdf ADR 0011](golem-pdf/adr/0011-cff-fontfile3-subtype.md)）。
`FontFile2` のストリームの辞書には、PDF Reference 1.6 の表 5.24 に従い、`Length1` に圧縮する前のフォントのプログラムのバイト数を書く（[golem-pdf ADR 0018](golem-pdf/adr/0018-make-golem-pdf-x-4-output-pass-its-own-checks.md)）。
`cvt `、`prep`、`fpgm` の表を持たないフォントにも、この三つの表は足さない。
InDesign も Acrobat のプリフライトも、この三つの表が無いことを PDF/X-4 の違反にしないためである。
OpenType に包んだ CFF（`/Subtype /OpenType`）は、ISO 32000-1 が認める形だが、埋め込まない。
Chromium の PDF のビューアー（PDFium）が、OpenType に包んだ CID-keyed の CFF の文字のコードをグリフ ID として読み、和文を描かないためである。
そのため、CFF の表を取り出せないフォントは、OpenType のまま埋め込まずにエラー（G08018）とし、PDF を書かない。

CFF の表があるフォントは、サブセットを作る前に、表の中の参照が表の長さに収まるかを確かめる（[Golem ADR 0357](adr/0357-validate-embedded-cff.md)）。
表の長さは、フォントのテーブルディレクトリが宣言する長さであり、コレクション（`.ttc`）では最初のフォントの表を読む。
確かめるのは、ヘッダーに続く INDEX（Name、Top DICT、String、Global Subrs）の終端、Top DICT が指すデータ（CharStrings、charset、Encoding、Private DICT とその Subrs、FDArray、FDSelect、各 Font DICT の Private DICT とその Subrs）、使うグリフ（.notdef を含む）の CharString と、それが呼ぶサブルーチンである。
サブルーチンの番号は、CharString を Type 2 の規則で実行して求める。
参照の終端が表の長さを超える場合と、グリフ、サブルーチン、Font DICT の番号の項目が INDEX にない場合は、エラー（G08107）とし、PDF を書かない。
512 MiB（2 の 29 乗バイト）を超える位置や長さは、その値に丸めて読むので、表の外とする。
wasm32 の 32 ビットの整数でも、64 ビットの処理系と同じ結果にするためである。
使わないグリフの CharString は確かめない。
スタックの不足のような、表の外を読まない誤りは G08107 にせず、その CharString をそれ以上たどらない。
endchar の引数で別のグリフを合成する形（seac）の部品のグリフも、使うグリフと同じ規則でたどる（後述）。
G08003 はフォントを開けない場合、G08018 は CFF の表を取り出せない場合のままである。

`random` の値で決まる参照は、`random` がとりうる値すべてで確かめる（[Golem ADR 0390](adr/0390-deterministic-and-exhaustive-cff-random.md)）。
値は、下端と上端に、それぞれ端を含むかを持つ区間として扱い、端は無限大でもよい。
`random` は仕様の範囲どおり `(0, 1]` を積み、`random` に由来しない値は、両端を含む幅 0 の区間である。
算術の演算子（`add`、`sub`、`neg`、`abs`、`mul`、`div`、`sqrt`）は、区間の演算で結果の区間と端の開閉を求める。
除数の端が 0 に開いた `div` の結果の端は、無限大になる。
比較と論理の演算子（`eq`、`and`、`or`、`not`）と `ifelse` で結果が一つに決まらないときは、とりうる結果ごとに別の枝としてたどる。
幅を持つ区間を番号や位置に使う演算子（`callsubr`、`callgsubr`、`index`、`roll`、`get`、`put`）は、区間の下端の床から上端の天井までのすべての整数を、それぞれ別の枝としてたどる。
`callsubr` と `callgsubr` では、それらの整数に偏りを足した位置が、すべて INDEX の中にあるかを先に確かめ、一つでも外なら G08107 とする。
端が無限大の区間を番号に使えば、INDEX の外を含むので G08107 とする。
枝は、スタック、ステムの数、一時の配列、読む位置をそれぞれ持つ。
幅 0 の値では、番号や位置を 0 の方向へ丸め、0 での `div`、負の数の `sqrt` などではその CharString をそれ以上たどらない。

参照を確かめきれないグリフは、エラー（G08108）とし、PDF を書かない。
確かめきれない場合は次のとおりである。

- 一つのグリフの実行の数が、すべての枝を足して上限（100000）を超えた場合。実行の数は、数と演算子をそれぞれ一つと数える。`random` を含むかによらない。
- 幅を持つ区間の中のどれかの値が、0 での `div`、負の数の `sqrt`、スタックの深さを超える `index` の位置、負かスタックの深さを超える `roll` の数に当たる場合。
- 端が無限大の区間を `mul` と `div` に使った場合と、位置（`index`、`roll`、`get`、`put`）に使った場合。

枝は、番号や位置は小さい順、`ifelse` は最初の引数を選ぶ枝が先、比較と論理は結果 0 の枝が先、`roll` は数の小さい順で同じ数では量の小さい順にたどる。
最初に見つかった INDEX の外の参照を G08107 とし、それより先に G08108 の場合に当たれば G08108 とする。
G08107 はフォントごとに一つ、G08108 はフォントとグリフの番号の組ごとに一つ出し、互いに独立に出す。
表の構造の確かめで G08107 になったフォントでは、グリフの参照を確かめないので、G08108 は出ない。

組版に使うグリフのうち、sofel が寸法を読めないものは、フォントの種類によらずエラー（G08109）とし、PDF を書かない（[Golem ADR 0390](adr/0390-deterministic-and-exhaustive-cff-random.md)）。
寸法の無いグリフを `/FontBBox` と幅の表から黙って除くと、出力が黙って変わるためである。
CFF の輪郭を読む処理がグリフのプログラムを受け付けない場合も、その結果を G08109 として報告する。
G08109 は、フォントとグリフの番号の組ごとに一つ出し、G08107 と G08108 とは独立に出す。
G08108 と G08109 は、G08107 と同じく PDF のビルドとプリフライトで出し、位置は `style.toml` の先頭である。
G08108 と G08109 は、ほかの diagnostics と同じ規則で並べる（[Golem ADR 0394](adr/0394-order-cff-glyph-diagnostics-like-the-others.md)、[golem-syntax ADR 0003](golem-syntax/adr/0003-diagnostic-order.md)）。
同じコードのものは位置が同じなので、メッセージの文字列の順に並び、フォントのパスの文字列の順、同じフォントではグリフの番号の文字列の順になる。
このため、同じフォントのグリフ 10 はグリフ 9 より先に出る。

使うグリフの CharString の `endchar` は、seac の形かを確かめる（[root ADR 0420](adr/0420-validate-the-seac-components-of-embedded-cff.md)）。
スタックの値が奇数個なら、最初に積んだ一つを幅とし、残りの引数の数で形を決める。
引数が 0 個ならふつうの `endchar` であり、4 個なら seac で、スタックの上から `achar`、`bchar`、`ady`、`adx` とする。
それ以外の数はエラー（G08114）とし、PDF を書かない。
0 個、1 個、4 個、5 個の読み方は FreeType と同じであり、FreeType が seac として読む 2 個、3 個、6 個以上を、Golem は G08114 として厳しい側に倒す。
部品のグリフの `endchar` の引数の誤りも、使うグリフの G08114 とする。
`bchar`（基底の字）と `achar`（アクセントの字）は StandardEncoding の文字のコードとして読み、その字の名前の SID を charset で引いて、部品のグリフの番号を得る。
定義済みの charset（ISOAdobe、Expert、ExpertSubset）は、CFF の仕様の表で引く。
コードが 0 から 255 までの整数でなければ G08114、StandardEncoding のそのコードに字がない（`.notdef` に当たる）か、その字の名前が charset になければ G08115 とする。
部品のグリフは、基底の字のものすべて、アクセントの字のものすべての順に、重なりを除いて、使うグリフと同じ規則（G08107、G08108）でたどり、その実行の数は使うグリフの実行の数に足す。
部品のグリフがまた seac の形なら G08116 とし、CID-keyed のフォントの seac は、charset が字の名前ではなく CID を並べるので部品を引けず、G08117 とする。
コードが `random` から作った値なら、区間の下端の床から上端の天井までのすべての整数をコードとし、そのすべてが正しく、すべての部品をたどれるときだけ受け付ける。
端が無限大の区間をコードに使えば、G08108 とする。
G08114 から G08117 は、G08108 と同じく、フォントとグリフの番号の組ごとに一つ、PDF のビルドとプリフライトで出し、位置は `style.toml` の先頭で、同じ規則で並べる。
部品の CharString が表の外を参照すれば、G08107 とする。
原因が重なるときは、部品の中の seac を G08116 とし、CID-keyed のフォントの seac を引数のコードによらず G08117 とし、残りは G08114 を G08115 より先に、`bchar` を `achar` より先に判定する。
一つのグリフについては、G08108 と G08114 から G08117 のうち、枝をたどる順で最初に当たったものだけを出す。
G08109 とは独立に出す。
使わないグリフの seac は確かめない。
サブセットには、seac の部品のグリフも含める。

### ToUnicode と ActualText

PDF の ToUnicode は、各グリフを、そのグリフが組んだクラスタ（シェイピングで一まとまりになった文字の並び）の文字列の全体に対応させる（[golem-driver ADR 0030](golem-driver/adr/0030-ligature-text-layer.md)、[golem-font ADR 0002](golem-font/adr/0002-subsetting-and-embedding.md)）。
そのため、合字（fi、ffi など）は、PDF から抜き出すと複数の文字に戻る。
一つのクラスタを複数のグリフで組んだ場合は、最初のグリフにクラスタの文字列を対応させ、残りのグリフには対応させない。
同じグリフが複数の文字列に当たる場合は、一つのグリフだけのクラスタの対応を先に採り、そのうえで文書の中で先に現れた対応を採る。
ToUnicode で文字列に戻らないクラスタは、その出現を、内容のストリームのマーク付きの内容（`/Span << /ActualText ... >> BDC` から `EMC` まで）で囲み、置き換える文字列をクラスタの文字列とする。
マーク付きの内容は ActualText のためだけに書き、タグ付き PDF の構造（`StructTreeRoot`、`MCID`）は作らない。
ToUnicode で戻るクラスタは囲まないので、合字だけの本の内容のストリームには、マーク付きの内容が入らない。

本文の中のコードの既定の改行の印（`⏎`）は、字形を使わない図形である。
そのため、改行の印は、使った字形の一覧にも、ToUnicode にも、ActualText にも何も足さず、PDF から抜き出した文字列にも出ない（[golem-layout ADR 0042](golem-layout/adr/0042-draw-the-wrap-mark-of-inline-code-small-and-light.md)）。

### 結合文字と異体字セレクタ

原稿の結合文字（一般カテゴリーが Mn、Mc、Me の字）は、PDF では直前の基底の字と一つの箱にし、基底の字と同じ書体で一度にシェイピングする（[golem-driver ADR 0036](golem-driver/adr/0036-combining-characters.md)）。
箱の文字のクラス（禁則、アキ量のセットの空き、カーニング、圏点、欧文の語に入るかどうか）は、基底の字で決める。
欧文の語の分綴は、結合文字を除いた語にパターンをかけ、分ける位置を基底の字とそれに続く結合文字の後に写す。
そのため、分綴でできる箱が結合文字で始まることはない。
ルビの親文字も、基底の字と結合文字を一つの親文字として数える。
段落の始まりや空白の後のように、前に基底の字のない結合文字は、それだけで一つの箱にする。

異体字セレクタも結合文字の一つとしてこの規則で扱い、字形の選択に使う。
ただし、ToUnicode には、異体字セレクタを除いた文字列を書く。
異体字を基底の文字で検索できるようにするためである。
U+FE0E を含むクラスタは、U+FE0E を含む元の文字列を ActualText に入れる（「PDF のカラーグリフ」の節、[root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)）。
ほかの結合文字は ToUnicode と ActualText の文字列から除かず、抜き出した文字列は原稿の文字列に戻る。
HTML、EPUB、プレーンテキストは、異体字セレクタを原稿のまま出力する（[golem-pdf ADR 0006](golem-pdf/adr/0006-cid-system-info.md)）。

横組みの PDF と閲覧用 PDF では、国際音声記号（IPA）の上下の補助記号を、フォントが返したグリフと位置で描く。
タイバー U+0361 と U+035C の前後に基底の字があるときは、二字を一緒にシェイピングし、その間に改行や字間調整を入れない。
補助記号に使うグリフもサブセットに埋め込み、抽出用の文字列には元の文字と空白を保つ。
Emet が本文として返した IPA も同じ規則で組む。 [root ADR 0597](adr/0597-typeset-complex-ipa-in-pdf.md)

IPA の字は、和文でも欧文でもない文字クラス `Phonetic` として扱う（[root ADR 0601](adr/0601-typeset-ipa-as-a-class-of-its-own.md)）。
`Phonetic` の字は、IPA Extensions のブロック（U+0250〜U+02AF）の字、Spacing Modifier Letters のブロック（U+02B0〜U+02FF）のうち一般カテゴリが Lm の字、声調記号（U+02E5〜U+02E9）、Phonetic Extensions と Phonetic Extensions Supplement のブロック（U+1D00〜U+1DBF）のうち一般カテゴリが L で始まる字である。
結合文字は、前の基底の字と一つの書記素になり、その書記素は基底の字の文字クラスに従う。

IPA の語は、空白を含まない欧文の字と `Phonetic` の字の連なりのうち、`Phonetic` の字を一つ以上含むものである。
例えば `ˈfoʊnətɪk` は、`f`、`o`、`n`、`t`、`k` が欧文で、`ˈ`、`ʊ`、`ə`、`ɪ` が `Phonetic` なので、全体で一つの IPA の語になる。
IPA の語は、次のとおりに組む（[root ADR 0601](adr/0601-typeset-ipa-as-a-class-of-its-own.md)）。

- PDF では、語の字をすべて役割の `ipa` のフォントで組む。語の中の欧文の字も同じフォントで組むので、一つの語の中でフォントが変わらない。
- `ipa` のない役割では `latin` のフォントで、`latin` もなければ `ja` のフォントで組む。
- 選んだフォントに字形がない字は、ほかの字と同じフォールバックと `unicode-fonts` の規則に従う。
- 語の中では改行しない。欧文の分綴もしない。不変条件の「語の中に分綴の位置は無い」に従い、ソフトハイフンでも分けない。語の前後では、欧文の語と同じ規則で改行する。
- 和文の字と `Phonetic` の字のあいだの空きは、和文の字と欧文の字のあいだの空きと同じにする。IPA の語は欧文の語の箱になり、アキ量のセットでは欧文の語の箱と同じく `western` の分類の空きを受ける。欧文の字と `Phonetic` の字のあいだには、空きを入れない。
- 縦組みでは、欧文と同じく横に倒して組む。
- HTML と EPUB では、語を `class="ipa"` の `span` 要素で囲む（「HTML と EPUB のフォント」）。本文の文字は変えない。

PDF では、横組みの箱が IPA の字、タイバー、IPA の補助記号（U+0318〜U+033F のうち U+0327 と U+0328 を除くものと、U+1DC4〜U+1DC9）のどれかを含むときは、基底のグリフと補助記号のグリフを一つの原点から配置するグループとして描く。
グループの文字列は ActualText で一度だけ示すので、PDF から取り出した文字列は補助記号の順序を含めて原稿に戻る。 [root ADR 0597](adr/0597-typeset-complex-ipa-in-pdf.md)
ただし、macOS の PDFKit を使う閲覧ソフト（プレビューなど）は ActualText を使わないので、そこでコピーした IPA からは、タイバーと補助記号が落ちることがある。
Golem は、PDF から取り出した文字列を Poppler（pdftotext）で確かめ、PDFKit での取り出しは保証しない（[root ADR 0605](adr/0605-do-not-require-ipa-extraction-from-pdfkit.md)）。

### 仮名の濁点

`[dakuten: あ]` は、仮名と結合用の濁点 U+3099 の二文字を本文に出す（[root ADR 0673](adr/0673-kana-dakuten.md)）。
受け付ける仮名と G02820 の条件は、[原稿の記法](markup.md) の「濁点」の節に書いた。
判定にだけ標準分解を使い、原稿の文字列は書き換えない。
全体の原稿を正規化せず、単独で書いた U+309B を直前の字に結合しない。

仮名（Unicode 17.0.0 の Script が Hiragana か Katakana である Letter）に U+3099 だけが続く字は、命令の結果も直接書いた列も、結合文字の規則で一つの箱にする。
PDF の字形は、次の順に選ぶ。

1. 書体が二文字を一つの字形にするなら、その字形を使う。
2. 書体の GSUB か GPOS が `mark` の機能を持ち、二文字のどちらの字形もあるなら、シェイピングが置いた字形の列を使う。
3. どちらでもなければ、同じ書体の U+309B の字形を代わりに描く。
   U+309B のインク矩形を、仮名の em ボックスの右上の一辺 1/4 em の正方形に、縦横の比を保って収め、正方形の中央に置く。
   仮名のインク矩形がその正方形に重なるときだけ、仮名を em ボックスの左下を動かさずに 3/4 倍に縮める。
   縦組みでも、正立した仮名の em ボックスを基準にする。
4. 書体が U+309B の字形を持たないときは、シェイピングの結果をそのまま描き、欠けた字は [G08100](diagnostics.md#g08100) の扱いに従う。

3 の代用でも、箱の送りは仮名一字の送りのままであり、二つの字形の間で改行や字間を置かない。
PDF から抜き出した文字列は、仮名と U+3099 に戻る。
2 と 3 の字形の列は、どの字形もフォントのサブセットに入れて埋め込む。
ToUnicode には、列の先頭の字形にだけ文字列を書く。
HTML、EPUB、プレーンテキストには、命令の結果を仮名と U+3099 で書き、直接書いた列は原稿のまま書く。

### sofel の呼び出し

golem-font は sofel の呼び出しを純粋な関数として包む。 [root ADR 0581](adr/0581-use-sofel-for-shaping-and-font-processing.md)
フォントハンドルが借りるバイト列は、ハンドルの解放まで Golem が保持する。
シェイピングのバッファは呼び出しごとに作る。
フォントで共有する字形の作業領域と CFF の寸法のキャッシュは、フォントごとのロックで守る。
複数のスレッドから同時に呼んでも、一つずつ呼んだときと同じ結果を返す。

OpenType の `cmap` の format 6 または 10 で、グリフ番号の配列が `cmap` テーブルの範囲を越える場合、シェイピングではそのフォントの `cmap` を空として扱う。
この場合、キャラクタコードに対応するグリフは欠字とし、グリフ番号から寸法を得る問い合わせには元の寸法を返す。 [root ADR 0581](adr/0581-use-sofel-for-shaping-and-font-processing.md)

## 図版

図版はブロックコマンド（`@figure`）で置き、キャプションを付けられる。
記法は言語仕様に定める。
代替テキストを図版に持たせる。
画像ファイルを指定した場合は `alt` を必須とする。
レイアウト IR の図版では、`alt` を省くと Emet が返した代替テキストを使う。 [root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)

図版の引数の誤りは、引数ごとに独立して確かめ、見つかったものを一度に報告する（[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)）。
原稿に書いた値は静的パスで調べる。
展開や式から得る値と、画像ファイルの有無は評価で調べる。
関数やプラグインが作った図版の引数も、評価が同じ規則で調べる。
たとえば回り込みの値が読めなければ、幅が必須かは判定できないが、幅の値が書いてあればその値は調べる。

キャプションに置けるブロックは段落だけである（[docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)）。
どの出力もキャプションの段落だけを組むので、ほかのブロックは出力から消えるためである。
そのため、原稿の `@figure` のキャプションを評価した結果に段落でないブロックがあれば、そのブロックごとに G02118（`図版のキャプションには段落だけを書けます: <種類>`、位置はそのブロック）とする。
G02118 のブロックは除き、図版は残す。
除いたブロックの中の図版は、図番号を取らない。
`@blank-line` などの既存のコード（G02059、G02071、G02093）が先に拒むものには、G02118 を重ねない。

### 図版の形式

画像の形式は、PDF（ベクター）、SVG（ベクター）、PNG、JPEG である。
形式は拡張子で決め、どの出力を組むときも同じ規則で調べる（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)）。
図版の拡張子は `.pdf`、`.svg`、`.png`、`.jpg`、`.jpeg`（大文字と小文字を区別しない）であり、ほかは G02074 になる。
Web 用の代替画像（`web`）の形式は PNG、JPEG、SVG であり、ほかは G02073 になる。

PDF の図は EPUB と HTML では表示できないので、PDF の図には `web` の指定を必須とする。
SVG の図は EPUB と HTML でもそのまま表示できるので、`web` を省ける。
`web` は PNG と JPEG の図版にも書ける。
HTML と EPUB は、`web` があればそれを、なければ図版のファイルを使う。
PDF は常に図版のファイルを使う。

PDF の図版は、`page` で何ページ目を置くかを選べる。
`page` は 1 以上の整数で、省けば 1 である。
0 と数でない値は G02075、負の数は G02103、整数でない数は G02104、PDF でない図版の `page` は G02171 になる。

### 図番号

図番号は章ごとに振り、文書構造（S1）で決める。
図番号は「図 3-2」のように章番号と組み合わせて使うので、章を複数のファイルに分けても、章の中で番号が続く必要があるためである。

`@nonumber` を付けた図版は図番号を取らず、番号を消費しない（[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)）。
`@nonumber` は章の中でも外でも書け、`{chapter}` を使う書式でも章の外で G04004 にならない。
番号を振らないことは、意味論 IR の `figure` と `code` の `nonumber` に持たせる。
プラグインが返す図版とコードブロックも、`nonumber` を持てる。
`nonumber` が真で `caption` が null のコードブロックは、意味論 IR の不変条件の違反である。

番号のない図版は、どの出力もキャプションだけを書き、「図」のような語を足さない。
番号もキャプションもない図版は、出力ごとに次のように扱う。

- PDF：キャプションの行を組まない。
- HTML と EPUB：`<figcaption>` を書かない。
- プレーンテキスト：その図版の行（`［］`）を書かない。

### 画像の読み込み

ICC プロファイルを持たない RGB の画像は sRGB とみなし、sRGB のプロファイルを付けて埋め込む（「色」の節）。

PNG は、フィルタの前の画素のデータが 512 MiB 以下で、ICC プロファイルが 32 MiB 以下のものに限る（[docs/adr/0035](adr/0035-security-hardening.md)）。
画素のデータは、画像に要るバイト数までしか展開しない。

PDF では、PNG の透過を SMask で表す（[golem-pdf ADR 0014](golem-pdf/adr/0014-png-trns-transparency.md)）。
SMask にするのは、アルファのチャンネル（色の種類 4 と 6）と、tRNS のチャンク（パレットのアルファと、グレーと RGB の透明の色）の両方である。
SMask を書くのは、不透明でない画素が一つでもあるときだけで、全画素が不透明な PNG には書かない（[golem-pdf ADR 0025](golem-pdf/adr/0025-omit-the-soft-mask-of-opaque-images.md)）。
色のキーのマスク（`/Mask`）は書かない。
アルファの面の作り方は [golem-pdf の仕様書](golem-pdf/specifications.md) に書く。

次の PNG は G08010 にする。

- PNG の仕様に反する tRNS（色の種類 4 と 6 にある、パレットより長い、長さが色の種類に合わない、二つ以上ある）を持つ PNG。
- tRNS を持ち、画素が 2^29 を超える PNG。

HTML と EPUB は、透過を持つ PNG も、そのまま写す。

### PDF に置けない図版

PDF に置けない図版（読めない画像と、取り込めない PDF）は、PDF を組むとき（`golem build` の PDF と `golem preflight`）に、`@figure` ごとに G08010 のエラーとし、PDF を書かない（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)）。
暗号化した PDF の図版は G08105、指定したページがない PDF の図版は G08106 とし、同じ `@figure` の位置を指す（[ADR 0331](adr/0331-encrypted-figure-and-missing-page.md)）。
Golem が取り込まない機能を使う PDF の図版は G08123、大きさのない SVG と大きさの数が範囲の外の SVG の図版は G08137 とし、同じ `@figure` の位置を指す（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
dev と prod の両方でエラーである。
HTML、EPUB、プレーンテキストは、読めない SVG と、色を変える図版（後の「単色図版の色」）のほかに G08010 を出さない。
色を変えないとき、HTML と EPUB が図版のファイルを読むのは SVG だけであり、それは動的なコンテンツの検査（G08014、[docs/adr/0039](adr/0039-svg-active-content-in-html-and-epub.md)）のためである。

### PDF の図版

PDF の図版は、そのページを Form XObject として PDF に取り込み、ベクターのまま描く（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)）。
PDF を読む処理は golem-pdf の `Golem.Pdf.Import` に Haskell で書き、ほかのライブラリを使わない。

- 相互参照の表と相互参照のストリーム、オブジェクトのストリーム、`/Prev` と `/XRefStm` を読む。後の改訂の項目が前の改訂に勝つ。壊れた相互参照は直さない。
- ページの `Resources`、`MediaBox`、`CropBox`、`Rotate` はページの木の親から引き継ぐ。切り抜きの枠は、CropBox（なければ MediaBox）を MediaBox との共通部分にしたものとする。`Rotate` は Form XObject の `Matrix` で表す。
- 図版の大きさは、PNG と JPEG では画素の縦横の比、PDF では回転した後の切り抜きの枠の縦横の比で決める。
- リソースから参照をたどって届くオブジェクトだけを、ファイルの中の順にたどって一度ずつ写す。ページの注釈、`Metadata`、しおり、出力インテントは写さない。ファイルのバイト列とページが同じ図版には Form XObject を一つだけ書く。バイト列が同じファイルの別のページは共通のオブジェクトを一度だけ写す。
- 取り込みのリソースには上限がある（[docs/adr/0040](adr/0040-pdf-import-resource-limits.md)）。値と数え方は [golem-pdf の仕様書](golem-pdf/specifications.md) に書く。
  - 一つの図版の取り込みで展開するバイト数は、フィルタの各段の出力を合わせて 256 MiB までとする。同じストリームは一度だけ展開する。画像のストリームは展開せずに写すので、数えない。
  - ページの木で一つのノードを二度指す PDF、相互参照の項目がすべての改訂を合わせて 8,388,607 を超える PDF、予測子の値が範囲の外にある PDF は、G08010 で拒む。
- ページの `Contents` で同じストリームを何度も名指しすると、そのストリームを出力でも一度だけ書き、名指しの位置から呼ぶ（[docs/adr/0051](adr/0051-reuse-repeated-pdf-content-streams.md)）。
  そう書けないストリームはつないで写し、つないだ内容が 256 MiB を超えれば G08015 とする。
  呼ぶページでも、ページの内容（呼び出しの `Do` の行、呼び出しにしないストリーム、あいだの改行）をつないだ長さが 256 MiB を超えれば、G08015 とする（[root ADR 0409](adr/0409-limit-the-outer-content-of-reused-pdf-streams.md)）。
  つないだ内容の長さは、各ストリームの長さの和に、隣り合うストリームのあいだに入れる改行を 1 バイトずつ足したものである（[Golem ADR 0359](adr/0359-imported-content-separators.md)）。
  展開の合計とつないだ内容は、別々に 256 MiB までとし、どちらもつなぐ前に確かめる。
  改行は展開の合計に数えないので、二つのストリームの展開がちょうど 256 MiB のページは、展開の上限に収まっても、つなぐと 256 MiB と 1 バイトになり、G08015 とする。
  展開の合計が上限を超えるページは、ページのリソースの展開で超える場合も、つないだ内容の長さにかかわらず G08010 とする。
  呼ぶ先にするストリームのオブジェクトの番号が 2147483647 を超えれば、G08020 とする（[ADR 0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。
- 内容のストリームは復号し、DeviceRGB を書き換えてから Flate で圧縮し直す。画像などのストリームはそのまま写す。
- DeviceRGB は、sRGB のプロファイルの ICCBased に置き換える。内容のストリームの `r g b rg` は `/GolemSRGB cs r g b sc` に、`RG` は `CS` と `SC` の組に書き換える。
- フォントは埋め込んだものだけを受け付け、取り込んだフォントを本文のフォントとまとめない。
- 次の PDF は拒む。暗号化された PDF は G08105、`page` のページがない PDF は G08106 とする。ほかは Golem が取り込まない機能を使う PDF として、拒む理由を G08123 に示す（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
  - 暗号化された PDF。
  - `page` のページがない PDF。
  - `LZWDecode`、`JBIG2Decode`、`JPXDecode` などの扱わない圧縮を使う PDF。
  - 埋め込んでいないフォントを使う PDF。
  - 特色（Separation と DeviceN）を使う PDF。
  - RGB のインライン画像を持つ PDF。
  - レイヤー（オプショナルコンテンツ）を持つ PDF。
  - `UserUnit` が 1 でないページ。

### SVG の図版

SVG の図版は、golem-svg が Haskell で読み、PDF の描画の演算子で Form XObject に描く（[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)）。
外部の変換器もほかのライブラリも使わない。

- 扱うのは、SVG 1.1 と SVG 2 の静的な部分のうち、[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md) の表と「パスのグラデーション塗り」の節にあるものである。表にあるのは、構造の要素（`svg`、`g`、`defs`、`style`、`marker`）、図形の要素（`rect`、`circle`、`ellipse`、`line`、`polyline`、`polygon`、`path`）、パスのすべての命令、`transform`、塗りと線、マーカー、CSS の色、`<style>` と `style` の属性の単純なセレクターである。
- 対応範囲の外にある要素、属性、値は無視せず、文書の順にすべて集めて G08011 のエラーにする。たとえば、`use`、クリップ、フィルター、1 でない不透明度は扱わない。
- 輪郭にしていない文字（`text`、`tspan`、`textPath` と `@font-face`）は G08011 である。文字は図の作成ツールで輪郭にして書き出す。文字だけに意味を持つプロパティ（`font-family` など）と、`aria-` で始まる属性は読み飛ばす。
- XML として読めない SVG、UTF-8 でない SVG、内部サブセットを持つ `DOCTYPE` は G08010 である。大きさのない SVG は、理由を `SVG の大きさがありません` とする G08137 である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- SVG の数は、0 か、絶対値が 10^-9 以上 10^9 以下でなければならない（[docs/adr/0041](adr/0041-svg-marker-and-number-limits.md)、[docs/adr/0083](adr/0083-svg-number-lower-limit.md)）。値を丸めて読むことはしない。
  - 範囲の外の数を持つ属性とプロパティは、名前に `（読めない数）` を添えて G08011 にする。座標、変換の行列の成分、線の幅、破線の配列、円弧の半径のどれも同じである。
  - 0 の半径の円弧は直線として描く。
  - ルートの `width`、`height`、`viewBox` の数が 10^9 を超えれば、理由を `大きさの数が大きすぎます` とする G08137 にする。0 でなく 10^-9 より小さければ、理由を `大きさの数が小さすぎます` とする G08137 にする。両方があれば `大きさの数が大きすぎます` とする。
  - 図版の色の変換（`[figures].color`）を決めていても、PDF では、大きさのない SVG と大きさの数が範囲の外の SVG を G08137 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
  - 数の形は、指数が 4 桁まで、仮数が 60 桁までである。これを超える形は読めない値として、名前に何も添えずに G08011 にする。
- `marker` の中の `marker` は 9 段まで描く（[docs/adr/0041](adr/0041-svg-marker-and-number-limits.md)）。
  - 図が置く `marker` を 1 段目とし、深さ 9 以上の `marker` の中の参照は G08017 である。図が置かない `marker` は数えない。
  - `marker` が自分自身を置けば、ほかの `marker` を経て置く場合も、その循環の中の参照はすべて G08016 である。循環の参照でもあり深すぎる参照でもあれば、G08016 とする。
- 一つの `@figure` に G08011、G08016、G08017、G08101 のうち複数が当たれば、この順にすべて出す（[docs/adr/0054](adr/0054-svg-marker-cycle-and-depth-codes.md)、[docs/adr/0084](adr/0084-svg-marker-drawn-segment-limit.md)）。
- `marker` が描くパスの区間の延べ数は 1,000,000 までである（[docs/adr/0084](adr/0084-svg-marker-drawn-segment-limit.md)）。
  - 区間は、図形とパスを変換した後のパスの区間の一つずつである。
  - 一つの `marker` の区間の数は、中身の図形の区間の数に、中身が置く `marker` の区間の数を置く回数だけ足したものである。図版の延べ数は、図の本体が置く `marker` の区間の数を、置く回数だけ足したものである。
  - 図の本体が直接描く区間と、描かない参照（G08016 の循環の参照、G08017 の深すぎる参照、G08011 の範囲の外の要素の中）は数えない。
  - 延べ数が上限を超えれば、メッセージに延べ数を書いた G08101 にし、図版を置かず、PDF を書かない。HTML と EPUB は、図版の色の変換（`[figures].color`）を決めないときは `marker` を展開しないので G08101 を出さず、決めたときは出して HTML と EPUB を書かない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 図版の大きさは、ルートの `width` と `height`（なければ `viewBox`）の縦横の比で決める。`viewBox` と `preserveAspectRatio` は Form XObject の中の行列で表す。
- x86-64 と aarch64 で同じ出力にするため、数は有理数で計算する（[docs/adr/0002](adr/0002-determinism.md)）。三角関数と平方根は、有理数の級数を決まった項数で打ち切って求める。座標と行列の値は、PDF に書くときに 1/65536 に丸める。
- 色を指定しない SVG は sRGB の ICCBased の色空間（`/GolemSRGB`）で書き、DeviceRGB と CMYK への変換は使わない。sRGB のプロファイルは、画像、PDF の図版、SVG の図版で共有し、PDF に一度だけ書く。

HTML と EPUB は、SVG の図版を `<img>` で置く（`web` があればそれを置く）。
`[figures].color` を指定した SVG は、単色または白黒の濃淡なら、その色と濃度に置き換えた描画を SVG として書く。
色を指定しない SVG と、判定した多色の SVG は元の SVG をそのまま写す（[ADR 0386](adr/0386-page-list-and-page-colors.md)）。
EPUB の `media-type` は `image/svg+xml` である。
色を指定せず元の SVG を写す場合、検査するのは次に定める動的なコンテンツだけである（[docs/adr/0039](adr/0039-svg-active-content-in-html-and-epub.md)、語は [docs/adr/0057](adr/0057-g0814-says-dynamic-content.md)）。
色を指定しなければ、PDF の部分集合の外のもの（輪郭にしていない文字、`@font-face` など）は HTML と EPUB では許す。

動的なコンテンツとは、ブラウザーが SVG を文書として開いたときに動かすか読むものであり、次の表のものを指す。
HTML か EPUB を組むとき、写す SVG のファイル（`@figure` の図版か `web` の、拡張子が `.svg` のもの。箇条の中の `@figure` も含む）を golem-svg の XML の読み手で読み、処理命令、要素、属性を文書の順にたどる。
動的なコンテンツが一つでもあれば、その SVG を参照する `@figure` のブロックごとに G08014 のエラーとし、HTML と EPUB を書かない。
PDF とプレーンテキストは書く。
dev と prod の両方でエラーである。
一つの SVG を複数の `@figure` が参照していても、ファイルは一度だけ読む。

| 種類 | 拒むもの | `<名前>` |
| --- | --- | --- |
| スクリプトの要素 | `script`（名前空間を問わない） | 要素の名前 |
| 別の文書を埋め込む要素 | `foreignObject`、`iframe`、`embed`、`object`、`handler`、`listener` | 要素の名前 |
| XHTML の要素 | 名前空間が `http://www.w3.org/1999/xhtml` の要素（`foreignObject` の外でも） | 要素の名前 |
| イベントの属性 | 名前が `on` で始まる属性（大文字と小文字を区別しない） | 属性の名前 |
| 参照の属性 | `href` と `xlink:href` のうち、値が `#` で始まらないもの | 属性の名前 |
| アニメーションによる書き換え | `set`、`animate` の要素で、`attributeName` の局所名（`:` の後。`:` がなければ全体）が `href` か、`on` で始まる名前のもの。大文字と小文字を区別しない | 要素の名前 |
| CSS の外部の参照 | `style` の要素の中身と、すべての属性の値の中の `@import`、`url(` の後が `#` で始まらないもの、`image-set(` | `@import`、`url()`、`image-set()` |
| 処理命令 | 対象が `xml-stylesheet` の処理命令（文書のどこにあっても。対象の名前は大文字と小文字を区別しない） | `xml-stylesheet` |

- 「すべての属性の値」は、名前空間を問わない。`fill`、`filter`、`clip-path`、`mask`、`marker-start`、`cursor` などの表現の属性と、`set` と `animate` の `to`、`from`、`by`、`values` を含む。値は CSS の字句として読む（注釈を除き、エスケープを解く）。`-webkit-image-set(` も `image-set(` を含むので当たる。`<set attributeName="style" to="fill:url(…)"/>` は `to` の値の `url(` で当たり、`attributeName` が `style` であることだけでは拒まない（[docs/adr/0158](adr/0158-svg-external-references-beyond-href.md)）。
- `attributeName` の接頭辞は解決しない。局所名が `href` なら、接頭辞がどの名前空間を指していても拒む。
- `xml-stylesheet` のほかの処理命令（XMP の `<?xpacket?>` など）と XML の宣言は通す。`foreignObject` の外の、XHTML 以外の名前空間の要素（Inkscape の `sodipodi:namedview`、RDF のメタデータなど）も通す。
- 内部の参照 `url(#id)` と `href="#id"` は通す。
- ブラウザーと EPUB の読書環境が、表に挙げた外部の参照の各形を実際に読むかは、未確認である。読まないことを確かめていない形は、読むものとして扱う。

XML として読めない SVG、UTF-8 でない SVG、内部サブセットを持つ `DOCTYPE` を持つ SVG は、中身を確かめられないので、PDF と同じく G08010 とし、メッセージを `SVG の図版を読めません: <パス>（<理由>）` とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
動的なコンテンツを取り除いて写すことはしない。
検査を通った SVG は、バイト列をそのまま写す。

### キャプションと大きさ

PDF では、図番号とキャプションを、画像の下（縦組みでは左）に、段落スタイル `caption` の `font` と `size` で組む（[golem-driver ADR 0005](golem-driver/adr/0005-pdf-wrapped-figures.md)、[golem-driver ADR 0010](golem-driver/adr/0010-caption-style.md)）。
指定がなければ、本文と同じ書体と大きさになる。
キャプションを画像の前や横に置くこと、行の揃え、画像との空きは、「[キャプションの位置、揃え、空き](#キャプションの位置揃え空き)」の引数で変えられる。
本文より小さいキャプションの行は、本文の行送りと文字の大きさの比を保った行送りで送り、画像の直後の行の格子の先頭にそろえて置く。
キャプションは、その全体を収める最も少ない数の格子の行を占め、余りはキャプションの後ろに回る。
画像の行と、キャプションが占める格子の行は、行の格子に載せる。
そのため、図版の後の本文も格子からずれない。
回り込ませる図版の除外領域の深さは、キャプションの実際の終わりまでとする。

図版の `width` は、図版の行の方向の長さ（横組みでは幅、縦組みでは高さ）である（[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)）。
回り込ませる図版では必須であり、回り込ませない図版と回した図版では省ける。

- `width` は、`mm`、`pt`、`Q`、`H`、`in`、`zw` の寸法か、行長に対する割合（`%`）で書く。数は符号のない整数か小数である。`zw` は本文の文字の大きさ（`[page.grid]` の `font-size`）を一字とする。
- `%` は、回り込ませない図版と回り込ませる図版では段の行長、回した図版では枠の行長に対する割合である。長さは、行長 × 割合 ÷ 100 を有理数で計算し、sp に切り捨てる。
- 寸法としても割合としても読めない `width` は評価でエラー（G02133）、値が 0 の `width` は評価でエラー（G02177）とする。どちらも位置は `width` の引数（プラグインが作った図版ではコマンドの呼び出し）である。評価で報告するので、どの出力を組んでも、`golem check` でも出る。dev と prod の両方でエラーである。
- 行長より大きい `width` は誤りとせず、次の規則で段に収めて縮める。

回り込ませない図版は、行長と段の行の送りの方向の長さの両方に収まるよう、縦横の比を保って大きさを決める（[golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)、[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)）。

- まず、行の方向の長さを、`width` があればその長さ、なければ段の行長とする。この長さが段の行長より大きければ、段の行長にする。行の送りの方向の長さは、画像の縦横の比から求める。
- 行の送りの方向の長さの上限は、キャプションがあれば（段の行の数 − キャプションが占める格子の行の数）× 行送り、なければ版面の行の送りの方向の長さとする。図番号もキャプションの行になる。
- 上限を超える図版は、行の送りの方向の長さを上限にし、行の方向の長さを縦横の比で縮める。縮むのは、縦組みの横長の図と、横組みの縦長の図である。そのため、図版は空の段に必ず収まる。
- 行の方向の長さが段の行長より短い図版は、行の方向に余りができる。そうした図版は、縮めた図版も `width` で短くした図版も、段の二つの端のうち、仕上がりの紙の端までの距離が短いほうの端にそろえる。距離が等しければ、行の始まりの端（縦組みの天、横組みの左）にそろえる。段組みでは、ほかの段と段間も距離に含む。横組みでは、ページの奇数と偶数でノドと小口が入れ替わるので、寄る側もページごとに決まる。
- キャプションは、`width` によらず段の行長で組み、その中で `caption-align` のとおりに揃える。
- 最後の行の方向の長さが `width`（なければ段の行長）より短い図版ごとに、notice の G07039 を出す。`width` を行長より大きく書いて行長に縮めた図版も、行の送りの方向に収めるために縮めた図版も、同じ G07039 である。
  - メッセージの割合は、最後の長さ × 100 ÷ `width` の長さ（なければ段の行長）の切り捨てである。
  - 回せばより大きく置ける図版では、メッセージに `rotate=true` の案内を足す。
  - G07039 を抑制する単位は、`silence-notices` と `--no-notices` による本の全体である。
- キャプションが占める格子の行の数が段の行の数に達し、画像を置く行が残らない場合はエラー（G07038）とする。

PDF の組版で、縮める前の図版の行の送りの方向の長さが sp に切り捨てて 0 になる場合は、エラー（[G07135](diagnostics/07.md#g07135)）とし、その図版をページに置かない（[root ADR 0440](adr/0440-reject-figures-of-zero-extent-across-the-lines.md)）。
縮める前の長さは、回り込ませない図版と回した図版では上の最初の手順の長さ、回り込ませる図版では `width` に画像の縦横の比を掛けた長さである。
`width` が極めて小さい図版と、行の方向に極端に長い画素の比を持つ図版がこれに当たる。
番号とキャプションの有無と、格子への配置か自由な配置かによらない。
同じ図版が G07038 か G07131 になる場合は、G07135 を出さない。
切り上げて一行を空けることはしないので、ページ分割に渡す図版の行数はいつも 1 以上である。
G07135 は、ほかの G07 系のエラーと同じく PDF をターゲットに含む `golem build` だけで出し、`golem check`、LSP、HTML、EPUB、プレーンテキストの出力では出さない。

### キャプションの位置、揃え、空き

図版のキャプションの位置、揃え、画像との空きは、`@figure` の引数 `caption-position`、`caption-align`、`caption-gap` で選ぶ（[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)、[root ADR 0382](adr/0382-figure-extent-and-captions.md)）。
引数を書かない図版は、`style.toml` の `[figures]` の同じ名前の欄の値を使う。
欄も書かなければ、既定値になる。
`caption-position` の既定値は `below`、`caption-gap` の既定値は `0` である。
`caption-align` の既定値は、図版のキャプションの位置で決まり、`below` と `above` では `center`、`side` では `start` である（[root ADR 0645](adr/0645-center-figure-captions-by-default.md)）。
画像の横に置くキャプションを中央にそろえると、画像との境が不ぞろいに見えるためである。
引数と `[figures]` から決めた値が、`caption-position` が `below`、`caption-align` が `start`、`caption-gap` が `0` になる図版は、[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md) より前の組み方と同じに組む。

| 引数と欄 | 値 | 既定値 |
| --- | --- | --- |
| `caption-position` | `above`、`below`、`side` | `below` |
| `caption-align` | `start`、`center`、`end` | `below` と `above` で `center`、`side` で `start` |
| `caption-gap` | 0 以上の寸法（`mm`、`pt`、`Q`、`H`、`in`、`zw`、単位の無い `0`） | `0` |
| `align` | `start`、`center`、`end` | `start` |
| `space-before` | 0 以上の整数または寸法 | `0` |
| `space-after` | 0 以上の整数または寸法 | `0` |

`align` はキャプションを横に置く図版（`side`）や `wrap` を指定した図版には当てず、段の行の始まりの端にそろえる（[root ADR 0641](adr/0641-theorems-and-number-formats.md)）。
`space-before` と `space-after` の値と決まりは段落スタイルの前後の空きと同じである。

### 定理の段落と数式の番号

`style.toml` の `[theorems.<段落スタイル>]` で、段落スタイルを定理の段落にする（[root ADR 0641](adr/0641-theorems-and-number-formats.md)）。
欄は `name`（必須）、`counter`（既定 `"theorem"`）、`numbered`（既定 `true`）、`number`（既定 `"{chapter}.{n}"`）、`name-style`（既定、組み込み文字スタイル `"theorem-name"`）、`qed`（既定 `false`）である。
番号は階層 1 の見出しごとに 1 から数え、同じ `counter` を持つスタイルは番号を共有し、`numbered = false` は番号を消費しない。
`qed = true` のスタイルの段落が、行アキの無いまま続く同じスタイルの段落やディスプレイの数式を伴うときは、それらをまとめて一つの定理とする（[root ADR 0783](adr/0783-keep-a-paragraph-through-display-math.md)）。
`qed = false` のスタイルの段落は、一つで一つの定理である。
頭書きは定理の最初の段落だけに置き、`numbered = true` の定理は番号を一つ使い、`qed = true` の定理は □ を終わりに一つ置く。
定理の二つめ以降の段落には、語も番号も後の全角の空白も置かない。
数式で始まる段落では、頭書きだけの行を置いてから数式を置く。
定理の終わりが数式なら、□ は数式の最後の行の行末で、番号があれば番号の前に置く。

一つの定理の範囲は、`@style` の回数を見ずに決める。
一つの証明の続きは一つの `@style` の `:::` に入れ、別々の証明を続けて書くときは、あいだに `@blank-line` を書く。
`qed = true` のスタイルの `@style` が前の `@style` と一つの定理になると、評価は後の `@style` の位置に警告の [G02825](diagnostics/02.md#g02825) を出し、定理の最初の `@style` の位置を関連情報に入れる。
この警告は、ファイルのフィルタを掛けた後の並びで判定し、`next-style` が当てたスタイルの段落と、関数が返した定理の段落には出さない。

リスト、引用、定義リストの中の段落に定理のスタイルを当てると、見た目だけが変わり、頭書き、番号、□ は付かない。
リストは定理を終わらせるので、リストの後の同じスタイルの段落は、新しい頭書きを持つ。
定理の番号と頭書きの語は、最初の段落のラベルで参照する。
二つめ以降の段落のラベルへの `[ref-number]` は [G04005](diagnostics/04.md#g04005)、`[ref-title]` は [G04006](diagnostics/04.md#g04006) になる。

ディスプレイの数式の番号の書式は `[math]` の `number`（既定 `"({chapter}.{n})"`）で決め、階層 1 の見出しごとに 1 から数える。
`\tag{A}` を書いた行は番号を消費せず、書式の最初の差し込みから最後の差し込みまでを `A` に置き換えて組み、`[ref-number]` は `A` を返す。

```toml
[figures]
caption-position = "above"
caption-align = "end"
caption-gap = "0.5zw"
```

`caption-position` は、PDF でキャプションを置く側を決める。

- `above` は、画像の前（横組みで上、縦組みで右）にキャプションを置く。キャプションは図版の最初の格子の線から始め、画像は、キャプションの終わりから `caption-gap` 以上離れた最初の格子の線から始める。
- `below` は、画像の後（横組みで下、縦組みで左）にキャプションを置く。キャプションの一行目は、画像の終わりから `caption-gap` 以上離れた最初の格子の線から始める。
- `side` は、画像の行の方向の終わりの側（横組みで右、縦組みで下）にキャプションを置く。画像は段の行の始まりの端にそろえ、キャプションの行は画像の終わりから `caption-gap` 離れた位置から始める。キャプションの一行目は、画像の始まりの辺（横組みで上の辺、縦組みで右の辺）が載る格子の線に置く（[root ADR 0513](adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md)）。

したがって、`above` と `below` で、画像とキャプションのあいだの空きは、`caption-gap` 以上で、`caption-gap` に行送りを足した値より小さい。
`caption-gap = 0` の `below` は、キャプションを画像の直後の格子の線から始めるので、画像の終わりが格子の線の上にあればキャプションは画像に接する。
`caption-gap` の `zw` は、`wrap-gap` と同じく版面の文字の大きさ（`[page.grid]` の `font-size`）を一字とする（[root ADR 0513](adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md)）。
図版が占める格子の行の数は、`above` と `below` では画像の行とキャプションの行の和、`side` では二つの多いほうである。

段に収めるための縮めは、キャプションの位置に合わせて上限を変える。
`below` の上限は、（段の行の数 − キャプションが占める格子の行の数）× 行送り − `caption-gap` である。
`above` の上限は、（段の行の数 − 画像が始まる格子の行の番号）× 行送りである。
`side` の上限は、キャプションの無い図版と同じく版面の行の送りの方向の長さである。
上限が 0 以下になる図版は、キャプションが画像の行を残さないので、G07038 とする。
`side` のキャプションが占める格子の行の数が段の行の数を超える図版も、G07038 とする。

`side` のキャプションの行の長さは、段の行の長さから、縮めた後の画像の行の方向の長さと `caption-gap` を引いた長さである。
その長さが、キャプションの文字の大きさ（段落スタイル `caption` の `size`）の 4 字に満たなければ、警告の [G07148](diagnostics/07.md#g07148) を出し、そのキャプションを `below` で置く。
回り込ませる図版のキャプションの行の長さは画像の幅と同じなので、`side` の回り込ませる図版は、いつも G07148 で `below` になる。
番号もキャプションも無い図版には、G07148 を出さない。
G07148 は、ほかの G07 系の diagnostic と同じく PDF をターゲットに含む `golem build` で出す。

`caption-align` は、キャプションの各行を、キャプションの行の長さの中で揃える。
`start` は、最後の行を除いて両端をそろえ、最後の行を行の始まりに寄せる。
`center` と `end` は、行の空きを伸ばさずに改行し、各行を行の長さの中で中央か終わりに寄せる。
`caption-align` を書かない図版の揃えは、引数か `[figures]` で決めた `caption-position` で決める。
ただし、`extent` か `spread` の図版に `[figures]` の `side` を当てられないときは、`below` と読むので（「[見開きと裁ち落としの図版](#見開きと裁ち落としの図版)」）、`center` で組む。
G07148 で `below` に置き直したキャプションは、決めた位置が `side` のままなので、`start` で組む。

引数の値の誤りは、評価のエラーとし、その図版を出力に置かない。
`caption-position` の値が `above`、`below`、`side` のどれでもなければ [G02305](diagnostics/02.md#g02305)、`caption-align` の値が `start`、`center`、`end` のどれでもなければ [G02306](diagnostics/02.md#g02306) である。
`caption-gap` は、寸法として読めなければ [G02307](diagnostics/02.md#g02307)、負なら [G02308](diagnostics/02.md#g02308) である。
一つの図版に誤りが二つ以上あれば、それぞれを引数の位置に出す。
`[figures]` の欄の値の誤りは、ほかの欄と同じく `style.toml` の diagnostic（G03006 など）で拒む。

意味論 IR の `figure` は、この節の三つの引数と `split`（「[分けて置く図版](#分けて置く図版)」）と `spread` と `extent`（「[見開きと裁ち落としの図版](#見開きと裁ち落としの図版)」）を書いたとおりに、省ける十一番目の欄 `placement` に持つ（`[caption-position, caption-align, caption-gap, split, spread, extent]`、書かない引数は null、`spread` は書かなければ `false`）。
どれも書かない図版は `placement` を書かないので、前からの IR と同じバイト列になる。
`placement` を足しても、ABI のバージョンは上げていない（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

HTML と EPUB は、次のように書く。

- `above` の図版は、`<figcaption>` を `<img>` の前に置く。`side` の図版は、`<figure>` に `style="display: flex"` を書き、画像とキャプションを行の方向に並べる。
- `caption-align` の `center` と `end` は、`<figcaption>` の `text-align` に書く。`caption-align` を書かない図版も、`below` と `above` では `text-align: center` を書き、`side` では何も書かない。
- `caption-gap` は、`<figcaption>` の画像の側の余白に書く。`below` は `margin-block-start`、`above` は `margin-block-end`、`side` は `margin-inline-start` である。長さは、`width` と同じく `pt` か `em` にする。
- `start` の揃えと 0 の空きは、何も書かない。

### 図番号と題の文字スタイル

図版のキャプションの図番号と題には、`[figures]` の `number-style` と `title-style` で、別々の文字スタイルを当てられる（[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)、[root ADR 0382](adr/0382-figure-extent-and-captions.md)）。
値は `[character-styles]` にある文字スタイルの名前で、無い名前は `style.toml` の [G03013](diagnostics/03.md#g03013) である。
二つとも書かなければ、今までどおり、図番号にも題にも段落スタイル `caption` だけが当たる。

```toml
[figures]
number-style = "strong"
title-style = "caption-title"
```

PDF では、二つの文字スタイルを次のものに当てる。

- `number-style` は、図番号と、番号と題のあいだの区切りの字に当てる。段落スタイル `caption` に `title-format` があれば、`{number}` に置いた番号だけに当て、書式のほかの字には当てない。
- `title-style` は、キャプションの本文の段落の一つ一つに当てる。`title-format` では、`{title}` に置いた段落に当てる。

HTML と EPUB では、`number-style` を図番号の `span.number` に、`title-style` を題の字を包む `span` に、`cs-<名前>` のクラスとして付ける。
区切りの字は `span.number` の外にあるので、HTML と EPUB では `number-style` が当たらない。
題の字を包む `span` は、[root ADR 0506](adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md) のキャプションの段落の要素（`span.para`）の中に、題の行ごとに置く（[root ADR 0513](adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md)）。
表とコードブロックのキャプションには、この二つの欄は当たらない。

### 分けて置く図版

`@figure` に `split=n` を書くと、PDF で画像を行の送りの方向に n 等分し、部分を順に段とページの流れに置く（[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)、[root ADR 0382](adr/0382-figure-extent-and-captions.md)）。
`split` は 2 以上の整数で、`[figures]` には置かない。
横組みでは画像を上から下へ、縦組みでは右から左へ切る。
画像の行の送りの方向の長さを A sp とすると、部分 i（0 から数える）は、A × i ÷ n の切り捨てから A × (i + 1) ÷ n の切り捨てまでである。
そのため、部分を画像の座標に戻した矩形の和は画像の全体と等しく、二つの部分の内部は重ならない。

部分は、それぞれ一つの段に置く図版として、同じ順序で、ほかの本文や図版を挟まずに続けて置く（[root ADR 0623](adr/0623-keep-the-parts-of-a-split-figure-together.md)）。
最初の部分は、ほかの図版と同じ規則で置く。
段の残りに収まらなければ、図版の全体をまとめて次の段へ送り、そのあいだに後の本文を図版の前に詰める。
二つめ以降の部分は、前の部分の段の残りに収まればその段に置き、収まらなければ次の段の先頭に置いて、前の段の残りを空けたままにする。
段の先頭は、回り込むフレームなどを避けて、その段で部分を置ける最初の位置である。
そのため、部分 k+1 は、部分 k と同じ段か、部分 k の次の段の先頭に置かれる。
図版の後に書いた本文と図版は、最後の部分（キャプションが `below` か `side` なら、それに付けたキャプション）の後に置く。
最後の部分の後の段の残りには、後の本文を置いてよい。
キャプションは、`caption-position` が `above` なら最初の部分の前に、`below` と `side` なら最後の部分に付ける。
`[composition].keep-parts` の単位は、キャプションを付けた部分とキャプションに当てる。

画像の縮めは、部分ごとではなく画像の全体に一度だけ当てる。
上限は、キャプションの無い部分の上限（版面の行の送りの方向の長さ）と、キャプションを付けた部分の上限（「[キャプションの位置、揃え、空き](#キャプションの位置揃え空き)」）の小さいほうの n 倍である。
これで、どの部分も一つの段に収まる。
縮めたときは、分けない図版と同じく notice の G07039 を図版に一つ出す。

部分は、画像の全体をその部分の矩形で切り抜いて描く。
画像の内容（PNG と JPEG の画素、PDF と SVG のフォーム）は、PDF に一度だけ持つ。
論理構造では、最初の部分が `Figure` の内容で、後の部分はアーティファクトである。

`split` の値の誤りは、評価のエラーとし、その図版を出力に置かない。
整数でなければ [G02309](diagnostics/02.md#g02309)、2 より小さければ [G02310](diagnostics/02.md#g02310) である。
`split` は `wrap`、`rotate`、`spread`、`extent` のどれとも一緒に書けず、一緒に書いた組ごとに [G02312](diagnostics/02.md#g02312) とする（組の全体は「[見開きと裁ち落としの図版](#見開きと裁ち落としの図版)」）。
G02312 の位置は、組の二つの引数のうち原稿で後に書いた引数で、値によらず二つを書けば組とする（[root ADR 0513](adr/0513-fix-the-g02312-row-of-adr-0509-and-record-the-figure-details.md)）。

HTML と EPUB は、`split` の図版を分けず、一つの画像として置く。

### 見開きと裁ち落としの図版

`@figure` の `extent` と `spread` は、図版を本文を置かないページに置き、ページの全体を覆わせる（[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md)、[root ADR 0382](adr/0382-figure-extent-and-captions.md)）。
`extent` は `trim`（仕上がり）か `bleed`（塗り足し）で、`spread` は真偽値である。
二つとも図版ごとの引数だけで書き、`[figures]` には置かない。

`extent` の図版は、本文を置かない一ページに置く。
画像は、縦横の比を保って、`trim` ならページの仕上がりの寸法を、`bleed` なら塗り足しまで含めた寸法を覆う大きさにし、中心を合わせ、はみ出す部分を切り抜く。

`spread=true` の図版は、見開きの組の二ページ（偶数のページと次の奇数のページ）に置く。

- 置くのは、図版を書いた位置の後で最初に始まる見開きの組である。偶数のページに書いた図版は、次の偶数のページから置く。
- 組の二ページ目が本に無ければ、ページを足す。
- 画像は、二ページを並べた矩形を覆う大きさにし、のどの線で左右に分け、それぞれのページの矩形で切り抜く。左のページは、綴じ側が右にあるページである。
- `extent` を書かない `spread` は、`extent=trim` とする。
- 画像の内容は PDF に一度だけ持ち、論理構造では一ページ目が `Figure` の内容で、二ページ目はアーティファクトである。

図版を待つあいだの本文と送った図版は、回した図版と同じく先に流す。
図版を置くページには、本文の行も注も置かない。
`extent` と `spread` の図版を置くページには、柱、ノンブル、マスターページのフレーム、マスターページのパス、それらのフレームの枠を置かない。
隠しノンブルは置く。
`[page]` の `layout` が `single` の本の `spread` は、警告の [G07149](diagnostics/07.md#g07149) を出し、`extent` の一ページの図版として置く。

`extent` と `spread` の図版のキャプションは、版面の中に、画像に重ねて置く。
`above` なら最初のページの版面の始まり（横組みで上、縦組みで右）に、`below` なら最後のページの版面の終わりに置き、行の長さは版面の行の長さ、揃えは `caption-align`（書かなければ `center`）とする。
`below` のキャプションの最後の行は、版面の最後の格子の行に載る。
`extent` か `spread=true` の図版の `caption-position` の引数に `side` を書くと、エラー（[G02313](diagnostics/02.md#g02313)）とする。
`[figures]` の `caption-position` が `side` のときは、`extent` と `spread` の図版には当てず、`below` とする。

`extent` の値が `trim` でも `bleed` でもなければ [G02311](diagnostics/02.md#g02311)、`spread` の値が `true` でも `false` でもなければ [G02314](diagnostics/02.md#g02314) とする（[root ADR 0524](adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md)）。
`wrap`（G02030）、`rotate`（G02087）、`spread`（G02314）の値の誤りは、引数ごとに一つずつ出す。

一つの図版に一緒に書けない二つの引数の組は、次のとおりで、組ごとに [G02312](diagnostics/02.md#g02312) を一つ出す。

- `split` と、`wrap`、`rotate`、`spread`、`extent` のどれか。
- `spread` か `extent` と、`wrap`、`rotate`、`width` のどれか。
- `rotate=true` と `wrap`。

`rotate=true` と `wrap` の組のほかは、値によらず二つを書けば組とする。
`wrap`、`rotate`、`spread` の値の誤りがある図版には、G02312 を出さない。
誤った値の引数は真偽値か位置として読めず、組を決められないためである。

意味論 IR の `figure` の `placement` は、`spread` を五番目の要素（真偽値）に、`extent` を六番目の要素（`0` が `trim`、`1` が `bleed`、書かなければ null）に持つ。
HTML と EPUB は、`extent` と `spread` の図版を分けず、一つの画像として段の幅に置く。

### 単色図版の色

`[figures]` の `color` にスウォッチ名を指定すると、単色図版をその色で描く（[ADR 0386](adr/0386-page-list-and-page-colors.md)、[root ADR 0403](adr/0403-include-grayscale-tones-in-single-color-figures.md)）。
SVG、PNG、JPEG、取り込んだ PDF の描画を対象とし、白黒の濃淡と、一つの有彩色だけで描いた図版を扱う。
白黒の濃淡を優先し、白は白、黒は指定色、灰色はその中間の濃度にする。
RGB の三つの成分が等しい画素も白黒の濃淡である。
一つの有彩色の図版は指定色に置き換え、それ以外の多色の図版は元の色のままにする。
不透明度が 0 の画素は色の判定から除き、透過の度合いと図版の寸法は変えない。
Golem が描く TikZ の図と文字で描いた絵は対象にせず、どの出力でも、原稿と `style.toml` で決めた色のまま描く（[root ADR 0642](adr/0642-tikz-drawings.md)）。
この指定は柱とノンブルの文字スタイル、罫線の色とは独立している。
HTML と EPUB はスウォッチの CMYK を RGB に換算し、色を変えた JPEG は PNG として書く。
PDF は指定スウォッチの CMYK を直接使い、SVG を RGB の近似へ変換してから CMYK に戻すことはしない。
元のファイルは変更しない。
読める画像の色を安全なサイズで変換できない場合は G08113 を出し、影響する出力を削除する。
読めない画像、インターレースの PNG、読めない SVG は、PDF、HTML、EPUB のどれでも色の指定によらず G08010 とし、大きさのない SVG は G08137、扱わない要素を持つ SVG は G08011 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
色を指定しているときは、色の変換で出すどのエラーでも、G08113 と同じく影響する PDF、HTML、EPUB の出力を削除する。
JPEG の色変換は、8-bit の Huffman 符号化による baseline、extended sequential、progressive の DCT 方式を扱う（[root ADR 0406](adr/0406-limit-jpeg-figure-color-decoding.md)）。
12-bit、lossless、arithmetic coding などの非対応方式は、G08113 にする。
色を指定しない場合は、この復号方式の制限を適用せず、従来と同じように元の JPEG を扱う。

PDF 図版の色置換は、線、塗りと文字、Form の参照をたどった描画、シェーディング、パターンと、対応する画像を判定する。
線、塗りと文字の色空間は、DeviceGray、DeviceRGB、DeviceCMYK と、`cs` と `CS` の演算子がリソースの名前で選ぶ CalGray、CalRGB、Lab、ICCBased、Indexed に対応する（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
CalGray、CalRGB、Lab の色は、色を変換せずに、切り詰めた成分の値のまま分類する。
CalGray と CalRGB の成分は 0 から 1 に、Lab の L* は 0 から 100 に、a* と b* は色空間の Range に切り詰め、有理数のまま比べる。
CalGray はつねに白黒の濃淡で、灰色の値はその成分である。
CalRGB は三つの成分が等しいときだけ濃淡で、灰色の値はその成分である。
Lab は a* と b* がともに 0 のときだけ濃淡で、灰色の値は L* を 100 で割った値である。
この三つの色空間の色どうしは、色空間の種類と辞書の値と成分の値がすべて等しいときだけ同じ色とし、ほかの色空間の色とは別の色とする。
ICCBased は、プロファイルのヘッダーのデータの色空間で分ける。
Gray、RGB、CMYK のデータは、Range で 0 から 1 に写してから DeviceGray、DeviceRGB、DeviceCMYK と同じ規則で判定する。
Lab のデータは、Range で切り詰めた成分を L*、a*、b* として Lab の規則で判定し、Lab の色空間とは別の色空間の色とする。
Range を省いた ICCBased の既定の Range は、各成分の 0 から 1 である。
Range が 0 から 100 を超える Lab のデータでは、灰色の値を求める L* を、さらに 0 から 100 に切り詰める。
Indexed の基底は、DeviceGray、DeviceRGB、DeviceCMYK、CalGray、CalRGB、Lab と ICCBased である。
基底が CalGray、CalRGB、Lab、データの色空間が Lab の ICCBased、Range が単位範囲でない ICCBased のときは、表の各バイトの 0 から 255 を、基底の成分の範囲（CalGray と CalRGB は 0 から 1、Lab の L* は 0 から 100 で a* と b* は Range、ICCBased は Range）に写した値をその色とし、線と塗りの色と同じ規則で判定する。
ほかの基底の表の値は、0 から 255 を 0 から 1 に写す。
ADR は Indexed の基底を挙げていないが、表の値は基底の色空間の色なので、この仕様で基底と同じ規則を当てはめると決めた。
データの色空間が Gray、RGB、CMYK、Lab のどれでもないか、データの色空間の成分数が N と一致しない ICCBased は G08113 とする。
Form が引き継ぐ色と不透明度、リソース辞書の共有と元のソフトマスクを保持する。
ステンシルマスク（ImageMask = true の画像）は塗りの色で描くので、塗りの色として判定し、置き換えた塗りの色で描く。
インライン画像は、同じ辞書とデータを持つ画像 XObject として判定し、置き換えた画像を XObject として描く。
画像は 1、2、4、8、16-bit の DeviceGray、DeviceRGB、DeviceCMYK、CalGray、CalRGB、Lab と、成分数が 1、3、4 の ICCBased に対応する。
Indexed の画像は 1、2、4、8-bit を扱い、索引を基底の色空間の色に展開してから判定する。
画像の名前付き色空間と DefaultGray、DefaultRGB、DefaultCMYK も、この範囲へ解決できる場合に扱う。
画像の ICCBased は、データの色空間の成分数が N と一致する場合だけを扱う。
データの色空間が Gray、RGB、CMYK で、Range が各成分の単位範囲の ICCBased の画像は、DeviceGray、DeviceRGB、DeviceCMYK の画像と同じく判定する。
DeviceGray、DeviceRGB、DeviceCMYK と、この ICCBased の画像の Decode は任意の範囲を受け入れ、サンプルを写した値を 0 から 1 に切り詰めてから判定する。
CalGray、CalRGB、Lab の画像と、データの色空間が Lab か Range が単位範囲でない ICCBased の画像と、これらを基底とする Indexed の画像は、サンプルを Decode で写した値を、線と塗りの色と同じ規則で切り詰め、有理数のまま比べる（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
Indexed のほかの画像で Decode を省いたときは、その色空間の成分の範囲（CalGray と CalRGB は 0 から 1、Lab は `[0 100]` と a* と b* の Range、ICCBased は Range）を Decode とする。
既定の Range `[-100 100]` の 8-bit の Lab の画像では、サンプルの 0 から 255 が a* と b* の -100 から 100 を 255 等分した値に写り、ちょうど 0 になるサンプルが無いので、濃淡と判定しない。
16-bit でも、65535 等分なので同じである。
この画像を置き換えるときは、濃淡の図版では各画素の灰色の値 g から指定色の成分 `s_k(1 - g)` を、一色の図版では指定色の成分を求める。
その値を、8-bit（元の画像かソフトマスクが 16-bit なら 16-bit）のサンプルの最も近い値に丸め、ちょうど中間の値は偶数に丸めて書く。
この丸めは、DeviceGray、DeviceRGB、DeviceCMYK の画像を置き換えるときと同じである。
ADR はマスクで隠した画素の色を決めていないので、濃淡の図版で濃淡でない色を持ち、マスクで隠した画素は、指定色の成分そのものにするとこの仕様で決めた。
Indexed の画像では、Decode（省いたときは `[0 2^n - 1]`、n はビット深度）で写した索引を最も近い整数に丸め、表の範囲に切り詰める。
DeviceGray のソフトマスク、色キーのマスクと、ImageMask = true の 1-bit の明示マスクを保つ（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
ソフトマスクと明示マスクは、画像と大きさが違ってもよいが、Matte を持つソフトマスクは画像と同じ大きさのものに限る。
マスクの Decode は既定の範囲か逆の範囲を受け入れる。
色キーのマスクと Matte を持つソフトマスクを除き、マスクは元のオブジェクトと参照を変えずに可視画素の判定だけに使う。
ソフトマスクの画素は、Decode で写した値が 0 より大きければ可視とし、明示マスクの画素は、Decode で写した値が 0 であれば可視とする。
画像とマスクは、同じ単位の正方形に引き伸ばして重ねる。
幅 w、高さ h の画像の画素 (i, j)（i は左からの列、j は上からの行）は `[i/w, (i+1)/w) × [j/h, (j+1)/h)` を覆い、幅 mw、高さ mh のマスクの画素 (p, q) は `[p/mw, (p+1)/mw) × [q/mh, (q+1)/mh)` を覆う。
画像の画素は、覆う範囲と面積が 0 より大きく重なるマスクの画素のうち、一つでも可視であれば可視とする。
画像かマスクの Interpolate が true の場合は、補間で隠した画素の色が見えうるので、マスクの大きさに関わらず、すべての画素を可視として判定する。
色キーのマスクは、値の範囲で可視を判定し、Interpolate を見ない。
大きさの違うマスクや Interpolate で可視を判定する画像の置き換えた画像のビット深度は、元の画像とソフトマスクのビット深度で決め、ソフトマスクが 16-bit なら 16-bit で書く。
Matte を持つソフトマスクは、画像とマスクのどちらも Interpolate を省くか false にした場合に扱い、ほかは G08113 とする。
Matte を持つソフトマスクの画像は、PDF の決まりの式 `c = m + (c' - m) / α`（c' は画像の色、m は Matte、α はマスクのサンプルを Decode で 0 から 1 に写した値）で Matte を取り除いた色 c を、色空間の範囲に切り詰めてから判定する。
置き換えた画像は、元の画像の色 c' を、濃淡の図版では灰色の値 g から `s_k(1 - g)` に、一色の図版では指定色の成分に写した色で書く。
Matte も同じ規則で写し、写した Matte を持つ新しいソフトマスクのオブジェクトを画像から参照する。
この写しは一次なので、写した画像から写した Matte を取り除いた色は、切り詰めが起きない画素では、取り除いた色を写した色と一致する。
ADR は、濃淡の図版で写しの対象の色が濃淡でない場合を決めていない。
この仕様では、濃淡の図版で、可視の画素の元の色 c' か Matte が濃淡でない場合は、同じ写しで写せないので G08113 とする。
Indexed の画像の Matte は、Matte が索引の値になり色の式が決まらないので、G08113 とする。
JPEG を含む DCTDecode の画像も、PDF の Decode を適用する前のサンプルへ復号する。
RunLengthDecode の画像は復号してから判定する。
CCITTFaxDecode の画像のうち、マスクを持たず、1-bit の DeviceGray か成分数 1 の ICCBased で、Decode が既定の範囲か逆の範囲のものは、白と黒だけを持つので、復号せずに白黒の濃淡と判定する。
置き換えた画像は元の符号化したデータを保ち、黒と白に指定色と白を割り当てた DeviceCMYK の Indexed の色空間で描く。
ほかの CCITTFaxDecode の画像と、CCITTFaxDecode で符号化したマスクは、復号してから、ほかの画像とマスクと同じ規則で判定する（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
マスクを持つ CCITT の画像は、可視の画素で判定し、置き換えた画像を DeviceCMYK で書く。
復号は、ITU-T T.4 の一次元と二次元の符号化（K が 0 と正）と、ITU-T T.6 の符号化（K が負）を、DecodeParms の K、EndOfLine、EncodedByteAlign、Columns、Rows、EndOfBlock、BlackIs1 に従って読む。
ISO 32000 は、EncodedByteAlign を EOL と併せたときに EOL を行に含めてバイトの境界にそろえるかと、RTC の EOL のあいだの埋め草を読み飛ばすかを決めていない。
この仕様では、多くの PDF の読み手のもとになった xpdf にならい、EOL の前の 0 の埋め草を読み飛ばし、行の後に EOL が無いときだけ次の行をバイトの境界から読む。
RTC の EOL のあいだの埋め草も読み飛ばす。
復号できるのは、1 成分の 1-bit の画像とマスクで、Columns が Width と等しいものに限る。
未知の符号、行の幅を超える連長、行の外の変化点、拡張モード、行の途中で終わるデータ、Height に足りない行は G08113 とし、DamagedRowsBeforeError は読まない。
CCITTFaxDecode の前に使う FlateDecode などは、DCTDecode と同じく展開予算に数え、復号した標本も予算に数える。
DCTDecode と RunLengthDecode の前に使う FlateDecode、ASCIIHexDecode、ASCII85Decode と、対応する predictor は、PDF の取り込みと共有する展開予算に数える。
取り込み時に展開した量に、色変換で見積もる復号量と出力量を加えて 256 MiB を超える変換は拒む。

`sh` で描く関数のシェーディング（ShadingType 1 から 3）は、定義の中の有限の値から色を集める（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
描かれるかに関わらず、FunctionType 0 の表のすべてのサンプルを Decode で写した値、FunctionType 2 の C0 と C1（無ければ 0 と 1）、FunctionType 3 の下の関数の値、Background の色を数える。
出力ごとに同じ位置の値を並べたものを一つの色とし、色空間の範囲への切り詰めをせずに分類する。
1 出力の関数の配列で、関数ごとの値の数が違うものは、同じ位置が決まらず色を集められないので G08113 とする。
値の数が同じでも、値のほかの定義（関数の種類、Domain、Range、N、Size、Order、Encode、Decode、Bounds）がそろわない配列は、下の置き換えられないシェーディングとする。
PostScript の計算機の関数（FunctionType 4）を使うシェーディングは、色の集合を決められないので G08113 とする。
集めた値がすべて濃淡のシェーディングは、すべての定義の値と関数の Range が色空間の範囲の中にあり、灰色の値が一つの出力の値 v の一次式 `g = αv + β` で決まる場合だけ置き換える。
Range を持たない FunctionType 2 は、Domain が `[0, 1]` の中にあり、N が 0 より大きいことも求める。
一次式で決まるのは、DeviceGray と CalGray と、データの色空間が Gray の ICCBased、三つの出力の定義がそろった DeviceRGB と CalRGB と RGB の ICCBased、a* と b* の出力がすべて 0 の Lab とデータの色空間が Lab の ICCBased、C、M、Y の出力がすべて 0 の DeviceCMYK と CMYK の ICCBased である。
RGB の ICCBased は、三つの成分の Range も等しい場合だけを扱う。
CMYK の ICCBased の「出力が 0」は、Range で 0 から 1 に写した値が 0、つまり Range の下端に等しいことである。
データの色空間が Lab の ICCBased の L* は、Range と 0 から 100 の共通部分を色空間の範囲とする。
置き換えでは、関数の種類、N、Domain、Encode、Bounds、Size、BitsPerSample、Order と、サンプルの値そのものを変えず、C0、C1、Decode、Range、Background を、出力 k ごとに `s_k(1 - αv - β)` で写した DeviceCMYK の 4 出力にする。
Range を持たない FunctionType 2 と 3 には、色空間の範囲を写した Range を書く。
写した値は、10 進で有限の桁で終わるときは厳密に書き、終わらないとき（幅が 2 と 5 のほかの素因数を持つ ICCBased の Range）は小数 12 桁に丸める。
写しは v の一次式なので、補間した後の色も元の色を写した色と一致する。
これらを満たさない濃淡のシェーディングを、ほかの色がすべて濃淡の図版で使う場合は G08113 とし、ほかに濃淡でない色があれば多色の図版として元の色を保つ。
一色の図版のシェーディングは、出力が指定色の FunctionType 2 の関数に置き換え、Background も指定色にする。
ただし、関数のシェーディング（ShadingType 1）の関数は 2 入力なので、FunctionType 2 にできない。
そのため、元の関数の定義を保ち、すべての出力を指定色の定数に写す。

メッシュのシェーディング（ShadingType 4 から 7）は、関数を持たなければ、すべての頂点（ShadingType 4 と 5）と、すべてのパッチの四隅（ShadingType 6 と 7）の色を集める（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
色は、標本を Decode の色成分の組（座標の範囲の先頭の 4 つを除いたもの）で写した値であり、関数のシェーディングと同じく、色空間の範囲への切り詰めをせずに分類する。
関数を持つメッシュでは、頂点と四隅の値は関数の入力なので、関数の値を関数のシェーディングと同じ規則で集める。
データは、ShadingType 4 では頂点ごとにバイトの境界から始まり、ほかの種類では区切らずに続くものとして読む。
最後の頂点かパッチの後に残る 8 ビット未満は埋め草とし、それより長い残りや、途中で切れた頂点かパッチは G08113 とする。
BitsPerCoordinate、BitsPerComponent、BitsPerFlag が PDF の許す値でないもの、Decode の長さが座標と色成分の数に合わないもの、VerticesPerRow が 2 未満のもの、フラグが種類の許す値を超えるものも、メッシュを読めないので G08113 とする。
置き換えられるかの条件は関数のシェーディングと同じであり、DeviceRGB などで三つの出力の定義がそろうとは、すべての頂点と四隅で三つの値が等しいことである。
関数を持たないメッシュの濃淡の置き換えでは、各頂点と各四隅の色の成分を、灰色の値を決める出力 v の標本を複製した DeviceCMYK の 4 成分にする。
フラグ、座標、標本の値と BitsPerCoordinate、BitsPerComponent、BitsPerFlag は変えず、データは読むときと同じ詰め方で書き直す。
その 4 成分の Decode は、元の v の Decode を、出力 k ごとに `s_k(1 - αv - β)` で写したものにする。
一色の図版では、同じように複製した 4 成分の Decode を、出力 k ごとに `[s_k, s_k]` にして、すべての頂点と四隅を指定色にする。
関数を持つメッシュは、データを変えず、関数だけを置き換える。

パターンの色空間（`Pattern` と、下の色空間を持つ `[/Pattern 下の色空間]`）の色で塗りか線を描くときは、そのパターンが描く色を集める（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
パターンの名前は、`scn` か `SCN` を実行した内容のリソースで引き、その色を引き継いだ Form の中で描くときも、Form のリソースではなく、このリソースで引く。
色付きのタイリングパターン（PaintType 1）は、パターンの内容を、初期の描画の状態から Form と同じ規則で集め、内容を置き換えたパターンで描く。
色なしのタイリングパターン（PaintType 2）は、`scn` か `SCN` で渡した下の色空間の色を集める。
置き換えでは、色空間を `[/Pattern /DeviceCMYK]` に変え、成分を写した 4 成分を渡し、パターンの内容は変えない。
シェーディングパターンは、シェーディングの規則で集めて置き換え、Matrix などのほかの値を保つ。
シェーディングパターンの ExtGState には、`gs` で選んだ ExtGState と同じ BM、TR、TR2 の検査を当てはめる。
オーバープリントは、その ExtGState を描画の状態に当てはめた後の OPM と、その描き方のオーバープリントで判定する。
置き換えた色付きのタイリングパターンとシェーディングパターンは、新しい名前でリソースに加え、そのパターンで描く演算子（`f`、`S`、`Tj` など）の直前に、新しい名前の `scn` か `SCN` で選び直す。
リソースに無いパターンや、PaintType と色空間の合わないパターン（下の色空間の無い色空間で選んだ PaintType 2 など）は G08113 とする。

PDF 図版の透明の合成は、通常の合成（ExtGState の BM が Normal か Compatible で、TR と TR2 が Identity か Default）の場合だけ扱う。
通常の合成は各色の一次式なので、物体ごとに色を置き換えた結果は、合成した濃淡を置き換えた結果と一致する。
そのため、置き換えた Form の透明グループの合成の色空間（Group の CS）は DeviceCMYK にする。
ほかの合成の方式（BM）や、Identity と Default のほかの転送関数（TR、TR2）を ExtGState で指定した PDF は、G08113 とする（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
BM の配列は、空でなく、要素がすべて Normal か Compatible のときだけ扱う。
Multiply などでは、物体ごとに置き換えてから重ねた色が、重ねた濃淡を置き換えた色と一致しないためである。
転送関数は、描いた後の濃淡を関数で変えるので、置き換えた色が濃淡の規則と一致しない。
線か塗りを描くとき、描画の状態の OPM が 1 で、その描き方のオーバープリントが true の PDF も G08113 とする。
置き換えた DeviceCMYK の色では成分が 0 の版を抜かないので、白の物体が下の物体を隠さなくなるためである。
線のオーバープリントは `gs` の OP が、塗りのオーバープリントは op が設定し、同じ辞書に op が無い OP は両方を設定する。
OPM と OP は別々の `gs` で設定でき、描画の状態は前の `gs` から引き継ぐので、一つの ExtGState ではなく描画の状態で判定する。
文字は、描画モードに応じて、塗りと線のオーバープリントで判定する。
画像を描くときは、塗りのオーバープリントで判定する。
ADR は画像を挙げていないが、PDF で画像を描く演算子は塗りのオーバープリントに従うので、この仕様で塗りと同じ扱いと決めた。
OPM が 0 なら、プロセスカラーの四つの成分をすべて塗るので、オーバープリントは結果を変えない。
字形の中で自分の色を指定する Type 3 フォントの字形（d0 の字形）は、字形の内容（CharProcs）を Form の内容と同じ規則で集め、置き換える（[root ADR 0425](adr/0425-classify-colors-of-imported-pdf-figures.md)）。
文字を描く演算子（`Tj`、`TJ`、`'`、`"`）は、選んだ Type 3 フォントの d0 の字形を、その演算子を描くときの描画の状態で、すべて集める。
ADR は、文字列が示さない字形と、描画モードの扱いを決めていない。
この仕様では、シェーディングの定義の値と同じく、描かれるかに関わらず数えることにし、文字列が示さない d0 の字形も、描画モードが 3 や 7 の文字の d0 の字形も集める。
d0 の字形だけを持つフォントの文字は、文字の塗りと線の色を描かないので、その色を集めない。
d1 の字形を一つでも持つフォントの文字は、d0 の字形の色に加えて、今までどおり描くときの塗りと線の色も集める。
置き換えるときは、d0 の字形の内容を置き換えたフォントの写しを作り、`Tf` で選ぶフォントをその写しに替える。
写しの d1 の字形は、元の内容を参照する。
フォントがリソース（Resources）を持たないときは、フォントを選んだ内容のリソースで字形を読む。
未対応の色空間や画像などにより判定か置換を続けられない PDF も G08113 とする。

色を指定した SVG は、判定か置換ができなければ PDF、HTML、EPUB の対象媒体を G08113 で止める（[root ADR 0407](adr/0407-reject-svg-figures-that-cannot-be-recolored.md)）。
ただし、読めない SVG は G08010、大きさのない SVG は G08137、扱わない要素を持つ SVG は G08011 とし、PDF、HTML、EPUB のどれでも色の指定によらない（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
HTML と EPUB では、読める SVG に動的なコンテンツがあれば、色を指定しないときと同じく G08014 とし、marker の誤りは PDF と同じく G08016、G08017、G08101 とする。
色の変換で出すどのエラーでも、G08113 と同じく対象媒体を止め、すでにある出力を削除する。
色を指定しない SVG の受け入れ範囲は変えない。

```toml
[figures]
color = "accent"

[color.swatches.accent]
cmyk = [0, 80, 60, 0]
```

### 図版のハーフトーン変換

`@figure "image.jpg" alt="濃淡の見本" halftone=press` は、印刷用 PDF で図版を網点に変換する。
`press` は `style.toml` の設定名である。
画面用 PDF、HTML、EPUB は、各媒体で通常使う画像をそのまま使う。 [root ADR 0574](adr/0574-convert-figures-to-halftones.md)

入力は透過の無いグレースケール PNG または JPEG、あるいは四成分の CMYK JPEG とする。
グレースケールは白から黒までを K 版の 0 から 100% に割り当て、CMYK JPEG は Adobe マーカーに従って復号する。
CMYK JPEG に ICC プロファイルがあれば、印刷用 PDF の出力インテントとのバイト単位の一致を求める。
図版は回転と切り抜きの無い矩形として、一ページに収める。
これらの条件に反する入力や配置、およびスウォッチによる図版の着色との併用は G07154 のエラーになる。

```toml
[halftones.press]
dpi = 1200
c = { lpi = 150, angle = 15 }
m = { lpi = 150, angle = 75, origin = ["0.08mm", "-0.04mm"] }
y = { lpi = 150, angle = 0 }
k = { lpi = 150, angle = 45 }
```

CMYK の設定は `c`、`m`、`y`、`k` の四版を持つ。
グレースケールの変換は `k` だけを使う。
`lpi` は 1 インチ当たりの網点列の数を表す正の整数である。
`dpi` は出力画像の解像度で、300 から 2400 までの整数かつ、使う各版の `lpi` の 8 倍以上である。
`angle` は右向きの水平線から時計回りに測る角度であり、度数を 0.001 度単位に偶数丸めして 90 度を法とする値に直す。
`origin = [x, y]` は配置した図版の左上から網点の格子の原点までの距離で、右と下を正とする。
距離は絶対長さで指定し、省略した版の原点は `["0mm", "0mm"]` とする。
上の例では M 版だけを右へ 0.08 mm、上へ 0.04 mm ずらす。

各版を正方格子に変換し、配置寸法に `dpi` を掛けて切り上げた寸法で、補間を無効にした DeviceCMYK 画像として配置する。
画像は 8-bit で、各画素の版ごとの値は 0 または 255 である。
元画像と出力画像は、それぞれ 2²⁴ 画素までとする。
実効解像度の検査には元画像の画素数を使う。

モアレの検査は、同じ元画像の画素で 0% と 100% のあいだのインキ量を持つ版の組み合わせを、二版から四版まで調べる。
網点格子の各軸を両方向および斜めに組み合わせ、各版から一つずつ取った周波数ベクトルの和を求める。
合成周波数が 0 より大きく 10 周期/インチ以下で、該当画素の外接矩形にその方向の繰り返しが 2 周期以上入ると、図版につき G07153（notice）を一件出す。
条件に当たる候補のうち、合成周波数が最小の候補を報告する。
同じ合成周波数なら版数が少ない候補を優先し、同じ版数なら C、M、Y、K の順で並べた版の列を辞書順で比較する。
notice は原稿中の図版の指定箇所を指し、設定名、該当する色版、合成周波数を示す。
版の原点は notice の判定に影響せず、notice が出ても変換を続ける。

### HTML と EPUB の図版の大きさ

HTML と EPUB は、`width` を持つ図版の `<img>` に、`style` の属性で大きさを書く（[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)）。
横組みの本では `width` と `max-width: 100%`、縦組みの本では `height` と `max-height: 100%` を書く。
長さは、`mm`、`pt`、`Q`、`H`、`in` を `pt` に換算し（sp にしてから小数点以下 4 桁まで）、`zw` を `em`、`%` を `%` にする。
`em` は `<figure>` の文字の大きさで解決するので、本文の文字の大きさに当たる。
`%` は `<img>` の包含ブロック（`<figure>`）の幅に対する割合であり、PDF の段の行長とは基準が違う。
HTML と EPUB では回り込ませる図版も回り込ませない図版として置くので、回り込ませる図版にも同じく大きさを書く。
`width` を持たない図版の `<img>` は、`src` と `alt` だけを持つ。
プレーンテキストは図版を描かないので、`width` によって変わらない。

### 回した図版

`@figure` に `rotate=true` を書くと、PDF で図版とキャプションを一緒に 90 度回し、本文を持たない一ページに置く（[golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)）。
回すのは書き手が指定したときだけであり、自動では回さない。
`rotate` の値が `true` でも `false` でもない場合はエラー（G02087）とする。
`rotate=true` と `wrap` を両方書いた場合は、両立しない引数の組のエラー（[G02312](diagnostics/02.md#g02312)）とする（[root ADR 0524](adr/0524-give-a-wrong-spread-value-its-own-code-and-split-g02087.md)）。
`rotate` は意味論 IR の `Figure` の八つめの要素（真偽値）に入る。

- 縦組みでは右に 90 度回し、図版の上の辺をページの右に向ける。横組みでは左に 90 度回し、図版の上の辺をページの左に向ける（JLReq §2.3.2）。ページの奇数と偶数では変えない。
- 回した図版は、回す前の向きで、**枠**と呼ぶ仮の版面の中に組む。枠を回すと、ページの版面（段組みでもすべての段にまたがる版面）にちょうど重なる。枠の行長は、横組みでは版面の高さ、縦組みでは版面の幅である。
- 横組みでは、枠の行はページの下から上へ走り、枠の行の送りはページの左から右へ進む。縦組みでは、枠の行はページの右から左へ走り、枠の行の送りはページの下から上へ進む（[golem-driver ADR 0038](golem-driver/adr/0038-turned-figure-line-progression.md)）。どちらも、本を回して図版の上の辺を上に向けると、本の書字の方向で読める。
- 枠の行送りは本文の行送りとし、枠の行の数は ⌊（枠の行の送りの方向の長さ − 本文の文字の大きさ）÷ 行送り⌋ + 1 とする。
- 枠の中では、本の書字の方向のまま、回さない図版と同じ規則で大きさを決め、キャプションを組む。ただし、段の行長の代わりに枠の行長を使う。`width` は枠の行の方向の長さであり、キャプションは枠の行長で組む。縮めれば G07039 を、キャプションだけで枠の行の数に達すれば G07038 を出し、どちらもメッセージでは「段」を「ページ」とする。
- 画像の行の方向の余りと、画像とキャプションを合わせた矩形の行の送りの方向の余りは、回さない図版と同じく、ページの上で紙の端に近いほうへ寄せる。
- 回した図版に出会ったとき、今のページに何も置いていなければ、そのページに置く。そうでなければ、回した図版を回り込ませない図版の待ちに加え、本文を続ける。次のページを始めるときに、待っている図版を原稿の順に置き、回した図版はそのページを占める。改ページ、改段、段組みの切り替え、`page-break = "recto"` の見出しの前では、待っている図版をすべて置いてから進む。
- 回した図版が待っているあいだの改段（`@column-break`）は、改ページとして扱う（[golem-driver ADR 0039](golem-driver/adr/0039-breaks-around-turned-figures.md)）。回した図版は次のページを占めるので、その後の本文は、さらに次のページの先頭から続く。
- 本文を持たないページに回した図版を置いた直後の改ページは、回した図版のページの次のページへ進むだけであり、白ページを足さない（[golem-driver ADR 0039](golem-driver/adr/0039-breaks-around-turned-figures.md)）。改ページが二つ以上続いても、どれも何もせず、白ページは足さない。白ページが要るときは、`@page-break verso`（回した図版のページの次のページが奇数のとき）か `@page-break recto`（偶数のとき）を書く。
- 回した図版のページには、柱とノンブルをほかのページと同じく置く。脚注は置かず、前のページから続く脚注は次の本文のページに続ける。
- 図番号は原稿の順のままであり、`ref-page` は回した図版を置いたページを指す。キャプションの文字はテキストとして描くので、PDF から文字列を抜き出せる。
- HTML と EPUB は `rotate` を読まず、図版とキャプションを回さずに置く。ページのない媒体では、読み手が本を回すことがないためである。プレーンテキストは図版を描かないので、`rotate` によって変わらない。

### 回り込ませる図版と図版の順

回り込ませる図版は、画像とキャプションを含む矩形に `[figures]` の `wrap-gap` を足した除外領域を作り、その脇の行を除外領域の分だけ短く組む[^line-length]。
脇の行は図版の直後の段落に限り、見出しなどの段落でないブロックが来たら、除外領域の残りを空けたまま、その後から組む。
図版がページの残りに収まらない場合は、脇の行とともに次のページの先頭に送り、前のページの残りは空白にする。
送った先のページで、前のページから続く脚注が末尾を取って図版が収まらなければ、さらに次のページに送る（[golem-layout ADR 0025](golem-layout/adr/0025-need-lines-and-blank-lines-after-figures-sent-on.md)）。
格子の配置では、図版が段に収まるかを、図版の行数と脇の行の数の大きいほうに、脇の行の脚注の行数と、その段にまだ脚注が無ければ区切りの行数を足した和で判定する（[root ADR 0443](adr/0443-count-side-line-notes-when-a-wrapped-figure-fits.md)）。
和が段の残りより大きければ、図版と脇の行をまとめて次の段の先頭に送り、行分割はやり直さない。
図版の前の見出しも、同じ和で図版と離さないかを決める。
そのため、格子の配置で図版と脇の行が別の段に分かれるのは、和が一つの段の行数より大きい場合だけである。
その場合と自由な配置では、脇の行の脚注が段の残りに入らなければ、脚注の入らない脇の行から後を次の段に送り、短く組んだ行長と字下げを変えない（[golem-driver ADR 0005](golem-driver/adr/0005-pdf-wrapped-figures.md)、[ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
自由な配置は、図版の除外矩形だけで収まるかを決め、脇の行の脚注を数えない。
格子の配置では、段落の行と同じく、最後の行の孤立の規則で送る行が一行増えることがある。
送った先の段では、前の段の除外領域の終わりまで空けず、送った脇の行から続けて置く。

図版は、回り込みの有無にかかわらず、原稿の順に段に置く（[golem-layout ADR 0015](golem-layout/adr/0015-figure-order.md)）。
回り込ませない図版が段の残りに収まらない場合は、次の段の先頭に送り、その後の本文を図版の前に詰める。
ただし、分けて置く図版の二つめ以降の部分には、この規則を当てず、本文を詰めない（「[分けて置く図版](#分けて置く図版)」、[root ADR 0623](adr/0623-keep-the-parts-of-a-split-figure-together.md)）。
図版の前に詰める本文は、原稿で図版の後にある最初の見出しの前までとし、見出しの階層は問わない（[root ADR 0652](adr/0652-do-not-pull-headings-before-deferred-figures.md)）。
見出しに達したら、今の段の残りを空白のまま閉じ、待っている図版をすべて置いてから、見出しを置く。
図版が前の節で参照されたまま、次の節の中に置かれないようにするためである。
送った図版が待っているあいだは、後の図版も、収まるかどうかにかかわらず、待っている図版の後に送る。
待っている図版があるときの回り込ませる図版は、待っている図版をすべて置いた後の段に、脇の行とともに置き、今の段の残りは空白にする。
待っていた図版は、次の段の先頭に原稿の順に並べ、その後に本文が続く。
待っている図版の数に上限はない。

送った図版が待っているあいだに書いた図版と、何もないページに置けずに待つ回した図版を、**待つ図版**と呼ぶ。
待つ図版は、直前の `@need-lines` と行アキを受け取らない。
`@need-lines` と行アキは、流れで次に来る、待つ図版でないブロックに当てる（[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md)）。
待つ図版かどうかは、ためた改ページの印を適用した後で判定する。
そのため、改ページで待っていた図版が置かれれば、その後の図版は待たない。

回り込ませる図版の誤りは、次のように報告する。
脇の行の長さが本文の文字の大きさの 8 字分に満たない場合は、エラー（G07022）とする。
除外領域が一ページの行数を超える場合は、エラー（G07023）とする。
`width` が読めない場合は、評価の G02133 であり、G07022 ではない（[docs/adr/0190](adr/0190-non-wrapping-figure-width.md)）。
脇の段落で、脇の行の長さから字下げを引いた値が 0 以下になる行があれば、その段落を指すエラー（G07028）とする（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。
リストの項目の段落も、G07028 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

### 輪郭に沿う回り込み

回り込ませる図版の `@figure` に `outline=<名前>` を書くと、脇の行は、矩形ではなく、`style.toml` の `[outlines.<名前>]` の輪郭に沿って短くなる（[root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md)）。
輪郭は、名前を付けた閉じたパスであり、「パスの記法」の節の書き方の文字列を `path` のキーに書く。
座標は単位を書かない数で、画像の固有の座標で書く。
ラスター画像ではピクセル、SVG では `viewBox` の単位、PDF の図版では置くページ（`page`、既定は最初のページ）の、ページの `/Rotate` を当てた後の大きさの pt である。
原点は画像の左上で、y を下へ取る。
SVG の輪郭は、図版の描画と同じ `viewBox` の変換（`preserveAspectRatio` を含む）で画像の座標に移す。
輪郭は、画像を置く大きさに合わせて、縦と横をそれぞれ画像と同じ比で拡大か縮小し、画像の矩形の外に出る部分は切り取る。
塗りの規則は非ゼロの回転数である。

```toml
[outlines.round]
path = "M 200 100 C 200 155.2 155.2 200 100 200 C 44.8 200 0 155.2 0 100 C 0 44.8 44.8 0 100 0 C 155.2 0 200 44.8 200 100 Z"
```

輪郭を書いた図版の除外領域は、置いた輪郭と、キャプションの矩形（画像と同じ幅で、画像の後の格子の行から、キャプションの終わりまで）の和である。
除外領域の行の送りの方向の範囲（格子の行の数）と、脇の行になる行は、矩形の図版と同じである。
脇の行は、行ごとに次のように短くする。

1. 行の帯は、行の文字の仮想ボディの範囲（文字の大きさの高さ）とする。格子に揃える版面では格子の行の始まりから、`alignment = "free"` の版面では段落の行送りで決まる行の中の仮想ボディの始まりからである。
2. 帯を行の送りの方向の前後に `wrap-gap` ずつ広げ、広げた帯と除外領域が重なる部分の、本文の側の端を求める。端は、帯の中にある頂点と、帯の辺と輪郭の交点と、画像の矩形の辺から、有理数で求める（`Golem.Geometry.Polygon.reachInIndex`）。
3. 端から `wrap-gap` 離れた位置を、`sp` に切り上げ、その行の本文の始まり（`wrap=start`）か終わり（`wrap=end`）とする。
4. 広げた帯が除外領域と重ならない行は、本文幅のまま組む。

行ごとに本文を置く区間は一つであり、輪郭のくぼみや穴の中には本文を置かない。
演算はすべて有理数で行い、浮動小数点を使わない。
`outline` の無い図版の除外領域は、どの帯でも端が画像の幅であり、脇の行の長さはこの節の前と同じである。
脇の行の長さが 8 字分に満たないかの検査（G07022）は、格子の各行の帯のうち、最も短くなる行で行う。

輪郭の誤りは、次のように報告する。

| 箇所 | コード | 重大度 |
| --- | --- | --- |
| `[outlines.<名前>]` の `path` が無い、読めない、空である、閉じていない部分パスがある | G03300 | エラー |
| `outline` の名前の輪郭が `style.toml` に無い | G02285 | エラー |
| `wrap` の無い `@figure` に `outline` を書いた | G02286 | 警告 |

G02285 と G02286 は、書いた `@figure` の一つごとに出す。
`wrap` の無い図版でも輪郭の名前を調べるので、G02285 と G02286 は一つの図版に両方出ることがある（[root ADR 0517](adr/0517-check-every-figure-argument-independently.md)）。
G02285 の図版と、読めない輪郭を指す図版は、矩形の除外領域で組む。
`wrap` の無い図版の `outline` は使わない。
意味論 IR の `figure` は、輪郭の名前を省ける十番目の欄 `outline` に持つ。
プラグインが返す図版は `outline` を省いてよく、省いた図版は輪郭を持たない。
Emet の `Figure` の型は `outline` の欄を持たず、フィルタを通った図版は輪郭の名前を保つ。
`outline` を足しても、ABI のバージョンは上げていない（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。
HTML と EPUB の図版は回り込まないので、`outline` を読まない。

## 表

表の記法は言語仕様に定める。
HTML と EPUB は表を `<table>` として出力し、罫線と、列の幅の指定のない表の列の幅は、読者側のエンジンに任せる。
ただし、表のスタイルを書いた本の罫線は、「表のスタイル」の節の CSS で書く。

### 表の属性

表には、キャプション（`@caption`）、表番号を外す `@nonumber`、列の幅（`@column-widths`）（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）と、罫の表のスタイル（`@style`、[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)）を付けられる。
これらの属性は、`|` の表と `@table` のどちらにも同じく付く。
改行の様式でも、属性は直後の表の全体に付く。
意味論 IR の表は、列の揃え、列の幅、キャプション、`nonumber`、セルの段落スタイル（null は組み込みの `table`）、見出しの行、本体の行と、表のスタイルの名前 `tableStyleName`（null は `[tables]` の `table-style`、[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）を持つ。
ホストの側では、区切りの行を持つか（`tableRuleRow`）も持つ。
`|` の表から作った表だけが区切りの行を持ち、プラグインとの CBOR と Emet の表には書かない（[root ADR 0637](adr/0637-number-table-rows-in-diagnostics-as-written.md)）。
Emet のフィルタが入力から持ち越した表と、`Block.inherit` で入力の表の隠れた欄を引き継いだ表は、表のスタイルの名前とともに区切りの行を持つかも保つ。
Emet が新しく作った表は、区切りの行を持たない（[root ADR 0695](adr/0695-preserve-the-source-rule-row-through-emet.md)）。
表番号の数え方と参照は「目次と文書構造の参照」の節に、`[tables]` の設定は「style.toml」の節に書く。

- `@column-widths` は、列の幅を左の列から順に並べる。値は `auto`、寸法（`mm`、`pt`、`Q`、`H`、`in`、`zw`）、割合（`%`）であり、数の書き方は図版の `width` と同じである（[ADR 0190](adr/0190-non-wrapping-figure-width.md)）。値を一つだけ書けば、すべての列に当てる。
  - `auto`、寸法、割合のどれとしても読めない値は G02135、0 の幅は G02177、式で書いた値は G02116 を値ごとに出し、その `@column-widths` を捨てる。
  - 値の数が一つでも列の数でもなければ、`@column-widths` の行に G02136 を出して捨てる。
  - 表でないブロックへの `@column-widths` は G02013 である。
  - `@frame` の本体の段落への `@style` は G02013 である（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)）。
- `zw` はセルの段落スタイルの文字の大きさを一字とし、`%` は行長から列の間隔の和を引いた幅（列が分け合う幅）に対する割合とする。
- `@style` に定義されていない段落スタイルを書くと G02047 とし、表は `table` で組む。`@style table` は書かないのと同じである。
- HTML と EPUB では、属性を次のように書く。
  - キャプションのある表は、`<table>` の最初の子に `<caption>` を置き、表番号を `<span class="number">` に入れ、区切りとキャプションを続ける。`caption-position = "below"` では、`style.css` に `table > caption { caption-side: bottom; }` を書く。
  - 列の幅の指定のある表は、`<colgroup>` に列ごとの `<col>` を置き、`auto` でない列に `style="width: ..."` を書く。`zw` は `em` に、寸法は図版の `width` と同じく `pt` に、`%` は `%` にする。HTML の `%` は表の幅に対する割合なので、PDF の列が分け合う幅とは基準が違う。
  - `table` でない段落スタイルを当てた表は、`<table>` に `ps-名前` の class を付ける。
- プレーンテキストでは、キャプションのある表に、表番号と区切りとキャプションの一行を書く。`caption-position` が `"above"` なら行の前に、`"below"` なら行の後に書く。

### セルの結合とセルの中の改行

表のセルは、隣のセルと結合して一つの領域にできる（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
セルの中身が、前後の空白を除いてインラインのコマンド `[join-left]` か `[join-up]` だけのとき、そのセルを結合されるセルと呼ぶ。
`[join-left]` のセルは左（行の始まりの側）のセルと、`[join-up]` のセルは上（前の行）のセルと、一つの領域になる。
領域の中身は、領域の左上のセル（起点のセル）の中身である。
結合されるセルも一つのセルとして数えるので、どの行も同じ数のセルを持つ。

領域は長方形でなければならない。
原稿の `|` の表が次のどれかに当たれば、表ごとに G02185 を一つ出し、その表の結合をすべて捨てて、結合されるセルを空のセルとして組む。

- 最初の列に `[join-left]` がある。
- 見出しの行か、本体の最初の行に `[join-up]` がある。見出しの行と本体をまたいで結合しない。
- 結合で作った領域が長方形にならない（L 字の形、二つの領域の重なりなど）。

`[join-left]` と `[join-up]` を表のセルの外に書くか、セルの中でほかの中身（空白を除く）と一緒に書くと、G02184 とし、そのコマンドを捨てる。
`@table` のファイルのセルは結合できない。

インラインのコマンド `[br]` は、表のセルの中で行を改める。
`[br]` を書けるのは、表のセル（見出しの行のセルを含む）の最上位のインラインだけである。
セルの外か、セルの中の入れ子のインライン（`[lang en: a[br]b]`、ルビの中など）に書けば G02186 とし、`[br]` を捨てる。
セルの始まりか終わりの `[br]` と、続けて書いた `[br]` の二つ目以降は、中身のない行を作る。
段落の強制改行と同じく、その `[br]` に G02057 を出して捨てる。
空白だけの行も、中身のない行として数える。

意味論 IR では、`[br]` を段落の強制改行と同じ `LineBreak` にし、結合されるセルを、結合の印 `JoinLeft` か `JoinUp` だけをインラインに持つセルにする。
意味論 IR の検査は、表のセルのインラインを段落の最上位と同じ規則で検査するので、セルの最上位の `LineBreak` を受け付ける。
結合の印は、表のセルのインラインがその印一つだけのときに受け付け、ほかの位置では `結合の印は表のセルのただ一つの中身にだけ置けます` とする。
領域が上の三つの条件のどれかに当たる表は、`表の結合の領域が長方形ではありません` とする。
そのため、Emet の関数とプラグインも、`Inline.JoinLeft`、`Inline.JoinUp`、`Inline.LineBreak` で結合と改行を持つ表を返せる。
返した表がこの検査に通らなければ、ほかの意味論 IR の誤りと同じく、関数では E06104、プラグインでは G06009 とし、出力を使わない。
CBOR では、`JoinLeft` をタグ 50、`JoinUp` をタグ 51 の、位置だけを持つインラインにする。
意味論 IR の型は変わるが、9 はまだどのリリースにも含まれていないので、ABI のバージョンは 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

HTML、EPUB、プレーンテキスト、Markdown では、結合とセルの中の改行を次のように書く。

- HTML と EPUB では、起点のセルに `colspan` と `rowspan`（2 以上のときだけ）を書き、結合されるセルを出力しない。セルの中の改行は `<br/>` にする。
- プレーンテキストでは、起点のセルに中身を書き、結合されるセルを空のセルにする。セルをタブでつなぐ一行の形を保つため、セルの中の改行は空白（U+0020）一つにする。
- Markdown の出力の GFM の表には結合が無いので、結合されるセルを空のセルにする。セルの中の改行は、ほかのセルと同じく `<br>` にする。

PDF での組み方は「PDF の表」の節に書く。

### 表のスタイル

表のスタイルは、表の罫をまとめて決める（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
`style.toml` の `[table-styles.名前]` で定義し、表の前の `@style 名前` か `[tables]` の `table-style` で表に当てる。
名前はスタイルの名前と同じ形とし、違えば G03146 である。

表のスタイルは、次の七つの罫を持つ。
値は、線のスタイルの名前（`[line-styles]`、「パスと線のスタイル」の節）、線のスタイルの形の表（`weight`、`color`、`style`、`dash`、`gap`）、`false`（引かない）のどれかである。
表に線のスタイルのほかのキーを書けば G03136、`true` などのほかの値を書けば G03006、名前が `[line-styles]` に無ければ G03311、表の `color` のスウォッチが無ければ G03013 とする。
七つのほかのキーも G03136 である。

| キー | 罫の位置 | 組み込みの `default` の値 |
| --- | --- | --- |
| `frame-before` | 表の部分の始まり（横組みの上、縦組みの右） | `weight = "0.6pt"` の実線 |
| `frame-after` | 表の部分の終わり（横組みの下、縦組みの左） | `weight = "0.6pt"` の実線 |
| `frame-start` | 表の行の始まりの側の縁（横組みの左、縦組みの上） | `false` |
| `frame-end` | 表の行の終わりの側の縁（横組みの右、縦組みの下） | `false` |
| `header` | 見出しの行と本体の行のあいだ | `weight = "0.3pt"` の実線 |
| `rows` | 本体の行と行のあいだ | `false` |
| `columns` | 列と列のあいだ | `false` |

組み込みの表のスタイル `default` は、上の表の値を持ち、表のスタイルを書かない本の表の罫は、この値である。
`[table-styles.default]` を書けば、書いたキーだけを上書きする。
ほかの表のスタイルで書かなかったキーは、上書きした後の `default` の値を受け継ぐ。
受け継ぐ単位は罫のキーの一つずつであり、罫の表を書けばその罫は書いた表で置き換わり、罫の表の中で書かなかったキーは罫線の指定の既定（`weight` は `"0.3pt"`、`style` は `"solid"`）をとる。
たとえば、`frame-before = { color = "red" }` の罫の太さは 0.3pt である。

```toml
[tables]
table-style = "grid"

[table-styles.grid]
frame-start = { }
frame-end = { }
rows = { }
columns = { }
```

罫の帯の前の側（多重線の比の順の始まり）は、罫ごとに次のとおりであり、パスの進む向きによらない。

- `frame-before`、`frame-after`、`frame-start`、`frame-end`：表の外側。
- `header`、`rows`：罫線の指定のとおり（横組みの上、縦組みの右）。
- `columns`：表の行の始まりの側（横組みの左、縦組みの上）。

表に当てる `@style` は、表のスタイルの名前を一つ取る（[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)）。
`|` の表と組み込みの `@table` に同じく当てられる。
原稿で書いた表のセルには、段落スタイル `table` を使う（[root ADR 0573](adr/0573-switch-style-and-index-syntax-on-main-before-v1.md)）。

- 名前が組み込みの `default` でも `[table-styles]` のキーでもなければ、その表ごとに G02318 を出し、`[tables]` の `table-style` で組む。
- 引数が名前一つでなければ G02319 を出し、`[tables]` の `table-style` で組む。
- 同じ表に組み込みの `@style` を複数書くと、二つ目からの一つごとに G02012 を出し、最後を使う。

`.emet` の関数とプラグインのブロックコマンドが表一つだけを返すときも、その呼び出しの前の `@style` は、その表に当たる（[root ADR 0635](adr/0635-apply-table-styles-to-tables-from-block-commands.md)、「`@style` の本体」の節）。
その表が表のスタイルの名前を持っていても、`@style` の名前が定義されていれば、`@style` の名前で組む。
`@style` の名前が定義されていなければ、`@style` の行に G02318 を出す。
このときは上の箇条書きと違い、表は出力が持っていた名前で組み、出力に名前が無ければ `[tables]` の `table-style` で組む。

`golem migrate` の規則 `table-style-0542` は、組み込みの旧 `@table-style` が表一つに付く箇所を `@style` に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
同じ表に `@style` もあれば、移行先を決められないので、エラー（G03333）を出す（[root ADR 0691](adr/0691-stop-migration-when-a-legacy-form-has-no-mapping.md)）。
`@style` の無い表に `@table-style` が二つ以上あれば、その表を書き換えず、エラー（G03336）を出す。
旧 `@style` でセルの段落スタイルを選んだ表は、表ごとに書体と大きさを確かめ、共通にする値を `[paragraph-styles.table]` に書く。
同じ名前で表のスタイルを定義しても、旧指定で決めた書体や大きさは引き継がれない。
この規則は実装を含む開発版から有効であり、配布版には v1.0.0 で初めて入る。

意味論 IR の表は、欄 `tableStyleName` に表のスタイルの名前を持つ（「意味論 IR」の節）。
プラグインが返す表は欄を省いてよく、省いた表は `[tables]` の `table-style` で組む。
Emet の表の型には欄が無く、フィルタを通った表は名前を保つ。
プラグインが返した表の名前が無ければ、その表ごとに G02318 とし、名前を外して `[tables]` の `table-style` で組む。
図版の `outline` と同じく、プラグインの ABI のバージョンは上げない（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

HTML と EPUB では、表のスタイルを次のように書く。

- `default` でない表のスタイルで組む表は、`<table>` に `table-style-名前` の class を付ける。セルの段落スタイルの `ps-名前` の class があれば、その後に付ける。
- `style.css` に、表が使う表のスタイルごとに、罫を CSS の論理のプロパティで書く。表の始まりと終わりは `table.table-style-名前` の `border-block-start` と `border-block-end`、行の縁は `border-inline-start` と `border-inline-end`、見出しの下は `> thead > tr > th` の `border-block-end`、本体の行のあいだは `> tbody > tr + tr > td` の `border-block-start`、列のあいだは `th + th` と `td + td` の `border-inline-start` であり、表には `border-collapse: collapse` を書く。引かない罫は `none` である。縦組みでも、表の書字の方向に合わせて同じ罫になる。
- `[table-styles.default]` を書いた本では、同じ規則を `table` のセレクタで書く。
- 線の種類は、`solid` を `solid`、`dashed` を `dashed`、`dotted` と `japanese-dots` を `dotted`、多重線と三重線を `double`、`wavy` を `solid` に写す。太さは `pt`、色はスウォッチの RGB で書き、色の無い罫は文字の色になる。多重線の比と波線は PDF と同じにならない。
- 表のスタイルの class だけを持つ表のセルには、組み込みの `table` の書体と大きさを、`table[class^="table-style-"] th, table[class^="table-style-"] td` の CSS で当てる。
- `[table-styles]` も `@style` も `[tables]` の `table-style` も書かない本の HTML と EPUB は、表のスタイルの前と同じである。

LSP は、表の前の `@style` の引数と `[tables]` の `table-style` の値で、`default` と `[table-styles]` のキーを補完する。

### 表のファイル

`@table` は、CSV（RFC 4180）か TSV（IANA の `text/tab-separated-values`）のファイルから表を作る（[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)）。
表のファイルのパスは、`@figure` と `@listing` と同じく、最初の位置引数に語か文字列で書く（[ADR 0184](adr/0184-table-positional-path.md)）。
`src=` だけで書いた場合は、その引数に G02252 を出して表のファイルを読まない（[ADR 0343](adr/0343-revise-retire-table-src.md)）。
パスがなければ G02034 とする。
パスが二つ以上あるとき（位置引数が二つ以上か、位置引数と `src=` の両方）は、どちらが正しいかを処理系は知らない。
そのため、コマンドの行に G02130 を出して、表を組まない。
ビルドが読むファイルを集める `assetRefs` は、パスが一つだけの有効な `@table` の位置引数を集める。

形式は、`format` のキーワード引数（`csv` か `tsv`）があればその値で、なければパスの拡張子で決める。
拡張子が `.tsv`（大文字と小文字を区別しない）なら TSV、それ以外は CSV とする。
TSV は、LF か CRLF で行を、タブでセルを区切る。
TSV の引用符とバックスラッシュは、書いたままの文字とする。
ファイルの末尾の行の終わりを一つだけ捨て、途中の空の行は一つの空のセルを持つ行とする。
TSV の空のセルは、原稿の `|` の表と同じくインラインを持たないセルになる。
CSV は引用符の中の改行（LF か CRLF）をセルの中の改行として残し、空の行を捨てる。
セルの中の改行は、意味論 IR の `LineBreak` にする（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
セルの始まりと終わりの改行は捨て、続く改行は一つにまとめる。
データのファイルは原稿ではないので、この捨てとまとめには diagnostic を出さない。
単独の CR は G02082 である。
どちらも一行目を見出しの行とし、セルの中身は地の文として扱う。

`align` のキーワード引数は、列の揃えを `left`、`center`、`right`、`default` のカンマ区切りで並べ、一つだけ書けばすべての列に当てる。
揃えは意味論 IR の表の揃えに入り、原稿の `|` の表の揃えと同じ経路で、すべての出力に届く。

`cells` のキーワード引数は、セルの読み方を決める引数として予約してあり、`text`（地の文として読む）だけを受け付ける。
`cells=markup` は、セルをインラインの記法として読む値に名前だけを決めたものであり、エラー（G02084）とする。

セルの `Text` の位置は、`@table` のコマンド全体である。
表のファイルの中の位置は、読み込みと表の形の diagnostics にだけ使う。
読み込みは先頭の BOM と CRLF を受け付ける。
`golem fmt` は、先頭の BOM を取り除き、CRLF と単独の CR を LF に直せる（[ADR 0186](adr/0186-fmt-table-files.md)、「fmt」の節）。

### 表のファイルの上限

表のファイルには、次の三つの上限がある（[docs/adr/0043](adr/0043-table-file-size-limits.md)）。
上限は設定で変えられない。

- ファイルの大きさは 16 MiB（2^24 バイト、BOM を含む）以下とする。
- 行の数は、見出しの行を含めて 10,000 以下とする。行の数は表の行の数であり、TSV では末尾の行の終わりを捨てた後の行を、CSV では捨てる空の行を除いたレコードを数える。
- 1 行のセルの数は 256 以下とする。

どれかを超えれば、dev と prod のどちらでもエラー（G02088）とし、表を作らない。
G02088 の位置は `@table` のブロックとする。
メッセージは、パスと、超えた上限と、その値（大きさのバイト数か、超えた行が何行目か）を述べる。

大きさは、ファイルを読む前に調べる。
超えていれば、ファイルの中身を表のために読まない（同じファイルを `@listing` も参照するときは、`@listing` のために読む）。
エディタで開いている表のファイルは、エディタの持つテキストの UTF-8 のバイト数を大きさとする。
行の数とセルの数は読みながら数え、超えた時点で止めて残りを読まない。

上限の中のファイルを読むときのメモリも抑える。
CSV と TSV の読み手は、ファイルを `Text` のまま読み、`String` を作らない。
一つの表の読み込みの割り当ては、ファイルの大きさの 16 倍以下とする。

### PDF の表

PDF では、表を行の格子の上に組む（[golem-driver ADR 0008](golem-driver/adr/0008-pdf-tables.md)）。

- セルの中身は、セルの段落スタイルの役割と大きさ（ts）で組む（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
  - 版面の文字の大きさを fs、行送りを p とすると、セルの行の送りは round(p × ts ÷ fs) である。
  - 表の行は、その行で最も行数の多いセルの行の全体を収める、最も少ない数の格子の行を占める（キャプションと同じ求め方）。セルの行は、表の行の最初の格子の行の先頭にそろえて置く。
  - ts = fs なら、セルの一行が格子の一行になり、表の行の高さはその行で最も行数の多いセルの行数になる。
- 列の幅は、セルの最小の幅と自然な幅から決める。最小の幅は、改行できる位置のあいだの最も広い部分の幅である（本文の中のコードの改行の印を描く位置で終わる部分は、印の幅を含む。[ADR 0255](adr/0255-record-what-implementations-decided-on-2026-11-09.md)）。自然な幅は、一行に組んだ幅である。列の間隔は ts の一字分とする。
  - 自然な幅の合計が収まれば、その幅で組む。
  - 収まらなければ、短い列から自然な幅を満たして配る（[golem-driver ADR 0037](golem-driver/adr/0037-table-column-widths.md)）。各列の幅を、上限 C を最小の幅以上、自然な幅以下に収めた値とし、合計が使える幅に収まる最大の整数の C（sp）を二分探索で求める。残りは、水位にある列（最小の幅が C 以下で、自然な幅が C より広い列）に、行の始まりの側の列から 1sp ずつ配る（[ADR 0295](adr/0295-column-widths-of-tables-by-exhaustive-small-inputs.md)）。最小の幅のために C より広い列は、残りを受け取らない。そのため、使える幅が広がって狭くなる列はない。自然な幅が C 以下の短い列は折り返さず、折り返しは長い列に集まる。
  - 最小の幅の合計が収まらない場合は、エラー（G07041）とする。
  - 表の幅が行長より短い場合は、行の始まりの側に寄せる。
  - 表のスタイルの `frame-start` か `frame-end` を引く表では、使える幅（行長）から、列の間隔の半分を、引く縁ごとに引く（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。`frame-start` を引く表の最初の列は、行の始まりから列の間隔の半分だけ後ろから始める。どちらも引かない表の列の幅と位置は変わらない。
- `@column-widths` を書いた表では、列が分け合う幅を W（行長 − 列の間隔の和。`frame-start` と `frame-end` を引く表では、さらに上の半分ずつを引く）として、`auto` でない列の幅を sp で求める。`zw` は ts に、`%` は W に掛け、どちらも sp の未満を切り捨てる。指定した幅は、自然な幅より広くても狭くてもそのまま使い、指定した列に残りを配らない。
  - 指定した幅の和が W を超えれば G07114 とし、表を組まない。
  - 指定した幅がその列のセルの最小の幅より狭い列があれば、列ごとに G07115 とし、表を組まない。
  - `auto` の列は、W から指定した幅の和を引いた残りを使える幅として、上の求め方で決める。最小の幅の和が残りに収まらなければ G07041 とする（G07114 か G07115 の出た表には出さない）。
- 結合したセルの領域（「セルの結合とセルの中の改行」の節）は、次のように組む（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。縦組みの表では、行と列を縦組みの表の向きに読み替える。
  - 領域の幅は、領域の列の幅と、そのあいだの列の間隔の和である。領域の中身は、この幅で改行して組む。
  - 列の幅を決めるとき、二つ以上の列にまたがる領域の最小の幅と自然な幅は、列ごとの幅に数えない。一つの列の中で二つ以上の行にまたがる領域は、その列の幅に数える。
  - 列の幅を決めた後、二つ以上の列にまたがる領域を、またがる列の数の少ない順、同じなら起点のセルの行の順、列の順に一つずつ見る。領域の最小の幅が領域の幅より広ければ、差を領域の `auto` の列に等しく足し、割り切れない残りは行の始まりの側の列から 1sp ずつ配る。
  - 領域に `auto` の列が無く、最小の幅が収まらなければ、領域ごとにエラー（G07163）とし、表を組まない。足した後の列の幅の和が使える幅を超えれば、エラー（G07041）とし、表を組まない。
  - 二つ以上の行にまたがる領域は、最初の行の高さに数えない。領域の中身は、領域の最初の行の最初の格子の行の先頭にそろえて置く。中身の行が領域の行の格子の行に収まらなければ、領域の最後の行の格子の行を増やす。
  - 罫の位置は、結合を決めた後の列の幅と行の高さの格子で決め、領域の内側には罫を引かない。列にまたがる領域の行では、その内側の `columns` の罫を、その格子の行の分だけ省く。残る罫の各部分は、その部分の最初の行の前の行の終わりの罫の中心（表の部分の始まりでは、省かない罫と同じ端）から、最後の行の終わりの罫の中心（表の部分の終わりでは、省かない罫と同じ端）まで引く。行にまたがる領域の内側の `rows` の罫は、領域の最初の列の前の `columns` の罫の中心から、最後の列の後の `columns` の罫の中心までを省く（行の始まりか終わりの列では、罫の端までを省く）。
  - 行にまたがる領域の中では、段とページを分けない。見出しの行と領域の行の高さの和が空の段に収まらなければ、エラー（G07042）とし、メッセージの行の番号は領域の最初の行とする。
- セルの中の改行（`LineBreak`）は、段落の強制改行と同じく、前の行をフィルのグルーで行末を空けて組む。セルの自然な幅は、改行のあいだで最も広い行の幅である（[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
- セルの段落では、最後の二つの和文の字（欧文の語、ルビ、縦中横、注の印でない一字の箱）のあいだで改行しない（[golem-driver ADR 0037](golem-driver/adr/0037-table-column-widths.md)）。そのため、あいだの罰点を無限の罰点に替え、アキのグルーの前に無限の罰点を置く。列の最小の幅は、最後の二字を一つの区間として数える。この規則は本文の段落には当てない。
- セルではぶら下げ組と突き出しを使わない。揃えは、セルの各行の内容の幅と列の幅の差で決め、両端揃えの行には適用しない。
- 罫は、表のスタイル（「表のスタイル」の節）の罫を引く（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。表のスタイルを書かない本では、組み込みの `default` のとおり、表の始まりと終わりに 0.6pt、見出しの行の下に 0.3pt の横の罫だけを引く（[golem-driver ADR 0031](golem-driver/adr/0031-table-spacing-and-rules.md)）。横の罫（`frame-before`、`frame-after`、`header`、`rows`）は、表の字面の外に、すき間 `c` を空けて引く。
  - 字面は、基準線の上の高さ `a` と下の深さ `d` で表し、`a` と `d` は ts のグリフから求める。横組みでは、表のセルに描くグリフの字面の範囲から `a` と `d` を求める（字面を持つグリフがなければ、`a` は文字の大きさの 0.88 倍、`d` はその残り）。縦組みでは、`a` と `d` を文字の大きさの半分ずつとする。
  - `c` は `max 0 ((p − a − d) div 2)`（`p` は行送り）である。
  - 表の始まりの罫の中心は、表の最初の行の基準線（縦組みでは行の中心線）から `a + c` 前にある。見出しの行の下の罫と表の終わりの罫の中心は、それぞれの行の基準線から `d + c` 後にある。縦組みでは、どの罫も、隣り合う格子の行の字面の枠のあいだの空きの中央になる。
  - `rows` は、各本体の行の終わりの罫として、見出しの行の下の罫と同じ位置の規則で置く。複数の格子の行を占める本体の行では、その行の最後の格子の行の基準線から測る。表の部分の最後の本体の行には、`rows` を引かず、`frame-after` だけを引く。
  - 縦の罫（`frame-start`、`frame-end`、`columns`）の帯の中心は、列の間隔の中央に置く。`columns` は隣り合う列のあいだごとに一本、`frame-start` は最初の列の始まりから列の間隔の半分だけ前（行長の始まりの端）、`frame-end` は最後の列の終わりから列の間隔の半分だけ後ろに置く。どちらの縁の帯も、行長の外へ太さの半分はみ出してよい。
  - 縦の罫は、その表の部分の `frame-before` の帯の中心から `frame-after` の帯の中心まで引く。`frame-before` か `frame-after` が `false` なら、その側では、最初か最後の行の字面の外にすき間 `c` を空けた位置（引くときの帯の中心と同じ位置）まで引く。
  - 横の罫は、引く `frame-start` と `frame-end` の外側の縁まで伸ばす。引かない側では、今までと同じく表の幅の端まで引く。
  - 線の種類の描き方は罫線の指定のとおりであり、多重線の比の順は「表のスタイル」の節の罫の前の側から並べる。罫の交わる位置では、縦の罫を先に、横の罫を後に描く。罫は golem preflight の細すぎる線（G09018）と総インキ量（G09015）の検査の対象である。
- 表の前と後に、格子の一行の空きを置く（[golem-driver ADR 0031](golem-driver/adr/0031-table-spacing-and-rules.md)）。ただし、段の最初の行から始まる表と、見出しの直後の表には、前の空きを置かない。段の最後の行で終わる表には後の空きを置かず、次の段の先頭にも持ち越さない。表が二つ続く場合、あいだの空きは一行である。
- キャプションは、`[tables]` の `caption-position` の側（`"above"` は表の上、縦組みでは右。`"below"` は表の下、縦組みでは左）に置く（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。表番号、区切り、キャプションは、段落スタイル `caption` の見た目と段の行長で、段の行の始まりからそろえて組む。行の送りと格子の行の占め方は、コードブロックのキャプションと同じである。
  - `"above"` では、表の前の空きをキャプションの前に置き、表の始まりの罫をキャプションと見出しの行のあいだに引く。
  - `"below"` では、表の終わりの罫を本体の最後の行とキャプションのあいだに引き、表の後の空きをキャプションの後に置く。
- `keep-parts = "column"`（既定）では、キャプションはそれに接する行と同じ段に置く。ページをまたいだ先では見出しの行を繰り返し、キャプションは繰り返さない。
  - `"above"` では、キャプション、見出しの行、本体の最初の行を同じ段に置き、収まらない位置からは表をキャプションごと次の段に送る。
  - `"below"` では、本体の最後の行とキャプションを同じ段に置く。収まらなければ本体の最後の行の前で段を改め、次の段に、繰り返す見出しの行、本体の最後の行、キャプションを置く。
  - キャプションとそれに接する行（`"above"` ではキャプション、見出しの行、本体の最初の行、`"below"` では見出しの行、本体の最後の行、キャプション）が空の段に収まらない場合は、エラー（G07116）とし、表を組まない。キャプションの行を加えなくても収まらない行は、G07116 ではなく G07042 とする。
- `keep-parts = "page"` と `"spread"` では、キャプションと接する行を、選んだ単位に保つ。保持組が空の単位にも収まらない場合は通常の分割位置を使い、G07133 の notice を一度出す。キャプション単体が空の段にも入らなければ G07116 とする。図版と異なり、表のキャプションを表の行と別の段へ置けるが、キャプション自身の内部に新しい分割位置は加えない（「表、リスト、図版、定義リストのまとまり」の節）。
- 見出しの行のすべてのセルが空白のほかに中身を持たない場合、PDF ではその表を見出しの行のない表として組む。見出しの行の格子の行を取らず、見出しの行の下の罫を引かず、ページをまたいでも見出しの行を繰り返さない。表のラベルは本体の最初の格子の行に付く。HTML と EPUB は、空の見出しの行も、空のセルの `<thead>` の行として出力する。
- 改ページは表の行のあいだで行う。見出しを繰り返す境界は「表、リスト、図版、定義リストのまとまり」の節で定める。各段の表の部分には `frame-before` と `frame-after` を引き、見出しの行を持つ部分には、さらに `header` を引く。縦の罫は部分ごとに引く。
  - 前の空きと見出しの行と本体の最初の行が収まらない位置からは表を始めず、空きを置かずに次のページに送る。
  - 送った先の段で、送った図版と続きの脚注が段の先頭と末尾を取って、見出しの行と本体の最初の行が収まらなければ、さらに次の段に送る。ページをまたいで見出しの行を繰り返すときも同じである（[golem-layout ADR 0025](golem-layout/adr/0025-need-lines-and-blank-lines-after-figures-sent-on.md)）。
  - 見出しの行と本体の一行がページに収まらない場合は、エラー（G07042）とする。
- 表の行を番号で指すエラー（G07042、G07163）は、行の番号を表を書いた順に数える（[root ADR 0637](adr/0637-number-table-rows-in-diagnostics-as-written.md)）。
  - `|` の表では、見出しの行を 1 行目、区切りの行を 2 行目、本体の最初の行を 3 行目とする。`@table` の表では、見出しの行を 1 行目、本体の最初の行を 2 行目とする。
  - 関数とプラグインが返す表では、見出しの行があれば 1 行目とし、本体はその次から数える。見出しの行が無ければ、本体の最初の行を 1 行目とする。中身のすべて空の見出しの行は、PDF では見出しの行の無い表として組むが、番号では見出しの行として数える。
  - Emet の関数が入力から持ち越した表（`Block.inherit` で入力の表の隠れた欄を引き継いだ表を含む）は、`|` の表から作ったものなら区切りの行も数える（[root ADR 0695](adr/0695-preserve-the-source-rule-row-through-emet.md)）。Emet が新しく作った表とプラグインのフィルタが作り直した表は、`|` の表から作ったものでも、関数とプラグインが返す表として数える。区切りの行を持つかは意味論 IR の `Table` の `tableRuleRow` が持ち、プラグインとの CBOR にも Emet の表にも書かず、ホストが Emet の入力の表から引き継ぐためである。
  - 見出しの行の中の領域を指す G07163 の行の番号は 1 である。
- 一つの表のセルの数（見出しの行と本体の行のセルの数の合計。すべて空のセルの見出しの行も数える）は 100,000 以下とする（[ADR 0224](adr/0224-limit-the-cells-of-a-table-set-in-pdf.md)）。
  - 超えればエラー（G07108）とし、セルを一つも組まず、その表には G07041 と G07042 を出さない。
  - セルを数えるのは、golem-typeset が表の単位を組む前である。そのため、上限は表の出所（`@table` の CSV と TSV、`.gm` の `|` の表、Emet の `Block.table`、プラグインのブロック）によらない。
  - HTML、EPUB、テキストのターゲットにはこの上限がない。PDF を組まない `golem check` と LSP は G07108 を出さない。
- 縦組みの本では表も縦組みで組み、セルの中の行は上から下へ進み、表の行は右から左へ並ぶ。左寄せは天寄せ、右寄せは地寄せになる。
- セルの中の注、索引の印、ページ番号への参照は、そのセルの行が置かれる格子の行に付き、表のラベルは表の最初の格子の行に付く。

列の幅の規則は、[ADR 0295](adr/0295-column-widths-of-tables-by-exhaustive-small-inputs.md) の「不変条件」の節の C1 から C8 として、golem-layout のテストで確かめる（`modules/golem-layout/test/ColumnWidthInvariantsSpec.hs`）。
`columnWidths` は、列の数 n と各列の最小の幅と自然な幅（0 以上 K 以下）と使える幅（0 から n × K + 1）のすべての組で調べる。
調べるのは、誤りの条件と和と幅の範囲と単調さ（使える幅を 1 増やして狭くなる列がないこと）、そして C を 0 から一つずつ試す素朴な探索で求めた幅に等しいことである。
`tableColumnWidths` は、さらに各列を `auto` か 0 以上 K 以下の書いた幅にした組で、書いた列の幅と、書かない列の幅と、三つの誤りの条件を調べる。
`zw` と `%` の指定は列挙しない。
プルリクエストの CI は、`columnWidths` を K = 4、列 3 個まで、`tableColumnWidths` を K = 3、列 3 個まで調べ、毎晩の `enum.yml` は、それぞれ K = 5、列 4 個までと K = 4、列 3 個まで調べる（`GOLEM_ENUM_TABLE_DEPTH`）。
違反があれば、最も小さい入力を表示する。

## 構文木と diagnostics

パーサーはロスレスな構文木（CST）を出力し、AST は CST から導出する。
CST は、コメント、空白、改行をトリビアとして保持する。
fmt はコメントを含めて元のテキストを書き戻す必要があり、トリビアを捨てる AST からは書き戻せないためである。

また、パーサーは構文エラーから回復し、エラーを含むファイルからも構文木を作る。
LSP は書きかけのファイルを常に扱うので、最初の構文エラーで解析が止まると、補完も diagnostics も出せないためである。
トリビアの保持とエラーからの回復の二つは、別リポジトリで開発する PEG ライブラリへの要件になる。

回復付きの解析では、本文と空白の繰り返しだけをメモ化せずに評価する（[golem-parser ADR 0015](golem-parser/adr/0015-disable-memoization-of-text-and-whitespace-repetitions.md)）。
文法は、本文の規則 `Text` と空白の規則 `Ws` の `+` を、peg-hs の `%nomemo-repeat Text 1` と `%nomemo-repeat Ws 1` で一つずつ指定する。
二つの規則の呼び出しと、ほかの繰り返しは、指定が無いときと同じくメモ化する。
この指定は解析が終わるまで残るメモ表を減らすためのもので、構文木と構文エラーは指定が無いときと同じである。

CST への変換は、peg-hs の構文木のうち、位置を持たない green tree を読む（[golem-parser ADR 0016](golem-parser/adr/0016-convert-cst-from-green-tree.md)）。
変換が使うのは、ノードとトークンの種類、子の順序、トークンのテキストだけである。
CST の各要素の幅はトークンのテキストの UTF-8 のバイト数から求めるので、peg-hs の側の親と絶対位置は要らない。

### diagnostic の形式とコード

コンパイルエラー、lint の警告、LSP の diagnostics は、すべて同じ diagnostic の形式で表す。
各 diagnostic は、安定したコード、重大度、ソース位置を持ち、可能な場合は修正案も持つ。
コードは、`G` に、diagnostic を出す段階の 2 桁と番号の 3 桁を続けた 5 桁である（G02058 など。[golem-syntax ADR 0001](golem-syntax/adr/0001-source-spans-and-diagnostics.md)、[docs/adr/0061](adr/0061-five-digit-diagnostic-codes.md)）。
番号の 000 から 099 は以前の 4 桁のコードを写したものであり、新しいコードには 100 から 999 を割り当てる。
4 桁のコードは受け付けず、`golem explain` では使い方の誤り、`silence-notices` では G03158 とする。
関数を書く言語 Emet のコードは `E` で始まる。
`golem explain`、`silence-notices`、`silence-info` は、`E` のコードも受け付ける（[docs/adr/0160](adr/0160-emet-function-language-core.md)）。
コードの形の誤りのメッセージは、`G` か `E` の後に 5 桁の数字を続けることを示す（[docs/adr/0176](adr/0176-e-code-shape-message.md)）。

diagnostic のコードの一覧と、コードごとの意味、原因、直し方は `docs/diagnostics/` の文書にまとめる（[golem-cli ADR 0005](golem-cli/adr/0005-explain-diagnostic-codes.md)）。
すべてのコードに共通する決まり（節の形、番号の区分、notice と info のコードの一覧、使っていない番号）は [docs/diagnostics/diagnostics.md](diagnostics/diagnostics.md) に書く。
コードの節は、コードの上 2 桁の段階ごとの文書に置く。
`G01` から `G10` で始まるコードは `01.md` から `10.md` に（`G02003` は [docs/diagnostics/02.md](diagnostics/02.md)）、`E01` から `E07` で始まるコードは `e01.md` から `e07.md` に（`E05108` は [docs/diagnostics/e05.md](diagnostics/e05.md)）置く。
`docs/diagnostics/` の文書は golem-evaluate の `Golem.Evaluate.Explain` に埋め込み（[root ADR 0434](adr/0434-split-evaluation-from-golem-driver.md)）、`golem explain <コード>` はその節をそのまま表示する。
埋め込みには、`scripts/gen-embedded.sh` が生成してコミットしたモジュールを使う（[ADR 0203](adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)）。
そのため、`docs/diagnostics/` の文書を変えたら、同じ変更でこのスクリプトを走らせ、生成し直したモジュールもコミットする。
節の形（題、重大度、状態、意味、主な原因、直し方）と、節がそのコードの段階の文書にあることは golem-driver のテストが検査し、形の崩れた文書は CI を通らない。
新しいコードを足すときは、同じ変更でその段階の文書に説明を足す。
使わなくなったコードは、節を消さずに状態を廃止にする。

評価の段階のコードのうち G02001 から G02043、G02060、G02061 は、出す条件、メッセージ、位置を [golem-eval ADR 0003](golem-eval/adr/0003-evaluation-diagnostic-codes.md) が定める。
図版、表、ソースコードのリストのパスが、絶対パス、URL、プロジェクトルートの外を指す場合は G02060、ファイルがない場合は G02033 とする。
`://` を含むパスと、`data:`（大文字と小文字を区別しない）で始まるパスは URL とする（[root ADR 0439](adr/0439-benchmark-path-drawing.md)）。
この判定は `normalizeRelative` が行うので、プロジェクトのルートからの相対パスを読むほかの箇所でも、`data:` で始まるパスは URL として拒む。

`@table` の表のファイル（CSV と TSV）の diagnostics は、[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md) が定める。
`format` の値の誤りは G02080、`align` の値の誤りは G02081、`align` の値の数と列の数の違いは G02172、`cells` の誤りは G02084 であり、どれも原稿の引数の位置を指す。
表のファイルの中の誤りは、ファイルの位置を指す。
空の表は G02085、行のセルの数が見出しの行と違う行は G02154、閉じていない CSV の引用符は G02083 である（[ADR 0328](adr/0328-table-file-shape-diagnostics.md)）。
表のファイルが大きさ、行の数、セルの数の上限を超えたときは G02088 とし、`@table` のブロックを指す（[docs/adr/0043](adr/0043-table-file-size-limits.md)）。
G02035（`@table` のコマンドを指した CSV の誤り）は、G02085 に置き換えて廃止した。
テキストとして読むファイル（`@table` と `@listing` のファイル）には、ファイルごとに `plugins.lock` の次から振る `FileId` がある。
人が読む形式では、表のファイルの位置を `data/sizes.tsv:3:1` の形で表示する。

ソースで使うコードがすべて使用中の節を持ち、使用中の節のコードがすべてソースで使われていることは、golem-driver のテストが確かめる。
プラグインが出す diagnostic のコードは、`docs/diagnostics/` の文書の対象外である。
プラグインのコードは `<プラグインの宣言の名前>/<英小文字で始まり、英小文字、数字、- だけからなる列>` の形で、Golem のコードとは重ならない（「プラグイン」の節）。

### 段階ごとの位置と文言

プロジェクトの段階の diagnostics（G03001 から G03009、G03016 など）は、プロジェクトの読み込みに失敗したときも、それまでに読んだファイル（`manifest.toml`、原稿、`style.toml`）の位置で表示する（[golem-project ADR 0006](golem-project/adr/0006-project-diagnostic-codes.md)）。
`manifest.toml` がないときは G03016 とし、章や `@import` の指すファイルがないときの G03002 と分ける。
LSP は、プロジェクトの段階の diagnostics を位置の指すファイルに載せ、どのファイルも指さない diagnostic を `manifest.toml` に載せる。

構文の段階のコード（G01001 から G01003、G01010 から G01022、G01029）は、出す条件、メッセージ、位置を [golem-parser ADR 0009](golem-parser/adr/0009-syntax-diagnostic-codes.md) が定める。
原稿の G01003 の条件、メッセージ、位置は [root ADR 0685](adr/0685-read-manuscripts-with-crlf.md) が定める。

静的パスは、原稿の AST と評価前に揃う宣言を照合する（[root ADR 0514](adr/0514-static-pass-and-unknown-command-names.md)）。
未知のコマンド名は、ブロックでは G02009、インラインでは G02022 を名前の位置に出す。
プラグインの読み込みに失敗した場合は、同じ位置に G02282 を出す。
呼び出しの中の名前も、外側の引数や本体に誤りがあるかによらず検査する。
構文エラーのある原稿は静的パスから外す。
同じ本のほかの原稿の静的な検査は続ける。

PDF を検査する場合、静的パスは原稿に書いた図版の回り込み、傍注、フレーム、字取りの段落の `[fill]`、ルビの親文字の圏点を、ファイルの定義を含むスタイルと照らす（[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)）。
組版と出力は、関数やプラグインが生成した内容も検査する。
静的パスと組版または出力が同じ位置に同じコードを出した場合は、一件にする。
PDF/A の出力インテント（G03113）は、マニフェストと `style.toml` が読めた時点で検査し、マニフェストの `pdfa` の値を指す。

静的パスは組み込みと Emet のシグネチャを使い、原稿から決まる引数、散文スロット、本体の条件を検査する（[root ADR 0515](adr/0515-command-signature-table-and-static-arity-checks.md)）。
散文スロットと本体が誤りでも引数を検査し、引数が誤りでも散文スロットと本体を検査する。
引数に展開を書いたときは、展開して初めて分かる引数の数やキーワードの名前を評価で検査する。
Emet の引数の型は、引数の位置と値が語や文字列から決まる場合は静的パスで検査し、式や展開から決まる場合は評価で検査する。
`@manifest` や `@style-def` の本体を指す G02097 はファイル設定の前読みで出す。

静的パスは、原稿で語や文字列として指定したスウォッチ、文字スタイル、圏点の形を検査する（[root ADR 0518](adr/0518-static-checks-of-literal-values-and-names.md)）。
名前が展開から得られる場合と、関数が名前を返す場合は、評価で検査する。
prod の校正用のコメントと、原稿に ASCII の数字だけを書いた縦中横も静的パスで報告する。
縦中横の数字が評価で得られる場合は、評価で報告する。
`@toc` の `depth` を語か文字列で書いたときは、静的パスで G02025 の条件を確かめる。
`@page-break`、`@no-page-break`、`@need-lines`、`@page-lines`、`@blank-line` の位置引数を語か文字列一つで書いたときも、値を静的パスで検査する。
それぞれの値の誤りには G02058、G02156、G02070、G02099、G02092 を、`@page-break`、`@need-lines`、`@page-lines`、`@blank-line` の引数の数の誤りには G02165 を使う。
式や展開で値が決まる場合は、評価で検査する。

静的パスは、展開を含まない `[link]` の引数の形を検査し、誤りには G02124 を、ただ一つの URL が文字列でない誤りには G02176 を使う。
原稿に直接書いた URL の形、scheme、ホストの文字も静的パスで検査し、それぞれ G02125、G02126、G02127 にする。
URL が式や展開から得られる場合は、評価で検査する。

`[cite]` の位置、`form`、`prefix`、`suffix` を語か文字列で書いたときは、静的パスで値を検査する。
`page` の負の数は G02103、整数でない数は G02104、ほかの値の誤りは G02148、ほかの位置の値の誤りは G02298 とする。
`form` の値の誤りは G02289、`prefix` と `suffix` の値の誤りは G02299 とする。
引用の値が式や展開から得られる場合は、評価で検査する。

静的パスは、`[number-text]` の引数と表記名のうち原稿に書いた値を検査し、数の誤りには G02019 を、表記名の誤りには G02162 を使う。
同じ呼び出しで静的パスと評価が同じ箇所に G02019 を出した場合は、評価が出した内容を一件だけ報告する。
見出しと番号付きリストの `@number` に書いた数の値は、静的パスが G02027 の条件を確かめる。
組み込みの `[number-text]` に解決した表記名には、同じ値の検査を適用する。

静的パスは、コマンドの引数に直接書いた数と範囲について、数の上限（G02086）、範囲の向き（G02106）、範囲を受け取らない箇所に範囲を書いた誤り（G02113）を検査する。
`@listing` の `lines` と、コードブロックや `@listing` の `highlight` に書いた語と文字列には、行番号と範囲の検査（G02105、G02106、G02251）も行う。
ファイルを読み込めなかったときも、原稿に書いた値は検査する。
式の中のリテラルと、式や展開で得られる値は、評価で検査する。

表の読み込み形式とセルの読み方を `@table` の `format` と `cells` に語か文字列で書くと、パスの引数に誤りがあっても、静的パスでそれぞれ G02080 と G02084 の条件を確かめる。
`@column-widths` には幅の値ごとに、語か文字列で書いた値を静的パスで検査し、読めない値に G02135 を、0 の幅に G02177 を出す。
展開で得た値と、式で書いた値は、評価で検査する。
表を読むと決まる列の数は、評価で確かめる。

`[lang]` と `@lang` の言語タグを語か文字列で書いたときは、静的パスで G02132 の条件を確かめる。
`[aki]` の量を語か文字列で書いたときは、静的パスで G02055 の条件を確かめる。
量の数の誤りとキーワード引数は G02165、散文スロットは G02038 とする。
ほかの引数や散文スロットに誤りがあっても、原稿に書いた値を検査する。
`[aki]` の一つの呼び出しで静的パスと評価が両方 G02055 を出した場合は、量の誤りを一件だけ報告する。
展開で得た値は、評価で検査する。

ラベル、注の名前、索引の範囲を語か文字列で書いたときは、静的パスで G02026、G02178、G02144 の条件を確かめる。
`@figure`、`@table`、`@listing` のファイルのパスも、語か文字列で書いた値を静的パスで検査する。
絶対パス、URL、`..` でプロジェクトルートの外に出るパスには G02060 を出す。
展開で得た値と、シンボリックリンクが指す先は、評価で検査する。

組み込みの `@style` が直接受け取る段落では、静的パスで段落スタイルが改行を保つかを確かめる。
改行を保つときは、行頭のエスケープした空白を G02064、行末のエスケープした空白を G02079 とする。
評価で段落のスタイルが決まる場合は、その段階でも調べる。

正の行アキが二つ以上続くことを原稿から判定できるときは、静的パスで二つめ以降に G02094 を出す。
行アキの並びの始めと終わりが確定し、すべて 0 行なら、最初の行アキに G02254 を出す。
他のブロックコマンドの出力や式で書いた行数などで並びが変わる場合は、評価で調べる。
改ページ位置を調整する `@need-lines`、`@no-page-break`、`@page-lines` は、行アキの並びを分けない。

静的パスは、原稿に直接書いた番号、行数、寸法、プラグインへの数の値が、意味論 IR に書ける範囲を外れる場合に G02091 を出す。
原稿の並びから行アキの合計を確定できるときも、範囲を外れた最初の引数を指す。
式や展開で得た数や、コードの行を数えて決まる行番号は、評価で検査する。

組み込みの `@frame` と `@separator` の名前を語か文字列で書いたときは、静的パスで `style.toml` の定義と照合する。
同じ呼び出しの引数や本体にほかの誤りがある場合も、名前を検査する。
未知のフレーム名は G03289、未知の区切りスタイル名は G04105 を、コマンド全体の位置に出す。
区切りスタイルの `default` は定義を省ける。
文書の組み立てでは、関数やプラグインから得た名前も含めて検査し、静的パスと同じ位置に同じコードがあれば一件にする。

原稿の段落や表に指定した段落スタイル名と、`@channel` の `style` に直接書いた名前は、静的パスでそのファイルに有効な段落スタイルの定義と照合する（G02047）。
関数やプラグインの出力に指定された段落スタイルは、評価の後に検査する。
`@channel` に直接書いたチャネル名は、プラグインの宣言と照合する（G02090）。
プラグインの読み込みや検査に失敗したときは、宣言の有無が分からない名前を G02282 にする。
チャネル名が位置引数の展開で決まる場合は、評価で検査する。

`@printings` は、原稿の引数や本体の誤りとは別に、静的パスでマニフェストとスタイルの定義を検査する。
日本語でない本に `[printings]` の `format` がなければ G02076、マニフェストに刷発行の履歴がなければ G02098 を、コマンドの位置に出す。

宣言と取り込みの書き方だけで決まる次の誤りは、静的パスで報告する（[root ADR 0519](adr/0519-static-checks-of-declarations-and-imports.md)）。
`@set` の変数名か `@import` の名前空間に予約語を使った場合は、名前の位置に G02023 を出す。
`@import` の列挙では、別名があれば別名を、なければ列挙した名前を検査する。
検査した名前が予約語なら、その位置に G02275 を出す。
`@manifest`、`@style-def`、`@hyphenation-exceptions` をファイルの冒頭の設定の外に書いた場合は、そのコマンドに G02049 を出す。

変数の二度めの定義、定義されていない名前や関数、取り込みの衝突は、評価で確かめる（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
値の評価に失敗した `@set` は変数を定義しない。
式の評価は最初の誤りで止める。

原稿から呼ぶ Emet コマンドの G02120 は、引数の展開がなければ静的パスで、あれば展開後の評価で出す。
必須の位置引数が足りない場合は、呼び出しの末尾に不足した引数ごとに一件ずつ、宣言順に出す。
位置引数が多すぎる場合は、呼び出しごとに一件出す（[root ADR 0565](adr/0565-preserve-missing-positional-argument-diagnostics.md)）。

組み込みに解決したコマンドでは、シグネチャにないキーワードに対する専用の diagnostic がなければ、出現ごとに G02339 を出す。
原稿に書いたキーは静的パスで検査し、キーの範囲を指す。
展開で生まれたキーは評価で検査し、展開の範囲を指す。
G02339 の対象になるキーは、G02077 の重複検査から外す。
既知のキーの値や位置引数に独立した誤りがあれば、その diagnostic も出す。
Emet やプラグインが受け取るキーワードは、解決先のコマンドのシグネチャに従う（[root ADR 0545](adr/0545-reject-unknown-built-in-keyword-arguments.md)、[root ADR 0567](adr/0567-preserve-dedicated-keyword-diagnostics.md)）。

専用の diagnostic が同じ原因を扱う場合は、そのコードと範囲を使う。
例えば、`@manifest` の上書きできないキーには G02164、`@path` の未知のキーには G02324 を出す。
廃止した `@table` と `@listing` の `src=` には、位置引数に移す方法を案内する既存のコードを使う。

各原稿の静的パスの後に、選んだターゲットと本の設定に従い、評価前に確定する条件を検査する（[root ADR 0546](adr/0546-check-book-wide-conditions-before-evaluation.md)）。
ページごとに番号を振る注をページのないターゲットに出す場合の G03259、ページの行数以上の行アキの G04011、PDF/UA で見出しの段を飛ばした場合の G07103、PDF にコードを書き、書体の役割がない場合の G08008 を扱う。
原稿のコマンドやフィルターが結果を変えうる箇所は、評価後に組んだ結果で検査する。
静的な検査で報告したコードと位置に対して、後の段では同じ diagnostic を重ねない。

読み込みの段階（BOM、UTF-8、CR の検査）は、原稿のほかに `manifest.toml` と `style.toml` にも行い、失敗したファイルの位置で表示する。
`style.toml` の G01003 には、`golem fmt` で直す修正案を付けない（`golem fmt` は `style.toml` を整形しない）。

原稿は、LF と CRLF を改行として読み、LF の前にない CR（単独の CR）だけを G01003 とする（[root ADR 0685](adr/0685-read-manuscripts-with-crlf.md)）。
G01003 の位置は、最初の単独の CR の 1 バイトである。
`manifest.toml` と `style.toml` では、CRLF の CR も G01003 とする。
章、取り込んだ原稿、LSP のエディタのバッファは、同じ読み込みの規則を使う。

CRLF を読んだ後の構文木と位置は、次のとおりである。
CST の改行の字句は、読んだ LF か CRLF をそのまま持つので、CST から元の原稿を復元できる。
AST の値では、コードの行から末尾の改行（LF か CRLF）を取り除く。
校正のコメントの中の CRLF と、文字列の中のエスケープした CRLF は、LF として扱う。
そのため、LF の原稿と、その LF を CRLF に置き換えた原稿からは、位置のほかは同じ AST と組版結果を得る。
構文と評価の diagnostic の範囲は、CRLF の 2 バイトを含めて元の UTF-8 で数える。
行と列では CRLF で一行進み、CRLF の直後が次の行の列 0 になる。
行の末尾は CRLF の CR の前である。

表のファイル（CSV と TSV）は、表のファイルのための読み込みの段階で検査する（[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)）。
UTF-8 として不正なバイト列は、原稿と同じく G01001 とする。
先頭の BOM は読み飛ばし、G01002 にしない。
CRLF は受け付け、LF の前にない CR（単独の CR）を G02082 とする。
単独の CR が無く、Git の衝突の跡があるときは、跡一つにつき G01104 を一つ出す（「[Git の衝突の跡](#git-の衝突の跡)」の節）。
検査に通らないファイルからは表を作らない。
同じファイルを複数の `@table` から参照しても、読み込みの段階の diagnostic は一度だけ出す。
`@listing` のファイルには、この検査をしない。
`@listing` のパスは最初の位置引数に一つ書く。
`src=` だけなら G02250、位置引数と `src=` の併記または二つの位置引数なら G02253 とし、アセットの内容を要求する前にそのブロックの評価を終える（[ADR 0341](adr/0341-revise-retire-listing-src.md)）。
`src=` を二つ以上書いた場合は、二つ目以降の各キーに G02077 を出す。
`@listing` の `lines` とコードブロックの `highlight` は、正整数の行番号と、`...` で区切った両端を含む範囲をカンマで並べて指定する（[ADR 0342](adr/0342-revise-retire-dash-line-ranges.md)）。
`lines` は指定順に各範囲の行を取り出し、`highlight` は各範囲の行を対象にする。
`numbers` に整数を書いたときは、その値から一つずつ行番号を振る。
そうでなければ、`lines` で取り出した行が続いた番号の行なら、行番号は最初の行の番号から振り、離れた行を並べたなら、各行にファイルの中の行の番号を付ける。
カンマの直後には U+0020 の空白を置ける。
カンマの前と値の先頭の空白は G02105 とする。
空白を含む値は `lines="1...3, 5...7"` のように引用する。
ほかの項目がすべて読める引数に `-` で区切った範囲が一つ以上あれば、引数全体に G02251 を一つ出し、その引数を受け付けない。
メッセージは、最初の `-` の範囲の両端を残して `...` で区切った形を示す。
式が返した文字列も同じに読む。
`@listing` はコードブロックを作らず、コードブロックは強調せずに組む。
端が負の数なら、語、文字列、式のどれで書いても G02103 とし、メッセージも同じにする（[ADR 0419](adr/0419-report-a-negative-end-of-a-range-as-a-negative-natural.md)）。
一つの項目には、始めの端から読んで最初に見つけた誤りの diagnostic を一つだけ出すので、`-1...a` は G02103 だけになる。
`-0` は 0 と読む。
端が 0 なら、`lines` ではファイルの行を外れた範囲として G02037、`highlight` ではそのコードにない行として G02167 とする。
端のない範囲と、`a...3` や `-a` のように端が数でない項目は G02110 とする。
一般の式の範囲の負の端（`[= -2...3]`）は、これまでどおり値として受け付ける。
LSP では、エディタで開いているファイルの BOM と単独の CR も G01002 と G01003 にするが、プロジェクトの読み込みは止めない。

プロジェクトの外のファイルに構文エラーがあるときは、構文の diagnostics だけを出し、評価の diagnostics を出さない。
プロジェクトの外のファイルの評価は、変数のファイルと `.emet` の取り込みを解かない（「定義の取り込み」の節、[root ADR 0455](adr/0455-resolve-variable-imports-through-the-import-graph.md)）。
解析の段階の diagnostic の位置は、誤りの文字から始まる（インデントの余分な空白、7 つ目の `#`、用語のない `=:`、本文の `[`）。

`manifest.toml`、`style.toml`、`plugins.lock` の誤りの文言は、toml-parser が作る文言も含めてすべて日本語にする（[golem-project ADR 0007](golem-project/adr/0007-toml-messages-in-japanese.md)）。
文言の中には、`page.bindng` や `chapters[0]` の形の経路を書く。
たとえば、未知のキーは `知らないキーです: page.bindng`、値の型の誤りは `page.binding には文字列を書きます（整数が書かれています）` とする。
TOML の構文の誤りと意味の誤り（同じ表を二度書くなど）は、ファイルの先頭ではなく誤りのある行の位置で出す。
Golem が値の読み込みで出す誤り（単位のない寸法、列挙にない値など）も、その値の位置で出す。
その文言の後ろの経路は、そのキーまでを書く（[golem-project ADR 0008](golem-project/adr/0008-style-toml-value-positions.md)）。
二つのキーの組み合わせで決まる誤りは、文言が直すよう求めているキーの値の位置で出す。
`style.toml` を読み込んだ後の検査（スタイルの参照、版面を超える文字の大きさなど）の誤りは、直すべき値の位置で出す。
その値がそのスタイルの表に書かれていなければ（`based-on` で受け継いだ値など）、その表の見出しの位置で出す。
表もなければ、`style.toml` の先頭で出す。

### Git の衝突の跡

原稿、`@table` が読む表のファイル、`@listing` が読むファイルに、Git が衝突のときに書く印の行が残っていれば報告する（[root ADR 0853](adr/0853-stop-manuscripts-with-git-conflict-markers.md)）。
跡の形は、マークアップの文書の「[衝突の跡](markup.md#衝突の跡)」の節に書く。

跡は、golem-syntax の `Golem.Syntax.Conflict.conflictRegions` が、元のテキストの行から見つける。
行を先頭から読み、外、前半、後半の三つの状態を次のように進める。
`|||||||` の行とほかの行は、状態を変えない。

| 状態 | 開始 | 区切り | 終了 |
| --- | --- | --- | --- |
| 外 | 前半へ | 外のまま | 外のまま |
| 前半 | 前半のまま、開始を置き直す | 後半へ | 外へ |
| 後半 | 前半へ、開始を置き直す | 後半のまま | 跡を一つ記録し、外へ |

行の終わりは LF、CRLF、ファイルの終わりのどれかである。
LF と CRLF のどちらでも、見つかる跡の行は同じである。

原稿では、golem-parser が跡と CST のコードブロックの範囲を照らし、跡一つにつき diagnostic を一つ出す。
開始の行から終了の行までが一つのコードブロックの囲みの内側にあれば [G01105](diagnostics/01.md#g01105)、ほかは [G01104](diagnostics/01.md#g01104) とする。
`quote` と `prose` の囲みはコードブロックに数えない。
`@math` を付けた `tikz` の囲みは、図を描く命令なのでコードブロックに数えない。
`@math` を付けたほかの囲みは、コードブロックに数える。
コードブロックの引数に `conflict-example=true` があれば、その中の跡を報告しない。
この引数の値は字のまま読み、式や `true` と `false` のほかの値は G02166 とする。
この引数は IR に入らず、出力を変えない。

G01104 はどのプロファイルでもエラーである。
G01104 が一つでもある原稿では、構文の diagnostics を G01104 と G01105 だけにし、評価の diagnostics を出さない。
跡の中の `@import` のパスの誤りも出さない。
G01105 は dev では警告、prod ではエラーである。
G01105 だけの原稿は評価し、ほかの diagnostics も出す。

原稿を構文解析するすべての入口が、同じ diagnostics を出す。
`golem fmt` は、G01104 のある原稿を、ほかの構文の誤りと同じく整形しない。
G01105 だけの原稿は整形する。
`--force-print` では、どちらのコードも通せない。

表のファイルの跡は、読み込みの段階で G01104 とする。
`@listing` の跡は、取り込む行に一行でも重なるものを、読んだファイルの開始の行の位置で G01105 とする。
関連する位置は、終了の行と `@listing` の二つである。
`@listing` に `conflict-example=true` があれば報告しない。
同じファイルが表としては上限（[docs/adr/0043](adr/0043-table-file-size-limits.md)）を超えるときは、位置は `@listing` である。

`manifest.toml`、`style.toml`、`preflight.toml`、`.emet` には、この検査をしない。
印の行は、文字列とコメントの中のほかでは、それぞれの構文の誤りになる。
設定と文献データの文字列に書いた式や散文にも、この検査をしない。

### 重大度

diagnostic の重大度は、エラー、警告、notice、info の四つである（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[docs/adr/0104](adr/0104-info-severity.md)）。
エラーはビルドを止める。
警告はビルドを止めないが、入稿やデプロイの前に直すべきものを表す。
notice は、誤りではないが書き手が知っておいたほうがよいことを表し、直さなくてよい。
notice は終了コードに影響せず、プロファイルで重大度が変わらず、出力のバイト列を変えない。
notice の重大度は、人が読む形式では `notice`、JSON の形式では `"severity":"notice"` と書き、LSP では `Information` に写す。
notice のコードは `Golem.Syntax.Diagnostic.noticeCodes` に一箇所で並べ、`docs/diagnostics/` の文書の重大度が「お知らせ」のコードと一致することを golem-driver のテストが確かめる。
lint の規則（G05xxx）は、誤検知の余地のある規則に限り notice を出す（[root ADR 0647](adr/0647-report-paragraphs-starting-with-a-number-and-a-period.md)）。

info は notice より下の重大度であり、組版の規則どおりに処理系が行ったことのうち、書き手が知らなくても困らないものの記録を表す（[docs/adr/0104](adr/0104-info-severity.md)）。
notice と info を分ける基準は、書き手がそれを知る必要があるかどうかである。
原稿か設定に理由があり、書き手が知っておいたほうがよいもの（効果のない書き方、廃止予定の書き方、書いた意図と違う結果になったものなど）は notice にする。
どちらにするか迷うものも notice にする。
一つのコードの重大度は一つに決まり、同じコードが場合によって notice になったり info になったりすることはない。

info は、`golem build`、`golem check`、`golem lint` に `--verbose`（`-v`）を付けたときにだけ出し、付けなければその実行の diagnostics の一覧から落とす。
人が読む形式でも JSON の形式でも同じであり、二つの形式で出す diagnostic の集合は同じである。
info は終了コードに影響せず、プロファイルで重大度が変わらない。
info の重大度は、人が読む形式では `info`、JSON の形式では `"severity":"info"` と書き、LSP では `Hint` に写す。
info のコードは `Golem.Syntax.Diagnostic.infoCodes` に一箇所で並べ、`docs/diagnostics/` の文書の重大度が「情報」のコードと一致することを golem-driver のテストが確かめる。
lint の規則、プラグイン、プリフライト（G09xxx）は info を出さない。
info を出すのは、段の先頭で捨てた行アキ（G07047）と、`.emet` の関数のシグネチャの閉じた列にある、本体で使わない要求（E05108、[ADR 0161](adr/0161-emet-requirements-and-driver-handlers.md)）だけである。

notice と info は、出力のバイト列を変えない。
PDF、HTML、EPUB、プレーンテキストのバイト列は、notice と info を出すかどうかによらず、`silence-notices`、`silence-info`、`--no-notices`、`--verbose` の有無でも変わらない。
`--verbose` は、出力を変えず、diagnostics の一覧だけを変えるオプションである。
同じ入力と同じオプションからは、同じ info を同じ順で出す。
この二つの性質は、golem-driver のテストが、すべての notice と info を出すプロジェクトで確かめる。

notice を出すのは、次のものである。

- ファイルの中のスタイルの上書き（G02062）
- 数字だけの縦中横（G02063）
- `keep` の段落の行頭のエスケープした空白（G02064）
- `keep` の段落の行末のエスケープした空白（G02079）
- 続けて書いた `@blank-line`（G02094）
- `style.toml` のないプロジェクト（G03023）
- `table` の 0 の字下げ（G03100）
- `[source]` に `paragraph-separator` を書いていないプロジェクト（G03120）
- `golem new` が書かずに残した既存の `.gitignore`（G03134）
- 自動の番号と同じ `@number`（G04007）
- 本の最後の改ページ（G04008）
- 本の最後の行アキ（G04009）
- 行数の和がページの行数以上になる行アキ（G04011）
- コードブロックの行の折り返し（G07030）
- 段に収めるために縮めた図版（G07039）
- PDF で描かないルビの親文字の圏点（G07045）
- 分けて組んだ罫線を持つ段落と省いた見出しの罫線（G07046）
- `@page-lines` で減らした段の残りより高い見出し（G07100）
- 線のない字形のダッシュの二倍ダッシュ（G07101）
- 空の段にも入らないので `keep-first-lines` と `keep-last-lines` で分けた `keep-all-lines` の段落（G07112）
- 空の段で `keep-first-lines` か `keep-last-lines` より短くした段落の部分と、空の段で 2 行に満たない部分に分けたコードブロック（G07113）
- 前後が語の字でないので分割の候補にしなかったソフトハイフン（G07123）
- 改行しない文字の中か隣にあるので分割の候補にしなかったソフトハイフン（G07124）
- 同じ行の隣の字にかかる約物の字面（G07126）
- `[fonts.code]` のない本のコード（G08008）
- `.emet` の使われていない `where` の束縛（E02109）

### 並びの順と表示

diagnostics は、エラーと警告を先に、notice をその後に、info を最後に並べる（[docs/adr/0104](adr/0104-info-severity.md)）。
notice の多いプロジェクトで、ビルドを止めたエラーが画面の外に流れないようにするためである。
エラーと警告は区別せず、一つの群として並べる。
群の中は、コードの順、ファイルの順、開始位置の順、終了位置の順、メッセージの順で並べ、notice どうしと info どうしも同じ規則で並べる（[golem-syntax ADR 0003](golem-syntax/adr/0003-diagnostic-order.md)）。
人が読む形式と JSON の形式は、同じ順で出す。

人が読む形式は端末に書くので、パス、メッセージ、ソース行、関連する位置のメッセージの制御文字を、見える形に置き換える（[docs/adr/0042](adr/0042-control-characters-and-glob-metacharacters.md)）。
置き換える文字は U+0000 から U+001F（タブを除く）、U+007F、U+0080 から U+009F であり、`\x` に続く小文字の 16 進数 2 桁（ESC は `\x1b`）で書く。
タブはそのまま書き、メッセージの中の改行も改行のまま書く。
CRLF の行のソース行には、行末の CR を書かない。

ソース行は、diagnostic の位置の桁を中心に最大 200 文字を書く。
行がそれより長いときは、位置の前を最大 60 文字、後ろを残りの文字数とし、切った端に `…` を置く。
省いた文字数は書かない。
行の長さは制御文字を置き換えた後の文字数で数え、置き換えた形（`\x1b` など）の途中では切らない。
制御文字の置き換えと行の切り詰めは表示だけのものであり、diagnostic の値も出力のファイルも変えない。
JSON の形式（制御文字を `\u001b` の形でエスケープする）と、LSP に送る diagnostic も変えない。

### 抑制

抑制できるのは notice と info だけであり、エラーと警告を抑制する手段はどこにも設けない。
notice を抑制する手段は、次の二つである。

- マニフェストの `[diagnostics]` の `silence-notices`：プロジェクトの方針として、抑制するコードを並べる。
- `golem build`、`golem check`、`golem lint` の `--no-notices`：その実行に限り、すべての notice を出さない。

info を止める手段は、マニフェストの `[diagnostics]` の `silence-info` だけである。
`--verbose` は info を出すかどうかを決め、`silence-info` は出す info のうちどのコードを除くかを決める。
`--no-notices` は info を落とさず、`silence-info` は notice を落とさない。
そのため、`--verbose` と `--no-notices` を両方付けると、notice を出さず、info を出す。
原稿の中で notice と info を止める指示と、`style.toml` の設定は設けない。

LSP は `silence-notices` と `silence-info` に従い、抑制した notice と info を公開しない。
LSP には `--no-notices` と `--verbose` に当たる設定を設けず、`silence-info` にない info はつねに `Hint` として公開する。

記法と設定のキーを廃止する手順は、互換性の文書 [docs/compatibility.md](compatibility.md) の「廃止の手順」にある（[docs/adr/0174](adr/0174-compatibility-promises-for-1-0.md)）。

### 事実

diagnostic は、プログラムが読む事実（`diagFacts`）を持てる（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。
事実は、名前と値（整数、文字列、真偽値、整数の配列、文字列の配列）の組の並びである。
事実を持つのは、次の diagnostics だけである。
どれも、ページ番号（`pdf-pages`）や測った値（`ppi` など）を持つ。

- プリフライトの diagnostics
- フォントにない字の G08100（[docs/adr/0081](adr/0081-missing-glyphs-warn-in-build.md)）
- 行長からはみ出す行の G07105（[docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)）
- `--force-print` で通した G07107、G07120、G08134（「[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)」の節）。値は `forced` の `true` だけである


JSON の形式では、事実を持つ diagnostic にだけ、書いた順にキーを並べた `"facts"` のオブジェクトを `"fixes"` の後に加える。

```json
{"code":"G09006","severity":"warning","span":{...},"message":"…","related":[],"fixes":[],"facts":{"pdf-pages":[12],"ppi":212,"limit":300}}
```

事実のない diagnostic の JSON は、`"facts"` を持たない。
人が読む形式は事実を表示せず、メッセージに同じことを書く。

### golem explain の案内

人が読む形式で diagnostics を出した後に、`docs/diagnostics/` の文書にあるコードが一つでもあれば、標準エラー出力に `コードの説明は golem explain <コード> で表示できます（例: golem explain G01017）` の一行を加える。
例のコードは、出した diagnostics のうち `docs/diagnostics/` の文書にあるコードの最小のものである。
例を選ぶときは notice のコードも数え、抑制した後に残った diagnostics から選ぶ。
この行は一度だけ加え、`--format json` には加えない。
LSP は、`docs/diagnostics/` の文書にあるコードの diagnostic の `codeDescription` に、`main` のその段階の文書の節の URL（`…/docs/diagnostics/01.md#g01017`、`…/docs/diagnostics/e05.md#e05108` の形）を付ける。

## コメント

コメントは `%%` で始まり `%%` で終わる。
コメントの開始を `%` 一文字にすると、`50%と70%` のような本文で二つの `%` のあいだがコメントとして成立し、本文が黙って消える。
`%%` で始めれば、本文中の `%` は構文上コメントになりえず、エスケープも要らない。

`%%=` で始まるコメントは校正用である。
校正用のコメントは dev ビルドでのみ出力され、prod ビルドに残っていると警告になる[^profile]。
コメントは段落の境界（空行）を越えられず、段落内で閉じないコメントは構文エラーとする。

命令の引数列と原稿内の式には通常コメントを書ける（[Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)）。
インライン命令、ブロック命令、コードブロックの開始行では、引数の前、間、後に通常コメントを置ける。
式ではトークンの前、間、後に置けるが、コメントの前後の識別子を連結しない。
この位置の校正コメント `%%=` は G01101 となり、閉じていない通常コメントは G01018 となる。
引数列の `key=%%注%%`、`key=%%=注記%%`、`key=x%%注%%` は値の引用符不足 G01102 となる。
値として `%` を一文字だけ含む語は従来どおりである。
既存の原稿で `%%注%%` を値にしたい場合は `"%%注%%"`、`key=x%%注%%` を値にしたい場合は `key="x%%注%%"` と書き換える。

## 段落内の改行

段落内の改行の扱いは、段落の区切りの様式で変わる（「原稿の読み方」の節、[docs/adr/0013](adr/0013-paragraph-separator.md)、[docs/adr/0193](adr/0193-line-paragraph-separator-by-default.md)）。
既定は、改行ひとつで段落を区切る改行の様式である。
マニフェストの `[source]` に `paragraph-separator = "blank-line"` と書くと、空行で段落を区切る空行の様式になる。
既定を改行の様式にしたのは、和文の原稿（青空文庫の形式など）が、一行を一つの段落として書くことが多いためである。
改行の様式では、一行が一つの段落になり、空行は空きを生まずに無視される。
見出しやリストなどのブロックの記法、`line-breaks = "keep"` の段落スタイルの段落の改行、散文スロットの中の改行は、二つの様式で変わらない。
記法の細部は [markup.md](markup.md) の「段落と改行」の節で定める。

空行の様式では、段落内の改行は文字を生まない。
改行の前後は、空白を挟まずにそのままつながる。
Golem は日本語の組版を主眼とし、日本語では行の折り返し位置に空白を入れないためである。
そのため、欧文の単語の途中や単語の間で改行すると、単語どうしが空白なしにつながる。
詩や戯曲の韻文のように行分けを保つには、`line-breaks = "keep"` の段落スタイル（組み込みの `verse` など）を `@style verse` のように付ける（[docs/adr/0003](adr/0003-verse-line-breaks.md)、[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)）。

住所、署名、手紙の結びのような段落では、段落を分けずに行を改めたい。
そのためには、行の末尾に `\` を書く（強制改行、[docs/adr/0016](adr/0016-hard-line-breaks.md)）。
強制改行の意味は、二つの様式で変わらない。
改行の様式では、`\` で終わる行と次の行が一つの段落になる。
`\` の次の行は同じ段落の続きの行でなければならず、空行、ファイルの末尾、ブロックの始まりが続くと構文エラー（G01024）になる。
強制改行は、見出し、定義リストの用語、表のセル、散文スロットの中には書けない。
散文スロットの中の強制改行は G02056、中身のない行を作る強制改行は G02057 になる。
表のセルの中で行を改めるには、セルの最上位にインラインのコマンド `[br]` を書く（「セルの結合とセルの中の改行」の節、[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)）。
`[br]` は意味論 IR の同じ `LineBreak` になり、中身のない行を作る `[br]` も G02057 になる。
段落の中の `[br]` は G02186 であり、段落の改行は行末の `\` だけで書く。

強制改行は、AST の `HardBreak` を経て、意味論 IR の `LineBreak` になる。
同じ `LineBreak` が、`line-breaks = "keep"` の段落では韻文の行の区切りを、それ以外の段落では強制改行を表す。
どちらの意味かは、段落スタイルで決まる。
`keep` の段落では、行末の `\` は改行と同じ意味になり、行ごとに一行目の字下げが掛かる。
それ以外の段落では、強制改行の後の行に一行目の字下げを掛けない。

PDF では、強制改行の前の行を、段落の最後の行と同じく、フィルのグルーで行末を空けて組む。
強制改行を含む段落は、孤立行の規則の上では一つの段落として扱う。
HTML と EPUB では強制改行を `<br/>` にし、プレーンテキストでは改行にする。
プレーンテキストでは、`keep` でない段落の強制改行の後の行の頭に、`indent` の整数部の数の全角の空白を置く（`indent` と `first-line-indent` がどちらも `zw` の場合に限る。[docs/adr/0049](adr/0049-plain-text-indent-after-hard-break.md)）。

段落の区切りの様式は、評価の段階で扱う。
構文解析と AST はマニフェストを読まずに原稿のテキストだけで決まり、段落の中の改行は AST に `SoftBreak` として残る。
評価の入口で、改行の様式のファイルの段落を、最上位の `SoftBreak` で分けて複数の段落にする。
そのため、`golem fmt`、構文の diagnostics、LSP の構文解析はマニフェストを知らずに済み、整形の不変条件も様式によらない。
代わりに、改行の様式では、AST の段落が出力の段落と一致しない。

### 段落の中のディスプレイの数式

`@math` のコードブロックがディスプレイの数式になり、段落の行と空行を挟まずに続くとき、両者は一つの段落になる（[root ADR 0783](adr/0783-keep-a-paragraph-through-display-math.md)）。
前だけ、後だけ、両方のどれに続いても同じであり、続けて書いた二つ以上の数式も、どれかが段落の行に続けば、すべて同じ段落に入る。
空行があれば段落は切れ、段落の行に続かない数式は独立したブロックになる。
数式には、`@math` の前に続けて書いた `@label` などの属性を含める。
TikZ の図になる `@math` は、段落に入れない。

改行の様式でも、数式に続く改行は段落を区切らない。
ほかの改行は段落を区切るので、数式と同じ段落になるのは、数式の直前の一行と直後の一行だけである。

次の所では、段落は続かない。

- `@style` か `@lang` を `@math` の前に書くと、そこから新しいブロックが始まる。
- 数式の後に、次の `@math` の属性でないコマンドの行が続けば、そこから新しいブロックが始まる。
- 見出し、リスト、引用、表の行は、数式と一つの段落にならない。
- `@note`、`@endnote`、`@frame`、`@set` の内容とキャプションの中では、つながない。

リストの項目と定義リストの説明の中でも、同じ字下げの行で同じ規則を当てる。
字下げした本体の最後の行と、本体の外の `@math` は、深さが違うのでつながない。
`golem fmt` は、`@math` のブロックと段落の行のあいだの空行を、足しも消しもしない。

段落スタイル、ラベル、定理の頭書き、番号は、段落に一つである。
中の数式は、独立した数式と同じく段落スタイル `display-math` で組み、段落に付けた `@style` は数式の見た目を変えない。
`@math` に付けた `@label` と数式の番号も、独立した数式と同じに働く。

PDF では、段落の中で数式に挟まれた文の並び（文の部分）と数式の行を、順に組む。

- `first-line-indent` と `opening-indent` は最初の文の部分だけに、`indent` はすべての文の部分に当てる。段落が数式で始まり頭書きも無ければ、`first-line-indent` と `opening-indent` をどちらも当てない。
- 文の部分と数式のあいだは、`display-math` の `space-before` と `space-after` だけで空ける。続いた二つの数式のあいだは、`display-math` の `space-between` で空ける。
- 段落スタイルの `space-before`、`space-after`、`keep-all-lines`、段落の前後の罫、背景、枠は、数式を含む段落の全体に当てる。
- `keep-first-lines` と `keep-last-lines` は、文の部分のそれぞれに、一つの段落と同じに当てる。
- `line-breaks = "keep"` の段落スタイルでは、文の部分の中の行を保つ。

## 引用と散文のフェンス

原稿は、長い引用と散文の範囲を、行頭の `>` か、`quote` と `prose` のフェンスで書ける（[root ADR 0696](adr/0696-typeset-quoted-and-fenced-prose.md)）。
記法の細部は [markup.md](markup.md) の「引用と散文のフェンス」の節で定める。
この節では、構文木、意味論 IR、各出力での扱いを定める。

構文では、行頭の `>` に空白か改行かファイルの終わりが続く行を、引用の行とする。
引用の行の並びが一つの引用になり、`>` の後が空白だけの行が段落を区切る。
引用の中の段落の続きの行は、行頭の `>` と一つ以上の空白の後に字のある行である。
引用の中では、行頭の文字でブロックを始めない。
三連バッククォートの後に `quote` か `prose` だけを書いた開始の行は、同じ字下げの閉じのフェンスまでを散文として読む。
フェンスの中では、空行で段落を区切り、閉じのフェンスのほかの行は段落の行である。
閉じのフェンスがなければ、コードブロックと同じく G01016 になる。
段落の直後の行でも、行頭の `> ` で引用が始まる。
引用と散文のフェンスは、ブロックコマンドの次のブロックにもなる。

CST では、引用は `NQuote`、フェンスは `NProseBlock` の節であり、その中の段落は `NParagraph` である。
引用の行頭の `>` は `KQuoteMark` の字句、フェンスの `quote` と `prose` は `KWord` の字句である。
AST では、`>` の引用と `quote` のフェンスはどちらも `Quoted`（段落の列）になり、`prose` のフェンスは `ProseFence`（段落の列）になる。
同じ段落の列を二つの書き方で書けば、同じ AST になる。

評価では、引用とフェンスの中の段落を、通常の段落と同じく評価する。
ただし、段落の区切りの様式によらず、段落の中の改行は空行の様式の段落と同じく文字を生まない。
`prose` のフェンスの段落は、フェンスの外の段落と同じく意味論 IR の段落になる。
引用は、意味論 IR の `QuoteBlock`（段落の列）になる。
`@style` の本体の中の引用の段落は、その段落スタイルで組む。

`QuoteBlock` は、CBOR ではタグ 19 の `[19, [* block]]` である（`golem-doc.cddl`）。
Emet の `Block` は、`QuoteBlock (List Block)` の構成子を持つ。
`Golem.Doc.Validate` は、中身が段落の列であることを検査する。
プラグインのブロックコマンドと Emet の関数とフィルタは、`QuoteBlock` を返せる。
ABI のバージョンは、v0.1.0-rc4 の後に上げた 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

PDF では、引用の段落を通常の段落と同じ行分割と改ページで組み、コードの折り返しの notice（G07030）を出さない。
段落スタイルを付けない引用の段落は、`style.toml` に段落スタイル `quote` があればそれで組み、なければ `body` で組む。
段落スタイルの名前は PDF の構造を決めない（[root ADR 0183](adr/0183-tagged-pdf-and-pdf-a.md)）。
タグ付き PDF では、引用を `BlockQuote` にし、その中に段落ごとの `P` を置く。
HTML と EPUB では、引用の段落を `<blockquote>` の中に書く。
プレーンテキストでは、引用の段落を通常の段落と同じく書く。

`golem fmt` は、引用の範囲、段落の区切り、フェンスの種類を変えない。
引用の行の行末の空白と、`>` だけの行の `>` の後の空白は、ほかの行と同じく取り除く。

## 行アキ

段落と段落のあいだの空き（行アキ）は、`@blank-line` と `@blank-line N` で書く（[docs/adr/0046](adr/0046-blank-line-command.md)）。
`@blank-line 0` は行アキを足さず、ゼロの指定だけのまとまりでは info の G02254 を一件出す（[Golem ADR 0345](adr/0345-revise-unitless-zero-in-length-fields.md)）。
空行は、段落の区切りの二つの様式のどちらでも、空きを生まない。
空行の数で空きを表すと、段落の区切りと空きの区別が空行の数に依存し、空行を一つ足すだけで出力が変わるためである。
記法、置ける位置、diagnostics は [markup.md](markup.md) の「行アキ」の節で定める。

### 意味論 IR の行アキ

行アキは意味論 IR の最上位のブロック（`BlankLines`、CBOR のタグ 13）であり、1 以上の行数を持つ。
ファイル内で連続する指定の行数は多倍長整数で足し、一つの `BlankLines` にする。
合計がゼロならブロックを出さず、2 の 63 乗以上なら超過した引数に G02091 を出して、そのまとまりのブロックを出さない。
行数は行の格子の行数という抽象的な数であり、ページの大きさや位置ではない。
行アキは HTML、EPUB、プレーンテキストにも出力するので、PDF だけの指定である `PageControl` には入れない。
改ページ（`ForcedBreak`）とも、量を持つ点で分けた。

行アキはラベルを持てず、文書の最上位にだけ置ける。
フィルタのプラグインが行アキを別の位置に置くと、IR の検証で誤りになる。
目次、索引、図番号、見出しの番号は、行アキを数えない。

### 効果のない行アキ

文書の組み立てでは、本の全体を見て、効果のない行アキを捨てる。
ファイルの末尾の行アキは、次のファイルの最初のブロックの前に置かれる。
判定の順は G04009、G04010、G04011 で固定する（[root ADR 0740](adr/0740-general-rules-for-stacked-layout-commands.md)）。
本の最後かつ後ろに改ページがある行アキには G04009 と G04010 の両方を出し、G04009 か G04010 で捨てた行アキには G04011 を出さない。

- 本の最後のブロックの後に、行アキ、改ページ、改ページの手での制御しかなければ、その行アキを捨て、notice（G04009）を出す。
- 行アキの直後に、改ページの手での制御とほかの行アキだけを挟んで改ページが続けば、その行アキを捨て、警告（G04010）を出す。ファイルの末尾の行アキと次のファイルの先頭の改ページの組み合わせも含む。
  - 行アキは次のブロックの前に付くので、改ページの前の行アキは、PDF では必ず改ページの後の段の先頭で捨てられる。HTML、EPUB、プレーンテキストでもその行アキを捨てて、媒体の結果をそろえる。
- G04009 と G04010 で捨てた後に残った行アキのうち、続けて書いた行アキ（あいだに改ページの手での制御しかないもの。ファイルをまたいでもよい）の行数の和が、ページの行数（`[page.grid]` の `lines`）以上なら、その行アキをすべての出力で捨て、行アキごとに notice（G04011）を出す（[docs/adr/0047](adr/0047-blank-line-limit.md)）。
  - PDF では、ページの行数以上の行アキは、次に置くものの最初の部分とともに一つの段に入らないので、必ず段の先頭で捨てられる。段組みでも、段の行数はページの行数と同じである。
  - `@page-lines` による増減は判定に含めない。HTML とプレーンテキストを組むときにも、同じ判定を下す。
  - ページの行数は、golem-driver が `AssembleConfig` の `acPageLines` で渡す。`[page.grid]` のない本では判定しない。
  - PDF では、G04011 で捨てた行アキは改ページに届かないので、G07047 は出ない。

### PDF の行アキ

PDF では、行アキを、次に置くもの（行、見出し、図版、表など）の前に置き、その最初の部分と同じ段に収める。
格子への配置では指定した行数を空け、自由な配置ではその行数に版面の行送り P を掛けた実寸を空ける（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
改ページ（golem-layout の `Golem.Layout.Paginate`）は、行アキ（`FBlank`）をためておき、改ページと改ページの手での制御以外のものを置く直前に、次の順で処理する。

1. ためた改ページの印と `@need-lines` を適用する。`@need-lines` の判定に、行アキの行数は数えない。置くものが待つ図版（「図版」の節）なら、`@need-lines` と行アキを適用せずに図版を待たせ、行アキと `@need-lines` は、流れで次に来る、待つ図版でないブロックに当てる（[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md)）。
2. 置くものが `page-break = "recto"` の見出しなら、奇数ページから始める。
3. 今の段が空でなく、行アキの行数と置くものの最初の部分の和が今の段の残りに入らなければ、入るか、段の先頭に来るまで次の段へ進む。進んだ段の先頭には送った図版が、末尾には続きの脚注が先に置かれるので、段ごとに残りを数え直す。送った図版を置いた段は、空ではなく、段の先頭でもない。続きの脚注だけを持つ段は、段の先頭である（[golem-layout ADR 0025](golem-layout/adr/0025-need-lines-and-blank-lines-after-figures-sent-on.md)、[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。
4. 今の段の先頭なら、行アキを捨て、捨てた `@blank-line` ごとに info（G07047、`--verbose` を付けたときだけ出す。[docs/adr/0104](adr/0104-info-severity.md)）を出す。そうでなければ、配置モードに従い、行アキの行数または実寸を空ける。
5. 置くものを置く。

段の先頭で行アキを捨てるのは、段の先頭の空きが前の段の終わりの余白と見分けられず、前後のブロックの区切りにならないためである。
段落スタイルの `space-between`、`space-before`、`space-after` の空きと同じ規則である。
行アキが段に入りきらない場合も段の先頭で捨てるので、行アキを途中で切り詰めることはない。
捨てると書き手の入力と違う出力になるので、黙って捨てずに G07047 で知らせる。

ただし、一段の段組みからページの途中で段組みを切り替えるときは、切り替えた段の先頭のすぐ上に同じページの前の内容があり、空けた行が前後のブロックの区切りとして見える。
そのため、切り替えの前後の行アキは段の先頭のものとして捨てず、切り替えの前に取る（[root ADR 0819](adr/0819-keep-spaces-before-a-column-switch.md)）。
取るか捨てるかは、「原稿の途中の段組みの切り替え」の節の境の空きの規則で決める。

行アキの後に、本の終わりまで待つ図版しか続かなければ、行アキは、待つ図版を置く段の先頭に来るものとして捨て、捨てた `@blank-line` ごとに G07047 を出す（[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md)）。
待つ図版は次の段の先頭から置かれるので、この行アキも、ほかの G07047 と同じく段の先頭で捨てたものである。

ほかの規則と行アキの関係は、次のとおりである。


- 見出しを後と離さない規則と `@no-page-break` の先読みは、行アキの行数を後のものの量に足す。足した量は段の行の格子の数を上限とする。行アキを置いたことは、`@no-page-break` が待つものを置いたことにならない。
- 間に行アキを挟んだ二つの段落は、続いた段落として扱わない。`space-between`、`space-before`、`space-after` の空きと行アキは足さず、行アキだけが入る。
- 表の前の一行の空きは、行アキの後でも取る。
- コードブロックの直後の行のルビと圏点のための空きの行（[golem-driver ADR 0033](golem-driver/adr/0033-ruby-after-code-block.md)）は、コードブロックの直後に行アキがあれば足さない。
- 段組み、縦組みでも同じ規則とする。縦組みでは、行アキは行の進む方向に空く。
- 前の段落の最後の行の組み方は変えない。行アキは段落の外にあり、行分割、禁則、ルビの規則に関わらない。

### 段落スタイルの前後の空き

段落スタイルの `space-before` と `space-after` は、段落の前と後の追加のアキである（[root ADR 0189](adr/0189-paragraph-alignment-spacing-and-end-indent.md)、[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
0 以上の整数行を指定でき、自由な配置では 0 以上の寸法も指定できる。
既定は 0 で、負の値は G03143 とする。
空きは、`space-between` と同じく、ブロックのあいだに置く。
格子への配置では整数行を使い、自由な配置では実寸に直す（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）。
続いた二つのブロック A と B のあいだの空きは、次のように決める。
自由な配置では、比較する前に整数行と寸法を実寸へ直す。

1. A と B のあいだに行アキがあれば、行アキの行だけを空ける。
2. A と B が同じ段落スタイルの段落なら、`space-between` のアキを空け、A の `space-after` と B の `space-before` は使わない。
3. それ以外は、A が段落なら A の `space-after`、B が段落なら B の `space-before` を取り、大きいほうのアキを空ける。段落でないブロック（見出し、図版、表、コードブロック、リストなど）は 0 とする。

空きを置く位置には、次の制限がある。

- 改ページと改ページの手での制御の直前には、空きを置かない（[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。
- 空きは一つのファイルのブロックのあいだにだけ置き、ファイルの境には置かない（[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。
- 段の先頭に来た空きは捨て、diagnostic を出さない。段落の後のアキで段が終わる場合も、空きは次の段の先頭に来て捨てられる。G07047 は、原稿に書いた `@blank-line` だけを対象とする。
- 一段の段組みからページの途中で段組みを切り替えるときは、前後のブロックの間の空きを切り替えの前に取る（「原稿の途中の段組みの切り替え」の節、[root ADR 0819](adr/0819-keep-spaces-before-a-column-switch.md)）。

見出しを後と離さない規則と `@no-page-break` の先読みは、空きの行を後のものの量に足す（[docs/adr/0205](adr/0205-rules-added-by-the-implementation-of-adr-0180.md)、[golem-layout ADR 0022](golem-layout/adr/0022-no-page-break-counts-spaces.md)）。
`line-breaks = "keep"` の段落では、`space-before` を最初の行の前に、`space-after` を最後の行の後に置き、行のあいだには置かない。
罫線を持つ段落では、前後のアキの行を罫線の領域の外に置き、罫線の領域とは別に数える。

前後のアキは、段落の罫線を引く段落（文書の最上位の段落と `@style` の本体の段落）に適用する。
リストの項目、表のセル、注の本文、定義リストの中の段落には適用しない。
`code` に `space-before`、`space-after`、`align`、`end-indent` を書くと G03144 とする。
プレーンテキストでは、`space-between` と同じく、`space-before`、`space-after`、`align`、`end-indent` を使わない。

### HTML、EPUB、プレーンテキストの行アキ

HTML と EPUB では、行アキを、行数と同じ数の `<br/>` を持つ `<div class="blank-line">` で書く。
`<br/>` 一つが、継いだ行の高さの一行の行ボックスを作るので、CSS の規則が要らない。
`p` でなく `div` にするのは、段落スタイルの CSS と、`p + p` の `space-between` の規則を受けないためである。
行アキの直前の段落と囲みには `style="margin-block-end:0"` を、直後の段落と囲みには `style="margin-block-start:0"` を書き、行アキの側の余白を 0 にする。
段落の既定の margin と段落スタイルの前後のアキを、行アキに足さないためである（[root ADR 0398](adr/0398-styled-separators-in-manuscripts.md)）。

次の三つの位置の行アキは、何も出力しない。

- 文書（XHTML）の最初のブロックの前
- 改ページの直後（あいだに改ページの手での制御と行アキしかない位置）
- 文書の最後のブロックの後

前の二つは、EPUB の読書環境でページの先頭に来ることが決まっている位置であり、PDF の段の先頭の規則に合わせる。
最後の一つは、EPUB の読書環境が文書の境界で改ページし、文書の末尾の空きが見えないためである。
それ以外の位置で読書環境がページの先頭に置いた行アキは、そのまま空く。

プレーンテキストでは、ブロックのあいだの一つの空行に、行アキの行数だけ空行を足す。
HTML と同じ三つの位置の行アキは、何も出力しない。

## 改ページ

PDF の改ページは、`[composition]` の `page-breaking` が `"optimal"`（既定）で `page-shortfall` が 1 以上のとき、ページを必ず閉じる所で区切った区間ごとに動的計画法で選ぶ（[root ADR 0655](adr/0655-choose-page-breaks-by-dynamic-programming.md)）。
`page-breaking = "greedy"` または `page-shortfall = 0` のときは、行を版面の格子に先頭から順に詰めて決める（[golem-layout ADR 0003](golem-layout/adr/0003-pagination-and-s2.md)）。
見出しの `page-break = "recto"` は、その階層の見出しを奇数ページから始める。

### 区間ごとの動的計画法による改ページ

本を、ページを必ず閉じる原稿の改ページ（改ページ、改丁、偶数ページへの改ページと、一段組みで改ページになる改段）で区間に分け、前から順に選ぶ（[root ADR 0655](adr/0655-choose-page-breaks-by-dynamic-programming.md)）。
章の始まり、段落スタイルの `page-break` でページを改める段落、奇数ページから始まる見出しも、前のページを必ず閉じるので、その前で区間を終える。
前の区間で選んだ組み方を閉じた状態（送った図版と続きの脚注を含む）から次の区間を始め、区間をまたいだ最適は求めない。

区間の各ページでは、そのページの始めの状態から今の規則で置いたときに閉じる位置を d = 0 とし、本文の上限を d 行（d = 1 … `page-shortfall`）下げて閉じた位置を候補とする。
自由な配置では、d 行を版面の格子の行送り（`[page.grid]`）の d 倍の長さとする。
脚注の入る行と空の段かどうかの判定には、下げる前の段の行の数を使う。
置き直したときに d = 0 で出ない diagnostic が出る候補は使わず、選んだ組み方の diagnostic だけを出力する。

区間ごとに、まずページの数が最も少なく、その中で次のコスト（すべて整数）の和が最も小さい組み方を選ぶ。
同じページの数とコストの組み方が二つ以上あれば、前のページから順に比べて d の小さいほうを選ぶ。

- 区間の最後のページを除く各ページの、段ごとの本文の空いた行の数の二乗の和。改丁などのために区間の後に入る白ページは、区間のページに数えず、その前のページを最後のページとする。自由な配置では、空いた長さを版面の格子の行送りで割った商（切り捨て）を空いた行の数とする。
- 送った図版ごとに、原稿の位置から置いた位置までの距離の二乗に `figure-distance-weight` を掛けた値。`balance-spreads = true`（既定）のときは、ページ数の代わりに、原稿の位置の見開き（偶数ページとその次の奇数ページの組）から置いた見開きまでの見開きの数で量り、同じ見開きなら 0 とする（[root ADR 0656](adr/0656-optimise-page-breaks-per-spread.md)）。
- `balance-spreads = true`（既定）のときは、区間の最後のページを含まない見開きごとに、左右のページの本文の行の数の差の二乗に `spread-mismatch-weight` を掛けた値を足す（[root ADR 0656](adr/0656-optimise-page-breaks-per-spread.md)）。段組みでは段ごとの本文の行の数の和、自由な配置では本文の高さを版面の格子の行送りで割った商（切り捨て）で比べ、最初のページと相手のない最後のページには足さない。

ページを閉じた状態（`advance` の後に残る `St` のすべての項目と、待っている図版ごとの原稿の位置のページまたは見開き、`balance-spreads = true` のときは左ページを閉じたところでの本文の行の数）が等しい候補は一つにまとめ、ページの数とコストの小さいほうを残す。
一つのページで残す状態は最大 64 個とし、超えたらページの数、コスト、d の並びの順に小さいものを残す。
ただし、区間の始めから d = 0 だけで進んだ状態はいつも残す。

### 段落と連の分け方

段落は行の単位で段に分ける（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）。
段落の n 行のうち段に k 行が入るとき、段の区切りより前に置く行の数を次の順で決める。

1. 段落スタイルの `keep-all-lines` が真で k < n なら、0 とする。
2. 0 < n − k < `keep-last-lines` なら、k を max 0 (n − `keep-last-lines`) にする（寡婦行）。
3. 段落がこの段から始まり、0 < k < `keep-first-lines` なら、0 にする（孤立行）。

既定の値（`keep-first-lines` と `keep-last-lines` がどちらも 2）では、段落の最初の 1 行だけを段の末尾に残さず、最後の 1 行だけを次の段の先頭に送らない。

空の段では、この規則で一行も置けなくなる場合は、入るだけの行を置く。
そのとき、置いた最初の部分が `keep-first-lines` より少ないか、次の段に送った最後の部分が `keep-last-lines` より少なければ、その段落の範囲に notice G07113 を出す。
`keep-all-lines` の段落は、今の段に全体が入らなければ、次の段から置く。
空の段（見出しだけの段を含む）にも入らなければ、`keep-first-lines` と `keep-last-lines` で分け、notice G07112 を出す。

`keep-with-next` が N（1 以上）の段落は、`@no-page-break` と同じ仕組みで、最後の `keep-last-lines` 行（`keep-last-lines` 以下の段落と、`keep-first-lines` と `keep-last-lines` の和より短い段落は全体）を、後に続くものの最初の部分と同じ段に置く。
後が段落か連なら、その最初の部分を N 行以上に広げる。
後の段落も `keep-with-next` を持ち、その全体が最初の部分に入るときは、その後の最初の部分も足す。
足した量は、段の行の格子の数を上限とする。
罫線を持つ段落なら、まとまりの全体を、後の最初の部分と合わせて段に入る位置に送る。
ただし、空の段からは送らない。
後の最初の部分が前の最後の行と同じ段に置かれなければ、段落の範囲に警告 G07111 を出す。
`@no-page-break` と `keep-with-next` が同じ位置にあれば、一つの連動として扱って大きいほうの量を取り、守れなければ両方を報告する。

段落スタイルの `page-break` を持つ段落は、ためた改ページを適用した後に置く。

- `"column"` なら、今の段が空でなければ次の段へ進む。
- `"page"`、`"recto"`、`"verso"` なら、送った図版と続きの脚注を置いてから、今のページが空で段 0 にいれば留まり、そうでなければ次のページへ進む。
- `"recto"` と `"verso"` では、偶奇が合わなければ白ページを入れる。

`@page-break` と違い、`page-break` は空の段や空のページでは何もしない。
これは、セクションの前の改ページ（「プロジェクトの構成と import」の節）と同じ規則である。
`page-break` の段落の前の見出しは、改丁の見出しの前の見出しと同じく、後に続くものを数えずに置く。

`line-breaks = "keep"` の段落は一つの連として扱い、韻文の行を単位にして、孤立行と寡婦行の二つの規則を当てる（[docs/adr/0180](adr/0180-verse-spacing-and-stanza-breaks.md)）。
つまり、連の最初の韻文の行だけを段の末尾に残さず、最後の韻文の行だけを次の段の先頭に送らない。
送るほうが一つの韻文の行だけになる場合は、前の段の最後の韻文の行も次の段に送る。
韻文の行を折り返した行のあいだでは、段を分けない。
空の段で一つの韻文の行も置けなくなる場合は、入るだけの韻文の行を置く。
最初の韻文の行が段より高ければ、その行を段落の行と同じ規則で分ける。
見出しの直後と `@no-page-break` の前では、連の最初の 2 つの韻文の行（3 つの韻文の行の連では全体。孤立行と寡婦行の規則で 2 つだけを置けないため）を、後に続くものの量として数える（[golem-layout ADR 0021](golem-layout/adr/0021-keep-with-next-counts-widow-and-orphan.md)）。
`@no-page-break` の前の連は、段落が最後の 2 行を後に続くものと同じ段に置くのと同じく、最後の 2 つの韻文の行（3 つ以下の連は連の全体）を後に続くものと同じ段に置く（[docs/adr/0205](adr/0205-rules-added-by-the-implementation-of-adr-0180.md)）。
罫線を持つ段落は、この規則によらず、罫線を持つ段落の規則で置く。

### コードブロックの分け方

分けたコードブロックのどの部分にも、コードの行を 2 行以上置く（[root ADR 0811](adr/0811-keep-two-code-rows-at-breaks.md)）。
コードの行は、組んだ後の一行である。
折り返した続きの行と空行を含み、キャプション、ファイル名の行、`continued` の文言の行を含まない。
したがって、コードの行が 3 行以下のブロックは分けない。
下限は 2 に固定し、設定のキーは無い。

段に置く行の数は、次の順で決める。

1. その段に入る行の数を数える。この数には、最初の部分ならキャプションとファイル名の行を、後に続きがあるなら `continued` の文言の行を、どの部分でも上下の `padding` を含める。
2. 後に 1 行だけが残るなら、置く行を一行減らす。
3. コードの行が 2 行に足りなければ、その部分を次の段から置く。最初の部分なら、キャプションとファイル名の行も共に送る。

回り込みの図版の領域で切れる部分にも、同じ規則を使う。
空の段か見出しだけの段でも規則を守れなければ、入るだけの行を置き、コードブロックの範囲に notice G07113 をブロックごとに一度出す。
コードの 1 行が一ページに収まらないときの G07162 は、この規則によらない（「コードブロック」の節）。

### 見出しと後に続くもの

見出しの直後では改ページしない。
そのため、見出しは、続く見出しのすべてと、その後の段落の最初の 2 行まで（3 行の段落では全体。孤立行と寡婦行の規則で 2 行だけを置けないため）と同じ段に置く（[golem-driver ADR 0032](golem-driver/adr/0032-default-heading-styles.md)、[golem-layout ADR 0021](golem-layout/adr/0021-keep-with-next-counts-widow-and-orphan.md)）。
その段落の全体が最初の部分になり、その段落が `keep-with-next` を持つときは、`keep-with-next` が足す後の最初の部分も数える（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md) の I6 と K4）。
後がコードブロックなら、最初の部分は、キャプション、ファイル名の行、コードの最初の 2 行（コードの行が 3 行以下のブロックでは全体）である（[root ADR 0811](adr/0811-keep-two-code-rows-at-breaks.md)）。
改丁の見出しは、前の見出しの続く見出しに数えない。
改丁の見出しの前の見出しは、`@page-break` の前の見出しと同じく、後に続くものを数えない（[docs/adr/0206](adr/0206-pagination-points-the-invariants-did-not-decide.md)）。
見出しと後に続くものを合わせて段に収まらないときも、空の段からは送らない。
次の段に送ったときに、送った図版がその段の先頭を取って、見出しと後に続くものが入らなくなれば、さらに次の段に送る（[golem-layout ADR 0023](golem-layout/adr/0023-keep-with-next-after-figures-sent-on.md)）。
続く見出しと行の量には、それらの注の本文の行と、その段で最初の注なら区切りの領域を数える（[golem-layout ADR 0019](golem-layout/adr/0019-keep-with-next-counts-footnotes.md)）。
段の先頭から見出しだけを置いた段では、空の段と同じく、孤立行と寡婦行の規則で一行も置けなくなる場合は、入るだけの行を置き、入らない注の本文を次の段に続ける（[golem-layout ADR 0019](golem-layout/adr/0019-keep-with-next-counts-footnotes.md)、[docs/adr/0206](adr/0206-pagination-points-the-invariants-did-not-decide.md)）。

### 表、リスト、図版、定義リストのまとまり

PDF の表、リスト項目、定義リストの用語と最初の説明行、図版とキャプションを保つ単位は、`[composition].keep-parts` で本全体に指定する（[root ADR 0377](adr/0377-keep-book-parts.md)、[root ADR 0401](adr/0401-select-book-part-retention-units.md)）。
値は `"column"`、`"page"`、`"spread"` で、省略時は `"column"` として従来の段単位の配置を保つ。
ほかの値は G03006、文字列でない値は G03142 とする。
`"page"` では同じ物理ページの段の間、`"spread"` では同じ見開きの段とページの間で分けられる。
見開きは物理ページの 2 と 3、4 と 5 の組であり、ノンブルの表記や付け直しでは変わらない。
最初のページと、相手がない最後のページは一ページの単位である。

保持単位の境界では、次のまとまりを保つ。

- 表は行のあいだで分け、見出しの行と最初のデータ行を同じ単位に置く。上のキャプションは見出しと最初のデータ行、下のキャプションは最後のデータ行と同じ単位に置く。`"column"` では続きの段で見出しを繰り返す。`"page"` と `"spread"` では同じページの段の間で繰り返さず、新しい物理ページでは繰り返す。
- リストは項目のあいだで分け、各項目を一つの単位に保つ。入れ子の項目にも同じ規則を使う。
- 定義リストの用語は説明の最初の行と同じ単位に置く。説明の段落自身の孤立行と寡婦行の指定も引き続き使う。`"column"` では従来どおり、説明の `keep-first-lines` の行（既定では 2 行）と用語を同じ段に置く。
- 図版とキャプションは分けず、一段に置く。既存の縮小と寸法エラーの規則を保ち、キャプションに新しい分割位置は加えない。

まとまりが今の単位に収まらなければ、次の単位への移動を一度だけ試す。
空の単位にも収まらなければ、通常の分割位置を使い、G07133 の notice を一度出す。
notice は元の部品の原稿位置、種類と選んだ保持単位を示す。
空の単位から同じ条件の単位へ繰り返し送り直さず、過去の見開きの分割位置は選び直さない。
格子の配置と自由配置（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）は同じ単位と規則を使う。
自由配置で回り込む図版を含むリスト項目は、試す位置ごとに、図版と横の段落を含む項目全体をその位置の行長で組み直し、採らなかった試しの行、注、ラベルと索引の印を捨てる。
図版の縮小は「図版」の節で、表の一行とキャプションの既存の寸法エラー（G07042、G07116）は「PDF の表」の節で定める。

表を分けるときは、分け目の前に本体の行を `[tables].keep-first-rows` 行以上、分け目の後に `[tables].keep-last-rows` 行以上置く（[root ADR 0646](adr/0646-keep-two-body-rows-at-table-breaks.md)）。
どちらも既定は 2 であり、見出しの行は数えない。
そのため、本体の行が二つの値の和より少ない表は、G07171 を出す場合のほかは分けない。
分け目の後に残る行が `keep-last-rows` に足りなければ、分け目を前に戻して、後に送る行を増やす。
条件を満たす分け目が表の始まりの段に無ければ、`keep-parts` の値によらず（`"column"` でも）、表の始まりから次の段に一度だけ送る。
空の段から始まる表は送らない。
送った先にも条件を満たす分け目が無ければ、通常の分割位置を使い、G07171 の notice を表ごとに一度出す。
二つの値がどちらも 1 の本では、表を次の段に送らず、通常の分割位置で分ける。
HTML と EPUB の表には、この決まりを使わない。

一段組みでは、`"page"` と `"spread"` でも、表の見出しの行と本体の各行の組が一つの段に収まらなければならない。
見出しは続きの物理ページのたびに繰り返すので、見開きの 2 ページに見出しと行を分けても、続きのページには見出しと行の両方が要るからである。
収まらない表は G07042 で止める。

### 不変条件による検査

改ページの規則は、[docs/adr/0204](adr/0204-pagination-invariants-by-exhaustive-small-inputs.md) の「不変条件」の節の I1 から I8 として、golem-layout のテストで確かめる。
`@need-lines` と行アキの規則は、[golem-layout ADR 0025](golem-layout/adr/0025-need-lines-and-blank-lines-after-figures-sent-on.md) の「不変条件」の節の P1 から P4 と、[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md) の「不変条件」の節の P5 として、golem-layout のテストで確かめる。

段落の分け方の規則は、[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md) の「不変条件」の節の K1 から K7 として、段落の分け方の要素を足した列挙の入力で golem-layout のテストが確かめる。
この列挙は、改ページの列挙とは別の範囲として調べる（[ADR 0304](adr/0304-check-the-keep-options-up-to-4-elements-and-draw-5-every-night.md)）。
プルリクエストの CI は要素 3 個まで、毎晩の `enum.yml` は要素 4 個までのすべての入力を調べる（`GOLEM_ENUM_KEEP_DEPTH`）。
毎晩の `enum.yml` は、さらに、同じ列挙の要素 5 個の入力を 500 万、種を固定した擬似乱数で抜き取って調べる（`GOLEM_ENUM_KEEP_SAMPLES`）。
抜き取りで見つけた違反は、違反が残るかぎり要素を一つずつ取り除いた入力を表示する。

段落の囲みは、中の段落の行のあいだで段とページをまたいで分け、囲みの部分ごとに前と後の k 行を取る（「style.toml」の段落の囲みの説明）。
囲みの規則は、[ADR 0271](adr/0271-paragraph-backgrounds-and-borders.md) の「不変条件」の節として、次のテストが確かめる。

- 囲みの部分の形（B1）、囲みの k 行を含めて段からあふれないこと（B2）、空の部分がなくどの行もちょうど一つの部分に入ること（B3）は、囲みの要素を足した列挙の入力で golem-layout のテストが確かめる。
- 続く段落をまとめる規則（B4）、格子からずれないことと余白（B5、B6）、角の半径とパスが矩形の中にあること（B8、B9）は、golem-typeset のテストが確かめる。

#### 待つ図版と自ら送られる図版

P1、P3、P4 の「次のブロック」は、[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md) のとおり、待つ図版を飛ばした最初のブロックである。
述語は、改ページが待たせる図版を、入力の流れと出力だけから読む（[golem-layout ADR 0033](golem-layout/adr/0033-read-waiting-figures-from-the-placement.md)）。
前の図版がまだ置かれていない位置に書いた図版と、書いた位置のページに置けない回した図版を、待つ図版とする。
図版は、待つか、自ら送られれば、置かれるまで残る。

述語は、[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md) の「実装すること」の 3 の読み方を採らない。
その読み方は、後に書いたブロックの最初の部分より後の位置に置かれた図版を待つ図版とする。
しかし、それでは、後のブロックが次の段へ進んで先に置かれた待つ図版を見落とし、前の `@need-lines` を受け取る自ら送られる図版を待つ図版に数える。

自ら送られる図版は、流れが来た段より後の段に、直前の行アキと、残りに足りない `@need-lines` に動かされずに置かれた図版か、後に書いた図版でないブロックの最初の部分より後に置かれた図版である。
`@need-lines` が空きの前の残りで満たされても、空きの行を引いた残りに入らずに後の段へ移った図版は、`@need-lines` に動かされた図版であり、自ら送られた図版ではない（[golem-layout ADR 0044](golem-layout/adr/0044-read-the-figures-moved-by-need-lines-judged-before-spaces.md)）。

流れが来た段は、次のとおりに決める。

- 前に書いたブロックと書いた位置に置かれた図版の最後の部分の段か、その後に書いた改ページが進むページの最初の段である。
- セクションの前の改ページなら、出力が記録するセクションの最初のページの最初の段である。開始の番号の偶奇が白ページを求めれば、白ページの次のページである（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。
- 空きの前で判定した `@need-lines` で次の段へ進めば、その段である。空きが `@need-lines` の前にあっても後にあっても、同じである（[golem-layout ADR 0044](golem-layout/adr/0044-read-the-figures-moved-by-need-lines-judged-before-spaces.md)）。空きと `@need-lines` のあいだに待つ図版があっても、同じである（[golem-layout ADR 0047](golem-layout/adr/0047-spaces-before-a-waiting-figure-and-need-lines.md)）。

I2、I4、I5、I6、I8 は、[docs/adr/0206](adr/0206-pagination-points-the-invariants-did-not-decide.md) の「実装すること」の 6 の表のとおりに読む。

#### 空きの位置によらないこと

空きの位置によらないことは、[golem-layout ADR 0043](golem-layout/adr/0043-spaces-before-need-lines-are-not-counted-either.md) の「不変条件」の節の P9 として確かめる。
P9 は、空きの直後に `@need-lines` がある入力で、二つを入れ替えた入力を組み直し、すべての段の枠と記録が元の入力と同じことを求める。
[golem-layout ADR 0047](golem-layout/adr/0047-spaces-before-a-waiting-figure-and-need-lines.md) の「不変条件」の節の P9′ は、P9 を広げ、空きと `@need-lines` のあいだに待つ図版だけがある入力でも、空きを `@need-lines` の直後へ移した入力を組み直す。
同じ ADR の P11 は、そのあいだの待つ図版を空きの前に書いた入力を組み直し、待つ図版の枠を除いて、すべての段の枠と記録が元の入力と同じことを求める。
前のブロックと次のブロックのあいだに、待つ図版を飛ばして、改ページの印、`@no-page-break`、`@page-lines` がある入力は判定しない。

述語は `modules/golem-layout/test/PaginateInvariants.hs` にあり、改ページの入力と出力だけを読む。
P9 と P11 だけは、入れ替えた入力をテストが渡す改ページで組み直す。
[golem-layout ADR 0044](golem-layout/adr/0044-read-the-figures-moved-by-need-lines-judged-before-spaces.md) の「不変条件」の節の W3 は、P9（P9′ を含む）が入れ替えた入力の出力が元の出力と同じとき、述語が二つの入力から同じ待つ図版を読むことを求める。
W3 も、すべての入力のテストと抜き取りのテストで確かめる。

#### 列挙の入力

`modules/golem-layout/test/PaginateInvariantsSpec.hs` は、次の要素を並べた流れを、要素の少ない順にすべて組み、どの述語も違反を返さないことを確かめる（[docs/adr/0208](adr/0208-widen-lightweight-formal-methods.md) の 3）。

- 版面：段の行の数が 3 から 5、段の数が 1 と 2。
- 要素：段落、注を持つ段落、見出し、注を持つ見出し、改丁の見出し、1 行と C − 1 行と C 行（C は段の行の数）の図版、一行の空き、改ページ、`@need-lines 2` と `@need-lines C − 1`（[golem-layout ADR 0035](golem-layout/adr/0035-a-larger-need-lines-after-a-judged-one-is-judged-again.md)）、1 行と 2 行の行アキ。

プルリクエストの CI は要素 3 個まで、毎晩の `enum.yml` は要素 4 個まで調べる。
毎晩の `enum.yml` は、さらに、段の行の数が 3 から 8 で、段の行の数以下のすべての図版を含む流れから、要素 5 個の流れを、種を固定した擬似乱数で抜き取って調べる。
抜き取る数は、`page-breaking = "greedy"` で 500 万、`balance-columns = true`（[root ADR 0654](adr/0654-balance-column-heights-before-page-breaks.md)）で 200 万、`page-breaking = "optimal"`（[root ADR 0655](adr/0655-choose-page-breaks-by-dynamic-programming.md)）と `balance-spreads = true`（[root ADR 0656](adr/0656-optimise-page-breaks-per-spread.md)）で 100 万ずつである。
すべての入力を調べるテストと抜き取りのテストは、入力をプロセッサの数に分けて調べる。

違反があれば、最も小さい入力を表示する。
抜き取りで見つけた違反は、違反が残るかぎり要素を一つずつ取り除いた入力を表示する。
「既知の不具合」に載せた違反は、テストの中の一覧で入力の形を限って除き、除いた入力の数を固定する。
今の一覧に項目はない（[golem-layout ADR 0027](golem-layout/adr/0027-need-lines-judged-again-after-spaces.md) で最後の項目を直した）。
述語が判定しない場合はない。

行アキは、出力では後のブロックの前の空いた格子の行としてしか見えない。
そのため、捨てていない行アキが後のブロックの前に見えなければ、P3 も違反とする。
改ページに渡す図版は、段の行の数以下であることを前提とする（図版を縮める規則は「図版」の節）。

### 罫線を持つ段落

罫線を持つ段落と見出しは、前の罫線の領域、行、後の罫線の領域を合わせて一つのまとまりとして置き、改ページと改段で分けない（[golem-driver ADR 0027](golem-driver/adr/0027-paragraph-style-rules.md)）。

- まとまりが今の段に入らなければ、次の段から置く。罫線を持つ段落のまとまりが段に入るかは、格子の行の数だけで決め、注の本文の行を数えない。段落はその位置に留まり、入らない注の本文を次のページに送る。注の本文が入るかは、格子への配置でも自由な配置でも、まとまりのその行より後の行と後の罫線の領域を残して判定する。そのため、注の本文はまとまりの後の行にも後の罫線にも重ならない。
- 格子への配置でも自由な配置でも、後の罫線の領域を次のまとまり（段落か見出し）と共有するのは、次のまとまりが同じ段に入るときだけである（[root ADR 0449](adr/0449-share-rule-areas-with-ruled-headings-in-both-placements.md)）。入らなければ、後の罫線の領域はそのまとまりだけのものとしてまとまりに数え、まとまりが今の段に入らなければ次の段から置く。次のまとまりは次の段から置く。そのため、`keep-in-column = true` の後の罫線は段の外にも注の領域にも出ず、隣り合う二つのまとまりの罫線は重ならない。
- 前のまとまりが後の罫線の領域を共有するときは、前のまとまりが段に入るかの判定に、その領域を数えない。共有した領域は、後のまとまりが入るかの判定に数える。
- 罫線を持つ見出しは、見出しの行と注の本文と区切りの行に、罫線の領域（共有した領域を含む）を足して判定し、入らなければ注と罫線とともに次の段に送る。
- 見出しの直後で改ページしない規則は、続く要素が罫線のまとまりなら、その全体の行の数を数え、共有した領域はその続くまとまりに含める。
- 空の段にも入らないまとまりは、notice（G07046）を出して組む（[golem-driver ADR 0035](golem-driver/adr/0035-paragraph-rules-split-and-space-units.md)）。
  - 段落は、罫線を持たない段落と同じ規則で行を段に分け、前の罫線も後の罫線も引かず、罫線の領域の行も取らない。最初の部分は、段の最初の格子の行から始まる。
  - 分けて組んだ段落は、隣り合う罫線の領域を共有しない。直前の段落の後の罫線と直後の段落の前の罫線は、それぞれの段落だけの罫線として数える。
  - 見出しは、後の罫線を省き、それでも入らなければ前の罫線も省く。罫線を省く見出しは、前のまとまりとも後のまとまりとも罫線の領域を共有しない。後の罫線だけを省いて前の罫線を残した見出しも、前の罫線を見出しだけの罫線として数える（[root ADR 0449](adr/0449-share-rule-areas-with-ruled-headings-in-both-placements.md)）。
- 回り込む図版の脇には、罫線を持つ段落を組まない。その段落は図版の後から置き、図版の脇の残りの行は空ける。

### 原稿からの改ページ

原稿では、次の四つのコマンドでページと段を改める（[docs/adr/0017](adr/0017-forced-page-breaks.md)）。

- `@page-break`：改ページ
- `@page-break recto`：改丁
- `@page-break verso`：次の偶数ページから始める
- `@column-break`：改段

記法と置ける位置は、[markup.md](markup.md) の「改ページ」の節で定める。
改ページは意味論 IR の最上位のブロック（`ForcedBreak`）であり、ページの大きさや位置を持たない。
「次のページから始める」は文書の構造の指定であり、HTML と EPUB でも CSS の `break-before` として意味を持つためである。

引数と本体の誤りは原因ごとのコードにし、どれもエラーとして誤ったコマンドを捨てる（[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)）。
`@page-break` の位置引数が `recto` か `verso` でなければ G02058、引数が二つ以上あるかキーワード引数があれば G02165、`@column-break` に引数を書けば G02096 を出す。
どちらかに本体を書けば、本体の最初のブロックに G02097 を出す。
引数と本体の両方が誤っていれば、両方をこの順に出す。

PDF では、改ページを次のように扱う。


- `@page-break` は、今のページに何も置いていなくてもページを閉じる。中身のないまま閉じたページは白ページになるので、`@page-break` を二つ続けると白ページが一ページできる。ただし、本文を持たないページに回した図版を置いた直後の改ページは、白ページを足さない（[golem-driver ADR 0039](golem-driver/adr/0039-breaks-around-turned-figures.md)）。
- `recto` と `verso` は、今のページが空で奇数（偶数）なら何もせず、そうでなければ次の奇数（偶数）ページから続け、途中のページを白ページにする。見出しの `page-break = "recto"` と同じ規則である。
- 改段は、今の段を閉じて次の段から続ける（[docs/adr/0018](adr/0018-multi-column-layout.md)）。今の段が最後の段なら、次のページの最初の段から続ける。今の段に何も置いていなくても進むので、段の先頭の改段は空の段を一つ作る。一段組みの版面では、改ページと同じになる。
- 段組みの版面の改ページ、`recto`、`verso` は、今の段がどの段であっても、次の（奇数、偶数）ページの最初の段から続ける。今のページに残る段は空のままにする。
- 本の最後の改ページは捨てる。
- 改ページの印が続く場合は、書いた順に適用する。`@page-break` の後の `page-break = "recto"` の見出しは、改ページの後のページが偶数なら、さらに白ページを入れる。
- 送った図版と続きの脚注は、改ページの後の新しいページに置き、白ページには置かない。改丁の見出しと `@page-break recto`、`@page-break verso` では、送った図版と続きの脚注をすべて置いてから、奇数（偶数）ページを始める。改丁の見出しは、送った図版の後に置かない（[golem-layout ADR 0024](golem-layout/adr/0024-recto-start-places-figures-sent-on-first.md)、[docs/adr/0206](adr/0206-pagination-points-the-invariants-did-not-decide.md)）。
- 白ページには柱もノンブルも描かない。柱の値は改ページで変えない。

HTML と EPUB では、改ページの後の最初のブロックの要素に `data-break-before` 属性を付け、`style.css` には本で使った種類の規則だけを書く。
改段と文書の最後の改ページは、何も出力しない。
EPUB の読書環境は文書の境界で改ページし、見開きの左右も読書環境が決めるので、Golem は改丁のための白ページを足さない。
プレーンテキストは改ページを出力しない。

### 改ページの手での制御

原稿では、次の三つの印で、改ページを止めたり、位置を少しずらしたりする（[docs/adr/0030](adr/0030-manual-page-break-control.md)）。

- `@no-page-break`：ここで改ページしない。
- `@need-lines N`：残りが N 行に足りなければ、次の段から続ける。
- `@page-lines ±N`：その段の行数を増減する。

記法と規則は、[markup.md](markup.md) の「改ページの手での制御」の節で定める。
三つの印は、意味論 IR の最上位のブロック（`PageControl`）である。
`ForcedBreak` と別のブロックにしたのは、`@need-lines` と `@page-lines` が、版面の行数に依存する PDF だけの指定だからである。
行数は版面の格子の行数という抽象的な数であり、ページの大きさや位置ではない。

引数と本体の誤りは原因ごとのコードにし、どれもエラーとして誤ったコマンドを捨てる（[docs/adr/0060](adr/0060-page-break-command-codes-by-cause.md)）。

- `@no-page-break N` は 0 以上の整数を一つ指定できる。キーワード引数や余分な引数は G02096、数でない値は G02156、負数は G02103、小数部のある数は G02104 を出す（[ADR 0376](adr/0376-no-page-break-lines.md)）。
- `@need-lines` の位置引数が 1 以上の整数でなければ G02070、引数がちょうど一つの位置引数でなければ G02165 を出す。
- `@page-lines` の位置引数が符号を付けた 0 でない整数でなければ G02099、引数がちょうど一つの位置引数でなければ G02165 を出す。
- 三つのどれかに本体を書けば、本体の最初のブロックに G02097 を出す。

引数と本体の両方が誤っていれば、両方をこの順に出す。

PDF では、三つの印を次のように扱う。


- `@no-page-break` の前が段落か定義リストの用語なら、改ページは、前の末尾から指定行数（既定は 2 行）を次の段に送り、後の最初の部分と同じ段に置く。
  - 後の最初の部分は `nextNeed` と同じ量であり、3 行の段落では全体とする。その部分の行の注の本文と、その段で最初の注なら区切りの領域を含む（[golem-layout ADR 0019](golem-layout/adr/0019-keep-with-next-counts-footnotes.md)、[golem-layout ADR 0021](golem-layout/adr/0021-keep-with-next-counts-widow-and-orphan.md)）。
  - `@no-page-break` の前と後にある空き（`space-between`、`space-before`、`space-after`）の行も、後の最初の部分の量に足す。足した量は、段の行の格子の数を上限とする（[golem-layout ADR 0022](golem-layout/adr/0022-no-page-break-counts-spaces.md)）。
  - 前に残る行が 1 行以下なら全体を送る。送る行数は、指定行数と段落スタイルの `keep-last-lines`（孤立行を防ぐ最小行数）の大きい方とする。同じ位置に `keep-with-next` があれば、後の最初の部分はその行数と既定の大きい方とし、送る行数には足さない。
  - `@no-page-break 0` は追加の連動を求めない。HTML と EPUB でもこの指定から改ページを抑える属性や CSS を書かない。
  - 空の段からは送らない。
  - 前が見出しなら、見出しの規則（「見出しと後に続くもの」）のとおりに置く。前がそのほかのブロックなら、置き方を変えない。
- `@need-lines` は、改ページの印と同じくためておき、次のブロックを置く直前に、改ページの印の後で判定する。次の段へ進んだら、送った図版と続きの脚注をその段に置いた後の残りで数え直し、N 行が空くか、段が空になるまで進む（[golem-layout ADR 0025](golem-layout/adr/0025-need-lines-and-blank-lines-after-figures-sent-on.md)）。
  - 待つ図版（「図版」の節）は次のブロックに数えず、その後の、待つ図版でないブロックの直前で判定する（[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md)）。
  - 空き（改ページに渡す一行の空き。表とコードブロックの後や、`space-before` を持つ段落の前に入る）も、行アキと同じく次のブロックに数えず、判定の残りに数えない。
  - `@need-lines` の後に空きがあれば、空きの前の位置で判定する。判定した段で、空きを置いた後の残りに次のブロックの最初の部分が入れば、ブロックはその段に置く。入らずにブロックが後の段に移れば、移った段で、送った図版と続きの脚注を置いた後の残りで N 行を判定し直し、N 行が空くか、段が空になるまで進む（[golem-layout ADR 0027](golem-layout/adr/0027-need-lines-judged-again-after-spaces.md)）。
  - `@need-lines` の前に置いた空きも数えない。前のブロックの後に空きを置いてから `@need-lines` が来れば、空きを置く前の位置で、後の空きと同じく判定し、判定した段を覚える。そのため、空きが `@need-lines` の前にあっても後にあっても、結果は同じである（[golem-layout ADR 0043](golem-layout/adr/0043-spaces-before-need-lines-are-not-counted-either.md)）。
  - 空きと `@need-lines` のあいだに待つ図版があっても、空きを数えない（[golem-layout ADR 0047](golem-layout/adr/0047-spaces-before-a-waiting-figure-and-need-lines.md)）。何も置かない待つ図版は、前の空きを `@need-lines` から隔てない。一方、段に入らずに次の段へ送られる図版（自ら送られる図版）は、前のブロックとして空きを隔てる。待つ図版の前に改ページの印がたまっていれば、待つ図版が印を適用し、流れは空きのある段を離れるので、`@need-lines` は進んだ先の段の残りで判定する。
  - ブロックを挟まずに続く `@need-lines` は、大きいほうの行の数を取る。空きの前で判定した後に、より大きい `@need-lines` が続けば、合わせて増えた値を、次の空きの前か、ブロックの前で判定し直す。同じか小さい値なら、判定し直さない（[golem-layout ADR 0035](golem-layout/adr/0035-a-larger-need-lines-after-a-judged-one-is-judged-again.md)）。増えた値の前に空きを置いていれば、増えた値も、空きを置く前の位置で判定する（[golem-layout ADR 0043](golem-layout/adr/0043-spaces-before-need-lines-are-not-counted-either.md)）。
- `@page-lines` は、ためた改ページの印を先に適用してから、今の段の行数に足す。段を進めると、増減は 0 に戻る。増やした行は、版面の行の格子を行の進む方向に延ばした位置に置く。行数の上限は、行の字面が裁ち落としを除いたページの内側に収まる行の数である。増やした行と、ノンブル、柱、傍注の領域との重なりは検査しない。
- 見出しを後のブロックと離さない規則の先読みは、三つの印を飛ばす。
- 守れなかった指定は、改ページの繰り返し（S2）の最後の回の結果から、印の位置の警告にする。`@no-page-break` は G07037、`@need-lines` は G07160、`@page-lines` の切り詰めは G07161 である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- `@page-lines` で減らした段の残りより高い見出しは、置き方を変えずに、同じく最後の回の結果から、見出しの位置の notice（G07100）にする（[golem-layout ADR 0020](golem-layout/adr/0020-heading-taller-than-column.md)）。段を減らした組み方は意図したものでありうるので、ビルドを止めない。

HTML と EPUB では、`@no-page-break` の後の最初のブロックの要素に `data-break-before="avoid"` 属性を付け、本で使った場合に限り `style.css` に `break-before: avoid` の規則を書く。
`@need-lines` と `@page-lines` は、Web の媒体が版面の行の格子を持たないので、何も出力しない。
プレーンテキストは三つの印を出力しない。

### 連続ブロック命令の一般変換規則

ほかのブロックを挟まずに連続しうるレイアウト制御命令は、意味論 IR 上で次の 4 区分に分類する（[root ADR 0740](adr/0740-general-rules-for-stacked-layout-commands.md)）。
この分類は `Golem.Doc.IR` の `StackRole` と `stackRole` として定義し、評価段（`Golem.Eval.File.Block` の `collapseBlankLines` と `conflictingBreaks`）と組み立て段（`Golem.Assemble` の `blankLinesOverPage` と `ineffectiveBlankLines`）で共有する。

| 区分 | `StackRole` | 対象命令 | IR ノード | 意味上の役割 |
| --- | --- | --- | --- | --- |
| 強制改め | `RoleHardBreak` | `@page-break`、`@column-break` | `ForcedBreak` | 次の内容の開始位置を強制的に改める |
| 改め制約と段変更 | `RoleSoftControl` | `@no-page-break`、`@need-lines`、`@page-lines`、`@columns` | `PageControl` | 改ページ禁止、空き行数要求、段行数調整、段組み切り替えを行う（[docs/adr/0030](adr/0030-manual-page-break-control.md)、[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md)） |
| 垂直空き | `RoleVerticalGap` | `@blank-line` | `BlankLines` | 次の内容の前に行アキを入れる（[docs/adr/0046](adr/0046-blank-line-command.md)） |
| 内容区切り | `RoleBarrier` | `@separator`、その他の本文ブロック | `Separator` など | 描画される区切り要素または本文であり、連続の境界を断つ |

属性まとまりから制御命令を抜く際は、原稿に書いた相対順序を並べ替えずに保持し、属性コマンドは抜いた命令を飛び越えて対象ブロックに付着する。
`RoleHardBreak`、`RoleSoftControl`、`Separator` は 1 命令につき 1 つの IR ノードを出現順に生成し、評価段では統合も削除もしない。
一方、`RoleVerticalGap`（`@blank-line`）は [Golem ADR 0345](adr/0345-revise-unitless-zero-in-length-fields.md) に従い、ファイル内で `RoleSoftControl` をまたいで連続する指定を多倍長整数で加算し、合計が正なら最初の正の指定の位置に 1 つの `BlankLines` を置く。
合計が 0 なら `BlankLines` を出さずに G02254 を出し、合計が 2 の 63 乗以上なら超過した引数に G02091 を出してその連続の `BlankLines` を省く。
段落スタイルの分割禁止と連動（[root ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）は組版時に `Flow` へ展開されるため、この AST から IR の変換には含めない。

間に `RoleSoftControl` と `RoleVerticalGap` しか挟まらない並びを「同一境界の連続列」と呼び、diagnostic と削除の責務を次の 2 段階に分ける。

| 段階 | 範囲 | 規則と diagnostic コード |
| --- | --- | --- |
| 評価段（`golem-eval`） | 単一ファイル内 | 正の `BlankLines` が同一境界に 2 つ以上あれば 2 つ目以降に G02094、合計 0 なら G02254、オーバーフローなら G02091 を出す。`keepsPageBreak` が真の `PageControl` と `ForcedBreak` が同一境界にあれば G02072 を出す（`RoleSoftControl` と `RoleVerticalGap` を透過し、`RoleBarrier` で境界を断つ）。そのほかの組み合わせは出現順のまま残す。 |
| 組み立て段（`golem-assemble`） | ファイル境界横断 | `RoleBarrier`（`Separator` を含む）を境界に走査し、本末の `BlankLines` を G04009、後ろに `ForcedBreak` がある `BlankLines` を G04010（本末かつ直後改ページなら両方）、残る和がページの行数以上なら G04011 で削除する（[docs/adr/0047](adr/0047-blank-line-limit.md)）。ファイル越しの `keepsPageBreak` と `ForcedBreak` の衝突は改ページ時の未達警告（G07037）として扱う。 |

同一境界に複数の命令が現れたとき、レイアウト側は次の順で解釈する。

1. `RoleHardBreak`（`ForcedBreak`）があれば先に改ページまたは改段を適用する。
2. `ColumnSwitch` をその後の段組み設定として適用する。
3. `AdjustLines` を適用先の段に対してすべて加算する。
4. `NeedLines` は連続する中の最大値を用いて判定する。
5. `NoBreak` と正の `NoBreakLines` が複数ある場合は大きい要求量を採用する。
6. `RoleVerticalGap`（`BlankLines`）は改め、空き行数要求、段行数調整の後に次のブロックの前に置く。

### 原稿の範囲を指すアンカー

`Golem.Parser.Anchor` が公開する `anchorV1` は、原稿の UTF-8 バイト列と選択した半開区間を受け取る（[root ADR 0663](adr/0663-layout-source-map.md)）。
選択範囲を含む最も小さい CST ノードを選び、元のバイト列の SHA-256、CST の経路、そのノードに対する相対バイト区間を返す。
経路は、子の種類と、同じ種類の兄弟の中で 0 から数えた添字を根からの順に記録する。
`resolveAnchorV1` に今の原稿と経路を渡すと、対応するノードの元の UTF-8 バイト区間か、該当なしを返す。
アンカーでは CRLF を一つの改行として解析し、元のバイト範囲とハッシュを保つ。
アンカーは原稿の構文解析と同じ CST を使うので、そのバイト区間は diagnostic の範囲と同じく元の UTF-8 を指す（[root ADR 0685](adr/0685-read-manuscripts-with-crlf.md)）。

### ページの始まりの原稿の位置

`golem build` は、PDF を書くとき、同じ `build/pdf/` に `pages.json` を書く（[docs/adr/0195](adr/0195-page-start-positions-of-pdf.md)）。
`pages.json` は、PDF の各ページの最初の行が、原稿のどのファイルの何行何列から始まるかを表す。
エディタは、`pages.json` を読んで、改ページの位置の印を原稿に出す。
`golem preflight` は PDF をファイルに書かないので、`pages.json` も書かない。
ディスクに書く prod ビルドで PDF を対象に選び、エラーで今回の PDF を書けなければ、前の `build/pdf` と `pages.json` を片付ける（[ADR 0326](adr/0326-discard-stale-pdf-after-build-errors.md)）。
`--force-print` のビルドは、`build/pdf` を書きも消しもしない（「[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)」の節）。
dev ビルド、`golem check`、`golem preflight`、PDF を選ばないビルドでは前の PDF を残す。
片付けるビルドでも、前に書き出せた PDF の控えは `build` の外に残る（「[書き出せた PDF の控え](#書き出せた-pdf-の控え)」の節）。

`pages.json` は、ページの順に、ページごとに一つのオブジェクトを並べた配列である。
配列は diagnostics と同じく一行に書き、改行で終える。
オブジェクトのキーは、`page`、`file`、`line`、`character` の順に並ぶ。

- `page`：PDF の何ページ目か（1 から数える）。
- `file`：原稿のファイルのパス。`--format json` の diagnostics の `file` と同じく、プロジェクトのルートからの相対パスである。
- `line`：LSP の位置（`Position`）と同じく、0 から数える行。
- `character`：LSP の位置と同じく、0 から数える、行の先頭からの UTF-16 のコード単位の数。UTF-16 は LSP の既定の単位であり、golem-lsp もクライアントが UTF-8 を申し出なければこの単位を使う。

`--format json` の diagnostics の `line` と `column` は、1 から数えるコードポイントの数なので、`pages.json` とは単位が違う。

```json
[{"page":1,"file":"chapters/01.gm","line":0,"character":0},{"page":2,"file":"chapters/01.gm","line":3,"character":17},{"page":3}]
```

ページの最初の行は、ページの段を順にたどった最初の行（本文の行、見出しの行、コードブロックの行、表の行）である。
柱、ノンブル、脚注、傍注、図版は、行に数えない。
行を持たないページ（白ページ、図版だけのページ）のオブジェクトは、`page` だけを持つ。

位置は、その行の最初の字が原稿のどこにあるかである。
改ページが段落の途中にあれば、段落が原稿の何行にまたがっていても、エスケープを含んでいても、その字の位置を示す。
原稿にない字（見出しの番号、リストの印、式の値）は飛ばし、その行で原稿にある最初の字の位置とする。
ルビ、縦中横、注の印のように要素から生まれる字は、その要素の始まりの位置を持つ。
その行のブロックの中に原稿の位置を持つ字がないとき（目次の項目、表のファイルから読んだセル、番号だけの行）は、ブロックの始まりを位置とする。
見出しのように範囲が長さを持たないブロックでは、同じファイルの字をブロックの中とみなす。

ページの最初の行がコードブロックの行なら、位置は次のとおりとする（[docs/adr/0218](adr/0218-page-starts-inside-code-blocks.md)）。

1. その行がコードブロックの最初の部分（キャプション、ファイル名の行、最初の行を含む部分）にあれば、コードブロックの始まりとする。
2. 2 番め以後の部分の最初の行で、そのコードの行が原稿の位置を持てば、その行の最初の字の位置とする。折り返した続きの行なら、続きの行の最初の字の位置である。
3. 2 のコードの行が空の行なら、そのコードの行の範囲の始まりとする。
4. 2 のコードの行が原稿の位置を持たなければ（`@listing`、プラグインが返したコード、Emet の関数が作ったコード）、コードブロックの始まりとする。

行番号、差分の印、折り返しの印、注釈の印、続きの印（`continued`）は、原稿にない字なので飛ばす。
タブは原稿の一字として数える。
コードの行の位置は、意味論 IR の `CodeLine` の範囲とテキストを、段落のテキストと同じく照らして決める。

位置を出すために、行分割の箱（`BoxContent`）は、`bcSource` とは別に、箱の最初の字の原稿のバイトの位置（`bcAt`）を持つ。
コードの行の箱の `bcAt` は、その行（折り返した続きなら続き）の最初の字の位置を持つ。
意味論 IR のテキスト（`Text`）は、原稿の改行やエスケープの `\` を落とした文字列と、原稿の範囲を持つ。
golem-driver は、テキストの字を、その範囲の原稿のバイト列に、前の字の後から順に照らして位置を決める。
照らせない字を含むテキスト（式の値など）は、すべての字を原稿にない字とする。
行分割、字形の選択、描画はこの位置を読まないので、位置を持っても PDF は変わらない。
`pages.json` は原稿と組版の結果だけで決まり、ほかの出力と同じく同じ入力から同じバイト列になる（[docs/adr/0002](adr/0002-determinism.md)）。

### 組版結果と原稿の対応表

`golem build` に `--source-map` を付けると、印刷用の PDF を書くとき、同じディレクトリに `layout-map.json` を書く（[root ADR 0663](adr/0663-layout-source-map.md)）。
`--source-map` を付けないビルドと比べて、PDF と `pages.json` のバイト列は変わらない。
`layout-map.json` は PDF と同じ組版結果から作り、PDF と同じときに書くので、エラーで PDF を書かないときは書かない。
画面用の PDF（`pdf-screen` と、`base` が画面用の名前付き PDF）には書かない。
対応表を出す印刷用 PDF では、ページを描くたびに後続処理に必要なグリフの情報を求め、詳しい描画記録への参照を外す。
描画を隠す指定を含む本、カラーグリフを平坦化する本とゲラでは、既存の描画経路を使う（[root ADR 0823](adr/0823-release-per-page-glyph-records-after-compaction.md)）。
フォントを確かめてから書くビルドも、`--source-map` に従って同じ `layout-map.json` を書く（[root ADR 0773](adr/0773-write-the-source-map-in-font-checked-builds.md)）。
`--font-approval --staging-dir DIR` のビルドは作業先の印刷用 PDF の隣に書き、ktav で確かめるビルドはプロジェクトの `build/` の印刷用 PDF の隣に書く。
どちらのビルドも、フォントの確認を通らずに PDF を書かないときは、`layout-map.json` も書かない。

ファイルは UTF-8 の JSON で、各オブジェクトのキーを UTF-8 のバイト列の昇順に並べ、空白と末尾の改行を置かない。
整数は十進で書く。
版 1 のキーは `inputs`、`mode`、`pages`、`pdfSha256`、`runs`、`version` である。

- `version`：1 である。
- `pdfSha256`：同じディレクトリの PDF のバイト列の SHA-256 を、小文字の十六進で書いたものである。
- `mode`：本組の組版結果では `final`、[ゲラ](#ゲラ) では `galley` である。
- `inputs`：組版の入力を、論理名と内容の SHA-256 の組（`name`、`sha256`）にして、論理名の UTF-8 の順に並べる。論理名は、原稿が `manuscript:<パス>`、設定が `settings:manifest.toml` と `settings:style.toml`、プラグインを宣言したプロジェクトの `plugins.lock` が `settings:plugins.lock`、プロジェクトの `.wasm` の拡張が `extension:<名前>`、埋め込んだフォントが `font:<パス>`、組版器が `typesetter:golem` である。URL から取得する拡張は、`plugins.lock` が内容のハッシュを固定する。パスはプロジェクトのルートからの相対パスで、区切りをスラッシュとし、大文字と小文字と Unicode の列を保つ。ルートの外のフォントはファイル名とする。`typesetter:golem` の内容は Golem のバージョンの文字列である。
- `pages`：PDF の物理ページの順に、白ページと生成物だけのページも含めて、ページごとに一つのオブジェクトを並べる。
- `runs`：描いたクラスタの列である。後に述べる。

ページのオブジェクトは、次のキーを持つ。
矩形は、回転前の PDF の既定のユーザー空間の絶対座標で、左、下、右、上の順の整数四つであり、ポイントを 65536 倍した値である。
トンボと塗り足しの分を差し引かない。

- `mediaBox`、`trimBox`：PDF のそのページの `MediaBox` と `TrimBox` である。
- `folds`：`[page]` に `panels` か `folds` を書いた本の、`mode` が `final` のときだけ持つ（[root ADR 0797](adr/0797-draw-fold-marks-from-panel-widths.md)）。縦の折りの x 座標の配列 `x` と、横の折りの y 座標の配列 `y` のオブジェクトで、座標は `trimBox` と同じである。どちらの配列も小さい順に並べ、sp で同じ値になる折りは一つにまとめる。`y` は下から上へ増える PDF の座標であり、上端から測る `style.toml` の `y` とは向きが逆である。そのページに当てはまる折りだけを、仕上がりの外の位置も含めて並べ、`--marks` と `fold-marks` の値によらず出す。
- `writingMode`：本文の組み方向で、`horizontal` か `vertical` である。
- `columnRects`：そのページの本文の段の矩形を、[docs/adr/0018](adr/0018-multi-column-layout.md) の読み順（横組みは左から右、縦組みは上から下）に並べる。配列の長さが段数で、一段組は一要素、空の段も一要素とする。索引のように段組みを変えたページでは、その段組みの段とする。
- `firstRunByColumn`、`starts`：`columnRects` と同じ長さの配列で、添字は段の番号から 1 を引いた値である。段の始まりの run の `id` と、その原稿の位置を置く。
- `pageStart`：ページの本文の始まりの原稿の位置である。

`runs` は、描いたクラスタを、ページの順に、ページの中では読み順に並べる。
ページの中の読み順は、段の行を段の順に置き、その後に傍注、柱とノンブル、フレームの行を置く。
見開きのフレームの行を相手のページにもう一度描いたものは、記録しない。
クラスタは、文字を持つ字形と、その後の文字を持たない字形をまとめたものである。
縦中横は、全体を一つのクラスタとする。
各 run は、次のキーを持つ。

- `id`：0 からの通番である。
- `page`：1 からのページの番号である。
- `column`：`Nat | null` であり、1 からの段の番号か、段に属さない柱、ノンブル、傍注、テキストフレームの行では `null` とする（[root ADR 0708](adr/0708-runs-outside-columns-and-copies-in-the-source-map.md)）。各ページでは、段に属す run を先に並べ、段に属さない run をその後に置く。
- `lineId`：本文の run を持つ行に、その最初の本文の run の順に 0 から振った番号である。本文でない run では `null` とする。同じ `lineId` の run の矩形をまとめると、行の位置になる。
- `rect`：クラスタの字形の仮想ボディを送りの方向に並べた矩形である。送りの方向の長さは送り幅の和であり、送りに直交する方向は、横組みではベースラインの 0.12 em 下からの 1 em、縦組みでは中心線の左右に 1/2 em ずつである。座標の取り方はページの矩形と同じである。
- `role`：クラスタの種類であり、`body`、`ruby`、`copy`、`generated` のいずれかとする（[root ADR 0708](adr/0708-runs-outside-columns-and-copies-in-the-source-map.md)）。次の順で最初に当てはまる役割を選ぶ。

  | run | 役割 |
  |---|---|
  | 柱、ノンブル | `generated` |
  | ルビの読み、圏点 | `ruby` |
  | 表の見出し行を後のページにもう一度描いたもの、目次の行 | `copy` |
  | 原稿の出典を持たないもの | `generated` |
  | それ以外 | `body` |

  `copy` の run は、原稿の位置を持つが、`firstRunByColumn`、`starts`、`pageStart` の起点にはしない。
- `sources`：クラスタの字の原稿の位置を、原稿の順に並べる。要素は、原稿の名前（`file`）と、始まり（`start`）と終わり（`end`）の位置である。位置は、改行の変換前の UTF-8 のバイト位置（`byte`）と、0 から数えた行（`line`）と UTF-16 の列（`column`）を持つ。原稿の改行は LF か CRLF であり、CRLF は二バイトで一つの改行として行を進め、その直後を次の行の列 0 とする（[root ADR 0685](adr/0685-read-manuscripts-with-crlf.md)）。隣り合う字の位置は一つにまとめるので、合字と縦中横は構成する字の範囲を一つ持つ。見出しの番号、箇条書きの記号、注の印のように原稿に由来しない字の `sources` は空である。

字の原稿の位置は、評価の前から字ごとに持った原文の位置（[root ADR 0663](adr/0663-layout-source-map.md)）を、行分割と描画を通して運んだものである。
段落や CST のノードの先頭への切り下げ、文字列の再検索、行長からの推定はしない。
ルビの親文字は、親文字がテキストだけからなるときに、字ごとの位置を持つ。
コードブロックの行は、原稿の行をそのまま書いた場合に、字ごとの位置を持つ。
字ごとの位置を決められないクラスタ（割注など）は、その要素の範囲を `sources` に一つ持ち、始まりの位置を持たない。

`firstRunByColumn` には、段の読み順で最初の、原稿の位置を持つ本文の run の `id` を置く。
柱、ノンブル、ルビの読み、再掲、原稿に由来しない行頭の飾りは、段の始まりにしない。
`starts` には、その run の最初の字を含む原稿の拡張書記素クラスタの直前の位置を、原稿の名前（`file`）と位置（`position`）の組で置く。
その run の最初の字の位置が決められないときは、`id` を残し、`starts` の要素を `null` にする。
本文のない段では、`id` と `starts` の要素をともに `null` にする。
`pageStart` は、`firstRunByColumn` が `null` でない最初の段の `starts` の要素と同じ値であり、そのような段がなければ `null` である。
したがって、第一段が空で第二段から本文が始まるページの `pageStart` は、第二段の始まりである。
明示の改段と改ページも、行長による改段と改ページも、同じ手順で始まりを決める。

同じ入力を別のディレクトリや別の並列度で組んでも、`layout-map.json` のバイト列は同じである。

### 全体のページ番号の記録

`--source-map` を付けた印刷用の PDF のビルドは、`layout-map.json` と同じフォルダに `page-values.json` も書く（[root ADR 0830](adr/0830-build-only-the-open-sheet-in-the-language-server.md)）。
この記録は、シートだけを組む `golem/sheetPdf`（「[シートの PDF](#シートの-pdf)」の節）が、ほかのシートのページ番号とシートの始まりの位置を知るために読む。
PDF と `layout-map.json` のバイト列は、この記録を書いても変わらない。
名前付きの PDF 出力とゲラでは書かない。

ファイルは UTF-8 の JSON で、次のキーを持つ。

| キー | 値 |
| --- | --- |
| `version` | 形の版。`1` |
| `inputs` | 入力の名前と、その中身の SHA-256 の組。入力の範囲と名前は `layout-map.json` と同じである。`typesetter:golem` の値だけは、ハッシュではなく Golem の版の文字列とする |
| `labels` | 原稿のラベルと、そのラベルのあるページの組 |
| `marks` | 柱と索引の印と、その印のあるページの組。印の名前は `<パス>#<始まり>-<終わり>` で、同じ範囲の二つめからは `-<順番>` を続ける |
| `headings` | 見出しの配列。`sheet` は原稿のパス、`index` はその原稿の中の 0 からの順番、`page` は見出しのあるページ |
| `sheets` | シートの配列。`path` は原稿のパス、`first` は最初のページ、`startsPage` は改ページによってページの先頭から始まるか（前のシートがページをちょうど埋めただけのときは `false`）、`pages` はページ数 |

ページは、次のキーを持つオブジェクトである。

| キー | 値 |
| --- | --- |
| `physical` | 1 から数えた、本の中のページの順番 |
| `shown` | 紙面に出る形のページ番号 |
| `number` | ページラベルの番号 |
| `notation` | 番号の表記。セクションが表記を決めていないときは書かない |
| `sectionFirst` | そのページのセクションの、最初のページの `physical` |

`number`、`notation`、`sectionFirst` は、シートの二ページめからの番号を続けて数えるために使う。

### ビルドの計測

`golem build` に `--timings FILE` を付けると、ビルドの各処理の経過時間と取得できた GHC RTS の GC 統計を、プロジェクト外の新規 JSON ファイルに書く（[root ADR 0683](adr/0683-build-profiler.md)）。
計測の指定と測定値は、成果物、diagnostic、文書 ID、インスタンス ID には一切影響しない。

`--timings FILE` は一度だけ指定できる。
相対パスは起動時の作業ディレクトリから解決する。
親ディレクトリが存在しない場合、リンクを解決した親がプロジェクトと同じかその配下にある場合、出力先に既存のファイルやシンボリックリンクがある場合、空文字または `-` の場合は、ビルド前に終了コード 2 で拒む。

出力は UTF-8 の JSON 一行で、末尾に LF を一つ置き、`schema`（`"golem.build.timings.v1"`）、`golemVersion`、`profile`（`"dev"` か `"prod"`）、`result`（`"ok"` か `"error"`）、`root`、`rts` の順にキーを並べる。
`root` とその子孫の区間は `phase`、`targets`、`elapsedNs`、`selfNs`、`children` を持ち、`elapsedNs` は `selfNs` と直下の子の `elapsedNs` の和に等しい。
共通処理の `targets` は空配列とし、ターゲット固有の処理には対象を `html`、`epub`、`text`、`markdown`、`pdf`、`pdf-screen` の順で重複なく並べる。
書き出せた PDF の控えを残す処理は、`pdf.keep` の区間として測る（[root ADR 0800](adr/0800-keep-the-last-good-pdfs-outside-build.md)）。
GHC の RTS 統計が有効なときは `rts` に `allocatedBytes`、`gcs`、`majorGcs`、`gcCpuNs` の差を出し、取得できないときや値が逆行したときは `null` とする。

ビルド結果と diagnostic を確定した後に同じ親ディレクトリの一時ファイルへ書き、既存の宛先を置換しない操作で公開する。
計測や書き出しに失敗したときは、標準エラー出力に理由を一行書き、元の終了コードが 0 のときだけ 1 に変える。

#### 段の内訳

`--timings FILE` に `--timings-detail` を添えると、評価と組版の段の内訳と CPU 時間も `FILE` に書く（[root ADR 0801](adr/0801-record-build-stages-in-detail.md)）。
段ごとの並列数、GC の時間、処理した中間表現の値の数も書く（[root ADR 0831](adr/0831-record-parallelism-and-ir-counts-of-stages.md)）。
成果物、diagnostic、終了コードは、このオプションの有無で変わらない。
`--timings` のない `--timings-detail` と、二度以上の `--timings-detail` は、ビルド前に終了コード 2 で拒む。

`schema` は `"golem.build.timings.v3"` になり、`result` と `root` の間に、同時に動ける Haskell のスレッドの数の上限 `capabilities` が入る。
どの区間も、`selfNs` と `children` の間に、`cpuNs`、`selfCpuNs`、`runnableNs`、`gcElapsedNs`、`gcCpuNs`、`parallelism`、`runnableParallelism`、`ir` をこの順で持つ。
`cpuNs` は、区間の間にプロセス全体が使った CPU 時間で、並列のワーカーと GC の分を含む。
`selfCpuNs` は、`cpuNs` から直下の子の `cpuNs` の和を引いた値である。
CPU 時間が逆行したときと、子の和が親を超えたときは、計測の失敗とする。

`runnableNs` は、プロセスの OS のスレッドが、CPU で動いていたか、CPU の空きを待っていた時間の和である。
macOS では `proc_pid_rusage` の `ri_runnable_time` を、Linux では `/proc/self/task/*/schedstat` を読む。
ほかの環境と、値が逆行した区間では `null` になる。
Linux では、終わったスレッドの時間が和から消えるので、値が小さく出ることがある。

`gcElapsedNs` と `gcCpuNs` は、区間の中で GC に使った経過時間と CPU 時間である。
`--timings-detail` を付けた `golem build` は、GHC の RTS の統計を有効にして始まるので、`rts` も `null` にならない。
統計を取れない環境では、二つとも `null` になる。

`parallelism` は `cpuNs` を、`runnableParallelism` は `runnableNs` を、`elapsedNs` で割り、小数第 2 位に丸めた数である。
`elapsedNs` が 0 の区間では `null` になる。
二つの数は、次のように読み分ける。

| `parallelism` | `runnableParallelism` | 読みかた |
| --- | --- | --- |
| 低い | 低い | 同時に動かせる仕事が足りない |
| 低い | 高い | 仕事はあり、OS が CPU を割り当てていない |
| 高い | 高い | 仕事が並列に動いている |

上の区間に、次の区間が加わる。

| 区間 | 親 | 測る処理 |
| --- | --- | --- |
| `evaluate.load` | `evaluate` | 原稿と設定の読み込みと、構文解析 |
| `evaluate.extensions` | `evaluate` | Emet の関数の読み込みと、プラグインの読み込み |
| `evaluate.assets` | `evaluate` | 画像や表などの素材と、文献の読み込み |
| `evaluate.static` | `evaluate` | S0 の前に行う静的な検査 |
| `evaluate.s0` | `evaluate` | 全ファイルの S0 |
| `evaluate.s1` | `evaluate` | 本のフィルタと S1 |
| `layout.round` | `pdf.layout` | S2 の一周。周ごとに一つ |
| `layout.compose` | `layout.round` | 単位の組み立て（文字の組み立てと行分割） |
| `layout.flow` | `layout.round` | 組み立てた単位を本文の流れに並べる処理 |
| `layout.paginate` | `layout.round` | ページ割り付け |
| `pdf.draw` | `pdf.prepare` | 割り付けたページの描画 |
| `pdf.serialize` | `pdf.write` | PDF のバイト列の作成 |
| `pdf.sourceMap` | `pdf.write` | `layout-map.json` の作成と書きだし。`--source-map` を付けたときだけ |
| `measure.walk` | 対象の区間と同じ | 直前の兄弟の区間の結果を、もう一度最後までたどる処理 |
| `measure.count` | 対象の区間と同じ | 前にある、`measure.walk` でない兄弟の区間の `ir` を数える処理 |

行わなかった段の区間は書かない。
版面が `alignment = "free"` の本で図版に本文を回り込ませると、流れに並べながらページに割り付けるので、その割り付けは `layout.flow` に入る。
[名前付き PDF](#名前付き-pdf) は `pdf.write` の区間を持たないので、`pdf.serialize` と `pdf.sourceMap` もない。
どの区間にも入らない処理は、親の `selfNs` と `selfCpuNs` に残る。

`pdf.serialize` と `pdf.sourceMap` を除く段は、結果を最後まで評価してから終わり、その直後に `measure.walk` を置く。
段の値から `measure.walk` の値を引くと、結果をたどる費用を除いた時間を見積もれる。
関数など、最後まで評価しない値は、実装のコメントに理由とともに書く。
この評価のため、`--timings-detail` を付けたビルドは、付けないビルドより遅い。
`--timings` だけのビルドは、計測のための評価をせず、CPU 時間、スレッドの時間、値の数も調べない。

`ir` は、段が処理した中間表現の値の数を、種類ごとに `{kind, processed, made, reused}` で並べた配列である。
`processed` は段の入力に含まれる数、`made` は段が新しく作って結果に入れた数、`reused` は前の周かキャッシュの値をそのまま結果に入れた数である。
どれも入力と結果に含まれる値の数で、遅延評価で実際に評価した回数ではない。
その種類の値を扱わない側は 0 とし、数えない区間では空の配列とする。

| 区間 | `processed` | `made` と `reused` |
| --- | --- | --- |
| `evaluate.s0` | なし | `document.node` |
| `evaluate.s1` | `document.node` | `document.node` |
| `layout.compose` | `document.node`、`unit`、`item` | `unit`、`composition`、`item`、`line`、`line.box`、`line.glue`、`line.penalty` |
| `layout.flow` | `composition`、`line` | `setLine`、`flow`、`lineBox` |
| `layout.paginate` | `flow`、`lineBox` | `pageInterval`、`page`、`column`、`slot` |
| `pdf.draw` | `page`、`column`、`slot`、`setLine` | `page`、`content`、`mark`、`glyph` |
| `pdf.serialize` | `page`、`content`、`mark`、`glyph` | `pdf.operator` |
| `pdf.sourceMap` | `sourceRun` | `sourceRun` |

種類の意味は次のとおりである。

| 種類 | 数える値 |
| --- | --- |
| `document.node` | 位置を持つ、文書のブロック、インライン、数式の行など |
| `unit` | 組版の単位。見出し、段落、図版、空きなど |
| `composition` | 単位を組んだ結果。`made` は組み直した単位、`reused` は使い回した単位の数 |
| `item` | 行に分ける前の、段落の箱、空き、ペナルティ。表とコードは含まない |
| `line` | 組んだ行。注、傍注、キャプション、表のセルの行を含む |
| `line.box`、`line.glue`、`line.penalty` | 組んだ行の中の箱、空き、ペナルティ |
| `setLine` | 本文の流れで番号を付けた行と、表のセルの行 |
| `flow` | ページに割り付ける項目。まとまりと、その中の項目をどちらも数える |
| `lineBox` | ページの割り付けに渡す行 |
| `pageInterval` | ページ分割を最適化する区間 |
| `page`、`column`、`slot` | ページ、段、段に置いたもの |
| `content`、`mark`、`glyph` | ページの内容、描画の命令（入れ子を含む）、配置したグリフ |
| `pdf.operator` | ページの内容のストリームの演算子。Form XObject の中は含まない |
| `sourceRun` | 対応表の一項目になる、描いた文字のまとまり |

`pageInterval` は、`alignment = "free"` の本と、回り込みのフレームがある本では、数えずに 0 とする。
`layout.paginate` の `page`、`column`、`slot` が `reused` に入るのは、周の全体を使い回したときだけである。
`pdf.operator` を数えるために、PDF をもう一度メモリの中で作る。

### ゲラ

`golem build --galley` は、本組とは別の割り付けで組んだゲラの PDF と、その対応表の `layout-map.json` を `build/galley` に書く（[root ADR 0662](adr/0662-galley-output.md)）。
ゲラは校閲のためのもので、本組の図版や段組が変わっても、行送りと書き込みの余白が変わらないように組む。
`build/` のほかのディレクトリには書かないので、本組の成果物はそのまま残る。
`--galley` は、`--target`、`--source-map`、`--snapshot-stdin` と一緒には使えず、一緒に書くと終了コード 2 で止まる。
ゲラを PDF/X-4 の入稿物としては扱わず、本組の出力に赤字を写さない。
ゲラもフォントを埋め込む PDF なので、`--check-font-licenses` か `check = "ktav"` があれば、[単体ビルドのフォント許諾](#単体ビルドのフォント許諾) の検査を通してから書く（[root ADR 0777](adr/0777-check-galley-fonts-with-ktav.md)）。

#### ゲラの書式

ゲラの書式は、同梱の `galley/style.toml`（リポジトリでは `modules/golem-project/data/galley/style.toml`）を既定値とし、プロジェクトの `style.toml` の `[galley]` が書いたキーだけを、キーごとにその値で上書きする。
例えば `[galley]` に `font-size-pt = 12` だけを書けば、ほかのキーは標準の値のままになる。
標準のゲラは、A4 の縦、横組み一段、本文 11 pt、行送り 18 pt、上下左右の余白 20 mm で、右の余白の内側に赤字の欄 40 mm と、本文との間隔 5 mm を取る。

| キー | 値 | 標準の値 |
| --- | --- | --- |
| `paper` | 用紙。`[page]` の `size` と同じ判型の名前 | `"A4"` |
| `writing-mode` | 組み方向。`horizontal` か `vertical` | `"horizontal"` |
| `columns` | 段数。1 以上の整数 | `1` |
| `font-size-pt` | 本文の大きさ。ポイントの正の数 | `11` |
| `line-height-pt` | 行送り。ポイントの正の数 | `18` |
| `margin-mm` | 上、右、下、左の余白。ミリメートルの正の数四つの配列 | `[20, 20, 20, 20]` |
| `redline-width-mm` | 赤字の欄の幅。ミリメートルの正の数 | `40` |
| `redline-gap-mm` | 本文と赤字の欄の間隔。ミリメートルの正の数 | `5` |

値の形が合わないキーは G03424、`[galley]` にないキーは G03006 で、どちらも `style.toml` を読むときに値やキーの位置で拒む。
本組は `[galley]` を読まないが、`style.toml` の検査は本組のビルドでも行うので、本組のビルドもこの二つで止まる。
書式を重ねた結果、行送りが本文の大きさより小さいか、本文の領域に一行の字数か行数が 1 も残らない場合は、ゲラを組むときに `[galley]` の位置（`[galley]` がなければ `style.toml` の先頭）に G03424 を出す。

本文の領域は、用紙から上下左右の余白を除き、さらに右から赤字の欄と間隔を除いた残りである。
赤字を載せないときも、赤字の欄は空けたままにする。
横組みでは、一行の字数を、領域の幅から段間を引いて段数と本文の大きさで割った数の切り捨てとし、行数を、領域の高さから本文の大きさを引いて行送りで割った数の切り捨てに 1 を足した数とする。
縦組みでは、字数を領域の高さから、行数を領域の幅から、同じ式で求める。
段間は、二段以上のときに本文の大きさの 1 字分とする。
版面は、上の余白と左の余白に合わせて置く。

#### ゲラの組み方

ゲラは、本組と同じ評価の結果を組むので、原稿の評価、参照、字形とフォントは本組と同じになる。
`[page]` の版面だけをゲラの書式で置き換え、片ページの版面とする。
段落スタイルと文字スタイルは、名前も定義もそのまま使う。
本組に固有のものは使わない。
マスターページ（柱とノンブル）、テキストフレーム、傍注の欄、出力インテント、トンボを使わず、図版の回り込みもしない。
図版は、`[figures]` の `number` で書いた図の番号と代替テキストを全角の角括弧で囲んだ一段落（既定の書式では `［図1-1　<代替テキスト>］`）にする。
番号のない図版は番号の代わりに `図` を書き、代替テキストが空の図版は代わりにファイルのパスを書く。
テキストフレームの段落は、引用と同じく本文の流れに置き、傍注は脚注にする。
本文、注、見出しは、こうして読み順に並ぶ。

各ページの本文の行には、そのページの中で 1 から数えた行番号を添える。
本文の行は、段の中に描いた行で、表の見出し行を後のページにもう一度描いたものを除く。
行番号は 9 pt で、横組みでは本文の左 2 mm に右揃えで置き、縦組みでは行の上に置く。

`layout-map.json` は、[組版結果と原稿の対応表](#組版結果と原稿の対応表) と同じ形で、`mode` を `galley` とする。
`inputs` には、本組の対応表と同じ入力に加え、同梱の `galley/style.toml` を `settings:galley/style.toml` として、載せた赤字の元を、スナップショットなら `redlines:snapshot`、チケットなら `redlines:<パス>` として並べる。
赤字だけのページも `pages` に置き、その段には本文の run が無い。

ゲラの PDF の文書 ID は、`[galley]` を除いた `style.toml`、解決した書式、載せた赤字の内容から作る。
したがって、`[galley]` を書かない場合と、標準の値をすべて書いた場合とで、ゲラの PDF のバイト列は同じになる。
本組の PDF の文書 ID も `[galley]` を除いた `style.toml` から作るので、`[galley]` を変えても本組の PDF のバイト列は変わらない。
同じ赤字なら、`.golem/redlines/` から載せた場合とスナップショットから載せた場合とで、ゲラの PDF のバイト列は同じになる。
ゲラは `.golem/cache/galley/` に章ごとの評価（`eval`）、行分割（`flow`）、ページ割り付けのチェックポイント（`paginate`）を保存し、原稿、依存する参照、フォント、拡張と解決済みのゲラの書式の内容ハッシュが一致する章を再利用する。
ページ割り付けは変更した章から組み直し、後に続く入力と繰り越しの状態が一致する位置から再利用するため、前に組んだゲラの有無で PDF と `layout-map.json` のバイト列は変わらない。

#### 欄外の赤字

`--show-redlines` は、ゲラの右の欄に未解決の赤字を載せる。
`--show-redlines` は `--galley` と一緒にだけ使え、指定がなければ赤字を読まない。
`--galley-redlines FILE` は、`--galley` と `--show-redlines` の両方があるときだけ使える。
`--galley-redlines` がなければ、[赤字の検査](#赤字の検査) と同じ手順で `.golem/redlines/` のチケットを読み、status が open で位置が確定したものを載せる。
G09116 に当たるチケット、位置が確定していない open のチケット、プロジェクトの原稿でないファイルを指すチケット、`created_at` が RFC 3339 でないチケットが一つでもあれば、その ID と理由を G07171 にして、ゲラを書かない。
`--galley-redlines` があれば、`.golem/redlines/` を読まず、渡したスナップショットの赤字だけを載せる。

チケットから載せる赤字の本文は、種別（提案、コメント、疑問）、括弧に入れた意図、提案なら「修正前」→「修正後」、ほかの種別なら `suggestion_text` があるときだけ「：」に続けたその文字列である。
起票者の表示名には、チケットの `author` の `name` を使う。

スナップショットは UTF-8 の JSON の版 1 で、`version`、`files`、`tickets` のちょうど三つのキーを持つ。
`files` は、プロジェクトのルートからの原稿の相対パスを、その原稿の SHA-256 の小文字の十六進に対応させる表である。
`tickets` の各要素は、`id`、`file`、`start`、`end`、`author`、`created_at`、`text` のちょうど七つのキーを持つ。
`start` と `end` は原稿の UTF-8 のバイトの半開区間で、`created_at` は RFC 3339 の時刻である。
次の場合は、ID か原稿のパスと理由を G07171 にして、ゲラを書かない。
スナップショットが読めない場合、原稿の SHA-256 が一致しないかプロジェクトにない場合、`files` にない原稿を指す場合、ID が重複する場合、範囲が原稿の外にあるか逆向きである場合、時刻が RFC 3339 でない場合である。

赤字は、範囲の字を描いた本文の行のうち、読み順で最初の行に結ぶ。
範囲が空の挿入は、直後の字の行に結び、原稿の末尾ではその直前の字の行に結ぶ。
範囲の字が一つも本文に描かれていない赤字は、その範囲の位置に G07171 を出して、ゲラを書かない。
赤字は、結んだ行の順、範囲の始まりの順、ID の順に 1 から番号を振る。

各赤字は、番号、`[山田 12/11]` の形の起票者と日付、本文を続けた文字列を、9 pt、行送り 12 pt で、赤字の欄の幅で字ごとに折り返して置く。
日付は、`created_at` に書いた日付の月と日で、その時刻のオフセットのまま読み、端末のタイムゾーンに直さない。
赤字は結んだ行の高さに置き、前の赤字と重なるときは前の赤字の下に送る。
結んだ行から赤字の欄へ、赤の引き出し線を引く。
欄の下の余白までに収まらない行は、本文の後に足す赤字だけのページに、ページの順に送る。
送った最初の行には `<番号> 続き` を前に付けるので、番号は欄とページの両方に残る。
欄に一行も入らない赤字は、引き出し線の端に番号だけを置く。
赤字と行番号は、組み終えたページに重ねて描くので、本文の位置もページの割り付けも変わらない。

## 行分割

PDF 経路の段落は、Knuth と Plass の方式で行に分ける（[golem-layout ADR 0001](golem-layout/adr/0001-knuth-plass-line-breaking.md)）。
不良度、罰点、適合度の分類、許容度による段階の切り替えは、TeX と同じ式で量る。
行の罰点も TeX と同じであり、`\linepenalty` に当たる値と不良度の和が 10000 以上になる行では、その和の二乗の代わりに 100000000 を使う（[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)）。

### 行の調整と追い込み

段落スタイルの `line-adjustment` が既定の `"pull-in-first"` の段落では、行の調整で追い込みを優先する（JLReq の 3.8.2、[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)）。
足りない幅が負（行を縮める）で、その量がグルーの縮みの合計以下の行は、不良度を 0、適合度の分類を decent とする。
グルーの縮みには、約物の空き、和欧間、欧文の語間の空白のすべてを同じに数え、欧文の字幅の圧縮（[golem-layout ADR 0005](golem-layout/adr/0005-microtypography.md)）は含めない。
ほかの行は TeX の式で量る。
ほかの行とは、グルーの縮みだけでは足りず字幅の圧縮を足して収まる行、伸ばす行、ちょうどの行、収まらない行である。

そのため、追い込める箇所では、詰める行の罰点が行の罰点の最小になり、空ける行より選ばれやすくなる。
ただし、段落の全体で罰点を最小にする方式は変えないので、詰めた行の後の行が大きく空く場合は追い出しを選ぶことがある。
詰める量の上限は、アキ量のセットの最小が決める。

一方、`"balanced"` の段落は、詰める行と空ける行を同じ式で量る。

### 伸びの上限

段落スタイルに `stretch-limit` の値 m を書いた段落では、決まった分割の行を置くとき、グルーを伸ばす比を m/1000 で頭打ちにする（[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)）。
具体的には、行に足す伸びの合計を、行の伸びの合計の m/1000 倍で頭打ちにし、頭打ちにした量を「詰める順と空ける順」の空ける順で配る（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
頭打ちにした行は、行長に足りない分を行末に残して行頭にそろい、縦組みでは行の頭にそろう。
行分割の判定（不良度、罰点、段階、送り出し）は変えず、頭打ちにした行を diagnostic で報告しない。

m の大きさの目安は、すべてのグルーに同じ割合で配ったときの空きで示せる。
既定のアキ量のセットでは、次の量まで空くことに当たる。

| `stretch-limit` | 仮名と漢字のあいだ | 和欧間（最適の四分に足す量） |
| --- | --- | --- |
| 1000 | 1/10 em | 1/4 em |
| 2500 | 1/4 em | 5/8 em |

ただし、実際には段に分けて配るので、先の段のグルー（欧文間隔、和欧間）は、この割合より先に限度まで空く。

上限で置き方が変わらない行もある。
両端を揃えない段落の行は、グルーが伸びないので変わらない。
段落の最後の行は、段落の終わりのグルーが伸びを受け持つので、`align = "fully-justified"` の段落の最後の行のほかでは変わらない。

### 詰める順と空ける順

決まった分割の行を置くときは、詰める量と空ける量を、JLReq の 3.8.3 と 3.8.4 の順に段に分けてグルーに配る（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
段に並べる単位は、グルーの種類である。
行分割の項目のグルーは、それを作った空きの種類を持つ。
種類は次の表の上から順に当てて、最初に当たるものとする。

| 種類（`shrink-order` と `stretch-order` の名前） | グルー |
| --- | --- |
| `word-space` | 語間の空白（本文の中のコードと上付き、下付きの範囲の空白を除く） |
| `middle-dot` | 前か後ろの字が中点類である空き |
| `brackets` | 始め括弧類の前、終わり括弧類の後ろの空き |
| `comma` | 読点類の後ろの空き |
| `full-stop` | 行中の句点類の後ろの空き |
| `paragraph-start` | 段落の先頭の空き（後ろの字の分類によらない） |
| `japanese-western` | 和文の字と欧文の字のあいだの空き |
| `between-characters` | ほかの和文の字のあいだの空き（仮名と漢字の前の伸び） |

どれにも当たらないグルー（本文の中のコードの空白、段落の終わりのグルー）は、名前を持たない種類とする。

段の並びは、段落スタイルの `shrink-order` と `stretch-order` で決まる。
書いた段を書いた順に並べ、どの段にも書かれていない種類（名前を持たない種類を含む）を一つの段にまとめて最後に置く。
既定の詰める順は JIS X 4051 の四つの段であり、句点類の後ろと段落の先頭の空きは最後の段になる。
`shrink-order = []` の段落は、すべてのグルーを同じ割合で詰める。
行末の約物の空きは箱の端の固定の量なので、どの段にも入らない。
段の限度はアキ量のセットの最小と最大であり、既定のセットでは字間の伸びの限度は 1/10 em である。

詰める行は、字幅の圧縮が取り分を取った残りを、前の段から、その段のグルーの縮みの合計まで、縮みに比例して詰める。
すべての段で詰めても残る行ははみ出し、すべてのグルーを縮みの限度まで詰める。

空ける行は、前の段から、その段のグルーの伸びの合計まで、伸びに比例して空ける。
すべての段で限度まで空けても残る量は、伸びが正のすべてのグルーに、そのグルーの文字の大きさに比例して足すので、どのグルーも同じ em の数だけ広がる（JLReq の 3.8.4 の d）。
グルーの文字の大きさは、アキ量のセットの空きでは空きの量を決めた大きさ、語間の空白ではその空白の文字の大きさである。
伸びが正で大きさを持つグルーがない行では、残る量を伸びに比例して足す。
段落の終わりのグルーのある行は、そのグルーがすべての伸びを受け持つ。

順が変えるのは、行の置き方だけである。
行分割の判定はグルーの伸びと縮みの合計だけを読むので、順を変えても行の分け方とページは変わらない。
順は HTML と EPUB には書き出さない。

### はみ出す行と追い出し

最後の段階（はみ出す行を許す段階）では、不良度が 10000 未満の行を許容度の範囲として、罰点が最小の分割を探す。
不良度が 10000 の行は、この段階でも罰点の比較では採らない。
不良度が上限の 10000 に達する行は罰点も上限で頭打ちになり、数文字だけの行と行長に近い行を区別できないためである。

分割の候補が幅を持つ罰点（パターンの分綴のハイフン、本文の中のコードの改行の印）のとき、その幅を足すと行長からはみ出す行は、その候補では終えない。
ただし、その幅を除けば行長に収まるなら、同じ行の始まりから後ろの候補で行を終える道は残す（[golem-layout ADR 0036](golem-layout/adr/0036-record-what-the-implementation-of-0034-decided.md)）[^mark-width]。
TeX は、この場合にも行の始まりの候補を捨てる。

行長に収まる分割がなくなった位置では、収まらない箱を次の行へ送り出し、その前のいちばん後ろの分割の候補で行を終える（JLReq の追い出し）。
送り出した行は、伸びの許すかぎり字間を空けて行長にそろえ、分割はその行の後ろからやり直す。
空ける量は、「詰める順と空ける順」の空ける順で段に分けて配る（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）。
段落スタイルに `stretch-limit` を書いた段落では、上限を超える分を行末に残す（「伸びの上限」）。
伸びるグルーのない行（一字だけの行、一つの欧文の語だけの行）は、行長に足りないまま行頭にそろえる（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md)）。

たとえば、段落の途中に分割できない長いインラインのコードがあり、その前の文字列とともに一行に収まらない場合、コードの前までで行を終え、コードを次の行の先頭に置く。
ただし、本文の中のコードは `-` と `.` の連なりの後でも改行できる（[golem-layout ADR 0045](golem-layout/adr/0045-break-inline-code-after-hyphens-and-full-stops-to-avoid-loose-lines.md)）。
そのため、`attest-build-provenance` のような長いコードでも途中で分けられ、その前の行の字間が空きにくい。

はみ出す行を作るのは、行長に収まる分割の候補がない場合に限る。
候補がないのは、次の二つの場合である。

- 一つの箱が行長より長い場合
- 行頭禁則、行末禁則、分離禁止（「文字クラスと分割禁止の組」の連数字、省略記号、参照の番号の組を含む）で分けられない箱の並びが、行長より長い場合

はみ出した行は、禁則を破って分けない（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md)）。

はみ出す行は、PDF をターゲットに含む `golem build` が、描いた行ごとに G07105 の警告で報告する（[docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)）。
はみ出しを測る位置の箱が改行しない範囲（「改行しない範囲」）の箱なら、G07105 の代わりに G07122 の警告で報告する（[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
G07122 の重大度、位置、量の書き方は G07105 と同じである。

- **量**：行の自然な幅から、縮みの合計（字形の圧縮を含む）と行長を引いた量である。行分割がはみ出す行とみなす条件と同じ式（`lineOverflow`）で求める。1sp でもはみ出せば報告し、量は mm で小数点以下 2 桁に切り上げて書く。
- **位置**：行の箱を行頭から順に見て、終わりが行長を超える最初の箱の最初の字（長さ 0）である。その箱が原稿にない字（見出しの番号、目次の題など）の箱である行と、終わりが行長を超える箱がない行では、その行を含む原稿のブロックの位置とする。
- **重大度**：dev と prod の両方で警告であり、PDF を書く。notice ではないので、`silence-notices` では抑制できない。

`golem check`、LSP、HTML、EPUB、プレーンテキストでは報告しない。
`golem preflight` は、同じ行をプリフライトの検査 `overfull-lines`（G09013）でも報告する（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。

### 和文の禁則と分離禁止

和文の字のあいだの改行は、JLReq の禁則に従う。
行頭禁則の文字の前と、始め括弧類の後ろでは改行しない（JLReq の 3.1.7、3.1.8）。
行頭禁則の文字は、終わり括弧類、ハイフン類、区切り約物、中点類、句点類、読点類、繰返し記号であり、`kinsoku = "strict"` では長音記号と小書きの仮名も含む。

分離禁止文字（`—`、`―`、`…`、`‥`、`〳`、`〴`、`〵`）は行頭禁則の文字に含まれないので、行頭に置いてよい。
ただし、分離禁止文字どうしのあいだでは改行しない（JLReq の 3.1.10）。
そのため「……。」は、「……」の前で改行してよく、「…」と「…」のあいだと「…」と「。」のあいだでは改行しない。
U+2015 HORIZONTAL BAR も分離禁止文字に含め、`――` を U+2014 の `——` と同じく二字のあいだで分けない（[golem-layout ADR 0016](golem-layout/adr/0016-ellipsis-before-full-stop.md)）。

和文の字に隣り合う ASCII の括弧（`(`、`)`、`[`、`]`、`{`、`}`）にも、括弧の禁則だけを当てる（[ADR 0650](adr/0650-apply-bracket-kinsoku-to-ascii-brackets.md)）。
ASCII の括弧は欧文の字に分類されるので、JLReq の分類のままでは禁則を受けない。
そこで、ASCII の `(`、`[`、`{` は、前の字が和文の字（JLReq の分類で欧文でない字）なら始め括弧類として扱い、その後ろで改行しない。
同じく、ASCII の `)`、`]`、`}` は、後の字が和文の字なら終わり括弧類として扱い、その前で改行しない。
そのため、`文字(かな)文字` は `(` と `か` のあいだと `な` と `)` のあいだで改行せず、`(` の前と `)` の後では今までどおり改行してよい。
空白を挟む括弧（`文字 (abc) 文字`）と、欧文の語の中の括弧（`f(x)`）は、和文の字に隣り合わないので、今までどおり欧文の語の一部として扱う。
ASCII の括弧の禁則も、ほかの行頭禁則と行末禁則と同じく、語間の空白とコードの空白の分割の候補に当てる。
そのため、`文字( かな` と `かな )文字` は空白で改行しない。
本文の中のコードと URL の中の括弧にも当てない。
和欧間の空き、括弧の字幅、アキ量のセットで使う字の分類は変えない。

行頭禁則と行末禁則は、語間の空白と、欧文の語の明示のハイフンの後の分割の候補にも当てる（[golem-layout ADR 0028](golem-layout/adr/0028-kinsoku-across-spaces-and-explicit-hyphens.md)）。
一方、分離禁止は隣り合う字にだけ当てる。
たとえば、`あ「 い` の `「` の後の空白と、`あ 〜` の `〜` の前の空白では改行せず、`… …` は空白で改行してよい。
空白を改行の位置から外しても、空白の幅と伸縮は変えず、和欧間の空きとアキ量のセットの空きを足さない。

名前付きの禁則の集合（`kinsoku-set`）を選んだ段落では、`kinsoku` の強さで決まる行頭禁則と行末禁則から集合の除く字を外し、足す字を加える（[root ADR 0675](adr/0675-custom-kinsoku.md)）。
候補の後の書記素が行頭禁則なら、または前の書記素が行末禁則なら、その候補を除く。
書記素は箱の原稿の字のままで比べ、ルビと縦中横の箱は字の種別だけで判定する。
語間の空白と明示のハイフンの後の候補にも、同じ集合を当てる。
集合の除去は行頭禁則と行末禁則だけを外し、分離禁止、書記素の内部、明示の改行、強制の配置の規則は変えない。
縦組みと横組みの本文、注、傍注、図表の見出しと表、フレームと続きの枠で同じ判定を使う。
HTML と EPUB の閲覧環境には、PDF と同じ位置での改行を強いない。

本文の中のコードの空白にも、行頭禁則と行末禁則を同じく当て、分離禁止は当てない（[golem-layout ADR 0038](golem-layout/adr/0038-kinsoku-across-spaces-of-inline-code.md)）。
コードの空白は、`lkCode` の空白から作ったグルーとして見分け、空白の前の箱か後の箱がコードの外の箱でも判定する。
`[code: 「 a]`、`[code: a 」]`、`[code: 漢 。]` は空白で改行せず、`[code: … …]` は空白で改行してよい。
消した候補の位置でも、コードの空白は伸び縮みしないままである。

### 語の頭のアポストロフィ

欧文の語の箱の最初の字が U+2019 で、つないだ語の中の次の字が字か数字（一般カテゴリが L か Nd）なら、その U+2019 は語の頭のアポストロフィとし、行頭禁則を当てない（[golem-layout ADR 0030](golem-layout/adr/0030-apostrophes-at-word-starts-are-not-closing-brackets.md)、[ADR 0283](adr/0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md)）。
つないだ語は、あいだにほかの項目を挟まずに続く欧文の語の箱の字をつないだものである（[ADR 0280](adr/0280-breaks-between-latin-word-boxes-follow-the-joined-word.md)）。
次の字は、結合文字を除いて数える。
箱が U+2019 と結合文字だけなら、次の字は後に続く欧文の語の箱の最初の字であり、後に続く箱がなければ次の字はない。

そのため、`aaa ’tis` と `aaa ’90` は空白で改行してよく、`aaa ’[strong: tis]` も同じである。
一方、`aaa ’` と `aaa ’.` の `’` は、終わり括弧類として空白で改行しない。
区間の外と欧文の区間で同じ規則を当て、本の言語は見ない。
和文の区間の `’` は欧文の語の箱に入らないので、終わり括弧類のままである。

### 語間の空白をまとめる規則と捨てる規則

続く語間の空白は、インラインの境目をまたいでも一つのグルーにまとめる（[ADR 0284](adr/0284-merge-spaces-on-both-sides-of-an-inline-boundary.md)）。
あいだに項目を作らない部品（索引の印などのアンカーと、ソフトハイフン）だけを挟んで続く空白も、続く空白とみなす。
残すのは前の空白であり、グルーの幅と伸縮は前の空白の見た目（字の大きさ、字送り）で決まる。
そのため `x [strong: y\ ] z` の `y` と `z` のあいだは、一つのテキストの `y z` と同じく語間の空白一つである。
ただし、注の印のように箱を作るインラインを挟んだ空白は、まとめない。
本文の中のコードの空白もまとめないので、コードの空白とコードの外の空白が続くときは二つのグルーになる。

段落の終わりと強制改行の前の語間の空白は、行分割の前に捨てる（[golem-layout ADR 0032](golem-layout/adr/0032-drop-word-spaces-before-the-end-of-a-paragraph.md)）。
空白と行の終わりのあいだに箱がなければ捨て、あいだに内容を描かないコマンド（索引の印など）があっても捨てる。
空白の前に置いた、改行を禁じる罰点も捨てる。

本文の中のコードの空白も、同じく捨てる（[golem-layout ADR 0037](golem-layout/adr/0037-drop-spaces-of-code-before-the-end-of-a-paragraph.md)）。
コードの背景は最後の箱の終わりまで塗るので、コードの最後の空白は紙面では背景の外の空きになるためである。
ここでも、コードの空白は `lkCode` の空白から作ったグルーとして見分け、グルーの形では見分けない。
伸び縮みしないグルーでも、コードの空白でないもの（アキ量のセットの空きなど）は捨てない。
全角の空白（U+3000）は和文の字なので捨てない。

捨てるのは行分割の項目だけであり、原稿の字は変えない。
HTML、EPUB、プレーンテキストには空白を書く。

### 文字クラスと分割禁止の組

文字クラスの一覧は、JLReq の付録の文字クラス一覧に合わせ、次の字を足してある（[golem-layout ADR 0049](golem-layout/adr/0049-align-the-character-classes-and-unbreakable-pairs-with-jlreq.md)）。
U+2985 `⦅` は始め括弧類、U+2986 `⦆` と U+301E `〞` は終わり括弧類、U+FF5E `～` はハイフン類、U+2E3A `⸺` と U+2E3B `⸻` は分離禁止文字である。
足した字は、行頭禁則、行末禁則、分離禁止、アキ量のセットの空きを、その分類のとおりに受ける。
半角形の字（U+FF61 から U+FF9F）は分類せず、漢字等として組む。

隣り合う字の次の四つの組でも改行しない。
初めの三つは JLReq の 3.1.10 に従う組であり（[golem-layout ADR 0049](golem-layout/adr/0049-align-the-character-classes-and-unbreakable-pairs-with-jlreq.md)）、四つめは参照の語と番号を一つに読ませるための組である（[ADR 0653](adr/0653-keep-ref-numbers-with-the-preceding-character.md)）。

- **連数字**：アラビア数字（U+0030 から U+0039 と、全角の U+FF10 から U+FF19）どうし。横組みだけに当てる。ただし、全角の数字は漢字等なので、縦組みの全角の数字の並び（`１２３`）は、「数と単位」の規則で既定では字のあいだで分けない（[ADR 0282](adr/0282-record-what-the-implementations-of-adr-0274-and-0275-decided.md)）。
- **前置省略記号と数**：前置省略記号（JLReq の cl-12 の `¥`、`$`、`£`、`#`、`€`、`№` と、全角の `￥`、`＄`、`￡`、`＃`）と、その後のアラビア数字か漢数字（`〇一二三四五六七八九十百千万億兆`）。
- **数と後置省略記号**：アラビア数字か漢数字と、その後の後置省略記号（JLReq の cl-13 の 32 字と、全角の `％`、`￠`）。
- **参照の番号と前の漢字等**：`[ref-number]` が組む番号の最初の字と、原稿でその直前にある一字。直前の一字が漢字等（JLReq の cl-19）のときだけ当て、仮名、約物、空白の後の参照には当てない。そのため、`図[ref-number f]`、`式[ref-number e]`、`定理[ref-number t]` は「図」「式」「理」と番号のあいだで分けない。番号の文字列の中は、ほかの規則のとおりに分けてよい。`[ref-title]` と `[ref-page]` には当てず、地の文に直に書いた `図1-1` の「図」と「1」のあいだにも当てない。

初めの三つの組により、`１２３`、`￥１００`、`100％`、`三〇％`、`１０℃` は字のあいだで分けない。
半角の数字と記号（`100%`、`$100`）は一つの欧文の語の箱なので、もともと字のあいだでは分けない。

四つの組は、分離禁止と同じく隣り合う字にだけ当てる。
語間の空白とコードの空白を挟む組（`１００ ％`）には当てない。
本文の中のコードと URL の箱どうしのあいだにも当てず、ルビの箱の端の字は字として見ない。

四つの組と分離禁止文字どうしの字間は、行の調整で伸ばさない（[ADR 0362](adr/0362-unbreakable-spacing.md)、[ADR 0653](adr/0653-keep-ref-numbers-with-the-preceding-character.md)、JLReq の 3.1 の「行の調整処理で字間を空ける処理に使用しない箇所」）。
段落のアキ量のセットで決まる字間の幅と縮みは保ち、伸びを 0 にする（アキの最大を最適の値にする）。
組み込みのセットにも、`[aki-sets.<名前>]` で定義したセットにも同じく当て、セットの書き方は変えない。
組を決める字の分類と境界は、改行の判定と同じものを使う。
組の外側の字間（`１漢` の `１` と `漢` のあいだなど）は、選んだセットのとおりに伸びる。
連数字の組は横組みだけに当てるので、縦組みの全角の数字のあいだ（`１２` の `１` と `２` のあいだ）も、選んだセットのとおりに伸びる（[ADR 0396](adr/0396-record-that-adr-0362-changed-the-stretch-of-adr-0049-b6.md)）。
縦組みでこの字間を既定で分けないのは、「数と単位」の規則の罰点（`number-unit-penalty`）による。
この字間の伸びは、罰点の値に関わらない。
前置省略記号、後置省略記号、連数字は `CharClass` の値ではなく、アキ量のセットの分類の名前も変えない。

IPA の字は、JLReq の文字クラスにも欧文にも入れず、`CharClass` の `Phonetic` とする（[root ADR 0601](adr/0601-typeset-ipa-as-a-class-of-its-own.md)）。
`Phonetic` の字の範囲と組み方は、「結合文字と異体字セレクタ」の節の IPA の語の規則に従う。
`charClass` の表は、[root ADR 0250](adr/0250-character-class-tables-instead-of-list-membership.md) の参照実装と、すべてのコードポイントで一致する。


### 数と単位

数とその後の単位や助数詞は、行末と次の行頭に分けない（[ADR 0275](adr/0275-keep-numbers-with-the-units-after-them.md)）。
隣り合う字の組で、前の字がアラビア数字（半角と全角）、後の字の分類が仮名か漢字等のとき、その位置の分割の候補の罰点を `[composition]` の `number-unit-penalty` にする。
`100円`、`3人`、`2026年`、`１０冊`、`3つ`、`5パーセント` の数と次の一字のあいだが当たり、次の一字の後（`2026年｜に`）は分けてよい。
漢数字（`三人`）には当てない。

罰点の置き方は、値で変わる。
既定の 10000 では、その位置を分割の候補にしない。
10000 より小さい値では、その値を罰則とする幅 0 の罰点の項目を置く。
あいだに空きのグルーがあれば、罰点の項目をグルーの前に置き、グルーは候補にしない。
どちらの場合も、空きのグルーの幅と伸び縮みは変えない。

`number-unit-penalty` は、ほかの規則で改行しない位置を改行できる位置にはしない。
JLReq の 3.1.10 が分割禁止とする組（連数字、前置省略記号と数、数と後置省略記号）と、禁則で分けない位置では、`number-unit-penalty` によらず改行しない。
改行しない範囲（文字スタイル `no-break`）の中でも、`number-unit-penalty` によらず改行しない。

規則は隣り合う字にだけ当て、語間の空白とコードの空白を挟む組（`100 円`）には当てない。
本文の中のコードと URL の箱どうしのあいだにも当てず、ルビの箱の端の字は字として見ない。
縦組みでも横組みと同じに当てる。
全角の数字は漢字等なので、縦組みの `１２３` の字のあいだも、この規則で既定では分けない（[ADR 0282](adr/0282-record-what-the-implementations-of-adr-0274-and-0275-decided.md)）。

数と単位の組を分けないために行長に収まる分割がなくなった行は、ほかの禁則で分けられない行と同じく G07105 で報告し、はみ出しを測る位置の箱が改行しない範囲の箱なら G07122 とする。
規則は HTML と EPUB には書き出さないので、ブラウザーは数と和字のあいだで分けうる。
人名や熟語のように一続きに読ませたい語句は、書き手が文字スタイル `no-break` で包む（`docs/markup.md` の文字スタイルの節）。

### 二倍ダッシュ

和文の中で全角のダッシュ（`U+2014` と `U+2015`、混ざってもよい）が二字以上続いたもの（二倍ダッシュ）は、一つの箱にする（[docs/adr/0172](adr/0172-continuous-double-dashes.md)）。
箱の送りは、ダッシュの字数 × 全角であり、フォントのダッシュの送り（Noto Serif JP の `U+2014` は 0.89 字）にはよらない。
そのため二倍ダッシュは、横組みでも縦組みでも、ちょうど二字分の長さになる。
箱の両端は分離禁止文字として扱うので、前後の空きと改行の規則は一字のダッシュと同じであり、箱の中では改行しない。
トラッキングは、箱の後ろに一度だけ足す。

連なりに入るダッシュには限りがある。
ルビ、圏点、文字スタイル、色の境目では連なりを切る。
結合文字（異体字セレクタなど）の付いたダッシュは連なりに入れない。
一字のダッシュと、欧文の語に含まれるダッシュ（[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)）は、二倍ダッシュの箱にせず、ほかの字と同じく組む。
対象の文字は golem-layout の `joinedDashes` の一つの一覧にまとめてある。

PDF では、二倍ダッシュの各ダッシュを一字ずつシェイピングし、箱の中の一字分の区画に一つずつ描く。
フォントの二倍ダッシュの合字（Noto Serif JP の `ccmp`）は使わない。
各ダッシュの字形は、線の範囲（字面の枠）が区画にちょうど重なるように、テキストの行列で送りの方向にだけ拡大縮小する。
そのため、線と線がつながり、線の両端が箱の両端に一致する。
線の太さと、送りに直交する方向の位置は変えない。
縦組みでは、縦書き用の字形があればそれを縦の方向に、なければ横組みの字形を回転して描く規則（「フォント」の節）のまま、回転の前の字形の送りの方向に拡大縮小する。
字形はフォントの字形のまま埋め込むので、抜き出した文字列は原稿のダッシュのままである。
線のない字形のダッシュは拡大縮小せず、区画の始まりに描き、notice（G07101）で知らせる。

HTML、EPUB、プレーンテキストは、ダッシュの文字をそのまま書き出す。

### 明示のハイフン

欧文の語に書かれたハイフンとダッシュの直後は、一回目の段階から分割の候補にする（[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)）。
一回目の段階で除くのは、パターンによるハイフネーションの候補だけである。
対象は U+002D（ハイフンマイナス）、U+2010（ハイフン）、U+2013（en ダッシュ）、U+2014（em ダッシュ）であり、U+2011（改行しないハイフン）の後ろは候補にしない。
候補を置くのは、語の中でこれらの文字の連なりの前と後ろに一文字以上ある場合だけである。
`-5` の後ろや `pre-` の後ろには置かず、`a--b` では連なりの最後の文字の後ろにだけ置く。
分けたときに新たなハイフンは足さず、行末には語に書かれたハイフンやダッシュがそのまま残る。

禁則でも候補を消す。
候補の後の字が行頭禁則の文字なら、またはハイフンかダッシュと後の字がどちらも分離禁止文字なら、候補を置かない（[golem-layout ADR 0028](golem-layout/adr/0028-kinsoku-across-spaces-and-explicit-hyphens.md)）。
`a—”` は `—` の後で分けず、`[lang en: …—…]` は `—` と `…` のあいだで分けない。
両用の文字（「原稿の中の言語」の節の「両用の文字」）は、欧文の区間でも、その字の和文の文字クラスで判定する。

罰則は `[composition]` の `explicit-hyphen-penalty` で決め、既定値は TeX の `\exhyphenpenalty` と同じ 50 とする。
値は −9999 から 10000 までで、10000 にするとこの候補を置かない。
明示のハイフンで分けた行が続くと、パターンによるハイフンと同じく連続するハイフンの罰点を加える。

語が文字スタイル、言語の区間、リンク、引用の印の境目で二つ以上の箱に分かれても、明示のハイフンの候補は、箱の字をつないだ語と同じ位置にだけ置く（[ADR 0280](adr/0280-breaks-between-latin-word-boxes-follow-the-joined-word.md)）。
あいだにほかの項目を挟まずに続く二つの欧文の語の箱のあいだには、つないだ語でそこがハイフンとダッシュの連なりの直後の候補の位置なら明示のハイフンの罰点を置き、ほかの境目には何も置かない。
ダッシュの前、連なりの途中（`a-` と `-b`）、U+2011 の後、引用符とアポストロフィの前後では分けない。
箱がハイフンとダッシュの連なりで始まり、前に続く欧文の語の箱があって、つないだ語で連なりの前に字があるときは、箱を連なりの後でも切って同じ罰点を置く。
そのため `[strong: aaaa]—bbbbbbbbbb` は `—` の後で分けうるが、`—` の前では分けない。
罰点の値と禁則は語の中の明示のハイフンの候補と同じであり、区間の外でも区間の中でも同じ規則で決める。

境目の規則には、つないだ語を使わないものもある。
リンクの語は一つの箱のままとし、切らない。
パターンの分綴は、つないだ語ではなく箱ごとに当てる。
カーニングも箱をまたがないので、連なりの後で切った位置（`—` と後の字のあいだ）のペアにはかからない。

U+2010 と U+2013 は、引用符や em ダッシュと同じく、言語の区間の外では、どちらかの側の最も近い文字が欧文の文字なら欧文の語に含める。
区間の中では、区間の言語で決める（「原稿の中の言語」の節）。
最も近い文字は段落の字の並びで探し（[ADR 0283](adr/0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md)）、探し方は「原稿の中の言語」の節の「両用の文字」に書く。
そのため `lime‐tree` や `1990–2000` は一つの語として組み、和欧間の空きを入れない。
和文に挟まれたハイフン類は、行頭禁則の文字として一字ずつ組む。

### 欧文の語の分綴

分綴のパターンは、語の言語から引く（[ADR 0276](adr/0276-hyphenate-words-by-the-patterns-of-their-language.md)）。
区間の中の語は区間の言語のパターンで、区間の外の語は本の言語のパターンで分綴し、同梱のパターンのない言語の区間の語はパターンで分綴しない。
本の言語に同梱のパターンがなければ（`ja` など）、区間の外の語は英語（en-US）のパターンで分綴する。
言語とパターンの対応は、「原稿の中の言語」の節の「分綴」に書く。

ハイフンやダッシュを含む語は、明示のハイフンの直後で要素に分け、要素ごとに Liang のパターンを当てる（[docs/adr/0179](adr/0179-lines-ending-in-explicit-hyphens.md)）。
パターンに渡すのは、要素の最初の字（Unicode の文字の一般カテゴリが L の字）から、その後の最初の字でない文字の前までであり、パターンはハイフンも句読点も見ない（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md)）。
要素の前の字でない文字（引用符など）と、後の文字（末尾のハイフンとダッシュの連なり、句点、読点、引用符、アポストロフィの後など）は、分綴した最初の部分と最後の部分に戻す。
前に 2 字、後に 3 字を残す規則（字の数は言語ごとに違う。「原稿の中の言語」の「分綴」の節）は、パターンに渡した字だけを数える。
この数え方は、TeX の The TeXbook の付録 H の規則と同じである。

たとえば、`table.` は `ta` と `ble.` に、`“table”` は `“ta` と `ble”` に分けられ、`I’ll` は分綴しない。
`co-ordinate` は `co` と `ordinate` に分けてパターンを当て、`co-` の後ろと `ordinate` の中（`or-di-nate`）で分けられる。
`well-known` の `well` と `known` は短いので、`well-` の後ろでだけ分けられる。

要素の中の候補は、パターンによるハイフネーションの候補と同じく罰則を 50 とし、二回目の段階から使う。
そのため、一回目の段階で収まる段落では、明示のハイフンの後ろでだけ分ける。
`explicit-hyphen-penalty` が 10000 で語を一つの箱にする場合と、U+2011 を含む要素は分綴しない。
TeX は明示のハイフンを含む語を分綴しないので、この点は TeX と異なる（[TeX と InDesign との差異](differences-from-tex-and-indesign.md#明示したハイフンを含む語の分綴)）。

`_` を含む欧文の語（リンクの語を除く）は、パターンで分綴せず、`_` の連なりの後（語の最初と最後の連なりを除く）で、ハイフンを描かずに改行できる。
罰点は 100 である（[golem-layout ADR 0031](golem-layout/adr/0031-line-breaks-after-low-lines-in-identifiers.md)）。
`THIRD_PARTY_LICENSES` は `THIRD_` と `PARTY_` の後で分けられ、`__init__`、`_private`、`foo_` は分けない。
語が明示のハイフンも含むなら（`foo_bar-baz`）、明示のハイフンの後の候補も置く。
`explicit-hyphen-penalty` が 10000 でも、`_` の連なりの後の候補は置く。

### URL とリンクの中の改行

URL の文字（文字スタイル `url` の文字）は、どこで行を分けても行末にハイフンを描かない（[docs/adr/0182](adr/0182-external-links.md)）。
`url` の文字は `code` と同じ経路で箱に分け、パターンの分綴をかけない。
行を分けてよいのは、空白と、`/.@!_|;>]),?&'+=#:` のどれかの字の後であり、`/` の並びと `https:` の後の `//` の中では分けない（[golem-layout ADR 0018](golem-layout/adr/0018-url-line-breaks.md)）。
罰点は `/` の後が 0、ほかの字の後が 100 である。
`-` の前と後、`%` の後では分けない。

リンク（`[link]` と、文書の中のリンク）の中の欧文の語は、語の中で行を分けない（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md) の文書の中のリンクも `lkLink` を持つ）。
パターンの分綴をせず、原稿に書いたハイフンとダッシュの後でも分けない。
空白、和文の字のあいだ、リンクの中に入れ子にした `url` の文字の上の位置では、ほかの文字と同じく分ける。
リンクの中かどうかは、行分割の箱の見た目（`Look` の `lkLink`）が持つ。
Knuth と Plass の行分割は、この欄を読まない。

### ソフトハイフン

原稿の U+00AD（記法では `[shy]`）を、ソフトハイフンと呼ぶ（[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
PDF の行分割では、ソフトハイフンは字の箱を作らない。
行分割の項目を作る前に本文の文字列から取り除き、位置を覚えておく。
文字の分類、和欧間の空き、アキ量のセットの空き、語の区切りは、ソフトハイフンがないものとして決める。
そのため、`と­いう` は `という` と同じに組む。

取り除いた位置の前の字と後の字が、同じ欧文の語の要素の中で、どちらも字（一般カテゴリが L。結合文字は前の字に含めて数える）なら、そこをソフトハイフンの候補とする。
要素は、明示のハイフンで分けたものであり、明示のハイフンの直後のソフトハイフンは後の要素に入る。
続けて書いたソフトハイフンは一つの候補とする。
候補は行末にハイフンを描く罰点で、幅は `-` の送り、罰則はパターンの分綴と同じ 50 であり、一回目の段階から使う（TeX の `\-` と同じ）。
連続するハイフンの罰点と突き出しはパターンの分綴と同じに当て、前に 2 字、後に 3 字を残す規則は当てない。
`co-op­er­ate` は、`co-` の後と、`op­er­ate` のソフトハイフンの位置で分けられる。

ソフトハイフンを書いた要素では、ソフトハイフンの候補がパターンの分綴に代わる。
`explicit-hyphen-penalty` が 10000 でも、候補は置く。
このとき語は明示のハイフンでは分けず、ソフトハイフンの候補でだけ分ける。
ソフトハイフンを一つでも含む要素は、パターンでも分綴しない。
要素の最初の字より前のソフトハイフン（`­table`、`“­table”`）は候補にならないので、その要素を分けないという指定になる。

候補にならないソフトハイフンは、要素の最初の字より前のものを除き、PDF をターゲットに含む `golem build` が notice で報告する。

- **G07124**：改行しない文字（コード、`url` の文字、リンクの語、改行しない範囲）の中のもの。前の字と後の字がどちらも要素の字で、そのどちらかが改行しない文字であるもの（[ADR 0297](adr/0297-report-soft-hyphens-next-to-unbreakable-characters-as-g07124.md)）。
- **G07123**：ほかのもの（前か後ろが字でないもの、語の終わりのもの、和文の字のあいだのもの）。

位置はソフトハイフンで、`[shy]` で書いたものは `[shy]` である。
`golem check`、LSP、HTML、EPUB、プレーンテキストだけのビルドでは報告しない。

語が文字スタイル、言語の区間、リンク、引用の印の境目で二つ以上の部品に分かれても、候補、分綴しない要素、notice は、つないだ語で決める（[ADR 0285](adr/0285-read-soft-hyphens-at-inline-boundaries-in-the-joined-word.md)）。
ここでのつないだ語は、あいだに項目を作る部品を挟まずに続く欧文の語の部品（上付きと下付きの範囲のものを除く）の字をつないだものである。
本文の中のコードと `url` の文字の並びも、つないだ語に入れる（[ADR 0297](adr/0297-report-soft-hyphens-next-to-unbreakable-characters-as-g07124.md)）。
その字は改行しない字なので、隣のソフトハイフンは候補にならず、G07124 になる（`[code: ab][shy]cd`）。
ソフトハイフンだけのテキストとアンカーは、項目を作らないので並びを切らず、ソフトハイフンだけのテキストは前後の部品の境目に置く。
そのため `a­[strong: a]`、`a[strong: ­]a`、`[italic: hyphen]­ation` は一つのテキストの `a­a` や `hyphen­ation` と同じく分けられ、notice は出ない。

境目の候補は、二つの箱のあいだにソフトハイフンの罰点（幅は `-` の送り、罰則 50）を一つ置き、前の部品の項目の後に置く。
ソフトハイフンを含むつないだ語の要素は、その要素の字を持つどの箱もパターンと例外で分綴しない。
候補の前の字か後の字が改行しない字（リンクの語、`url` の文字、コード、改行しない範囲）なら、ソフトハイフン自身が改行しない字の外にあっても候補にせず、G07124 とする（[ADR 0297](adr/0297-report-soft-hyphens-next-to-unbreakable-characters-as-g07124.md)）。
改行しない範囲の端のソフトハイフンも、範囲の外の字の隣で候補にならない。
後の字か前の字が語の字でないもの（`[link "u": abc]­.`）は、隣の字が改行しない字でも G07123 とする。
G07123 と G07124 のどちらでも出力は同じで、ソフトハイフンを描かない。

PDF では、ソフトハイフンの字形を描かず、ToUnicode にも ActualText にも U+00AD を書かない。
分けなかった語の抜き出した文字列は、ソフトハイフンのない語になる。
ソフトハイフンで分けた行の行末には、パターンの分綴と同じく `-` の字形を描き、抜き出した文字列もパターンの分綴と同じになる。
`pages.json` の位置は、取り除く前の原稿の文字の位置で数える。
表のセルの最小の幅は、ソフトハイフンの候補を分けてよい位置として数え、その前の部分にハイフンの幅を足す。
U+2011（分割禁止ハイフン）の扱いは、ソフトハイフンによって変えない。

HTML と EPUB は U+00AD をそのまま書き、閲覧環境はその位置でだけ分綴する。
リンクの中のソフトハイフンでは閲覧環境が分けうるので、PDF と違う。
プレーンテキストも U+00AD をそのまま書く。

### 改行しない範囲

文字スタイルの欄 `no-break` が真の文字の範囲を、改行しない範囲と呼ぶ（InDesign の文字パネルの分離禁止にあたる。JLReq の分離禁止文字とは別のものである）。
組み込みの文字スタイル `no-break` があり、原稿では `[style no-break: 100 円]` と書く。
入れ子にした文字スタイルの `no-break` は、どれか一つが真なら真であり、内側に `no-break = false` を書いても外側の範囲は解けない。

分割の候補の前の最も近い字と後の最も近い字が、どちらも改行しない範囲の字なら、その候補を置かない。
和文の字のあいだ、語間の空白、明示のハイフンの後、パターンの分綴、ルビの親文字のあいだ、コードの改行の位置のすべてに当てる。
範囲に触れるソフトハイフン（ソフトハイフン自身が範囲の字であるか、つないだ語の中で前の字か後の字が範囲の字であるもの）は候補にならず、罰則によらず罰点を残さない（[ADR 0305](adr/0305-leave-soft-hyphens-in-or-next-to-a-no-break-range-out-of-i8.md)）。
範囲の中のソフトハイフンと前後の字が一つのテキストの字なら、語はそこで切れず、一つの箱になる。
罰点の候補は罰則 10000 の罰点に、グルーの候補は前に罰則 10000 の罰点を置いたものにし、箱の幅、グルーの伸び縮み、和欧間の空き、アキ量のセットの空き、禁則、突き出し、字幅の伸縮は変えない。
範囲の中の語間の空白は、改行しないまま伸び縮みする。
範囲の端の候補（前か後ろの最も近い字が範囲の外の字であるもの）は、範囲がないときと同じ規則で決める。
強制改行（行末の `\`）は、範囲の中でも改行する。

範囲が行に収まらないときは範囲を分けず、はみ出す行を作って G07122 で報告する（「はみ出す行と追い出し」）。
`golem preflight` の `overfull-lines`（G09013）は、G07105 か G07122 かによらず、はみ出したすべての行を報告する。

HTML と EPUB では、文字スタイルの CSS の規則に `white-space: nowrap` を書く。
プレーンテキストは行を折り返さないので、この欄を読まない。

### 行の中の寄せと均等割り付け

原稿の `[fill]` は、行の中で無限に伸びる空き（以下、フィル）を一つ置く（[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)）。
意味論 IR では、インラインの `Fill` になる。
同じ行にフィルが k 個あれば、行の長さから行の内容の自然な幅を引いた余りを k 等分してフィルに配り、sp の余りは始めのフィルから 1 sp ずつ足す。
フィルのある行では、ほかのグルーは、段落の終わりと強制改行の行末のグルーも含めて伸ばさない。
内容の自然な幅が行の長さを超える行では、フィルの幅は 0 で、ほかのグルーを「行の調整と追い込み」の規則で縮める。
この規則で、`本文[fill]署名` は署名を行末に寄せ、`[fill]中央[fill]` は語句を行の中央に置く。
縦組みでは、行末は地の側になる。

フィルは、KnuthPlass の項目では種類 `FillGlue` のグルーで、行分割の候補にならない。
フィルと隣の字のあいだにはアキ量のセットの空きを置かないので、フィルの前後では改行しない。
改行した後の行の頭のフィルも、強制改行の直後と `line-breaks = "keep"` の行の頭のフィルも、捨てずに残す。
フィルは段落の揃えによらずこの規則で組み、寄せる段落（`left`、`center`、`right`、ノド側、小口側）でも、フィルのある行は行いっぱいに組んで、行の位置を動かさない。
`distributed` の段落でも、フィルのある行はこの規則で組み、書記素のあいだに空きを配らない。

`[fill]` は引数と散文スロットを取らない。
引数を書けば G02301、散文スロットを書けば G02038 とする。
ルビの親文字と読み、割注、縦中横、`[distribute]` の語句の中の `[fill]` は G02303 とし、何も置かない。
字取りの段落の `[fill]` は、段落スタイルを組版の段で解くので、組版の段の G07147 とし、幅 0 で置く。
G07147 は G07144 と同じく、PDF をターゲットに含むビルドと `golem check` で出し、位置は `[fill]` である。

原稿の `[distribute 幅: 語句]` は、語句を幅の長さの箱に組み、書記素のあいだに均等に空きを配る（均等割り付け）。
意味論 IR では、幅と語句を持つインラインの `Distribute` になり、幅は `[aki]` の量と同じく `zw` の比か sp で持つ。
幅は寸法で書き、`zw` はその位置の文字の大きさを一字とする。
配り方は字取り（「字取り」の節）と同じで、PDF では字取りと同じ処理（`fitItems`）を使う。
両端には空きを置かず、sp の余りは始めのあいだから 1 sp ずつ足し、書記素が一つなら箱の中央に置く。
配る空きのほかの空き（約物のアキ、和欧のあいだの空き）は、前の書記素に自然な幅で付ける。

箱は、外から見て一つの和文の字であり、`[aki]` と同じく前後にアキ量のセットの空きを置かない。
箱の前後の改行は、和文の字（漢字）の前後と同じ禁則の規則で決め、箱の中では改行しない。
語句には、ルビ、縦中横、文字スタイル、注の印を置ける。
字取りの段落と `distributed` の段落では、箱を一つの書記素として数え、箱の中には空きを配り直さない。
行を分けた後で、箱を語句の箱と配った空きの箱に置き換えて描く。
正規表現スタイルは、語句の文字を前後の文字と一続きに照合し、言語の区間と同じく `[distribute]` を分けない。

書き方の誤りは G02302 とし、散文スロットが一つなら語句を割り付けずに自然な長さで置き、散文スロットが無いか二つ以上なら何も置かない。
幅が無いか二つ以上か名前付き引数のとき、幅を読めないとき、幅が 0 以下のとき、散文スロットが無いか二つ以上か語句が空のときが誤りである。
語句の中の強制改行、`[fill]`、`[distribute]` は G02303 とし、何も置かない。
ルビの親文字と読み、割注、縦中横の中の `[distribute]` も G02303 とし、語句を割り付けずに置く。
原稿のコマンドの中の強制改行は、評価の前に G02056 になるので、語句の中の強制改行の G02303 は、関数とプラグインが返した語句にだけ出る。

語句の自然な長さが幅を超えるときは、語句を自然な長さで組み、警告の G07146 を出す。
位置は `[distribute]` で、同じ命令の G07146 は一つだけ出す。
G07146 は組版の段の diagnostic で、G07144 と同じく PDF をターゲットに含むビルドと `golem check` で出す。
`golem check` は、`fit-characters` を持つ段落スタイルがあるときに加えて、本に `[distribute]` があるときにも、段落を組んで G07146 を決める。
PDF の G07146 は、段落、見出し、定義リストの用語のように、組版の単位になる段落の `[distribute]` に出す。

HTML と EPUB では、`[fill]` を一つの空白（U+0020）として出し、行の中の寄せは再現しない。
`[distribute]` は、`display: inline-block`、`width`、`text-align-last: justify`、`text-justify: inter-character` を `style` に持つ `span`（`class="distribute"`）として出す。
幅は、`zw` を `em`、絶対の寸法を `pt` で書く。
語句が収まるかは組版でしか分からないので、収まるかによらず `width` を出す。
プレーンテキストでは、`[fill]` を一つの空白にし、`[distribute]` は語句だけを出す。

プラグインと Emet には、`Fill` と `Distribute` を `Aki` と同じ形で渡す。
CBOR のタグは、`Fill` が 29、`Distribute` が 30 で、`Distribute` は幅を `Aki` の量と同じく `zw` の分子と分母か sp で持ち、幅が 0 以下なら妥当でない。
Emet の型は `Fill` と `Distribute AkiAmount (List Inline)` で、組み込みの `plain` は `Distribute` の語句の文字を返す。
意味論 IR の型は変わるが、9 はまだどのリリースにも含まれていないので、ABI のバージョンは 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

### 引用の印の頁の文言

引用の印の頁の文言（`p.`、`pp.`）と、その後の値（`5`、`5–7`、`xii`）のあいだでは改行しない（[docs/adr/0277](adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)）。
文言と値のあいだの語間のグルーの前に罰則 10000 の罰点を置き、グルーの幅と伸び縮みは変えない。
横組みと縦組みで同じである。
印のほかの位置（番号の区切りの `, ` と `; ` の後、範囲の `–` の後、位置の前の `, ` の後、値の中の空白）は、地の文と同じ規則で分けうる。

文言と値を合わせた幅が行長より長ければ、はみ出す行を作る。
その行は、改行しない範囲の中の印でなければ、G07122 ではなく G07105 で報告する。
HTML と EPUB では、文言と値のあいだを U+0020 の代わりに U+00A0 で書くので、閲覧環境もそこで行を分けない（「引用と参考文献」の節）。

### 罰点の等しい経路と TeX との一致

罰点の合計が最小の経路が複数あるときは、まず段落の最後の行の適合度の分類の番号が小さいもの（very loose の側）を選ぶ（[golem-layout ADR 0010](golem-layout/adr/0010-tie-breaking-tex.md)）。
それでも複数あれば、各経路の分割の位置と適合度の分類の組を最後から二つ目の分割から段落の始まりへ並べた列を辞書式に比べ、大きいほうを選ぶ（[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)）。
この選び方は、行長が一定の段落で TeX の選ぶ経路と一致する。
行長の変わる段落では、罰点の等しい経路について TeX と異なる経路を選ぶ場合がある。

この一致は、TeX が組んだ段落を期待値にした参照のテストで確かめる（[golem-layout ADR 0007](golem-layout/adr/0007-knuth-plass-reference-test.md)）。
段落は Knuth と Plass の論文の例の段落（グリム童話「蛙の王さま」の英訳の冒頭）で、plain TeX と cmr10 で複数の行長に組んだ。
テストは、TeX が測った語の幅から段落を作り、分割の位置、段階、罰点の合計、各行の適合度と調整比が TeX と一致することを確かめる。
比べる条件では、ハイフネーションを止め、`\frenchspacing` で語間の空きを一つの値にする。
TeX と Golem でハイフネーションのパターンが異なり、Golem はスペースファクターを持たないためである。
明示のハイフンでの分割は止めず、`lime-tree` の `lime-` の後ろで分ける行長も比べる（[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)）。
期待値の生成の手順と出所は、テストのデータのディレクトリ（`modules/golem-layout/test/data/knuth-plass/`）の README に書いている。

### 行分割の不変条件のテスト

この節の規則は、golem-layout のテストで不変条件として確かめる。
不変条件は、[docs/adr/0209](adr/0209-line-breaking-invariants-by-exhaustive-small-inputs.md) の「不変条件」の節の L1 から L13 と、[golem-layout ADR 0032](golem-layout/adr/0032-drop-word-spaces-before-the-end-of-a-paragraph.md) の T1（最後の行と強制改行で終わる行は箱を一つ以上持つ）と、[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md) の I4（ソフトハイフンを含む要素は分綴しない）である。
L1、L8、L9 は、[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md) の I1、I2、I3 のとおりにソフトハイフンまで広げている。
L9 の「前に 2 字、後に 3 字」は、語の言語の前と後に残す字の数に読み替える（[ADR 0276](adr/0276-hyphenate-words-by-the-patterns-of-their-language.md)）。

述語が判定しない場合はない（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md)）。
境目の場合は、次のとおりに判定する。

- **L6**：伸びるグルーのない行を、行長に足りなくてよいとする。字幅の伸縮が限度に達していなければ、足りない量が刻み一つ分の伸縮より小さいことを確かめる。
- **L9**：2 字と 3 字は、パターンに渡した字だけを数える。
- **L11**：語間の空白を書いた和文と欧文の組で、あいだが語間の空白のグルー一つだけであることを確かめる。
- **L13**：字の送りは、[golem-layout ADR 0014](golem-layout/adr/0014-protrusion-amount.md) のとおり、行の端の字だけの送り（`ceAdvance`）であり、欧文の語の箱の端の字では、語を組む書体でのその字だけの送り（`ceWordCharAdvance`）である。

述語は `modules/golem-layout/test/LineBreakInvariants.hs` にあり、行分割の入力（項目と段落の設定）と出力（`Breaks`）だけを読み、行の置き方は `placeLine` と `glueRatio` で読む。
入力の段落は、28 の部品の並びの前に `あ` を、後に `い` を置いたものである。
部品は、[docs/adr/0209](adr/0209-line-breaking-invariants-by-exhaustive-small-inputs.md) の 24 と、分割禁止の組（[golem-layout ADR 0049](golem-layout/adr/0049-align-the-character-classes-and-unbreakable-pairs-with-jlreq.md)）の 3 と、数と単位（[ADR 0275](adr/0275-keep-numbers-with-the-units-after-them.md)）の 1 である。

- **24 の部品**：和文の文字クラスごとの一字と `—`、欧文の語の `a` と `table` と `hyphenation` と `lime-tree`、語間の空白と `.` と `“` と `”`、ソフトハイフン（U+00AD）
- **分割禁止の組の 3**：全角の `１`、`％`、`￥`
- **数と単位の 1**：`円`

`modules/golem-layout/test/LineBreakInvariantsSpec.hs` は、この段落を組み方の環境と 2 字から 5 字の行の幅のすべてで組み、部品の少ない順に、どの述語も違反を返さないことを確かめる。
組み方の環境は、禁則（strict か loose）とぶら下げと突き出しと字幅の伸縮の有無と、区間の言語（なし、`en`、`fr`、`ja`）の組み合わせである。
字の送りはフォントによらず、欧文の字を 1/4 em、1/2 em、3/4 em の三通りに、語間の空白を 1/4 em に、和文の字を 1 em にした表を `ceAdvance` と `ceWordAdvance` に渡す。
違反があれば、最も小さい入力を表示する。

プルリクエストの CI と毎晩の `enum.yml` は、調べる範囲が違う。
プルリクエストの CI は、すべての述語と既定の組版の設定を調べ、既定でない値を毎晩の `enum.yml` に移せる（[ADR 0281](adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md)）。

- **区間の言語の `fr`**：[ADR 0276](adr/0276-hyphenate-words-by-the-patterns-of-their-language.md) で足した。プルリクエストの CI と毎晩の `enum.yml` の両方が調べる（[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md)）。
- **行の調整**（[ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md)）：毎晩の `enum.yml` が、`"pull-in-first"` と `"balanced"` のそれぞれを、伸びの上限なし、0、2500 で組む。プルリクエストの CI は、既定の `"pull-in-first"` と上限なしだけで組む（[ADR 0282](adr/0282-record-what-the-implementations-of-adr-0274-and-0275-decided.md)）。
- **R1**：`"balanced"` と上限なしの出力が [ADR 0274](adr/0274-prefer-pulling-in-and-limit-the-stretch-of-lines.md) を入れる前と同じこと。プルリクエストの CI と毎晩の `enum.yml` の両方が部品 2 個まで調べる。
- **数と単位の罰点**（[ADR 0275](adr/0275-keep-numbers-with-the-units-after-them.md)）：どちらの段でも 10000 と 50 で組む。

どれをプルリクエストの CI で調べるかは、範囲の時間を量って決めた。
範囲の時間は、テストの実行ファイルを範囲ごとに直接 `-p` で走らせた x86-64 の壁時計の時間で量り、四つのジョブの中央値を予算と比べる（[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md)）。
2026-11-10 にこの量り方で、`fr`、R1、`"balanced"` の上限なし、行の調整の三つの順を、この順に一つずつ足してプルリクエストの CI に戻した時間を量った（`enum.yml` の実行 42761004416）。
`fr` を戻すと、行分割の範囲は 5.43 秒から 5.46 秒、和は 23.37 秒から 23.47 秒だった。
R1 も戻すと、範囲は 8.53 秒、和は 26.54 秒から 26.55 秒で、予算に収まった。
さらに `"balanced"` の上限なしを戻すと、行分割の範囲が 11.21 秒から 11.38 秒になり、10 秒を超えた。
そのため、`fr` と R1 はプルリクエストの CI に戻し、`"balanced"` と伸びの上限は毎晩の `enum.yml` だけが調べる。

並びの字が関わらない組み方の環境は、組む前に一つにまとめる（正規形）。
まとめた入力が `breakParagraph` に渡す値を変えないことを、毎晩の `enum.yml` で部品 2 個まで、プルリクエストの CI で部品 1 個までテストする。
縦組みも、同じ部品の数までで、`breakParagraph` に渡す値を変えないことだけを確かめる。

L7 は、字幅の伸縮と突き出しのない入力の一回目と二回目の段階で、罰点の和が、分割の候補の部分集合をすべて調べた最小に等しいことを確かめる（`modules/golem-layout/test/KnuthPlassBrute.hs`）。
プルリクエストの CI は部品 2 個までを 4 字までの行で調べ、分割の候補が 8 以下の入力で L7 を調べる。
毎晩の `enum.yml` は部品 3 個までを 5 字までの行で調べ、分割の候補が 16 以下の入力で L7 を調べ、部品 4 個の入力を 500 万、種を固定した擬似乱数で抜き取って調べる。

「既知の不具合」に載せた違反は、テストの中の一覧で入力の形を限って除き、除いた入力の数を固定する。
28 の部品の並びの一覧は空である（[golem-layout ADR 0032](golem-layout/adr/0032-drop-word-spaces-before-the-end-of-a-paragraph.md) で、一覧にあった「段落の終わりの語間の空白の前の行末禁則」を直した）。

行の調整の順（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md)）は、同じ 28 の部品の並びの部品 2 個までを、追い込みを優先して組み、A1 から A6 で調べる（`modules/golem-layout/test/AdjustOrderSpec.hs`）。
どの順でも分割は同じ比で置いたときと同じで（A1）、各行の最後の項目の終わりは 1 sp の差の内にあり（A2）、グルーの量は限度の内にあって、段の順と段の中の割合と最後の段の em の数を守る（A3 から A6）。
既定の順とその逆順とすべての種類を一つの段にした順を、プルリクエストの CI は 4 字までの行で、毎晩の `enum.yml` は 5 字までの行で調べる。
三つの順は、[ADR 0286](adr/0286-leave-the-start-of-cabal-out-of-the-time-of-an-enumeration-area.md) の量り方で、`fr` と R1 の後にプルリクエストに戻すと、順の範囲は 6.53 秒から 6.59 秒、すべての範囲の和は 29.49 秒から 29.73 秒で、予算に収まった（四つのジョブの中央値、`enum.yml` の実行 42761004416）。
グルーの種類と大きさを除いた `composeInlines` の項目が、[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md) を入れる前と同じであること（A9）は、部品 2 個までの並びの項目のハッシュを `modules/golem-layout/test/golden/adjust-order-items.tsv` と比べて確かめる。

語の途中のインラインの境目は、[ADR 0280](adr/0280-breaks-between-latin-word-boxes-follow-the-joined-word.md) の W1 から W3 として、`modules/golem-layout/test/JoinedWordEnum.hs` で確かめる。
部品は、`a`、`lime-tree`、`“`、`”`、`.`、空白、`-`、`‐`、`‑`、`–`、`—`、`’`、`あ`、ソフトハイフンの 14 である。
隣り合う二つの部品のあいだを、同じテキストか文字スタイルの境目かの二通りに組む。
組み方の環境は、区間（なし、`en`、`ja`）と `explicit-hyphen-penalty`（50、10000）の組み合わせで、禁則は strict とし、2 字から 4 字の行の幅で組む。
L1 から L13 と W1 は分綴のパターンのある環境で、W1 と W2 はパターンのない環境で調べる。
W2 は、[ADR 0283](adr/0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md) の E2 のとおり、すべての位置の候補を比べる。
同じ環境で、境目で分けた段落と一つのテキストとで、欧文の語に入る字の列が等しいこと（E1）も調べる。
空白の隣にも境目を置き、境目で分けた段落に続く語間の空白のグルーがないこと（S1）と、語間の空白のグルーの数と位置が一つのテキストと等しいこと（S2）を調べる（[ADR 0284](adr/0284-merge-spaces-on-both-sides-of-an-inline-boundary.md)）。
ソフトハイフンの隣に境目のある入力でも、L1 から L13 と I4 と W2 を調べ、W1 は [ADR 0285](adr/0285-read-soft-hyphens-at-inline-boundaries-in-the-joined-word.md) の H4 のとおり、境目のソフトハイフンの罰点を含めて調べる。
プルリクエストの CI は部品 2 個まで、毎晩の `enum.yml` は部品 3 個まで調べる（`GOLEM_ENUM_JOINED_DEPTH`）。

引用の印を部品に足した列挙（[docs/adr/0277](adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)）は、プルリクエストの CI で部品 2 個まで、毎晩の `enum.yml` で部品 3 個まで調べる（`GOLEM_ENUM_CITE_DEPTH`）。

本文の中のコードの並びも、同じ述語と、[golem-layout ADR 0034](golem-layout/adr/0034-line-breaks-between-japanese-characters-in-inline-code.md) の C1 から C8 と、[golem-layout ADR 0045](golem-layout/adr/0045-break-inline-code-after-hyphens-and-full-stops-to-avoid-loose-lines.md) の J1 から J7 で調べる（C3 と C4 は J3 と J5 に置き換えた）。
部品は、和文の `漢`、`あ`、`「`、`」`、`。`、`、`、`ー`、`ぁ`、`…` と、欧文の `a`、`ab`、`1`、`/`、`_`、`-`、`.`、`"` と、空白の 18 である（`-`、`.`、`1` は 0045 で足した）。
並びの全体を `[code: …]` に入れ、前の `あ` と後の `い` はコードの外に置く。
組み方の環境は禁則の強さと区間の言語と余白の有無であり、正規形は 28 の部品の並びと同じく、`ー` か `ぁ` がなければ強い禁則だけ、両用の字がなければ区間なしだけとする。
余白の有無は正規形で減らさない。
コードの字の送りは、字のクラスごとに上の表の値とし、改行の印は `⏎` で、その幅をコードの字の大きさの 3/5 とする（[golem-layout ADR 0042](golem-layout/adr/0042-draw-the-wrap-mark-of-inline-code-small-and-light.md)）。
C4（和文を含まないコードの項目は、印の幅と種類を除けば印のないときと同じ）は、和文を含まない並びの組ごとに、印を空にして組んだ項目と比べる。

コードの並びは、余白のないコードと、`padding` が `0.25zw` のコードの二通りで組み、どちらでも同じ述語を調べる（[golem-layout ADR 0048](golem-layout/adr/0048-put-the-padding-of-inline-code-on-its-first-and-last-pieces-that-are-not-spaces.md)）。
余白のあるほうは、余白のないほうの項目と比べ、0048 の D1 から D5（余白は最初と最後のコードの箱にだけ付き、箱の幅は余白の分だけ広がり、グルーと罰点は変わらない）も調べる。
C5（`url`）は例のテストで確かめる。
プルリクエストの CI は部品 2 個まで（342 の並び）を 4 字までの行で、毎晩の `enum.yml` は部品 3 個までを 5 字までの行で調べる。
正規形と縦組みは、28 の部品の並びと同じ部品の数までで確かめる。
コードの並びの既知の不具合の一覧は空であり、除く入力はない（[golem-layout ADR 0038](golem-layout/adr/0038-kinsoku-across-spaces-of-inline-code.md)）。

改行しない範囲は、[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md) の I7（行の境の前と後の最も近い字がどちらも範囲の字なら、その境は強制改行である）と、[ADR 0305](adr/0305-leave-soft-hyphens-in-or-next-to-a-no-break-range-out-of-i8.md) の S1 と S2 として、`modules/golem-layout/test/NoBreakEnum.hs` で確かめる。
S1 は [ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md) の I8 を置き換え、範囲は分割の候補を消すだけであるとする。
範囲を外した入力の項目から、範囲に触れるソフトハイフンの罰点を先に除き（そのソフトハイフンと前後の字が一つのテキストの字なら、前後の箱を一つにつなぐ）、そのうえで範囲の中の候補を罰則 10000 にしたものが、もとの入力の項目に等しい。
S2 は、範囲に触れるソフトハイフンが罰点を残さないことである。
部品は、和文の `漢`、`あ`、`。`、`「` と、欧文の `a`、`table`、`hyphenation`、`lime-tree` と、語間の空白、ソフトハイフン、親文字が二字のモノルビ、`/` を含むコード、強制改行の 13 であり、それぞれを範囲の中か外に置く。
行の幅は 2 字から 5 字である。
プルリクエストの CI は部品 2 個まで、毎晩の `enum.yml` は部品 3 個までを調べる。

S1 は、実際の書体の送りでも確かめる。
golem-typeset のテスト（`modules/golem-typeset/test/NoBreakProductSpec.hs`）が、[ADR 0436](adr/0436-check-no-break-s1-through-the-product-shaping.md) に従い、製品と同じ組版の環境で S1 を確かめる。
golem-layout のテストは、golem-font に依存しないように、実際の書体を使わない（[root ADR 0494](adr/0494-no-golem-dependency-only-in-tests.md)）。
[ADR 0314](adr/0314-check-no-break-widths-with-harfbuzz.md) の S1（機能の一覧を渡さずに HarfBuzz で組んだ送りでの検査）は、0436 の I1 が製品の送りで確かめる。
0314 の H1（Source Sans Pro の `AV` がペアの調整を持つこと）は消し、製品の送りでの同じ前提は 0436 の I2 が確かめる。
その環境は golem-typeset の `composeEnv` が作り、引数は、検査のための `style.toml` を読んだスタイル、その判型から `pageGeometry` で作った版面、フォントの提供者が読んだ書体、空の仮定、本文の段落のスタイルから `paraLook` で作った見た目である。
`composeEnv`、`paraLook` と空の仮定（`emptyAssumed`）は、製品の経路で使う関数として、定義したモジュール `Golem.Typeset.Flow` が export し、テストはそこから import する（[root ADR 0495](adr/0495-no-src-code-only-for-tests.md)）。
確かめる書体の性質は、Source Sans Pro のペアのカーニング、Source Serif Variable の合字、NotoSerifJP（golem-driver のテストの素材）の横組みの `palt` と縦組みの `vpal` の四つである。
NotoSerifJP では、役割の `ja` と `latin` の両方にこの書体を当て、本文の段落のスタイルの `proportional-metrics = true` と役割の `punctuation-proportional = true` で `palt`（縦組みでは `vpal`）を入れる。
列は、どの性質でも 0314 と同じ 1814 入力である。
S1 は、この四つの性質に加えて、0314 が使った Source Han Sans のサブセット（golem-font のテストの素材）を `ja` と `latin` の両方に当てた役割でも、同じ 1814 入力で確かめる（[root ADR 0494](adr/0494-no-golem-dependency-only-in-tests.md)）。
各性質が語の送りに現れること（`AV` が `A` と `V` の和より短い、`fi` が `f` と `i` の和と違う、`「あ` が `palt`（`vpal`）の無い役割より短い）と、性質を持たない役割では現れないことも確かめる。
列のどの字も、一字の送り（`ceAdvance`）は、golem-font の `shapeUnits` にその字と役割の機能の一覧を渡した送りに等しい。
ルビの送りと、字間の追加（トラッキング）を通した送りは、この検査に含めない。

囲みの中のぶら下げは、[ADR 0279](adr/0279-no-hanging-punctuation-inside-paragraph-boxes.md) の H1、H2、H3 として、golem-driver のテスト（`modules/golem-driver/test/BoxesSpec.hs`）が横組みと縦組みの本で確かめる。

- **H1**：囲みの段落の句点と読点の箱は、行末で突き出さない。
- **H2**：`hanging-punctuation` だけが違う二つの本で、囲みの段落の行は等しい。
- **H3**：囲みを持たない段落は、[ADR 0279](adr/0279-no-hanging-punctuation-inside-paragraph-boxes.md) の前と同じくぶら下がる。

## パスとボックスモデル

レイアウトエンジンは、領域の形をパスで表す（[root ADR 0437](adr/0437-paths-and-the-box-model.md)）。
パスの型は、golem-geometry の `Golem.Geometry` にある。
パスは部分パスの並びであり、部分パスは、始点と、線分（`LineTo`）と三次のベジェ曲線（`CurveTo`）の並びと、閉じているかの印を持つ。
円弧は、三次のベジェ曲線で近似して表す。
二次のベジェ曲線と、円弧をそのまま表す型は持たない。
座標は整数の sp で表し、PDF と同じく左下を原点とする。

塗りの規則は、非ゼロの回転数（nonzero）を既定とし、偶奇（even-odd）も選べる。
PDF では、非ゼロの塗りを `f`、偶奇の塗りを `f*` で書く。
線は、太さ、線端（butt、round、square）、角の形（miter、round、bevel）を持つ。
PDF の既定の線端（butt）と角の形（miter）は、`J` と `j` を書かずに表す。

矩形（`Rect`）は golem-geometry にあり、golem-pdf の `Golem.Pdf.Rect` と golem-layout-spec が export し直す。
矩形は閉じたパスの特別な形であり、`rectPath` で、左下の角から反時計回りの閉じたパスに変えられる。
矩形の内側（辺を含む）と、そのパスの内側は、すべての点で等しい。
ページの描画、PDF の書き出し、行の配置の速さが要るところは、矩形のまま扱う。

PDF に書くパスの印（`FilledPath` と `StrokedPath`）、段落スタイルの囲みの輪郭と枠線（`Golem.Typeset.Box`）、罫線の線種の形（`Golem.Typeset.RuleShape`）、コードの折り返しの印は、golem-geometry のパスで表す。
囲みの輪郭の点は有理数で求め、パスの点にするときに一度だけ sp に丸める。
この表し方を入れる前と同じ入力の PDF は、バイト列まで変わらない。
SVG の図版の点と線分（golem-svg の `Segment` と、golem-pdf の `Golem.Pdf.Drawing` の `PathSeg`）は、図版の座標系と書き出しの桁数を保つため、これとは別にする。
ただし、塗りの規則、線の端、線の角の型は、golem-geometry の `FillRule`、`LineCap`、`LineJoin` を、golem-svg と golem-pdf の SVG の描画（`PathPaint` の `ppFillRule`、`PathStroke` の `psCap` と `psJoin`）も使う（[root ADR 0496](adr/0496-share-the-paint-types-of-paths.md)）。
SVG の図版の色は、golem-svg と golem-pdf の SVG の描画のどちらも、golem-color の `Rgb8` で表す。
`J` と `j` の数（0、1、2）に直すのは、golem-pdf の書き出しだけである。

### ボックスモデル

レイアウトの内部では、文字を置く領域と、文字を避ける領域をボックスとして表す（golem-layout の `Golem.Layout.BoxModel`）。
ボックスは、形（閉じたパス）と、その内側を決める塗りの規則を持つ。
文字を置くボックスは、加えて、書く向き（横組みか縦組みか）と、行の始まりの辺を持つ。
行の始まりの辺は、形の外接矩形の、行を並べる向きの始まりの辺であり、横組みでは上（既定）か下、縦組みでは右（既定）か左である。
版面、段、傍注の領域、テキストフレームは文字を置くボックスで、回り込みの除外の領域は文字を避けるボックスである。
版面、段、傍注の領域は、形が矩形のボックスにあたる。
今のレイアウトはこれらを `Rect` のまま扱い、`LayoutBox` には変えていない。
回り込みの除外の領域は、今の表し方（段の側、幅、行の数）のまま扱う。

ここでいうボックスは、段落スタイルの囲み（[docs/adr/0271](adr/0271-paragraph-backgrounds-and-borders.md)）とも、行ボックス（[root ADR 0397](adr/0397-paragraph-line-pitch-and-dimensional-spacing.md)）とも別のものである。

### 閉じたパスの内側に文字を置く

形が矩形でない、文字を置くボックスに文字を流すときは、行ごとに次のように行の区間を求める。

1. 行の帯は、行を並べる向きに、ボックスの段落スタイルの文字の大きさ（仮想ボディの高さ）の幅を持つ帯とする。
   最初の行の帯は、外接矩形の行の始まりの辺に接して置き、次の帯からは、ボックスの段落スタイルの行送りずつずらす。
   行の始まりの辺は、形の内側に向けて sp に丸める。
   格子の配置か自由な配置かによらず、ボックスの中では行送りで並べる。
   帯の終わりが外接矩形の反対の辺を越える帯は置かない。
   文字の大きさか行送りが 0 以下のときは、帯を一つも置かない。
2. 曲線を折れ線に直す。
   有理数で de Casteljau の分割を繰り返し、分けた各曲線の二つの内側の制御点と、その曲線の始点と終点を結ぶ弦（線分）との距離の 2 乗が、どちらも (1/4 sp)² 以下になるまで分け、各曲線をその弦に置き換える。
   三次のベジェ曲線は制御点の凸包の中にあるので、元の曲線と弦の距離は 1/4 sp 以下になる。
   部分パスは、閉じていなくても、塗るときと同じく閉じたものとして扱う。
3. 各行の帯について、帯の幅の全体にわたって折れ線の内側（辺を含む）にある、行の向きの区間を有理数で求める。
   求め方は [root ADR 0447](adr/0447-find-the-strip-intervals-by-pieces-between-vertices-and-crossings.md) による。
   帯を、帯の中にある折れ線の頂点と、帯の中で二つの辺が交わる点を通る線（横組みでは水平線、縦組みでは垂直線）で、部分に分ける。
   帯に達する辺の組の交点は、同じ組について一度だけ求める（[root ADR 0535](adr/0535-share-work-in-strip-interval-tests.md)）。
   交点が帯の端の線の上にあるときは、その交点では分けない。
   分けた各部分では、部分の中に頂点が無く、部分を横切る辺の順が変わらないので、辺のあいだの隙間ごとの回転数は部分の全体で一定である。
   各部分で、部分の中央の線を横切る辺を行の向きに並べ、隣り合う二つの辺のあいだの隙間のうち、ボックスの塗りの規則で外側のものを求める。
   外側の隙間は、始まりの側の辺が部分の両端の線で通る二つの位置のうち始まりに近いほうから、終わりの側の辺が通る二つの位置のうち終わりに近いほうまで（両端を含まない）を除く。
   辺は直線なので、部分の中で隙間が通る範囲は、この二つの位置で決まる。
   片側に辺の無い隙間は、その側へ限りなく除く。
   水平な辺（縦組みでは垂直な辺）は部分の境目の線の上にあり、辺の上の点は内側と数えるので、隙間を作らない。
   すべての部分で除かれずに残った区間の共通部分が、帯の全体で内側にある区間である。
   高さが 0 の帯には区間が無い。
   区間の端は、内側に向けて sp に丸める。
4. 一つの行の帯に区間が二つ以上あるときは、幅がボックスの段落スタイルの文字の大きさの 8 倍以上の区間のうち、書く向き（横組みでは左から、縦組みでは上から）で最初に現れるものを使い、ほかの区間には文字を置かない。
5. 使える区間が無い行の帯は、飛ばす。
6. 行分けには、行ごとに一つの幅として、その区間の幅をそのまま渡す。
   行分けの関数（`breakParagraph`）は変えない。

回り込みと違い、幅の足りない行の帯はエラーにしない。
円や多角形の上下の端は、形として細くなるのが当然だからである。
置いた字の仮想ボディの矩形は、どれも折れ線の内側にある。
凹んだ曲線では、弦が元の曲線から最大で 1/4 sp 外に出るので、字の矩形が元の曲線からその分だけはみ出しうる。
計算は浮動小数を使わないので、ネイティブと wasm で同じ結果になる。

ボックスに中身が収まらないときは、そのボックスに文字を置かずに、収まらないことを返す（`BoxOverflow`）。
収まらないのは、行の数がボックスの行の数を超えるとき、区間より長い行（あふれる行）があるとき、中身があるのに区間が一つも無い形（空のパス、細すぎる形）のときである。
中身の無いボックスは、形によらず収まる。

ボックスに流す段落は、行ごとに始まりの側で短くする長さと、最少の行数を持てる（[root ADR 0510](adr/0510-drop-caps-in-text-frames.md)）。
段落は、最初の何行の始まりを、それらの行の区間の始まりのうち最も内側のものにそろえるかも持てる（[root ADR 0512](adr/0512-align-drop-caps-in-path-frames-to-the-innermost-start.md)）。
段落の行は、区間の長さから、そろえるために動かした長さとその行の短くする長さを引いた幅で分け、足りない行を最少の行数まで空の行で補う。
最少の行数までの行のうち、ボックスの行に当たるものの幅が 0 以下になれば、文字を置かずに、そのことを返す（`BoxNoRoom`）。
テキストフレームのドロップキャップの段落は、これで脇の行を短くする。
ボックスに文字を流すのはテキストフレームであり、収まらないことは G07139 として報告する（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0447](adr/0447-find-the-strip-intervals-by-pieces-between-vertices-and-crossings.md)）。
続きのフレームへ流すときは、入る行だけを置き、残りを次のボックスに渡す（「フレームの続き」の節、[root ADR 0674](adr/0674-frame-overflow-severity.md)）。

一つの行の帯に区間が二つ以上ある形では、一つの区間にしか文字を置かないので、凹んだ形の残りは空く。
開いたパスの上に文字を置くことは、まだ無い（[docs/roadmap.md](roadmap.md) の「パス」）。
図版の輪郭の書き方と輪郭に沿う回り込みは、「輪郭に沿う回り込み」の節に書く（[root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md)）。

### パスの記法

パスは `style.toml` と、原稿の `@path` に書く（「パスと線のスタイル」の節）。
原稿の `@path` の座標は評価の時にレイアウト IR に移り、意味論 IR には残らない（「幾何の隔離」）。
パスの値は、SVG のパスのデータの書き方の文字列とし、コマンドは `M`、`L`、`C`、`Z` の絶対座標だけを読む（`Golem.Geometry.parsePathData`）。
数は、符号と小数点を持てる十進の数で、空白かカンマで区切る。
コマンドの数は繰り返してよく、`M` の後の二つめからの点は線分になる。
`Z` の後に `M` 以外のコマンドが来たときは、閉じた部分パスの始点から新しい部分パスを始める。
空の文字列は空のパスである。
相対座標のコマンド（`m`、`l` など）、ほかのコマンド（`Q`、`A` など）、指数の書き方（`1e3`）、`M` で始まらないデータ、点の数が足りないコマンドは読めない。

座標の単位は、同じ表の `unit` のキーで `mm`（既定）、`pt`、`Q` から選ぶ（golem-project の `Golem.Project.PathData`）。
各座標は、書いた十進の数の正確な有理数から、一度だけ sp に丸める（偶数への丸め）。
パスを書くキーを持つ表は、テキストフレームの `[frames.<名前>]`、名前の付いたパスの `[paths.<名前>]`、図版の輪郭の `[outlines.<名前>]` である（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、「フレーム」の節、[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)、「パスと線のスタイル」の節、[root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md)、「輪郭に沿う回り込み」の節）。
輪郭のパスは `unit` を持たず、座標は単位の無い画像の固有の座標である（`Golem.Project.PathData.readOutlinePath`）。
各座標は、書いた十進の数の 65536 倍を一度だけ整数に丸めて持ち、図版を置く大きさへの拡大と縮小を、その整数から有理数で行う。

HTML と EPUB はリフローなので、パスの形を使わない。
閉じたパスのボックスの文字は、本文の流れの中の段落として書く。

## フレーム

ページの任意の位置にフレームを置き、その中に文字か画像を置ける（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。
文字を組むフレームは、扉の飾りの文、章の扉の引用、本文の外に置く囲み記事などに使う。
画像を置くフレームは、履歴書の写真の欄のように、ページの決まった位置の枠に画像を置くのに使う。
フレームは、「パスとボックスモデル」の節の閉じたパスのボックスであり、その内側に中身を置く。
フレームの中身は、文字（段落の列）か画像のどちらか一方である。
マスターページが置くフレームには、そのページのノンブルと柱も並べて置ける（[root ADR 0809](adr/0809-place-folios-and-running-heads-in-master-frames.md)）。
この節では、文字を中身にするフレームをテキストフレームと呼ぶ。
フレームの形と位置は `style.toml` にだけ書き、原稿にはフレームの名前と、その中身か内容の変数を書く（「幾何の隔離」）。

### フレームの定義

フレームは、`style.toml` の `[frames.<名前>]` で定義する。
名前は、スタイルの名前と同じく、英小文字で始まり、英小文字、数字、`-` だけからなる（違えば G03146）。
フレームの形は、次のどちらか一方で決める。

- `x`、`y`（横組みのテキストフレームでは代わりに `y-baseline` も使える）、`width`、`height`：矩形のフレーム。`width` と `height` は 0 より大きい長さである。
- `path` と `unit`：「パスの記法」の節の閉じたパスと、その座標の単位（`mm`（既定）、`pt`、`Q`）。

矩形のキーと `path` の両方を持つか、どちらも持たないフレームは G03285 とする。
`path` を持たず、矩形のキーの一部だけを持つフレームは G03286 とする。
`path` が `Z` で閉じていない部分パスを持つときは G03287 とする。

座標の原点は、仕上がりの寸法（TrimBox）の上の端であり、`y` は下へ増える。
横の基準は `x-from` で決め、`left`（既定、左の端から右へ）、`inside`（のどの端から小口へ）、`outside`（小口の端からのどへ）のどれかとする。
`inside` と `outside` では、左右のページでフレームを鏡に映して置く。
`path` の座標も、同じ原点と向きとし、`x-from` に従って鏡に映す。
左右固定モード（`[page]` の `layout = "single"`）では、ページの偶奇で左右を反転しないので、`x-from` の `inside` と `outside` を G03288 とする。

長さは、`style.toml` のほかの長さと同じ単位と、値の名前（「組版用の値の名前」の節）で書く。
`zw` は、フレームの段落スタイルの文字の大きさで解く。

矩形フレームの `position-anchor = { path = "guide", point = "corner" }` は、`[paths.guide]` のアンカーポイント `corner` を原点にする（[root ADR 0571](adr/0571-name-path-anchor-points.md)）。
`x` と `y` は原点からの符号付きの距離であり、横はパスの `x-from` が定める向き、縦は下を正とする。
`position-anchor` の `path` と `point` は文字列で書き、どちらも必須とする。
参照先のパスは、フレームと同じページに描く指定が無くても使える。
パスの横の基準が右端になるページでは、仕上がりの幅から矩形の右辺の座標を引いた値が、ページ左端から矩形の左辺までの距離になる。
フレームに `x-from` か `path` を併記した場合は G03144、`position-anchor` に `point` が無い場合は G03166 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

矩形の横組みテキストフレームは、`y` の代わりに `y-baseline` で、最初の行のベースラインの位置を書ける（[root ADR 0562](adr/0562-position-horizontal-text-frames-by-first-baseline.md)）。
`y-baseline` は、仕上がりの上端から下へ測った距離であり、`position-anchor` を持つフレームでもこの原点で読む。
組版では、フレームの段落スタイルの文字の大きさに 88/100 を掛けて組版単位（sp）に丸めた値を、仮想ボディの上端からベースラインまでの距離とし、`y-baseline` からこの距離を引いた位置を矩形の上端とする。
この丸めは、横組みの行を描くときの丸めと同じである。
`height`、枠の線、回り込み、収まりの検査は、この上端から決めた矩形を使う。
二行目からの行は、最初の行から段落スタイルの行送りで置く。
最初の行の文字スタイルの大きさとルビは、ベースラインの位置を変えない。
文字を持たないフレームも、段落スタイルの文字の大きさで矩形を決める。

`y-baseline` は次の場合に誤りとし、どれも [G03339](diagnostics/03.md#g03339) を出す。

- `y` と `y-baseline` を併記した場合。後に書いたキーの位置に出す。
- 縦組み（フレームの `writing-mode` か `[page]` の値）、`path`、`image` のフレームに書いた場合。`y-baseline` の位置に出す。
- 求めた矩形の上端が、仕上がりの上端より上になる場合。`y-baseline` の位置に出す。
- マスターページの `body-frame` が `y-baseline` のフレームを指す場合。`body-frame` の値の位置に出す。

原稿の `@frame` が `y-baseline` のフレームに図版を置く場合は、その `@frame` に [G03340](diagnostics/03.md#g03340) を出す。
`y` と `y-baseline` を併記したフレームは、矩形を決められないので置かない。

フレームは、段落スタイル（`paragraph-style`、既定は `body`）、書字の方向（`writing-mode`、既定は `[page]` の値）、本文の流れとの関係（`wrap` と `wrap-gap`）、マスターページが置くときの中身（`text`、`markup`、`image` のどれか一つ）、枠の線のスタイル（`line-style`）、画像の合わせ方（`fit` と `fit-anchor`）を持つ。
`text` は、記法を読まずに字のまま組む文字列である。
`markup` は、原稿のインラインの記法で書く中身であり、ノンブルと柱を置ける（「[ノンブルと柱を置くフレーム](#ノンブルと柱を置くフレーム)」の節）。
`image` は、画像のファイルのパス（プロジェクトのルートからの相対パス）であり、`alt` はその代替テキストである。
`text` と `image` の両方を持つフレームは G03315 とする。
`markup` を `text` か `image` と一緒に持つフレームは、`markup` の値の位置で G03436 とする。
`image` のファイルが無ければ G02033、パスが使えなければ G02060、形式が図版の形式（PDF、PNG、JPEG、SVG）でなければ G02074 を、`image` の値の位置に出す。
`alt` は書かなくてよい。
マスターページが置く画像は、HTML と EPUB に書かないからである。
`line-style` は、`[line-styles]` の線のスタイルの名前であり、フレームの形のパスに沿って、その線のスタイルで枠を引く（「パスと線のスタイル」の節、[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。
`line-style` の無いフレームは、枠を引かない。

```toml
[frames.title-ornament]
x = "20mm"
y = "40mm"
width = "80mm"
height = "20mm"
x-from = "outside"
paragraph-style = "ornament"
text = "いつか、どこかで"

[frames.round]
path = "M 60 30 C 60 46.5685 46.5685 60 30 60 C 13.4315 60 0 46.5685 0 30 C 0 13.4315 13.4315 0 30 0 C 46.5685 0 60 13.4315 60 30 Z"
unit = "mm"
```

### フレームを置く

フレームは、二つの方法で置く。

- マスターページ：`[masters.<名前>]` の `frames = ["<名前>", …]` に挙げたフレームを、そのマスターページを使うすべてのページに置く。中身は、`[frames.<名前>]` の `image` があればその画像、無ければ `text` である。マスターページの `paths` は、「パスと線のスタイル」の節に書く。
- 原稿：ブロックコマンド `@frame <名前>` と、その本体の段落か図版を書くと、フレームを一つのページに置き、本体をそのフレームの中身にする。本体が図版（`@figure`）一つなら画像の中身、段落の列なら文字の中身である。

`@frame` と `frames` の名前が `[frames]` にないときは G03289 とする。
`@frame フレーム名 変数名` の形で、内容の変数を中身にできる（[root ADR 0531](adr/0531-content-variables-declared-by-set.md)）。
二つ目の引数は同じファイルの名前、名前を並べて取り込んだ名前、名前空間つきの名前のいずれかである。
二つ目の引数と本体の両方を書けば G02337 を出して本体を捨てる。
変数名が未定義なら G02002、値が内容の変数の型でなければ G02338 を出し、フレームを置かない。
LSP は二つ目の引数を変数の参照として検索し、変数の名前を変えるときに書き換える。

引数の形が `@frame フレーム名` か `@frame フレーム名 変数名` でなければ G02255 とする。
本体に段落でも図版でもないブロックがあるときはブロックごとに G02256 として捨て、本体の段落の `@style` は G02013 とする。
本体の改ページの仲間も、段落の前の行に続けて書いて同じまとまりにしたもの（「続けて書いたブロックコマンドと本体」の節）を含め、一つごとに G02256 とする（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。

本体に図版と段落を混ぜれば、そのフレームに一つ G02329 を `@frame` の位置に出す。
図版を二つ以上書けば、二つ目からの図版ごとに G02330 をその図版の位置に出す。
どちらのときも、そのフレームを置かない。
G02256 で捨てたブロックは、G02329 と G02330 の数に入れない（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。

フレームの中の図版は、キャプションも図番号も持たない。
キャプションがあれば図版ごとに一つ G02331 を出してキャプションを捨て、図版を置く引数（`width`、`wrap`、`rotate`、`outline`、`split`、`spread`、`extent`、`caption-position`、`caption-align`、`caption-gap`）があれば引数ごとに G02332 を出してその引数を捨てる。
画像のファイル、`alt`、`web`、`page` は、本文の図版と同じに書き、同じに検査する（「図版」の節）。

次のページの規則は PDF だけに当てる（HTML、EPUB、プレーンテキストは、`@frame` の位置に中身を書く）。
`@frame` のフレームを置くページは、同じソースファイルで `@frame` より前にあって行を持つブロックのうち、最も近いものの最後の行が置かれたページとする。
行を持たないブロック（図版、別の `@frame`、改ページの命令など）は飛ばして数える。
前に行を持つブロックが無ければ、`@frame` より後にあって行を持つブロックのうち、最も近いものの最初の行が置かれたページとする。
どちらも無ければ、そのソースファイルの出力の最初のページとする。
`@frame` のブロックは、本文の流れで場所を占めない。
前後の段落の間隔と `@need-lines` は、`@frame` が無いときと同じに当てる。

一つのページには、マスターページが置くフレームを先に、`@frame` のフレームを本の順に置く。
一つのページに同じ名前のフレームが二つ置かれるときは G07140 とし、二つめ以降は置かない。
続きのフレーム（「フレームの続き」の節）が、同じページのほかのフレームと同じ名前になるときも G07140 とする。

### フレームの続き

テキストフレームに入らない文字は、`style.toml` の `[frame-links.<名前>]` で指定した次のフレームに流す（[root ADR 0674](adr/0674-frame-overflow-severity.md)）。
フレームの形と位置は `[frames.<名前>]` に書き、続きの指定だけを別の表に書く。

```toml
[frame-links.lead]
next = "middle"

[frame-links.middle]
next = "end"
page-offset = 1
```

この例では、`@frame lead` の本文を、同じページの `lead`、`middle`、次のページの `end` の順に流す。
`next` は続きのフレームの名前であり、`page-offset` は直前のフレームからのページの差で、0（既定）か 1 である。
最初のフレームと、`next` をたどって通るフレームを、そのフレームの列と呼ぶ。
続きを指定していないフレームは、長さ一の列である。

設定の誤りは、プロファイルによらずエラーとし、あふれとは別のコードにする。

- 表の名前か `next` のフレームが `[frames]` に無いか、`next` を書いていない：G03390
- `next` をたどると元のフレームに戻る（自分を `next` にした場合を含む）：G03391
- 二つの表が同じフレームを `next` にする：G03392
- `next` のフレームを、マスターページの `frames` か `body-frame`、または `@frame` でも置く：G03393
- `page-offset` が 0 と 1 のどちらでもない：G03394

本文を持つのは最初のフレームだけであり、続きのフレームは最初のフレームの中身だけを受ける。
列のフレームは、最初のフレームを置いたときに、それぞれのページに置く。
続きのフレームが本の最後のページより後になり、そこに流す文字があるときは、本の最後に続きのためのページを足す。
そのページは、最後のページと同じ段を持ち、本文を持たない。
文字の無い続きのフレームのためには、ページを足さない。

マスターページが置くフレームの列は、ページごとに新しく始める。
ページの差が 1 の続きは原稿の `@frame` からだけ始めるので、マスターページの列は、ページの差が 1 の続きの手前で終える。
マスターページのフレームのうち回り込む（`wrap = "around"`）ものは、同じページの続きのフレームの回り込みも、本文を割り付ける前に決める。
続きのフレームの使い方で、本文を割り付け直さない。

列のフレームには、最初のフレームの段落スタイルと書字の方向で、段落を順に流す（[root ADR 0709](adr/0709-continuation-frames-and-overflow-rectangles.md)）。
続きのフレームに最初のフレームと違う `paragraph-style` または `writing-mode` があるときは、その値は使わず、続きのフレームごとに警告 [G03400](diagnostics.md#g03400) を 1 件出す。
各フレームでは、「パスとボックスモデル」の節の区間に、入りきる行だけを置く。
入らない行があれば、その行の始まりから後を、次のフレームの区間の長さで分け直す。
一行も入らないフレームでも、同じ位置のまま次のフレームへ進む。
行の途中の分け方は、本文の行分けと同じなので、書記素、ルビ、縦中横などの分けられない組は途中で切らない。
同じ段落の続きには、ドロップキャップと段落の前の空きを、もう一度は付けない。
ドロップキャップの段落の最少の行数が入らないフレームには、その段落を置かない。
文字を使い切れば、後のフレームは空のままにする。
見開きに描くフレームの中身は、一度だけ数える。

列の最後のフレームまで流しても文字が残るときだけ、G07139 を一件出す。
G07139 の重大度はプロファイルで変わり、dev では警告、prod と `golem preflight` ではエラーである。
dev では、入った行を置き、残りを捨てて PDF を書く。
prod では PDF を書かない。
ほかのページの diagnostic は集める。
マスターページの列は、フレームごとに一件だけ出し、残ったページを事実の `occurrences` に並べる。
事実には、起点のフレーム、通ったフレームとそのページと外接矩形、残った最初の字と最後の字の原稿の位置、残った拡張書記素の数を書く（[G07139](diagnostics.md#g07139)）。
外接矩形は、回転前の PDF の既定のユーザー空間の絶対座標（塗り足しを差し引かない座標）を 65536 倍した sp の左、下、右、上であり、`layout-map.json`（「組版結果と原稿の対応表」の節、[root ADR 0663](adr/0663-layout-source-map.md)、[root ADR 0709](adr/0709-continuation-frames-and-overflow-rectangles.md)）の `rect` と同じ座標系で表す。
マスターページのフレームの文字のように原稿の位置が分からない中身では、原稿の位置を書かない。
画像のフレームと G07150 の規則は変わらない。

HTML と EPUB は、`@frame` の位置に中身を一度だけ書き、続きのフレームを書かない。
エディタの試し組みには、`golem build --target pdf --profile dev --snapshot-stdin` を使う。
`--snapshot-stdin` は、`golem kinsoku` と同じ形の JSON（「golem kinsoku」の節、[root ADR 0675](adr/0675-custom-kinsoku.md)）を標準入力から読み、`files` にあるファイルをディスクのファイルの代わりに使って組む。
各 diagnostic の事実には、入力の `revision` を `revision` として足す。
dev で PDF だけを組むためのものなので、`--profile prod` と併用したときと、ターゲットを `--target pdf` 一つだけにしていないときは、使い方の誤りとして終了コード 2 で終える。
標準入力を読めないときは、終了コード 1 で終える。

試し組みは、組んだ PDF を `build/pdf/` に書く。
`--no-output` を足すと、同じ入力を同じように組んで diagnostics だけを返し、プロジェクトのフォルダの中には何も書かず、何も消さない（[root ADR 0776](adr/0776-try-a-snapshot-without-writing-output.md)）。
終了コードは、エラーの diagnostic があれば 1、無ければ 0 である。
diagnostics は `--no-output` の無いときと同じで、書く先の状態だけで決まる G08013、G08104、G08136 と、書き込みの失敗だけは出さない。
`--no-output` は、`--snapshot-stdin` が無いときと、`--source-map` を付けたときは使えない。
`--timings` とは一緒に使える。

試し組みは、フォントの使用を確かめない。
そのため、`--snapshot-stdin` は、`--no-output` の有無によらず、`--font-approval`、`--staging-dir`、`--check-font-licenses` と一緒には使えない。
ディスクか標準入力の `manifest.toml` に `check = "ktav"` があれば、`--no-output` の無い試し組みは、組まずに G08126 を `manifest.toml` の先頭に出し、終了コード 1 で終える。
`--no-output` の試し組みは、成果物を書かないので、`check = "ktav"` があっても ktav を呼ばずに組む。
使えないオプションの組は、標準入力を読む前に、終了コード 2 で拒む。

`frame` は組み込みのブロックコマンドの名前なので、プラグインが `frame` という名前のブロックコマンドを定義すると、ほかの組み込みの名前と同じ diagnostic になる。

マスターページが置くフレームのうち、そのページのマスターページかマニフェストの章の項目の `body-frame` に挙げたフレームは、本文を流し込むフレーム（原稿の統計の「マスターフレーム」）になる（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)、「マスターフレーム」の節）。
ほかのフレームは、マスターフレームとは別のものである。

### マスターフレーム

マスターフレームは、ページの本文を版面の代わりに流し込むフレームである（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）。
`[masters.<名前>]` の `body-frame = "<フレームの名前>"` は、そのマスターページを使うページのマスターフレームを決める。
マニフェストの章の項目の `body-frame` は、そのファイルのページのうち `@master` で切り替えていないページのマスターフレームを、マスターページの `body-frame` より優先して決める。
`@master` で切り替えたページは、切り替えた先のマスターページの `body-frame` を使う。
`body-frame` の無いページのマスターフレームは、版面である。

マスターフレームは、次の条件を満たさなければならない。

- そのマスターページの `frames`（引き継いだものを含む）に挙げたフレームである。挙げていなければ、`style.toml` では `body-frame` の値の位置に G03318 とし、マニフェストでは、`@master` で切り替えていないページのマスターページの `frames` と照らして、章の項目ごとにマニフェストの先頭に G03319 とする。
- 矩形のフレームである（違えば G03320）。
- 行長の向きの長さ（横組みでは幅、縦組みでは高さ）が、版面の行長の向きの長さ（段組みでは、段の幅と段間の和）と 0.01 mm（1858 sp）未満の差で等しい（差が 1858 sp 以上なら G03321、[root ADR 0714](adr/0714-compare-master-frame-measures-to-a-hundredth-of-a-millimetre.md)）。等しいとみなした場合も、組版には版面の行長を使う。
- `text` も `markup` も `image` も持たない（持てば G03322、[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)、[root ADR 0809](adr/0809-place-folios-and-running-heads-in-master-frames.md)）。マスターフレームには本文だけを流し、枠の線だけを描く。
- 行の進む向きの長さが、`[page.grid]` の文字の大きさ以上である（短ければ G03323）。

G03320 から G03323 は、`style.toml` の `body-frame` ではその値の位置に、マニフェストの `body-frame` では章の項目ごとにマニフェストの先頭に出す。
フレームの長さは、フレームを描くときと同じく、フレームの段落スタイルの文字の大きさで解く。

マスターフレームの位置と、行の進む向きの長さは、版面と違ってよい。
段は、版面と同じ段数と段間で、マスターフレームを分ける。
行の進む向きの長さを E、版面の行送りを P、`[page.grid]` の文字の大きさを F とすると、そのページの版面の行数 L は `floor((E − F) ÷ P) + 1` とする。
これは、版面の段の長さ `(L − 1) × P + F` が E 以下になる最大の L である。
格子への配置では、この L が各段に収まる行の数になる。
自由な配置では、この L から決めた段の長さ `(L − 1) × P + F` に行ボックスの全長を収める（[root ADR 0712](adr/0712-lines-of-master-frames-in-the-free-alignment.md)）。
すべての行の行送りが P のとき、収まる行の数は `floor(((L − 1) × P + F) ÷ P)` となる。
ページは、各ページの最初の行より前にある最も近い `@master`（「柱とノンブル」の節）で決まるマスターフレームの行数で分ける。
`@master` も `body-frame` も無い本のページの分け方は、この節の前と変わらない。

マスターフレームは、`frames` に挙げても普通のフレームとしては中身を組まず、`paragraph-style`、`wrap`、`wrap-gap`、`writing-mode` を使わない。
`wrap = "around"` を書いても、本文の行を短くしない。

### フレームに画像を置く

画像を中身にするフレームは、画像をフレームの外接矩形に合わせて置き、フレームのパスで切り抜いて描く（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）。
合わせ方は、`[frames.<名前>]` の `fit` で、InDesign の合わせ方と同じものから選ぶ。

| `fit` | InDesign | 大きさ |
| --- | --- | --- |
| `"none"`（既定） | 合わせない | 100% |
| `"fill-proportionally"` | フレームに均等に流し込む | 縦横の比を保ち、外接矩形を覆う最小の倍率 |
| `"fit-proportionally"` | 内容を縦横比率に応じて合わせる | 縦横の比を保ち、外接矩形に収まる最大の倍率 |
| `"fit-content"` | 内容をフレームに合わせる | 縦と横を別の倍率で、外接矩形と同じ大きさ |
| `"center"` | 内容を中央に揃える | 100% |

画像を置く位置は、基準点で決める。
`fit-anchor` は基準点を `"top-left"`、`"top"`、`"top-right"`、`"left"`、`"center"`（既定）、`"right"`、`"bottom-left"`、`"bottom"`、`"bottom-right"` から選び、画像のその点を外接矩形の同じ点に合わせる（`"none"` も `fit-anchor` に従う、[root ADR 0729](adr/0729-align-fit-none-with-fit-anchor.md)）。
ただし、`"center"` は `fit-anchor` によらず中心をそろえる。
`"fit-content"` は外接矩形と同じ大きさなので、基準点によらず同じ位置になる。
`fit` と `fit-anchor` の誤った値は G03006 とする。

外接矩形は、フレームのパスの外接矩形であり、`x-from` で鏡に映した後のものである。
曲線は、ボックスに文字を流すときと同じく折れ線に近似して外接矩形を求め、その辺を sp に外向きに丸める。
`fit-anchor` の左右は鏡に映さないので、左右のページで同じ側にそろう。

100% の大きさは、画像の形式ごとに次のとおり決める。

- PNG と JPEG：画素数を、画像の持つ解像度（PNG の `pHYs`、JPEG の JFIF の密度）で割った大きさ。解像度を持たない画像（単位の無い `pHYs`、密度が 0 のものを含む）は 72 ppi とする。
- PDF：本文の PDF の図版と同じく、`page` のページの切り抜きの枠に `Rotate` を当てた大きさ（「PDF の図版」の節）。
- SVG：本文の SVG の図版と同じ固有の大きさ（「SVG の図版」の節）。

倍率と位置は有理数で求め、置く矩形の各辺を sp に丸める（偶数への丸め）。
画像は、フレームのパスで切り抜いて描く（PDF の `W n`）。
フレームを内容に合わせること、内容に応じた調整、画像を回すこととずらすことは無い。

画像のフレームは、テキストフレームの文字と同じく、PDF のタグ付けの対象外の内容（アーティファクト）として、画像、枠の線の順に描く。
フレームと本文で使う PNG と JPEG の画像は、ファイルの SHA-256 が同じなら一つの画像 XObject にまとめる。
PDF と SVG の画像は、ファイルの SHA-256 と `page` の組ごとに一つの Form XObject にまとめる。
HTML と EPUB では、バイト列が同じ画像を一つにまとめ、出力には本の順で最初に使う画像のファイル名を使う。
配置と代替テキストは、画像を使う箇所ごとに保つ（[root ADR 0531](adr/0531-content-variables-declared-by-set.md)）。
画面で読む PDF は、本文の図版と同じく、画像の色を HTML と同じに変える（「画面で読む PDF」の節）。
golem preflight は、フレームの画像を本文の図版と同じく検査し、解像度の検査（G09006、G09007）には、置いた矩形で求めた実際の解像度を使う。

印刷用 PDF のビルドは、本文の図版とフレームに置く PNG と JPEG の実効解像度を検査する（[root ADR 0548](adr/0548-report-low-image-resolution-in-print-pdf-builds.md)）。
画像の幅と高さの画素数を配置した幅と高さで割り、小さいほうを整数に切り下げて ppi を求める。
カラーで 300 ppi、グレースケールで 600 ppi、二値で 1200 ppi を下回った配置に G07151（notice）を一つ出す。
見開きに分けて描く画像では、切り抜く前の配置の寸法を使う。
`silence-notices` に `G07151` を書くと表示を抑える。
入稿用のしきい値は `golem preflight` の設定で指定する。

HTML と EPUB は、`@frame` の画像を `<aside class="frame frame-<名前>">` の中の `<img>`（`alt` を持つ）として書き、合わせ方は使わない。
マスターページが置くフレームの画像は、文字と同じく書かない。
プレーンテキストは、`@frame` の画像の `alt` を、本文の図版と同じく書く。

### ノンブルと柱を置くフレーム

マスターページが置くフレームの中身は、`[frames.<名前>]` の `markup` に、原稿のインラインの記法で書ける（[root ADR 0809](adr/0809-place-folios-and-running-heads-in-master-frames.md)）。
`markup` では、`[folio]` がそのページのノンブルに、`[running-head]` がそのページの柱になる。
そのため、ノンブルと柱を一字の空きを挟んで並べるような組み方を、一つのフレームで書ける。

```toml
[masters.body]
frames = ["header"]
folio = { position = "frame", format = "{n}", character-style = "folio" }
running-head = { position = "frame", even = "title", odd = "heading.1.numbered" }

[frames.header]
x = "17mm"
y = "10mm"
width = "98mm"
height = "5mm"
x-from = "outside"
paragraph-style = "header" # align = "away-from-spine"
markup = { even = "[folio][aki 1zw][running-head]", odd = "[running-head][aki 1zw][folio]" }
```

`markup` の値は、両方のページに使う文字列一つか、`even`（偶数ページ）と `odd`（奇数ページ）の両方を持つ表である。
表に片方だけを書けば G03166、文字列でも表でもない値は G03142 とする。
偶数と奇数は、柱と同じくページの通し番号で決め、左右固定モードでも同じである。
上の例は左綴じの本のもので、右綴じの本では偶数ページが右に来るので、`even` と `odd` の並びを逆に書く。
縦組みの本では、ノンブルと柱を横に並べるフレームに `writing-mode = "horizontal"` を書く。
縦組みの本の段落スタイルには `align = "away-from-spine"` を書けない（G03118）ので、右のページの側は、`[fill][running-head][aki 1zw][folio]` のように `[fill]` で行の終わりに寄せる。
フレームの行の長さは、段落スタイルの文字の大きさの八倍以上が要る（「閉じたパスの内側に文字を置く」の節）ので、ノンブルだけのフレームも広めに取り、段落スタイルの `align` で寄せる。

#### `markup` に書けるもの

文字列一つを、段落一つとして読む。
空の文字列は、段落の無い中身である。
書けるものは、字、原稿と同じエスケープ、`[folio]` と `[running-head]`、次の表の「書ける」のコマンドである。

| 種類 | コマンド | `markup` |
|---|---|---|
| 字の見た目 | `style`、`strong`、`bold`、`italic`、`code`、`color`、`kenten`、`lang`、`outline`、`ot-features`、`font-axes`、`font-fallback` | 書ける。中に `[folio]` と `[running-head]` も書ける |
| 字の組み方 | `ruby`、`warichu`、`upright`、`tcy`、`number-text`、`dakuten`、`ivs`、`cid`、`q`、`shy`、`distribute` | 書ける。中に `[folio]` と `[running-head]` は書けない |
| 空き | `aki`、`fill`、`kern` | 書ける |
| 参照と注 | `ref-number`、`ref-title`、`ref-page`、`cite`、`cites`、`index`、`note`、`sidenote`、`endnote`、`link` | 書けない |
| ほか | `math`、`hide`、`br`、`join-left`、`join-up` | 書けない |

書けないものは、`markup` の値の位置で G02356 とする。
式、ラベル、段落の区切り、強制改行、プラグインと `.emet` のコマンド、チャネル項目も G02356 である。
マスターページのフレームは多くのページに繰り返し出るので、文書の中の一か所を表すものは意味を持たない。
変数の値は、柱の書式の差し込みで出す。
記法の誤りと未知のコマンドは、原稿と同じコードを `markup` の値の位置に出す。
`markup` の diagnostic は、マスターページが使わないフレームでも出す。

`[folio]` と `[running-head]` は、引数も本体も取らない。
この二つは `markup` だけのコマンドで、原稿に書けば、同じ名前のコマンドの定義が無い限り G02022 になる。

`@frame` で置いたフレームと、`[frame-links]` の続きのフレームでは、`text` と同じく `markup` を使わない。
HTML、EPUB、プレーンテキストはマスターページのフレームを出さないので、`markup` はこの三つの出力を変えない。

#### `position = "frame"` との組

`[folio]` と `[running-head]` は、マスターページの `folio` と `running-head` の `position = "frame"` と必ず組で書く。
柱とノンブルが二重に出ることと、どこにも出ないことを防ぐためである。

| 組の崩れかた | コード | 位置 |
|---|---|---|
| `frames` のどれかの `markup` に命令があるのに、対応する `folio` か `running-head` が無いか、その `position` が `"frame"` でない | G03437 | `markup` の値。`position` があれば関連する位置に添える |
| `position` が `"frame"` なのに、`frames` のどの `markup` にも対応する命令が無い | G03438 | `position` の値 |

検査は、`based-on` で引き継いだ後のマスターページごとに、命令一つにつき一件とする。
命令は、`even` と `odd` のどちらかにあれば、あるとみなす。
親のマスターページで同じ命令に同じコードを出していれば、子では出さない。
`markup` に誤りのあるフレームが `frames` にあれば、そのマスターページの G03438 は出さない。
柱だけを消す子のマスターページは、`running-head = { position = "frame", content = "none" }` と書く。

#### 命令が出すもの

`[folio]` は、そのページのマスターページの `folio` の `format` で書いた、ページラベルの番号を出す。
`[running-head]` は、そのページのマスターページの `running-head` が、そのページに出す柱を出す。
柱の書式が二行以上なら、行のあいだで改行する。
命令を文字スタイルなどで囲んでいれば、囲みを行ごとに分けて当てる。

縦組みのフレームでは、次の二つだけが横組みと違う。

- 表記を決めていない番号は、目次のページ番号と同じく `[numbers]` の `vertical` の表記で書く。
- 見出しの正立、縦中横、数は、横書きの字に直さず、見出しのまま写す。

字の見た目は、フレームの段落スタイル、`markup` で命令を囲む文字スタイル、`folio` か `running-head` の `character-style` の順に、外から内へ当てる。
字と字の空きには、フレームの段落スタイルの `aki-set` を使う。
行を折り返す位置は、フレームの行の長さで決める。
フレームに収まらなければ、ほかの中身と同じく G07139 とする。
柱が版面の幅や判型を越えることの検査（G07051、G07052）は、`position = "frame"` の柱に当てない。

ノンブルと柱の値は、ページの分け方が決まった後に入れる。
そのため、`markup` の中身は、本文の行とページの数を変えない。
`[frame-links]` の続きのために本文の最後のページの後に足したページでも、マスターページの `markup` のフレームを置く。
見開きの隣のページにも描く行には、フレームを置いたページの値を出す。

#### 値の無いページ

白ページでは、`[folio]` か `[running-head]` を含む `markup` の段落を組まない。
命令を含まない `markup` は、`text` と同じく白ページにも出す。
全面の図版が覆うページには、`text` のフレームと同じく `markup` のフレームも置かない。

白ページのほかで値が無くなるのは、柱だけである。
「柱とノンブル」の節の規則で柱を描かないページでは、柱の値が無い。
値の無い `[running-head]` は字を出さず、段落の端にある隣の空きも、次の規則で除く。

1. 文字スタイルなどの囲みを開き、中身を左から順に並べる。`[aki …]`、空白（U+0020 と U+3000）、値の無い命令を「空き」と呼ぶ。
2. 並びの先頭から続く空きの中に、値の無い命令が一つでもあれば、その空きをすべて除く。一つも無ければ、何も除かない。
3. 並びの末尾から続く空きにも、同じことをする。
4. 中身の無くなった囲みを除く。

残るものがなければ、段落を組まない。
並びの途中にある値の無い命令は字を出さず、両側の空きは残る。
`[fill]` と `[kern …]` は、この規則では空きに数えない。
`[running-head][fill][folio]` の柱が無いときに、ノンブルを行の終わりに保つためである。

たとえば `[folio][aki 1zw][running-head]` は、章の始まりのページではノンブルだけになる。
柱を囲む括弧のように、柱と一緒に消えるべき飾りは、`markup` ではなく柱の書式に書く。

### フレームに文字を組む

フレームの中身は、フレームの段落スタイルと書字の方向で、「閉じたパスの内側に文字を置く」の規則で組む。
行は、フレームの行の始まりの辺から、段落スタイルの行送り（`line-pitch`、無ければ版面の行送り）で並べ、本文の行の位置には合わせない。
段落スタイルの字下げ（`indent`、`first-line-indent`、`end-indent`）は使わない。
ただし、ドロップキャップの段落では、`indent` をどの行にも当てる（次の段落）。
段落と段落のあいだは空けず、次の段落は次の行から始める。

フレームの行は、フレームの段落スタイル（`based-on` をたどった値）の `align` でそろえる（[root ADR 0624](adr/0624-align-the-lines-of-text-frames.md)）。
値ごとの行の分け方と置き方は、本文と同じく「行揃え」の節の表と規則に従う。
揃えの基準になる行の領域は、その行が置かれる行の区間（「閉じたパスの内側に文字を置く」の節）である。
`left`、`center`、`right`、ノド側と小口側の揃えの段落は `\raggedright` と同じ方法で行に分け、`distributed` の段落は最後の行も書記素のあいだに余りを配る。
`towards-spine` と `away-from-spine` は、横組みのフレームで、フレームを置いたページのノドと小口で読む。
縦組みのフレームでは、本文と同じく `left` を天付き、`right` を地付きと読み、`towards-spine` と `away-from-spine` は `left` と同じく行の始まりに寄せる。
`align` を書かない段落スタイルは `left-justified` なので、最後のほかの行を両端揃えで組み、最後の行を行の始まりに寄せる。
ドロップキャップの段落は、`align` を使わず、`left-justified` と同じく組んで、次の段落の規則でそろえる。

フレームの段落スタイルが `drop-lines = n` を持てば、フレームの中の段落にも、本文と同じ規則でドロップキャップを組む（「ドロップキャップ」の節、[root ADR 0510](adr/0510-drop-caps-in-text-frames.md)）。
`@frame` の本体の段落にも、マスターページが置くフレームの `text` と `markup` の段落にも当てる。
`markup` では、ノンブルと柱の値を入れた後の段落の先頭で、ドロップキャップを組むかを決める。
本文と同じく、テキストでないインラインで始まる段落と空の段落には組まない（「ドロップキャップ」の節）。
テキストでないインラインで始まる `@frame` の本体の段落には、本文と同じく段落ごとに一つ G07143 を出す。

ドロップキャップの字の位置は、1 行目から n 行目のフレームの行の始まりのうち、最も内側（行の進む向きで最も後ろ）のものにそろえる（[root ADR 0512](adr/0512-align-drop-caps-in-path-frames-to-the-innermost-start.md)）。
これを、そろえる始まりと呼ぶ。
字は、そろえる始まりから `indent` だけ離れた位置に置く。
1 行目から n 行目までの行は、そろえる始まりに、`indent`、ドロップキャップの字の送り幅、`drop-gap` を足した位置から始め、フレームのその行の終わりまでを長さとする。
矩形のフレームではどの行の始まりも同じなので、行の長さは、フレームの行の長さからこの三つを引いた長さになる。
パスの形のフレームでは、行ごとに始まりが違うので、字は内側の行にそろい、外側に出た行の始まりとのあいだはフレームの中の空きとして残る。
「ドロップキャップ」の節の脇の行の規則と同じく `indent` はどの行にも当てるので、n 行目より後の行も `indent` だけ短くする。
段落の行が n 行より少なければ、空の行で補う。
補った空の行を含め、1 行目から n 行目までがフレームに収まらなければ、ほかの中身と同じく G07139 とする。
フレームの段落は次の段やページへ送らないので、G07145 の送りの規則は当てない。
1 行目から n 行目までに長さが 0 以下になる行があれば G07150 とし、そのフレームに中身を置かない。
マスターページが置くフレームの G07150 は、G07139 と同じく、フレームごとに一度だけ出す。

フレームの `writing-mode` は、そのフレームの段落の組み方と描き方を決める（[root ADR 0490](adr/0490-test-the-writing-mode-of-a-frame.md)）。
書かなければ、`[page]` の `writing-mode` を使う。
行の進む向き、字の送りの測り方、字形の向き、縦中横、数の表記は、フレームと同じ方向の本の本文と同じ規則で決める。
たとえば、横組みの本の中の縦組みのフレームでは、和文を縦書きの方向でシェイピングして送りを測るので、`vpal` と `vkrn` が行分割の幅に入る。
欧文は回転して組み、数は `[numbers]` の `vertical` の表記で書く。
プラグインの文脈の `writing-mode` は、フレームの中でも `[page]` の値である（「本の文脈」の節）。
HTML と EPUB では、フレームごとの書字の方向を使わず、フレームの中身も本全体の方向で書く。

中身がフレームの形に収まらないときは G07139 とし、そのフレームに中身を置かない。
ほかのページの組版は続け、diagnostic を集める。
マスターページが置くフレームの G07139 は、フレームごとに一度だけ出す。
ほかのフレームへ続きを流すこと（スレッド）はしない。

フレームの文字は、柱と同じく、PDF のタグ付けの対象外の内容（アーティファクト）として描く。

### 見開きののどを越えるフレーム

フレームの行がのどを越えて見開きの隣のページへはみ出すとき、その行を隣のページにも描く（[root ADR 0492](adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md)）。
見開きにまたがるタイトルのような組み方のためである。
この節で、行の範囲は、行頭の字から行末の字まで、文字の大きさの高さの矩形を指す。
行がのどを越えるとは、行の範囲の一部が、のどの辺より外にあることを指す。
のどにちょうど接する行と、字の無い行は、のどを越えない。

物理ページ n（1 から数える）の見開きの相手のページは、本の物理ページの数を N として、次のとおり決める。
golem-layout-spec の `spreadPartner` がこれを求める。

- 左右固定モードでは、相手のページは無い。
- n が偶数で n + 1 ≤ N なら、相手は n + 1 である。
- n が奇数で n ≥ 3 なら、相手は n − 1 である。
- ほか（n = 1、n が偶数で n = N）は、相手のページは無い。

相手のページは、のどの側にある。

ページ n のフレームの行がのどを越え、n に相手のページ m があるとき、その行を m にも描く。
m に描く位置は、n の座標を水平に、相手が右にあるなら仕上がりの幅だけ左へ、左にあるなら右へ動かしたものである。
m に描くのは、のどを越え、かつ動かした行の範囲が m の BleedBox（塗り足しが 0 なら TrimBox）と重なる行だけである。
字、字形の向き、大きさ、色と、行の下線、打ち消し線、インラインのコードの背景は、n と同じにする。
m が段を一つも持たないページでも、m に描く。
n には、今のとおり、フレームのすべての行を描く。
行を二つのページに流し分けることはしないので、PDF からテキストを取り出すと、のどを越える行は二度出る。

のどを越える行（下線などの装飾を含む）は、n でも m でも、そのページの BleedBox の矩形でクリップして描く。
トンボの領域に字を描かないためである。
画面用の PDF（塗り足しが 0）では、TrimBox でクリップする。
のどを越えない行は、クリップしない。
相手のページの無いページ（1 ページ目、相手の無い最後のページ、左右固定モードのページ）でも、のどを越える行はクリップし、隣には描かない。
天、地、小口へのはみ出しは、隣のページに描かない。

フレームの枠の線も、行と同じく、のどを越えれば相手のページに描く（[root ADR 0533](adr/0533-draw-frames-first-and-their-borders-across-the-gutter.md)）。
枠の帯は、枠の線が描くものを囲む矩形（golem-typeset の `ShapeDrawn` の `sdBounds`）とする。
帯の一部がのどの辺より外にあるとき、枠はのどを越える。
帯の外の縁がのどの辺にちょうど接する枠は、のどを越えない。
ページ n のフレームの枠がのどを越え、n に相手のページ m があるとき、その枠を m にも描く。
m に描く位置は、行と同じく、n の座標を仕上がりの幅だけ水平に動かしたものであり、動かした帯が m の BleedBox（塗り足しが 0 なら TrimBox）と重なるときだけ描く。
m では、枠を、相手のページから来るフレームの行と同じ位置（「描く順」の節の 2）に描く。
のどを越える枠は、行と同じく、n でも m でも、そのページの BleedBox（塗り足しが 0 なら TrimBox）の矩形でクリップして描く。
左右固定モードのページと、相手のページの無いページでは、枠を n にだけ描く。

m に描いた行は、m のフレームの行と同じく、アーティファクトとして描く。
ただし、m に置いたフレームとしては数えず、どのページの G07140 も変えない。
m に描いた行にはリンクの注釈を付けず、リンクの飛び先にもしない（どちらも n の行に付ける）。
プリフライトは、m に描いた行を G09012 だけで測り、字の検査（G09004 など）、行長のあふれ（G09013、G07105、G07122）、罫線の検査（G09018）には入れない。
字の使い方は、フォントの埋め込みのために m の分も数えるので、G08103 のページの一覧には m も入る。
m に描いた枠も、G09012 だけで測り、罫線の検査（G09018）には入れない。

G09012 は、フレームの行（n に描いた行と m に描いた行の両方）のうち、のどを越える行とその下線と打ち消し線、およびのどを越える枠について、そのページに相手のページがあれば、のどの辺を測らない。
のどを越えないフレームの行、天、地、小口の辺、相手のページの無いページの行、フレームの行でない行は、今のとおり測る。
m に描いた行の天、地、小口の辺は、m のページの行として測る。
そのため、プリフライトのページの記録（`PageView`）は相手のページがあるか（`pvSpreadPartner`）を、罫線の記録（`RuleView`）はのどを越えるフレームの行の装飾であるか（`rvGutter`）を持つ。

HTML と EPUB の出力は変えない。
画像のフレームと、見開きに置く図版は扱わない。

### 本文の流れとの関係

フレームの `wrap` で、本文との関係を決める。

- `wrap = "none"`（既定）：本文は、フレームを無いものとして組み、フレームと重なってよい。
- `wrap = "around"`：フレームの外接矩形と重なる段ごとに、その段の本文の行のうち、仮想ボディが外接矩形の行の範囲に入る行を、段と外接矩形の重なりの幅の分だけ短くする。

`wrap = "around"` のフレームは、本文とのあいだに `wrap-gap`（既定は `1zw`）の空きを置く（[root ADR 0625](adr/0625-keep-a-gap-around-wrapped-frames.md)）。
値の書き方と単位は `[figures]` の `wrap-gap` と同じで、`zw` は版面の文字の大きさ（`[page.grid]` の `font-size`）を一字とする。
負の値は、範囲の誤りとして G03143 とする。
この節で外接矩形と呼ぶものは、フレームのパスの外接矩形の四辺を `wrap-gap` ずつ外へ広げた矩形（広げた矩形）である。
そのため、短くする行の範囲と短くする幅、短くできないブロックの送りと G07142、G07136 と G07138 の判定は、どれも広げた矩形で行い、本文はフレームのパスの外接矩形から `wrap-gap` 以上離れる。
`wrap = "none"` のフレームは `wrap-gap` を使わず、書いても診断を出さない。

`wrap = "around"` は、マスターページが置くフレームだけが使え、`@frame` で置けば G07137 とする。
外接矩形と重なる段のそれぞれで、重なりは、段の始まりか終わりの辺を含まなければならない。
含まないとき（行の途中を切るとき）は、フレームの位置で G07136 とする。
外接矩形が段の外（余白）にはみ出した部分は、行を短くしない。
段の始まりの側を短くした行は、重なりの幅だけ後ろから始まる。
短くする行と量は、本文の方向とフレームの外接矩形で決め、フレームの `writing-mode` によらない（[root ADR 0490](adr/0490-test-the-writing-mode-of-a-frame.md)）。
短くした本文の行が、本文の文字の大きさ（版面の格子の文字の大きさ）の 8 字に満たないときは G07138 とする。
図版の直後の段落だけを短くする回り込み（G07022）とは別の規則である。

短くするのは、段落、見出し、目次と索引の項目など、行分けで組む行である（[root ADR 0456](adr/0456-keep-every-block-off-around-frames.md)）。
回り込む図版の脇の段落の行は、図版の除外の領域とフレームの両方を避けて組む。
除外の行の範囲に入る行では、行の始めの側と終わりの側のそれぞれで、図版の除外の幅とフレームの切る量のうち大きいほうを行の幅から引く。
除外の行の範囲に入らない行では、フレームの切る量だけを引く。
図版の除外だけで行が 8 字に満たないときは、図版の位置で G07022 とし、G07138 は出さない。
図版の除外だけなら 8 字以上だが、フレームの切る量も引くと 8 字に満たない行があるときは、その行の段落に G07138 を一つ出す。

表、コードブロック、図版（回り込む図版とそのキャプションを含む）は、行を短くして組み直せないので、フレームと重なるときはフレームを越えた位置から置く（送り）。
重なりは、ブロックがページで占める矩形（ブロックの範囲）と、段と重なるフレームの外接矩形とを、行の範囲と行の方向の範囲の両方で比べて調べる。
表とコードブロックのブロックの範囲は、置いた各行の仮想ボディを段の幅に広げた矩形の和であり、図版のブロックの範囲は画像とキャプションの外接矩形である。
ただし、キャプションのある回り込まない図版は、行の方向では段の幅を占めるものとして調べる。
格子に揃える版面では、表、コードブロック、図版の行の範囲を、版面の格子の文字の大きさの仮想ボディで調べる。
回り込む図版がフレームと段の反対の側にあり、行の方向で重ならなければ、送らずに、脇の段落の行を両方の分だけ短くする。
行送りの格子に揃える版面では、フレームの終わりの辺（横組みでは下の辺、縦組みでは左の辺）より後で、行の範囲がフレームと重ならない最初の格子の行から置く。
格子に揃えない版面（`alignment = "free"`）では、フレームの終わりの辺から置く。
送ったブロックの前の空きは、段の始まりに置いたブロックの前の空きと同じく捨てる。
送った後のブロックが段に収まらなければ、ページ分割の規則のとおり、次の段か次のページに置く。

表とコードブロックは、フレームの前と後に分けて置ける。
分け方は、段の区切りで分けるときの規則に従い、表の見出しの行と最初の行を一緒に置き、コードブロックの最初の部分の行数を守る。
ただし、同じ段の続きなので、フレームの後で表の見出しの行は繰り返さない。
表の見出しの行、本体の行、キャプションの行は、送りでフレームを避けるので、行を短くする対象にも G07138 の対象にもしない。

ページ分割は、置こうとするブロックのファイルのマスターページから、ページの段ごとにフレームと重なる範囲を求めて、ブロックを置く。
組んだ後のページのマスターページ（ページの最初の行のファイルで決まる）がそれと違うページでは、次の組み直しで、組んだ後のマスターページのフレームを避ける。
フレームを置いた範囲を持つ空の段で、フレームが無ければその段に収まるブロックが、分けられない最小の部分（図版の全体、表の見出しの行と最初の行、コードブロックの最初の部分）をフレームと重ならずに置ける位置をその段に一つも持たないときは、そのブロックの位置で G07142 とする。
そのブロックは置かず、ほかのブロックは組む。
フレームが無くても空の段に収まらないブロックは、フレームが無いときと同じく置き、G07142 にしない。

`wrap = "around"` のフレームが見開きの相手のページ m へ伸びるときは、m の座標に動かした外接矩形を、m のマスターページのフレームと同じく扱う（[root ADR 0492](adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md)）。
m の本文の行の切り取り、短くできないブロックの送りと G07142、回り込む図版の脇の段落の扱い、G07136 と G07138 は、この節の規則を m にも当てる。
相手のページのマスターページと、相手のページがあるか（本の物理ページの数）は、自分のページのマスターページと同じく、前の組み直しの結果を前提にする。

行を短くすると段落の行が増え、ブロックを送るとページの割り付けが変わり、後の行が別のページに移るので、組版は、短くする行と各ページのマスターページが前の組み直しと同じになるまで組み直す。
ページ番号の参照と同じ回数を組み直しても定まらないときは G07141 とする。

### 各ターゲット

HTML と EPUB は、フレームの位置と形を使わない。
`@frame` の中身は、コマンドの位置に、`<aside class="frame frame-<名前>">` の中の段落として書く。
プレーンテキストは、`@frame` の中身を、コマンドの位置の段落として書く。
マスターページが置くフレームの中身は、HTML、EPUB、プレーンテキストに書かない。
ページの飾りであり、リフローの本文に入れると読み手の流れを切るためである。

原稿の統計（`golem stats`）は、フレームの中身を本文の文字数から除く（[Golem ADR 0355](adr/0355-manuscript-statistics.md)）。
LSP は、`@frame` の後でフレームの名前を、`style.toml` で `[frames]` のキーを補完する。
フレームの枠は PDF だけが描き、HTML、EPUB、プレーンテキストには何も書かない（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。

### 意味論 IR とプラグインの ABI

`@frame` は、意味論 IR の `FrameBlock` になる。
フレームの名前と、段落の列か図版一つを持つ。
CBOR では、タグ 16 の `[16, name, [* block]]` である（`golem-doc.cddl`）。
Emet の `Block` は、`FrameBlock String (List Block)` の構成子を持つ。
`Golem.Doc.Validate` は、フレームの名前がスタイルの名前の形であることと、中身が段落の列か図版一つであることを検査する。
プラグインのブロックコマンドと Emet の関数とフィルタは、`FrameBlock` を返せる。
ABI のバージョンは、v0.1.0-rc4 の後に上げた 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

`@master` は、意味論 IR の `MasterBlock`（マスターページの名前）になる（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）。
CBOR では、タグ 18 の `[18, name]` である（`golem-doc.cddl`）。
名前だけで座標を持たないので、意味論 IR の「幾何の隔離」は変わらない。
Emet の `Block` は、`MasterBlock String` の構成子を持つ。
`Golem.Doc.Validate` は、名前がスタイルの名前の形であることを検査する。
プラグインのブロックコマンドと Emet の関数とフィルタは、`MasterBlock` を返せる。
ABI のバージョンは 9 のままである。

## パスと線のスタイル

PDF のページの任意の位置に、パスを置き、そのパスに沿って太さのある線を引ける（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）。
履歴書のように、罫で区切った欄に文字を書く様式の文書に使う。
線の見た目は線のスタイルで決め、パスと、テキストフレームの枠に当てる。

### レイアウト IR の形

レイアウト IR は、フレーム、罫線、パスを、一つの形（`Golem.LayoutSpec.Shape`）として持つ。
形は、パス、横の基準（`x-from`）、線のスタイル（無いか一つ）、中身を持つ。
パスの座標は sp で、原点は仕上がりの寸法の上の端であり、`y` は下へ増える。
中身は、無いか、文字（テキストフレームの段落）か、画像である。

- テキストフレームは、中身が文字の形である。枠の線のスタイルは、`[frames.<名前>]` の `line-style` である。
- 画像のフレームは、中身が画像の形である（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)、「フレームに画像を置く」の節）。
- 罫線（脚注の区切り線、区切りの罫線、段落と見出しの `rule-before` と `rule-after`、表の罫）は、組んだ後に、帯の中央を通る一つの線分のパスと、罫線の指定の線のスタイルを持つ、中身の無い形になる。
- `[paths.<名前>]` のパスと、原稿の `@path` のパスは、中身の無い形である。

形は、線のスタイルと中身だけを描く。
線のスタイルの無い形は、線を描かない。

### 線のスタイル

線のスタイルは、`style.toml` の `[line-styles.<名前>]` で定義する。
名前は、スタイルの名前と同じ形とする（違えば G03146）。
キーは、罫線の指定のうち線を描く五つ、`weight`（既定は `"0.3pt"`）、`color`、`style`（既定は `"solid"`）、`dash`、`gap` である。
値の検査とコードは罫線の指定（「罫線の指定」の節）と同じであり、`color` が `[color.swatches]` に無ければ G03013 とする。
ほかのキー（`length`、`space-before` など）は、未知のキーとして G03136 とする。

罫線の指定（`[notes.rule]` など）は、今までどおり書ける。
罫線の指定の `weight`、`color`、`style`、`dash`、`gap` は、その罫線の線のスタイルになる。

```toml
[line-styles.frame-border]
weight = "1pt"
style = "thick-thin"

[line-styles.guide]
weight = "0.3pt"
style = "dotted"
```

### `style.toml` のパス

名前の付いたパスは、`style.toml` の `[paths.<名前>]` で定義する。
名前は、スタイルの名前と同じ形とする（違えば G03146）。
キーは次のとおりである。

| キー | 意味 |
| --- | --- |
| `path` | パスのデータ（「パスの記法」の節）。必須 |
| `unit` | 座標の単位。`mm`（既定）、`pt`、`Q` |
| `x-from` | 横の基準。`left`（既定）、`inside`、`outside`。意味はテキストフレームと同じ |
| `line-style` | 線のスタイルの名前 |
| `fill` | 塗り。グラデーションは `"gradient:<名前>"` |
| `anchors` | アンカーポイントの名前、節点番号とハンドルのテーブル |

パスは、開いた部分パスも閉じた部分パスも持てる。
座標の原点と向き、`x-from` の鏡の映し方は、テキストフレームと同じである。
読めないパスのデータは、`style.toml` の値の誤り（G03006）とする。

パスは、マスターページに置く。
`[masters.<名前>]` の `paths = ["<名前>", …]` に挙げたパスを、そのマスターページを使うすべてのページに置く。
`extent` と `spread` の図版を置くページ（「見開きと裁ち落としの図版」の節）には、マスターページのフレームと同じく置かない。

```toml
[paths.resume-rule]
path = "M 20 40 L 190 40"
line-style = "guide"

[masters.body]
paths = ["resume-rule"]
```

アンカーポイントは、パスの節点に付ける名前である（[root ADR 0571](adr/0571-name-path-anchor-points.md)）。
`anchors` の各キーは英小文字で始まり、英小文字、数字、ハイフンからなる。
値は `[部分パス番号, 節点番号]` と書くか、その配列を `at` に置くテーブルとして書く。
部分パスは読み込んだ順に 1 から数える。
節点は各部分パスの始点を 1 とし、各線分とベジェ曲線の終点を順に数える。
`Z` で暗黙に戻る始点と、曲線の制御点は数に入れない。
同じ座標に戻る区間の終点が明示されていれば、別の節点として数える。

テーブルの `incoming` と `outgoing` は、ハンドルを `[dx, dy]` で指定する。
ハンドルを指定した側では、その値を節点の座標に足して、節点に入る区間の第 2 制御点か、節点から出る区間の第 1 制御点とする。
変位は有限の数で書き、パスと同じ座標軸と単位を使う。
片方でもハンドルを指定した区間は三次ベジェ曲線になる。
指定を省いた側には、元の区間が曲線ならその制御点を、直線ならその側の節点を使う。
末尾と始点の座標が異なる閉じた部分パスでは、`Z` が作る区間にもハンドルが当たる。

```toml
[paths.guide]
path = "M 20 50 L 60 30 L 100 50"
unit = "mm"

[paths.guide.anchors]
start = { at = [1, 1], outgoing = [15, 0] }
crest = { at = [1, 2], incoming = [-15, 0], outgoing = [15, 0] }
end = { at = [1, 3], incoming = [-15, 0] }

[frames.note-box]
position-anchor = { path = "guide", point = "crest" }
x = "2mm"
y = "3mm"
width = "25mm"
height = "10mm"
```

この例では、二つの線分を曲げ、矩形フレームの左上を左から 62 mm、上から 33 mm に置く。
隣接する区間が無い側のハンドルは G03167、同じ節点の同じ側への重複指定は G03168 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
ハンドルの変位か、変位を足した制御点の座標が、sp に換算して符号付き 64 ビット整数の範囲を外れる場合は G03143 とする。
表で書いたアンカーに `at` が無い場合は G03166 とする。

`style.toml` のパスとフレームの誤りは、原因ごとに次のコードとする。

- `[paths.<名前>]` に `path` が無い：G03309。
- マスターページの `paths` の名前が `[paths]` に無い：名前ごとに G03310。
- `[frames]` か `[paths]` の `line-style` の名前が `[line-styles]` に無い：値の位置ごとに G03311。
- `[paths]` か `[frames]` のパスに、長さが 0 の部分パス（すべての点が同じ位置にあるもの）がある：部分パスごとに G03312。
- マスターページの `paths` に挙げたパスに線と塗りの指定が無い：マスターページと名前ごとに G03313（警告）。
- 左右固定モードで `x-from` が `inside` か `outside`：フレームと同じく G03288。
- アンカーポイントの部分パス番号か節点番号が範囲外：該当する番号の位置に [G03324](diagnostics/03.md#g03324)。
- `position-anchor` の `path` が `[paths]` に無い：`path` の位置に [G03325](diagnostics/03.md#g03325)。
- `position-anchor` の `point` が指定したパスの `anchors` に無い：`point` の位置に [G03326](diagnostics/03.md#g03326)。

### 原稿のパス

原稿には、ブロックコマンド `@path` でパスを書く。
名前付き引数の `d`（必須）、`unit`、`x-from`、`fill` の値と意味は、`[paths.<名前>]` の `path`、`unit`、`x-from`、`fill` と同じである。
`@path` の前に `@style <名前>` を書くと、その名前の線のスタイルをパスに当てる。

```text
@style resume-rule
@path d="M 20 40 L 190 40" unit=mm
```

`@style` は直後のブロックに当たり、その名前の指す先は直後のブロックで決まる。
直後のブロックが段落なら段落スタイルの名前、`@path` なら `[line-styles]` の名前である。
表に当てる `@style` は `[table-styles]` の名前を取る（[root ADR 0542](adr/0542-unify-block-styles-by-target-kind.md)）。
`@style` の本体を `:::` で囲んだときは、本体が `@path` 一つだけなら線のスタイルを当てる。
明示した本体で表やパスとほかのブロックを混ぜれば、G02013 を出し、`@style` を当てずに本体のブロックを処理する。

`@path` の誤りは、原因ごとに次のコードとする。

- `@path` に当てた `@style` の名前が `[line-styles]` に無い：G02321。パスは置くが、線を描かない。G02322 は重ねない。
- `@path` に `@style` と塗りの指定のどちらも無い：G02322（警告）。パスは何も描かないので、書いた入力が出力に表れないことを知らせる。
- `@path` に `d` が無い：G02323。パスを置かない。
- `@path` に `d`、`unit`、`x-from`、`fill` のほかの引数がある：引数ごとに G02324。その引数を捨てる（ほかに誤りが無ければパスは置く）。
- `d` がパスの記法として読めないか、パスを一つも持たない：G02325。パスを置かない。
- `unit` か `x-from` の値が誤っている：値ごとに G02326。パスを置かない。
- パスに長さが 0 の部分パスがある：部分パスごとに G02327。パスを置かない。
- `@path` に当てた `@style` に名前付き引数がある：引数ごとに G02328。その引数を捨てる。
- `@path` に当てた `@style` の名前が一つでない：G02161。パスは置くが、線を描かない。

`@path` は、`@frame` を書ける場所に書ける。
入れ物の本体（`@frame`、`@note`、`@endnote`、図版のキャプション）に書けば、その入れ物の今のコード（「続けて書いたブロックコマンドと本体」の節の表の「入れ物を作る本体」の行）とする。
図版のキャプションでは、ほかの段落でないブロックと同じく G02118 とする。
`path` は上書きできる組み込みのブロックコマンドである（「プラグイン」の節の「種類」の表）。

パスを置くページは、`@frame` と同じ規則で決める（「フレーム」の節の「フレームを置く」）。
`@path` のブロックは、本文の流れで場所を占めない。
`extent` と `spread` の図版を置くページには、マスターページのパスと同じく置かない。

評価は、パスの座標を意味論 IR に残さず、ソースファイルごとの**原稿の形の表**に入れる。
原稿の形の表は、パスの番号から、パス（単位を解いた sp の座標）、`x-from`、線のスタイルの名前への表である。
評価は、この表を評価の結果（golem-eval の `EvalResult` の `erPaths`）として、意味論 IR と並べて返す。
番号は、ソースファイルの中で、評価の順（関数を展開した後の順）に 1 から振る。
フィルタが宣言したパスは、評価のパスの後に続く番号を取る。
golem-eval は、`d` を golem-project の `Golem.Project.PathData` で、`style.toml` のパスと同じく読む。
PDF の経路は、原稿の形の表を `style.toml` から作るレイアウト IR に足し（golem-typeset の `PdfInput` の `piPaths`）、HTML と EPUB の経路は読まない。

意味論 IR では、`@path` はブロック `PathBlock` になり、そのソースファイルの中のパスの番号だけを持つ。
プラグインの ABI と Emet の `Block` では、パスのブロックは、番号の形か、宣言の形（`d`、`unit`、`x-from`、線のスタイルの名前）のどちらかを持つ。
CBOR では、番号の形はタグ 17 の `[17, n]`、宣言の形は `[17, d, unit, x-from, style / null]` である（`golem-doc.cddl`）。
Emet の `Block` には構成子 `PathBlock PathRef` がある。
`PathRef` は `PathNumber Nat` か `PathDeclared String String String (Maybe String)` である。

プラグインのブロックコマンドと Emet の関数とフィルタは、パスを作れる。
Golem は、プラグインと Emet が返した宣言の形のブロックを、受け取ったときに `@path` と同じく検査する（G02321、G02322、G02325 から G02327）。
diagnostic の位置は、ブロックコマンドでは呼び出しの位置、フィルタではそのブロックの位置である。
検査を通ったブロックは原稿の形の表に足し、番号の形に置き換え、通らなかったブロックは捨てる。
そのため、評価の後の意味論 IR と、HTML と EPUB の経路には、座標が残らない。
`Golem.Doc.Validate` の `pathErrors` は、プラグインと Emet が返した番号の形のブロックのうち、要求で渡した番号に無いものと、同じ番号の二つ目からのものを拒む。
区切りの定義はパスを返せない。
ABI のバージョンは 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

HTML、EPUB、プレーンテキストは、`@path` に何も書かず、前後の行アキも `@path` が無いときと同じにする。
LSP は、`@path` の前の `@style` で `[line-styles]` のキーを補完する。
`golem fmt` は、`@path` をほかのブロックコマンドと同じく整形する。

### パスのグラデーション塗り

`@path` と `[paths.<名前>]` の `fill = "gradient:<名前>"` は、名前の付いたグラデーションで閉じたパスを塗る。
`[paths.<名前>]` で、`Z` で閉じていない部分パスがあるか、部分パスが無いパスに書けば G03169 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`@path` の原稿では `@set paint = PathFill.Gradient(:dawn)` で塗りを束縛し、`fill=[= paint]` で渡せる。 [root ADR 0583](adr/0583-type-closed-choices-and-style-symbols.md)
`style.toml` の `[gradients.<名前>]` では、`kind = "linear"` に異なる二点 `from` と `to` を、`kind = "radial"` に `center` と正の `radius` を書く。
座標と半径は絶対長さで指定する。
`stops` に位置 `at` とスウォッチの名前 `color` を書く。
二つ以上の停止点を、最初の 0 から最後の 1 まで厳密な昇順で並べる。 [root ADR 0576](adr/0576-fill-paths-with-linear-and-radial-gradients.md)

ファイル先頭の `@style-def gradient 名前` でも同じ定義を書ける。
点は `"x,y"`、停止点は `"位置:色名,位置:色名,..."` と書く。
原稿のパスは、パスを書いたファイルの定義を先に引き、次に `style.toml` を引く。
同名のファイル内定義はプロジェクトの定義全体を置き換え、他のファイルからは見えない。
同じファイルで同名の定義を二度書けばエラーになる。

```text
@style-def gradient dawn kind=radial center="60mm,47mm" radius=45mm stops="0:peach,1:indigo"

@path d="M 20 30 L 100 30 L 100 64 L 20 64 Z" fill="gradient:dawn"
```

塗りはパスと同じ配置変換を使い、非ゼロ巻き数で定めた領域に描く。
その後に線を描く。
印刷用 PDF はスウォッチの CMYK の値と版の濃度を、画面用 PDF と `golem svg` はスウォッチの代替色から変換した sRGB を補間する。
印刷用 PDF の色空間とオーバープリントは、[特色と加工版](#特色と加工版) の節の規則に従う。 [root ADR 0793](adr/0793-shade-gradients-on-their-plates.md)
停止点の間は色空間の成分ごとに線形補間し、外側には近い端の色を延ばす。

SVG 図版は、`defs` の `linearGradient` と `radialGradient` を、閉じたパスの `fill="url(#名前)"` から参照できる。
`gradientUnits="userSpaceOnUse"` とし、放射状の焦点は中心と同じにする。
`spreadMethod` は省略するか `pad` とし、停止点に不透明な sRGB の色を書く。
PDF では SVG の巻き数規則と座標変換を使い、線形と放射状をそれぞれ ShadingType 2 と 3 で書く。

### 描く順

一つのページでは、次の順に描く（[root ADR 0533](adr/0533-draw-frames-first-and-their-borders-across-the-gutter.md)）。

1. マスターページの `paths` のパス（挙げた順）と、原稿の `@path` のパス（本の順）。
2. フレーム（置く順）。
   フレームごとに、画像（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）、枠の線、文字の順に描く。
   そのページのフレームの後に、見開きの相手のページから来る、のどを越えるフレームの枠と行を、相手のページに置く順に描く（「見開きののどを越えるフレーム」の節）。
3. 段落の背景と囲み、本文、傍注、柱とノンブル。
4. 図版と罫線。
5. 隠しノンブル。

フレームは、ページの飾りや様式の下地であり、本文はその上に重なるので、フレームを本文より先に描く。
フレームとパスを持たない本の出力は、この順に変える前と等しい。
テキストフレームを持つ本では、内容のストリームの順が変わるが、フレームと本文が重ならなければ見た目は変わらない。

### 線のスタイルをパスに沿って描く

パスに沿う線は、罫線の指定の帯の描き方を、パスに沿って曲げたものである（golem-geometry の `Golem.Geometry.Along`、golem-typeset の `Golem.Typeset.RuleShape.shapeMarks`）。
帯の中心はパスの上にあり、帯の前の縁はパスから前の側に `w/2`（`w div 2`）、後ろの縁は後ろの側にある。
どの計算も sp の整数で行う。

パスの前の側は、ページを見て、パスの進む向きの左手の側である。
前の側は、`x-from` で鏡に映す前の、書いたとおりのパスで決め、描いたものを鏡に映す。
テキストフレームの枠では、前の側をフレームの外側とする。
外側は、部分パスごとに、各線分の中点から法線の向きに 1sp 離れた点がフレームの形（nonzero の塗りの規則）の外にある側とし、外が右手にある線分が左手にある線分より多い部分パスは、向きを逆にしてから描く（同じ数なら逆にしない）。
矩形のフレームは、`rectPath` が返す閉じたパスを使う。

部分パスは、形によって二つの描き方に分かれる。

- **帯で描く部分パス**：軸に平行な一つの線分だけからなる開いた部分パスは、罫線の指定と同じく、帯の中に塗りで描く（「罫線の指定」の節）。右か下へ進む線分は、横組みか縦組みの罫線の帯と同じであり、左か上へ進む線分は、その帯を中心の周りに半回転したものである。罫線はこの形なので、罫線の出力は変わらない。
- **線で描く部分パス**：それ以外の部分パスは、PDF の線（`S`）で描く。長さが 0 の部分パスは描かない。

線で描く部分パスのうち実線のほかは、折れ線から描く。
折れ線は、曲線を `flattenPath` と同じ許容の誤差で線分にし、各点を sp に丸め（偶数への丸め）、丸めて同じ位置になった続きの点を一つにまとめたものである。
線分の長さは、二乗の和の整数の平方根の切り捨て（sp）とし、部分パスの長さ `L` はその和とする。

線の種類ごとの線端と角は、次の表のとおりである。
角の留めの限度は、PDF の既定の 10 とする。

| 線の種類 | 線端 | 角 |
| --- | --- | --- |
| 実線、多重線（二本と三本の線）、破線 | 突き合わせ（butt） | 留め（miter） |
| 点線 | 丸（round） | 丸（round） |
| 和文の点線 | 突き合わせ（butt） | 留め（miter） |
| 波線 | 突き合わせ（butt） | 丸（round） |

線の種類ごとの描き方は、次のとおりである。

- **実線**：部分パスを、元の曲線のまま、太さ `w` で描く。
- **多重線**（二本の線と三本の線の 7 種）：帯を表の比で前から順に線と間隔に分け、線の部分ごとに、その中心までの距離だけ折れ線を前の側へずらしたパスを、その線の太さで、前の側の線から順に描く。ずらしたパスの角は、隣り合う二つのずらした線分の交点とし、交点が角から `5w` より遠いときと、二つの線分が平行のときは、二つの線分の端を結ぶ。
- **破線**：線分の長さ `d'` と間隔 `g'` を一定の値に変え、折れ線を `[d' g']` の配列、位相 0 で描く。`d'` と `g'` は有理数で求めてから sp に丸める（偶数への丸め）。開いた部分パスでは、線分の数 n を罫線の指定と同じく決め、`T = n × d + (n − 1) × g` として、`d' = d × L ÷ T`、`g' = g × L ÷ T` とする。閉じた部分パスでは、n を `L ÷ (d + g)` の四捨五入と 1 の大きいほうとし、`d' = d × L ÷ (n × (d + g))`、`g' = g × L ÷ (n × (d + g))` とする。
- **点線と和文の点線**：点の数 n を罫線の指定と同じく決め、点の中心の間隔 `s` を一定にする。点線は、長さ 0 の線分と丸い線端の配列 `[0 s]` で描き、和文の点線は、長さ `w` の線分と突き合わせの線端の配列 `[w (s − w)]` で描く（`s − w` が負なら 0）。開いた部分パスでは、`s = (L − w) ÷ (n − 1)` とし、最初の点の中心を始まりから `w/2` に置く（点線の位相は `s − w/2`、和文の点線の位相は 0）。n が 1 なら、点を中央に一つ置くため、`s = L` とし、点線の位相を `L/2`、和文の点線の位相を `L/2 + w/2` とする。閉じた部分パスでは、n を `L ÷ (w + g)` の四捨五入と 1 の大きいほうとし、`s = L ÷ n`、位相 0 とする。`s` と位相は sp に丸める（偶数への丸め）。
- **波線**：半周期の数 m を罫線の指定と同じく決め、折れ線の上に半周期の境目を等しい長さの間隔で置く。閉じた部分パスでは、継ぎ目で波がつながるように、m が奇数なら 1 を足す。各半周期は、境目を結ぶ 3 次ベジエ曲線とし、制御点を半周期の `1/3` と `2/3` の位置から、その位置の法線の向きに `4a/3` だけ離す（`a = (w − t) div 2`、`t = w div 4`）。最初の半周期は前の側へ膨らむ。線分の中の位置の法線はその線分の法線とし、折れ線の頂点の法線は、前後の線分の単位の法線の和の向きとする。曲線は、太さ `t` の線で描く。

曲線に沿う破線、点線、多重線、波線は、折れ線から求めるので、元の曲線から許容の誤差の分だけ離れうる。
実線と、帯で描く部分パスには、この誤差は無い。

線の色は、線のスタイルの `color` のスウォッチの CMYK で、塗りと線の両方の色として書く。
`color` が無ければ、色を設定せずに描く。
線で描く部分パスは、`q` と `Q` の中に書き、線の太さ、線端、角、ダッシュの配列をほかの描画に残さない。
パスと枠は、罫線と同じく、レイアウトの付属物（Artifact）として書く。

### 各ターゲットとプリフライト

PDF だけが、パスとフレームの枠を描く。
HTML、EPUB、プレーンテキストは、マスターページのパスにも、フレームの枠にも、何も書かない。
フレームの位置と形を使わないのと同じ理由である。

golem preflight は、パスとフレームの枠の線を、罫線と同じく、細すぎる線（G09018）と総インキ量（G09015）の検査の対象にする。
検査する太さは、線の種類の最も細い部分の太さ（「罫線の指定」の節）である。

LSP は、`style.toml` で、`[line-styles]` と `[paths]` のキーと、`paths` と `line-style` の値の `[paths]` と `[line-styles]` の名前を補完する。

## 原稿の中の言語

原稿の一部の言語は、インラインのコマンド `[lang]` とブロックコマンド `@lang` で指定する（[docs/adr/0187](adr/0187-inline-language-switch.md)、記法は [docs/markup.md](markup.md) の「言語」）。
本の言語は `manifest.toml` の `[metadata] language` で決まる。

```
英語では [lang en: “Tokyo”] と書く。

@lang en
He said nothing, and the silence was the answer.
```

書き方と診断は次のとおりである。

- `[lang <タグ>: 散文]` の位置引数は、語か文字列で書いた言語のタグちょうど一つである。ないか二つ以上か、キーワード引数を書けば G02131、ただ一つのタグを式で書けば G02116 とし、散文を区間なしで残す。散文スロットがちょうど一つでなければ G02038 とする。
- タグは BCP 47 の形でなければ G02132 とする。形だけを検査し、IANA の登録簿は見ない（golem-syntax の `isLanguageTag`）。タグは書いたまま持ち、大文字と小文字を変えない。
- `[lang]` は入れ子にでき、内側が勝つ。見出し、表のセル、脚注、ルビの親文字の中にも書ける。
- `@lang <タグ>` は本体を受け取るコマンドであり、本体のブロックのそれぞれに言語を付け、本体を包むブロックを作らない（「続けて書いたブロックコマンドと本体」の節、[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。区切りは言語を持てない。本体には見出しを含むブロックを置ける。本体の改ページ、改ページの制御、`@blank-line`、区切りは、言語を持たずに書いた位置に残り、最上位なら誤りにならない（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
- 本体の無い `@lang` は G02010 とする。一つのまとまりに `@lang` を二つ以上書けば、`@label` と同じく G02012 とし、最後のものが勝つ。
- プラグインと `.gm` の関数のブロックコマンドに付けた `@lang` は、返したブロックのうち言語を持たないものに付く。
- `lang` は組み込みのインラインのコマンドとブロックコマンドの名前であり、プラグインと `.gm` の関数はこの名前のコマンドを持てない。

### 区間の言語の決め方

ある文字の言語は、それを含む最も内側の `[lang]` のタグであり、なければそれを含む最も内側の、言語を持つブロックのタグである。
どちらもなければ、その文字は区間の外にある。
リストの項目、定義リストの説明、図版のキャプションの中のブロックは、外のブロックの言語を受け継ぐ。
脚注と傍注の本文は、注の印を置いた位置の言語を受け継ぐ。

区間は、言語で和文の区間と欧文の区間に分かれる。
区間の言語の主の副タグ（最初の `-` の前を英小文字にしたもの）が `ja` なら和文の区間、ほかは欧文の区間である。
中国語と韓国語の区間も、今は欧文の区間として扱う（中国語と韓国語の組版の規則を当てる予定は [docs/roadmap.md](roadmap.md) に書く）。

### 両用の文字

和文にも欧文にも使う次の 13 字を、両用の文字とする（golem-unicode の `Golem.Unicode.CharClass.dualCharacters`）。

```
‘ ’ “ ” « » ‹ › — – ‐ ‑ …
```

PDF では、両用の文字の役割を区間の言語で決め、次のように組む（golem-layout の `charClassIn`）。

- 欧文の区間：両用の文字は欧文（`western`）とし、隣の欧文の文字と一つの語の箱にする。役割の欧文のフォントで組む。両用の文字の隣には、和欧間の空きもアキ量のセットの空きも入れない。両用の文字の隣での改行は、その字の和文の文字クラス（始め括弧類なら後ろで改行しない、など）の禁則に従う（[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。ただし、語の頭のアポストロフィ（欧文の語の箱の最初の U+2019 で、つないだ語の中の次の字が字か数字のもの）は、欧文の字として判定し、行頭禁則を当てない（[golem-layout ADR 0030](golem-layout/adr/0030-apostrophes-at-word-starts-are-not-closing-brackets.md)）。突き出しは欧文の約物の表に従い、表にない `«»‹›…` は突き出さない。
- 和文の区間：両用の文字は和文の文字クラスの一字とする。`“‘«‹` は始め括弧類、`”’»›` は終わり括弧類、`—…` は分離禁止文字、`–‐‑` はハイフン類である。隣が欧文の文字でも欧文の語に含めず、和文のフォントで組む。
- 区間の外：どちらかの側の最も近い文字（両用の文字を飛ばした先）が欧文の文字なら、欧文の語に含める。本の言語は見ない（分綴のパターンは本の言語で引く。「分綴」の節）。`‹›` は漢字等のまま組む。
  欧文の語に含めた両用の文字は、欧文の区間と同じく、役割の欧文のフォントで組む。語の箱の幅も、描くときと同じく欧文のフォントで測る（[ADR 0628](adr/0628-set-characters-of-both-scripts-in-latin-words-in-the-latin-font.md)）。語の最初の字が両用の文字でも同じである。両側の最も近い文字が和文の文字であるか、両側に文字がない両用の文字は、欧文の語に含めず、字の文字クラスで選んだフォント（引用符なら和文のフォント）で組む。開きと閉じの引用符の対はそろえないので、`“Tokyo、東京”` の `“` は欧文のフォントで、`”` は和文のフォントで組む。縦組みでは、両用の文字も、横に倒した欧文の語の箱の中で欧文のフォントで組む。

区間の外の最も近い文字は、段落の字の並びで探す（[ADR 0283](adr/0283-decide-the-roles-of-characters-of-both-scripts-across-inline-boundaries.md)）。
字の並びは、段落のインラインを順にたどり、テキストの字をつないだものである。
文字スタイル、色、リンク、言語の区間、圏点、解決した参照の境目は、字の並びを切らない。
項目を作らないインライン（索引の印などのアンカーと、ソフトハイフン）は飛ばす。
引用の印に当たったら、印の文字列（既定の書式では `[1]`、`[1, p. 5]` など）の字を、字の並びの字として読む（[ADR 0298](adr/0298-read-the-text-of-a-citation-mark-for-characters-of-both-scripts.md)）。
印の外から探すときは、印の文字列の、探す向きの端から字を読む。
既定の書式の印は `[` で始まり `]` で終わるので、印のすぐ隣の両用の字は欧文の語に入る。

探すのをやめて、その側に欧文の字はないものとする場合は、次の三つである。

- ルビ、縦中横、番号、本文の中のコード、注の印、強制改行、`[aki]` に当たったとき
- 空白に当たったとき
- 段落の端に着いたとき

見つけた字が欧文の字かは、その字のインラインの見た目（区間の言語を含む）で決める。
そのため `x “[strong: Ham]” y` の引用符は、一つのテキストの `x “Ham” y` と同じく欧文の語に入り、`a[strong: —]b` の `—` も `a—b` と同じく欧文の語に入る。
一方、ルビやコードの向こうの字は見ないので、`a[code: x][strong: —]` の `—` は欧文の語に入らない。

両用の文字でない文字の扱いは、区間の言語で変えない。
区間の境目は語の箱の境目になる。
原稿の引用符の文字は置き換えない。

### 引用符（`[q]`）

インラインのコマンド `[q: 散文]` は、散文の前に開きの引用符を、後ろに閉じの引用符を置く（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)、記法は [docs/markup.md](markup.md) の「引用符」）。
引用符は原稿に書いた字と同じく、PDF、HTML、EPUB、プレーンテキストのどれにも出る。
HTML と EPUB では `q` 要素を使わず、字として出す。

書き方と診断は次のとおりである。

- 引数を書かない `[q]` は、位置の言語と入れ子の深さで引用符を選ぶ。位置の言語は「区間の言語の決め方」の言語であり、区間の外なら本の言語である。深さは外側にある `[q]` の数（いちばん外が 0）で、引用符を指定した `[q]` と誤りのある `[q]` も数える。
- `[note: 本文]` のように引数に書いた注の本文の `[q]` の深さは、注の外にある `[q]` も数え、注の中で 0 から数え直さない。日本語の本の `[q: a[note: [q: b]]]` では、注の中は『b』になる（[root ADR 0634](adr/0634-reject-quotes-keys-that-differ-only-in-case.md)）。
- 原稿に直に書いた `「」『』` などの字は `[q]` ではないので、深さに数えない。日本語の本の `「彼は[q: 海]と言った」` は「彼は「海」と言った」になる（[root ADR 0634](adr/0634-reject-quotes-keys-that-differ-only-in-case.md)）。
- 置いた後のかぎ括弧の字形を決める小かぎの入れ子の判定（[root ADR 0632](adr/0632-set-nested-kagi-brackets-in-short-glyphs.md)）は、置く引用符を決める深さとは別の決まりであり、原稿に直に書いたかぎ括弧と `[q]` が置いたかぎ括弧を同じに数える。
- 既定は、主言語の `style.toml` の `[quotes]` の配列、無ければ組み込みの表（`ja` は `「」`、`『』`、ほかの言語は `“”`、`‘’`）である。深さが配列の長さ以上なら、配列を初めから繰り返す。
- `[q "❝❞": 散文]` の位置引数は、開きと閉じの二つの書記素からなる語か文字列である。二つでなければ G02182、式やコマンドで書けば G02116、位置引数が二つ以上かキーワード引数を書けば G02181、散文スロットがちょうど一つでなければ G02038 とする。どれも引用符を置かずに散文だけを残す。
- `q` は組み込みのインラインのコマンドの名前であり、プラグインと `.gm` の関数はこの名前のコマンドを持てない。

評価は、置く引用符を字の種類で二つに分ける。
始め括弧類か終わり括弧類の字（`「」『』〝〟` など）と両用の文字（`“”‘’«»‹›`）は、原稿に直に書いた字と同じテキストとして置き、隣のテキストとつなぐ。
そのため、区間の言語による両用の文字の役割、欧文の語に入った両用の字のフォント、括弧の空きと禁則は、直に書いた場合と同じになる。
それ以外の字（`❝❞`、`🙶🙷`、`༺༻` など）は、意味論 IR のインラインの節 `QuoteMark`（開きか閉じかと、一つの書記素）として置く。
PDF の組版は、`QuoteMark` の字の文字クラスを、開きなら始め括弧類、閉じなら終わり括弧類とし、空き、禁則、段落の頭の始め括弧の字下げ（`opening-indent`）を決める。
HTML、EPUB、プレーンテキスト、Markdown は、`QuoteMark` の字をそのまま出す。
フォントは、ほかの字と同じく字の役割とフォントの対応で選び、字形の無い字は今の字形の無い字の扱いに従う。

### 分綴

語の箱を分綴するパターンは、語の言語からパターンを引く関数（`Golem.Layout.Hyphenation.Languages.patternsFor`）で決める（[ADR 0276](adr/0276-hyphenate-words-by-the-patterns-of-their-language.md)）。
語の言語は、語を含む最も内側の区間の言語であり、区間の外の語では本の言語（`manifest.toml` の `[metadata] language`）である。
関数は、語の言語のタグを次の表から RFC 4647 の lookup（後述の `lookupTag`）で引く。

| キー | パターン（hyph-utf8 のファイル） | 前、後に残す字 |
| --- | --- | --- |
| `en`、`en-us` | 英語（米国、`hyph-en-us`） | 2、3 |
| `en-gb` | 英語（英国、`hyph-en-gb`） | 2、3 |
| `fr` | フランス語（`hyph-fr`） | 2、2 |
| `de` | ドイツ語（新正書法、`hyph-de-1996`） | 2、2 |
| `es` | スペイン語（`hyph-es`） | 2、2 |
| `it` | イタリア語（`hyph-it`） | 2、2 |
| `pt` | ポルトガル語（`hyph-pt`） | 2、3 |
| `nl` | オランダ語（`hyph-nl`） | 2、2 |

`en-AU` は `en` で英語（米国）に、`de-CH` と `de-1901` は `de` でドイツ語（新正書法）に、`pt-BR` は `pt` に当たる。
表に当たらない言語（`ja`、`ru`、`zh` など）の区間の語は、パターンで分綴しない。
区間の外の語は、本の言語が表に当たればそのパターンで、当たらないか本の言語がなければ英語（米国）のパターンで分綴する。
両用の文字の扱いと違い、分綴は区間の外でも本の言語を見る。
前と後に残す字の数は、hyph-utf8 が言語ごとに決めた値（上の表）である。
語に書いたハイフンとダッシュの後では、どの言語でも改行できる。
語の言語は、行分割の箱の見た目（`Look` の `lkLang`）が持つ。

パターンは、hyph-utf8 のコミット `5684c0f5` のファイルを golem-layout の `data/hyphenation/` に置き、そこから生成したモジュールで埋め込む（[root ADR 0779](adr/0779-embed-hyphenation-patterns-without-template-haskell.md)）。
リリースのアーカイブは、言語ごとのライセンスの注記（`THIRD_PARTY_LICENSES/hyph-<タグ>/`）を同梱する。

分綴の例外の一覧は、本の一覧（`style.toml` の `[composition.hyphenation-exceptions]`）と、原稿のファイルの一覧（ファイルの設定の `@hyphenation-exceptions`）に、言語のタグごとに書く（[ADR 0272](adr/0272-discretionary-hyphens-hyphenation-exceptions-and-no-break.md)）。
例外は、パターンを引く言語と同じ言語で引く。
区間の中の語は区間のタグで引く。
区間の外の語は、本の言語が上の表に当たれば本の言語のタグで、当たらなければ `en-US` で引く。

タグは RFC 4647 の lookup で引く（`Golem.Layout.Hyphenation.Languages.lookupTag`）。
小文字にした語の言語のタグで一覧のキーを探し、なければ最後の副タグを一つずつ外して探す（外した後に一字の副タグが残れば、それも外す）。
`en-GB` の区間の語は `en-gb`、`en` の順に探し、`en-US` だけを書いた本では、`en` の区間の語に例外は当たらない。

語の分け方は、次の順に最初に見つかったもので決める。
語の言語のタグでファイルの一覧を lookup し、なければ本の一覧を lookup し、なければ同梱の例外、なければパターンで分ける。
二つの一覧は、それぞれのキーで別々に lookup する。
ファイルの一覧の語は本の一覧の同じ語（小文字にして `-` を除いて等しい語）を、本の一覧の語は同梱の同じ語を置き換え、ほかの語は残す。
語は、パターンに渡すのと同じ字の並び（要素の最初の字から次の字でない文字の前まで、結合文字を除く）を小文字にして引く。

例外による候補はパターンの分綴の候補と同じ罰点であり、二回目の段階から使う。
例外の位置には、前に 2 字、後に 3 字を残す規則を当てない。
パターンを持たない言語（上の表に当たらない言語）でも、一覧の語だけを例外の位置で分け、ほかの語は分綴しない。
ソフトハイフンを含む要素には、例外を当てない。

ファイルの一覧は、語を出したブロックのファイル、注の本文とキャプションではそれを書いたファイルの一覧である。
目次、索引、参考文献の一覧、チャネルの一覧、章末の注の見出し、柱のような Golem が作る行には、本の一覧だけを当てる。
HTML、EPUB、プレーンテキストは自動の分綴をしないので、一覧を読まない。

### 意味論 IR

意味論 IR は、インラインの言語の区間 `Lang !SrcSpan !Text [InlineF r]`（CDDL では `[21, span, lang: tstr, inlines]`）と、ブロックの `blockLang :: Maybe Text`（`block = [span, label, lang, body]`）で言語を持つ。
本体の形の `@lang` は、評価器が本体の最上位のブロックのそれぞれに `blockLang` を書く。
`Golem.Doc.Validate` は、言語の区間と `blockLang` のタグが BCP 47 の形であることを検査する（プラグインの出力なら G06009、関数の出力なら E06104）。
プラグインのインラインのコマンドの出力は、言語の区間のタグを `Validate.langErrors` で検査する。
言語の区間と `blockLang` を加えたときに、ABI のバージョンは上げていない（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

IR を写す箇所でも、言語の区間を残す。
見出しの題を写す箇所（目次の項目、`[ref-title]` の写し）は、言語の区間を残し、見出しのブロックの言語を写した題の全体を包む言語の区間にする。
正規表現スタイルは言語の区間を分けず、一部だけが一致すれば区間の中で包む。

### 出力

支援技術が言語を読めるよう、言語の情報を出力から落とさない。

- HTML と EPUB：言語の区間を、EPUB では `<span lang="タグ" xml:lang="タグ">`、HTML では `<span lang="タグ">` にする（HTML に `xml:lang` を書かないことは [root ADR 0432](adr/0432-write-the-html-target-in-the-html-syntax.md)）。本の言語と同じでも書く。言語を持つブロックは、最も外側の要素（`p`、`h1` から `h6`、`ul`、`ol`、`dl`、`table`、`pre`、`figure` など）に、EPUB では `lang` と `xml:lang` を、HTML では `lang` を書く。根の `html` の要素も同じである。段落の傍注の `aside` にも段落の言語を書く。目次のページと EPUB のナビゲーション文書は、題の言語の区間だけを `span` で残し、ほかのインラインは落とす。脚注の本文は、印の位置の言語の `span` で包む。
- PDF：言語の区間を構造の要素 `Span` に、言語を持つブロックの構造の要素（`P`、`H1` から `H6`、`L`、`Table`、`TOC` など）に `/Lang` を付ける。区間の外は、カタログの `/Lang`（本の言語）で決まる。
- プレーンテキスト：区間の中の文字をそのまま書く。

## リンク

原稿の中の外部の URL へのリンクは、インラインのコマンド `[link]` で書く（[docs/adr/0182](adr/0182-external-links.md)、記法は [docs/markup.md](markup.md) の「リンク」）。

```
[link "https://www.w3.org/TR/jlreq/": 日本語組版処理の要件]
[link "https://www.w3.org/TR/jlreq/"]
```

`[link]` の引数は、URL の位置引数一つと、リンクの文字にする散文スロットである。
URL は、文字列リテラルか、文字列を値に持つ式文脈で書く。
キーワード引数は取らない。
散文スロットを省いた `[link "U"]` は、意味論の IR で `[link "U": [style url: U]]` と同じになる。

引数の誤りは、次の二つのコードで報告する。

- URL がない、位置引数が二つ以上ある、キーワード引数を書いた場合は G02124、ただ一つの URL が文字列でない場合は G02176 とし、コマンドを実行しない。URL の位置引数が語で、散文スロットが `//` で始まるときは、メッセージに引用符の案内を添える。
- 散文スロットを二つ以上書けば G02038 とする。

`link` は組み込みのコマンドで、プラグインと名前を並べた取り込みで上書きできる（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
リンクは見た目を変えず、色、下線、枠を付けない。

### URL の検査

URL は、評価のときに次の順に検査する。
最初に当たった検査の diagnostic を出し、リンクを作らない。

1. RFC 3986 の絶対 URI の形でなければ G02125 とする。
2. scheme が `http` か `https`（大文字と小文字を区別しない）でなければ G02126 とする（scheme のない URL も当たる）。
3. ホストに ASCII でない文字があれば G02127 とする（国際化ドメイン名は利用者が Punycode で書く）。

検査は golem-doc の `Golem.Doc.Url.checkUrl` の一つにまとめ、評価器の `[link]` と `Golem.Doc.Validate` の両方が使う。
1 の形の検査は次のとおりである。

- ASCII の文字は、RFC 3986 の文字（英数字と `-._~:/?#[]@!$&'()*+,;=%`）に限る。
- ASCII でない文字は、RFC 3987 の `ucschar`（クエリでは `iprivate` も）に限る。
- 空白、制御文字、書式文字（一般カテゴリの Zs、Zl、Zp、Cf、Cc）は誤りである。
- `%` の後には 16 進の数字が二つ要る。
- `#` は一つまでである。
- 最初の `/`、`?`、`#` より前に `:` があれば、その前は RFC 3986 の scheme の形でなければならない。
- scheme の後が `//` なら、空でないホスト（角括弧の IP リテラルを含む）と、数字だけのポートが要る。
- scheme が `http` か `https` なら、`//` が要る。
- 角括弧は、ホストの IP リテラルにだけ書ける。
- 空の URL は誤りである。

リンクは入れ子にできない。
リンクの中に、リンク、相互参照、脚注、傍注、引用があれば、見つけた要素ごとに G02128 とし、リンクを作らない。
これらはどれも HTML で `<a>` になる要素であり、HTML ではリンクを入れ子に書けないためである。
文字スタイル、色、圏点、ルビの親文字の中も探す。

プラグインと `.emet` の関数が返したリンクも、`Golem.Doc.Validate` で同じ規則で拒む。
コードは、プラグインの出力なら G06009、関数の出力なら E06104 である。
プラグインのインラインのコマンドの出力については、`Validate` はほかの不変条件を検査せず、リンクの規則だけを `Validate.linkErrors` で検査する。

### 意味論 IR

意味論 IR のインラインは `Link !SrcSpan !Text [InlineF r]` を持ち、CDDL では `[20, span, uri: tstr, inlines]` と書く。
IR は、原稿に書いた URL をそのまま持ち、ASCII への符号化は出力ごとに行う。
リンクはルビの親文字の中にも置ける。

プラグインと Emet も、同じ形のリンクを扱う。
プラグインの SDK の `Inline::Link { span, uri, body }` は、IR と同じバイト列を読み書きする。
`Link` を加えたときも、プラグインとの ABI のバージョンは上げていない（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）[^link-abi-8]。
Emet の `Inline.Inline` には `Link String Inlines` がある。

正規表現スタイルは、リンクの中の文字にも当てる。
リンクの中の文字の一部だけが一致すれば、リンクの中で包み、リンクを分けない。

一方、題の写しにはリンクを残さない。
目次の項目、柱、`[ref-title]` で写した題、EPUB のナビゲーション文書では、リンクを外し、中の文字だけを写す（`Golem.Doc.IR.withoutAnchors`）。
目次の項目は PDF でそれ自体がリンクになる（「PDF の文書の中のリンク」）ので、写しにリンクを残すと入れ子になるためである。

### PDF のページラベル

ページラベルの列が「表記を決めない数で 1 から始まる一つの範囲」でない本では、文書カタログに `/PageLabels` を書く（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)、ISO 32000-1 の 12.4.2）。
`page-numbering` を書かない本には書かず、PDF のバイト列を変えない。

`/PageLabels` は数の木であり、`/Nums` の配列に、範囲の最初のページの位置（0 から）とラベルの辞書を昇順に並べる。
範囲は、最初のページと、セクションの最初のページから始める。
ラベルの辞書は、セクションの表記で次のように書き分ける。

- 表記を決めないセクションは `/S /D`、`upper-roman` は `/S /R`、`lower-roman` は `/S /r` とし、`/St` に範囲の最初のページの番号を書く。番号が 1 なら `/St` を省く。
- ほかの表記のセクションは、ページごとに一つの範囲を作り、`/P` に表記で書いた文字列を書き、`/S` を書かない。`/P` の文字列は、文書カタログの `/Lang` と同じく、印字できる ASCII ならリテラル文字列、そうでなければ BOM 付きの UTF-16BE で書く。

`/S /A` と `/S /a` は使わない。
PDF の文字の様式は 26 を超えると `AA`、`BB` と同じ字を重ねるので、Golem の `lower-alpha`（`aa`、`ab`）と食い違うからである。
ページラベルを書いても、タグ付き PDF の構造は変わらず、ノンブルは `Pagination` の Artifact のままである。

### PDF の注釈

PDF/X-4 を宣言しない PDF では、リンクの文字の上にリンクの注釈を置く。
リンクの範囲は、行分割の箱の見た目の `lkLink :: Maybe LinkTarget`（`data LinkTarget = LinkUri Text | LinkTo LinkDest`）が持ち、golem-typeset の `restyle` がインラインをたどるときに決める。
`LinkTo` は文書の中の行先で、`LinkDest` は次のどれかである（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。

- ラベルを付けたブロック（`DestLabel`）
- 見出し（`DestHeading`）
- 注の本文の最初の行（`DestNote`）
- 本文の注の印の行（`DestNoteMark`）
- 索引の印の行（`DestIndexMark`）
- `@bibliography` の項目（`DestBibEntry`）

`restyle` は、`lkLink` がすでに `Just` の見た目を変えない。
このため、リンクの元が別のリンクの元の中にあれば、外側のリンクだけを作る。

注釈の矩形は、行ごとに求める。
行ごとに、同じ `lkLink` を持つ箱の連なり（あいだのグルーを含む）を一つの範囲とし、その範囲の行の面を矩形にする。
求め方はインラインのコードの背景と同じである。
横組みでは、範囲の始まりから終わりまでの、字の大きさの高さの矩形にする。
縦組みでは、行の中心線から字の大きさの半分ずつの幅を持つ縦長の矩形にする。
行をまたぐリンクは、行ごとの矩形に分かれ、矩形ごとに一つの注釈になる。
段とページをまたいでも同じである。
ルビの読みは矩形に含めない。
回した図版のキャプションの中のリンクは、回した後のページの上の矩形にする。
一つのページの注釈は、描いた順（段の行、傍注の行、柱）に並べる。

注釈は、ページの辞書の `/Annots` から参照する間接オブジェクトとして書く。

```
<< /A << /S /URI /URI (https://example.com/) >> /Border [0 0 0] /F 4 /Rect [x1 y1 x2 y2] /Subtype /Link /Type /Annot >>
```

注釈は見た目を持たない。
`/Border [0 0 0]` で枠を描かず、外観のストリーム（`/AP`）は書かない。
`/F 4` は印刷のフラグで、PDF/A-2 が要る（[ADR 0183](adr/0183-tagged-pdf-and-pdf-a.md)）。
外観を持たないので、印刷される内容はない。

URI の文字列は 7 ビットの ASCII で書く。
ASCII でない文字は UTF-8 のバイトの `%XX`（大文字の 16 進）にし、すでに `%XX` で書かれた部分はそのままにする。

注釈のオブジェクトは、PDF/X-4 の出力インテントと XMP の後、文書情報の前に、ページの順、ページの中の順で番号を振る。
リンクのない PDF のバイト列は変わらない。
`[color] intent` のある本では、外部リンクと文書内リンクの文字を同じ位置に描き、ページのリンク注釈を省く（[ADR 0350](adr/0350-omit-page-link-annotations-from-pdf-x-4.md)）。
構造ツリーではリンクの文字を読み順どおりの `Span` にし、しおりは元のページを指す。

参考文献の URL は、`checkUrl` を通れば PDF でもリンクにし、通らなければ文字スタイル `url` の文字だけにする。
本文の `[style url: ...]` はリンクにしない。

### PDF の文書の中のリンク

PDF/X-4 を宣言しない場合、次のものを文書の中の行先へのリンクにする（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。

| リンクの元 | 矩形 | 行先 |
| --- | --- | --- |
| `[ref-number]`、`[ref-title]` | 置き換わった文字 | ラベルを付けたブロック、注のラベルでは注の印の行（[root ADR 0422](adr/0422-references-to-notes.md)） |
| `[ref-page]` | ページ番号の文字 | ラベルを付けたブロック、注のラベルでは注の印の行 |
| 本文の脚注と章末の注の印 | 印 | 注の本文の最初の行 |
| 注の側の印（脚注と章末の注） | 注の側の印 | 本文の注の印の行 |
| PDF の目次と本文の `@toc` の項目 | 項目の行ごとに、最初の箱からページ番号の終わりまで（リーダーを含む） | 見出し |
| 索引のページ番号 | ページ番号の文字ごと | そのページで、その項目の最初の印の行 |
| `[cite]` の番号（`@bibliography` があるとき） | 文献ごとの番号の文字 | 参考文献の項目の最初の行 |

表の行の細則は次のとおりである。

- 傍注の印はリンクにしない。`@bibliography` のない本の引用もリンクにしない。
- 索引のページの範囲は、始まりの数字を始まりの印へ、終わりの数字を終わりの印へのリンクにし、あいだの記号はリンクにしない。範囲にまとめたページの終わりの数字は、そのページの範囲の終わりの印、なければそのページの最初の印へのリンクにする。「を見よ」「をも見よ」の参照はリンクにしない。
- 複数の文献の引用は、文献ごとに、その番号の文字をリンクにする。頁の指定の文字はリンクにしない。
- リンクの元が別のリンクの元の中にあれば、外側のリンクだけを作る。見出しの題の中の注の印を目次の項目に写したもの、`[ref-title]` が写した題の中の注の印とリンクが当たる。
- 複数段落の注の本文の最初の行は、最初の段落の最初の行である。
- 目次の項目の最後の行の注釈は、項目の題の最初の箱から、リーダーを含めてページ番号の終わりまでを一つの矩形にする。

行先は、明示した行先の配列 `[p 0 R /XYZ null t null]` を注釈の `/Dest` に書く。
名前の付いた行先（`/Dests`、`/Names` の `/Dests`）と `/GoTo` のアクションは使わない。
`p` は行先のページのオブジェクト、`t` は行先の最初に描いたものの上端の y 座標である。
`left` と `zoom` は `null` とし、閲覧ソフトの今の横の位置と倍率を保つ。
座標はトンボと塗り足しの分を足したページの上の座標で、数の書き方は `/Rect` と同じである。
ページラベルは行先を変えない。

上端は、行先の最初に描いたものの種類で決まる。

- 行の面なら、面の上端である。縦組みでも上端を使い、縦組みの行の面の上端は版面の行頭の側の端である。
- 図版なら、図版の矩形の上端である。
- 表なら、最初の格子の行の面の上端である。キャプションを表の前に置く表とコードブロックでは、キャプションの最初の行の面の上端である。

最初に描いたものは、最も前のページの、横組みでは最も上の、縦組みでは最も右のものとする。
ページをまたいだ表の二ページめからの見出しの行は行先にしない。
注の本文の最初の行は、注の側の印のリンクのある行として求める。
本文の注の印の行は、本文の印のリンクのある行として求める。

注釈の辞書は、`/A` の代わりに `/Dest` を持つほかは、外部のリンクと同じ形である。

```
<< /Border [0 0 0] /Contents (...) /Dest [12 0 R /XYZ null 700.5 null] /F 4 /Rect [x1 y1 x2 y2] /StructParent n /Subtype /Link /Type /Annot >>
```

一つのページの注釈は、外部のリンクと文書の中のリンクを分けずに描いた順に並べる。
文書の中のリンクもしおりもない PDF のバイト列は変わらない。

行先が描いたページにないリンクの元かしおりの項目があれば、G07120 のエラーとする。
このときは PDF を書かず、HTML、EPUB、プレーンテキストは書く。
`--force-print G07120` で通したときは、行先のないリンクの注釈としおりの項目だけを省いて PDF を書く（「[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)」の節）。
G07120 は、行先を集める処理とリンクの元を作る処理が食い違ったときにだけ起き、原稿では起こせない。
位置は最初のリンクの元の原稿の位置で、しおりの項目なら見出しのブロックである。

### PDF のしおり

PDF のしおり（アウトライン）は、目次の項目の並び `tocWithinDepth` をそのまま使う（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。
`@toc` があればその `depth` までの階層、なければ `@notoc` のない見出しのすべてが項目になり、EPUB のナビゲーション文書と HTML の目次のページと同じ規則である。
本の中に `@toc` があるかどうかは、しおりを作るかどうかを変えない。
しおりの項目は次のとおりに書く。

- 題は、目次の項目と同じく、番号、番号と題の区切り、短い題（`@toc-title`、なければ見出しの題）を並べた文字である。ルビは親文字だけにし、PDF の文字列（`pdfTextString`）で書く。言語の区間は題に反映しない。
- ある項目の親は、それより前で階層が小さい最も近い項目である。
- 子を持つ項目は閉じて書く。`/Count` は、ルートでは最上位の項目の数、子を持つ項目では子の数を負にした値で、子を持たない項目には書かない。
- 項目の行先は見出しの行先である。
- しおりが一つ以上あれば、文書カタログに `/Outlines` と `/PageMode /UseOutlines` を書く。しおりがなければどちらも書かない。
- しおりのオブジェクトは、注釈のオブジェクトの後、構造の木の前に置く。
- しおりの開閉、深さ、色、書体の設定は持たない。

### HTML、EPUB、プレーンテキスト

HTML と EPUB では、リンクを `<a href="URL">…</a>` にする。
`href` には原稿に書いた URL を XML の文字参照の規則で書き、ASCII でない文字は符号化しない。
`target` と `rel` は書かない。
散文スロットを省いたリンクは `<a href="URL"><span class="cs-url">URL</span></a>` になる。
`[ref-number]` と `[ref-title]` が解決した `Resolved` は、`[ref-page]` と同じく、ラベルの行先への `<a href>` にする（[ADR 0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。
リンクの中と、目次の項目、ナビゲーション文書、柱に写したものでは、文字だけを書く。

プレーンテキストでは、リンクを `表示の文字（URL）` と書く。
括弧は、ルビの `対象（読み）` と同じ全角の括弧である。
表示の文字が URL と同じ文字列なら、括弧を付けずに URL だけを書く。

## lint

lint の対象は、構文としては正しいが、ほぼ確実に誤りである記述に限る。
ただし、notice の重大度の規則は、誤りの疑いのある記述まで扱う。
表記の好み（全角と半角の使い分け、三点リーダー、ダッシュなど）は扱わず、外部の校正ツールに任せる。
lint の規則はユーザーが変更も追加もできないので、誰もが納得できる規則でなければならない。
合意の取れない表記の規則は、この条件を満たさない。

同じ理由で、lint の警告は抑制できない。
規則の設定ファイルも、個別の箇所で警告を止めるコメントも持たない。
このため、警告とエラーの規則には、誤検知の余地がある規則を採用しない。
誤検知の余地はあるが書き手が知っておくべき記述は、notice の重大度の規則にする。
notice は `silence-notices` と `--no-notices` で抑制できるからである（[root ADR 0647](adr/0647-report-paragraphs-starting-with-a-number-and-a-period.md)）。

`.gm` の lint の規則は次の五つである。

- 段落内の改行の前後がともに欧文の文字である箇所（G05001、エラー）。改行は文字を生まないので、単語が空白なしに連結される。細則は下に書く。
- 使われていない `@set` 変数（G05002、エラー）。そのファイルの中でも、そのファイルを import するどのファイルからも参照されていない変数を指す。名前を並べて取り込み、名前空間なしで参照した変数は、参照されたと数える。別名を付けて取り込み、別名で参照した変数も、参照されたと数える（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
- 使われていない `@import`（G05003、エラー）。名前空間つきの取り込みは、名前空間を使わなければ `@import` の行で報告する。名前を並べた取り込みは、並べた名前のうち使われていないものを、その名前の位置で一つずつ報告する。別名を付けた項目は、別名で使われたかを数え、別名の位置で報告する（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。組み込みのコマンドを上書きした名前の呼び出しも、その名前を使ったと数える（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。
- 参照されていない `@label`（G05004）。dev のプロファイルでは警告、prod のプロファイルではエラーとする。外部からのリンクの受け口として書きかけの原稿に置いておくラベルは許すが、入稿やデプロイのために組む本に参照されないラベルを残さないためである。
- 行頭が数とピリオドで始まる段落の行（G05101、notice）。細則は下に書く。

さらに、引数列や式のコメントとの区切りに半角スペースがない一意な境界を G05100 の info として一か所ずつ報告する（[Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)）。
この info は通常の `golem lint` でも表示し、`silence-info` で抑制できる。

G05001 の改行の前後の文字は、言語の仕様が無視する行末と行頭の半角の空白とタブを除いて判定する。
全角の空白とエスケープした空白は除かない（[golem-lint ADR 0002](golem-lint/adr/0002-latin-join-after-trailing-spaces.md)）。
対象にする改行と、しない改行は次のとおりである。

- `line-breaks = "keep"` の段落スタイルを付けた段落の行の区切りは対象にしない（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)）。
- 改行の様式のファイルの段落とリストの項目の改行は、段落の区切りなので対象にしない。
- 散文スロットの中の改行は対象にする（[docs/adr/0013](adr/0013-paragraph-separator.md)）。
- 強制改行（行末の `\`）の改行は、単語をつながないので対象にしない（[docs/adr/0016](adr/0016-hard-line-breaks.md)）。

G05101 は、段落の行か、リストの項目の本文の行の行頭が、一つ以上の半角の数字、`.`、半角の空白の並びで始まる箇所に、一か所ずつ出す（[root ADR 0647](adr/0647-report-paragraphs-starting-with-a-number-and-a-period.md)）。
Golem の番号付きリストは行頭の `+` で項目を始めるが、Markdown に慣れた書き手は `1. ` と書きがちで、その行は段落の字として組まれる。
段落が `1. ` で始まるのは番号付きリストを意図した場合が多いが、地の文に年号や節の番号を書いた場合もあるので、notice にする。
対象とする行と、しない行は次のとおりである。

- 段落の最初の行と、段落の中の改行の後の行は対象にする。行頭の、言語が無視する半角の空白とタブは除いて判定する。
- リストの項目の本文は、`+ ` や `- ` の後の最初の字から数える。
- 見出し、表のセル、コードブロック、引数の値、インラインのコマンドと式の中は対象にしない。
- `1.5 倍` のように `.` の後が半角の空白でない行と、`1.` だけの行は対象にしない。

G05101 は `golem lint`、`golem check`、LSP が出し、`golem build` は出さない。
組んだ出力は変えない。

`.emet` の lint の規則は次の三つで、どれもエラーである（[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)）。

- 使われていない、`pub` のない最上位の関数、データ型、型の別名（E07100）。自分自身からの参照は数えない。`pub` の付いた関数は、どこからも使われていなくても対象にしない。書きかけの関数を先に公開しておく書き方を妨げないためである。
- 公開された名前を一つも使わない `.emet` の `import`（E07101）。そのモジュールの修飾名と別名を一つも書かない `import Golem.X` も同じである（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
- 使われていないパターンの変数（E07102）。`_` で始まる名前は、使わないことを示すので対象にしない。

`golem lint` と LSP は、これらの規則をプロジェクトの使う `.emet`（`.gm` の `@import` と `[[filters]]` と `[[book-filters]]` からたどれるもの）に当てる。
`.emet` に読み込みか型の検査の誤りがあるときは当てない。
使われていない `where` の束縛は、lint の規則ではなく、型の検査の notice E02109 である。
`.gm` の `@import` で取り込んだ `.emet` の名前空間を使わないか、並べて取り込んだ名前を使わなければ、`.gm` の「使われていない `@import`」（G05003）になる。

`golem lint` はエラーが一つでもあれば非ゼロで終了し、警告だけなら正常終了する。
警告は表示されるが、抑制する手段はない。
`golem lint` は評価と文書の組み立ての diagnostics も出すので、その段階の notice も出る。
notice は `--no-notices` と `silence-notices` で抑制できる。
lint の規則の警告とエラーは抑制できず、lint の規則が出す notice は G05101 だけである（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)、[root ADR 0647](adr/0647-report-paragraphs-starting-with-a-number-and-a-period.md)）。

## fmt

fmt は出力を変えない。
旧記法を今の記法に書き換えることは、fmt ではなく `golem migrate` が行う（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)、「[migrate](#migrate)」の節）。
整形の前後で AST が一致すること、二度整形しても結果が変わらないことを、プロパティテストで常に検査する。

fmt は本文を折り返し直さず、構造だけを整形する。
整形の対象は、コマンドの引数の空白、ブロックコマンドの書式、リストと定義リストのインデント、空行の数、行末の空白、エスケープの書き方である。
本文の改行の位置は書き手が決めるものとして変更しない。

引数列と式では通常コメントの内容と順序を保ち、コメントと引数やトークンの間を半角スペース一つに整える（[Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)）。
インライン命令の末尾コメントと `]` または `:` の間、式の開始記号と先頭コメントの間、式の末尾コメントと終了記号の間は詰める。
引用符不足の原稿は修正候補を自動適用せず、そのファイルを書き換えない。

整形の前には、構文の解析より前の前処理として、次を直す（`Golem.Fmt.preprocess`）。

- 先頭の BOM を取り除く。
- CRLF を LF に直す。
- 残った単独の CR を LF に直す。CRLF を先に直すので、CRLF は二つの改行にならない（[golem-fmt ADR 0003](golem-fmt/adr/0003-lone-cr-to-lf.md)）。
- 行頭の字下げのタブを、一つにつき二つの空白に直す。

整形の前後で AST が一致することは、前処理の後の原稿について確かめる。

ただし、不要なエスケープを外す規則だけは、AST の比べ方が違う（[golem-parser ADR 0010](golem-parser/adr/0010-ruby-slash-escape-and-table-cell-breaks.md)）。
AST はエスケープした文字を残すので、エスケープを外すと AST がそのままでは一致しないためである。
この規則では、fmt が外してよい文字（空白、ASCII の句読点と記号、数字のどれでもない文字）のエスケープを地の文に戻した AST どうしを比べる。
ほかの規則は、AST をそのまま比べる。
この比べ方が出力の不変を保証するのは、評価がエスケープで意味を変える文字（`/`、空白、タブ）が、すべて外してはいけない文字に入っている場合に限る。
評価が新しい文字をエスケープで区別するようになったら、その文字を外してはいけない文字に加える。

`@import` の名前の並びの空白を整えることだけは、AST の語の区切りを変える（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
名前の並びは `{ 名前, 名前 }`（`{` の後と `}` の前に空白を一つ、`,` の後に空白を一つ）に整え、別名を付けた項目は `元の名前 as 別名`（`as` の前後に空白を一つ）に整える。
元の名前と同じ別名を書いた項目も、`元の名前 as 元の名前` のまま整える。
この整形は、取り込む定義と見える名前を変えない。
前処理の後、ほかの規則の前に行い、ほかの規則は整えた後の原稿の AST と比べる。
整えた原稿に構文の誤りがあれば、整える前の原稿のまま、ほかの規則を当てる。
語のあいだにコメントのある `@import`、本体のある `@import`、名前の並びでない `@import` は整えない。

`golem fmt --check` は、整形されていないファイルがあれば非ゼロで終了する。

`golem fmt` は `.emet` も整形する（[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)）。
引数に `.emet` のファイルを渡せばそのファイルを、引数がなければ、プロジェクトのソースに加えて、プロジェクトの使う `.emet` を整形する。
整形の規則は golem-emet の仕様書の「fmt」の節に書く。

### 引数なしの `golem fmt` と回復できる原稿

引数なしの `golem fmt` は、プロジェクトを読み込み、そのソース（章と、`@import` で読むファイル）を整形する。
原稿の単独の CR で読み込みが止まっても、単独の CR を含む原稿を整形できる（[golem-fmt ADR 0004](golem-fmt/adr/0004-fmt-without-arguments-fixes-cr.md)）。
その手順は次のとおりである。

1. 読み込みが失敗し、エラーの diagnostic がすべて原稿のファイルの G01003 であれば、そのファイルの中身を前処理にかけたものを `loadProjectWith` の差し替え（LSP が未保存の編集を渡すのと同じ仕組み）に加えて、読み込み直す。
2. 差し替えたファイルの G01003 がまた出れば、それ以上は繰り返さずに失敗とする。
3. 読み込めたら、そのソースをディスクの中身から整形する。前処理が CR を LF に直す。

読み込み直すたびに差し替えるファイルが少なくとも一つ増えるので、繰り返しはプロジェクトのファイルの数で終わる。
`--check` のときも同じ手順でソースを求め、CR を含むファイルを整形が必要なファイルとして示す。

G01102 の引用符不足でも、元の値を保つ引用符を読み込み用の差し替えにだけ付け、章と参照先を列挙する（[Golem ADR 0339](adr/0339-comments-in-arguments-and-manuscript-expressions.md)）。
差し替えた値は原稿に書き戻さず、G01102 のあるファイルは整形せずに失敗として報告し、ほかのファイルは整形する。
G01003 と G01102 以外のエラーで読み込みが失敗したら、diagnostic を出し、何も書き換えずに終了コード 1 とする。
`manifest.toml` の CR もこれに当たる。
`golem fmt` は TOML を整形しない。

### 表のファイル

`golem fmt` は、`@table` が読む CSV と TSV のファイル（表のファイル）の BOM と改行も直す（[ADR 0186](adr/0186-fmt-table-files.md)）。
表のファイルの前処理（`Golem.Fmt.formatTable`）は、先頭に続く BOM をすべて取り除き、CRLF を LF に直し、残った単独の CR を LF に直す。
CSV と TSV で前処理は同じである。

表のファイルでは、BOM と改行のほかを直さない。
空白、空行、タブ、引用符、セルの区切りには触れず、原稿の前処理と違って行頭のタブも空白に直さない。

読み手は引用符の中の CRLF を LF としてセルに入れる。
単独の CR を直すと、G02082 で止まっていた表が組めるようになり、引用符の中の単独の CR はセルの中の改行になる。

先頭に BOM が二つ以上続く場合も一度の整形ですべて取り除き、二度目の整形で表は変わらない（[Golem ADR 0354](adr/0354-remove-leading-boms-from-table-files.md)）。
読み手は先頭の BOM を一つ読み飛ばすので、整形前の最初のセルに含まれていた二つ目以降の U+FEFF は整形後に消える。
CSV の最初のセルを引用符で囲むと、引用符の中の U+FEFF は保持される。
また、`@listing` は表のファイルの BOM を読み飛ばさない。
このため、`@listing` も読むファイルでは、BOM を取り除くと、取り込む最初の行の先頭の U+FEFF もなくなる（[ADR 0211](adr/0211-record-what-implementations-decided-found-by-the-review-of-2026-11-08.md)）。

引数なしの `golem fmt` は、プロジェクトのソースが `@table` で読む表のファイルを、ビルドと同じく `assetRefs` で集めて整形する。
原稿の G01003 で読み込み直したときは、読み込めた後のソースから集める。
集める表のファイルの範囲は次のとおりである。

- パスを式で書いた `@table` の表のファイル、ないファイル、プロジェクトのルートの外を指すファイルは整形せず、diagnostics も出さない（ビルドが出す）。
- `format=tsv` で読む `.txt` のように、拡張子が `.csv` と `.tsv` でない表のファイルも、表のファイルとして直す。
- 同じファイルを `@listing` も読むときも表のファイルとして直すが、`@listing` だけが読むファイルは整形しない。
- 表のファイルは読み込みの段階（`loadAssets`）を通さずに読むので、G02082 を出す表のファイルも前処理にかける。

一方、引数に渡したファイルは、拡張子で扱いを分ける。
拡張子が `.csv` か `.tsv`（大文字と小文字を区別しない）のファイルは表のファイルの前処理だけにかけ、`.emet` のファイルは `.emet` の整形にかけ、ほかのファイルは原稿として整形する。
同じ引数なら、どのディレクトリで動かしても同じ扱いになる。
このため、別の拡張子の表のファイルを引数に渡すと原稿として整形され、セルの中身が変わることがある。
別の拡張子の表のファイルは、引数なしの `golem fmt` で直す。

`--check` は、BOM、CRLF、単独の CR のどれかを持つ表のファイルを整形されていないファイルとしてパスを示し、書き換えない。
UTF-8 として読めない表のファイルは、原稿と同じく整形せず、終了コードを 1 とする。

## migrate

`golem migrate` は、旧記法の原稿を、名前の付いた規則で今の記法に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
fmt は原稿の意味を変えないので、記法の移行は、どの規則を当てたかを書き手が選べるこのコマンドに分ける。

```
golem migrate [--rule 名前]... [--check] [パス]...
golem migrate --list
```

### 対象と規則の選び方

パスを書かなければ、引数なしの `golem fmt` と同じく、プロジェクトの章と、`@import` で読む `.gm` のファイルを対象にする。
このときの順は、プロジェクトのルートからの相対パスのバイト列の順である。
`*` のない `@import`（G03295）はプロジェクトの読み込みを止めるので、ファイルを探すときだけ、読み込んだ原稿に `import-star-0451` を当てて読み直す。
書き換えるのは、ディスクの上のファイルである。
ほかの誤りでプロジェクトを読み込めなければ、その diagnostic を出し、どのファイルも書き換えずに終了コード 1 で終わる。
このときも、`manifest.toml` の章と、読める章が `@import` で読む `.gm` のファイルをたどり、読めるファイルの検査を続ける（[root ADR 0691](adr/0691-stop-migration-when-a-legacy-form-has-no-mapping.md)）。
パスを書けば、書いた `.gm` のファイルだけを、書いた順に対象にする。
パスは実際のパス（`realpath`）にそろえてから比べ、同じファイルを二度書いたときは、最初の一度だけ処理する。

`--rule` を書かなければ、既定で当てる規則をすべて、下の表の順に当てる。
`--rule` を書けば、書いた規則だけを、書いた順ではなく下の表の順に当てる。
`--list` は、規則の名前、既定で当てるか、一行の説明、根拠の ADR を、表の順にタブで区切って一行ずつ出す。
プラグインの上書きは、カレントフォルダーの `manifest.toml` から読み、読めなければ上書きを空とする。

### 規則

規則の名前は、一度出したら意味を変えない。
規則を足すときは新しい名前を付け、表の終わりに加える。
規則を消すときは、ADR で決める。

| 順 | 名前 | 書き換え | 既定で当てるか |
| --- | --- | --- | --- |
| 1 | `index-levels-0511` | 旧記法の索引の段を、名前付きの段に | 当てない |
| 2 | `import-star-0451` | `*` の無い `@import パス as 名前空間` を `@import パス * as 名前空間` に | 当てる |
| 3 | `import-alias-0458` | 元の名前と同じ別名の項目を `元の名前` に | 当てる |
| 4 | `ruby-0511` | 旧記法のルビを、親文字一つと読み一つの形に | 当てる |
| 5 | `table-style-0542` | 表一つに付く、上書きされていない `@table-style` を `@style` に | 当てる |
| 6 | `index-escape-0544` | 組み込みの索引の語の `\/` を `/` に | 当てる |

どの規則も、書き換える箇所のほかのバイト列を変えず、空白も整えない。
空白は `golem fmt` が整える。
どの規則も、プラグインの `overrides` と `block-overrides`、ファイルの名前を並べた取り込みで同じ名前のコマンドを上書きした箇所は、書き換えず、diagnostic も出さない。
`ruby-0511`、`index-levels-0511`、`index-escape-0544` は、中にコメントのあるコマンドを書き換えない。
そのうち `ruby-0511` と `index-levels-0511` の旧記法は、移行先を決められないので、エラー（G03337）にする。
`import-star-0451` と `import-alias-0458` は、語のあいだにコメントのある `@import` と、本体のある `@import` を書き換えない。

`import-star-0451` は、パスの直後に ` *` を足す。
`import-alias-0458` は、名前の並びが `{`、項目、（`,`、項目）の繰り返し、`}` の順に読めるときだけ、元の名前と同じ別名の項目の、元の名前の後から別名の終わりまでを消す。

`table-style-0542` は、組み込みの旧 `@table-style` が表一つに付く箇所の名前を `style` に書き換える。
同じ表に `@style` もあれば、移行先を決められないので、箇所ごとにエラー（G03333）を出す（[root ADR 0691](adr/0691-stop-migration-when-a-legacy-form-has-no-mapping.md)）。
`@style` の無い表に `@table-style` が二つ以上あれば、どれを `@style` にするかを決められないので、その表を書き換えず、二つ目からの `@table-style` の一つごとにエラー（G03336）を出す。
`table`、`table-style`、`style` のどれかを上書きした箇所は、diagnostic を出さずに書き換えない。

`index-escape-0544` は、組み込みの索引の語の最上位の `\/` を `/` に書き換える。
入れ子のコマンドの中の `\/` は、そのコマンドの規則に従うので書き換えない。

`index-levels-0511` は、[root ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装で `golem fmt` から外した書き換えと同じ書き換えをする。
旧記法の索引の語は、エスケープしていない `/` で段に分かれ、読みと参照先は `/` で段に分かれる。
二段の語と読みを `sub` と `sub-reading` に、二段の参照先を `see` と `see-sub` に写す。
旧記法の索引は、読みか参照先に `/` があるもの、または名前付きの段（`sub`、`sub-reading`、`see-sub`）が無く語に `/` があるものである。
旧記法の索引のうち、三段以上のもの、語と読みの段の数の違うもの、空の段のあるもの、読みの無いもの、名前付きの段を併せて書いたもの、読みか参照先が語か文字列でないものは、移行先を決められないので、エラー（G03337）を出す（[root ADR 0691](adr/0691-stop-migration-when-a-legacy-form-has-no-mapping.md)）。
今の記法では `/` が索引の語の字なので、この規則は `--rule` で書いたときだけ当てる。
`index-escape-0544` か、root [ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装から root [ADR 0657](adr/0657-migrate-notation-with-named-rules.md) の実装までの `golem fmt` を通した原稿は、`\/` を `/` に書き換えており、字の `/` と段の区切りを見分けられないので、この規則を使えない。
そのため、表の順で `index-escape-0544` より前に当てる。

`ruby-0511` は、旧記法を [root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md) の前の評価の区切りの規則で読む。
その規則は、スロットの、入れ子のコマンドの外にある地の文を、エスケープしていない `/` で分ける。

- ルビは、セグメントごとに、読みのあるものを一つのルビに、読みの無いものをルビの外の字にし、セグメントの順に、あいだを空けずに並べる。セグメントが一つのルビは、空の読みでもルビにする（`[ruby "": 漢字]`）。
- `side=both` のルビは、`side` を書かず、第 3 スロットのセグメントの読みを、同じ位置のルビの `other=` に写す。ほかの個別の指定は、各ルビのキーワード引数に写す。
- 読みは、語に書ける字だけなら語で、そうでなければ文字列で書き、文字列の中の `"` と `\` をエスケープする。読みがちょうど一つの `[kenten]` か式文脈なら、書いたとおりに位置引数に写す。

旧記法のルビは、位置引数が無く、スロットが二つ以上ある組み込みの `ruby` である。
`ruby-0511` は、次の旧記法を書き換えず、移行先を決められないので、エラー（G03337）を出す（[root ADR 0691](adr/0691-stop-migration-when-a-legacy-form-has-no-mapping.md)）。
入れ子の旧記法のルビも、一つずつ検査する。

- スロットか引数の中にコメントのあるもの。
- 字の並びだけで [root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md) の前の評価の誤りと分かるもの（スロットの数の誤り、セグメントの数の不一致、読みの中の地の文と `[kenten]` のほかのインライン、`side=both` の空の読み、親文字の中のルビ、`[fill]`、`[distribute]`）。
- 地の文と `[kenten]` の混ざった読み（`[ruby: 東|[kenten: と]う]`）。[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md) の前の評価では正しいが、読みを一つの位置引数に書く新しい記法には写せない。

書き換えたルビは、既定の `adjacent = "jukugo"` では、隣り合うルビの組として熟語ルビの規則で組まれる。
旧記法で別々に書いた隣り合うルビ（`[ruby: 東|とう][ruby: 京|きょう]`）も、書き換えの後は組になるので、出力が変わりうる。
部分ルビの読みの無い字はルビの組の外に出るので、熟語ルビの組み直しで、組みが変わりうる。

### 手順

1. 対象のすべてのファイルを読み、構文を検査する。
2. 各ファイルの旧記法の移行先（G03333、G03336、G03337）と、規則を当てて書き換えた後の構文を検査する。
   エラーを見つけた後も、同じファイルのほかの箇所と、読めるほかのファイルの検査を続け、diagnostic をまとめて出す。
3. 1 と 2 のどれかが失敗したら、どのファイルも書き換えず、変わるファイルのパスも出さずに、終了コード 1 で終わる。`--check` でも同じである。
4. 変わるファイルを、対象の順に一つずつ、同じフォルダーの一時ファイルに書いてから置き換える。
   置き換える前にファイルが 1 で読んだときから変わっていたら、そのファイルと後のファイルを書き換えずに、終了コード 1 で終わる。
   すでに置き換えたファイルは、そのまま残す。
5. 置き換えたファイルのパスを、置き換えた順に一行ずつ標準出力に出す。

`--check` は、4 と 5 の代わりに、変わるファイルのパスを対象の順に標準出力に出し、一つでもあれば終了コード 1 で終わる。
複数のファイルの置き換えはトランザクションにしない。
途中で止まったときは、どこまで置き換えたかを標準出力のパスで示す。

### diagnostic

原稿の構文の誤りは、今の構文の diagnostic で示す。
ほかの原因には、原因ごとにコードを一つずつ当てる。

| 原因 | コード | 重大度 |
| --- | --- | --- |
| 知らない規則の名前 | G03327 | エラー |
| `.gm` でないパス | G03328 | エラー |
| 無いパス | G03002 | エラー |
| 権限などで読めないパス | G03329 | エラー |
| UTF-8 として読めないファイル | G03330 | エラー |
| シンボリックリンクのパス | G03331 | エラー |
| 書き換えた後の原稿の構文の誤り（規則の不具合を示す） | G03332 | エラー |
| 同じ表に `@table-style` と `@style` がある（`table-style-0542`） | G03333 | エラー |
| 置き換える前に、ファイルが変わっていた | G03334 | エラー |
| 一時ファイルへの書き込みか、置き換えに失敗した | G03335 | エラー |
| `@style` の無い表に `@table-style` が二つ以上ある（`table-style-0542`） | G03336 | エラー |
| 旧ルビ（`ruby-0511`）か旧索引の段（`index-levels-0511`）の移行先を決められない | G03337 | エラー |

## LSP

LSP は次の機能を持つ。

- diagnostics（コンパイルエラーと lint）。重大度ごとの載せ方は下に書く。
- 定義への移動と参照の検索（`@import`、変数、ラベル）。ラベルは文書単位なので、章をまたいで引ける。注の `label=` もラベルの定義として扱う（[root ADR 0422](adr/0422-references-to-notes.md)）。名前を並べて取り込んだ名前は、名前の並びの中の名前と名前空間なしの参照から、`.emet` の宣言か `@set` の変数へ移動する。`.emet` の関数の参照には、名前の並びの中の名前も入る（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。別名を付けた項目では、別名と別名での呼び出しも入る（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。名前を並べた取り込みが上書きした組み込みのコマンドの呼び出しからは、取り込んだ関数の宣言へ移動する（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。別名を付けて並べた名前は、別名での参照から元の名前の定義へ移動する（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
- 補完（組み込みとプラグインのコマンドの名前、ラベル（注のラベルを含む）、注のコマンドの後の `label=`（[root ADR 0422](adr/0422-references-to-notes.md)）、import のパス、`[color ...]` のスウォッチ、`[style ...]` の文字スタイル、行頭の `@style` の段落スタイル、`@frame` のフレームの名前（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)）、`@page-break` と `@page-lines` の値、`@manifest` と `@style-def` のキーと値、式の中の組み込みの定数と関数、`meta` と `meta.roles` のキー、式の中の `vars` と `[vars]` の表の中のキー、`style.toml` と `preflight.toml` のキーと値、`manifest.toml` の列挙できる値、[Golem ADR 0347](adr/0347-revise-complete-manifest-values-and-manuscript-expressions.md)）。`@import` の名前の並びの中では取り込む先の公開された名前を、名前を並べて取り込んだファイルの中では、その名前を使う場所ごとに名前空間なしで補完する（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。組み込みのコマンドと同じ名前を並べたときは、二つを一つの候補にまとめる（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）
- ラベルの名前変更（章をまたいで一括で書き換える）、`.emet` の名前の変更（[docs/adr/0170](adr/0170-emet-editor-support.md)）、`@set` の変数の名前の変更（下の「`@set` の変数の名前の変更」、[root ADR 0454](adr/0454-rename-set-variables-in-the-language-server.md)）、名前の並びの別名の名前の変更（下の「別名の名前の変更と参照の検索」、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）
- ホバーによる `[= ...]` の評価結果の表示
- 型の宣言への移動（`textDocument/typeDefinition`）。Emet の型名からは型の宣言へ、名前や原稿の関数呼び出しからは、解決した型に含まれる利用者定義型の宣言へ移動する（[root ADR 0554](adr/0554-jump-to-lsp-type-definitions.md)）。型の別名は別名の宣言を指す。同じ宣言は型の出現順で一度だけ返す。
- 整形（fmt を呼び出す）
- 見出しによる文書のアウトラインと、`.emet` の宣言のアウトライン（[docs/adr/0170](adr/0170-emet-editor-support.md)）
- semantic tokens による `.gm` と `.emet` の色付け（[golem-lsp ADR 0006](golem-lsp/adr/0006-semantic-tokens-highlighting.md)、[docs/adr/0170](adr/0170-emet-editor-support.md)）
- `.emet` の型のインレイヒント（`textDocument/inlayHint`、[root ADR 0753](adr/0753-relay-emet-inlay-hints-in-lsp.md)）。`.gm`、`style.toml`、`manifest.toml`、および未登録の URI には空配列を返す。
- 開いているシートだけの PDF（`golem/sheetPdf`、「[シートの PDF](#シートの-pdf)」の節、[root ADR 0830](adr/0830-build-only-the-open-sheet-in-the-language-server.md)）

本の全体の組版と、組版結果を画面に出すことは LSP の範囲外とする。

diagnostics は、重大度ごとに LSP の重大度に写す。
notice は `Information` として載せ、`silence-notices` に並べたコードの notice は公開しない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。
info は `Hint` として載せ、`silence-info` に並べたコードの info は公開しない。
LSP には `--verbose` に当たる設定がないので、ほかの info はつねに公開する。
diagnostics のための評価では組版をしないので、G07047 などのレイアウトの info は載らない（[docs/adr/0104](adr/0104-info-severity.md)）。

### プロジェクトとワークスペースフォルダー

一つの `golem lsp` のプロセスは、ワークスペースフォルダーを登録するクライアントには、複数のプロジェクトの文書に応える（[root ADR 0595](adr/0595-serve-multiple-projects-in-one-lsp-process.md)）。
`initialize` の `capabilities.workspace.workspaceFolders` が `true` のクライアントでは、`initialize` の `workspaceFolders` の配列を登録したフォルダーの初めの状態とする。
空の配列は、フォルダーが一つもない状態である。
配列が無いか `null` であれば、`rootUri` か `rootPath` の値を一つのフォルダーとして登録し、どちらも無ければフォルダーなしで始める。
この capability を送らないクライアントには、これまでどおり、`rootUri`、`rootPath`、起動したディレクトリから上向きに `manifest.toml` を探し、見つけたディレクトリ（無ければ起動したディレクトリ）を一つのルートとして使う。

初期化の応答は、`capabilities.workspace.workspaceFolders` に `supported: true` と `changeNotifications: true` を返し、`capabilities.experimental.golem` に `multiRoot: 1` を加える。
この応答は、ワークスペースフォルダーの capability を送らないクライアントにも同じものを返す。
位置の単位の交渉と、`planFileMove` と `planMovedReferences` の実験的な capability はそのまま返す。

文書を受け持つプロジェクトは、登録した範囲の中で文書を含む、最も深いプロジェクトのルート（`manifest.toml` のあるディレクトリ）である。
登録した範囲は、フォルダーを含む最も近いプロジェクトのルートの下、そのようなプロジェクトが無ければフォルダーの下である。
したがって、プロジェクトの中のサブフォルダーを登録すると、そのプロジェクト全体が範囲に入る。
パスの包含は、ディレクトリの構成要素の単位で判定する。
フォルダーのパスは、`file:` URI を絶対パスにして、`.` の要素、続いた区切り、末尾の区切りを除いたもので持ち、同じパスは一つのフォルダーとして扱う。
`..` の要素は解決しない。
`file:` でない URI のフォルダーは登録しない。
シンボリックリンクをたどった実際のパスが、文書を含むどの範囲にも入らない文書は、範囲の外として扱う。
実際のパスを求められない文書も同じである。
範囲の中でプロジェクトに含まれない `.gm` と `.emet` は、その文書だけを受け持つ単体の文書として扱い、`manifest.toml` の無いディレクトリの原稿と同じく評価する。
範囲の外の文書と、受け持つものの無い文書には、編集機能は空の結果を返す。
`workspace/willRenameFiles` も、改名する前のパスを受け持つものが無い改名には編集を返さない。

プロジェクトは、プロジェクトの中にあるフォルダーを登録した時点で評価を始める。
どのプロジェクトの中にも無く、自身もプロジェクトのルートでないフォルダー（複数のプロジェクトを置いた親のフォルダーなど）を登録しただけでは評価せず、文書を開いたときか、リクエストがその文書を指したときに、文書から上向きに `manifest.toml` を探して受け持つプロジェクトを決め、評価を始める。
同じルートに二つのフォルダーから届くときも、そのルートの状態は一つである。

接続は、プロジェクトのルートごとに、ワークスペース（未保存のテキストとキャッシュを含む）、評価の世代、まだ評価していない変更、監視してほしい表のファイル、最後に送った diagnostics を持つ。
単体の文書は、文書ごとにこれらを持つ。
単体の文書の状態は、文書を閉じると捨てる。
文書を開いて評価を始めたプロジェクトは、文書を閉じても、範囲の外に出るか `manifest.toml` が無くなるまで状態を保つ。
相対パス、`FileId`、設定（`manifest.toml` と `style.toml`）、Emet のプログラムと未保存のテキストは、受け持つプロジェクトの中だけで使う。
diagnostics は、受け持つプロジェクトだけが送る。
プロジェクトは、自分より深いプロジェクトのルートの下にあるファイルの diagnostics を送らない。
単体の文書は、その文書の diagnostics だけを送る。

`initializationOptions.aleph` の `plotCsv` は、それがルートの `plot.csv` を指すプロジェクトに当てはめる。
`wikiSheets` は、`workspaceUri` がルートを含むプロジェクトに当てはめる。
クライアントが `workspace/configuration` に対応していれば、プロジェクトの評価を始めるときに、`scopeUri` をそのルート、`section` を `golem` として問い合わせ、返った値の `aleph` を同じ形で読む。
問い合わせの値が得られず、`initializationOptions.aleph` も当てはまらなければ、そのプロジェクトの該当する機能は既定の値（プロットと Wiki のリンクを使わない）で動く。

`workspace/didChangeWorkspaceFolders` を受けたら、削除、追加の順に登録したフォルダーの集合に当てはめ、受け持つプロジェクトを決め直す。
重複する追加と、登録していないフォルダーの削除は、何も変えない。
範囲の外に出たプロジェクトは、ワークスペース、変更待ち、監視、diagnostics を捨て、送っていた diagnostics には空の列を送って取り消す。
別のフォルダーがまだ含むプロジェクトは、状態をそのまま保つ。
受け持つプロジェクトが変わった開いている文書は、前のプロジェクトから未保存のテキストと diagnostics を外し、エディタの最新の内容で新しいプロジェクトに評価させる。
外したフォルダーを登録し直したプロジェクトは、新しい世代として始め、前の世代の評価の結果を使わない。
評価が終わったときにそのプロジェクトが受け持ちを外れていれば、その結果を保存も公開もしない。
別のスレッドで答える semantic tokens と Emet のコードアクションも、答える時点でプロジェクトが文書の受け持ちを外れたか世代が変わっていれば、空の結果を返す。
計算の後に文書のバージョンが変わっていたときも、空の結果を返す。

`manifest.toml` を作る、消す、移すと、受け持つプロジェクトが変わる。
フォルダーを登録したクライアントが `workspace/didChangeWatchedFiles` の動的な登録を申し出れば、`**/manifest.toml` を監視し、その通知で受け持つプロジェクトを決め直す。
監視しないクライアントでも、文書を開いたときに受け持つプロジェクトを決め、編集機能が開いている文書を受け持つプロジェクトを引くときにも、ディスクを見て受け持ちが変わっていれば決め直す。

`workspace/willRenameFiles` と `workspace/didRenameFiles` は、改名する前のパスを受け持つプロジェクトごとに分けて扱い、新しいパスはそのプロジェクトのルートを基準にする。
新しいパスがそのプロジェクトのルートの外に出る改名を含む `workspace/willRenameFiles` は、一つのルートの外への改名と同じく誤りとして返す。
そのような改名を含む `workspace/didRenameFiles` の通知は、全体を無視する。
プロジェクトをまたぐ移動は、`golem/planFileMove` が受け持つ（下の「プロジェクトをまたぐ移動の計画」）。

### 位置の単位

位置の単位は、初期化のときにクライアントと交渉して決める（[golem-lsp ADR 0002](golem-lsp/adr/0002-utf8-position-encoding.md)）。
クライアントが UTF-8 を申し出れば UTF-8 を使い、申し出なければ UTF-16 を使う。
UTF-8 は Golem の内部の位置の単位と同じなので、変換に走査が要らない。
UTF-32 は選ばない。

範囲の外の位置は、LSP の仕様が定めている場合だけ丸める（[golem-lsp ADR 0003](golem-lsp/adr/0003-position-handling.md)）。
要求の列が、交渉した単位で数えた行の長さ（改行を含まない）より大きい場合は、LSP 3.17 の定めのとおり行末に丸める。
行の番号が文書の行の数を超える場合と、列が文字の途中に当たる場合は、仕様が定めていないので丸めず、結果を空にする。

位置の変換は Unicode のスカラー値の境界を扱う。
結合文字、異体字セレクタ、ゼロ幅接合子の前後も、それぞれ有効な境界である。
テストは短い文字列と家族の絵文字を含む 403 原稿の 1570 境界を列挙し、LSP と `pages.json` を独立に符号化した値と照合する（[root ADR 0537](adr/0537-check-source-positions-around-graphemes-and-invalid-offsets.md)）。

### `@set` の変数の名前の変更

`.gm` の `@set` の変数は、`textDocument/rename` で名前を変えられる（[root ADR 0454](adr/0454-rename-set-variables-in-the-language-server.md)）。
名前を変える位置は、`@set` の定義の名前、名前空間なしの参照（`[= price]`）、名前空間つきの参照（`[= ns.price]`）の名前の部分、変数のファイルから並べた `@import` の名前（`{ price }`）のどれでもよい。
どの位置からも、指す変数を、定義したファイルと名前の組で一つに決める。
名前空間なしの参照は、そのファイルで `@set` した変数か、その参照より前の `@import` が並べて取り込んだ変数を指す。
名前空間つきの参照は、その参照より前で最後にその名前空間を付けた `@import` が指すファイルの変数を指す。
`@import` が指すファイルは、書いたパスの文字列ではなく取り込みのグラフで決めるので、`./common/v.gm` のように書いた取り込みも同じファイルを指す。

ファイル F の変数 n の名前を変えるときは、次の箇所を書き換え、名前空間の名前は変えない。

1. F の `n` のすべての `@set` の名前と、F の名前空間なしの参照。G02024 のエラーで `n` を二度 `@set` していても、どちらも書き換える。
2. F を `* as ns` で取り込んだファイルの、`ns.n` の名前の部分。
3. F から `n` を並べて取り込んだファイル H の、名前の並びの `n` と、H の名前空間なしの参照のうち F の `n` を指すもの。

同じ名前を `@set` したほかのファイルの変数は書き換えない。
柱の書式の中の名前と、マニフェストの `[vars]` の変数は書き換えない。

次のときは、名前を変えずに誤りを返す。
誤りのメッセージは、断った理由ごとに別の文にする。

- 位置の名前が `@set` の変数を指さない。組み込みの式の名前（`pi` など）、未定義の名前、`vars.` と `meta.` の名前、`.emet` から並べた名前がこれに当たる。
- 新しい名前が、`@set` の名前として書けない形か、予約語（`doc`、`meta`、`vars`、`true`、`false`、`nil`）である。
- 書き換えるファイルのどれかに、構文の誤りがある。
- F で、新しい名前が、ほかの `@set` の変数、F が並べて取り込んだ名前、組み込みの式の名前（`join`、`pi`、`e` など）と重なる。
- H が `n` について G02272、G02274、G02277 のどれかのエラーを持つ。H の名前空間なしの `n` がどの変数を指すかを一つに決められないためである。
- H で、新しい名前が、H の `@set` の変数か、ほかの `@import` が並べた名前と重なる。
- 新しい名前の参照がすでにあり、名前を変えるとその参照が F の変数を指すようになる。F の名前空間なしの参照、F を取り込んだファイルの名前空間つきの参照、H の名前の並びより後の名前空間なしの参照がこれに当たる。名前を変える前と後で diagnostics が変わらないようにするためである。
- `style.toml` の柱の書式に、古い名前か新しい名前の `{set.<名前>}`、または名前の部分が古い名前か新しい名前の `{set.<名前空間>.<名前>}` がある。柱の書式がどのファイルの変数を指すかはページのファイルで決まり、同じ名前を `@set` したほかのファイルの変数も指しうるためである。メッセージには、その書式の行と列を示す。

`@set` の変数の上での参照の検索（`textDocument/references`）は、別名を付けた項目を除き、名前の変更で書き換える箇所と同じ箇所を、定義したファイルの箇所から先に返す。
名前空間つきの参照は、名前の部分の位置を返す。
`@set` の変数を指さない名前の参照の検索は、今までどおり、そのファイルの同じ名前の出現を返す。

H が `n` を別名を付けて並べたとき（`{ price as cost }`）は、F の `n` の名前の変更は、H の名前の並びの元の名前だけを書き換え、別名と別名での参照は書き換えない（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
その項目では H が元の名前 `n` を参照しないので、H の重なりの検査（G02272、G02274、G02277 のエラーと、H での新しい名前の重なり）は、別名を付けた項目には当てず、同じファイルの別名の無い項目に当てる。
参照の検索は、別名と別名での参照も返すので、名前の変更で書き換える箇所と、別名での参照の分だけ違う。

### import 名前空間の名前の変更

`@import … * as numbers` の宣言か、参照の `numbers` の位置から名前空間を改名できる（[root ADR 0552](adr/0552-rename-manuscript-import-namespaces.md)）。
その宣言を指す原稿と設定の参照を、一つの `WorkspaceEdit` で書き換える。
名前の形が原稿の規則に合わない場合、既存の名前と重なる場合、参照の解決先が変わる場合は、理由を返し編集を送らない。

### 別名の名前の変更と参照の検索

名前の並びの別名（`{ total as sum }` の `sum`）か、別名での参照（`[= sum(xs)]`、`{ tax-included as tax }` の `[tax 1000]`、`{ price as cost }` の `[= cost]` など）の位置で名前を変えるときは、そのファイルの中のその別名と、別名での参照だけを書き換える（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
取り込む先の定義と、ほかのファイルは書き換えない。
`.emet` から別名で取り込んだ項目にも、変数のファイルから別名で取り込んだ項目にも当てはめる。

次のときは、名前を変えずに誤りを返す。

- 新しい別名が予約語であるか、元の名前の定義を使う場所の名前の規則（G02278）に従わない。
- そのファイルに構文の誤りがある。
- 新しい別名が、そのファイルの `@import` の（同じ並びを含む）ほかの項目の名前か別名と重なる。
- 元の名前が式で公開されていて、新しい別名が、そのファイルの `@set` の変数か、組み込みの式の名前と重なる。
- 元の名前がコマンドとして公開されていて、新しい別名が、組み込みのコマンド（上書きできるものとできないもの）か、プラグインのコマンドの名前と重なる。上書きできる組み込みのコマンドの名前にすると、組み込みのコマンドの呼び出しが取り込んだ関数を呼ぶようになるためである。
- 新しい別名の参照が、名前の並びより後にすでにある。名前を変えるとその参照が取り込んだ定義を指すようになるためである。
- `style.toml` の柱の書式に、古い別名か新しい別名の `{set.<名前>}` がある。

別名か別名での参照の位置での参照の検索は、その項目の別名、そのファイルの別名での参照、取り込む先の元の名前の定義を返す。
別名での参照からの定義への移動は、取り込む先の元の名前の定義へ移る。
`@import` の名前の並びの中の補完は、項目の一つ目の字句（元の名前）の位置で取り込む先の公開された名前を出し、`as` と別名の位置では出さない。
名前を並べて取り込んだファイルの中の名前空間なしの補完は、別名を出す。

### ファイルとフォルダの改名

LSP は、ファイルとフォルダの改名前にクライアントが送る `workspace/willRenameFiles` に応じ、参照を指す値だけの編集を操作前の URI に対する `WorkspaceEdit.documentChanges` で返す（[docs/adr/0338](adr/0338-update-references-on-file-and-folder-renames.md)）。
編集がなければ `null` を返し、LSP はディスクを変更しない。
原稿の import、画像、表、コードのファイル引数、Emet のファイル引数、manifest の章とファイル欄、書体のパスを対象にする。
`.emet` の `import Golem.Inline` はファイルを指さないので、書き換えない（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
Aleph が初期化時に指定した場合だけ、`plot.csv` の `file` 列とワークスペースの Markdown シートの Wiki リンクも対象にする。
クライアントから `workspace/didRenameFiles` が届いた後は、旧パスの索引を捨ててプロジェクトを読み直す。

### プロジェクトをまたぐ移動の計画

LSP の `golem/planFileMove` は、Aleph が一つの登録済みワークスペース内でファイルやフォルダを移す前に、章登録と参照の編集計画を返す（[root ADR 0399](adr/0399-plan-moves-across-project-boundaries.md)）。
`initialize` の `initializationOptions.golem.fileMove` で、クライアントは契約の版と `workspaceUri` を渡す。
版 `1` の登録には `capabilities.experimental.golem.planFileMove` に `1` を返し、章登録、原稿や設定、プロット、Wiki リンクの従来の計画を返す。
版 `2` の登録を受け付けると同欄に `2` を返し、成功応答にも `version: 2` を含める。[root ADR 0687](adr/0687-version-complete-workspace-rename-plans.md)

版 `2` は、ワークスペースにある Markdown 文書の相対リンクと画像参照を追加で調べる。
移動前の参照元のディレクトリを基準に相対パスを解決し、移動後の参照元から同じ対象を指すようにパスの部分だけを書く。
ラベル、タイトル、クエリとフラグメントの表記を保ち、外部 URL、プロジェクト直下の `build`、`.git`、シンボリックリンクを編集対象から外す。
表のセルでパイプを `\|` と書いたパスは、そのバックスラッシュも含めて書き換え、編集後にエスケープが残らないようにする（[root ADR 0687](adr/0687-version-complete-workspace-rename-plans.md)）。
移動に関係する参照先が見つからない場合や、検査対象の文書を取得できない場合は、位置と理由を持つエラーを返す。

クライアントは移動元と移動先、プロジェクトと可視シートの一覧、開いている文書の本文と版を渡す。
プロジェクトの一覧には参照を更新するプロットの URI、可視シートの一覧にはシートのタイトルを含める。
プロットやタイトルがなければ、その欄には `null` を渡す。
プロジェクトと可視シートを列挙し終えた場合だけ、要求の `inventoryComplete` に `true` を渡す。
列挙が終わっていない要求はエラーになる。
サーバーは申告とディレクトリの内容を照合し、移動後に参照がどこを指すかを検査する。
参照先を移動先の所属から指せない場合や、必要な索引を取得できない場合は、該当する URI と理由を持つエラーを返す。

章を別のプロジェクトへ移すときは、元の章一覧から対象を外して、移動先の一覧の末尾に加える。
元の順序、入れ子、表形式の属性とコメントを保ち、移動先のプロジェクトからの相対パスに変える。
章をプロジェクト外へ移すときは、元の一覧から外す。

成功応答には、操作前の URI に対する編集、検査に使ったスナップショット、章登録変更の一覧を含める。
スナップショットには文書の本文と版、ディレクトリの項目、プロジェクトと可視シートの一覧を含める。
クライアントは適用直前にスナップショットを照合し、一致すれば編集を適用し、項目を移す。
サーバーの要求処理は読み取りだけを行う。

### 移動し終えたファイルの参照の編集

LSP の `golem/planMovedReferences` は、ターミナルの `git mv` や Finder でエディタの外から移し終えたファイルとフォルダについて、`golem/planFileMove` の版 `1` と同じ計画を返す（[root ADR 0426](adr/0426-plan-reference-edits-after-a-move.md)）。
`initialize` の応答は、`capabilities.experimental.golem.planMovedReferences` に契約の版 `1` を返す。
クライアントがこの要求を使えるのは、`golem/planFileMove` と同じく、`initializationOptions.golem.fileMove` に `version: 1` と `workspaceUri` を指定したときだけである。
移動を見つけて要求を送り、編集を当てるのはクライアントの役目であり、LSP はファイルシステムを見張らない。

クライアントは、`golem/planFileMove` の `oldUri` と `newUri` の代わりに、移動の対 `{ oldUri, newUri }` の配列 `moves` を渡す。
ほかの欄（`workspaceUri`、`projects`、`wikiSheets`、`documents`、`inventoryComplete`）は `golem/planFileMove` と同じ形で、移し終えた後の状態を表す。
クライアントは、一度に見つけた移動をまとめて一つの要求で渡す。
対ごとに分けて送ると、ほかの対で移したファイルを指す参照が、その移動元にファイルが無いので参照先の無い参照に見え、計画がエラーになるためである。

サーバーは、計画の前に、移し終えた状態であることを次の条件で確かめる。
存在は親のディレクトリの一覧の名前で、大文字と小文字を区別して比べるので、大文字と小文字だけを変えた改名も移動として扱う。

- `moves` が空でない。
- 各対の移動元と移動先が、登録済みのワークスペースの中にあり、ワークスペースそのものでない。
- 各対の移動元と移動先は、互いの下にない。
- 対どうしが独立している。どの対の移動元と移動先も、ほかの対の移動元か移動先と同じでなく、その下にも上にもない。そのため、連鎖（a を b に、b を c に）と入れ子（フォルダと、その中のファイル）の対はエラーになる。
- 各対の移動元に、ファイルもフォルダも無い。移動元の祖先に、フォルダでないものが無い。
- 各対の移動先に、ファイルかフォルダがある。移動先はシンボリックリンクでなく、シンボリックリンクを含まない。
- `inventoryComplete` が `true` である。

条件に一つでも通らなければ、`golem/planFileMove` のエラーと同じ形で、該当する URI と理由を持つエラーを返し、編集を返さない。

条件に通れば、サーバーは、今のディスクの索引の各移動先の下をその対の移動元の下に戻し、移動前の状態を組み直す。
移した後に空になった移動元のフォルダを消していれば、そのフォルダも組み直す。
`projects`、`wikiSheets`、`documents` の URI も、同じ逆の写像で移動前の URI に戻す。
閉じた文書の本文は、今のディスクの、移動後のパスから読む。
組み直した状態に `golem/planFileMove` と同じ検査をし、すべての対を合成した写像で一度に計画する。
この検査のエラーの URI と `targetUri` も、移動の写像で移動後の URI に写す。
そのため、章の原稿と、それが指す画像を一緒に別のプロジェクトへ移すように、一度に移せば成り立つ参照は受けいれる。

章の登録の移し替えでは、一つの manifest への変更を一つの編集にまとめる。
移動先の章の一覧の末尾に足す順は `moves` の順で、同じ対の中では元の章の順である。
章の登録の変更の要約 `chapters` は、`golem/planFileMove` と同じ形で、移動前と移動後の URI を持つ。

応答は `golem/planFileMove` と同じく `{ complete, groups, snapshot, chapters }` である。
`groups` の編集先の URI と `projectUri`、`snapshot` の文書、プロジェクト、可視シートの URI は、移動の写像で移動後の URI に写す。
`snapshot` のディレクトリの項目は、今のディスクの一覧である。
移動前の一覧を写すと、親の違うフォルダへの移動で、移動先の親の一覧に項目が載らず、適用の直前の照合に使えないためである。
`groups` の編集は `TextDocumentEdit` だけで、`RenameFile`、`CreateFile`、`DeleteFile` を含めない。
`snapshot` の本文は、サーバーが読んだ移動後の本文である。
書き換える参照が無ければ、`groups` は空の配列になる。
サーバーの要求処理は読み取りだけを行い、`workspace/didRenameFiles` を受けて索引を作り直す振る舞いも変えない。

移動先に前からあったファイルを上書きした移動は、移し終えた後のディスクから見分けられない。
そのため検査は通りうるが、返す計画は、上書きされたファイルを指していた参照を正しく扱わない。
上書きを見分けて、この要求を送らないのはクライアントの役目である。

### 同期と評価し直し

文書の同期は全文の同期である。
LSP は、最後の変更から一定の時間を待ってから、変わったファイルを構文解析し、S0 で評価し直す（[golem-lsp ADR 0001](golem-lsp/adr/0001-language-server.md)）。
待つ時間は 100ms である（[golem-lsp ADR 0005](golem-lsp/adr/0005-keystroke-latency-and-ordered-evaluation.md)）。
見出し、ラベル、import される変数が変わったときは、影響を受けるほかのファイルも評価し直す。
それ以外の編集でも、すべてのファイルの S0 の結果から S1 を毎回組み直し、古い S1 の diagnostics を新しいものに替える（[golem-lsp ADR 0004](golem-lsp/adr/0004-stale-s1-diagnostics.md)）。
プロジェクトの段階か S0 の diagnostics にエラーがあれば、`golem build` と同じく S1 を行わない。

評価は一つずつ行い、後に始まった評価は先の評価の結果の上で動く。
評価を始めるときは、まだ評価していない変更のあるファイルをすべて、エディタの今の内容で評価する。

diagnostics は、評価で内容を変えたファイルと、diagnostics が最後に送ったものと違うファイルにだけ送る。
diagnostics がなくなったファイルには空の列を送り、一度も diagnostics を持たなかったファイルには送らない。

#### 単独 `.emet` の diagnostics

プロジェクトが読み込んだ `.emet` の集合に含まれない単独の `.emet` ファイルは、ファイルごとに独立して `ideLint` で検査し、`textDocument/publishDiagnostics` で diagnostics を返す（[root ADR 0754](adr/0754-publish-diagnostics-for-standalone-emet-in-lsp.md)）。
prelude 行の diagnostics は元ファイルの末尾へ写像し、誤りがなければ空の列を送る。
ファイルを閉じると diagnostics を取り下げるため空の列を送る。
`ideLint` が失敗した場合もサーバーは停止せず、空の列を返して `wsLastFunctions` は変えない。

プロジェクトを読み込めず、報告するエラーが `G03016`（`manifest.toml がありません`）だけから成り、かつ開いているファイルが空でなく `.emet` ファイルだけを含むときは、`manifest.toml` 宛の `G03016` を抑止する。
既出の `G03016` があれば空の列を送って取り下げる。
`G03016` 以外のエラーがあるとき、または `.gm` ファイルや `manifest.toml` などの非 `.emet` ファイルが開かれているときは、`manifest.toml` 宛の diagnostics を抑止しない。

LSP は、`@table` が参照する表のファイルの変更を受けても評価し直す（[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)）。
クライアントが `workspace/didChangeWatchedFiles` の動的な登録を申し出れば、最後の評価で読んだ表のファイルのパスを、プロジェクトのルートを基準にした `RelativePattern` で登録する。
複数のプロジェクトを受け持つ接続では、すべてのプロジェクトの表のファイルを一つの登録にまとめる。
`lsp` パッケージ（2.8.0.0）の `registerCapability` は、動的に登録したメソッドごとに一つの処理しか持たないためである。
パスの `*`、`?`、`[`、`]`、`{`、`}` は、LSP の glob の文法に従い、その 1 文字だけの角括弧の集合（`[*]`、`[[]` など）に置き換えて登録する（[docs/adr/0042](adr/0042-control-characters-and-glob-metacharacters.md)）。
たとえば `a*b?.tsv` は `a[*]b[?].tsv` になり、その名前のファイルだけに一致する。
参照する表のファイルの集合が変わったときだけ、前の登録を外して登録し直す。
監視している表のファイルの通知を受けたら、プロジェクトを評価し直して diagnostics を公開し直す。
エディタで開いている表のファイルは、ディスクのかわりにエディタの内容を読み、その通知は無視する。
表のファイルの diagnostics は、位置の指す表のファイルに載せる。

`manifest.toml` も、表のファイルと同じ仕組みで監視する（[docs/adr/0185](adr/0185-project-wide-variables.md)）。
`manifest.toml` は、プロジェクトを読めたかどうかによらずつねに登録する。
`manifest.toml` の通知を受けたら、プロジェクトをディスクから読み直して評価し直す。
`[vars]` の値を変えれば、`vars` を使う原稿の diagnostics とホバーが新しい値になる。
`manifest.toml` はエディタで開いていてもディスクの内容を読み、エディタの未保存の内容は使わない。
`plugins.lock` も同じに監視し、変わればプロジェクトを読み直す（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。

動的な登録を申し出ないクライアントでは監視せず、原稿を編集したときに評価し直す。
図版と `@listing` のファイルは監視しない。

### シートの PDF

`golem/sheetPdf` は、開いているシート（`manifest.toml` の `chapters` に書いた一つの原稿）だけの PDF と、その `layout-map.json` を書く要求である（[root ADR 0830](adr/0830-build-only-the-open-sheet-in-the-language-server.md)）。
`initialize` の応答は、`capabilities.experimental.golem.sheetPdf` に契約の版 `1` を返す。
この PDF は画面で見るためのもので、入稿のための検査をしない。

引数は次のとおりである。

| キー | 値 |
| --- | --- |
| `textDocument.uri` | 組むシートの URI |
| `outputDir` | PDF と対応表を書くフォルダの絶対パス |
| `pageValues` | 本の全体を組んだときの `page-values.json` のパス。省ける |
| `approvedFonts` | 使用の許可を得たフォントの配列。各要素は `sha256` と `face` を持つ |

言語サーバーは、待たせている編集を先に評価し、保存していない本文を含む今の評価の結果から、指定されたシートだけを割り付けて描く。
番号、目次の題、参照の文字、参考文献、索引の語には、いつも今の値を使う。
ほかのシートのページ番号には、`pageValues` の値を使う。
値がないページ番号は `?` と書く。

シートが改ページなしに前のシートから続くときは、改ページで始まる前のシートまでさかのぼって一緒に割り付ける。
後ろのシートも、次に改ページで始まるシートの手前まで一緒に割り付ける。
改ページの位置は、改ページで閉じるまでの範囲をまとめて選ぶからである（「改ページ」の節、[root ADR 0655](adr/0655-choose-page-breaks-by-dynamic-programming.md)）。
一緒に割り付けるのは、`pageValues` でのページ数の合計が 30 以下のときだけである。
30 を超えるときは、そのシートだけをページの先頭から組む。
PDF には、指定されたシートの中身があるページだけを出す。
行き先が PDF の外にあるリンクとしおりは、診断を出さずに省く。

組めたときの応答は、次のキーを持つ。

| キー | 値 |
| --- | --- |
| `kind` | `built` |
| `pdf` | `outputDir` の `sheet.pdf` のパス |
| `layoutMap` | `outputDir` の `layout-map.json` のパス |
| `firstPage` | PDF の最初のページの `physical` と `shown` |
| `pageNumbers` | `current`、`provisional`、`none` のどれか |
| `position` | `current` か `provisional` |

`pageNumbers` は、`pageValues` の `inputs` が、保存していない本文を含む今の入力とすべて一致するとき `current` とする。
一つでも違えば `provisional`、`pageValues` を渡さないか読めないときは `none` とする。
`position` は、シートの始まりの位置を `pageValues` から決めたとき `current` とする。
`pageValues` がないとき、`pageValues` にそのシートがないとき、合計が 30 ページを超えてそのシートだけで組んだときは `provisional` とする。
両方が `current` のとき、各ページの描画は、目次を除いて、本の全体の同じページと同じである。

埋め込むフォントが一つでも `approvedFonts` にないときは、何も書かず、`kind` が `font-approval` の応答を返す。
その `fonts` は、足りないフォントを `font-plan.json` の `fonts` と同じ形で並べる（[root ADR 0591](adr/0591-build-with-externally-approved-font-inputs.md)）。

書けない要求には、次のエラーを返し、`outputDir` のファイルを変えない。

| 場合 | エラー |
| --- | --- |
| 引数の形が違う、`outputDir` が絶対パスでない | `InvalidParams` |
| URI がどのプロジェクトにも属さない | `InvalidRequest` |
| 本のどこかにエラーがある、シートが `chapters` にない、ファイルを書けない | `RequestFailed`。`data` にメッセージの配列を持つ |
| 同じプロジェクトに次の `golem/sheetPdf` が来た、`$/cancelRequest` で取り消された | `RequestCancelled` |

一つのプロジェクトで走るシートの組版は、多くて一つである。
次の要求が来ると、前の組版を止め、その終わりを待ってから次を始める。
組版は別のスレッドで走るので、そのあいだも補完と diagnostics は待たずに返る。
言語サーバーは、`outputDir` の外にファイルを書かない。
PDF と対応表は一時フォルダに書き終えてから置き換え、途中で失敗すれば前の二つに戻す。

### ルビの入力

組み込みの `ruby` を補完するとき、スニペットに対応するクライアントには読みと親文字に移動できる候補を返す（[root ADR 0543](adr/0543-assist-ruby-input-in-the-language-server.md)）。
同じ行の一つの段落で本文を選ぶと、「仮の読みでルビを付ける」コードアクションを返す。
編集は選択範囲を読みが「よみ」のルビに置き換え、選択した字を親文字にする。
既存のルビなどのコマンドにかかる選択、コード、無効な位置ではこのアクションを返さない。

### 名前を変更できる位置の事前確認

原稿と Emet を改名する前に、エディタは `textDocument/prepareRename` で、同じ位置に対する改名の対象を問い合わせられる（[root ADR 0553](adr/0553-prepare-symbol-renames-in-lsp.md)）。
対象があれば接続時に選んだ位置の単位で範囲と現在の表記を返し、対象が無ければ `null` を返す。
実際に名前を変える要求では、その時点の文書と新しい名前を検査する。

### Emet のコードアクション

使っていない Emet のパターン変数は、E07102 か、その変数にかかる選択範囲から、名前を `_` で始める修正を選べる（[root ADR 0555](adr/0555-offer-emet-code-actions.md)）。
対象を今のエディタのテキストで検査し、参照や束縛の意味が変わるときには候補を返さない。

### TOML の補完

`style.toml` と `preflight.toml` の補完は、プロジェクトのルートからの相対パスがちょうど `style.toml` と `preflight.toml` のファイルだけで働く（[docs/adr/0169](adr/0169-lsp-completion-in-style-and-preflight-toml.md)）。
`manifest.toml` では、段落区切り、ページ番号の表記、関係者の役割、PDF の宣言、テキスト出力の向き、抑制する diagnostic のコードに、欄ごとの候補を返す（[Golem ADR 0347](adr/0347-revise-complete-manifest-values-and-manuscript-expressions.md)）。
ルートより下の同じ名前のファイルでは補わない。
エディタがこれらのファイルを LSP に送るように設定する必要がある。

`style.toml` と `preflight.toml` で補う位置は次の五つである。

- 表の見出し（次の段のキー、利用者が名前を決める段では名前）
- 表の中のキー（その表にまだ書いていないキー）
- 列挙の値
- 真偽の値
- 名前の参照（`based-on`、`font`、`color`、`aki-set`、正規表現スタイルの `style` など）

寸法と数のリテラル、自由な文字列、ファイルのパスは補わない。
組版用の値を取る欄では、同じ種類の宣言名を補う（[ADR 0346](adr/0346-revise-named-layout-values.md)）。
文字列の値の候補は、カーソルが文字列の外にあれば引用符を付け、開いた引用符の中にあれば付けない。

キーと値の候補は、`style.toml` とプリフライトの設定を読むスキーマから取る。
参照する名前の候補は、組み込みのスタイルとアキ量のセットの名前に、編集中のファイルのテキストで定義した名前（`[fonts.<役割>]`、`[color.swatches.<名前>]`、`[character-styles.<名前>]`、`[paragraph-styles.<名前>]`、`[aki-sets.<名前>]`、`[masters.<名前>]`）を続けたものである。
組版用の値を変更するときは、その宣言と、`style.toml` および読み込み対象の原稿の `@style-def` にある同じ宣言への参照を一つの編集で変える。
コメント、本文、段落スタイルの名前は変更しない。
変更先の名前がすでに宣言されていれば編集を返さない。
段落スタイルの `based-on` の候補には、`code` とそのスタイル自身を含めない。

カーソルの位置は、交渉した単位で受けて UTF-8 のバイト位置に変える。
候補は、エディタが今持っているテキストのカーソルより前だけを、先頭から読んで決める。
コメントと複数行の文字列の中、値の後では候補を返さない。

名前を解決する操作は、編集中の `style.toml` と `manifest.toml` を参照する。
ビルドと診断に使う設定は、保存した内容から読む。

#### プロジェクトで付けた名前

[`root ADR 0556`](adr/0556-complete-and-navigate-project-names-in-lsp.md) に従い、`style.toml` のスキーマが定義する名前と `manifest.toml` の `[vars]` のキーを、それぞれの参照から引ける。
補完に出す名前、定義への移動先、改名する参照は同じ名前空間から解決する。

`[vars]` のキーを改名すると、原稿の式、柱と題の書式、設定で対応する階層のキーをまとめて書き換える。

合成フォントの表示名はフォント役割の補完とホバーに添える。
設定の名前のホバーには設定の種類を、変数の名前のホバーには値の型を表示する。

式では、その位置から参照できる `@set` の変数を補完する。
`@set` の宣言名と参照では名前と値の型を表示し、式全体のホバーでは評価結果を表示する。
Emet の局所参照は最も内側の束縛へ移動し、型と型の別名のホバーには宣言の種類、コンストラクタには型を表示する。
これらのファイルの diagnostics は、ディスクの内容による。
拡張子が `.gm` でない編集中のファイル（`style.toml`、`manifest.toml` など）は、原稿として構文解析も評価もしない。

### semantic tokens

`.gm` の色付けは、`textDocument/semanticTokens/full` で返す（[golem-lsp ADR 0006](golem-lsp/adr/0006-semantic-tokens-highlighting.md)）。
`range` と `full/delta` は知らせない。
凡例は `lsp` パッケージの `defaultSemanticTokensLegend`（LSP の標準の型と修飾子）である。
トークンは、要求の時点のエディタの内容の CST から、別のスレッドで作る。
ワークスペースが同じ本文を持っていれば、その CST を使う。
`.gm` と `.emet` でないファイルには、空のトークンの列を返す。
`$/cancelRequest` は何もせずに受け取る。

型は、CST のトークンの種類と、その親のノードで決める。
`.gm` の型は次の表のとおりで、`.emet` の型は、下の「関数の言語 Emet」の節に書く。

| 原稿の要素 | 型 |
| --- | --- |
| コメント | `comment`（校正のコメントは修飾子 `modification` を付ける） |
| ブロックのコマンドの `@` と名前 | `decorator` |
| インラインのコマンドの名前、式の呼び出しの名前（`book.liters` の `book` と `liters`） | `function` |
| キーワード引数の名前（式の呼び出しの `名前=式` の名前を含む。[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)） | `parameter` |
| 式のハッシュのキーの名前（`{a: 1}` の `a`） | `property` |
| `@set` の名前 | `variable`（修飾子 `declaration` を付ける） |
| 引数の値、式の文字列 | `string` |
| `[=`、式のキーワード | `keyword` |
| 式の数、数の表記の中身 | `number` |
| 式の変数 | `variable` |
| 式の演算子、数の表記の `##`、表の区切り | `operator` |
| インラインのコマンドの `[`、`:`、`]`、散文スロットの区切りの `\|` | `operator` |
| 式の `.`、括弧、`,`、`:`、`[`、`]`、`{`、`}`（閉じの `]` を含む） | `operator` |
| キーワード引数の `=`（式の呼び出しのものを含む）、`@set` の `=`、`*[` と `**[` とその閉じの `]` | `operator` |
| コマンドと式の中の空白（行頭の字下げを除き、ブロックのコマンドの行末の空白を含む） | `operator` |
| エスケープ | `macro` |
| 見出しの `#`、リストと定義リストの印（`=:` を含む）、引用の行頭の `>`（[root ADR 0696](adr/0696-typeset-quoted-and-fenced-prose.md)）、コードブロックと引用と散文のフェンスの囲み | `keyword` |
| 見出しの文字 | `namespace` |
| コードブロックの言語名 | `type` |

コマンドと式の中では、散文スロットの中身、行頭の字下げ、改行、構文エラーの箇所を除くすべての文字が、どれかのトークンに入る。
インラインのコマンドの角括弧と `:`、式の記号にもトークンを付ける（[golem-lsp ADR 0007](golem-lsp/adr/0007-semantic-tokens-for-command-punctuation.md)）。
空白と、キーワード引数の `=`、`*[` と `**[`、ハッシュのキー、`@set` の名前、定義リストの `=:` にもトークンを付ける（[golem-lsp ADR 0008](golem-lsp/adr/0008-semantic-tokens-for-whitespace-and-remaining-punctuation.md)）。
空白の型を `operator` とするのは標準の型を借りたもので、凡例に独自の型は足さない。

一方、地の文、散文スロットの中身、コードブロックの中身、構文エラーの箇所には、トークンを作らない。
散文スロットの中、地の文、見出し、リスト、定義リスト、表の空白にも、トークンを付けない。
改行をまたぐトークンは、行ごとに分ける。

### エディタ向けの構文の定義

LSP が動き出す前と、LSP を使わないエディタのために、`.gm` と `.emet` の構文の定義を `tools/editors/` に置く（[docs/adr/0170](adr/0170-emet-editor-support.md)）。

- TextMate の文法：`tools/editors/textmate/golem.tmLanguage.json`（スコープ `source.golem`）と `emet.tmLanguage.json`（スコープ `source.emet`）。
- tree-sitter の文法：`tools/editors/tree-sitter-golem/` と `tools/editors/tree-sitter-emet/`。`grammar.js`、生成した `src/`（`parser.c`、`grammar.json`、`node-types.json`、ヘッダー）、外部のスキャナー `src/scanner.c`、`queries/highlights.scm` を持つ。生成した `src/` はコミットする。

構文の定義は、リリースのアーカイブの `share/golem/editors/` にも入る（「配布物」の節）。

色の分類は semantic tokens と同じにし、型ごとに TextMate のスコープと nvim-treesitter の捕捉の名前に対応させる。
たとえば、`comment` は `comment.line` と `@comment`、`decorator` は `entity.name.tag` と `@attribute`、`macro` は `.gm` で `constant.character.escape` と `@string.escape`、`.emet` で `storage.modifier` と `@keyword.modifier` である。
対応の表は `tools/editors/README.md` にある。
ただし、二つの形式には次の違いと補いがある。

- TextMate の文法は、`.gm` の見出しの行の全体を `markup.heading` にし、`.emet` の関数の適用の先頭の名前を `variable.other` にする。
- `.gm` の名前空間付きの式の呼び出し（`book.total(xs)`）は、二つの形式とも両方の名前を `function` にする。名前を並べて取り込んだ関数の名前空間なしの式の呼び出し（`total(xs)`）も、名前を `function` にする（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。

tree-sitter の文法は、改行と字下げで決まる区切りを外部のスキャナーで読む。
`.gm` では、ブロックの本体の字下げ、段落とリストの項目と散文スロットの続きの行、段落の始まり、地の文、行をまたぐコメント、数の表記の `##`、コードブロックの行である。
`.emet` では、項目を区切る改行である。
tree-sitter の文法は Golem の構文解析が受け付ける原稿を受け付ける。
ただし、Golem が誤りとする原稿の一部（2 つでない字下げの本体、`#` の後に空白のない見出しなど）も受け付ける。

構文の定義は、CI の二つのジョブで確かめる。
`tools/editors/test.sh`（CI の `editors` ジョブ）は次を確かめる。

- 生成した `src/` と `grammar.js` が一致する。
- `tree-sitter test` の構文木と色付けのテストが通る。
- vscode-tmgrammar-test の形式で書いた見本 `tools/editors/test/sample.gm` と `sample.emet` のスコープが期待どおりである。
- 同じ見本の同じ要素が、二つの形式で同じ分類になる。
- `examples/driver/`、`manual/`、`manual-dev/` のすべての `.gm` と `.emet` を、tree-sitter が誤りなく読める。

テストの道具（tree-sitter-cli 0.27.2 と vscode-tmgrammar-test 0.1.3）は `tools/editors/package.json` と `package-lock.json` で固定し、tree-sitter-cli が取る実行ファイルの SHA-256 を `tools/editors/tree-sitter-cli.sha256` で照合する。

`tools/editors/helix/test.sh`（CI の `editors` ジョブ）は、Helix の手順を確かめる（[docs/adr/0231](adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。
`tools/editors/README.md` の Helix の手順の `sh` と `toml` のコードブロックを切り出し、一時的な `HOME` で Helix 25.07.1 に二つの文法を作らせ、`hx --health` がパーサーと強調の問い合わせを見つけることを確かめる。
`toml` のブロックの前には `use-grammars = { only = ["golem", "emet"] }` を足し、ほかの言語の文法を作らせない。

`tools/editors/nvim/test.sh`（CI の `editors-lsp` ジョブ）は、ヘッドレスの Neovim 0.12.6 を `--clean` で起動し、`golem lsp` を付けて、次を確かめる（[docs/adr/0231](adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。

- クライアントの `offset_encoding` が `utf-8` になり、`utf-16` だけを申し出るクライアントでは `utf-16` になる。
- Neovim が受け取った diagnostic の列が、その行のバイト数を超えない。
- notice が `INFO` の diagnostic になって quickfix に載り、マニフェストの `silence-notices` にそのコードを書いて保存すると消える。
- コマンドと式の中の空白の semantic tokens の型が `operator` で、その位置の強調のグループが、既定の色の組で背景と下線を持たない。
- ルートの `style.toml`、`preflight.toml`、`manifest.toml` で定められた欄の補完が出て、引用符の外と内で選んだ後の行が期待の値になる。ルートより下の同名の TOML と、ルートの外の TOML では一覧が出ない。
- `tools/editors/README.md` の nvim-treesitter を使わない手順（`sh` のブロックと最後の `lua` のブロック）で、`.gm` と `.emet` のファイルタイプが決まり、tree-sitter の色付けが始まる。

`--self-test` は、各テストの期待を一つ反転して走らせ、どれも失敗することを確かめる。
Neovim と Helix は、GitHub のリリースのアーカイブを、版と Linux の x86-64 と macOS の arm64 の SHA-256 で固定して取る（`tools/editors/fetch-nvim.sh`、`tools/editors/helix/test.sh`）。
Visual Studio Code、Sublime Text、TextMate、Zed は CI で起動しない。

## チャネル

Golem は、原稿のファイルをまたいで値を受け渡す仕組みを、まとめて**チャネル**と呼ぶ。
ファイルは一つずつ独立して評価する（S0）ので、ほかのファイルで決まる値は、その評価の中では求められない。
そのため、送る側は見出し、ラベル、印を残し、文書構造（S1）の段階がそれを全ファイルから集めて、受ける側の位置に値を出す（「評価の階層」の節）。
`@import` で取り込む定義と `[vars]` の変数は、S0 で読むのでチャネルに含めない。

チャネルには、一つの値を出すものと、一覧を出すものがある。

- 一つの値を出すチャネル：見出しや図の番号、相互参照（`[ref-number]`、`[ref-title]`、`[ref-page]`）、`doc` 名前空間を参照する式。規則は「ラベルと相互参照」などの節に書く。
- 一覧を出すチャネル：目次、注、索引、参考文献と、プラグインが宣言する一覧。この節の残りで説明する。

一覧を出すチャネルは、書いた場所と出力される場所が異なる内容のためにある。
次のように働く。

- 一覧ごとに、名前の付いたチャネルがある。
- インラインのコマンドは、出現位置に印（脚注番号など。何も出さない場合もある）を出し、同時にチャネルへ項目を送る。
- チャネルの項目は、文書構造（S1）の段階で全章から集める。
- ブロックコマンドが、その位置にチャネルの中身を一覧として出す。
- 一覧に含まれるページ番号は、レイアウト後（S2）に決まる。

注のチャネルは、脚注（`[note]`）、傍注（`[sidenote]`）、章末の注（`[endnote]`）の三つである（[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
三つは別に番号を数え、それぞれの一覧に出る。

目次は、見出しが自動で送られるチャネルである。
図目次や表目次も、ラベル付きの図や表が送られるチャネルとして、同じ仕組みで追加できる。
目次の一覧を出す `@toc` は文書に一つだけ置け、二つ目からは G04002 になる。

チャネルの項目は、文書の順（マニフェストの章の順と、章の中の位置）に並ぶ。
ただし、索引のように並べ替えの規則を持つチャネルは、その規則に従う。
どちらの順も入力だけで決まるので、決定性は保たれる。

チャネルは、インラインの位置からブロックを出す経路でもある。
インラインのコマンドが返すのはインラインの要素だけであり、ブロックはブロックコマンドだけが作る。
そのため、インラインの位置からブロックを出力したい場合は、チャネルを通す。

### 脚注

```
Golem は決定性を重視する[note: 同じ入力からバイト単位で同じ出力を得る性質。]。
```

組版前の採番では、有効な脚注、傍注と章末注を、原稿の順にチャネルごとに一度ずつ数える（[root ADR 0482](adr/0482-fix-note-loss-as-a-default-output-compatibility-exception.md)）。
本文に加えて、表のキャプションとセル、コードのキャプションの注も数える。
PDF では、表とコードのキャプションの注を印と本文の行先に関連付け、コードを分割したり次の段へ送ったりしても、その注を保持する。

HTML、EPUB とテキストでは、ルビの親文字に置いた注の印と本文も保持する。
注本文の中の引用は、ルビの親文字に含まれていても参考文献の番号と関連付ける。
注の外のルビの親文字にある引用と、索引の走査範囲は変えない。
PDF のルビ内の注の配置は未対応であり、「既知の不具合」の節に制約を記す。

脚注の本文は、印の位置に直接書くか、名前を付けたブロックに書く。
`[note: 本文]` の本文は、段落スタイルのない段落一つになる。
二つ以上の段落の注は、本文に名前を付けてブロックコマンド `@note` で書き、本文の位置に `[note 名前]` を書く（[ADR 0263](adr/0263-notes-with-more-than-one-paragraph.md)）。

```
外国の本を訳すときの判断[note kakucho]は、訳者の数だけある。

@note kakucho
  原書の初版の表記に従った。
  第二版では、この語は別の綴りに改められている。
```

`@note` と `[note 名前]` は、次の規則に従う。

- `@note 名前` の本体が注の本文である。本体の段落の区切りは、ほかのブロックコマンドの本体と同じく、そのファイルの段落の様式に従う。
- 名前は `@label` と同じ字（英小文字、数字、`-`、`_`）の語で書く。名前はファイルごとに閉じ、ラベルとは別の名前の集まりである。
- `[note 名前]` は、同じファイルの `@note 名前` を、`@note` の前でも後でも引ける。一つの `@note` を指せる `[note 名前]` は一つだけである。
- `@note` はブロックを置ける場所ならどこにでも書け、出力に何も置かない。
- 注の番号は `[note 名前]` の位置で振り、本体は `@note` の位置で評価する（その位置までの `@set` の値を読む）。
- `@note` には属性を付けられず、本体の段落にも `@style` を付けられない（[G02013](diagnostics/02.md#g02013)）。本体の段落の `@lang` は書ける。
- 本体に置けるのは段落だけである。段落でないブロックは報告して除く（[G02141](diagnostics/02.md#g02141)）。改ページの仲間も、段落の前の行に続けて書いて同じまとまりにしたもの（「続けて書いたブロックコマンドと本体」の節）を含め、一つごとに報告して除く（[root ADR 0462](adr/0462-breaks-in-command-bodies-and-repeated-commands.md)）。
- 名前の未定義（[G02137](diagnostics/02.md#g02137)）、使われない本文（[G02138](diagnostics/02.md#g02138)）、一つの本文を二つの印から指すこと（[G02139](diagnostics/02.md#g02139)）、名前の重複（[G02140](diagnostics/02.md#g02140)）、名前の数の誤り（[G02142](diagnostics/02.md#g02142)）、名前に使えない字（[G02178](diagnostics/02.md#g02178)）、式で書いた名前（[G02116](diagnostics/02.md#g02116)）、本体のない `@note`（[G02143](diagnostics/02.md#g02143)）はエラーとする。
- `[note 名前: 本文]` のように名前と散文スロットを両方書くと、散文スロットの数の誤り（[G02038](diagnostics/02.md#g02038)）とする。

どちらの書き方でも、注の本文は段落の並びであり、段落の中はインラインの要素に限る。
リストやコードなどの段落でないブロックを注の本文に置くことは扱わない（[docs/roadmap.md](roadmap.md)）。

#### 注のラベルと参照

脚注、傍注、章末の注には、名前付き引数 `label` でラベルを付けられる（[root ADR 0422](adr/0422-references-to-notes.md)）。
ラベルを付けた注は、`[ref-number ...]` で番号を、`[ref-page ...]` で印のあるページを参照できる。
本文に「注 3 を参照」と番号を手で書くと、注を足したときに番号がずれるためである。

```
訳語は初版に従った[note label=first-edition: 原書の初版の表記に従った。]。
（中略）
表記の方針は、注[ref-number first-edition]に書いた。
```

ラベルは、次の規則に従う。

- `label` の値は、`@label` と同じ字（英小文字、数字、`-`、`_`）の語で書く。誤りは [G02026](diagnostics/02.md#g02026) とし、注はラベルのないまま残す。
- `[note 名前]` と `[endnote 名前]` にも `label` を書ける。`@note` と `@endnote` の定義には、ラベルを付けない。
- `@note 名前` と `@endnote 名前` の名前はファイルの中の名前であり、ラベルではない。`[ref-number 名前]` でこの名前を引くと、存在しないラベルへの参照（[G04003](diagnostics/04.md#g04003)）とする。
- 注のラベルは、`@label` のラベルと同じ名前の集まりに入る。重複は、ブロックのラベルの重複と同じく [G04001](diagnostics/04.md#g04001) とする。
- 注は題を持たない。`[ref-title ...]` で注を参照すると、題を持たない要素の参照（[G04006](diagnostics/04.md#g04006)）とする。

`[ref-number ラベル]` の値は、その出力で注の印に振った番号に等しい数（Number）である。
`numbering = "page"` の PDF では、物理ページごとの番号である。
ページを持たない出力では、本の通し番号である。
このとき、[G03259](diagnostics/03.md#g03259) は今までどおり本に一度だけ出し、参照があっても増やさない。
参照には、印の書式を写さない。
`mark-format` の番号の前後の字も、`{n:kanji}` などの番号の表記も写さず、番号はほかの数と同じ表記で組む。
書き手が、参照の前後に「注」などの字を書く。
縦組みでは、ほかの数と同じく `[numbers]` の `vertical` の表記で組む。

`numbering = "page"` の PDF で脚注か傍注を参照する `[ref-number]` は、番号の幅を予約する。
予約の幅は、参照の箇所の実効のスタイルと縦横で、前後の字を付けずに 1 からチャネルの注の総数までの番号を測った最大の幅である。
これは、次の「ページごとの注の番号」の印の予約と同じ考え方である。
参照の番号は一つの箱として組み、本文の注の印と同じく、直前の字との間で行を分けず、アキ量のセットの空きを入れない。
番号はページが決まった後で振り直し、箱の幅は変えない。
章末の注（`[endnote]`）のチャネルはページごとの番号を取らないので、その参照は幅を予約しない。
`placement = "chapter-end"` の脚注は脚注のチャネルなので、その参照は幅を予約する。

`[ref-page ラベル]` の値は、注の印のあるページの表記である。
注の印のページは、索引の印と同じく、ページ番号が変わらなくなるまでレイアウトを繰り返して求める（「ラベルと相互参照」の節）。
ページを持たない出力の `[ref-page ...]` は、ブロックを指すときは題を書き、注を指すときは `[ref-number ...]` と同じ番号を書く。
注は題を持たないので、題の代わりに番号を書く。

注への参照は、注の印へのリンクにする。
PDF では、注の印のある行を行先とする。
HTML と EPUB では、ラベルを付けた注の印の直前に、ラベルを id とする空の `<span>` を置き、参照はそこへの `<a href>` にする。

#### 注の番号

注の番号は、`style.toml` の `[notes]` の `numbering` の範囲ごとに 1 から振る（[golem-driver ADR 0018](golem-driver/adr/0018-footnote-marks-and-numbers.md)）。
既定の範囲はマニフェストの章であり、章を複数のファイルに分けても、章の途中で番号は 1 に戻らない。
ほかに、ファイルごと（`"file"`）と、本の全体の通し番号（`"book"`）と、PDF のページごと（`"page"`）を選べる。

番号は、文書の組み立て（S1）で決まる。
番号を振る範囲が、本の構成に依存するためである。
ファイル内評価（S0）もファイルごとに番号を振るが、これは `golem check` と LSP だけが使う仮の番号である。
PDF、HTML、EPUB、プレーンテキストは、S1 で振り直した同じ番号を使う。
ただし、`"page"` の PDF は、次の「ページごとの注の番号」の規則で番号を振り直す。

#### ページごとの注の番号

`numbering = "page"` の PDF は、注の番号をページが決まった後で振る（[ADR 0383](adr/0383-page-local-note-numbers.md)）。
番号の字の幅が行の組みを変え、行の組みが改ページを変えるので、先に印の幅を予約し、番号はその幅の中で描く。
そのため、番号を振った後に組み直しも改ページもしない。

番号は、脚注（`[note]`）のチャネルと傍注（`[sidenote]`）のチャネルで別に数える（「チャネル」の節）。
本の中のそのチャネルの注の数を N とする。
S1 は、`"page"` の注に、本の全体の通し番号（`"book"` と同じ番号）を仮に振る。
そのため、N は、チャネルの仮の番号の最大値である。

印の幅の予約は、次のとおりである。

- 本文の印は、1 から N までの番号の印を、実際の文字スタイル、大きさ、縦横、書式で測り、その最大の幅を予約する。`mark-format` の表記で表せない番号は、表せない番号の印と同じく算用数字で書いた印として測る。印の文字スタイルと大きさは、本文の印の規則（`mark-style`、印の位置の文字）で決まる。
- 予約は印ごとに求める。予約を分けるのは、印の実効のスタイル（文字スタイルを当てた結果の書体、大きさ、トラッキングなど）、縦組みか横組みか、番号の前後の文字（`mark-format` の差し込みの前と後）である。
- 脚注の本文の先頭の印と、傍注の本文の先頭の番号も、同じ規則で予約する。この印は、`body-mark-style` の文字スタイルを当てた一つの箱として組み、注の本文の基準線に置く。`body-mark-style` がなければ、注の本文の文字のまま組む。印の中では行を分けず、アキ量のセットの空きを入れない。
- 章末の注（`placement = "chapter-end"`）の一覧の印も、注の本文の先頭の印と同じく予約する。一覧では、ページの違う注が同じ番号を持ちうる。番号が重なる場合の警告は、後述の [G07132](diagnostics/07.md#g07132) の規則に従う。
- 注のない本は、何も予約しない。
- 章末の注（`[endnote]`）のチャネルは、ページごとの番号を取らず、印の幅も予約しない（「章末の注（`[endnote]`）」の節）。

改ページが決まった後、PDF の各物理ページ（ノンブルではなく、白ページを含めて PDF に並ぶページ）で、チャネルごとに、そのページに印を置いた注を原稿の順に 1 から番号を振る。
印を置いたページは、本文、見出し、表、表とコードブロックのキャプション、図版のキャプションの行のうち、その印を最初に置いたページである。
表の見出しの行を後のページに繰り返しても、その行の印の番号は最初のページのものである。
注の本文の先頭の印は、本文の印と同じ番号を取る。
番号の印は予約した幅の箱の行の始まりの側に寄せて描き、短い番号の後ろには予約した幅との差が空く。

`mark-format` の表記で表せない番号の [G07102](diagnostics/07.md#g07102) は、PDF ではページごとの番号で調べる。
仮の番号は、表記で表せなくても誤りにしない。
ただし、HTML、EPUB、プレーンテキストのいずれかをターゲットに含むビルドは、仮の番号も調べる。

HTML、EPUB、プレーンテキストは、固定したページを持たないので、ページごとの番号を振れない。
これらの出力では、[G03259](diagnostics/03.md#g03259) の警告を出し、S1 の仮の番号（本の全体の通し番号）で注を組む。
警告は注か傍注がある本に一度だけ出し、PDF を同時に作る場合も PDF のページ別番号は変えない（[root ADR 0402](adr/0402-define-page-local-note-fallback-diagnostics.md)）。

PDF の `placement = "chapter-end"` と組み合わせ、同じ章末注一覧の中で番号が重なる場合は、[G07132](diagnostics/07.md#g07132) の警告をその章で一度出す。
位置は最初に番号が重なる注の原稿位置で、PDF はページ別番号のまま生成する。
固定ページを持たない媒体には、この重複番号の警告を出さない。

#### 本文の印

PDF の本文の印（合印）は、`[notes]` の `mark-format` の書式で番号を書いた文字列である。
この文字列を `mark-style` の文字スタイルで組み、前の字に付ける（[golem-driver ADR 0025](golem-driver/adr/0025-note-mark-size-and-format.md)、[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
`[notes]` の印のキーは次のとおりである。

| キー | 型 | 意味 |
| --- | --- | --- |
| `mark-format` | 文字列 | PDF の本文の印と注の本文の先頭の印の書式。数の差し込みをちょうど一つ含む。既定は `"*{n}"` |
| `mark-style` | 文字列 | PDF の本文の印に当てる文字スタイルの名前。既定は組み込みの `note-mark` |
| `body-mark-style` | 文字列 | PDF の注の本文の先頭の印に当てる文字スタイルの名前。既定はなし（注の本文の文字のまま） |
| `mark-shape` | 文字列 | `"flat"` だけを書ける。縦組みの PDF の印の漢数字を平字で組む。既定はなし（平字にしない） |

`mark-format` は、「style.toml」の節の差し込みのある書式の読み方で読む。
数の差し込みは `{n}` か `{n:<表記>}` である。
`{n}` の表記は算用数字（`arabic`）であり、リストの `{n}`（本の数の表記）とは意味が違う（[golem-driver ADR 0025](golem-driver/adr/0025-note-mark-size-and-format.md) が `mark-format` の意味を変えないと決めたので、この食い違いを残す）。
差し込みを含まない書式、二つ以上含む書式、表にない表記の名前、ほかの書式の誤りは G03006 とする。
`mark-shape` に `"flat"` のほかの値を書いた場合も G03006 とする。
`{{` は誤りであり、文字の `{` は `\{` と書く。

```toml
[character-styles.note-mark]
font = "gothic"
size = "0.65zw"
color = "accent"

[notes]
mark-format = '（{n:kanji}）'
mark-style = "note-mark"
body-mark-style = "strong"
```

`mark-style` と `body-mark-style` の文字スタイルは、ふつうの文字スタイルと同じ規則で、`based-on` をたどった結果のすべてのキーを当てる。
`size` の `zw` は、外側の文字の大きさで数える。
外側の文字は、本文の印では印の位置の文字、注の本文の先頭の印では注の本文の文字である。
文字スタイルの `size` には、印の位置の文字より大きい値も書け、上限で切り詰めない。
二つのキーの名前が `[character-styles]` にない場合は G03013 とする。
`[notes]` は本に一つなので、原稿の `@style-def` の文字スタイルは指せない。

何も書かない本の印は、組み込みの `note-mark` で組んだ `*1` の形である。
既定の `note-mark` の大きさは `0.5zw` なので、印は本文の文字の半分の大きさになる。
二つの印に同じ書体と色を当てたい本は、二つのキーに同じ文字スタイルを書くか、大きさだけを変えた文字スタイルを `based-on` で作る。

印の位置は、文字スタイルの `position` ではなく、この節の規則で決まる。
そのため、本文の印の文字スタイル（`mark-style`、書かなければ `note-mark`）の `based-on` の鎖で、`position` が `"normal"` でない値に解決するときは、エラー（G03125）とする（[ADR 0269](adr/0269-superscript-and-subscript.md)）。
`position` の上げ下げを重ねると、どちらの位置で組むかが決まらないためである。
エラーの位置は、`position` を書いた定義の値である。
組み込みの `note-mark` は、`superscript` を `based-on` にしない。
印に書体の上付きの字形を使いたい本は、印の文字スタイルに `features = ["sups"]` を書く。
一方、注の本文の先頭の印（`body-mark-style`）は、注の本文の行の中で組むので、`position` を書ける。

本文の印の大きさは、`mark-style` が指す文字スタイルの `size` で指定する。
`mark-style` を書かない場合は `[character-styles.note-mark]` の `size` を指定する。

`[notes]` の旧記法 `mark-size` は、`style.toml` を読むときにエラー（[G03253](diagnostics/03.md#g03253)）とし、ビルドを止める（[ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)）。
位置は `mark-size` の値で、メッセージは移す先として印の文字スタイル（`mark-style` の名前、書かなければ `note-mark`）の `size` を示す。
四つの旧記法（`[lists]` の `numbers` の二つ、柱の書式、`mark-size`）のどれかを書いた `style.toml` は、ほかの検査をせずに旧記法のエラーだけを報告する。
そのため、`mark-size` と印の文字スタイルの `size` を両方書いた本も、以前の競合の G03006（[ADR 0214](adr/0214-mark-size-conflict-names-the-style-that-writes-the-size.md)）ではなく G03253 だけを出す。

印の中の字は、ふつうの文字と同じく、文字スタイルのカーニング、トラッキング、プロポーショナルメトリクスで送る。
印の最後の字の後のトラッキングは足さない。
印は、括弧類を含めて一つの箱とし、中で行を分けず、中にアキ量のセットの空きを入れない（JLReq の 4.2.3）。
印の前では行を分けず、空きも入れない。
印の後ろには、印がないときに前の字と次の字のあいだに入る空きが入る。
色、合成の太字と斜体、`code` の `background` と `padding` も、ふつうの文字スタイルと同じ仕組みで描く。

横組みでは、印の字面の枠の上端を、本文の字面の枠の上端にそろえる。
そのために、本文の書体の字面の枠の中心 `c_t` と、印の書体の字面の枠の中心 `c_m` を別々に求める。
本文の文字の大きさを `s`、印の大きさを `m` とすると、印の基準線は本文の基準線より `s × (c_t + 1/2) − m × (c_m + 1/2)` 上にある。
二つの書体が同じなら、この値は `(s − m) × (c + 1/2)` になる。
文字スタイルの `baseline-shift` は、この位置からさらに上へずらす。

縦組みでは、印の字を行の方向に並べる（JLReq の 4.2.2 と 4.2.3）。
字の向きは次のとおりであり、リストの印の `{n}` と同じ規則である（印を組む関数はリストの印と共有する）。

- 和文の字（漢数字、仮名、丸数字、括弧類など）は、縦組みの字形で立てる。
- 欧文の字は、横に倒す。
- 表記が `arabic` の番号は、2 字までを縦中横にし、3 字以上は欧文として横に倒す。
- 接頭辞と接尾辞は、ふつうの文字として組む。`（{n}）` の括弧は縦組みの字形に、`1` は縦中横になる。既定の `*{n}` の印は、`*` が欧文として横に倒れ、番号が縦中横になる。

縦組みの印の位置は、行の右端にそろえる（JLReq の 4.2.3 の行の右端にそろえる配置）。
字の列の右端は本文の字面の枠の右端（行の中心線から `s/2` 右）にそろえ、字の列の中心線は行の中心線から `(s − m)/2` 右にある。
箱の行の方向の長さは、印の字を大きさ `m` で縦組みに並べた送りの和（縦中横は `m`）に、トラッキングを足した値である。
縦中横の部品は、印の大きさ `m` の一字分の箱として、本文の縦中横と同じ規則で横に並べ、文字列の中心を字の列の中心線に置く（[golem-driver ADR 0045](golem-driver/adr/0045-draw-tate-chu-yoko-horizontally-in-pdf.md)）。
縦中横の部品の中の字の間には、印の文字スタイルのトラッキングではなく、`[composition.tate-chu-yoko]` の `tracking` を足す（[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md)）。
文字スタイルの `baseline-shift` は、この位置からさらに右へずらす。
`mark-shape = "flat"` を書くと、縦組みの PDF の印の番号のうち、表記が `kanji` か `kanji-digits` の漢数字を平字（上下の外枠を 50% にした漢数字）で組む（JLReq の 4.2.2、[ADR 0381](adr/0381-compressed-note-marks.md)）。
平字の各字の行の方向の送りは、同じ指定で通常の漢数字を組んだ送りの半分であり、sp の単位で切り捨てる。
トラッキングは、平字の字の後にも通常の字と同じだけ足す。
トラッキングを除くと、漢数字 1 字の番号は印の大きさ `m` の半字分、2 字の番号は `m` の全角 1 字分の長さになる。
字形は、PDF のテキストの行列で行の方向にだけ半分に縮めて描き、字の em ボックスの上端を、その字の送りの始まりに置く。
行に直交する方向の寸法（字の幅と、字の列の位置）は変えない。
シェイピングの結果が一つの字形にならない字は、縮めずに、その字の送りの始まりから描く。
番号の前後の文字（`（{n:kanji}）` の括弧など、`mark-format` の差し込みの前と後の文字）は縮めない。
本文の印と、脚注と章の終わりの注の本文の先頭の印の両方に、同じ変換を当てる。
平字にする注の本文の先頭の印は、`body-mark-style` の文字スタイルを当てた一つの箱として組み、注の本文の基準線に置く。
表記が `arabic` の番号（縦中横と横に倒した数字）と、ほかの表記の番号は、平字にしない。
横組みの印、番号の傍注の印（算用数字）、HTML、EPUB、プレーンテキストの印は、`mark-shape` によらず変わらない。

HTML、EPUB、プレーンテキストの印は、PDF の印とは別に決まる。
HTML と EPUB は、本文の参照（`noteref`）と注の一覧の戻りのリンクの文字を、`mark-format` の表記で書く。
接頭辞と接尾辞は書かないので、`mark-format = '（{n:kanji}）'` の 3 番の注は、リンクの文字が `三` になる。
`{n}` は算用数字なので、表記を変えない本の HTML と EPUB は変わらない。
`mark-style` と `body-mark-style` は HTML と EPUB では使わず、印の大きさと書体は CSS とリーダーが決める。
プレーンテキストの印は、`mark-format` によらず、横書きで `*1`、縦書きで `※1` とする（[golem-text ADR 0001](golem-text/adr/0001-plain-text-output.md)）。

番号が書式の表記で表せない注（`note-symbols` の 8 番、`circled` の 51 番など）は、その注の位置でエラー（[G07102](diagnostics/07.md#g07102)）とする。
PDF、HTML、EPUB、プレーンテキストのどれを組んでも報告し、どれも書かない。
`numbering = "page"` で調べる番号は、「ページごとの注の番号」に書く。
記号の連なりが尽きた後に記号を重ねること、算用数字に戻ることはしない。

#### 注の本文と一覧の見出しの段落スタイル

PDF の注の本文と、章末の注の一覧の見出しには、`[notes]` の二つのキーで段落スタイルを当てる（[ADR 0366](adr/0366-note-body-styles.md)）。

| キー | 型 | 意味 |
| --- | --- | --- |
| `body-style` | 文字列 | ページの下の脚注と章末の注の本文に当てる段落スタイルの名前。既定はなし（本文の役割と版面の文字の大きさ） |
| `heading-style` | 文字列 | 章末の注の一覧の見出しに当てる段落スタイルの名前。既定はなし（2 の階層の見出しの役割と大きさ） |

```toml
[paragraph-styles.note]
font = "gothic"
size = "0.8zw"

[notes]
body-style = "note"
heading-style = "note"
```

`body-style` の段落スタイルは、`font` の役割、`size` の大きさ、カーニング、トラッキング、プロポーショナルメトリクス、ベースラインシフト、OpenType の機能、約物の幅、アキ量のセット、行の調整（`line-adjustment`、`shrink-order`、`stretch-order`、`stretch-limit`）を、`based-on` をたどって注の本文に当てる。
章末の注の段落には、`keep-first-lines`、`keep-last-lines`、`keep-all-lines` も当てる。
字下げ、段落の前後と段落のあいだの空き、行揃え、罫線、囲みは当てず、注の本文の組み方は「注の配置」と「ページの下の脚注」の節のとおりである。
キーを書かなければ、注の本文は今までどおり本文の役割と版面の文字の大きさで組み、段落スタイル `body` の書体と大きさ以外のキーを当てる。

`heading-style` の段落スタイルは、`body-style` が注の本文に当てるキーのうち、`keep-first-lines`、`keep-last-lines`、`keep-all-lines` を除くものを、一覧の見出しに当てる。
行取りと、見出しの直後で改ページしない規則は、キーを書いても 2 の階層の見出しのままである。
段落スタイルの `size` は版面の文字の大きさを超えられない（[G03011](diagnostics/03.md#g03011)）ので、見出しを本文より大きく組みたい本は、キーを書かずに `[headings.2]` の `size` を変える。

配置先別の設定では、`[notes.footnote]` の `body-style` を脚注本文に、`[notes.chapter-end]` の `body-style` を章末注本文に当てる（[root ADR 0404](adr/0404-separate-footnote-and-chapter-end-styles.md)）。
章末注一覧の見出しは `[notes.chapter-end]` の `heading-style` で指定する。
配置先の指定を共通の `[notes]` の指定より優先する。
両方を省略した場合は、本文の役割と版面の文字の大きさ、または第 2 階層見出しの既定を使う。
配置先別のキーにも、共通のキーと同じ適用範囲とスタイル参照の検査を用いる。

二つのキーは互いに独立している。
`body-style` だけを書いた本の一覧の見出しは既定のままであり、`heading-style` だけを書いた本の注の本文も既定のままである。
どちらのキーも、本文の印（`mark-style` の文字スタイルで組む）と、傍注の本文（段落スタイル `sidenote` で組む）を変えない。
[ADR 0366](adr/0366-note-body-styles.md) の「注の印には本文の指定を伝えない」は、本文の印についての規則である。
注の本文の先頭の印は注の本文の行の中で組むので、`body-mark-style` を書かなければ、`body-style` の書体と大きさで組む。

二つのキーの名前が、組み込みにも `style.toml` にもない段落スタイルなら、エラー（[G03013](diagnostics/03.md#g03013)）とする。
`[notes]` は本に一つなので、原稿の `@style-def` の段落スタイルは指せない。
ただし、ファイルが `@style-def` で同じ名前の段落スタイルを定義し直した場合は、ページの下の脚注は注のあるファイルの定義で、章末の注の一覧は章の最後のファイルの定義で組む。
HTML、EPUB、プレーンテキストでは二つのキーを使わない。

#### 注の配置

注の配置は、媒体ごとに異なる。
PDF では、ページ下（脚注）か章末（章末注）かを `[notes]` の `placement` で選ぶ（[golem-driver ADR 0026](golem-driver/adr/0026-chapter-end-notes.md)）。

- **PDF**：`placement` で選んだ位置に出す。
- **EPUB**：本文に注への参照を置き、注は EPUB の脚注として章末に出してポップアップで表示させる。
- **HTML**：章末にまとめ、本文の参照と注を相互にリンクする。
- **プレーンテキスト**：章末にまとめる。

章末の注の「章」は、注の番号を振る範囲の章と同じく、マニフェストの章である（`chapters` の配列の一つの項目。入れ子の配列は全体で一つの章）。
マニフェストの章に属さないファイルは、それぞれが一つの章になる。
章末の注の一覧には、章の中のすべての注（本文、見出し、図版のキャプション、表のセル、定義リスト、リストの項目の中の注）を、文書の中の出現の順に並べる。
注のない章には一覧を置かない。
一覧の前には見出しを置き、その文言は、マニフェストの `language` の主の副タグが `ja` なら「注」、そうでなければ（空の言語を含む）「Notes」とする（[ADR 0308](adr/0308-tell-a-japanese-book-by-the-primary-subtag-of-its-language.md)）。
文言を変える設定はない。

PDF の章末の注は、次のように組む。

- 本文の印は脚注と同じく組むが、注の本文をページ下に置かず、区切りの領域も取らない。`[notes.rule]` も使わない。
- 一覧は、章の最後のファイルの最後のブロックの後に置く。そのファイルの末尾に改ページの印（`@page-break` など）が続く場合は、一覧をその印の前に置く。
- 一覧は本文の終わりから続けて組み、前で改ページしない。
- 一覧の見出しは、2 の階層の見出しの役割、大きさ、行取りで組む。`heading-style` を書けば、役割と大きさはその段落スタイルのものになる。番号を付けず、目次、柱の値、見出しの番号の数えには入れない。見出しの直後で改ページしない規則は、ほかの見出しと同じである。
- 注は一つずつ段落として組み、先頭に脚注と同じ印と、ページの下の注と同じ伸び縮みしない四分アキを付ける。書体と大きさは本文の役割と版面の文字の大きさ（`body-style` を書けばその段落スタイルの役割と大きさ）、行長は段の行長とし、二行目以降を字下げせず、注のあいだに空きを入れない。段落は本文の段落と同じ規則でページをまたぐ。
- 二つ以上の段落の注は、一つめの段落を上のとおり組み、二つめ以降の段落を、印を付けずに、同じ書体、大きさ、行長で続けて組む。段落のあいだに空きを入れない。
- 注の本文の中の索引の印は、一覧の行に置かれるので、索引のページ番号は一覧のページになる。

HTML、EPUB、プレーンテキストは、章の最後のファイルの出力の末尾に、章のすべての注をまとめる。
章のほかのファイルの出力には注を置かない。
章末の注（`[endnote]`）の一覧は、どの出力でも、脚注の一覧の後に置く（「章末の注（`[endnote]`）」の節）。
HTML と EPUB の注の一覧は、次のように書く。

- `<section class="notes">` の最初に `<h2>` で見出しを置き、目次とナビゲーション文書には入れない。
- 本文の参照の `href` と、一覧の注から本文の参照へ戻るリンクは、文書をまたぐときは相手の文書への相対のリンクになる。
- id は `note-N` と `noteref-N` とする。`numbering = "file"` で番号が章の中で重なる場合は、章の中のファイルの順番 k（1 から）を入れて `note-k-N` と `noteref-k-N` とする（[G03027](diagnostics/03.md#g03027)）。
- 一覧の注は、EPUB では `<aside epub:type="footnote">`、HTML では `<aside role="doc-footnote">` で書き、本文の段落ごとに `<p>` を置き、本文の参照へ戻るリンクを最初の `<p>` の先頭に置く。一つの段落の注も `<p>` で包む。
- `style.css` は `section.notes aside p` の上下の余白、字下げ、行頭の余白を 0 にし、一つの段落の注の見た目を `<p>` で包む前と同じにする。

プレーンテキストでは、注の並びの前に見出しを一行で置き、空の行で本文と隔てる。
二つ以上の段落の注は、一つめの段落を印の後に書き、二つめ以降の段落をそれぞれ次の行に、印も字下げも付けずに書く。

#### ページの下の脚注

PDF のページの下の注の本文の先頭には、本文の印と同じ書式の印と、四分アキの `[aki]` を付ける（`*1 注の本文`）。
この印は、印の文字列を `body-mark-style` の文字スタイルの中に置いたものとして、注の本文の行の中で組み、上げない。
`body-mark-style` を書かなければ、注の本文の書体と大きさで組む。
縦組みでは、本文の印と同じく、和文の字を縦組みの字形で立て、2 字までの算用数字の番号を縦中横にする。
縦組みでは、印の大きさが本文の文字の大きさを超えると、印が行の外にはみ出す。

印と本文のあいだは、伸び縮みしない四分アキに固定し、そこでは改行しない（[golem-layout ADR 0018](golem-layout/adr/0018-url-line-breaks.md)）。
そのため、本文が改行できない長い語やコードで始まり、一行めに伸びるグルーがない場合、その行は自然な幅のまま行頭に寄せる。

二つ以上の段落の注は、段落を順に行に分けて続けて置き、印と四分アキは最初の段落の先頭にだけ付ける。
二つめ以降の段落は新しい行から印なしで始め、一つめの段落の二行目以降と同じく行の始まりからそろえる。
段落の書体、大きさ、行長、行分割の設定は一つめの段落と同じであり、字下げと段落のあいだの空きは置かない。
原稿で段落の先頭に全角の空白を書けば、それが字下げになる。
注の格子の行の数は、すべての段落の行の数の和である。

PDF のページ下の脚注は、本文とのあいだに区切りの領域を置く。
区切りの領域は格子の行の整数倍であり、`style.toml` に `[notes.rule]` があれば、その領域に区切り線を引く（[golem-driver ADR 0024](golem-driver/adr/0024-rule-spec-and-footnote-separator.md)）。

- 間隔（`space-before`、`space-after`）を書かない場合、区切りの領域は格子の一行で、区切り線をその行の字面の上下（縦組みでは左右）の中央に引く。
- 間隔を書いた場合、区切りの領域の行の数 n を、`max(1, ceil((b + w + a - (p - h)) / p))` で決める。`b` は `space-before`、`w` は `weight`、`a` は `space-after`、`p` は格子の行送り、`h` は格子の字面の高さ（`[page.grid]` の `font-size`）である。区切り線は、脚注の一行目の字面の上端から `a` だけ離して引き、切り上げで余った距離は区切り線の上の間隔に入る。
- n が 2 以上なら、脚注を持つページ（段）の本文の行は n - 1 行少なくなる。行の格子は変わらない。
- 横組みでは版面か段の左端から、縦組みでは上端から、`length` の長さで引く。段組みの版面では、脚注を置いた段ごとに引く。前のページから続く脚注だけを置いたページにも引く。
- HTML、EPUB、プレーンテキストはページ下の脚注を持たないので、区切り線を出力しない。

ページ下の脚注は、改ページと相互に依存する。
脚注の分量がページに入る本文の量を変え、それが改ページを変え、改ページが脚注を置くページを変えるためである。
そのため、レイアウトエンジンでは独立した重い項目として扱う。

PDF のページ下の脚注は、注の印を含む行か見出しと同じページ（段）に置く（[golem-layout ADR 0003](golem-layout/adr/0003-pagination-and-s2.md)、[golem-layout ADR 0013](golem-layout/adr/0013-heading-footnotes.md)）。
行か見出しを置くと注の本文と区切りの領域がページの残りに入らない場合は、その行か見出しを注とともに次のページ（段）に送る。
見出しの直後で改ページしない規則も、見出しの注の本文と、続く見出しと行の注の本文を数え、その段で最初の注なら区切りの領域を一度だけ足して判定する（[golem-layout ADR 0019](golem-layout/adr/0019-keep-with-next-counts-footnotes.md)）。
注の本文を分けて次のページに続けるのは、ページ（段）の先頭に置いても注の本文が収まらない場合に限る。

脚注の本文は、原稿の注の順に並ぶ（[root ADR 0444](adr/0444-keep-footnotes-in-order-while-one-continues.md)）。
分けた注の本文のうち、まだ置いていない部分（続きの注）がある段に `@page-lines` を適用して段の空きが増えたら、その時点で、続きの注を注の順に先にその空きに置く。
格子の配置では、段に本文の行がまだ無ければ一行を本文のために残し、本文の行があれば空きをすべて使う。
自由な配置では、本文の分を残さない。
空きに入りきらない分は、今までどおり次の段に続ける。
格子の配置では、囲み（[root ADR 0271](adr/0271-paragraph-backgrounds-and-borders.md)）の終わりで、囲みの後の格子の行のために取っておいた空きを、囲みの最後の部分が使わずに返したときも、同じく続きの注を先にその空きに置く。
囲みの最後の部分に本文の行が無いとき（コードの行や、脇の行の無い回り込ませる図版で終わるとき）がこれに当たる。
続きの注が残る段には注の本文を置く空きが残らないので、注を持つ行か見出しは、今までの判定で注とともに次の段に送られる。
注を持たない行は、空きに入るなら今までどおり置く。

空の段にも脚注の印を含む行、区切りの領域、脚注本文の最初の一行が一緒に収まらない場合は、脚注を配置できないことをエラーとして報告し、PDF の生成を中止する（[Golem ADR 0353](adr/0353-reject-footnotes-in-too-short-columns.md)）。
`@page-lines` で現在の段だけを短くした場合は、印のある行か見出しと脚注を一緒に次の段へ送り、その段の行数で配置できるかを判定する。
たとえば区切りが一行なら、本文一行と脚注一行を同じ段に置くには三行必要になる。
脚注のない原稿は、一行または二行の段でも通常どおり組む。

### 章末の注（`[endnote]`）

```
この説は広く受け入れられている[endnote: 山田『組版の歴史』、1998 年、42 ページ。]。
```

章末の注（`[endnote]`）は、どの出力でも章の終わりの一覧に出す注である（[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
脚注と別のコマンドにしたのは、説明の注をページの下に、出典の注を章の終わりに、と一冊の中で使い分けられるようにするためである。
`[note]` は `[notes]` の `placement` に従い、`placement = "chapter-end"` の本では、この節の注とは別に、脚注の一覧を章の終わりに置く。
この節で「章末の注」と書くときは、`[endnote]` の注を指す。
置き場所は注のコマンドで決め、注ごとに置き場所を選ぶ引数はない。
`[endnote]` をページの下に置く設定と、本の終わりにまとめる巻末注はない。

本文の書き方は脚注と同じである。
`[endnote: 本文]` の本文は、段落スタイルのない段落一つになる。
二つ以上の段落の注は、ブロックコマンド `@endnote 名前` に本文を書き、本文の位置に `[endnote 名前]` を書く。
`@endnote` と `[endnote 名前]` の規則と diagnostic は、「脚注」の節の `@note` と `[note 名前]` と同じである。
ただし、名前の集まりは脚注と別であり、`[endnote 名前]` は同じファイルの `@endnote 名前` だけを引く。
`[note 名前]` から `@endnote` を、`[endnote 名前]` から `@note` を引くことはできず、名前の未定義（[G02137](diagnostics/02.md#g02137)）と使われない本文（[G02138](diagnostics/02.md#g02138)）になる。
一つのファイルの diagnostic は、脚注のものを先に、章末の注のものを後に出す。

章末の注は、脚注と傍注と別のチャネルであり、番号を別に数える。
番号と印は、`style.toml` の `[endnotes]` で決める。
キーの意味は、`[notes]` の同じ名前のキーと同じである。

| キー | 型 | 既定 |
| --- | --- | --- |
| `numbering` | 文字列 | `"chapter"`。`"file"` と `"book"` も書ける |
| `mark-format` | 文字列 | `"{n}"` |
| `mark-style` | 文字列 | `"note-mark"` |
| `body-mark-style` | 文字列 | なし（注の本文の文字のまま） |
| `mark-shape` | 文字列 | なし（平字にしない） |
| `body-style` | 文字列 | なし（本文の役割と版面の文字の大きさ） |
| `heading-style` | 文字列 | なし（2 の階層の見出しの役割と大きさ） |

`[endnotes]` に書かないキーは、`[notes]` の値を引き継がず、この表の既定を使う。
`mark-format` の既定を脚注の `"*{n}"` と変えたのは、一冊の中で二つを一緒に使うとき、既定のままでも印で見分けられるようにするためである。
`[notes]` の `placement`、`rule`、`[notes.footnote]`、`[notes.chapter-end]` に当たるキーはなく、書けば未知のキーとして G03136 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
`[notes.chapter-end]` は、`placement = "chapter-end"` の本の脚注の一覧にだけ当て、章末の注の一覧には当てない。
値の誤りは `[notes]` と同じく扱う（表にない値は G03006、ない文字スタイルと段落スタイルは G03013）。
本文の印の文字スタイル（`mark-style`）の `position` の規則（G03125）も、`[notes]` と同じである。

`numbering = "page"` は、章末の一覧に物理ページの番号を振る意味がないので、設定の誤り（[G03278](diagnostics/03.md#g03278)）とし、ビルドを止める。
位置は `numbering` の値である。
LSP の補完は、`numbering` の値に `"page"` を出さない。
`numbering = "file"` で、二つ以上のファイルからなる章の二つ以上のファイルに章末の注があれば、ターゲットによらず [G03027](diagnostics/03.md#g03027) の警告を出す。

章末の注の一覧は、`placement = "chapter-end"` の脚注の一覧と同じ規則で組む（「注の配置」の節）。
違いは次のとおりである。

- 一覧は、どの出力でも章の最後のファイルの末尾に置く。章に脚注の一覧もあれば（PDF では `placement = "chapter-end"` のとき、HTML、EPUB、プレーンテキストではいつも）、脚注の一覧を先に、章末の注の一覧を後に置く。章末の注のない章には一覧を置かない。
- 一覧の見出しは、マニフェストの `language` の主の副タグが `ja` なら「後注」、そうでなければ「Endnotes」とする（脚注の一覧の見出しと同じ判定）。文言を変える設定はない。
- PDF の本文の印と一覧の印は、`[endnotes]` の `mark-format`、`mark-style`、`body-mark-style`、`mark-shape` で組む。本文の印は一覧の注へのリンク、一覧の印は本文の印へ戻るリンクである。タグ付き PDF では、本文の印の後に、一覧の段落からなる Note を置く。
- PDF の一覧の本文と見出しには、`[endnotes]` の `body-style` と `heading-style` を当てる。
- HTML と EPUB では、一覧を `<section class="endnotes">` とし、最初に `<h2>` で見出しを置く。本文の参照は、EPUB では `<a epub:type="noteref" class="endnoteref">`、HTML では `<a role="doc-noteref" class="endnoteref">` で、一覧の注は、EPUB では `<aside epub:type="endnote">`、HTML では `<aside role="doc-endnote">` で書く。id は、一覧の側を `endnote-N`、本文の参照の側を `endnoteref-N` とし、`numbering = "file"` で番号が重なる章では `endnote-k-N` と `endnoteref-k-N` とする。リンクの文字は `[endnotes]` の `mark-format` の表記で書く。`style.css` は、章末の注のある本でだけ、`section.endnotes aside p` に `section.notes aside p` と同じ規則を足す。
- プレーンテキストでは、章末の注の一覧を、脚注の一覧の後に空の行を一つ挟んで置く。印は脚注と同じく、横書きで `*1`、縦書きで `※1` とする。

章末の注を一つも書かない本の出力は、`[endnotes]` を書いても変わらない。

プラグインに渡す意味論 IR では、章末の注は `Endnote` であり、CBOR のタグは 26 である（`[26, span, uint64, [+ block]]`）。
ABI のバージョンは [ADR 0052](adr/0052-plugin-abi-version-bump-rule.md) の規則による。
[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md) は版を上げると書くが、9 は v0.1.0-rc4 の後に上げてまだどのリリースにも含まれないので、[ADR 0052](adr/0052-plugin-abi-version-bump-rule.md) の規則により 9 のままとする。

### 傍注

```
Golem は決定性を重視する[sidenote: 同じ入力から同じ出力を得る性質。]。
```

傍注は、本文の脇に置く短い注である。
脚注とは別のコマンドにしたのは、出典は脚注に、用語の補足は傍注に、と一冊の中で使い分けられるようにするためである。
傍注の本文は一つの段落であり、段落の中はインラインの要素に限る。
複数の段落の傍注は扱わない（[docs/roadmap.md](roadmap.md)）。
番号は脚注と別に、脚注と同じ範囲（「脚注」の節）で振る。
`numbering = "page"` では、傍注の番号も PDF のページごとに振る（「脚注」の節の「ページごとの注の番号」）。

PDF では、傍注を版面の外の傍注の領域に置く。
傍注の領域は、`style.toml` の `[sidenotes]` で、置く側の余白に幅（`width`）と版面との間隔（`gap`）を指定して設ける。
`[sidenotes]` には、ほかに、本文側の印（`marker`）と、傍注の領域を置く側（`side`）を書く（[golem-project ADR 0009](golem-project/adr/0009-sidenotes-side-key.md)）。
`side` は `"outside"`（小口[^fore-edge]の側）、`"left"`（物理的な左）、`"right"`（物理的な右）をとり、見開きモードの既定は `"outside"` である。
左右固定モードでは `"left"` または `"right"` を明記し、省略と `"outside"` は G03144 とする（[root ADR 0400](adr/0400-single-page-layout-with-fixed-left-and-right.md)）。

傍注は、本文の組み方を変えない。
本文の版面は字詰めのとおりに組み、傍注は本文の行の長さに影響しない。
傍注がある行だけ本文を短くすると、本文の端がページごとに不ぞろいになるためである。
同じく、傍注は本文のページと行が確定した後に傍注の領域に置き、傍注の量で本文の改ページを変えない。

傍注の縦の位置は、注の印を含む行の高さである。
前の傍注と重なる場合は下へずらし、ページの下端からはみ出す場合は、同じページの前の傍注を順序を保ったまま上の空きへ詰め直す。
それでも収まらない場合は、収まらない傍注を示すコンパイルエラーとする。
傍注はページをまたがない。
次のページに続くと、どの行の注かが分からなくなるためである。

傍注は横組みに限る。
縦組みの書籍の傍注は配置の慣習が横組みと異なり、それを決める材料がまだないためである（縦組みの傍注の予定は [docs/roadmap.md](roadmap.md)）。
縦組みで傍注を使った場合はコンパイルエラー（G07032）とする。
段落の外の傍注（図版のキャプション、脚注の本文の中のものなど）も、傍注一つにつき一つ報告する（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。

PDF では、さらに次の二つをコンパイルエラーとする（[golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)）。

- `[sidenotes]` のない横組みの版面で傍注を使った場合（G07034）。傍注の領域がないのに傍注を黙って捨てたり、脚注に振り替えたりしないためである。
- 脚注の本文と図版のキャプションの中に傍注を置いた場合（G07035）。これらの行は本文の流れの外に置かれるので、傍注を置く高さを決める行がない。

PDF の傍注の本文は、段落スタイル `sidenote` の `font` の役割の書体と `size` の大きさで組み、省略すれば本文の役割と版面の文字の大きさで組む（[golem-driver ADR 0011](golem-driver/adr/0011-sidenote-font.md)）。
`sidenote` の字下げが傍注の領域の幅を使い切るとき、つまり行の使える幅が 1 字分に満たなくなるときは、G07128 とする（[ADR 0389](adr/0389-diagnose-caption-and-sidenote-indents-that-leave-no-width.md)、「組み込みの段落スタイル」の節）。
G07128 は dev では警告、prod ではエラーで、レイアウトを止めない。
傍注の行送りは本文の行送りを文字の大きさの比で縮めた値とし、傍注どうしの間には本文の行送りの半分を空ける。

本文側の印は、番号、記号（※）、なしから `style.toml` で選ぶ。
番号の印（`marker = "number"`）は、脚注の印と同じく `[notes]` の `mark-style` の文字スタイルで番号だけを組む（[golem-driver ADR 0018](golem-driver/adr/0018-footnote-marks-and-numbers.md)、[golem-driver ADR 0025](golem-driver/adr/0025-note-mark-size-and-format.md)、[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。
ただし、番号の印は `mark-format` の書式も表記も使わず、算用数字で書く。
「※」は、`[sidenotes]` の `marker-style` に書いた文字スタイルで組み、省略すれば印を置いた位置の見た目のまま組む（[Golem ADR 0371](adr/0371-sidenote-marker-style.md)）。
`marker-style` は本文の中の「※」にだけ当たり、傍注の本文とその先頭の「※」は段落スタイル `sidenote` の見た目のまま組む。
PDF は文字スタイルを当てた後の幅で「※」を測るので、`marker-style` を変えると本文の折り返しが変わる場合がある。
番号の印と印なしには、`marker-style` は当たらない。
PDF のほかの媒体は「※」を使わないので、`marker-style` は PDF でだけ意味を持つ。
印なしは、行の位置で本文と対応させる方式であり、PDF でだけ意味を持つ。
傍注の本文の先頭には、本文側の印と同じ番号か「※」を付け、印なしでは何も付けない。

PDF のほかの媒体では、傍注に番号を付け、次の位置に置く。

- **HTML**：画面が広ければ余白に、狭ければ段落の直後に置く。
- **EPUB**：段落の直後に置く。
- **プレーンテキスト**：段落の直後に置く。

段落のほかの要素に置いた傍注の本文は、次の位置に置く。

- 見出し、定理の段落、表、コードブロック、図版では、その要素の直後に置く。見出しの題を写した目次には、印だけを写し、本文を置かない。
- リストの項目では、項目の中の、印のある段落の直後に置く。
- 定義リストの用語では、プレーンテキストは用語の直後に、HTML と EPUB はその用語の最初の説明（`dd`）の先頭に置く。HTML では `dl` と `dt` の中に `aside` を置けないためである。
- 脚注と章末の注の本文では、注の一覧の中の、印のある段落の直後に置く。傍注の本文の中の傍注は、外側の傍注の直後に置く。

Markdown では、傍注を置いた要素によらず、定義をファイルの末尾に置く（「Markdown の出力」の節の表）。

### 索引

```
[index reading=くみはん: 組版]
[index reading=くみはん sub=和文組版 sub-reading=わぶんくみはん: 組版]
```

索引の印は、出現位置に何も出さず、語と出現位置をチャネルに送る。
日本語の索引は読みの順に並べるので、読みは必須とし、欠けていればエラーとする。
階層は主項目と副項目の二段までとし、副項目の語と読みを `sub` と `sub-reading` に書く（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)、三段以上の階層の予定は [docs/roadmap.md](roadmap.md)）。
`sub` と `sub-reading` は両方を書くか両方を書かず、片方だけなら G02042 とする。
索引は `/` の字でスロットも引数も分けない。
語と `sub` に書ける式と、項目の見た目は、次の「[語の式](#語の式)」に書く。
索引の語、読み、参照先では、`/` は文字の一つである（[root ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md)）。
語を `a/b` と書いても `a\/b` と書いても、同じ一段の項目になる。
`golem migrate` の規則 `index-escape-0544` は、組み込みの索引の語の `\/` を `/` に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。
旧記法で段を区切った原稿は、`golem migrate --rule index-levels-0511` で名前付きの指定へ変換する。
この規則は、`index-escape-0544` か、root [ADR 0544](adr/0544-retire-index-slash-migration-diagnostics-at-v1.md) の実装から root [ADR 0657](adr/0657-migrate-notation-with-named-rules.md) の実装までの `golem fmt` を通した原稿には使えない（「[migrate](#migrate)」の節）。
開発用ビルドはこの実装を含む時点で切り替わり、配布物は v1.0.0 から切り替わる（[root ADR 0573](adr/0573-switch-style-and-index-syntax-on-main-before-v1.md)）。
並べ替えの規則は処理系が固定で持ち、JIS X 4061（日本語文字列照合順番）を基礎とする。

索引の一覧は `@index` の位置に出し、その中身は媒体ごとに異なる。

- **PDF**：ページ番号を出す。
- **HTML と EPUB**：出現位置へのリンクを出す。見出しを入れる本では、見出しごとに `<p class="index-heading">あ</p>` とその見出しの項目の `<ul>` を出し、見出しを入れない本では一つの `<ul>` を出す。リンクの番号は、項目の出現位置を 1 から数えたものである。範囲は、始めの印へのリンクと終わりの印へのリンクを `–` でつなぐ。HTML にはページがないので、範囲の中の一つのページの印もそのまま出す。参照は、PDF と同じ文言をリンクにせずに出す（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
- **プレーンテキスト**：索引を出力しない。

`@index` と `@bibliography` は、文書にいくつでも置ける（[golem-doc ADR 0008](golem-doc/adr/0008-multiple-index-and-bibliography.md)）。
同じ種類の一覧が二つ以上あれば、それぞれの一覧には文書の一部分の項目だけが載る。
どの項目がどの一覧に載るかは、次の規則で決まる。

- 文書の順は、マニフェストの章の順と、ファイルの中のブロックの順（箇条書きや図版のキャプションの中のブロックを含む前順）である。
- 項目（索引の印、引用の印）は、その項目より後にある最初の同じ種類の一覧に載る。最後の一覧より後の項目は、最後の一覧に載る。
- 脚注、傍注、図版のキャプション、表のセルの中の項目は、それを含むブロックの位置にあるものとする。
- 一覧が一つなら、置いた位置によらず、文書のすべての項目がその一覧に載る。
- 章の末尾ごとに `@bibliography` を置けば、章ごとの参考文献になる。
- 索引の一覧は、その範囲の印だけで項目を作る。並べ替えとページ番号の規則は一覧が一つのときと同じである。PDF の印のページの収束の判定（G07021）は、すべての一覧の印を合わせて行う。

#### 語の式

索引の語と `sub` には、本文と同じインラインを書ける（[root ADR 0789](adr/0789-read-inline-markup-in-index-terms.md)）。

```
[index reading=えすえむ: [upright: SM]]
[index reading=みせ sub="[upright: SM]の店" sub-reading=えすえむのみせ: 店]
```

本文でない文字は、次の三つからなる一つの決まりで読む。

1. 原稿（`.gm`）に直に書き、読み手の目に触れる文字は、本文と同じ規則で読む。
2. 原稿の外のデータ（CSL-JSON、CSV、TSV、`manifest.toml`、`style.toml`）の文字は、字のまま読む。CSL-JSON の項目の `custom.golem` だけは式として読む（[root ADR 0790](adr/0790-write-bibliography-markup-in-csl-custom.md)、「書誌の欄の式」の節）。
3. 文字だけが要る所（並べ替え、照合、しおり、メタデータ、プレーンテキスト）では、式を `inlineText` で字にする。`inlineText` は golem-assemble の `Golem.Assemble.Plain` にあり、数の字を渡されて字にする golem-doc の `inlineTextWith` を使う。

索引では、語、`sub`、`see`、`see-sub` が一つめ、読みが三つめに当たる。
`sub`、`see`、`see-sub` の値は、次のとおりに読む。

- 引用符で囲んだ値と、引用符の無い語は、`tikz` の `caption` と同じ規則で読む。値の中の `\"` は `"` の一字になり、空白は書いたとおりに保つ。
- `sub=[upright: SM]` のように直に書いたコマンドは、そのインラインになる。
- `[= …]` で計算した文字列と、`**[式]` で渡した文字列は、字のまま使う。

`index` を `@import` やプラグインで上書きしたファイルでは、上書きしたコマンドが値を書いたままの文字列で受け取る。
`tikz` の `caption` の文字列の中の索引の印では、`\` を含む値は字のまま使う。

語と `sub` には、脚注、傍注、章末注、索引の印、引用、相互参照、チャネル項目、改行を、どの深さにも書けない（G02041。原稿に書いた `[br]` は、セルの外の `[br]` と同じ G02186 とする）。
プラグインと Emet の関数が作った語は、`Golem.Doc.Validate` が同じ検査をする。
字にすると空になる語は、空の語と同じ G02163 とする。
正規表現スタイルは、索引の語に当てない。

項目の同一は、語の字（`inlineText`）と読みの組で決める。
項目は、文書の順で最初の、式のある印の語で組む。
副項目を持つ印では、主項目と副項目の語を合わせて一つの語とみなす。
式のある印が無ければ、字のまま組む。
同じ項目に、原稿の位置を除いて異なる式が二つ以上あれば、最初の式と食い違う最初の印に警告 G04106 を、項目ごとに一つ出す。

#### 範囲と参照

```
[index reading=くみはん range=begin: 組版]
[index reading=くみはん range=end: 組版]
[index reading=たいぷせってぃんぐ see=組版: タイプセッティング]
[index reading=わぶんくみはん see=組版 see-sub=和文組版: 和文組版]
```

参照先の主項目の語は `see` に、副項目の語は `see-sub` に書く（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。
値は字にして参照先の項目の語の字と照合し、表示には参照先の項目の見た目を使う（[root ADR 0789](adr/0789-read-inline-markup-in-index-terms.md)）。
`see-sub` だけを書くか、参照先の語が空か、語に書けないものを含めば G02146 とする。

索引の印は、一つのページの印、範囲の始め（`range=begin`）と終わり（`range=end`）の印、ほかの項目への参照（`see`）の印のどれかである（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。
IR の `IndexEntry` は、段ごとのインライン `ieTerms`（CBOR のタグ 14 の `terms: [1*2 inlines]`）、読み `ieReadings`、印の種類 `ieKind` を持つ（`IndexPoint`、`IndexRangeBegin`、`IndexRangeEnd`、`IndexSee`）。
参照の種類は、自動（`SeeAuto`）、を見よ（`SeeOnly`）、をも見よ（`SeeAlso`）の三つである。
記法が作るのは自動だけであり、ほかの二つはプラグインと Emet の関数が作れる。
範囲と参照は、次の規則に従う。

- 範囲の始めと終わりは、語と読みの組が等しく、同じ一覧に載る印どうしで対にする。文書の順にたどり、終わりの印を、まだ閉じていない最も近い始めの印と対にする。対のない始めの印は G04103、対のない終わりの印は G04104 とする。範囲が二つの `@index` の一覧の境をまたぐと、この二つのコードになる。`@index` のない本の印も、本の全体で対にして検査する。
- 参照の印は、項目のページを作らない。項目を作り、参照を足すだけである。印の位置は、どの一覧に載るかだけを決める。
- 参照先の語が、同じ一覧のどの項目の語とも一致しなければ G04101 とする。読みは比べない。副項目だけを持つ主項目も、一覧に行が出るので項目に数える。
- 自動の参照は、項目がページ（一つのページの印か範囲）を持たなければ「を見よ」、持てば「をも見よ」になる。
- ページを持たない項目どうしの「を見よ」の参照が輪になる（自分自身を指す場合を含む）と、G04102 とする。副項目を持つ主項目は輪に数えない。輪ごとに一つ出し、位置は輪の参照を書いた印のうち文書の順で最初の印である。
- 範囲の始めと終わりの印も、一つのページの印と同じく印からページへの表に入り、G07021 の判定に入る。

#### 見出し

索引の項目は、主項目の読みの最初の字の照合の一次のキーで決まる見出しの下に並ぶ（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。

| 一次のキーの種類 | 見出し |
| --- | --- |
| 記号と数字 | `記号と数字` |
| ラテン文字 | その字の大文字（`A` から `Z`） |
| 仮名 | 清音の平仮名の行の頭（`あ`、`か`、`さ`、`た`、`な`、`は`、`ま`、`や`、`ら`、`わ`） |
| U+4E00 以上の字 | `その他` |

仮名の行は、濁点、半濁点、小書きを除き、片仮名を平仮名にした字で決める。
`わ` の行は、わ、ゐ、ゑ、を、んを含む。
全角のラテン文字や半角の片仮名で書いた読みは、一次のキーの種類が U+4E00 以上の字と同じになり、見出しは `その他` になる。

見出しは一次のキーの単調な関数なので、見出しの等しい項目は照合の順で隣り合う。
項目のない見出しは出さない。
見出しを入れるかどうかは、`style.toml` の `[index]` の `section-headings`（既定は `true`）で決める。
文書の組み立ては見出しを入れない本でも見出しを計算し、出力が見出しの行を出さない。

#### PDF の索引

PDF の索引は、一つの項目を一つの段落として、本文と同じ書体と方向で組む（[golem-driver ADR 0007](golem-driver/adr/0007-pdf-index-and-bibliography.md)）。

- 見出しを入れる本では、各見出しを一つの段落として項目の行の前に置く。見出しの文字は組み込みの文字スタイル `strong` で組み、最初の見出しのほかは、前に索引の行の格子の一行分のアキを取る。見出しの段落は、次の段落と離さない指定（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）で、続く最初の項目の行と同じ段に置く。見出しの段落の構造のタグは、項目の行と同じ `P` である。
- 主項目の行は、語、全角の空白、ページ番号の列、参照から成る。
- 副項目は、主項目の行の直後に、全角の空白一つで字下げした行として出す。同じ主項目の副項目が続く場合、主項目の行は一度だけ出し、主項目そのものの印がなければページ番号のない主項目の行を出す。
- ページ番号は印のページのページラベルである（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）。ページは、ページラベルの番号ではなく通し番号（PDF のページの位置）で比べる。前付けの `iii` と本文の `3` が同じ番号を持つからである。
- 一つのページの印はそのページ、範囲は始めの印のページから終わりの印のページまでのページを覆う。項目の印が覆うページの集まりを、続くページの最も長い並びに分け、二ページ以上の並びは最初のページから最後のページまでの範囲として、一ページの並びはそのページとして、始めのページの順に出す（[docs/adr/0265](adr/0265-index-cross-references-page-ranges-and-section-headings.md)）。ページ p と p + 1 は、p + 1 がノンブルのセクション（[ADR 0260](adr/0260-front-matter-folios-and-page-labels.md)）の最初のページなら、別の並びになる。前付けの最後のページ `xii` と本文の最初のページ `1` は、続くページでも `xii, 1` と組む。書いた範囲と、続くページの印からできた範囲は、出力で区別しない。
- 範囲の両端はページラベルで書き、あいだに横組みでは `–`（U+2013）、縦組みでは `〜`（U+301C）を置く。ページ番号と範囲の区切りは、横組みでは `, `、縦組みでは `、` とする。
- 範囲の終わりの印のページが始めの印のページより前にあれば G07118、始めと終わりがノンブルの別のセクションにあれば G07119 とし、PDF を書かない。位置は範囲の始めの印である。
- 参照は、ページの列の後（ページがなければ語の後）に括弧に入れて置く。を見よの括弧（`（組版を見よ）`）を先に、をも見よの括弧（`（印刷をも見よ）`）を後に置く。参照先が二つ以上なら `、` で区切って一つの括弧に入れ、参照先の項目の照合の順に一度ずつ並べる。二段の参照先は段を `：` でつなぐ（`（組版：和文組版を見よ）`）。括弧と文言は、縦組みでも同じ字を使う。
- 表記を決めていないページラベルは数として扱うので、縦組みでは `[numbers]` の `vertical` の表記（既定では漢数字）になる。表記を決めたページラベルは、その表記で書いた文字列になる。チャネルの一覧のページ番号も同じ規則である。
- 印のページは、印を含む行が置かれたページとする。ページの下の脚注と傍注の本文の中の印は、その注の印を含む本文の行のページ、章末の注（`placement = "chapter-end"`）の本文の中の印は、注の一覧のその注の行のページ、図版のキャプションの中の印は図版を置いたページとする。
- 印のページは、ページ番号への参照と同じくレイアウトを繰り返して収束させ、上限の回数までに収束しなければ G07021 とする。G07021 は、ページの変わり続けたラベルと索引の語を並べ、最初のものの位置（ラベルを付けたブロックか索引の印）を指す（[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)）。
- 繰り返しの二周め以降は、前の周と同じ位置にあって値の等しい単位のうち、`[ref-page]` を含まないものを組み直さず、前の周の組版を使う（[ADR 0251](adr/0251-reuse-the-compositions-of-unchanged-units-between-fixpoint-rounds.md)）。`[ref-page]` を含む単位と、索引の行のように前の周と値の異なる単位は毎周組み直す。単位の数か、リストの印の幅が前の周と異なる周は、すべての単位を組み直す（[ADR 0256](adr/0256-record-what-the-implementations-of-adr-0251-and-0252-decided.md)）。保持するのは直前の一周の組版だけである。使い回した組版は組み直した組版と同じなので、PDF のバイト列と diagnostics は変わらない。
- 格子の本組では、設定と本文の流れが前の周と等しければ、前の周のページ割り付けを使う。流れの一部が変わったときは、先頭から続けて一致した改ページ探索の区間を再利用し、残りの区間を探索して現在の本文を配置する。自由配置、回り込み枠、ゲラのディスクキャッシュを使うときは、元の経路で割り付ける。どの経路でも、現在の周の組版データを描画と diagnostics に使う（[root ADR 0822](adr/0822-reuse-grid-pagination-between-s2-rounds.md)）。

`style.toml` の `[index]` の `columns` が版面の段数と異なる場合、PDF は `@index` の位置で段数を切り替える（[docs/adr/0025](adr/0025-index-columns.md)）。
`@columns` で段組みを切り替えた本では、版面の段数の代わりに `@index` の位置の今の段組みの段数と比べ、次の規則の「版面」を今の段組みと読み替える（[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md)、「原稿の途中の段組みの切り替え」の節）。
段の行長の決め方は「style.toml」の節に書く。
切り替えは次のように行う。

- 版面が一段組みなら、`@index` の前の内容が置かれた行の後から、そのページの残りの行を `columns` の段に分ける。`# 索引` のような見出しは一段の行長のまま、索引の段の上に置かれる。ページに脚注があれば、脚注が占める行をページの下から除いた残りを分ける。残りの行がなければ、次のページの最初から分ける。`@page-lines` は印の位置の段の行の数だけを変えるので（[docs/adr/0030](adr/0030-manual-page-break-control.md)）、その段で増やした行は残りの行に数えず、索引の段の行の数は版面の行の数のままとする。切り替えのページでは、どの索引の段も、行の番号が min(版面の行数, 切り替える前の段の行数 − 脚注の行数) より小さい行だけを使う（[root ADR 0441](adr/0441-index-columns-on-a-page-with-adjusted-lines.md)）。切り替える前の段の行数は `@page-lines` で変えた後の行数、脚注の行数は区切りを含む行数である。そのため、行数を減らしたページでは索引が脚注の区切りの前で終わり、行数を増やしたページでは版面の終わりまで使う。同じページで切り替えるかも、この終わりから使った行数を引いた残りが正かで決める。自由な配置でも、行の数の代わりに行の進む方向の長さで、同じ終わりと判定を使う。
- 版面が一段組みで、`@index` の前のブロックと索引の最初の項目（または索引の中の見出し）の間に空きがあれば、「原稿の途中の段組みの切り替え」の節の境の空きの規則で、切り替えの前にその空きを取る（[root ADR 0819](adr/0819-keep-spaces-before-a-column-switch.md)）。見出しの直後の `@index` には、間に `@blank-line` が無ければ空きが無いので、索引の段は見出しのすぐ後の行から始まる。
- 版面が二段以上なら、今のページを閉じ、次のページの最初から索引の段で組む。今のページの残りの段は空のまま残す。
- 次のページからは、ページの全体の行を索引の段に分ける。縦組みでは段は上から下に並ぶ。
- 索引の最後の項目の後はページを閉じ、次の内容を次のページから `@index` の前の段組み（`@columns` を書かない本では版面の段組み）で組む。本の最後が索引なら、白ページは作らない。
- `[composition]` の `balance-columns` が `true`（既定）のとき、二段以上の索引の最後のページと、索引の前の二段以上の本文の最後のページの段の高さをそろえる（[root ADR 0654](adr/0654-balance-column-heights-before-page-breaks.md)）。柱とノンブルは、切り替えによらずページに一度だけ描く。
- HTML と EPUB には索引の段組みを出力しない。

### 引用と参考文献

書誌データは CSL-JSON 形式のファイルに置き、マニフェストで宣言する。
CSL-JSON は、文献管理ソフトが書き出せる標準の形式である。

本文では `[cite knuth1981]` のように、書誌データのキーで引用する（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。

```
[cite knuth1981]
[cite knuth1981 lamport1994 goossens1993]
[cite knuth1981 page=5]
[cite knuth1981 page=5...7]
[cite knuth1981 page=xii]
```

`[cite]` の引数は、次の規則で読む。

- 位置引数のすべてを、書いた順に書誌データのキーとして読む。キーは名前か文字列で書き、`[= ...]` の値が文字列でもよい。`*[式]` で配列を展開してもよい。
- `page` は引用した文献の頁である。値は 0 以上の整数（`page=5`）、0 以上の端を持つ範囲（`page=5...7`）、空でない文字列（`page=xii`、`page="5f."`）のいずれかである。
- `page` は、キーが一つの引用にだけ書ける。文献ごとに頁が要るときは、`[cites: [cite a page=5]|[cite b page=7]]` で一つの印にまとめられる。
- 散文スロットは取らない（[G02038](diagnostics/02.md#g02038)）。
- 書誌データにないキー（[G02021](diagnostics/02.md#g02021)）、一つの引用に二度書いたキー（[G02147](diagnostics/02.md#g02147)）、頁として読めない `page`（[G02148](diagnostics/02.md#g02148)）、負の数と整数でない数の `page`（[G02103](diagnostics/02.md#g02103)、[G02104](diagnostics/02.md#g02104)）、キーが二つ以上の引用の `page`（[G02149](diagnostics/02.md#g02149)）、キーとして読めない位置引数（[G02150](diagnostics/02.md#g02150)）、キーのない `[cite]`（[G02151](diagnostics/02.md#g02151)）はエラーとする。一つの `[cite]` に原因が二つ以上あれば、それぞれを書いた順に報告し、引用を作らない。

`[cites: …]` は、スロットごとの単一キーの `cite` を一つの引用にまとめる（[root ADR 0385](adr/0385-bibliography-and-citation-styles.md)、[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
引数は取らず、各スロットの前後の空白は無視する。
スロットのない呼び出しや、単一キーの `cite` が一つでないスロットは G02038 とする。
キーが重複したときは、二度目以降のキーの位置で G02147 とする。
子の `cite` のエラーと重複するキーは、書いた順に報告する。
G02289 以外のエラーが一つでもあれば、外側の引用を作らない。
`form` の値が不正な G02289 では、通常の引用として一件を残すが、ビルドはエラーで止まる。

引用された文献だけがチャネルに送られ、`@bibliography` の位置に一覧として出る。

意味論 IR の引用は、引用の一件（`CiteItem`）の一つ以上の列である。
一件は、キー、位置（`Locator`、CSL 1.0.2 の 26 の種類のどれかと、数、範囲、文字列のどれかの値）、前置き、後置きを持つ。
`form=year` の一件は `CiteYearItem` として保ち、通常の `CiteItem` の構築と区別する（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
記法も、26 種類の位置と文字列の前置きと後置きを作る（[root ADR 0385](adr/0385-bibliography-and-citation-styles.md)）。
`page` 以外の位置を展開するときは、選んだ宣言に対応するラベルを要する。
前置きと後置きは、索引の `sub` と同じ規則で本文のインラインとして読む（[root ADR 0790](adr/0790-write-bibliography-markup-in-csl-custom.md)、[root ADR 0789](adr/0789-read-inline-markup-in-index-terms.md)）。
値の頭と末尾の空白は保つ。
`[= …]` で計算した文字列は、字のまま使う。
脚注、傍注、章末注、索引の印、引用、相互参照、チャネル項目、改行を含む値と、数などの値は、G02299 とする。
プラグインと Emet の関数の出力の検査（`Golem.Doc.Validate`）も、これらの位置と、同じ範囲のインラインの前置きと後置きを許し、書けないインラインを含むものを不正とする（G06009、E06104）。
検査は、このほかに、一件もない引用、同じキーの二件、空の文字列の位置、負の数と逆向きの範囲を不正とする。

#### 引用の印

スタイルを指定しないときの引用の印は、PDF も HTML も番号（`[1]`、`[1–3]`、`[1, p. 5]`）で組み、次の書式（番号の書式）に従う。
書式の規則は golem-doc の `Golem.Doc.Citation.citationPieces` に一つだけ置き、PDF、HTML、EPUB、プレーンテキストが同じ片を使う。
片は、番号（`CiteNumber`）、指定した表記の番号と参照先（`CiteReference`）、文字列（`CiteText`）、字とそれを組むインライン（`CiteInlines`、[root ADR 0790](adr/0790-write-bibliography-markup-in-csl-custom.md)）、位置の文言と値の組（`CiteLocator`、`"pp."` と `"5–7"`）である（[docs/adr/0277](adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)）。
PDF とプレーンテキストの文字列は、組の文言と値を U+0020 でつなぐ。

1. 位置を持つ件が一つもなければ、番号を昇順に並べ、三つ以上連続する番号を `a–b`（U+2013 EN DASH）にまとめ、残りを `, ` で区切る。`[1, 2]`、`[1–3]`、`[1, 3–5, 7]` になる。
2. 位置を持つ件があれば、件を書いた順に並べ、`; ` で区切る。位置は番号の後に `, ` をはさんで置く。`[cites: [cite a page=5]|[cite b page=7]]` は `[1, p. 5; 2, p. 7]` のように組む。
3. `page` の位置は、数と文字列を `p. 5`、`p. xii`、範囲を `pp. 5–7` と組む。両端の等しい範囲は `p. 5` と組む。
4. 番号を引けない件は、PDF ではキーを組み（1 では番号の後に書いた順で並べる）、HTML とプレーンテキストでは印の全体を出さない。

縦組みでも同じ文字列を組み、番号と `p.` は算用数字とラテン文字のまま組む。
連続する引用の印（`[cite a][cite b]`）は一つにまとめず、`[1][2]` と組む。

印の中で行を分けてよい位置は、媒体ごとに異なる。
PDF では、頁の文言と値のあいだで行を分けない（[docs/adr/0277](adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)、「行分割」の節）。
印のほかの位置は、地の文の規則で分けうるので、`[1,` と `4]` や、`[1–` と `3]` のように印が二行に分かれることはある。
印の全体を一行に置きたいときは、`[style no-break: [cite …]]` と書く。
HTML と EPUB では、頁の文言と値のあいだを U+0020 の代わりに U+00A0 NO-BREAK SPACE で書き、閲覧環境でも行を分けない（下の HTML と EPUB の段落）。
プレーンテキストは行を折り返さないので、U+0020 のまま書く。

この節の書式は、既定の `golem` の番号式である。
宣言を選んだときは、後述の宣言の引用の書式を使う。
CSL の XML と BibTeX のスタイルプログラムは読まない（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。

#### 参考文献の番号とリンク

参考文献の番号は、一覧ごとに 1 から振る（[golem-doc ADR 0008](golem-doc/adr/0008-multiple-index-and-bibliography.md)）。
既定の `golem` スタイルの一覧の中の順は、その一覧の範囲で最初に引用された順である。
同じ文献を二つの一覧の範囲で引用すれば、両方の一覧に載り、それぞれの一覧の番号を持つ。
引用の印は、その印が載る一覧での番号を表示する。
文書に `@bibliography` がなければ、文書の全体で番号を振る。

既定の `golem` スタイルでは、PDF は `@bibliography` の位置に `[n] ` と書誌を、最初に引用された順に並べる。
`@bibliography` が二つ以上あれば、それぞれの位置に、その一覧の範囲の書誌を並べる。

HTML と EPUB の参考文献の項目の `id` は、本の全体で一意にする。
一覧を文書の順に、一覧の中の項目を番号の順にたどり、`cite-<キー>`、`cite-<キー>-2`、`cite-<キー>-3` の順の候補のうち、本の中でまだ使っていない最初のものを使う。
一覧が一つの本では、どの項目も `cite-<キー>` になる。

HTML と EPUB の引用の印は、`<span class="cite">` の中に、括弧、区切り、位置の文字列と、番号ごとのリンクを置く（[golem-html ADR 0003](golem-html/adr/0003-cite-links-across-files.md)、[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
リンクの行き先は、その印が載る一覧の、その文献の項目の `id` である（`<span class="cite">[<a href="#cite-knuth1981">1</a>, p.&#xA0;5]</span>`）。
既定の書式では、頁の文言と値のあいだは U+00A0 である（[docs/adr/0277](adr/0277-keep-the-page-label-of-a-citation-mark-with-its-value.md)）。
例の `&#xA0;` は説明のための書き方で、出力には実体参照ではなく U+00A0 の文字を書く。
まとめた範囲の途中の番号（`[1–3]` の 2）は、文字に出ないのでリンクを持たない。
一覧が別のファイルにあれば、そのファイルへの相対リンク（HTML では `../chapters/99.html#cite-knuth1981`、EPUB では `../chapters/99.xhtml#cite-knuth1981` など）にする。
本に `@bibliography` がなければ、印をリンクにせず、`<span class="cite">[1]</span>` と書く。

#### 参考文献の書式

参考文献の一件は、著者、題、掲載先（誌名、巻と号、ページ）、発行者、発行の年、URL と閲覧日の順に、空でない欄を並べる（[golem-doc ADR 0004](golem-doc/adr/0004-bibliography-formatting.md)、[golem-doc ADR 0005](golem-doc/adr/0005-bibliography-fields.md)）。
書式は golem-bibliography の `Golem.Bibliography` が決め、HTML、EPUB、PDF、プレーンテキストが同じ文字列を使う。
一件は文字列と URL の部分の列であり、URL の部分だけを出力が区別して組む。
書誌データにないキーは、キーをそのまま出す。
`[bibliography]` の `style` を省略したときと `golem` を選んだときは、この節の書式で組む。
自作の宣言を選んだときは、宣言の文献種別の `pieces` と欄ごとの文字スタイルで組む（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。

選んだ自作の宣言は、通常の CLI の PDF、HTML、EPUB、テキストの引用と一覧に適用する。
本の言語で印全体の囲みと区切りを、文献の言語で個々の引用、名前、位置ラベルと一覧の書式を解決する（[root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md)）。

一覧は、本の言語で選んだ `sort` のキーの順に並べ、同順位では引用された順を保つ。
`sort` の `author` は、著者の並び全体で比べる（[root ADR 0488](adr/0488-year-suffixes-by-citation-order-and-single-authors-first.md)）。
各著者を、後述の `citation-sort = "author-year"` の段落と同じ方法で著者のキーにし、一人目から順に比べて、最初に違うキーで順を決める。
一方のキーの列がもう一方の列の真の頭の部分なら、短い列を先にするので、同じ第一著者の文献では単著が共著より先に並び、共著どうしは二人目の著者のキーで並ぶ。
著者の無い文献のキーは空の列とし、キーの列が等しい文献は `sort` の次のキーで並ぶ。

項目の頭は文献の言語で選んだ `label` の書式で組み、省略か空文字列なら頭を付けない。
PDF、HTML、EPUB は、本の言語で選んだ `hanging-indent` を項目の二行目以降に当てる。
絶対寸法はその大きさを保ち、`zw` の寸法は出力する項目のフォントの大きさで解決する。
HTML と EPUB は `zw` を `em` へ写すので、PDF の版面を指定しない本でも相対的な字下げを保つ。
HTML と EPUB は宣言の頭とは別の自動番号を付けず、テキストは一項目を一行に出す。

種類の表と言語別の宣言の選択には、CSL の文字列の `type` と `language` を使い、それ以外は指定なしとして扱う。
種類ごとの `citation` と `citation-year` は、通常の引用と年だけの引用の書式を上書きする（[root ADR 0480](adr/0480-complete-bibliography-sorting-and-conditional-formats.md)）。
一致する種類の表が無ければ `types.default` を選ぶ。
表が無い場合と、選んだ表で項目を省いた場合は、全体の同名の書式を使う。
明示した空配列ではその書式の片を出力せず、全体の書式へ戻さない。
種類ごとの指定があっても、全体の `citation` と、`author-year` モードの全体の `citation-year` は必須にする。
種類の表の `pieces` も必須とし、一覧の無い本で引用だけに使う表には `pieces = []` を書く。
種類ごとの `subsequent` も読み取り、未使用のものも含めて書式の構文と必要な名前の設定を検査する。
片の `{!欄}` は、同じ欄の通常の差し込みが欠落する場合だけ、条件自体を出力せずに残りを組む。
複数の不在条件はすべてが成立する場合だけ組み、通常の必須欄が欠けた片は従来どおり省く。
DOI と URL なら `pieces = ["https://doi.org/{DOI}", "{!DOI}{URL}"]` と書き、両方の欄があるときの URL を省ける。
不在条件に `?` や数の表記を重ねたり、未知の欄を書いたりすると G03304 にする。
必要な名前の表の検査も不在条件へ適用する。
`{edition:ordinal-en}` などは、読み出した欄の文字列全体を符号付き十進整数として調べ、正整数なら先頭の 0 を省いて英語の序数にする。
11、12、13 で終わる数は `th`、それ以外は末尾の 1、2、3 に `st`、`nd`、`rd`、ほかに `th` を付ける。
0 と負数は、表記で書けない数として G03171 にし（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）、整数として読めない `1.5` や `2nd` などの文字列はそのまま保つ。
表記を省いた欄を暗黙に序数へ変えず、ほかの数の表記は保つ。
これらは通常の CLI の引用と一覧に適用し、URL のリンクと媒体ごとの文字のエスケープは既存の扱いを保つ。
次の段落の片の URL も、`URL` の欄と同じくリンクになる。

一覧の一件では、片を差し込んだ結果に書いた URL も、URL の部分として組む（[root ADR 0626](adr/0626-treat-doi-urls-of-bibliographies-as-urls.md)）。
一つの片を差し込んだ結果の中で、`http://` か `https://` で始まる一続きの文字列を、片の URL と呼ぶ。
`http://` と `https://` の大文字と小文字は区別しない。
片の URL は、書式の文字と `URL` のほかの欄の値をまたいでよく、空白、和字（漢字と仮名）、全角の約物（`）`、`。`、`、` など）、`URL` の欄の値、片の終わりのどれかの直前で終わる。
片の URL の末尾の `.`、`,`、`;`、`:` は URL に含めず、普通の文字にする。
そのため、`pieces = ["https://doi.org/{DOI}."]` は、`https://doi.org/` と DOI の値をつないだ文字列を一つの URL の部分にし、末尾の `.` を普通の文字にする。
片の URL は、その一部に欄ごとの文字スタイルが当たっていても、そのスタイルではなく `url` の文字スタイルで組み、前後の文字は欄ごとの文字スタイルを保つ。
片の URL は、`URL` の欄と同じく、PDF、HTML、EPUB でリンクになり、PDF の行分割で URL の改行の位置を持つ。
`URL` の欄は、従来どおり値の全体を一つの URL の部分にし、前後の書式の文字とつながない。
`https://` の無い DOI（`10.20721/…`）は URL にしない。
一覧の外の引用の印の中の文字列は、この規則の対象にしない。

`ordinal-en` を書いた欄は、同じ片の配列内では、JSON の数値の読み取りも共有する。
数値は `Scientific` の係数と 10 の指数で保持しており、固定幅整数に切り詰めずに十進の文字列にする（`golem-bibliography` の `recordNumberText`）。
整数の値は十進整数（`1e2` は `100`、`2.0` は `2`）に、ほかの値は小数（`2.5`）にする。
係数の桁数と指数の絶対値の和が 1024 を超える値だけは、10 の累乗を展開せずに指数の形（`1.0e1000000000`）の文字列にする。
小数と指数の形の文字列は整数として読めないので、`ordinal-en` はそのまま書く（[root ADR 0480](adr/0480-complete-bibliography-sorting-and-conditional-formats.md) I6）。
たとえば、`pieces = ["{edition:ordinal-en}", " ({edition})", "{!edition}なし"]` と `edition` の数値 `123456789012345678901` なら、`123456789012345678901st (123456789012345678901)` を出す。
同じ欄の通常の差し込みと不在条件もこの値を使い、表記を書かない差し込みには序数の接尾辞を付けない。
別の片の配列や、`ordinal-en` を書いていない別の欄は、従来の読み取りを保つ。
波括弧をエスケープした文字列は、表記の指定として扱わない。
JSON の元のトークンは保持しないため、`1e0` と `1.0` は `1` になる。
既定の `golem` の書誌と、巨大な指数を展開しない年の読み取りの規則は変えない（[root ADR 0035](adr/0035-security-hardening.md)）。

`locator-positions` と `locator-delimiters` は、位置の 26 種類ごとにラベルの前後と区切りを指定する（[root ADR 0480](adr/0480-complete-bibliography-sorting-and-conditional-formats.md)）。
位置は `before` ならラベル、区切り、値の順、`after` なら値、区切り、ラベルの順で組み、省略時は `before` と U+0020 一つにする。
空文字列と空白をそのまま保持し、ラベルの文字から配置や区切りを推測しない。
二つの表にその種類のキーが無い場合は、従来の出力を保つ。
ラベルが空でなければ、HTML と EPUB はラベルと値のあいだに U+00A0 を使い、空のラベルでは区切りを追加しない。
どちらかの表にその種類のキーを書いた場合は、HTML と EPUB でも区切りの文字列をそのまま使う。
文献の言語の宣言で上書きし、未知の種類は G03136、未知の位置は G03006、文字列でない区切りは G03142 にする。
`citation-sort = "year"` は、一つの印の文献を発行年の古い順に動かし、各キーの位置、前置きと後置きも一緒に動かす。
比較には `issued` の `date-parts` の数値年を使う。
`issued.literal` と年の無い文献は、数値年のある文献より前に置き、その中では入力順を保つ。
`citation-sort = "author-year"` は、一覧の `sort` の `author` と同じ著者のキーの列の比較、年、入力順で一つの印の文献を並べる（[root ADR 0488](adr/0488-year-suffixes-by-citation-order-and-single-authors-first.md)）。
各著者の `golem-sort-key` を使い、無い場合と空白だけの場合は名前からキーを作る。
名前の `literal` の値があればその値を使い、個人名では姓と名を `names.author.part-delimiter` でつなぐ。
有効な著者名が無い文献は、空のキーの列を使う。
キーを小文字にし、ラテン文字の発音区別符号を除いて比べる。
名前の区切りは文献の言語、順序の指定は本の言語から選ぶ。
同じキーの中では、年の無い文献と `issued.literal` の文献を数値年のある文献より前に置き、年不明どうしと同年の文献は入力順を保つ。
位置、前置きと後置きも文献と一緒に動かし、この指定だけでは G03306 を出さない。
`[cite キー form=year]` は、`author-year` では `citation-year` の片で組み、ほかのモードでは通常の引用と同じになる。
位置、前置き、後置きと年の接尾辞は、年だけの引用でも保つ。
`issued.literal` の文字列も年の値として使い、暦を推測したり、ほかの暦へ換算したりしない。
`year-suffix = true` は、一つの一覧の範囲で引用する文献の著者列と `date-parts` の数値年を比べ、同じ組の文献に、本文で最初に引用した順で `a`、`b` を付ける（[root ADR 0488](adr/0488-year-suffixes-by-citation-order-and-single-authors-first.md)）。
最初に引用した順は `sort` の `citation` のキーと同じ番号で決め、一つの印の中の文献は印に書いた順に数え、`citation-sort` で並べ替えても変えない。
著者列が違う文献は、第一著者が同じでも別の組になり、接尾辞を付けない。
`issued.literal` と年の無い文献は、接尾辞の対象にしない。
接尾辞は `{year}` の数の表記の後に付き、引用と一覧で同じものを使う。
別の一覧の範囲と、引用しない文献は、この割り当てに加えない。
前置きと後置きは差し込みとして読み直さず、その文字は HTML と EPUB でエスケープする。
漢数字などで組んだ番号も、対応する一覧へのリンクを保つ。
一覧を置かない本では、一覧の文献種別の書式を要しない。
IEEE、Vancouver、SIST 02、Unified Style Sheet for Linguistics、APA、Chicago の二つの同梱宣言のファイルは `modules/golem-project/data/bibliography/` にある。
`ieee`、`vancouver`、`sist02`、`unified-linguistics`、`apa`、`chicago-notes-bibliography`、`chicago-author-date` を選ぶと、埋め込んだ宣言を自作の宣言と同じ読み手で読み、別名に写した宣言と同じ文字列を組む。
通常の CLI でも、名前で選んだ本と別名に写した本の PDF、HTML、EPUB、テキストは、PDF の入力から作る `/ID` を除いて同じになる（[root ADR 0475](adr/0475-complete-bibliography-declarations-and-citation-delimiters.md) A1、[root ADR 0480](adr/0480-complete-bibliography-sorting-and-conditional-formats.md) A1）。

決まった名前と、書誌例の出どころは次のとおりである（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
二次資料による三つは、一次資料で確かめるまで二次資料によるものとして扱い、宣言のファイルの頭にも同じ出典を書く。

| 名前 | 書式 | 引用 | 書誌例の出典 |
| --- | --- | --- | --- |
| `golem` | 既定の書式 | 番号 | この節の「参考文献の書式」 |
| `ieee` | IEEE Reference Guide（V 3.28.2025） | 番号 | 一次資料：[IEEE Reference Guide](https://journals.ieeeauthorcenter.ieee.org/wp-content/uploads/sites/7/IEEE_Reference_Guide.pdf) |
| `vancouver` | NLM の見本のページの書式 | 番号 | 一次資料：[NLM の Samples of Formatted References](https://www.nlm.nih.gov/bsd/uniform_requirements.html) |
| `sist02` | SIST 02（2007） | 番号 | 一次資料：[SIST 02「参照文献の書き方」](https://warp.ndl.go.jp/20220119/20220113214833/jipsti.jst.go.jp/sist/handbook/sist02_2007/main.htm) |
| `unified-linguistics` | Unified Style Sheet for Linguistics | 著者と年 | 一次資料：[De Gruyter Mouton Journal Style Sheet v1.3](https://www.degruyterbrill.com/publication/journal_key/JPLR/downloadAsset/JPLR_Mouton_journal_stylesheet.pdf)、[Unified Style Sheet for Linguistics](https://www.linguisticsociety.org/sites/default/files/style-sheet_0.pdf) |
| `chicago-notes-bibliography` | Chicago 18 版の注と書誌 | 注 | 二次資料：[Widener University の案内](https://widener.libguides.com/Chicago18/examples)、[University of Queensland の案内](https://guides.library.uq.edu.au/referencing/chicago-18th-edition-notes-and-bibliography) |
| `chicago-author-date` | Chicago 18 版の著者と年 | 著者と年 | 二次資料：Widener University の案内（同上） |
| `apa` | APA 7 版 | 著者と年 | 二次資料：APA の例の書誌を Crossref で確かめたもの、[University of Melbourne の案内](https://library.unimelb.edu.au/recite/referencing-styles/apa7/referencing-non-english-sources) |

IEEE の書籍と論文と章の三つの一次資料例と、ほかの三つのスタイルの一例ずつ、IEEE の著者名の六人と七人の境界を照合している。
APA の三例は、[研究文書](research/bibliography-styles.md) に記録した二次資料の書誌例と照合する。
著者二十人までは全員を書き、二十一人以上は先頭十九人、省略記号、最後の一人を書く。
省略記号は `, . . . ` とし、最後の著者の前にアンパサンドを付けない。
誌名と巻数を斜体にし、その間のコンマ、号数、ページは斜体にしない。
これらと 0.5 インチの字下げは、[APA の参考文献の公式資料](https://apastyle.apa.org/instructional-aids/creating-reference-list.pdf) と [第七版の変更の公式資料](https://apastyle.apa.org/instructional-aids/whats-new-7e-guide.pdf) で確認した範囲である。
この照合は、同梱スタイル全体の投稿規定への適合を終えたものではない。
Chicago の二つは、[研究文書](research/bibliography-styles.md) に記録した Widener University の案内の書誌例（二次資料）による。
`chicago-notes-bibliography` は脚注の `note` モードで、論文の書誌と章の編者の書き方を書誌例と照合している。
注の本文の書式は、照合できる書誌例が研究文書に無く、一次資料で確かめていない。
`chicago-author-date` の論文の巻と号の `33 (1)` の形も、研究文書のとおり未確認である。
宣言は句読点を自動で直さないので、名の最後がピリオドの著者（`Richard S.`）は、続く片のピリオドと重なって `S..` になる（[root ADR 0480](adr/0480-complete-bibliography-sorting-and-conditional-formats.md)）。

この重なりは、出力を変えずに警告 G03307 で知らせる（[root ADR 0487](adr/0487-warn-of-a-doubled-period-in-bibliography-entries.md)）。
一覧の項目と、注に出す文献の書式を組むとき、欄の値が `.` で終わり、その直後の書式の文字列が `.` で始まる箇所ごとに一つ出す。
差し込みの無い欄の文字列を省いた後の並びで調べ、項目の最後の欄の後と、全角の `．` や `…` では出さない。
欄どうし、書式の文字列どうし、書式の文字列の後の欄の重なりと、本文の引用の印は調べない。
一つの本の評価で、一覧の項目ごとと、注に出す文献の出現ごとに数え、出力の形式の数では増やさない。
位置は G03306 と同じく `style.toml` の先頭とし、メッセージに文献のキーと欄の名前を書く。
`..` はそのまま出力し、一つにまとめない。
同梱の `vancouver` の `et-al` は `', et al'` とし、続く `'. '` と合わせて `et al. ` を出す。
同梱の見本の論文 `samples/papers/honorifics` の文献は、名を `"Richard J"` と書き、見本の CI を diagnostic なしで通す。

宣言を扱うライブラリ API は golem-assemble にある（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
`Golem.Bibliography.Style.bibliographyTypeFor` は文献種別に合う宣言を選び、その種別の宣言が無い場合だけ、明示した `types.default` を使う。
型付きの宣言では、一覧の片と文字スタイルは従来の `BibliographyType` と `bsTypes` に保ち、種類ごとの引用の三つの書式は `bsTypeCitations` に保持する。
TOML の同じ種類の表から読み、一覧と引用の表の選択には `bibliographyTypeNameFor` を共用する。
`Golem.Assemble.BibliographyRecords.formatBibliographyCitationFormWithSuffix` に `SubsequentCitationForm` を渡すと、`note` モードの二度目以降の引用に使う書式を選ぶ。
選んだ種類の `subsequent`、全体の `subsequent`、全体の `citation` の順に選び、種類の `citation` へは戻さない。
選んだ種類があれば `types.default` の `subsequent` へは戻さず、明示した空配列は空の片として保つ。
最初の注の表示番号は呼出側から受け取り、`{first-note}` にはこの番号を指定した数の表記で組む。
CSL の同名の欄から最初の注番号を推測せず、通常の引用や一覧では `{first-note}` を欠落した欄として扱う。
この API だけでは注を作成しない。
通常の CLI は、下の `prepareBibliographyNotes` で作った注に、この書式を当てる。

`Golem.Assemble.BibliographyCitations.formatBibliographyCitationMark` は、呼出側で解決した本全体の宣言と、文献ごとの宣言、番号、年の接尾辞を受け取り、一つの引用印を組む。
文献ごとの位置と前置きと後置きを保って並べ替え、個別の書式と印全体の囲みを当てる。
注については、通常の引用か、実番号を使う二度目の引用か、遅延番号を使う二度目の引用かを、呼出側が文献ごとに指定する。
この API は最初の注やチャネルを選ばない。
宣言を選んだ本の通常の CLI の数値方式と著者年方式も、この API から引用印を組む。

`Golem.Assemble.BibliographyNotes.prepareBibliographyNotes` は、選択済みの `note` モードの宣言を受け取り、S1 の前に一つの引用印を一つの未採番の注へ包む API である。
`note-channel` が `endnote` なら後注を、ほかは既定の脚注を作り、同じ印の複数の文献項目を同じ注へ保つ。
元からある脚注、傍注、後注と、その本文の引用は変更しない。
この処理は原稿位置を変えず、繰り返しても注を重ねず、`note` 以外のモードでは文書を変更しない。
通常の CLI は、選んだ宣言を本の言語で重ねた結果が `note` モードなら、S1 の前にこの API を当てる（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md) I5）。
ライブラリでは、本文、表のセルと見出し行、表とコードのキャプション、ルビ内の引用から準備した注を S1 で採番する。
PDF のルビ内の注の配置は未完成である。

`Golem.Assemble.BibliographyNoteContext.bibliographyNoteCitations` は、S1 で採番済みの文書から、注に含まれる引用を文書の順に読み出す。
各引用には、注の原稿位置とチャネルと S1 の番号、ゼロから数える注内の引用の出現順を保持する。
同じ原稿を複数回使い、注の位置とチャネルと番号が文書間で重なる場合は、本の先頭からゼロで数える文書の出現順も保持する。
同じ原稿位置と同じ文献項目の引用も、別の注や同じ注内の別の出現として区別する。
この API は文献項目とその順を保持し、最初の注の選択、文書の変更、出力への接続は行わない。

同じモジュールの `formatBibliographyNoteCitations` は、採番済みの文書から、注ごとの引用の片の表を作る。
呼出側が文献ごとの宣言、番号、年の接尾辞、通常か二度目かの書式と最初の注の指定を解決する処理を渡し、共通の印フォーマッターで組む。
解決の処理には、印の中でゼロから数える文献項目の出現順も渡す。
印の中で文献を並べ替えても、表の照合に使う項目は元の順を保つ。
解決か書式に誤りがあれば、文書の構造の順で最初に失敗した引用印の原稿位置、元の文献項目の列、注の文脈と理由を返し、一部だけ組んだ表は返さない。
文書と注番号を変更せず、最初の注やチャネルも選ばない。

ライブラリの `Book.bookNoteCitationPieces` に注の文脈ごとの片を渡すと、PDF、HTML、EPUB、テキストは注内の出現順も使って片を選ぶ。
この表は文献項目と引用の原稿位置も照合し、対応する片が無い場合は従来の引用の表を使う。
注内の段落や文字のコンテナーをまたいでも出現順を保ち、可変のカウンターは使わない。
通常の CLI は、`note` モードの本でこの表を作る。
注に含まれる引用を文書の順にたどり、文献ごとに最初の引用を `citation` の書式で、別の注での二度目からの引用を `subsequent` の書式で組む。
最初の注は、チャネルを区別せず、その文献を最初に引用した注である。
同じ注の中で同じ文献を重ねて引いても、二度目の書式にはしない。
`{first-note}` は、最初の注の原稿位置と S1 の番号を保持する。
PDF のページごとに番号を振る脚注では、下の遅延経路で確定した番号に差し替え、ほかの媒体とチャネルでは S1 の番号を使う。
PDF は脚注と傍注の本文、章末の脚注と後注の各段落へ、出現順の開始値を明示して渡す。
字幅の判定と描画のために同じ引用を繰り返し参照しても、この順は変わらない。
PDF のルビの親文字に含まれる引用は出現順に数えるが、字面の生成はまだ接続していない。

`DeferredSubsequentCitationForm` は、最初の注の原稿位置と S1 の番号を受け取り、`first-note` の片に注の識別情報と数の表記を保持する。
型付きの片を渡すライブラリの PDF 経路では、ページ別脚注の原稿位置と S1 の番号の両方で注を照合し、既存の確定番号へ差し替える。
原稿位置が同じ別の注も区別し、参照から新しい注の呼出印を作らない。
このページ別脚注の遅延経路では、確定した注番号が指定した数の表記の範囲外なら、[G03171](diagnostics/03.md#g03171) で PDF の生成を中止する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
S1 の仮の番号だけでは範囲の誤りにせず、実際に組んだ参照の片を検査する。
通常の CLI の `note` モードの二度目からの引用も、PDF のページ別脚注では、この遅延経路を通る。


引用の引数を扱うライブラリ API の `Golem.Eval.CitationArgument.decodeCitationArgument` は、位置の 26 種類と文字列の前置きと後置きを型付きの値に変換する。
通常の `cite` は、この API で位置を読み、前置きと後置きは本文のインラインとして読む。
`validateCitationLocatorNames` は、引数名とその位置の列について、位置の種類の競合と重複、未知の引数名を入力順に検査する。
`validateCitationLocatorValue` は、名前と値の位置を持つ一つの引数について、不正な位置の値を検査する。
通常の CLI も同じように検査し、引数名と値の位置で誤りを報告する。
位置の種類の競合は G02295、重複は G02296、未知の引数名は G02297、不正な位置の値は G02298、数などの前置きと後置きと、書けないインラインを含むものは G02299 とする。
`page` の不正な値と複数キーへの指定は従来の G02148 と G02149、ほかの位置の複数キーへの指定は G02300 とする。

既定の書式は、項目ごとに和文の項目か欧文の項目かで変わる。
項目の `language` があれば、その主の副タグ（最初の `-` の前を英小文字にしたもの）が `ja` のとき和文の項目とし、それ以外は欧文の項目とする。
`language` がなければ、題、著者、発行者のうち最初にある欄が和字（平仮名、片仮名、CJK 統合漢字とその拡張 A、CJK 互換漢字、「々」「〆」「〇」）を含むとき和文の項目とする。
`language` が `zh` や `ko` の項目は、欧文の項目として組む。

| | 欧文の項目 | 和文の項目 |
| --- | --- | --- |
| 欄のあいだ | `. ` | `、` |
| 末尾 | `.` | `。` |
| 著者のあいだ | `, ` | `、` |

欧文の項目では、欄が `.`、`?`、`!` で終わるとき、その後の `. ` を ` ` にし、末尾の `.` を付けない。
和文の項目では、最後の欄が `。`、`？`、`！` で終わるとき、末尾の `。` を付けない。

名前は、CSL-JSON の `literal` が文字列ならそれをそのまま書き、`family` と `given` は読まない。
`literal` がなければ `family`、`given` の順に書く。
どちらかが和字を含むときは空白なしでつなぎ（「山田太郎」）、どちらも含まないときは空白でつなぐ（「Knuth Donald」）。
片方しかなければ、その片方だけを書く。

発行の年は `issued` の `date-parts` の最初の数とし、それがなく `literal` が文字列なら、その文字列を書く。
絶対値が 10^15 以上の数は年として使わない（[docs/adr/0035](adr/0035-security-hardening.md)）。
`date-parts` の年、月、日は、整数の数か ASCII の数字だけの文字列のとき読む。
`issued` は月と日まで読むが、一覧に出すのは年だけである。

掲載先と URL の欄は次のように書く（[golem-doc ADR 0005](golem-doc/adr/0005-bibliography-fields.md)）。

| 欄 | 欧文の項目 | 和文の項目 |
| --- | --- | --- |
| 掲載先 | 誌名、巻、号、ページを `, ` でつないだ一つの欄 | 誌名、巻と号、ページを別々の欄にする |
| 巻 | `vol. 11` | `第11巻` |
| 号 | `no. 3` | `第3号`（巻と号の両方があれば `第11巻第3号` の一つの欄） |
| ページの範囲 | `pp. 1119–1184` | `1119–1184頁` |
| 一ページ | `p. 5` | `5頁` |
| URL と閲覧日 | `URL (accessed October 16, 2026)` | `URL（2026年10月16日閲覧）` |

巻と号は、値が ASCII の数字だけのときに印を付け、ほかの値（`Suppl. 2` など）はそのまま書く。
ページは、数字と数字のあいだの ASCII のハイフンの連なりを en dash（U+2013）一つに置き換える。
数字と数字のあいだに en dash かハイフンがあるとき、または `,` を含むとき、範囲とする。
閲覧日（`accessed`）は URL があるときだけ組み、URL のない項目の `accessed` は組まない。
閲覧日は年月日、年月、年、`literal` の形で書き、欧文の月の名前は処理系が持つ表（`January` から `December`）で書く。
月が 1 から 12 の外なら年だけを、日が 1 から 31 の外なら年と月だけを書く。

和文の項目では、題と誌名を項目の種類（CSL-JSON の `type`）で括る。
欧文の項目は括らない。

| 種類 | 題 | 誌名 |
| --- | --- | --- |
| `article`、`article-journal`、`article-magazine`、`article-newspaper`、`chapter`、`entry`、`entry-dictionary`、`entry-encyclopedia`、`paper-conference`、`review`、`review-book` | 「」 | 『』 |
| `webpage`、`post`、`post-weblog` | 「」 | 括らない |
| `book`、`thesis`、`report`、`manuscript`、`pamphlet` | 『』 | 括らない |
| ほかの種類と、`type` のない項目 | 括らない | 括らない |

題や誌名が、すでに同じ括弧の開きで始まり閉じで終わるときは、括弧を足さない。
欧文の項目が閲覧日のない URL で終わるときは、末尾の `.` を付けない。
和文の項目は、URL で終わるときも `。` を付ける。

CSL-JSON の欄は、値の型によって読むかどうかが決まる。
`type`、`container-title`、`URL` は文字列のとき読む。
`volume`、`issue`、`page` は文字列か整数の数のとき読み、整数でない数は読まない。
空の文字列と空白だけの文字列は、ない欄として扱う。

URL の部分の組み方は、媒体ごとに異なる。
PDF では、文字スタイル `url` で組む（「style.toml」の節）。
HTML と EPUB では、scheme が `http` か `https`（大文字と小文字を区別しない）の URL を `<a class="cs-url" href="URL">` に、ほかの URL を `<span class="cs-url">` にする。
プレーンテキストは、部分をつないだ文字列を書く。

#### 書誌の欄の式

CSL-JSON の標準の欄は字のまま読み、`[` と `]` も字である。
縦中横、正立、ルビ、数式などを組みたい欄には、項目の `custom.golem` に、標準の欄と同じ名前で式を書く（[root ADR 0790](adr/0790-write-bibliography-markup-in-csl-custom.md)）。

```json
{
  "id": "konishi2021",
  "type": "article-journal",
  "title": "SMをめぐる試論",
  "custom": { "golem": { "title": "[upright: SM]をめぐる試論" } }
}
```

式を書ける欄は、次の言葉の欄である。

- 題：`title`、`title-short`、`original-title`、`part-title`、`reviewed-title`、`volume-title`、`volume-title-short`、`event-title`
- 掲載先と叢書：`container-title`、`container-title-short`、`collection-title`
- 発行者と所蔵：`publisher`、`publisher-place`、`original-publisher`、`original-publisher-place`、`archive`、`archive-place`
- そのほか：`genre`、`medium`、`note`

ほかの名前、文字列でない値、標準の欄に字の無い欄の式は G03432 とする。
標準の欄が無い、空か空白だけである、または文字列でも整数でもないとき、字が無いとみなす。

式は、プロジェクトの空の原稿に一つの段落として書いたときと同じに読む。
`style.toml` の文字スタイル、プラグインと Emet のコマンド、数式の区切り（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）を使える。
`[[filters]]` のフィルタ、正規表現スタイル、段落の先頭のスタイルは、式に当てない。
構文か評価のエラーのある式、一つの段落にならない式、索引の語に書けないインラインを含む式、本の番号で決まる値を含む式は、G03431 とする。
式の警告は、元のコードのまま、ファイル名と JSON Pointer を文言の頭に付けて出す。

式を `inlineText` で字にしたものが標準の欄の字と違えば、警告 G03433 を出し、標準の欄の字を組む。
数式、`tikz`、黒塗り、`[fill]` の伸びる空きを含む式は比べずに、式を組む。

キーが `id` と `custom` だけで `custom.golem` を持つ項目は、補足の項目である。
補足の項目は、それより前にある同じ `id` の項目に、式を欄ごとに足す。
同じ欄の式は、後のものを使う。
前に同じ `id` の項目が無ければ G03434 とする。
前に並べたファイルに読めないものがあるときは、G03434 を出さない。
ほかの項目は、同じ `id` の前の項目を、その式ごと置き換える。

G03431 から G03434 は、引用したかどうかによらず、すべての項目について出す。
位置は、`manifest.toml` の `bibliography` のそのファイルの値の始まりであり、文言にファイル名と JSON Pointer を入れる。

PDF、HTML、EPUB、Markdown の参考文献の一覧と、欄を差し込む引用の印は、式を組む。
欄ごとの文字スタイルは、式の外側に当てる。
並べ替え、文献の区別、言語の判定、括弧の重なりと末尾の句点の判定、URL の検出、プレーンテキスト、しおり、メタデータは、標準の欄の字を使う。
URL が式を持つ欄に重なるときは、その URL をリンクにしない。
数の表記を指定した差し込み片は、式を使わない。

式は golem-bibliography の `CslRecord` が欄の名前ごとに持ち、`EntryMarkup` と `BibliographyField` が標準の字と並べて運ぶ。
golem-bibliography は、インラインの型を引数に取り、中身を見ない。
式を読むのは golem-evaluate の `Golem.Evaluate.BibliographyMarkup` である。
引用した文献の式は、`Book` の `bookBibliographyMarkup` にも入れ、本に要るフォントと図を `bookTexts` で探すときに使う。

#### 書誌データのファイルの誤り

`manifest.toml` の `bibliography` に並べたファイルがないときは G03026、JSON として読めないときは G03160、最上位が配列でないときは G03161 のエラーを（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）、`manifest.toml` の `bibliography` のそのファイルの値（配列なら、その要素）の始まりに出す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
パスの形の誤り（URL、絶対パス、ルートの外）は、章のパスと同じく G03003 とする。
読めなかったファイルの項目はないものとして評価を続けるので、そのファイルの文献を引く `[cite ...]` には G02021 も出る。

JSON として読めた配列は、値の全体をたどり、すべての文字列とオブジェクトのキーを出力に書けない文字（「出力に書けない文字」の節）で検査する（[docs/adr/0159](adr/0159-unwritable-characters-in-csl-json.md)）。
引用されている項目かどうか、Golem が読むフィールドかどうかを問わない。
一つでもあれば、G03108 のエラーを G03026 と同じ位置に出し、そのファイルの項目を一つも使わない（G03026 と同じ扱い）。
dev と prod の両方でエラーであり、ターゲットを問わず出し、LSP も出す。
検査は golem-bibliography の `Golem.Bibliography.Csl.decodeCslItems` が行い（`CslUnwritable`）、golem-evaluate の `loadBibliographyRecords` が G03108 にする。

G03108 は、一つのファイルに一つ出す。
たどる順は、配列は添字の小さい順、オブジェクトはキーの符号位置の順（aeson の `KeyMap` の並びには依らない）で、キーはその値より先に検査する。
メッセージは、この順で最初に見つかった文字列の最初の文字を述べ、ほかにも書けない文字を持つ文字列があればその数を添える。
メッセージは `参考文献のファイルに出力に書けない文字（U+0001）があります: refs.json（/0/title）、ほか 1 件` の形である。
括弧の中は RFC 6901 の JSON Pointer で、ファイルの根から数え、キーの中の `~` と `/` は `~0` と `~1` と書く。
キーの中の文字なら、そのキーを指す。
項目の `id` で示さないのは、`id` のない項目と、`id` そのものに書けない文字がある項目があるためである。

### プラグインとの関係

プラグインはチャネルに項目を送れるが、チャネルの中身は読めない。
送ることはファイル内評価（S0）でできるので、プラグインの実行範囲の規則を変えずに済む。
この仕組みで、用語集のような独自の一覧もプラグインで作れる（[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)）。

プラグインは、`golem_describe` の応答でチャネルを宣言する。
宣言は、チャネルの名前、並べ方（文書の順か読みの順）、出現の位置を付けるかどうか（`locators`）の三つである。
名前は英小文字で始まり、英小文字、数字、`-` だけからなる。
`toc`、`index`、`bibliography`、`note`、`notes`、`sidenote`、`cite` は組み込みのチャネルのために予約し、宣言できない。
二つのプラグインが同じ名前を宣言すると G06012 に、予約した名前か形の誤った名前を宣言すると G06109 になる（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

プラグインのコマンドとフィルタは、出力のインラインにチャネルの項目（意味論 IR の inline の tag 19）を含めて項目を送る。
項目は、チャネルの名前、同じ項目を一つにまとめるキー、読み、一覧に出す本文を持ち、出現の位置には何も出さない。
次の項目は、不正な出力（G06009）とする。

- そのプラグインの宣言したものでないチャネルの項目
- 読みの順のチャネルの、読みのない項目
- 本文に注、傍注、索引の印、引用の印、チャネルの項目を含む項目

原稿には、ブロックコマンド `@channel 名前 style=段落スタイル` で一覧を置く。
`style` は一覧の項目を組む段落スタイルで、省けば `body` になる。
宣言されていない名前は G02090、引数の数の誤りは G02174、定義されていない段落スタイルは G02047 になる。
ただし、プラグインの読み込みか検査が誤りを出したときは、宣言されていない名前を G02090 でなく G02282 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
同じチャネルの `@channel` を二つ以上置くと、それぞれの一覧には、`@index` と同じ規則でその範囲の項目が載る。
`@channel` を置かないチャネルの項目は、どこにも出ない。

S1 は、一覧ごとに、キーが同じ項目を一つのエントリにまとめる。
キーが null の項目は、それぞれが一つのエントリになる。
エントリの本文と読みは、文書の順で最初の項目のものであり、出現の位置はまとめた項目の位置を文書の順に並べたものである。
文書の順のチャネルでは、エントリを最初の出現の順に並べる。
読みの順のチャネルでは、読みを索引と同じ照合で比べ、等しければキーをコードポイントの順で、それも等しければ最初の出現の順で並べる。

一覧と項目の出力は、媒体ごとに次のとおりである。

| 媒体 | 一覧の位置 | 項目の位置 |
| --- | --- | --- |
| PDF | エントリを一つの段落として `style` の段落スタイルで組む。`locators` が真なら、本文の後に全角の空白と、索引と同じ書き方のページ番号の列を付ける | 何も組まない |
| HTML と EPUB | `<section class="channel" data-channel="<名前>">` の中の `<ul>` に、エントリを `<li>` として並べる。`locators` が真なら、本文の後に出現の位置へのリンク（`1`、`2`、…）を付ける | `locators` が真なら `<span id="c-<名前>-<ファイル>-<位置>"></span>`。一つの文書で同じ名前になる二つめからは末尾に `-2`、`-3` を付ける（[root ADR 0810](adr/0810-tell-nodes-at-the-same-place-apart.md)） |
| プレーンテキスト | エントリの本文を一行ずつ書く | 何も書かない |

エントリのない一覧は、PDF とプレーンテキストでは何も出さず、HTML と EPUB では空の `<ul>` を持つ `<section>` を出す。
一覧は目次と EPUB のナビゲーション文書に入れない。

## 関数の言語 Emet

`golem repl emet` は標準入力から Emet の式を読み、値を標準出力に一行ずつ書く（[Golem ADR 0348](adr/0348-revise-emet-expression-repl.md)）。
未完の式では次の行を待つ。
端末では Tab で名前や import のパスを補完でき、Ctrl-C で書きかけの入力を取り消せる。
エラーを報告した場合も次の式を読む。
評価の手数と深さの上限は原稿から呼ぶ場合と同じで、式ごとに数え直す（下の E04100 と E04101 を参照）。

REPL は、標準入力と標準エラー出力がともに端末のときだけ、端末として振る舞う。
端末では、式を待つときに `emet> `、続きを待つときに `....> ` を標準エラー出力に書き、値の前に `=> ` を付ける。
パイプではプロンプトと補完の候補を出さず、標準出力には値だけを書く。
補完の候補の一覧は、プロンプトと同じ標準エラー出力に書き、値を書く標準出力には混ぜない。

一行を受け取るたびに構文を調べ、式が完結していればその場で型検査と評価に進む。
式では、パーサーが入力の末尾で次のトークンか閉じ記号を求めているときだけ、LF を一つ挟んで次の行を足す。
入力の途中の文字を指す構文エラー、型エラー、評価エラーは、その場で報告し、次の行を新しい式として読む。
式としては読めても式一つでない入力（`x where { x = 2 }`）は、入力の先頭の E01105 として、その場で報告する（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
入力の末尾で続きを求める構文エラー（E01100 か E01101 で、位置がすべて入力の末尾の空の範囲のもの）は、次の行を待つあいだ保留する。
EOF では、完成した最終行を、末尾の LF の有無によらず一度評価する。
未完の式のまま EOF を受けたときは、保留していた構文エラーを一度報告する。
エラーは、元のコードとメッセージに、入力した式の先頭からの UTF-8 のバイトの範囲 `[start,end)` を添えて報告する。

終了コードは、エラーを報告したセッションでは 1、すべて成功したか取り消しだけのセッションでは 0、引数の誤りでは 2 である。

値は、正確な数値の表記、`True` と `False`、引用符付きの文字と文字列、リスト、タプル、コンストラクタで書く。
文字と文字列では、区切りの引用符とバックスラッシュをエスケープし、LF を `\n`、タブを `\t`、そのほかの制御文字を `\u{16進数}` と書く。
引数を持つコンストラクタは `(Just 2)` のように括弧で囲み、関数の値は `<function>` と書く。
入力の長さと表示の長さに、REPL だけの上限はない。

REPL は、Golem のライブラリのモジュールをすべて取り込んだ状態で始める（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
式と、REPL で書いた宣言では、取り込みの行なしで `Inline.text` や `Inlines` を書ける。
REPL で `import Golem.Inline` を書いても誤りにならない。
REPL で `import "lib.emet"` したファイルの中は、ほかのファイルと同じく取り込みが要る。

式に許す要求は `setting` の二つ（`writing-mode` と `vertical-numbers`）だけで、`file` と `command` は許さない（[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。
たとえば `File.read "secret.txt"` は E05101 となり、ファイルを開かない。
式の `Setting.writingMode` と `Setting.verticalNumbers` は、起動したディレクトリによらず `Setting.Horizontal` と `Setting.Kanji` である。
手数の上限は評価器の `stepLimit`（1 億手）、末尾でない呼び出しの深さの上限は `depthLimit`（1 万）で、超えるとそれぞれ E04100 と E04101 になる。
文字コードと BOM は Emet のファイルと同じ規則で読み、不正な UTF-8 は G01001 とする。
非対話の標準入力では、行区切りが `\r\n` のときに限り `\n` の直前の `\r` を 1 バイトだけ除去する（[root ADR 0755](adr/0755-emet-repl-crlf-handling.md)）。
行中の `\r`、文字列リテラル内の `\r`、`\r\r\n` の先頭の `\r`、および LF を伴わない EOF 直前の `\r` は除去せず、`emet/E01001` を報告して終了コード 1 を返す。
REPL が `import` する `.emet` ファイルの CR と CRLF も除去せず、`emet/E01001` を報告して終了コード 1 を返す。

関数や型の宣言は空行または入力の終わりで確定する。
再定義を含む宣言のまとまりは、既存の宣言と一緒に型検査に通った場合だけ登録する。
`import` は起動時の作業ディレクトリをルートとしてモジュールを読み込む。
宣言と取り込んだ名前はセッションを終えるまで使える。

関数は、社内の使い手や組版のオペレーターが、手元の小さな計算や書式の不便を解消するために `.emet` のファイルに書く（[docs/adr/0160](adr/0160-emet-function-language-core.md)）。
関数を書く言語は Emet である。
Emet は Haskell の方言であり、`.gm` の `[...]` と `@` の記法を使わない。
`.gm` は、`.emet` の関数をコマンド、式の関数、フィルタとして使う（[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)、下の「.gm から関数を使う」）。

関数とプラグインは、書く人と配り方が違う。
プラグインは技術者が作って配るが、関数には `plugins.lock` やレジストリのような配布の仕組みがない。
関数のファイルはプロジェクトのルートの中のパスでだけ指し、ほかのプロジェクトで使うにはファイルをコピーする。
Golem は関数の出どころを記録しない。

Emet の言語としての性質は次のとおりである。

- 最上位の宣言、`where { }` の束縛、`case ... of { }` の選択肢は改行で区切る。`;` は持たない。字下げは意味を持たず、`golem fmt` が決める。
- 続きの行であることは字句で示す。行の最後に二項演算子、`=`、`->`、`::`、`,`、`?`、`:` を置くか、次の行を `|`、`-` を除く二項演算子、`?`、`:`、`where`、`->` で始めるか、括弧の中に書く。行頭の `-` は新しい項目の始まりである。
- 型は静的に検査する。組み込みの型は `Nat`、`Int`、`Rat`、`Bool`、`Char`、`String`、`Symbol`、`List a`、`Maybe a`、組である。数は自然数から整数へ、整数から有理数へ暗に広がる。型クラスは持たない。
- 分岐はパターンマッチ、ガード、`case`、三項演算子で書き、繰り返しは再帰で書く。パターンマッチは網羅していなければならない。
- 評価は正格だが、`where` の束縛は使ったときに一度だけ評価する。末尾呼び出しは深さを増やさない。これは最適化ではなく言語の約束である。
- `.gm` からの一つの呼び出しの評価には、手数の上限（100,000,000 手）と、末尾でない呼び出しの深さの上限（10000）がある。組み込みの関数が作る値の長さは作る前に数える（[docs/adr/0223](adr/0223-emet-sizes-before-building-values.md)）。`.gm` に返す値の延べの大きさ（共有をほどいた大きさ）も、その呼び出しの手数の上限と比べ、超えれば E04103 とする（[root ADR 0612](adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)）。
- `import "パス"` は、ほかの `.emet` の公開された名前を名前空間なしで取り込む。組み込みのモジュール `List` と `String` は、つねに名前を付けて参照する。
- 組み込みのモジュールは、言語の核と Golem のライブラリに分かれる（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。言語の核（`List`、`String`、`Symbol`、組み込みの型とコンストラクタ、`div`、型の別名 `Varargs`）は、どのファイルからも見える。Golem のライブラリ（`Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting`）は、`import Golem.Inline` のように取り込んだファイルでだけ見え、名前の最後の語で修飾して参照する（`Inline.text`）。型の別名 `Inlines` は `Golem.Inline` を、`Blocks` は `Golem.Block` を取り込むと見える。取り込みは推移しない。
- 取り込まずに Golem のライブラリの修飾名か別名を書くと、書いた箇所ごとに E02110 になる。取り込めないモジュールの名前（`import Golem.Foo`）は E02100、同じモジュールの二度めより後の取り込みは行ごとに一つの E02108、使っていない `import Golem.X` は lint の E07101 である。`Inline`、`Block`、`Layout`、`Pdf`、`File`、`Setting` は、取り込むかどうかによらず、利用者の型とコンストラクタの名前に使えない（E02104）。
- 誤りのコードは `E` と 5 桁の数字である（[docs/diagnostics/](diagnostics/diagnostics.md)）。

### 関数の要求

関数が処理系に求めるもの（**要求**）は、Koka にならい、シグネチャの矢印の後ろ、結果の型の前に列で書く（[docs/adr/0161](adr/0161-emet-requirements-and-driver-handlers.md)）。

```haskell
import Golem.File

lookupReading :: String -> <file "data/words.tsv"> Maybe String
lookupReading w = List.at 0 (List.select (String.startsWith w) (String.lines (File.read "data/words.tsv")))
```

要求の書き方と検査の規則は次のとおりである。

- 利用者の Emet で公開される要求の種類は `file "パス"`、`command`、`setting "名前"` の三つである。パスはプロジェクトのルートからの相対パスで、正規化して比べる。`File.read "パス"` の型は `<file "パス"> String` で、引数は文字列のリテラルに限る。
- `command` は、フィルタからインラインのコマンドを呼ぶ `Inline.call` の要求である（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)、「[フィルタからのコマンドの呼び出し `Inline.call`](#フィルタからのコマンドの呼び出し-inlinecall)」）。ハンドラはフィルタを当てるときにだけ golem-driver が渡す。`command` を要求してよいのは `pub filter` の関数と種類の語の無い関数だけで、`pub inline`、`pub block`、`pub fn` の関数の型が `command` を持つときは、シグネチャのその要求の位置に E05110 を出す。`command` は `[functions.requires]` に書かず、E05104 の対象にしない。
- `setting` は、本の設定を読む要求である（[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)、「[本の設定を読む要求 `setting`](#本の設定を読む要求-setting)」）。`file` と同じく名前を文字列のリテラルで一つ持ち、名前は `writing-mode` と `vertical-numbers` の二つである。ほかの名前は、シグネチャのその要求の位置に要求ごとに E05111 とし、E05100 は出さない。名前が一つでないものは E02114 である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。種類の語の有無と種類によらず、どの関数も `setting` を持てる。
- 列を書かない矢印は要求を持たない。列の最後に `|e` を書くと開いた列になり、変数だけの列は `e String` と書く。列は集合として扱う。
- 本体の要求は本体の中の呼び出しの要求を合わせたもので、シグネチャの本体の矢印（等式の引数の数が n なら n 個目の矢印）の列に含まれなければならない。部分適用は要求を持たない。
- 要求を持つ関数も引数として渡せる。`List.map` などの組み込みの高階の関数は、渡された関数の要求をそのまま自分の要求にする。
- ハンドラは golem-driver だけが持ち、利用者は書けない。

Golem は同梱する Emet の命令に、呼び出す段階に応じた型付きエフェクトを渡す（[root ADR 0570](adr/0570-use-typed-driver-effects-for-emet-commands.md)）。
`@table` は用途付きの素材を読み、意味論 IR の表を返す。
`@import` は依存関係を集める段階で位置付きの取り込みを宣言し、原稿を評価する段階で公開名を登録する。
`@set` とフレームの内容変数は原稿内の値を登録または参照し、`@lang` は指定された言語で本体を評価する。
`@printings` はプロジェクトの刊行履歴と適用する体裁を取得する。
名前付きの注は原稿評価で定義と参照を登録し、注の番号は引き続き後段で決める。
組み込み用のエフェクトをその段階で処理できないときは、命令の位置に E05109 を出す。
上書きで選ばれた命令の要求は、その命令の呼び出し規則に従う。

静的な検査では、原稿評価用のハンドラを起動しない。
別の章に構文エラーがあるときも、取り込み先が判明し、変数の宣言が一つに定まれば、LSP は列挙した別名からその宣言の位置へ移動できる。

組み込みのコマンドを Emet で書き換えるのは、Golem が `.emet` で書いて同梱する形だけである（[root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)）。
同梱のソースは本体に埋め込んだ定数で、Golem の一つのビルドで一つに決まり、プロジェクトのファイル、`[functions.requires]`、プロジェクトの `.emet` は、同梱のソースとその型の検査の結果を変えない。
`manifest.toml` には、関数で組み込みのコマンドを上書きするキーが無く、`[functions]` の `requires` でないキーは G03136 になる。
書き手が組み込みのコマンドを取り替える手段は、名前を並べた `@import` と、プラグインの `overrides` と `block-overrides` だけである（「[定義の取り込み](#定義の取り込み)」）。
組み込みのコマンドを上書きできるかどうかと、名前を探す順は、そのコマンドの名前で決まり、実装の言語によらない。
同梱の Emet で実装したコマンドも、名前を探す順では「組み込みのコマンド」の位置にあり、上書きした名前の呼び出しは同梱の命令を一度も実行しない。
組み込みのコマンドを同梱の Emet に書き換えても、同じ入力から得る意味論 IR、diagnostics の列、依存関係、各ターゲットの出力のバイト列は変わらない。
同梱の命令の誤りは、利用者の関数の出力の誤り（E06104）と分け、原因ごとに一つのコードを出す。
組み込みのコマンドが呼ぶ同梱の関数を入口と呼ぶ。
同梱のソースが構文か型の検査を通らないときは E06130、呼ぼうとした入口が無いときは E06131、出力が意味論 IR の規則に反するときは E06132、ハンドラが負の評価の手数を返したときは E06133、入口を、その入口が返す種類（インラインかブロック）と違う種類の命令として呼んだときは E06134 である。
どれも原稿に書いた命令の位置に出す Golem の誤りで、メッセージは `Golem の誤りです。この入力を添えて報告してください` で終わる。

関数に読ませるファイルは、`manifest.toml` の `[functions.requires]` に並べる。

```toml
[functions.requires]
file = ["data/words.tsv", "data/terms.tsv"]
```

`[functions.requires]` は、golem-driver が次のように扱う。

- キーは要求の種類、値はその種類の要求の配列である。今のキーは `file` だけで、ほかのキーは G03101 とする。
- golem-driver は、関数を呼ぶかどうかによらず、プロジェクトを読み込む時点で `file` のファイルをすべて一度だけ読み、評価のあいだはその値を返す。先頭の BOM は読み飛ばし、CRLF は LF として読む。
- ないファイルは G03102、ルートの外のパスは G03003、大文字と小文字だけが違うパスは G03004、UTF-8 でないファイルは E05103、64 MiB を超えるファイルは E05105 とする。G03102、G03003、G03004 は、`file` の配列のその要素の始まりに出す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
- LSP は `file` のファイルを `@table` の表のファイルと同じ仕組みで監視し、変われば評価し直す。
- golem-driver は、`.gm` の `@import` と `[[filters]]` と `[[book-filters]]` から `import` でたどれるすべての `.emet` のシグネチャの `file` の要求を `[functions.requires]` と突き合わせ、ないものを E05104 とする。メッセージには `manifest.toml` に足す行を書く。

#### 本の設定を読む要求 `setting`

関数は、要求 `setting` で本の書字方向と縦組みの数の表記を読める（[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。
読む値は、Golem のライブラリのモジュール `Golem.Setting` の二つの引数の無い関数で、参照したときに要求が生じる（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。

```haskell
import Golem.Setting

pub data WritingMode = Horizontal | Vertical
pub data VerticalNumbers = Kanji | KanjiDigits | Tcy | Auto | AutoDigits
pub writingMode :: <setting "writing-mode"> WritingMode
pub verticalNumbers :: <setting "vertical-numbers"> VerticalNumbers
```

上の `pub` の行は、`Golem.Setting` が持つ型と値である。
値は、プラグインに渡す本の文脈（[docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)）と同じく、`style.toml` の `[page]` の `writing-mode` と `[numbers]` の `vertical` から作る。
`horizontal` は `Setting.Horizontal`、`kanji-digits` は `Setting.KanjiDigits` のように、`-` で区切った語の頭を大文字にしてつないだコンストラクタになる。
書いていなければ `Setting.Horizontal` と `Setting.Kanji` である。
値を文字列にせず閉じた型にするのは、綴りの誤りを型の検査で見つけるためである。

`setting` は、`[functions.requires]` に書かず、E05104 の対象にしない。
読むのは本が自身で決めた設定で、プロジェクトの外の入力を増やさないためである。
`[functions.requires]` に `setting` のキーを書けば G03101 である。

値は評価の前に `style.toml` から一つに決まり、ファイルと呼び出しの位置によらない。
評価の入口ごとの値は次のとおりである。

- `golem build`、`golem check`、LSP は、コマンド、式、フィルタ、区切り関数のどの入口にも、`style.toml` の値を渡す。
- `golem svg` は、`--style` で渡したファイルの値を、省いたときは組み込みの既定（横組みと漢数字）を渡す。
- `golem repl emet` は、起動したディレクトリによらず、組み込みの既定を渡す。REPL の式が持てる要求は `setting` だけである。

LSP は、読み込んだ `.emet` のどれかのシグネチャが `setting` を要求しているか、プラグインが本の文脈を宣言しているときに、`style.toml` を評価が読むファイルに加える。
`style.toml` が変われば、プロジェクトを評価し直す。

利用者の Emet には、`@set` の変数と `manifest.toml` の `[vars]` を読む要求が無い。
`@set` の変数は、同じ名前でもファイルと位置によって未定義か違う値になり、関数の結果が呼び出しの位置に依存するからである。
`[vars]` の値の型は `manifest.toml` を読まないと決まらず、`.emet` の型の検査が `.emet` の中で閉じなくなるからである。
どちらの値も、関数には引数で渡す（`[= book.total(vars.prices)]`）。
フィルタに渡したい値は、`[functions.requires]` に並べたファイルに書き、`File.read` で読む。
同梱の命令が `@set` の値を読むエフェクト `bindings` と本の文脈を読むエフェクト `context` は、利用者の `.emet` では使えず、書けば E05100 である。

### .gm から関数を使う

`.gm` は、`.emet` を `@import` で取り込む（[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)）。

```
@import functions/book.emet * as book

本体は[book.tax-included 1000]です。合計は[= book.total([1200, 800, 450])]円です。

@book.word-table data/words.tsv
  次の語を使います。
```

取り込みの規則は次のとおりである。

- 形は変数の取り込みと同じく、名前空間つきの `@import パス * as 名前空間` と、名前を並べた `@import パス { 名前, … }` の二つである（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。パス、ファイルの同一性、ルートの外の扱いは、`.gm` の `@import` と同じである。
- 名前空間つきで取り込んだ関数は、名前空間を通してだけ参照できる。名前空間を通すので、関数の名前は組み込みのコマンド、プラグインのコマンド、ほかの `.emet` の関数と重ならない。
- 名前を並べて取り込んだ関数は、名前空間なしで呼ぶ（`[tax-included 1000]`、`@word-table data/words.tsv`、`[= total(prices)]`）。名前の重なりは、「定義の取り込み」の節の規則でエラーにする。
- どちらの形でも、取り込んだ関数は `@import` を書いたファイルの中だけで、`@import` の行より後で見える。ほかのファイルで使うには、そのファイルでも `@import` を書く。
- 同じ `.emet` を多くのファイルが取り込んでも、読み込みと型の検査は一度だけ行う。
- `.emet` の読み込みか型の検査に誤りがあれば、誤りは `.emet` の中の位置に出す。そのときは、`.emet` の関数の呼び出しを何も出力せず、式、インラインのコマンド、ブロックコマンドの一つごとに G02279 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。今の実装では、`.emet` のどれか一つに誤りがあれば、すべての `.emet` の名前空間をこの扱いにするので、誤りの無い `.emet` の呼び出しにも G02279 が出る。

関数の種類は、`pub` の後ろの語で表す。
一つの関数には多くても一つの語を書き、二つ書けば構文の誤り（E01100）とする。

| 宣言 | 種類 | `.gm` からの使い方 |
| --- | --- | --- |
| `pub inline` | インラインのコマンド | `[book.tax-included 1000]` |
| `pub block` | ブロックコマンド | `@book.word-table data/words.tsv` |
| `pub filter` | フィルタ | `manifest.toml` の `[[filters]]` |
| `pub book` | 本のフィルタ | `manifest.toml` の `[[book-filters]]`（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)） |
| `pub fn` | 式の関数 | 式文脈の `[= book.total(prices)]` |
| `pub` | 公開した関数 | ほかの `.emet` だけ |

種類の語のある関数も、ほかの `.emet` からは普通の関数として呼べる。

命令文脈のコマンドの名前は、名前空間の語、`.`、コマンドの名前からなる形を許す。
`.` は一つだけで、`[a.b.c]` は構文の誤りである。
名前空間にない名前は、インラインなら G02022、ブロックなら G02009 とし、メッセージに名前空間を書く。
`.gm` の変数の取り込みの名前空間を通した名前は G02160 とする。

#### コマンドの名前

`.gm` に出すコマンドの名前は、種類の語の後ろに文字列で書ける。
`.emet` の識別子は `-` を持てないので、`-` を含む名前はこの形で書く。

```haskell
pub inline "tax-included" taxIncluded :: Nat -> Inlines
pub block "word-table" wordTable :: String -> Blocks -> Blocks
pub inline price :: Nat -> Inlines
```

- 文字列の名前は、`.gm` のコマンドの名前の規則（英小文字で始まり、英小文字、数字、`-` だけ）に従わなければならず、従わなければ E06100 とする。
- 文字列を省けば、関数の名前をそのまま使う。関数の名前が規則に従わなければ E06100 とし、メッセージに文字列で書く形を添える。
- 一つの `.emet` で二つの関数が同じ名前を出せば E06106 とする。インラインのコマンド、ブロックコマンド、フィルタは別の名前の空間にある。
- `pub fn` は式文脈から呼ぶので、関数の名前をそのまま使い、文字列を書けば E06107 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。

#### 引数の写し方

コマンドの引数は、組み込みのコマンドと同じく評価してから関数に渡す。
シグネチャの引数は、次の順に並べる。

1. 位置引数（`.gm` から渡せる型）
2. 可変長引数（`Varargs a`、多くても一つ）
3. キーワード引数（`(名前 :: 型 = 既定の値)`）
4. インラインのコマンドの散文スロット（`Inlines`）か、ブロックコマンドの本体（最後の `Blocks`、多くても一つ）

`.gm` の値は、次の表のとおりに `.emet` の型に写す。

| `.gm` の値 | `.emet` の型 |
| --- | --- |
| 自然数、整数、有理数 | `Nat`、`Int`、`Rat`（狭い数は広い数に広がる） |
| 文字列（語を含む） | `String` |
| `Symbol` のリテラル | `Symbol` |
| 真偽値（語の `true` と `false` を含む） | `Bool` |
| 配列 | `List a`（要素がすべて `a` に写せる場合） |
| 取り込んだ公開構築子と欄の値 | すべての欄を渡せる公開データ型 |

連想配列、範囲、`nil` は渡せない。
シグネチャと呼び出しの誤りは次のとおりで、どの誤りでも関数を呼ばない。

- 関数の型、`Maybe a`、`Char`、組、`Inline`、`Block` の引数は、`.gm` から渡せないので、`pub inline`、`pub block`、`pub fn` に書けば E06102 とする。
- `Inlines` と `Blocks` を位置引数の前に置くと、引数の並びの誤りの E06108 とする。インラインのコマンドでない関数の `Inlines` と、ブロックコマンドでない関数の `Blocks`（`pub fn` のものを含む）は E06109 である（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- 最後の引数が `Blocks` のブロックコマンドは、本体を受け取る（「続けて書いたブロックコマンドと本体」の節）。そうでないブロックコマンドに字下げした本体を書けば G02123 とする。
- 位置引数の数がシグネチャと合わなければ G02120、可変長引数を持つ関数で位置引数が可変長引数の前の数より少なければ G02120 とする。
  原稿からのコマンド呼び出しで必須の位置引数が足りないときは、呼び出しの末尾に、不足した引数ごとの G02120 を宣言順に出す。
  メッセージには引数が何番目かを書く（[Golem ADR 0351](./adr/0351-prove-parser-formatter-round-trips.md)）。
- 値の型が写せなければ G02121 とし、メッセージに何番目の値か（キーワード引数ならその名前）と、求めた型と、渡した値の型を書く。
- 散文スロットの数が合わなければ G02122 とする。

キーワード引数は、Koka の名前付きの引数にならい、シグネチャの引数の位置に括弧で囲んで書く。

```haskell
pub inline price :: Nat -> (tax :: Bool = True) -> ("unit-name" :: String = "円") -> Inlines
price n tax unit = Inline.text (String.fromNat n ++ unit ++ (tax ? "（税込）" : ""))
```

- 型の上では名前のない引数と同じ一つの矢印であり、等式では位置で受け取る。名前と既定の値は `.gm` から呼ぶときにだけ使う。
- 名前は `.gm` のキーワード引数の名前で、`-` を含む名前は文字列で書く。規則に従わない名前は E06100 とする。
- `pub fn` のキーワード引数の名前は `[a-z][a-z0-9]*` の識別子に限る。文字列で書いた名前（中身が識別子の規則に従う `("tax" :: Bool = True)` も含む）は E06107、識別子の規則に合わない名前は E06100 とする。`.emet` の名前と式の名前を一つにするためである（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
- 既定の値は、その型のリテラルに限る。既定の値のないものと型に合わない既定の値は E06110、位置引数か可変長引数の前と散文スロットか本体の後ろの位置の誤りは E06108、`pub inline`、`pub block`、`pub fn` でない関数のキーワード引数は E06103 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。`pub fn` には散文スロットと本体が無いので、キーワード引数は引数の並びの最後になる。
- `.gm` で省いたキーワード引数は既定の値を受け取る。シグネチャにないキーワード引数は G02119、同じキーワード引数を二度書けば G02077 とする。
- `.emet` の中から呼ぶときは、キーワード引数も位置で渡す（`price 1000 True "円"`）。

可変長引数は `Varargs a` と書き、`List a` と同じ型である。

```haskell
pub inline tags :: String -> Varargs String -> Inlines
tags sep words = Inline.text (String.join sep words)
```

- `.gm` から呼ぶと、残りの位置引数をすべてリストにして受け取る。一つもなければ空のリストである。
- 二つ書けば E06111、位置引数の最後でない位置（位置引数の前、キーワード引数の後ろ）に書けば E06108 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- `Varargs` は `pub inline`、`pub block`、`pub fn` の引数にだけ書ける。ほかのシグネチャ、戻り値、データ型の欄、型の別名に書けば E06105 とする。
- `.emet` の中から呼ぶときはリストを渡す。

#### 式文脈からの呼び出し

`pub fn` の関数は、式文脈から `名前空間.名前(引数, ...)` と呼ぶ。

- 引数は位置引数と可変長引数の写し方に従う。
- キーワード引数は、括弧の中の位置引数の後ろに `名前=式` と書く（`[= book.yen(1000, tax=false)]`、[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。書かなかったキーワード引数は既定の値を受け取り、関数にはシグネチャの順に位置で渡す。キーワード引数の後に位置引数を書けば G01019 とする。
- シグネチャにない名前は G02119 とし、位置は名前の範囲である。同じ名前を二度書けば、二度目から G02077 とする。値の型が写せなければ G02121 とし、位置は値の範囲である。組み込みの関数とデータ型の構成子にキーワード引数を書けば G02119 とする。
- 一つの呼び出しの誤り（G01019、G02077、G02119、G02120、G02121）は、呼ぶ前に分かるものをすべて出し、一つでもあれば関数を呼ばない。
- 意味論 IR の CBOR では、呼び出しを `[8, span, tstr, [* expr], [* [span, tstr, expr]]]` と書く。キーワード引数の span は名前の始まりから値の終わりまでで、名前の範囲は始まりに名前の UTF-8 のバイト数を足して求める（[root ADR 0618](adr/0618-give-keyword-arguments-of-expression-calls-a-span.md)）。
- 戻り値は表の逆向きに `.gm` の値に写す。写せない戻り値は E06101 である。
- 型引数は呼び出しの実引数と、呼び出しの結果に求められる型から決める。型を確定できないときは G02121 とする。 [root ADR 0583](adr/0583-type-closed-choices-and-style-symbols.md)
- 式の型の推論（評価の前の解析）は、`pub fn` の戻り値の型を使う。
- `pub fn` でない関数の名前を式文脈に書けば G02100 とし、メッセージにその関数の種類を書く。
- 関数は S0 でだけ呼ぶので、`doc` を参照する引数は遅延させず、`doc` の未定義の名前空間（G02002）とする。

#### 意味論 IR のデータ型

Golem のライブラリのモジュール `Inline` と `Block`（`import Golem.Inline`、`import Golem.Block` で取り込む）が、意味論 IR を表すデータ型を持つ。
コンストラクタの範囲は、プラグインとの ABI のシリアライズ形式（「シリアライズ形式」の節）と同じである。
Emet のスタイル名と塗りの名前の欄は `Symbol` を取り、意味論 IR に保存するときは名前の文字列に写す。 [root ADR 0583](adr/0583-type-closed-choices-and-style-symbols.md)
`Inline.Kenten` の形は `Maybe Inline.KentenShape` である。
既存の文字列指定は、組み込みの構築子やスタイル関数を直接呼ぶときに同じ名前や形に変換する。
`Inlines` は `List Inline.Inline`、`Blocks` は `List Block.Block` の別名である。
散文スロットと本体で受け取った `Inlines` と `Blocks` も、パターンマッチで中を読める。

```haskell
import Golem.Inline

firstWord :: Inlines -> Inlines
firstWord (Inline.Text s : _) = Inline.text s
firstWord _ = []
```

IR のうち、データ型の欄に出さないものと、関数が返した値の検査は次のとおりである。

- ソースの位置、同じ範囲のノードの中での順番（[root ADR 0810](adr/0810-tell-nodes-at-the-same-place-apart.md)）、ブロックのラベルと言語（[docs/adr/0187](adr/0187-inline-language-switch.md)）、注の番号、コードの行の原稿の範囲（[docs/adr/0218](adr/0218-page-starts-inside-code-blocks.md)）はデータ型の欄に出さない。関数が作ったコードの行は、原稿の範囲を持たない。受け取ったまま返したノードは元の値を保ち、関数が作ったブロックは言語を持たず外のブロックの言語を受け継ぐ。関数が作ったノードは、コマンドと式では呼び出しの位置を持ち、フィルタでは下の「フィルタが作ったノードの位置」の規則で位置を決める。関数が作った注の番号は S1 が付け直す。
- 遅延した値（`Inline.Deferred`）は中身の読めない値で、関数はそれを返すか動かすことしかできない。
- 意味論 IR の不変条件（ルビの中のルビなど）は型で防がず、返した時点で `Golem.Doc.Validate` で検査し、違反は E06104 とする。通常の公開ブロック関数の出力は、プラグインのブロックコマンドと同じく `validateCommandBlocks` で検査する。結果の最上位の `Separator` だけは文書の最上位として検査し、ほかは最上位でないブロックとして扱う。見出し、一覧の出力、改ページ、改ページの制御、行アキを作れば E06104 とする。区切りの定義として呼ぶ引数のない公開ブロック関数に限り、結果の最上位の行アキを許す。入れ子の行アキと、深さによらず区切りは E06104 で拒否する。公開ブロック関数は、`Blocks` の最上位に、`web` を持たず `source` が `data:image/svg+xml,` で始まる図版を返せる（[root ADR 0439](adr/0439-benchmark-path-drawing.md)。扱いは「[Emet のブロックコマンドが返す SVG の図版](#emet-のブロックコマンドが返す-svg-の図版)」）。それ以外の図版（プロジェクトのファイルを指すもの、ほかの形式の `data:` のもの、`web` を持つもの、箇条書きと定義リストの中のもの、区切りの定義が返すもの）と、フィルタが作った図版は E06104 とする。Emet の関数（ブロックコマンドでないもの）は図版を作れない。
- 関数が返した段落スタイル（G02047）、文字スタイル（G02018）、スウォッチ（G02017）、圏点の形（G02039）、書誌のキー（G02021）は、組み込みのコマンドと同じく検査する。形のない圏点（`Kenten Nothing`）は `style.toml` の既定の形になる。

##### 地の文の出どころの表

原稿から作る地の文は、地の文の文字の位置から原稿の範囲への対応の表（出どころの表）を、データ型の欄の外に持つ（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
表は文字列を区間に分け、区間ごとに原稿の範囲を持つ。
文字は Unicode のスカラー値で数える（`String.length` と同じ）。
区間は次の三つの種類のどれかである。

- 一対一の区間：原稿の字句と文字が一対一に対応する。一文字ずつ原稿の一文字に写す。
- 字句の区間：エスケープ（`\#` など）や文字参照のように、一つの字句から一つの文字を作る。その文字を元の字句の全体の範囲に写す。
- ノードの区間：字句を持たない文字（式の値など、評価が足した文字）。その文字を含むノードの範囲に写す。

段落の中の改行は文字を作らずに捨てる（「[段落内の改行](#段落内の改行)」）ので、表に区間を持たない。
改行の前後の文字は、それぞれの行の原稿の範囲に写り、改行をまたぐ文字の並びの範囲は、改行を含む。

隣り合う地の文は、構文木のインラインの並びと、評価したインラインの並びで、一つの地の文に結ぶ。
結ぶ処理は、隣り合う地の文の連なりのそれぞれを、一度に一つの地の文にする（[root ADR 0617](adr/0617-join-neighbouring-texts-in-one-pass.md)）。
地の文ではないインラインは元の位置に残り、地の文が一つだけの連なりはそのまま残る。
二つ以上の地の文の連なりを結んだ地の文は、次のとおりである。

- 文字列は、連なりの地の文を順につないだものである。
- 範囲のファイルは 1 番目の地の文のもの、始まりは 1 番目の地の文の始まり、終わりは最後の地の文の終わりである。結んだ範囲は、借りた位置の印を持たない。
- 出どころの表は、各地の文の表を順に並べたものである。文字列に合う表を持たない地の文は、その地の文の範囲を指す一つのノードの区間を表にする（空の地の文は区間を持たない）。ただし、構文木の並びを結ぶときは、表を持たず、文字列のバイト長が範囲の長さと等しい地の文（原稿のとおりに書いた地の文）を、一対一の区間にする。

評価したインラインの並びを結ぶときは、範囲も検査する。
1 番目の地の文の始まりが負か、2 番目より後のどれかの地の文の終わりが 1 番目の始まりより前なら、Golem は内部の誤りとして止まる。
フィルタの後の正規表現のスタイルと `initial-style` は、地の文を分けるときに表も同じ位置で分け、文字列を変えない。
どの区間もファイルの先頭には写さない。
出どころの表は、意味論 IR の比較と、PDF、HTML、EPUB などの成果物には入らない。
同じ原稿からは同じ表を作る。

##### 位置の値 `Span`

`Inline` の中身の読めない型 `Span` は、原稿の範囲か、範囲を持たない空の Span のどちらかである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
`Span` の値は、次の組み込みでだけ作る。

- `Inline.spanOf :: Inline -> Nat -> Nat -> Span`：`Inline.spanOf t s e` は、地の文 `t` の `s` 文字めから `e` 文字めの手前までの文字が写る範囲の、最小の始まりから最大の終わりまでを返す。`s` と `e` が等しいときは長さ 0 の範囲を返し、その場所は、`s` が文字列の長さより小さいときは `s` 文字めが写る範囲の始まり、`s` が文字列の長さと等しく 0 より大きいときは最後の文字が写る範囲の終わり、文字列が空のときは `t` の原稿の位置の始まりである。`t` が地の文でないときは `t` の原稿の位置を返す。`t` が原稿の位置を持たないとき（借りた位置だけを持つときを含む）は空の Span を返す。
- `Inline.spanOf` の `s` が `e` より大きいか、`e` が文字列の長さを超えるときは、G02355（エラー）とし、評価を止める。G02355 の主の位置は `spanOf` を呼んだ式の `.emet` の範囲で、`t` が原稿の位置を持つときは、それを副の位置に一つ持つ。
- `Block.spanOf :: Block -> Inline.Span`：ブロックの原稿の位置を返す。持たないときは空の Span を返す。

`Inline.at :: Inline.Span -> Inline -> Inline` と `Block.at :: Inline.Span -> Block -> Block` は、ノードの原稿の位置を与えた `Span` にして返す。
空の Span を与えたときは、ノードをそのまま返す。
地の文に `at` を当てたときは、出どころの表を、文字列の全体を与えた範囲に写す一つのノードの区間に替える。
`at` で付けた範囲は、原稿の位置として扱う。
`at` を何度か当てたときは、最後に当てた範囲を使う。

##### フィルタが作ったノードの位置

Emet の評価器は、コンストラクタを当てて作った `Inline` と `Block` の値に、そのコンストラクタの式の `.emet` の範囲（構成の位置）を付ける（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
組み込みの関数の中で作った値は、それを呼んだ `.emet` の式の範囲を構成の位置にする。
プラグインのフィルタの出力では、ホストが、原稿の位置を持たないノード（位置がファイルの先頭のもの）に、そのフィルタを並べた `[[filters]]` の項目の `plugin` の値の位置を構成の位置として付ける。
構成の位置は、Emet のプログラムとプラグインからは読めない。

フィルタの出力を意味論 IR に読み戻すとき、原稿の位置を持たないノードの位置は次のとおりに決める。
この規則は、フィルタの出力だけに当てる。

1. 文書を前から順にたどる順（祖先は子孫より前）で、そのノードより前にあり、原稿の位置を持つ最も近いノードの範囲を持つ。
2. 前にそのようなノードが無いときは、後ろにある最も近いノードの範囲を持つ。
3. 文書のどのノードも原稿の位置を持たないときは、意味論 IR の範囲はファイルの先頭のままにし、そのノードについての diagnostic の主の位置を構成の位置にする。

1 と 2 で決めた範囲（借りた位置）は、原稿の位置ではない。
ノードは、借りた位置であることの印と構成の位置を、出どころの表と同じくデータ型の欄の外に持つ。
1 と 2 のノードについて出る diagnostic は、副の位置に構成の位置を「フィルタがこのノードを作った」という説明とともに一つ持つ。

フィルタを続けて当てるときは、前のフィルタの出力を読み戻した文書を次のフィルタに渡す。
借りた位置を持つノードは、次のフィルタには原稿の位置を持たないノードとして渡り、`Inline.spanOf` と `Block.spanOf` は空の Span を返す。
次のフィルタがそのノードを作り直さずに返したときは構成の位置を保ち、読み戻すときに 1 から 3 の規則をもう一度当てる。
作り直したときは、構成の位置は次のフィルタのものになる。
次のフィルタがプラグインのときは、ホストは借りた位置を持つノードを、ファイルの先頭の範囲で渡す。

同じ範囲を借りたノードも、それぞれの番号、目次の項目、ページを持つ（[root ADR 0810](adr/0810-tell-nodes-at-the-same-place-apart.md)）。
文書の組み立て（S1）の前に、本の全体を文書の順にたどり、見出し、一覧の出力、図版、コード、表、定理の段落、ディスプレイの数式とその行、索引の印、チャネルの項目、引用、注に、範囲ごとの順番を 0 から振る。
順番は、ノードの種類が違っても、`chapters` に同じファイルを二度並べても、続けて数える。
一回の呼び出しが返した複数のブロックも、同じ範囲を持つので、この順番で区別する。
順番は組み立てと組版の中でノードを区別するためだけに使い、diagnostic、ソースマップ、プラグイン、Emet のプログラムには渡さない。

HTML と EPUB で、ラベルのない見出しの `id` は `h-<ファイル>-<始まり>`、索引の印の `id` は `i-<ファイル>-<始まり>` である。
一つの文書で同じ名前になる `id` は、二つめから末尾に `-2`、`-3` と付ける。
チャネルの項目の `id` も同じに扱う。

##### 隠れた欄を受け継ぐ `inherit`

`Block.inherit :: Block -> Block -> Block` と `Inline.inherit :: Inline -> Inline -> Inline` は、作り直したノードに元のノードの隠れた欄を付ける（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。
`inherit old new` は、次の順に判定する。

1. `old` が原稿の位置を持たないとき（フィルタが作ったノードと、借りた位置だけを持つノード）は、`new` をそのまま返し、diagnostic を出さない。
2. `old` と `new` のコンストラクタが違うときは、G02353（エラー）を `old` の位置に出し、`new` をそのまま返す。ラベルが別の種類のノードに移ると、参照の先の意味が変わるためである。
3. それ以外のときは、`new` の欄に、`old` の隠れた欄のすべて（原稿の位置、ラベル、言語、注の番号、図版のアウトラインと配置、表スタイルの名前）を付けて返す。

地の文どうしの `Inline.inherit` は、二つの文字列が等しいときは `old` の出どころの表を保つ。
文字列が違うときは、`new` の文字列の全体を `old` の原稿の位置に写す一つのノードの区間にする。

##### 記号の名前 `Symbol.name`

組み込みのモジュール `Symbol` の `Symbol.name :: Symbol -> String` は、記号を意味論 IR に保存するときの名前の文字列を返す（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。
`==` が認める型は変わらず、記号は `Symbol.name` の文字列で比べる。

##### フィルタからのコマンドの呼び出し `Inline.call`

`Inline.call :: Span -> String -> List Inline.Arg -> <command> List Inline` は、フィルタを当てているファイルの評価の文脈で、インラインのコマンドをその場で呼び、結果のインラインの一覧を返す（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。
`Inline.Arg` は、語の位置引数 `Inline.Word String` と、語のキーワード引数 `Inline.Keyword String String` の二つのコンストラクタを持つ。
語は、`.gm` の原稿の引数の語と同じく読む。
名前解決は原稿の中の呼び出しと同じで、`@import` の関数とプラグインによる上書きも当たる。
結果は意味論 IR のインラインなので、フィルタは結果を調べられる。

`Inline.call` は要求 `command` を持ち、そのハンドラはフィルタを当てるときにだけドライバが渡す。
ハンドラの無い文脈で呼んだときは E05109 とする。
`pub inline`、`pub block`、`pub fn` の関数の型が要求 `command` を持つときは E05110 とする（「[関数の要求](#関数の要求)」）。

`Inline.call sp name args` の評価は、次のとおりである。

- 評価の前に、原稿の呼び出しと同じ検査（ブロックのコマンドの名前、知らない名前、引数の数）をこの一つの呼び出しに行う。誤りは原稿の中と同じコードの diagnostic として `sp` に出し、誤りがあればコマンドを評価せずに空の一覧を返す。
- 見出しの外の呼び出しとして、フィルタの前に確定した評価の状態から評価する。同じフィルタの前の呼び出しが足した名前の使用の記録は、加えた状態から始める。
- 呼び出しの後の状態のうち、名前の使用の記録（`stRefs`、`stNsRefs`、`stListedRefs`）の変化は残す。使われていない取り込みの検査（G05003）は、フィルタの後の使用の記録で行うので、`Inline.call` で上書きの関数を使った取り込みは使われたと数える。
- 呼び出しが足した diagnostic は、呼び出しの diagnostic として、フィルタの diagnostic の並びに呼んだ順に入る。原稿の中の呼び出しなら呼び出しの範囲に出る diagnostic は `sp` に出す。呼ばれた Emet の関数の実行時の誤りのように `.emet` の位置に出る diagnostic は、主の位置をそのままにし、副の位置に `sp` を「Inline.call の呼び出し」という説明とともに一つ足す。
- `sp` が空の Span のときは、`sp` の代わりに `Inline.call` を呼んだ式の `.emet` の範囲を使う。
- 手数の欄は呼び出しのあいだだけのもので、呼んだ関数が Emet の関数のときの手数はフィルタの手数に足し、フィルタの上限で止める。
- 呼び出しがほかの状態の欄（注の番号と本体、注の参照、図版の画像、図形の表など）を変えたとき、または結果が注を含むときは、変化とその呼び出しの diagnostic を捨て、G02354（エラー）を `sp` に一つ出し、空の一覧を返す。これらの欄は、フィルタの前に確定したものとして後の段が読む。

`Inline.call` を使うフィルタは、wasm のプラグインとしてはそのまま配れない。

##### Emet の実行の誤りの位置

手数の上限（E04100）、末尾でない呼び出しの深さの上限（E04101）、`where` の束縛の循環（E04102）は、主の位置を、上限を超えたとき（E04102 では循環を見つけたとき）のスタックで位置を持つ最も内側の段の式の `.emet` の範囲にする（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
位置を持つ段が無いときは、実行中の関数の宣言の `.emet` の範囲にする。
副の位置には、呼び出しの元を「呼び出しの元」という説明とともに一つ置く。
呼び出しの元は、原稿の中の呼び出しではその呼び出しの位置、フィルタではそのフィルタを並べた `[[filters]]` の項目の `filter` の値の位置である。
`pub fn` の戻り値を `.gm` の値に写せないときの E06101 は、呼び出しの位置に出し、`pub fn` の宣言の `.emet` の範囲を副の位置に一つ持つ。

#### フィルタ

`pub filter` の関数は、プラグインのフィルタと同じく、一つのファイルの評価済みの文書を受け取り、書き換えた文書を返す。
型は `Blocks -> Blocks` か、要求の列を付けた `Blocks -> <...> Blocks` でなければならず、違えば E06101 とする。

```toml
[[filters]]
function = "functions/ruby.emet"
filter = "first-ruby"
files = ["chapters/01.gm", "chapters/02.gm"]
```

- `[[filters]]` に `function`（`.emet` のパス）と `filter`（宣言の文字列の名前か関数の名前）を書く。`plugin` と `function` はどちらか一方だけを書き、両方かどちらもなければ G03001 とする。
- プラグインのフィルタと `.emet` のフィルタは、`[[filters]]` の宣言の順に一つの並びとして当てる。
- `function` の `.emet` がなければ G03002、ルートの外なら G03003 とし、位置は `function` の値の始まりである。`.emet` にそのフィルタがなければ G03141 とし、位置は `filter` の値の始まりである（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
- 手数の上限は `1 億 + 10000 × フィルタを当てる .gm のバイト数` である。
- 返した文書は `Golem.Doc.Validate` で検査し、違反は E06104 とする。E06104 は誤りのノードごとに一つ、そのノードの位置（「フィルタが作ったノードの位置」の規則で決めた位置）に出す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
- フィルタを当てた後の名前の検査（G02017、G02018、G02021、G02039）は、名前を使ったノードごとに一つの diagnostic を、そのノードの位置に出す。段落スタイルと表のスタイルの検査（G02047、G02288、G02318）は、ブロックの範囲に出す。
- フィルタの関数が警告を出す組み込み（`Inline.unknownEmojiShortcodeAt` の G02348、`Inline.malformedNumberSugar` の G02350、`Inline.malformedRubySugar` の G02351）を呼んだときは、その警告を、渡された `Span` の範囲に出す。空の Span のときは、組み込みを呼んだ式の `.emet` の範囲に出す（[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)、[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。

#### 本のフィルタ

`pub book` の関数は、本のフィルタである（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。
`pub filter` の関数（ファイルのフィルタ）は一つのファイルの文書しか見られないので、本の全体で最初に出た語にだけルビを振ること、すべての章の用語を集めて巻末に一覧を作ることを書けない。
本のフィルタは、すべての章のファイルの S0 の結果を一度に受け取り、書き換えた結果を返す。

```haskell
pub book "glossary" glossary :: List Blocks -> <file "data/terms.tsv"> List Blocks
```

```toml
[[book-filters]]
function = "functions/glossary.emet"
filter = "glossary"
```

型と宣言の規則は次のとおりである。

- 型は `List Blocks -> List Blocks` か、要求の列を付けた `List Blocks -> <...> List Blocks` でなければならず、違えば E06101 とする。キーワード引数は E06103、可変長引数は E06105 とする。
- 名前の規則はフィルタと同じである（E06100、E06106）。本のフィルタは、フィルタとは別の名前の空間を持つので、同じ名前の `pub filter` と `pub book` は誤りでない。
- 要求は `command` のほかのどれも持てる。`command` を持てば E05110 とする。本のフィルタを呼ぶ段には、原稿のコマンドを呼ぶハンドラが無いからである。要求のハンドラは、同じビルドの S0 のハンドラと同じ値を返す。
- `pub book` の関数も、ほかの `.emet` からは普通の関数として呼べる。

`manifest.toml` の宣言の規則は次のとおりである。

- `[[book-filters]]` の項目は、`function`（`.emet` のパス）と `filter`（本のフィルタの名前）だけを持ち、どちらも必ず書く。欠けたキーは G03135、`files` と `plugin` を含むほかのキーは G03136 とする。
- `function` の `.emet` が無ければ G03002、ルートの外なら G03003 とし、位置は `function` の値の始まりである。`.emet` にその名前の `pub book` が無ければ G03141 とし、位置は `filter` の値の始まりである。名前が `pub filter` を指すときは、文言に `[[filters]]` に書くことを添える。逆に `[[filters]]` の `filter` が `pub book` を指すときも G03141 とし、文言に `[[book-filters]]` に書くことを添える。
- `[[book-filters]]` の `.emet` は、`[[filters]]` の `.emet` と同じく、ビルドで読み込み、型を検査する。

本のフィルタの当て方は次のとおりである。

- 入力は、章の並びのファイルの S0 の結果のブロックの並びを、`manifest.toml` の章の順（入れ子の配列を平らにした順）に並べた一覧である。ファイルのパスとメタデータは入力に含めない。
- 出力の `k` 番めの要素を、`k` 番めのファイルの文書とする。要素の数が入力と違えば E06120 とする。ブロックをほかのファイルの要素へ移してよく、要素を空のブロックの並びにしてもよい。移したノードは原稿の位置を保つ。
- 本のフィルタは、すべての章のファイルの S0 を終えた後、区切りの名前の解決と S1 の前に、`[[book-filters]]` の宣言の順に一つずつ、ビルドごとにちょうど一回呼ぶ。`i` 番めの入力は `i - 1` 番めの出力である。並列にはしない。
- S0 にエラーがあれば、本を作らないので、本のフィルタは呼ばない。
- 本のフィルタが失敗したとき（Emet の実行の誤り、E04103、E06104、E06120）は、その diagnostic を出し、その後の本のフィルタを当てず、前の本のフィルタの出力も捨てて、S0 の結果の章の並びで S1 を続ける。
- 手数の上限は `1 億 + 10000 × 章の並びのファイルのバイト数の和` であり、本のフィルタごとに一つずつ持つ。返した値の延べの大きさの上限も同じ値である（E04103、[root ADR 0612](adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)）。

本のフィルタの出力の各要素は、その要素のファイルの文書として、フィルタの出力と同じ検査を受ける。

- 次の四つは E06104 とし、誤りのノードごとに一つ、そのノードの位置に出す。意味論 IR の不変条件の違反、入力に無かった図版、パスの宣言、パスの番号の誤り（そのファイルの形の表に無い番号と、同じ番号の二つめ）である。パスの宣言は、入力にあったかによらず誤りとする。
  ノードの位置は「フィルタが作ったノードの位置」の規則を要素ごとに当てて決め、規則の「文書」と「ファイルの先頭」はその要素のファイルのものである。
- すべての本のフィルタを当てた後に、名前の検査（G02017、G02018、G02021、G02039）、段落スタイルと表のスタイルの検査（G02047、G02288、G02318）、表のスタイルの名前を外すことと圏点の既定の形を補うことを、要素ごとにそのファイルのスタイルと評価の文脈で当てる。これらの diagnostic は失敗として扱わず、出力を使い続ける。
- ラベルの重複（G04001）は、今のとおり S1 が本の全体について調べる。
- 正規表現のスタイルと先頭の文字のスタイルは、本のフィルタの出力に当て直さない。本のフィルタが新しく作った地の文には、これらのスタイルは当たらない。
- E04100、E04101、E04102、E04103 は `.emet` の位置に出し、副の位置に `[[book-filters]]` の項目の `filter` の値の位置を一つ置く。E06120 は `filter` の値の位置に出し、副の位置に `pub book` の宣言を一つ置く。

本のフィルタは S1 の前に動くので、章番号、ラベルから引く題と番号、ページ番号を読めない。
遅延した値は中身の読めない `Inline.Deferred` として渡り、本のフィルタはそれを返すか、別の位置に置くことしかできない。
本のフィルタが作った見出し、ラベル、注、区切り、マスターページは、その後の段で番号を得て、名前を解決する。

#### 評価の段階

関数は、プラグインのコマンドとフィルタと同じく、ファイル内評価（S0）で呼ぶ。
本のフィルタは、区切りの定義の関数と同じく S0 の後、S1 の前に呼び、本の全体を一度に受け取る（「本のフィルタ」）。
関数は純粋であり、`file` の要求の値も一回のビルドで一つに決まるので、ファイルを並列に評価しても結果は変わらない。
`.emet` は `.gm` としては評価しない。

LSP は、プロジェクトの使う `.emet` を `@table` の表のファイルと同じ仕組みで監視し、`.emet` が変われば、それを使う `.gm` を評価し直す。
そのほかに LSP は、`.emet` について次の機能を持つ。

- diagnostics：読み込み、型の検査、宣言の誤り（E06100 から E06111）、lint（E07100 から E07102）を `.emet` の位置に出す。
- 補完：`.emet` の中では、次の名前を出す。
  - その位置で見える名前。パターンの変数と `where` の束縛、最上位の宣言、`import` した `.emet` の公開された名前、言語の核のモジュールの名前がこれにあたる。そのファイルが取り込んだ Golem のライブラリのモジュールの名前と、シグネチャの中ではその別名、組み込みの型とコンストラクタも含む。
  - 組み込みのモジュールの名前と `.` の後ろでは、そのモジュールの名前。
  - 要求の列の中では、要求の種類。

  Golem のライブラリのモジュールの名前と `.` の後ろ（`Inline.`）は、そのファイルが取り込んでいるときだけ出す。`import Golem.` の後ろでは、Golem のライブラリのモジュールの名前（`Inline`、`Block`、`Layout`、`Pdf`、`File`、`Setting`）を出す（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)）。要求の列の中で出す種類は `file`、`command`、`setting` である（[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。`.gm` では、`@import` した名前空間と `.` の後ろで、命令文脈のインラインのコマンド（`[book.`）、行頭のブロックコマンド（`@book.`）、式文脈の `pub fn`（`[= book.`）を出す。コマンドの引数の値と、式文脈の `pub fn` のキーワード引数の値の頭では、その引数が求める公開のデータ型の構成子だけを出す（[root ADR 0613](adr/0613-keyword-arguments-in-expression-calls.md)）。
- 宣言への移動：`.gm` のコマンドと式の関数の名前から `.emet` の宣言へ、`.emet` の中の名前から同じ `.emet` か `import` した `.emet` の宣言へ移る。
- 参照の検索：`.emet` の関数の名前から、それを呼ぶ `.gm` の箇所を一覧にする。
- ホバー：`.gm` の関数の名前の上では、要求を含むシグネチャを、`.emet` の中の関数の名前の上ではその型を表示する。`.emet` の局所の名前（等式と `case` の選択肢のパターンの変数、`where` の束縛）の上では、束縛の位置でも出現の位置でも、その名前の型を表示する（[docs/adr/0170](adr/0170-emet-editor-support.md)）。
- 整形：`.emet` を `golem fmt` と同じ規則で整形する。
- 色付け：`textDocument/semanticTokens/full` で `.emet` のトークンを返す（[docs/adr/0170](adr/0170-emet-editor-support.md)）。
- アウトライン：`textDocument/documentSymbol` で `.emet` の最上位の宣言の木を返す（[docs/adr/0170](adr/0170-emet-editor-support.md)）。
- 名前の変更：`textDocument/rename` で `.emet` の名前を変える（[docs/adr/0170](adr/0170-emet-editor-support.md)）。
- インレイヒント：`textDocument/inlayHint` で `tett23/emet` の型ヒントを中継し、種別を `Type`、ラベルと（ある場合のみ）ツールチップを返す（[root ADR 0753](adr/0753-relay-emet-inlay-hints-in-lsp.md)）。開いている仮想ファイルの内容を優先して計算し、ネゴシエーションした位置の単位（UTF-8 または UTF-16）で範囲とヒントの列位置を変換する。末尾に注入した prelude 行の範囲外にあるヒントは除外し、非 `.emet` 文書、未登録の URI、および構文エラーなどの失敗時には空配列を返す。

`.emet` の色付けは、`.gm` と同じく、要求の時点のエディタの内容から別のスレッドで作り、改行をまたぐトークンを行ごとに分ける。
型は、ロスレスな構文木のトークンの種類と、その上のノードだけで決め、型の検査の結果は使わない。
入力の途中で型の検査が通らない間も、色が変わらないようにするためである。

| `.emet` の要素 | 型 |
| --- | --- |
| コメント | `comment` |
| 予約語（`pub`、`inline`、`block`、`filter`、`book`、`fn`、`data`、`type`、`import`、`where`、`case`、`of`、`otherwise`） | `keyword` |
| シグネチャと等式の先頭の関数の名前、`where` の束縛の名前 | `function`（修飾子 `declaration`） |
| 関数の適用の先頭の名前（`f x` の `f`、`List.map xs` の `map`） | `function` |
| ほかの小文字の名前（`case` の選択肢のパターンの変数、レコードの欄の名前を含む） | `variable` |
| 等式の引数のパターンの変数、キーワード引数の名前 | `parameter` |
| 型の名前（シグネチャ、`data`、`type` の中の大文字の名前） | `type`（宣言する名前は修飾子 `declaration`） |
| 型の変数、要求の変数 | `typeParameter` |
| コンストラクタ（式とパターンの中の大文字の名前） | `enumMember`（`data` で宣言する名前は修飾子 `declaration`） |
| 名前の前の組み込みのモジュールの名前と `.`（`List.`、`Inline.`）、`import Golem.Inline` のモジュールの名前（[root ADR 0616](adr/0616-import-the-golem-library-of-emet-explicitly.md)） | `namespace` |
| 文字列、文字（`import` のパス、`pub inline` などの文字列の名前、要求のパスを含む） | `string` |
| 数 | `number` |
| 演算子、`=`、`->`、`::`、ガードと `data` の `\|`、三項演算子の `?` と `:` | `operator` |
| 要求の列の `<`、`>`、`\|` と種類の `file` | `macro` |

括弧、角括弧、波括弧、カンマ、パターンの `_` には、トークンを作らない。
構文の誤りのあるファイルでは、誤りの前の部分のトークンだけを返す。
誤りの前の部分の決め方は、golem-emet の仕様書に書く。

アウトラインは、エディタの今の内容から、次の表の記号の木として作る。

| 宣言 | 記号の種類 | 子 |
| --- | --- | --- |
| 関数（シグネチャと等式） | `Function` | `where` の束縛（引数を取るか、シグネチャが矢印の型なら `Function`、ほかは `Variable`） |
| データ型 | `Enum`（コンストラクタが二つ以上）、`Struct`（コンストラクタが一つ） | コンストラクタ（`EnumMember`）。レコードのコンストラクタは、その欄（`Field`）を子に持つ |
| 型の別名 | `TypeParameter` | なし |
| `import` | `Module`（名前はパスか、`import Golem.Inline` のモジュールの名前） | なし |

記号の詳細（`detail`）は、シグネチャの型の文字列とする。
`pub` の後ろに種類の語がある関数は、その前に種類の語と文字列の名前を付ける（`pub inline "tax-included" :: Nat -> Inlines`、`pub fn :: List Nat -> Nat`）。
型の別名とレコードの欄の詳細は、その型の文字列である。
関数の範囲は、シグネチャから最後の等式と `where` の終わりまでで、選択の範囲は名前である。
構文の誤りのあるファイルでは、誤りの前の部分の宣言を返す。

名前の変更は、名前の種類によって書き換える範囲が違う。
局所の名前（引数と `case` の選択肢のパターンの変数、`where` の束縛）は、その関数の中で書き換える。
最上位の名前（関数、データ型、コンストラクタ、型の別名）は、宣言したファイルと、`pub` ならそれを `import` するほかの `.emet` で書き換える。

`.gm` と `manifest.toml` を書き換えるかは、関数の種類と文字列の名前で決まる。
`pub fn` の関数の名前は、それを `@import` する `.gm` の式文脈の呼び出し（`[= book.total(xs)]` の `total`）も書き換える。
`pub inline`、`pub block`、`pub filter` は、文字列の名前を書いていれば `.gm` を書き換えない。
文字列の名前を省いていれば、関数の名前が `.gm` のコマンドの名前なので、`.gm` の呼び出し（`[book.name ...]`、`@book.name`）と、`manifest.toml` の `[[filters]]` の `filter` も書き換える。
`pub book` は、文字列の名前を省いていれば、`[[book-filters]]` の `filter` を書き換える。
`.gm` を書き換えるときは、`@import` の名前の並びと、名前を並べて取り込んだ名前の名前空間なしの呼び出し（`[name ...]`、`@name`、`[= total(xs)]`）も書き換える（[docs/adr/0451](adr/0451-import-listed-names-without-a-namespace.md)）。
別名を付けた項目（`{ total as sum }`）は、名前の並びの元の名前だけを書き換え、別名と別名での呼び出しは書き換えない（[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。
`manifest.toml` は、エディタが開いていればその内容を、開いていなければディスクの内容を書き換える。
書き換えは一つの `WorkspaceEdit` で返す。

次の場合は、何も書き換えずに誤りを返す。

- 位置に、関数、型、コンストラクタ、局所の名前がない。
- 組み込みのモジュールの名前（`List.map` など）、組み込みの型、組み込みのコンストラクタ、組み込みの関数を変えようとした。
- 新しい名前が `.emet` の識別子の規則（関数と局所の名前は小文字か `_` で始まる名前、型とコンストラクタは大文字で始まる名前）に合わないか、予約語である。
- 新しい名前が、同じ有効範囲の名前と重なる（E02104、E02108 の規則）。宣言したファイルと `import` するファイルの同じ種類の名前、取り込んだ名前、組み込みの関数 `div`、組み込みの型とコンストラクタとモジュールの名前、同じパターンや同じ `where` の名前、パターンの変数と `where` の束縛のあいだが重なりである。出現の一つが、新しい名前の局所の名前に隠されるときと、局所の名前の有効範囲にある別の名前の出現が、新しい名前の局所の名前に捕まるときも、重なりとする。
- 文字列の名前を省いた `pub inline`、`pub block`、`pub filter` で、新しい名前が `.gm` のコマンドの名前の規則（英小文字で始まり、英小文字、数字、`-` だけ）に合わないか、同じ種類のほかの関数の `.gm` の名前と重なる（E06100、E06106）。`pub fn` の名前もほかの `pub fn` の名前と重なれば誤りとする。
- 書き換えるファイルに構文の誤りがある。

出現は、エディタの今の内容を構文解析して引く。
どのファイルがどのファイルを `import` するかと、`.gm` の呼び出しが指す関数は、最後に型の検査が通ったプログラムで引く。
このため、型の検査が通っていないファイルでも名前を変えられる。

ホバーで表示する局所の名前の型は、型の検査が制約を解いた後に、局所の名前の束縛の位置と出現の位置ごとに残す。
局所の型は、ホバーの要求を受けて、そのファイルを型の検査をし直して作る。
`golem build` と `golem check` の型の検査は残さないので、組版の時間とメモリには影響しない。

型の表示の仕方は次のとおりである。

- `where` の束縛は、束縛の位置でも出現の位置でも、汎化した後の型を表示する。
- 型は要求の列を含めて表示する（`words :: <file "data/words.tsv"> List String`）。
- 汎化した型の変数と、最後まで決まらなかった型の変数は、`a`、`b` の順に名付けて表示する。
- 一度しか現れない要求の変数は、要求を足さないので表示しない。

局所の型を表示するのは、エディタの今の内容が、最後に型の検査が通ったプログラムの内容と同じときに限る。
違えば局所の型を表示せず、関数のシグネチャだけを表示する。

文法、改行の規則、型の検査、評価器、組み込みの関数の一覧は、golem-emet の仕様書に書く（[docs/golem-emet/specifications.md](golem-emet/specifications.md)）。

## 一塊のインラインと文字で描いた絵

顔文字や AA（文字で描いた絵）を崩さずに組むために、意味論 IR は二つの要素を持つ（[root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)）。
一つは、文字列を一つの塊として組むインライン（`Unit`）である。
もう一つは、文字の字形を輪郭にした図として描くブロック（`TextArt`）である。
どちらも、原稿の組み込みの命令では書けない。
Emet の関数とプラグインが、`Inline.Unit` と `Block.TextArtBlock` のコンストラクタで作る。
リポジトリの `extensions/` は、この二つを使う三つの関数を配る（下の「extensions の関数」）。
意味論 IR の形は変わるが、9 はまだどのリリースにも含まれていないので、ABI のバージョンは 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

### 一塊のインライン

一塊のインラインは、フォントの役割、外から見た文字の種類、縦組みでの向き、読み（`alt`）、文字列を持つ。
文字列は空でなく、改行を含まない。

塊の中は、どの位置でも行を分けず、分綴もしない。
塊の中には JLReq の字間と和欧間のアキを入れず、`regex-styles` を当てない。
塊の中の文字は、フォントの送り幅とカーニングだけで並べ、文字の送りの `tracking` を当てない。
塊は、行に収まらなければ、塊の前で行を分ける。
行の先頭でも収まらなければ、塊を分けずに行からはみ出させ、G07105 の代わりに G07167 の警告を出す。

塊の中の和文と欧文は、どちらも塊のフォントの役割で組む。
役割にその側のフォントが無ければ、ある側のフォントで組む。
役割を省けば、本文の役割で組む。
合成の太字と斜体は、外側の和文の設定を両側に使う。

外から見た塊は、`ideograph` なら和文の一字、`western` なら欧文の一語と同じに扱う。
したがって、`ideograph` の塊の前後の禁則とアキは漢字一字の前後と同じになり、`western` の塊と和文のあいだには和欧間のアキが入る。
`western` の塊と、空白を挟まずに隣り合う欧文のあいだでは、行を分けない。

縦組みでは、`sideways` の塊を横組みで組み、時計回りに 90 度回す。
行の方向の送りは、横組みの幅と同じである。
回した塊の基準線は、回した欧文と同じく、行の中心線から文字の大きさの 3/10 だけ左に置く。
`upright` の塊は、文字ごとの向きの規則に従い、欧文の連なりを回し、ほかの文字を正立させる。
横組みでは、向きによらず横に組む。

読みのある塊は、PDF の構造で `/Alt` に読みを持つ `Span` に囲む。
文字の層は塊の文字のままなので、抽出やコピーでは塊の文字が得られる。
HTML と EPUB では、塊を `role="img"` と `aria-label` を持つ `span` で囲み、`aria-label` を読みにする。
読みの無い塊は、`Span` も `aria-label` も持たず、警告も出さない。
HTML と EPUB の塊の `span` は、`white-space:nowrap` の `style` を持ち、`sideways` の塊はさらに `text-orientation:sideways` を持つ。
縦組みの `upright` の塊の中の絵文字は、本文の絵文字と同じく `class="emoji"` の `span` で囲み、`sideways` の塊の中の絵文字は囲まない（「HTML と EPUB のフォント」、[root ADR 0621](adr/0621-set-emoji-upright-in-vertical-html-and-epub.md)）。
プレーンテキストでは、塊の文字列をそのまま書く。

### 文字で描いた絵

文字で描いた絵は、行の並び、フォントの役割、読み（`alt`）、縮める倍率の下限（`min-scale`）を持つ。
`min-scale` は 0 より大きく 1 以下の有理数で、行は改行を含まない。

絵は、文字の段落として組まず、文字の字形を輪郭にした一つの図にする。
各行を、フォントの役割で横組みにシェイピングし、フォントの送り幅だけで並べる。
カーニング、合字、プロポーショナルの送り（`palt`、`vpal`）、JLReq の規則、`regex-styles` は当てない。
空白（U+0020 と U+3000）は、原稿のとおりの数と幅で残し、タブは空白二つとして扱う。
文字の大きさは本文の文字の大きさ（`[page.grid]` の `font-size`）で、行送りはその 1 倍である。
フォントの役割を省けば `code` の役割で、`code` も無ければ本文の役割で組む。
絵の自然な幅は最も長い行の幅で、自然な高さは行の数に文字の大きさを掛けた長さである。
幅か高さが 0 の絵は、何も描かず、置かない。

絵は折り返さず、全体を同じ倍率で縮めて、置く場所に収める。
倍率は、1、置く場所の幅を自然な幅で割った値、置く場所の高さを自然な高さで割った値のうち、最も小さい値である。
置く場所は、図版と同じ規則で決める。
縦組みの本でも、絵は回さずに横組みのまま描く。
倍率が `min-scale` より小さくなっても縮めて収め、G07167 の警告を出す。
`min-scale` 以上の縮小では、図版の G07039 も出さない。
絵は図番号もキャプションも持たない。

PDF では、絵を内容ストリームのパスとして描き、構造の `Figure` の `/Alt` に読みを付ける。
文字の層は作らないので、絵の文字は選択や抽出の対象にならない。
HTML と EPUB では、絵を Emet の図版の書き出し（[root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)）と同じ形の SVG にし、`images/golem-text-art/<番号>.svg` の画像の図版として置く。
番号は、本の中の絵の順に 1 から数える。
読みは画像の代替テキスト（`alt`）になる。
プレーンテキストでは、絵の行をそのまま書く。

読みの無い絵は、代替テキストを空にし、絵の一つごとに G02349 の警告を出す。
字形の輪郭を読み取れないか、字形がカラーかビットマップで輪郭を持たなければ、G08127 のエラーとし、PDF、HTML、EPUB を更新しない。
HTML と EPUB を組むときも、絵を SVG にするためにフォントを読む。
絵の無い本では、HTML と EPUB のためにフォントを読まない。

### extensions の構成

リポジトリの `extensions/` は、利用者が選んでプロジェクトに足す見本の Emet の関数とフィルタ、Rust で書いた見本のプラグインを、一か所にまとめて置く（[root ADR 0604](adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)）。
見本は Golem に組み込まれていない。

- 直下に、すべての Emet の見本（`.emet`）と、作った `.wasm`（`<名前>.wasm`）を置く。
- Rust のプラグインのクレート、共有のクレート `ruby-common`、SDK の `golem-plugin-sdk` は、`extensions/<名前>/` のディレクトリに置く。Cargo のワークスペースの `Cargo.toml`、`Cargo.lock`、`rust-toolchain.toml`、`build.sh`、`rustc-wrapper.sh`、`rustc-wrapper-test.sh` と、絵文字の短縮名の表を作るスクリプト `gen-emoji-names.sh` は直下に置く。
- ライセンス文は、見本ごとのファイル名で直下に置く（`gemoji-LICENSE`）。プラグインに入るクレートのライセンスの文書は `licenses/plugins/` にある（下の「見本のプラグイン」）。

直下の Emet の見本は、下の三つの節の三つの関数と四つのフィルタ、くの字点の `kunoji.emet`、数、日付、奥付、文字の加工の関数（`numbers.emet`、`dates.emet`、`colophon.emet`、`text.emet`）である。
後の四つのファイルの関数の例は、各ファイルの関数の前のコメントの `-- >>> ` の行にあり、golem-driver のテストが、例を組んだプレーンテキストを確かめる。
見本の一覧、使い方、自分で関数やプラグインを作るときの案内は、`extensions/README.md`（日本語）と `extensions/README.en.md`（英語）に、同じ見出しの構成で書く。

### extensions の関数

リポジトリの `extensions/` は、顔文字、AA、絵文字の短縮名を組む三つの Emet の関数と、くの字点の関数を配る（[root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)、[root ADR 0604](adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)）。
Golem は、これらを組み込みの命令にしない。
利用者は、使うファイルをプロジェクトの `functions/` に写し、`@import functions/kaomoji.emet { kaomoji }` のように取り込む。
四つのファイルは、ファイルの読み込み（`<file …>`）とドライバの作用を使わない。
後で Emet を wasm にコンパイルしてプラグインとして配るためである。

| ファイル | 関数 | 返すもの |
| --- | --- | --- |
| `kaomoji.emet` | `[kaomoji font=… vertical=… alt=…: 顔文字]` | 本文の文字を、`ideograph` の一塊のインラインにする。`font` の既定は本文の役割、`vertical` の既定は `sideways` で、`upright` で文字ごとの向きにする。`upright` 以外の値は `sideways` として扱う。`alt` は読み |
| `aa.emet` | `@aa font=… alt=… min-scale=…` と本体 | 本体の行を、文字で描いた絵にする。`min-scale` の既定は 0.5 |
| `emoji.emet` | `[emoji: 本文]` | 本文の `:名前:` を、表にある絵文字に置き換える |
| `kunoji.emet` | `[kunoji]`、`[kunoji voiced]` | くの字点の二字を地の文として返す。位置引数が無ければ `〳〵`（U+3033 と U+3035）、`voiced` なら濁点の付いた `〴〵`（U+3034 と U+3035） |

`aa` は、本体の段落を強制改行で分けた行と、本体のコードブロックの行を、絵の行にする。
改行の様式の原稿では、本体の一行が一つの段落なので、一行が絵の一行になる。
空の行を残すときと、空行の様式の原稿では、本体をコードブロックで書く。

`emoji` は、文字列のほか、文字スタイル、色、圏点、リンク、言語の範囲の中の文字列も置き換える。
名前は英小文字、数字、`_`、`+`、`-` からなり、前の `:` の前と後ろの `:` の後ろが ASCII の英数字でないものに限る。
この判定は一つの文字列の中だけで行い、文字列の端の外（文字スタイルなどの境界）は英数字でない文字として扱う。
そのため、`12:30:00` は変わらない。
表に無い名前は `:名前:` のまま残し、一つごとに G02348 の警告を出す。
警告は、Emet の組み込み `Inline.unknownEmojiShortcode` が出す（[docs/golem-emet/specifications.md](golem-emet/specifications.md) の「diagnostic を出す組み込み」）。
絵文字のフォントは、PDF では `unicode-fonts` の規則に、HTML と EPUB では閲覧環境のフォントに任せる。

`kunoji` の出力は、同じ二字を地の文に書いたときの出力と同じである。
二字のあいだで改行しないことは、本体の分離禁止文字の規則（cl-08）が守る。
`voiced` のほかの位置引数を書くと（`voiced` と一緒に書いたときと、二つ書いたときを含む）、呼び出しごとに G02352 のエラーを一つ出し、何も返さない。
エラーは、Emet の組み込み `Inline.unknownKunojiArgument` が出す（[docs/golem-emet/specifications.md](golem-emet/specifications.md) の「diagnostic を出す組み込み」）。
くの字点は縦組みのための記号なので、横組みで使ったときの字形はフォントに任せる。

短縮名の表は、GitHub の [gemoji](https://github.com/github/gemoji) の `db/emoji.json`（コミット fadaeaf1f1a9be82b321316a6c5502e43138b2f6、MIT ライセンス）から作った Emet のモジュール `extensions/emoji-names.emet` に持つ。
gemoji のライセンス文は `extensions/gemoji-LICENSE` に置く。
表を作り直す手順は、`extensions/README.md`（日本語）と `extensions/README.en.md`（英語）に書く（[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)）。

### extensions の糖衣構文のフィルタ

リポジトリの `extensions/` は、糖衣構文を足す三つの Emet のフィルタを見本として配る（[root ADR 0603](adr/0603-move-sugar-syntax-into-emet-filters.md)）。
本体の文法に無い記法（数の糖衣構文など）は、利用者がフィルタで足す。
利用者は、使うファイルをプロジェクトの `functions/` に写し、`manifest.toml` の `[[filters]]` に `function` と `filter` を書く。
`ruby-sugar.emet` と `emoji-sugar.emet` は、上の関数と同じく、ファイルの読み込みとドライバの作用を使わない。
`number-sugar.emet` は、`Inline.call` で `number-text` を呼ぶので、要求 `command` を持つ（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。

| ファイル | フィルタ | 書き換え | 書き換えずに残すものと警告 |
| --- | --- | --- | --- |
| `number-sugar.emet` | `number-sugar` | `##N##` を `Inline.call sp "number-text" [Inline.Word N]` の結果に、`##N:S##` を `Inline.call sp "number-text" [Inline.Word N, Inline.Keyword "style" S]` の結果に置き換える。`sp` は記法の範囲である。`N` は `0` か `1` から `9` で始まる ASCII の数字の並びで、`.` と一文字以上の数字を一回だけ続けて小数にできる。`S` は英小文字で始まり、英小文字、数字、`-` が続く名前である。知らない表記名（G02162）と範囲を超える数（G02091）の検査は、呼び出した `number-text` がする | `##` の直後に ASCII の数字が続くのに、`N` か `S` の形が合わないもの（G02350） |
| `ruby-sugar.emet` | `ruby-sugar` | `親文字((よみ))` を、親文字と読みのルビにする。親文字は `((` の直前に続く漢字（Unicode の Han の文字と、`々`、`〆`、`ヶ`）の連なりのうち最も長いもの | 直前に漢字が無いもの、読みが空のもの（G02351）。閉じの `))` の無い `((` は、警告なしでそのまま残す |
| `emoji-sugar.emet` | `emoji-sugar` | `:名前:` を `emoji` と同じく絵文字にする。`emoji.emet` を取り込み、その `emojiOf` で表 `emoji-names.emet` を引く | 表に無い名前（G02348） |

三つのフィルタは、段落、見出し、箇条書き、定義リスト、表、フレーム、注、色、圏点、リンクの本文、言語の範囲、文字スタイルの中の文字列を書き換える。
ただし、`Symbol.name` が `code` を返す文字スタイル（`[code: …]` と `[style code: …]`）の中は書き換えない。
ルビ、縦中横、`Unit`、`TextArt`、コードブロック、リンクの宛先も書き換えない。
一つの記法は一つの文字列の中で閉じていなければならず、記法の途中に命令があれば書き換えない。

フィルタは、書き換えた文字列を含むブロックだけを作り直し、ほかのブロックは受け取ったまま返す。
作り直したブロックと注は、`Block.inherit` と `Inline.inherit` で元のノードの隠れた欄（原稿の位置、ラベル、言語、注の番号、表スタイルの名前など）を受け継ぐ。
そのため、ラベルを付けた見出しの中の記法を書き換えても、そのラベルへの参照は元の見出しを指す。
書き換えで作るノードには、`Inline.spanOf` で求めた記法の範囲を `Inline.at` で付ける。
警告（G02348、G02350、G02351）も、その記法を書いた範囲に出る。
`number-sugar` の数は名前解決を通るので、`number-text` を上書きした `@import` の関数とプラグインが当たる。
`Inline.call` の評価のしかた、捨てる状態、G02354 は、「[フィルタからのコマンドの呼び出し `Inline.call`](#フィルタからのコマンドの呼び出し-inlinecall)」の節にある。
フィルタの記法は、`golem fmt` と LSP の補完、色分け、整形の対象ではない。

### extensions の数字の縦中横のフィルタ

`extensions/auto-tcy-digits.emet` は、縦組みの地の文にある独立した ASCII の数字二桁を縦中横にするフィルタ `auto-tcy-digits` の見本である（[root ADR 0694](adr/0694-add-a-vertical-only-emet-digit-tcy-filter.md)）。
利用者は、ファイルをプロジェクトに写し、`manifest.toml` の `[[filters]]` に `function`、`filter = "auto-tcy-digits"` と対象の `files` を書く。
フィルタは要求 `setting "writing-mode"` を持ち、`Setting.writingMode` が `Horizontal` のときは受け取ったブロックをそのまま返す。
`Vertical` のときだけ、次の段落を書き換える。

対象は、テキストノード一つだけを本文に持つ最上位の段落（`Block.Paragraph` と `Block.KeyedParagraph`）である。
フィルタは、ASCII の英数字、`_`、`.`、`,`、`:`、`/`、`+`、`-`、`%`、全角の算用数字が続く範囲を一つの候補として読み、候補の全体が ASCII の数字二桁のときだけ、同じ文字列の `Inline.tcy` にする。
そのため、`第12回` の `12` と `12時30分` の `12` と `30` は縦中横になり、`1`、`123`、`3.14`、`x86`、`2026/12`、`12:30`、`１２` は変わらない。
縦中横の文字列は入力と同じなので、`09` の先頭のゼロも残る。
書き換えた段落は `Block.inherit` で元の段落の隠れた欄を受け継ぎ、段落スタイルとそのキー、ラベル、言語、段落の原稿位置、残りの文字列を保つ。
見出し、箇条書き、表のセル、注、コードブロック、インラインの書式を含む段落、既存の縦中横は書き換えない。
表を受け取ったまま返すので、表は原稿の区切りの行も保つ（[root ADR 0695](adr/0695-preserve-the-source-rule-row-through-emet.md)）。
見本の原稿は `examples/driver/emet-samples/auto-tcy-digits/` にあり、golem-driver のテストが横組みと縦組みで組んだ意味論 IR を確かめる。

## プラグイン

Golem のプラグインは、WebAssembly（wasm）のモジュールとして実装する。
プラグインは AST を受け取って AST を返す関数であり、ソーステキストを文字列として書き換える方式は採らない。

wasm を選んだ根拠は、既存のソフトウェアを使えること、決定性、隔離の三つである。

- **既存のソフトウェア**：最初のプラグインとして想定している総ルビは、形態素解析と辞書を必要とする。既存の解析器は、辞書ごと wasm にコンパイルできる。
- **決定性**：ホストはプラグインに時計、乱数、スレッドを渡さず、浮動小数点数の NaN を正規化する。そのため、プラグインが何をしても出力は非決定的にならない。決定性を、言語側の規律ではなく処理系の側で保証できる。
- **隔離**：プラグインは外部から取得したコードである。wasm のモジュールは、ホストが渡さない限りファイルシステムにもネットワークにも触れられない。加えて、配布物のハッシュをロックファイルに記録すれば、バージョンの固定と改竄の検知を同時に満たせる。

一方、任意の言語でプラグインを書ける点は、副次的な利点にとどまる。
wasm の境界を越えて AST を受け渡すにはシリアライズ形式と各言語用の SDK が要り、実際に使える言語は SDK を保守する言語に限られるためである。

このシリアライズ形式は、そのままプラグインとの ABI になる。
そのため、シリアライズ形式はプラグイン機構の実装に先立って定めた。
ABI のバージョンと、ABI を変えるときの規則は、下の「シリアライズ形式」の節の「ABI のバージョン」で定める（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)、[docs/adr/0174](adr/0174-compatibility-promises-for-1-0.md)）。

### 種類

プラグインが提供する処理には、コマンドとフィルタの二つの種類がある。

- **コマンド**：`[furigana: ...]` のように文書から呼び出される。評価済みの引数と散文スロット[^prose-slot]を受け取り、文書の断片を返す。行頭の `@name` で呼ぶブロックコマンドもある（「ブロックコマンド」の節）。
- **フィルタ**：ソースファイル一つ分の評価済みの文書を受け取り、書き換えた文書を返す。総ルビのように本文全体を対象にする処理に使う。どのファイルにどのフィルタを適用するかはマニフェストで宣言し、複数のフィルタは宣言の順に適用する。

ソースファイルの評価では、まずコマンドを含む本文を評価し、次にフィルタを宣言の順に適用する。

また、プラグインは、コマンドとフィルタのほかに、独自のチャネルを宣言できる（「チャネル」の節の「プラグインとの関係」、[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)）。

プラグインのコマンドは、組み込みのコマンドのうち上書きできるものを上書きできる。
ただし、上書きできるのは、マニフェストで上書きを宣言した場合に限る（[docs/adr/0031](adr/0031-adr-code-mismatches.md)）。
インラインのコマンドは `overrides` で、ブロックコマンドは `block-overrides` で宣言する（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。
名前を並べた取り込みも、同じコマンドを上書きできる（「定義の取り込み」の節）。
上書きできるコマンドとできないコマンドは、使う場所ごとに次のとおりである（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。

| 使う場所 | 上書きできる | 上書きできない |
| --- | --- | --- |
| インライン | 右の列のほかの組み込みのコマンド（`strong`、`bold`、`italic`、`code`、`ruby`、`kenten`、`color`、`style`、`warichu`、`upright`、`tcy`、`number-text`、`ref-number`、`ref-title`、`ref-page`、`note`、`sidenote`、`endnote`、`index`、`cite`、`cites`、`aki`、`kern`、`link`、`lang`、`q`、`shy`、`fill`、`distribute`、`ivs`、`cid`、`ot-features`、`font-axes`、`font-fallback`、`outline`、`br`、`join-left`、`join-up`、`dakuten` の三十九。`br`、`join-left`、`join-up` は [root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md)） | `hide`（[root ADR 0589](adr/0589-hide-manuscript-and-pdf-content.md)）と `math`（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)） |
| ブロック | `toc`、`index`、`bibliography`、`printings`、`separator`、改ページと行の指定（`page-break`、`column-break`、`no-page-break`、`need-lines`、`page-lines`、`blank-line`）、段組みの切り替えの `columns`（[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md)）、図表とコード（`figure`、`table`、`listing`）、`style`、`lang`、注（`note`、`endnote`）、`master`（[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md)）、原稿のパスの `path`（[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md)）の二十一 | Golem の仕組みを決めるもの（`import`、`set`、`channel`、`manifest`、`style-def`、`hyphenation-exceptions` と、属性の `label`、`toc-title`、`number`、`nonumber`、`notoc`、`caption`、`column-widths`、`table-style`、`math`）と、`frame`、`hide` の十七。`math` は [root ADR 0784](adr/0784-write-math-with-explicit-commands.md) で足し、`table-style` は [root ADR 0526](adr/0526-table-styles-with-vertical-rules.md) で足した |

上書きできないコマンドは、次の種類に限る。
一つは Golem の仕組みを決めるもので、取り込み、変数、チャネルの宣言、ファイルの設定、スタイルの定義、まとまりの属性は、評価がほかのすべてのコマンドを読む前提である。
もう一つは無いと組版そのものができないもので、`frame` がこれに当たる。
`math` は、パーサーが名前を見て中身を生の文字列として読むので、上書きした側がほかのコマンドと同じ引数を受け取れない。
この種類は、v1.0.0 で上書きできない基礎的な命令の基準を決めるまでの一覧である。
組み込みのブロックコマンドの名前の一覧は `Golem.Eval.Builtin.builtinBlockCommands` で、上書きできる二十一（`overridableBlockCommands`）と、上書きできない名前（`fixedBlockCommands`）に分かれる。

評価とツールがコマンドの名前で特別に扱う箇所は、呼ぶ先が組み込みのコマンドのときだけ当てる（[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)）。
上書きした名前の呼び出しは、ほかの取り込んだ関数とプラグインのコマンドと同じく、関数の型で扱いが決まる。
評価の前の段とツールは、そのファイルの名前を並べた `@import` の行と、本のプラグインの上書きの宣言から、位置ごとに上書きした名前を求める（`Golem.Eval.File.Block.fileOverrides`）。
箇所ごとの扱いは次のとおりである。

- 評価が次スタイルのために作る `@style` は、名前を引かず、組み込みの `@style` を直に呼ぶ。そのため、`style` を上書きしたファイルでも、次スタイルは当たる。
- 改ページの仲間、`blank-line`、`separator` をまとまりから先に抜く扱いは、呼ぶ先が組み込みのときだけである。上書きした関数は、型で本体を取るかが決まる（[root ADR 0459](adr/0459-take-the-next-block-as-the-body-without-indentation.md)）。
- 評価の前の正規化（`@style` と `@lang` の本体の改行を残す扱い、`@figure` の本体をキャプションとする扱い）は、呼ぶ先が組み込みのときだけである。行の区切りの書き方で、行を保つ段落スタイルの `@style` の本体と、キャプションが行を保つときの `@figure` の本体を分けない扱いも、同じく呼ぶ先が組み込みのときだけである。
- 読むファイルの収集（`figure`、`table`、`listing` の引数）は、呼ぶ先が組み込みのときだけである。
- G02012、G02013、G02114、G02077 などの、名前で決まるまとまりと引数の検査は、呼ぶ先が組み込みのときだけである。上書きした `@note` は属性を受け取る。
- `@style` の本体の中で段落スタイルを当てない扱いは、呼ぶ先が組み込みの `@style`、`@frame`、`@note`、`@endnote` のときだけである。上書きした名前の結果には段落スタイルが当たる（[root ADR 0460](adr/0460-let-style-take-any-blocks-as-its-body.md)）。
- 言語サーバーの補完、ホバー、定義への移動は、上書きした位置より後では、取り込んだ関数を示す。ラベルとスタイルの出現の収集と改名、スタイルの名前の補完、golem-lint の行を保つスタイルの判定は、呼ぶ先が組み込みのときだけ当てる。構文の誤りで評価できないファイルでは、言語サーバーは `@import` の行だけから上書きした名前を求める。このとき、`.emet` から並べた名前は、読み込めなかった `.emet` の名前と同じく、すべての使う場所で上書きしたものとする。
- 散文スロットの短縮記法は、上書きした呼び出しにも名前で当てる（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)、[root ADR 0458](adr/0458-rename-listed-imports-with-as.md)）。

### 実行の範囲

プラグインを実行するのは、ファイル内評価（S0）の段階だけである。
そのため、プラグインは目次やページ番号（S1、S2）の値を受け取れない。
出力にラベルへの参照（DeferredRef）を含めることはできるが、その値は読めない。
この制約により、プラグインが評価の階層に循環を作ることはない。
フィルタも同じ理由で、自分のソースファイルしか見られない。
Emet の本のフィルタ（`pub book`）は本の全体を見られるが、S0 の後、S1 の前に動くので、S1 と S2 の値を読めない（[root ADR 0610](adr/0610-emet-book-filters-over-the-whole-document.md)）。
S1 は本のフィルタの出力から決まり、本のフィルタは S1 の値を読まないので、循環は生じない。

また、プラグインが受け渡すのは評価済みの断片であり、出力には評価前の式（`[= ...]`）を含められない。
式を出力できると、プラグインが処理系にコードを注入する経路になり、評価の順序と階層が崩れるためである。

### シリアライズ形式

プラグインとの AST の受け渡しには、CBOR（RFC 8949）の決定的エンコードを使う。
同じ AST は必ず同じバイト列になるので、プラグインの出力は決定性を崩さない。
スキーマは CDDL（RFC 8610）で記述し、仕様の一部とする。
ノードの直和型は `[タグ番号, フィールド...]` の配列で表し、マップのキーの順序に依存しない。

#### 整数と数の書き方

整数の欄は、64 ビットの符号付き整数（-2 の 63 乗以上、2 の 63 乗未満）に限る（[golem-doc ADR 0006](golem-doc/adr/0006-integer-range-in-ir.md)）。
CDDL ではこの範囲を `int64` と書き、bignum（CBOR の tag 2 と 3）は使わない。
範囲の外の整数は、作る側でも読む側でも誤りになる。
評価器は、範囲の外の整数を IR の欄に入れず、G02091 のエラーにする。
復号は、範囲の外の整数を `スキーマに合いません: 整数が範囲の外です` とし、プラグインの出力なら G06009 になる。

数は型ごとに書く（[ADR 0101](adr/0101-rational-numbers-in-expressions.md)）。
遅延した式の数のリテラルの形は、次のとおりである。

- 整数：`[0, span, int64]`
- 自然数：`[12, span, uint64]`
- 有理数：`[13, span, rational]`

`rational` は、既約の分数の分子と分母（分母は 1 以上）を CBOR のタグ 30 で包んだ `30([分子, 分母])` である。
値が整数の有理数も、分母を 1 として書く。
有理数の分子と分母も、`int64` の範囲に限る。
既約でない組は、復号で `スキーマに合いません: 有理数が既約ではありません` とする。

一方、ホストは浮動小数点数を書かない。
プラグインが遅延した式に `[1, span, float]` の浮動小数点数（半精度、単精度、倍精度）を書いたときは、その値の正確な有理数として読み、負のゼロは 0 とする。
NaN と、正と負の無限大は有理数を持たないので、G06100 のエラーにする。

評価が 0 以上の値しか入れない欄は、CDDL で `uint64` とし、Haskell の IR の番号の欄は `Natural` にする（[ADR 0102](adr/0102-natural-number-type.md)）。
この欄は、見出しと番号付きリストの項目の `number`、図版の `page`、コードの行の `number`、アキの `sp` と `zw` の分子である。
ただし、アキの `sp` は、IR でもほかの長さと同じ `Sp`（`Golem.Length`）で持ち、負の値は IR の検査で拒む。
負の値を書いた文書は、復号で `スキーマに合いません: 自然数` とし、プラグインの出力なら G06009 になる。
0 以上の値のバイト列は、`int64` のときと変わらない。

既約でない有理数と負の自然数は、`Golem.Doc.Validate` ではなく復号で拒む。
復号した IR の型（`Rational` と `Natural`）はどちらもこの二つを表せないので、`Validate` が受け取る文書にはもう現れないからである。
どちらもプラグインの出力なら G06009 になり、メッセージの末尾（`有理数が既約ではありません`、`自然数`）で区別する。

#### 引数と範囲の値

プラグインに渡す引数の値（CDDL の `value`）は、自然数と整数を `int64`、有理数をタグ 30 で書く。
引数（CDDL の `argument`）は、位置引数を `[0, value]`、キーワード引数を `[1, key, value]` と書き、原稿に書いた順に並べる（[docs/adr/0110](adr/0110-keyword-arguments-to-plugins.md)）。
同じキーを二度書いた引数は、評価器が G02077 を報告して最初のものだけを渡す。
`*[式]` と `**[式]` は、組み込みのコマンドと同じく呼び出しの前に展開し、プラグインには展開した後の位置引数とキーワード引数を渡す（[docs/adr/0112](adr/0112-spread-arguments.md)）。

範囲の値は、`first` と `last` の二つのキーを持つ CBOR の map（`{"first": int64, "last": int64}`）で書き、キーはこの順に書く（[ADR 0113](adr/0113-closed-range-literal.md)）。
`first` は `last` 以下である。
`value` の map の形は範囲だけであり、連想配列は渡せない。
端が `int64` に収まらない範囲は、ほかの整数と同じく G02091 とし、プラグインを呼ばない。
`value` を読むときは、`first` が `last` より大きい map と、キーが `first` と `last` の二つでない map を、スキーマの誤りとする。
ホストは `value` を書くだけで読まないので、この読み方は golem-plugin のテストの `termValue` が持つ（[root ADR 0495](adr/0495-no-src-code-only-for-tests.md)）。

遅延した式の範囲 `a...b` は、二項演算子の `[10, ...]` ではなく `[14, span, expr, expr]` で書き、復号もこの形を読む。

#### ブロックとインラインの要素の形

ブロックは `[span, label, lang, body]` であり、`lang` はブロックの言語（`@lang`）のタグか null である（[docs/adr/0187](adr/0187-inline-language-switch.md)）。
言語の区間は `[21, span, lang, inlines]` である。
割注は `[27, span, text]`、正立欧文は `[28, span, text]` である（[root ADR 0380](adr/0380-extended-japanese-composition.md)）。
ABI は [ADR 0052](adr/0052-plugin-abi-version-bump-rule.md) に従い、未リリースの 9 のままとする。
プラグインの SDK の `Block` の `lang` と `Inline::Lang { span, lang, body }` も、同じバイト列を読み書きする。

文書の組み立てが番号と題に置き換えた `[ref-number]` と `[ref-title]` は、`[22, span, ref-kind, label, inlines]`（Haskell では `Resolved !SrcSpan !RefKind !Text [InlineF r]`）で表す（[docs/adr/0215](adr/0215-ref-number-and-ref-title-as-reference.md)）。
中のインラインは、置き換えた番号と題の文字である。
この要素を作るのは組み立てだけであり、評価（S0）の IR には現れない。
そのため、プラグインと `golem inspect` と Emet の関数に渡る IR は、この要素によって変わらない。
プラグインの出力にこの要素があれば、不変条件の違反（`解決した参照は文書の組み立てだけが作ります`、G06009）とする。
プラグインの SDK は、この要素を受け取ることも作ることもないので、この要素を持たない。

インライン数式は `inline-no-ruby` のタグ 37 の `[37, span, source, math-expr]`、ディスプレイ数式は `block-body` のタグ 37 の `[37, source, environment, rows]`、定理の段落は `block-body` のタグ 38 の `[38, style-ref, theorem-head, inlines]` で表す（[root ADR 0700](adr/0700-encode-math-and-theorem-nodes-in-plugin-abi.md)、[root ADR 0723](adr/0723-assign-free-cbor-tag-to-inline-math.md)）。
`math-row` は `[span, source, cells, numbered, tag, label]` であり、`rows` と `cells` はそれぞれ一つ以上の要素を持つ。
`math-expr` は、原子（0）、列（1）、演算（2）、上下付き（3）、行列（4）を最初の整数で区別する。
`theorem-head` は `[name, number, qed]` であり、番号がなければ `number` を `null` にする。
定理の二つめ以降の段落の `theorem-head` は `[null, null, qed]` であり、文書の組み立てだけが作る（[root ADR 0783](adr/0783-keep-a-paragraph-through-display-math.md)）。
プラグインと Emet の関数の出力にこの形があれば、不変条件の違反（`頭書きのない定理の段落は文書の組み立てだけが作ります`）とする。

段落の中のディスプレイの数式は、インラインのタグ 52 の `[52, span, label, [37, source, environment, rows]]` で表す（Haskell では `DisplayMath !SrcSpan !(Maybe Text) !MathBlockBody`、[root ADR 0783](adr/0783-keep-a-paragraph-through-display-math.md)）。
Emet では `DisplayMath (Maybe String) String String (List MathRow)` で表し、欄は順にラベル、原文、環境、行である。
置ける所は、本文の段落と定理の段落の直下だけであり、ほかのインラインの中、見出し、キャプション、注、枠の中には置けない。
ほかの所に置いた出力は、プラグインでは G06009、Emet の関数では E06104 になる。

行の中の TikZ の図は、インラインのタグ 53 の `[53, span, alt, tikz-source]` で表す（Haskell では `TikzInline !SrcSpan !Text ![LocatedText] !(Maybe LocatedText)`、[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。
`tikz-source` は、図版の取得元と同じ `[0, body, options]` であり、`\tikz` の命令、中身を囲む波括弧、`\begin{tikzpicture}` と `\end{tikzpicture}` を含めない。
`tikzcd` は環境の全体を、`\tikz` の一文は `;` までを `body` に入れる。
Emet では `TikzInline String (List LocatedText) (Maybe LocatedText)` で表し、欄は順に代替文字列、中身、引数であり、`plainOf` は代替文字列を返す。
置ける所は `math-inline` と同じで、ルビの親文字のほかの、インラインの列を置けるすべての所である。

Haskell の `Golem.Doc.IR`（`MathInline`、`DisplayMath`、`TikzInline`、`MathBlock`、`TheoremBlock`）、Emet の `Inline` と `Block`、Rust プラグイン SDK（`Inline::MathInline`、`Inline::DisplayMath`、`Inline::TikzInline`、`BlockBody::MathBlock`、`BlockBody::Theorem`）が同じ構造を型付きで読み書きする。
次の二つの記法は、どのプロジェクトでも、マニフェストの無いファイルでも同じに読む（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)）。
行の中の数式は `[math: 式]`、独立した行の数式と TikZ の図は `@math` を前に置いたコードブロックである。
`$` は、区切りを宣言したプラグインの無いプロジェクトでは、どの場所でも字である。
宣言のあるプロジェクトでの読み方は、下の「`$` と `$$` の数式」に書く（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。
書き方は [原稿の記法](markup.md#数式) の「数式」の節に書いた。
`golem-parser` は数式の原文と UTF-8 バイト範囲を AST に渡し、`golem-eval` は `golem-math` で各数式を評価して展開済みの構文木と原文を意味論 IR に渡す。
式の原文は、`golem-parser` の文法が `[math:` のコロンから、対応する `[` の無い `]` までを生の文字列として読む。
原文の両端の空白とタブは除くが、`\` の直後の空白は残し、改行は LF にして、引用の行頭の `>` と字下げは除く。
AST の範囲は、両端の空白を除いた原文の範囲である。
`[math: …]` は、インラインのコマンドを書けるすべての場所（`[code: …]` の中を含む）で同じに読み、文字列の引数、ルビの読み、`tikz` の囲みの `caption` のほかの属性の値、`@math` の無いコードブロックの中では字である（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)、[root ADR 0782](adr/0782-read-tikz-caption-attributes-as-caption-text.md)）。

構文木では、数式は `NMath` の節点、原文は `KMathText` の字句になる。
`golem fmt` は、コロンの後の空白を一つ、閉じる `]` の前の空白を無しにそろえ、原文の字を変えない。
図の `alt="…"` は `NKeywordArgument` の節点になり、`golem fmt` はその前の空白を一つにそろえる。
言語サーバーは、`math` をインラインとブロックの両方の補完の候補に出し、`alt` をほかのコマンドの引数と同じに、原文を一つの文字列として色分けし、式の中では補完を出さない。
`golem lint` は、原文を地の文として検査しない。

角括弧の対応が崩れた式は、次のどれかに当たれば G02822 とする。
一つの数式に G02822 は多くても一つであり、位置は、閉じない数式では `[math:` だけ、ほかは `[math:` から閉じる `]` までである。

| 条件 | 例 |
| --- | --- |
| 閉じる `]` が段落の終わりまでに無い | `[math: [0,1)]` |
| 原文の中に別の `[math:` がある | `[math: [0,1)] と [math: (0,1]]` |
| 角括弧の組が、直接囲む丸括弧の数が合わない（開く側は `(` と `\lbrack`、閉じる側は `)` と `\rbrack` と数え、内側の角括弧の組の中は除く） | `[note: 区間 [math: [0,1)]]` |
| 数式の後の同じインラインの列に、前の `\[` と組にならない裸の `]` がある | `[math: (0,1]]` |

四つめの条件は、段落、見出し、項目の本文、用語、セル、キャプションのそれぞれに当て、その `]` の前の最後の数式を報告し、`]` の位置を関連情報に入れる。
空の式、図の形のエラーの G02823 と G08810、ほかの三つの条件でもうエラーになった数式には重ねない。
空の式は G02801 だけを出す。
コロンの無い `[math]` と、`alt` のほかの引数を書いた `[math x: y]` は G02038 になる。

##### 行の中の TikZ の図

TikZ の図は、`[math alt="代替文字列": 図]` と書いて行の中に置ける（[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。
図の始まりは、`\tikz`（後ろに英字の続かないもの）、`\begin{tikzpicture}`、`\begin{tikzcd}` の三つである。

| 形 | 図の中身 | 図の引数 |
| --- | --- | --- |
| `\tikz[引数]{中身}` | 波括弧の中 | 角括弧の中 |
| `\tikz[引数] 文;` | 丸括弧、角括弧、波括弧の外にある最初の `;` までの一文 | 角括弧の中 |
| `\begin{tikzpicture}[引数]中身\end{tikzpicture}` | 環境の中 | 角括弧の中 |
| `\begin{tikzcd}[引数]中身\end{tikzcd}` | 環境の全体 | 中身の一部として読む |

原文の切り出し、改行、書ける場所、角括弧の検査は数式と同じであり、`[math alt="…":` の後にも同じ検査を当てる。
`\;` は文の終わりに数えず、`%` から行の終わりまでのコメントは図の終わりを探すときに飛ばし、同じ名前の環境は入れ子に数える。
引数の角括弧は省け、命令、引数、中身のあいだには空白と改行を書ける。
`alt` の値は文字列リテラルであり、`golem-parser` は AST の `TikzInline` に、代替文字列、中身の行、引数を、それぞれの原稿の範囲とともに入れる。

一つの `[math …]` は、図一つか、式一つか、エラー一つである。
エラーは次の順に調べ、最初に当たった段だけを出す。

1. 角括弧の検査の G02822
2. 空の原文の G02801（`alt` の有無によらない）
3. 図を式やほかの図と混ぜた G02823 と、図の始まりで始まる原文で図が終わらない G08810
4. 図に `alt` が無い G02028 と、式に `alt` がある G02038
5. 図か式の中身のエラー

`alt=""` はエラーにせず、`alt` を二つ書いた形、値を引用符で囲まない形、`alt` のほかの引数は G02038 とする。
`$…$` の中の図は、`alt` を書く場所が無いので、G02823 とする。
図はキャプション、番号、`@label` を持たない。

##### `$` と `$$` の数式

プラグインが `golem_describe` の欄 `math-delimiters` で区切り `$` か `$$` を宣言すると、そのプロジェクトの原稿では、宣言した区切りで囲んだ式も数式として読む（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。
読むのは本体の `golem-parser` であり、プラグインには原稿も式も渡さない。
`golem-parser` は、区切りの集合を `ParserOptions` の `poMathDelimiters` で受け取り、文法の規則の引数で区切りの有無を伝える。
AST では、`$` の数式は `[math: …]` と同じ `MathInline`、`$$` の数式は `@math` を付けた言語の無い囲みと同じ形になる。

`$` を宣言したプロジェクトでは、`$` から次の `$` までを一つの行の中の数式とする。
中身は `[math: …]` と同じ生の文字列であり、両端の空白と改行の扱いも同じである。
図の始まりを含む原文は G02823 とする。
違いは、次のとおりである。

- 原文の中では、`\` と次の一字を左から順に組にし、組の中の `$` では終わらない。`$\$5$` の原文は `\$5` である。
- 角括弧は数えない。`$[0,1)$` も一つの数式であり、G02822 の四つの条件を当てない。四つめの条件で裸の `]` の前の数式を探すときも、`$` の数式は数えない。
- 原文が空か空白だけなら G02801 とし、位置は開く `$` から閉じる `$` までとする。
- 段落、見出し、セル、スロットの続きが次の `$` より先に終われば G02800 とし、位置は開いた `$` とする。その `$` は字として残し、すぐ後ろの字から地の文として読み直す。
- 地の文の `\$` は字の `$` であり、数式を開きも閉じもしない。

`$` を区切りとして読む場所は、`[math: …]` を書ける場所から、`[code: …]` の中を除いたものである。
`[code: …]` の中では、内側の別のコマンドの中も含めて字である。
`[math: …]` の中、文字列の引数、属性の値、コードブロックの中でも字である。
ただし、`@math` を付けた `tikz` の囲みの `caption` の値は、`@caption` の本文と同じに読む。

`$$` を宣言したプロジェクトでは、次の二つの形を、独立した行の数式として読む。

- `$$` だけの行で始まり、同じ字下げの `$$` だけの行で終わる形。間の行が中身になる。
- `$$` で始まり `$$` で終わる一行で、間に `$$` を含まない形。間の字が中身になる。

どちらの形も、行頭の字下げと行末の空白を許す。
ほかのブロックと違い、属するブロックの深さより多く字下げしても、G01011 にしない。
ただし、本文の引用（行頭の `>`）と `quote`、`prose` の囲みの中では、囲みのコードブロックと同じく、独立した行の数式を書けない。
中身の読み方と、前後の文とのつながりは、`@math` を付けた囲みと同じである。
`@label` などの属性を前に置け、`@math` を前に置くと G02012 になる。
一行の形で中身が空か空白だけなら G02801 とする。
二つの形のどちらにも当たらない `$$` は、`$` の宣言もあれば空の数式の G02801、無ければ字になる。
終わりの行より先に空行かファイルの終わりが来れば、始まりの `$$` に G02800 を出す。
そのときは、始まりの行を字の段落とし、次の行からふつうに読む。

`golem fmt` は、`$` と `$$` で書いた数式の字を変えず、`[math: …]` や `@math` に書き換えない。
言語サーバーは、囲まれた原文を `[math: …]` の原文と同じ種類の字句として色分けし、式の中では補完を出さない。

##### `\ce` の化学式

数式の中の `\ce{…}` は、化学式か反応式である（[root ADR 0806](adr/0806-write-chemical-formulas-with-ce-in-math.md)）。
書き方と受け付けない記法は、[原稿の記法](markup.md) の「化学式」の節に書いた。
マクロを展開した後に読むので、書き手が `\ce` を定義していれば、そのマクロになる。
`\text{…}` の中では、`$…$` で囲んだ所だけで読む。

中身は、波括弧と角括弧の外の空白で語に分け、左から読む。
空白の数は結果を変えない。

- 演算子の `+`、`-`、`=` は、一字の語であり、化学式と化学式のあいだに置く。矢印の角括弧の中では、先頭にも置ける。
- 矢印の `->`、`<-`、`<->`、`<=>` は、一つの語である。`<=>` のほかは、空白を挟まずに `[上]` か `[上][下]` を続けられる。中身の空の角括弧はエラーにする。
- ほかの語は化学式であり、先頭の数を係数とする。係数の後の空白は、あっても無くてもよい。
- 化学式が、演算子も矢印も挟まずに続くとエラーにする。
- 係数だけの語の後に、化学式が無ければエラーにする。

展開した木は、`\ce` を使わない数式と同じ節点だけで作る。

- 英字は、大文字から次の大文字の前までを、立体の一つの原子にする。
- 係数の後に 3/18 em を空ける。
- 一つの字に下付きと上付きが付くときは、上付きを下付きの後ろに置く。前に付く質量数と原子番号は、縦に重ねる。
- 電荷の符号と結合の線には、演算子の前後の空きを入れない。中黒は二項演算子とする。
- 括弧は、中身の高さに合わせて伸ばさない。
- 矢印は関係演算子とする。上か下に字のある矢印は、`\xrightarrow` などと同じ節点にする。

読めない中身は [G02826](diagnostics/02.md#g02826) とする。
一つの `\ce` に出す G02826 は一つであり、位置は最初に読めなかった字の並びである。
中身が空なら、`\ce{…}` の全体を位置にする。
マクロが作った `\ce` では、位置はマクロの呼び出しであり、関連情報にマクロの定義の位置を入れる。
マクロの引数に書いた字が読めないときは、位置は引数のその字である。
読めない `\ce` はエラーの原子に置き換え、数式の残りを読み続ける。
引数の無い `\ce` は G02804、波括弧の閉じない `\ce` は G02805 とする。

##### `@math` の囲み

`@math` は、次のコードブロックに付く属性である（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)）。
囲みの言語が無いか `tex` か `math` ならディスプレイ数式、`tikz` なら図版として読み、ほかの言語と、引数を書いた `@math` は G02824 とする。
ほかの言語の囲みは、G02824 を出した後、コードブロックとして評価を続ける。
ディスプレイ数式では、囲みの開始の行の引数を無視する。
`@label` などのほかの属性、`@style`、`@lang` との順序は問わない。
`@math` の無い囲みは、言語が `math` や `tikz` でもコードブロックであり、コードの書体の G08008 と数式の書体の G08800 も、`@math` の有無で囲みを分けて判定する。
全ファイル共通の数式マクロは `style.toml` の `[math.macros]` に書き、原稿内の `\newcommand`、`\renewcommand`、`\DeclareMathOperator` は同一ファイルの後続の数式に適用する。
マクロ定義は式の読み取りと展開が成功した後に同じファイルの後続の式から見えるようにし、失敗した式で書いた定義は破棄する。
展開深さの上限は 64 とする。
構文と評価のエラーには G02800〜G02818、G02822〜G02824、G02826 を割り当て、G02800 は区切りを宣言したプロジェクトだけに出す。
ディスプレイ数式の行と整列列はマクロ展開前の原稿トークンから外側の `\\` と `&` で確定し、行の `span` は外側の環境と行区切りを除いた UTF-8 バイト範囲、行の `source` はそこから `\tag`、`\label`、`\notag`、`\nonumber`、`\qedhere` を除いた原文とする（[root ADR 0702](adr/0702-preserve-display-math-rows-and-columns.md)）。
各列はマクロ展開して構文木にし、空の列も `MathSeq []` として順序を保つ。
マクロが外側の行区切り、列区切り、採番命令、ディスプレイ環境の開始または終了を新たに作った場合は、その呼び出し位置を指す G02818 を出す。
出力では、プレーンテキストと Markdown は行の原文の物理改行を空白に置き換えて採番結果を末尾に一度付け、HTML と EPUB は展開済みの構文木を列ごとに MathML にする。
ABI のバージョンは [ADR 0052](adr/0052-plugin-abi-version-bump-rule.md) に従い、未リリースの 9 のままとする。
出力では、PDF は中のインラインをほかのインラインと同じく組み、構造の木では `Reference` の子にする。
HTML、EPUB、プレーンテキストは、中のインラインをほかのインラインと同じく書く。

PDF の数式組版では、数式用フォントを `[fonts.math]` の `latin` に指定し、その OpenType `MATH` テーブルを使って分数、根号、上下添字、大型演算子、伸縮括弧、アクセント、行列を組む（[root ADR 0640](adr/0640-math-layout.md)）。
`\text{...}` は周囲のテキストと同じフォントロールで組む。
PDF に数式があるのに `[fonts.math]` がない場合は G08800、OpenType `MATH` テーブルがない場合は G08801 のエラーを出す。
HTML、EPUB、プレーンテキストのみを出力する場合はこれらのエラーを出さない。

数式のアトム種別（Ord、Op、Bin、Rel、Open、Close、Punct、Inner）間のスペースは TeXbook 第 18 章の表（thin 3/18 em、med 4/18 em、thick 5/18 em、スクリプト時は med と thick を省略）に従う。
インライン数式では二項演算子と関係演算子の後に行分割の候補を置き、縦書き本文中のインライン数式は 90 度時計回りに回転して配置する。
ディスプレイ数式には組み込みの段落スタイル `display-math`（`body` を継承せず、`space-before`、`space-after`、`space-between`、`align`、`size` の 5 キーのみ対応、既定値 `align = "center"`）を適用し、未対応キーや `align = "justified"` と `"distributed"` には G08804 を出す。
ディスプレイ数式の前後の空きと、続いた二つのディスプレイ数式のあいだの空きは、段落スタイル `display-math` の `space-before`、`space-after`、`space-between`（既定はどれも 1 行）で決まり、決まりは「段落スタイルの前後の空き」の節のとおりである。
ディスプレイ数式の一つの行は、高さと深さの和が行送りを超えると、その和が収まる最小の行数の格子の行を取り、取った範囲の中央に置く。
`aligned` のように一つの行の中に何段も持つ数式も、この一つの行として扱う。
段落の行も、その中のインライン数式の高さと深さの和が行送りを超えると、数式と行の文字が収まる最小の行数の格子の行を取り、取った範囲の中央に置く。
段落の最初と最後に残す行数は、格子の行ではなく段落の行で数える。
後に続く本文は格子の上に戻り、広げた一つの行は段とページをまたいで分けない。
見出し、表のセル、注の中のインライン数式では、行を広げない。
行幅超過には G08802（警告）、高さと深さの和が行送りを超える数式には G08803（notice）、不足グリフには G08100（エラー）を出す。
インライン数式のピースとディスプレイ数式の行、番号、番号の幅の空箱は、行分割の箱（`BoxContent`）の `bcMath` に型付きの `MathBox` として載せて描画まで運び、`MathExpr` を文字列に書き出して読み戻すことはしない。
数式の箱の `bcText` は 1 文字の印 U+FFFC である。
ディスプレイ数式の行は、`MathInline` の原文の欄にスロット番号（`"\0m\0"` と 10 進の番号）だけを置き、その `MathBox` を行のユニットの `uMathBoxes` に持つ。
行の中の TikZ の図も一つの `MathBox`（`MathBoxPicture`）であり、図のキー、幅、高さ、深さを持つ（[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。
図のキーは中身と引数の文字列から作り、原稿での順番を使わない。
行分割のキャッシュは、形式の名前を `GOLEM_GALLEY_FLOW_V5` とし、キーに `uMathBoxes` を含める（[root ADR 0761](adr/0761-eliminate-mathexpr-read-show-roundtrip.md)、[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)、[root ADR 0810](adr/0810-tell-nodes-at-the-same-place-apart.md)）。

各出力での数式の書き方は次のとおりである（[root ADR 0643](adr/0643-math-in-pdf-html-epub-and-text-outputs.md)）。
PDF と pdf-screen では、インライン数式とディスプレイ数式の行ごとに構造要素 `Formula` を置き、構造要素と字形の `ActualText` に `golem-math` の `mathExprToTex` が作る展開後の TeX 文字列を入れ、数式番号は `Formula` の外の文字として書き、しおりには `$` を除いた書き手の原文を入れる。
PDF のテキスト抽出では、式ごとに展開後の TeX を本文の読み順で一度だけ得られる（[root ADR 0828](adr/0828-extract-math-and-figure-labels-from-pdf.md)）。
HTML と EPUB では、インライン数式を `display="inline"` の MathML Core `math` 要素に、ディスプレイ数式を `div.equation` の CSS グリッド（行を `div.equation-row`、`&` で区切った各列を `display="block"` の `math` 要素、番号を `math` の外の `span.equation-number`）に出し、`alttext` に展開後の TeX 文字列を入れる。
見出しの中の数式は本文の見出しで MathML を出し、EPUB の nav 文書、HTML の目次、`title` 要素には `$` を除いた書き手の原文を書き、EPUB のパッケージ文書では数式を含む内容文書の項目にだけ `properties="mathml"` を付ける。
プレーンテキストでは、インライン数式を見出しを含めて `$原文$` の形で出し、ディスプレイ数式は行ごとに原文を出し、番号があれば空白を挟んで続ける。
段落の中のディスプレイの数式は、段落と同じ要素の中に出す（[root ADR 0783](adr/0783-keep-a-paragraph-through-display-math.md)）。
PDF と pdf-screen では、段落の全体を一つの `P` とし、数式の行ごとの `Formula` をその中に置く。
HTML と EPUB では、段落の全体を一つの `p` とし、数式を `div` の代わりに `span` を使った同じグリッドにして、`text-indent` を 0 にする。
プレーンテキストでは、文の部分と数式の行を、空行を挟まずに改行で並べ、頭書きの後が数式なら頭書きだけの行を置く。
Markdown では、文の部分と `$$` の数式のあいだに空行を置く。
Markdown では、インライン数式を見出しを含めて `$原文$` の形で出し、コードスパンとコードブロックの外の、数式でない `$` は `\$` と書く。

`@math` を前に置いた `tikz` のコードブロックを図版として組む（[root ADR 0642](adr/0642-tikz-drawings.md)、[root ADR 0701](adr/0701-carry-tikz-source-in-the-figure-ir.md)、[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)）。
囲みの中には `tikzpicture` の中身だけを書き（`tikz-cd` の図式は全体を `\begin{tikzcd}…\end{tikzcd}` で書く）、`tikzpicture` の引数は囲みの `options` に書く。
`\usetikzlibrary` は受け付けず、範囲のライブラリは暗黙に有効とする。
`alt` は必須（欠落時は G02028）とし、`caption`、`width`、`wrap`、`rotate`、`outline`、配置引数、および `@label`、`@nonumber`、`@caption` 属性はほかの図版と同じ規則に従う（`page` は G02171、`web` は G02073）。
`caption` の値は、`@caption` の本文と同じ規則でインラインの列として読み、数式、式文脈、インラインのコマンド、エスケープ、コメントを書ける（[root ADR 0782](adr/0782-read-tikz-caption-attributes-as-caption-text.md)）。
文字列リテラルの値は、エスケープを解く前の字を読むので、`caption="[math: A \cap B]"` の `\cap` は TeX の命令になる。
ただし、`\` と改行は空白とする。
`\"` は、コマンドの引数（`:\"…\"` のシンボルを含む）と式の中では文字列リテラルの引用符とし、地の文、コマンドの中身、数式と行の中の図の原文では字の `"` とする（[root ADR 0787](adr/0787-read-quoted-arguments-in-tikz-captions.md)）。
地の文の `\"…\"` は、前後を空白で区切っても文字列リテラルとして読まない。
`\"…\"` の中では、外側の文字列リテラルのエスケープを解いた後の字をもう一度文字列リテラルとして解くので、字の `"` は `\\\"`、字の `\` は `\\\\` と書き、`\` と改行は空白一つになる。
閉じない `\"` は引用符として読まず、引数では G01017、式では G01020 などの構文のエラーになる。
LSP の改名と、G01102 の修正の候補は、値の中の引用符を `\"` で書く。
`**[…]` で展開した文字列は字として組み、空か空白だけの値は G02170 とする。
`@caption` と `caption` の両方があるときは、`@caption` の本文を使う。
`style.toml` の `[tikz.styles]` には図全体で使うスタイルを書ける。

図の中で数式として読む場所は次のとおりであり、展開と組版は [root ADR 0639](adr/0639-math-notation-ir-and-packages.md) および [root ADR 0640](adr/0640-math-layout.md) に従う。
ノードの文字と `label`、`pin` などの値の中の `$…$` は数式として組み、`tikz-cd` のセルと矢印のラベル（`"f"` など）は `$` を書かずに数式として組む。
図の中の数式の誤りは、本文の数式と同じコードのエラーとし、位置は図の原文でその式を書いた範囲にする。
`\foreach` の変数を含む式のように、組む式が原文にそのままの形で無いときの位置は、図の最初の行にする。
座標の中の `($…$)` は `calc` の座標式として扱い、数式にしない。
ノードやラベルに数式を持つ図を含む本は、ターゲットによらず役割 `math` のフォントを要する。

v1.0.0 が受理する TikZ 構文の範囲は次の表のとおりである（[root ADR 0642](adr/0642-tikz-drawings.md)、[root ADR 0690](adr/0690-draw-tikz-double-lines.md)、[root ADR 0692](adr/0692-connect-tikz-cd-arrows-to-named-labels.md)、[root ADR 0804](adr/0804-draw-or-reject-what-tikz-nodes-say.md)）。
図に書いた命令とキーは、図に反映されるか、エラーになるかのどちらかである。

| 対象 | 受け付ける構文 |
| --- | --- |
| 文 | `\draw \fill \filldraw \path \clip \node \coordinate \matrix \useasboundingbox \tikzset \tikzstyle`、`scope` 環境、列挙した有限の値に対する `\foreach` |
| 座標 | 直交座標、極座標、名前とアンカー、相対座標 `+` と `++`、calc の加減算と内分 |
| パス | 線分、水平と垂直の折れ線、`to edge controls rectangle circle ellipse arc grid plot cycle` |
| 色と線 | `draw`、`fill`、`color`、`line width`、`ultra thin`、`very thin`、`thin`、`semithick`、`thick`、`very thick`、`ultra thick`、`line cap`、`line join`、`rounded corners`、`sharp corners`、`double`、`double=<スウォッチ名>`、`double distance=<長さ>`、`double equal sign distance`、`preaction`、`clip`、`use as bounding box`、色名 |
| 線種 | `solid`、`dashed`、`dotted`、`dash dot`、`dash dot dot`、`dashdotted`、`dashdotdotted` と、それぞれに `densely` か `loosely` を付けたもの、`dash pattern`、`dash phase`、`dash` |
| 不透明度 | `opacity`、`draw opacity`、`fill opacity`、`text opacity`、`transparent`、`semitransparent`、`nearly transparent`、`nearly opaque` |
| 矢印と飾り | `->`、`<-`、`<->`、`>=<矢じり>`、`Stealth`、`Latex`、`shorten <`、`shorten >`、`shift left`、`decorate`、`decoration`（`zigzag`、`snake`、`brace`、`mirror`、`amplitude`、`segment length`、`aspect`、`raise`） |
| 変換 | `scale`、`xscale`、`yscale`、`rotate`、`rotate around`、`shift`、`xshift`、`yshift`、`xslant`、`yslant`、`x`、`y` |
| 曲線とプロット | `bend left`、`bend right`、`in`、`out`、`looseness`、`min distance`、`max distance`、`domain`、`samples`、`samples at`、`variable`、`smooth`、`sharp plot` |
| 円と格子 | `radius`、`x radius`、`y radius`、`start angle`、`end angle`、`delta angle`、`step`、`xstep`、`ystep` |
| ノードの形と寸法 | `shape`、`rectangle`、`circle`、`ellipse`、`diamond`、`coordinate`、`regular polygon`、`regular polygon sides`、`inner sep`、`inner xsep`、`inner ysep`、`outer sep`、`minimum size`、`minimum width`、`minimum height` |
| ノードの位置 | `at`、`anchor`、`above`、`below`、`left`、`right` とその組み合わせ、`of` を付けた相対の位置、`node distance`、`on grid`、`pos`、`midway`、`near start`、`near end`、`very near start`、`very near end`、`at start`、`at end`、`auto`、`swap`、`sloped` |
| ノードの字 | `text`、`font`、`align`、`text centered` |
| ノードの名前とラベル | `name`、`label`、`label distance`、`pin`、`pin distance`、`pin edge`、`initial text`、`initial distance`、`initial where` |
| 行列 | `matrix of nodes`、`matrix of math nodes`、`row sep`、`column sep`、`nodes` |
| スタイル | `.style` と、定義したスタイル名、`every node`、`every path`、`every label`、`every pin`、`every pin edge`、`every edge`、`every matrix`、`every loop`、`every state` |
| 輪とオートマトン | `loop`、`loop above`、`loop below`、`loop left`、`loop right`、`state`、`state without output`、`accepting`、`accepting by double`、`initial`、`initial by arrow`、`initial above`、`initial below`、`initial left`、`initial right` |
| 可換図式 | `tikzcd` の矩形のセル、`&` と `\\`、`\arrow` と `\ar`、`r l u d` の連結、引用符で囲むラベル、`'` による反対側への配置、`name=<名前>`。環境の引数は `row sep`、`column sep`、`sep`、`arrows`、`labels`、`cells` |
| `tikzcd` の矢印の引数 | `from=<名前>`、`to=<名前>`、`rightarrow`、`leftarrow`、`leftrightarrow`、`Rightarrow`、`Leftarrow`、`Leftrightarrow`、`equal`、`equals`、`hook`、`hook'`、`hookrightarrow`、`hookleftarrow`、`tail`、`rightarrowtail`、`two heads`、`twoheadrightarrow`、`maps to`、`mapsto`、`mapsfrom`、`Mapsto`、`to head`、`no head`、`no tail`、`dash`、`dashed`、`dashrightarrow`、`dashleftarrow`、`phantom`、`crossing over`、`description`、`swap`、`labels`、`bend left`、`bend right`、`in`、`out`、`looseness`、`shift left`、`shift right`、`shorten`、`start anchor`、`end anchor` と、線と色のキー |
| グラフ | `axis`、`semilogxaxis`、`semilogyaxis`、`loglogaxis` の環境、`\addplot coordinates` の点列、`\addplot` の一変数式、`\addlegendentry`（引数は受け付けない） |
| `axis` の引数 | `width`、`height`、`scale only axis`、`xmin`、`xmax`、`ymin`、`ymax`、`axis lines`、`axis x line`、`axis y line`、`xlabel`、`ylabel`、`title`、`xtick`、`ytick`、`xticklabels`、`yticklabels`、`grid`、`xmajorgrids`、`ymajorgrids`、`legend pos`、`legend entries`、`domain`、`samples`、`axis equal`、`axis equal image`、`enlargelimits`、`clip`、`unbounded coords`、`xmode`、`ymode` |
| `\addplot` の引数 | `mark`、`only marks`、`no marks`、`no markers`、`domain`、`samples`、`samples at`、`variable`、`unbounded coords`、`restrict y to domain`、`forget plot` と、線と色のキー |
| 式 | 十進数、`x`、括弧、四則、整数べき、`sin cos sqrt exp ln`、`\pgfmathsetmacro` と `\pgfmathparse` |

二重線は、始点と終点が異なる不透明で端が平らな実線の単一線分に適用し、`double` の既定の内側幅は `0.6pt`、`tikzcd` の `Rightarrow` と `equal` の既定間隔は基準の数式サイズの 5 分の 1 とする（[root ADR 0690](adr/0690-draw-tikz-double-lines.md)）。
`tikzcd` のラベル名には ASCII 英字で始まり ASCII 英数字、ハイフン、アンダースコアから成る名前を使え、`r`、`l`、`u`、`d` の小文字だけを連ねた名前は方向と衝突するため受け付けない（[root ADR 0692](adr/0692-connect-tikz-cd-arrows-to-named-labels.md)）。
名前を参照する矢印に相対方向や新しいラベル名を併用したときは G08812、未定義のラベル参照は G08817、重複定義は G08822、不正な名前は G08810 とする。

`xmode` と `ymode` は、軸の目盛りを等間隔（`normal` と `linear`）か、10 を底とする対数（`log`）にする（[root ADR 0807](adr/0807-plot-axes-on-logarithmic-scales.md)）。
`semilogxaxis`、`semilogyaxis`、`loglogaxis` は、それぞれ `xmode=log`、`ymode=log`、その両方を引数の先頭に書いた `axis` と同じである。
対数目盛りの向きでは、範囲、目盛り、標本、点の値を、対数ではなく元の値で書く。

対数目盛りの向きの範囲と目盛りは、次のとおりに決める。

- 範囲を書かなければ点の最小と最大を端とし、端が等しければ下を十分の一に、上を十倍にする。点が無ければ 1 から 10 とする。
- `enlargelimits` は、両端とも書いていない向きを、対数をとった長さの一割ずつ両側に広げる。
- `axis lines=middle` の線は、対数目盛りの向きでは下の端を通る。
- `domain=a:b` の標本は、a と b のあいだに等しい比で取る。x が対数目盛りの軸の式には、`domain` か `samples at` が要る。
- 目盛りを書かなければ、範囲に入る 10 の整数乗を、6 個以下になる間隔で置く。二つ未満なら 1、2、5 の 10 の整数乗倍、それも二つ未満なら 1 から 9 の 10 の整数乗倍とし、それでも二つ未満なら G08816 とする。
- 目盛りの字は、10 の整数乗を `$10^{k}$`、ほかを `$m\cdot 10^{k}$` と組み、値を丸めない。
- 自動の目盛りが 10 倍ごとに並ぶときだけ、あいだの 2 倍から 9 倍に、字の無い長さ 0.1 cm の目盛りを引く。

対数目盛りの向きの 0 以下の値と、下の端が上の端より大きい範囲は、G08816 とする。
0 以下の点だけは、`unbounded coords=discard` で除くか、`unbounded coords=jump` でそこで線を切れる。

対数目盛りの向きのある軸の中では、`\addplot` のほかの文の座標も元の値で書き、点と点のあいだの線は曲げずに引く。
相対座標、極座標、calc、単位の無い半径、`grid`、`plot`、`arc` は、長さの意味が決まらないので G08812 とする。
次のものも、同じ理由で G08812 とする。

- 対数目盛りの向きの、単位の付いた座標
- `axis equal` と `axis equal image`
- パス、座標、`scope` に書いた変換と、ノードに書いた単位の無い `shift`。ただし、`xshift`、`yshift`、単位の付いた `shift` は書ける

次のキーは、図を変えないが受け付ける（[root ADR 0804](adr/0804-draw-or-reject-what-tikz-nodes-say.md)）。

| キー | 理由 |
| --- | --- |
| `ampersand replacement` | `\&` をいつも区切りとして読む |
| `compat` | pgfplots の版を選ぶだけで、Golem の図は一通りである |
| 囲みの図の `baseline` | 囲みの図は行のベースラインに載らない |

次のキーは、書いた所の図に反映できないので、G08812 とする（[root ADR 0804](adr/0804-draw-or-reject-what-tikz-nodes-say.md)）。

| 書いた所 | キー |
| --- | --- |
| `\addplot` | `mark size` と、`shift`、`scale`、`rotate` などの変換 |
| ノード、行列のセル、`\matrix` | `preaction`、`decorate`、`clip`、`use as bounding box` |
| 行列のセルと `\matrix` | `label`、`pin`、`initial`、`above` や `right=of` などの位置 |
| `\matrix` | ノードの形、`minimum size`、`minimum width`、`minimum height`、`outer sep`。セルには `nodes={…}` で書く |
| 行列のセル | `base`、`base west`、`base east` のほかの `anchor` |
| `scope` とパス | `label`、`pin`、`initial`、`above` や `right=of` などの位置。ノードに書く |
| パスの途中の `to`、`edge`、`circle`、`ellipse`、`grid`、`plot` の引数 | `shift`、`scale`、`rotate` などの変換。パスか `scope` に書く |
| `pin edge` | `bend left`、`bend right`、`in`、`out`、`looseness` |

`pin edge` と `arc` の引数に書いた `shift`、`rotate` などの変換は、TikZ と同じく図を変えない。
PGF のノードのアンカーは、いまの変換の逆変換を掛けた点になる（[PGF のマニュアル](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/doc/generic/pgf/pgfmanual-en-base-nodes.tex#L543-L547)）。
そのため、ノードからノードへ引く `pin edge` の線は動かない。
`arc` の引数の変換は、引数を読むあいだだけ続き、弧を描く前に終わる（[tikz.code.tex](https://github.com/pgf-tikz/pgf/blob/f7bdae8df96bf809cc5f402f7c34b82aa174d83e/tex/generic/pgf/frontendlayer/tikz/tikz.code.tex#L3650-L3671)）。

`scope` とパスに書いたノードの形、`inner sep`、`outer sep`、`minimum size`、`align`、`anchor`、`label distance`、`pin distance`、`pin edge` は、中のノードが引き継ぐ。
`\matrix` に書いた `inner sep` は枠とセルに、`align` はセルに適用する。
行列のセルは、`|[…]|` の `name=<名前>` か `|(名前)|` で名前を付けられる。

ノード、`label` と `pin` の字、行列のセル、`tikzcd` のセルと矢印のラベル、`axis` の軸の名前と目盛りと凡例の字には、次のキーを適用する（[root ADR 0804](adr/0804-draw-or-reject-what-tikz-nodes-say.md)）。
スタイル、パス、`scope` から引き継いだキーも同じに適用する。

| キー | 字への適用 |
| --- | --- |
| 色名、`color` | 字の色 |
| `text` | 字だけの色。`color` と色名とのあいだでは、後に書いたほうが勝つ |
| `opacity`、`fill opacity`、`text opacity` | 字の不透明度。`text opacity` が無ければ、塗りの不透明度 |
| ノードに書いた `rotate`、`scale` | 枠と字を、アンカーの点を中心に同じだけ回し、拡大する |
| ノードに書いた `shift`、`xshift`、`yshift` | 枠と字を動かす |
| `sloped` | 枠と字を、線の傾きだけ回す |
| `font` | 大きさの命令と、`\bfseries`、`\itshape` だけを受け付ける。`font=\bfseries\small` のように並べられる。後に書いた `font` は、前の `font` を置き換える。枠の寸法の `em` は変えない |
| `align` | 複数の行のそろえ方。`left`、`center`、`right`、`justify` と、同じ意味の `flush left`、`flush center`、`flush right` |
| `text width` | 字を折り返す幅。空の値は、折り返さない |

数式も、分数の横線や根号を含めて、字と同じに変わる。
`scope` やパスに書いた `rotate` と `scale` は、ノードの位置だけを変える。
`\clip` は字にも適用する。
回したノードの縁に線をつなぐときは、回す前の縁を使う。

字のあるノードには、ほかの変換（`xscale`、`xslant`、`rotate around` など）を書けない。
`transform shape`、`align=none`、上の表に無い `font` の値、パスの途中の `[…]` も書けない。
どれも G08812 とする。

`$…$` の外の字は、次のとおり読む。

| 書いたもの | 読み方 |
| --- | --- |
| `{…}` | まとまり。波括弧は字にしない |
| `\%`、`\&`、`\#`、`\_`、`\$`、`\{`、`\}` | その一字 |
| `\\`、`\\[寸法]` | 改行。寸法があれば、行の間隔をその分だけ足す |
| `\tiny`、`\scriptsize`、`\footnotesize`、`\small`、`\normalsize`、`\large`、`\Large`、`\LARGE`、`\huge`、`\Huge` | まとまりの終わりまでの字の大きさ。図の基準の大きさに、順に 0.5、0.7、0.8、0.9、1、1.2、1.44、1.728、2.074、2.488 を掛ける |
| `\textbf{…}`、`\textit{…}` | 波括弧の中の字を、文字スタイル `bold`、`italic` で組む。波括弧が無ければ、次の一字だけを組む |
| `\bfseries`、`\itshape` | まとまりの終わりまでの字を、文字スタイル `bold`、`italic` で組む |
| ほかの `\` で始まる命令 | G08811。書いた所ごとに一つ |

改行は `align` が無くても行う。
`align` が無いノードの行は中央にそろえ、`text width` のあるノードの行は左にそろえる。
`text width` の無いノードの `align=justify` は、左にそろえる。
波括弧の中の `\\` は G08811 とする。
行列では、`\&` と `\\` をセルと行の区切りとして読む。
`~` と `--` は、書いたとおりの字にする。
原稿の改行は、前後の空白と合わせて一つの空白にする。
改行の前か後の字が和文の字（漢字、仮名、和文の約物、全角の字）なら、文字を生まない。

行送りの基準は、`font` を掛けた字の大きさの 1.2 倍とする（[root ADR 0820](adr/0820-widen-tikz-lines-around-tall-formulas.md)）。
上の行の深さと下の行の上端の和に字の大きさの 0.07 倍を加え、基準より 0.00001pt を超えて大きければ、その値まで広げる。
下の行の上端は、文字スタイルとサイズ命令を適用した各部分の字の大きさの 0.88 倍と、各数式の高さのうち最大の値とする。
空行の深さと上端は 0 とする。
`\\[寸法]` の寸法は、負の値も含めて、広げた後の値に足す。

同じ規則を `text width` で折り返した行と、行列のセルの中の行にも使う。
行列の行どうしの間隔には、従来どおり各行の高さと深さに `row sep` を加えた値を使う。
ノードの枠は、各行のベースラインの位置と、行の高さおよび深さで決める。

ノードの太字と斜体は、本文の `[bold: …]` と `[italic: …]` と同じ規則で組む（[root ADR 0805](adr/0805-set-tikz-text-with-paragraph-machinery.md)）。
図のある原稿のファイルで `bold` と `italic` の文字スタイルを引き、`font`、`size`、`color` などの字のキーを適用する。
`size` は、その場所の字の大きさに掛ける。
`color` は、ノードの字の色より優先する。
文字スタイルに書体が無い側は、合成の太字と斜体にする。
同じスタイルを入れ子にしても、一度だけ適用する。
文字スタイルの下線、取り消し線、背景は、図では描かない。
`$…$` の中の字は、スタイルの中に書いても変えない。

`text width` のあるノードの字は、本文の段落と同じ行分割で折り返す（[root ADR 0805](adr/0805-set-tikz-text-with-paragraph-machinery.md)）。
禁則、欧文のハイフネーション、約物の詰め、和文と欧文のアキ、行の調整は、段落スタイル `body` と `[composition]` に従う。
次の点は、本文の段落と異なる。

- 箱の幅は、行の長さによらず `text width` の値とする。字が空でも同じである
- 字下げと、段落の前後の空きを付けない
- `\\` は必ず行を分け、その前後を別の段落として折り返す
- `align=justify` は、段落の最後の行のほかを両端にそろえる
- 字幅の伸縮（`expansion`）を使わない
- 縦組みの本でも、横に組む

数式は、本文の行の中の数式と同じ位置でだけ分ける。
`scope` とパスに書いた `text width` は中のノードが、`\matrix` に書いた `text width` はセルが引き継ぐ。
0 以下の `text width` は G08816 とする。

`text width` より長い語や数式は、分けずに、左の端からはみ出させる。
PDF では、はみ出した行ごとに、本文と同じ G07105 の警告を出す。
位置は、ノードを書いた文である。
`golem preflight` の G09013 には、図の中の行を入れない。

`text width` の無いノードの字は、和文と欧文のあいだにアキを入れずに組む。

`\foreach` の値は、項目と、`/` で区切った各部分の、外側の波括弧を一組だけ外してから代入する。
変数が一つなら `/` で区切らず、波括弧の中の `/` では区切らない。

TikZ の色は `style.toml` のスウォッチおよび `{cmyk:cyan,c;magenta,m;yellow,y;black,k}` を受け付け、RGB、HTML、HSB の色模型は G08815 のエラーとする。
TikZ の図の中だけで引ける xcolor 基本 19 色の既定 CMYK スウォッチ（0%〜100%、`style.toml` で上書き可）は次のとおりである。

| 名前 | C | M | Y | K | 名前 | C | M | Y | K |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `red` | 0 | 100 | 100 | 0 | `lightgray` | 0 | 0 | 0 | 25 |
| `green` | 100 | 0 | 100 | 0 | `brown` | 0 | 50 | 75 | 50 |
| `blue` | 100 | 100 | 0 | 0 | `lime` | 25 | 0 | 100 | 0 |
| `cyan` | 100 | 0 | 0 | 0 | `olive` | 0 | 0 | 100 | 50 |
| `magenta` | 0 | 100 | 0 | 0 | `orange` | 0 | 50 | 100 | 0 |
| `yellow` | 0 | 0 | 100 | 0 | `pink` | 0 | 25 | 25 | 0 |
| `black` | 0 | 0 | 0 | 100 | `purple` | 0 | 75 | 25 | 25 |
| `gray` | 0 | 0 | 0 | 50 | `teal` | 100 | 0 | 50 | 50 |
| `white` | 0 | 0 | 0 | 0 | `violet` | 50 | 100 | 0 | 0 |
| `darkgray` | 0 | 0 | 0 | 75 | | | | | |

TikZ の diagnostic コードは、構文エラーに G08810、未対応の命令とライブラリに G08811、未対応キーおよび組み合わせに G08812 を割り当てる。
未定義スタイルは G08813、未定義色は G08814、未対応色模型は G08815、計算と範囲外寸法は G08816 とする。
未定義のノードとラベルは G08817、未対応環境は G08818、外部データは G08819 とする。
三次元プロットは G08820、範囲外 `samples` は G08821、`tikzcd` 重複ラベルは G08822 とする。

PDF ではパスを DeviceCMYK（不透明度 1 未満はページ固有の `ExtGState` の `ca`/`CA` で指定し、透明グループは付けない）、ノードの文字を、色、不透明度、行列を付けたフォントの文字として書き、図全体を構造要素 `Figure` で囲む（中に `Formula` 要素は置かない）。
HTML と EPUB では、`golem-typeset` が文字と数式を、PDF と同じ色、不透明度、向きの字形輪郭パスにした SVG を生成し、`images/golem-tikz/<sha256>.svg`（衝突時は `-1` 等を付与、同一内容は共有）として出力する。

行の中の図は、囲みの図と同じ `golem-tikz` で図の IR にし、インラインの数式と同じ一つの箱として行に入れる（[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。
箱は描いた形の外接矩形（`\useasboundingbox` があればその矩形）であり、囲みの図が持つ 0.5pt の余白を付けない。
幅、高さ、深さは、本文の字の大きさに対する比で持ち、箱のある所の字の大きさを掛けて使う。
したがって、段落の本文では TikZ に書いた寸法のとおりになり、見出しと注では字に合わせて大きさが変わる。

図の引数の `baseline` で、行のベースラインに載せる高さを決める。

| `baseline` の値 | 行のベースラインに載る高さ |
| --- | --- |
| 無し、`default` | 箱の下端 |
| 値の無い `baseline` | y 座標が 0 の高さ |
| 寸法 | y 座標がその寸法の高さ |
| `(ノード.アンカー)`、`(ノード)` | 描き終えた図での、その点の高さ |
| `(current bounding box.アンカー)` | 箱の、そのアンカーの高さ |
| `(x,y)` などの数の座標 | その点の高さ（単位は 1cm） |

寸法と数の座標には、引数の `scale`、`rotate`、`xshift`、`yshift`、`x`、`y` を当てない。
`tikzcd` に `baseline` が無ければ、一行の図式はセルの字のベースライン、二行以上の図式は y 座標が 0 の高さを載せる。
読めない値は G08812、無いノードは G08817 とし、ベースラインが箱の外にあれば高さか深さは負になる。
囲みの図の `baseline` は、値を見ずに読み捨てる。

図の前後の空きは、字のクラス `western` として段落スタイルの `aki-set` で決め、行分割の候補は数式の箱と同じに置く。
高さと深さの和が行送りを超える図は、`[fonts.math]` の有無によらず、数式と同じ規則で段落の行を格子の行の単位に広げる。
見出し、表のセル、注では広げない。
行が広がっても diagnostic は出さず、G08803 も出さない。
行長より広い図は縮めずに置き、G08802 の警告を出す。
縦組みでは、図の全体を時計回りに 90 度回し、数式と同じく字の中心から 0.3em の所にベースラインを置く。
`[fonts.math]` が要るのは、ノードかラベルに数式を持つ図だけである。

各出力での行の中の図の書き方は次のとおりである（[root ADR 0786](adr/0786-place-tikz-pictures-in-lines.md)）。

| 出力 | 形 |
| --- | --- |
| PDF と pdf-screen | まわりの文の構造要素の中の `Figure`。`Alt` に代替文字列、`BBox` に図の箱を書き、`Formula` と `ActualText` は置かない |
| HTML と EPUB | `img` 一つ。`src` は `images/golem-tikz/` の下の SVG、`alt` は代替文字列 |
| プレーンテキスト | 代替文字列 |
| Markdown | `![代替文字列](SVG のパス)` |
| しおり、柱、HTML の目次、EPUB の nav 文書、`title` 要素 | 代替文字列 |

PDF と Markdown の目次は見出しのインラインを組むので、図を置く。
HTML と EPUB の `img` の大きさと位置は、`style` 属性に `em` で書く。
高さを h、深さを d とすると、横組みでは `height` を h + d、`vertical-align` を −d とする。
縦組みでは時計回りに 90 度回した SVG を使い、`width` を h + d、`vertical-align` を (h − d) ÷ 2 − 0.3em とする。
縦書きの行ではブラウザーが画像の中央を行の中央に置くので、この値で図のベースラインが PDF と同じ所に来る。

コードの行は `[text, number, diff-mark, highlight, callouts, span]` であり、`span` は行の本文の原稿の範囲か null である（[docs/adr/0218](adr/0218-page-starts-inside-code-blocks.md)）。
範囲は、差分の印の後から、注釈の印を外す前の行の終わりまでとする。
`@listing` の行と、Emet の関数が作ったコードの行は null を持つ。
五つの要素のコードの行は、ほかのスキーマの誤りと同じく `スキーマに合いません: コードの行` とし、プラグインの出力なら G06009 になる。
コードの行の範囲も、ほかの範囲と同じく `Golem.Doc.Validate` で検査する。
プラグインの SDK は、コードブロックを `BlockBody::Other` として CBOR のまま通すので、SDK の型は変わらない。

表は `[14, table]` であり、`table` は `[aligns, widths, caption, nonumber, style, header, rows]` である（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。
表のスタイルの名前のある表は、最後に八つ目の要素 `table-style`（文字列）を持つ（[root ADR 0526](adr/0526-table-styles-with-vertical-rules.md)）。
名前の無い表は七つの要素で書き、プラグインは八つ目を省いても null を書いてもよい。
`widths` は列ごとの幅の並びか空の並びであり、幅は次のいずれかである。

- `[0]`：`auto`
- `[1, rational]`：セルの段落スタイルの `zw`
- `[2, uint64]`：sp
- `[3, rational]`：列が分け合う幅に対する割合

`caption` は inlines か null、`style` はセルの段落スタイルの名前か null（組み込みの `table`）である。
以前の表のタグ 5 は廃止し、使い回さない。
プラグインと `.emet` の関数が返す表の段落スタイルは、段落と同じく G02047 で検査する。
プラグインの SDK の `BlockBody::Table` は、同じ七つの欄を持ち、幅を CBOR の値のまま通す。

引用は `[25, span, [1* cite-item]]` であり、`cite-item` は `[key, locator / null, prefix: inlines, suffix: inlines]`、`locator` は `[label, value]` である（[docs/adr/0266](adr/0266-citation-locators-and-multiple-keys.md)）。
`label` は、CSL 1.0.2 の位置の種類の 26 の語（`"page"`、`"chapter"` など）である。
`value` は、`[0, uint64]`（数）、`[1, uint64, uint64]`（範囲）、`[2, tstr]`（空でない文字列）のいずれかである。
以前の引用のタグ 15 は廃止し、使い回さない。
プラグインの SDK の `Inline::Cite` は `items: Vec<CiteItem>` を持ち、位置の種類を文字列のまま通す。
年だけの一件は、通常の四要素の後に五つめの要素 `"year"` を持つ（[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md)）。
通常の一件は、従来の四要素のままである。
SDK の `CiteItem.form` は `CitationForm::Normal` か `CitationForm::Year` で、`CiteItem::key` は前者を作る。
Emet では、通常の `Inline.CiteItem` のほかに、同じ四つの引数を取る `Inline.CiteYearItem` を使う。

脚注は `[23, span, uint64, [+ block]]`、傍注は `[24, span, uint64, [+ block]]` であり、本文はブロックの並びである（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
脚注、傍注、章末の注は、ラベルを持つときだけ、本文の後に五つめの要素としてラベルの文字列を持つ（`? label: tstr`、[root ADR 0422](adr/0422-references-to-notes.md)）。
ラベルのない注のバイト列は、ラベルを足す前と同じである。
プラグインの SDK の `Inline::Note`、`Inline::Sidenote`、`Inline::Endnote` は、`label: Option<String>` を持つ。
以前の脚注と傍注のタグ 12 と 13 は廃止し、使い回さない。
`Golem.Doc.Validate` は、脚注の本文が段落スタイルのない段落の一つ以上の並びであることと、傍注の本文が段落スタイルのない段落をちょうど一つ持つことを検査する。
本文の段落のインラインには、ほかのインラインと同じ検査（改行の位置、リンク、言語のタグなど）を当てる。
章末の注は `[26, span, uint64, [+ block]]` であり、`Golem.Doc.Validate` は脚注と同じく、本文が段落スタイルのない段落の一つ以上の並びであることを検査する（[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
プラグインの SDK の `Inline::Note`、`Inline::Sidenote`、`Inline::Endnote` は、本文を `Vec<Block>` で持つ。
SDK は、`note_body` で一つの段落の本文を作り、`note_paragraphs_mut` で本文の段落のインラインを辿る。

地の文の要素は、出どころの表（「[地の文の出どころの表](#地の文の出どころの表)」）を、四つめの欄に持てる（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
CBOR では `[0, span, text, ? origins]` で、`origins` は区間の列 `[* [kind, count, span]]` である（`golem-doc.cddl`）。
`kind` は 0 が一対一の区間、1 が字句の区間、2 がノードの区間で、`count` は区間の文字の数である。
ホストは、表が地の文の文字の数と合うときだけ送り、合わない表を受け取れば不正な出力にする。
表を持たない地の文は、全体が一つのノードの区間であるものとして扱う。
ホストは、借りた位置を持つノードを、ファイルの先頭の範囲で送る。
意味論 IR の形は変わるが、9 はまだどのリリースにも含まれていないので、ABI のバージョンは 9 のままである（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。

#### 出力の不変条件

ホストは、プラグインの出力を受け取るたびに、スキーマと意味論上の不変条件を検査し、違反はコンパイルエラーとする。
処理系の内部では型で保証している不変条件も、wasm の境界を越えると保証されなくなるためである。
検査する不変条件には、次の二つを含む。

- 図版のキャプションのブロックが段落だけであること（`図版のキャプションには段落だけを置けます`、[docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)）
- `nonumber` が真のコードブロックがキャプションを持つこと（`キャプションのないコードブロックは番号を持たないので、@nonumber は要りません`、[docs/adr/0200](adr/0200-figures-and-listings-without-numbers.md)）

表の不変条件は、次の四つである（[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。

- `widths` が空か、列の数と同じ長さであること
- `auto` のほかの幅が 0 より大きいこと
- `nonumber` が真の表がキャプションを持つこと
- `style` が組み込みの `table` を名前で書かないこと（`table` は null で書く。`body` は名前で書く）

フィルタの出力のノードの位置は、要求に含まれていた範囲か、ファイルの先頭か、要求の地の文の出どころの表から作れる範囲に限る（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
出どころの表から作れる範囲とは、要求のある地の文の、ある文字の並びに `Inline.spanOf` が返す範囲である。
出力の地の文が出どころの表を持つときは、表の区間の範囲も同じ規則で検査する。
受け取った地の文を変えずに返したときは、表はそのまま保たれる。
ホストは、ファイルの先頭を位置に持つ出力のノードに、そのフィルタを並べた `[[filters]]` の項目の `plugin` の値の位置を構成の位置として付け、「[フィルタが作ったノードの位置](#フィルタが作ったノードの位置)」の規則で位置を決める。
フィルタの出力の不変条件の違反（`Golem.Doc.Validate` の検査）は、誤りのノードごとに一つの G06009 にし、そのノードの位置に出す。

#### ABI のバージョン

プラグインとの ABI のバージョンは 9 である。
プラグインの `golem_abi_version` が返す値がこれと違えば、ホストは読み込みを止める（[golem-plugin ADR 0001](golem-plugin/adr/0001-wasm-host-and-abi.md)）。

バージョンは、リリース（`v` で始まるタグ。プレリリースを含む）を単位に上げる（[docs/adr/0052](adr/0052-plugin-abi-version-bump-rule.md)）。
ABI を変えるとき、今のバージョンがすでにリリースに含まれていれば一つ上げ、まだどのリリースにも含まれていなければ変えない。
そのため、二つのリリースのあいだで、バージョンは高々一つしか上がらない。
また、リリースに含まれたバージョンの ABI は、後から変えない。
ABI の変更には、次の四つを含める。

- CDDL の変更
- `Golem.Doc.Validate` の不変条件の変更
- プラグインが export する関数の取り決めの変更
- 形を変えずに、欄の値の意味を変えること

1.0.0 の後は、ABI を予告した後の minor のバージョンでだけ変え、patch のバージョンでは変えない（[docs/compatibility.md](compatibility.md) の「予告している ABI の変更」、[docs/adr/0174](adr/0174-compatibility-promises-for-1-0.md)）。

これらの規則は CI が確かめる。
CI の `changes` ジョブの `scripts/ci/abi-version.sh` は、直前のリリースのタグと比べて、CDDL と `Golem.Doc.Validate` がコメントと空白を除いて同じならバージョンも同じであり、違えばバージョンが一つ上がっていることを確かめる。
直前のリリースが `v1.0.0` 以降なら、`scripts/ci/abi-version.sh` は、予告と patch の規則も確かめる。

ABI のバージョンは、`Golem.Doc.IR` の `abiVersion`、`Golem.Plugin` の `abiVersion`、CDDL の `document` の規則の `abi-version` の三か所に書き、三つは同じ整数である（[root ADR 0738](adr/0738-design-and-validate-ir-and-plugin-abi.md)）。
CI の `changes` ジョブの `scripts/ci/abi-version-agree.sh` は、リリースのタグがなくても、三つが一致することを確かめる。
`Golem.Doc.Cbor` は `scripts/ci/abi-version.sh` の比較の対象にしない。
符号化の変更は、生成した文書の CBOR の往復と CDDL の検証のテスト、廃止したタグと前後のバージョンを拒むテストで守る（[root ADR 0738](adr/0738-design-and-validate-ir-and-plugin-abi.md)）。

### 呼び出し規約

ホストはプラグインに import を一切渡さず、時計、乱数、ファイル、ネットワークに触れさせない。
呼び出し規約、実行量の上限、出力の検証の詳細は、golem-plugin の ADR に定める。

一回の呼び出しで実行できる命令の数（wasmtime の fuel）には、呼び出しの種類ごとに上限がある。

- コマンド、ブロックコマンド、データの検査：10 億（`Golem.Plugin.defaultFuel`）
- フィルタ：`10 億 + 10000 × 文書のバイト数`（[docs/adr/0124](adr/0124-filter-fuel-by-document-size.md)、`filterFuel`、`fuelPerDocumentByte`）

文書のバイト数は、フィルタの要求に入れる文書の CBOR のバイト数であり、データは数えない。
上限は文書のバイト列だけで決まるので、同じ入力からは同じ位置で同じ G06009 になる。

環境変数 `GOLEM_DEBUG_PLUGIN_FUEL` があれば、ホストは呼び出しごとに `golem-debug-fuel: mode=<呼び出しの種類> request=<要求のバイト数> fuel=<上限> used=<使った数> status=<結果>` の一行を標準エラーに書く。
上限を使い切ったときの `used` は、上限の全部である。
この環境変数があっても、出力のファイルと diagnostic は変わらない。

プラグインは、`golem_describe` の応答で、提供するものと受け取るものを宣言する（[docs/adr/0107](adr/0107-named-describe-fields.md)、[docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)、[docs/adr/0122](adr/0122-block-commands-in-plugins.md)）。
欄は、提供するコマンド（`commands`）、フィルタ（`filters`）、チャネル（`channels`）、受け取るデータの名前（`data`）、受け取る本の文脈の名前（`context`）、ブロックコマンド（`blocks`）、数式の区切り（`math-delimiters`）である。

- 応答は、欄の名前から配列へのマップである。欄の順は問わない。
- 書かない欄は、空の配列と同じである。
- 未知の欄、二度書いた欄、配列でない欄の値、マップでない応答は、不正な `golem_describe`（G06005）になる。

### 数式の区切りの宣言

プラグインは、`golem_describe` の欄 `math-delimiters` で、数式の区切り `$` と `$$` を足せる（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。
宣言は一般の字句の拡張ではなく、ほかの字や、数式のほかの読み替え先は書けない。
区切りごとの読み方は、数式の節の「`$` と `$$` の数式」に書いた。

- 知らない区切りと、二度書いた区切りは、不正な `golem_describe`（G06005）になる。
- 二つ以上のプラグインが同じ区切りを宣言すると、区切りごとに一つの G06013 になる。

処理系は、原稿を構文解析する前に宣言を読む。

1. マニフェストを読む。
2. `[plugins]` のそれぞれの wasm を読み、`golem_describe` の応答を得る。`[plugins]` が空なら、この手順を省く。
3. 宣言された区切りの集合を構文の設定とし、原稿を構文解析する。
4. プラグインのデータの検査、上書きの検査、評価を進める。手順 2 で読んだプラグインを使い、wasm を二度読まない。

章の評価のキャッシュのキーには、区切りの集合を含める。

構文の設定は、入口ごとに次のとおりに決まる。

| 入口 | 構文の設定 |
| --- | --- |
| `golem check`、`golem build`、`golem lint`、`golem inspect --as ir` と `--as cbor` | 上の手順で得る |
| `golem fmt`、`golem migrate` | 手順 1 から 3 で得る |
| 言語サーバー | 評価したプロジェクトの設定を、編集中の原稿の解析、整形、色分けに使う。`manifest.toml`、`plugins.lock`、wasm が変われば、開いている原稿を読み直す |
| `golem inspect --as cst` と `--as ast`、プロジェクトの外の原稿 | 区切り無し |

プロジェクトのフォルダの下の原稿は、`manifest.toml` の章に載せていなくても、プロジェクトの原稿とする。

プラグインの読み込みに失敗したとき（プラグインの機能の無いビルドの G06106 を含む）は、次のとおりにする。

- `golem check` と `golem build` は、プラグインのエラーを出し、原稿を区切り無しで読む。
- `golem fmt` と `golem migrate` は、プラグインのエラーを出し、どのファイルも書き換えずに終了コード 1 で終わる。区切りを知らずに整形すると、式の中の字を変えるおそれがあるからである。
- 言語サーバーは、整形の結果を返さない。

### データ

プロジェクトは、プラグインに設定や辞書のデータをファイルで渡せる（[docs/adr/0105](adr/0105-plugin-data.md)）。
プラグインはファイルを読めないので、ホストがファイルを読み、要求に入れて渡す。

```toml
[plugins.lookup]
url = "https://example.com/lookup-1.0.0.wasm"
data = { table = "data/words.tsv" }
```

データの宣言と検査の規則は、次のとおりである。

- `[plugins.<名前>]` の `data` は、データの名前から、プロジェクトのルートを基準にしたパスへの表である。
- プラグインは、受け取るデータの名前を `golem_describe` の応答の `data` の欄で宣言する。名前は英小文字で始まり、英小文字、数字、`-` だけからなり、重ならない。宣言にない名前を `data` に書くと G06102 になる。
- `data` の欄を `["*"]` にしたプラグインは、名前の形に合うどんな名前のデータも受け取る（[docs/adr/0119](adr/0119-plugin-data-of-any-name.md)）。表ごとにファイルを渡すプラグインのように、名前をプロジェクトが決めるときに使う。`*` はほかの名前と並べられず、`["*", "table"]` は不正な `golem_describe`（G06005）になる。`*` のプラグインでも、形の誤った名前は G06102 になる。ホストは `Golem.Plugin.takesData` で判定する。
- パスの形の誤り（URL、絶対パス、ルートの外。シンボリックリンクの先も含む）は G03003、ファイルがなければ G06101 になる。
- 一つのプラグインのデータの大きさの合計は 64 MiB までとし、超えると G06103 になる。

データの渡し方は、次のとおりである。

- ホストはファイルのバイト列を解釈せずに渡す。形式（TSV、JSON など）の解釈は、プラグインが行う。
- コマンドとフィルタの要求は、最後の欄にデータを持つ。データは `[名前, バイト列]` の組の配列で、名前の順に並び、`data` に書いた名前だけを含む。
- データは原稿と同じくプロジェクトの入力であり、ハッシュを `plugins.lock` に記録しない。同じ原稿と同じデータからは、同じ出力になる。
- LSP は、データのファイルを `@table` のファイルと同じく監視し、変わればプロジェクトを評価し直す。エディタで開いているファイルは、エディタの内容を使う。

プラグインは、任意の export `golem_check_data` でデータを検査できる（[docs/adr/0120](adr/0120-plugin-data-check-at-load.md)）。
ホストは、プラグインを読み込んでデータを読んだ後に、この関数を一度だけ呼ぶ。

- 呼び方は `golem_invoke` と同じで、要求は `[data]`、応答は `[* data-diagnostic]` である。`data-diagnostic = [code: tstr, severity: 0 / 1, name: tstr / null, line: uint64 / null, message: tstr]` で、`name` はデータの名前か null、`line` は 1 から数えた行の番号か null である。
- ホストは、`name` のデータのファイルの `line` 行めの先頭（null ならファイルの先頭）を位置とする diagnostic にする。行は、ファイルの先頭と、最後のバイトでない LF の後から始まる。空のファイルも 1 行めを持つ。
- `name` が null の diagnostic は、特定のデータのファイルでなく、プラグインに渡したデータの全体（必須のデータが渡されていないことなど）についてのものである。ホストは `manifest.toml` の先頭を位置とする。G06101 から G06103 と同じ位置である（[docs/adr/0136](adr/0136-missing-plugin-data-at-load.md)）。
- `name` が渡したデータの名前でない応答、ファイルにない行を指す応答、`name` が null で `line` が null でない応答は、不正な応答（G06009）とする。位置は `manifest.toml` の先頭で、メッセージは `<プラグイン>.golem_check_data: <理由>` である。
- `code` には、コマンドとフィルタの diagnostic と同じ規則を当て、ホストが `<宣言名>/<コード>` の形にする（[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md)）。
- エラーを一つでも返したプラグインは、読み込みの誤りとして扱う。ホストはそのコマンドを呼ばず、評価は G02022 と G02090 の箇所を G02282 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。警告だけなら、プラグインは読み込まれる。
- データのファイルには、diagnostic の位置のために FileId を振る。振るのは diagnostic が指すファイルだけで、`@table` と `@listing` で読むファイルの後から、パスの順に振る。
- export がないプラグインは呼ばない。そのときは、データの誤りをコマンドとフィルタの呼び出しのときにプラグインが報告する。

### ブロックコマンド

プラグインは、行頭の `@name` で呼ぶブロックコマンドを提供できる（[docs/adr/0122](adr/0122-block-commands-in-plugins.md)）。

ブロックコマンドの名前は、`golem_describe` の `blocks` の欄で宣言する。
名前の形はデータの名前と同じ（英小文字で始まり、英小文字、数字、`-` だけ）である。
次の名前は、不正な `golem_describe`（G06005）になる。

- 形の誤った名前（`ブロックコマンドの名前が不正です: <名前>`）
- 二度書いた名前（`ブロックコマンドの名前が重複しています: <名前>`）

ブロックコマンドの名前は、インラインのコマンドの名前と別の名前空間にある。
`@name` はブロックコマンドだけを、`[name ...]` はインラインのコマンドだけを呼ぶ。
二つのプラグインが同じブロックコマンドを宣言すると、G06006（`複数のプラグインが同じブロックコマンドを提供しています: @<名前>（<プラグイン>、...）`）になる。

プラグインは、上書きできる組み込みのブロックコマンド（「種類」の節の表）を、マニフェストの `block-overrides` で宣言して上書きできる（[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。
組み込みのブロックコマンドの名前（`Golem.Eval.Builtin.builtinBlockCommands`。属性、`manifest`、`style-def`、`set`、`import` を含む）は、golem-plugin の `golem_describe` の検査では拒まない。
golem-evaluate が、インラインのコマンドの `overrides` と同じく、マニフェストと照らして次のものを報告する。

- 組み込みのブロックコマンドと同じ名前を提供し、`block-overrides` に書いていない（`組み込みのブロックコマンドと衝突しています（block-overrides で宣言してください）: <プラグイン>.@<名前>`）。
  G06007 で、提供した名前ごとに一つ出す。
- 上書きできない組み込みのブロックコマンド（Golem の仕組みを決めるものと `frame`）と同じ名前を提供した（`上書きできない組み込みのブロックコマンドと衝突しています: <プラグイン>.@<名前>`）。
  宣言を足しても直らないので、G06108 で、提供した名前ごとに一つ出す（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- `block-overrides` に、プラグインが提供していないブロックコマンドを書いた（`プラグインが提供していないブロックコマンドを block-overrides に書いています: <プラグイン>.@<名前>`）。
  上書きできる組み込みのブロックコマンドでない名前を書いた（`上書きできる組み込みのブロックコマンドではありません: <プラグイン>.@<名前>`）。
  どちらも G06008 で、書いた名前ごとに一つ出す。
  G06008 の名前は、上書きできない名前を提供していても、G06007 も G06108 も出さない。インラインのコマンドの `overrides` と同じ扱いである。

評価は、ブロックコマンドを、`block-overrides` で上書きを宣言したプラグイン、名前を並べた取り込みが上書きした名前、組み込みのブロックコマンド、ファイルの設定、属性、プラグインのブロックコマンド、名前空間つきの関数、名前を並べて取り込んだほかの名前の関数の順に探し、なければ G02009 とする。
ただし、プラグインの読み込みか検査に誤りがあるときは、G02022 と G02090 と同じく、G02009 の箇所を G02282 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。

呼び出しの要求と応答は、次のとおりである。

- 引数はインラインのプラグインのコマンドと同じく評価し、展開した後の引数を渡す。int64 に収まらない整数は G02091 とし、プラグインを呼ばない。本体はブロックとして評価して渡す。
- 要求は `block-command-request = [2, name, args, body: [* block], span, context, data]` で、`span` は `@` の行と本体の全体の位置である。
- 応答の `output` は、ブロックの列と画像の列の組である（「プラグインが作った画像の図版」の節）。

ブロックコマンドが返せるブロックは限られる。

- 返せるブロックは、段落、箇条書き、番号付きの箇条書き、定義リスト、表、コードブロック、プラグインが作った画像の図版（「プラグインが作った画像の図版」の節）、文書の最上位の区切りで、ラベルを持たない。箇条書きと定義リストの中の区切りは返せない。
- 見出し、一覧の出力、改ページ、改ページの制御、行アキは、不正な出力（G06009、`ブロックコマンドが返せないブロックです: <種類>`）である。ラベルを持つブロックも不正な出力で、メッセージは `ブロックコマンドの出力はラベルを持てません` である。
- 本体から受け取ったブロックは、受け取ったままなら種類によらず返せる。
- ソース位置は、呼び出しの位置か本体の中の位置に限る。遅延した式は、本体の中のものに限る。
- 出力は、`Golem.Doc.Validate.validateCommandBlocks` で意味論 IR の不変条件を検査する。結果の最上位の `Separator` だけは文書の最上位として検査し、ほかは最上位でないブロックとして扱う。段落スタイルは、フィルタの出力と同じく文書の全体で検査する（G02047）。

ブロックコマンドを置ける場所は、組み込みのブロックコマンドと同じく、文書の最上位、箇条書きの項目、定義、本体を持つ `@style` の中、図版のキャプションである。
属性のまとまりの後に続けて書けば、属性は返した最初のブロックに付く（「続けて書いたブロックコマンドと本体」の節）。
フィルタは、ブロックコマンドが返したブロックを、ほかのブロックと区別せずに受け取る。
出力のインラインは、そのプラグインが宣言したチャネルの項目を含められる。

### プラグインが作った画像の図版

ブロックコマンドは、プラグインが作った画像の図版を返せる（[docs/adr/0123](adr/0123-figures-from-plugins.md)）。

応答の出力は、ブロックの列と画像の列の組 `block-output = [blocks: [* block], images: [* plugin-image]]` である。
`plugin-image = [name, format: "svg" / "png" / "jpeg", bytes]` である。
プラグインが作る図版は出力の最上位に置き、`src` に `plugin:<名前>` を書いて同じ応答の画像を指し、`web` を持たない。
画像の名前はデータの名前と同じ形で、応答の中で重ならない。

次の出力は、不正な出力（G06009）である。

- 指す先のない名前
- どの図版からも指されない画像
- `plugin:` でない `src`
- `web` のある図版
- 出力の最上位でない図版（箇条書きと定義リストの中）
- svg、png、jpeg でない形式
- 合計で 64 MiB を超える画像

ただし、図版のキャプションに段落でないブロック（図版を含む）があれば、画像の検査より先に、キャプションの理由（`図版のキャプションには段落だけを置けます`）で不正な出力とする（[docs/adr/0144](adr/0144-figure-captions-hold-paragraphs-only.md)）。
本体から受け取った図版は、受け取ったまま返せる。

ホストは、図版の `src` を `golem-plugin-image://<画像の SHA-256 の 16 進>.<拡張子>`（`.svg`、`.png`、`.jpg`）に置き換える。
同じバイト列の画像は、一つになる。
この名前は `://` を含むので、原稿の `@figure` に書くと URL（G02060）になり、プロジェクトのファイルとは取り違えない。

評価は、プラグインの図版を、`@figure` と同じ段の検査（`checkFigure`。`page` の G02075 と G02171、回して回り込ませる図版の G02312、`wrap` と `width` の G02031）に、呼び出しの位置で通す。
検査を通らない図版はブロックにならず、その画像も残らない。
キャプションの段落スタイルは G02013 とし、スタイルを除く。

画像は、評価の結果（`erImages`）から本（`bookImages`）に運ぶ。
PDF は、ファイルの代わりにそのバイト列を読む。
画像の読み込みと SVG の検査（G08010、G08011、G08015 から G08017、G08020、G08101、G08123、G08137）は、`@figure` と同じである。
HTML と EPUB は、画像を `images/golem-plugin/<SHA-256>.<拡張子>` に書き、G08014 と読めない SVG の G08010 も同じく検査する。
組版、番号、ラベル、プリフライトも、原稿の図版と同じである。

原稿の図版のうち、HTML と EPUB に写す画像のパスが `images/golem-plugin/` の下にあるものは、G08102 とし、HTML と EPUB を書かない（[docs/adr/0137](adr/0137-plugin-image-folder-collision-g08102.md)）。
図版の IR の形は変えない。

### Emet が返すレイアウト IR の図版

`pub block` の返り値を `Layout.Drawing` にすると、図版の幅、高さ、代替テキストと描画項目を Emet で組み立てて原稿に置ける。 [root ADR 0579](adr/0579-draw-emet-gradient-paths-from-ir.md)
寸法はポイントで表す。
パスとグループの座標は図版の左上から右と下を正とする。

`Layout.Path` には塗り、線、パスの要素の列を渡す。
塗りは `Layout.SolidFill (:ink)` でスウォッチ、`Layout.GradientFill (:dusk)` でグラデーションを参照する。
線は `Layout.Stroke (:ink) 1` のようにスウォッチの `Symbol` と幅を指定する。
`Layout.Group` は描画項目の列に変換を適用する。
`Label` は字を置く（「[図版のラベル](#図版のラベル)」）。
`Layout.Rotate` の角度は時計回りを正とする度数で指定する。
パスのグラデーションは呼び出し元の原稿の定義を先に引き、次に `style.toml` の定義を引く。

`@figure` の位置引数を省き、本体の先頭で Emet の公開ブロックコマンドを呼ぶと、一つの `Layout.Drawing` を図版本体として置く。 [root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)
残りの段落はキャプションになり、外側の `@figure` に図番号と相互参照が付く。
図の寸法と描画項目は Emet の返り値、PDF の配置幅は `@figure` の `width` の指定で決める。
本体が空か先頭で一つの図を得られない場合は、`@figure` または本体の先頭に G02032 を出す。
本体に続けて図を書いた場合は二つ目の図に G02118 を出す。
`page` や `web` を指定した場合は引数の位置にエラーを出す。

図版の位置、改ページ、構造タグは Golem が決める。
PDF と `pdf-screen` は図版をベクターのまま描く。
テキスト出力は図版の代替テキストを使う。
HTML と EPUB へ組むと、図版を出力できないことを呼び出し位置の G08118 で報告する。
不正な寸法や描画項目は E06104 とする。

`pub block` の返り値を `Pdf.Program` にすると、型付きの PDF 描画命令列（パス構築 `PdfMoveTo`/`PdfLineTo`/`PdfCurveTo`/`PdfClosePath`/`Rect`、描画 `PdfStroke`/`PdfFill`/`FillEvenOdd`/`FillStroke`/`FillStrokeEvenOdd`/`EndPath`、クリップ `Clip`/`ClipEvenOdd`、状態 `SaveState`/`RestoreState`/`ConcatMatrix`、線属性 `LineWidth`/`LineCap`/`LineJoin`/`MiterLimit`/`Dash`、色 `FillColorSpace`/`FillColor`/`StrokeColorSpace`/`StrokeColor`、シェーディング `Shading`）を返して原稿に置ける（[root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)）。
`Clip` と `ClipEvenOdd` はそれぞれ `W n` と `W* n` として書き出す。
色とグラデーションはスウォッチ名とグラデーション名で参照し、呼び出し元のスタイルと `style.toml` から解決する。
空の命令列は何も描かず、不正な寸法、不整合な状態やパス、逆行列を持たない行列、パスの途中のほかの命令、未知のスウォッチやグラデーションは呼び出し位置の E06104 とする（[root ADR 0813](adr/0813-check-matrices-dashes-and-path-order-in-pdf-programs.md)）。
負の破線の位相は、0 以上の位相に直して書く（[Emet が返す PDF の描画命令](#emet-が返す-pdf-の描画命令)）。
組版と出力の扱い（PDF と `pdf-screen` でのベクター出力、テキストの代替テキスト、HTML と EPUB での G08118）は `Layout.Drawing` と同じである。

意味論 IR のパスでは、`Block.PathPainted` にパスデータ、単位、横の基準、任意の線のスタイル、`Block.GradientFill` を渡せる。
`@path` と同じ規則で検査し、未知のグラデーションや開いた部分パスは呼び出し位置の G02326 とする。

#### 図版のラベル

描画項目の `Label` は、図版の中に字を置く（[root ADR 0808](adr/0808-place-labels-in-emet-drawings.md)）。
Emet の関数はフォントを読まないので、点とそろえ方を書き、字の幅は Golem が測る。

```haskell
pub data DrawingItem = Path … | Group … | Label LabelStyle Rat Rat (List LabelPart)
pub data LabelStyle = LabelStyle { pub font :: Maybe Symbol, pub size :: Rat, pub fill :: Symbol, pub anchor :: LabelAnchor }
pub data LabelAnchor = AnchorStart | AnchorMiddle | AnchorEnd
pub data LabelPart = LabelText String | LabelMath String
```

| 値 | 意味 |
| --- | --- |
| `font` | `style.toml` の `[fonts.<役割>]` の役割の名前。`Nothing` は本文の役割 |
| `size` | 字の大きさ。図版の座標と同じポイント |
| `fill` | 字と数式の罫の色のスウォッチ |
| `anchor` | 二つの `Rat` が示す点に、ラベルの左端（`AnchorStart`）、中央（`AnchorMiddle`）、右端（`AnchorEnd`）のどれを合わせるか |
| 二つの `Rat` | 点の x と、欧文のベースラインの y |
| `LabelText` | 字 |
| `LabelMath` | `[math: …]` の中身と同じ書き方の数式 |

部分は、左から順に隙間を空けずに並べる。
`LabelText` は役割のフォントで横に組み、縦組みの本でも横に組む。
和文と欧文のフォントの選び方、`unicode-fonts`、役割の OpenType の機能は本文と同じ規則に従い、JLReq の字間、和欧間のアキ、`regex-styles` は当てない。
`LabelMath` は `style.toml` のマクロで読み、行の中の数式として `size` の大きさで組む。
ラベルの幅は、`LabelText` の送り幅と `LabelMath` の数式の箱の幅の合計とする。
`Group` の変換と図版の拡大縮小は、パスと同じく、ラベルの位置と字の形の両方に掛ける。
部分の列が空のラベルと `LabelText ""` は、何も描かない。
PDF のテキスト抽出では、Emet と TikZ の図のラベルを、定義された順に一度ずつ得られる。
図全体の代替テキストは図の構造に置き、ブロック図のラベルは図の直後に `Span` の `ActualText` として置く。
キャプションがあればラベルの後に置き、図の代替テキストにはラベルと同じ情報を重ねて書かない（[root ADR 0828](adr/0828-extract-math-and-figure-labels-from-pdf.md)）。

PDF では、ラベルをフォントの文字として書き、パスと合わせて描画項目の順に描く。
図版はラベルの所で区切り、ラベルの間の項目はそれぞれ Form XObject に、ラベルはページの内容に書く。
ラベルの無い図版は、一つの Form XObject のままである。
印刷用 PDF では `fill` のスウォッチの版、濃度、オーバープリントに従い、画面用 PDF では代替色を sRGB で書く。
ラベルは図版の `Figure` の中身とし、`/Alt` は図版の代替テキストだけとする。
`LabelMath` の字には、本文の数式と同じく、`mathExprToTex` が作る展開後の TeX 文字列を `ActualText` に付ける。

ラベルの誤りと検査は、次のコードで知らせる。
位置は、どれも図版の呼び出しである。

| 起きたこと | 知らせ方 |
| --- | --- |
| `font` の役割か `fill` のスウォッチが無い、`size` が範囲内の正の値でない、座標が範囲の外にある、`LabelText` に改行などの制御文字がある | E06104 を出し、図版を描かない |
| 数式の誤り | `[math: …]` と同じコードのエラー（G02802 など）。メッセージに `LabelMath` の原文を添える |
| 数式があり、`[fonts.math]` が無い | PDF と、プロジェクトを渡した `golem svg` で G08800 |
| フォントに字形が無い | `golem build` で G08100、`golem preflight` で G09002、プロジェクトを渡した `golem svg` で G08122 |
| カラーかビットマップの字形しか無い | PDF と、プロジェクトを渡した `golem svg` で G08127 のエラー |
| ラベルが図版の外に出る | PDF で G08159 の警告 |
| 字が小さい | `golem preflight` で G09004 |

G08159 は、変換を掛けたラベルの範囲が図版の矩形の外に出たとき、ラベルごとに一つ出す。
範囲は、`LabelText` では幅と、ベースラインの上 0.88、下 0.12 に `size` を掛けた高さの矩形、`LabelMath` では数式の箱とする。
比べるときに値を丸めず、メッセージには、はみ出す量をポイントで小数点以下 2 桁に切り上げて書く。
ラベルは切らずに描く。

### Emet が返す PDF の描画命令

`pub block` の返り値を `Pdf.Program` にすると、PDF の描画命令を型付きの値として Emet で並べ、図版として原稿に置ける。 [root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)
`Pdf.Program` は、図版の幅、高さ、代替テキスト、命令の列を持つ。
型と命令は `golem::pdf` のモジュールにあり、`import golem_host` か `import golem::pdf::*` と書いたファイルと、`golem::` の import を書かないファイルから修飾なしで使える。
`Pdf` で始まる六つの命令の名前は、行の余白を埋める `Fill` と、レイアウト IR の図版の `Stroke`、`MoveTo`、`LineTo`、`CurveTo`、`ClosePath` と区別するためのものである（[root ADR 0803](adr/0803-give-pdf-operators-distinct-names.md)）。
寸法はポイントで表し、座標は図版の左上から右と下を正とする。
命令は列の順に content stream に書く。

命令と、書く PDF の演算子は次のとおりである。

| 命令 | PDF の演算子 | 引数 |
| --- | --- | --- |
| `PdfMoveTo`、`PdfLineTo` | `m`、`l` | 点の x と y |
| `PdfCurveTo` | `c` | 二つの制御点と終点の x と y（六つの数） |
| `PdfClosePath` | `h` | なし |
| `Rect` | `re` | 角の x と y、幅、高さ |
| `PdfStroke` | `S` | なし |
| `PdfFill`、`FillEvenOdd` | `f`、`f*` | なし |
| `FillStroke`、`FillStrokeEvenOdd` | `B`、`B*` | なし |
| `EndPath` | `n` | なし |
| `Clip`、`ClipEvenOdd` | `W n`、`W* n` | なし |
| `SaveState`、`RestoreState` | `q`、`Q` | なし |
| `ConcatMatrix` | `cm` | 行列の六要素 |
| `LineWidth`、`LineCap`、`LineJoin`、`MiterLimit` | `w`、`J`、`j`、`M` | 線幅、線端、線の結合、マイター比 |
| `Dash` | `d` | 破線の長さの列と位相 |
| `FillColorSpace`、`StrokeColorSpace` | `cs`、`CS` | 色空間の名前の文字列（`GolemSRGB`、`DeviceCMYK`、`DeviceRGB`、`DeviceGray`） |
| `FillColor`、`StrokeColor` | `cs` と `sc`、`CS` と `SC` | スウォッチの名前の文字列 |
| `Shading` | `sh` | グラデーションの名前の文字列 |

名前に `EvenOdd` の付く命令は偶奇規則で、付かない塗りとクリップの命令は非ゼロ巻き数規則で塗る範囲を決める。
特色と加工版のスウォッチの色は、`sc` と `SC` の代わりに `scn` と `SCN` で書く。

`golem::pdf` には、命令を返す関数もある。
`pdf::moveTo`、`pdf::lineTo`、`pdf::stroke` は、`PdfMoveTo`、`PdfLineTo`、`PdfStroke` を返す。
`PdfCurveTo`、`PdfClosePath`、`PdfFill` を返す関数は無い。

パスは `PdfMoveTo` か `Rect` で始め、描画の命令、`EndPath`、`Clip`、`ClipEvenOdd` のどれかで終える。
この始めから終わりまでの間を、パスの途中と呼ぶ。
パスの途中に置ける命令は、`PdfMoveTo`、`PdfLineTo`、`PdfCurveTo`、`PdfClosePath`、`Rect` と、パスを終える命令だけである。
クリップはパスを消費し、後続の描画を、それを囲む `SaveState` と `RestoreState` の組の中に限る。
図版は Form XObject として置くので、図版の後の描画に変換、クリップ、線と色の状態は残らない。
空の命令の列は、図版の寸法と代替テキストを持つ図版を置き、描画の演算子を書かない。

`Dash` の負の位相は、0 以上に直して書く（[root ADR 0813](adr/0813-check-matrices-dashes-and-path-order-in-pdf-programs.md)）。
直した位相は、破線の長さの和の 2 倍を、0 以上になる最小の回数だけ足した値である。
たとえば `Dash [6, 3] (0 - 2)` は `[6 3] 16 d` と書く。
長さの列が空なら、負の位相は 0 と書く。
0 以上の位相は変えない。

スウォッチとグラデーションの名前は、レイアウト IR の図版と同じ表から引く。
グラデーションは呼び出し元の原稿の定義を先に引き、次に `style.toml` の定義を引く。
印刷用 PDF は色を `DeviceCMYK` で、画面用 PDF は `GolemSRGB` の sRGB で書く。
グラデーションのシェーディングは図版ごとのリソースとし、リソース名（`/Sh1` など）は Golem が同じ入力から同じ順に割り当てる。
シェーディングの座標は、その時点の変換を受ける。

次の返り値は呼び出し位置の E06104 とし、図版を置かず、演算子を一つも書かない。
一つの図版に誤りがいくつあっても、E06104 は一つだけ出し、理由は命令の列の先頭に最も近い誤りのものとする。
一つの命令に誤りが二つあるときは、パスの途中であることを、値の誤りより先に出す。

- 正でない幅か高さ。
- 負の線幅、1 より小さいマイター比。
- 0、1、2 のどれでもない線端か線の結合。
- 負の長さを含む破線、長さがすべて 0 の破線。
- 始点の無い `PdfLineTo`、`PdfCurveTo`、`PdfClosePath`。
- パスの無い描画かクリップ。
- 描画の命令でも、`EndPath` でも、クリップでも終わらないパス。
- パスの途中にある、状態、行列、線、破線、色空間、色、シェーディングの命令（[root ADR 0813](adr/0813-check-matrices-dashes-and-path-order-in-pdf-programs.md)）。
- `ad = bc` の行列 `ConcatMatrix a b c d e f`（逆行列を持たない行列。[root ADR 0813](adr/0813-check-matrices-dashes-and-path-order-in-pdf-programs.md)）。値は、PDF に書くときの丸めの前の数で比べる。
- 対応しない `SaveState` と `RestoreState`。
- 上の表に無い色空間の名前。
- 呼び出し位置から見えないスウォッチかグラデーションの名前。

図版の配置、改ページ、構造タグ、`@figure` の本体での配置、テキスト出力、HTML と EPUB の G08118 は、レイアウト IR の図版と同じである。
`golem svg` は、`Pdf.Program` の図版を SVG に書き出さず、G08122 とする。

### Emet のブロックコマンドが返す SVG の図版

`.emet` の公開ブロック関数は、SVG の文字列を持つ図版を返せる（[root ADR 0439](adr/0439-benchmark-path-drawing.md)）。
図版の `source`（IR の `src`）には、`data:image/svg+xml,` に続けて SVG の文字列をそのまま書く。
画像のバイト列は図版の値の中にあるので、Emet の関数は副作用を持たず、どの図版からも指されない画像は生じない。
Emet に画像のための組み込みの関数と型はない。

評価は、ブロックコマンドが作った図版のうち出力の最上位にあるものを、次のように扱う。
`src` の `data:image/svg+xml,` の後ろの文字列を UTF-8 のバイト列にし、プラグインの画像と同じ表（`erImages`）に入れる。
`src` は `golem-plugin-image://<バイト列の SHA-256 の 16 進>.svg` に置き換える。
同じ文字列の図版は、同じ名前の一つの画像を指す。
その後の扱い（`checkFigure` の検査、PDF への描画、HTML と EPUB への書き出し、プレーンテキストでの扱い）は、プラグインが作った画像の図版と同じである。
PDF に描くストリームは、同じ SVG をファイルとして置いた `@figure` のものと同じになり、SVG の検査の diagnostic も同じである。

次の図版は、E06104 とする。

- `src` が `data:image/svg+xml,` で始まらない図版（プロジェクトのファイルを指す図版は、原稿の `@figure` で書く）
- `web` のある図版
- 出力の最上位でない図版（箇条書きと定義リストの中）
- 区切りの定義として呼ぶ関数が返す図版
- フィルタが新しく作った図版

`data:` の `src` を画像に変えるのは、ブロックコマンドの出力だけである。
原稿の `@figure` の `src` が `data:` で始まれば、URL（G02060）とする。

### 本の文脈

プラグインは、`golem_describe` の `context` の欄で、受け取る本の文脈の名前を宣言する（[docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)）。
ホストは、宣言された名前の値だけを要求に入れる。
宣言できる名前は次の閉じた一覧であり、ABI と一緒に版を管理する。

| 名前 | 中身 | 値 |
| --- | --- | --- |
| `vertical-numbers` | `style.toml` の `[numbers]` の `vertical`。書かなければ `kanji` | `kanji`、`kanji-digits`、`tcy`、`auto`、`auto-digits` |
| `writing-mode` | `style.toml` の `[page]` の `writing-mode`。`[page]` がなければ `horizontal` | `horizontal`、`vertical` |

宣言の誤りは、次のとおりに扱う。

- 一覧にない名前は G06105 とし、プラグインを読み込まない。宣言にある知らない名前を、すべて一つの diagnostic に並べる。メッセージは `<プラグイン>: Golem が渡せない文脈を求めています: <名前>、…（渡せる文脈: vertical-numbers、writing-mode）` で、位置は `manifest.toml` の先頭である。
- 同じ名前を二度書いた宣言は、不正な `golem_describe`（G06005、`文脈の名前が重複しています: <名前>`）である。

文脈は、要求の中でデータの前に置く。

- 要求は `command-request = [0, name, args, slots, span, context, data]`、`filter-request = [1, name, document, context, data]` である。`context = [* [名前, 値]]` は、宣言した名前だけを、名前のコードポイントの順に並べる。値は、`style.toml` に書く字と同じ文字列である。
- 文脈の CBOR は、データと同じく、プラグインを読み込んだときに一度だけ符号化する。
- 宣言のないプラグインの文脈は空の配列であり、要求のバイト列は `style.toml` によらない。要求は、原稿、データ、宣言した文脈だけで決まる。

文脈を宣言したプラグインがあるとき、S0 の結果は `style.toml` に依る。
そのとき LSP は、`style.toml` を `@table` のファイルと同じく監視し（`Evaluated` の `evTableFiles` に加える）、変われば評価し直す。
エディタで開いた `style.toml` の未保存の内容は使わない。

`language` と出力の媒体は、文脈として渡さない。
S0 の評価は、媒体ごとに分かれていないからである。

### 見本のプラグイン

Golem は、プラグインの仕組みを通す見本のプラグインを、リポジトリの `extensions/` に Rust の Cargo のワークスペースとして持つ（[docs/adr/0106](adr/0106-sample-plugins-in-rust.md)、[root ADR 0604](adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)）。
今の見本のプラグインは `lookup`、`bar-chart`、`glossary`、`kansuji`、`auto-tcy`、`tsv-table`、`sou-ruby`、`first-ruby`、`dollar-math` である。

見本のプラグインの作り方は、次のとおりである。

- 補助のクレート `golem-plugin-sdk` は、ゲストの側の CBOR の読み書き、意味論 IR の型、要求と応答と記述の型、四つの関数を公開するマクロ `export_plugin!` を持ち、ほかのクレートに依存しない。`export_plugin!` に三つめの関数を渡すと、`golem_check_data` も公開する。
- 見本のプラグインは `extensions/<名前>/` のクレートで、`extensions/build.sh` が `extensions/<名前>.wasm` に作る。作った `.wasm` はコミットし、golem-driver のテストはそれを読む。
- ツールチェーンは `extensions/rust-toolchain.toml` で固定し、ソースのパスを固定の文字列に置き換えて作るので、同じソースからは同じバイト列になる。置き換え先は、ワークスペースが `plugins/` にあったときの `/golem/plugins` のままなので、`extensions/` に移した後も `.wasm` のバイト列は変わらない。
- cargo が各クレートに付ける `-C metadata` は、ホストの名前を含む `rustc -vV` の出力から作られ、derive のマクロが書く項目の順をホストごとに変える。そのため、`build.sh` は、rustc のラッパー `extensions/rustc-wrapper.sh` で、この値をパッケージの名前、版、フィーチャー、ホスト向けかターゲット向けかの文字列に置き換える（[docs/adr/0138](adr/0138-host-independent-crate-metadata-for-plugins.md)）。置き換えは `extensions/rustc-wrapper-test.sh` が確かめる。
- CI の `plugins` ジョブが、コミットした `.wasm` とソースから作ったバイト列の一致を確かめる。

見本のプラグインの配布とライセンスの文書は、次のとおりである。

- 見本のプラグインは、リリースに `<名前>.wasm` として添える。利用者は `https://github.com/tett23/golem/releases/download/<タグ>/<名前>.wasm` を `url` に書いて使う。
- 見本のプラグインに入るもの（依存する crates.io のクレートと Rust の標準ライブラリ）の著作権の表示とライセンスの文書は、`scripts/plugin-licenses.sh` が `licenses/plugins/` に生成し、コミットする（[docs/adr/0133](adr/0133-third-party-licenses-of-sample-plugins.md)）。
- クレートの集合は、`cargo tree` の通常とビルドの依存から求め、手続きマクロとビルドの依存も入れる。パッケージにライセンスのファイルがないクレートは、スクリプトに固定した上流のコミットの文書を、SHA-256 を検証して写す。
- 標準ライブラリの文書は、ツールチェーンの `share/doc/rust/` の `COPYRIGHT-library.html` と `licenses/` を写す。
- コミットした `.wasm` の文字列から読める rustc のコミットとクレートが、これらの文書と合わなければ、スクリプトはエラーとする。CI の `plugins` ジョブが `--check` で作り直し、コミットしたものと一字でも違えば失敗する。
- リリースには、`licenses/plugins/` を `THIRD_PARTY_LICENSES/` として Golem の `LICENSE` と一緒にまとめた `golem-plugins-licenses-<タグ>.tar.gz` を添える。展開すると、`golem-plugins-licenses-<タグ>/` の一つのディレクトリができる。

#### lookup

`[lookup: キー]` は、データ `table` で渡した TSV（キー、タブ、値の行）から、キーの値を返す。
空の行と `#` で始まる行は飛ばし、同じキーの行が二つあれば先の行を使う。

#### dollar-math

`dollar-math` は、数式の区切り `$` と `$$` を宣言する（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。
コマンド、フィルタ、データは持たず、`golem_invoke` は呼ばれない。
`[plugins.dollar-math]` に `path` か `url` を書くだけで働き、`[[filters]]` は要らない。
使う本では、地の文の字の `$` を `\$` と書く。
`math` と `tikz` の囲みには、この拡張を使う本でも `@math` が要る。

#### bar-chart

`@bar-chart <データの名前> column=<列> alt="..."` は、データで渡した TSV の一つの列の 0 以上の整数を、SVG の棒グラフの図版にする（[docs/adr/0123](adr/0123-figures-from-plugins.md)）。
データは `["*"]` で受け取るので、名前はプロジェクトが決める。

- TSV は UTF-8 で、先頭の BOM を飛ばし、LF か CRLF の行を読み、最初の行を見出しとする。どの行も、最初の行と同じ数のセルを持つ。
- `column` は 1 から数え、省けば 2 である。
- 棒は見出しの下の行ごとに一本で、1,000 本までである。
- 字下げした行が、キャプションになる。

文字は描かない。
文字を輪郭にしないと G08011 になるためである。
座標は整数の演算で決めるので、同じデータからは同じバイト列の SVG になる。
誤りは、プラグインのコード `name`、`alt`、`key`、`no-data`、`tsv`、`values`（宣言の名前を前に付けて `bar-chart/alt` などと表示する）で、呼び出しの位置に出す。

#### glossary

`glossary` は、用語集を組む（[docs/adr/0126](adr/0126-glossary-plugin.md)）。
このプラグインは、コマンド `term`、読みの順で `locators` が真のチャネル `glossary`、データ `terms` を宣言する。

```toml
[plugins.glossary]
url = "https://github.com/tett23/golem/releases/download/v0.1.0-rc4/glossary.wasm"
data = { terms = "data/terms.tsv" }
```

データ `terms` の形は、次のとおりである。

- `terms` は UTF-8 の TSV で、一行が一語である。欄は、語、読み、定義、参照するラベルの順で、ラベルは省ける。空の行と `#` で始まる行は読み飛ばす。
- 読みには、ひらがな、カタカナ、長音符、ASCII の英数字だけを書ける。照合（`Golem.Assemble.Collation`）は漢字をすべてのかなの後に並べるので、読みに漢字を書くと黙って末尾へ回る。この制限は、それを誤りとして止めるためである。
- 読みは空にでき、そのときは語そのものを読みとする。ただし、語が漢字（CJK 統合漢字とその拡張、CJK 互換漢字、「々」）を含むときは誤りである。語から読みを作るときは、かなと英字のほかの記号も許す。

コマンド `term` と一覧の振る舞いは、次のとおりである。

- `[term: 語]` は散文スロットを一つだけ取り、そのインラインを本文にそのまま出す。散文スロットの文字列（テキスト、ルビの親文字、文字スタイルの中の文字）を語として TSV から引き、ある語なら本文の後にチャネル `glossary` の項目を足す。項目のキーは語、読みは TSV の読み（空なら語）である。
- 項目の本文は、語、全角の空白、定義である。ラベルの欄があれば、その後に `（→`、ラベルへのページ番号の参照、`）` を足す。参照の表示は媒体で違う（PDF はページ番号、HTML と EPUB は題へのリンク、プレーンテキストは「」で括った題）ので、文言は矢印と括弧だけにしている。
- `[term 組む: 組んだ]` のように位置引数を一つ書くと、その引数（語か文字列）が見出し語になり、散文スロットは本文に出す字だけになる（[docs/adr/0127](adr/0127-glossary-headword-argument.md)）。項目のキー、読み、本文は見出し語の TSV の行から作るので、活用や略称の出現も、見出し語の一つのエントリにまとまる。
- 一覧は、利用者が `@channel glossary` で置く。PDF では出現のページの列が、HTML と EPUB では出現へのリンクが付く。

誤りは、データの誤りと呼び出しの誤りに分けて報告する。

- `golem_check_data` で TSV を検査し、誤りを TSV の行の位置に出す。コードは原因ごとに、`tsv-columns`（欄の数が 3 か 4 でない）、`tsv-empty`（語、定義、ラベルの欄が空）、`tsv-no-reading`（読みが空で、語が漢字を含む）、`tsv-reading`（読みに書けない文字）、`tsv-duplicate`（前の行と同じ語）、`utf8`（UTF-8 でない。位置はファイルの先頭）である。
- `data` に `terms` がなければ、`golem_check_data` が `no-data` を `manifest.toml` の先頭に一度だけ出す。`[term]` を書いていない本でも出る（[docs/adr/0136](adr/0136-missing-plugin-data-at-load.md)）。
- 呼び出しの誤りは呼び出しの位置に出し、本文の語は消さずに出して、項目だけを送らない。コードは `slot`（散文スロットが一つでないか、その文字列が空）、`args`（位置引数が二つ以上か、キーワード引数を書いた）、`headword-type`（位置引数が文字列でない）、`headword-empty`（位置引数が空の文字列）、`unknown`（TSV にない見出し語）である。
- `golem_check_data` を呼ばないホストのために、`data` に `terms` がないときの `no-data` も呼び出しの位置に出す。Golem では、`no-data` で読み込みの誤りになったプラグインは呼ばれない。

#### kansuji

`kansuji` は、`overrides = ["number-text"]` で組み込みの `[number-text ...]` を上書きし、縦組みの本の数を漢数字で書く（[docs/adr/0125](adr/0125-kansuji-plugin-overrides-number-text.md)）。
このプラグインは、本の文脈の `writing-mode` と `vertical-numbers` を宣言し、データは受け取らない。

- 位置引数は、整数か有理数を一つ取る。キーワード引数は `style`（`kanji`、`kanji-digits`、`tcy`）と `form`（`decimal` が既定、`fraction`）で、散文スロットは取らない。
- `style` のない数の表記は、`vertical-numbers`（`[numbers]` の `vertical`）で決める。`auto` と `auto-digits` は組み込みと同じく、0 以上 99 以下を縦中横にする。
- 縦組みでは、整数を `kanji` の位取り（`百二十三`、`一万`）か `kanji-digits` の一字ずつ（`一二三`）で書く。位取りは `Golem.Numerals` と同じで、十、百、千の前の「一」を書かず、万、億、兆、京の前の「一」を書く。負の数は、前に「マイナス」を付ける。
- 十進で有限に書ける有理数は、整数の部分を `style` の表記で、小数点を「・」で、小数の部分を一字ずつの漢数字で書く（`三・一四`）。ほかの有理数と `form=fraction` は、「（分母）分の（分子）」と書く（`三分の二`）。値が整数の有理数は、整数として書く。
- `tcy` は、IR の数のノード（`number-style` は 2）を返す。整数でない数の `tcy` は、横組みでも誤りにする。
- 横組みでは、`style` によらず、整数を表記のない数のノードで返し、有理数を算用数字の `3.14`、`-0.125`、`2/3` で書く。
- 上書きで変わるのは、原稿の `[number-text ...]` と、`extensions/number-sugar.emet` のフィルタが `Inline.call` で呼ぶ `number-text` だけである（[root ADR 0608](adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。ページ番号、リストの番号、見出しの番号は、レイアウトが数のノードから組むので、プラグインを通らない。

誤りは、プラグインのコード `kansuji/arity`、`kansuji/not-number`、`kansuji/style`、`kansuji/form`、`kansuji/key`、`kansuji/tcy-not-integer`、`kansuji/slot` で、呼び出しの位置に出す。
誤りのときの出力は、空のインラインの列である。

#### auto-tcy

`auto-tcy` はフィルタ `auto-tcy` を提供し、縦組みの本の地の文の短い数字と、`!?` のような記号の並びを縦中横にする（[docs/adr/0128](adr/0128-auto-tcy-filter.md)）。
このプラグインは、本の文脈の `writing-mode` と、省ける `config` のデータを宣言する。

フィルタは、文書を塊に分けて読む。
塊は、インラインの列を読む順に並べた文字のうち、ASCII の図形文字（U+0021 から U+007E）の極大の並びである。
空白、和文の文字、全角の記号は、塊を区切る。

- 一つのテキストのノードに収まる塊が、桁数が `digits`（既定は 2）のいずれかの ASCII の数字だけの並びなら、表記 `tcy` の数のノードにする。ただし、先頭が 0 の 2 桁以上の数字は、縦中横のノードにする。
- `marks`（既定は `!!`、`!?`、`?!`、`??`）のいずれかと一致する塊は、縦中横のノードにする。
- `3.14`、`x86`、`!!!`、全角の数字と記号には当てない。
- 二つ以上のノードにまたがる塊（`[strong: 1]2`）と、中身の分からないノード（数、相互参照、遅延した式、引用）にかかる塊は、書き換えない。その全体か、一つのテキストのノードに収まる部分が対象に当たるときは、警告 `auto-tcy/split` を、塊の最初のノードの位置に出す。位置をここに置くのは、[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md) のとおり、位置が要求のノードの位置に限られるためである。

フィルタが辿る範囲は、次のとおりである。

- 文字スタイルと色の中は書き換える。
- 文字スタイル `code` の中、ルビの親文字、圏点、縦中横は書き換えない。
- 脚注と傍注とチャネルの項目の本文は、別の列として読む。
- 強制改行とアキは塊を区切り、索引の印と校正のコメントは何も並べない。
- 図版のキャプションと見出しの `toc-title` は辿らない。

`config` は、一行に一つ `キー = 値` を書く。
値は空白で区切った並びで、`digits` は 1 から 4 の数、`marks` は数字を含まない 1 字から 4 字の ASCII の図形文字である。
`none` は空の並びである。
空行と `#` で始まる行は飛ばす。

横組みの本では、文書を変えずに返し、`auto-tcy/split` も出さない。
ただし、`config` の誤りは横組みでも報告する。
`config` の誤りは、エラー `auto-tcy/config-utf8`、`auto-tcy/config-syntax`、`auto-tcy/config-key`、`auto-tcy/config-digits`、`auto-tcy/config-mark` で、フィルタを当てたファイルの先頭に出し、文書を書き換えずに返す。

#### tsv-table

`@tsv-table <データの名前> align=...` は、データで渡した TSV を、`@table` と同じ表のブロックにする（[docs/adr/0129](adr/0129-tsv-table-plugin.md)）。
このプラグインは、ブロックコマンド `tsv-table` とデータの名前 `*` を宣言し、インラインのコマンドとフィルタは持たない。

- 位置引数は、データの名前の文字列を一つだけ取る。キーワード引数は `align` だけで、`@table` の `align` と同じく `left`、`center`、`right`、`default` をカンマで区切って列の順に並べる。一つだけ書けば、すべての列に当てる。本体（字下げした行）は取らない。
- TSV は `@table` と同じ規則で読む。UTF-8 に限り、先頭の BOM を飛ばし、行の終わりは LF か CRLF で、ファイルの末尾の行の終わりを一つだけ捨てる。タブでセルを区切り、引用符もエスケープもない。一行目が見出しの行で、すべての行のセルの数は見出しの行と同じである。
- セルは地の文として扱い、記法を解釈しない。空のセルはインラインを持たない。表とセルの位置は、どれも呼び出しの位置である。
- 行の数（見出しの行を含めて 10,000）と一行のセルの数（256）の上限は、`@table` と同じである。加えて、セルの合計を 50,000、TSV の大きさを 8 MiB（8,388,608 バイト）までとする。命令数の上限より先に、プラグインの上限に当たるようにするためである。

誤りは、プラグインのコード `name`、`key`、`body`、`no-data`、`utf8`、`cr`、`empty`、`cells`、`align`、`limit`（宣言の名前を前に付けて `tsv-table/name` などと表示する）で、呼び出しの位置に出し、ブロックを一つも返さない。
`utf8`、`cr`、`cells` と、行の数とセルの数の `limit` のメッセージには、TSV の行の番号を書く。
TSV の大きさの `limit` はファイル全体の大きさの誤りなので、行の番号の代わりにバイト数と上限を書く。

#### sou-ruby

`sou-ruby` は、フィルタ `sou-ruby` を当てたファイルの漢字にルビを振る（総ルビ、[docs/adr/0130](adr/0130-sou-ruby-plugin.md)）。
このプラグインは、データ `words`（語と読みの TSV）と、Lindera の辞書の九つのファイル `dict-char-def`、`dict-matrix`、`dict-metadata`、`dict-trie`、`dict-unk`、`dict-vals`、`dict-vals-idx`、`dict-words`、`dict-words-idx` を受け取る。

```toml
[plugins.sou-ruby]
url = "https://github.com/tett23/golem/releases/download/v0.1.0-rc4/sou-ruby.wasm"
data = { words = "data/readings.tsv", dict-char-def = "dict/char_def.bin", dict-matrix = "dict/matrix.mtx", dict-metadata = "dict/metadata.json", dict-trie = "dict/dict.trie", dict-unk = "dict/unk.bin", dict-vals = "dict/dict.vals", dict-vals-idx = "dict/dict.valsidx", dict-words = "dict/dict.words", dict-words-idx = "dict/dict.wordsidx" }

[[filters]]
plugin = "sou-ruby"
filter = "sou-ruby"
files = ["chapters/01.gm"]
```

読みは二段で決める。
まず、`words` の語を、テキストのノードの中で左から最も長いものを取って照合し、一致した語に TSV の読みでルビを振る。
次に、一致しなかった部分に漢字があれば、辞書を渡したときに限り、Lindera で語に分けて辞書の欄 `reading` の読みを引く。
辞書はプラグインに埋め込まない。
辞書は、利用者が Lindera（6.2.0）の CLI で作り、プロジェクトに置く。
Golem のリリースは辞書を添えない。

- `words` の TSV は、一行に語と読みをタブで区切って書く。`/` で語と読みを同じ数の区切りに分けるとモノルビ、読みの区切りを空にするとその区切りにルビを振らない部分ルビになる。読みを空にすると、ルビを振らずにほかの語の一致を止める語になる。空の行と `#` で始まる行は飛ばし、行末の CR は除く。
- 辞書の読みは、語の中の仮名の位置で切り、漢字の連なりごとに一つのグループルビにする。カタカナの読みは、ひらがなにする。
- 漢字は、CJK 統合漢字（拡張 A、第 2 面と第 3 面を含む）、CJK 互換漢字、`々`、`〆`、`〇`、`ヶ` とする。
- 見出しにも振る。原稿のルビは残す。コード、圏点、縦中横、数、参照、索引の印、チャネルの項目、校正の注記は書き換えない。図版とコードのブロック（キャプションを含む）は辿らない。

誤りは、次のとおりに報告する。
コードは、ほかの見本と同じく後ろの部分だけで、ホストが宣言の名前を前に付けて `sou-ruby/unread` などと表示する（[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md)）。

- 読みの分からない漢字の連なりは、ルビなしで残し、警告 `unread`（`読みの分からない漢字です: <語>`）を出す。警告はファイルごとに語ごとに一度で、位置はその語が最初に出たテキストのノードの位置である。
- `words` も辞書のファイルも渡していなければ、`golem_check_data` がエラー `no-words`（`manifest.toml の data で words を渡してください`）を `manifest.toml` の先頭に一度だけ出し、プラグインは読み込みの誤りになる（[docs/adr/0136](adr/0136-missing-plugin-data-at-load.md)）。
- ほかのエラーは、フィルタを当てたファイルの先頭に出し、文書を書き換えない。コードは `no-words`（`words` も辞書もない。`golem_check_data` を呼ばないホストのため）、`utf8`（`words` が UTF-8 でない）、`tsv`（TSV の行の誤り。行ごとに一つ）、`dict`（辞書のファイルの一部だけを渡した、Lindera が読めないか版の合わないファイル、欄 `reading` のない辞書）である。

#### first-ruby

`first-ruby` は、フィルタ `first-ruby` を当てたファイルごとに、データ `words` の語の最初の出現にだけルビを振る（初出ルビ、[docs/adr/0131](adr/0131-first-occurrence-ruby-plugin.md)）。

```toml
[plugins.first-ruby]
url = "https://github.com/tett23/golem/releases/download/v0.1.0-rc4/first-ruby.wasm"
data = { words = "data/words.tsv" }

[[filters]]
plugin = "first-ruby"
filter = "first-ruby"
files = ["chapters/01.gm", "chapters/02.gm"]
```

- `words` の TSV と照合は、`sou-ruby` と同じである。形態素解析はしない。
- 初出の単位は、フィルタを当てたファイル一つである。フィルタはほかのファイルを見られないので、一つの章を二つのファイルに分けた本では、二つめのファイルの最初の出現にもルビが振られる。
- ファイルの中は、段落、箇条書きの項目、表（見出しの行、次に各行）、定義リストの語と説明の順に辿る。注と傍注の本文は注の印の位置で辿り、色と文字スタイルの中も辿る。
- 見出しは書き換えず、出現にも数えない。コード、圏点、縦中横、数、参照、遅延した式、索引の印、文献の引用、校正の注記、チャネルの項目も同じである。図版とコードのブロック（キャプションを含む）は辿らない。
- 原稿のルビは残し、その親文字に現れる語は、そこで出現したものとして数える。

誤りの報告は、次のとおりである。

- `words` を渡していなければ、`golem_check_data` がエラー `no-words`（`manifest.toml の data で words を渡してください`）を `manifest.toml` の先頭に一度だけ出し、プラグインは読み込みの誤りになる（[docs/adr/0136](adr/0136-missing-plugin-data-at-load.md)）。この報告は、フィルタを当てたファイルの数によらない。
- ほかのエラーは、フィルタを当てたファイルの先頭に出し、文書を書き換えない。コードは `no-words`（`words` がない。`golem_check_data` を呼ばないホストのため）、`utf8`（`words` が UTF-8 でない）、`tsv`（TSV の行の誤り。行ごとに一つ）で、宣言の名前を前に付けて `first-ruby/tsv` などと表示する。TSV の誤りは、フィルタを当てたファイルの数だけ報告される。

`sou-ruby` と `first-ruby` が共有する処理（TSV の読み込み、最長一致、文書の辿り方、読みの割り当て）は、ライブラリのクレート `extensions/ruby-common/` にある。
このクレートは `crate-type` を持たないので、`build.sh` は wasm を作らない。

### 配布

今の Golem は、プラグインの配布機構（レジストリやバージョンの解決）を持たない。
そのため、プラグインは、マニフェストに配布物の URL を直接書いて宣言する。

```toml
[plugins.furigana]
url = "https://example.com/furigana-1.0.0.wasm"
overrides = ["ruby"]

[[filters]]
plugin = "furigana"
filter = "furigana"
files = ["chapters/01.gm"]
```

- `[plugins.<名前>]` は、プラグインを名前を付けて宣言する。名前は、原稿と `[[filters]]` からプラグインを指すのに使う。`emet`（大文字小文字を区別しない）は組み込みの `tett23/emet` に予約されているため宣言できず、G03001 になる（[root ADR 0752](adr/0752-explain-emet-diagnostic-codes.md)）。
- `url` は配布物の URL、`path` はプロジェクトの中の `.wasm` のパス（下の `path` の説明）で、どちらか一方だけを書く。両方を書くか、どちらも書かなければ G03001 になる。
- `overrides` は、上書きする組み込みのインラインのコマンドの名前の配列である。`block-overrides` は、上書きする組み込みのブロックコマンドの名前の配列である（「ブロックコマンド」の節、[root ADR 0453](adr/0453-override-built-in-commands-by-listed-imports-and-plugins.md)）。二つのキーを分けるのは、`style` のように、インラインとブロックの両方にある名前があるためである。`data` は、プラグインに渡すデータ（「データ」の節）である。
- `[[filters]]` は、フィルタを当てるファイルを、当てる順に書く。`plugin` は `[plugins.<名前>]` の名前、`filter`（必須）はそのプラグインのフィルタの名前、`files`（必須）はフィルタを当てる原稿のファイルの配列である。
  未宣言の `plugin` は G06010 をその値に、プラグインが提供していない `filter` は G06107 をその値に出す（[ADR 0330](adr/0330-undeclared-plugin-and-missing-filter.md)）。
- `[[filters]]` の `plugin` の代わりに `function` に `.emet` のパスを書けば、`.emet` のフィルタになる（[ADR 0162](adr/0162-calling-emet-functions-from-gm.md)、「.gm から関数を使う」）。`plugin` と `function` は、どちらか一方だけを書く。

想定する配布元は GitHub などのリリースであり、URL はバージョンごとに固定されたものを書く。
取得と検証は、次の規則に従う。

- URL は HTTPS に限る。
- 初めて取得したとき、処理系は配布物のハッシュを `plugins.lock` に記録する。
- 以後の取得では、配布物のハッシュが `plugins.lock` と一致しなければエラーとする。同じ URL の中身が差し替えられても、黙って別のプラグインを実行しないためである。
- 取得した配布物は、ハッシュをキーに手元にキャッシュする。キャッシュがあれば、ビルドはネットワークに接続しない。
- `plugins.lock` の更新は、ユーザーが明示的に指示したときだけ行う。

今の Golem は、配布されたバイナリがどのソースから作られたかを検証しない。
そのため、ユーザーは URL の配布元を信用して使うことになる。
隔離によって被害の範囲を限ることで、この信用の必要を小さくする。

プロジェクトの中の `.wasm` は、`url` の代わりに `path` で宣言できる（[docs/adr/0109](adr/0109-local-plugin-path.md)）。
`path` は、作ったばかりのプラグインを試すときや、配布せずにリポジトリに置くプラグインに使う。

```toml
[plugins.local]
path = "plugins/local.wasm"
```

- `path` は、プロジェクトのルートを基準にしたパスである。検査はデータのファイルと同じく行い、URL、絶対パス、ルートの外（シンボリックリンクの先も含む）は G03003、ファイルがなければ G06104 になる。
- `path` のプラグインは、`plugins.lock` にもキャッシュにも入れない。原稿やデータと同じくプロジェクトの入力であり、リポジトリの版管理で固定されるからである。`golem plugin lock` と `golem plugin fetch` は `path` のプラグインを飛ばす。
- LSP は、`path` のファイルを `@table` のファイルと同じく監視し、変われば読み込み直す。

### プラグインの diagnostic

プラグインの読み込みと検査の誤りは、G06002 から G06013、G06101 から G06106、G06108、G06109 の diagnostic で報告する（[golem-plugin ADR 0003](golem-plugin/adr/0003-plugin-diagnostic-codes.md)、[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)、[docs/adr/0105](adr/0105-plugin-data.md)、[docs/adr/0109](adr/0109-local-plugin-path.md)、[docs/adr/0121](adr/0121-host-context-in-plugin-requests.md)、[ADR 0199](adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
diagnostic の位置は、誤りの種類で決まる。

- `plugins.lock` が TOML として読めない誤り（G06011）は、`plugins.lock` の中の位置を指す。
- コマンドの実行の失敗（G06009、G06100）は、コマンドを呼んだ箇所を指す。
- フィルタの実行の失敗（G06009、G06100）は、そのフィルタを並べた `[[filters]]` の項目の `plugin` の値の始まりを指す（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。ただし、フィルタの出力の不変条件の違反は、上の「出力の不変条件」のとおり、誤りのノードの位置を指す。
- wasm のトラップによる失敗は、文言の終わりに、トラップした wasm の関数の番号と関数の中のオフセットを `（関数 4 のオフセット 59）` の形で書く。番号とオフセットは、wasmtime の `wasm_trap_trace` の最も内側の段のものである。
- プロジェクトのプラグインのファイルが無いこと（G06104）と、そのパスの誤り（G03003）は、`[plugins.<名前>]` の `path` の値の始まりを指す。データのパスの誤り（G03003）は、そのデータの値の始まりを指す。
- そのほかは `manifest.toml` の先頭を指し、メッセージにプラグインの名前を書く。

プラグインの読み込みか検査が誤りを出したときは、評価で未知のインラインのコマンド（G02022）、未知のブロックコマンド（G02009）、宣言されていないチャネル（G02090）の箇所を、箇所ごとに G02282 とする（[root ADR 0461](adr/0461-report-the-diagnostics-that-follow-from-another-error.md)）。
プラグインがその名前を持つかを決められないので、未知の名前とは別のコードにする。
`@channel` にチャネルの名前を一つだけ書いていない誤りは、プラグインによらないので、G02282 にせず G02174 とする。

プラグインが応答で返す diagnostic は、次の規則で検査する（[docs/adr/0108](adr/0108-plugin-diagnostic-codes-and-spans.md)）。

- コードは、英小文字で始まり、英小文字、数字、`-` だけからなる列（データの名前と同じ形。[docs/adr/0139](adr/0139-plugin-diagnostic-code-starts-with-letter.md)）とする。ホストは、その前に `manifest.toml` のプラグインの宣言の名前と `/` を置く。`lookup` と宣言したプラグインの `no-key` は、`lookup/no-key` になる。ほかの形のコード（`G02022`、`Lookup/x`、`404`、`-x` など）は、不正な出力（G06009）にする。
- 位置は、出力のノードと同じく、呼び出しの位置か、要求に含まれていたノードの位置に限る。フィルタの diagnostic は、要求の文書のファイルの先頭（長さ 0 の位置）と、要求の地の文の出どころの表から作れる範囲（[root ADR 0609](adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）も指してよい。ファイルの先頭は、データの誤りのように、どのノードにも属さない誤りを報告するためである。ほかの位置は、不正な出力（G06009）にする。

`golem explain` にプラグインのコードを渡すと、説明が golem にないことを一行で標準出力に書き、終了コード 0 で終わる。
`/` を含む引数のうち、次の形のものをプラグインのコードとする。

- `/` をちょうど一つ含む。
- `/` の前が空でなく、空白を含まない。`/` の前の名前の形は検査しない。
- `/` の後が、上のコードの形である。

`/` を含み、この形でない引数は、使い方の誤り（終了コード 2）とし、標準エラー出力に一行を書く。
形の判定は、golem-plugin の規則をそのまま使う（[docs/adr/0151](adr/0151-explain-uses-plugin-code-rule.md)）。
一行の文は、次の順に検査して最初に当たったものとする。
前半の `プラグインの診断のコードの形が不正です: <引数>。` は共通で、後半が直す場所を示す（[docs/adr/0164](adr/0164-explain-dedup-and-plugin-code-messages.md)）。

1. `/` を二つ以上含む（`a/b/c` など）：`/ は一つだけです`
2. `/` の前が空か、空白を含む（`/a`、`x /a` など）：`/ の前はプラグインの宣言の名前で、空でなく、空白を含みません`
3. `/` の後が上のコードの形でない（`x/404`、`x/-`、`lookup/No-key` など）：`/ の後は英小文字で始まり、英小文字、数字、- だけからなります`

二つ以上に当たる引数（`x y/A` など）は、最初の一つの文だけを書く。

## CLI

Golem の操作は、すべて `golem` という一つの実行ファイルのコマンドで行う。
コマンドは次のとおりである。

| コマンド | 内容 |
|---|---|
| `golem new <dir> [--language ja\|en] [--no-fonts] [--screen]` | プロジェクトを作る。マニフェストの `id` はここで一度だけ生成する。`<dir>` は、ないパスか、プロジェクトのないディレクトリである（空でなくてよい。[ADR 0273](adr/0273-golem-new-in-a-directory-without-a-project.md)）。「[golem new](#golem-new)」の節を参照 |
| `golem build [--target ...] [--profile dev\|prod] [--marks japanese\|western\|none] [--no-notices] [-v\|--verbose] [--format human\|json] [--source-map] [--snapshot-stdin [--no-output]] [--galley [--show-redlines [--galley-redlines FILE]]] [--timings FILE [--timings-detail]] [--force-print CODE]...` | ビルドする。`--target` の値は `html`、`epub`、`text`、`markdown`、`pdf`、`pdf-screen`、`pdf:<名前>` で、何度でも書ける。`--target` を省くと `pdf-screen` を除く四つのターゲットをすべて生成し、マニフェストに `[targets.markdown]` があれば Markdown も生成する（[root ADR 0606](adr/0606-markdown-output-target.md)）（[golem-cli ADR 0002](golem-cli/adr/0002-build-all-targets-by-default.md)、[root ADR 0431](adr/0431-plain-pdf-1-7-target.md)）。プロファイルの既定は dev。`--snapshot-stdin` は、まだ保存していない原稿と設定を標準入力から読んで PDF を試し組みし、`--no-output` を足すと成果物を書かずに diagnostics だけを返す（[root ADR 0776](adr/0776-try-a-snapshot-without-writing-output.md)）。`--galley` はゲラだけを `build/galley` に書く（[ゲラ](#ゲラ)、[root ADR 0662](adr/0662-galley-output.md)）。`--timings FILE` はビルドの処理時間と GC 統計をプロジェクト外の新規 JSON ファイルに書く（[ビルドの計測](#ビルドの計測)、[root ADR 0683](adr/0683-build-profiler.md)）。`--force-print CODE` は、紙面に影響しない三つのエラーのうち名指ししたものを通し、PDF を `build/pdf-forced` に書く（[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)、[root ADR 0798](adr/0798-write-pdfs-stopped-only-by-golems-own-checks.md)） |
| `golem build --list-targets [--format human\|json]` | ビルドせずに、`--target` に書ける固定の名前の一覧を標準出力に書く（[root ADR 0774](adr/0774-list-build-targets-as-json.md)）。「[ターゲットの一覧](#ターゲットの一覧)」の節を参照 |
| `golem check [--profile dev\|prod] [--marks japanese\|western\|none] [--no-notices] [-v\|--verbose] [--format human\|json]` | 出力を作らず、構文、評価、文書構造（S1）までを検査する。四つのターゲットが使う `style.toml` のファイルの存在も検査する（[golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)）。「[golem check](#golem-check)」の節を参照 |
| `golem preflight [--target pdf:<名前>] [--rules <ファイル>] [--marks japanese\|western\|none] [--format human\|json] [--force-print CODE]...` | PDF を prod で組み、ファイルに書かずに、入稿の前の検査（プリフライト）を行う（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。「[golem preflight](#golem-preflight)」の節を参照 |
| `golem cover FILE (--plan \| --output DIR)` | 本体表紙またはブックカバーを、一ページの PDF と外面の加工指示で出力する。「[golem cover](#golem-cover)」の節を参照 |
| `golem pdf replace BASE --page N=FILE[:M]... --output OUT [--plates FILE] [--format human\|json]` | 完成した PDF のページを、組版せずにほかの PDF のページに差し替える。「[golem pdf replace](#golem-pdf-replace)」の節を参照 |
| `golem stats [--chars-per-line N] [--lines-per-page N]` | PDF を書き出さずに本文の分量を数え、指定した字数と行数でページ数に換算する（[Golem ADR 0355](adr/0355-manuscript-statistics.md)）。「[golem stats](#golem-stats)」の節を参照 |
| `golem repl emet` | 標準入力から Emet の式を読み、値を標準出力に一行ずつ書く。端末ではプロンプトと補完を出す（[Golem ADR 0348](adr/0348-revise-emet-expression-repl.md)）。「[関数の言語 Emet](#関数の言語-emet)」の節を参照 |
| `golem emet compile FILE --output FILE.wasm` | Emet の入口ファイルが公開する一つのインラインコマンド（`String -> Inlines`）を、ホスト関数を取り込まない Wasm プラグインにコンパイルする（[root ADR 0557](adr/0557-compile-emet-to-wasm-plugins.md)） |
| `golem lint [--profile dev\|prod] [--no-notices] [-v\|--verbose] [--format human\|json]` | lint を実行する |
| `golem fmt [--check] [<file>...]` | 整形する。引数のファイルがないか通常のファイルでなければ G03002 とし、そのファイルを飛ばして残りを整形し、終了コードを 1 とする（[golem-cli ADR 0007](golem-cli/adr/0007-inspect-output.md)） |
| `golem migrate [--rule <名前>]... [--check] [<file>...]`、`golem migrate --list` | 旧記法を、名前の付いた規則で今の記法に書き換える（[root ADR 0657](adr/0657-migrate-notation-with-named-rules.md)）。「[migrate](#migrate)」の節を参照 |
| `golem lsp` | LSP サーバーを起動する |
| `golem plugin fetch` | `plugins.lock` のとおりにプラグインを取得し、キャッシュする |
| `golem plugin lock` | `plugins.lock` を更新する |
| `golem import aozora INPUT --output OUTPUT` | 青空文庫のテキストを UTF-8 の Golem 原稿に変換する（[root ADR 0541](adr/0541-import-aozora-manuscripts-explicitly.md)） |
| `golem import markdown INPUT --output OUTPUT [--dialect gfm\|zenn] [--figure-alt FILE]` | Markdown（GFM または Zenn）を UTF-8 の Golem 原稿に変換する。`-` は標準入力と標準出力（[root ADR 0607](adr/0607-import-markdown-as-golem-source.md)、[root ADR 0666](adr/0666-manuscript-conversion.md)） |
| `golem import latex INPUT --output OUTPUT [--figure-alt FILE]` | LaTeX を UTF-8 の Golem 原稿に変換する（[root ADR 0666](adr/0666-manuscript-conversion.md)） |
| `golem import tikz INPUT --output OUTPUT [--figure-alt FILE]` | 単体の TikZ を UTF-8 の Golem 原稿に変換する（[root ADR 0666](adr/0666-manuscript-conversion.md)） |
| `golem import bibtex INPUT --output OUTPUT` | UTF-8 の BibTeX 書誌を新規の CSL-JSON ファイルに変換する（[root ADR 0682](adr/0682-bibtex-to-csl-json.md)） |
| `golem inspect <file> [--as cst\|ast\|ir\|cbor]` | CST、AST、意味論 IR を人が読む木の形で、または意味論 IR の CBOR を表示する（[golem-cli ADR 0007](golem-cli/adr/0007-inspect-output.md)）。「[golem inspect](#golem-inspect)」の節を参照 |
| `golem explain [CODE...]` | diagnostic のコードの説明を表示する（[golem-cli ADR 0005](golem-cli/adr/0005-explain-diagnostic-codes.md)）。「[golem explain](#golem-explain)」の節を参照 |
| `golem kinsoku [PATH] [--schema 1\|2] [--snapshot-stdin]` | `PATH` から親へたどって最も近いプロジェクトの、解決した禁則とぶら下げの設定を、一行の JSON で標準出力に書く（[root ADR 0417](adr/0417-print-resolved-kinsoku-settings.md)、[root ADR 0675](adr/0675-custom-kinsoku.md)）。「[golem kinsoku](#golem-kinsoku)」の節を参照 |
| `golem aleph regex-matches [PROJECT] [--snapshot-stdin]` | `Dev` プロファイルでプロジェクトを評価し、正規表現スタイルの照合結果を一行の JSON で標準出力に書く（[root ADR 0736](adr/0736-cli-expose-regex-matches-and-anchor.md)）。「[golem aleph](#golem-aleph)」の節を参照 |
| `golem aleph anchor encode --start BYTES --end BYTES [FILE]` | 原稿バイト列の半開区間 `[start, end)` から CST アンカーを計算し、一行の JSON で標準出力に書く（[root ADR 0736](adr/0736-cli-expose-regex-matches-and-anchor.md)）。「[golem aleph](#golem-aleph)」の節を参照 |
| `golem aleph anchor resolve --path JSON [FILE]` | `AnchorStep` 配列から原稿内の絶対バイト範囲を解決し、一行の JSON で標準出力に書く（[root ADR 0736](adr/0736-cli-expose-regex-matches-and-anchor.md)）。「[golem aleph](#golem-aleph)」の節を参照 |
| `golem svg FILE [--width LENGTH] [--height LENGTH] [--entry NAME] [--style FILE] [-o FILE] [--format human\|json]` | 原稿の図形を単体の SVG に書く。「[golem svg](#golem-svg)」の節を参照 |
| `golem svg manifest.toml --figure LABEL [-o FILE] [--format human\|json]` | ラベルで指定したレイアウト図版の SVG を書く |
| `golem svg manifest.toml --figures --out-dir DIR [--format human\|json]` | プロジェクトのレイアウト図版を図版ごとの SVG に書く |
| `golem --version` | `golem` にバージョンを続けた一行（例：`golem 0.1.0-rc1`）を表示する（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)） |

### ターゲットの一覧

`golem build --list-targets` は、ビルドをせずに、`--target` に書ける固定の名前の一覧を標準出力に書き、終了コード 0 で終わる（[root ADR 0774](adr/0774-list-build-targets-as-json.md)）。
ほかのプログラムは、手元の `golem` で選べるターゲットを、ヘルプの文ではなくこの一覧から知る。

一覧は golem の実行ファイルだけで決まる。
プロジェクトを探さず、`manifest.toml` を読まないので、プロジェクトの外でも、`manifest.toml` に誤りがあるプロジェクトの中でも、同じ一覧を出す。
名前付き PDF の `pdf:<名前>` は、プロジェクトの設定で決まるので一覧に入れない。

`--format` のほかの `build` のオプションは、一緒に書いても使わない。
ただし、未知のオプションや誤った値は、`--list-targets` があっても使い方の誤りとして終了コード 2 で終わる。

`--format json` では、次の JSON を一行で書く。

```console
$ golem build --list-targets --format json
{"version":1,"targets":[{"name":"html","default":"always"},{"name":"epub","default":"always"},{"name":"text","default":"always"},{"name":"markdown","default":"declared"},{"name":"pdf","default":"always"},{"name":"pdf-screen","default":"never"}]}
```

項目は次のとおりである。
オブジェクトの中の項目の順は約束しない。

| 項目 | 型 | 内容 |
| --- | --- | --- |
| `version` | 整数 | 一覧の形の版。今は `1` |
| `targets` | 配列 | 固定のターゲット |
| `targets[].name` | 文字列 | `--target` にそのまま書ける名前 |
| `targets[].default` | 文字列 | `--target` を省いたビルドが作るか。`always`（必ず作る）、`declared`（マニフェストに `[targets.<名前>]` があれば作る）、`never`（作らない） |

`default` が `declared` や `never` のターゲットも、`--target` で選べば、マニフェストの設定が無くても作る。

`--format human`（既定）では、名前と、`--target` を省いたときに作るかの説明を、タブで区切って一行ずつ書く。

```console
$ golem build --list-targets
html	既定で作る
epub	既定で作る
text	既定で作る
markdown	マニフェストに [targets.markdown] があれば既定で作る
pdf	既定で作る
pdf-screen	既定で作らない
```

次の変更では `version` を変えない。

- ターゲットを足す、またはやめる
- 一番外のオブジェクトか、`targets` の要素に、項目を足す

次の変更では `version` を 1 増やす。

- 項目を消す、名前を変える、型か意味を変える
- `default` の値の種類を足す

そのため、読む側は、知らない項目と知らないターゲットの名前を無視し、知らない `version` の一覧を使わない。

`--list-targets` を持たない golem は、標準出力に何も書かずに終了コード 2 で終わる。
読む側は、終了コードが 0 のときだけ、標準出力を JSON として読む。

### 外部からフォントの使用を確認するビルド

`golem build --font-approval --staging-dir DIR --format json` は、フォントを外部で確認してから出力するためのモードである。[root ADR 0591](adr/0591-build-with-externally-approved-font-inputs.md)
標準出力の最初の JSON 行は、`type` が `font-plan`、`version` が `1` の計画である。
`planId` は計画を識別し、`targets` は対象のターゲット、`fonts` は各ターゲットで埋め込むか同梱するフォントを表す。
各フォントは `target`、`role`、`path`、0 始まりの `face`、`sha256`、`use` と、パスおよび SHA-256 を持つライセンス文書の `documents` を返す。
`use` は `pdf-subset`、`pdf-whole`、`html-bundle`、`epub-bundle` のいずれかである。

[名前付き PDF](#名前付き-pdf) は、`targets` に `pdf:<名前>` の形で載る（[root ADR 0775](adr/0775-list-named-pdfs-in-the-font-plan.md)）。
`fonts` には、名前付き PDF ごとに、その PDF が埋め込むフェイスが一件ずつ載る。
その `target` は `pdf:<名前>`、`use` は `pdf-subset` か `pdf-whole` である。

計画は、選んだすべての PDF を組んでから一つだけ出し、許可を受けるまでは、どのターゲットのファイルも書かない。
選んだターゲットの一つでもエラーで作れなければ、全体を止め、作業先に何も残さない。
計画を出す前にエラーが分かれば、計画も出さない。

`--galley` を付けたときの計画は、`targets` が `pdf` で、`fonts` の `target` も `pdf` である（[root ADR 0777](adr/0777-check-galley-fonts-with-ktav.md)）。

標準入力には `type: "font-approval"`、`version: 1`、計画と同じ `planId`、真偽値の `approved` を持つ JSON を一行送る。
許可された計画は、Golem が固定したフォントを使い、指定された作業先に出力する。
成功時の二行目は `type: "build-complete"`、`version: 1`、同じ `planId` と、作業先からの出力相対パスの配列 `files` を持つ。
`--source-map` を付けたときは、作業先の印刷用 PDF の隣に書いた `layout-map.json` も `files` に載る（[root ADR 0773](adr/0773-write-the-source-map-in-font-checked-builds.md)）。
承認がない場合や固定した入力を使えない場合は成功として完了しない。
診断は標準エラー出力に JSON で書く。

#### 単体ビルドのフォント許諾

`manifest.toml` の `[font-licenses]` に `check = "ktav"` を書くか、`golem build --check-font-licenses` を実行すると、単体ビルドは Golem が出力するフェイスを埋め込みと同梱の用途ごとに ktav で確認する。
PDF のサブセットと全体埋め込み、HTML と EPUB への同梱は別の用途とする。
名前付き PDF のフェイスは、PDF ごとに、印刷用 PDF と同じ用途で確認する（[root ADR 0775](adr/0775-list-named-pdfs-in-the-font-plan.md)）。
[ゲラ](#ゲラ) のフェイスも、印刷用 PDF と同じ用途で確認し、許可を得てから `build/galley` だけを入れ替える（[root ADR 0777](adr/0777-check-galley-fonts-with-ktav.md)）。
フォントファイルを含めない出力には、ktav への問い合わせは生じない。[root ADR 0592](adr/0592-use-ktav-font-permissions-in-standalone-builds.md)
`--publication` を付けたときは、[出版プロファイル](#出版プロファイル) を解決した後の `style.toml` のフォントを問い合わせる（[root ADR 0778](adr/0778-apply-publication-profiles-in-ktav-checked-builds.md)）。

ktav は、ワークスペースの `.ktav/font-permissions.json` にある個別許可を照合する。
別のチェックアウトでも、同じ許可ファイル、フォント、必要な文書があれば個別許可を参照できる。
`--ktav` は実行ファイルを指定する。
`--ktav-state-dir` はカタログと取り込み済みフォントの参照先を指定する。

全ターゲットのフォントと文書が確認できた場合だけ、成果物をまとめて公開する。
公開では、選んだ出力のフォルダだけを入れ替え、`build/` のほかのファイルは残す。
名前付き PDF の出力のフォルダは `build/pdf-outputs/<名前>/` なので、選ばなかった名前の PDF も残る。
`build/pdf-outputs` か選んだ出力のフォルダの場所に、フォルダでないものがあれば、G08126 で止める。
新しい成果物は作業先に生成し、使用した個別許可と計画時の入力を公開前に再確認する。
選択不可、差し替え、許可の取消、判定不能の場合は以前の成果物を保持する。
外部検査モードでは、外部の呼び出し側の応答で判定する。

### 紙面に影響しないエラーを通すビルド

`golem build --force-print CODE` は、紙面をすべて描き終えた後に Golem の検査が PDF を捨てるエラーのうち、名指ししたものだけを通して、入稿用の PDF を書く（[root ADR 0798](adr/0798-write-pdfs-stopped-only-by-golems-own-checks.md)）。
締め切りの直前に、書き手の直せない Golem の誤りで PDF が出なくなったときのためにある。

通せるコードは次の三つで、`--force-print` を何度書いてもよい。
ほかの値は使い方の誤り（終了コード 2）とし、通せるコードの一覧を示す。
すべてを通す値は無い。

| コード | 内容 | 通した PDF に書くもの |
|---|---|---|
| [G07107](diagnostics/07.md#g07107) | 構造の木にない内容 | その内容を、構造の木の `Document` の最後の `P` にする |
| [G07120](diagnostics/07.md#g07120) | 行先のないリンクかしおりの項目 | そのリンクの注釈としおりの項目を省く |
| [G08134](diagnostics/08.md#g08134) | 有限の小数にならないフォントの寸法 | その値を小数点以下 6 桁に丸める |

`[targets.pdf]` に `pdfa` か `pdfua` を宣言した本では、G07107 と G07120 を通さない。
宣言に反する PDF を書くことになるためである。
この場合のメッセージには、宣言を外せば通せることを添える。

通したエラーは、重大度を警告に下げ、メッセージの頭に `強制出力: ` を付け、`facts` に `forced` を `true` として書く。
G07107 と G07120 には、ルビの親文字の中に注を書いた本では注の印が紙面から欠けることも添える（「[既知の不具合](#既知の不具合)」）。
通していないエラーが一つでもあれば、PDF を書かない。
設定ファイルには、同じ働きのキーを置かない。
一度書いた設定が、次の本や次の刷りで黙って適用され続けるのを避けるためである。

`--force-print` は `--target pdf` だけと使う。
ほかのターゲットを選ぶかターゲットを省くと、使い方の誤りとする。
`--galley`、`--font-approval`、`--check-font-licenses`、`--snapshot-stdin` と一緒に書いたときも同じである。
`manifest.toml` の `[font-licenses]` に `check = "ktav"` がある本では、G08126 のエラーとし、PDF を書かない。
このビルドはフォントの許諾を ktav で確認しないためである（「[単体ビルドのフォント許諾](#単体ビルドのフォント許諾)」の節）。

#### 強制出力の出力先と記録

PDF は `build/pdf-forced/` に、`build/pdf/` に書くときと同じファイル名で書く。
通すエラーが無かったときは、PDF のバイト列も `build/pdf/` に書くものと等しい。
`pages.json` と、`[plates]` のある本の `plates.json`、`--source-map` を付けたときの `layout-map.json` も、同じフォルダに書く。
`build/pdf/` は、成功でも失敗でも変えない。
`build/pdf-forced/` はビルドの始めに片付けるので、失敗した後に前の強制出力は残らない。

同じフォルダの `forced-print.json` は、PDF より先に書く記録で、次のキーをこの順に持つ。

| キー | 値 |
|---|---|
| `version` | 形式の番号の `1` |
| `golem` | Golem のバージョン |
| `pdfSha256` | PDF の SHA-256（小文字の 16 進） |
| `codes` | 名指しされたコードの配列。番号の順に、一つずつ書く |
| `diagnostics` | 通した diagnostic の配列。それぞれ `code`、`message`、`file`、`line`、`column` を持つ |

`file` はプロジェクトのルートからのパス、`line` と `column` は 1 から数えた位置である。
通したものが無ければ、`diagnostics` は空の配列にする。
時刻と絶対パスは書かない。

`--format human` では、標準エラー出力の最後に次の形の要約を必ず出し、`--no-notices` でも消さない。

```text
強制出力: 1 件のエラーを通しました（G07120 が 1 件）
  build/pdf-forced/book.pdf
入稿の前に、全ページを分版できることを確かめてください:
  shem separate --dpi 600 build/pdf-forced/book.pdf plates-check
```

PDF を書かなかったときは、要約の代わりに、通せないエラーの件数とコードを一行で示す。
`--format json` では、どちらも出さない。
終了コードは、PDF を書ければ 0、書けなければ 1 である。

#### 強制出力を入稿してよい条件

Golem は Shem を呼ばないので、通した PDF が刷れるとは言わない。
次の三つを満たした PDF だけを入稿してよい。

1. `golem preflight --force-print CODE` に、G09002（グリフのない文字）と G09019（埋め込んでいないフォント）が無い。`CODE` と `--marks` は、ビルドと同じにする。
2. `shem separate` が、全ページで終了コード 0 を返し、文字の欠けとフォントの代替を警告しない。`shem rip` が通れば、これを満たすとみなしてよい。
3. プリフライトにほかのエラーが残るときは、その一覧を印刷所に伝え、受け付けると返事を得ている。

ただし、ルビの親文字の中に `[endnote]` を書いた本では、三つを満たしていても、G07107 と G07120 を通した PDF を入稿してはならない。
この本では、既知の不具合「PDF のルビの親文字内の注」により、注の印が紙面から欠ける。

しおり、リンク、読み上げの順は、通した PDF で欠けるか乱れる。
紙の本には影響しないが、同じ PDF を電子版として配ってはならない。

### 書き出せた PDF の控え

`golem build` は、`pdf` か `pdf:<名前>` をエラー無しで書き出すと、dev でも prod でも、その PDF と隣に書いたファイルを `.golem/kept-pdf/` に写す（[root ADR 0800](adr/0800-keep-the-last-good-pdfs-outside-build.md)）。
この組を**控え**と呼ぶ。
次のビルドの失敗や、紙面の崩れに気づかずに組み直したことで、刷れる PDF を失わないようにするためにある。
`build` の片付けの決まりと、`build` の中のファイルは、控えの有無で変わらない。

次のビルドでは控えを作らない。

- `--snapshot-stdin` のビルド。保存した原稿から作った出力ではない。
- `--font-approval` のビルド。出力を公開するのは呼び出し側である。
- `--force-print` のビルド。エラー無しで書き出した PDF ではない。
- `pdf-screen` とゲラ。入稿に使わない。
- PDF をファイルに書かない `golem check`、`golem preflight`、`--no-output` のビルド。

控えは、`build` への書き出しがすべて終わってから、プロジェクトのロックの中で写す。
`--check-font-licenses` か `check = "ktav"` のビルドでは、許可を確かめ直して公開した後に写す。

#### 控えの場所と残す数

```text
.golem/kept-pdf/
  .gitignore            （中身は * の一行）
  pdf/
    0012-prod/
      <本の PDF>  pages.json  plates.json  layout-map.json
      kept.json
    0013-dev/
  pdf-outputs/<名前>/
    0002-prod/
```

フォルダーの名前は、出力ごとに増える四桁以上の番号とプロファイルである。
PDF と隣のファイルの名前は `build` の中と同じなので、`plates.json` のある控えは、そのまま `shem rip` に渡せる。
`.gitignore` は、無いときだけ Golem が書く。

出力ごとに、prod の新しいものから 3 件、dev の新しいものから 1 件を残し、ほかは消す。
同じプロファイルの最も新しい控えと、PDF と隣のファイルのバイト列がすべて等しければ、控えを足さない。
名前が `.` で始まるファイル（Finder の `.DS_Store` など）は比べない。

控えは別の名前のフォルダーに書き、書き終えてから名前を変え、古い控えはその後に消す。
控えを書けなかったときは G08158 の警告を出し、ビルドは成功のままとする。
`.golem`、`.golem/kept-pdf`、出力ごとのフォルダーのどれかがシンボリックリンクか通常のファイルのときも、書かずに G08158 を出す。

控えには、後から隠した文や、使うのをやめたフォントを含む PDF が残ることがある。
取り除くには `.golem/kept-pdf` を消す。
ディスクは、出力ごとに PDF の大きさの 4 倍まで使う。

#### 控えの記録

`kept.json` は、どの Golem と入力から作ったかの記録で、次のキーをこの順に持つ。

| キー | 値 |
|---|---|
| `version` | 形式の番号の `1` |
| `target` | `pdf` か `pdf:<名前>` |
| `profile` | `dev` か `prod` |
| `marks` | `--marks` の値。付けなければ `none` |
| `golem` | Golem の `version` と、ビルドしたソースのコミット ID の `commit`。分からなければ `commit` は `null` |
| `pdf` | PDF のファイル名の `file` と、`sha256` |
| `inputs` | ビルドが読んだすべてのファイルの配列。それぞれ `path` と `sha256` を持つ |

`inputs` は、原稿、設定、図版、ICC プロファイル、フォント、拡張を含む。
`path` はプロジェクトのルートからのパスである。
プロジェクトの外のファイルは、`path` の代わりに、場所を含まないファイル名を `name` に書く。
SHA-256 は小文字の 16 進で書き、時刻と絶対パスは書かない。

`commit` は、Golem をビルドするときに環境変数 `GOLEM_COMMIT` で渡した値である。
値は 40 桁か 64 桁の小文字の 16 進とし、ほかの値ではビルドが止まる。
cabal はこの変数の変更を見ないので、ソースを変えずに変数だけを変えても、前にビルドした `golem` のコミット ID は変わらない。
golem-cli の前処理のプログラム `golem-embed-commit` が、`Golem.Cli.Commit` をコンパイルするときに埋め込む。
配布する Golem には、`scripts/release/build-linux.sh` と `scripts/release/build-macos.sh` が必ず渡す。
`golem --version` の出力には現れない。

#### 控えの知らせ

選んだ `pdf` か `pdf:<名前>` を書けず、その出力の控えがあるビルドは、G08157 の警告を出力ごとに一つ、ほかの診断の後に出す。
`--snapshot-stdin`、`--font-approval`、`--force-print` のビルドの失敗と、`--publication` を解決できなかったときにも出し、`--no-output` のビルドでは出さない。
`--no-notices` と、プロジェクトでの通知の抑制では消えず、終了コードも変えない。

```text
warning[G08157]: 今回の PDF は書き出せませんでした。前に書き出せた PDF を残しています
  .golem/kept-pdf/pdf/0012-prod/book.pdf
  prod、トンボ japanese、golem 0.1.0-rc4（23860d7d5、今と同じ）
  その後に変わった入力: 03.gm、style.toml
  今の原稿の PDF ではありません。入稿に使うなら、全ページを見て確かめてください
```

示すのは最も新しい prod の控えとし、dev の控えのほうが新しいか、prod の控えが無ければ、dev の控えも示す。
変わった入力は、`kept.json` の `inputs` を今のファイルと比べて求め、五つを超えたら五つと残りの数を書く。
プロジェクトの外のファイルは比べず、比べていないファイルの名前を書く。
変わった入力が無く、バージョンかコミット ID が違えば、読んだ入力は同じで Golem だけが違うことを書く。
そのときプロファイルかトンボの指定も違えば、それも書く。
バージョンが同じで、どちらかのコミット ID が分からなければ、同じ Golem かどうかは分からないと書く。

`--format json` では、同じ内容を `facts` に書く。
`target`、`golem-version`、`golem-commit` のほかは、控えのプロファイルを頭に付けた次のキーである。

| キー | 値 |
|---|---|
| `<プロファイル>-path` | 控えの PDF のパス |
| `<プロファイル>-marks` | トンボの指定 |
| `<プロファイル>-golem-version`、`<プロファイル>-golem-commit` | 控えを作った Golem。コミット ID が分からなければ、そのキーを書かない |
| `<プロファイル>-same-golem` | 今の Golem と同じか。分からなければ書かない |
| `<プロファイル>-changed-inputs` | 変わった入力のすべてのパス |
| `<プロファイル>-outside-inputs` | 比べていない、プロジェクトの外のファイルの名前 |

### golem svg

`.gm` や `.emet` を渡すと、原稿のパスと Emet のレイアウト図版を一つの SVG に書き出す。 [root ADR 0584](adr/0584-export-standalone-svg-drawings.md)
入力ファイルのディレクトリを import の根とし、`manifest.toml` は探索しない。
体裁ファイルを読むときは `--style` で指定する。

`.gm` を渡すときは `--width` と `--height` に正の絶対長さを書く。
キャンバスの左上を原点とし、原稿に出てくる順にパスと図版を描く。
塗りも線スタイルも指定していないパスは、幅 1 pt の黒い線で描く。
本文の組版を必要とするブロックはエラーになる。
`.emet` を渡すときは `--entry` に、引数なしで `Layout.Drawing` を返す公開ブロック関数の名前を書く。
`Pdf.Program` を返す関数は G08122 とする（[root ADR 0580](adr/0580-return-typed-pdf-drawing-operators-from-emet.md)）。
`.gm` か `.emet` を一つ渡すときはフォントを読まないので、[ラベル](#図版のラベル) を持つ図版も G08122 とする（[root ADR 0808](adr/0808-place-labels-in-emet-drawings.md)）。
キャンバスには図版の寸法を使う。

SVG は標準出力に書く。
`-o` を指定すると、完成した SVG でファイルを置き換える。
診断は標準エラー出力に書き、失敗時は既存の出力ファイルを保つ。
色は画面用 PDF と同じ sRGB にそろえ、グラデーションは同じ SVG の中から参照する。

プロジェクトの `manifest.toml` を渡すと、`@figure` の本体で呼び出した Emet の図を、評価済みの描画項目と固有寸法で書き出す。
各 SVG には図の代替テキストが入る。 [root ADR 0586](adr/0586-place-emet-drawings-and-export-figure-svgs.md)
[ラベル](#図版のラベル) の字形と数式の罫は、代替色で塗った輪郭のパスにする（[root ADR 0808](adr/0808-place-labels-in-emet-drawings.md)）。
フォントは、書き出す図版にラベルがあるときだけ読む。
字形が無い字は G08122、輪郭を持たない字は G08127 とし、SVG を書かない。

`--figure LABEL` でラベルを一つ選ぶ。
`--figures --out-dir DIR` では、対象の図版を章と原稿の出現順に書く。
ファイル名は `ラベル.svg` とし、ラベルのない図版には対象の図版のうち何番目かを用いて `figure-0001.svg` のように名付ける。
一括出力は、評価、SVG への変換とファイル名の検査を済ませてから書き込みを始める。
出力名が重なる場合は、衝突するすべての図版の位置を報告する。
書き込みに失敗した場合は、失敗したパスを報告し、そのファイルを保持する。

### golem new

`golem new` が作る雛形は、そのまま四つのターゲットをすべてビルドできる（[golem-cli ADR 0003](golem-cli/adr/0003-new-project-page-and-fonts.md)）。
雛形には次のファイルが入る。

- `manifest.toml`
- `style.toml`
- 最初の章の原稿（`chapters/01.gm`）
- 出力のディレクトリを除く `.gitignore`（`build/` の一行）
- プリフライトの設定 `preflight.toml`（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）
- 出力インテントの ICC プロファイル `icc/JapanColor2011Coated.icc` と、その許諾の文書 `icc/LICENSE-JapanColor2011Coated.txt`（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）

`--screen` を付けない雛形は印刷用であり、付けた雛形は画面用である。
二つの違いは、塗り足し、出力インテント、プリフライトの設定だけである。

マニフェストの `id` は、`golem new` が乱数から生成する。
外部検査付きビルドの計画 ID も実行ごとに発行し、成果物には記録しない。

`preflight.toml` は、`based-on = "print"` の一行と、`print` の主な値をコメントで書き写した例からなる。
コメントの言語だけを雛形の言語に合わせる。
例の後には、`page-count` の段落と、墨一色の本のための段落（`[cmy-plates]` の `severity = "error"` と `[image-color-space]` の `allowed = ["gray"]`）を、どちらもコメントで書く（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
`preflight.toml` は、`--no-fonts` を付けても作る。
フォントの取得に失敗したときは、ほかのファイルと同じく書かない。
`--screen` を付けた雛形では、`style.toml` の塗り足しと出力インテントを省き、`icc/` の二つのファイルを書かず、`preflight.toml` に `based-on = "screen"` の一行を書く（[ADR 0327](adr/0327-screen-preflight-and-template.md)）。

印刷用の雛形の `style.toml` は、末尾の `[color]` に `intent = "icc/JapanColor2011Coated.icc"` を書く（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）。
このプロファイルは、コート紙のオフセット印刷向けの Japan Color 2011 Coated であり、雛形の言語によらず同じである。
直前のコメントで、ほかの用紙に刷るときや印刷所の指定があるときの差し替え方を示す。
ICC プロファイルと許諾の文書は golem の実行ファイルに埋め込んであり、ネットワークから取得しない。
そのため、`--no-fonts` を付けたときも書く。
フォントの取得に失敗したときは、ほかのファイルと同じく書かない。
wasm の成果物には埋め込まない。

印刷用の雛形は、フォントがそろっていれば、編集しなくても `print` のプリフライトを通る。
`golem build --profile prod` も、`--marks` のどの値でも診断なしで終わる。
出力インテントがあるので、フォントにない字の G08100 は dev のビルドでもエラーになる（「PDF/X-4 と出力インテント」の節）。

版面とフォントと塗り足しは、`--language` で選ぶ雛形の言語に合わせて決める。
言語は日本語（既定）と英語である。

| 言語 | 判型と組み方向 | フォント | `style.toml` の `[page]` の塗り足し |
|---|---|---|---|
| 日本語 | A6 判の縦組み | Noto Serif JP | `bleed = "3mm"` |
| 英語 | マスマーケットのペーパーバック（4.25in × 6.875in、`mass-market`）の横組み | Source Serif 4 | `bleed = "0.125in"` |

塗り足しの幅は、それぞれの言語の印刷所の慣行に合わせたものである（[golem-pdf ADR 0010](golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)）。
塗り足しがあるので、雛形のプロジェクトは `--marks japanese` でもそのまま PDF を組める。

フォントとそのライセンスの文書は、`golem new` がネットワークから取得する。
雛形の `style.toml` は、取得するフォントに、取得するライセンスの文書を `ja-license` か `latin-license` で添える（[root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)）。
取得するのは配布元のタグで固定したバージョンであり、Golem のソースに固定した SHA-256 で検査してから `fonts/` に置く。
取得に失敗すると、プロジェクトのファイルを一つも書かない。
Golem がネットワークに接続するのは、この取得とプラグインの取得だけである。
`--no-fonts` を付けると取得せず、置くべきファイルを表示する。
フォントを置く前でも、HTML、EPUB、プレーンテキストはビルドできる（[golem-project ADR 0004](golem-project/adr/0004-font-file-check-per-target.md)）。
PDF は、フォントを置くまで G08002 で止まる。

`golem new` の引数は、ないパスか、ディレクトリでなければならない（[ADR 0273](adr/0273-golem-new-in-a-directory-without-a-project.md)）。
ないパスは、途中のディレクトリも含めて作る。
ディレクトリへのシンボリックリンクは辿る。
それ以外（通常のファイル、ファイルへのシンボリックリンク、辿れないシンボリックリンク、途中の要素がディレクトリでないパス）は G03133 とする。

引数のディレクトリは空でなくてよい。
雛形のパスでないエントリ（`.git/`、`README.md`、`chapters/` の中の `.md` など）は、見ずに残す。
雛形のパスとの衝突は、次の二つのコードで報告する。

- **G03131**：`manifest.toml` か `style.toml` にエントリ（種類を問わない）がある。あるものそれぞれに出し、このときはほかの衝突を報告しない。
- **G03132**：`chapters/01.gm`、`preflight.toml`、`icc/` の二つのファイル、フォントとそのライセンスの文書のパスにエントリがあるか、途中の要素（`chapters`、`icc`、`fonts`）がシンボリックリンクでないディレクトリでない。途中の要素が当たったときは、その要素のパスで一つだけ出す。`--no-fonts` のときは `fonts` とその下を、`--screen` のときは `icc` とその下を検査しない。すべての衝突を、パスのバイト列の昇順に一度に出す。

検査は、引数、プロジェクトの有無、雛形との衝突の順に進み、前の段にエラーがあれば後の段を調べない。
検査はすべてフォントの取得より前に終える。
エラーが一つでもあれば、取得せず、何も作らず、終了コード 1 で終える。
検査と書き込みのあいだに、ほかのプロセスが引数のディレクトリを変えた場合は扱わない。

`.gitignore` だけは、すでにあっても衝突としない。
`golem new` は既存の `.gitignore` を中身を読まずに残し、雛形の `.gitignore` を書かない。
そのときは、プロジェクトを書き終えた後に notice の G03134 を出し、終了コードは 0 のままである。
雛形の中身は、どこに作っても同じであり、`manifest.toml` の章の一覧は `["chapters/01.gm"]` のままとする。

G03131 から G03134 の四つのコードは、パスの先頭（`<パス>:1:1`）を位置として、人が読む形で標準エラー出力に書き、`golem explain` の案内の行を付ける。
`<パス>` は、引数のパスと雛形のパスをつないで正規化したもので、`golem new .` なら `manifest.toml` になる。

### golem stats

`golem stats` は各ページのマスターフレームに流し込む本文を原稿順に集計し、PDF を書き出さずに文字数、ワード数、組版後の行数、換算ページ数を表示する（[Golem ADR 0355](adr/0355-manuscript-statistics.md)）。
本文にはルビの親文字を含め、読み、柱、ノンブル、独立したフレームのテキスト、組版で補ったハイフンを除く。
文字数は段落の表示文字列の拡張書記素クラスタを数える。
ワード数は Unicode 17.0.0 の既定の単語境界で区切り、文字か数字（一般カテゴリが L か N の字）を含む区間を数える。
書記素クラスタと単語境界は、golem-unicode が UAX #29 の規則と Unicode 17.0.0 の表で求める（[docs/adr/0411](adr/0411-segment-graphemes-and-words-in-haskell.md)）。
組版後の行数は、PDF と同じ組版で作る本文の行ボックスと、明示的な空行の数である。

換算では段落の先頭と明示改行で新しい行を始め、1 行の字数を超えたところで折り返す。
明示的な空行は 1 行として数える。
傍注のように本文の外に置く文字だけを持つ段落は、空行に数えない。
換算した総行数を 1 ページの行数で割り、端数を切り上げる。
`--chars-per-line` と `--lines-per-page` は正の整数を取り、それぞれの既定値は 20 である。
0、負数、小数を指定すると引数のエラー（終了コード 2）になり、集計しない。
換算ページ数の行には、換算に使った字数と行数を併記する。

### golem check

`golem check` は、マニフェストのターゲットによらず、四つのターゲットを検査する。
そのため、PDF だけに関わる誤りのうち `style.toml` だけで決まるものは、つねに `golem check` が報告する。
該当するコードは次のとおりである。

- 日本式のトンボの塗り足しの欠け（G07002。[golem-pdf ADR 0010](golem-pdf/adr/0010-golem-check-g0702-and-template-bleed.md)、「[トンボ](#トンボ)」の節を参照）
- 版面の誤り（G07001、G07155 から G07159。[golem-driver ADR 0016](golem-driver/adr/0016-output-and-layout-diagnostic-codes.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）
- 段落スタイルの字下げの誤り（G07025。同 ADR）
- 本文のフォントの設定の欠け（G08007。同 ADR）

これらの位置は、`style.toml` の先頭（`style.toml` がなければマニフェストの先頭）とする。
隠しノンブルが版面に重なる誤り（G07050）も、同じ理由で `golem check` が検査する（「[トンボ](#トンボ)」の節を参照）。

`golem check` は、原稿とスタイルから静的に決まる PDF の誤り（G07026、G07032、G07034、G07035、G07137、G07147）と、ルビの親文字の圏点の notice（G07045）も報告する。
PDF/A に出力インテントがなければ G03113 を報告する（[root ADR 0516](adr/0516-static-checks-of-pdf-layout-settings.md)）。
LSP は、マニフェストに PDF のターゲットがあるときに同じ静的な検査をする。
ファイルの監視に対応するエディタでは、マニフェストまたは `style.toml` を保存すると、LSP は設定を読み直して検査する。

### トンボ

`--marks` は、PDF に付けるトンボの形を選ぶ（[golem-pdf ADR 0004](golem-pdf/adr/0004-crop-marks-and-bleed.md)）。
トンボは、閲覧用と入稿用の PDF を同じ原稿から作り分けるための出力の設定である。
そのため、ファイルではなくオプションで選ぶ。
値は次の三つで、既定は `none` である。

- `japanese`：日本式の二重のトンボ
- `western`：欧文の一重のトンボ
- `none`：トンボなし

`--marks` は PDF でだけ有効で、PDF を書かないビルドでは何も変えない。
未知の値と値の欠けは使い方の誤りとし、終了コード 2 で終える。
`golem lint`、`golem fmt`、LSP は `--marks` を持たない。

トンボを付けると、PDF の MediaBox が広がる。
広がる幅は、仕上がりの判型の外側に、トンボの始点の距離と 13mm を足したものであり、ページの内容はその分だけ移して描く。
トンボの始点は、日本式では塗り足しの線、欧文では塗り足しの線と仕上がりから 3mm のうち遠いほうである。
トンボの線は太さ 0.25pt、長さ 10mm で、レジストレーションの色（Separation の `All`）で描く（[golem-pdf ADR 0007](golem-pdf/adr/0007-registration-crop-marks.md)）。
トンボは、四隅の裁ちトンボと、四辺の中央のセンタートンボからなる。
センタートンボは、縁に直角の線と、始点から 5mm の位置で縁に沿う線の組である。

日本式のトンボは、仕上がりの線と塗り足しの線の間隔で塗り足しを示す。
そのため、`--marks japanese` で塗り足しが 0 ならエラー（G07002）とし、PDF を出力しない。
G07002 は `pdf` のターゲットを含むときにだけ出し、位置は `style.toml` の先頭（`style.toml` がなければマニフェストの先頭）とする。
G07002 は、`[page]` の `bleed` に 0 より大きい長さを書くよう案内する（[ADR 0332](adr/0332-positive-bleed-in-japanese-crop-mark-message.md)）。

折りのある本では、トンボとともに折りトンボ[^foldmarks]を描く（[root ADR 0797](adr/0797-draw-fold-marks-from-panel-widths.md)）。
折りの位置と線の形は、`style.toml` の `[page]` の `panels`、`folds`、`fold-marks` で決める（「[パネルと折り](#パネルと折り)」の節）。
縦の折りは天と地に縦の線を、横の折りは左と右に横の線を、一つずつ置く。
線は折りの位置を中心とし、トンボの始点から外へ描く。
既定は長さ 4mm、太さ 0.25pt の実線で、色はトンボと同じレジストレーションの色である。
長さ 4mm の線は、始点から 5mm にあるセンタートンボの縁に沿う線と、どの位置でも交わらない。
裁ちトンボとセンタートンボの形は、折りがあっても変えない。

印刷用の PDF を `--marks japanese` か `--marks western` で書くビルドは、刷り上がりが壊れうる折りに警告（G07173）を出す。
G07173 は dev でも prod でも警告であり、PDF を書くかどうかを変えない。
位置は、元になった `folds` の要素か、`folds` か `fold-marks` の値とし、`folds` を書かない本の折りでは `panels` の値とする。
`fold-marks` の `line` が `"none"` なら出さない。
次の項ごとに、同じ折りか同じ境について一度だけ出す。
線が MediaBox に収まらない折りには、端と重なりの警告を重ねて出さない。

- 折りトンボの線が MediaBox に収まらない。その折りだけを描かない。
- `panels` が無いのに、`folds` に `"panels"` を書いた。
- 折りの位置が、仕上がりの端か、その外である。
- 同じページの同じ向きの二つの折りが、1mm より近い。
- `folds` に折りがあり、あるページで、`panels` の境の 0.25pt 以内に縦の折りが無い。`folds = []` では出さない。
- 折りトンボの線が、ほかのトンボの線と重なる。センタートンボの、縁に直角の線との重なりは除く。二つ折りの正しい形だからである。
- `fold-marks` があるのに、`panels` も `folds` も無い。

トンボを付けた PDF には、`style.toml` の `[hidden-folio]` に従って隠しノンブルが入る（[golem-driver ADR 0021](golem-driver/adr/0021-hidden-folios.md)、「style.toml」の節を参照）。
`--marks` が `japanese` か `western` のとき、PDF をターゲットに含むビルドと `golem check`（つねに PDF を含む）は、隠しノンブルが版面に重なる誤り（G07050）も検査する。

### diagnostics の量を変えるオプション

`golem build`、`golem check`、`golem lint` は、出す diagnostics の量を変える二つのオプションを受け付ける。
どちらも、人が読む形式と JSON の形式の両方に適用し、出力のバイト列は変えない。

`--no-notices` は、そのコマンドの実行に限り、すべての notice を出さない（[golem-syntax ADR 0002](golem-syntax/adr/0002-notice-severity.md)）。
エラーと警告は残す。
`golem fmt` と `golem explain` に付けると、使い方の誤りになる。

`--verbose`（短い形は `-v`）は、info の diagnostic も出す（[docs/adr/0104](adr/0104-info-severity.md)）。
付けなければ、その実行の diagnostics の一覧から info を落とす。
付けても、`silence-info` に並べたコードの info は出さない。
変えるのは info を出すかどうかだけで、進み具合のログなどほかの出力は加えない。
`golem fmt`、`golem explain`、`golem inspect`、`golem preflight`、`golem new`、`golem plugin`、`golem lsp` に付けると、使い方の誤りになる。
この中で diagnostic を出す `golem inspect` と `golem preflight` は、info をつねに落とす。
`-v` は `--version` の短い形ではなく、`golem -v` は使い方の誤りになる。

二つのオプションは、互いに独立である。
両方を付けると、notice を出さず、info を出す。

### golem import aozora

`golem import aozora INPUT --output OUTPUT` は、青空文庫のテキストを UTF-8 の Golem 原稿に変換する。
入力の文字コードは既定で UTF-8 とし、Shift_JIS の入力には `--encoding shift-jis` を指定する。
既定の `--mode verse` は元の行の区切りを保つ。
`--mode prose` は空行で区切った本文の行を一つの段落にする。

二つの形のルビ、同じ行に親文字と注記を置く見出しと傍点、単独行の改ページを変換する。
未対応または壊れた記法と文字コードの誤りでは入力ファイルと位置を報告する。
変換を終えた原稿だけを出力先に置く。
出力先が既にある場合はエラーにする。

### golem import markdown / latex / tikz

`golem import markdown INPUT --output OUTPUT [--dialect gfm|zenn] [--figure-alt FILE]`、`golem import latex INPUT --output OUTPUT [--figure-alt FILE]`、`golem import tikz INPUT --output OUTPUT [--figure-alt FILE]` は、Markdown（GFM と Zenn）、LaTeX、単体の TikZ を共通の中間表現と `.gm` 書き出し器で UTF-8 の Golem 原稿に変換する（[root ADR 0607](adr/0607-import-markdown-as-golem-source.md)、[root ADR 0666](adr/0666-manuscript-conversion.md)）。
`--dialect` の既定は `gfm` である。
Zenn 拡張では、コードブロックの `言語:ファイル名` を `@caption` に、`$…$` と `$$…$$` を数式に、`:::message`、`:::message alert`、`:::details 見出し` をそれぞれ注記と見出しと本文に変換し、未知の属性、終端不足、Zenn の埋め込みは原文バイト列のまま保持して警告（G10100）を出す。
LaTeX は `section`、`subsection`、`subsubsection`、`emph`、`textbf`、`textit`、`itemize`、`enumerate`、`description`、`verbatim`、`footnote`、`label`、`ref`、`tabular`（`l`、`c`、`r` 列と `booktabs`）、`amsmath`、`amssymb`、`unicode-math` の数式、`graphicx`（`\includegraphics`）、`hyperref`（`\href` と `\url`）、および `tikzpicture`、`tikzcd`、`axis` を変換し、プリアンブル（G10102）と未対応構文（G10100）は原文バイト列のまま保持する。
三つのコマンドは、数式と図を次のとおりに書き出す（[root ADR 0784](adr/0784-write-math-with-explicit-commands.md)）。

- 行の中の数式は `[math: 式]`、独立した数式は `@math` と言語が `tex` の囲み、TikZ の図は `@math` と言語が `tikz` の囲みで書く。
- 行の中の数式では、式の中の改行を空白一つにし、TeX の注釈（エスケープしていない `%` から行末まで）を除く。式の字は、散文スロットや表のセルの中でもエスケープしない。
- G02822 になる角括弧だけを `\lbrack` と `\rbrack` に置き換え、次の字が英字か数字なら空白を一つ置く。
- 数式の後の地の文の `]` は、数式の角括弧と読まれないように `\]` と書く。

図の代替文は入力順に対応させた `--figure-alt FILE` の UTF-8 JSON 文字列配列から取得し、指定のない図には空の `alt=""` と警告（G10101）を出す。
INPUT が `-` なら標準入力から読み、OUTPUT が `-` なら標準出力に書く。
出力先のファイルが既にあれば、`golem import aozora` と同じくエラーにして終了コード 1 とし、そのファイルを変えない。
変換は、警告を出しても最後まで行う。
diagnostics は、出力を書く前に、ほかのコマンドと同じく人が読む形で標準エラー出力に書く。
エラーがあれば、出力を書かずに終了コード 1 とする。
入力が UTF-8 でなければ、G10001 のエラーとする。

Markdown は、CommonMark 0.31.2 と、GFM の表、取り消し線、タスクリスト、拡張の自動リンク、脚注の規則で読む。
ブロックの解析は golem-markdown の `Golem.Markdown.Parse` に、インラインの解析は `Golem.Markdown.Inline` にある。
どちらも Markdown の解析のライブラリを使わずに、cmark と cmark-gfm の手順に従って書いた。
拡張の自動リンクは、`www.`、`http://`、`https://`、`ftp://` で始まるものと、電子メールのアドレスである。
角括弧の中の文字は、拡張の自動リンクにしない。
GFM のタグの制限（tagfilter）は、HTML を文字のまま置くので扱わない。
golem-markdown のテストは、CommonMark 0.31.2 の仕様の 652 の例と、GFM 0.29 の仕様の拡張の 23 の例を、テストの中の HTML の出力で照らす。
CommonMark の例のうち、拡張の自動リンクが結果を変える 5 つ（602、606、608、611、612）は、cmark-gfm の拡張を有効にしたときの HTML と照らす。

変換は、次の表のとおりである。
ブロックのあいだには空行を一つ置く。

| Markdown | Golem |
| --- | --- |
| ATX と Setext の見出し | 同じ階層の `#`。見出しの中の強制改行は、ソフトな改行として扱う |
| 段落 | 一行の段落。ソフトな改行は、前と後の字がどちらも欧文（`CharClass` が `Western` か `Phonetic`）なら空白一つに、それ以外なら何も無しにしてつなぐ |
| 強制改行 | 行末の `\`。散文スロットの中（強調やリンクの文字など）の強制改行は、Golem が強制改行を段落の最上位にだけ許すので（G02056）、ソフトな改行として扱う |
| 強調（`*`、`_`） | `[italic: ]` |
| 強い強調（`**`、`__`） | `[strong: ]` |
| コードスパン | `[code: ]` |
| フェンスと字下げのコードブロック | ```` ``` ```` と情報文字列の最初の語。最初の語が Golem の言語の名前（英数字、`_`、`+`、`-`）に合わなければ、言語を付けない |
| リンク（インラインと参照） | `[link "URL": 文字]`。リンクのタイトルは落とす |
| 自動リンク | `[link "URL"]` |
| 段落に一つだけ置いた画像（引用と脚注の中を除く） | `@figure パス alt="代替テキスト"` |
| そのほかの画像（文の中、見出し、表のセル、リンクの文字、引用と脚注の中の画像） | 代替テキストの文字と G10003 |
| 箇条書き | `- `。入れ子は 2 つの空白 |
| 番号付きのリスト | `+ `。最初の番号が 1 でなければ、最初の項目の前に `@number N` |
| 項目の中の二つめ以降のブロック | 空行の後に、項目の深さで下げて置く |
| 最初のブロックが、段落でも HTML のブロックでもない項目（空の項目、リストや見出しで始まる項目）と、図版になる画像だけの段落で始まる項目 | 印の行に、エスケープした空白（`\ `）を置き、そのブロックを二つめ以降のブロックと同じく下げて置く |
| タスクリスト | 項目の先頭の `☐ ` と `☑ ` |
| 引用 | 中の段落ごとに、直前に `@style quote` を置く |
| 引用の中の段落でないブロック | 引用でないブロックとして置き、G10005 |
| 入れ子の引用 | 一段の引用として置き、G10006 |
| 表 | `\|` の表。区切りの行の揃えは保つ。セルの中の強制改行は、ソフトな改行として扱う |
| 主題の区切り（`***`、`---`、`___`） | `---` |
| 脚注の参照と定義 | 参照の位置に `[note 名前]`、ファイルの末尾に `@note 名前` と、2 つの空白で下げた本体の段落 |
| 脚注の定義の中の段落でないブロック | 落とし、G10008 |
| どこからも参照されない脚注の定義、同じラベルの二つめ以降の定義 | 落とし、G10009 |
| 同じ脚注の二つめ以降の参照 | 落とし、G10010 |
| 取り消し線 | 中身だけと G10002 |
| `<ruby>親文字<rt>読み</rt></ruby>`（`<rp>` を含んでよい） | `[ruby 読み: 親文字]` |
| そのほかのインラインの HTML | エスケープした文字のままと G10004。HTML の中の改行は空白にする |
| HTML のブロック | 空行で区切った行の集まりごとに、行を強制改行でつないだ段落と、ブロックに一つの G10004 |
| 文字参照（`&amp;` など） | その文字 |

脚注の名前は、Markdown のラベルから次の表のとおりに作る（[root ADR 0854](adr/0854-name-imported-footnotes-after-their-markdown-labels.md)）。
もとにするのは、参照と定義を突き合わせるために正規化したラベルである。
正規化では、大文字と小文字の違いをなくし、前後の空白を除き、続く空白を一つにする。

| 正規化したラベル | 脚注の名前 | 例 |
| --- | --- | --- |
| 英小文字、数字、`-`、`_` だけ | `fn-` と、そのラベル | `[^1]` は `fn-1`、`[^Note]` は `fn-note` |
| ほかの字を含む | `fnx-` と、UTF-8 のバイト列を小文字の 16 進で書いたもの | `[^注]` は `fnx-e6b3a8` |

名前は正規化したラベルだけで決まり、ほかの脚注を足しても、消しても、順を入れ替えても変わらない。
正規化したラベルが違う脚注は、違う名前になる。
`@note` は、本文から参照される定義の現れた順に置く。
脚注の定義の中の参照も、本文から参照される定義の中にあれば、参照として数える。
定義の無いラベルの参照（`[^a]`）は、脚注の参照ではなく文字として読む。

Markdown の文字から作った本文は、Golem の記法として読まれないように次のとおりエスケープする。

- `\` は `\\`、`[` は `\[` にする。
- `%` の次に `%` が続くときは、前の `%` の前に `\` を置く（`%%` は `\%%`、`%%%` は `\%\%%`）。
- 散文スロットの中（`[strong: ]` の中身、`[link]` の文字など）では、`]` と `|` の前に `\` を置く。表のセルの中では、`|` の前に `\` を置く。
- 行頭が `#`、`-`、`+`、`=`、`@`、`|` のときは、その前に `\` を置く。行がちょうど `---` のときは `\---` に、ちょうど `:::` のときは `\:::` にする。行頭が ```` ``` ```` のときは、最初の `` ` `` の前に `\` を置く。
- 行末の `\` は、強制改行と区別するために `\\` にする。
- 行とスロットとセルの始まりと終わりの空白とタブは、Golem が読み飛ばすので、その前に `\` を置く。

引数は、Golem の語（空白や `]`、`:`、`|`、`=`、`[`、`"`、`\`、`%` を含まない文字の列）として書けるときは引用符を付けずに書き、書けないときは文字列リテラルにする。
ルビの読みと図版のパスがこれに当たる。
リンクの URL と図版の `alt` は、いつも文字列リテラルにする。
文字列リテラルの中では、`\`、`"`、`]`、`|` の前に `\` を置き、改行を空白にする。
コードブロックの中身はエスケープしない。
ただし、中身に ```` ``` ```` で始まる行があると Golem のコードブロックを閉じてしまうので、その行の前に空白を一つ足し、G10007 とする。

警告は、起きた箇所ごとに一つ出し、Markdown の要素の始まりの行と列を指す。
同じ入力からは、同じバイト列の原稿と同じ diagnostics が出る。
変換した原稿を golem-parser で読むと、構文の段階（G01）の diagnostics は出ない。
これは、golem-cli のテストが、Hedgehog で作った Markdown と ADR の境界の入力で確かめる。
同じテストは、空白を除いた文字と、段落、見出し、項目、セル、コードブロックの数が、Markdown と変換した原稿で等しいことも、脚注とルビを含まない入力で確かめる。
数えるときは、変換の表のとおりに読み替える。
図版になる画像だけの段落は段落に数えず、HTML のブロックは空行で区切った行の集まりごとに一つの段落と数え、項目の印の行のエスケープした空白だけの段落は数えない。
脚注とルビの変換は、golem-markdown のテストが変換の結果の原稿と diagnostics で確かめる。
[root ADR 0606](adr/0606-markdown-output-target.md) で書き出した Markdown を変換し直しても、元の原稿に戻るとは限らない（[root ADR 0619](adr/0619-drop-the-markdown-round-trip-of-adr-0607.md)）。
見出しの番号は見出しの文字として取り込まれ、ほかのファイルへのリンクと画像のパスは、取り込んだ原稿のビルドで G02126 と G02060 のエラーになりうる。

フロントマター、数式、定義リスト、Wiki リンク、Markdown の外のルビの記法（`｜漢字《かんじ》`）は読まない。
ファイルの先頭の `---` は、CommonMark の規則のとおりに主題の区切りか Setext の見出しとして読む。
`@style quote` の段落スタイルは `style.toml` に足さないので、定義の無いプロジェクトでは `golem check` が未定義の段落スタイルを報告する。

### golem import bibtex

`golem import bibtex INPUT --output OUTPUT` は、UTF-8 の BibTeX ファイル一つを CSL-JSON に変換する（[root ADR 0682](adr/0682-bibtex-to-csl-json.md)）。
変換後のファイルは `manifest.toml` の `bibliography` に指定する。
引用キーの綴りと入力の項目順は保つ。

項目には `@article`、`@book`、`@incollection`、`@inproceedings`、`@phdthesis`、`@mastersthesis`、`@techreport`、`@misc` が使える。
項目の種別とフィールド名の ASCII の大小文字は区別しない。
フィールドの値は十進数字、波括弧で囲んだ文字列、または二重引用符で囲んだ文字列とする。
`@comment{…}` は読み飛ばす。

`author` と `editor` の名前は、波括弧の外で両側に空白がある `and` で分ける。
全体を波括弧で囲んだ名前は団体名として取り込む。
個人名を姓と名に分けるには、`姓, 名` または空白で区切った二語の `名 姓` で書く。
姓と名が曖昧な場合は入力の順に名前を保ち、警告を出す。
TeX の制御綴りは文字列に残し、警告を出す。

未対応のフィールドは位置付きの警告を出して省く。
`@string`、`@preamble`、マクロ、値の連結、`crossref`、未知の項目種別はエラーにする。
重複する引用キー、値のないフィールド、フィールド名や変換先の重複、空の名前、1 から 9999 の十進整数でない年もエラーにする。

変換後の配列を組版時の CSL-JSON 読込処理に通し、出力に書けない文字と引用キーの欠落を検査する。
結果は余分な空白を含まない UTF-8 と末尾の LF 一つで書き、オブジェクトのキーは UTF-8 のバイト順に並べる。
警告とエラーは入力位置の順に標準エラー出力に書く。
警告だけなら終了コード 0、変換または出力の失敗なら 1 とする。
出力先は新規ファイルに限り、変換に失敗した場合は新しいファイルを残さない。

### golem inspect

`golem inspect` は、引数のファイルを四つの形のどれかで標準出力に書く（[golem-cli ADR 0007](golem-cli/adr/0007-inspect-output.md)）。
形は `--as` で選ぶ。

- `--as cst` と `--as ast`：引数のファイルだけを構文解析する。
- `--as ir` と `--as cbor`：作業中のディレクトリをルートとして `golem check --profile dev` と同じく評価し、引数のファイルの文書を出す。

`--as ir` と `--as cbor` の評価の範囲は、引数のファイルがプロジェクトの原稿かどうかで変わる。
原稿なら、その S0 の結果の文書と、評価のすべての diagnostics を出す。
原稿でないファイルは、プロジェクトの文脈（体裁、プラグイン、マニフェスト）で S0 まで評価し、プロジェクトの段階の diagnostics とそのファイルの diagnostics だけを出す。
`manifest.toml` がなければ、組み込みの体裁だけで S0 まで評価する。
これは、LSP がマニフェストから到達しないファイルを扱うのと同じである。

表示の書き方は形ごとに決まっている。
`--as ast` と `--as ir` は、導出した `Show` の文字列を、100 桁に収まらない節を字下げした木に組み直して出す（golem-syntax の `Golem.Syntax.ShowTree`）。
文字列の日本語はそのまま書き、位置は `@開始..終わり` の形で書く。
`--as cbor` は、文書の CBOR のバイト列をそのまま書く。

diagnostics は、ほかのコマンドと同じく人が読む形で標準エラー出力に書き、エラーがあれば終了コード 1 とする。
表示は、diagnostics があっても、作れる限り標準出力に書く。
引数のファイルがないか通常のファイルでなければ、G03002 とし、何も表示しない。

### golem kinsoku

`golem kinsoku [PATH] [--schema 1|2] [--snapshot-stdin]` は、プロジェクトの解決した組版の設定のうち、禁則の強さ（`kinsoku`）とぶら下げ（`hanging-punctuation`）を JSON で出す（[root ADR 0417](adr/0417-print-resolved-kinsoku-settings.md)）。
エディタが、`style.toml` を自分で読まずに、Golem が解決した値を折り返しに使うためのコマンドである。
出力はいつも JSON で、`--format` は持たない。

プロジェクトの根は、`PATH` から親へたどって探す。
`PATH` はプロジェクトのフォルダか、その中のファイルであり、省くと今のフォルダになる。
`PATH` を絶対パスにし、字面の上で `.` と末尾の区切りを除き、`..` をその前の名前と打ち消した後、それがフォルダならそこから、そうでなければ存在する最も近い親のフォルダから探し始める。
そのため、まだ保存していないファイルのパスも渡せる。
始めのフォルダから親へたどり、最初に `manifest.toml` を持つフォルダを根とする。
この探し方は LSP がワークスペースの根を探すのと同じで、golem-project の `findProjectRoot` が持つ。
ほかのコマンドは、今のフォルダを根とし、親へたどらない。

根が見つかったら、根の `style.toml` だけを読み、`loadStyle` で解決する。
マニフェストの中身と原稿は読まない。
そのため、章のファイルが無いことやマニフェストの誤りは、結果を変えない。
`style.toml` が無いときは既定値とし、G03023 の notice は書かない。

標準出力には、次の形の JSON を一行で書き、末尾に改行を一つ置く。
キーの順は `schema`、`project`、`composition` である。

```json
{"schema":1,"project":"/path/to/project","composition":{"kinsoku":"strict","hangingPunctuation":false}}
```

各キーの値は次のとおりである。

- `schema`：出力の形の版で、`--schema` を省いたときは 1 である。キーを足すときは上げず、キーを除くか意味を変えるときに上げる。
- `project`：根の絶対パスである。シンボリックリンクは解かず、末尾に区切りを付けない。根が見つからないときは `null` とし、`composition` を既定値にする。
- `composition.kinsoku`：`"strict"` か `"loose"` である。既定は `"strict"` である。
- `composition.hangingPunctuation`：ぶら下げるかどうかの真偽である。既定は偽である。

`composition` の値は、`style.toml` に書いた値か、省いたときの既定値であり、どちらなのかは区別しない。
値を書いたときの終了コードは 0 である。

`--schema 2` は、名前付きの禁則の集合と、本と段落スタイルごとの選択と、選択から解決した追加と除去を加えた版 2 の JSON を出す（[root ADR 0675](adr/0675-custom-kinsoku.md)、[root ADR 0707](adr/0707-fix-the-kinsoku-snapshot-contract.md)）。
`--schema` を省くか `--schema 1` とすると、上の版 1 のままである。
版 2 のキーの順は `schema`、`revision`、`project`、`composition`（`kinsoku`、`hangingPunctuation`、`kinsokuSet`、`effective`）、`sets`、`paragraphs`（`choice`、`effective`）である。
同じ入力からは常に同じバイト列を出力する。

```json
{"schema":2,"revision":null,"project":"/path/to/project","composition":{"kinsoku":"strict","hangingPunctuation":false,"kinsokuSet":{"kind":"named","name":"book"},"effective":{"start-add":["★"],"start-remove":["ー"],"end-add":["※"],"end-remove":[]}},"sets":{"book":{"start-add":["★"],"start-remove":["ー"],"end-add":["※"],"end-remove":[]}},"paragraphs":{"body":{"choice":{"kind":"inherit"},"effective":{"start-add":["★"],"start-remove":["ー"],"end-add":["※"],"end-remove":[]}}}}
```

- `revision`：`--snapshot-stdin` で読んだ版の番号であり、無いときは `null` である。
- `composition.kinsokuSet`：本の選択である。書かないときは `{"kind":"inherit"}`、`"none"` は `{"kind":"none"}`、名前は `{"kind":"named","name":<名前>}` であり、ほかのキーは持たない。段落の `choice` も同じ形で表す。
- `composition.effective`：本の選択から解決した集合である。選択が無いか `none` なら、四つの配列がどれも空である。
- `sets`：定義した集合を、名前の UTF-8 の順に並べる。
- `paragraphs`：組み込みのものを含む段落スタイルを名前の UTF-8 の順に並べ、`based-on` を継承した後の選択（`choice`）と、解決した集合（`effective`）を持つ。

集合の四つの配列は、重複を除き、UTF-8 の順に並べる。

`--snapshot-stdin` は、エディタがまだ保存していないファイルを標準入力から読み、ディスクのファイルの代わりに使う（[root ADR 0675](adr/0675-custom-kinsoku.md)、[root ADR 0707](adr/0707-fix-the-kinsoku-snapshot-contract.md)）。
版 2 とだけ使え、`--schema 2` の無いときは使い方の誤りとして理由を標準エラー出力に一行で書き、標準出力には何も書かず、終了コード 2 で終える。
標準入力は UTF-8 の JSON のオブジェクトで、版を表す 0 以上の整数 `revision` と、プロジェクトからの相対パスから全文への表 `files` を持つ。

```json
{"revision":7,"files":{"style.toml":"[composition]\nkinsoku-set = \"book\"\n","chapters/01.gm":"本文。\n"}}
```

`files` のパスは、字面の上で `.` と `..` を打ち消してから比べる。
絶対パス、プロジェクトの外に出るパス、打ち消した後に同じになるパスの重なりは拒む。
表にあるファイルは表の全文を使い、表に無いファイルだけをディスクから読む。
JSON として読めないか形が違う入力と拒んだパスは、diagnostic のコードを付けない理由を標準エラー出力に一行で書き、標準出力には何も書かず、終了コード 1 で終える。
出力の `revision` は、入力の `revision` をそのまま返す。

`style.toml` の誤りは、値を出さずに終わらせる。
`loadStyle` が誤りを返したとき（TOML として読めない、`kinsoku = "medium"` など）は、diagnostics を human の形で標準エラー出力に書き、標準出力には何も書かず、終了コード 1 で終える。
notice（G03100 など）だけのときは、それを標準エラー出力に書き、JSON を書いて終了コード 0 とする。
diagnostic のファイルのパスは、今のフォルダが根とは限らないので、`style.toml` の絶対パスとする。
引数が二つ以上あるなどの使い方の誤りは、終了コード 2 とする。

### golem aleph

`golem aleph` は、Aleph 連携用の検査と補助情報を標準出力に一行の JSON で出力するサブコマンド群である（[root ADR 0736](adr/0736-cli-expose-regex-matches-and-anchor.md)）。

`golem aleph regex-matches [PROJECT] [--snapshot-stdin]` は、`PROJECT`（省略時は `.`）を `Dev` プロファイルで評価し、`regexMatchesV1` の照合結果を JSON で出力する。
`--snapshot-stdin` を指定すると、`golem build --snapshot-stdin` と同じ形式の JSON を標準入力から読み、ディスク上のファイルを書き換えずに未保存の原稿と設定（`style.toml` を含む）を `inputs` と評価結果の両方へ反映する。
出力 JSON は `version`（`1`）、`input_sha256`、`diagnostics`（`--format json` と同じ構造で `line` と `column` は 1 始まり）、および `candidates`（`rule`、`paragraph`、`spans`、`styled`、`boxed`、`width_em`、`reason`、`conflict`）を持つ。
入力の読み込み、スナップショットの解析、または評価で回復不能なエラーが生じたときは終了コード `1`、CLI 引数の誤りは終了コード `2` で標準エラー出力へ書く。

`golem aleph anchor encode --start BYTES --end BYTES [FILE]` と `golem aleph anchor resolve --path JSON [FILE]` は、原稿の CST アンカーを計算または解決する（[root ADR 0663](adr/0663-layout-source-map.md)、[root ADR 0736](adr/0736-cli-expose-regex-matches-and-anchor.md)）。
`FILE` を省略するか `-` を指定したときは標準入力から UTF-8 の原稿バイト列を読む。
`AnchorStep` は `{"kind": <文字列>, "index": <0 始まりの整数>}`、`start_pos` と `end_pos` は `offsetToUtf16LineCol` に準拠した 0 始まりの `{"line": <整数>, "utf16_col": <整数>}` とする。
`encode` は `anchorV1` で `[start, end)` のアンカーを計算し、`sha256`、`path`、ノード内相対範囲 `start`/`end`、および `start_pos`/`end_pos` を出力する（範囲不正、不正 UTF-8、`checkText` 失敗、ファイル不在は終了コード `1`、引数形式不正は `2`）。
`resolve` は `--path` の `AnchorStep` 配列を `resolveAnchorV1` で解決し、見つかれば `{"found":true,"start":<整数>,"end":<整数>,"start_pos":...,"end_pos":...}`、原稿が有効で経路が見つからなければ `{"found":false}` を終了コード `0` で出力する（`--path` 不正は終了コード `2`、ファイル不在、不正 UTF-8、`checkText` 失敗は `1`）。

### golem explain

`golem explain` は、diagnostic のコードの説明を表示する（[golem-cli ADR 0005](golem-cli/adr/0005-explain-diagnostic-codes.md)、[golem-cli ADR 0009](golem-cli/adr/0009-explain-several-codes.md)、[docs/adr/0151](adr/0151-explain-uses-plugin-code-rule.md)、[docs/adr/0164](adr/0164-explain-dedup-and-plugin-code-messages.md)、[root ADR 0752](adr/0752-explain-emet-diagnostic-codes.md)）。
コードを省くと、すべてのコードと題を一行ずつ表示する。
複数のコードを渡すと、節をコマンドラインの順に、空行一つで区切って標準出力に書く。

`/` をちょうど一つ含み、先頭が大文字小文字を問わず `emet/` で始まる引数は、`tett23/emet` の組込 diagnostic の説明として扱う（[root ADR 0752](adr/0752-explain-emet-diagnostic-codes.md)）。
`emet/` の後のコードも大文字小文字を区別せず、成功時は標準出力に `## emet/<正規化コード>` の見出しに続けて `tett23/emet` が返した説明本文を出す。
未知のコードは `未知の Emet 診断のコードです: <引数>`、形が不正なコード（`emet/` の直後が空の場合を含む）は `Emet の診断のコードの形が不正です: <引数>`、実行時エラーはそのエラー内容を標準エラー出力に書き、終了コードを 2 とする。
`/` を二つ以上含む引数（`emet/a/b` など）と、`emet/` で始まらない `/` 付き引数は、従来どおりプラグインのコードの規則で判定する。

同じコードを繰り返し渡したときは、最初のものだけを扱う。
同じとみなすのは、Golem のコードと `emet/` で始まり `/` がちょうど一つのコードなら大文字に直して同じになるもの、それ以外のプラグインのコードなら綴りが同じものである。

未知のコードと形の誤りは、使い方の誤りとして扱う。
形の誤りには、4 桁のコード、`emet/` のコードの形の誤り、およびプラグインのコードの形の誤りを含む。
これらは、正しいコードの節を書いた後に、一つずつ一行で標準エラー出力に書く。
使い方の表示は書かず、終了コードを 2 とする。

### 並列の実行

`golem` は、計算機のすべてのプロセッサの上で動く（GHC のランタイムの `-N`）。
並列に進むのは、PDF の次の処理である。

- 段落の組版は、複数の OS のスレッドで同時に進む（[golem-driver ADR 0002](golem-driver/adr/0002-pdf-pipeline.md)）。
  段落と表は、それぞれのスレッドの中で行まで評価してから返す。表は文字列にせずに評価する（[ADR 0299](adr/0299-force-a-composed-table-without-turning-it-into-a-string.md)）。
- ページの描画と、内容のストリームの直列化と圧縮は、ページごとに GHC の spark で並列に進む（[ADR 0252](adr/0252-draw-and-serialise-the-pages-of-the-pdf-in-parallel.md)、[ADR 0256](adr/0256-record-what-the-implementations-of-adr-0251-and-0252-decided.md)）。

並列にしても、出力のバイト列はプロセッサの数によらない（[docs/adr/0002](adr/0002-determinism.md)）。
spark は純粋な値の計算を別の capability に委ねるだけなので、結果は逐次に計算したものと同じである。

ネイティブの実行ファイルは `-threaded` でリンクし、起動時にコマンドから RTS の既定値を選ぶ。
`lsp`、`check`、`--version` は `-N2 -A64m` で起動する。
利用できる論理 CPU が一つと分かる場合は `-N1 -A64m` で起動する。
ほかのコマンドは `-N -A64m` で起動する（[root ADR 0590](adr/0590-select-rts-capabilities-before-cli-startup.md)）。
`-A64m` は、capability ごとの割り当て領域（nursery）を 64 MB にして、世代 0 の GC の回数を減らす（[docs/adr/0249](adr/0249-link-golem-with-a-64-mb-allocation-area.md)）。
GC の設定の変更を許可する `-rtsopts` は付けない。
`+RTS -A4m -RTS` のような指定は、「Most RTS options are disabled」で終了コード 1 になる。

ただし、capability の数だけは変えられる。
環境変数 `GHCRTS=-N<n>` か、コマンド行の `+RTS -N<n> -RTS` で指定する。
変えても、出力のバイト列と diagnostics は変わらない（[docs/adr/0050](adr/0050-run-golem-on-every-processor.md)）。

C のライブラリを呼ぶ FFI の呼び出しのうち、長くかかりうるものは `safe` で呼ぶ（[root ADR 0435](adr/0435-call-long-ffi-functions-safely.md)）。
`unsafe` の呼び出しは終わるまで capability を手放さないので、そのあいだに GC の同期が起きると、ほかのすべての capability が待たされる。
プラグインのコンパイル（`golem_plugin_load`）、フォントを開くこと（`golem_font_open`）、サブセットを作ること（`golem_font_subset`）は `safe` で呼ぶので、そのあいだも LSP の応答や並べて組む段落は止まらない。
`unsafe` で呼んでよいのは、次の三つのどれかに当たる呼び出しだけである。

1. 呼び出しの時間が入力の大きさによらず短く、ロックを待たない呼び出し（値の読み出し、領域の解放など）。
2. 呼び出しの数が多く、`safe` の呼び出しの費用が無視できないので、理由を書いて `unsafe` のまま残す呼び出し（語ごとに呼ぶ `golem_font_shape` など）。
3. capability を手放さないことそのものが目的の呼び出し（golem-test-support のテストの `sleep`）。

`unsafe` の呼び出しは、モジュールのパス、C の関数の名前、理由の番号、理由の文をタブで区切り、`scripts/ci/unsafe-ffi.tsv` に一行ずつ書く。
`scripts/ci/test.sh` は、`modules` の下の Haskell のソースを `scripts/ci/unsafe-io.sh` と同じ近似の字句解析で注釈を除いて読み、`foreign import` の宣言を探す。
呼び出しの規約（`capi` か `ccall`）の次の語が安全さの語で、`safe` でも `unsafe` でもなければ検査を落とす。
`unsafe` の宣言では、その後の引用符の中の文字列の最後の語を C の関数の名前とし、`&` で始まるもの（関数のアドレスを取るだけの import）は数えない。
ソースから得た（モジュールのパス、C の関数の名前）の集合が一覧の行の集合と等しくなければ、足りない行と余る行を一つずつ標準エラー出力に書いて検査を落とす。
一覧の空行と `#` で始まる行は読まない。

### 出版プロファイル

出版プロファイルは、同じレーベルやシリーズの本で判型や体裁を共通にしながら、本ごと、作業ごと、著者ごとに入力を選ぶための TOML のファイルである（[root ADR 0664](adr/0664-publication-profiles.md)）。
`golem build --publication FILE` と `golem preflight --publication FILE` で指定する。
`FILE` は作業ディレクトリからのパスである。
指定しなければ、プロジェクトの `style.toml` と `preflight.toml` をそのまま読む。

ファイルは版 1 の形で、`version`、`[selection]`、`[profiles.<ID>]` の三つのキーだけを持つ。

```toml
version = 1

[selection]
label = "house"
book = "vol1"
role = "proof"
author = "tanaka"

[profiles.house]
kind = "label"
locked = ["trim"]
trim = { width = "128mm", height = "182mm" }
preflight = "profiles/preflight.toml"

[profiles.vol1]
kind = "book"
style = "profiles/vol1-style.toml"
regex = { body = [{ pattern = "(?<=第)[0-9]+(?=章)", style = "bold" }] }

[profiles.proof]
kind = "role"
lint = "profiles/proof-lint.toml"

[profiles.tanaka]
kind = "author"
fonts = { body = { ja = "fonts/body.otf", recipe = "ktav/body.toml", sources = ["src/body.otf"] } }
```

`[selection]` は、`label`、`series`、`book`、`role`、`author` の層ごとに、プロファイルの ID を一つまで選ぶ。
ID は `[a-z][a-z0-9_-]*` に全体が一致する文字列に限る。
選んだ ID のプロファイルが無いもの（未定義の参照）、プロファイルの `kind` が選んだ層と違うもの（種類違い）、同じ ID を二つの層で選んだもの（ID の重複）は、解決の前に G03420 で拒む。
`version` が 1 でないもの、未知のキー、型の違う値、絶対パス、URL、`..` でルートの外に出るパスも G03420 とする。

プロファイルは、`kind`（必須）、`locked`、次の表のキーを持つ。
層はレーベル、シリーズ、書籍、役割、著者の順に読み、後の層が書いたキーは表の単位で前の値を置き換える。
選ばなかった層は飛ばすので、シリーズを選ばなければ書籍はレーベルを、役割を選ばなければ著者は書籍を直に継承する。
役割は執筆、編集、校閲、組版などの作業を表し、著者は原稿ごとの著者向けの設定を表す。
役割と著者の選択は入力を選ぶだけで、操作者の本人性や権限を表さず、Git の作者や赤字の起票者を変えない。

| キー | 値 | 置き換える単位 |
| --- | --- | --- |
| `trim` | `{ width = "…", height = "…" }` | 幅と高さの組 |
| `style` | 体裁のファイルのパス | `style.toml` の全体 |
| `fonts` | 役割ごとのテーブル | フォントの役割ごと |
| `preflight` | プリフライトの設定のファイルのパス | `preflight.toml` の全体 |
| `lint` | 校正の設定のファイルのパス | 設定の全体 |
| `extensions` | パスの配列 | 一覧の全体 |
| `regex` | 段落スタイルの名前ごとの規則の配列 | 段落スタイルごと |

パスはどれもプロジェクトのルートからの相対パスで、無いファイル、リンクでルートの外に出るファイル、TOML として読めない体裁のファイルは G03422 とする。
`style` のファイルは `style.toml` の代わりに読むので、その中のパスも `style.toml` と同じくルートからの相対パスである。
解決は、プロジェクトの `style.toml` を初期値とし、最後に `style` を書いた層のファイルがあればそれに置き換える。
その上に `trim` を `[page]` の `size` として、`fonts` の役割を `[fonts.<役割>]` として、`regex` の規則を `[paragraph-styles.<名前>]` の `regex-styles` として、この順に重ねる。
`fonts` の役割のテーブルのうち、`recipe`（ktav のレシピ）と `sources`（その素材）は固定の記録にだけ使い、残りのキーが `[fonts.<役割>]` の全体になる。
配列の空の指定は明示的な解除で、`regex` の `body = []` は `body` の段落スタイルの規則だけを外し、`extensions = []` は一覧を空にする。
重ねた結果は `style.toml` として、ふだんの `style.toml` と同じ型と相互参照の検査を受ける。
`trim`、`style`、`fonts`、`regex` のどれも書いた層が無ければ、プロジェクトの `style.toml` をそのまま読む。
`preflight` を書いた層があれば、`golem preflight` はそのファイルを規則として読み、無ければ `--rules` を付けないときと同じに読む。
`--publication` と `--rules` を一緒に付けると使い方の誤りで、終了コードは 2 になる。
`golem build` の `--snapshot-stdin` とも一緒に使えない。

`locked` に書いたキーは、後の層で値を変えると G03421 で拒む。
同じ値を書き直すのは変更ではない。
比べるのは、層が書いた値と、解決した後の値の両方である。
解決した後の値は、`style` は選んだ体裁のファイルの全体、`trim` は重ねた後の `[page]` の `size`、`fonts` は重ねた後の `[fonts]` の全体、`regex` は段落スタイルごとの `regex-styles` の全体である。
そのため、`trim` を固定した後に `style` を判型の違うファイルに置き換えるような、間接的な変更も拒む。

`lint` と `extensions` は、今は固定の記録にだけ使う。
Golem は組版の中で校正のツールを動かさず、ktav のカタログも更新しない。
`extensions` の一覧を組版に渡すことと ABI の記録、外部の校正に lint と原稿のハッシュを渡すことは、[ロードマップ](roadmap.md) の「出版プロファイルの残り」に載せている。

解決した入力は、出版プロファイルのファイルと同じディレクトリの `publication.lock.json` に固定する。
`publication.lock.json` は、`version`（1）、`selection`（層ごとの選んだ ID）、`origins`（キーごとに、値を書いた層を `<層>:<ID>` の形で層の順に並べたもの）、`files`（パスとファイルの SHA-256）、`tools`（`golem` の版）、`extensions`（拡張の実行順）を持つ JSON である。
`files` には、解決したリソースのファイル（`style`、`preflight`、`lint`、`extensions`、`fonts` の `recipe`、`sources`、`ja`、`latin`、`ja-license`、`latin-license`）と、初期値として使ったプロジェクトの `style.toml` と `preflight.toml` が載る。
オブジェクトのキーは UTF-8 の順に並べ、配列は意味のある順を保つ。
日付と絶対パスを含めないので、同じ選択と同じファイルなら、プロジェクトをどこに置いても同じバイト列になる。
出版プロファイルの隣またはプロジェクトのルートに `suite.lock.toml`（[root ADR 0665](adr/0665-suite-lock.md)）があるときは、そのロック（版 1、九つの必須ツール、ソースと配布物の SHA-256 形式、`source-only` と `artifacts` の整合）を検査し、違反があれば G03422 で組版を止める。
検査を通ったときは、検査用ロックの SHA-256（最終ロックの `verification-sha256`、無ければ検査用ロックのファイルのバイト列の SHA-256）を `publication.lock.json` の `suiteSha256` に記録する。
`suite.lock.toml` のソースハッシュは、コミットツリーの相対パスを UTF-8 順に並べ、各エントリの 6 桁八進モード、パス、内容それぞれに 64 ビットビッグエンディアンの長さを前置して連結したバイト列の SHA-256 とする。

`publication.lock.json` が無ければ、Golem は解決した入力をそこに書いてから組む。
あれば今の入力と比べ、違えば G03423 で違う行を報告し、組版を始めない。
`publication.lock.json` はそのまま残すので、違いを確かめた後にファイルを消して実行し直すことが、固定し直す明示的な指示になる。
G03420、G03421、G03422 のときも、組版を始めず、`publication.lock.json` を書かない。

フォントを確かめる二つのビルド（「[外部からフォントの使用を確認するビルド](#外部からフォントの使用を確認するビルド)」と「[単体ビルドのフォント許諾](#単体ビルドのフォント許諾)」）も、出版プロファイルを同じに読み、固定した入力との照合をフォントの確認より前に行う（[root ADR 0778](adr/0778-apply-publication-profiles-in-ktav-checked-builds.md)）。
`publication.lock.json` は入力の記録なので、組む前に書いた後でフォントの使用が拒まれても、消さずに残す。

#### 出版 CI イメージの共通実行手順

公式の出版 CI イメージ（[root ADR 0677](adr/0677-publication-ci-image.md)）の共通実行部 `scripts/publication/run.sh`（`docker/publication/Dockerfile` の既定エントリポイント）は、入力ディレクトリ（既定 `/book`）と出力ディレクトリ（既定 `/out`）を受け取り、入力と出力の重なりやシンボリックリンクによる領域外参照を拒否したうえで、一時作業領域に安全な入力だけを複製する。
出版プロファイルの隣または作業領域のルートに `suite.lock.toml` があるときは、各工程の前に `golem suite-lock verify --lock <path>` を実行してロックの妥当性を確かめる。
実行部は、`golem build --publication <file> --target pdf --target epub --format json`、校正（`panini` が導入されている場合）、`golem preflight --publication <file> --format json` を独立した工程として実行し、相対パスのみかつ時刻や一時パスを含まない `report.json`、各工程の JSON、成果物を `/out` に書き出す。
いずれかの工程が失敗または必須出力が欠落した場合でも、得られた diagnostic JSON はすべて `/out` に残し、`publishable` を `false` として非零で終了する。
GitHub Actions 用の書き出しテンプレートは `scripts/publication/publication.yml.tmpl` に置き、すべてのアクションを完全なコミット SHA で固定する。

### golem suite-lock

`golem suite-lock` は、版 1 の `suite.lock.toml`（[root ADR 0665](adr/0665-suite-lock.md)）の算出、確定、検査を担う。
`golem suite-lock tree-hash [--repo DIR] [--commit REF]` は、指定した Git リポジトリとコミットツリーの相対パスを UTF-8 順に並べ、6 桁八進モード、パス、内容のそれぞれに 64 ビットビッグエンディアンの長さを前置して連結した SHA-256 を標準出力に返す。
`golem suite-lock finalize --verification-lock FILE [--artifact TOOL:TARGET=FILE]... [--out FILE]` は、署名前の検査用ロックに指定した配布物の名前と SHA-256、および検査用ロックのファイルのバイト列の SHA-256 を `verification-sha256` として埋め込んだ最終ロックを出力する（[root ADR 0769](adr/0769-hash-verification-lock-file-bytes-in-finalize.md)）。
検査用ロックを書き直したバイト列ではなく、ファイルのバイト列そのもののハッシュなので、空行や改行の形が `golem suite-lock` の書き出しと違う検査用ロックでも、`verify` の照合は通る。
`golem suite-lock verify --lock FILE [--verification-lock FILE] [--artifact TOOL:TARGET=FILE]... [--abi TOOL=ABI]...` は、ロックの形式と必須ツール九件、任意の検査用ロックの `verification-sha256`（`--verification-lock` のファイルのバイト列の SHA-256 と比べる）、配布物の SHA-256、期待するツールの ABI を照合し、不一致があれば非零で終了する。

### golem cover

`golem cover` は、本体表紙またはブックカバーの PDF と加工指示を作る（[root ADR 0697](adr/0697-build-book-covers-and-dust-jackets.md)）。
JSON 設定は、`kind` に `cover` または `jacket` を、`binding` に `left` または `right` を取る。
右綴じでは左から表、背、裏を配置し、左綴じでは順を逆にする。
ブックカバーでは外側に表と裏の袖を配置する。
`widthMm` と `heightMm` は表と裏それぞれの仕上がり寸法を表す。

`bodyPaper` と `outputPaper` には名前と重さを指定する。
重さは `grammageGsm` で坪量を表すか、`kg`、`widthMm`、`heightMm`、`sheets` で斤量と基準となる寸法、枚数を表す。
背を `widthMm` で指定するか、`bodyPages` を二で割って切り上げた枚数に本文用紙の `thicknessMm` を掛けて、`adjustmentMm` を足す。

`trim` は出力用紙の左上からの断裁位置と仕上がり寸法を表す。
`bleedMm` の塗り足しを加えた範囲は出力用紙に収まる必要がある。
`--plan` は設定から求めた寸法を JSON で出す。
`--output` は新しいディレクトリに `cover.pdf` または `jacket.pdf` と `finishing.json` を書く。
PDF のページボックスには用紙、断裁、塗り足しを記録する。
外面のグロス PP またはマット PP は加工指示に記録する。

### golem pdf replace

`golem pdf replace` は、完成した PDF（元の PDF）のページを、ほかの PDF（差し替え用の PDF）のページに替えた新しい PDF を書く（[root ADR 0799](adr/0799-replace-pages-of-finished-pdfs.md)）。
組版が壊れているときにも動くように、`manifest.toml`、原稿、フォントのファイル、レイアウトの処理を読まない。

`--page N=FILE[:M]` は、元の PDF の N ページめを、`FILE` の M ページめに替える。
`:M` を省くと 1 とする。
最後のコロンの後がすべて数字のときだけを M と読むので、ほかのコロンはパスの一部になる。
ページは、ノンブルではなく PDF の何ページめかを 1 から数えて書く。
`--page` は何度でも書けるが、同じ N を二度書くと使い方の誤りになる。

`--output` の `OUT` は新しいファイルとする。
`OUT` の隣に、報告の `<OUT の名前>.replaced.json` を書く。
`--plates` には元の PDF の `plates.json` を渡し、`pdfSha256` だけを新しい PDF の SHA-256 に替えた `plates.json` を `OUT` の隣に書く。
特色のある元の PDF では、`--plates` を必須とする。
色空間の種類や特色の名前を間接参照で書いた特色も数える。
書き出すファイルのどれかがすでにあれば、`OUT` が元の PDF と同じ場合を含めて G08153 で拒み、どのファイルも上書きしない。

#### 残すものと失うもの

ページのオブジェクトの番号は変わらず、しおりとほかのページからのリンクは同じページを指し続ける。
替えないページの内容、リソース、フォント、画像のストリームは、元のバイト列のまま写す。
出力インテントと文書情報は元の PDF のものを使い、XMP のインスタンス ID とトレーラーの二つめの ID だけを新しくする。
XMP の文字の符号化（UTF-8、UTF-16、UTF-32）は変えない。
新しい ID は入力と引数から計算するので、同じ入力と引数からは同じバイト列の PDF ができる。
差し替え用のページの色空間は変えない。
`DeviceRGB` は、`@figure` の取り込みのように sRGB へ替えず、リソースの `DefaultRGB` か出力インテントで決まる色のまま写す。
そのため、出力インテントが CMYK で `DefaultRGB` も無いページの `DeviceRGB` は、元の PDF に同じ違反が無ければ、PDF/X-4 の違反として G08151 で拒む。
PDF の全体を書き直すので、元の PDF のオブジェクトストリームと増分更新は、一つの相互参照表にまとまる。
替えたページの前の内容のように、どこからも参照されなくなったものは残らない。

次のものは失われ、報告に載る。

- 替えたページの注釈。前の文字の位置に付いたリンクが残るのを避けるために消す。差し替え用のページの注釈も写さない。
- 替えたページの `Thumb`、`PieceInfo`、`LastModified`。前の内容についての項目なので消す。
- 文書全体の構造の木。替えたページの内容に対応する要素が無くなるので外す。
- 電子署名の効力。元の PDF のカタログに `Perms` があるか、`AcroForm` の `SigFlags` の 1 ビットめが立っているか、値のある署名フィールドがあれば、拒まずに、電子署名は無効になると報告する。署名のデータは消さない。

#### 拒む条件と警告

次の表の「拒む」に当たれば、何も書かずに終了コード 1 で終わる。

| 対象 | 比べかた | 食い違うとき |
|---|---|---|
| ページのボックス | MediaBox、BleedBox、TrimBox の位置、幅、高さを 0.01pt 以内で、`Rotate` と `UserUnit` を等しいかで、替える前のページと比べる | G08144 で拒む |
| トンボ | レジストレーションの色（`Separation` の `All`）で描く内容の有無を、替える前のページと比べる。替える前のページでは、`PrinterMark` と `TrapNet` の注釈が描くものも含める | G08145 で拒む |
| 出力インテント | ICC プロファイルの SHA-256 を比べる。PDF 2.0 のページが自分の `OutputIntents` を持てば、それを使う | 違えば G08146 で拒む。差し替え用の PDF に無ければ G08147 で警告する |
| フォント | すべて埋め込んであること | G08148 で拒む |
| 特色 | 名前、代替色、濃度の変換が、元の PDF の同じ名前の特色と等しいこと | G08149 で拒む |
| RGB と透明 | 使用の有無を、元の PDF の全ページと比べる | 元に無ければ G08150 で警告する |
| PDF/X-4 | 書く前のバイト列を PDF/X-4 の要件に照らし、元の PDF の結果と比べる | 元に無い違反があれば G08151 で拒む |
| PDF の形 | 読めること、暗号化、レイヤー、写せないフィルターが無いこと | G08152 で拒む |
| ページの番号 | 元の PDF と差し替え用の PDF にあること | G08154 で拒む |
| PDF/A と PDF/UA | 元の PDF の XMP が宣言していないこと | G08155 で拒む |
| `plates.json` | `pdfSha256` が元の PDF の SHA-256 と等しいこと | 違うか、特色があるのに `--plates` が無ければ G08156 で拒む |

`All`、`None`、`Cyan`、`Magenta`、`Yellow`、`Black` は特色に数えない。
`DeviceN` は、元の PDF に同じものがあるか、`Colorants` に書いた特色がどれも元の PDF のものと等しいときに使える。
PDF/X-4 の違反は、ページごとに内容の同じものの件数も比べ、元の PDF より増えれば、元に無い違反とする。
PDF/X-4 の検査で確かめられない箇所は、違反に数えず、元の PDF より増えた分を報告に書く。
同じページで内容の同じ箇所は件数で比べ、元にもあった分は書かない。

#### 報告

標準出力に、替えたページ、差し替え用の PDF の名前と SHA-256、失ったもの、確かめられない箇所の増えた件数と内容、警告、替えたページを指すしおりの題、出力の SHA-256 を書く。
ノンブル、柱、前後のページとの文のつながりは検査できないので、目で確かめるよう書く。
`--format json` では、`<OUT の名前>.replaced.json` と同じ一行の JSON を書く。

| キー | 値 |
|---|---|
| `version` | 1 |
| `base`、`output` | `path` と `sha256` |
| `plates` | 書いた `plates.json` の `path` と `sha256`。書かなければ `null` |
| `pages` | 替えたページの順の配列。項目は `page`、`source`（`path`、`sha256`、`page`）、`annotationsRemoved`、`sourceAnnotationsNotCopied`、`entriesRemoved`、`bookmarks` |
| `structureTreeRemoved` | 構造の木を外したか |
| `signatureInvalidated` | 元の PDF の電子署名が無効になるか |
| `unchecked` | PDF/X-4 の検査で確かめられない箇所のうち、元の PDF より増えた分。`count` は件数、`items` は `page`（ページによらなければ `null`）、`clause`、`requirement`、`detail` の配列 |
| `warnings` | 警告の配列。項目は `code`、`page`、`message` |

終了コードは、書ければ 0、拒めば 1、使い方の誤りは 2 とする。

### golem preflight

`golem preflight` は、印刷所に入稿する前の検査（プリフライト）を行う（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。
`golem build --target pdf` と同じ手順で PDF を組み、ファイルに書かずに、組んだ結果と PDF を検査する。
組み方には、次の決まりがある。

- プロファイルは常に prod で、`--profile` を付けると使い方の誤りになる。
- `manifest.toml` の `[targets.*]` の有無は見ず、常に PDF を組む。
- `--marks` は `golem build` と同じ意味で、入稿する PDF と同じトンボで検査するためにある。
- `--force-print` は、`golem build` と同じエラーを警告に下げて PDF を組み、残りの検査をすべてかける（「[紙面に影響しないエラーを通すビルド](#紙面に影響しないエラーを通すビルド)」の節）。名前付き PDF の `--target` と一緒に書くと使い方の誤りとする。

構文から出力までの段階の誤りは、`golem build` と同じコードで出す。
PDF のページ情報を作れない場合も、読み取れた版面設定と有効な規則から塗り足しの幅を検査する（[Golem ADR 0325](adr/0325-preflight-glyph-severity.md)）。
この場合の要約にはエラー件数と、実行できなかった有効な検査名と理由を載せる。
JSON の診断配列では先頭の診断の `facts` に `error-count`、`skipped-checks`、同じ順の `skipped-reasons` を含める。
逆に、LSP、`golem check`、`golem build` はプリフライトの検査をしない。

ビルドとプリフライトの役割は、止める理由で分かれている。
ビルドは原稿と設定の誤りで止まり、プリフライトは印刷の条件で止まる。
ページ情報があるときは、フォントにない字を `glyph-missing` の重大度で G09002 として報告する。
同じ字の G08100 は PDF ビルドの診断である（[Golem ADR 0081](adr/0081-missing-glyphs-warn-in-build.md)）。
ほかにエラーがなければ、`glyph-missing` が `warning` または `off` の場合は終了コード 0 を返す。

- 行長からはみ出す行は、プリフライトの検査の G09013 のほかに、ビルドの G07105 の警告としても出る（[docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)）。G09013 の重大度だけが、`overfull-lines` の `severity` による。

#### プリフライトの設定

InDesign のプリフライトプロファイルにあたるものを、プリフライトの設定と呼ぶ。
プリフライトの設定は TOML のファイルに書き、`--rules` で指す。
パスは作業ディレクトリからの相対パスか絶対パスで、プロジェクトの外でもよい。
`--rules` を付けなければプロジェクトのルートの `preflight.toml` を読み、それもなければ組み込みの `print` を使う。

設定のファイルの最上位のキーは、次の三種類である。

- `based-on`：`basic`、`print`、`screen`、`none` のどれか。省けば `print`
- `name`：要約に出す名前
- 検査の名前の表

各検査の表は、`severity`（`error`、`warning`、`off`）としきい値のキーを持つ。
書かなかったキーは、`based-on` の設定から引き継ぐ。
notice は設定の値として選べない。
長さは `style.toml` と同じ書き方で、`zw` は使えない。

設定を読めない原因は、TOML の文法違反を G09001、明示したファイルの不在を G09100、UTF-8 の誤りを G09101、既知の値の誤りを G09102、未知のキーを G09103、TOML の定義の衝突を G09104 とする（[Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)）。
既知の値の誤りのうち、範囲の外の整数は G09105、`warning-below` より大きい `error-below` は G09106 とする（[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
負の自然数には G02103 を優先する。
以前 G09001 で報告した設定エラーは、この対応表の原因別のコードへ移る。
設定を読むエラーがあれば PDF を組まず、その設定に依存する検査も成功扱いしない。
設定の読み込みで出る八つのエラーは、プリフライトの設定で重大度を選べない。
CI が設定エラーをすべて止めるには終了コード 1 を使い、原因別の案内をするには対応表のコードを使う。
未知のキーは、`style.toml` と同じく、キーと列挙の値をデータとして書いたスキーマで決める。
値の誤りと未知のキーが同じファイルにあれば、両方を報告する（[docs/adr/0169](adr/0169-lsp-completion-in-style-and-preflight-toml.md)）。
文法の誤りがあっても、終わりを識別できる次の項目から解析を続ける。
複数行の値の終わりが識別できない範囲は未検査と示し、そこから別のエラーを推測しない。

組み込みの設定は、次の四つである。

- `basic`：InDesign の `[基本]` にあたり、ビルドを止めない項目だけを検査する。
- `print`：しきい値は、日本の印刷所の入稿の案内でよく見る値から選んだもので、特定の規格の値ではない。
- `screen`：`basic` の検査から PDF/X-4 の検査を外し、画面向けの本に使う（[ADR 0327](adr/0327-screen-preflight-and-template.md)）。
- `none`：すべての検査を `off` にした設定で、一から設定を書くときの基にする。

`basic` と `print` の検査と重大度は、次の表のとおりである。

| 検査 | コード | `basic` | `print` |
| --- | --- | --- | --- |
| `glyph-missing`（グリフのない文字） | G09002 | error | error |
| `font-formats`（許さない形式のフォント） | G09003 | off | off |
| `type-size`（小さすぎる文字） | G09004 | off | warning（5pt 未満、二版以上の色だけ） |
| `image-resolution`（実効の解像度の不足） | G09006 | なし | カラーとグレーは 150ppi 未満がエラー、300ppi 未満が警告。二値は 600ppi と 1200ppi |
| `image-resolution-max`（実効の解像度の過剰） | G09007 | off | off |
| `image-color-space`（許さない色空間の図版） | G09008 | off | warning（`cmyk` と `gray` を許す） |
| `image-icc`（出力インテントと違うプロファイル） | G09009 | off | warning |
| `bleed-size`（塗り足しの幅の不足） | G09010 | off | error（3mm 以上） |
| `bleed-trim-hazard`（断裁の危険域の図版） | G09011 | off | error（3mm） |
| `live-area`（断裁の危険域の文字と線） | G09012 | off | warning（3mm） |
| `overfull-lines`（行長からはみ出す行） | G09013 | warning | warning |
| `pdf-x`（PDF/X-4 の要件） | G09014 | error | error |
| `ink-coverage`（総インキ量） | G09015 | off | warning（350%） |
| `page-count`（ページ数） | G09016 | off | off |
| `blank-pages`（空白のページ） | G09017 | off | off |
| `stroke-weight`（細すぎる線） | G09018 | off | warning（0.1mm 未満） |
| `font-embedding`（埋め込んでいないフォント） | G09019 | error | error |
| `font-tables`（壊れたフォントの表） | G09112 | warning | error |
| `font-subset`（埋め込みフォントの対応） | G09113 | warning | error |
| `font-metrics`（フォントの寸法の照合） | G09114 | warning | error |
| `spot-colors`（特色の色空間） | G09020 | off | error |
| `cmy-plates`（C、M、Y の版に出る色） | G09021 | off | off |
| `page-image-color-space`（許さない色空間のページの画像） | G09107 | off | warning（`cmyk` と `gray` を許す） |
| `page-rgb-paint`（ページの RGB の塗りと線） | G09108 | off | warning |
| `transparency`（透明） | G09109 | off | off |
| `redlines`（未解決の赤字と反映を確認できない提案） | G09115、G09116 | warning | error |

#### フォントの表の検査

`font-tables` の検査は、PDF に埋め込んだフォントの元のファイルを読み、表の一覧と表どうしの数が食い違うフォントを G09112 で報告する（[root ADR 0676](adr/0676-font-integrity-preflight.md)）。
重大度の既定は `print` で error、`basic` と `screen` で warning、`none` で off である。
off のときはフォントのファイルを読まない。
検査はフォントのバイト列だけを読み、システムのフォントを探さず、外部のコマンドも走らせない。

表の一覧では、同じタグの表、ファイルの外に出る表、互いに重なる表、チェックサムの違う表を報告する。
`head` のチェックサムは、`checkSumAdjustment` を 0 として求める。
コレクションは最初のフェイスを読み、フェイスどうしで共有する表を重複としない。
表どうしの数では、`head`、`maxp`、`cmap`、`hhea`、`hmtx` が揃っているか、`unitsPerEm` が 16 から 16384 にあるか、`indexToLocFormat` が 0 か 1 かを確かめる。
`hhea` の長いメトリクスの個数は 1 からグリフの数までで、`hmtx` はその個数と残るサイドベアリングを収める長さを持たなければならない。
`vhea` と `vmtx` は対で置き、同じ規則で照合する。
`cmap` の形式 4 と 12 の部分表は、グリフの数より小さいグリフ番号にだけ対応づけなければならない。
TrueType の輪郭では、`loca` の項目の数、位置が減らないこと、最後の位置が `glyf` に収まること、複合グリフの部品がフォントにあり循環しないことを確かめる。
ビットマップだけのフォントには `glyf` を求めない。

同じ内容のフォントは、パスが違っても一度だけ検査する。
報告は、`style.toml` に書いたフォントの順に、表と原因ごとに一つ出す。
フォントのファイルを読めなければ、違反ではなく未検査として出す。
組版が止まって PDF を作れないときは、検査を `skipped-checks` に載せる。
埋め込み自体の欠落は G09019 が報告し、PDF/X-4 の検査の判定は変えない。
検査の有無で PDF のバイト列は変わらない。

`font-subset`（G09113）と `font-metrics`（G09114）の検査も同じく `print` で error、`basic` と `screen` で warning、`none` で off である（[root ADR 0676](adr/0676-font-integrity-preflight.md)）。
`font-subset` は最終 PDF のページと Form XObject から使用コードを集め、`FontFile2`（TrueType サブセットの `head`、`hhea`、`hmtx`、`maxp`、`loca`、`glyf`）と `FontFile3`（裸の CFF の `CIDFontType0C`）、`CIDToGIDMap`、および `ToUnicode` CMap（`ActualText` が代表する範囲を除く）を照合する。
CID キーの CFF では、使用 CID を charset で GID に引き、その GID で CharStrings の範囲と FDSelect を調べる。
charset に無い使用 CID は、CID ごとに違反として報告する。
charset のオフセットが無いか 0 から 2 の定義済みの charset のとき、および charset が短すぎるときや読めないときは、使用 CID をそのまま GID として調べる（[root ADR 0767](adr/0767-map-cff-cids-through-charset-in-preflight.md)）。
`font-metrics` は組版時の期待寸法と PDF の `W`、`DW`、`W2`、`DW2` を丸め後に照合し、合成フォントや外字で元の根拠がない場合は合成前との比較だけを未検査として報告する。

#### 赤字の検査

`redlines` の検査は、プロジェクトの `.golem/redlines/` にある赤字のチケットを読み、未解決の赤字と、反映を確認できない提案が残る入稿を止める（[root ADR 0678](adr/0678-redline-preflight.md)）。
チケットは [Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md) の版 1 の JSON で、Aleph が書く。
重大度の既定は `print` で error、`basic` と `screen` で warning、`none` で off である。
off のときはチケットを読まない。
PDF とページ情報を作れないときも、読めるチケットを検査する。
`golem build` は、どのターゲットでもチケットを読まないので、赤字だけを変えても PDF と EPUB のバイト列は変わらない。
チケットを読むのは、ゲラに赤字を載せる `golem build --galley --show-redlines` だけである（[欄外の赤字](#欄外の赤字)）。

検査の対象は本全体で、表示中の章、担当者、ゲラに出した範囲に限らない。
`.golem/redlines/` が無い本は赤字なしとする。
`.golem/redlines/` 自体がリンクかディレクトリでないとき、一覧を読めないとき、一覧にリンク、ディレクトリ、拡張子が `.json` でないファイル、読めないファイルがあるときは、それぞれを G09116 にし、空とはみなさない。
チケットはパスの UTF-8 の順に検査するので、ファイルを書いた順や列挙の順で diagnostics は変わらない。
Git の履歴、システム時計、ログイン名、ファイルの更新日時は読まない。
PDF を組む前に一覧と内容を読み、検査の後にもう一度読んで、変わっていれば G09116 を一つ出す。
プリフライトには結果のキャッシュが無いので、チケットを毎回読み直す（[root ADR 0711](adr/0711-read-redline-events-in-the-shape-golem-implements.md)）。

チケットは次の順で検査する。

1. JSON のオブジェクトで、`version` が 1、`redline_id` が `rl-` と小文字の UUIDv7 で、ファイル名が `<redline_id>.json` であること。
2. 各イベントの `id` が、`id` を除いたイベントの RFC 8785 の形の SHA-256 であること。イベントは `redline_id`、`type`、`actor`、`at`、`parents`、`change` を持つ。
3. 起票（`create`）がちょうど一つで親を持たず、統合（`merge`）は二つ以上の親を昇順で持ち、ほかのイベントは親を一つ持ち、親がすべてあり、履歴が循環しないこと。
4. 親を先に、同時に選べるものは ID の順にイベントを再生する。親を持たれないイベント（先端）が複数あり、返信の欄のほかで再生結果が食い違えば、両枝を取り込んだ統合が無いので競合とする。返信は両方の枝のものを残す。
5. `target_file`、`anchor`、`author`、`created_at`、`kind`、`intent`、`assignee`、`status`、`thread`、`suggestion_text` の欄が、再生結果と一致すること。status を書き換えただけのチケットは、ここで止まる。

再生でイベントの種別ごとに変える欄は、次のとおりである。

| 種別 | 変える欄 |
| --- | --- |
| `create` | すべて（`change` が初期の状態） |
| `revise` | `suggestion_text` |
| `respond` | `thread` に `change.reply` を足す |
| `assign` | `assignee` |
| `apply` | `status` を accepted、`anchor` を `change.new` |
| `resolve` | `status` を accepted |
| `reject` | `status` を rejected |
| `reopen` | `status` を open、`anchor` を `change.anchor` |
| `shift`、`confirm` | `anchor` を `change.anchor` |
| `merge` | すべて（`change.state`） |

再生した status と kind で、チケットを次のように扱う。

| 状態 | diagnostic |
| --- | --- |
| open（起票したまま、再開したもの） | G09115 |
| rejected | なし |
| accepted のコメントと確認依頼 | なし |
| accepted の修正提案で、反映を確認できたもの | なし |
| accepted の修正提案で、反映を確認できないもの | G09116 |
| 読めないもの、上の検査に通らないもの | G09116 |

修正提案の反映は、最後の `apply` のイベントと、その後の位置の更新と再確認で確かめる。
反映直後の引用（`change.new.exact`）が `suggestion_text` に等しく、最新の `anchor` の `state` が confirmed で、その `sha256` が今の原稿の SHA-256 に、`byte_range` の UTF-8 のバイトが `exact` に一致することを求める。
反映後の引用が変わっていれば、反映より後に、同じ引用の位置と理由と確認した人の ID を持つ `confirm` のイベントを求める。
削除（`suggestion_text` が空）では、さらに `fingerprint` が `prefix`、`exact`、`suffix` の配列の RFC 8785 の形の SHA-256 に等しく、`prefix` と `suffix` が原稿の範囲の前と後に続くことを求める。
同じ原稿への関係のない編集で位置の更新が欠けたときも、採用済みとは推定せず G09116 にする。

diagnostics の事実と、本文や氏名を出さない決まりは、[G09115](diagnostics.md#g09115) と [G09116](diagnostics.md#g09116) に書く。

#### 図版の検査

PDF に置けない図版は、プリフライトの検査では扱わない。
それは G08010 のエラーであり、PDF を作れないので、プリフライトは何も検査しない。
そのため、`image-unplaceable` の検査（G09005）は廃止し、`preflight.toml` に書くと知らないキー（G09103）になる（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[Golem ADR 0321](adr/0321-preflight-rule-error-causes.md)）。

図版の検査は、ページの図版の一覧に対して行う。
一覧には、PNG と JPEG のほか、PDF と SVG の図版と、[Emet の図版](#emet-が返すレイアウト-ir-の図版)（`Layout.Drawing` と `Pdf.Program`）も載る。
図版の形式ごとの扱いは、次の表のとおりである（[golem-pdf ADR 0008](golem-pdf/adr/0008-pdf-figures.md)、[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md)、[root ADR 0794](adr/0794-check-the-inks-and-lines-of-golem-drawn-figures.md)）。

| 検査 | PDF の図版 | SVG の図版 | Emet の図版 |
| --- | --- | --- | --- |
| G09006、G09007 | 検査しない（PNG と JPEG の図版だけを検査し、PDF の図版の中の画像の解像度は検査しない） | 検査しない | 検査しない |
| G09008 | 使う色空間のうち許さないものをすべて並べて一つの diagnostic にする。sRGB に置き換えた DeviceRGB は `rgb` とし、ICCBased は成分の数で `gray`、`rgb`、`cmyk` とする | `rgb` とする | 描画に使う色の色空間のうち許さないものを、`gray`、`rgb`、`cmyk` の順にすべて並べて一つの diagnostic にする |
| G09009 | CMYK の ICCBased のプロファイルが出力インテントと違えば出す | 検査しない | 検査しない |
| G09011 | その矩形で検査する | その矩形で検査する | その矩形で検査する |
| G09015 | 検査しない | 検査しない | 描画に使うスウォッチを検査する |
| G09018 | 検査しない | 検査しない | 描く線を、紙面での太さで検査する |

Emet の図版の検査は、描画に実際に使う色と線だけを読む。
色や線幅を設定しただけで描かなければ、数えない。
[ラベル](#図版のラベル) の `fill` も、字形を持つ字を一つでも描けば、描画に使う色に加える（[root ADR 0808](adr/0808-place-labels-in-emet-drawings.md)）。
文字で描いた絵（「[文字で描いた絵](#文字で描いた絵)」）も、Emet の図版として検査する。
TikZ の図と `@hide` の黒塗りは、ページの内容として描くので、G09008、G09015、G09018 では扱わない。
その色は、G09021 と G09108 が調べる。

Emet の図版の G09008 の色空間は、次のとおり決める。

| 使う色 | 色空間 |
| --- | --- |
| `cmyk` のスウォッチ | `cmyk`（墨だけのスウォッチも同じ） |
| `plates` のスウォッチ | 数えない（特色と加工版は G09020 が受け持つ） |
| `FillColorSpace` か `StrokeColorSpace` で色空間だけを指定した色 | `DeviceGray` は `gray`、`DeviceCMYK` は `cmyk`、`DeviceRGB` と `GolemSRGB` は `rgb` |
| 色も色空間も指定しない `Pdf.Program` の描画 | `rgb` |

G09015 は、図版の塗りと線と、グラデーションのすべての停止点のスウォッチを、文字や背景のスウォッチと同じく C、M、Y、K の和で調べる。
`plates` のスウォッチでは、代替色の和を調べる。
メッセージには、色（CMYK の値と、版ごとの濃度）が等しいスウォッチのうち、名前の順で最初のものを書く。
図版の外で使った等しいスウォッチがあれば、その名前で一つだけ出す。
G09021 のメッセージに書くスウォッチの名前は、図版の外で使ったスウォッチから引く。

G09018 が調べる紙面での太さは、線幅に、グループの変換と図版の配置による縮みを掛けた値である。
縦と横の倍率が違うときは、線の向きによらず、最も細くなる向きの倍率を掛ける。
図版を回しても、ページや段で切っても、太さは変わらない。
diagnostic は図版ごとに一つ、図版の位置に出し、最も細い線の太さを示す。
図版の線は、G09012 では調べない。

図版のラベルの字は、紙面での大きさを G09004 で調べる（[root ADR 0808](adr/0808-place-labels-in-emet-drawings.md)）。
紙面での大きさは、`size` に G09018 の線の太さと同じ倍率を掛けた値とし、数式では添え字を含む字ごとの大きさを使う。
大きさの出どころは「図版の字」とし、図版と色の組ごとに一つにまとめる。

`rotate=true` で回した図版とキャプションの行は、回した後のページの上の矩形で検査する（[golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)）。
回した図版の G09006 と G09007 の実効の解像度は、画素の幅を矩形の高さで、画素の高さを矩形の幅で割った値の小さいほうとする。
実効解像度 1 ppi の PNG または JPEG の配置に対し、しきい値を 0 または 1 ppi にすれば G09006 は出ず、2 ppi にすれば一つ出る。
この境界のコード、重大度、ソース範囲と事実は、ネイティブと wasm32 の共通のテストで照合する（[root ADR 0540](adr/0540-check-image-resolution-boundaries-in-wasm.md)）。

#### diagnostics の書き方

同じ原因の diagnostics は、検査ごとの単位で一つにまとめ、最初のページの位置に出す。
ページは、PDF の何ページ目か（1 から数える）で示す。
メッセージには最初の十ページまでを書き、それより多ければ `ほか <n> ページ` と添える。

長さは mm で、小数点以下 2 桁に、等距離なら偶数の側へ丸めて書く（`0.06mm`。[docs/adr/0103](adr/0103-single-place-for-unit-conversions.md)）。
ただし、G09013 のはみ出しの量だけは、G07105 と同じく、小数点以下 2 桁に切り上げて書く（`0.00mm` とは書かない。[docs/adr/0210](adr/0210-warn-overfull-lines-in-build.md)）。

#### 組んだ結果の写し

検査は、golem-preflight の純粋な関数（`Golem.Preflight.check`）が行う。
検査の対象は、golem-driver の PDF の書き手が作る、組んだ結果の写し（`Golem.Preflight.View`）である。
写しは遅延して作る。
`golem build` は G08100 のために写しの字の一覧だけを評価し、図版、フォントの形式、色など、ほかの部分は `golem preflight` のときだけ作る。

写しの字（`GlyphView`）は、次の四つを持つ（[golem-cli ADR 0008](golem-cli/adr/0008-g0904-by-size-source-and-colour.md)）。

- `gvSizeSource`：文字の大きさを決めた `style.toml` の定義。`size` を書いた定義であり、`based-on` で引き継いだ大きさは引き継ぎ元の定義とする。Emet の図版のラベルでは「図版の字」とする（[root ADR 0808](adr/0808-place-labels-in-emet-drawings.md)）。
- `gvPart`：字の種類（親文字、ルビ、圏点）
- `gvSpan`：原稿の位置。その字を含む原稿のテキストの位置で、テキストを持たない字（見出しの番号、目次の項目、リストの印、柱、ノンブル）はそれを生んだ要素の位置である。
- `gvLineSpan`：字を描いた行のブロックの位置

定義と位置は、行分割の箱（`BoxContent` の `bcSource`）に載せて、見た目（`Look`）とは別に字を描く段階まで運ぶ。
行分割、字形の選択、描画はこれを読まないので、PDF は変わらない。
G09004 はこの定義、字の種類、色でまとめ、G09002 は行のブロックの位置に出す。

#### PDF/X-4 の要件とフォントの埋め込み

G09014 は、`Golem.Pdf.X4.verify` が組版後の PDF オブジェクトで見つけた違反と、検査できなかった箇所を報告する。
検査の範囲は [golem-pdf の仕様](golem-pdf/specifications.md#pdfx-4-の検査) に記す（[golem-pdf ADR 0016](golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md)）。
出力インテントを指定していない本では、設定の不足を G09014 で一つ出す。

違反と未検査には、対応する条項と、判定に使った PDF のオブジェクト番号やページ番号を示す。
JSON は要件の名前を `requirement`、検査の識別子を `rule`、条項を `iso-clause`、判定を `verification`（`violation` または `unchecked`）に出す。
位置があれば `pdf-object` と `pdf-pages` に出す。
規則の台帳の識別子は `ledger-rule` に、未検査の理由（`実行が要る`、`鍵が要る`、`リソースの上限を超えた`、`読めない`、`登録簿の一覧に無い`、`判定の根拠が未確定`）は `unchecked-reason` に出す（[golem-pdf ADR 0017](golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md)、[golem-pdf ADR 0021](golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)）。
表示の語は「未検査」のままである。
規格の規定が矛盾するか欠ける場合に限り、検査の条件を決める時点で Acrobat の実測を参照する（[golem-pdf ADR 0024](golem-pdf/adr/0024-prioritize-pdf-x-4-requirements-before-acrobat.md)）。
実行時に Acrobat は要らない。

フォントの埋め込み違反は G09019 が報告する。
そのため、`font-embedding` を `off` にすると、`pdf-x` を有効にしていても埋め込み違反を報告しない（[root ADR 0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。

#### フォント、特色、C、M、Y の版の検査

G09019 から G09021 は、写しの三つの欄を読む（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
三つとも、`vwX4` と同じく書く前の PDF のオブジェクト（`documentObjects`）から遅延して作るので、`golem build` は計算しない。

| 欄 | 作る関数 | 中身 | 検査 |
| --- | --- | --- | --- |
| `vwUnembeddedFonts` | golem-pdf の `unembeddedFonts` | `FontFile`、`FontFile2`、`FontFile3` のどれも持たないフォントの記述子の `FontName` を、オブジェクトの順に並べる | 出力インテントの指定がなければ、この欄の名前ごとに一つ出す。指定があれば `vwX4` の埋め込み違反を使う |
| `vwSpotColorants` | `spotColorants` | すべてのオブジェクトの `Separation` と `DeviceN` の色材の名前のうち、`All`、`None`、`Cyan`、`Magenta`、`Yellow`、`Black` でないものを、見つけた順に一度ずつ並べる。使われているかは問わない | G09020 は、名前と用途の組を許可されていない色材ごとに一つ出す |
| `vwPaints` | `paintsOf` | ページの内容のストリームの塗りと線を、そのときの色空間と色の成分（ストリームに書かれた文字列のまま）とともに、描く順に並べる | G09021 |

`vwPaints` が数える塗りと線は、演算子 `f`、`f*`、`B`、`B*`、`b`、`b*`、`S`、`s`、`Tj`、`TJ`、`'`、`"`、`sh` による。
ストリームの読み方は次のとおりである。

- ストリームは Flate で展開し、`Golem.Pdf.Import` の字句の読み方で演算子を読む。
- `q` と `Q` は色と描き方を保存して戻し、`cs` と `CS` の後の色はその色空間の初期の色とする。
- `Do` で呼んだ Form XObject の中は、呼んだ側の色を引き継いで読み、`Do` の後は呼んだ側の色に戻す。
- 塗りと線の両方を描く演算子とテキストの描き方は二つの塗りとし、描かないテキストの描き方（`3`、`7`）と画像は塗りとしない。
- `sh` はシェーディングの辞書の色空間で塗る。

G09021 は、ページの内容のストリームの塗りのうち、C、M、Y の版に出る色を、色空間と成分の組ごとに一つ、最初に現れた順に出す。
C、M、Y の版に出る色は、次のとおりである。

- 初めの三つの成分のどれかが 0 でない `DeviceCMYK` と 4 成分の `ICCBased` の色
- `DeviceGray`、1 成分の `ICCBased`、`Separation All` を除くほかの色空間の色（成分によらない）

Form XObject の中の色（PDF、SVG、Emet の図版）と画像は G09008 が受け持つので、G09021 は数えない。

取り込む PDF の図版の特色と、埋め込まないフォントは G08123 で拒む。
`style.toml` で宣言した版は、`preflight.toml` の `[spot-colors]` の `allowed` に同じ `name` と `role` を書いた場合に限り、G09020 の対象から除く。
組み込みの `print` の許可リストは空であるため、案件で照合した版名と用途を指定する。

```toml
[spot-colors]
severity = "error"
allowed = [{ name = "OP Varnish", role = "op-varnish" }]
```

#### 図版の外の色と透明の検査

G09107 から G09109 は、図版の一覧の外にある色と、透明を検査する（[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md)）。
三つとも、G09019 から G09021 と同じく、書く前の PDF のオブジェクトから遅延して作る写しを読む。
`print` の設定では、`color-glyphs = "keep"` の絵文字のカラーグリフのうち、画像で描くものは G09107 の、ベクトルで描くものは G09108 の警告になる。

G09107（`page-image-color-space`）は、ページの内容のストリームが直に描く画像（図版の一覧に無いもの）のうち、`[image-color-space]` の `allowed` に無い色空間のものを出す。
Indexed の画像は、基底の色空間で判定する。
G09008 の Indexed の扱いは変えない。

G09108（`page-rgb-paint`）は、ページの内容のストリームの塗りと線のうち、DeviceRGB、CalRGB、3 成分の ICCBased の色空間のものを出す。
CalRGB は、3 成分の ICCBased として示す。
Form XObject の中（図版）は G09008 が受け持つので、読まない。
G09021 は版に出る色を、G09108 は RGB の色空間を数えるので、同じ塗りで両方が出る。

G09109（`transparency`）は、画像とグラフィックス状態の soft mask、1 より小さい `ca` と `CA`、`Normal` と `Compatible` のほかの描画モードを、図版とページの内容のどちらにあっても出す。

三つとも、色空間か透明の種類ごとに一つ、最初に現れた順に出し、メッセージにページを並べる。
位置は、G09021 と同じく `style.toml` の先頭である。

#### 終了コードと要約

終了コードは、ほかのコマンドと同じく、エラーの diagnostic がなければ 0、あれば 1、使い方の誤りは 2 である。
警告だけなら 0 で、警告でも止めたいときは設定で重大度を `error` にする。

人が読む形式では、PDF を作れたときに、diagnostics の後に要約の一行を標準エラー出力に加える。
`--format json` では要約の行を出さない。

```
プリフライト（設定: preflight.toml、基にした設定: print）: エラー 1、警告 3。PDF/X-4 の適合の判定ではないので、入稿の前に商用のプリフライトでも確かめます。検査した PDF の SHA-256: 3f2a…（64 桁）
```

設定の名前は、`name` があればそれ、なければファイル名、ファイルがなければ `組み込みの print` である。
SHA-256 は検査した PDF のバイト列のもので、`golem build --target pdf --profile prod` に同じ `--marks` を付けて作った PDF と一致する。
`--profile prod` を付けずに作った PDF とは一致しない。
プロファイルが PDF のインスタンス ID の入力に入るからである。

### diagnostics と終了コード

diagnostics は人が読む形で出力し、`--format json` を指定するとプログラムが読む形で出力する。
`--format` を受け付けるのは、`golem build`、`golem check`、`golem lint`、`golem preflight` である。
終了コードは、成功が 0、diagnostic によるエラーが 1、コマンドの使い方の誤りが 2 である。

頼んだ形式を書かずに、終了コード 0 で終わることはない（[root ADR 0620](adr/0620-report-a-requested-target-left-unwritten.md)）。
`golem build` は、組み終えた後に、頼んだ形式ごとに、その形式の出力のディレクトリ（`build/pdf-screen/` など）の下に書いたファイルがあるかを確かめる。
`--font-approval` のビルドでは、`--staging-dir` で指定した作業先の下の同じディレクトリを確かめる。
エラーの diagnostic が一つも無いのに、書いたファイルの無い形式があれば、その形式ごとにエラー G08136 を出し、終了コードは 1 になる。
`pdf` と一緒に頼んだ `pdf-screen` は、`pdf` の書き出しが `build/pdf-screen/` に書いた PDF で数える。
`--check` と、メモリーの中だけで組む `golem preflight` は何も書かないので、G08136 を出さない。

使い方の誤り（未知のオプション、未知のコマンド、列挙にない値、値の欠け）とヘルプは、日本語で表示する（[golem-cli ADR 0004](golem-cli/adr/0004-usage-error-exit-code.md)）。
コマンドに未知のオプションを付けたときは、そのコマンドの使い方を表示する。
`--version` は `golem` 自身のオプションであり、`golem build --version` のようにコマンドに付けると使い方の誤りになる。

### golem help と引数なしの起動

引数なしで `golem` を起動すると、サブコマンド一覧と末尾の `AI Help:` 案内を含むルートの人間向けヘルプを標準出力へ出し、終了コード `0` で終わる（[root ADR 0737](adr/0737-cli-help-human-and-ai-json.md)）。
`golem help [<SUBCOMMAND>...] [--human | --ai]` は、任意の深さのサブコマンドに対して人間向けヘルプ（`--human`、既定）または構造化 JSON ヘルプ（`--ai`）を標準出力へ出し、プロジェクトのディレクトリや `manifest.toml` を要求しない。
`--human` と `--ai` の同時指定や、存在しないサブコマンド名の指定は使い方の誤りとして標準エラー出力へメッセージを出し、終了コード `2` で終わる。
`golem --help`/`-h` および各サブコマンドの `--help`/`-h` は、後方互換として人間向けヘルプを標準出力へ出して終了コード `0` で終わる。

## 配布

`golem` の実行ファイルは GitHub Releases で配布する（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)）。
対象のプラットフォームは次の三つであり、Windows と x86-64 の macOS は対象にしない。

| 名前 | OS とアーキテクチャ | リンク |
|---|---|---|
| `x86_64-linux` | Linux の x86-64 | musl で完全に静的。Alpine Linux の上でビルドする |
| `aarch64-linux` | Linux の aarch64 | musl で完全に静的。Alpine Linux の上でビルドする |
| `aarch64-macos` | macOS 14 以降の arm64 | OS 標準のライブラリだけに動的。アドホックの署名だけを付け、公証はしない |

Linux の実行ファイルは、glibc にリンクしない。
glibc にリンクすると、二つの問題が起きるからである。
一つは、古い glibc の環境で起動できなくなることである。
もう一つは、静的にリンクした glibc の名前解決が、実行時に NSS のモジュールを読もうとすることである。

### バージョン

Golem のバージョンは、`X.Y.Z` か、プレリリースの識別子を付けた `X.Y.Z-<識別子>`（例：`0.1.0-rc1`）で表す。
1.0.0 までは、原稿の記法、CLI、出力の互換性を壊す変更で `Y` を、それ以外の変更で `Z` を上げる。
1.0.0 の後のバージョンの付け方と、1.0.0 から互換を守る範囲は、互換性の文書 [docs/compatibility.md](compatibility.md) にある（[docs/adr/0174](adr/0174-compatibility-promises-for-1-0.md)）。

バージョンの正本は、リポジトリの根の `VERSION` である。
golem-driver の `Golem.Driver.Version` が、コンパイルの時点にこれを埋め込む。
全パッケージの cabal ファイルの `version` は、`VERSION` から識別子を除いた `X.Y.Z` と同じにする。
`scripts/release/check-version.sh` が、この一致と、タグと `VERSION` の一致を検査する。

### 配布物

アーカイブの名前は `golem-<タグ>-<プラットフォーム>.tar.gz` とし、展開すると `golem-<タグ>-<プラットフォーム>/` の一つのディレクトリができる。
中に入るものは、次のとおりである。

- 実行ファイル `golem`
- Golem のライセンス `LICENSE`
- 静的にリンクしたものと同梱したデータのライセンスの文書 `THIRD_PARTY_LICENSES/`
- ビルドの情報 `BUILDINFO`
- エディタ向けの構文の定義 `share/golem/editors/`

`share/golem/editors/` には、`tools/editors/` の `README.md`、`textmate/` の二つの文法、二つの tree-sitter の文法の `grammar.js`、`tree-sitter.json`、`src/`、`queries/` を写す（「エディタ向けの構文の定義」の節、[docs/adr/0170](adr/0170-emet-editor-support.md)）。

リリースには、三つのアーカイブのほかに、次のファイルを添える。

- `SHA256SUMS`
- ビルドの来歴の証明
- リンクした GMP のソースのアーカイブ
- 二つのマニュアルの PDF と HTML（「[マニュアル](#マニュアル)」の節）
- 見本のプラグインの `<名前>.wasm` と、そのライセンスの文書のアーカイブ `golem-plugins-licenses-<タグ>.tar.gz`（「見本のプラグイン」の節）
- 見本の本の PDF と README をまとめた `golem-samples-<タグ>.zip`（「[見本の本の zip](#見本の本の-zip)」の節）

`SHA256SUMS` には、見本のプラグインとそのライセンスの文書のアーカイブと、GMP のソースのアーカイブの SHA-256 も載せる（[ADR 0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。
見本の本の zip の SHA-256 も載せる（[root ADR 0716](adr/0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md)）。
GMP のソースを添えるのは、GMP が LGPL-3.0 であり、三つの実行ファイルのどれにも静的にリンクされるためである。

`THIRD_PARTY_LICENSES/` に入れるものは、固定の一覧ではなく、実行ファイルのリンクマップから決める（[docs/adr/0007](adr/0007-third-party-licenses.md)）。
ビルドのスクリプトは、リンカーにリンクマップを書かせる。
`scripts/release/link-components.sh` は、実行ファイルに入ったアーカイブを一つずつ、ライセンスの文書を持つ構成要素に対応させる。
構成要素は、Haskell のパッケージ、GHC、GMP、wasmtime、sofel、emet、Alpine のパッケージ、compiler-rt である。
sofel と emet に対応させるのは、`third_party/sofel/<向け>/lib/libsofel_capi.a` と `third_party/emet/<向け>/lib/libemet.a` だけである（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。
対応の付かないアーカイブが一つでもあれば、配布物を作らずに止まる。
リンクマップによらず、golem-unicode の注記はいつも `THIRD_PARTY_LICENSES/golem-unicode/` に入れる（[docs/adr/0411](adr/0411-segment-graphemes-and-words-in-haskell.md)）。
注記は、golem-unicode が実装に倣った libgrapheme 3.0.0 の ISC ライセンスと、表の元にした Unicode 17.0.0 のデータの Unicode License である。
`golem new` が書く ICC プロファイルの許諾の文書も、リンクマップによらず `THIRD_PARTY_LICENSES/japan-color-2011-coated/` に入れる（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）。
wasm のアーカイブにはプロファイルがないので、入れない。

構成要素の文書の出どころは、構成要素ごとに決まっている。

- Linux の GHC が RTS に同梱する libffi（`libCffi.a`）は、構成要素 `ghc-libffi` として、`licenses/ghc-libffi/` にコミットした文書を使う。
- Alpine のパッケージの文書は、そのパッケージの `-doc` から取り、入っていないものだけをリポジトリの `licenses/alpine/` に置く。
- sofel の文書は、`scripts/fetch-sofel.sh` が用意したディレクトリから `sofel/` に写す。中身は、sofel のライセンスと第三者の注記、リンクした Rust の標準ライブラリの文書である。
- emet の文書は、`scripts/fetch-emet.sh` が用意したディレクトリから `emet/` と `mimoid/` に写す（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。`emet/` には、emet の `LICENSE`、大文字と小文字の対応の表の元にした Unicode 17.0.0 のデータの `Unicode-LICENSE.txt`、リンクした Rust の標準ライブラリの文書 `rust/` を入れる。`mimoid/` には、emet が含む mimoid の `mimoid-LICENSE` を入れる。
- `libwasmtime.a` に入った Rust のクレート、Rust の標準ライブラリ、compiler-rt の文書は、wasmtime のバージョンごとに `scripts/wasmtime-licenses.sh` で `licenses/wasmtime-v<バージョン>/` に生成してコミットする。

sofel と emet の Rust の標準ライブラリの文書は、配布物を作るときだけ要るので、`GOLEM_SOFEL_LICENSES=1` と `GOLEM_EMET_LICENSES=1` を付けて用意のスクリプトを動かしたときに置く。
二つは違う版の Rust で組み、文書の内容も違うので、それぞれの文書を入れる。
sofel、emet、mimoid の文書が一つでも無ければ、`scripts/release/licenses.sh` は失敗する。
`licenses.sh` は、`THIRD_PARTY_LICENSES/README` に、直下のすべてのディレクトリの項目を書く（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。

wasmtime の文書は、リリースのたびに照合する。
照合するのは、`libwasmtime.a` のシンボルとパニックの位置から取り出したクレートの一覧と、C のオブジェクトの一覧であり、文書に載っていないものがあれば止まる。
リンクマップと照合に使った `nm`、`strings`、`ar` の出力は、配布物に入れず、リリースのワークフローの成果物として残す。

配布物は、ルート証明書を同梱せず、OS の証明書のストアを読む（`SSL_CERT_FILE` と `SSL_CERT_DIR` が優先される）。
ストアが空のときは、HTTPS の取得は接続する前に失敗し、ca-certificates を入れるか `SSL_CERT_FILE` を指定するよう案内する。

配布物でも、同じバージョンの Golem に同じ入力を与えれば、同じ出力が得られる。
一方、同じソースから同じバイト列の実行ファイルが得られること（再現可能なビルド）は、今は求めない（予定は [docs/roadmap.md](roadmap.md) にある）。
その代わりに、`BUILDINFO` にビルドの環境を記録し、来歴の証明でどのワークフローがどのコミットから作ったかを検証できるようにする。
`BUILDINFO` は、リンクした wasmtime、sofel、emet、GMP の版も書く。
`sofel:` と `emet:` の行の値は、用意したディレクトリの `VERSION` の中身で、コミットとソースの SHA-256 を含む（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。

### リリースの手順

`v` で始まるタグのリリースの前には、プレリリースを含め、毎回セキュリティ監査をし、記録を `docs/audits/` に置く（[docs/adr/0035](adr/0035-security-hardening.md)）。
監査で見つかった問題のうち、仕様を変える修正には ADR を書く。

リリースは、`.github/workflows/release.yml` のワークフローが作る。
`v` で始まるタグの push で起動したときは、配布物を作り、検査し、下書きのリリースを作る。
`workflow_dispatch` で起動したときは、配布物を作って検査し、リリースノートを書くところまでを行う。
公開の操作は、どの場合もワークフローでは行わない。

release.yml は、週に一度、月曜の 15:17 UTC にも、`schedule` で `main` の上で動く（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。
配布の手順が壊れたことに、タグを付ける前に気づくためである。
`schedule` の実行では、`version`、`build`、`smoke`、`wasm`、`samples` を、タグの push と同じ手順で走らせる。
`ci` は、同じ検査が `main` への push のたびに走っているので省く。
`notes` は、AI の API を使うので省く。
`determinism` は `ci` の結果を要するので走らず、`release` はタグの push でだけ走る。
失敗したジョブは、ほかの定期の CI と同じく `ci-failure.yml` が issue にする（[root ADR 0706](adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)）。

タグを付ける前には、そのコミットで `workflow_dispatch` の実行が成功したことを確かめる。
`schedule` の実行は出力の決定性を比べないので、代わりにはならない。

配布物のビルドは、CI と同じ用意のスクリプトで wasmtime、sofel、emet を用意する（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。
Linux では、Alpine のコンテナに rustup が無いので、sofel と emet を musl の向けにコンテナの外で作り、コンテナの中のビルドがそれを使う。
`ci.yml` の `build` と `wasm` のジョブが動かす `scripts/fetch-*.sh` の集まりと、リリースの側が動かす集まりが同じであることは、`scripts/ci/test.sh` が確かめる。

リリースの smoke ジョブは、`golem new` でフォントを取得して作った日本語と英語のプロジェクトを、編集せずに `golem build --profile prod --marks japanese` で組み、`golem preflight` にかけて、診断が一つもないことを確かめる（[ADR 0829](adr/0829-give-print-projects-an-output-intent.md)）。

リリースの smoke ジョブは、三つのプラットフォームのアーカイブを展開し、中の `golem` でフォントの外部承認を試す。
Linux では、ランナーのほかに alpine と debian:stable-slim のコンテナでも同じ検査をする（[root ADR 0593](adr/0593-distribute-font-approval-cli.md)）。
検査は `scripts/release/font-approval.sh` が行い、ネットワークを使わない。
`scripts/release/testdata/font-approval/` のプロジェクトに、リポジトリの Source Sans Pro とその OFL を置き、以前の PDF、HTML、EPUB を `build/` に置いてから始める。
`golem build --font-approval --staging-dir DIR --format json` に PDF、HTML、EPUB を指定し、同じプロセスの標準入出力で計画、承認応答、完了通知を交換する（「[外部からフォントの使用を確認するビルド](#外部からフォントの使用を確認するビルド)」の節）。
許可したときは、計画がバージョン 1 で、三つのターゲット、フォントとライセンス文書の SHA-256、PDF への埋め込みと HTML と EPUB への同梱の `use` を挙げること、完了通知が同じ計画 ID で作業先からの相対パスを返し、作業先のファイルと一致することを確かめる。
`approved` が偽の応答、計画の後のフォントの差し替え、別の計画 ID の応答、バージョン 1 以外の応答では、終了コードが 0 以外で、完了通知も作業先のファイルもなく、diagnostics に G08126 があることを確かめる。
許可を含む外部承認のこれら五つの場合のどれでも、`build/` の以前の三形式のバイト列は変わらない。
選択不可のフォントを含む計画は Golem では判定しないので、この検査に含めず、Aleph での受けいれ確認で確かめる。
最後に、`--font-approval` を付けず標準入力を閉じたビルドが、`build/` に三形式を書くことを確かめる。
リリースのジョブは smoke ジョブの成功を条件にするので、どれかのアーカイブがこの検査に落ちると、リリースは作られない。

リリースの前には、CI と同じビルド、テスト、決定性の検査を通す。
そのうえで、三つの配布物が CI のビルドと同じ出力を出すことを確かめる。
最初のプレリリース v0.1.0-rc1 で確かめた結果は、[docs/audits/releases/v0.1.0-rc1.md](audits/releases/v0.1.0-rc1.md) に記録した（[docs/adr/0008](adr/0008-first-release-verification.md)）。

#### wasm の版の配布物

wasm の版の配布物 `golem-<タグ>-wasm32-wasi.tar.gz` は、ジョブ `wasm` が作る（[ADR 0199](adr/0199-pdf-typesetting-as-wasm-reactor.md)）。
ジョブ `wasm` は、CI と同じ手順で組み、x86-64 の Linux の配布物の `golem` と同じ PDF と diagnostics を返すことを確かめてから、配布物を作る。
中身は `golem.wasm`、`LICENSE`、`THIRD_PARTY_LICENSES/`、エクスポートと枠の形を書いた `README` であり、`--sort=name --mtime=@0` で固めた tar を gzip で圧縮する。
配布物の名前は `golem-*.tar.gz` に当たるので、`SHA256SUMS`、来歴の証明、下書きのリリースに、ほかの配布物と同じ規則で入る。

`THIRD_PARTY_LICENSES/` には、次のもののライセンスを入れる。
wasm の GHC の RTS と boot のパッケージ、Hackage のパッケージ、golem-unicode が倣った libgrapheme と Unicode のデータ、sofel、emet、mimoid、hyph-utf8、zlib、wasi-sdk の wasi-libc、libc++、libc++abi、compiler-rt、libffi-wasm、GMP である。

ライセンスの文書の扱いには、wasm の版に固有の決まりがある。

- GHC の仮想のパッケージ `system-cxx-std-lib` は、C++ の標準ライブラリにリンクする設定だけを持ち、コードを持たない。そのライセンスは同梱した libc++ と libc++abi のものなので、`rts` と同じく `haskell/` の下に置かない。`licenses/wasi-sdk/llvm/` に二つの文書がなければ失敗する（[ADR 0240](adr/0240-skip-the-code-less-system-cxx-std-lib-in-the-licenses-of-golem-wasm.md)）。ネイティブの配布物の依存に `system-cxx-std-lib` が入れば、ライセンスの文書のないほかのパッケージと同じく失敗する。
- 上流のコミットを使う cborg には、そのリポジトリとコミットを添える。差分を当てた `skylighting` と `skylighting-core` には、その差分と元のアーカイブの URL を添える（[ADR 0202](adr/0202-packages-that-do-not-build-for-wasm.md)）。
- wasi-sdk の配布物はライセンスの文書を持たないので、上流から取った文書を `licenses/wasi-sdk/` に置く。その `VERSION` が `scripts/fetch-ghc-wasm.sh` の wasi-sdk と一致しなければ失敗する。
- wasm にリンクした GMP の版は、wasm の GHC の `ghc-gmp.h` から読む（`scripts/release/gmp-version.sh` を `GMP_GHC=wasm32-wasi-ghc` で動かす）。そのソースのアーカイブは、ネイティブの配布物の GMP と同じく `scripts/release/fetch-gmp.sh` で取ってリリースに添える。

ジョブ `wasm` は、アーカイブを作った直後に `scripts/release/check-wasm-archive.sh` で中身を確かめる（[ADR 0230](adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)）。
次のどれかに当たれば、ジョブは失敗し、`release` は走らない。

- 最上位のディレクトリに `golem.wasm`、`LICENSE`、`README`、`THIRD_PARTY_LICENSES/` がない。
- `THIRD_PARTY_LICENSES/` に、wasm の GHC と RTS、boot のパッケージ（`base`、`ghc-prim`、`ghc-bignum`、`ghc-internal`）、golem-unicode の注記（libgrapheme と Unicode のデータ）、sofel、emet、mimoid、hyph-utf8、zlib（`zlib-clib`）、wasi-libc、libc++、GMP の文書がない。
- `.sha256` がアーカイブの SHA-256 と違う。

この検査は `workflow_dispatch` でも走るので、タグを打つ前に確かめられる。

#### 見本の本の zip

リリースには、見本の本（「[組版の見本](#組版の見本)」の節）の PDF と README をまとめた `golem-samples-<タグ>.zip` を添える（[root ADR 0716](adr/0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md)）。
zip には原稿、フォント、図版を入れず、golem が組んだ PDF だけを入れる。
公開する本は `[page]` に `bleed = "3mm"` を指定し、日本式のトンボ付きの印刷用 PDF を組めるようにする（[root ADR 0826](adr/0826-add-bleed-for-japanese-marks-in-sample-books.md)）。
README は、本ごとに、そのタグの GitHub の原稿のディレクトリ `https://github.com/tett23/golem/tree/<タグ>/samples/<path>` へリンクする。

zip を作るのは、`scripts/release/sample-books.sh` である。
呼び出しは `sh scripts/release/sample-books.sh [--keep-going] <samples のディレクトリ> <golem> <タグ> <出力のディレクトリ>` で、スクリプトは次の順に動く。

1. `<samples のディレクトリ>` の二つの一覧と、その下で `manifest.toml` を持つディレクトリの集まりを比べる。`books.tsv` に行がなく、`manifest.toml` を持つディレクトリもなければ、添える本がないと標準エラーに書き、終了コード 1 で終わる。食い違いがあれば、そのパスを標準エラーに書き、終了コード 1 で終わる。
2. `<samples のディレクトリ>` の直下のディレクトリにある準備のスクリプト（`*/prepare.sh` と `*/prepare-fonts.sh`）を、パスの順にすべて動かす。一つでも失敗すれば、終了コード 1 で終わる。
3. `books.tsv` の行の順に、見本の本ごとに、そのディレクトリで `<golem> build --target pdf --profile prod` を動かす（[root ADR 0825](adr/0825-build-release-sample-pdfs-with-prod-profile.md)）。
4. 終了コードが 0 でない本と、`build/pdf/` の PDF がちょうど一つでない本を、組めない本として標準エラーに書く。`--keep-going` を渡さないときは、最初の組めない本で zip を作らずに終了コード 1 で終わる。
5. 各本の PDF を、zip の `golem-samples-<タグ>/<名前>.pdf` に入れる。`<名前>` は、`path` の `/` を `-` に替えたものである（`math/category` は `math-category.pdf`）。
6. zip の `golem-samples-<タグ>/README.md` を `books.tsv` から作る。README は、`books.tsv` の行の順に、本ごとに、題、PDF のファイルの名前、内容、確かめられること、原稿へのリンクを書く。
7. 同じ入力から同じバイト列の zip を作る。zip に入れる各ファイルを、モード 644、時刻 1980-01-01 00:00 UTC にし、名前で整列した一覧を `zip -X -D -@` に渡す。zip は、ディレクトリのエントリーと余分な属性を持たない。

手順 1 の食い違いは、次のどれかである（[root ADR 0781](adr/0781-restore-the-release-workflow.md)）。
除く一覧のファイルが無ければ、除くディレクトリは無いものとする。

- `books.tsv` に行があり、`manifest.toml` の無いパス。
- `manifest.toml` を持ち、`books.tsv` に行がなく、除く一覧のどの行のパスとも一致せず、その下にもないパス。
- 除く一覧に行があり、ディレクトリの無いパス。
- 二つの一覧の両方に行のあるパス。

`sh scripts/release/sample-books.sh --check <samples のディレクトリ>` は、手順 1 だけを行う。
準備のスクリプトと golem を動かさず、zip を作らない。
二つの一覧が正しければ、何も出さずに終了コード 0 で終わる。
プルリクエストの CI では、ジョブ `release-scripts` が `samples/` に `--check` を動かす。

スクリプトは、`--check` でなければ、始めに `<出力のディレクトリ>` の前の zip を消す。
そのため、終了コードが 0 でないときに `<出力のディレクトリ>` にある zip は、`--keep-going` で作ったものだけである。

`--keep-going` は、組めない本があっても止まらずに残りの本を組む。
組めない本があれば、組めた本だけで zip を作り、README の末尾に組めなかった本のパスを並べ、終了コード 1 で終わる。
組めなかった本のパスは、環境変数 `GITHUB_STEP_SUMMARY` があれば、そのファイル（ジョブの要約）にも書く。
手順 1 の一覧の食い違いでは、`--keep-going` でも zip を作らない。
組めない本が無ければ、`--keep-going` の有無で zip は同じバイト列である。

release.yml のジョブ `samples` は、`version` と `build` の後に ubuntu-24.04 で走り、x86-64 の Linux の配布物を展開して、その `golem` で `--keep-going` を付けずにこのスクリプトを動かし、zip を成果物に上げる。
`samples` はタグの push でも `workflow_dispatch` でも `schedule` でも走るので、タグを打つ前に見本の本が組めることを確かめられる。
ジョブ `release` は、`samples` が成功したときだけ走り、zip を `dist/` に下ろして `SHA256SUMS` に載せ、下書きのリリースに添える。

見本の本が組めなくなったことをリリースの前に知るため、ワークフロー `.github/workflows/samples-nightly.yml`（名前は `Samples nightly`）が、見本の本を毎晩組む。
起動は、毎日一回の `schedule` と、手で始める `workflow_dispatch` で、プルリクエストでは走らない。
`schedule` の起動では、前に成功した実行から main が変わっていなければ組まない（`scripts/ci/race-needed.sh`、[root ADR 0075](adr/0075-race-search-repetitions.md)）。
組む `golem` は、`browser.yml` と同じく、main の最後に成功した `ci.yml` の成果物 `golem-linux-x86_64` である（[root ADR 0234](adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)）。
その `golem` で `sample-books.sh --keep-going` を動かし、`<タグ>` には main のコミットのハッシュを渡すので、README のリンクはそのコミットの原稿のディレクトリを指す。
できた zip は、ジョブが失敗しても、リリースと同じ形式のままこのワークフローの成果物に上げる。
組めない本があって失敗したジョブは、ほかの夜間のワークフローと同じく `ci-failure.yml` が `ci-failure` の issue にし、issue からたどれる実行の要約に組めなかった本のパスが出る（[root ADR 0706](adr/0706-report-scheduled-ci-failures-and-budgets-in-issues.md)）。

同じワークフローのジョブ `rip-inputs` は、見本の RIP 入力が Shem の `shem rip` に受け付けられることを、`books` と同じ日に確かめる（[root ADR 0771](adr/0771-keep-sample-rip-inputs-accepted-by-shem-rip.md)）。
RIP 入力は、`samples/` の下で `plates.json` と `job.json` を持つディレクトリの、ただ一つの PDF である。
`scripts/samples/rip-inputs.sh` は、各 RIP 入力を同じディレクトリの `plates.json` と `job.json` で `shem rip` に通し、拒まれた入力のパスと `shem` の標準エラー出力を出す。
拒まれた入力が一つでもあるか、PDF が無いか二つ以上あるディレクトリがあれば、スクリプトは終了コード 1 で終わり、ジョブが失敗する。
使う `shem` は環境変数 `SHEM` で渡し、渡さなければ PATH の `shem` を使う。
ジョブは、RIP 入力の PDF/X-4 の文書の識別を検査する最初の版である Shem `v0.1.0-rc13` の x86-64 の Linux の配布物を、SHA-256 で確かめて取る。
この版は、見た目の回帰テストの Shem（`scripts/visual/fetch-shem.sh`）とは別に固定する。
ジョブの時間の上限は 120 分である。

同じジョブは、`golem pdf replace` で差し替えた PDF も Shem で確かめる（[root ADR 0799](adr/0799-replace-pages-of-finished-pdfs.md)）。
`scripts/samples/pdf-replace.sh` は、`samples/surface-study/body-rip` の PDF の 2 ページめを同じページに替え、`shem diff` が全ページで違いを出さないことを確かめる。
次に、2 ページめを 1 ページめに替え、`golem` が書いた `plates.json` で `shem rip` が通ることを確かめる。
使う `golem` は、`books` と同じく、main で最後に成功した `ci.yml` のものである。

同じジョブは、`--force-print G08134` で書いた PDF も、同じ `golem` と Shem で確かめる（[root ADR 0798](adr/0798-write-pdfs-stopped-only-by-golems-own-checks.md)）。
`scripts/samples/force-print.sh` は、欧文フォントの unitsPerEm を 1536 にした二ページの本を作り、`--force-print` を付けないと PDF ができず、付けると PDF と `forced-print.json` ができることを確かめる。
次に、その PDF を `shem separate` が全ページで分版し、警告を一つも出さないことを確かめる。
`shem separate` は Shem `v0.1.0-rc13` に無いので、この確かめだけは、Shem の main の固定したコミットをジョブの中でビルドして使う。

同じジョブは、書き出せた PDF の控えも、同じ `golem` と Shem で確かめる（[root ADR 0800](adr/0800-keep-the-last-good-pdfs-outside-build.md)）。
`scripts/samples/kept-pdf.sh` は、特色のある一ページの本を dev で組み、原稿に誤りを入れて prod で組んで、`build/pdf` が無くなり、画面に出た控えの PDF が dev で組んだものと等しいことを確かめる。
次に、その控えの PDF と `plates.json` で `shem rip` が通ることを確かめる。

`scripts/samples/sheet-pdf.sh` は、本を `golem build --source-map` で組み、`golem lsp` の `golem/sheetPdf` でシートごとの PDF を作って、`shem render` で描いた各ページが本の全体の同じページと画素まで等しいかを確かめる（[root ADR 0830](adr/0830-build-only-the-open-sheet-in-the-language-server.md)）。
`--measure N` を付けると、一文を変えては一つのシートを組ませることを N 回繰り返し、要求から応答までの秒数と中央値を書く。
時間がかかるので CI では動かさない。

三つの RIP 入力（`samples/surface-study/body-rip/surface-rip.pdf`、`samples/surface-study/cover-rip/surface-cover-rip.pdf`、`samples/monet-catalog/rip/finish-proof/proof.pdf`）は、元の PDF の後ろに、PDF/X-4 の識別を足す増分更新を書き足したものである。
更新は、XMP のメタデータのストリーム、元の Catalog に `/Metadata` を足した Catalog、XMP と同じ値を持つ文書情報、相互参照表、`/Prev` と `/ID` を持つトレーラーであり、元の PDF は更新した PDF の先頭にそのまま残る。
各 RIP 入力のディレクトリの `identify.sh` が、元の PDF の大きさと SHA-256、文書情報に書く値を `scripts/samples/pdfx4-identify.sh` に渡して、更新を書き直す。
`pdfx4-identify.sh` は、先頭のバイト列から更新を書き直すので、同じ値で何度走らせても同じバイト列になる。
先頭のバイト列の SHA-256 が元の PDF のものと違うときと、書き出した PDF の先頭が元の PDF と違うときは、PDF を変えずに失敗する。
書き直した後は、同じディレクトリの `plates.json` の `pdfSha256` を新しい SHA-256 に直す。

PR の CI は、`samples/` の本のうち、論文の 4 冊だけを組む（ジョブ `sample-papers`）。
`books.tsv` に行のあるほかの本を壊したプルリクエストは、遅くとも翌朝の `Samples nightly` の issue で分かり、リリースではジョブ `samples` がリリースを止める。

#### 下書きのリリースの検査

ジョブ `release` は、下書きのリリースを作った後に、その中身を確かめる（[ADR 0230](adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)）。
下書きの `SHA256SUMS` を下ろして、`dist/` のファイルを `sha256sum -c` で照らす。
さらに、`dist/` のアーカイブのそれぞれに `gh attestation verify <ファイル> -R tett23/golem` を走らせる。
タグのコミットが `main` に含まれないときは、リリースを作らない。

#### リリースノート

リリースノートは、AI が英語で書く。
書いたノートが検査（`scripts/release/check-notes.sh`）に通らなければ、変更の一覧をそのままノートにする。
どちらの場合も、人がリリースノートを読んで直してから公開する。

変更の一覧（`scripts/release/notes.sh`）は、`main` の first-parent のマージのコミットからプルリクエストを拾う（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)）。
拾うマージのコミットのメッセージは、次の二つの形である。

- GitHub がマージした `Merge pull request #N from <所有者>/<ブランチ>` の形。本文の 1 行目をプルリクエストの題名とする。
- 手でマージした `Merge pull request #N: <題名>` の形。

変更の一覧には、ADR の二つの見出しが続く（[docs/adr/0246](adr/0246-bound-the-prompt-of-the-release-notes.md)）。

- `## ADRs`：範囲で追加された ADR を並べる。
- `## ADRs whose status changed`：範囲で変更された ADR のうち、ステータスの行（行頭が `ステータス:` か `Status:` の最初の行。[ADR 0387](adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md)）が前のタグとタグで違うものを、`LC_ALL=C sort` のパスの順に並べる。

`## ADRs whose status changed` の各行は、`- [<パス>](https://github.com/tett23/golem/blob/<タグ>/<パス>): <前のステータス> → <タグのステータス>` の形である。
ステータスは、行頭の `ステータス:` か `Status:` の後の文字列から前後の空白を除いたものである。
旧形式の行と新しい形の行は、同じ状態を表していても違う行とみなす。
ステータスの中の相対リンクは、ADR のディレクトリから解いたパスの絶対 URL にする（`scripts/release/absolute-links.sh`、[ADR 0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。
URL が指す版は、そのステータスのタグ（前のステータスは前のタグ、タグのステータスはタグ）の版である。
`#` だけのリンクは ADR 自身のその節を指し、スキームを持つリンクは変えない。

二つの見出しの境界は、次のとおりである。

- 範囲で追加された ADR は、同じ範囲でステータスが変わっても `## ADRs` にだけ並ぶ。
- ステータス以外の行だけが変わった ADR と、改名された ADR は、どちらにも並ばない。
- 前のタグがない最初のリリースでは、`## ADRs whose status changed` は見出しだけになる。

AI に渡すプロンプトは、変更の一覧、プルリクエストの題名と本文、ADR の題名とステータスの行からなる（[docs/adr/0246](adr/0246-bound-the-prompt-of-the-release-notes.md)）。
ADR は、追加されたもの（`# The ADRs added in this release`）と、ステータスの変わったもの（`# The ADRs whose status changed in this release`）に分けて入れる。
どちらも、パス、タグの版への絶対 URL、題名（最初の `# ` の行）、ステータスの行だけを入れ、本文は入れない。
題名とステータスの行の相対リンクは、同じ規則でタグの版への絶対 URL にする（[ADR 0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。

プロンプトの大きさには、二つの上限がある。
プルリクエストの本文は、先頭の 4000 バイトまでを入れる。
切ったときは、UTF-8 の文字の途中で切れた末尾のバイト列を `iconv -c` で落とし、その後に `(cut at 4000 bytes)` の行を足す。
本文が空のプルリクエストは、題名だけを入れる。
プロンプトが 1000000 バイトを超えたときは、`claude -p` を動かさず、変更の一覧をそのままノートにする。
そのときの理由は `the prompt is N bytes, over 1000000` である。
二つの上限は `write-notes.sh` の先頭の変数（`BODY_LIMIT` と `PROMPT_LIMIT`）で決め、環境変数では変えられない。

AI の実行か検査に失敗したとき、またはプロンプトが上限を超えたときは、その理由をジョブの要約とジョブのログの両方に書く。
理由には、`claude -p` が標準出力と標準エラーに書いたものの先頭と、プロンプトのバイト数を含める。
標準出力も含めるのは、`claude -p` が API のエラーを標準出力に書くためである。

#### リリースノートを書くジョブの隔離

リリースノートは、配布物を公開するジョブ `release` とは別のジョブ `notes` で書く（[docs/adr/0044](adr/0044-release-workflow-hardening.md)）。
`notes` の権限は `contents: read` だけであり、OIDC のトークンと来歴の証明の権限を持たない。
`notes` は書いたノートを成果物として上げ、`release` がそれを下ろして下書きのリリースに使う。
`release` は Node も Claude Code も入れない。

`release.yml` の `ci` ジョブは、`ci.yml` を再利用可能なワークフローとして呼ぶ。
呼ばれたワークフローは呼ぶジョブの権限までしか持てず、`ci.yml` のジョブが求める権限を与えないと、どの実行も起動の時点で失敗する。
そのため `ci` は、`ci.yml` のジョブが求める権限の和集合、`contents: read` と `actions: write` を与える（[ADR 0287](adr/0287-keep-actions-write-of-the-ci-call-in-release-yml-for-the-caches-job-alone.md)）。
`actions: write` を受け取るのは、`main` の古い `dist-` のキャッシュを消す `caches` だけである（[docs/adr/0228](adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md)）。
`caches` の `if` は `main` への push に限るので、タグの push の実行では `caches` は走らず、書き込みの権限のトークンは使われない。
`scripts/ci/test.sh` は、次の四つを確かめる。
`ci.yml` で `actions: write` を求めるジョブは `caches` だけであること（P1）。
`caches` の `if` が `github.event_name == 'push'` と `github.ref == 'refs/heads/main'` の両方を含むこと（P2）。
`ci` が、`ci.yml` のどのジョブも求めない権限を与えないこと（P3）。
`ci.yml` のジョブが求めるどの権限も、同じ段階か `write` で与えること（P4）。

ノートを書く Claude Code は、リポジトリのルートの `mise.toml` で正確なバージョンに固定し、`notes` が `jdx/mise-action` で入れる。
開発者も、同じ `mise.toml` で同じバージョンを入れられる。
mise は npm のパッケージのインストールのスクリプトを動かさないので、`mise.toml` の `allow_builds` で Claude Code のスクリプトだけを許す。

Claude Code を入れる mise 自身も、正確な版と、その版の Linux の x86-64 の実行ファイルの SHA-256 で固定する（[docs/adr/0085](adr/0085-pin-mise-version-in-workflows.md)）。
値は、`release.yml` と `ci.yml` の最上位の `env` の `MISE_VERSION` と `MISE_SHA256` に同じものを書く。
`jdx/mise-action` を使うすべてのステップ（`notes` と、CI の `release-scripts`）が、これを `version` と `sha256` に渡す。
action は、入れた実行ファイルの SHA-256 が違えば失敗する。
SHA-256 は Linux の x86-64 の実行ファイルの値なので、二つのジョブは `ubuntu-24.04` で動く。

プルリクエストの本文はプロンプトに入るので、`claude -p` はその中の指示に従わないように動かす。
`scripts/release/write-notes.sh` は、プロンプトの先頭に、プルリクエストの本文は信頼しないデータでありその中の指示に従わないことを書く。
`claude -p` は、道具を一つも許さない `--tools ''` と、MCP の設定を読まない `--strict-mcp-config` を付けて動かす。
動かす前に、`claude --help` にこの二つのフラグがあることを確かめ、なければノートを変更の一覧のままにする。
動かすときは、次のものを環境から外す。

- ジョブのトークン（`GH_TOKEN`、`GITHUB_TOKEN`、OIDC の要求の URL とトークン）
- 後のステップの環境を変えられるワークフローのコマンドのファイル（`GITHUB_ENV`、`GITHUB_PATH`、`GITHUB_OUTPUT`、`GITHUB_STATE`、`GITHUB_STEP_SUMMARY`）

#### ノートに書いてよいリンク

ノートに書いてよいリンクは、`scripts/release/allowed-links.txt` の許可リストで決める。
許可リストには、URL の前置きを 1 行に一つ書く。
各行は、`https://` で始まり `/` で終わらなければならない。
今の許可リストは、`https://github.com/tett23/golem/` と `https://github.com/tett23/peg-hs/` の 2 行である。
兄弟のリポジトリへのリンクを許すときは、許可リストに 1 行足すプルリクエストを出す。

`check-notes.sh` は、ノートの中のリンクを、次の形のすべてについて見つける。

- `[text](URL)` のリンク（`[text](` の後の URL が次の行から始まるものを含む）
- 参照形式のリンク
- 生の URL（`https://` に限らずどのスキームも）
- `<https://…>` の自動リンク
- `www.` で始まる自動リンク
- `<a>` のタグ（`<a` の後の属性が次の行から始まるものを含む）

見つけたリンクが次のどれかに当たれば、検査は失敗する。

- URL が許可リストのどの前置きでも始まらない。
- URL が `http://` で始まる。
- URL が `..` を含む。
- URL が `&` か `\` を含む。
- `href` のない `<a>` のタグがある。

`&` と `\` を拒むのは、Markdown が URL の中の文字参照とエスケープを文字に戻し、`&#46;` や `\.` で `..` を書けるからである。

#### ビルドの道具の取得

Linux の配布物をビルドする `scripts/release/build-linux.sh` は、ghcup のブートストラップのスクリプトを確かめてから動かす。
スクリプトは、ghcup のバージョンに対応するコミットからファイルに下ろし、`build-linux.sh` に書いた SHA-256 と比べる。
ハッシュが違うとき、またはスクリプトが入れる ghcup のバージョンが `build-linux.sh` に書いたものと違うときは止まる。
GHC と cabal は、ghcup が自分のメタデータの SHA-256 で確かめる。

`scripts/fetch-wasmtime.sh` は、取得した wasmtime を記録として `third_party/wasmtime/VERSION` に残す。
`VERSION` には、配布物の名前と SHA-256 を空白で区切って書く。
`VERSION` の名前とハッシュの両方がスクリプトのものと一致するときだけ、取得済みのディレクトリを使い、そうでなければ取り直す。
`fetch-wasmtime.sh --expected` は、期待する `VERSION` の中身を出力する。

Git の `pre-push` のフックは、ビルドがリンクする wasmtime が固定した版と違うとき、push を止める（`scripts/check-local-wasmtime.sh`、[docs/adr/0418](adr/0418-stop-a-push-when-the-local-wasmtime-is-not-the-pinned-one.md)）。
照合は、push するチェックアウトの `fetch-wasmtime.sh --expected` の一行と、ビルドがリンクする wasmtime の `VERSION` の一行を比べる。
ビルドがリンクする wasmtime は、そのチェックアウトの `cabal.project.local` の `extra-lib-dirs` のうち `third_party/wasmtime/lib` で終わる最初のものの親のディレクトリとし、そのような行がなければ、そのチェックアウト自身の `third_party/wasmtime` とする。
二つの一行が違うとき、`VERSION` がないとき、`--expected` が失敗したときは、終了コード 1 で止まり、取り直す手順を標準エラーに書く。
照合は一回の push に一度行い、push する ref がどれもブランチの削除のときは行わない。
照合はネットワークに出ず、ファイルを書かず、飛ばす仕組みを持たない。

## マニュアル

Golem には二つのマニュアルがあり、どちらも Golem 自身で組む（[docs/adr/0022](adr/0022-manual-as-typesetting-sample.md)、[docs/adr/0024](adr/0024-manual-audiences-and-policy.md)）。
原稿は Golem のプロジェクトだけであり、同じ中身を Markdown で書いたものは持たない。

- **manual/**：使い手のマニュアル。読み手は、一般的な組版の知識を持ち InDesign を使える編集者と DTP オペレーターである。A5 判の横組みで、敬体で書く。各節は、その節で説明する機能（ルビ、注、表、相互参照など）を実際に使って組む。
- **manual-dev/**：開発者のマニュアル。第一部「Golem で仕組みを作る」はプラグインの作者、CI で自動の組版を組む人、エディタに LSP をつなぐ人に、第二部「Golem を開発する」は Golem そのものを開発する人に向ける。B5 判の横組みで、常体で書く。仕様書、各モジュールの仕様書、ADR、CONTRIBUTING.md をまとめてリンクし、新しい決定はしない。

マニュアルを Golem 自身で組むのは、二つの理由による。
一つは、配布する PDF をそのまま組版の見本にするためである。
もう一つは、一冊の本の分量の原稿を毎回組むことを、回帰の検査にするためである。

### マニュアルに書くこと

マニュアルの出力は、どちらも PDF と HTML だけとする。
読み手、文体、説明の厚さ、根拠の示し方、規格の一覧、章立て、コードの表示、更新の決まりは、方針の文書 [docs/manual-policy.md](manual-policy.md) に書く。

マニュアルに書くのは、採択して実装を終えた仕様だけである。
[docs/roadmap.md](roadmap.md) に載っている事項（未決事項を含む）と、提案の ADR は書かない。
マニュアルと ADR や仕様書が食い違ったときは、ADR と仕様書に従ってマニュアルを直す。
開発者のマニュアル（`manual-dev/`）が掲載する実行できる例（`manual-dev/examples/ir-cbor/`）は、`@listing` で元のテスト入力から直接取り込み、掲載用のコピーを手で更新しない（[root ADR 0672](adr/0672-versioned-public-examples.md)）。
製品ページの版情報は `scripts/release/product-manifest.sh` で生成し、既存の `commitSeq` より古いジョブによる上書きを拒む。

### マニュアルの体裁と奥付

二つのマニュアルの体裁は、次の点をそろえる。

- 前付けは、番号のない「はじめに」（`@nonumber`、目次に載せる）、目次の順に置く。ノンブルは「はじめに」から通しで振る。
- 索引は、`[index]` の `columns` で二段に組む（[docs/adr/0025](adr/0025-index-columns.md)）。
- コードブロックは組み込みの段落スタイル `code` に背景の色を付けて組み、本文の中のコードは `[code: ...]` で書く。書体の役割 `code` は、欧文が Source Code Pro、和文が Noto Sans JP の Regular である（[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。
- 奥付に、版と、組んだコミットのハッシュを載せる。

奥付の値は、`scripts/manual/build-info.sh PROJECT` が組む前に `PROJECT/common/build-info.gm` に書き、奥付が `@import` で読む。
値は次の三つである。

- `edition`：組むコミットに `v` で始まるタグがあればそのタグ、なければ `VERSION` の内容に「の開発版」を続けた文字列
- `commit`：`git rev-parse HEAD` の 40 桁のハッシュだけ
- `uncommitted`：追跡しているファイルにコミットしていない変更があれば「（コミットしていない変更を含む）」、なければ空の文字列

環境変数 `GOLEM_MANUAL_COMMIT` と `GOLEM_MANUAL_TAG` があれば、`build-info.sh` は git を読まずにその値を使い、`uncommitted` を空の文字列にする。
どちらもなく、ハッシュを読めない場合は、終了コード 1 で終わり、ファイルを書かない。

奥付は、ハッシュだけを本文の中のコードにし、`uncommitted` を本文の文字として続ける（`コミット：[code: [= build.commit]][= build.uncommitted]`）。
注記は和文として字のあいだで改行できるので、コミットの行は版面に収まる（[docs/adr/0178](adr/0178-colophon-commit-line-overflow.md)）。

`build-info.gm` は生成物であり、Git で管理しない。
これがないまま `golem check` や LSP でマニュアルを開くと G03002 になるので、編集する前に一度 `build-info.sh` を実行する。

奥付のハッシュも入力の一部なので、マニュアルの出力は、内容を変えていないコミットでも奥付の分だけ変わる。
それでも、決定性の検査はこの影響を受けない。
決定性の検査は、同じコミットの二つのマシンの一覧どうしを比べ、コミットをまたいで `hashes.txt` と比べるときはマニュアルの行を除くからである。

### マニュアルの組み方とライセンス

`scripts/manual/build.sh [manual|manual-dev]...`（省くと両方）は、プロジェクトごとに次の順に組む。

1. `build-info.sh` を呼ぶ。
2. `scripts/manual/fetch-fonts.sh` でフォントを取得する（あれば検査だけ）。
3. `golem build --target pdf --target html` で組む。

マニュアルは、diagnostic を一つも出さずに組めなければならない。
エラー、警告、notice のどれか一つでも出れば、`build.sh` は失敗とする。
マニフェストに `silence-notices` があれば、組む前に失敗とする。
`--no-notices` は付けない。

二つのマニュアルは、CC0 1.0 で公開する（[ADR 0082](adr/0082-manuals-under-cc0.md)）。
対象は、`manual/` と `manual-dev/` の下で Git が管理するファイル（`fonts/` を除く）と、そこから組んだ PDF と HTML である。
各プロジェクトの `LICENSE` に条文を置く。
`LICENSE` は、1 行目に CC0 1.0 の説明のページの URL、2 行目を空行とし、3 行目から Creative Commons の条文の平文を変えずに置く。
プロジェクトに `LICENSE` がなければ、`build.sh` は組む前に終了コード 1 で失敗とする。

フォントは、SIL Open Font License 1.1 のままであり、奥付にそのことを書く。
書体は、Noto Serif JP、Noto Sans JP の Regular と Bold、Source Serif 4、Source Sans 3 の Bold、Source Code Pro で、どれも SIL Open Font License 1.1 である。
書体はリポジトリに入れない。
`fetch-fonts.sh` が、バージョンを固定した URL から取得し、SHA-256 を検査して各プロジェクトの `fonts/` に置く。

組めたら、`build.sh` は、プロジェクトの `LICENSE` を HTML の出力の `build/html/LICENSE` に写す。
二冊の `manifest.toml` は `[targets.html]` に `fonts = "embed"` を書くので（[ADR 0423](adr/0423-generic-font-families-for-html-and-epub.md)）、HTML の出力はフォントのファイルを `fonts/` にそのまま写す。
フォントのライセンスの文書は、二冊の `style.toml` の `ja-license` と `latin-license` に書き、Golem がフォントの隣の `build/html/fonts/` に写す（「フォントのライセンスの文書」、[root ADR 0433](adr/0433-bundle-font-licenses-with-embedded-fonts.md)）。
`build.sh` は、フォントのライセンスの文書を写さない。
PDF には何も足さない。

### マニュアルの更新の検査

`scripts/manual/check-updated.sh` は、ブランチの分岐点からの変更を次の規則で検査する。

1. docs/markup.md か docs/specifications.md を変えたら、`manual/` か `manual-dev/` の下のどれかのファイルを変えていなければならない。
2. CONTRIBUTING.md か CONTRIBUTING.en.md を変えたら、`manual-dev/` の下のどれかのファイルを変えていなければならない。
3. どちらの規則も、範囲のコミットのどれかのメッセージに `Manual: unchanged` のトレーラーがあれば通す。

各モジュールの仕様書と ADR の変更は検査しない。
このスクリプトを走らせるのは、Git の `pre-push` のフック（`origin/main` からの分岐点で検査する）と、`docs.yml` の `manual` ジョブ（プルリクエストのとき）である。

docs/manual-policy.md は Golem の振る舞いを定めないので、ビルドが読む文書の一覧（`scripts/ci/needs-build.sh`）に入れない。
一方、`manual/` と `manual-dev/` は `docs/` の外にあるので、その変更はビルドを走らせる。

### CI とリリースでのマニュアル

CI の `build` ジョブは、テストの後に `scripts/manual/build.sh` で二つのマニュアルを組み、x86-64 のジョブで成果物 `manual` と `manual-dev` を上げる。
組んだ PDF と HTML のハッシュは `scripts/determinism.sh` の出力に入り、x86-64 と aarch64 で同じバイト列になることを `determinism` ジョブが確かめる。

`scripts/determinism.sh` は、マニュアルのほかの入力では、出力のファイルに加えて、`golem build --format json` の標準出力と標準エラー出力の SHA-256 と終了コードも書く。
その入力には、diagnostics を出して終了コード 1 で終わる `scripts/env-determinism/diagnostics/` を含む。
そのため、二つのアーキテクチャの diagnostics と終了コードも比べることになる。
マニュアルは、diagnostic を一つでも出せば `scripts/manual/build.sh` が失敗にするので、diagnostics の比較の対象にしない（[ADR 0071](adr/0071-determinism-check-compares-diagnostics.md)）。

決定性の検査の入力には、機能を組み合わせた二冊（`examples/driver/complex-vertical` と `complex-horizontal`）と、v1.0.0 向けの二冊（`examples/driver/complex-vertical-multicol` と `complex-mixed-direction`、[root ADR 0747](adr/0747-complex-typesetting-fixtures-for-v1.md)）を四つのターゲットで組んだものも含む（[ADR 0175](adr/0175-complex-typesetting-fixture.md)）。
二冊は、縦組みの一段の本と横組みの二段の本である。
どちらも、ルビ、圏点、注、図版、表、コードブロック、罫線を持つ段落と見出し、目次、索引、参考文献、Emet の関数とフィルタを組み合わせる。
二冊の PDF と EPUB は、golem-driver の出力の golden（`OutputGoldenSpec`）も固定し、どのターゲットでも diagnostic を出さないことを確かめる。

ただし、二冊が固定する機能のうち二つは、使えば必ず notice を出す。
コードブロックの行の折り返し（G07030）と、ページか段の境で分けて組む罫線を持つ段落（G07046）である。
二冊の `manifest.toml` は、`[diagnostics]` の `silence-notices` にこの二つのコードだけを並べる（[ADR 0198](adr/0198-silenced-notices-of-complex-fixtures.md)）。
ほかの diagnostic を止める手段（ほかのコード、`silence-info`、`--no-notices`）は使わない。
golem-driver の `ComplexFixtureSpec` が、二冊の `[diagnostics]` の表がこの一つのキーだけを持つことを確かめる。

v1.0.0 向けの二冊（`complex-vertical-multicol` と `complex-mixed-direction`）は、どちらも `silence-notices = []` で四つのターゲットすべてを diagnostic ゼロで組める（[root ADR 0747](adr/0747-complex-typesetting-fixtures-for-v1.md)）。
`complex-vertical-multicol` は A5、右綴じ、縦組み基調（`[page.grid]` の `columns = 1` のもとで本文を `@columns double` の二段、回り込み図版の区間だけを `@columns single`、索引を三段）で、段ごとの脚注と区切り罫、縦中横、ルビ、圏点、縦組みダッシュ、欧文専用の可変フォント役割（`instance`/`axes`）とインライン `[font-axes]` を組み合わせる。
`complex-mixed-direction` は A5、左綴じ、横組み基調で、`@columns` による横組み一段と二段の章単位切り替え、マスターページ継承（`based-on` と `@master`）、縦組みの非マスターテキストフレーム（`@frame` とマスターページの `frames`）、閉じたパスのテキストフレーム、多言語混植、`ot-features`、表、脚注、参考文献、索引を組み合わせる。
構造テストは `ComplexV1Spec` が、決定性のハッシュは `scripts/determinism/hashes.txt` が、72 dpi ページの見た目の回帰参照は `scripts/visual/pages/` が守る。

リリースのワークフローは、そのリリースの x86-64 の Linux の配布物で、`GOLEM_MANUAL_TAG` にタグを渡して二つのマニュアルを組む。
組んだ `golem-manual-<タグ>.pdf`、`golem-manual-<タグ>-html.tar.gz`、`golem-dev-manual-<タグ>.pdf`、`golem-dev-manual-<タグ>-html.tar.gz` を、リリースのアセットと `SHA256SUMS` に加える。
HTML の tar は `build/html` をそのまま固めたものである。
そのため、HTML とフォントのほかに、マニュアルの `LICENSE`（CC0 1.0 の条文）と、Golem が `fonts/` に写したフォントのライセンスの文書を含む。

## リファレンス

`reference/` は、Aleph で本を作る人が、一つの項目を引いて読むための文書である（[root ADR 0832](adr/0832-write-the-online-reference-in-gm.md)）。
二つのマニュアルと同じく、Golem のプロジェクトとして `.gm` で書く。
マニュアルと違い、出力は HTML だけである。
マニュアルとの分担は、[マニュアルの方針](manual-policy.md) に書く。

今は、Aleph の使いかた、組みこみ命令（「組み込みのコマンド」と同じもの）、付属のプラグイン（`extensions/` の直下の `.wasm` と `.emet`）の項目がある。

命令とプラグインの項目は、見出し、書き方、引数の表、説明、例、関係する項目からなる。
名前や値の引数が無い命令には、引数の表を書かない。

Aleph の使いかたは、画面の一つの作業を 1 ページとし、本を作り始めてから書き出すまでの順に並べる。
ページは、見出し、確かめた Aleph の版、できること、手順、結果、うまくいかないとき、関係する項目からなる。
二つ以上の作業があるページは、「手順」の代わりに、作業の名前を見出しにする。
どのページにも同じ名前で出る見出し（「手順」「結果」「うまくいかないとき」）は、`@notoc` で目次から外す。

- **top.gm**：Aleph でする作業から引く一覧、書き方と関数の型の見かた、目的からすべての項目を引く一覧、プラグインの名前の一覧。
- **usage/**：Aleph の使いかた。一つの作業で一つのファイルにする。
- **common/values.gm**：確かめた Aleph の版の変数 `aleph_version`。使いかたの各ページが `@import` で取り込み、初めに出す。Aleph の画面が変わっても検査では気づかないので、版を上げるときに、使いかたの全ページを見直す。
- **commands/**：組みこみ命令の項目。仲間の命令で一つのファイルにする。
- **plugins/**：付属のプラグイン。一つのプラグインで一つのファイルにし、初めに本に入れる方法を、続けて提供する名前ごとの項目を書く。`extensions/recipes/` は含めない。
- **examples/**：コードブロックを含む例。原稿のコードブロックは入れ子にできないので、`@listing` で項目に取り込む。
- **generated/**：実装から書き出した生成ファイル。

Aleph の使いかたのページの見出しには、`usage-<作業>` のラベルを付ける。
作業の名前は、ファイルの名前と同じにする。
組みこみ命令の項目の見出しには、`inline-ruby` や `block-page-break` のように、種類と命令の名前をつなげたラベルを付ける。
プラグインのページの見出しには `plugin-<ファイル>`、項目の見出しには `plugin-<種類>-<ファイル>-<名前>` のラベルを付ける。
種類は `inline`、`block`、`filter`、`channel`、`function`、`type` のどれかである。
ラベルに大文字は使えないので、`.emet` の宣言の名前の大文字は、`emojiOf` を `emoji-of` とするように、`-` と小文字に替える。
数式の区切りは、プラグインごとに一つの項目 `plugin-math-<ファイル>` とする。
プラグインが受け取るデータと文脈は、項目にせず、使うプラグインのページの中で説明する。
ラベルは HTML の URL の `#` の後になるので、公開した後は変えない。

### リファレンスの生成ファイル

生成ファイルは、`reference/generated/` に置く。
原稿は生成ファイルを `@import` で取り込み、書き方や名前を変数で出す。

`commands.gm` は、すべての組みこみ命令の書き方を、一つずつ変数に持つ。
変数の名前は、`inline_<名前>` か `block_<名前>` で、命令の名前の `-` を `_` に替える。

値は、`Golem.Eval.Builtin` の `CommandSignature` から次の形で作る。

| 部分 | 形 |
| --- | --- |
| インラインの命令、ブロックの命令 | `[名前 引数: 本文]`、`@名前 引数` |
| 必須の位置引数、省ける位置引数、いくつでも書ける位置引数 | `名前`、`名前?`、`名前…`。名前は `reading` のように、`CommandSignature` が引数の役を表す語である |
| キーワード引数 | `名前=`。位置引数の後に並べる |
| 一つの散文スロット、省ける散文スロット、一つ以上の散文スロット | `: 本文`、`: 本文?`、`: 本文 \| …` |
| 本体 | 末尾の `（本体）` |

`@set` と `@import` は、`CommandSignature` が実際の形を表さないので、`@set 名前 = 式` と `@import パス * as 名前空間` に決めてある。

`plugins.gm` は、付属のプラグインが提供する名前と、受け取るデータと文脈の名前、`.emet` の公開の宣言を、ファイルの名前の順に変数で持つ。
変数の名前と値は、次のとおりである。
`<ファイル>` は拡張子を除いたファイルの名前で、変数の名前では `-` を `_` に替える。

| 元 | 変数の名前 | 値 |
| --- | --- | --- |
| `.wasm` の命令、ブロックコマンド、フィルタ、チャネル、文脈、データ | `<ファイル>_<種類>_<名前>`。種類は順に `inline`、`block`、`filter`、`channel`、`context`、`data` | 名前 |
| 任意の名前を受け取るデータ | `<ファイル>_data_any` | `*` |
| `.wasm` の数式の区切り | `<ファイル>_math` | 区切りを空白で並べたもの |
| `.emet` の公開の関数と値 | `<ファイル>_<名前>` | `名前 :: 型` |
| `.emet` の公開の `type` と `data` | `<ファイル>_<名前>` | 宣言の全体 |

`.wasm` の名前は、コミットした `.wasm` を読み込み、`golem_describe` を呼んで得る。
`.emet` の宣言は、言語サーバーが使うシンボルの一覧で位置を得て、ファイルに書いたとおりに取る。
複数の行の宣言は、改行と字下げを一つの空白に替えて、一行につなぐ。

golem-driver のテスト `ReferenceTablesSpec` が、実装から作った内容とコミットしたファイルを比べる。
`plugins.gm` のテストは、プラグインの機能を外したビルドでは動かない。
命令を足したときや引数を変えたとき、付属のプラグインを変えたときは、ほかの golden と同じく `--accept` で書き直す。

### リファレンスの組み方と検査

`scripts/reference/build.sh [reference|reference-dev]...`（省くと両方）は、プロジェクトごとに次の順に動く。
`reference-dev/` はまだ無いので、今は `build.sh reference` と呼ぶ。

1. マニフェストに `silence-notices` が無いことと、`LICENSE` があることを確かめる。
2. `generated/` のすべてのファイルを、マニフェストの章のどれかが `@import` で取り込んでいることを確かめる。
3. `golem lint` を動かす。
4. `golem build --target html` を動かす。
5. `LICENSE` を `build/html/LICENSE` に写す。

どれかの確かめに反するか、golem が 0 でない終了コードを返すか、一行でも出力すれば、終了コード 1 で終わる。
知らないプロジェクトの名前は、終了コード 2 とする。

この検査のために、組みこみ命令や付属のプラグインを足して書き直した生成ファイルは、原稿が新しい変数を使うまで組めない（G05002）。
どこからも参照されないラベルがあるときも組めない（G05004）。
`top.gm` に並べ忘れた項目は、ほかの項目も参照していなければ、これで見つかる。

`scripts/reference/test.sh` は、`build.sh` のテストである。
`GOLEM` に実行ファイルを渡すと、本物の Golem での検査と、組んだ `reference/` の HTML の検査もする。
HTML の検査は、本文に、`golem` のサブコマンドの呼び出しと、`--` で始まるオプションが無いことを確かめる。
利用者は Aleph を通して操作するので、コマンドラインを見せないためである。

CI は、x86-64 のランナーで二つのマニュアルを組んだ後に、`build.sh reference` と、`GOLEM` を渡した `test.sh` を動かし、組んだ HTML を成果物 `reference` として上げる。
リファレンスの出力は、決定性の検査の対象にしない。

`reference/` の下で Git が管理するファイルと、そこから組んだ HTML は、CC0 1.0 で公開する。
条文は `reference/LICENSE` に置く。

## 開発順序

Golem の開発は、構文 → 意味論 IR → Web 経路 → レイアウト → 行組版 → フォントと PDF の順に進める。
Web 経路を先行させるのは、行分割器もフォントエンジンも必要とせず、意味論レイヤーを最短で実働させられるためである。
PDF 経路は、最重量の工程（フォントのサブセット化と PDF/X-4 準拠の直列化）を含むため、意味論が固まった後の第二段とする。

## ロードマップ

どのバージョンで何を扱うかは、[docs/roadmap.md](roadmap.md) にまとめる。
まだ実装していない項目、ADR が求める手作業の確かめが残っている項目、未決事項、課題にしなかった事項もそこに載せる。
この仕様書は、今の Golem の振る舞いだけを書く。

## 破棄した ADR

採択した後に破棄した ADR と、破棄した理由をここに書く。

- **`.gmx` の関数（[docs/adr/0148](adr/0148-gmx-function-language-core.md)、[docs/adr/0149](adr/0149-gmx-requirements-and-driver-handlers.md)、[docs/adr/0150](adr/0150-calling-gmx-functions-from-gm.md)）**：三つの ADR は、`.gmx` のファイルに関数を宣言し、`.gm` からコマンドとして呼ぶ仕組みを決める草案だった。
  [PR #526](https://github.com/tett23/golem/pull/526) で、ほかの草案（docs/adr の 0146、0147、0151 から 0154）とともに誤って採択し、PR #531、#533、#534、#536 で実装した。
  メンテナーは 2026-11-05 に、設計の検討を続けるために三つを取り下げ、実装を戻した。
  関数の宣言は、新しい ADR を起草して決め直す（[docs/roadmap.md](roadmap.md)）。
- **両用の字の役割を選ぶ `[dual]`（[root ADR 0630](adr/0630-choose-the-role-of-characters-of-both-scripts-in-the-manuscript.md)）**：原稿に書いた引用符などの両用の字を、欧文と和文のどちらとして組むかを選ぶコマンドの草案だった。採択する前に破棄した。
  メンテナーは 2026-12-09 に、引用符の字を選べないこの案ではなく、散文を引用符で囲み、言語で既定の引用符を選び、使う引用符も指定できるコマンドを選んだ（[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)）。
- **Emet の Golem のライブラリを prelude として自動で取り込む案（[root ADR 0658](adr/0658-golem-prelude-for-emet.md)）**：Golem の Haskell で書いた Emet に、Golem のライブラリを prelude として足し、空の取り込み `import M ()` で外す草案だった。採択する前に破棄した。
  メンテナーは 2026-12-10 に、Golem の Emet を tett23/emet の埋め込みに替え、prelude を emet のソースで渡す案を採択した（[root ADR 0659](adr/0659-embed-tett23-emet.md)）。
  [tett23/emet ADR 0028](https://github.com/tett23/emet/blob/b9149dc98cbc9089d61926e72de8b57df2bd574f/docs/adr/0028-empty-import-syntax-and-semantics.md) がこの草案を根拠に引いているので、草案をリポジトリに残した。

## 既知の不具合

この節には、仕様や ADR とコードの食い違いと、仕様や ADR が振る舞いを定めていない箇所をまとめる。
どれも、自動のテストを足すときか文書を書くときに見つかったものである。
テストを足すときに見つかったものは、該当する場合をテストに入れずに残している。
直すときは、仕様とコードのどちらに合わせるかを決め、必要なら ADR を作成する。

- **PDF のルビの親文字内の注**：注の印や本文が欠ける。`[endnote]` では、[G07107](diagnostics/07.md#g07107) と [G07120](diagnostics/07.md#g07120) で PDF の生成を中止する場合もある。この二つのエラーを `--force-print` で通した PDF では、本文にあるはずの注の印が欠けたままになるので、入稿してはならない。ルビ内の注の配置は [root ADR 0482](adr/0482-fix-note-loss-as-a-default-output-compatibility-exception.md) の対象外であり、未決として残す。注をルビの前後に書けば、既存の注の配置を使える。
- **HTML で本文の段落の前の空きが、すべての段落に当たる**：`style.toml` の本文（`[paragraph-styles.body]`）の `space-before` は、HTML の `style.css` で `p` の規則として書かれる（[`Html.hs`](https://github.com/tett23/golem/blob/16045dd620f382484894d4fa817f4731e52972e0/modules/golem-html/src/Golem/Html.hs#L1183-L1192)）。`p` はどの段落スタイルの段落にも当たるので、`space-before = 0` を書いた段落スタイルの段落にも、本文の前の空きが付く。PDF では付かない（[docs/adr/0217](adr/0217-html-spaces-of-paragraph-styles-redefined-in-files.md) の実装で見つかった）。
- **HTML で本文の段落のあいだの空きが、どのスタイルの段落の後にも当たる**：本文の `space-between` と、前後の空きを 0 に戻す規則は、`p + p` として書かれる（[`Html.hs`](https://github.com/tett23/golem/blob/16045dd620f382484894d4fa817f4731e52972e0/modules/golem-html/src/Golem/Html.hs#L1153-L1166)）。この規則は、本文の段落どうしだけでなく、どの段落スタイルの段落の後の段落にも当たる（[docs/adr/0217](adr/0217-html-spaces-of-paragraph-styles-redefined-in-files.md) の実装で見つかった）。
- **異なる原因を一つにまとめた diagnostic のコードが残っている**：設計原則の「一つのコードに一つの原因」に反し、異なる原因を一つのコードで報告する箇所が 62 件ある。[Golem ADR 0356](adr/0356-diagnostic-cause-audit.md) の [監査の記録](audits/2026-11-17-diagnostic-cause-audit.md) が、コードごとの条件、再現の入力、旧コードを期待する試験、分け方の提案を挙げている。
- **SVG の回転の行列の最後の桁がずれる**：SVG の `transform="rotate(-15)"` を PDF に書くと、行列が `0.965927 -0.25882 0.25882 0.965927` になる。cos 15° と sin 15° を小数 6 桁に丸めた値は 0.965926 と 0.258819 であり、どちらも最後の桁が 1 大きい。見た目に分かる差ではない。原因は未確認である。golem-driver の `test/golden/pdf-figures.txt` は、今の値を固定している。

## 仕様が不明瞭な場合

組版の振る舞いを決めるときは、JLReq、InDesign、TeX と LaTeX の順に拠る。
和文組版は JLReq に従い、出典ごとの扱いは次のとおりである。

1. 和文組版で JLReq（日本語組版処理の要件、<https://www.w3.org/TR/jlreq/>）が定める点は、JLReq に従う。InDesign の振る舞いと食い違う場合も、JLReq を採る。
2. JLReq が定めない点は、まず Adobe InDesign の振る舞いを調べ、それに倣う。
3. InDesign の振る舞いを確かめられない場合に限り、TeX と LaTeX の仕様に従う。

数字の縦書きと横書きの表記は、「公文書作成の考え方」に倣う。
調べた結果と出典は、その仕様を決める ADR に書く。

LLM は、仕様が不明なとき、適宜 Pandoc の仕様を参照してよい。
ただし、仕様を変更する場合は人間に確認をとらなくてはならない。

[^running-head]: **柱**：ページの余白に置く、章題などの見出し。位置と内容はマスターページで決める。
[^type-area]: **版面**：ページの中で本文を組む領域。定義の方法は「style.toml」の節で定める。
[^hygienic]: **hygienic な AST 変換**：展開した結果が、展開する側とされる側の名前を取り違えない（衝突させない）変換。テキストを置き換えるマクロでは保証できない。
[^intent]: **出力インテント**：印刷の条件を表す ICC プロファイル。色の名前と CMYK の値は、これに結び付けて定義する。
[^frame-levels]: **フレームのレベル**：レイアウトが表現できるものの段階。レベル 1 は一本の本文の流れ（単一フロー）と、版面の段を順にたどる単一フロー（[docs/adr/0018](adr/0018-multi-column-layout.md)）と、図版の周りを避けて組む除外領域、レベル 2 は名前を付けた複数のフレームと、そのあいだを本文が流れる順序（名前を付けたフレームのあいだを利用者が決めた順に流れる複数の流れ）、レベル 3 はフレームのあいだの格子の整合や、見開きにまたがる制約である。
[^command-table]: **コマンド表**：その文書で使えるコマンドの名前の一覧。組み込みのコマンドとプラグインのコマンドから成る。
[^master]: **マスターページ**：柱とノンブル（ページ番号）の位置と内容をまとめた、ページの雛形。
[^shaping]: **シェイピング**：文字の並びを、フォントのグリフの並びと位置に変換すること。合字、カーニング、縦書き用の字形の置き換えを含む。
[^subset]: **サブセット化**：PDF に埋め込むフォントを、文書で使ったグリフだけを含む形に縮めること。
[^wasm]: **プラグイン**：wasm（WebAssembly）のモジュールとして配布する拡張。詳細は「プラグイン」の節で定める。
[^cddl]: **CDDL**：CBOR のデータの形を記述するスキーマの言語（RFC 8610）。
[^abi]: **ABI**：処理系とプラグインのあいだの呼び出しの取り決め。関数の名前、引数、受け渡すデータの形を含む。
[^rip]: **RIP**：印刷所で PDF を印刷用のデータに変換する処理系（Raster Image Processor）。
[^profile]: **dev と prod**：ビルドの用途を表すプロファイル。dev は書きかけの原稿のために一部の検査を警告にとどめ、prod は入稿やデプロイのために組む本のためにエラーにする。CLI の `--profile` で選ぶ。
[^contexts]: **式文脈と命令文脈**：インラインの要素の二つの書き方。`[= ...]` が値を計算する式文脈、`[name ...]` がコマンドを呼ぶ命令文脈である（[markup.md](markup.md)）。
[^block-command]: **ブロックコマンド**：行頭の `@` で始まる命令（`@label`、`@toc`、`@import` など）。
[^swatch]: **スウォッチ**：名前を付けた色。`style.toml` に CMYK の値で定義し、原稿からは名前で指す。
[^prose-slot]: **散文スロット**：命令文脈の `:` の後に書く本文の欄。`|` で区切って複数書ける（[markup.md](markup.md)）。
[^fore-edge]: **小口**：ページの、綴じる側（ノド）と反対の端。
[^line-length]: **L*(i)**：行分割で、i 番目の行に与える目標の行長。行ごとに変えられるので、回り込みの図版の脇の行だけを短くできる。
[^bleed]: **塗り足し**：仕上がりの判型の外側に設ける、断裁のずれを吸収するための領域。ページの端まで届く絵や色は、この領域まで伸ばして描く。日本の印刷所では 3mm が多い。
[^foldmarks]: **折りトンボ**：折る位置を示すために、塗り足しの外に描く短い線。

[^panel]: **パネル**：折りで区切られた一つの面。カバーでは、袖、表紙、背がそれぞれ一つのパネルである。

[^cropmarks]: **トンボ**：断裁の位置を示すために、仕上がりの判型の外側に描く線。日本式は仕上がりの線と塗り足しの線の二重、欧文は仕上がりの線だけの一重である。
[^hiddenfolio]: **隠しノンブル**：ノンブルの見えないページのノドの側に入れる、製本で綴じ込まれて見えなくなる小さなページ番号。印刷所と製本所がページの順を確かめるために使う。
[^link-abi-8]: `Link` を加えたときの ABI のバージョンは 8 で、8 はまだどのリリースにも含まれていなかった。
[^mark-width]: [golem-layout ADR 0034](golem-layout/adr/0034-line-breaks-between-japanese-characters-in-inline-code.md) の実装で、印の幅のために収まる一行の分割を見落とすことが、列挙の L7 で見つかった。
