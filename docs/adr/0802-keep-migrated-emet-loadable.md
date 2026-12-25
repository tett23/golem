# ADR 0802: golem migrate の .emet の書き換えと拒否の案内を、同梱の Emet に通る形にする

Status: accepted-pending

## 文脈

`golem migrate` は、旧記法の `.emet` を、Golem が同梱する `tett23/emet`（以下、同梱の Emet）の記法に書き換える。
規則 `emet-tett23-0731` が書き換えを受け持ち、書き換えられない構文は G03403 で拒む（[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md)）。

しかし、この規則の書き換えの結果と拒否の案内には、同梱の Emet を通らないものがある。
三項演算子は通るのに拒み、通らない `if` に直すよう求める。
拒む構文が一つでもあると `golem migrate` はどのファイルも書き換えないので、関係のない `.gm` の移行も止まる。

そこで本 ADR は、規則を直し、書き換えの結果と案内の例を同梱の Emet で確かめるテストを足す。
あわせて、旧ライブラリの名前の対応表を持ち、表で直せるものだけを書き換え、残りは直し方を示して拒む。

## 調査した事項

golem の `3422a7ce4` のコードと、同じコミットの `golem` で調べた。
同梱の Emet は `db777fda` である（[`fetch-emet.sh`](https://github.com/tett23/golem/blob/3422a7ce4b88891417b2cc5e44cbc0dfe0792352/scripts/fetch-emet.sh#L23)）。
「通る」は、その `.emet` を呼ぶ小さい本の `golem build --target text` が終了コード 0 で終わったことを指す。

### 三項演算子

[規則](https://github.com/tett23/golem/blob/3422a7ce4b88891417b2cc5e44cbc0dfe0792352/modules/golem-cli/shared/Golem/Cli/Migrate/Emet.hs#L55) は、` ? ` のある行を拒み、`if ... then ... else ...` への書き換えを求める。
しかし、`t n = n < 3 ? inline::text "small" : inline::text "big"` はそのまま通る。
案内のとおり `if` に直すと、`emet/E01004: disallowed reserved keyword` で止まる。

これは一時的な食い違いではない。
emet の [仕様書](https://github.com/tett23/emet/blob/673d04b88c3c8a88c75d2e16eff8d2a4fac576be/docs/specifications.md#L302) は、`if` を持たず、三項演算子などで分岐すると決めている。
emet の ADR と仕様書に、`if` を足す予定は見つからなかった。

リポジトリの `.emet` 195 件のうち 24 件が ` ? ` を含む。
見本 `samples/emet-generative-art` では、`golem migrate --check` が G03403 を 2 件出し、終了コード 1 になる。

### import と修飾名

規則は `import Golem.X` を `import golem::x` に変え、本文は変えない。
この結果は、`Inlines` などの型の名前を使うファイルで通らない。

| 書き換えた後の形 | 同梱の Emet の結果 |
| --- | --- |
| `import golem::inline` と型 `Inlines` | `E02102 unbound type constructor Inlines` |
| `import golem_host` と型 `Inlines` | 通る |
| `import golem_host` と `Inline.text` | 通る |
| `import golem_host` と `Inline.Text`、`Block.Paragraph` | `E02101 unsupported qualified symbol` |
| `import golem_host` と、修飾の無い `Text`、`Paragraph` | 通る |
| `import golem_host` と `import golem::inline` と型 `Inlines` | `E02102 unbound type constructor Inlines` |

つまり、`import golem_host` にすれば、小文字で始まる修飾名は、後で述べる二つを除いてそのままで通る。
大文字で始まる修飾名（構築子と型）は、修飾を外さないと通らない。

[旧ライブラリ](https://github.com/tett23/golem/blob/56e92c7b25a16460e3e9c2894a00cc70d27e916e/modules/golem-emet/src/Golem/Emet/Builtins.hs) の公開の型と構築子を、今の prelude と一つずつ比べた。
名前の違いで、修飾を外すだけでは足りないのは、次の三組だけである。

- 名前が変わった型が三つある。`Layout.Item` は `DrawingItem`、`Inline.Span` は `InlineSpan`、`Block.PathFill` は `Fill` になった。
- `Setting.VerticalNumbers` の構築子は、`Kanji` が `SettingKanji` になるなど、五つとも `Setting` が付いた。`Kanji` のままだと `golem::types` の別の型の構築子に当たり、誤りを出さずに違う枝に入る。
- `Fill`、`Stroke`、`MoveTo`、`LineTo`、`CurveTo`、`ClosePath` は、`golem_host` の中の二つのモジュールにあり、`golem::pdf` のものが勝つ。この衝突は [root ADR 0803](0803-give-pdf-operators-distinct-names.md) が直す。

小文字で始まる公開の関数は、どれも同じ名前で残っている。
ただし、`Setting.writingMode` と `Setting.verticalNumbers` は、値から、`()` を受け取る関数に変わった。
`()` を付けずに `case Setting.writingMode of { Horizontal -> …; _ -> … }` と書くと、横組みの本でも、誤りを出さずに `_` の枝に入る。

ほかに、型だけが変わったものがある。
`IndexMark` の第一引数、`Inline.spanOf` の引数、`Inline.unknownEmojiShortcode` と `Inline.unknownKunojiArgument` の作用である。
`IndexMark` を旧い形で書くと、型の誤り（`E02101`）で止まることを確かめた。

利用者の宣言との重なりにも、誤りにならないものがある。
`import golem_host` の下で `data Stroke = Poly Nat` を宣言し、その値を図版の線（`golem::layout` の `Stroke`）に渡しても、型検査を通る。

手で直す量は小さくない。
利用者の原稿のリポジトリ一つに、旧記法の `.emet` が 30 件ある。
そのうち 29 件は、三項演算子を含むので今の規則に拒まれ、大文字で始まる修飾名を合わせて 638 か所で使う。
一件の写しで、対応表のとおりに名前と import を直し、[root ADR 0803](0803-give-pdf-operators-distinct-names.md) の衝突を避けて組むと、残った誤りは `Nat` と `Int` の型の違い 3 件だった。

今の規則は、`import Golem.X as Y` と `import Golem.X (a, b)` も書き換える。
しかし、旧 Emet の [仕様書](https://github.com/tett23/golem/blob/56e92c7b25a16460e3e9c2894a00cc70d27e916e/docs/golem-emet/specifications.md#L144-L149) に、この二つの形は無い。

### 拒む構文の案内

| 旧構文 | 今の案内 | 通る形 |
| --- | --- | --- |
| `Varargs String` | `List` に書き換える | `List String`。`.gm` の `[f.t a b c]` も `[f.t [= ["a", "b", "c"]]]` に変えないと、G02120 と G02121 で止まる |
| `pub fn dbl :: Nat -> Nat` | 直し方を言わない | `pub dbl :: Nat -> Nat`。既定値のある引数は `@defaults(…)` に移す。`Inlines` を返す関数はインラインのコマンドになり、式から呼ぶと G02100 |
| `pub book "名前" f :: …` | 直し方を言わない | `@book("名前")` の次の行に `pub f :: …`（[見本](https://github.com/tett23/golem/blob/3422a7ce4b88891417b2cc5e44cbc0dfe0792352/examples/driver/book-filters/fn/book.emet#L10-L11)） |

`pub inline`、`pub block`、`pub filter` の注釈化と、既定値の `@defaults` 化は、import を `golem_host` にすれば通る。

### テストが見落とした理由

[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) の I1 は、変換後の全 `.emet` が `loadEntry` と型検査を通ると決めている。
しかし、[I1 のテスト](https://github.com/tett23/golem/blob/3422a7ce4b88891417b2cc5e44cbc0dfe0792352/modules/golem-cli/test/MigrateSpec.hs#L138-L154) は、出力を手書きの期待と文字列で比べるだけである。
その期待（`import golem::inline` と `Inlines`）は、同梱の Emet を通らない。
拒否の案内を確かめるテストは無い。

同 A2 は、リポジトリの全 `.emet` で確かめると決めている。
しかし、[A2 のテスト](https://github.com/tett23/golem/blob/3422a7ce4b88891417b2cc5e44cbc0dfe0792352/modules/golem-emet/test/EmbedSpec.hs#L273-L282) は、`extensions/recipes/*/recipe.emet` だけを読む。

`.gm` の規則には、同じ穴は無い。
出力を変えない四つの規則は、[root ADR 0657](0657-migrate-notation-with-named-rules.md) の I8 のテストが、規則を当てる前と後の本を組んで比べている。

## 実装すること

1. **三項演算子を拒まない。** 変えずに残し、検査、G03403 のメッセージと説明から三項演算子を消す。
2. **旧 import を `import golem_host` にする。** `Golem.Inline`、`Golem.Block`、`Golem.Layout`、`Golem.Pdf`、`Golem.File`、`Golem.Setting` の `import Golem.X` のうち、最初の行を `import golem_host` にし、残りの行を消す。既に `import golem_host` があれば、すべて消す。行末のコメントは、その位置に残す。
3. **旧 import のあるファイルの、大文字で始まる修飾名を対応表で直す。** 表は、六つのモジュールの公開の型と構築子の全部について、旧い `X.Name` と、今の名前、モジュール、型の組を持つ。表にある名前は今の名前に書き換え、表に無い名前は拒む。文字列、文字リテラル、コメントの中は変えない。小文字で始まる修飾名は、`Setting.writingMode` と `Setting.verticalNumbers` を `(setting::writingMode ())` の形にするほかは、変えない。
4. **通る形に直せない構文を、直し方を示して拒む。** 次の表の構文を G03403 で拒む。検査は、文字列、文字リテラル、コメントの中を見ない。
5. **案内とテストの例を同じ値から作る。** 拒む構文ごとに、名前、案内の文、直した後の例を一つの値に持ち、メッセージはこの値から作る。`docs/diagnostics/03.md` の G03403 も、同じ例で書き直す。
6. **仕様書とテストを直す。** `docs/specifications.md` の `golem migrate` の段落を直す。[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) の I1 のテストは、期待を直し、本 ADR の番号を付ける。

| 拒む構文 | 案内する直し方 |
| --- | --- |
| `Varargs` | `List` にし、`.gm` の呼ぶ側を `[= ["a", "b"]]` の形にする |
| `pub fn` | `fn` を取り、既定値を `@defaults(…)` に移す。`Inlines` や `Blocks` を返す関数は、コマンドになり、式から呼べない |
| `pub book` | `@book("名前")` の行と `pub` の行に分ける |
| 旧 import のあるファイルの、対応表に無い `X.Name` | 名前を確かめて直す |
| 対応表で直した後の名前と同じ型か構築子を、そのファイルが宣言しているもの | 宣言の名前を変える。型検査で見つからないことがあるので拒む |
| 旧 import と `import golem::x` が両方あるファイル | `import golem::x` を消す |
| ほかの `import Golem.…`（`as` や括弧の付いたもの） | `import golem_host` にする |

## 実装しないこと

- 六つの構築子の名前の衝突は直さない。[root ADR 0803](0803-give-pdf-operators-distinct-names.md) で決める。本 ADR は、その実装の後に実装する。
- 型の違い（`Nat` と `Int`、`IndexMark` の引数など）は直さない。次の `golem build` が Emet の誤りとして示す。
- 今の規則で既に `import golem::inline` などに書き換えたファイルは直さない。旧 import が無く、手で書いたファイルと区別できないためである。`Inlines` を使っていれば、`golem build` が誤りとして示す。
- `.gm` の呼ぶ側の引数は書き換えない。
- 旧 Emet のほかの構文（`<file "…">` のような要求など）は、検査に足さない。残った構文は、次の `golem build` が Emet の誤りとして示す。
- `pub fn` を教えているマニュアルの本文と例は、この ADR では直さない。

## 前の ADR との関係

本 ADR は、[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) の「実装すること」の 1 のうち、三項演算子、import、拒む構文の決定を置き換える。
I1 と A2 の確かめかたも、本 ADR の I1、I2、I4 に置き換える。
注釈化、対象のファイルの集め方、冪等、diagnostic のコードの廃止の計画は変えない。

採択したときは、[root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md) のステータスに、この範囲を `part` として記録する。

## 型とデータ構造

```haskell
-- | 自動で書き換えない構文。メッセージとテストが同じ値を使う。
data EmetRefusal = EmetRefusal
  { erConstruct :: Text   -- 構文の名前（例: "Varargs"）
  , erAdvice    :: Text   -- 直し方の文
  , erFixed     :: Text   -- 直した後の例。単独で loadEntry を通る .emet
  }

emetRefusals :: [EmetRefusal]
```

## 不変条件

- I1: テストが持つ、書き換えられる旧構文の例の表（「テスト設計」）のどの入力でも、`migrateEmet` は `Right` を返し、その出力は同梱の Emet の `loadEntry` を通る。
- I2: `emetRefusals` のどの要素でも、`erFixed` は `loadEntry` を通り、`migrateEmet` はそれを変えない。`Varargs` の `.gm` の呼ぶ側の例は、本を組んで通る。`golem explain G03403` の本文は、その例を含む。
- I3: どの入力でも、`migrateEmet` が `Right` で返した出力にもう一度当てると、同じ出力を返す。
- I4: リポジトリの `.emet` のうち、除外の一覧にないすべてのファイルで、`migrateEmet` は入力と同じ値を `Right` で返す。
- I5: 対応表のどの行でも、旧い名前を使う最小のファイルを書き換えた出力は `loadEntry` を通り、今の名前は、表に書いた今のモジュールと型のものを指す。
- I6: 拒む構文を含む入力では、`migrateEmet` は位置の付いた G03403 を返し、`golem migrate` はどのファイルも変えない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のファイル、三項演算子だけのファイル | 変えない | I1, I3 |
| `import Golem.Inline` が一つ | `import golem_host` が一つ | I1 |
| 旧 import が六つ、または `import golem_host` と旧 import | `import golem_host` が一つ | I1, I3 |
| `import Golem.Inline -- c` | `import golem_host -- c` | I1 |
| `import Golem.Inline` と `import golem::block` | 拒む | I6 |
| `import Golem.Inline as I`、`import Golem.Inline (text)` | 拒む | I6 |
| 旧 import と `Inline.text` | 名前を変えない | I1 |
| `Inline.Text`、`Layout.Item`、`Setting.Kanji`、`Pdf.Fill` | `Text`、`DrawingItem`、`SettingKanji`、`PdfFill` | I5 |
| `Setting.writingMode` | `(setting::writingMode ())` | I5 |
| 旧 import と `Inline.Nothere` | 拒む | I6 |
| `Layout.Stroke` を使い、自分でも `data Stroke` を宣言するファイル | 拒む | I6 |
| 旧 import と、文字列かコメントの中の `Inline.Text` | 変えない | I1 |
| 続きの行だけに `Varargs` があるシグネチャ、`pub fn`、`pub book` | 拒む | I6 |

## 受けいれ条件

- A1: `samples/emet-generative-art` で `golem migrate --check` が終了コード 0 で終わる。
- A2: 三項演算子のある `.emet` と、旧記法の `@import … as f` のある `.gm` を持つプロジェクトで、`golem migrate` が `.gm` を書き換える。

## テスト設計

- すべて `modules/golem-cli/test/MigrateSpec.hs` に置き、テストの名前は `root ADR 0802 I1: …` の形にする。`golem-cli-test` は `golem-emet` に依存済みなので、`loadEntry` を直に呼べる。
- I1 の表には、六つのモジュールの import、`pub inline`、`pub block`、`pub filter`、既定値、三項演算子を、一つずつと組み合わせで置く。
- I4 の除外の一覧は、パスと理由の組で持つ。旧構文を含む次の五つを除外する。`docs/audits/2026-11-06-evidence/range.emet`、`manual/examples/emet/e04101-deep.emet`、`manual/examples/emet/g02008-bool.emet`、`tools/editors/test/sample.emet`、`tools/editors/tree-sitter-emet/test/highlight/functions.emet`。
- I2 のうち `Varargs` の `.gm` の呼ぶ側の例は `loadEntry` では確かめられないので、小さい本を組むテストで確かめる。

## トレードオフ

誤りの直しかたには、四つの案がある。

| 案 | 利点 | 欠点 |
| --- | --- | --- |
| a. 案内の文だけを直す | 変更が小さい | 三項演算子のある正しいファイルを拒み続ける。import の書き換えの結果も通らないまま残る |
| b. 大文字で始まる修飾名は拒み、手で直してもらう | 規則が最も小さい | 上の 30 件のような原稿で、名前の対応だけで直せる 638 か所を手で直すことになる |
| c. 対応表にある名前だけを直し、例を `loadEntry` で確かめる（採る） | 名前の対応だけで直せる修正が残らない。表に無い名前は拒むので、違う意味に変わらない | 対応表を持つ。[root ADR 0803](0803-give-pdf-operators-distinct-names.md) を先に実装する必要がある |
| d. 実行時に毎回 `loadEntry` で確かめ、通らなければ拒む | 通らない結果を書かない | 移行と関係のない誤りが `.emet` に一つあるだけで、`.gm` も移行できない |

案 c は、任意の旧 `.emet` が通ることまでは保証しない。
たとえば、利用者が `golem_host` にある構築子の名前（`Circle` など）を宣言していると、書き換えの後に `E02104 duplicate constructor` で止まる。
誤りを出さずに意味が変わると分かったもの（`Setting` の名前と、宣言と重なる修飾名）は、書き換えるか拒む。

## 参考文献

- [root ADR 0657](0657-migrate-notation-with-named-rules.md)
- [root ADR 0731](0731-migrate-emet-files-and-deprecate-legacy-diagnostics.md)
- [root ADR 0803](0803-give-pdf-operators-distinct-names.md)
- [emet ADR 0001](https://github.com/tett23/emet/blob/673d04b88c3c8a88c75d2e16eff8d2a4fac576be/docs/adr/0001-language-core-syntax-and-evaluation.md)
