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

- `import` のパスは、`import` を書いたファイルからの相対パスである。絶対パス、URL、ルートの外を指すパスは G03003、ないファイルは G03002 とする。
- 文字列と文字のリテラルの `\u{...}` の値が Unicode のスカラー値でなければ、E01104 とする（[root ADR 0547](../adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。
- パターンには負の数のリテラル（`-1`）も書ける。
- レコードは、位置で作る（`Book "題" 2020`）ほか、欄の名前で作れる（`Book { title = "題", year = 2020 }`）。名前で作るときは、すべての欄を一度ずつ書く。欄はパターンで取り出す。
- 型の別名は `pub type` で公開できる。
- 型の別名が、自分自身か、同じファイルのほかの別名を経て自分自身を指すとき、その別名は循環に入る（[root ADR 0627](../adr/0627-report-cycles-of-type-aliases-where-they-are-written.md)）。別名の参照は、本体の型（型の引数とキーワード引数の型の中を含む）に現れる、同じファイルの別名の修飾の無い名前である。修飾名とデータ型を経た参照は数えず、二度定義された名前（E02104）の別名は数えない。循環に入る別名の宣言ごとに E02116 を一つ出し、メッセージに、自分に戻る参照の列のうち最短で、参照を本体の順にたどって先に見つかるものを書く。循環に入る別名は展開せず、その名前だけの型として検査を続けるので、展開した形の型とは一致しない（E02101）。循環に入らない別名が循環に入る別名を指すときは、外側の別名だけを展開する。
- `where` の束縛と同じ名前のパターンの変数は、E02104 とする。どちらを指すかを読み手に推測させないためである。
- 組み込みの型（`Nat`、`String`、`Inlines`、`Blocks`、`Varargs` など）、組み込みのモジュール（`List`、`String`、`Symbol`、`Inline`、`Block`、`Layout`、`Pdf`、`File`、`Setting`）、組み込みのコンストラクタと同じ名前の型とコンストラクタ、組み込みの関数 `div` と同じ名前の関数は、E02104 とする。Golem のライブラリのモジュールの修飾の語（`Inline`、`Block`、`Layout`、`File`、`Setting`）は、そのファイルが取り込むかどうかによらず E02104 とする（[root ADR 0616](../adr/0616-import-the-golem-library-of-emet-explicitly.md)）。

## .gm から使う関数の宣言

`.gm` から使う関数（[ADR 0162](../adr/0162-calling-emet-functions-from-gm.md)）は、`pub` を付けた最上位の関数である。
種類とキーワード引数は、シグネチャの前の行の注釈で決める（[root ADR 0730](../adr/0730-update-emet-pin-and-embed-export-conventions.md)、[root ADR 0731](../adr/0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md)）。

```haskell
@defaults(tax = True)
@inline("tax-included")
pub taxIncluded :: Nat -> Bool -> Inlines

@varargs
pub tags :: String -> List String -> Inlines

@block("word-table")
pub wordTable :: String -> Blocks -> <GolemFile> Blocks

@filter("first-ruby")
pub firstRuby :: Blocks -> Blocks

@book("glossary")
pub glossary :: List Blocks -> List Blocks

pub total :: List Nat -> Nat
```

- 種類の注釈は `@inline`、`@block`、`@filter`、`@book` の四つである。引数には、`.gm` に出す名前を文字列一つで書ける。二つ以上の種類の注釈と、引数の形の誤りは G03401 とする。
- 種類の注釈の無い関数は、戻り値の型が `Inlines` ならインラインのコマンド、`Blocks` ならブロックコマンド、ほかは式の関数とする（`resolveExportKind`）。
- 引数の種類は `embedExportArgs` が決める。終わりに並ぶ `Inlines` と `Blocks` を散文スロットと本体とし、`@defaults` の名前を、残りの引数の終わりのほうに、書いた順に当てる。
- `@varargs` を付けた関数では、キーワード引数でない位置引数の最後の `List a` を可変長引数とする。
- `@defaults` の名前は識別子か文字列で、既定の値はリテラルである。値の型が引数の型と違えば `emet/E02101` とする。
- 宣言のうち、`.gm` から渡せない型の引数、`.gm` のコマンドの名前にならない名前、フィルタと本のフィルタの型の違いは、読み込むときには検査しない。原稿から呼んだときか、フィルタを当てたときに誤りになる。
- 式文脈から呼べない関数の名前と理由は、golem-eval が G02100 のメッセージに使う。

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
Golem のライブラリは Golem に固有の API で、Golem が各ファイルに取り込みの行を足すので、これもどのファイルからも見える。
ホストのエフェクトの名前は、使うファイルが `import golem_host` で取り込む。

| 分け | 中身 | 見え方 |
| --- | --- | --- |
| 言語の核 | モジュール `List`、`String`、`Symbol`、組み込みの型、コンストラクタ `True`、`False`、`Nothing`、`Just`、関数 `div` | どのファイルでも見える |
| Golem のライブラリ | `golem::types`、`golem::inline`、`golem::block`、`golem::layout`、`golem::pdf`、`golem::file`、`golem::setting` | どのファイルでも見える |
| ホストのエフェクト | `golem_host` の `GolemFile`、`GolemSetting`、`GolemCommand`、`GolemInline` など | `import golem_host` を書いたファイルでだけ見える |

### Golem のライブラリの取り込み

Golem のライブラリのソースは `Golem.Emet.Embed.Prelude` が持ち、`tett23/emet` にはパッケージ `golem` として渡す。
Golem は、読み込む `.emet` ごとに、ライブラリのモジュールを取り込む行（`preludeImportLines`）を足す。

- `golem::types` の型と構築子は、修飾なしで参照する（`Inlines`、`Text`、`Paragraph`）。
- ほかのモジュールの関数は、モジュールの名前の最後の語で修飾して参照する（`inline::text`、`block::paragraph`、`file::read`）。
- `golem::types` の型か構築子と同じ名前を、利用者の型か構築子に付けると `emet/E03012` とする。
- 利用者がライブラリのモジュールを取り込む行（`import golem::inline`）を自分で書いたファイルには、Golem は取り込みの行を足さない。ほかのモジュールも使うなら、すべて自分で取り込む。
- ホストのエフェクトをシグネチャに書いたファイルに `import golem_host` が無ければ、`emet/E04002` とする。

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

Golem のライブラリのモジュール `golem::types` は、意味論 IR のデータ型を持つ（[ADR 0162](../adr/0162-calling-emet-functions-from-gm.md)）。
コンストラクタは、プラグインとの ABI のシリアライズ形式と同じ範囲である。

| データ型 | コンストラクタ |
| --- | --- |
| `Inline` | `Text String`、`Ruby RubyAnnotation`、`Kenten (Maybe KentenShape) Inlines`、`Color Symbol Inlines`、`CharStyle Symbol Inlines`、`Tcy TcyContent`、`Warichu String`、`Upright String`（[root ADR 0380](../adr/0380-extended-japanese-composition.md)）、`Number Rat (Maybe NumberStyle)`、`Ref RefKind String`、`Deferred Deferred`、`Note Blocks`、`Sidenote Blocks`（本文は段落の並び。[docs/adr/0263](../adr/0263-notes-with-more-than-one-paragraph.md)）、`Endnote Blocks`（章末の注。[root ADR 0412](../adr/0412-a-separate-channel-for-endnotes.md)）、`IndexMark (List Inlines) (List String) IndexKind`（[docs/adr/0265](../adr/0265-index-cross-references-page-ranges-and-section-headings.md)。`IndexKind` は `IndexPoint`、`IndexRangeBegin`、`IndexRangeEnd`、`IndexSee SeeKind (List String)`、`SeeKind` は `SeeAuto`、`SeeOnly`、`SeeAlso`）、`Cite (List CiteItem)`（[docs/adr/0266](../adr/0266-citation-locators-and-multiple-keys.md)。`CiteItem String (Maybe Locator) Inlines Inlines` はキー、位置、前置き、後置き、`CiteYearItem` は同じ欄で年だけを出す引用、`Locator String LocatorValue` は CSL の位置の種類の語と値、`LocatorValue` は `LocNumber Nat`、`LocRange Nat Nat`、`LocText String`）、`ProofComment String`、`LineBreak`、`Aki AkiAmount`、`ChannelItem String (Maybe String) (Maybe String) Inlines`、`Link String Inlines`（[docs/adr/0182](../adr/0182-external-links.md)）、`Lang String Inlines`（[docs/adr/0187](../adr/0187-inline-language-switch.md)。組み込みの `plain` は中の文字を返す）、`Fill`、`Distribute AkiAmount Inlines`（[root ADR 0491](../adr/0491-fill-distribute-and-distributed-alignment.md)。幅と語句。組み込みの `plain` は語句の文字を返す）、`Unit (Maybe Symbol) UnitClass UnitVertical (Maybe String) String`（一塊のインライン。フォントの役割、外から見た文字の種類、縦組みでの向き、読み、文字列。[root ADR 0602](../adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)。組み込みの `plain` は文字列を返す）、`QuoteMark QuoteSide String`（`[q]` が置いた、括弧でも両用の文字でもない引用符。PDF では開きを始め括弧類、閉じを終わり括弧類として組む。[root ADR 0631](../adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)。組み込みの `plain` は文字列を返す）、`JoinLeft`、`JoinUp`（表のセルの結合の印。表のセルのただ一つのインラインのときだけ受け付ける。[root ADR 0636](../adr/0636-join-table-cells-and-break-lines-in-cells.md)。組み込みの `plain` は空の文字列を返す）、`TikzInline String (List LocatedText) (Maybe LocatedText)`（行の中の TikZ の図。代替文字列、中身、引数。[root ADR 0786](../adr/0786-place-tikz-pictures-in-lines.md)。組み込みの `plain` は代替文字列を返す）、`Kern Rat`、`VariationGlyph String String`、`DirectCid Nat Symbol String String`、`OpenTypeFeatures (List String) Inlines`、`FontAxes (Maybe String) (List FontAxis) Inlines`、`HideInline AkiAmount`、`FontFallback (List FontFallbackRole) Inlines`、`Outlined Inlines`、`MathInline String MathExpr`、`DisplayMath (Maybe String) String String (List MathRow)`。ほかに、`inline::at`、`inline::inherit`、`inline::call` と diagnostic を出す関数が返す印の `InlineAt`、`InlineInherit`、`HostCall`、`HostDiag` があり、Golem が意味論 IR に写すときに取り除く |
| `QuoteSide` | `QuoteOpening`（開きの引用符）、`QuoteClosing`（閉じの引用符）（[root ADR 0631](../adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md)） |
| `UnitClass` | `UnitIdeograph`（和文の一字と同じ）、`UnitWestern`（欧文の一語と同じ） |
| `UnitVertical` | `UnitSideways`（横組みで組み、時計回りに 90 度回す）、`UnitUpright`（文字ごとの向きの規則に従う） |
| `RubyAnnotation` | `RubyAnnotation Inlines String (Maybe String)`（親文字、読み、反対側の読み。[root ADR 0511](../adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）。ルビの個別指定は、入力のルビをそのまま返すと引き継ぐ。ルビを新しく作ると既定の個別指定になる（[Golem ADR 0379](../adr/0379-extended-ruby-placement.md)） |
| `TcyContent` | `TcyLiteral String`、`TcyNumber Rat` |
| `KentenShape` | `Sesame`、`OpenSesame`、`Dot`、`OpenDot`、`Circle`、`OpenCircle`、`DoubleCircle`、`OpenDoubleCircle`、`Triangle`、`OpenTriangle` |
| `FontAxis`、`FontFallbackRole` | `FontAxis String Rat`、`FontFallbackRole String Symbol` |
| `MathExpr` | `MathAtom String`、`MathSeq (List MathExpr)`、`MathOp String (List MathExpr)`、`MathScript MathExpr (Maybe MathExpr) (Maybe MathExpr)`、`MathMatrix String (List (List MathExpr))` |
| `NumberStyle` | `Kanji`、`KanjiDigits`、`TateChuYoko` |
| `RefKind` | `RefNumber`、`RefTitle`、`RefPage`、`RefNumberFull`、`RefNumberBare`（終わりの二つは `[ref-number]` の `form=full` と `form=bare`。[root ADR 0851](../adr/0851-refer-to-numbers-as-their-formats-write-them.md)） |
| `AkiAmount` | `Zw Rat`、`Sp Nat` |
| `Deferred` | `Opaque Nat`（遅延した式の添字。関数は作らず、受け取った値をそのまま返す） |
| `InlineSpan` | `InlineSpan String Int Int`、`BlockSpan String`、`SpanOpaque`（`inline::spanOf` と `block::spanOf` が作る、ソースの範囲を指す値。`SpanOpaque` は範囲の無いことを表す。[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)） |
| `Arg` | `Word String`、`Keyword String String`（`inline::call` に渡す語の位置引数と、語のキーワード引数。[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `Block` | `Paragraph (Maybe Symbol) Inlines`、`KeyedParagraph Symbol (List StyleKey) Inlines`（キーのある段落スタイルの段落。[Golem ADR 0467](../adr/0467-override-paragraph-style-keys-with-style-arguments.md)）、`Heading Nat HeadingAttrs Inlines`、`BulletList (List ListItem)`、`OrderedList (List ListItem)`、`DefList (List DefGroup)`、`TableBlock Table`、`KeyedTableBlock Table (List StyleKey)`（セルの段落スタイルがキーを持つ表）、`CodeBlock Code`、`FigureBlock Figure`、`ChannelOutput Channel`、`ForcedBreak BreakKind`、`PageControl PageControl`、`BlankLines Nat`、`Separator Symbol`、`TextArtBlock (List String) (Maybe Symbol) (Maybe String) Rat`（文字で描いた絵。行、フォントの役割、読み、縮める倍率の下限。[root ADR 0602](../adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)）、`FrameBlock Symbol (List Block)`、`QuoteBlock (List Block)`、`TocBlock Nat (List Block)`（手で組んだ目次。深さと、空でない本体。[root ADR 0850](../adr/0850-check-and-tag-hand-set-tables-of-contents.md)）、`MathBlock String String (List MathRow)`、`TheoremBlock String TheoremHead Inlines`、`KeyedTheoremBlock String (List StyleKey) TheoremHead Inlines`、`PathBlock PathRef`、`MasterBlock Symbol`、`HideBlock (Maybe AkiAmount) AkiAmount`、`HidePage Nat AkiAmount AkiAmount AkiAmount AkiAmount`。ほかに、`block::inherit` が返す印の `BlockInherit` がある |
| `PathRef` | `PathNumber Nat`、`PathDeclared String String String (Maybe Symbol)`、`PathPainted String String String (Maybe Symbol) Fill` |
| `Fill` | `SolidFill Symbol`、`GradientFill Symbol` |
| `MathRow` | `MathRow { source :: String, cells :: List MathExpr, numbered :: Bool, tag :: Maybe String, label :: Maybe String }` |
| `TheoremHead` | `TheoremHead { name :: String, number :: Maybe String, qed :: Bool }` |
| `StyleKey` | `StyleKey String StyleValue`（段落スタイルのキーと値。キーの名前の順に並ぶ） |
| `StyleValue` | `StyleWord String`、`StyleString String`（書いたとおりの語か文字列） |
| `HeadingAttrs` | `HeadingAttrs { tocTitle :: Maybe Inlines, number :: Maybe Nat, nonumber :: Bool, notoc :: Bool }` |
| `ListItem` | `ListItem (Maybe Nat) (List Block)`（番号と中身） |
| `DefGroup` | `DefGroup (List Inlines) (List Blocks)`（語と定義） |
| `Alignment` | `AlignDefault`、`AlignLeft`、`AlignCenter`、`AlignRight` |
| `Table` | `Table { aligns :: List Alignment, widths :: List ColumnWidth, caption :: Maybe Inlines, nonumber :: Bool, style :: Maybe Symbol, header :: List Inlines, rows :: List (List Inlines) }`（[docs/adr/0262](../adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)） |
| `ColumnWidth` | `ColumnAuto`、`ColumnZw Rat`、`ColumnAbs Nat`（sp）、`ColumnPercent Rat` |
| `Code` | `Code { lang :: Maybe String, numbers :: Maybe Bool, file :: Maybe String, caption :: Maybe Inlines, diff :: Bool, lines :: List CodeLine, nonumber :: Bool }` |
| `CodeLine` | `CodeLine { text :: String, number :: Maybe Nat, mark :: Maybe DiffMark, highlight :: Bool, callouts :: List Nat }` |
| `DiffMark` | `Added`、`Removed`、`Unchanged` |
| `Figure` | `Figure { source :: FigureSource, web :: Maybe String, alt :: String, wrap :: Maybe Wrap, width :: Maybe String, caption :: Blocks, page :: Maybe Nat, rotate :: Bool, nonumber :: Bool }` |
| `FigureSource` | `FigureFile String`、`FigureTikz (List LocatedText) (Maybe LocatedText)`（[root ADR 0701](../adr/0701-carry-tikz-source-in-the-figure-ir.md)） |
| `LocatedText` | `LocatedText { span :: Span, text :: String }`。`Span` は `Span { file :: Nat, start :: Nat, end :: Nat }` |
| `Wrap` | `WrapStart`、`WrapEnd` |
| `Channel` | `TocOutput Nat`、`IndexOutput`、`BibliographyOutput`、`CustomOutput String (Maybe String)` |
| `BreakKind` | `BreakPage`、`BreakRecto`、`BreakVerso`、`BreakColumn` |
| `PageControl` | `NoBreak`、`NoBreakLines Nat`、`NeedLines Nat`、`AdjustLines Int`、`ColumnSwitch (Maybe String)`（[root ADR 0717](../adr/0717-switch-the-column-layout-in-the-manuscript.md)） |

`Separator Symbol` は、原稿の `---` や `@separator 名前` と同じ名前付き区切りを作る（[root ADR 0398](../adr/0398-styled-separators-in-manuscripts.md)）。
通常の公開ブロック関数は従来どおり `BlankLines` を返せない。
`[separators.名前]` の `function` と `command` で指定した区切り関数だけは、返す列の最上位に `BlankLines` を置ける。
区切り関数の返す列が空でもよいが、入れ子の `BlankLines` と、深さによらず `Separator` は拒否する。
区切り関数の結果は原稿の区切り位置に展開し、再帰的な区切りの展開はしない。

コードの行の原稿の範囲（[docs/adr/0218](../adr/0218-page-starts-inside-code-blocks.md)）は、ブロックの範囲と同じく `CodeLine` の欄に出さない。
受け取ったまま返したコードの行は範囲を保ち、関数が作ったコードの行は範囲を持たない（`Nothing`）。

よく使うノードを作る関数は次のとおりである。

| 関数 | 型 | 中身 |
| --- | --- | --- |
| `inline::text` | `String -> Inlines` | テキスト |
| `inline::ruby` | `String -> Inlines -> Inlines` | 読みと親文字のルビ。原稿の `[ruby 読み: 親文字]` と同じ順に受け取る（[root ADR 0511](../adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)） |
| `inline::style` | `Symbol -> Inlines -> Inlines` | 文字スタイル |
| `inline::color` | `Symbol -> Inlines -> Inlines` | 色 |
| `inline::kenten` | `Inlines -> Inlines` | 既定の形の圏点 |
| `inline::tcy` | `String -> Inlines` | 縦中横 |
| `inline::note` | `Inlines -> Inlines` | 本文を段落スタイルのない段落一つとする脚注 |
| `inline::unknownEmojiShortcode` | `String -> <GolemInline> Inlines` | 文字列をそのままテキストにして返し、呼び出しの位置に警告 G02348 を一つ出す（下の「diagnostic を出す組み込み」） |
| `inline::unknownEmojiShortcodeAt` | `InlineSpan -> String -> Inlines` | 文字列をそのままテキストにして返し、渡された範囲に警告 G02348 を一つ出す（下の「diagnostic を出す組み込み」） |
| `inline::malformedNumberSugar` | `InlineSpan -> String -> Inlines` | 文字列をそのままテキストにして返し、渡された範囲に警告 G02350 を一つ出す（下の「diagnostic を出す組み込み」） |
| `inline::malformedRubySugar` | `InlineSpan -> String -> Inlines` | 文字列をそのままテキストにして返し、渡された範囲に警告 G02351 を一つ出す（下の「diagnostic を出す組み込み」） |
| `inline::unknownKunojiArgument` | `String -> <GolemInline> Inlines` | 何も返さず、呼び出しの位置にエラー G02352 を一つ出す（下の「diagnostic を出す組み込み」） |
| `inline::plain` | `Inlines -> String` | テキスト、ルビの親文字、圏点と色と文字スタイルの中身、縦中横、割注、正立欧文、数をつないだ文字列 |
| `block::paragraph` | `Inlines -> Blocks` | 段落 |
| `block::styled` | `Symbol -> Inlines -> Blocks` | 段落スタイルを付けた段落 |
| `block::separator` | `Symbol -> Blocks` | 名前を持つ区切りのブロック |
| `block::bullets`、`block::numbered` | `List Blocks -> Blocks` | 箇条書き、番号付きリスト |
| `block::table` | `List Inlines -> List (List Inlines) -> Blocks` | 見出しの行と本体の行の表 |
| `block::definitions` | `List (Inlines, Blocks) -> Blocks` | 定義リスト |
| `block::walkBlocks` | `forall e. (Inline -> String -> <\| e> (Maybe Inlines)) -> Blocks -> <\| e> Blocks` | ブロックの中の地の文ごとに関数を呼び、`Just` の返したインラインに替える |
| `inline::spanOf` | `Inline -> Int -> Int -> InlineSpan` | 地の文の `s` 文字めから `e` 文字めの手前までの文字の、原稿の範囲（[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)） |
| `block::spanOf` | `Block -> InlineSpan` | ブロックの原稿の範囲 |
| `inline::at`、`block::at` | `InlineSpan -> Inline -> Inline`、`InlineSpan -> Block -> Block` | ノードに範囲を与える |
| `inline::inherit`、`block::inherit` | `Inline -> Inline -> Inline`、`Block -> Block -> Block` | 二つめのノードに、一つめのノードの隠れた欄を付ける（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `inline::call` | `InlineSpan -> String -> List Arg -> <GolemCommand> Inlines` | インラインのコマンドをフィルタからその場で呼ぶ（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `Symbol.name` | `Symbol -> String` | 記号を意味論 IR に保存するときの名前（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |

値の中のソースの位置、ブロックのラベルと言語（[docs/adr/0187](../adr/0187-inline-language-switch.md)）、注の番号とラベル（[root ADR 0422](../adr/0422-references-to-notes.md)）、遅延した式は、データ型の欄に出さない（`Golem.Emet.IR`）。
外から来たノードは、宣言の欄の後ろに、それらを引く添字を一つ多く持つ。
パターンは宣言の欄だけを照合するので、関数からは見えない。
関数が作ったノードは添字を持たず、呼び出しの位置を持つ。
フィルタが作ったノードは、作った構成子の式の `.emet` の範囲（構成の位置）を持ち、意味論 IR に戻すときに、仕様書の「[フィルタが作ったノードの位置](../specifications.md#フィルタが作ったノードの位置)」の規則で原稿の範囲を借りる（[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
関数が作ったブロックは言語を持たず、外のブロックの言語を受け継ぐ。
ただし、`Separator` は言語を持てず、外の `@lang` により言語が付いた結果は不正な IR として拒否する。
`style.toml` の区切り関数として呼ぶ場合は、言語のない最上位の結果として展開する。
`InlineSpan` は、原稿の範囲を Emet の値として扱うための型である（[root ADR 0609](../adr/0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）。
`inline::spanOf t s e` は、地の文 `t` の出どころの表を引き、`s` 文字めから `e` 文字めの手前までを覆う最小の原稿の範囲を返す。
`s` と `e` が等しいときの長さ 0 の範囲、`t` が地の文でないとき、`t` が原稿の位置を持たないとき（借りた位置だけを持つときを含む）の値は、仕様書の「[位置の値 `InlineSpan`](../specifications.md#位置の値-inlinespan)」の節で定める。
`e` が地の文の長さを超えるときと、`s` が `e` より大きいときは、G02355 のエラーとし、評価を止める。
主の位置は `spanOf` を呼んだ式の `.emet` の範囲で、`t` が原稿の位置を持つときは、それを副の位置に置く。
`block::spanOf` はブロックの原稿の位置を返し、持たないときは空の範囲を返す。
`inline::at` と `block::at` は、ノードの原稿の位置を与えた範囲にして返す。
空の範囲を与えたときは、ノードをそのまま返す。

`inherit old new` は、`old` が原稿の位置を持たないとき（借りた位置だけを持つときを含む）は `new` を返す。
`old` と `new` のコンストラクタが違うときは、G02353 のエラーを `old` の位置に出し、`new` を返す。
それ以外のときは、`new` の宣言の欄の後ろに、`old` の隠れた欄（添字と構成の位置）を付けて返す。
地の文どうしで文字列が違うときは、`old` の原稿の範囲を与えた印（`at` と同じもの）を足し、`new` の文字列の全体をその範囲に写す。

`inline::call` の評価の文脈、残す状態と捨てる状態、G02354 は、仕様書の「[フィルタからのコマンドの呼び出し `inline::call`](../specifications.md#フィルタからのコマンドの呼び出し-inlinecall)」の節で定める。
`inline::call` は、エフェクト `GolemCommand` を起こし、コマンドの呼び出しを表す印 `HostCall` を返す。
コマンドは、ファイルのフィルタの出力を意味論 IR に戻すときに呼ぶ。
ほかの種類の関数が `HostCall` を返せば、E06104 とする。

組み込みのモジュール `Symbol` は、記号を文字列にする `Symbol.name` と、文字列を記号にする `Symbol.fromString` を持つ。

Golem のライブラリのモジュール `golem::file` は `file::read :: String -> <GolemFile> String` だけを持つ。
引数は普通の文字列で、リテラルに限らない。

Golem のライブラリのモジュール `golem::setting` は、本の設定を読む型と関数を持つ（[root ADR 0614](../adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md)）。

```haskell
pub data WritingMode = Horizontal | Vertical
pub data VerticalNumbers = SettingKanji | SettingKanjiDigits | SettingTcy | SettingAuto | SettingAutoDigits
pub writingMode :: Unit -> <GolemSetting> WritingMode
pub verticalNumbers :: Unit -> <GolemSetting> VerticalNumbers
```

二つの関数は、ハンドラの欄 `handleSettings`（`BookSettings`）の値を、対応する構築子にして返す。
`kanji-digits` は `SettingKanjiDigits` になる。
欄は `Handlers` の必須の欄で、値の無いハンドラは作れない。
`noHandlers` は、組み込みの既定 `defaultBookSettings`（`horizontal` と `kanji`）を持つ。
golem-evaluate は、`golem build`、`golem check`、LSP では `style.toml` から、`golem svg` では `--style` のファイルか組み込みの設定から、プラグインの本の文脈（`hostContext`）と同じ値を作って渡す。

### diagnostic を出す組み込み

文字列を受けて一つの決まったコードの diagnostic を出し、評価を止めない組み込みの関数は、次の五つである。
`inherit` の G02353 と `inline::call` の G02354 も評価を止めないが、上の節で扱う。
関数ごとに出すコードを一つに決めてある。
初めの四つは警告を出し、文字列をそのままテキストにして返す。
`inline::unknownKunojiArgument` はエラーを出し、何も返さない。
エラーでも評価は止めず、ほかの箇所の diagnostic も同じ実行で報告する。

| 関数 | diagnostic | 使うところ |
| --- | --- | --- |
| `inline::unknownEmojiShortcode` | G02348 | 絵文字の短縮名の命令（`extensions/emoji.emet`）が、表に無い短縮名を `:名前:` のまま返す（[root ADR 0602](../adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md)） |
| `inline::unknownEmojiShortcodeAt` | G02348 | 絵文字の糖衣構文のフィルタ（`extensions/emoji-sugar.emet`）が、表に無い短縮名を `:名前:` のまま返す（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)） |
| `inline::malformedNumberSugar` | G02350 | 数の糖衣構文のフィルタ（`extensions/number-sugar.emet`）が、形の合わない記法を書いたとおり返す（[root ADR 0603](../adr/0603-move-sugar-syntax-into-emet-filters.md)） |
| `inline::malformedRubySugar` | G02351 | ルビの糖衣構文のフィルタ（`extensions/ruby-sugar.emet`）が、親文字か読みの無い記法を書いたとおり返す（[root ADR 0603](../adr/0603-move-sugar-syntax-into-emet-filters.md)） |
| `inline::unknownKunojiArgument` | G02352（エラー） | くの字点の命令（`extensions/kunoji.emet`）が、`voiced` でない位置引数を受けて何も返さない（[root ADR 0604](../adr/0604-gather-samples-in-extensions-and-add-kunojiten.md)） |

範囲を取らない二つは、エフェクト `GolemInline` を持つ。
範囲を取る三つは、diagnostic を表す印 `HostDiag` を返す純粋な関数である。
評価器は、呼び出しのたびに diagnostic を一つ集め、関数の呼び出しの結果とともに返す。
範囲を取らない二つ（`inline::unknownEmojiShortcode` と `inline::unknownKunojiArgument`）の diagnostic の位置は、`.gm` の命令から呼んだときはその命令の位置、`[[filters]]` のフィルタから呼んだときはフィルタを当てたファイルの先頭である。
範囲を取る三つは、渡された範囲に diagnostic を出し、空の範囲のときは、組み込みを呼んだ式の `.emet` の範囲に出す（[root ADR 0608](../adr/0608-fix-the-sample-sugar-filters-to-match-0603.md)）。
フィルタは、記法を書いた範囲を `inline::spanOf` で求めて渡す。
呼び出しが誤りで止まったときも、止まるまでに集めた diagnostic を報告する。
`.gm` の評価は、インラインとブロックの命令を呼ぶたびに、その呼び出しで集めた diagnostic をすべて報告する。

## 要求

関数の要求（[docs/adr/0161](../adr/0161-emet-requirements-and-driver-handlers.md)）は、シグネチャの結果の型の前に、エフェクトの列で書く。
列の規則と型の検査は `tett23/emet` が行い、足りないエフェクトを `emet/E04001` とする。
利用者が書けるエフェクトとその使い方は、仕様書の「[関数の要求](../specifications.md#関数の要求)」で定める。

golem-emet は、読み込んだ `.emet` のソースを調べて、`file::read` にリテラルで書いたパスを集める（`embedProgramRequirements`）。
リテラルでない引数のパスは、集めない。
golem-evaluate は、集めたパスを正規化して `manifest.toml` の `[functions.requires]` と突き合わせ、無いものを E05104 とする。
`GolemCommand` と `GolemSetting` は、E05104 の対象にしない。
golem-evaluate は、`setting` の関数を使う `.emet` があるときに、`style.toml` を評価が読むファイルに加える。

E05108（情報）は、公開の関数のシグネチャに `GolemFile` があり、集めたパスが一つも無いときに、関数の宣言に出す。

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
ほかの評価の中から利用者のコマンドを呼ぶとき、つまり Golem に同梱した Emet の組み込み命令の中から呼ぶときと、フィルタが `inline::call` で呼ぶときは、呼ぶ時点の呼び出し元の残りの手数が上限になる。
比べる相手は、この呼び出しの評価で使った手数を上限から引いた残りではなく、上限そのものである。
延べの大きさは手数に足さず、`evalCallCounted` などが返す手数は変わらない。

値を返す経路は、インラインのコマンド、ブロックコマンド（図を返すものを含む）、区切りの定義、式の関数、フィルタの五つであり、どれも同じ `withinSpread` を使う。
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

`file::read` は、driver が渡したハンドラ（`Handlers`）の `handleFile` に正規化したパスを渡し、返った文字列を値とする。
ハンドラはプロジェクトを読み込んだ時点で読んだ文字列を返すので、評価はファイルシステムに触れず、同じパスは一回のビルドの中でいつも同じ値になる。
新しい文字列を作らないので、手数は 1 とする。

呼び出しの誤りの位置は次のとおりである。

- E04100、E04101、E04102 は、関数の宣言の `.emet` の範囲で、副の位置に呼び出しの元を持つ。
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
