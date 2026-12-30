# golem-emet 仕様書

golem-emet は、関数を書く言語 Emet（拡張子 `.emet`）を外部ライブラリ `tett23/emet`（`libemet.a`）経由で読み込み、型検査し、評価し、Wasm プラグインへコンパイルするアダプタパッケージである（[docs/adr/0160](../adr/0160-emet-function-language-core.md)、[root ADR 0659](../adr/0659-embed-tett23-emet.md)、[root ADR 0734](../adr/0734-remove-legacy-haskell-emet-interpreter.md)）。
依存する golem のパッケージは golem-syntax（位置と diagnostic）、golem-eval（値と数の演算、`.gm` が使う関数の表の型）、golem-doc（意味論 IR）であり、ほかに peg-runtime と peg-grammar を使う。
golem-driver、golem-evaluate、golem-cli、および golem-lsp が golem-emet に依存する。

## モジュール

旧 Haskell 製 Emet インタプリタ（18 モジュール）およびその固有 diagnostic コードは [root ADR 0734](../adr/0734-remove-legacy-haskell-emet-interpreter.md) により撤去され、以下の組み込みアダプタ層のみで構成される。

- `Golem.Emet.Embed`（および `cbits/golem_emet.{h,c}`）：`libemet.a` の FFI バインディング、Golem プレリュード注入、評価および IDE クエリ入口。
- `Golem.Emet.Embed.Prelude`：`golem::types`、`golem::inline`、`golem::block`、`golem::layout`、`golem::pdf`、`golem::file`、`golem::setting` の Emet のソース。`golem_host` が修飾なしで見せる構築子どうし、型どうしの名前は、モジュールの間で重ねない（[root ADR 0803](../adr/0803-give-pdf-operators-distinct-names.md)）。
- `Golem.Emet.Path`：`import` と要求 `file` のパスの字面の正規化。
- `Golem.Emet.Prim`、`Golem.Emet.Host`：プリミティブ値およびホスト側コールバック型（`Handlers`、`BookSettings`、`EmbedValue`）。
- `Golem.Emet.IR`：意味論 IR と、Golem のライブラリのモジュール `Inline` と `Block` のデータ型の値のあいだの変換（[ADR 0162](../adr/0162-calling-emet-functions-from-gm.md)）。
- `Golem.Emet.Gm`：`.gm` が使う関数の表（`EmbedProgram`、`embedFunctionNamespaces`）、`.emet` のフィルタ、および出力の検査（E06104）。
- `Golem.Emet.Recipes`：`tett23/emet` のレシピ解決。
- `Golem.Emet.Wasm`：`.emet` から Wasm プラグインへのコンパイル（[root ADR 0557](../adr/0557-compile-emet-to-wasm-plugins.md)）。

## 関数のファイルの読み込み

`.gm` が直接取り込む `.emet` のファイルごとに、`loadEntry` が emet の読み込みを一度だけ呼ぶ（[root ADR 0860](../adr/0860-read-each-emet-program-once.md)）。
公開関数の一覧と、使われていない `where` の束縛の diagnostic（E02109）は、読み込んだプログラムから `emet_program_exports_cbor` で受け取る。
E02109 は使い手のファイルの分だけを出し、位置を元のファイルに合わせる。

emet は、`.emet` のソースの構文解析を、golem が登録するコールバックに頼む。
コールバックは、構文木をメモリー、ディスク（`$XDG_CACHE_HOME/golem/emet-cst-v1/`）の順に探す。
どちらにも無いソースが来たときに初めて、emet の文法を解析して peg-hs の interpreter を作り、プロセスが終わるまで使い回す。

emet の文法から interpreter を作れないとき、キャッシュに構文木の無いソースは E01014 になる。
このとき、外部の `peg-hs` は動かさず、失敗をディスクに残さない。
外部の `peg-hs` を探すのは、文法を UTF-8 として読めないときと、コールバックを登録できないときだけである。

## 文法と改行

文法の規則の全体と読み方は、[grammar.md](grammar.md) にある。
文法は peg-hs の引数付き規則で書く。
式、パターン、型の規則は、括弧の中かどうかを表す引数 `nl` を取る。
字句の後ろの空白は、`nl` が真なら改行とコメントを含めて読み（`Sp(True)`）、偽なら空白とコメントだけを読む（`Sp(False)`）。
`nl` が偽の位置で読まれずに残った改行は、項目の区切り（`SepNl`）として読む。

- `(`、`[`、レコードの `{` の中の規則は `nl` を真にして呼ぶ。`case ... of { }` の中の選択肢は、括弧の中でも `nl` を偽に戻す。
- 二項演算子、`=`、`->`、`::`、`,`、`?`、`:` の字句は、後ろの改行をつねに読む。
- `|`、`-` を除く二項演算子、`?`、`:`、`where`、`->` の字句は、前の改行をつねに読む。前に改行を読んでから字句に一致しなければ、後戻りして、改行を区切りとして読み直す。
- 二項演算子の `-` は前の改行を読まない。行頭の `-` は新しい項目の始まりであり、選択肢の負の数のパターンとして読める。
- 三項演算子の真の枝は、`:` を読まない式の規則（`Or(nl, False)`）で読む。条件は `?` を含まない式（`Or(nl, True)`）、偽の枝は任意の式である。
- `;` は字句として持たないので、書けば E01100 になる。

ADR のテスト設計は、`c ? x : xs : ys` を E01100 とするが、この規則では偽の枝が `xs : ys` になり、`c ? x : (xs : ys)` と読む。
ADR の読み方の規則（偽の枝はどの式でもよい）に従った。
真の枝の最上位の `?`（`a ? b ? c : d : e`）は E01100 になる。

使えない予約語（E01102）は、文法の誤りの位置の語で判定する。
誤りの位置がその語の中か直後にあれば、E01100 ではなく E01102 とし、位置をその語にする。
`filter` は予約語なので、組み込みの関数の名前に使えない。
本のフィルタの種類の語 `book` も予約語であり、関数、束縛、パターンの変数の名前に使えば E01102 とする（[root ADR 0610](../adr/0610-emet-book-filters-over-the-whole-document.md)）。
リストの要素を選ぶ関数は `List.select` とした。

実装で決めた細部を次に挙げる。

- `import` のパスは、プロジェクトのルートからの相対パスである。絶対パス、URL、ルートの外を指すパスは G03003、ないファイルは G03002 とする。
- 文字列と文字のリテラルの `\u{...}` の値が Unicode のスカラー値でなければ、E01104 とする（[root ADR 0547](../adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- パターンには負の数のリテラル（`-1`）も書ける。
- レコードは、位置で作る（`Book "題" 2020`）ほか、欄の名前で作れる（`Book { title = "題", year = 2020 }`）。名前で作るときは、すべての欄を一度ずつ書く。欄はパターンで取り出す。
- 型の別名は `pub type` で公開できる。
- 型の別名が、自分自身か、同じファイルのほかの別名を経て自分自身を指すとき、その別名は循環に入る（[root ADR 0627](../adr/0627-report-cycles-of-type-aliases-where-they-are-written.md)）。別名の参照は、本体の型（型の引数とキーワード引数の型の中を含む）に現れる、同じファイルの別名の修飾の無い名前である。修飾名とデータ型を経た参照は数えず、二度定義された名前（E02104）の別名は数えない。循環に入る別名の宣言ごとに E02116 を一つ出し、メッセージに、自分に戻る参照の列のうち最短で、参照を本体の順にたどって先に見つかるものを書く。循環に入る別名は展開せず、その名前だけの型として検査を続けるので、展開した形の型とは一致しない（E02101）。循環に入らない別名が循環に入る別名を指すときは、外側の別名だけを展開する。
- `where` の束縛と同じ名前のパターンの変数は、E02104 とする。どちらを指すかを読み手に推測させないためである。
- 組み込みの型（`Nat`、`String`、`Inlines`、`Blocks`、`Varargs` など）、組み込みのモジュール（`List`、`String`、`Symbol`、`Inline`、`Block`、`Layout`、`Pdf`、`File`、`Setting`）、組み込みのコンストラクタと同じ名前の型とコンストラクタ、組み込みの関数 `div` と同じ名前の関数は、E02104 とする。Golem のライブラリのモジュールの修飾の語（`Inline`、`Block`、`Layout`、`File`、`Setting`）は、そのファイルが取り込むかどうかによらず E02104 とする（[root ADR 0616](../adr/0616-import-the-golem-library-of-emet-explicitly.md)）。

## .gm から使う関数の宣言

`.gm` から使う関数（[ADR 0162](../adr/0162-calling-emet-functions-from-gm.md)）は、シグネチャの `pub` の後ろに種類の語（`inline`、`block`、`filter`、`book`、`fn`）を書き、その後ろに `.gm` に出す名前を文字列で書ける。

```haskell
pub inline "tax-included" taxIncluded :: Nat -> (tax :: Bool = True) -> Inlines
pub inline tags :: String -> Varargs String -> Inlines
pub block "word-table" wordTable :: String -> Blocks -> <file "data/words.tsv"> Blocks
pub filter "first-ruby" firstRuby :: Blocks -> Blocks
pub book "glossary" glossary :: List Blocks -> List Blocks
pub fn total :: List Nat -> Nat
```

- 種類の語は予約語なので、二つ書く（`pub inline fn f`）と E01100 になる。種類の語は `pub` の後ろにだけ書け、データ型と型の別名には書けない。
- キーワード引数は、型の位置に `(名前 :: 型 = 既定の値)` と書く。名前は識別子か文字列（`("font-size" :: Rat = 10)`）で、既定の値は式の文法で読んでから、リテラルかどうかを検査する（E06110）。型の検査では、括弧の中の型の引数と同じである。既定の値を省いた形（`(tax :: Bool)`）も文法としては読み、E06110 とする。
- キーワード引数を持てるのは、`pub inline`、`pub block`、`pub fn` の関数である（`pub fn yen :: Nat -> (tax :: Bool = True) -> String`、[root ADR 0613](../adr/0613-keyword-arguments-in-expression-calls.md)）。`pub fn` のキーワード引数の名前は `[a-z][a-z0-9]*` の識別子に限り、文字列で書けば（`("tax" :: Bool = True)` を含む）E06107、識別子の規則に合わなければ E06100 とする。`pub fn` のキーワード引数は引数の並びの最後に置き、ほかの位置なら E06108 とする。`.emet` の中から `pub fn` を呼ぶときは、キーワード引数も位置で渡す。`pub filter` はキーワード引数を持てない（E06103）。
- `Varargs a`、`Inlines`、`Blocks` は型の別名で、それぞれ `List a`、`List Inline.Inline`、`List Block.Block` である。`.gm` から呼ぶ関数の引数の種類（位置引数、可変長引数、キーワード引数、散文スロット、本体）は、書いた型（`Varargs` とキーワード引数）と、別名を解いた型（`Inlines` と `Blocks`）から決める。型の別名で矢印を隠したシグネチャは、書いた型の引数がないものとして扱う。
- `pub block` は、位置引数、可変長引数、キーワード引数の後に `Inlines` を一つ置け、その後に本体の `Blocks` を置ける（[root ADR 0693](../adr/0693-accept-inline-prose-in-emet-block-commands.md)）。二つ以上の `Inlines` や引数の並びの誤りは E06108 とする。
- 宣言の誤り（E06100 から E06111）は、シグネチャごとに最初の一つだけを出す。誤りのない宣言は `Program` の `programExports` に、関数の名前、引数の種類、戻り値の型、シグネチャの原文とともに入る。
- 式文脈から呼べない関数（`pub fn` でない関数）は、その理由とともに `programOthers` に入る。golem-eval が G02100 のメッセージに使う。

## 型

最上位の関数の型はシグネチャで決まり、`where` の中の束縛と式の型は推論する。
型の検査は二段に分かれる。
構文をたどる段（`Golem.Emet.Check`）は制約を集めるだけで、単一化をしない。
解く段（`Golem.Emet.Solve`）が制約を解く。
制約は次の五つである。

- **等しさ**：二つの型が同じである。単一化で解く。
- **広がり**：一つめの型の値を、二つめの型を求める位置に渡せる。数どうしは順位で比べ、`List`、`Maybe`、組の中に及ぶ。ほかの型は単一化する。
- **述語**：型が「数」「比べられる型」「つなげる型」のどれかを満たす。満たす型は `Golem.Emet.Types` の `holds` の表で引く。
- **算術**：算術の演算子の左右の型と結果の型。左右が数に決まってから結果を決める。
- **符号の反転**：単項の `-` の型と結果の型。

解く段は、決められる制約を決められなくなるまで繰り返す。
`where` の束縛は一つの再帰の組として制約を集めて解き、残った制約に現れない型変数を汎化する。
関数の終わりには、型変数のまま残った制約を、次の既定で一つずつ、制約の順に決める。

1. 数が広がって入る型変数は、そのうちの最も広い数の型にする。
2. 数へ広がって入る型変数は、そのうちの最も狭い数の型にする。
3. 型変数から型変数への広がりは、二つを同じにする。
4. 算術の左右がどちらも型変数なら、どちらも `Rat` にする。片方だけなら、もう片方の型にする。
5. 数でなければならない型変数は `Rat` にする。

比べられる型とつなげる型の述語だけが残った型変数は、そのままにする。
評価器は値から型を引くので、残っても評価は変わらない。

演算子の結果の型は、式文脈の規則に合わせる。

| 演算子 | 結果の型 |
| --- | --- |
| `+`、`*` | 二つの広いほう |
| `-`（二項と単項） | `Int` 以上の広いほう |
| `/` | `Rat` |
| `%` | 右が `Nat` なら `Nat`、ほかは `Int`。左右とも `Nat` か `Int` に限る |
| `div a b` | 左右が `Nat` なら `Nat`、ほかは `Int`。左右とも `Nat` か `Int` に限る |
| `**` | 指数が `Nat` なら底の型、`Int` なら `Rat`。指数は `Nat` か `Int` に限る |
| `==`、`/=`、`<`、`<=`、`>`、`>=` | `Bool`。左右は、広げて同じになる数、`Bool`、`Char`、`String` に限る |
| `&&`、`\|\|` | `Bool` |
| `++` | `String` どうしか、`List` どうし |
| `:` | `List a`。左は `a`、右は `List a` |

`case` の選択肢、三項演算子の枝、リストの要素の型は、広げて同じになる最も狭い型にそろえる。
評価のあいだ、値は狭い型のまま渡ることがある（`Rat` の引数に `Nat` の値が渡る）が、演算の規則は値によらず同じ結果を返す。

## 組み込みのモジュール

組み込みのモジュールは、言語の核と Golem のライブラリに分かれる（[root ADR 0616](../adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
言語の核は、どのファイルからも `import` なしで見える。
Golem のライブラリは Golem に固有の API で、使うファイルが `import Golem.X` の行で取り込んだときにだけ見える。

| 分け | 中身 | 見え方 |
| --- | --- | --- |
| 言語の核 | モジュール `List`、`String`、`Symbol`、組み込みの型、コンストラクタ `True`、`False`、`Nothing`、`Just`、関数 `div`、型の別名 `Varargs` | どのファイルでも見える |
| Golem のライブラリ | `Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting` | 取り込んだファイルでだけ見える |

### Golem のライブラリの取り込み

`import` の後には、文字列のパスのほかに、大文字で始まる語を `.` でつないだモジュールの名前を書ける（`import Golem.Inline`）。
書く位置の制限は、パスの取り込みと同じく無い。
取り込んだモジュールの名前は、名前の最後の語で修飾して参照する（`Inline.text`、`Inline.Inline`、`Inline.Text`）。
`Golem.Inline` を取り込むと型の別名 `Inlines` が、`Golem.Block` を取り込むと型の別名 `Blocks` が見える。

取り込みの誤りは次のとおりである。

- Golem のライブラリのモジュールのどれでもない名前（`import Golem`、`import Golem.Foo`、`import Golem.Inline.Text`、`import Inline`、`import List`）は、名前の位置に E02100「取り込めるモジュール <名前> はありません」とする。小文字で始まる語（`import golem.inline`）は構文の誤り（E01100）である。
- 同じモジュールを一つのファイルで二度取り込むと、二度めより後の取り込みの行ごとに、その行の名前の位置に E02108「Golem.Inline を二度取り込んでいます」を一つ出す。パスの取り込みのように公開の名前ごとには出さない。
- 取り込んでいないモジュールの修飾名（`Inline.text`）か別名（`Inlines`）を書くと、書いた箇所ごとに E02110「Golem.Inline を取り込んでいません（import Golem.Inline を書いてください）」を出す。値の位置、型の位置、コンストラクタとパターンの位置のどれでも同じである。位置は修飾名か別名の範囲で、`Inline.Text s` のようなパターンや型の適用でも、引数を含めない。取り込んだモジュールに無い名前（`Inline.cal`）は E02100 のままである。
- 取り込まずに書いた `File.read` は E02110 だけを出し、E05107 と E05101 を出さない。
- 検査器は、宣言（関数、データ型、型の別名、シグネチャ）を最初の E02110 で止める。そのため、E02110 のあるシグネチャに種類の検査（E06101 など）は出ない。箇所ごとの E02110 は、検査とは別に構文木の修飾名と別名をすべてたどって出す（`golemUses`）。
- 使っていない `import Golem.X` は、`import "パス"` と同じく lint の E07101 とする。使っているかどうかは、そのモジュールの修飾名か別名を一つでも書いたかで決める。

取り込みは推移しない。
`Golem.Inline` を取り込んだファイルを取り込んでも、取り込む側で `Inline.x` を書くには、取り込む側でも `Golem.Inline` を取り込む。
取り込んだ関数の返す `Inlines` の値を受け渡すだけなら、取り込みは要らない。

検査器の scope は、取り込みの行なしで見える Golem のライブラリのモジュールの集合（`scGolem`）を持つ。
ファイルではこの集合は空で、ファイルの `import Golem.X` の行の分を足す。
`<builtin>/` の組み込みのソースは取り込みの規則の対象にせず、すべてのモジュールが見える scope で検査する。
組み込みのソースどうしが互いの型を使うからである。
同梱の `<bundled>/Host.emet` と `<bundled>/Commands.emet` は、使う `Golem.Inline` と `Golem.Block` を取り込む。
REPL のセッションのモジュールと式は、Golem のライブラリのモジュールをすべて取り込んだ状態で検査する（仕様書の「[関数の言語 Emet](../specifications.md#関数の言語-emet)」）。

Golem のライブラリのモジュールの名前、修飾の語、別名の一覧は、`Golem.Emet.Check` の `golemLibrary` の一か所にあり、補完と名前の変更もこの一覧を使う。
IR の型のキー（`<builtin>/Inline.emet#Inline` など）、値と IR の変換、シリアライズの形は変わらず、プラグインの ABI の版も変わらない。

### 言語の核のモジュール

組み込みのモジュール `List` と `String` は、`import` なしで `List.map` のように使う。
二つのモジュールは `.emet` で書いてあり、Haskell で書いたプリミティブの上に高階の関数を載せる。
高階の関数の再帰は末尾呼び出しで書いてあるので、長いリストでも E04101 にならない。
このほかに、モジュールの名前なしで使える関数 `div` と、コンストラクタ `True`、`False`、`Nothing`、`Just` がある。

| 関数 | 型 | 中身 |
| --- | --- | --- |
| `List.length` | `List a -> Nat` | 要素の数 |
| `List.reverse` | `List a -> List a` | 逆順 |
| `List.take`、`List.drop` | `Nat -> List a -> List a` | 先頭から n 個、n 個の後ろ |
| `List.range` | `Int -> Int -> List Int` | 両端を含む整数の列 |
| `List.concat` | `List (List a) -> List a` | 連結 |
| `List.at` | `Nat -> List a -> Maybe a` | 0 から数えた n 番目 |
| `List.isEmpty` | `List a -> Bool` | 空か |
| `List.map` | `(a -> e b) -> List a -> e (List b)` | 各要素に当てる |
| `List.select` | `(a -> e Bool) -> List a -> e (List a)` | 条件に合う要素 |
| `List.foldl` | `(b -> a -> e b) -> b -> List a -> e b` | 左からたたむ |
| `List.foldr` | `(a -> b -> e b) -> b -> List a -> e b` | 右からたたむ |
| `List.any`、`List.all` | `(a -> e Bool) -> List a -> e Bool` | どれかが、すべてが条件に合うか |
| `List.concatMap` | `(a -> e (List b)) -> List a -> e (List b)` | 当てて連結 |
| `List.zip` | `List a -> List b -> List (a, b)` | 二つの列の組の列。短いほうの長さ |
| `String.length` | `String -> Nat` | Unicode のスカラー値の数 |
| `String.chars` | `String -> List Char` | 字のリスト |
| `String.fromChars` | `List Char -> String` | `chars` の逆 |
| `String.fromChar` | `Char -> String` | 一字の文字列 |
| `String.join` | `String -> List String -> String` | 区切りを挟んでつなぐ |
| `String.split` | `String -> String -> List String` | 区切りで分ける。区切りが空なら一字ずつ |
| `String.lines` | `String -> List String` | 改行で分ける。最後の改行の後ろの空の行は含めない |
| `String.trim` | `String -> String` | 前後の空白を除く |
| `String.startsWith`、`String.endsWith`、`String.contains` | `String -> String -> Bool` | 一つめの文字列で始まるか、終わるか、含むか |
| `String.replace` | `String -> String -> String -> String` | 一つめを二つめに置き換える。一つめが空なら何もしない |
| `String.take`、`String.drop` | `Nat -> String -> String` | 先頭から n 字、n 字の後ろ |
| `String.fromNat`、`String.fromInt`、`String.fromRat` | 数 `-> String` | 本文に埋め込むときと同じ書き方の文字列。小数点以下が 1000 桁を超えれば G02102 |
| `String.toNat`、`String.toInt` | `String -> Maybe Nat`、`String -> Maybe Int` | ASCII の十進の数字（`toInt` は前の `-` も）だけからなれば、その数 |
| `String.all`、`String.any` | `(Char -> e Bool) -> String -> e Bool` | 各字について |
| `String.map` | `(Char -> e Char) -> String -> e String` | 各字に当てる |

型クラスを足せば多相になる関数（並べ替え、要素の有無）は、まだ持たない。

Golem のライブラリのモジュール `Inline` と `Block` は、意味論 IR のデータ型を持つ（[ADR 0162](../adr/0162-calling-emet-functions-from-gm.md)）。
コンストラクタは、プラグインとの ABI のシリアライズ形式と同じ範囲である。

| データ型 | コンストラクタ |
| --- | --- |
| `Inline.Inline` | `Text String`、`Ruby RubyAnnotation`、`Kenten (Maybe String) Inlines`、`Color Symbol Inlines`、`CharStyle Symbol Inlines`、`Tcy String`、`Warichu String`、`Upright String`（[root ADR 0380](../adr/0380-extended-japanese-composition.md)）、`Number Int (Maybe NumberStyle)`、`Ref RefKind String`、`Deferred Deferred`、`Note Blocks`、`Sidenote Blocks`（本文は段落の並び。[docs/adr/0263](../adr/0263-notes-with-more-than-one-paragraph.md)）、`Endnote Blocks`（章末の注。[root ADR 0412](../adr/0412-a-separate-channel-for-endnotes.md)）、`IndexMark (List Inlines) (List String) IndexKind`（[docs/adr/0265](../adr/0265-index-cross-references-page-ranges-and-section-headings.md)。`IndexKind` は `IndexPoint`、`IndexRangeBegin`、`IndexRangeEnd`、`IndexSee SeeKind (List String)`、`SeeKind` は `SeeAuto`、`SeeOnly`、`SeeAlso`）、`Cite (List CiteItem)`（[docs/adr/0266](../adr/0266-citation-locators-and-multiple-keys.md)。`CiteItem String (Maybe Locator) Inlines Inlines` はキー、位置、前置き、後置き、`Locator String LocatorValue` は CSL の位置の種類の語と値、`LocatorValue` は `LocNumber Nat`、`LocRange Nat Nat`、`LocText String`）、`ProofComment String`、`LineBreak`、`Aki AkiAmount`、`ChannelItem String (Maybe String) (Maybe String) Inlines`、`Link String Inlines`（[docs/adr/0182](../adr/0182-external-links.md)）、`Lang String Inlines`（[docs/adr/0187](../adr/0187-inline-language-switch.md)。組み込みの `plain` は中の文字を返す）、`Fill`、`Distribute AkiAmount Inlines`（[root ADR 0491](../adr/0491-fill-distribute-and-distributed-alignment.md)。幅と語句。組み込みの `plain` は語句の文字を返す）、`Unit (Maybe Symbol) UnitClass UnitVertical (Maybe String) String`（一塊のインライン。フォントの役割、外から見た文字の種類、縦組みでの向き、読み、文字列。[root ADR 0602](../adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)。組み込みの `plain` は文字列を返す）、`QuoteMark QuoteSide String`（`[q]` が置いた、括弧でも両用の文字でもない引用符。PDF では開きを始め括弧類、閉じを終わり括弧類として組む。[root ADR 0631](../adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)。組み込みの `plain` は文字列を返す）、`JoinLeft`、`JoinUp`（表のセルの結合の印。表のセルのただ一つのインラインのときだけ受け付ける。[root ADR 0636](../adr/0636-join-table-cells-and-break-lines-in-cells.md)。組み込みの `plain` は空の文字列を返す）、`TikzInline String (List LocatedText) (Maybe LocatedText)`（行の中の TikZ の図。代替文字列、中身、引数。[root ADR 0786](../adr/0786-place-tikz-pictures-in-lines.md)。組み込みの `plain` は代替文字列を返す） |
| `Inline.QuoteSide` | `QuoteOpening`（開きの引用符）、`QuoteClosing`（閉じの引用符）（[root ADR 0631](../adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)） |
| `Inline.UnitClass` | `UnitIdeograph`（和文の一字と同じ）、`UnitWestern`（欧文の一語と同じ） |
| `Inline.UnitVertical` | `UnitSideways`（横組みで組み、時計回りに 90 度回す）、`UnitUpright`（文字ごとの向きの規則に従う） |
| `Inline.RubyAnnotation` | `RubyAnnotation Inlines String (Maybe String)`（親文字、読み、反対側の読み。[root ADR 0511](../adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。ルビの個別指定は、入力のルビをそのまま返すと引き継ぐ。ルビを新しく作ると既定の個別指定になる（[Golem ADR 0379](../adr/0379-extended-ruby-placement.md)） |
| `Inline.NumberStyle` | `Kanji`、`KanjiDigits`、`TateChuYoko` |
| `Inline.RefKind` | `RefNumber`、`RefTitle`、`RefPage`、`RefNumberFull`、`RefNumberBare`（終わりの二つは `[ref-number]` の `form=full` と `form=bare`。[root ADR 0851](../adr/0851-refer-to-numbers-as-their-formats-write-them.md)） |
| `Inline.AkiAmount` | `Zw Rat`、`Sp Nat` |
| `Inline.Deferred` | なし（中身の読めない値） |
| `Inline.Span` | なし（中身の読めない値。ソースの範囲か、範囲の無いことを表す。[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)） |
| `Inline.Arg` | `Word String`、`Keyword String String`（`Inline.call` に渡す語の位置引数と、語のキーワード引数。[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `Block.Block` | `Paragraph (Maybe String) Inlines`、`KeyedParagraph String (List StyleKey) Inlines`（キーのある段落スタイルの段落。[Golem ADR 0467](../adr/0467-override-paragraph-style-keys-with-style-arguments.md)）、`Heading Nat HeadingAttrs Inlines`、`BulletList (List ListItem)`、`OrderedList (List ListItem)`、`DefList (List DefGroup)`、`TableBlock Table`、`KeyedTableBlock Table (List StyleKey)`（セルの段落スタイルがキーを持つ表）、`CodeBlock Code`、`FigureBlock Figure`、`ChannelOutput Channel`、`ForcedBreak BreakKind`、`PageControl PageControl`、`BlankLines Nat`、`Separator String`、`TextArtBlock (List String) (Maybe Symbol) (Maybe String) Rat`（文字で描いた絵。行、フォントの役割、読み、縮める倍率の下限。[root ADR 0602](../adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)）、`TocBlock Nat (List Block)`（手で組んだ目次。深さと、空でない本体。[root ADR 0850](../adr/0850-check-and-tag-hand-set-tables-of-contents.md)） |
| `Block.StyleKey` | `StyleKey String StyleValue`（段落スタイルのキーと値。キーの名前の順に並ぶ） |
| `Block.StyleValue` | `StyleWord String`、`StyleString String`（書いたとおりの語か文字列） |
| `Block.HeadingAttrs` | `HeadingAttrs { tocTitle :: Maybe Inlines, number :: Maybe Nat, nonumber :: Bool, notoc :: Bool }` |
| `Block.ListItem` | `ListItem (Maybe Nat) (List Block)`（番号と中身） |
| `Block.DefGroup` | `DefGroup (List Inlines) (List Blocks)`（語と定義） |
| `Block.Alignment` | `AlignDefault`、`AlignLeft`、`AlignCenter`、`AlignRight` |
| `Block.Table` | `Table { aligns :: List Alignment, widths :: List ColumnWidth, caption :: Maybe Inlines, nonumber :: Bool, style :: Maybe String, header :: List Inlines, rows :: List (List Inlines) }`（[docs/adr/0262](../adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)） |
| `Block.ColumnWidth` | `ColumnAuto`、`ColumnZw Rat`、`ColumnAbs Nat`（sp）、`ColumnPercent Rat` |
| `Block.Code` | `Code { lang :: Maybe String, numbers :: Maybe Bool, file :: Maybe String, caption :: Maybe Inlines, diff :: Bool, lines :: List CodeLine, nonumber :: Bool }` |
| `Block.CodeLine` | `CodeLine { text :: String, number :: Maybe Nat, mark :: Maybe DiffMark, highlight :: Bool, callouts :: List Nat }` |
| `Block.DiffMark` | `Added`、`Removed`、`Unchanged` |
| `Block.Figure` | `Figure { source :: FigureSource, web :: Maybe String, alt :: String, wrap :: Maybe Wrap, width :: Maybe String, caption :: Blocks, page :: Maybe Nat, rotate :: Bool, nonumber :: Bool }` |
| `Block.FigureSource` | `FigureFile String`、`FigureTikz (List LocatedText) (Maybe LocatedText)`（[root ADR 0701](../adr/0701-carry-tikz-source-in-the-figure-ir.md)） |
| `Block.LocatedText` | `LocatedText { span :: Span, text :: String }` |
| `Block.Wrap` | `WrapStart`、`WrapEnd` |
| `Block.Channel` | `TocOutput Nat`、`IndexOutput`、`BibliographyOutput`、`CustomOutput String (Maybe String)` |
| `Block.BreakKind` | `BreakPage`、`BreakRecto`、`BreakVerso`、`BreakColumn` |
| `Block.PageControl` | `NoBreak`、`NoBreakLines Nat`、`NeedLines Nat`、`AdjustLines Int`、`ColumnSwitch (Maybe String)`（[root ADR 0717](../adr/0717-switch-the-column-layout-in-the-manuscript.md)） |

ADR は注と傍注の本文を `Blocks` と書くが、ABI と意味論 IR の注の本文はインラインの列なので、`Inlines` にした。

`Block.Separator String` は、原稿の `---` や `@separator 名前` と同じ名前付き区切りを作る（[root ADR 0398](../adr/0398-styled-separators-in-manuscripts.md)）。
通常の公開ブロック関数は従来どおり `BlankLines` を返せない。
`[separators.名前]` の `function` と `command` で指定した区切り関数だけは、返す列の最上位に `BlankLines` を置ける。
区切り関数の返す列が空でもよいが、入れ子の `BlankLines` と、深さによらず `Separator` は拒否する。
区切り関数の結果は原稿の区切り位置に展開し、再帰的な区切りの展開はしない。

コードの行の原稿の範囲（[docs/adr/0218](../adr/0218-page-starts-inside-code-blocks.md)）は、ブロックの範囲と同じく `CodeLine` の欄に出さない。
受け取ったまま返したコードの行は範囲を保ち、関数が作ったコードの行は範囲を持たない（`Nothing`）。

よく使うノードを作る関数は次のとおりである。

| 関数 | 型 | 中身 |
| --- | --- | --- |
| `Inline.text` | `String -> Inlines` | テキスト |
| `Inline.ruby` | `String -> Inlines -> Inlines` | 読みと親文字のルビ。原稿の `[ruby 読み: 親文字]` と同じ順に受け取る（[root ADR 0511](../adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)） |
| `Inline.style` | `String -> Inlines -> Inlines` | 文字スタイル |
| `Inline.color` | `String -> Inlines -> Inlines` | 色 |
| `Inline.kenten` | `Inlines -> Inlines` | 既定の形の圏点 |
| `Inline.tcy` | `String -> Inlines` | 縦中横 |
| `Inline.note` | `Inlines -> Inlines` | 本文を段落スタイルのない段落一つとする脚注 |
| `Inline.unknownEmojiShortcode` | `String -> Inlines` | 文字列をそのままテキストにして返し、呼び出しの位置に警告 G02348 を一つ出す（下の「diagnostic を出す組み込み」） |
| `Inline.unknownEmojiShortcodeAt` | `Inline.Span -> String -> Inlines` | 文字列をそのままテキストにして返し、渡された範囲に警告 G02348 を一つ出す（下の「diagnostic を出す組み込み」） |
| `Inline.malformedNumberSugar` | `Inline.Span -> String -> Inlines` | 文字列をそのままテキストにして返し、渡された範囲に警告 G02350 を一つ出す（下の「diagnostic を出す組み込み」） |
| `Inline.malformedRubySugar` | `Inline.Span -> String -> Inlines` | 文字列をそのままテキストにして返し、渡された範囲に警告 G02351 を一つ出す（下の「diagnostic を出す組み込み」） |
| `Inline.unknownKunojiArgument` | `String -> Inlines` | 何も返さず、呼び出しの位置にエラー G02352 を一つ出す（下の「diagnostic を出す組み込み」） |
| `Inline.plain` | `Inlines -> String` | テキスト、ルビの親文字、圏点と色と文字スタイルの中身、縦中横、割注、正立欧文、数をつないだ文字列 |
| `Block.paragraph` | `Inlines -> Blocks` | 段落 |
| `Block.styled` | `String -> Inlines -> Blocks` | 段落スタイルを付けた段落 |
| `Block.separator` | `String -> Blocks` | 名前を持つ区切りのブロック |
| `Block.bullets`、`Block.numbered` | `List Blocks -> Blocks` | 箇条書き、番号付きリスト |
| `Block.table` | `List Inlines -> List (List Inlines) -> Blocks` | 見出しの行と本体の行の表 |
| `Block.definitions` | `List (Inlines, Blocks) -> Blocks` | 定義リスト |
| `Inline.spanOf` | `Inline.Inline -> Nat -> Nat -> Inline.Span` | 地の文の `s` 文字めから `e` 文字めの手前までの文字の、原稿の範囲（[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)） |
| `Block.spanOf` | `Block.Block -> Inline.Span` | ブロックの原稿の範囲 |
| `Inline.at`、`Block.at` | `Inline.Span -> Inline.Inline -> Inline.Inline`、`Inline.Span -> Block.Block -> Block.Block` | ノードに範囲を与える |
| `Inline.inherit`、`Block.inherit` | `Inline.Inline -> Inline.Inline -> Inline.Inline`、`Block.Block -> Block.Block -> Block.Block` | 二つめのノードに、一つめのノードの隠れた欄を付ける（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `Inline.call` | `Inline.Span -> String -> List Inline.Arg -> <command> Inlines` | インラインのコマンドをフィルタからその場で呼ぶ（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `Symbol.name` | `Symbol -> String` | 記号を意味論 IR に保存するときの名前（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |

値の中のソースの位置、ブロックのラベルと言語（[docs/adr/0187](../adr/0187-inline-language-switch.md)）、注の番号とラベル（[root ADR 0422](../adr/0422-references-to-notes.md)）、遅延した式は、データ型の欄に出さない（`Golem.Emet.IR`）。
外から来たノードは、宣言の欄の後ろに、それらを引く添字を一つ多く持つ。
パターンは宣言の欄だけを照合するので、関数からは見えない。
関数が作ったノードは添字を持たず、呼び出しの位置を持つ。
フィルタが作ったノードは、作った構成子の式の `.emet` の範囲（構成の位置）を持ち、意味論 IR に戻すときに、仕様書の「[フィルタが作ったノードの位置](../specifications.md#フィルタが作ったノードの位置)」の規則で原稿の範囲を借りる（[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
関数が作ったブロックは言語を持たず、外のブロックの言語を受け継ぐ。
ただし、`Separator` は言語を持てず、外の `@lang` により言語が付いた結果は不正な IR として拒否する。
`style.toml` の区切り関数として呼ぶ場合は、言語のない最上位の結果として展開する。
`Inline.Deferred` のコンストラクタ `Opaque` は利用者に見せず、値は遅延した式の添字である。

`Span` は、原稿の範囲を Emet の値として扱うための型である（[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
`Inline.spanOf t s e` は、地の文 `t` の出どころの表を引き、`s` 文字めから `e` 文字めの手前までを覆う最小の原稿の範囲を返す。
`s` と `e` が等しいときの長さ 0 の範囲、`t` が地の文でないとき、`t` が原稿の位置を持たないとき（借りた位置だけを持つときを含む）の値は、仕様書の「[位置の値 `Span`](../specifications.md#位置の値-span)」の節で定める。
`e` が地の文の長さを超えるときと、`s` が `e` より大きいときは、G02355 のエラーとし、評価を止める。
主の位置は `spanOf` を呼んだ式の `.emet` の範囲で、`t` が原稿の位置を持つときは、それを副の位置に置く。
`Block.spanOf` はブロックの原稿の位置を返し、持たないときは空の Span を返す。
`Inline.at` と `Block.at` は、ノードの原稿の位置を与えた `Span` にして返す。
空の Span を与えたときは、ノードをそのまま返す。

`inherit old new` は、`old` が原稿の位置を持たないとき（借りた位置だけを持つときを含む）は `new` を返す。
`old` と `new` のコンストラクタが違うときは、G02353 のエラーを `old` の位置に出し、`new` を返す。
それ以外のときは、`new` の宣言の欄の後ろに、`old` の隠れた欄（添字と構成の位置）を付けて返す。
地の文どうしで文字列が違うときは、`old` の原稿の範囲を与えた印（`at` と同じもの）を足し、`new` の文字列の全体をその範囲に写す。

`Inline.call` の評価の文脈、残す状態と捨てる状態、G02354 は、仕様書の「[フィルタからのコマンドの呼び出し `Inline.call`](../specifications.md#フィルタからのコマンドの呼び出し-inlinecall)」の節で定める。
評価器は、`Inline.call` を、呼び出し側が渡すハンドラ（`Calls`）で評価する。
ハンドラはフィルタを当てるとき（`callFunctionFiltered`）にだけ渡り、ほかの文脈で呼んだときは E05109 とする。
ハンドラが返した手数はフィルタの手数に足し、残りの手数を超えれば手数の上限（E04100）で止める。

組み込みのモジュール `Symbol` は `Symbol.name` だけを持つ。
`Symbol` は組み込みの型とモジュールの名前なので、利用者の型とコンストラクタの名前に使えない（E02104）。

高階の関数は、渡された関数の要求をそのまま自分の要求にする型を持つ（[docs/adr/0161](../adr/0161-emet-requirements-and-driver-handlers.md)）。
Golem のライブラリのモジュール `File` は `File.read` だけを持つ。
`File.read` の型は引数の文字列のリテラルで決まるので、検査器が特別に扱う（「要求」の節）。
`File` は組み込みのモジュールの名前なので、取り込むかどうかによらず、利用者の型とコンストラクタの名前に使えない（E02104）。

Golem のライブラリのモジュール `Setting` は、本の設定を読む型と値を持つ（[root ADR 0614](../adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。

```haskell
pub data WritingMode = Horizontal | Vertical
pub data VerticalNumbers = Kanji | KanjiDigits | Tcy | Auto | AutoDigits
pub writingMode :: <setting "writing-mode"> WritingMode
pub verticalNumbers :: <setting "vertical-numbers"> VerticalNumbers
```

`writingMode` と `verticalNumbers` は引数の無いプリミティブで、参照したときに要求が生じる。
評価器は、参照した位置で、ハンドラの欄 `handleSettings`（`BookSettings`）の値を、`-` で区切った語の頭を大文字にしてつないだコンストラクタにして返す（`kanji-digits` は `KanjiDigits`）。
欄は `Handlers` の必須の欄で、値の無いハンドラは作れない。
`noHandlers` と REPL の評価は、組み込みの既定 `defaultBookSettings`（`horizontal` と `kanji`）を持つ。
golem-evaluate は、`golem build`、`golem check`、LSP では `style.toml` から、`golem svg` では `--style` のファイルか組み込みの設定から、プラグインの本の文脈（`hostContext`）と同じ値を作って渡す。
同梱の命令は、`setting` を要求できない（`permits` が拒む）。

### diagnostic を出す組み込み

文字列を受けて一つの決まったコードの diagnostic を出し、評価を止めない組み込みの関数は、次の五つである。
`inherit` の G02353 と `Inline.call` の G02354 も評価を止めないが、上の節で扱う。
関数ごとに出すコードを一つに決めてある。
初めの四つは警告を出し、文字列をそのままテキストにして返す。
`Inline.unknownKunojiArgument` はエラーを出し、何も返さない。
エラーでも評価は止めず、ほかの箇所の diagnostic も同じ実行で報告する。

| 関数 | diagnostic | 使うところ |
| --- | --- | --- |
| `Inline.unknownEmojiShortcode` | G02348 | 絵文字の短縮名の命令（`extensions/emoji.emet`）が、表に無い短縮名を `:名前:` のまま返す（[root ADR 0602](../adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)） |
| `Inline.unknownEmojiShortcodeAt` | G02348 | 絵文字の糖衣構文のフィルタ（`extensions/emoji-sugar.emet`）が、表に無い短縮名を `:名前:` のまま返す（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `Inline.malformedNumberSugar` | G02350 | 数の糖衣構文のフィルタ（`extensions/number-sugar.emet`）が、形の合わない記法を書いたとおり返す（[root ADR 0603](../adr/0603-move-sugar-syntax-into-emet-filters.md)） |
| `Inline.malformedRubySugar` | G02351 | ルビの糖衣構文のフィルタ（`extensions/ruby-sugar.emet`）が、親文字か読みの無い記法を書いたとおり返す（[root ADR 0603](../adr/0603-move-sugar-syntax-into-emet-filters.md)） |
| `Inline.unknownKunojiArgument` | G02352（エラー） | くの字点の命令（`extensions/kunoji.emet`）が、`voiced` でない位置引数を受けて何も返さない（[root ADR 0604](../adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)） |

これらの関数は要求を持たず、ドライバの作用も使わないので、型の上では純粋な関数である。
評価器は、呼び出しのたびに diagnostic を一つ集め、関数の呼び出しの結果とともに返す（命令では `evalCallWarned`、フィルタでは `evalCallFiltered`）。
`Span` を取らない二つ（`Inline.unknownEmojiShortcode` と `Inline.unknownKunojiArgument`）の diagnostic の位置は、`.gm` の命令から呼んだときはその命令の位置、`[[filters]]` のフィルタから呼んだときはフィルタを当てたファイルの先頭である。
`Span` を取る三つは、渡された範囲に diagnostic を出し、空の Span のときは、組み込みを呼んだ式の `.emet` の範囲に出す（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。
フィルタは、記法を書いた範囲を `Inline.spanOf` で求めて渡す。
呼び出しが誤りで止まったときも、止まるまでに集めた diagnostic を報告する。
`.gm` の評価は、インラインとブロックの命令を呼ぶたびに、その呼び出しで集めた diagnostic をすべて報告する。

## 要求

関数の要求（[docs/adr/0161](../adr/0161-emet-requirements-and-driver-handlers.md)）は、型 `TF` の矢印ごとの列（`Row`）として持つ。
列は要求の集合と、開いた列の変数からなる。
列の変数は型の変数と同じ番号の空間を使い、一つの番号は型か列のどちらか一方の変数である。
シグネチャで同じ名前を型の変数と列の変数の両方に使えば E02114 とする。
型の別名とデータ型の定義には、列の変数を書けない（E02114）。
型の別名とデータ型の引数は型であり、列を当てる手段がないためである。
`::` の直後の列は、スキームの「参照したときの列」として持つ。

要求の記法の誤りは、シグネチャごとにまとめて出す。

- 一覧にない種類（E05100）は、シグネチャの中のすべてを一つの diagnostic に並べる。位置は最初のものである。
- `file` にパスが一つでない（`<file>`、`<file "a" "b">`）ものは E02114 とする。要求の列の形の誤りは、E02114 一つにまとめる（[root ADR 0547](../adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- パスは `Golem.Emet.Path` で字面のまま正規化し、絶対パス、URL、ルートの外は G03003 とする。シンボリックリンクの解決は、ファイルを読む golem-driver が行う。
- 一つの列の同じ要求は E05102、大文字と小文字だけが違う二つのパスは G03004 とする。
- `command` は引数を取らない。引数を書いたもの（`<command "a">`）は E02114 とする。
- `setting` は名前を文字列で一つ取る。名前が一つでない（`<setting>`、`<setting "a" "b">`）ものは E02114 とする。名前が `writing-mode` と `vertical-numbers` のどちらでもなければ、要求ごとにその位置に E05111「知らない設定の名前です: <名前>（読める設定: vertical-numbers、writing-mode）」を出し、E05100 は出さない。名前の誤った要求は、列に入れない。

要求の種類は `file`、`command`、`setting` の三つである。
`setting` は本の設定を読む要求で（[root ADR 0614](../adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）、二つの要求は種類と名前がどちらも等しいときに同じである。
`setting` は、関数の種類の語によらずどの関数も持てる。
`command` は `Inline.call` の要求で、ハンドラはフィルタを当てるときにだけ golem-driver が渡す（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。
`pub inline`、`pub block`、`pub fn` の関数の型が `command` を持つときは、E05110 をシグネチャのその要求の位置に出す。
これらの関数は `.gm` から呼ばれ、そこには `command` のハンドラが無いためである。
`pub filter` の関数と、種類の語の無い関数には出さない。

検査は次のとおりである。

- 本体の列（等式の引数の数を n として、n 個目の矢印の列。n が 0 なら `::` の直後の列）を、本体を検査するあいだの「囲む列」とする。
- 矢印を一つ適用するたびに、その矢印の列が囲む列に含まれるという制約（`KRow`）を出す。引数のない関数と、値の `where` の束縛を名前で参照したときは、その参照の列について同じ制約を出す。部分適用は、本体の矢印まで適用しないので、要求を持たない。
- `File.read` の引数が文字列のリテラルなら、そのパスの `file` を要求する呼び出しとし、型を `String` とする。リテラルでない引数と、`File.read` を値として使うことは E05107 とする。核の形では、パスを正規化した文字列にする。
- 関数を、関数の型を求める位置に渡すときは、渡す関数の列が求める型の列に含まれればよい（要求の少ない関数を渡せる）。含まれなければ E02101 とする。引数と結果の型は単一化する。
- 本体の前の矢印と、n が 1 以上のときの `::` の直後に書いた列は E05106 とする。型の別名から来た列も同じで、そのときの位置はシグネチャの型である。
- `where` の束縛は、シグネチャがあればその本体の列を囲む列とする。なければ新しい列の変数を囲む列とし、推論した列の変数は型の変数と同じく汎化する。

解く段は、列の単一化と包含を次のように扱う。

- 二つの列を等しくするときは、片方にない要求を、もう片方の変数に入れる。変数のない列とシグネチャの変数（固い変数）は、何も受け取らない。
- 包含の制約では、囲む列にない要求を、囲む列の変数に入れる。変数がなければ、呼び出しなら E05101、関数の型の比較なら E02101 とする。呼び出しの列の変数がまだ決まらなければ、制約を待たせる。
- ほかに決められる制約がなくなったら、待っている包含の制約の一つに既定を当てる。囲む列の変数は呼び出しの列の変数を受け取り、変数のない列に入る呼び出しの列の変数は空の列になる。この既定は `where` を汎化する前にも当てる。

E05108（情報）は、最上位の関数の本体の列が閉じているときに、等式の中のどの呼び出しの列にも現れない要求について出す。
位置は書いた要求で、別名から来た要求ならシグネチャである。
`where` の束縛のシグネチャには出さない。
束縛の制約は汎化の時点で解き終わっておらず、本体が使うかどうかを決められないためである。

`Program` は、すべての `.emet` の最上位と `where` のシグネチャに書いた `file` の要求を、書いた位置とともに持つ（`programRequirements`）。
golem-driver は、これを `manifest.toml` の `[functions.requires]` と突き合わせて E05104 を出す。
`command` の要求は `programRequirements` に入れず、E05104 の対象にしない。
名前の正しい `setting` の要求は、書いた位置とともに `programRequirements` に入れる。
golem-evaluate は、これがあるときに `style.toml` を評価が読むファイルに加える。
E05104 の対象は `file` だけである。

## 評価

評価器は、継続を明示したスタックを持つ抽象的な計算機である。
末尾の位置（等式の右辺、`case` の選択肢とガードの右辺、三項演算子の枝、`&&` と `||` の右辺）の呼び出しは、呼び出し元の枠を置き換えるので、深さを増やさない。
末尾でない呼び出しの枠の数が 10000 を超えると E04101 とする。

比較、算術、`++` の演算子は、左の値の型から実装の表（`instancesOf`）を引いて呼ぶ。
型クラスの辞書渡しと同じ形であり、型クラスを足すときは、利用者のデータ型の行を表に足す。
そのときは、コンストラクタの値に型を持たせる。

手数は、関数の呼び出し、プリミティブの呼び出し、コンストラクタの適用、演算子、等式と選択肢の選択、`where` の束縛の評価を一つずつ数える。
`++` と、文字列とリストを作るプリミティブは、作った値の長さも足す。
手数が上限の 100,000,000 を超えると E04100 とする。

値の長さは、値を作る前に、引数だけから任意精度の整数（`Integer`）で求める（[docs/adr/0223](../adr/0223-emet-sizes-before-building-values.md)）。
評価器は、プリミティブか `++` を当てるたびに、残りの手数（上限 − 今の手数 − 1）を任意精度で求め、長さが残りを超えれば、値を作らずに E04100 とする。
超えなければ値を作り、1 と長さを手数に足す。
E04100 のコード、メッセージ、位置は、上限を超えたのが簡約か長さかによらない。
E04100 で止まった呼び出しの手数（`evalCallCounted` が返す値）は、上限 + 1 である。
手数と上限は、どのターゲットでも 64 ビットの `Int64` で表す。
wasm32 の `Int` は 32 ビットなので、`Int` で数えると、ネイティブと止まる位置が変わりうるためである。
フィルタの上限（`filterFuel`）も任意精度で求め、`Int64` の最大値で頭打ちにする。
上限が `Int64` の最大値のときは、上限 + 1 が `Int64` に収まらないので、E04100 で止まった呼び出しの手数が上限 + 1 であること（[docs/adr/0223](../adr/0223-emet-sizes-before-building-values.md) の S5）は成り立たない（[docs/adr/0236](../adr/0236-record-what-implementations-decided-found-by-the-second-review-of-2026-11-08.md)）。
長さを求めるために引数を走査する手間は、引数がすでに手数に数えてあるので、手数に足さない。
`PrimValue` のリストは自分の長さを持つので、別の値の中で何度も共有されたリストの長さも、その要素を変換せずに求まる。

| 操作 | 値の長さ |
| --- | --- |
| `List.range x y` | max(0, y − x + 1) |
| `String.replace from to s` | `from` が空なら \|s\|、そうでなければ \|s\| + c × (\|to\| − \|from\|)。c は `Data.Text` の `count` が数える、`s` の中の重ならない `from` の数 |
| `String.join sep xs` | Σ\|x\| + \|sep\| × max(0, n − 1)。n は `xs` の要素の数 |
| `List.concat xss` | Σ\|xs\| |
| `++`（文字列とリスト） | \|a\| + \|b\| |
| `:` | 1 |
| `String.fromChars xs` | `xs` の字の数 |
| `String.chars s` | \|s\| |
| `String.split sep s` | `sep` が空なら \|s\|、そうでなければ `sep` の重ならない数 + 1 |
| `String.lines s` | LF の数。`s` が空でなく LF で終わらなければ、それに 1 を足す |
| `String.trim s` | 前後の空白を除いた長さ |
| `String.take n s`、`String.drop n s`、`List.take n xs`、`List.drop n xs` | 取る、または残る字か要素の数 |
| `List.reverse xs` | \|xs\| |
| `String.fromChar c` | 1 |
| `String.fromNat`、`String.fromInt`、`String.fromRat` | 数を書いた文字列の長さ（数は 2^4096 未満、小数点以下は 1000 桁まで） |
| `List.length`、`List.at`、`String.length`、`String.startsWith` など | 0 |

上限は、[docs/adr/0160](../adr/0160-emet-function-language-core.md) の決め方に従い、正常に終わる仕事の手数を測って、その最大の約 3 倍とした。
測った仕事と手数は次のとおりである（golem-emet のテスト「the measured work is a third of the limit or less」）。

| 仕事 | 手数 |
| --- | --- |
| 見本のプラグイン `kansuji` と同じ仕事（19 桁の自然数を漢数字にする） | 408 |
| 見本のプラグイン `first-ruby` と同じ仕事を文字列で行うもの（1000 語の列の、50 語の初出に印を付ける） | 20,312 |
| ADR のテストの 1000 万回の末尾再帰 | 30,000,002 |

関数が `.gm` に返す値は、読み戻す前に、延べの大きさを呼び出しの上限と比べる（[root ADR 0612](../adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)）。
手数は共有された値の中身を数えないので、同じ値を指す要素を並べると、手数の上限の手前で、共有をほどけば上限より大きな値を返せる。
ホストは共有をほどいた形で値を読み戻すので、ホストの仕事を手数と同じ尺度で抑えるために比べる。

値 v の延べの大きさ spread(v) は、v の共有をほどいた木として数えた大きさであり、次のとおりに定める。

- 文字列：1 + 字数。字数は `Data.Text` の `length` で数える。
- 文字列のほかの原子の値（数、真偽値、記号など）と文字：1。
- リストと組：1 + 要素の延べの大きさの和。
- 構成子の値（意味論 IR のノードを含む）：1 + 欄の延べの大きさの和。

比べるのは `Golem.Emet.Gm` の `withinSpread` である。
`withinSpread` は、木を左から走査して上限から大きさを引いていき、残りが負になった時点で走査を止めて偽を返す。
どの値も 1 以上なので、走査はおよそ上限の数のノードで終わり、時間と割り当ては、上限と、最後に読んだ文字列の長さに比例する量で抑えられる。
残りは任意精度の整数（`Integer`）で求めるので、延べの大きさが 2^64 を超える値でも判定は折り返さない。

呼び出しの上限は、その呼び出しの評価に渡した手数の上限である。
コマンドと式の関数と区切りの定義では 100,000,000（`stepLimit`）、フィルタでは `filterFuel` の値である。
ほかの評価の中から利用者のコマンドを呼ぶとき、つまり Golem に同梱した Emet の組み込み命令の中から呼ぶときと、フィルタが `Inline.call` で呼ぶときは、呼ぶ時点の呼び出し元の残りの手数が上限になる。
比べる相手は、この呼び出しの評価で使った手数を上限から引いた残りではなく、上限そのものである。
延べの大きさは手数に足さず、`evalCallCounted` などが返す手数は変わらない。

値を返す経路は、インラインのコマンド、ブロックコマンド（図を返すものを含む）、区切りの定義、式の関数（`pub fn`）、フィルタの五つであり、どれも同じ `withinSpread` を使う。
一つの呼び出しの検査は、次の順に行う。

1. 評価の誤り（E04100、E04101、E04102 など）。評価が値を返さないので、延べの大きさは比べない。
2. 延べの大きさ。上限を超えたら E04103 とし、値を読み戻さず、その呼び出しは何も出力しない。
3. 読み戻しと検査（E06101、E06104、図版の拒否など）。

2 を 3 より前に置くのは、読み戻しと検査が延べの大きさに比例して働くためである。
E04103 は、その呼び出しの出力だけを捨て、ほかの呼び出しとほかのファイルの評価を続ける。
E04103 の主の位置は値を返した関数の宣言の `.emet` の範囲で、副の位置は呼び出しの元である。
宣言の位置が引けないときは、主の位置も呼び出しの元とし、メッセージの行を `?` とする。
呼び出しの元は、原稿の中の呼び出しでは呼び出しの原稿の位置、フィルタでは `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置、区切りの定義では `style.toml` の区切りスタイルの `command` の値の位置（G03006 と同じ位置）、本のフィルタでは `[[book-filters]]` の項目の `filter` の値の位置である。
区切りの定義の位置は、golem-evaluate が `separatorFunction` に渡す。
Golem に同梱した Emet の組み込み命令の戻り値は比べない。

`where` の束縛は、関数が呼ばれるたびに作る。
値の束縛（引数のない束縛）は、最初に使ったときに一度だけ評価し、結果を残す。
局所の関数は、同じ `where` の束縛を見る閉包になる。
束縛を評価している途中で同じ束縛の値を求めたら、E04102 とする。
メッセージの束縛の並びは、評価を始めた順である。

`File.read` は、driver が渡したハンドラ（`Handlers`）の `handleFile` に正規化したパスを渡し、返った文字列を値とする。
ハンドラはプロジェクトを読み込んだ時点で読んだ文字列を返すので、評価はファイルシステムに触れず、同じパスは一回のビルドの中でいつも同じ値になる。
新しい文字列を作らないので、手数は 1 とする。
ハンドラがパスを持たなければ E05104 とし、位置は `.gm` の呼び出しである。

呼び出しの誤りの位置は次のとおりである。

- E04100、E04101、E04102 は、`callFunction` に渡した `.gm` の呼び出しの位置。
- E04103 は、値を返した関数の宣言の `.emet` の範囲で、副の位置に呼び出しの元を持つ。
- 数の演算の誤り（G02003 など）は、その演算の `.emet` の中の位置。

## fmt

`formatEmet` は、ロスレスな構文木の字句の上で整形するので、コメントは元の位置に残る。
構文木は、区切りの改行（`SepNl`）と空白の改行（`Nl`）を別の種類の字句として持つ。
字下げは次の規則で決める。

- 区切りの改行の後ろの行は、項目の始まりであり、ブロックの段に置く。空白の改行の後ろの行は、続きの行であり、ブロックの段より一段下げる。
- `case` と `where` の `{` の後ろと `}` の前で改行する。`{` の中は `{` の行より一段下げ、`}` は `{` の行の段に置く。
- ガードの `|` の前で改行する。ガードは続きの行なので、一段下がる。
- 一段は空白二つである。

足す改行は、`{` の後ろ、`}` の前、`|` の前だけであり、文法はどれも足す前と同じに読む。
書き手の改行は残し、行の長さで折り返さない。
行の中の空白も書き手のまま残し、行末の空白だけを除く。
続く空行は一つにまとめ、ファイルの初めと終わりの空行は除く。
BOM を除き、CR を LF に直す。
レコードの `{ }` では改行しない。

要求の列の要求は、種類とパスの順に並べ替える（`<file "a.tsv", file "b.tsv"|e>`）。
並べ替えたときは、要求のあいだを `, ` にそろえる。
並びがすでに整っている列と、中にコメントか改行がある列は、書き手のまま残す。
コメントを動かさないためである。

## エディタ

LSP の色付け、アウトライン、名前の変更、局所の名前の型は、golem-emet の純粋な関数が作り、golem-lsp が LSP の形にする（[docs/adr/0170](../adr/0170-emet-editor-support.md)）。
LSP から見た振る舞いは、仕様書の「[評価の段階](../specifications.md#評価の段階)」に書く。

### 誤りの前の部分

文法は回復を持たないので、構文の誤りのある文字列は行の初めで切って読む（`parsedPrefix`）。
最初の桁が空白でも `}`、`)`、`]`、`|` でもない行は、宣言の初めとみなす。
文字列をそうした行の初めで区切り、初めから順に区切りごとに解析する。
一つの区切りが読めなければ、後ろの区切りを七つまで足して読み直す。
最初の桁で続く行を持つ宣言のためである。
それでも読めない区切りでは、その中の行の初めのうち最も後ろの、そこまでなら読める位置で切る（後ろから三十二行まで試す）。
読めた部分の全体をもう一度解析した結果を使う。
各区切りの解析は区切りの長さに比例するので、誤りが文字列の初めにあっても、全体の長さの二乗にはならない。

### 色付け

`emetHighlights` は、ロスレスな構文木のトークンを、トークンの種類と上のノードの種類で分類する。
構文木は名前を一字ずつの節に分けるので、名前の節（`VarTok`、`ConTok`、`QualVar`、`QualCon`）と数の節（`NumTok`）は、その範囲を一つのトークンにする。

- 小文字の名前は、名前を包む節（`VarNameLoc`、`VarName`）の上の最初のノードで決める。`Signature`、`LocalSignature`、`Equation` なら宣言の関数、`ArrowRow`、`RowTail`、`AType`、`Data`、`TypeAlias` なら型の変数、`Req` なら要求の種類、`ArgNameE` ならキーワード引数の名前、`APat` なら、上の `Equation` と `Alt` のうち近いほうが `Equation` のとき引数、そうでなければ変数、`Atom` なら、それが `App` の先頭（ラベル `f`）で引数（ラベル `as`）があるとき関数、なければ変数とする。ほか（レコードの欄の名前など）は変数とする。
- 大文字の名前は、`Data` と `TypeAlias` の名前なら宣言の型、`ConDecl` の名前なら宣言のコンストラクタ、`TyConLoc` の中なら型、ほかはコンストラクタとする。
- `List.map` のような名前は、モジュールの名前と `.` を `namespace` にし、残りを上の規則で分ける。
- `import Golem.Inline` のモジュールの名前（`ModName`）は、全体を `namespace` にする（[root ADR 0616](../adr/0616-import-the-golem-library-of-emet-explicitly.md)）。
- ノード `Import`、`Data`、`PubOpt`、`TypeAlias`、`SigPub`、`KindWord`、`WhereS`、`Case`、`GuardCond` が直に持つ文字は予約語、`EqS`、`DColonS`、`ArrowS`、`ColonS`、`QuestionS`、`AddOp`、`MulOp`、`CmpOp`、`OrOpS`、`AndOpS`、`AppendOpS`、`PowOpS`、`MinusS`、`DataBarS` が直に持つ文字は演算子、`RowTail` の `|` は要求の列の印とする。

### アウトライン

`emetOutline` は、AST の最上位の宣言から記号の木を作る。
`import "パス"` はパスを、`import Golem.Inline` はモジュールの名前を名前とするモジュールの項目にする。
シグネチャのない等式も関数とする。
データ型と型の別名の名前の位置は AST にないので、宣言の範囲の中で名前に一致する最初の語とする。
レコードの欄の名前の位置は、前の欄の型の終わりから欄の型の初めまでで名前に一致する最後の語とする。

### 名前の変更

`emetRename` は、プログラムの各ファイルについて、最後に型の検査をしたモジュールと、エディタの今の文字列を受け取る。
名前を変えるファイルと、書き換えるファイルを今の文字列から解析し、名前ごとに何を指すかを解く。

- 最上位の名前は、ファイルの宣言、`import` した `.emet` の公開された名前の順に引く。どちらにもない名前と、モジュールの名前の付いた名前は、組み込みの名前とする。
- 局所の名前は、その束縛の位置のバイトの位置で区別する。等式の引数の変数の有効範囲はその等式、`case` の選択肢の変数はその選択肢、`where` の束縛はその関数のすべての等式である。`where` の束縛の本体は、等式の引数の変数を見ない（型の検査と同じ）。

重なりと捕まりの判定には、各出現の位置で見える局所の名前の集合を使う。

### 局所の名前の型

型の検査の文脈は、局所の名前の型を残すかどうかを持つ（`cxRecord`）。
残すときは、パターンの変数を検査するたびに求める型を、局所の名前を解くたびにその型を残す。
関数の制約を最後に解いた後、残した型の変数を解いた結果で置き換え、`where` の束縛の名前には、汎化した後の型（シグネチャがあればシグネチャの型）を当てる。
`checkModule` は残さず、`checkModuleLocals` だけが残す。
`Golem.Emet` の `localTypes` は、プログラムの一つのファイルを、プログラムの持つ取り込みのモジュールに対して `checkModuleLocals` で検査し直す。
