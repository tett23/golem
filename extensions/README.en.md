# extensions

This directory holds Emet functions that set kaomoji, ASCII art (pictures drawn with characters) and emoji shortcodes, and Emet filters that add sugar syntax ([root ADR 0602](../docs/adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md), [root ADR 0603](../docs/adr/0603-move-sugar-syntax-into-emet-filters.md)).
Golem does not make them built-in commands.
A project that uses them copies the files it needs and imports them.

## Files

| File | Contents |
| --- | --- |
| `kaomoji.emet` | `kaomoji`, which sets a kaomoji as one unit |
| `aa.emet` | `aa`, which makes the lines of its body a picture drawn with characters |
| `emoji.emet` | `emoji`, which replaces shortcodes such as `:tada:` with emoji |
| `emoji-names.emet` | The table of shortcodes and emoji that `emoji` looks up, made by `gen-emoji-names.sh` |
| `gemoji-LICENSE` | The MIT license of gemoji, from which the table is made |
| `gen-emoji-names.sh` | The script that makes `emoji-names.emet` from `db/emoji.json` of gemoji |
| `number-sugar.emet` | `number-sugar`, a filter that makes `##6##` the same number as `[number-text 6]` |
| `ruby-sugar.emet` | `ruby-sugar`, a filter that makes `東京((とうきょう))` a ruby |
| `emoji-sugar.emet` | `emoji-sugar`, a filter that makes `:tada:` in plain text an emoji. It uses `emoji.emet` and `emoji-names.emet` |

## Usage

Copy the files you use into `functions/` of your project.
`emoji.emet` imports `functions/emoji-names.emet`, so copy the two together.
In the manuscript, import the functions you use without a namespace.

```text
@import functions/kaomoji.emet { kaomoji }
@import functions/aa.emet { aa }
@import functions/emoji.emet { emoji }

[kaomoji: (´・ω・`)]
[kaomoji vertical=upright alt="喜ぶ顔": ヽ(°∀°)ノ]
[emoji: 完成しました :tada:]

@aa alt="こちらを見る猫"
:::
　　∧＿∧
　 （　´∀｀）
:::
```

`aa` makes a line of the picture of each line of the paragraphs of its body, split at forced line breaks, and of each line of the code blocks of its body.
In a manuscript in the newline style, each line of the body is a paragraph, so each line becomes a line of the picture.
To keep empty lines, and in a manuscript in the blank-line style, write the body as a code block (```).
The arguments and the behaviour of each function are in the section "[一塊のインラインと文字で描いた絵](../docs/specifications.md#一塊のインラインと文字で描いた絵)" of the specification.

## Filters of sugar syntax

The three filters add sugar syntax by rewriting the plain text of the document after the manuscript is evaluated.
The grammar of the Golem core does not know these notations.
To use one, copy its file into `functions/` of your project, and name it in `[[filters]]` of `manifest.toml` with the files it applies to.
`emoji-sugar.emet` imports `functions/emoji.emet`, so copy `emoji.emet` and `emoji-names.emet` with it.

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

| Filter | Notation it rewrites | What it leaves as written, with a warning |
| --- | --- | --- |
| `number-sugar` | `##N##` becomes the same number as `[number-text N]`, and `##N:S##` as `[number-text N style=S]`. `S` is `kanji`, `kanji-digits` or `tcy` | A form that does not fit although `##` is followed by a digit, another style name, a number out of range (G02350) |
| `ruby-sugar` | `base((reading))` becomes a ruby. The base is the longest run of kanji just before `((` | No kanji just before, or an empty reading (G02351) |
| `emoji-sugar` | `:name:` becomes an emoji, as with `emoji` | A name the table does not have (G02348) |

The filters have these limits.

- They rewrite only plain text. They do not rewrite inside character styles (including `[code: …]`), rubies, tate-chu-yoko or code blocks. They skip character styles because Emet cannot compare the names of character styles, so a filter cannot tell `[code: …]` from other character styles.
- A notation must be closed within one string. A notation with a command in the middle is not rewritten.
- A notation cannot use the characters that the parser reads first (`[`, `]`, `@`, `%`, `\` and so on).
- `golem fmt` and the LSP do not know the notations of the filters.
- A paragraph or heading that a filter rewrites has no label and no position in the manuscript. A warning is at the top of the file the filter applies to.
- A number that `number-sugar` makes does not go through the `[number-text]` command, so a plugin or function that overrides `number-text` does not apply to it.

How to write a filter is in the section "糖衣構文を足す" of the user manual.

## Regenerating the table of shortcodes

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
