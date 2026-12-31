# ADR 0856: コードの色分けを peg-hs の文法から生成し、skylighting を外す

Status: superseded-pending [{"part":"1 節の、すべての文法からコードを生成すること","by":["docs/adr/0873-read-colouring-grammars-at-run-time.md"]},{"part":"4 節の、第二段で 150 件を足すこと","by":["docs/adr/0873-read-colouring-grammars-at-run-time.md"]},{"part":"7 節の、G04109 のメッセージ","by":["docs/adr/0873-read-colouring-grammars-at-run-time.md"]}]

## 文脈

golem は、コードブロックの色分けに Haskell のライブラリ `skylighting` を使う。
`skylighting` のライセンスは GPL-2.0 で、`golem` の実行ファイルに静的に組み込まれる。
一方、golem のライセンスは MIT で、配布物の説明も、実行ファイルを MIT で配布すると書いている。

[root ADR 0202](0202-packages-that-do-not-build-for-wasm.md) は、`skylighting` が GPL であることを記録したが、扱いを決めなかった。
v1 を出す前に、GPL のコードを実行ファイルから外す。

メンテナーは、すべての言語の字句を peg-hs の文法で定義し、色分けのコードをそこから生成すると決めた。
この ADR は、文法の書き方、生成したコードの持ち方、言語を足す順序を決める。

色分けを頼む言語に定義が無いとき、golem は何も知らせずに色の無いコードを組む。
移る途中では使える言語が減るので、色が付かないことを警告で知らせる。

## 調査した事項

golem は [972530be6](https://github.com/tett23/golem/tree/972530be6885faae4e9008a94b9f412d749008c9)、peg-hs は [b4d5179](https://github.com/tett23/peg-hs/tree/b4d51798e4fbe344ccf54e8e5231fa6a3d793d49) で確かめた（2026-12-30）。

### 今の依存

- 使っているのは golem-html の [Html.hs](https://github.com/tett23/golem/blob/972530be6885faae4e9008a94b9f412d749008c9/modules/golem-html/src/Golem/Html.hs#L2082-L2107) の二つの関数だけで、PDF と HTML の両方がここを通る。
- 字句に分ける処理は、BSD-3-Clause の `skylighting-core` にある。GPL の `skylighting` にだけあるのは、195 件の言語の定義である。
- 定義のライセンスは一件ごとに違う。MIT や BSD などが 63 件、LGPL が 77 件、GPL が 19 件、FDL が 2 件、記載なしが 34 件だった。
- コードとデータの大きさは、二つのライブラリを合わせて約 13 MB である。

### 使われている言語

リポジトリの `.gm` にある、言語を指定したコードブロックと `@listing` は、多い順に `haskell` 188、`toml` 163、`sh` 155、`golem` 100、`rust` 52、`text` 29、`ts` 18 だった。
ほかの言語は、どれも 4 個以下である。

`[code.colors]` を書いて実際に色を付けている本は、リファレンス、『Emet』の本、スイートのスライドの三つである。
『Emet』の本は `keyword` に色を付け、`control-flow` には付けない。
スライドは 13 の種類に色を付ける。

技術書でよく使う言語は、Stack Overflow の 2025 年の調査（31,771 人）で見た。
使っている人が 10% を超えるのは、多い順に、JavaScript、HTML/CSS、SQL、Python、Bash/Shell、TypeScript、Java、C#、C++、PowerShell、C、PHP、Go、Rust、Kotlin である。

### peg-hs の生成機能

peg-hs には、色分けに使えそうな生成が二つある。
どちらも、golem が今使っている peg-hs のコミット（`14cf6ae`）に入っていて、試作の生成にもこのコミットを使った。

- `peg-hs highlight` は、`%highlight` を付けた規則から、TextMate の文法、tree-sitter の文法、塗る範囲の一覧の三つを作る（[peg-hs ADR 0124](https://github.com/tett23/peg-hs/blob/main/docs/adr/0124-generate-highlighting-definitions.md)）。Haskell のコードは作らない。
- `peg-hs gen` は、文法から Haskell の構文解析器を作る。golem は、原稿、BibTeX、Markdown などの構文解析器をこれで作り、生成したコードをリポジトリに置いている。

`highlight` は、引数を持つ規則を変換できず、意味の述語を「常に失敗する」などに置き換える。
閉じる語が場所ごとに変わる構文は、この制限に当たる。
Rust の生の文字列を述語で書いた文法に `--format ranges` を使うと、`no successful match consumes a character` で止まった。
引数を持つ規則では、`a rule reference has arguments` で止まった。

peg-hs のライセンスは MIT である。
生成したコードが使う `peg-runtime` は、GHC に付属するパッケージだけに依存する。
`peg-runtime` は wasm の golem にもすでに入っていて、原稿の構文解析に使われている。

### 試作

性質の違う 7 言語の文法を書き、`peg-hs gen` で生成した（[文法と比べるプログラム](https://github.com/tett23/golem/tree/cfdffd019e8c2fd4fb6347827c319f99e482d1be/experiments/highlight-poc)）。
文法は 1 言語あたり 34 行から 103 行である。
この試作は書き方を確かめるためのもので、もとにした仕様の節を一つずつ照らしていないので、製品には使わない。

今の golem と同じ `skylighting` 0.15.0.1 の出力と、空白を除いて一文字ずつ比べた。
HTML は、ほかの言語を中に含むことを確かめるために書いたので、比べていない。
色は、本で使われている `keyword`、`data-type`、`string`、`comment` の四つにまとめた。

| 言語 | 比べたもの | 文字 | 一致 |
| --- | --- | ---: | ---: |
| Rust | 本のコード 52 個 | 25,149 | 98.5% |
| Rust | Aleph のソース 40 個 | 592,432 | 97.6% |
| シェル | 本のコード 155 個 | 10,615 | 96.9% |
| シェル | golem のスクリプト 150 個 | 1,193,212 | 97.9% |
| Python | Python の標準ライブラリ 17 個 | 639,772 | 97.5% |
| JavaScript | golem のスクリプト 60 個 | 219,206 | 95.9% |
| YAML | golem のワークフロー 19 個 | 221,924 | 72.8% |
| Markdown | golem の文書 54 個 | 430,374 | 53.7% |

どのファイルでも、出力の文字をつなぐと入力と一致した。

同じ文法を、調べた時点の peg-hs の `main`（`b4d5179`）でも生成して組んだ。
比べたファイルと、書き方を確かめる 7 個の例のどれでも、`14cf6ae` で作ったものと出力が一致した。

YAML と Markdown の違いの多くは、種類の選び方による。
YAML では、`|` の後のブロックの文字列を、試作は `string` とし、今は `attribute` とする。
Markdown では、行の中のコードを、試作は `verbatim-string` とし、今は `information` とする。
リンク先は、今は `comment` である。

### PEG で書きにくいと考えた構文

次の構文は、どれも `gen` の文法で書けた。

| 構文 | 書き方 |
| --- | --- |
| シェルのヒアドキュメント（一行に二つある形を含む） | 終わりの語の並びを、規則の引数で渡す |
| Rust の `r##"…"##` | `#` の数を、規則の引数で渡す |
| JavaScript の正規表現と割り算 | 値の直後の `/` を割り算とし、ほかを正規表現とする |
| YAML のブロックの文字列 | キーの桁を引数で渡し、`_col` と比べる |
| Markdown のリストの中の字下げ | リストを一つの規則にし、その中では字下げをコードと読まない |
| HTML の中の JavaScript、Markdown の中のコード | 中身を言語の名前と共に取り出し、その言語の文法に渡す |

C++ の生の文字列は Rust と同じ書き方ができる見込みだが、試していない。
CSS の文法も書いていないので、HTML の中の CSS は取り出すところまでを確かめた。

### 省略や閉じ忘れのあるコード

`...` で省いたコード、閉じていない文字列、終わりの語の無いヒアドキュメントを入れて試した。
どれも最後まで進み、`...` の後の行にも色が付いた。
閉じていない Rust の文字列は、コードの終わりまでが `string` になった。

### 速さと大きさ

20 万文字のコードを一度に字句に分けたときの、プロセス全体の CPU 時間を測った。
測ったマシンは混んでいた（1 分の load average が約 360 から 480）ので、CPU 時間だけを根拠にする。

| 言語 | 今（秒） | 試作（秒） |
| --- | ---: | ---: |
| Rust | 0.42 | 0.74 |
| Python | 0.29 | 0.62 |
| シェル | 0.67 | 0.33 |

リポジトリの本で最も多い `haskell` のコードは、全部を足して約 2 万 8 千文字である。
1 文字あたりの時間が Rust と同じなら、約 0.1 秒になる。
本のビルドの全体への影響は、製品に組み込んでいないので測っていない。

GHC の最適化の段階で、生成したコードの大きさとコンパイルの時間が大きく変わった。

| `Rust.hs` | `-O0` | `-O1` |
| --- | ---: | ---: |
| 実行ファイルに入る大きさ（コードとデータ） | 0.21 MB | 1.67 MB |
| コンパイルの CPU 時間 | 1.3 秒 | 28 秒 |

上の表の速さは `-O0` の値である。
`-O0` では、7 言語の平均で、コードとデータが 1 言語あたり 0.21 MB、コンパイルの CPU 時間が 1.2 秒だった。
26 言語なら約 5.5 MB と 32 秒、195 件なら約 41 MB と 4 分になる見込みである。

最初の試作は、字句のリストを入れ子の段ごとにつないでいた。
`$(` を 4,000 回並べたシェルのコードに 2.35 秒かかり、段の数の二乗に比例して伸びた。
つなぐ手間が一定の型に変えると、20,000 回でも 0.58 秒で終わった。
段の数を 10,000 から 20,000 にしたとき、割り当てたメモリは、試した 6 通りのどれでも約 2 倍だった。

### 仕様の有無

第一段の 26 言語は、195 件のうち 31 件にあたる。
残りの 164 件について、もとにできる公式の資料を調べた（[一覧](../research/highlight-language-sources.md)）。
150 件には、公式の仕様か文書がある。
5 件（`ats`、`coffee`、`elm`、`gleam`、`idris`）は、予約語の一覧が公式の文書に見つからない。
9 件は、注釈の中の印や道具の出力などで、言語ではない。

## 実装すること

### 1. 文法と生成したコード

パッケージ `golem-highlight` を作り、言語ごとに一つの文法を `modules/golem-highlight/grammar/` に置く。
生成した Haskell のコードもリポジトリに置き、`scripts/gen-parser.sh` で作り直す。
文法と生成したコードが合っていることは、CI の「Generated parser matches the grammar」の手順に、生成先のディレクトリを足して確かめる。

`skylighting` と `skylighting-core` への依存、wasm のための二つのパッチ、パッチを当てるスクリプトを除く。

`golem-highlight` は `-O0` で組む。
`-O0` の試作は、今と比べて、Rust と Python で約 2 倍、シェルで約半分の時間だった。
本のコードの量では 0.1 秒ほどの差なので、小さく、速くコンパイルできるほうを選ぶ。
Rust では、`-O0` の大きさは `-O1` の 8 分の 1 だった。

### 2. 文法の書き方

文法は字句だけを書き、文や式の構造を書かない。
技術書のコードは断片が多く、言語の全体の文法では読めないからである。

- 開始規則は、字句の規則の繰り返しとする。字句の規則の最後の選択肢は、任意の一文字を色なしで取る。このため、構文解析は失敗しない。
- 文字列や注釈の閉じは、無くてもよい形で書く。閉じが無いとき、一行の構文は行の終わりまで、複数行の構文はコードの終わりまでを取る。
- 前後の文字だけで決まらない構文は、規則の引数と意味の述語で書く。
- 種類を付ける雛形を、ライブラリの文法 `Kinds.hpeg` に一度だけ書き、すべての文法から取り込む。
- 字句の並びは、つなぐ手間が一定の型で持つ。
- `[^` で始まる文字クラスを書かない。peg-hs には否定の文字クラスが無く、`^` を普通の文字として読み、`peg-hs lint` も知らせない。`scripts/gen-parser.sh` で見つけて止める。

別の言語を含む部分は、言語の名前と中身を取り出し、その言語の文法に渡す。
中身は元のコードより短いので、この処理は必ず終わる。
扱うのは、HTML の CSS と JavaScript、Markdown のコードブロックとする。
Markdown のコードブロックの言語が組み込みに無ければ、その部分を色なしとし、警告は出さない。

### 3. 第一段の 26 言語

最初の実装で、次の 26 言語を入れ、同じ変更で `skylighting` を外す。
GPL のコードを外すことは、この段だけで終わる。

選んだのは、リポジトリの `.gm` で使っている言語、調査で使う人が 10% を超えた言語、それらと並べて使うことの多い XML と Ruby である。

表には、主な名前だけを書く。
今の色分けがこの 26 言語について受け付ける名前は、表に無いものもすべて受け付ける。
名前は、大文字と小文字を区別しない。
名前の一覧は、`skylighting` の公開の関数で名前だけを書き出すプログラムから取り、定義のファイルは開かない。

「見本の本での確かめ」で、仕様に照らして誤った色が残る言語は、直るまで組み込みに入れず、警告の対象にする。
ただし、色のある三つの本が使う言語は外さず、直してから第一段を入れる。

| 言語 | 主な名前 | もとにする仕様 |
| --- | --- | --- |
| Haskell | `haskell`、`hs` | Haskell 2010 Report、GHC User's Guide |
| TOML | `toml` | TOML の仕様 |
| シェル | `sh`、`bash`、`zsh` | POSIX の Shell Command Language、Bash Reference Manual、Zsh の文書 |
| Rust | `rust`、`rs` | The Rust Reference |
| TypeScript | `typescript`、`ts`、`tsx` | TypeScript Handbook、ECMA-262 |
| JSON | `json`、`jsonc` | RFC 8259 |
| Lua | `lua` | Lua Reference Manual |
| TeX | `tex`、`latex` | The TeXbook の字句の規則 |
| Markdown | `markdown`、`md` | CommonMark |
| YAML | `yaml`、`yml` | YAML 1.2.2 |
| 差分 | `diff` | POSIX の diff の出力の形 |
| JavaScript | `javascript`、`js`、`jsx` | ECMA-262 |
| HTML | `html` | WHATWG の HTML |
| CSS | `css` | CSS Syntax Module Level 3 |
| SQL | `sql` | PostgreSQL、SQLite、MySQL の文書にある予約語 |
| Python | `python`、`py` | The Python Language Reference |
| Java | `java` | The Java Language Specification |
| C# | `csharp`、`cs` | C# の言語仕様 |
| C++ | `cpp`、`c++`、`cxx` | C++ の規格の公開草案 |
| PowerShell | `powershell`、`ps1` | PowerShell の言語仕様 |
| C | `c`、`h` | C の規格の公開草案 |
| PHP | `php` | PHP Manual |
| Go | `go` | The Go Programming Language Specification |
| Kotlin | `kotlin`、`kt` | Kotlin language specification |
| XML | `xml`、`svg` | XML 1.0 |
| Ruby | `ruby`、`rb` | Ruby の公式の文書 |

### 4. 第二段の 150 件

第一段の後に、[一覧](../research/highlight-language-sources.md) で公式の仕様か文書があるとした 150 件を、何回かに分けて足す。
一覧の資料をもとに書く限り、言語ごとの ADR は書かない。
書ける名前は、第一段と同じく、今の色分けが受け付ける名前とする。
調査に出てくる言語を先に足し、残りは一覧の順に足す。

予約語の一覧が無い 5 件は、公式の文書で確かめられるようになるまで足さない。
言語ではない 9 件は足さない。
`golem`、`emet`、`cddl` は今も色が付かないので、この ADR では扱わない。

`golem-highlight` のコードとデータは 13 MB までとする。
13 MB は、外す二つのライブラリの大きさである。
1 言語あたり 0.21 MB の見込みでは、約 62 言語、つまり第二段の 36 言語ほどで届く。
150 件のすべてを入れるには、届く前に、大きさを減らす方法か上限の引き上げを新しい ADR で決める。

### 5. 字句の種類

`[code.colors]` に書ける 30 の種類と、HTML の class の名前を変えない。
すでにある `style.toml` は、直さずに使える。

種類を減らすと、本の見た目が変わる。
今の出力では、Rust の `if` や `match` は `control-flow` である。
これを `keyword` に含めると、`keyword` にだけ色を付けた本で、今は色の付かない `if` に色が付く。

文法は、30 の種類から、仕様での字句の役割に最も近いものを選ぶ。
仕様から決まらないときは、今の出力の種類に合わせる。
どの言語がどの種類を使うかは、仕様書に表で書く。

### 6. 文法を書くときの決まり

- 上の表と一覧の資料、言語の公式の文書だけをもとに書く。
- `skylighting` と KDE の定義、TextMate や tree-sitter の文法、PEG の文法集など、ほかの道具の定義を見ない、写さない。ライセンスを問わない。
- peg-hs の `conformance/` の文法は、写した元を確かめられないので使わない。
- Zig のように、公式の仕様が PEG で文法を載せている言語では、予約語と字句の説明だけを使い、文法は写さない。
- 予約語の表と字句の規則には、もとにした仕様の名前、版、節をコメントで書く。
- 今の色分けとは、出力だけを比べる。違いは、仕様に照らして正しいほうを選ぶ。今の出力に合わせるために予約語を足さない。
- プルリクエストの説明に、参照した文書の一覧と、ほかの道具の定義を見ていないことを書く。

### 7. 定義の無い言語

`[code.colors]` に色が一つでもある本で、知らない言語の名前を指定したコードブロックと `@listing` に、警告を出す。
コードは、G04 の段階で次に空いている番号とする。
知らない言語とは、組み込みになく、後に書く「色なしでよい言語」でもない名前である。

警告は、評価の後、組版の前に、本ごとに一度だけ調べて出す。
`golem check` と `golem build` が出し、PDF と HTML を一度に作っても重ねない。
位置は言語の名前とし、そのために IR の `Code` に名前の位置 `codeLangSpan` を足す。
メッセージは次のとおりとする。

```text
言語 <名前> の色分けはありません。コードを色なしで組みます
```

3 文字以上の名前が、一文字の置き換え、挿入、削除か、隣り合う二文字の入れ替えで 3 文字以上の組み込みの名前になるときは、その名前を添える。
候補が二つ以上あれば、文字の順で最初のものとする。

```text
言語 rsut の色分けはありません。コードを色なしで組みます。rust の書き誤りではありませんか
```

色なしでよい言語は、次のどちらかで示す。

- `text` か `plain` を指定する。
- `style.toml` の `[code]` の `plain-languages` に、名前を並べる。

```toml
[code]
plain-languages = ["golem", "cddl"]
```

`plain-languages` の名前も、大文字と小文字を区別しない。
`text` と `plain` を書いてもよく、何も変わらない。
組み込みの言語の名前を書くとエラーとし、G03 の段階で次に空いている番号を使う。
色を付けられる言語の色を、設定が黙って消すことになるからである。

色の設定の無い本では、どの言語も色なしで組むので、警告を出さない。
言語の名前の無いコードブロックにも出さない。
エラーではなく警告にするのは、色が無くてもコードは正しく組め、入稿を止める理由にならないからである。

### 8. 同じ漏れを防ぐ検査

`scripts/release/licenses.sh` に、許すライセンスの式の一覧を置く。
リンクした Haskell のパッケージの `.cabal` の `license` が一覧に無ければ、パッケージの名前を出して失敗する。
通常の CI でも同じ検査を動かし、依存を足したプルリクエストで見つける。

一覧に入れるのは、MIT、BSD-2-Clause、BSD-3-Clause、ISC、Zlib、Apache-2.0、MPL-2.0 と、これらを `AND` でつないだ式とする。
`.cabal` の古い書き方の `BSD2` と `BSD3` は、BSD-2-Clause と BSD-3-Clause に読み替える。
今リンクしているパッケージのライセンスは、`skylighting` のほかはすべてこの一覧に入る。

MPL-2.0 は、`golem-lsp` が使う `co-log-core` だけにある。
MPL-2.0 が求めるのはそのファイルのソースの入手先を示すことで、golem のコードには条件が及ばない。
このため許し、`licenses.sh` で Hackage の入手先を書いた `SOURCE` を添える。

### 9. 文書

採択と同じ変更で、仕様書の「コードブロック」、wasm のビルド、パッケージの構成、配布の節を直す。
README の、wasm の依存の表と `skylighting` の差分の説明も直す。
13 MB の上限は、`docs/budgets.md` に予算として足す。
測るコマンドは `sh scripts/ci/highlight-size.sh` とし、`golem-highlight` のオブジェクトのコードとデータの合計を MB で出す。
実装では、マニュアルの `[code]` の説明と diagnostics の文書も直す。

### 10. 変える決定

- [golem-driver ADR 0023](../golem-driver/adr/0023-code-block-book-features.md) のうち、言語の名前が `skylighting` に無いときに diagnostic を出さない決定を、7 の警告に変える。
- [golem-html ADR 0001](../golem-html/adr/0001-xhtml-serializer.md) のうち、色分けを `skylighting` で作る決定を変える。HTML の class の名前は残す。
- [root ADR 0202](0202-packages-that-do-not-build-for-wasm.md) のうち、`skylighting` と `skylighting-core` のアーカイブを取って差分を当てる決定を除く。

## 案の比較

### peg-hs の使い方

| 観点 | `gen` の構文解析器（採る） | `highlight` の範囲の一覧を実行時に使う | `highlight` に Haskell の出力を足す |
| --- | --- | --- | --- |
| peg-hs の変更 | 要らない | 要らない | 要る |
| ヒアドキュメント、生の文字列 | 書ける | 書けない | 引数と述語を扱う決まりを足せば書ける |
| 一つの構文の中を複数の種類で塗る | 書ける | 開きと閉じが決まった文字列の囲みだけ | 決まりを足せば書ける |
| 生成したコード | 26 言語で約 5.5 MB | 無い | `gen` と同じ程度の見込み |
| エディタの定義も作れる | 作れない | 作れる | 作れる |

`highlight` は、エディタの正規表現に写せる範囲で色分けを定める機能なので、上の制限を持つ。
golem に要るのは字句の列だけで、`gen` はそれを今のまま作れる。
このため、peg-hs は変えない。

`highlight` の TextMate や tree-sitter の出力を使うには、それぞれの照合器を golem に組み込む必要がある。
どちらも C のライブラリで、wasm でも組まなければならないので採らない。

### 文法を実行時に読む

利用者が文法を足せる利点があるが、アクションと述語は Haskell のコードなので、実行時には動かせない。
色分けの結果が手元のファイルで変わることにもなるので採らない。

### Haskell で手書きする

言語ごとの規則が関数の中に埋もれ、仕様との照らし合わせが文法より難しくなる。
すべての言語を扱うには書く量も多い。

### LGPL の定義を使い続ける

LGPL の定義だけを残しても、C、Python、JavaScript、JSON などが足りない。
よく使う言語の多くを書くことになるので、同じ仕組みで残りも書く。

### GPL で配布する

実行ファイルを GPL-2.0 以降で配布すれば、`skylighting` をそのまま使える。
golem を組み込む側にも GPL の条件が及ぶので採らない。

## 実装しないこと

- 公開済みの配布物を変えること。
- 利用者が言語の定義を足す仕組み。
- 今の色分けと同じ結果を再現すること。
- 本文の中のコード（`[code: ...]`）の色分け。
- エディタのための定義の生成。

## 型とデータ構造

```haskell
data Language          -- 組み込みの言語
data TokenKind         -- [code.colors] の 30 種類
data Token = Token (Maybe TokenKind) Text

languageOf :: Text -> Maybe Language
tokenize   :: Language -> Text -> [[Token]]   -- 行ごとの字句
```

`tokenize` は、行をまたぐ注釈や文字列を改行で分け、分けたどの行にも同じ種類を付ける。

生成した構文解析器は `Either` を返すが、2 の書き方では失敗しない。
万一失敗したときは、`tokenize` がコードの全体を色なしの字句にする。
golem-html と golem-typeset がこの関数を使い、golem-html から字句解析の公開を除く。

## 不変条件

- I1: どの言語のどの入力でも、`tokenize` の字句の文字を行ごとにつなぎ、行を改行（U+000A）でつなぐと、入力と一致する。
- I2: どの言語のどの入力でも、生成した構文解析器は成功する。
- I3: 入れ子の段の数を 2 倍にしたとき、`tokenize` が割り当てるメモリの量は 3 倍を超えない。
- I4: `[code.colors]` に色がある本で、組み込みになく、`text`、`plain`、`plain-languages` のどれでもない名前には、ブロックごとに一つの警告がある。
- I5: 組み込みの言語、色なしと示した言語、名前の無いブロック、色の設定の無い本では、I4 の警告が無い。
- I6: `[code.colors]` の無い本の PDF は、変更の前とバイト単位で同じである。
- I7: 実行ファイルにリンクするどの Haskell のパッケージのライセンスも、許す一覧にある。
- I8: 今の `[code.colors]` に書ける 30 の名前は、どれもエラーにならない。
- I9: `plain-languages` に組み込みの言語の名前があれば、大文字と小文字の違いによらずエラーになる。
- I10: `[^` で始まる文字クラスを含む文法からは、コードを生成しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の文字列 | 字句の無い一行 | I1, I2 |
| 改行だけ、改行で終わるコード | 行の数を保つ | I1 |
| 閉じていない文字列、注釈、ヒアドキュメント | 終わりまで進む | I1, I2 |
| 行の途中の `...` | 前後の行に色が付く | I1, I2 |
| 不正なエスケープ、制御文字、絵文字 | 文字を落とさない | I1, I2 |
| 開く記号を 10,000 個と 20,000 個並べる | 割り当てが 3 倍を超えない | I3 |
| `Rust` と `RUST` | `rust` と同じ | I5 |
| `rsut` | 警告に `rust` を添える | I4 |
| 知らない言語を色のある本と無い本で指定する | ある本だけで警告 | I4, I5 |
| `plain-languages = ["rust"]` と `["Rust"]` | エラー | I9 |
| `plain-languages = ["text"]` | エラーも警告も無い | I5 |
| Markdown の中の知らない言語 | 色なしで、警告は無い | I1, I5 |
| 文法に `[^"]` を書く | `gen-parser.sh` が失敗 | I10 |
| 30 の種類をすべて書いた `style.toml` | エラーが無い | I8 |
| GPL の依存を足した計画 | パッケージの名前を出して失敗 | I7 |

## 受けいれ条件

- A1: 第一段で、ネイティブと wasm の `cabal` の計画に、`skylighting` と `skylighting-core` が無い。
- A2: リファレンス、『Emet』の本、スライドが、`[code.colors]` を直さずに、色分けの警告なしで組める。`plain-languages` は足してよい。
- A3: 下の「見本の本での確かめ」の記録があり、違いの一つ一つに理由が付いている。
- A4: 色のある三つの本で、コードブロックの中の折り返しとページの割り付けが変わらない。変わる所は記録に理由を書く。
- A5: 同じコードブロックで、ネイティブと wasm の字句が一致する。
- A6: 色のある三つの本のビルドの命令数が、変更の前から 1% を超えて増えない。超えたときは、記録して後の変更で直す。
- A7: `golem-highlight` のコードとデータが 13 MB 以下である。
- A8: 第一段の後の CI が、5 分の予算に収まる。超えたときは issue で追う。

## テスト設計

I1 と I2 は、任意の文字列を作る性質のテストを、すべての言語に当てる。
短い入力（長さ 0 から 4）は、引用符、注釈の記号、改行、空白を含む小さな文字の集まりから、すべての組を作って確かめる。
言語を足すと、このテストの対象に自動で入る。

I3 は、言語ごとの開く記号の表から長い入力を作って確かめる。
時間は CI の混み具合で変わるので使わない。

言語ごとに、仕様の節を名前に入れたテストを書く。
数の形、文字列の形、注釈の形、予約語を、それぞれ一つ以上含める。
テストの例は自分で書き、仕様書やほかの道具のテストを写さない。

I4 と I5 は、表の行ごとに小さな本を組み、警告の数と位置を見る。
I6 は、`[code.colors]` の無い見本の本の PDF を、変更の前後で比べる。
I7 は、GPL のパッケージを含む偽の計画を `licenses.sh` に渡して確かめる。
I8 は、30 の種類を書いた `style.toml` を読んで確かめる。
I9 は、表の `style.toml` を読み、エラーの番号と位置を見る。
I10 は、`[^"]` を含む小さな文法を `gen-parser.sh` の検査に渡して確かめる。
A1 は、ネイティブと wasm の `plan.json` を CI で調べて確かめる。
A5 は、CI の `wasm` ジョブのテストで確かめる。
A6 は、macOS の `/usr/bin/time -l` の `instructions retired` を、三つの本について前後 3 回ずつ測り、中央値を比べる。
A7 は、`scripts/ci/highlight-size.sh` で測る。

### 見本の本での確かめ

第一段のプルリクエストで一度だけ、次の順に行う。

1. 変更の前の `golem` で、リポジトリの `.gm` のすべてのコードブロックと `@listing` の字句を書き出す。
2. 変更の後の `golem` で、同じものを書き出す。
3. 一文字ごとに種類を比べ、違いを言語と「前の種類、後の種類」の組でまとめる。
4. 組ごとに、仕様に照らした理由を書く。後のほうが誤っていれば直す。
5. 色のある三つの本を前後の `golem` で組み、色の変わったページを画像で並べて見る。
6. 表と理由を `docs/research/` に残す。

字句の区切りはシェイピングの単位なので、合字のあるコードの書体では、区切りが変わると幅が変わることがある。
このため、5 では色のほかに、折り返しとページの割り付けも比べる。

書き出しに使う道具は、製品のコードに残さない。

## トレードオフ

- 第二段が終わるまで、色の付く言語が今より少ない。足りない言語は警告で分かる。
- 言語の新しい予約語に、自分で追いつく必要がある。
- 字句だけを見るので、文脈で意味の変わる語を取り違えることがある。たとえば、名前として使われた `type` をキーワードにする。
- Rust と Python では、試作は今の約 2 倍の CPU 時間を使った。本のコードの量では 0.1 秒ほどなので、受け入れる。
- 生成したコードをリポジトリに置くので、言語を足すと 1 言語あたり 2 万から 6 万 5 千文字が増える。
- 試作は 7 言語だけで、残りの言語の手間と質は確かめていない。3 の決まりで、第一段に入らない言語が出ることがある。

## 参考文献

- [golem-html ADR 0001](../golem-html/adr/0001-xhtml-serializer.md)
- [golem-driver ADR 0023](../golem-driver/adr/0023-code-block-book-features.md)
- [golem-parser ADR 0002](../golem-parser/adr/0002-parser-on-peg-hs.md)
- [root ADR 0007](0007-third-party-licenses.md)
- [root ADR 0202](0202-packages-that-do-not-build-for-wasm.md)
- [peg-hs ADR 0012: 文脈に依存する構文](https://github.com/tett23/peg-hs/blob/main/docs/adr/0012-context-sensitive-extensions.md)
- [peg-hs ADR 0124: ハイライトの定義の生成](https://github.com/tett23/peg-hs/blob/main/docs/adr/0124-generate-highlighting-definitions.md)
- [色分けの文法のもとにする資料の一覧](../research/highlight-language-sources.md)
- [skylighting 0.15.0.1](https://hackage.haskell.org/package/skylighting-0.15.0.1)
- [skylighting-core 0.15.0.1](https://hackage.haskell.org/package/skylighting-core-0.15.0.1)
- [Stack Overflow Developer Survey 2025: Technology](https://survey.stackoverflow.co/2025/technology/)
