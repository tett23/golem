# ADR 0613: 式文脈の関数の呼び出しにキーワード引数を足し、`pub fn` に持たせる

Status: superseded [{"part":"構文木と意味論 IR の AST と CBOR の項目","by":["docs/adr/0618-give-keyword-arguments-of-expression-calls-a-span.md"],"kind":"replace"},{"part":"不変条件 の I9","by":["docs/adr/0618-give-keyword-arguments-of-expression-calls-a-span.md"],"kind":"supplement"}]

## 文脈

Emet の関数は、`.gm` から三つの形で使える（[root ADR 0162](0162-calling-emet-functions-from-gm.md)）。
`pub inline` と `pub block` はコマンドとして、`pub fn` は式文脈の関数として、`pub filter` はフィルタとして使う。
コマンドは、シグネチャに `(名前 :: 型 = 既定の値)` と書いたキーワード引数を持てる。
`[book.price 1000 tax=false]` のように、省ける値に名前を付けて渡せる。

一方で、`pub fn` はキーワード引数を持てない。
0162 の「キーワード引数」の節は、その理由を、式文脈の呼び出しの記法 `f(x)` がキーワード引数を持たないからだと書く。
`pub fn` のシグネチャにキーワード引数を書くと E06103 になる。
そのため、省ける値を持つ式の関数を書きたい作者は、値をすべて位置引数で渡す関数にするか、値ごとに別の関数を書くしかない。

[docs/roadmap.md](../roadmap.md) の「未決事項」は、この点を「Emet の式文脈のキーワード引数」として挙げ、式文脈の呼び出しにキーワード引数の記法を足すかが決まっていないと書く。
この ADR は、その項目に答える。
メンテナーはまだこの点を決めていない。
本文は推奨の案で書き、メンテナーが決める点は「メンテナーが決めること」に挙げる。

## 調査した事項

この節のコードの URL は、ローカルの main のコミット `d1c48f0b6469225ad47fc21ae5baec72c272a783` を指す。
このコミットは、この ADR を書いた時点で GitHub に push していない（`git branch -r --contains` が何も返さなかった）。
push の後に、URL が開けることを確かめる。

### 命令文脈のキーワード引数

命令文脈のキーワード引数は、`key=value` の形である（[docs/markup.md](../markup.md) の「命令文脈」）。
文法では、語、`=`、値の並びである（[`KeywordArgument`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L388-L389)）。
位置引数の並びの後にキーワード引数の並びを置き、キーワード引数の後に位置引数が来れば、ラベル `arg_order` で止まる（[`Arguments`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L367-L369)）。
このラベルが G01019 である（[golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md)、[golem-parser ADR 0013](../golem-parser/adr/0013-splat-after-keyword-arguments.md)）。
ラベル `arg_order` の回復は `SkipArgs` で、命令文脈の位置引数（`PosArg`）を一つ以上読み飛ばす（[`%recover arg_order`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L128)、[`SkipArgs`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L790-L794)）。
同じキーを二度書くと G02077 になる。
キーの名前は、コマンドの名前と同じく英小文字で始まり、英小文字、数字、`-` だけからなる。

### 式文脈の関数の呼び出し

式文脈の呼び出しの文法は、名前、省ける名前空間、括弧、カンマで区切った式の並びである（[`CallExpr`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L532-L533)）。
括弧の中は位置の式だけであり、名前を付けた引数の形は無い。
式の名前は `[a-zA-Z_] [a-zA-Z0-9_]*` であり、`-` を含まない（[`ExprIdent`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L566-L567)）。
式文脈では `-` が引き算だからである。
式の要素のあいだには、空白（`ES`）を置ける。
連想配列のリテラルの要素は `キー: 値` の形で、`:` の前後にも空白を置ける（[`HashEntry`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/grammar/Golem.hpeg#L579)）。
比較の演算子は `==` であり、`=` だけの演算子は式文脈に無い（[docs/markup.md](../markup.md) の「式文脈」）。

AST の呼び出しは、名前と位置の式の並びだけを持つ（[`ECall`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/src/Golem/Parser/AST.hs#L139)、[CST からの変換](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-parser/src/Golem/Parser/Lower.hs#L528-L529)）。

### 意味論 IR とプラグインの ABI

式は、遅らせて評価する式（`DeferredExpr`）として意味論 IR に入る。
CBOR では、呼び出しは `[8, span, tstr, [* expr]]` である（[CDDL](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-doc/schema/golem-doc.cddl#L148)、[符号化](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-doc/src/Golem/Doc/Cbor.hs#L300)）。
この形はプラグインの ABI の一部である。
ABI の版は 9 である（[`abiVersion`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-doc/src/Golem/Doc/IR.hs#L128-L133)）。
仕様書は、9 を v0.1.0-rc4 の後に上げたバージョンで、まだどのリリースにも含まれていないと書く。
`git tag` の最新は `v0.1.0-rc4` だった。

### 関数の表と評価

golem-eval の関数の表では、式の関数（`ExprFunction`）も、コマンドと同じ引数の型 `Params` を持つ（[`Params` と `KeywordParam`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Functions.hs#L54-L69)、[`ExprFunction`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Functions.hs#L140-L146)）。
`Params` は、位置引数、可変長引数、キーワード引数（名前、型、既定の値）の三つを持つ。
式の関数では、キーワード引数の並びは今は常に空である。
式の呼び出しの評価は、位置引数の数と型だけを確かめる（[`planCall`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Expr.hs#L421-L426)）。
コマンドの側は、シグネチャにないキーワード引数を G02119 に、型の合わない値を G02121 にする（[`functionArgumentDiagnostics`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L206-L240)）。
G02119 のメッセージには、キーワード引数を取らない関数のための形（「<名前> はキーワード引数を取りません」）がすでにある。

### Emet の宣言の検査

golem-emet の宣言の検査は、コマンドでない関数（`pub fn` を含む）のキーワード引数を E06103 にする（[`Golem.Emet.Check`](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Check.hs#L1761-L1769)）。
同じ箇所で、キーワード引数の名前がコマンドの名前の規則に従わなければ E06100 に、既定の値がなければ E06103 にする。
`pub fn` の関数の名前に文字列を書くことも E06100 である（[docs/diagnostics.md](../diagnostics/diagnostics.md) の E06100）。
`pub fn` は式文脈から `.emet` の名前のまま呼ぶからである。

### 整形と言語サーバー

golem-fmt が整えるのは、コマンドの引数の空白、ブロックコマンドの書式、インデント、空行、行末の空白、エスケープである（[golem-fmt ADR 0001](../golem-fmt/adr/0001-formatter.md)）。
式文脈の中の空白は整えない。

golem-lsp の semantic tokens は、命令文脈のキーワード引数のキーを `parameter` として色を付ける（[Features.hs](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-lsp/src/Golem/Lsp/Features.hs#L2395)）。
golem-lsp の中で `prKeywords` を読むのは、キーワード引数の値にデータ型の構成子を補う箇所の一つだけだった（[Features.hs](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-lsp/src/Golem/Lsp/Features.hs#L1780)）。
キーワード引数の名前そのものを補う処理は、命令文脈にも無い。

## 実装すること

### 決定

式文脈の関数の呼び出しに、`名前=式` の形のキーワード引数を足す。
`pub fn` は、コマンドと同じ書き方でキーワード引数を持てるようにする。
組み込みの式の関数（`round`、`join` など）と、データ型の構成子は、キーワード引数を持たないままにする。
`pub filter` も、今のとおりキーワード引数を持たない。

```haskell
pub fn yen :: Nat -> (tax :: Bool = True) -> (unit :: String = "円") -> String
yen n tax unit = String.fromNat n ++ unit ++ (tax ? "（税込）" : "")
```

```
[= book.yen(1000)]
[= book.yen(1000, tax=false)]
[= book.yen(1000, unit=" 円", tax=false)]
```

この決定の理由は三つある。
一つ目に、シグネチャの書き方と、値を関数に渡す仕組みは、コマンドのためにすでにある。
`ExprFunction` も `Params` を持つので、関数の表の型を変えずに済む。
二つ目に、0162 が `pub fn` にだけ置いた「キーワード引数を書けない」という例外が消え、`.gm` に出す関数の宣言の規則が一つになる。
三つ目に、省ける値を持つ関数を一つの関数として書ける。
値ごとに別の関数を書く形では、関数の数が組み合わせの数だけ増える。

### 呼び出しの記法

キーワード引数は、呼び出しの括弧の中に `名前=式` と書く。

- `名前` は一つの式の名前（`ExprIdent`）である。`a.b=1` のように `.` を含む名前は書けない。
- `=` の後ろは、位置引数と同じく任意の式である。命令文脈の値と違い、原子に限らない（`tax=n > 100`）。
- `=` の前後に空白を置いてよい。式文脈の要素のあいだにはどこでも空白を置けるので、ここだけを例外にしない。
- `=` の直後に `=` が来れば、キーワード引数ではない。`f(a==1)` は、比較の式を一つ渡す位置引数の呼び出しのままである。
- 位置引数をすべて書いてから、キーワード引数を書く。キーワード引数の後に位置引数を書くと、その呼び出しについて G01019 を一つ出す。位置は、最初の誤った位置引数の前の `,` から、読み飛ばした引数の終わりまでとする。回復の仕方は「構文木と意味論 IR」に書く。命令文脈と同じ原因なので、同じコードにする。メッセージは、式文脈に無い `*[...]` と `**[...]` を書かない形 `位置引数は、key=value より前に書きます` にする。
- キーワード引数どうしは、どの順に書いてもよい。順は値に影響しない。
- 名前空間を通した呼び出し（`book.yen(...)`）と、名前空間なしで取り込んだ名前の呼び出し（[root ADR 0451](0451-import-listed-names-without-a-namespace.md)）の両方に当てる。
- 連想配列をキーワード引数に展開する記法（命令文脈の `**[式]`）は足さない。式文脈の `**` は累乗の演算子だからである。

### `pub fn` のキーワード引数

`pub fn` のキーワード引数の宣言は、0162 の「キーワード引数」の規則に従う。
違うのは、名前の規則だけである。

- キーワード引数は、位置引数と可変長引数の後ろに置く。`pub fn` には散文スロットと本体が無いので、キーワード引数は引数の並びの最後になる。ほかの位置に置けば E06103 とする。
- 既定の値は、その型のリテラルに限る。既定の値のないキーワード引数は E06103 とする。
- 型は、`.gm` から渡せる型に限る。違えば E06102 とする。
- 名前は、英小文字で始まり、英小文字と数字だけからなる識別子で書く。式文脈で `-` は引き算なので、コマンドの名前の規則から `-` を除いた規則になる。従わない名前（`taxRate`、`tax_rate`）は E06100 とする。
- 名前を文字列で書く形（`("font-size" :: Rat = 10)`）は、`pub fn` では E06100 とする。`pub fn` の関数の名前に文字列を書けないのと同じく、`.emet` の名前と式の名前を一つにするためである。中身が識別子の規則に従う文字列（`("tax" :: Bool = True)`）も、同じく E06100 とする。書き方を一つにするためである。
- `.emet` の中から `pub fn` を呼ぶときは、キーワード引数も位置で渡す。既定の値は使えない。0162 の規則のままである。

E06100 と E06103 のメッセージを、次のように改める。

- E06103 の `キーワード引数は、インラインのコマンドとブロックコマンドだけが持てます: <名前>` を、`キーワード引数は、インラインのコマンド、ブロックコマンド、pub fn の関数だけが持てます: <名前>` にする。`.gm` から呼ぶ関数でない関数についての `キーワード引数は、.gm から呼ぶインラインのコマンドとブロックコマンドの引数にだけ書けます` も、同じく `pub fn` を加える。
- E06100 に、`pub fn のキーワード引数の名前は、英小文字で始まり、英小文字と数字だけで書きます: <名前>` と `pub fn のキーワード引数の名前は、文字列で書けません: <名前>` の二つのメッセージを足す。

[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)（accepted-pending）は、E06100 と E06103 を原因ごとに分ける改番を決めている（[改番の対応表](../research/0547-syntax-diagnostic-number-mapping.md)）。
0547 の改番がこの ADR の実装より先に入ったときは、この ADR の原因は、次のとおり改番の後のコードに従う。
改番が後に入ったときは、0547 の実装がこの ADR の原因も同じく移す。

| この ADR の原因 | 今のコード | 0547 の後のコード |
| --- | --- | --- |
| `pub fn` のキーワード引数の名前が識別子の規則に従わない | E06100 | E06100（公開する名前が規則に合わない） |
| `pub fn` のキーワード引数の名前を文字列で書いた | E06100 | E06107（`pub fn` に公開名の文字列を書く。`pub fn` は .emet の名前を使うという同じ原因） |
| キーワード引数の位置の誤り | E06103 | E06108（引数の並びの誤り） |
| 既定の値が無いか、リテラルでない | E06103 | E06110（既定値が無いか不正） |
| `pub filter` と種類の語の無い関数のキーワード引数 | E06103 | E06103（キーワード引数を持てない宣言に書く） |
| `.gm` から渡せない型 | E06102 | E06102 |

### 引数の対応と評価

式文脈の呼び出しの引数は、次のとおり関数に渡す。

- 位置引数は、0162 の「式文脈からの呼び出し」のとおり、位置引数と可変長引数に順に対応する。位置引数の数は、キーワード引数を数えずに確かめ、合わなければ G02120 とする。
- 書いたキーワード引数は、同じ名前のキーワード引数に渡す。書かなかったキーワード引数は、既定の値を受け取る。
- 関数は、シグネチャの順の位置引数、可変長引数のリスト、キーワード引数の値で呼ぶ。`.emet` の中で同じ値を位置で渡した呼び出しと、同じ値を返す。
- シグネチャにないキーワード引数は、その名前ごとに G02119 とする。位置は、そのキーワード引数の名前である。組み込みの式の関数と構成子に書いたキーワード引数も、同じく G02119 とし、メッセージは「<関数> はキーワード引数を取りません」の形にする。
- 同じ名前を二度書くと、二度めから後のそれぞれを G02077 とする。位置は、そのキーワード引数の全体である。二度めから後の値は捨て、最初の値だけで型を確かめる。
- 値の型が写せなければ G02121 とする。メッセージは、0162 のキーワード引数の形（「<関数> のキーワード引数 <名前> は <型> を求めますが、…」）である。位置は、その値の式である。
- 呼び出しの誤り（G01019、G02077、G02119、G02120、G02121）が一つでもあれば、関数を呼ばない。誤りはどれも、呼ぶ前に分かるものをすべて出す。
- 式の型は評価の前に推論する（0162）。キーワード引数の型は、既定の値をリテラルに限るので、型の変数を含まない。推論は、キーワード引数の値の式に、その型を求める。

diagnostic は、呼び出しの中の位置の順に出す。
同じ入力は、同じ diagnostic の並びを出す。

### 構文木と意味論 IR

- golem-parser の `CallExpr` に、キーワード引数の並びを足す。文法の形は次のとおりとする。規則の名前と細部は、実装で生成器に通して確かめ、変えてよい。ただし、下に書く三つの性質は変えない。

  ```text
  CallExpr      <- ExprIdent (ES Dot ES ExprIdent)? ES LParen ES CallArgs? RParen
  CallArgs      <- CallPosArgs (ES Comma ES CallKwArgs)? / CallKwArgs
  CallPosArgs   <- CallPosArg (ES Comma ES CallPosArg)*
  CallPosArg    <- !CallKwHead Expr
  CallKwArgs    <- CallKwArg (ES Comma ES CallKwArg)* (!(ES Comma))^call_arg_order
  CallKwArg     <- CallKwHead ES Expr
  CallKwHead    <- ExprIdent ES '=' !'='
  %recover call_arg_order SkipCallArgs
  SkipCallArgs  <- (ES Comma ES (CallKwArg / Expr))+
  ```

  一つ目に、位置引数は先読み `!CallKwHead` を持つ。PEG の `Expr` は `tax=false` の `tax` を変数として読んで成功するので、先読みが無いとキーワード引数が位置引数と `=` に分かれる。
  二つ目に、キーワード引数の後に `,` が続けば、ラベル `call_arg_order` で止まる。このラベルを G01019 に対応させる。命令文脈の `arg_order` の回復（`SkipArgs`、命令文脈の位置引数 `PosArg` を読み飛ばす）は式を読まないので、式文脈には当てない。
  三つ目に、回復の `SkipCallArgs` は、残りの引数を式として読み飛ばす。式として読むので、入れ子の括弧と配列の中の `,` や `)` で止まらない。G01019 の位置は、ラベルで止まった `,` から、読み飛ばした最後の引数の終わりまでである。読み飛ばした引数は AST に入れない。
  `call_arg_order` は、[golem-parser ADR 0007](../golem-parser/adr/0007-grammar-label-safety.md) の安全性の検査に通す。`CallKwArgs` の後に正しく続けられるのは `ES RParen` だけなので、`ES Comma` で失敗した入力はどの選択肢でも成功しないと見込む（未確認）。生成器が警告を出したときは、0007 の手順で確かめてから `%safe` を付ける。
- CST に、式の呼び出しのキーワード引数のノードを足す。CST はロスレスなので、空白とコメントを含めて元のテキストに戻る。
- AST の `ECall` に、名前と式の組の並びを足す。並びは書いた順のまま持つ。
- CBOR の呼び出しを `[8, span, tstr, [* expr], [* [tstr, expr]]]` にし、CDDL を同じく改める。キーワード引数の無い呼び出しは、空の並びを持つ。
- プラグインの ABI の版は、[root ADR 0052](0052-plugin-abi-version-bump-rule.md) の規則で決める。ABI の版 9 を含むリリースが、この ADR の実装より前に無ければ 9 のままとし、あれば一つ上げる。

### 整形と言語サーバー

- golem-fmt は変えない。式文脈の中の空白を整えないので、`tax = false` と `tax=false` はどちらも書いたまま残る。
- golem-lsp の semantic tokens は、式の呼び出しのキーワード引数の名前を、命令文脈のキーワード引数のキーと同じく `parameter` に、`=` を `operator` にする。
- golem-lsp の補完で、データ型の構成子を値に補う処理（命令文脈のキーワード引数の値に当てているもの）を、`pub fn` のキーワード引数の値にも当てる。
- 補完とホバーに出す関数のシグネチャは、`.emet` に書いたシグネチャのままなので、キーワード引数も含めて出る。

### 文書

- [docs/markup.md](../markup.md) の「式文脈」に、キーワード引数の書き方を足す。
- 仕様書の「.gm から関数を使う」に、`pub fn` のキーワード引数を足す。
- [docs/diagnostics.md](../diagnostics/diagnostics.md) の G01019、G02077、G02119、G02121、E06100、E06103 の意味とメッセージに、式文脈の呼び出しと `pub fn` を足す。E06103 の「主な原因」の「`pub fn` にキーワード引数を書いた」を消す。
- [docs/golem-emet/specifications.md](../golem-emet/specifications.md) のキーワード引数の説明に、`pub fn` を足す。
- [docs/roadmap.md](../roadmap.md) の「未決事項」から「Emet の式文脈のキーワード引数」を消す。

### ステータスの記録

採択したら、次の ADR のステータスの配列に要素を足す。

[root ADR 0162](0162-calling-emet-functions-from-gm.md) は、「キーワード引数」の節の最後の項目で、`pub fn` がキーワード引数を持たないと決めている。
この ADR はその項目を置き換え、同じ節のほかの項目は変えない。
「式文脈からの呼び出し」の節には、キーワード引数の対応を補う。

```text
{"part":"キーワード引数 の pub fn とフィルタの項目","by":["docs/adr/0613-keyword-arguments-in-expression-calls.md"],"kind":"replace"}
{"part":"式文脈からの呼び出し","by":["docs/adr/0613-keyword-arguments-in-expression-calls.md"],"kind":"supplement"}
```

0162 の「誤りのコード」の節は、E06100 と E06103 の原因とメッセージを決めている。
この ADR は、`pub fn` のキーワード引数の原因とメッセージを補う。

```text
{"part":"誤りのコード","by":["docs/adr/0613-keyword-arguments-in-expression-calls.md"],"kind":"supplement"}
```

[golem-parser ADR 0004](../golem-parser/adr/0004-inline-grammar.md) は、「式文脈」の節の「関数の呼び出し」の項目で、呼び出しを `f(式, ...)` と決めている。
[golem-parser ADR 0013](../golem-parser/adr/0013-splat-after-keyword-arguments.md) は、「規則」の節で G01019 の条件を、「G01019 のメッセージ」の節でそのメッセージを、コマンドの引数について決めている。
この ADR は、どれにも式文脈の呼び出しの規則を補う。

```text
golem-parser ADR 0004: {"part":"式文脈 の 関数の呼び出しの項目","by":["docs/adr/0613-keyword-arguments-in-expression-calls.md"],"kind":"supplement"}
golem-parser ADR 0013: {"part":"規則","by":["docs/adr/0613-keyword-arguments-in-expression-calls.md"],"kind":"supplement"}
golem-parser ADR 0013: {"part":"G01019 のメッセージ","by":["docs/adr/0613-keyword-arguments-in-expression-calls.md"],"kind":"supplement"}
```

## 実装しないこと

- 組み込みの式の関数のキーワード引数。`round(x, 桁数)` の桁数は位置引数のままである。組み込みの関数に省ける値を足すときは、別の ADR で決める。
- `pub filter` のキーワード引数。フィルタは `manifest.toml` から当てるので、式の呼び出しの記法とは関係が無い。
- 式文脈で、連想配列をキーワード引数に展開する記法。
- キーワード引数の既定の値に、リテラルでない式や、ほかの引数から計算した値を書くこと。0162 のままである。
- `.emet` の中の呼び出しでキーワード引数を名前で渡すこと。`.emet` の中の呼び出しはカリー化しており、どこで引数が終わるかが決まらない（0162）。
- 言語サーバーで、キーワード引数の名前そのものを補うこと。命令文脈にも無いので、両方の文脈をまとめて別に決める。
- golem-fmt で、式文脈の `=` の前後の空白を整えること。

## 不変条件

- I1: キーワード引数を持つ `pub fn` を、正しい引数で式文脈から呼んだ値は、書いたキーワード引数にはその値を、書かなかったキーワード引数には既定の値を、シグネチャの順に位置で渡した `.emet` の中の呼び出しの値と等しい。
- I2: 誤りの無い呼び出しの値と diagnostic は、キーワード引数どうしの書く順を入れ替えても変わらない。
- I3: 呼び出しの括弧の中で、キーワード引数の後に位置引数があれば、その呼び出しについて G01019 がちょうど一つ出て、関数は呼ばれない。
- I4: シグネチャにないキーワード引数は、その一つごとに、その名前を位置とする G02119 が出て、関数は呼ばれない。組み込みの式の関数と構成子への、どのキーワード引数も同じである。
- I5: 同じ名前のキーワード引数を k 回（k ≥ 2）書くと、G02077 がちょうど k − 1 回出て、関数は呼ばれない。
- I6: キーワード引数の値の型が写せなければ、その値を位置とし、そのキーワード引数の名前をメッセージに含む G02121 が出て、関数は呼ばれない。
- I7: G02120 が出るかは、キーワード引数の有無と数によらず、位置引数の数だけで決まる。
- I8: `f(a==b)` の形の引数は、どの `a` と `b` についても、位置引数である。
- I9: `=` の前後の空白の有無だけが違う二つの呼び出しは、同じ AST になる。
- I10: キーワード引数を書かない呼び出しだけを含み、キーワード引数を持つ `pub fn` を取り込まない原稿は、この ADR の前と同じ値と diagnostic を出す。
- I11: `pub fn` のキーワード引数の宣言は、名前が `[a-z][a-z0-9]*` の識別子で、位置引数と可変長引数の後ろにあり、型が `.gm` から渡せる型で、既定の値がその型のリテラルのときに限り、E06100、E06102、E06103 のどれも出さない。
- I12: `pub filter` と、種類の語の無い関数のキーワード引数は、E06103 のままである。
- I13: キーワード引数を含む呼び出しの式は、CBOR に符号化して読み戻すと、元の式と等しい。
- I14: 同じ原稿を二度評価すると、diagnostic のコード、位置、メッセージの並びが等しい。並びは、呼び出しの中の位置の順である。

境界の入力は次のとおりである。
`yen` は `pub fn yen :: Nat -> (tax :: Bool = True) -> (unit :: String = "円") -> String`、`sum` は `pub fn sum :: Varargs Nat -> (scale :: Nat = 1) -> Nat` で、合計に `scale` を掛ける関数とする。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `[= yen(1000)]` | `yen 1000 True "円"` と同じ値 | I1, I10 |
| `[= yen(1000, tax=false)]` | `yen 1000 False "円"` と同じ値 | I1 |
| `[= yen(1000, tax=false, unit="ドル")]` と `[= yen(1000, unit="ドル", tax=false)]` | 同じ値 | I1, I2 |
| `[= yen(1000, tax = false)]` | `tax=false` と同じ AST | I9 |
| `[= yen(tax=false, 1000)]` | G01019 が一つ、呼ばない | I3 |
| `[= yen(1000, rate=1)]` | `rate` に G02119、呼ばない | I4 |
| `[= yen(1000, rate=1, cur=2)]` | G02119 が二つ、位置の順 | I4, I14 |
| `[= sqrt(4, x=1)]` | G02119、メッセージは「キーワード引数を取りません」 | I4 |
| `[= yen(1000, tax=false, tax=true)]` | G02077 が一つ、呼ばない | I5 |
| `[= yen(1000, tax=false, tax=true, tax=false)]` | G02077 が二つ | I5 |
| `[= yen(1000, tax=1)]` | `tax` の値に G02121 | I6 |
| `[= yen(tax=false)]` | G02120 | I7 |
| `[= yen(1000, 2000, tax=false)]` | G02120 | I7 |
| `[= yen(1000 == 1000)]` | 位置引数一つ、G02121（真偽値を `Nat` に写せない） | I8 |
| `[= sum()]`、`[= sum(1, 2, 3, scale=2)]` | 0、12 | I1 |
| `pub fn f :: Nat -> (tax :: Bool = True) -> Nat` | 誤り無し | I11 |
| `pub fn f :: (tax :: Bool = True) -> Nat -> Nat` | E06103 | I11 |
| `pub fn f :: Nat -> (tax :: Bool) -> Nat` | E06103 | I11 |
| `pub fn f :: Nat -> (taxRate :: Bool = True) -> Nat` | E06100 | I11 |
| `pub fn f :: Nat -> ("tax" :: Bool = True) -> Nat` | E06100 | I11 |
| `pub fn f :: Nat -> (t2 :: Nat = 0) -> Nat` | 誤り無し | I11 |
| `pub filter "x" f :: (k :: Bool = True) -> Blocks -> Blocks` | E06103 | I12 |
| キーワード引数を含む `DeferredExpr` の CBOR | 読み戻して等しい | I13 |

## 受けいれ条件

- A1: [docs/roadmap.md](../roadmap.md) の「未決事項」から「Emet の式文脈のキーワード引数」が消え、仕様書、[docs/markup.md](../markup.md)、[docs/diagnostics.md](../diagnostics/diagnostics.md)、[docs/golem-emet/specifications.md](../golem-emet/specifications.md) が「文書」の節のとおりに改まっている。レビューで手で確かめる。

I1 から I14 は、自動のテストで確かめる。

## テスト設計

テストの名前は `root ADR 0613 I<番号>: …` とする。

- I3、I8、I9: golem-parser のテストで、境界の表の式を読み、G01019 のコードと位置、AST の形を確かめる。
- I13: golem-doc のテストで、キーワード引数を含む式と含まない式を CBOR に符号化して読み戻す。CDDL との往復のテストにも、キーワード引数を含む式を足す。
- I1、I2、I4 から I7、I14: golem-eval のテストで、境界の表の `yen` と `sum` を持つ `.emet` を取り込んだ原稿を評価する。I1 は、同じ `.emet` の中に位置で渡して呼ぶ `pub fn` を置き、二つの値を比べる。I2 は、キーワード引数が二つと三つの呼び出しで、すべての順を試す。
- I10: golem-eval と golem-driver の今のテストが、変えずに通ることで確かめる。
- I11、I12: golem-emet のテストで、境界の表の宣言を検査し、コードを確かめる。
- golem-lsp のテストで、式の呼び出しのキーワード引数の名前が `parameter` の semantic token になることを確かめる。これは不変条件ではなく、「整形と言語サーバー」の確かめである。

## トレードオフ

式文脈の文法が大きくなる。
呼び出しの括弧の中で `名前=` を先読みする規則が一つ増え、AST と CBOR の呼び出しに欄が一つ増える。
CBOR の形が変わるので、遅らせて評価する式を読むプラグインは、ABI の版が上がるときに作り直しが要る。

キーワード引数の名前の規則が、コマンドと `pub fn` で違う。
コマンドは `-` を含む名前を持てるが、`pub fn` は持てない。
式文脈で `-` が引き算である限り、この違いは避けられない。
`-` を含む名前の値を `pub fn` に渡したい作者は、`fontsize` のように `-` を除いた名前にする。

同じ名前を二度書いたとき、命令文脈は最初の値で続け、式文脈は関数を呼ばない。
コードは同じ G02077 だが、その後の扱いが文脈で違う。
推奨の案は、0162 の「引数の誤りではどれも関数を呼ばない」に合わせることを選んだ。

### 却下した案

1. **足さない**：式の言語を小さく保てる（[golem-eval ADR 0001](../golem-eval/adr/0001-expression-language-and-numerics.md) は、ユーザー定義の関数、条件式、繰り返しを実装しないことに挙げていた）。
   しかし、`pub fn` だけがキーワード引数を書けない例外が残り、省ける値を持つ式の関数は、値ごとに別の関数を書くか、すべての値を毎回書くしかない。
   シグネチャの書き方と関数の表の型はすでにあるので、足すことで増えるのは呼び出しの文法と AST の一つの欄にとどまる。
2. **`名前: 式`**：式文脈では、`:` は連想配列のリテラル `{key: value}` の区切りである。
   呼び出しの括弧の中で同じ記号を別の意味に使うと、`f({a: 1})` と `f(a: 1)` の違いが括弧一つになる。
   命令文脈のキーワード引数は `key=value` なので、`=` にそろえる。
3. **連想配列を一つ渡す（`f(x, {tax: false})`）**：連想配列は、v1 では Emet の関数に渡せない（0162 の「引数の写し方」）。
   渡せるようにしても、キーの名前と値の型と既定の値をシグネチャで確かめられず、型の誤りが関数の中で起きる。
4. **位置引数とキーワード引数を混ぜて書ける**：命令文脈は混ぜることを G01019 にしている。
   式文脈だけで許すと、同じ関数の二つの呼び方で規則が違う。
5. **組み込みの式の関数にもキーワード引数を足す**：今の組み込みの関数に、省ける名前付きの値を持つものは無い。
   要るものが出たときに、関数ごとに決める。

## メンテナーが決めること

1. **足すか**：推奨は、足す。足さない案は「却下した案」の 1 にある。
2. **記法**：推奨は `名前=式`。`名前: 式` の案は「却下した案」の 2 にある。
3. **`=` の前後の空白**：推奨は、許す。式文脈のほかの要素と同じ扱いにするためである。許さない案は、新しい構文の誤りのコードが要り、golem-fmt も変えない限り直せない。
4. **同じ名前を二度書いたときに関数を呼ぶか**：推奨は、呼ばない。0162 は、引数の誤りではどれも関数を呼ばないと決めている。命令文脈の G02077 は最初の値を使って続けるが、式の値は後の式の計算に使われるので、誤りを含む値を先に流さない。
5. **`pub fn` のキーワード引数の名前を文字列で書くこと**：推奨は、どんな文字列も E06100 とする。中身が識別子の規則に従う文字列だけを許す案もあるが、同じ引数に二つの書き方が生まれる。

## 参考文献

- [root ADR 0162](0162-calling-emet-functions-from-gm.md)
- [root ADR 0451](0451-import-listed-names-without-a-namespace.md)
- [root ADR 0052](0052-plugin-abi-version-bump-rule.md)
- [golem-parser ADR 0004](../golem-parser/adr/0004-inline-grammar.md)
- [golem-parser ADR 0007](../golem-parser/adr/0007-grammar-label-safety.md)
- [golem-parser ADR 0009](../golem-parser/adr/0009-syntax-diagnostic-codes.md)
- [golem-parser ADR 0013](../golem-parser/adr/0013-splat-after-keyword-arguments.md)
- [golem-eval ADR 0001](../golem-eval/adr/0001-expression-language-and-numerics.md)
- [golem-fmt ADR 0001](../golem-fmt/adr/0001-formatter.md)
- Koka の名前付きの引数（0162 がシグネチャの書き方の手本にしたもの）
