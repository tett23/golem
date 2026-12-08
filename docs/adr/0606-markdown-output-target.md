# ADR 0606: Markdown の出力ターゲットを足す

Status: superseded-pending [{"part":"実装すること","by":[],"kind":"note","note":"golem-cli does not declare golem-markdown: it imports none of its modules, and docs/adr/0493-use-every-declared-golem-dependency.md forbids unused dependencies; golem-cli reaches it through golem-driver"}]

## 文脈

Golem の原稿を、ブログや GitHub などの Web の上で読ませたいことがある。
今の出力のうち、Web で読めるのは HTML である。
しかし、ブログの CMS や GitHub の README は Markdown を受け取るので、HTML のサイトをそのまま載せられない。
プレーンテキストの横書きの変種は、ブログなどへの転載に使うために作った（[golem-text ADR 0001](../golem-text/adr/0001-plain-text-output.md) の文脈）。
ただし、プレーンテキストは見出し、強調、リンク、表の形を持たない。

メンテナーは、2026-12-07 に、Golem の原稿を Markdown に変える出力ターゲットを足すと決めた。
Markdown の用途は、Web やブログで表示することである。
そのため、Markdown に無いもの（ルビ、圏点など）は、見た目を保つために、Markdown の中に HTML を書いて表す。
ただし、Golem の原稿のすべてを Markdown で表すことは目指さず、表せないものは落とす。
Markdown から Golem の原稿への変換は、[root ADR 0607](0607-import-markdown-as-golem-source.md) で決める。

## 調査した事項

手元の main（a3680942f84d7e5d09e65a427c0cce2514b1eb2e）で、次のことを確かめた。
このコミットは、まだ GitHub に push していない。
事実は、サブエージェントが file:line を添えて返したものと、自分で読んだ仕様書の行である。

- マニフェストの出力ターゲットは `Targets` で、キーは `pdf`、`pdf-screen`、`epub`、`html`、`text` の五つである（[Manifest.hs#L264-L278](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-project/src/Golem/Project/Manifest.hs#L264-L278)、[Manifest.hs#L707-L722](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-project/src/Golem/Project/Manifest.hs#L707-L722)）。
- ドライバの `Target` は `TargetHtml`、`TargetEpub`、`TargetText`、`TargetPdf`、`TargetPdfScreen` である（[Driver.hs#L275](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-driver/src/Golem/Driver.hs#L275)）。
  CLI の `--target` は `html|epub|text|pdf|pdf-screen` を受け取る（[Main.hs#L159-L162](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-cli/app/Main.hs#L159-L162)）。
- `golem build` は、`--target` を省くと四つのターゲットを作り、`pdf-screen` は `--target pdf-screen` を選んだときだけ作る（`docs/specifications.md` の「出力ターゲットとプラグインの宣言」の節）。
- プレーンテキストは golem-text の `renderText` が、HTML は golem-html の `renderHtml` が、評価と文書構造の確定を終えた `Book` から作る（[Text.hs#L86](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-text/src/Golem/Text.hs#L86)、[Html.hs#L557-L558](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-html/src/Golem/Html.hs#L557-L558)）。
  `Book` がフィルタとプラグインを当てた後のものであることは、仕様書のパイプラインの図から読んだだけで、コードでは確かめていない（未確認）。
- プレーンテキストは、原稿のファイルごとに一つのファイルを、`build/text/{vertical,horizontal}/` の下に原稿と同じ相対パスで書き、画像を写さない（[Driver.hs#L1679-L1702](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-driver/src/Golem/Driver.hs#L1679-L1702)）。
  HTML は、原稿のファイルごとに一つのページを `build/html/` に書き、画像を写す（[Html.hs#L564-L575](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-html/src/Golem/Html.hs#L564-L575)）。
- golem-text のライブラリは、golem-assemble、golem-bibliography、golem-doc、golem-numerals、golem-syntax に依存し、golem-driver が golem-text に依存する（[golem-text.cabal#L20-L29](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-text/golem-text.cabal#L20-L29)）。
- ブロックの構成子は [IR.hs#L158-L196](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-doc/src/Golem/Doc/IR.hs#L158-L196)、インラインの構成子は [IR.hs#L533-L583](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-doc/src/Golem/Doc/IR.hs#L533-L583) にある。
  それぞれをプレーンテキストと HTML がどう出すかは、[Text.hs#L153-L306](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-text/src/Golem/Text.hs#L153-L306) と [Html.hs#L914-L1650](https://github.com/tett23/golem/blob/a3680942f84d7e5d09e65a427c0cce2514b1eb2e/modules/golem-html/src/Golem/Html.hs#L914-L1650) にある。
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の `Unit` と `TextArt` は、04ce7cc1ca2245f2f6da27c980db79cd517d4c4c で IR に入った。
  golem-typeset は、`TextArt` を、`web` の画像が `images/golem-text-art/<n>.svg` の SVG である図版に置き換える（[TextArt.hs#L144-L164](https://github.com/tett23/golem/blob/04ce7cc1ca2245f2f6da27c980db79cd517d4c4c/modules/golem-typeset/src/Golem/Typeset/TextArt.hs#L144-L164)）。

## 実装すること

### ターゲットとパッケージ

出力ターゲット `markdown` を足す。

- マニフェストの `[targets.markdown]` で宣言する。キーは持たない。
- `golem build` は、`--target` を省いたとき、マニフェストに `[targets.markdown]` があれば Markdown も作る。無ければ作らない。
  そのため、今あるプロジェクトの `golem build` の出力は変わらない。
- `--target markdown` を選べば、マニフェストに `[targets.markdown]` が無くても作る。
- 新しいパッケージ golem-markdown を作り、Markdown を作る関数を置く。
  依存は golem-text と同じ golem-assemble、golem-bibliography、golem-doc、golem-numerals、golem-syntax とする。
  golem-driver と golem-cli は golem-markdown に依存する。

### ファイルと画像

- 原稿のファイルごとに一つの Markdown のファイルを、`build/markdown/` の下に、原稿と同じ相対パスで拡張子を `.md` に替えて書く。
- 図版の画像は、HTML の出力と同じ画像を、HTML の出力と同じ相対パスで `build/markdown/` の下に写す。
  `TextArt` は、この置き換えで画像の図版になるので、その SVG も写す。
- 方言は GitHub Flavored Markdown（GFM）とする。表、脚注、自動リンクは GFM の書き方を使う。
- 改行は LF とし、ファイルは改行で終える。
- 組み方向は横書きとする。縦書きの本でも、数の表記と注の印は、プレーンテキストの横書きの変種と同じにする。

### ブロック

| IR | Markdown |
| --- | --- |
| 段落 | 一つの段落を一行に書き、段落のあいだに空行を置く。字下げはしない |
| 強制改行 | 行末の `\` |
| 見出し | 階層の数の `#` と、プレーンテキストと同じ番号と題 |
| 箇条書きと番号付きのリスト | `- ` と `1. `。入れ子は外の項目の本文の始まりまで空白で下げる。番号付きのリストは、最初の項目の番号から始める |
| 定義リスト | 用語を `**` で囲んだ項目と、その下に下げた説明からなる箇条書き |
| 表 | GFM の表。キャプションは、プレーンテキストと同じ位置の段落にする |
| コードブロック | 中身の最も長いバッククォートの連なりより一つ長いフェンス。言語の名前を付ける。キャプション、ファイル名、差分の印、丸数字は、プレーンテキストと同じに書く |
| 図版（画像） | `![代替テキスト](画像のパス)` の段落と、その後のキャプションの段落 |
| 図版（Emet の図） | プレーンテキストと同じ一行の段落 |
| 目次 | 題の箇条書き。各項目は、その見出しを持つ Markdown のファイルへのリンクにする |
| 参考文献と、そのほかの一覧の出力 | プレーンテキストと同じ項目の箇条書き |
| 索引 | 出力しない |
| 区切り | テキストの区切りはその文字の段落、それ以外は `---` |
| テキストフレーム | 中の段落をそのまま並べる |
| 改ページ、ページの制御、パス、マスターページ、ページを隠す指定 | 出力しない |
| 黒塗りのブロック | プレーンテキストと同じ文字の段落 |

### インライン

| IR | Markdown |
| --- | --- |
| 文字 | 下の「エスケープ」の規則で書く |
| ルビ | `<ruby>親文字<rp>（</rp><rt>読み</rt><rp>）</rp></ruby>` |
| 圏点 | HTML と同じ `class` を持つ `<span>` |
| 文字スタイルの `strong` と `bold` | `**` で囲む |
| 文字スタイルの `italic` | `*` で囲む |
| 文字スタイルの `code` | 中身の最も長いバッククォートの連なりより一つ長いバッククォートで囲む |
| そのほかの文字スタイル、色、フォントの指定 | 中身だけ |
| 縦中横、正立欧文 | 中身だけ |
| 割注 | 全角の括弧（`（` と `）`）で囲んだ中身 |
| 数 | 横書きの数の文字列 |
| 相互参照 | 参照先の題を文字とし、参照先を持つ Markdown のファイルへのリンク。題の中の、Markdown の記法と重なる文字は、「エスケープ」の規則でエスケープする |
| ページ番号への参照 | 出力しない（HTML とプレーンテキストと同じ） |
| 脚注、章末の注、傍注 | GFM の脚注 `[^N]`。注の本文は、注を置いたファイルの末尾に `[^N]: 本文` として書く。N は注の番号 |
| 索引の印、一覧の項目の印 | 出力しない |
| 引用の印 | プレーンテキストと同じ文字 |
| 校正のコメント | dev のビルドでだけ、プレーンテキストと同じ文字 |
| アキ、詰め、行の中の寄せ、均等割り付け | プレーンテキストと同じ |
| 黒塗り | プレーンテキストと同じ文字 |
| リンク | `[文字](URL)`。文字が URL と同じなら `<URL>` |
| 言語 | `<span lang="言語">` |
| `Unit` | HTML と同じ `role="img"` と `aria-label` を持つ `<span>` |

### エスケープ

- 文字の中の、Markdown で意味を持つ ASCII の記号（`` \ ` * _ [ ] < > # + - . ! | ~ & ``）の前に `\` を置く。
  `.`、`#`、`+`、`-`、`!` は、行頭や `]` の後のように意味を持つ位置に限って置いてもよい。
- HTML の要素の中の文字は、`&`、`<`、`>`、`"` を文字参照にする。
- 表のセルの中の `|` は `\|` とする。

## 実装しないこと

- 縦書きの Markdown。
- Markdown のファイルを一つにまとめること。
- 見出しへのアンカーを付けること。アンカーの名前の作り方は表示する側（GitHub、CMS）ごとに違うので、相互参照と目次のリンクはファイルまでを指す。
- 圏点、割注、色などを CSS で表すこと。CSS を受け付けない表示先（GitHub など）があるためである。
- フロントマター（YAML など）を書くこと。

## 不変条件

- I1: 同じプロジェクトと同じ `golem` からは、同じバイト列の Markdown と同じ画像が出る。
- I2: Markdown のファイルの数と相対パスは、原稿のファイルの数と相対パス（拡張子を `.md` に替えたもの）に等しい。
- I3: 文字の IR を Markdown にし、CommonMark の規則で読み直すと、元の文字列に戻る。
- I4: 段落、見出し、リストの項目、表のセル、脚注は、それぞれ CommonMark と GFM の規則で同じ種類の要素として読める。
- I5: マニフェストに `[targets.markdown]` が無いプロジェクトの、`--target` を省いた `golem build` の出力は、この ADR の実装の前と等しい。
- I6: コードブロックとインラインのコードの中身は、CommonMark の規則で読み直すと、元の文字列に戻る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の原稿のファイル | 空の `.md` のファイル | I2 |
| 段落が一つの原稿 | その段落の一行と改行 | I2, I4 |
| `*`、`_`、`[`、`<`、`` ` ``、`\`、`|` を含む文字 | 読み直すと同じ文字列 | I3 |
| 行頭が `#`、`-`、`1.`、`>` の段落 | 見出し、リスト、引用にならず段落のまま | I3, I4 |
| バッククォート三つを含むコードブロック | フェンスがバッククォート四つになり、中身が戻る | I6 |
| バッククォートを一つ含むインラインのコード | 二つのバッククォートで囲み、中身が戻る | I6 |
| `|` を含む表のセル | セルが分かれない | I3, I4 |
| 注が二つある章 | `[^1]` と `[^2]` と、ファイルの末尾の二つの定義 | I4 |
| 同じプロジェクトを二度作る | 同じバイト列 | I1 |
| `[targets.markdown]` の無いプロジェクト | `build/markdown/` を作らない | I5 |

## 受けいれ条件

- A1: complex-horizontal の見本を Markdown にし、GitHub の Markdown の表示で、見出し、リスト、表、コード、脚注、ルビ、画像が崩れないことを目で確かめる。

## テスト設計

- I1: golem-driver のテストで、同じプロジェクトを二度作り、`build/markdown/` のすべてのファイルのバイト列を比べる。決定性のハッシュ（`scripts/determinism/`）に Markdown を足す。
- I2: golem-markdown のテストで、ファイルが 0、1、2 の本の出力のパスを比べる。
- I3、I4、I6: golem-markdown のテストに、CommonMark の読み手を置く。[root ADR 0607](0607-import-markdown-as-golem-source.md) の Markdown の解析を使い、出力を読み直した結果を比べる。Hedgehog で文字列を作り、境界の表の文字を必ず含める。
- I5: 既存の golden、決定性のハッシュが変わらないことを、既存のテストで確かめる。
- A1: 手で確かめる。

## トレードオフ

Markdown に無いものを HTML で書くので、HTML を受け付けない表示先では、タグが文字として見えることがある。
その代わりに、HTML を受け付ける表示先（GitHub、多くのブログ）では、ルビが組まれ、`lang` が残る。

相互参照と目次のリンクがファイルまでしか指さないので、長いファイルでは、読み手が見出しを探す必要がある。
その代わりに、表示先ごとのアンカーの作り方に依らずに、リンクが切れない。

## 参考文献

- [golem-text ADR 0001](../golem-text/adr/0001-plain-text-output.md)
- [root ADR 0602](0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)
- [root ADR 0607](0607-import-markdown-as-golem-source.md)
- [CommonMark Spec](https://spec.commonmark.org/)
- [GitHub Flavored Markdown Spec](https://github.github.com/gfm/)
