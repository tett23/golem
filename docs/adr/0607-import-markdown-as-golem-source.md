# ADR 0607: Markdown を Golem の原稿に変換する

Status: superseded [{"part":"不変条件 の I6 と境界の表のルビの行","by":["docs/adr/0619-drop-the-markdown-round-trip-of-adr-0607.md"],"kind":"replace"},{"part":"テスト設計 の I6","by":["docs/adr/0619-drop-the-markdown-round-trip-of-adr-0607.md"],"kind":"replace"},{"part":"変換の表の「脚注の参照と定義」の行の K","by":["docs/adr/0854-name-imported-footnotes-after-their-markdown-labels.md"],"kind":"replace"}]

## 文脈

Markdown で書いた原稿を、Golem の原稿にして組みたいことがある。
ブログの記事、README、ほかのツールで書いた下書きは、Markdown で書かれていることが多い。

Golem の原稿のエディタ Aleph（[tett23/aleph](https://github.com/tett23/aleph)）は、Markdown を Golem の原稿に変える機能を持つ（[tett23/aleph ADR 0016](https://github.com/tett23/aleph/blob/86e7fb0fee9af802daea8c38a569f4ea1a881c38/docs/adr/0016-markdown-to-gm.md)）。
ただし、その変換は Aleph の中にあり、Golem のコマンドからは使えない。
また、その ADR は、Golem に Markdown を読み込むコマンドができたら、そちらへ移すとしている。

メンテナーは、2026-12-07 に、Markdown から Golem の原稿への変換を Golem に足すと決め、Aleph の実装を参考にしてよいとした。
Golem の原稿から Markdown への変換は、[root ADR 0606](0606-markdown-output-target.md) で決める。

## 調査した事項

Golem は、手元の main（a3680942f84d7e5d09e65a427c0cce2514b1eb2e、まだ GitHub に push していない）で確かめた。
Aleph は、86e7fb0fee9af802daea8c38a569f4ea1a881c38（origin/main に含まれる）で、サブエージェントが file:line を添えて返したものを使った。

### Golem

- `golem import aozora INPUT --output OUTPUT` は、青空文庫のテキストを Golem の原稿に変換する。出力先が既にあればエラーにし、変換を終えた原稿だけを出力先に置く（`docs/specifications.md` の「golem import aozora」の節、[root ADR 0541](0541-import-aozora-manuscripts-explicitly.md)）。
- Golem の記法のうち、Markdown と形が近いものは次のとおりである（`docs/markup.md`）。
  - 見出しは行頭の `#` から `######` までである。
  - 箇条書きは `- `、番号付きのリストは `+ ` で、入れ子は 2 つの空白で下げる。途中の番号から始めるには、項目の直前に `@number N` を置く。
  - 表は `|` の行で、二行目が区切りの行である。セルの結合とセルの中のブロックは扱わない。
  - コードブロックは、行頭の ```` ``` ```` の行から次の ```` ``` ```` の行までで、中身のエスケープは解釈しない。
  - 区切りは独立した行の `---` である。
  - 強制改行は、段落の行末の `\` である。
- 段落の区切り方には、空行の様式と改行の様式があり、既定は改行の様式である（`docs/markup.md` の「段落と改行」の節）。
  空行の様式では、段落の中の改行は文字を生まず、前後の行がそのままつながる。
  改行の様式では、一行が一つの段落になり、空行は無視される。
  そのため、一つの段落を一行に書き、段落のあいだに空行を置けば、どちらの様式でも同じ段落になる。
- エスケープは `\` だけで、本文の `[`、散文スロットの中の `]` と `|`、行頭の `#`、`-`、`+`、`=`、`@`、`|`、`%%`、独立した行の `---` をエスケープする（`docs/markup.md` の「エスケープ」と「区切り」の節）。
- インラインの記法のうち、変換に使うものは `[strong: ]`、`[italic: ]`、`[code: ]`、`[link "URL": 文字]`、`[ruby 読み: 親文字]`、`[note 名前]` と `@note 名前` である（`docs/markup.md`）。
  `@note` の本体には段落だけを置ける。
  どの `[note 名前]` も指さない `@note` は G02138、一つの `@note` を指す二つめ以降の `[note 名前]` は G02139 になる。
- `paragraph-styles.quote` は、組み込みの段落スタイルではない（`docs/specifications.md` の「組み込みの段落スタイル」の節に無い）。
- diagnostic のコードの段階の 2 桁のうち、`10` はどのコードも使っていない（`grep -c '^## G10' docs/diagnostics.md` が 0）。

### Aleph

- 変換は Markdown から Golem の原稿への片方向で、`markdown_to_gm` が行う（`src-tauri/src/mdgm.rs:363`）。
- 解析はクレートを使わない行単位の手書きで、CommonMark には従わない。リストの中の段落、引用の中のリストのような入れ子のブロックは扱わない（`src-tauri/src/mdgm/parser.rs:471-499`）。
- GFM のうち、取り消し線、タスクリスト、自動リンク、表を読む（[tett23/aleph ADR 0035](https://github.com/tett23/aleph/blob/86e7fb0fee9af802daea8c38a569f4ea1a881c38/docs/adr/0035-markdown-line-breaks-and-gfm.md)）。脚注、HTML、数式は読まない。
- 対応のない要素は、警告を出さずに落とす。リンクの URL、引用の印、取り消し線、水平線が落ちる（`src-tauri/src/mdgm.rs:250`、`:306`、`:326`）。
- エスケープは、`\` と `[` の前に `\` を置き、`%%` を `\%%` にし、段落の行頭の `#`、`-`、`+`、`=`、`@`、`|` の前に `\` を置く（`src-tauri/src/mdgm.rs:222-275`）。
- タスクリストの印は、項目の先頭の `☐ ` と `☑ ` にする（`src-tauri/src/mdgm.rs:311-315`）。
- ライセンスは MIT である（Aleph の `LICENSE`）。

## 実装すること

### コマンド

`golem import markdown INPUT --output OUTPUT` を足す。

- INPUT の Markdown を読み、Golem の原稿を OUTPUT に書く。INPUT が `-` なら標準入力から、OUTPUT が `-` なら標準出力に書く。
- 入力は UTF-8 とする。UTF-8 でない入力は G10001 のエラーとし、何も書かない。
- 出力先が既にあれば、`golem import aozora` と同じくエラーにし、何も書かない。
- 変換は、警告を出しても最後まで行う。diagnostics は、ほかのコマンドと同じ形で標準エラー出力に書く。エラーがあれば終了コード 1 とする。
- 解析と変換は、新しいパッケージ golem-markdown（[root ADR 0606](0606-markdown-output-target.md)）に置く。golem-markdown は、この変換のために golem-unicode に依存する。golem-cli はコマンドだけを持つ。

### 解析

Markdown は、CommonMark 0.31.2 と、GFM の表、取り消し線、タスクリスト、拡張の自動リンク、脚注の規則で読む。
解析は Haskell で書き、Markdown の解析のライブラリには依存しない。
Aleph の実装は参考にするが、入れ子のブロックを扱うために、CommonMark のブロックの解析の手順に従って書き直す。

### 変換

| Markdown | Golem |
| --- | --- |
| ATX と Setext の見出し | 同じ階層の `#` |
| 段落 | 一行の段落。ソフトな改行は、前と後の字がどちらも欧文（`CharClass` が `Western` か `Phonetic`）なら空白一つに、それ以外なら何も無しにしてつなぐ |
| 強制改行 | 行末の `\` |
| ブロックのあいだ | 空行一つ |
| 強調（`*`、`_`） | `[italic: ]` |
| 強い強調（`**`、`__`） | `[strong: ]` |
| コードスパン | `[code: ]` |
| フェンスと字下げのコードブロック | ```` ``` ```` と情報文字列の最初の語 |
| リンク（インラインと参照） | `[link "URL": 文字]`。リンクのタイトルは落とす |
| 自動リンク | `[link "URL"]` |
| 段落に一つだけ置いた画像 | `@figure パス alt="代替テキスト"` |
| 段落の中の画像 | 代替テキストの文字と G10003 |
| 箇条書き | `- `。入れ子は 2 つの空白 |
| 番号付きのリスト | `+ `。最初の番号が 1 でなければ、最初の項目の前に `@number N` |
| 項目の中の二つめ以降のブロック | 空行の後に、項目の深さで下げて置く |
| タスクリスト | 項目の先頭の `☐ ` と `☑ ` |
| 引用 | 中の段落ごとに、直前に `@style quote` を置く |
| 引用の中の段落でないブロック | 引用でないブロックとして置き、G10005 |
| 入れ子の引用 | 一段の引用として置き、G10006 |
| 表 | `|` の表。区切りの行の揃えは保つ |
| 主題の区切り（`***`、`---`、`___`） | `---` |
| 脚注の参照と定義 | 参照の位置に `[note fn-K]`、ファイルの末尾に `@note fn-K` と本体の段落。K は定義の現れた順の 1 からの番号 |
| 脚注の定義の中の段落でないブロック | 落とし、G10008 |
| どこからも参照されない脚注の定義 | 落とし、G10009 |
| 同じ脚注の二つめ以降の参照 | 落とし、G10010 |
| 取り消し線 | 中身だけと G10002 |
| `<ruby>親文字<rt>読み</rt></ruby>`（`<rp>` を含んでよい） | `[ruby 読み: 親文字]` |
| そのほかのインラインの HTML、HTML のブロック | エスケープした文字のままと G10004 |
| 文字参照（`&amp;` など） | その文字 |

### エスケープ

Markdown の文字から作った Golem の本文は、次のとおりにエスケープする。

- `\` は `\\`、`[` は `\[` にする。
- `%%` は `\%%` にする。
- 散文スロットの中（`[strong: ]`、`[link]` の文字、`@figure` の `alt` など）では、`]` と `|` の前に `\` を置く。
- 段落の行頭が `#`、`-`、`+`、`=`、`@`、`|` のときは、その前に `\` を置く。段落がちょうど `---` のときは `\---` にする。
- 行末の `\` は、強制改行と区別するために `\\` にする。

ルビの読み、リンクの URL、図版のパスのような、引用符で囲む引数の文字列は、Golem の文字列リテラルの規則でエスケープする。
コードブロックの中身は、エスケープしない。
ただし、中身に ```` ``` ```` で始まる行があると、Golem のコードブロックを閉じてしまうので、その行の前に空白を一つ足し、G10007 とする。

### 新しい diagnostic

段階の 2 桁 `10` を、Markdown の読み込みに使う。

- G10001（エラー）: 入力が UTF-8 でない。
- G10002（警告）: 取り消し線を、中身だけにした。
- G10003（警告）: 段落の中の画像を、代替テキストにした。
- G10004（警告）: HTML を、文字のまま置いた。
- G10005（警告）: 引用の中の段落でないブロックを、引用でないブロックにした。
- G10006（警告）: 入れ子の引用を、一段の引用にした。
- G10007（警告）: コードブロックの中の ```` ``` ```` で始まる行の前に、空白を足した。
- G10008（警告）: 脚注の定義の中の段落でないブロックを落とした。
- G10009（警告）: どこからも参照されない脚注の定義を落とした。
- G10010（警告）: 同じ脚注の二つめ以降の参照を落とした。

警告は、起きた箇所ごとに一つ出し、Markdown の行と列を指す。

## 実装しないこと

- フロントマター（YAML など）を読むこと。ファイルの先頭の `---` は、CommonMark の規則のとおりに主題の区切りか Setext の見出しとして読む。
- 数式、定義リスト、Wiki リンクなど、CommonMark と上の GFM の拡張に無い記法。
- `｜漢字《かんじ》` のような、Markdown の外のルビの記法。
- 複数のファイルをまとめて変換すること、`manifest.toml` を書き換えること。
- `@style quote` の段落スタイルを `style.toml` に足すこと。定義の無いプロジェクトでは、`golem check` が未定義の段落スタイルを報告する。
- Aleph の変換を、このコマンドに置き換えること。これは Aleph の側で決める。

## 不変条件

- I1: 同じ入力からは、同じバイト列の原稿と同じ diagnostics が出る。
- I2: 出力の原稿を `golem check` で解析すると、構文の段階（G01）の diagnostics は一つも出ない。
- I3: Markdown の文字（エスケープと文字参照を解いたもの）は、Golem の原稿の対応する位置の文字（エスケープを解いたもの）に等しい。
- I4: 段落、見出し、リストの項目、表のセル、コードブロックの数と順は、Markdown を CommonMark の規則で読んだものと、出力の原稿を Golem で読んだもので等しい。
- I5: 変換の表で diagnostic を出すと決めた要素は、現れるたびにちょうど一つ、決めたコードの diagnostic を出す。それ以外の要素では diagnostic を出さない。
- I6: [root ADR 0606](0606-markdown-output-target.md) の Markdown のうち、この ADR の変換で落とす要素を含まないものを変換し、それを Markdown にし、また変換すると、一度目の変換と同じ原稿になる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の入力 | 空の原稿、diagnostics なし | I1, I4 |
| 段落が一つ | 一行の段落 | I4 |
| `a\nb` の段落 | `a b` | I3 |
| `あ\nい` の段落 | `あい` | I3 |
| `# a` で始まる文字を含む段落（`\# a`） | `\# a` の段落 | I2, I3 |
| `[`、`]`、`\`、`%%`、`|` を含む強調 | エスケープした `[strong: ]` | I2, I3 |
| 段落の中の `---` だけの行（Setext の見出しにならない位置） | `\---` | I2, I3 |
| リストの項目の中の二つの段落とコードブロック | 下げた続きのブロック | I4 |
| 3 から始まる番号付きのリスト | `@number 3` と `+ ` | I4 |
| ```` ``` ```` で始まる行を含む、```` ```` ```` のコードブロック | 空白を足した行と G10007 一つ | I2, I5 |
| 取り消し線が二つ | G10002 二つ | I5 |
| 参照が二つある脚注の定義 | `[note fn-1]` 一つと G10010 一つ | I2, I5 |
| 参照されない脚注の定義 | 落とし、G10009 一つ | I2, I5 |
| `<ruby>漢字<rp>（</rp><rt>かんじ</rt><rp>）</rp></ruby>` | `[ruby かんじ: 漢字]` | I3, I6 |
| UTF-8 でない入力 | 何も書かず、G10001 一つ | I5 |

## 受けいれ条件

- A1: Aleph の `src-tauri/src/mdgm/parity.json` の Markdown を変換し、`golem check` で G01 の diagnostics が出ないことを確かめる。結果を Aleph の期待と並べ、違いがこの ADR のとおりであることを目で確かめる。

## テスト設計

- I1: golem-markdown のテストで、同じ入力を二度変換して比べる。
- I2: golem-cli のテストで、出力を golem-parser で解析する。Hedgehog で Markdown を作り、境界の表の入力を必ず含める。golem-parser は golem-markdown のライブラリの依存の閉包に無いので、golem-markdown のテストには置かない（[root ADR 0494](0494-no-golem-dependency-only-in-tests.md)）。
- I3、I4: golem-cli のテストで、Markdown の解析の結果と、出力の原稿の解析の結果を比べる。
- 解析: CommonMark の仕様の例（`spec.txt`）のうち、上の変換の表にある要素の例を、テストスイートの中で解析の結果を HTML にする関数を書いて照らす。仕様の例のファイルは、ライセンス（CC BY-SA 4.0）を添えてテストの入力に置く。
- I5: golem-markdown のテストで、境界の表の入力ごとに diagnostic のコードと数を比べる。
- I6: [root ADR 0606](0606-markdown-output-target.md) の実装の後に、golem-driver のテストで、Markdown の出力と変換を往復させる。
- A1: 手で確かめる。

## トレードオフ

Markdown の解析を自前で書くので、CommonMark の規則のすべてを正しく書くには手間がかかる。
その代わりに、依存を増やさず、Golem の diagnostics の決まり（一つの原因に一つのコード、起きた箇所ごとに出す）で、落とした要素を報告できる。

引用を `@style quote` にするので、`quote` を定義していないプロジェクトでは、変換の後に `golem check` が誤りを報告する。
その代わりに、引用であったことが原稿に残り、利用者が段落スタイルを足すだけで引用として組める。

## 参考文献

- [root ADR 0494](0494-no-golem-dependency-only-in-tests.md)
- [root ADR 0541](0541-import-aozora-manuscripts-explicitly.md)
- [root ADR 0606](0606-markdown-output-target.md)
- [tett23/aleph ADR 0016](https://github.com/tett23/aleph/blob/86e7fb0fee9af802daea8c38a569f4ea1a881c38/docs/adr/0016-markdown-to-gm.md)
- [tett23/aleph ADR 0035](https://github.com/tett23/aleph/blob/86e7fb0fee9af802daea8c38a569f4ea1a881c38/docs/adr/0035-markdown-line-breaks-and-gfm.md)
- [CommonMark Spec 0.31.2](https://spec.commonmark.org/0.31.2/)
- [GitHub Flavored Markdown Spec](https://github.github.com/gfm/)
