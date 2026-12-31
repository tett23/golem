# ADR 0666: LaTeX と TikZ と Markdown を共通の手順で原稿に変換する

Status: superseded [{"part":"数式と図の書き出し方","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"supplement"},{"part":"アルゴリズム（未対応の記法）","by":["docs/adr/0834-stop-builds-that-keep-unconverted-imports.md"]},{"part":"LaTeX 本文の変換範囲とプリアンブルの扱い","by":["docs/adr/0835-limit-latex-import-to-counted-commands.md"]}]

## 文脈

移行時に未知の環境や拡張が消えると、著者は欠落した位置を特定できない。

## 調査した事項

[現行仕様](../specifications.md#golem-import-markdown) は CommonMark と GFM の表、取り消し線、タスクリスト、自動リンクと脚注を扱う。
`root ADR 0619`（ローカルの `13acde283`、`docs/adr/0619-drop-the-markdown-round-trip-of-adr-0607.md`）は往復の保証を外した。

## 実装すること

### peg-hs で生成するパーサー

`現在の Markdown の読み取り`（ローカルの `13acde283`、`modules/golem-markdown/src/Golem/Markdown/Parse.hs`）を移行し、Markdown、LaTeX、TikZ のパーサーをすべて peg-hs から生成する。
[生成手順](../../scripts/gen-parser.sh) に Markdown.hpeg、LaTeX.hpeg、TikZ.hpeg を加え、固定した peg-hs で生成した Haskell とリポジトリの生成物を CI で照合する。
利用者の変換時には生成器を起動しない。
Markdown はブロックの後で参照定義を解決してインラインを読み、コードの中で拡張を認識しない。
LaTeX は環境名と引数の入れ子を追い、数式と TikZ はそれぞれの開始規則に委ねる。
拡張の開始記号を認識してから失敗した場合は通常の文字列に分解する前に外側の範囲を回復する。

### 入り口と中間表現

`golem import markdown INPUT --output OUTPUT` を保ち、`--dialect gfm` を既定、`--dialect zenn` を追加とする。
同じ入出力規則で `golem import latex` と `golem import tikz` を足す。
形式は明示し、内容から切り替えない。

変換では原文の位置を中間表現に残す。
UTF-8 の入力を原文のバイト区間付きで読み、段落、見出し、一覧、表、コード、数式、図、未変換の列にして一つの .gm 書き出し器へ渡す。
入力の不正は G10001 とし、既存ファイルには上書きしない。

| 入力 | 変換範囲 |
| --- | --- |
| GFM | `root ADR 0607`（ローカルの `13acde283`、`docs/adr/0607-import-markdown-as-golem-source.md`） の構文を保つ |
| Zenn | GFM に加えコードのファイル名をキャプション、message と alert を種別付きの注記、details を見出しと本文、数式を数式ブロックかインラインへ写す |
| LaTeX 本文 | section、subsection、subsubsection、emph、textbf、textit、itemize、enumerate、description、verbatim、footnote、label、ref、tabular の lcr 列と booktabs の三種の横罫を扱う |
| 拡張 | amsmath の揃え、amssymb の記号、unicode-math の書体、graphicx のローカル画像参照、hyperref の href と url を扱う |
| TikZ | tikzpicture の中身と options、tikzcd、pgfplots の axis を図の囲みへ写す |

Zenn の囲みは行頭の `:::message`、`:::message alert`、`:::details 見出し` と同数のコロンだけの終端で認識する。
外側のコロンの数が内側より多い場合だけ入れ子を認める。
message は「注」、alert は「注意」の文字を先頭に置いた段落、details は見出しと後続の本文にする。
未知の属性か終端の不足があれば囲み全体を保持する。
コードの開始行は言語名の後のコロンから行末までをファイル名として扱う。

数式のドル区切り、丸括弧と角括弧の TeX 区切りは出力側の記法へ直す。
数式と図の変換は root [ADR 0639](0639-math-notation-ir-and-packages.md) と root [ADR 0642](0642-tikz-drawings.md) の受理表に収まる単位だけとする。
図の代替文は入力順に対応させた `--figure-alt FILE` の UTF-8 JSON 文字列配列から得る。
指定のない図も変換し、空の alt と警告を残して組版前に追記を求める。
プリアンブルを評価せず、document 環境の外側は未変換として保持する。
本文だけの入力も受ける。

### アルゴリズム（未対応の記法）

未対応の命令は直後の対応が取れる引数群まで、環境と Zenn の埋め込みは外側のまとまりごと原文のまま .gm に書く。
空白、改行、バックスラッシュを変更せず、内側を再変換しない。
閉じない構文は残りを保ち、入力範囲と出力範囲、理由を警告する。
既存の Markdown 取り込みのうち未対応部分を落とす処理はこの規則で置き換える。
原文が .gm の命令として解釈され得るため、変換からビルドへ自動で進まず、該当範囲を確認対象にする。

アダプターは GFM と Zenn の拡張を対応する段落、表、数式などに整理し、プリアンブルを Preamble、その他の未対応範囲を Raw とする。
どちらも元のバイト列を出力し、[root ADR 0679](0679-verify-manuscript-conversion.md) の preamble と raw にそれぞれ対応付ける。
未変換の範囲の保存と走査の進行は [root ADR 0679](0679-verify-manuscript-conversion.md) の Lean モデルと照合する。

## 実装しないこと

TeX を実行せず、パッケージ、外部ファイル、埋め込み URL を取得しない。
変換前の組版結果との一致は保証しない。

## 型とデータ構造

未変換部分は入力のバイト列を直接参照する。

```text
Dialect = Markdown(Gfm | Zenn) | Latex | Tikz
Span = {start: Nat, end: Nat}
Block = {source: Span, value: Paragraph(Text) | Heading(Nat, Text)
        | Items(List<List<Block>>) | Table(List<List<Text>>) | Code(Text)
        | Math(Text) | Figure(Text, alt: Text) | Raw(Span) | Preamble(Span)}
Warning = {source: Span, output: Span, reason: Text}
```

## CLI の呼び出しとヘルプ

次の例で実行し、最後の行でヘルプを表示する。

```sh
golem import markdown article.md --dialect zenn --output article.gm
golem import latex paper.tex --output paper.gm --figure-alt alt.json
golem import tikz chart.tex --output chart.gm --figure-alt alt.json
golem import --help
```

ヘルプの文面を示す。

```text
使い方: golem import markdown INPUT --output OUTPUT [--dialect gfm|zenn] [--figure-alt FILE]
        golem import latex INPUT --output OUTPUT [--figure-alt FILE]
        golem import tikz INPUT --output OUTPUT [--figure-alt FILE]

  INPUT              UTF-8 の原稿（- は標準入力）
  --output OUTPUT    新しい .gm ファイル（- は標準出力）
  --dialect gfm|zenn Markdown の方言（既定は gfm）
  --figure-alt FILE  図の代替文を入力順に並べた JSON 文字列配列
  -h, --help  このヘルプを表示する
```

## 不変条件

- I1: 未変換区間の出力バイト列は入力の該当範囲と一致する。
- I2: 同じ形式と入力から同じ .gm と同じ順の警告を得る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 未知の入れ子 | 外側ごと保存 | I1 |
| プリアンブルだけ | 原文を保持 | I1 |
| GFM の既存表 | 現行と同じ変換 | I2 |
| Zenn の埋め込み | 取得せず保持 | I1, I2 |

## 受けいれ条件

- A1: 二形式の同じ段落と見出しが同じ .gm になり、未知の記法を警告位置から回収できる。

## テスト設計

`root_adr0666_a1_help` は上の実行例とヘルプを検査し、引数の不足と未知のオプションを拒むことを確かめる。

`root_adr0666_i2_grammar` は全開始規則の再生成、既存 GFM の結果と Zenn の優先順位を比較する。
`root_adr0666_i1_raw` は CRLF、未知の環境と命令、未閉鎖の囲みと未知の属性をバイト比較する。
四つのコロンの内側に三つのコロンの囲みを置き、両方が変換されることを確かめる。
`root_adr0666_i2_dialect` は同じ入力で方言を切り替える。
`root_adr0666_a1_convert` は対応する GFM、Zenn、LaTeX と単体の図の見本を変換し、警告と再解析した構造を照合する。

## トレードオフ

原文の回収を優先するため、未変換のあるファイルは手直しなしに組めるとは限らない。

## 参考文献

[GFM](https://github.github.com/gfm/) と [Zenn の Markdown 記法](https://zenn.dev/zenn/articles/markdown-guide)
