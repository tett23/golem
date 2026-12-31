# ADR 0873: 色分けの文法を実行時に読み、使う人の少ない言語はプロジェクトに足せるようにする

Status: superseded-pending [{"part":"3 節の、第二段の残りの 105 件を golem では書かないこと","by":["docs/adr/0887-share-colouring-grammars-in-extensions.md"]},{"part":"4 節の、文法の誤りのメッセージ","by":["docs/adr/0887-share-colouring-grammars-in-extensions.md"]}]

## 文脈

[root ADR 0856](0856-colour-code-with-peg-hs-grammars.md) は、コードの色分けを peg-hs の文法から作ると決めた。
第一段の 26 言語に続けて、第二段で 150 件を足す予定である。
大きさは 13 MB までとし、届く前に、大きさを減らす方法か上限の引き上げを決めるとした。

今の作り方では、文法から Haskell のコードを生成し、`golem` に組み込む。
26 言語で 9.32 MB になり、1 言語の平均は 0.36 MB である。
あと 10 言語ほどで上限に届く。

メンテナーは、使う人の少ない言語をプラグインに移してよいとした。
あわせて、言語ごとのパーサーを持たず、tree-sitter のような形で文法を持てないかと問うた。

この ADR は、文法の持ち方、同梱する言語の範囲、同梱しない言語の足し方を決める。

## 調査した事項

2026-12-31 に、macOS の Apple シリコンと GHC 9.10.3 で測った。
ほかの作業でマシンが混んでいたので、時間は桁の比較に使う。
大きさは、`size` が示すコードとデータの和である。

### 文法の持ち方と大きさ

JSON、Python、シェルを、四つの持ち方で比べた。

- 今の形は、文法から生成した Haskell のコードである。
- hpeg は、同じ文法のファイルを peg-hs のインタプリタが実行時に読む形である。
- tree-sitter は、公式の三つの文法を C コンパイラーの `-Os` で組んだものである。
- TextMate は、VS Code に入っている定義と実行部である。

| 持ち方 | 共通の実行部 | JSON | Python | シェル |
| --- | ---: | ---: | ---: | ---: |
| 今の形 | なし | 120 KB | 348 KB | 801 KB |
| hpeg | 0（下の注） | 1.7 KB | 8.9 KB | 17.6 KB（下の注） |
| tree-sitter | 171 KB | 4.9 KB | 453 KB | 1,364 KB |
| tree-sitter の wasm | 未計測 | 5.3 KB | 454 KB | 1,393 KB |
| TextMate | 正規表現の wasm 467 KB と JavaScript 61 KB | 3.9 KB | 86.6 KB | 41.4 KB |

hpeg の実行部は、すでに golem に入っている。
golem-emet が、Emet のソースを読むために同じインタプリタを使うからである（[Embed.hs](https://github.com/tett23/golem/blob/b2d94205a/modules/golem-emet/src/Golem/Emet/Embed.hs#L1454)）。
ブラウザ版の golem も、golem-emet を通して同じインタプリタを含む。
大きさは、関係する 11 のモジュールで 1.88 MB である。

シェルの hpeg は今のファイルの大きさで、そのままではインタプリタが読めない。
今の 26 言語の文法のファイルは、共通の部品を含めて 185 KB である。

### 色分けの時間

一つのファイルを 3 回読んだときの、CPU 時間の中央値である。

| 持ち方 | JSON 765 KB | Python 200 KB | シェル 200 KB |
| --- | ---: | ---: | ---: |
| 今の形 | 4.02 秒 | 0.99 秒 | 1.13 秒 |
| hpeg | 5.47 秒 | 2.91 秒 | 未計測 |
| tree-sitter | 0.15 秒 | 0.06 秒 | 0.06 秒 |
| TextMate（Node） | 0.34 秒 | 0.30 秒 | 0.24 秒 |

hpeg の文法の読み込みは、JSON で 8 ミリ秒、Python で 38 ミリ秒だった。

### 今の字句との一致

hpeg の形は、今の形と同じ字句を出せる。
JSON（78,022 バイト）と C（134,210 バイト）の文法は、今のファイルのままで、今の形と同じ字句になった。
TOML、CSS、Java、XML、差分も同じだったが、入力は 32 KB 以下と少ない。

ほかの文法の多くは、予約語の表引きなどを Haskell の式で書いているので、そのままでは同じにならない。
Python の文法を、Haskell の式を使わない形に書き直して比べた。
18 ファイル、1,137,981 バイトで、字句の違いは無かった。
行を分ける改行そのものは比べていない。

tree-sitter と TextMate は、既存の文法の出力を今の字句と比べた。
注釈、文字列、数、予約語、その他の五つに丸め、空白を除いたバイトで数えた。

| 形 | JSON | Python | シェル |
| --- | ---: | ---: | ---: |
| tree-sitter | 79.0% | 77.1% | 59.9% |
| TextMate | 100.0% | 76.6% | 91.1% |

違いの多くは、分け方の違いである。
たとえば Python の文書文字列は、今の形では注釈の仲間だが、二つの形では文字列になる。
字句の種類は、[`[code.colors]` の 30 種類](../specifications.md) へ言語ごとに対応づけなければならない。

### tree-sitter の形でパーサーを省けるか

省けない。
tree-sitter の言語ごとの成果物は、構文の表と、字句を読む C の関数からなる。
表だけを実行時に読む形は、調べた範囲では用意されていない。

さらに、文法の多くは手書きの C のコード（external scanner）を持つ。
第一段の 26 言語では 21（81%）、第二段で専用の文法がある 121 件では 66（55%）だった。

配るときの形は、マシンごとの共有ライブラリか wasm になる。
共有ライブラリは、本を組む人の権限で何でも実行できるので、知らない人の文法を読むのは危ない。
wasm なら wasmtime で囲える。
ただし、ブラウザ版の golem は wasm のプラグインを動かせず、G06106 を出す（[root ADR 0199](0199-pdf-typesetting-as-wasm-reactor.md)）。

### 自前の文法から書き出せるか

`peg-hs highlight` は、tree-sitter と TextMate の定義を書き出せる。
しかし、今の 26 の文法はどれも書き出せず、「no rules to highlight」になる。
書き出しに要る `%highlight` の指定が無いからである。

指定を足しても、書き出せるのは入れ子の無い字句と、10 種類の色だけである。
JSON を平らに書き直して試すと、tree-sitter の形は 15.7 KB になり、その半分は生成した C のコードだった。
TextMate の形は、行をまたぐ規則があるという誤りで書き出せなかった。

### 既存の文法のライセンス

第二段の 150 件について、リポジトリのライセンスの表示を調べた。
文法の中身は開いていない。

- tree-sitter は、近い言語の文法で代えるものを含めて 129 件にある。GPL が 2 件、LGPL が 1 件、`LICENSE` の無いものが 9 件、表示が食い違うものが 5 件ある（重なりを含む）。
- TextMate は、同じ数え方で 85 件にある。GPL が 4 件、表示が無いか判定できないものが 14 件ある。
- 21 件は、どちらにも文法が無い。

### インタプリタにできること

インタプリタは [peg-hs ADR 0090](https://github.com/tett23/peg-hs/blob/main/docs/adr/0090-grammar-interpreter-without-ghc.md) で作られ、[peg-hs ADR 0105](https://github.com/tett23/peg-hs/blob/main/docs/adr/0105-json-output-of-the-parse-command.md) で改められた。
文法はただのテキストで、Haskell の式は実行しない。
述語に書けるのは、整数と桁の位置の比較だけである。

ファイルや通信には触れられない。
空に一致する繰り返しと、引数のある規則の左再帰は、読み込むときに誤りになることを確かめた。

前に読んだ文字列との比較は書けない。
そのため、ヒアドキュメントのように終わりの印を書き手が決める構文は、この形では読めない。

### 使う人の多さ

二つの統計で、第二段の 150 件を見た。

- [Stack Overflow の 2026 年の調査](https://survey.stackoverflow.co/2026/technology/data/languages) の、使っている人の割合。この設問の回答者は 14,099 人である。
- [GitHub Innovation Graph](https://github.com/github/innovationgraph) の 2026 年第 2 四半期の、言語ごとの push した人の数。365 言語の中の順位を使う。

割合が 1% 以上か、順位が 50 位以内のものは 42 件だった。
一つの値を複数の件で分け合うものがある。
たとえば `fasm`、`gnuassembler`、`mips`、`nasm` は、どれもアセンブリ言語の値で数えた。

GitHub の統計は、データの形式の多くを数えないか、ごく少なく数える。
INI と Protocol Buffers は、統計に行が無い。

## 実装すること

### 1. 文法を実行時に読む形を足す

`golem-highlight` に、`.hpeg` の文法を peg-hs のインタプリタで読む形を足す。
この形の文法を**データの文法**と呼び、Haskell のコードを生成する今の形を**生成する文法**と呼ぶ。

同梱するデータの文法は、テキストのまま `golem` に埋め込む。
読み込みは、その言語の名前を初めて使うときに一度だけ行う。

字句の種類は、今と同じ `Kw<…>` や `St<…>` の雛形で書く。
データの文法には、値を作らない雛形の `Kinds.hpeg` を別に用意する。
字句は、構文木から次の規則で作る。

- 木の葉を左から順にたどり、読んだ文字をすべて字句にする。
- 雛形の中の文字には、最も外の雛形の種類を付ける。
- 雛形の外の文字は、色なしの字句にする。

アクション、`%{ … }%`、インタプリタが計算できない述語と引数のある文法は、誤りとして拒む。
読み飛ばすと、書いた人の意図と違う色が黙って付くからである。

### 2. 同梱する言語

第二段で同梱するのは、次の 45 件とする。
名前は [一覧](../research/highlight-language-sources.md) のものである。

| 理由 | 件数 | 名前 |
| --- | ---: | --- |
| 二つの統計のどちらかで線を超える | 42 | `ada`、`clojure`、`cmake`、`cobol`、`commonlisp`、`dart`、`djangotemplate`、`dockerfile`、`dosbat`、`elixir`、`erlang`、`fasm`、`fortran-fixed`、`fortran-free`、`fsharp`、`gd-script`、`glsl`、`gnuassembler`、`groovy`、`jinja`、`julia`、`makefile`、`mandoc`、`matlab`、`mips`、`monobasic`、`nasm`、`nix`、`objectivec`、`ocaml`、`octave`、`pascal`、`perl`、`r`、`roff`、`scala`、`scss`、`swift`、`terraform`、`vue`、`xslt`、`zig` |
| 統計が数えない形式から選ぶ | 3 | `graphql`、`ini`、`protobuf` |

線は、割合が 1% 以上か、順位が 50 位以内とする。
後の 3 件は、設定と通信の定義として技術書に載りやすいという判断で選んだ。
この判断を支える統計は無い。

次の 8 件は、生成する文法で書く。

- `djangotemplate`、`dockerfile`、`mandoc`、`ocaml`、`perl`、`roff`、`terraform` は、終わりの印を書き手が決める構文を持つとみられる。
- `vue` は、中の CSS と JavaScript をほかの文法に渡す。データの文法には、その書き方が無い。

ほかの 37 件は、データの文法で書く。
文法を書くときに公式の文書で確かめ、データの文法で書けないと分かったものは、生成する文法に移す。
今の 26 言語は、生成する文法のままにする。

大きさは、次のとおり約 12.5 MB になる見込みである。

| 内訳 | 大きさ |
| --- | ---: |
| 今の 26 言語 | 9.32 MB |
| 生成する文法 8 件（今の平均の 0.36 MB で計算） | 2.88 MB |
| データの文法 37 件（今のファイルの平均の約 7 KB で計算） | 0.26 MB |

13 MB の上限と測り方は変えない。
インタプリタは golem-emet のために今も入っているので、この大きさに数えない。

超える見込みになったら、JSON と C の文法からデータの文法に替える。
この二つは、今のファイルのままで同じ字句になることを確かめてある。

### 3. 同梱しない言語

第二段の残りの 105 件は、golem では書かない。
使う人は、文法のファイルをプロジェクトに置き、`style.toml` に書いて足す。

```toml
[code.grammars]
nim = "grammars/nim.hpeg"
```

キーは、コードブロックに書く言語の名前である。
大文字と小文字は区別せず、同じ名前を二度書けばエラーにする。
別名を付けるときは、同じファイルを指すキーをもう一つ書く。
`text` と `plain` は書けない。

パスはプロジェクトのルートを基準にし、外を指せない。
ファイルはデータの文法で、取り込めるのは組み込みの `Kinds.hpeg` だけとする。
`%nomemo` と `%nomemo-repeat` は、時間が長さに対して指数的に増えうるので使えない。

ファイルはプロジェクトの中だけで読み、ネットワークからは取得しない。
wasm のプラグインではないので、`plugins.lock` には書かない。
ブラウザ版でも同じように読む。

足した文法が多くの本で使われるようになれば、同じファイルを同梱に移せる。
移すときは、文法が公式の仕様だけから書かれていることを確かめる。
移した後も、`[code.grammars]` に書いたままの本は組める。
同梱の文法を使い、書いた行が要らないことを警告で知らせる。

### 4. 色分けの無い言語の知らせ方

今の警告 G04109 を残し、黙って色なしにはしない。
書き誤りの候補には、`[code.grammars]` の名前も入れる。
候補が無いときは、直し方をメッセージに続ける。

```text
言語 nim の色分けはありません。コードを色なしで組みます。文法のファイルを style.toml の [code.grammars] に書くと、色が付きます
```

`[code.grammars]` のファイルは、本で使っていないものも含めて、`style.toml` を読むときにすべて検査する。
誤りは、次のように知らせる。
新しいコードの番号は、それぞれの段階で次に空いているものとする。

| 誤り | 重大度 | 位置 |
| --- | --- | --- |
| パスの形が違うか、ルートの外を指す（G03003） | エラー | `style.toml` の値 |
| ファイルが無い（新しいコード） | エラー | `style.toml` の値 |
| 同じ名前を二度書いたか、`text` か `plain` を書いた（新しいコード） | エラー | `style.toml` のキー |
| 同梱の言語の名前を書いた（新しいコード） | 警告 | `style.toml` のキー |
| 文法に誤りがあるか、使えない機能を使った（新しいコード） | エラー | 文法のファイルの行と桁 |
| 文法がコードを最後まで読めない（新しいコード） | 警告 | コードブロックの言語の名前 |

最後の警告は、G04109 と同じ条件で、評価の段階でコードブロックごとに一つ出す。
そのコードブロックは色なしで組む。
Markdown の中のコードが読めないときは、そこだけを色なしにし、警告は出さない。

`plain-languages` と `[code.grammars]` に同じ名前があれば、G03439 とする。

### 5. 公開の関数

言語の表を引数で受け取る形に変える。
`tokenize` は、読めなかったことを呼び出し元に返す。
名前は実装で変えてよい。

```haskell
data Languages                 -- 同梱の言語と、足した言語
builtIn    :: Languages
addGrammar :: Text -> Text -> Languages -> Either [GrammarError] Languages
languageOf :: Languages -> Text -> Maybe Language
tokenize   :: Languages -> Language -> Text -> Either Unread [[Token]]
```

字句の種類と、HTML の class の名前は変えない。

### 6. [ADR 0856](0856-colour-code-with-peg-hs-grammars.md) の変更

[root ADR 0856](0856-colour-code-with-peg-hs-grammars.md) の次の部分を、この ADR で置き換える。

- 1 節の、すべての文法からコードを生成すること。
- 4 節の、第二段で 150 件を足すこと。
- 7 節の、G04109 のメッセージ。

第二段は、45 件を足したときに終わる。

### 7. 文書

仕様書の `[code]` の表と色分けの節、使い手のマニュアルのスタイルの付録、diagnostic の文書を直す。
開発者マニュアルには、データの文法の書き方と、二つの形の選び方を書く。

## 実装しないこと

- tree-sitter と TextMate の文法は読まない。
- 文法のファイルを URL から取得しない。
- 同梱の言語の色分けを、プロジェクトのファイルで置き換えない。
- Emet で字句解析を書く仕組みは作らない。
- 色と字句の種類は変えない。

## 不変条件

- I1: 同梱のデータの文法と、足した文法のどの入力でも、字句の文字をつなぐと入力と一致する。
- I2: 同梱のデータの文法は、どの入力でも最後まで読める。
- I3: 同梱のデータの文法で、入れ子の段の数を 2 倍にしたとき、割り当てるメモリの量は 3 倍を超えない。
- I4: `[code.grammars]` の誤りは、4 節の表のとおりの diagnostic になる。
- I5: `[code.grammars]` に正しく書いた言語には、G04109 が出ない。
- I6: 今の 26 言語だけを使い、`[code.grammars]` の無い本の PDF と HTML は、変更の前とバイト単位で同じである。
- I7: `golem-highlight` のコードとデータは 13 MB 以下である。
- I8: ネイティブと wasm で、同じ文法と入力の字句が同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の文字列、改行だけのコード | 行の数を保つ | I1, I2 |
| 閉じていない文字列と注釈 | 終わりまで読む | I1, I2 |
| 開く括弧を 10,000 個と 20,000 個並べる | 割り当てが 3 倍を超えない | I3 |
| 一文字しか読めない文法を足す | 全体が色なしで、警告が一つ | I1, I4 |
| `nim` を足し、`Nim` と書く | 色が付き、警告は無い | I5 |
| `nim` と `Nim` の両方を足す | エラー | I4 |
| `rust` を足す | 警告が一つで、同梱の色が付く | I4 |
| `../nim.hpeg` を指す | エラー | I4 |
| 本で使わない言語の文法に誤りがある | 文法の行と桁にエラー | I4 |
| 空に一致する繰り返しを持つ文法を足す | 文法の行と桁にエラー | I4 |
| `%nomemo`、アクション、整数の比較でない述語のどれかを持つ文法を足す | 文法の行と桁にエラー | I4 |

## 受けいれ条件

- A1: 45 件を足した後の `golem-highlight` が 13 MB 以下である。
- A2: 色のある三つの本（リファレンス、『Emet プログラミング入門』、スライド）の PDF と HTML が、変更の前とバイト単位で同じである。
- A3: 同じ三つの本のビルドの命令数が、変更の前から 1% を超えて増えない。
- A4: ネイティブと wasm のテストが CI で通る。

実装は、`[code.grammars]` と、データの文法を一つ（`ini`）足すことから始める。
そこで A2、A3、A4 を確かめてから、ほかの言語を足す。

## テスト設計

- I1 から I3 は、今の `InvariantsSpec` を同梱の言語のすべてに当てる。
- I4 と I5 は、表の行ごとに一つのテストを書く。
- I6 と A2 は、出力のハッシュを比べる。
- I7 と A1 は、今の `scripts/ci/highlight-size.sh` で測る。
- I8 は、同じテストを wasm でも動かす。
- A3 は、macOS の `/usr/bin/time -l` の `instructions retired` を 3 回ずつ測り、中央値を比べる。

golem-highlight のテストは、CI で 50 秒かかり、上限の 60 秒に近い。
言語を足す前に、テストを二つに分ける。

## 案の比較

| 案 | 大きさ | 判断 |
| --- | --- | --- |
| 文法を実行時に読む（hpeg） | 1 言語に約 7 KB で、実行部は今もある | 採る。自前の文法の書き方と字句の種類をそのまま使え、ブラウザ版にも実行部がある |
| tree-sitter の文法を読む | Python 453 KB、シェル 1,364 KB | 最も速いが、大きさは今の形より増える。C のコードを配ることになり、ブラウザ版では今のプラグインの仕組みで動かない |
| TextMate の定義を読む | 1 言語に数 KB から数百 KB と、実行部 528 KB | 小さくて速い。正規表現の C のライブラリと、実行部の書き直しが要る。言語の 4 割ほどは定義が無い |
| 規則をデータにした Haskell を生成する（peg-hs への別の提案） | 1 言語に約 60 KB の見込み | コンパイルが要るので、後から足せない。この ADR の形なら要らない |
| 字句解析を Emet で書く | 未計測 | ブラウザ版でも動くが、文法の書き方が二つになる |
| 字句解析を wasm のプラグインで書く | 未計測 | ブラウザ版で動かない |

tree-sitter と TextMate の既存の文法は、使うなら一つずつライセンスを確かめることになる。
中身を写さず、ファイルのまま配るとしても、GPL と表示の無いものを除く手間が残る。

規則をデータにした Haskell を生成する提案は、この ADR を採るなら取り下げる。

## トレードオフ

- hpeg の形は、今の形より遅い。JSON で約 1.4 倍、Python で約 3 倍だった。Python の差は、予約語を選択肢として順に試すためとみられる。
- 105 件の言語は、使う人が文法を書かなければ色が付かない。
- 同梱の言語が増えると、`plain-languages` にその名前を書いた本は G03439 のエラーになる。リリースノートで、足した言語の名前を知らせる。
- 足した文法は、入力によっては時間が長さの 2 乗で増えうる。プロジェクトに置いたファイルだけを読むので、制限は設けない。
- 文法の書き方が二つになる。2 節の 8 件のような構文があるかどうかで選ぶ。
- 文法の記法が、使う人のファイルに及ぶ。peg-hs の記法を変えると、本に置いた文法が読めなくなりうる。

## 参考文献

- [root ADR 0856: コードの色分けを peg-hs の文法から生成し、skylighting を外す](0856-colour-code-with-peg-hs-grammars.md)
- [root ADR 0199: golem の組版を wasm で動かす](0199-pdf-typesetting-as-wasm-reactor.md)
- [色分けの文法のもとにする資料の一覧](../research/highlight-language-sources.md)
- [peg-hs ADR 0090: GHC を使わずに文法を解釈して入力を解析する](https://github.com/tett23/peg-hs/blob/main/docs/adr/0090-grammar-interpreter-without-ghc.md)
- [peg-hs ADR 0105: `peg-hs parse` の CST と AST を JSON で出す](https://github.com/tett23/peg-hs/blob/main/docs/adr/0105-json-output-of-the-parse-command.md)
- [peg-hs ADR 0124: hpeg から TextMate と tree-sitter のハイライトの定義を生成する](https://github.com/tett23/peg-hs/blob/main/docs/adr/0124-generate-highlighting-definitions.md)
- [Stack Overflow Developer Survey 2026](https://survey.stackoverflow.co/2026/technology/data/languages)
- [GitHub Innovation Graph](https://github.com/github/innovationgraph)
- [tree-sitter: External Scanners](https://tree-sitter.github.io/tree-sitter/creating-parsers/4-external-scanners.html)
