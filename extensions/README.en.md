# extensions

This directory gathers Golem's sample Emet functions, Emet filters, plugins written in Rust and grammars that colour code in one place ([root ADR 0604](../docs/adr/0604-gather-samples-in-extensions-and-add-kunojiten.md), [root ADR 0887](../docs/adr/0887-share-colouring-grammars-in-extensions.md)).
The same document in Japanese is [README.md](./README.md).

## About this directory

The samples here are not built into Golem.
A user picks the samples they need and adds them to their own project.
The commands and the grammar of the Golem core stay the same without them.

There are three kinds of samples: Emet functions, plugins, and grammars that colour code.
Emet functions (extension `.emet`) are what the people who make books at a publisher or an editorial office, and typesetting operators, write for their own books (appendix J "関数を書く言語 Emet" of the user manual).
Functions have no way of distribution, so to use one, copy its file into the project.
Plugins (extension `.wasm`), on the other hand, are what programmers make and hand to others to use.
A plugin is loaded by declaring its URL or path in `manifest.toml` (chapter 10 "プラグイン" of the user manual).
A grammar (extension `.hpeg`) colours the code blocks of a language that Golem has no colours for; to use one, copy its file into the project ([root ADR 0887](../docs/adr/0887-share-colouring-grammars-in-extensions.md)).

Emet is an experimental feature during Golem 1.x.
A version that raises the second number may break the functions here.

The directory is laid out as follows.

- At the top: every Emet sample (`.emet`) and the built plugins (`<name>.wasm`).
- In `grammars/`: the grammars that colour code, with the samples of their tests in `grammars/test/`.
- In a directory `<name>/`: each crate of a Rust plugin, the shared crate `ruby-common`, and `golem-plugin-sdk`, the helper crate plugins are written with.
- At the top: `Cargo.toml`, `Cargo.lock` and `rust-toolchain.toml` of the Cargo workspace, `build.sh`, `rustc-wrapper.sh` and `rustc-wrapper-test.sh`, which build the plugins, and `gen-emoji-names.sh`, which makes the table of emoji shortcodes.
- At the top: the license texts, each named after its sample (`gemoji-LICENSE`).

A sample project of a book is in [`samples/emet-generative-art/`](../samples/emet-generative-art/).
It is a book of figures drawn by Emet functions, and an example of keeping functions inside a project.

## The samples

### Emet functions

These are functions that a manuscript calls as commands.
None of them reads files (`<file …>`) or uses effects of the driver, so `[functions.requires]` of `manifest.toml` is not needed.
All of them are under the [MIT License](../LICENSE), as the code of the repository.

| File | What it does | Example in a manuscript | Setup |
| --- | --- | --- | --- |
| `kaomoji.emet` | `kaomoji`, which sets a kaomoji as one inline unit, with no line break inside | `` [kaomoji: (´・ω・`)] `` | `@import functions/kaomoji.emet { kaomoji }` |
| `aa.emet` | `aa`, which makes the lines of its body a picture drawn with characters (ASCII art). The picture does not wrap and shrinks when it does not fit | `@aa alt="こちらを見る猫"` and a body | `@import functions/aa.emet { aa }` |
| `emoji.emet` | `emoji`, which replaces shortcodes such as `:tada:` with emoji | `[emoji: 完成しました :tada:]` | `@import functions/emoji.emet { emoji }`. Copy `emoji-names.emet` too |
| `emoji-names.emet` | The table of shortcodes and emoji that `emoji` looks up, made by `gen-emoji-names.sh` | Not called from a manuscript | Copy it with `emoji.emet`. The table is under the MIT License of gemoji (`gemoji-LICENSE`) |
| `kunoji.emet` | `kunoji`, which returns the two characters of the kunojiten: `〳〵` without an argument, and, given `voiced`, `〴〵` with the voiced sound mark | `いよいよ[kunoji]`, `さまざま[kunoji voiced]` | `@import functions/kunoji.emet { kunoji }` |
| `numbers.emet` | `commas` (a comma every three digits), `withUnits` (the form "1億2345万6789"), `yen` (amounts of money), and `kanji` (kanji numerals with place values), which the other files use | `[numbers.yen 1980]` | `@import functions/numbers.emet * as numbers` |
| `dates.emet` | `wareki` (Japanese era years), `year-both` ("2026（令和8）年"), `isoDate` (an ISO 8601 date as "2026年11月8日"), `isoWareki` (an ISO 8601 date in the Japanese era) | `[dates.wareki 2026]` | `@import functions/dates.emet * as dates`. Copy `numbers.emet` too |
| `colophon.emet` | `isbn` (an ISBN with its check digit computed and checked), `price` ("定価1,980円（本体1,800円＋税10%）"), `edition` ("初版第3刷"), `issued` (the line of issue), `printings` (the paragraphs of the history of printings) | `[colophon.price 1800]` | `@import functions/colophon.emet * as colophon`. Copy `numbers.emet` and `dates.emet` too |
| `text.emet` | `zenkaku` (half-width letters and digits to full-width), `mama` (the ruby "ママ"), `epigraph` (the paragraphs of an epigraph) | `[text.mama: 云う]` | `@import functions/text.emet * as text`. `epigraph` needs paragraph styles in `style.toml` ("Usage" below) |

The usage and the results of each function of `numbers.emet`, `dates.emet`, `colophon.emet` and `text.emet` are in the comment before the function in its file.
The arguments and the behaviour of `kaomoji`, `aa`, `emoji` and `kunoji` are in the sections "[一塊のインラインと文字で描いた絵](../docs/specifications.md#一塊のインラインと文字で描いた絵)" and "[extensions の関数](../docs/specifications.md#extensions-の関数)" of the specification.
The command that sets numbers in kanji is in the sample plugin `kansuji`, and the filter that gives the first occurrence of a word a ruby is in `first-ruby`, so the sample functions do not have them.

### Emet filters

These filters rewrite the plain text of the document after the manuscript is evaluated.
The three other than `auto-tcy-digits.emet` add sugar syntax, and the grammar of the Golem core does not know these notations.
All of them are under the [MIT License](../LICENSE).

| File | What it does | Example in a manuscript | What it leaves as written, with a warning |
| --- | --- | --- | --- |
| `number-sugar.emet` | `number-sugar`. `##N##` becomes a call of `[number-text N]`, and `##N:S##` a call of `[number-text N style=S]`. `S` is a name that starts with a lowercase letter, followed by lowercase letters, digits and `-`. An unknown style name (G02162) and a number out of range (G02091) are errors of `number-text` | `令和##6##年` | A form of the number or the style name that does not fit although `##` is followed by a digit (G02350) |
| `ruby-sugar.emet` | `ruby-sugar`. `base((reading))` becomes a ruby. The base is the longest run of kanji just before `((` | `東京((とうきょう))` | No kanji just before, or an empty reading (G02351) |
| `emoji-sugar.emet` | `emoji-sugar`. `:name:` in plain text becomes an emoji, as with `emoji`. It uses `emoji.emet` and `emoji-names.emet` | `完成しました :tada:` | A name the table does not have (G02348) |
| `auto-tcy-digits.emet` | `auto-tcy-digits`. In vertical paragraphs without inline markup, sets standalone pairs of ASCII digits in tate-chu-yoko. It does nothing in horizontal text | `第12回、09巻` | None |

To use a filter, write its file, its name and the manuscripts it applies to in `[[filters]]` of `manifest.toml` ("Usage" below).

### Plugins

These are plugins written in Rust, whose built `.wasm` are at the top of this directory.
The releases of Golem carry the same `.wasm`.
All of them are under the [MIT License](../LICENSE).
The copyright notices and license documents of the crates.io crates and of the Rust standard library that the `.wasm` hold are in [`licenses/plugins/`](../licenses/plugins/), and a release carries them as `golem-plugins-licenses-<tag>.tar.gz`.
When you hand a `.wasm` to others, hand these with it.

| File | What it does | Example in a manuscript | Setup |
| --- | --- | --- | --- |
| `kansuji.wasm` | Overrides `number-text` and sets the numbers of a vertical book in kanji, decimals and fractions included | `[number-text 123]` | `overrides = ["number-text"]` |
| `tsv-table.wasm` | The block command `@tsv-table`, which makes a TSV given as data the same table as `@table` | `@tsv-table sales align=left,right` | `data = { sales = "data/sales.tsv" }` |
| `glossary.wasm` | Sends the word of `[term: word]`, with its reading and definition looked up in a TSV, to the glossary channel `glossary` | `[term: 組版]` and `@channel glossary` | `data = { terms = "data/terms.tsv" }` |
| `auto-tcy.wasm` | The filter `auto-tcy`, which sets two-digit numbers and marks such as `!?` of the plain text of a vertical book in tate-chu-yoko | `第12回!?` | `plugin` and `filter` in `[[filters]]`. `data = { config = "auto-tcy.conf" }` can be left out |
| `first-ruby.wasm` | The filter `first-ruby`, which gives a ruby only to the first occurrence in each file of a word of `words` | Words of the plain text | `[[filters]]` and `data = { words = "data/words.tsv" }` |
| `sou-ruby.wasm` | The filter `sou-ruby`, which gives every kanji of the text a ruby. The readings come from `words` and a Lindera dictionary | Kanji of the plain text | `[[filters]]`, and `data` with `words` and the dictionary. The user provides the dictionary |
| `lookup.wasm` | `[lookup: key]` returns the value of the key in the TSV of the data `table` (lines of a key, a tab and a value) | `[lookup: 組版]` | `data = { table = "data/words.tsv" }` |
| `bar-chart.wasm` | The block command `@bar-chart`, which makes the non-negative integers of one column of a TSV a figure of an SVG bar chart | `@bar-chart sales column=2 alt="売上"` | `data = { sales = "data/sales.tsv" }` |
| `dollar-math.wasm` | Lets a formula be written as `$…$` and `$$…$$` | `半開区間 $[0,1)$` | `[plugins.dollar-math]` alone |

The arguments, the forms of the data and the diagnostics of each plugin are in the section "[見本のプラグイン](../docs/specifications.md#見本のプラグイン)" of the specification and in chapter 10 of the user manual.

### Grammars that colour code

These are grammars of languages that are not built into Golem.
All of them are under the [MIT License](../LICENSE).
The release archives of Golem hold the same files and the license in `share/golem/grammars/`.

| File | Language | Written from |
| --- | --- | --- |
| `grammars/nim.hpeg` | Nim | The chapter on lexical analysis of the [Nim Manual](https://nim-lang.org/docs/manual.html) 2.4.4 |

## Usage

### Using the Emet functions and filters

Copy the `.emet` you use into `functions/` directly under the folder of your project.
The paths of `import` are relative to the folder of the file that writes them, and the files point at each other as in `./numbers.emet`.
Therefore, the files work in any folder without a change to the `import` lines, as long as the files used together are in the same folder.
Copy the files that are imported (`emoji-names.emet`, `numbers.emet`, `dates.emet`, `emoji.emet`) with the files that use them.

A manuscript imports them with `@import`.
The next manuscript imports the functions without a namespace.

```text
@import functions/kaomoji.emet { kaomoji }
@import functions/aa.emet { aa }
@import functions/emoji.emet { emoji }
@import functions/kunoji.emet { kunoji }

[kaomoji: (´・ω・`)]
[kaomoji vertical=upright alt="喜ぶ顔": ヽ(°∀°)ノ]
[emoji: 完成しました :tada:]
いよいよ[kunoji]、さまざま[kunoji voiced]

@aa alt="こちらを見る猫"
:::
　　∧＿∧
　 （　´∀｀）
:::
```

`aa` makes a line of the picture of each line of the paragraphs of its body, split at forced line breaks, and of each line of the code blocks of its body.
In a manuscript in the newline style, each line of the body is a paragraph, so each line becomes a line of the picture.
To keep empty lines, and in a manuscript in the blank-line style, write the body as a code block (```).

A manuscript that imports with a namespace calls a function with the name after `as` in front.
The next manuscript is of a project that separates paragraphs with blank lines (`paragraph-separator = "blank-line"`).

```text
@import functions/colophon.emet * as colophon

[colophon.issued "2026-11-08"]

[colophon.isbn 978-4-00-310101]

[colophon.price 1800]
```

The three paragraphs are set as follows (all of them are examples in `colophon.emet`).

```text
2026年11月8日　初版第1刷発行

ISBN978-4-00-310101-8

定価1,980円（本体1,800円＋税10%）
```

`epigraph` of `text.emet` uses the paragraph styles `epigraph` and `epigraph-source`, so define the two in `style.toml`.

```toml
[paragraph-styles.epigraph]
indent = "2zw"

[paragraph-styles.epigraph-source]
align = "right"
```

To use a filter, copy its `.emet` into `functions/`, and name it in `[[filters]]` of `manifest.toml` with the manuscripts it applies to.
When two or more filters are written, they apply in the order they are written.
`emoji-sugar.emet` imports `emoji.emet`, so copy `emoji.emet` and `emoji-names.emet` with it.

```toml
[[filters]]
function = "functions/number-sugar.emet"
filter = "number-sugar"
files = ["chapters/01.gm"]

[[filters]]
function = "functions/ruby-sugar.emet"
filter = "ruby-sugar"
files = ["chapters/01.gm"]

[[filters]]
function = "functions/emoji-sugar.emet"
filter = "emoji-sugar"
files = ["chapters/01.gm"]
```

The filters have these limits.

- They rewrite plain text, including plain text inside character styles. However, they do not rewrite inside `[code: …]` and `[style code: …]`, rubies, tate-chu-yoko or code blocks.
- A notation must be closed within one string. A notation with a command in the middle is not rewritten.
- A notation cannot use the characters that the parser reads first (`[`, `]`, `@`, `%`, `\` and so on).
- `golem fmt` and the LSP do not know the notations of the filters.
- `number-sugar` calls `number-text` with `Inline.call`, so it has the Emet requirement `command` and cannot be shipped as a wasm plugin as it is.

A paragraph, heading or note that a filter rewrites keeps the label and the position in the manuscript of the original node, so a reference to the label still points at the original node.
A warning or an error is at the range where the notation is written.
A number of `number-sugar` goes through name resolution like the `[number-text]` command, so a plugin or an `@import` function that overrides `number-text` applies to it.

By the terms of the [MIT License](../LICENSE), attach the copyright notice and the permission notice ([`LICENSE`](../LICENSE)) to the files you copy.
The sources of the manuals (`manual/`) are under CC0 1.0, but the functions here are programs that run in the projects they are copied into, so they are treated as code.

### Using the plugins

A `.wasm` of a plugin can be named in two ways.
One is to name a `.wasm` of a release of Golem with `url` in `manifest.toml`.
`golem plugin lock` writes its SHA-256 into `plugins.lock`, and `golem plugin fetch` puts it in the cache.

```toml
[plugins.kansuji]
url = "https://github.com/tett23/golem/releases/download/<version>/kansuji.wasm"
overrides = ["number-text"]
```

The other is to copy the `.wasm` into the project and name it with `path`.
This way needs neither `plugins.lock` nor the cache.

```toml
[plugins.kansuji]
path = "plugins/kansuji.wasm"
overrides = ["number-text"]
```

A plugin of filters also needs `plugin` and `filter` in `[[filters]]`.

```toml
[[filters]]
plugin = "auto-tcy"
filter = "auto-tcy"
files = ["chapters/01.gm"]
```

### Using the delimiters of formulas

`dollar-math.wasm` needs only its entry in `[plugins]`, and no `[[filters]]`.

```toml
[plugins.dollar-math]
path = "plugins/dollar-math.wasm"
```

A manuscript can then have a formula in a line as `$…$`, and a formula on lines of its own as `$$…$$`.

```text
半開区間 $[0,1)$ の長さは $1$ で、値段は \$5 である。

$$
\int_0^1 f(x)\,dx
$$
```

In a book with this plugin, a `$` that is a character of the text is written `\$`.
`値は $5 と $6` has a formula between the two prices.
A `$` in code needs no escape.
A fence of `math` or `tikz` needs `@math` before it in such a book too.

### Using a grammar that colours code

1. Copy the grammar of the version of golem you use into the project, from `share/golem/grammars/` of the archive or from `extensions/grammars/` of the same tag on GitHub.
2. In `[code.grammars]` of `style.toml`, write the name of the language as the code blocks have it, and the path of the copy.

```toml
[code.grammars]
nim = "grammars/nim.hpeg"
```

`[code.colors]` sets the colours, as for every other language.
If another version of golem reports that it cannot read the grammar (G03447), replace the copy with the grammar of that version.
When you hand out the project, include the license of the grammar ([LICENSE](../LICENSE)).

## Making your own

### Inline and block commands of Emet

A function that a manuscript calls has `inline` (an inline command) or `block` (a block command) after `pub` in its signature.
The kinds of its arguments (positional arguments, variable arguments `Varargs`, keyword arguments, a prose slot, a body) follow from the types of its signature.

```haskell
import Golem.Inline
import Golem.Block

-- 散文スロットの中身を【】で囲む
pub inline boxed :: Inlines -> Inlines
boxed xs = Inline.text "【" ++ xs ++ Inline.text "】"

-- 確かめる項目の一覧
pub block checklist :: Varargs String -> Blocks
checklist items = Block.bullets (List.map item items)

item :: String -> Blocks
item s = Block.paragraph (Inline.text ("□ " ++ s))
```

Names specific to Golem, such as `Inline`, `Block`, `Inlines` and `Blocks`, are in the Golem library, and a file can use them only when a line such as `import Golem.Inline` imports them; by convention such lines go at the head of the file ([root ADR 0616](../docs/adr/0616-import-the-golem-library-of-emet-explicitly.md)).
Using them without the import is E02110.

How to write them is in chapter 11 "Emet 入門" and appendix J "関数を書く言語 Emet" of the user manual.
The rules of the language are in [docs/golem-emet/specifications.md](../docs/golem-emet/specifications.md).
`kunoji.emet` is a short example that takes positional arguments as `Varargs String`.

### Emet filters

A filter is a function with `pub filter` in its signature that takes the document (`Blocks`) of one manuscript file after its evaluation and returns the rewritten document.
How to write one is in the section "糖衣構文を足す" of chapter 11 of the user manual.
`number-sugar.emet`, `ruby-sugar.emet` and `emoji-sugar.emet` are examples that look for a notation in the strings of plain text and replace it.

### Making a plugin with Rust and the SDK

In Rust, a plugin is written with the helper crate `golem-plugin-sdk`.
`golem-plugin-sdk` has the reading and writing of CBOR, the types of the semantic IR, the types of requests and responses, and the macro `export_plugin!` that exports the functions, and depends on no other crate.
A sample plugin is added as follows.

1. Make a crate in `extensions/<name>/`, with `"cdylib"` in `crate-type` of its `Cargo.toml`. Its package name is the name of the directory.
2. Add the name of the directory to `members` of `extensions/Cargo.toml`.
3. Build `extensions/<name>.wasm` with `sh extensions/build.sh`, and commit it with `Cargo.lock`.
4. When the dependencies (`Cargo.lock`) or the version of the toolchain change, rewrite `licenses/plugins/` with `sh scripts/plugin-licenses.sh` and commit it with them.

The calling convention of plugins, the forms of CBOR, and how to build and check a plugin are in chapter 5 "プラグインを書く" of the developer manual.
How to use plugins is in chapter 10 "プラグイン" of the user manual.

### Tests of the sample functions

In `numbers.emet`, `dates.emet`, `colophon.emet` and `text.emet`, a line `-- >>> ` of the comment before a function is an example of a call, and the comment lines after it are the plain text that the example sets.
A test of golem-driver ([`modules/golem-driver/test/FunctionLibrarySpec.hs`](../modules/golem-driver/test/FunctionLibrarySpec.hs)) sets each example as a chapter of its own and checks that the plain text is as the example says.
Each function that a manuscript can call (`pub inline`, `pub block`, `pub fn`) must have at least one example.
The test also checks that every file is as `golem fmt` formats it and that `golem lint` reports nothing.

```sh
cabal test golem-driver:test:golem-driver-cli-test --test-option=-p --test-option='/functions of the repository/'
```

The tests of golem-driver check the other samples (`KaomojiAaEmojiSpec.hs`, `SugarFiltersSpec.hs`, `KunojiSpec.hs`, `PluginsSpec.hs`).

### Writing a grammar that colours code

A grammar of a language that is missing can be contributed in a pull request.
The section "[足した言語の色分け](../docs/specifications.md#足した言語の色分け)" of the specification tells how to write one.

1. Write the grammar in `extensions/grammars/<name>.hpeg`, with the `<name>` of the [list of sources](../docs/research/highlight-language-sources.md). Its first three lines are these comments.

   ```text
   # SPDX-License-Identifier: MIT
   # Copyright (c) <year> <author>
   # Source: <name, version and URL of the official document>
   ```

2. Write a sample of code in `extensions/grammars/test/<name>.txt` and its tokens in `extensions/grammars/test/<name>.tokens`. The latter has one line for each token: its kind, a tab and its text. The kind of a token without one is `-`, and an empty line ends each line of the sample. With an empty `.tokens` file, the test prints the actual tokens in this form. Check each of them before you copy them, remove the indentation the test runner adds to every line, and restore the empty lines at the end.
3. Add the grammar to the tables of this document and of `README.md`.
4. Run the tests below.

```sh
cabal test golem-highlight:test:golem-highlight-extensions-test
sh scripts/ci/grammar-headers.sh extensions/grammars/*.hpeg
```

Write a grammar only from the official specification and documents of the language ([root ADR 0856](../docs/adr/0856-colour-code-with-peg-hs-grammars.md)).
Do not look at or copy the definitions or grammars of other tools, whatever their license.
The pull request lists the documents consulted and says that no definition of another tool was looked at.
A grammar whose author cannot say so is not accepted.

## Regenerating

### Regenerating the table of shortcodes

The table is made from `db/emoji.json` of GitHub's [gemoji](https://github.com/github/gemoji).
The current table was made from `db/emoji.json` at commit fadaeaf1f1a9be82b321316a6c5502e43138b2f6.
Regenerating it needs `jq` and the GitHub CLI (`gh`).

1. Fetch `db/emoji.json` and `LICENSE` of the commit to use.

   ```sh
   commit=fadaeaf1f1a9be82b321316a6c5502e43138b2f6
   gh api -H "Accept: application/vnd.github.raw" "repos/github/gemoji/contents/db/emoji.json?ref=$commit" > /tmp/emoji.json
   gh api -H "Accept: application/vnd.github.raw" "repos/github/gemoji/contents/LICENSE?ref=$commit" > extensions/gemoji-LICENSE
   ```

2. When you change the commit, set `COMMIT` of `gen-emoji-names.sh` and the commit in this document to the same value.
3. Write the table.

   ```sh
   sh extensions/gen-emoji-names.sh /tmp/emoji.json > extensions/emoji-names.emet
   ```

The script writes the reason to the standard error and exits with code 1 when an alias has a character other than lowercase letters, digits, `_`, `+` and `-`, when an alias appears twice, or when an emoji string has `"` or `\`.

### Rebuilding the .wasm of the plugins

The `.wasm` are built with the toolchain of the version that `rust-toolchain.toml` pins.
With rustup, the first `cargo` installs that version and the target `wasm32-unknown-unknown`.

```sh
sh extensions/build.sh          # build every plugin and copy it to <name>.wasm
sh extensions/build.sh --check  # fail when what it builds differs from the committed .wasm
```

`build.sh` replaces the paths of the sources with a fixed string, so it builds the same bytes wherever it runs.
The fixed string is still `/golem/plugins`, from the time the workspace was in `plugins/`.
Therefore, the bytes of the `.wasm` did not change when the workspace moved to `extensions/`.
The `plugins` job of CI runs the tests of the crates, `rustc-wrapper-test.sh`, `build.sh --check` and `scripts/plugin-licenses.sh --check`.
