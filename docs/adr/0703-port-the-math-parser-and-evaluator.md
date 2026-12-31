# ADR 0703: PoC の数式パーサーと評価器を本実装へ移す

Status: superseded [{"part":"有効化、パーサーと評価器の境界のうち数式を識別する方法、不変条件の I1 と I2","by":["docs/adr/0784-write-math-with-explicit-commands.md"],"kind":"replace"},{"part":"成功した式の定義を後の式に渡す規則、不変条件の I4","by":["docs/adr/0884-keep-math-definitions-in-their-formula.md"],"kind":"replace"}]

## 文脈

[root ADR 0639](0639-math-notation-ir-and-packages.md) は、数式を明示的に有効にしたプロジェクトで `$…$` と `math` の囲みを読み、展開済みの構文木を意味論 IR に持つと定める。
PoC の数式パーサーとマクロ展開を移すには、有効化の設定と、原稿のパーサー、評価器、出力の間で何を渡すかを決める必要がある。

## 調査した事項

PoC の `Golem.hpeg` は `MathInline` を原稿の文法に直接組み込んでいる。
`golem-math` の `parseMath` と `parseDisplay` はマクロを展開し、インラインの木とディスプレイの行をそれぞれ返す。
評価器は返されたエラーを式全体の範囲で報告し、マクロ定義と原文を U+001E でつないだ文字列を後段へ渡す。
組版と HTML は、その文字列を解析し直す。

`main` の `a6602390` では、`Golem.Parser.parseAst` が原稿の構文木を作り、プロジェクトの評価と LSP が同じ関数を呼ぶ。
関数の入力はファイル ID と原稿の文字列である。

## 実装すること

### 有効化

`manifest.toml` の `[syntax]` に真偽値の `math` を置く。
既定値は `false` とする。
`math = true` は、Golem に組み込んだ数式の処理を、そのプロジェクトで有効にする。
この設定で [root ADR 0642](0642-tikz-drawings.md) の `tikz` の囲みも有効にする。
無効時は `$…$` を従来のとおりに読み、`math` と `tikz` をコードの言語名として処理する。
値の型が違う場合は、マニフェストのその値の位置でエラーにする。

プロジェクトを扱う CLI、フォーマッター、LSP は、同じマニフェストから有効状態を解決する。
プロジェクト設定を受け取らないパーサーの既存の入口は、無効時の振る舞いを保つ。
解析結果をキャッシュするときは、構文処理の版と有効状態をキーに含める。
LSP はマニフェストの有効状態が変わったときに、そのプロジェクトの開いている原稿を再解析する。

### パーサーと評価器の境界

golem-parser は、散文の中の数式と `math` の囲みを識別し、区切りの内側の原文と UTF-8 バイト範囲を AST に渡す。
数式を読む位置と構文エラーの回復範囲には、[root ADR 0639](0639-math-notation-ir-and-packages.md) の規則を使う。
`tikz` の囲みは画像ファイルの取得元と区別し、[root ADR 0701](0701-carry-tikz-source-in-the-figure-ir.md) の図版の IR に渡す。

golem-eval は、各数式を golem-math のパーサーに渡し、その時点のマクロ定義で展開する。
ディスプレイ数式の評価は [root ADR 0702](0702-preserve-display-math-rows-and-columns.md) の行と列の規則に従う。
式の評価後は、展開済みの構文木と原文を [root ADR 0700](0700-encode-math-and-theorem-nodes-in-plugin-abi.md) の意味論 IR に渡す。
組版、採番、出力は同じ IR を読む。
マクロ定義と原文を区切り文字でつなぐ PoC の表現は廃止する。

マクロの定義は、式の読み取りと展開が成功した後に、そのファイルの後続の式から見えるようにする。
マクロの展開に失敗した場合は、呼び出し位置を diagnostic に渡す。
マクロの定義がある場合は定義位置も関連情報に入れる。
評価器は後続の式の検査を続ける。
保存する定義とエラーの範囲は [root ADR 0639](0639-math-notation-ir-and-packages.md) に従う。

### PoC から使う処理

PoC のトークン化、数式の読み取り、マクロの引数展開を移植する。
原稿の位置を計算する処理は、上の境界に合わせてトークンとマクロ展開の結果に追加する。

| PoC の処理 | 移植先と受け入れ条件 |
| --- | --- |
| `Golem.hpeg` の `MathInline` | golem-parser で有効時の散文に適用し、区切りの内側の原文を保持する |
| `Golem.Math.Syntax` の `parseMath` とマクロ展開 | golem-math で展開済みの木と位置付きのエラーを返す |
| `parseDisplay` の行と列の読み取り | golem-math で行と列を扱い、展開の順序は [root ADR 0702](0702-preserve-display-math-rows-and-columns.md) に合わせる |
| golem-eval のファイル内マクロ管理 | 評価が成功した式の定義を後続の式に渡す |

## 実装しないこと

数式と TikZ の受理範囲、組版、出力の規則は、それぞれの ADR に従う。

## 不変条件

- I1: 無効時は、既存のパーサーの AST と diagnostic が一致する。
- I2: 同じプロジェクトの同じ原稿は、CLI、フォーマッター、LSP で数式として読む範囲が一致する。
- I3: 数式を含む有効な意味論 IR は、元のマクロ環境を持たない出力側でも、展開済みの同じ構文木を使う。
- I4: 評価に失敗した式で書いたマクロ定義は、そのファイルの後続の式に影響しない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `math` 無効で `$5`、`$x$`、言語名 `math` の囲み | 従来の AST と diagnostic に一致する | I1 |
| 同じ原稿を無効、有効、再び無効に切り替える | 各入口が同じ範囲を数式と判定し、最初と最後の結果が一致する | I1, I2 |
| マクロを定義した後に呼び出す式 | IR を別のプロセスで読み取っても展開後の構文木が一致する | I3 |
| 新しいマクロを定義した式が未定義命令で失敗する | 後続の式からそのマクロを呼ぶと未定義になる | I4 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: マニュアルに `[syntax]` の書き方、有効範囲と既定値を載せ、仕様書にパーサーと評価器の境界を記載する。

## テスト設計

`root ADR 0703 I1, I2: select the math parser consistently` で、数式を無効、有効、再び無効に切り替えたときの CLI、フォーマッターと LSP の構文結果を照合する。
`root ADR 0703 I3: consume evaluated math without the macro environment` で、CBOR を往復した構文木から MathML を出し、評価時の展開結果と一致することを確かめる。
`root ADR 0703 I4: discard macros from a failed formula` で、同じファイルにある後続の式と別のファイルから参照したときの状態を調べる。
A2 では、メンテナーが設定例の有効時と無効時を実際の CLI で実行する。

## トレードオフ

組み込みの実装をマニフェストで選ぶので、原稿の解析に必要な処理がビルドと LSP で揃う。
マクロ展開を評価で完了させる分、出力は原稿のマクロ定義に依存せずに動く。

## 参考文献

- [root ADR 0639](0639-math-notation-ir-and-packages.md) の「数式プラグインの有効範囲」「アルゴリズム（マクロ）」と diagnostic の規則。
- [root ADR 0642](0642-tikz-drawings.md) の「記法」。
- Golem PoC の `556f81e65` の `modules/golem-parser/grammar/Golem.hpeg`、`modules/golem-math/src/Golem/Math/Syntax.hs`、`modules/golem-eval/src/Golem/Eval/File/Inline.hs`、`modules/golem-html/src/Golem/Html.hs`。
