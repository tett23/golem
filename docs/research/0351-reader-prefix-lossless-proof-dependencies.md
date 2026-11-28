# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 名前付き引数と位置引数の捕捉文字の復元

## 対象と範囲

基準は `b60ed93a7df1730c929a318fb9a12087ec8a9a66` と、この変更である。
Lean 4.7.0 で、実規則を読む名前付き引数と位置引数の捕捉結果を、文字列の復元へ接続した。
[root ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品のパーサー、AST、公開 IR、SDK、通常 fmt、診断、CI の構成と予算は変更していない。

[前段の引数の復元](0351-argument-prefix-lossless-proof-dependencies.md) は、token の参照、値と Argument の計算した捕捉が成功した場合を扱った。
今回はその補題を共有し、`KeywordArgument`、`KwArg` と負の先読みを持つ `PosArg` の入口へ接続する。
規則本体は従来どおり `Generated.pegGrammar` から読み、新しい手書きの代用規則へ置き換えていない。

一般定理は任意の文法、fuel と入力の計算結果を扱う。
成功したとき、CST を文字列に戻した結果と残入力の連結が元の入力になる。
子の成功やその等式を公開入口の前提へ追加しない。
成功を示す定理ではなく、失敗と結果なしでは `Lossless` は `True` となる部分正当性である。

語と引用値以外の捕捉には、既存のモデルの制限が残る。
本体で成功する式とインライン命令はモデルでは非 token のエラーになり、`KwArg` の Splat は非参照式のエラーになる。
全入力の受理、一般の消去一致、本体の全 CST のタグ、AST、原稿位置、通常 fmt の一般往復は未完了である。

## 計算定義と証明の接続

`TraceReaderLossless` は列、選択肢、捕捉の包みと規則本体の四つの補題を共有する。
列と選択肢が使う子の文字保存の契約は、各入口の証明内部で token と値の定理から導く。
`ArgumentLossless` の重複した private 補題を共有へ移し、既存の公開五つの型はそのまま保った。
`finish_lossless` は共有する定理を呼ぶ wrapper として残した。

`KwArgTraceModel` は既存の `read` の計算定義を分けたものである。
import を除く定義本体と、`KwArgTrace` に残した従来の証明は基準版と byte 一致する。
`PosArgTrace` は既に計算だけのモジュールなので複製せず、`ArgumentTraceModel` の import へ替えた。
旧 PosArg の四つの証明モジュールには、以前の推移的 import に代えて `ArgumentTrace` の明示 import を足しただけである。

`KeywordLossless` は、値の復元から名前付き引数、その名前付き引数から KwArg の復元を導く。
`PosArgLossless` は、成功した負の先読みが入力を消費しないことを実際の `recognizeEnv` の定義から導く。
その結果と Argument の文字保存を列へ接続し、位置引数の入口の復元を得る。
共有する列の補題は参照式だけを扱うため、先読みを扱う列の補題は PosArg 側に置く。

負の先読みを取り除いても、文字の復元だけは成立し得る。
この増分は文字が失われないことと、文法どおりの受理を同一視しない。
対照では先読みの分岐を消した定義に合わせ、証明の不要になった分岐だけを省くが、一般定理の命題は変えない。
元の入口で拒否する `key=cinder]` と `%%comment%%]` が、先読みを除いた計算では成功する対照を別に保持する。

## 回帰と本体の照合

新しい API を境界ファイルから先に参照し、未実装で失敗する赤を二件確認した。
製品の不具合の赤ではない。
実装後、影響する逆依存 21 モジュールとその依存先を含む 50 モジュールを、空の専用 cache で fresh にビルドした。
新しい境界は Keyword が九件、PosArg が六件で、前段の Argument の八件も成功した。

新しい四つの意味変異は、名前付き引数の子を捨てる、KwArg の残入力を元の入力に戻す、先読みの成功時に一文字消費する、位置引数の子を捨てる、という変更である。
変更した計算モジュールと必要な依存先を fresh にビルドし、新しい一般証明が拒否することを調べる。
コンパイル不能や古い .olean の衝突は、その拒否に数えない。
各変異には、計算した捕捉文字と残入力から元の入力を復元できない実行時の対照も置く。

既存の KwArg の三つの証明変異、三つの実行対照、二つの文法変異と metadata だけの変更の検査は保つ。
計算を分けた後は、その計算の .olean を新しく作ってから、元の証明を照合する。
前段の Argument の二つの意味変異も共有する補題を fresh にビルドしてから検査する。

本体との新しい比較は 27 件を分類して扱う。
名前付き引数と KwArg には 17 件を使い、12 件は token 列、残入力と復元文字が一致し、四件は非 token のモデルエラー、一件は非参照式のモデルエラーである。
PosArg には十件を使い、四件が同じ一致、三件が先読みの不一致と本体の拒否、三件が本体では成功するがモデルで未対応の入力である。
本体の成功八件をモデルの捕捉成功には数えない。

実 PEG の入口には、元の規則の後へ残入力を捕捉する token と EOF を足す。
元の規則の token 列と残入力の連結を、入力の全文と照合する。
これらは有限の実入口の比較であり、一般の本体 AST と fmt の証明ではない。
既存のローカル観測器による AST と fmt の検査も保つが、今回その対象を広げたとは主張しない。

局所の検査は実際に終了コード 0 となった。
新しい四つの一般証明の変異と四つの実行対照を拒否し、16 件の一致、八件の未対応と三件の拒否を確認した。
先読みを除いた定理の命題と二つの受理の対照も確認した。
既存の KwArg と Argument の局所検査も成功した。
最初の全ハーネスは、既存の PosArg の実行対照を作るスクリプトで、`ArgumentTrace.lower` の import が不足して失敗した。
既存の四つの実行対照へ明示 import を加え、検査の命題と変異は保つ。
最初の試行では fmt の CLI も明示しておらず、手元の既定のバイナリーを使っていたため、現在のソースの fmt の通過証拠には数えない。
再検証では製品ソースが同じ main `365b43c4ab5e01c863916504f417b0e596a0b3c6` の CLI を明示して使う。
その SHA-256 は `36e2ce87ace3ea80b80f511e44ee85183854b5d07c8a13c23a32b96783856dee` である。
二つの CLI はともに rc4 と表示するが、表示だけではソースの版を区別できない。
修正した四つの既存検査の局所実行は、87 例、12 個の意味変異と 12 個の実行対照を含め、実終了コード 0 となった。
固定した CLI でもローカル専用の 104 テストを先に実行し、失敗と skip はゼロだった。
全ハーネスの再実行はローカルで実終了コード 0 となった。
151 規則で未対応選択肢ゼロ、正例の証明モジュール 125 個、変異 387 件、metadata 対照 16 件、本体 parser 167 例を検査した。
ローカル専用の本体 AST と fmt の 104 テスト、引数の 60 テスト、観測器を漏らさず実行する四つのテストも成功し、失敗と skip はゼロだった。
実行前後で、検証用の入力と文法、選んだ環境ファイルと CLI の計 227 個の SHA はすべて一致した。

## 公理と定理

対象は `TraceReaderLossless`、`ArgumentLossless`、`KwArgTraceModel`、`KwArgTrace`、`KeywordLossless`、`PosArgTrace` と `PosArgLossless` の七モジュールである。
境界ファイルはこの環境の件数に含めない。
手書きは公開定理 24 本と公開定義五つで、手書き private 宣言はない。
生成宣言を合わせると定理 88 本、定義 127 個の計 215 宣言となり、対象内の公理宣言はゼロである。

88 定理すべての `#print axioms` を取得した。
55 本は公理なし、六本は `propext` だけ、27 本は次の標準三公理を使う。

| 公理 | 型の概要 | 依存する定理数 |
| --- | --- | --- |
| `propext` | 命題の同値から命題の等値 | 33 |
| `Quot.sound` | 関係が成り立つ商の二つの値の等値 | 27 |
| `Classical.choice` | `{α : Sort u} → Nonempty α → α` | 27 |

`Classical.choice` の型全体は Prop ではないが、標準の安全な公理である。
独自の公理、`sorryAx`、`sorry` と `admit` は確認したソースと論理依存にない。
対象外のモジュール全体や、未モデル化の本体の経路の証明の穴を調べたものではない。

定義 127 個のうち safe は 32、unsafe は 93、partial は二個である。
unsafe と partial は生成された実行用の定義で、partial の二個は PosArg の列と選択肢の `_unsafe_rec` である。
手書きの定義に unsafe と partial はない。
生成実行用の `_cstage2` 62 個は `_obj` のため型の Prop 判定を取得できなかった。
この取得不能は論理依存の未解決定数とは分けて記録する。

各定理の型と証明項から定数参照を集め、定義と opaque の本体、recursor の各 RHS も再帰的に追った。
88 定理の closure の和集合は 2,311 定数で、unsafe 定義、partial 定義、unsafe 公理、未解決定数はすべてゼロだった。
生成実行用の定義が環境にあることと、kernel がその定義を論理的に使うことは区別する。

### 公理の依存図

矢印は依存先から利用する定理群へ向ける。
次の図は推移的な公理依存をまとめたもので、各宣言の個別結果は取得ログに残す。

```mermaid
flowchart LR
  P[propext] --> OnlyP[6 定理]
  P --> All[27 定理]
  Q[Quot.sound] --> All
  C[Classical.choice] --> All
  None[55 定理は公理なし]
  Runtime[生成 unsafe 93 / partial 2 は論理 closure へ参照なし]
```

### 定理の依存図

実線は型か証明項に現れる直接参照、破線は補助宣言を経由する依存を示す。
図は入口の文字復元を導く主要な経路を示す。
全定数への辺は展開せず、生成された補助定理の一覧と取得ログを別に示す。

```mermaid
flowchart LR
  SharedSeq[TraceReaderLossless.sequence_lossless] --> SharedChoices[TraceReaderLossless.choices_lossless]
  SharedChoices --> SharedBody[TraceReaderLossless.body_lossless]
  SharedFinish[TraceReaderLossless.finish_lossless] --> SharedBody
  Suffix[SuffixSafety.I1_recognize_suffix] --> Leaf[ArgumentLossless.leaf_lossless]
  SharedFinish[TraceReaderLossless.finish_lossless] --> Finish[ArgumentLossless.finish_lossless]
  SharedBody --> Arg[ArgumentLossless.read_lossless]
  SharedBody --> Value[ArgumentLossless.value_lossless]
  Leaf --> Value
  Value --> Arg
  Leaf --> Arg
  Arg --> ArgI1[ArgumentLossless.I1_capture]
  SharedBody --> Keyword[KeywordLossless.keyword_lossless]
  Value --> Keyword
  Leaf --> Keyword
  Keyword --> Kw[KeywordLossless.kwarg_lossless]
  SharedBody --> Kw
  Leaf --> Kw
  Keyword --> KeyI1[KeywordLossless.I1_keyword]
  Kw --> KwI1[KeywordLossless.I1_kwarg]
  Expr[PosArgLossless.expression_lossless] --> Seq[PosArgLossless.sequence_lossless]
  Seq --> Choices[PosArgLossless.choices_lossless]
  Choices --> Pos[PosArgLossless.read_lossless]
  Arg --> Pos
  Leaf --> Pos
  Finish --> Pos
  Pos --> PosI1[PosArgLossless.I1_capture]
```

### 手書きの宣言

共有補題の contract は子の文字保存であり、各公開入口の内部から導く。
`expression_lossless` は参照または負の先読み、列と選択肢はそれらの合成、finish は包みを扱う。
旧 KwArg の六定理は語と引用値の捕捉、捕捉だけを消した実認識との等値、その AST への変換を扱い、従来の字句条件を保つ。
ソース位置と完全修飾名は次のとおりである。

| 宣言 | 種類 |
| --- | --- |
| [`ArgumentLossless.I1_capture`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L50) | 定理 |
| [`ArgumentLossless.finish_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L28) | 定理 |
| [`ArgumentLossless.leaf_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L7) | 定理 |
| [`ArgumentLossless.read_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L39) | 定理 |
| [`ArgumentLossless.value_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L32) | 定理 |
| [`KeywordLossless.I1_keyword`](../../experiments/parser-fmt-proof/grammar/KeywordLossless.lean#L30) | 定理 |
| [`KeywordLossless.I1_kwarg`](../../experiments/parser-fmt-proof/grammar/KeywordLossless.lean#L37) | 定理 |
| [`KeywordLossless.keyword_lossless`](../../experiments/parser-fmt-proof/grammar/KeywordLossless.lean#L8) | 定理 |
| [`KeywordLossless.kwarg_lossless`](../../experiments/parser-fmt-proof/grammar/KeywordLossless.lean#L19) | 定理 |
| [`KwArgTrace.I1_quoted_ast`](../../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L114) | 定理 |
| [`KwArgTrace.I1_quoted_capture`](../../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L6) | 定理 |
| [`KwArgTrace.I1_quoted_erasure`](../../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L66) | 定理 |
| [`KwArgTrace.I1_word_ast`](../../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L125) | 定理 |
| [`KwArgTrace.I1_word_capture`](../../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L36) | 定理 |
| [`KwArgTrace.I1_word_erasure`](../../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L90) | 定理 |
| [`KwArgTrace.read`](../../experiments/parser-fmt-proof/grammar/KwArgTraceModel.lean#L6) | 定義 |
| [`PosArgLossless.I1_capture`](../../experiments/parser-fmt-proof/grammar/PosArgLossless.lean#L86) | 定理 |
| [`PosArgLossless.choices_lossless`](../../experiments/parser-fmt-proof/grammar/PosArgLossless.lean#L55) | 定理 |
| [`PosArgLossless.expression_lossless`](../../experiments/parser-fmt-proof/grammar/PosArgLossless.lean#L7) | 定理 |
| [`PosArgLossless.read_lossless`](../../experiments/parser-fmt-proof/grammar/PosArgLossless.lean#L70) | 定理 |
| [`PosArgLossless.sequence_lossless`](../../experiments/parser-fmt-proof/grammar/PosArgLossless.lean#L25) | 定理 |
| [`PosArgTrace.choices`](../../experiments/parser-fmt-proof/grammar/PosArgTrace.lean#L27) | 定義 |
| [`PosArgTrace.expression`](../../experiments/parser-fmt-proof/grammar/PosArgTrace.lean#L6) | 定義 |
| [`PosArgTrace.read`](../../experiments/parser-fmt-proof/grammar/PosArgTrace.lean#L35) | 定義 |
| [`PosArgTrace.sequence`](../../experiments/parser-fmt-proof/grammar/PosArgTrace.lean#L14) | 定義 |
| [`TraceReaderLossless.body_lossless`](../../experiments/parser-fmt-proof/grammar/TraceReaderLossless.lean#L71) | 定理 |
| [`TraceReaderLossless.choices_lossless`](../../experiments/parser-fmt-proof/grammar/TraceReaderLossless.lean#L38) | 定理 |
| [`TraceReaderLossless.finish_lossless`](../../experiments/parser-fmt-proof/grammar/TraceReaderLossless.lean#L52) | 定理 |
| [`TraceReaderLossless.sequence_lossless`](../../experiments/parser-fmt-proof/grammar/TraceReaderLossless.lean#L7) | 定理 |

### 生成された定理

64 本はコンパイラーが生成した等式、splitter とその補助定理である。
手書きの一般定理と同じく型と証明項を調査した。
完全修飾名は次のとおりで、各型と証明項は取得ログに保存する。

`_private.KwArgTrace.0.KeywordTrace.choices._eq_1`

`_private.KwArgTrace.0.KeywordTrace.choices._eq_2`

`_private.KwArgTrace.0.KeywordTrace.choices.match_1.eq_1`

`_private.KwArgTrace.0.KeywordTrace.choices.match_1.eq_2`

`_private.KwArgTrace.0.KeywordTrace.choices.match_2.eq_1`

`_private.KwArgTrace.0.KeywordTrace.choices.match_2.eq_2`

`_private.KwArgTrace.0.KeywordTrace.sequence._eq_1`

`_private.KwArgTrace.0.KeywordTrace.sequence._eq_2`

`_private.KwArgTrace.0.KeywordTrace.sequence._eq_3`

`_private.KwArgTrace.0.KeywordTrace.sequence.match_1.eq_1`

`_private.KwArgTrace.0.KeywordTrace.sequence.match_1.eq_2`

`_private.KwArgTrace.0.KeywordTrace.sequence.match_1.eq_3`

`_private.KwArgTrace.0.KeywordTrace.sequence.match_2.eq_1`

`_private.KwArgTrace.0.KeywordTrace.sequence.match_2.eq_2`

`_private.KwArgTrace.0.KeywordTrace.sequence.match_2.eq_3`

`_private.KwArgTrace.0.List.filterMap._eq_1`

`_private.KwArgTrace.0.List.filterMap._eq_2`

`_private.KwArgTrace.0.List.isEmpty.match_1.eq_1`

`_private.KwArgTrace.0.List.isEmpty.match_1.eq_2`

`_private.KwArgTrace.0.TokenLowering.arguments.match_1.eq_1`

`_private.KwArgTrace.0.TokenLowering.arguments.match_1.eq_2`

`_private.PosArgLossless.0.CstRender.render._eq_1`

`_private.PosArgLossless.0.CstRender.render._eq_2`

`_private.PosArgLossless.0.CstRender.render.match_1.eq_1`

`_private.PosArgLossless.0.CstRender.render.match_1.eq_2`

`_private.PosArgLossless.0.PegModel.recognizeEnv._eq_1`

`_private.PosArgLossless.0.PegModel.recognizeEnv._eq_2`

`_private.PosArgLossless.0.PegModel.recognizeEnv.match_1.eq_1`

`_private.PosArgLossless.0.PegModel.recognizeEnv.match_1.eq_2`

`_private.PosArgLossless.0.PegModel.runSequence.match_3.eq_1`

`_private.PosArgLossless.0.PegModel.runSequence.match_3.eq_2`

`_private.PosArgLossless.0.PegModel.runSequence.match_3.eq_3`

`_private.PosArgLossless.0.PosArgTrace.choices._eq_1`

`_private.PosArgLossless.0.PosArgTrace.choices._eq_2`

`_private.PosArgLossless.0.PosArgTrace.choices.match_1.eq_1`

`_private.PosArgLossless.0.PosArgTrace.choices.match_1.eq_2`

`_private.PosArgLossless.0.PosArgTrace.choices.match_2.eq_1`

`_private.PosArgLossless.0.PosArgTrace.choices.match_2.eq_2`

`_private.PosArgLossless.0.PosArgTrace.read.match_1.eq_1`

`_private.PosArgLossless.0.PosArgTrace.read.match_1.eq_2`

`_private.PosArgLossless.0.PosArgTrace.sequence._eq_1`

`_private.PosArgLossless.0.PosArgTrace.sequence._eq_2`

`_private.PosArgLossless.0.PosArgTrace.sequence.match_1.eq_1`

`_private.PosArgLossless.0.PosArgTrace.sequence.match_1.eq_2`

`_private.PosArgLossless.0.PosArgTrace.sequence.match_1.eq_3`

`_private.PosArgLossless.0.PosArgTrace.sequence.match_2.eq_1`

`_private.PosArgLossless.0.PosArgTrace.sequence.match_2.eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.body.match_1.eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.body.match_1.eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.choices._eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.choices._eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.choices.match_1.eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.choices.match_1.eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.choices.match_2.eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.choices.match_2.eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.sequence._eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.sequence._eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.sequence._eq_3`

`_private.TraceReaderLossless.0.KeywordTrace.sequence.match_1.eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.sequence.match_1.eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.sequence.match_1.eq_3`

`_private.TraceReaderLossless.0.KeywordTrace.sequence.match_2.eq_1`

`_private.TraceReaderLossless.0.KeywordTrace.sequence.match_2.eq_2`

`_private.TraceReaderLossless.0.KeywordTrace.sequence.match_2.eq_3`

## 再現手順と保存した根拠

正規の peg-hs pin は `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` である。
`PEG_HS` と `CABAL_PLAN` はプロジェクトのビルドに由来する実行ファイルと plan に合わせる。
native のコンパイラーは peg-hs のビルド時とは独立なので、PATH の GHC も 9.10.3 に固定する。
次の plan と store の package DB は読み取り専用で使い、登録やビルドは行っていない。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
sh experiments/parser-fmt-proof/check-local.sh
```

全モジュールの fresh 検査は `/private/tmp/golem-0351-reader-lossless-repo-cache-nov29/{generate.sh,build.sh,build-order.txt,build.log}` にある。
`source-check.log` は定義と旧証明の文字列一致、公開五 signature、import だけの変更を確認する。
局所検査は `/private/tmp/golem-0351-reader-focus3-nov29.{mjs,log}` の既存二検査と `/private/tmp/golem-0351-reader-only-focus-nov29.{mjs,log}` の新しい検査である。
最初の局所試行では plan 未指定と DB の指定違いで失敗し、環境を補正した試行では先読み除去後の不要な証明分岐を残したため失敗した。
これらを通過の根拠へ数えず、最終の新しい検査を別の専用 cache で実行した。
最初の全ハーネスは `/private/tmp/golem-0351-reader-full-nov29.{sh,log}`、その時点の変更箇所の SHA は `/private/tmp/golem-0351-reader-frozen-inputs-nov29.json` に保存した。
修正後の局所検査は `/private/tmp/golem-0351-reader-runtime-focus-nov29.{mjs,log}`、固定 CLI の検査は `/private/tmp/golem-0351-reader-pinned-native-focus-nov29.log` にある。
再実行は `/private/tmp/golem-0351-reader-full-retry-nov29.{sh,log}`、固定した入力の SHA は `/private/tmp/golem-0351-reader-retry-frozen-inputs-nov29.json` に保存する。
公理取得は `/private/tmp/golem-0351-reader-lossless-survey-nov29/` に保存した。
その環境で `sh run.sh > inspection.log 2>&1`、`node details.mjs` と `node summarize.mjs` を実行した。
対象の七ファイルは fresh cache と同じ SHA である。

```text
e71e271edb347e46d49e951a9764d410ac618916d219afb0b90cf3565398e3d1  TraceReaderLossless.lean
9048cdebe46137af88dfbd2d2109f89c4711e2d4cfca76407099bbde698e1bfc  ArgumentLossless.lean
2eb06f0a5a649d7b57cdf2bbe2a89b260aea2b1722f4b1751d777f9839397548  KwArgTraceModel.lean
25e59d63441facbdd60f69a209965e63d05e83e7fdfe1d35fbc993800f80e9be  KwArgTrace.lean
11ee1071496335776b2336717da3062f63e7703cd8597dca51c46928fcb62a70  KeywordLossless.lean
02e367cb1f54a040e8fa253080e8e75dd6a146fc6cd9db5bd6a3fa7610d51e38  PosArgTrace.lean
4d20c54634b94ca3828ee92047839fa2438d2ca7273ae90c4cbab00c23e7a3bb  PosArgLossless.lean
23de793e68f95fb71e4bb693b4373673d0ad0ec6b40a86b0d61448f152ef0bca  modules.json
79a297638f01455fa971ce3f38ad6f942694bfd356887f2c38af320258c895da  Inspect.lean
360305941914a0a881d295a692a25313a0a9383a3002f89885fd82922c364080  run.sh
816b1255cefb25fb732705b2402e06d57f69f6d80574a8fa9524a9d67edf7237  summarize.mjs
72ff5483254f75412f2f394b926cecb2541fac1ef3d1f20b9ec4af881aafe6ea  inspection.log
c46cf7c82426012bd034ab50ec6e80262005ac6848f0304147da9a23c083af8c  records.json
c406fed04b0a0ba94b58b8f0a55d105773011705cadeea14980a6f8d1bca5b32  summary.json
d81da154c64dd619295a96a03e3e6993c5e35f621e338d0d5b5593a19c1fb39e  snapshot-sha256.txt
ffad5581867298fc2e9067390d63abe01141f9caf28482640d13a92e0d04946e  details.mjs
5dd5faa87cee025b664053c8dd8e6297bca4838a8c34c7b9c2cf460161134179  details.json
```

一時 cache がない場合は、上の環境変数を設定し、リポジトリのルートから次の手順で対象とその依存先をビルドする。
生成する文法を含め 32 モジュールを新しいディレクトリへビルドし、実際に終了コード 0 を確認した。
その環境で次の取得コードを再実行した結果も終了コード 0 で、元の 50 モジュールの cache で得た調査出力と全文が byte 一致した。
最初の試行では Lean の実行ディレクトリを cache へ移していなかったため失敗し、次の手順では各 Lean の実行時に明示する。

```sh
node --input-type=module <<'JS'
import {copyFileSync,existsSync,mkdtempSync,readFileSync,writeFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
const here=resolve('experiments/parser-fmt-proof/grammar');
const work=mkdtempSync(join(tmpdir(),'golem-reader-reproduce-'));
const lean=process.env.LEAN??'lean';
const options={encoding:'utf8',env:{...process.env,LEAN_PATH:work},maxBuffer:32*1024*1024};
execFileSync(process.execPath,[join(here,'generate.mjs'),'--fragment','modules/golem-parser/grammar/Golem.hpeg',join(work,'Generated.lean')],options);
const order=[],active=new Set(),done=new Set();
function build(name){
 if(done.has(name))return;
 if(active.has(name))throw Error('cyclic import '+name);
 const source=name==='Generated'?join(work,'Generated.lean'):join(here,name+'.lean');
 if(!existsSync(source))return;
 active.add(name);
 for(const match of readFileSync(source,'utf8').matchAll(/^import (.+)$/gm))for(const dep of match[1].trim().split(/\s+/))build(dep);
 if(name!=='Generated')copyFileSync(source,join(work,name+'.lean'));
 const out=execFileSync(lean,['-o',join(work,name+'.olean'),join(work,name+'.lean')],{...options,cwd:work});
 if(/sorryAx|declaration uses 'sorry'/.test(out))throw Error('proof hole '+name);
 writeFileSync(join(work,name+'.log'),out);order.push(name);done.add(name);active.delete(name);
}
for(const target of ['TraceReaderLossless','ArgumentLossless','KwArgTraceModel','KwArgTrace','KeywordLossless','PosArgTrace','PosArgLossless'])build(target);
writeFileSync(join(work,'build-order.txt'),order.join('\n')+'\n');
console.log(JSON.stringify({work,modules:order.length}));
JS
```

出力の `work` の値を `LEAN_PATH` に設定して、次の Lean を実行すれば、全宣言、直接参照、公理と recursor RHS を含む closure を再取得する。
既存 cache の .olean を、異なるソースのものに置き換えない。

```lean
import Lean
import PosArgLossless
import KeywordLossless
import KwArgTrace
open Lean Elab Command Meta
def handwritten : List String := ["TraceReaderLossless.sequence_lossless","TraceReaderLossless.choices_lossless","TraceReaderLossless.finish_lossless","TraceReaderLossless.body_lossless","ArgumentLossless.leaf_lossless","ArgumentLossless.finish_lossless","ArgumentLossless.value_lossless","ArgumentLossless.read_lossless","ArgumentLossless.I1_capture","KwArgTrace.read","KwArgTrace.I1_quoted_capture","KwArgTrace.I1_word_capture","KwArgTrace.I1_quoted_erasure","KwArgTrace.I1_word_erasure","KwArgTrace.I1_quoted_ast","KwArgTrace.I1_word_ast","KeywordLossless.keyword_lossless","KeywordLossless.kwarg_lossless","KeywordLossless.I1_keyword","KeywordLossless.I1_kwarg","PosArgTrace.expression","PosArgTrace.sequence","PosArgTrace.choices","PosArgTrace.read","PosArgLossless.expression_lossless","PosArgLossless.sequence_lossless","PosArgLossless.choices_lossless","PosArgLossless.read_lossless","PosArgLossless.I1_capture"]

def constKind : ConstantInfo → String
  | .axiomInfo _ => "axiom"
  | .defnInfo _ => "definition"
  | .thmInfo _ => "theorem"
  | .opaqueInfo _ => "opaque"
  | .quotInfo _ => "quotient"
  | .inductInfo _ => "inductive"
  | .ctorInfo _ => "constructor"
  | .recInfo _ => "recursor"

def actualRefs (ci : ConstantInfo) : Array Name :=
  let refs := ci.type.getUsedConstants
  match ci with
  | .defnInfo value => refs ++ value.value.getUsedConstants
  | .thmInfo value => refs ++ value.value.getUsedConstants
  | .opaqueInfo value => refs ++ value.value.getUsedConstants
  | .recInfo value => refs ++ (value.rules.map fun rule => rule.rhs.getUsedConstants.toList).join.toArray
  | _ => refs

run_cmd do
  let env ← getEnv
  let modules : List Name := [`TraceReaderLossless,`ArgumentLossless,`KwArgTraceModel,`KwArgTrace,`KeywordLossless,`PosArgTrace,`PosArgLossless]
  let target := env.constants.toList.filter fun (name,_) =>
    match env.getModuleIdxFor? name with
    | none => false
    | some index => modules.contains env.allImportedModuleNames[index.toNat]!
  let target := target.toArray.qsort fun a b => a.1.toString < b.1.toString
  let mut roots : Array Name := #[]
  for (name,ci) in target do
    let userName := (privateToUserName? name).getD name
    let range ← findDeclarationRanges? name
    let isProp ← try
      let result ← liftTermElabM do Meta.isProp ci.type
      pure (some result)
    catch ex =>
      logInfo m!"TYPE_INSPECTION {name}: {ex.toMessageData}"
      pure none
    let type ← liftTermElabM do return (← Meta.ppExpr ci.type).pretty
    let proof ← match ci with
      | .thmInfo value => liftTermElabM do return some (← Meta.ppExpr value.value).pretty
      | _ => pure none
    let moduleName := env.allImportedModuleNames[(env.getModuleIdxFor? name).get!.toNat]!
    let row := Json.mkObj [("event",toJson "declaration"),("name",toJson name.toString),("userName",toJson userName.toString),
      ("module",toJson moduleName.toString),("kind",toJson (constKind ci)),("handwritten",toJson (handwritten.contains userName.toString)),
      ("private",toJson (isPrivateName name)),("line",toJson ((range.map (·.selectionRange.pos.line)).getD 0)),
      ("unsafe",toJson ci.isUnsafe),("partial",toJson ci.isPartial),("typeIsProp",toJson isProp),("type",toJson type),("proof",toJson proof),
      ("refs",toJson (actualRefs ci |>.toList.map Name.toString))]
    logInfo m!"RECORD {row.compress}"
    match ci with
    | .thmInfo _ =>
      roots := roots.push name
      elabCommand (← `(#print axioms $(mkIdent name)))
    | _ => pure ()
  let mut union : NameSet := {}
  for root in roots do
    let mut visited : NameSet := {}
    let mut pending := [root]
    let mut missing : List String := []
    let mut unsafeNames : List String := []
    let mut partialNames : List String := []
    let mut unsafeAxioms : List String := []
    let mut nonPropAxioms : List String := []
    let mut axioms : List String := []
    while !pending.isEmpty do
      let name := pending.head!
      pending := pending.tail!
      if !visited.contains name then
        visited := visited.insert name
        union := union.insert name
        match env.find? name with
        | none => missing := name.toString :: missing
        | some ci =>
          if ci.isUnsafe then unsafeNames := name.toString :: unsafeNames
          if ci.isPartial then partialNames := name.toString :: partialNames
          match ci with
          | .axiomInfo value =>
            axioms := name.toString :: axioms
            if value.isUnsafe then unsafeAxioms := name.toString :: unsafeAxioms
            let prop ← liftTermElabM do Meta.isProp value.type
            if !prop then nonPropAxioms := name.toString :: nonPropAxioms
          | _ => pure ()
          pending := (actualRefs ci).toList ++ pending
    let row := Json.mkObj [("event",toJson "closure"),("root",toJson root.toString),("count",toJson visited.toList.length),
      ("unsafe",toJson unsafeNames),("partial",toJson partialNames),("unsafeAX",toJson unsafeAxioms),
      ("AXnonProp",toJson nonPropAxioms),("axioms",toJson axioms),("missing",toJson missing),
      ("constants",toJson (visited.toList.map Name.toString))]
    logInfo m!"RECORD {row.compress}"
  for name in union.toList do
    match env.find? name with
    | some (.axiomInfo value) =>
      let type ← liftTermElabM do return (← Meta.ppExpr value.type).pretty
      let prop ← liftTermElabM do Meta.isProp value.type
      logInfo m!"RECORD {(Json.mkObj [("event",toJson "axiom"),("name",toJson name.toString),("type",toJson type),("typeIsProp",toJson prop),("unsafe",toJson value.isUnsafe)]).compress}"
    | _ => pure ()
  logInfo m!"RECORD {(Json.mkObj [("event",toJson "summary"),("declarations",toJson target.size),("theorems",toJson roots.size),("closureUnion",toJson union.toList.length),("closureModules",toJson ((union.toList.filterMap fun name => (env.getModuleIdxFor? name).map fun index => env.allImportedModuleNames[index.toNat]!.toString).eraseDups))]).compress}"
```

## CI と未完了の範囲

証明の成否、変異、native と通常 AST の対照はローカルの全ハーネスで先に確認する。
既存 CI の grammar 検査は残すが、新しい専用 workflow や GHC 依存を加えていない。
CI の時間の実測と、ローカルでの証明の成否は別の根拠である。
通常 AST と fmt のローカル専用観測を、CI の検査済み範囲と読み替えない。

次の残件はこの増分では完了しない。
一般の受理、非 token の全捕捉、原稿位置を含む本体 AST、全 CST のタグ、通常 fmt の一般往復、全入力の診断と回復の保存が残る。
部分的な入口の文字復元だけで root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体を完了にしない。
