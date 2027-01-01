# Driver examples

Open a project directory in Aleph by selecting the directory that contains its `manifest.toml`. Run `sh examples/prepare.sh` from the repository root before opening these projects. The commands under [Preparation](#preparation) select the outputs each project supports.

| Directory | Contents |
|---|---|
| `sample/` | a small project written for the tests |
| `bibliographies/` | bibliographies scoped to the whole book, a chapter or a section, with citations across chapters |
| `functions/` | a small project that uses functions of `.emet` of every kind, a keyword and a variable argument, a filter, `File.read` of a TSV and a tail recursion; built by the determinism check ([docs/adr/0162](../../docs/adr/0162-calling-emet-functions-from-gm.md)) |
| `emet-samples/` | a library of twenty functions of `.emet` an editor or an operator of a Japanese book would use (prices, kansuji, the Japanese era, ruby, a glossary and a table from TSV, filters for first-occurrence ruby, variant spellings and full-width letters), split by theme under `fn/`, with a chapter that calls each; the golem-driver test `EmetSamplesSpec` checks what each gives, and the determinism check builds it |
| `bundled/` | a small project that calls once each command Golem implements in bundled Emet (`@import`, `@set` of a value and of content, `@lang` with a body, `@table`, `@note` and `[note]`, `@frame` with a content variable, `@printings`); the golem-driver test `BundledGoldenSpec` keeps its IR, diagnostics, dependencies and the outputs of the four targets, and the determinism check builds it; `modules/golem-driver/test/fixtures/bundled-diagnostics/` calls the same commands, each so that it gives a diagnostic, and is kept and built in the same way ([root ADR 0611](../../docs/adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)) |
| `book-filters/` | a small book of three chapters with two book filters of `[[book-filters]]` applied in their order: one that puts ruby from `data/words.tsv` on the first occurrence of a word in the whole book, and one that appends to the last chapter a glossary of the terms of `data/terms.tsv` the book uses; the golem-driver test `BookFiltersSpec` checks what they give, and the determinism check builds it to every target, copying its fonts in as `fonts/ja.otf` and `fonts/latin.otf` ([root ADR 0610](../../docs/adr/0610-emet-book-filters-over-the-whole-document.md)) |
| `figures/` | a small project with an SVG, a PDF and a JPEG figure, and two `@nonumber` figures after an unnumbered chapter (one with a caption, one without; [docs/adr/0200](../../docs/adr/0200-figures-and-listings-without-numbers.md)), for the goldens of the PDF and the EPUB (`OutputGoldenSpec`); the test copies its fonts in as `fonts/ja.otf` and `fonts/latin.otf` |
| `complex-vertical/` | a book that combines the features on a vertical page of one column (B6): ruby, kenten, tate-chu-yoko, notes, SVG, PNG, wrapped and turned figures, tables, code blocks, rules of headings and paragraphs, the contents, the index in two columns, the bibliography, functions and a filter of `.emet` ([docs/adr/0175](../../docs/adr/0175-complex-typesetting-fixture.md)); see "The two books that combine the features" |
| `complex-horizontal/` | the same on a horizontal page of two columns (A5), with notes at the foot of a column, figures fitted to a column, hyphenated Latin words and the index in three columns ([docs/adr/0175](../../docs/adr/0175-complex-typesetting-fixture.md)) |
| `complex-vertical-multicol/` | a vertical A5 book (20 pages) combining `@columns double` two-column body text with `@columns single` for a wrapped figure, per-column footnotes, tate-chu-yoko, ruby, kenten, double dashes, a Latin-only variable font role (`instance`/`axes`) with inline `[font-axes]`, a three-column index and bibliography, with zero silenced notices ([root ADR 0747](../../docs/adr/0747-complex-typesetting-fixtures-for-v1.md)) |
| `complex-mixed-direction/` | a horizontal A5 book (17 pages) switching between one and two columns per chapter via `@columns`, inheriting master pages with `based-on` and `@master`, placing vertical non-master text frames and closed-path text frames, plus tables, footnotes, multilingual spans, `ot-features`, bibliography and a two-column index, with zero silenced notices ([root ADR 0747](../../docs/adr/0747-complex-typesetting-fixtures-for-v1.md)) |
| `conformance/` | a small book with every element of the structure tree of a tagged PDF: headings, nested lists, a definition list, a table across pages, a code block with a caption and line numbers, notes, a sidenote, external links, the contents, the index and the bibliography; set horizontally with `manifest.toml` and `style.toml`, and vertically, its notes at the end of the chapter and without the chapter of the sidenote, with `manifest-vertical.toml` and `style-vertical.toml`. `scripts/ci/conformance-pdfs.sh` declares PDF/A-2a and PDF/UA-1 for the CI job verapdf, and `TaggedPdfSpec` fixes its structure trees ([docs/adr/0183](../../docs/adr/0183-tagged-pdf-and-pdf-a.md)); the test copies its fonts in as `fonts/ja.otf` and `fonts/latin.otf` |
| `languages/` | a small horizontal book of the characters of both scripts (quotation marks, dashes, the ellipsis, guillemets) in and out of `[lang]` spans, `@lang` on blocks and its body form, and the hyphenation of English and French paragraphs; `TaggedPdfSpec` fixes its structure tree, `scripts/ci/conformance-pdfs.sh` declares PDF/A-2a and PDF/UA-1 for the CI job verapdf, CI runs epubcheck on its EPUB, and the visual regression test builds it ([docs/adr/0187](../../docs/adr/0187-inline-language-switch.md)); the tests copy its fonts in as `fonts/ja.otf` and `fonts/latin.otf` |
| `epub-forms/` | a small book of three files with the forms CI runs epubcheck on: a citation whose `@bibliography` is in another file, `@toc depth=1` over headings of three levels, and the channel of the sample plugin `glossary`, read from `extensions/glossary.wasm` through a cache named by the SHA-256 of its `plugins.lock` (the url is not fetched); `PluginsSpec` of golem-driver-global-test checks the three forms in its EPUB ([docs/adr/0232](../../docs/adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)) |
| `specimens/` | small books of the specimens of what was checked by eye (`horizontal/`, `vertical/`, and the text frames in `frames/`), built by the visual regression test ([docs/adr/0233](../../docs/adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)); see "The specimens" |
| `int-width/` | a small horizontal book whose values the width of `Int` would change (32 bits in wasm32, 64 in the native builds; [docs/adr/0247](../../docs/adr/0247-keep-the-values-of-golem-wasm-independent-of-the-width-of-int.md)): `images/ascii85.pdf`, whose two content streams are written in ASCII85 (with groups of the values 2^31 - 1 and 2^31 in a comment) and are named twice each by `Contents`, each a `BDC` and an `EMC`, and a list item of `@number 2147483648`; with `images/reference.pdf` (`4294967297 0 R` in its resources), `images/icc.pdf` (an `ICCBased` of `/N 4294967299`), `images/ihdr-width.png` (an IHDR of width 2^31) and `images/chunk-length.png` (a chunk of length 2^31), which `scripts/wasm/compare.sh` puts in the place of the first figure, one at a time, and a printing of edition 2147483648 it adds to `manifest.toml`; the files were written byte by byte, and `images/figure.svg` is the image of the web of the PDF figures; `compare.sh` copies its fonts in as `fonts/ja.otf` and `fonts/latin.otf` |
| `code-colors/` | a small horizontal book with a code block of each language with colours, and a `[code.colors]` that gives each of the 30 kinds of token a colour of its own ([docs/adr/0856](../../docs/adr/0856-colour-code-with-peg-hs-grammars.md)): the native and the Wasm PDF are the same only when the tokens are; the code was written for this book; `compare.sh` copies its fonts in as `fonts/ja.otf` and `fonts/latin.otf` |
| `page-rounds/` | a small horizontal book laid out in three rounds of page references, with paragraphs, lists, tables, figures and code blocks that refer to pages that move and that do not; the PDF of `golem.wasm` is compared with that of the native golem on it, and the PDF and the source map on one, two and ten capabilities ([root ADR 0894](../../docs/adr/0894-take-code-page-references-and-figures-from-the-round-before.md)); the second round takes the page breaks of later intervals from the first ([root ADR 0893](../../docs/adr/0893-take-later-intervals-from-the-round-before.md)) |
| `font-licenses/` | a small horizontal book whose HTML and EPUB embed two fonts, each with its license document of `ja-license` and `latin-license` (a `.txt` and a `.md`); CI copies Noto Serif JP of `samples/kanikosen/` and Source Sans Pro of `modules/golem-font/test/fonts/` into its `fonts/` as `ja.otf` and `latin.otf`, with their licenses as `LICENSE-ja.txt` and `LICENSE-latin.md`, and runs epubcheck on its EPUB; the PDF tests copy their fonts in as `fonts/ja.otf` and `fonts/latin.otf` ([root ADR 0433](../../docs/adr/0433-bundle-font-licenses-with-embedded-fonts.md)) |
| `single-page/` | a continuous excerpt of 『蟹工船』, set horizontally on asymmetric A4 pages with fixed physical sides; its README records the source and exact excerpt ([root ADR 0400](../../docs/adr/0400-single-page-layout-with-fixed-left-and-right.md)) |
| `pd/` | ten public-domain books that are hard to set ([docs/adr/0026](../../docs/adr/0026-ten-public-domain-fixtures.md)) |

*The Tempest* by William Shakespeare, set horizontally, and 『蟹工船』 by
小林多喜二, set vertically, are sample books in `samples/tempest/` and
`samples/kanikosen/` ([root ADR 0716](../../docs/adr/0716-move-kanikosen-and-tempest-to-samples-and-release-sample-books.md));
the tests build them by name from there, and the books here take their
fonts from them.

`samples/tempest/tempest.gm`, `samples/kanikosen/kanikosen.gm` and the `.gm` of every book
of `pd/` are generated by `scripts/fixtures/fetch-public-domain.sh`, which
downloads the texts, checks their SHA-256, converts them with
`golem-fixtures` (the converters in `modules/golem-fixtures`, run through
`cabal run`;
[docs/adr/0023](../../docs/adr/0023-fixture-converters-without-python.md),
[docs/adr/0026](../../docs/adr/0026-ten-public-domain-fixtures.md)) and
formats them with `golem fmt`.
Do not edit them by hand. To make them again:

```sh
GOLEM=$(cabal list-bin golem) scripts/fixtures/fetch-public-domain.sh
```

The source texts are not committed.

## Preparation

Run `sh examples/prepare.sh` once per checkout. It copies the bundled fonts and licenses into the projects that use them and puts the checksum-verified glossary plugin in the local Golem cache.

Run the command for your project in the directory containing its manifest. A project can declare additional output formats under `[targets.*]` in its manifest. In Aleph, select one supported output format per build. The All setting also requests PDF.

| Projects | Command |
|---|---|
| `sample/`, `bibliographies/`, `functions/`, `emet-samples/`, `bundled/` | `golem build --target html --target epub --target text` |
| `epub-forms/`, `font-licenses/` | `golem build --target html --target epub` |
| All other projects in this directory | `golem build --target pdf` |

## Expected diagnostics

The two combined books suppress G07030 (wrapped code lines) and G07046 (ruled paragraphs split across pages or columns). The horizontal and vertical specimens suppress G07039 (a fitted figure was scaled down). These notices are configured in their manifests.

The ordinary build of `figures/` places the unencrypted PDF. The driver tests substitute `images/chart-encrypted.pdf` and expect G08105. The native and Wasm comparison builds `int-width/` with alternative PDF or PNG inputs to exercise the failure paths. See [the comparison script](../../scripts/wasm/compare.sh) for the substitutions.

## The two books that combine the features

`complex-vertical/` and `complex-horizontal/` fix the interactions between
the features of Golem
([docs/adr/0175](../../docs/adr/0175-complex-typesetting-fixture.md)).
Their manuscripts are written by hand for this purpose (the vertical book is
a short Japanese essay on a letterpress shop, the horizontal one a short
technical book on a build tool); they are not converted from other texts.

They are two books, not one, because the writing mode is one for a whole
book (`writing-mode` of `[page]`) and because a wrapped figure cannot be
set on a page of two columns or more (G07026): the vertical book has one
column and a wrapped figure, the horizontal one two columns and none.
Neither has sidenotes, which no vertical page and no page of columns can
hold (G07001). Each book is to be 16 to 32 pages (docs/adr/0220, which
changed the 16 to 24 of docs/adr/0175): OutputGoldenSpec counts the pages
of both PDFs and fails on a count out of the range before it compares the
goldens, so accepting new goldens does not let a book out of the range
pass.

Both use: three levels of numbered headings with `rule-before` and
`rule-after`; a paragraph style with rules, with a paragraph split at the
end of a page or a column; running heads with the number and the title of
the chapter, and folios; `@toc`; mono and group ruby and kenten, in
headings too; footnotes with `[notes.rule]` and a `[cite ...]` in a
footnote; an SVG figure and a PNG or JPEG figure with figure numbers,
`[ref-number]` and `[ref-title]`; a figure that does not wrap with a
`width` (`12zw` in the vertical book, `60%` in the horizontal one,
docs/adr/0190); a table from a file and one written in
the manuscript, split at the end of a page or a column; `@listing` and code
blocks with wrapped lines, split at the end of a page or a column; a
numbered and a definition list; index marks of two levels, in a heading, a
footnote and a table cell; `@bibliography` of CSL-JSON; an inline and a
block function of `.emet` (the block one reads a TSV with `File.read` and
makes a table), and a filter of `[[filters]]` that puts kenten on the
first heading of each chapter, which the contents and the running heads
show. The vertical book also has `[tcy: ...]`, `[number-text ... style=tcy]`,
a wrapped figure followed by a paragraph with rules, a turned figure
(`rotate=true`) and a double dash; the horizontal book notes at the foot of
a column, figures fitted to a column, hyphenated Latin words and a Latin
compound with a hyphen written in it (`well-understood`). The
golem-driver test `ComplexFixtureSpec` checks that the sources still use
each of these.

Neither book gives a diagnostic on any target. Two features always give a
notice, a wrapped line of a code block (G07030) and a paragraph with rules
split across pages or columns (G07046), so each manifest silences these two
codes and no other. `ComplexFixtureSpec` checks that the table `[diagnostics]`
of each manifest has the one key `silence-notices = ["G07030", "G07046"]`
(docs/adr/0198). The PDF and the EPUB of each book are goldens of
`OutputGoldenSpec` (`test/golden/pdf-complex-*.txt` and
`epub-complex-*.txt`); `scripts/determinism.sh`, `scripts/env-determinism/check.sh`
and the visual regression test (`scripts/visual/build.sh`) build them too.
A pull request that writes their goldens or references again says in its
description which pages changed and why (`CONTRIBUTING.md`).

The fonts are not committed. The tests and the scripts copy Noto Serif JP
of `samples/kanikosen/fonts/` and Source Sans Pro of golem-font in as
`fonts/ja.otf` and `fonts/latin.otf`, as for `figures/`. To build a book by
hand:

```sh
cd examples/driver/complex-vertical
mkdir -p fonts
cp ../../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf fonts/ja.otf
cp ../../../modules/golem-font/test/fonts/SourceSansPro-Regular.otf fonts/latin.otf
golem build
```

`fonts/` and `build/` are ignored by git.

## The specimens

`specimens/horizontal/` and `specimens/vertical/` hold the specimens of
the looks the roadmap asked to check by eye in a PDF
([docs/adr/0233](../../docs/adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)),
and only those the other inputs of the visual regression test do not
have. Both are books of two columns (A5), so that the footnotes of each
column and the figures fitted to a column can be seen. Each specimen is a
chapter whose heading names what it shows, with the number of its ADR
under the heading, so that a page of the references can be told by its
heading.

| Specimen | Horizontal | Vertical | ADR |
|---|---|---|---|
| vertical dashes (`―`, `—`, double dashes) | | yes | [golem-driver ADR 0015](../../docs/golem-driver/adr/0015-vertical-dashes.md) |
| nested lists and a numbered list of twelve items | yes | yes | [golem-driver ADR 0013](../../docs/golem-driver/adr/0013-list-indents.md) |
| footnotes in columns | yes | yes | [docs/adr/0018](../../docs/adr/0018-multi-column-layout.md) |
| the ten shapes of kenten | yes | yes | [golem-driver ADR 0019](../../docs/golem-driver/adr/0019-pdf-kenten-shapes.md) |
| `palt` and `vpal`, the kerning of double dashes | yes | yes | [golem-driver ADR 0020](../../docs/golem-driver/adr/0020-glyph-positioning-and-dash-kerning.md) |
| bold in part of the base of ruby | yes | yes | [golem-layout ADR 0011](../../docs/golem-layout/adr/0011-ruby-base-character-styles.md) |
| note marks in vertical text | | yes | [golem-driver ADR 0018](../../docs/golem-driver/adr/0018-footnote-marks-and-numbers.md) |
| the spaces inside an entry of the bibliography | yes | | [golem-doc ADR 0004](../../docs/golem-doc/adr/0004-bibliography-formatting.md) |
| the rules of sections and under headings | yes | yes | [golem-driver ADR 0027](../../docs/golem-driver/adr/0027-paragraph-style-rules.md) |
| the twelve styles of rules with colours, and the footnote separator | yes | | [golem-driver ADR 0028](../../docs/golem-driver/adr/0028-rule-colour-and-style.md) |
| figures fitted to the column and turned | yes | yes | [golem-driver ADR 0034](../../docs/golem-driver/adr/0034-fit-figures-to-column.md) |
| tables of table styles with vertical rules, rules between the rows and lines of two weights | yes | yes | [root ADR 0526](../../docs/adr/0526-table-styles-with-vertical-rules.md) |

A book has one footnote separator (`[notes.rule]`), so the twelve styles
of rules are shown as the rules before twelve paragraphs, which are
drawn by the same shapes; the footnote separator of the horizontal book
is one of them (wavy, in a colour). The hidden folios are shown by the
visual regression test building the vertical book with Japanese crop
marks and a bleed of 3 mm (`specimens-vertical-marks-japanese`); its
`[hidden-folio]` puts them on every page, as every page has a folio.
The figures are small PNG images; shem draws their samples, so the
references show the place, the size and the content of a figure, turned
with its caption.

`specimens/frames/` is a third, one-column book of the text frames (the
input `specimens-frames`): a master page that puts an ornament on the
foot of its pages and a frame of `wrap = "around"` on the fore-edge, a
`@frame` with a quote, a master page that puts a frame of a circle
and one of a star, and a chapter of a table, a code block, a heading, a
figure and a wrapped figure at the frame of `wrap = "around"`
([root ADR 0437](../../docs/adr/0437-paths-and-the-box-model.md) A1,
[root ADR 0438](../../docs/adr/0438-place-text-frames-anywhere-on-a-page.md) A1,
[root ADR 0456](../../docs/adr/0456-keep-every-block-off-around-frames.md) A1).
Its pages are checked by eye by the maintainer.

`specimens/frame-markup/horizontal/` and `vertical/` are two one-column
books of the folio and the running head side by side in one frame of the
master page (the inputs `specimens-frame-markup-horizontal` and
`specimens-frame-markup-vertical`,
[root ADR 0809](../../docs/adr/0809-place-folios-and-running-heads-in-master-frames.md)
A1 to A3): a horizontal book bound on the left, and a vertical book bound
on the right with a horizontal frame. The folio is at the fore-edge of
both pages of a spread, in another size and typeface than the running
head. A page that starts a chapter has the folio alone, and the blank
page before the second chapter has neither.

`specimens/outlines/` is a one-column book of figures wrapped along
their outlines ([root ADR 0464](../../docs/adr/0464-wrap-text-along-figure-outlines.md) A1):
an SVG circle at the start of the lines and an SVG star at their end,
each with the outline of `[outlines.circle]` and `[outlines.star]` in
the units of its viewBox (the star's SVG is 400 by 400, its viewBox 200 by
200). It is not an input of the visual regression test: the maintainer
builds it to PDF, after copying the fonts in as for the other books, and
checks by eye that the text keeps the wrap gap from each outline. The
tests of golem-driver build it with the fonts of the tests.

`specimens/figure-extent/horizontal/` and `vertical/` are two one-column
books of the figures of
[root ADR 0509](../../docs/adr/0509-details-of-figure-extent-and-captions.md)
(A1): captions above, below and beside the image, a figure split into
three, a figure across a spread to its bleed and a figure of extent=bleed,
with SVG images of bands of colour and a line down their middle, which
meets itself at the gutter of the spread. They are not inputs of the
visual regression test: the maintainer builds them to PDF, after copying
the fonts in as for the other books, and checks by eye that the image of
the spread joins at the gutter when the two pages are shown side by side.
The tests of golem-driver build them with the fonts of the tests.

`specimens/frame-writing-modes/horizontal/` and `vertical/` are two
one-column books of the writing mode of text frames
([root ADR 0490](../../docs/adr/0490-test-the-writing-mode-of-a-frame.md)):
a horizontal book with vertical frames and a vertical book with
horizontal frames. Each has a frame of `wrap = "around"` on its master
page and a `@frame` whose paragraph mixes Japanese set with `palt` or
`vpal`, Latin, tate-chu-yoko and a number; the content of each frame fits
it in either writing mode. They are not inputs of the visual regression
test: the golem-driver test `FrameWritingModeSpec` builds them with the
fonts of the tests (the fonts are copied in as for the other books).

`specimens/gutter-frames/left/` and `right/` are two horizontal A5
books, bound on the left and on the right, of text frames across the
gutter of a spread ([root ADR 0492](../../docs/adr/0492-draw-text-frames-across-the-gutter-of-a-spread.md) A1):
a horizontal title in the top margin and a vertical frame below the
type area, both `@frame`s of page 2, from the outside and past the
gutter, so that pages 2 and 3 are a spread where each continues on the
other page. They are not inputs of the visual regression test: the
maintainer builds them to PDF, after copying the fonts in as for the
other books, puts the two pages of a spread side by side, and checks by
eye that the lines join across the gutter.

`specimens/drop-caps/latin/`, `horizontal/`, and `vertical/` hold the
three drop-cap specimens of [root ADR 0465](../../docs/adr/0465-drop-caps.md)
A1. Each has an initial spanning three lines, a 2pt gap, and a short
paragraph that must still reserve three lines. Each also puts the text
frame `opening`, whose paragraph has the same drop cap, for
[root ADR 0510](../../docs/adr/0510-drop-caps-in-text-frames.md)
A1. Copy the fonts as below,
then run `golem build` in each project. The maintainer checks the letter
size and the adjacent lines in the PDFs. The projects also produce HTML
and EPUB, whose browser layout may differ from the PDFs.

`specimens/dakuten/horizontal/` and `vertical/` are two books of kana
with the voiced sound mark U+3099 of
[root ADR 0673](../../docs/adr/0673-kana-dakuten.md) A1: `[dakuten: ...]`
on kana without a precomposed character in the body font, which composes or
positions them, and the character style `substitute`, whose font draws the
substitute of the voiced sound mark after `ャ`. Copy the fonts as below,
and also the subset of Source Han Sans of golem-font in as
`fonts/substitute.otf`
(`cp ../../../../../modules/golem-font/test/fonts/SourceHanSans-Regular_subset.otf fonts/substitute.otf`),
then run `golem build` in each project. The maintainer checks the place
and the size of the voiced sound marks in the PDFs. They are not inputs
of the visual regression test.

What a page of these books shows is accepted by eye once, when its
reference is written (the pull request says what was looked at on each
page). The geometric properties of the same looks are checked by the
golem-driver test `SpecimenGeometrySpec`, from the composed result of
these books and of other inputs.

The fonts are not committed: the visual regression test and the tests
copy Noto Serif JP of `samples/kanikosen/fonts/` and Source Sans Pro of
golem-font in as `fonts/ja.otf` and `fonts/latin.otf`, as for the two
books above. The specimens are not in `scripts/determinism/hashes.txt`;
the references of the visual regression test keep their pages.

## Sources

- *The Tempest*: Project Gutenberg eBook #23042, the Cambridge edition
  (1863) edited by W. G. Clark and W. A. Wright. The play is in the public
  domain. The converter drops the Project Gutenberg header and licence,
  the transcriber's note, the footnotes and the textual notes; the result
  carries no Project Gutenberg trademark. Verse is set with `@style verse`. The
  source marks verse only by its line breaks, so the converter guesses it
  and takes a few short prose speeches whose lines all start with capitals
  for verse (two in Act I, Scene I).
- 『蟹工船』: 青空文庫 図書カード No.1465（底本「蟹工船・党生活者」新潮文庫）。
  著作権の保護期間は満了している。入力者、校正者と底本の情報は、青空文庫の
  ファイルにあるとおり `kanikosen.gm` の末尾に残している。

## The ten books of `pd/`

Each book is a Golem project like *The Tempest* and 『蟹工船』: the English books are set
horizontally on A5 in Source Serif, the Japanese books vertically on B6 in
Noto Serif JP, with the page grids of *The Tempest* and 『蟹工船』.
All ten are in the public domain in Japan and in the United States: every
author and translator died before 1968 (the Japanese term of fifty years
after death, extended for the nationals of the Allied Powers, ran out
before the term became seventy years on 2018-12-30), and every work was
published before 1931. The Project Gutenberg header and licence are
dropped (the result carries no Project Gutenberg trademark); the Aozora
Bunko colophon, with its typists, proofreaders and base edition, is kept
at the end of each Japanese book.

| Directory | Work | Source | Edition | Why it is hard to set | Converter |
|---|---|---|---|---|---|
| `merry-wives/` | *The Merry Wives of Windsor*, William Shakespeare | https://www.gutenberg.org/cache/epub/23044/pg23044.txt (eBook #23044) | the Cambridge edition (1863), ed. W. G. Clark, J. Glover and W. A. Wright | a play mostly in prose, which the verse guesser of `gutenberg-play` must leave alone; Doctor Caius's French English, Evans's Welsh English, a Latin lesson (IV. 1), songs | `gutenberg-play` |
| `frogs/` | *The Frogs*, Aristophanes, translated by Benjamin Bickley Rogers | https://www.gutenberg.org/cache/epub/7998/pg7998.txt (eBook #7998) | The Harvard Classics vol. 8 (1909), ed. Charles W. Eliot | a play in verse with abbreviated speakers (`XAN.`, `FR. and DIO.`), choruses indented deeper than the dialogue, long onomatopoeia (`Brekekekex`) | `gutenberg-text --verse --speakers` |
| `snark/` | *The Hunting of the Snark*, Lewis Carroll | https://www.gutenberg.org/cache/epub/13/pg13.txt (eBook #13) | The Millennium Fulcrum Edition 1.2 (first published 1876) | stanzas whose even lines are indented, an acrostic dedication, a prose preface with set-off quotations, two-line headings (Fit and title) | `gutenberg-text --verse` |
| `elements-of-style/` | *The Elements of Style*, William Strunk, Jr. | https://www.gutenberg.org/cache/epub/37134/pg37134.txt (eBook #37134) | Harcourt, Brace and Howe (1920) | examples printed in two columns (wrong and right), italic and bold terms, numbered rules, a contents list with page numbers, a word list | `gutenberg-text --two-columns --numbered-headings --bold-equals` |
| `nightmare-abbey/` | *Nightmare Abbey*, Thomas Love Peacock | https://www.gutenberg.org/cache/epub/9909/pg9909.txt (eBook #9909) | first published 1818; the Project Gutenberg text with Peacock's notes | notes at the end moved to footnotes, verse epigraphs, French and Latin quotations, chapters set as dialogues | `gutenberg-text --notes NOTES` |
| `koya-hijiri/` | 「高野聖」泉鏡花 | https://www.aozora.gr.jp/cards/000050/files/521_ruby_20582.zip（図書カード No.521） | 底本「ちくま日本文学全集　泉鏡花」筑摩書房 1991、初出「新小説」1900 | 2,600 を超えるルビ、仮名へのルビ、長い熟字訓、外字 | `aozora-prose` |
| `ichiaku-no-suna/` | 「一握の砂」石川啄木 | https://www.aozora.gr.jp/cards/000153/files/816_ruby_5621.zip（図書カード No.816） | 底本「日本文学全集12　国木田独歩　石川啄木集」集英社 1967、親本 東雲堂書店 1910 | 三行書きの短歌 551 首、献辞の字下げ、改ページ | `aozora-verse` |
| `haru-to-shura/` | 『春と修羅』宮沢賢治 | https://www.aozora.gr.jp/cards/000081/files/1058_ruby_4709.zip（図書カード No.1058） | 底本「宮沢賢治全集1」ちくま文庫 1986、初版 1924 | 行ごとに深さの違う字下げ、地付きの日付、二重括弧の外字、行右小書き、ドイツ語とローマ字の行、改ページと改丁 | `aozora-verse` |
| `taira-no-masakado/` | 「平将門」幸田露伴 | https://www.aozora.gr.jp/cards/000051/files/3199_ruby_6102.zip（図書カード No.3199） | 底本「筑摩現代文学大系3　幸田露伴　樋口一葉集」筑摩書房 1978、初出 1920 | 漢文の引用の返り点と送り仮名、くの字点（〳〵）、二の字点、旧仮名、外字 | `aozora-prose` |
| `ushiyama-hotel/` | 「牛山ホテル（五場）」岸田國士 | https://www.aozora.gr.jp/cards/001154/files/51829_ruby_47125.zip（図書カード No.51829） | 底本「岸田國士全集4」岩波書店 1990、親本 第一書房 1929、初出「中央公論」1929 | 戯曲。話者の名前と台詞のぶら下げ（天付き、折り返して一字下げ）、五字下げのト書き、熊本の方言への傍点、旧仮名 | `aozora-prose` |

### What the converters do not carry over

- `merry-wives`: `gutenberg-play` is the converter of *The Tempest*, unchanged
  (docs/adr/0023). In the list of characters, the braces that group two
  or three names are kept as `}` without their columns, and the
  footnote of the list and the title (`THE` / `MERRY WIVES OF WINDSOR.`)
  become items of the list.
- `frogs`: the source wraps some long lines of verse in the middle; a line
  is joined to the one before only when that one is 66 characters or
  longer and the line starts in lowercase, so some wraps remain.
  Stage directions in italic that span several blocks are italic only in
  the first.
- `snark`: the centred title lines are not centred (a paragraph style has no
  alignment); the contents list is kept as lines of verse.
- `elements-of-style`: the two columns become a table with an empty header
  row. The contents list loses its page-number column (each entry becomes a
  quotation ending with the page number). The word list of "Words often
  misspelled" (one word per line) becomes one paragraph.
- `nightmare-abbey`: Greek is transliterated in the source
  (`[Greek: philoschios]`) and stays so. The names of the speakers of the
  dialogues are paragraphs of their own, as in the source.
  No passage is marked as French or Latin, so they are hyphenated with
  the English patterns.
- Aozora Bunko (all five): gaiji given only by a JIS X 0213 plane-row-cell
  number, without a Unicode code point, become `〓` (6 in 高野聖, 7 in 一握の
  砂, 2 in 春と修羅, 14 in 平将門). 傍線, 行右小書き, 段階の小さな文字
  and ページの左右中央 are dropped and the text kept. The converters now
  write 地付き and 地からの字上げ as `[fill]` and `[aki Nzw]` (root ADR
  0491), but the committed sources were converted before and keep them
  dropped until they are converted again. Kaeriten and the okurigana of kunten are small characters in the
  line (`[style kunten: …]`), not at the lower left of the kanji. 同行見出し
  become bold.

## Fonts

*The Tempest* and 『蟹工船』 carry their fonts under `fonts/`, with their
licences, so each builds as it is (`golem build` in its directory).

- `samples/kanikosen/fonts/NotoSerifJP-Regular.otf`: Noto Serif CJK JP 2.003, the
  Japanese subset OTF from https://github.com/notofonts/noto-cjk (release
  `Serif2.003`, `12_NotoSerifJP.zip`), SHA-256
  `2c9a12dbd4f2408c4610c7ee84a108b62d7236c3775baed618c64d9cb44b2f04`.
  SIL Open Font License 1.1.
- `samples/tempest/fonts/SourceSerifVariable-Roman.ttf`: Source Serif, the test
  font of golem-font (variable; Golem uses its default instance).
  SIL Open Font License 1.1.

The ten books of `pd/` do not commit their fonts (`.gitignore`), to keep
34 MB of copies out of the repository. `scripts/fixtures/copy-fonts.sh`
copies the fonts and licences of `samples/kanikosen/` into the Japanese books and
those of `samples/tempest/` into the English ones; `fetch-public-domain.sh` runs it.

```sh
scripts/fixtures/copy-fonts.sh
cd examples/driver/pd/koya-hijiri && golem build
```

## Tests

The golem-driver tests check each book of `pd/` without errors (as
`golem check` does). With `GOLEM_PD_BOOKS=1` (only `1`; `0` or `yes` is as
if unset), they build every target of each book, check the PDF with qpdf
and its writing mode; this takes about 35 seconds for the ten. Without it,
the suite ends with a line of how many books were checked only.

```sh
GOLEM_PD_BOOKS=1 cabal test golem-driver --test-options='-p 0026'
```

## Standalone test data

The [driver test data](../../modules/golem-driver/test/fixtures/README.md) has the individual external figures and Unicode font subsets.
