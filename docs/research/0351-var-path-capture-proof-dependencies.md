# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 変数パスの捕捉と名前列

この文書は checkpoint `89ff44e25de3a2822d778436709adbd11026088c` と、その tree を保つ `12cdbea749d78b5bd312fe3755f9c5b7c97aefaa` の記録である。
後の [CST の文字列復元](0351-cst-prefix-lossless-proof-dependencies.md) では ES の子を残すモデルへ移行した。
以下の数値と再現手順は、この文書の checkpoint に対するものである。

## 対象と範囲

この増分は、変数パスの認識から、捕捉した名前の順序と残入力へ接続する。
基準は `c0114faadb1a43071cd43994cfcd8b16b952a1c1` と、この変更である。
Lean 4.7.0 を使った。
[root ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

直前の [識別子捕捉](0351-expr-ident-capture-proof-dependencies.md) は、単一の `ExprIdent` トークンを扱った。
今回は実際の `VarExpr` の規則を読み、否定先読みと、ドットに続く任意長の名前列を合成する。
規則のコピーを独立した正解として使わず、`Generated.pegGrammar` から実際の選択肢を取り出す。
消去の一般定理は任意の入力と fuel に対して実認識器との等値を示す。

捕捉モデルは、名前とドットのトークンを順序どおりに残す。
`ES` の認識では空白やコメントを消費するが、その CST の子は捨てる。
そのため、元のコメントを含む全 CST と同一であるという主張ではない。
`read` は `VarExpr` ノードの `ExprIdent` だけを射影し、名前の文字列の列を返す。

`Name` は先頭が ASCII の英字か `_`、残りが ASCII の英数字か `_` という字句条件を持つ。
`spelling first rest suffix` は、最初の名前と、ドットで区切った残りの名前の後ろへ、`]` と任意の文字列 `suffix` を付ける。
名前列の長さに上限は置かない。
名前の直後に `]` を置くことで、識別子の境界と反復の終了を文字から導く。

最初の名前には、実際の予約語の先読みが成立しない字句条件も必要になる。
`startsKeyword` は `true`、`false`、`nil` の文字列の先頭一致と、その直後の `[a-z0-9_]` の境界を調べる純粋な Bool 関数である。
認識器が失敗するという結果を、この関数の定義や公開定理の前提として与えていない。
既存の規則どおり、`nilBox` はこの先読みに一致し、`true7` は一致しない。
後続の名前にはこの予約語除外を繰り返さず、`cinder.true` を許す。

任意長の捕捉定理は、名前の字句条件と最初の先読みの条件だけから子の認識結果を導く。
使用する fuel は入力の長さに `25 + extra` を加えた値で、`extra` は任意の自然数である。
反復の帰納法では、ドットと非空の名前の消費が、反復一回の fuel の減少を上回ることを使う。
子の認識成功や、最終的な名前列の一致を前提に置かない。

この増分は Haskell の全 AST、原稿位置、全診断、一般的な fmt 往復や評価後の等値を証明しない。
空白やコメントを含むパスは有限例で照合し、任意長の捕捉定理の領域とは区別する。
任意の区切り文字や、未完のドットで終わるパスも、この canonical な捕捉定理の対象には加えていない。

## 定理と依存関係

調査対象は `ExpressionTriviaEmpty`、`VarPathTraceModel`、`VarPathTrace`、`VarPathKeyword`、`VarPathLexical`、`VarPathCanonical` の六モジュールである。
境界ファイルの有限例は、この一般定理と補助定理の宣言数に混ぜない。
表の P は `propext`、Q は `Quot.sound`、C は `Classical.choice` を表す。
標準の三公理の意味は [引用された位置引数の記録](0351-posarg-quoted-proof-dependencies.md) に記した。
以下は手書きの公開定理である。

| 完全修飾名 | 位置 | 公理 | 前提と結論 |
| --- | --- | --- | --- |
| `ExpressionTriviaEmpty.I1_generated_empty_trivia` | [79 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L79) | PQC | 空か、先頭が空白、タブ、`%` でない入力について、実際の `ES` が入力を変えず成功する。 |
| `VarPathTrace.readExpr_erasure` | [84 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L84) | PQC | 対応する式の構文領域に対し、捕捉から子を消すと、同じ fuel の実認識器になる。 |
| `VarPathTrace.I1_erasure` | [152 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L152) | PQC | 実際の `VarExpr` が構文領域に入ることを導き、任意の入力と fuel で消去後の等値を示す。 |
| `VarPathKeyword.keyword_miss` | [35 行](../../experiments/parser-fmt-proof/grammar/VarPathKeyword.lean#L35) | PQC | 文字による `startsKeyword = false` から、実際の `Keyword` が不一致になる。 |
| `VarPathKeyword.negative_capture` | [39 行](../../experiments/parser-fmt-proof/grammar/VarPathKeyword.lean#L39) | PQC | 同じ字句条件から、否定先読みが入力を変えず、捕捉を増やさずに成功する。 |
| `VarPathLexical.chars_nonempty` | [23 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L23) | P | 名前の文字列は空でない。 |
| `VarPathLexical.chars_length_pos` | [24 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L24) | P | 名前の文字列の長さは正である。 |
| `VarPathLexical.first_continues` | [26 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L26) | PQC | 名前の先頭は識別子の継続文字にもなる。 |
| `VarPathLexical.chars_continues` | [33 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L33) | PQC | 名前の全ての文字は識別子の継続文字である。 |
| `VarPathLexical.name_clean` | [54 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L54) | PQC | 名前の直後が任意の文字列でも、先頭は空白やコメントの開始ではない。 |
| `VarPathLexical.dot_clean` | [61 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L61) | なし | ドットの先頭では空白やコメントを消費しない。 |
| `VarPathLexical.rbr_clean` | [67 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L67) | なし | `]` の先頭では空白やコメントを消費しない。 |
| `VarPathLexical.tail_boundary` | [73 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L73) | なし | 残りの名前列と `]` の先頭は、識別子の継続文字でない。 |
| `VarPathLexical.name_token` | [86 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L86) | PQC | 名前と境界条件から、実際の識別子トークンの綴りと残入力を導く。 |
| `VarPathLexical.dot_token` | [92 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L92) | PQ | 実際のドットのトークンと残入力を導く。 |
| `VarPathLexical.empty_es` | [110 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L110) | PQC | 先頭の字句条件から、`ES` の捕捉が空で入力を変えないことを導く。 |
| `VarPathCanonical.tail_capture` | [91 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L91) | PQC | 十分な fuel で任意長の後続の名前列を捕捉し、ドットと名前の順序を保つ。 |
| `VarPathCanonical.I1_capture` | [144 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L144) | PQC | canonical なパスを `VarExpr` ノードで包み、全トークンの順序と `]` 以後の残入力を保つ。 |
| `VarPathCanonical.I1_names` | [183 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L183) | PQC | 同じ入力の `read` が元の名前列と `]` 以後の残入力を返す。 |

`readExpr_erasure` の構文領域は、`ES`、`Dot`、`ExprIdent` の引数なしの参照、否定先読み、選択、反復で構成する。
参照や式がこの領域にない場合、モデルは黙って捕捉を落とさず、未対応を示すエラーを返す。
全入力の `I1_erasure` では、実際の `VarExpr` の規則からこの領域条件を導出する。

手書きの private 補題は、空白とコメントの不一致、捕捉列の消去、実規則の構文領域、予約語の不一致、名前の字句境界、反復の一回分と終了、名前列の射影を扱う。
その前提と直接参照は、再現手順で型と elaboration 後の証明項から取得する。
生成された定理と実行用の定義も同じ環境で区別して数える。
対象は手書きの公開定理 19 件、private 定理 22 件と生成定理 130 件の計 171 件だった。
全件の型、証明項、直接参照と推移的な公理を取得した。
取得できなかった定理はない。

手書きの private 定理の完全修飾名と位置は次のとおりである。

| 完全修飾名 | 位置 | 公理 | 前提と結論 |
| --- | --- | --- | --- |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.prefixes` | [8 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L8) | P | 空白とコメントの開始でない字句条件から、二つのコメント開始文字列が先頭にないことを導く。 |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.comments` | [20 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L20) | PQC | 同じ字句条件から、実際の通常コメントと校正コメントの参照が共に不一致になる。 |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.whitespace` | [27 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L27) | PQC | 先頭の条件から実際の空白の参照が不一致になる。 |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.optional_whitespace` | [34 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L34) | PQC | 実際の省略可能な空白が入力を変えず成功する。 |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.expression_comment` | [43 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L43) | PQC | 実際のコメントの選択が不一致になる。 |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.item_miss` | [55 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L55) | PQC | 空白と式内コメントの組が不一致になる。 |
| `_private.ExpressionTriviaEmpty.0.ExpressionTriviaEmpty.star_empty` | [67 行](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean#L67) | PQC | 不一致になる組の反復は空で終了し、入力を保つ。 |
| `_private.VarPathTrace.0.VarPathTrace.append_erasure` | [7 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L7) | なし | 捕捉列の連結を消去しても残入力は変わらない。 |
| `_private.VarPathTrace.0.VarPathTrace.sequence_erasure` | [13 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L13) | P | 各子の消去の関係から、並びの消去と実認識の並びの関係を導く。 |
| `_private.VarPathTrace.0.VarPathTrace.choices_erasure` | [33 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L33) | P | 各選択肢の消去の関係から、選択全体の消去の関係を導く。 |
| `_private.VarPathTrace.0.VarPathTrace.fold_congr` | [60 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L60) | P | 各項の実行が等しい二つの関数の、選択の fold の結果は等しい。 |
| `_private.VarPathTrace.0.VarPathTrace.unbound` | [80 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L80) | P | 対応する式の構文領域には長さを束縛する形式がない。 |
| `_private.VarPathTrace.0.VarPathTrace.actual_supported` | [132 行](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L132) | P | 実際の VarExpr の規則が対応する構文領域に入る。 |
| `_private.VarPathKeyword.0.VarPathKeyword.expected_miss` | [20 行](../../experiments/parser-fmt-proof/grammar/VarPathKeyword.lean#L20) | PQ | 文字による予約語の先頭分類が偽なら、文字列から計算する予約語の残入力は存在しない。 |
| `_private.VarPathLexical.0.VarPathLexical.start_clean` | [40 行](../../experiments/parser-fmt-proof/grammar/VarPathLexical.lean#L40) | PQC | 名前の先頭の文字集合から、空白、タブ、コメント開始でないことを導く。 |
| `_private.VarPathCanonical.0.VarPathCanonical.es_at` | [13 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L13) | PQC | 任意の十分な fuel と先頭条件から、空の ES の捕捉を導く。 |
| `_private.VarPathCanonical.0.VarPathCanonical.name_at` | [23 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L23) | PQC | 任意の十分な fuel と名前の境界から、識別子トークンを導く。 |
| `_private.VarPathCanonical.0.VarPathCanonical.dot_at` | [35 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L35) | PQC | 任意の十分な fuel でドットのトークンを導く。 |
| `_private.VarPathCanonical.0.VarPathCanonical.dot_miss` | [44 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L44) | PQC | 任意の十分な fuel で閉じ角括弧の先頭のドットが不一致になる。 |
| `_private.VarPathCanonical.0.VarPathCanonical.segment_hit` | [62 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L62) | PQC | 先頭のドットと非空の名前から、ES Dot ES ExprIdent の一回分の捕捉を導く。 |
| `_private.VarPathCanonical.0.VarPathCanonical.segment_miss` | [83 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L83) | PQC | 閉じ角括弧の先頭では同じ組が不一致になる。 |
| `_private.VarPathCanonical.0.VarPathCanonical.lower_fields` | [175 行](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L175) | なし | 任意長の後続の捕捉列から、ドットを落として元の名前列を得る。 |

公理の内訳は PQC が 29 件、P のみが 18 件、Q のみが 3 件、PQ が 2 件、公理なしが 119 件だった。
五つの生成補助定理は、名前の末尾が数値のため `#print axioms` の名前解決に失敗した。
調査用の環境だけに同じ型の定理の別名を置き、その証明項を元の定数そのものとして公理を取得した。
新しいモデルの公理を足す操作ではなく、直接参照と closure は元の定数の型と証明項を使う。

```mermaid
flowchart LR
  P[propext] --> All[PQC 29件]
  Q[Quot.sound] --> All
  C[Classical.choice] --> All
  P --> OnlyP[Pのみ18件]
  Q --> OnlyQ[Qのみ3件]
  P --> Both[PQ 2件]
  Q --> Both
  None[公理なし119件]
```

次の図の実線は型または elaboration 後の証明項の直接参照、破線は省略した補助定理や定義を経由する関係である。
標準の等式操作と生成定理の直接参照は省略する。

```mermaid
flowchart LR
  Empty[empty_trivia] --> Leaf[empty_es]
  Leaf -.-> Segment[segment_hit / segment_miss]
  Ident[既存の識別子捕捉] --> Token[name_token]
  Token --> At[name_at]
  At --> Segment
  Segment --> Tail[tail_capture]
  Keyword[expected_miss] --> Miss[keyword_miss]
  Miss --> Guard[negative_capture]
  Tail --> Capture[I1_capture]
  At --> Capture
  Guard --> Capture
  Capture --> Names[I1_names]
  Lower[lower_fields] --> Names
  Seq[sequence_erasure / choices_erasure] --> Read[readExpr_erasure]
  Read --> Erasure[I1_erasure]
  Supported[actual_supported] --> Erasure
```

定義は手書き 17 件と生成 316 件の計 333 件で、`safe` 92 件、`unsafe` 237 件、`partial` 4 件だった。
手書きの定義はすべて `safe` である。
四つの `partial` は生成実行用の `fields._unsafe_rec`、`sequence._unsafe_rec`、`readExpr._unsafe_rec`、`tailSpelling._unsafe_rec` で、名前空間はそれぞれ `VarPathCanonical`、`VarPathTrace`、`VarPathTrace`、`VarPathLexical` である。
これらの実行用の定義と、安全な論理上の定義を区別する。

生成された `unsafe` な公理宣言は `List.mapTR.loop._at.VarPathTrace.names._spec_1` の一件である。
これは捕捉要素の列を名前の列へ写す実行用の関数型であり、Prop 型の証明を与える公理ではない。
全 171 定理の型と証明項から定理、定義と opaque の本体をたどった 2,257 定数に、`unsafe` 定義、`partial` 定義と `unsafe` な公理への参照はなかった。
見つからなかった定数も 0 件で、到達した公理は P、Q、C だけだった。
`sorry`、`admit`、`sorryAx` の使用と間接依存はない。

## ローカル検証と本体との照合

新しい API の境界を先に実行し、未実装のモジュールや定理名で失敗することを確認した。
これは証明や検証用のモデルが不足している赤であり、製品の認識器の不具合を示す赤ではない。
その後、消去、字句、予約語と任意長の名前列の一般定理と境界を Lean 4.7.0 で確認した。

モデルと PEG の同じ 28 例で、捕捉した名前列と残入力を照合した。
単一の名前、ドットで区切った二つから四つの名前、空白、通常コメントと校正コメント、未完のドット、識別子に続かない文字を含む。
不正な先頭や予約語など七例は `VarExpr` の入口の不一致として対照にした。
これらの有限例は、任意の原稿の AST や診断の一般証明ではない。

意味の変異は、否定先読みを無視する、捕捉列の連結順序を逆にする、射影した名前列を逆順にする、の三件である。
変更後のモデルをコンパイルしてから、同じ一般定理と実行用の照合を検査した。
否定先読みを消す変異は全入力の消去と予約語の一般定理を拒否する。
順序だけの二変異は消去の一般定理を通るが、名前列の一般定理と有限の照合を拒否する。
元のモデルの `.olean` を、その変異モデルの実行用に流用しない。

文法の変異は、実際の `VarExpr` から `!Keyword` を除く一件である。
変えた文法で native parser を新しく構築し、元は不一致だった `true]` が名前として捕捉される反対例を確認した。
この文法変異で一般証明の依存モジュール全体を再構築したとは扱わない。
意味の変異に対する一般証明の拒否と、文法の有限反対例を区別する。

本体の CST と AST は、既存のローカル観測器 `NativeExprIdent.hs` で比較した。
新しい十原稿では、`EVar` の名前列と CST の識別子列が、通常の CLI による fmt の前後で一致した。
fmt を二度行ったときの出力の byte 一致も確認した。
通常コメントを含む原稿は対象に含むが、校正コメントを含む式は別の一原稿で `G01101` と fmt の失敗を確認した。
PEG の `VarExpr` 入口がその文字列を捕捉できることを、診断なしの Haskell AST への一般接続とは扱わない。

最初の本体照合では、校正コメントを含む例も成功すると誤って期待し、その一例と親テストが失敗した。
実際の `G01101` を確認して期待する失敗の対照へ分け、通常コメントの例と合わせて 22 テストが成功した。
最初のモデル変異用の有限例も成功するパスだけだったため、先読みを消す変異を検出できず、変異拒否の検査が失敗した。
七つの不一致の対照も同じ実行用の照合に加え、三件とも拒否できることを確認した。
これらは最終的な緑の結果とは分けて残す。

新しい本体比較は既存の九つの `.native-test.mjs` のうち一つへ追加した。
ローカルの全実行入口は欠落や未登録のファイルで失敗し、全九ファイルを実行する。
既存 CI の `*.test.mjs`、CI の構成、GHC の準備と予算は変えていない。
ローカルの Haskell と通常 CLI の観測まで CI が検証したとは報告しない。

全体の `check-local.sh` は実終了コード 0 で完了した。
実文法と AST の規則は 151 件で、未対応の選択肢は 0 件、正の検査モジュールは 100 件、負の変異は 375 件、メタデータだけの対照は 16 件、パーサーの例は 167 件だった。
明示的なローカル観測の 104 テスト、引数検査の 60 テスト、全観測器を必ず実行する入口の 4 テストも全件成功し、失敗と skip は 0 件だった。
実行の前後で、下に示す 17 入力の SHA-256 は変わらなかった。
製品ソース、公開 IR、SDK、ADR の本文と状態は変えていない。

## 再現手順

GHC 9.10.3 と peg-hs の pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` を使う。
native parser のコンパイラーは `PEG_HS` のバイナリーのビルド時とは別に `PATH` から選ばれるので、GHC のパスも指定する。
本体の観測器は製品ソースが等しい main `365b43c4ab5e01c863916504f417b0e596a0b3c6` 用の plan と package DB を読み取り専用で利用する。
標準の Cabal 環境を新しく構築した検証とは区別する。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

公理と定理の依存調査は、実際の文法から新しい `Generated.lean` を作り、必要なモジュールを新しい一時ディレクトリで順にコンパイルする。
対象の全定理に `#print axioms` を適用し、型と証明項の定数参照から直接の定理依存を取り出す。
さらに定理、定義、opaque の本体を再帰的にたどり、論理的な closure の安全性を調べる。
環境の全記録は `/private/tmp/golem-0351-var-path-doc-extracted.log`、欠落と unsafe な公理も明示した closure は `/private/tmp/golem-0351-var-path-logical-closure.log` に保存した。
生成補助の別名は調査専用であり、ソースには加えない。
本文のシェルブロックを抽出し、新しい一時ディレクトリで実終了コード 0 を確認した。
全 171 定理と 2,257 定数の closure は、別途取得した結果と一致した。

次のコマンドは、必要なソースを一時ディレクトリへコピーして再構築し、同じ六モジュールを調べる。

```sh
(
set -eu
task_lean=${LEAN:?set the Lean 4.7.0 executable}
: "${PEG_HS:?set the project-pinned peg-hs executable}"
: "${CABAL_PLAN:?set the project Cabal plan}"
test "$(ghc --numeric-version)" = 9.10.3
case "$("$task_lean" --version)" in
  *"version 4.7.0,"*) ;;
  *) echo "Lean 4.7.0 is required" >&2; exit 1 ;;
esac
task_proof=$(mktemp -d /private/tmp/golem-var-path-doc-dependencies-XXXXXX)
trap 'rm -rf "$task_proof"' EXIT HUP INT TERM
node experiments/parser-fmt-proof/grammar/generate.mjs --fragment \
  modules/golem-parser/grammar/Golem.hpeg "$task_proof/Generated.lean"
for task_module in PegModel PegModelTest LineBoundaryTotal ExpressionIdentTotal WordRoundTrip StringRoundTrip ArgumentsRoundTrip QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering CstWrapperMetadata CstWrapper TokenLowering KeywordTrace ExprIdentTrace ExprIdentCapture UnboundSequenceTotal CommentTotal ExpressionTriviaEmpty VarPathTraceModel VarPathTrace VarPathKeyword VarPathLexical VarPathCanonical; do
  cp "experiments/parser-fmt-proof/grammar/$task_module.lean" "$task_proof/"
done
cd "$task_proof"
export LEAN_PATH=$task_proof
for task_module in PegModel Generated PegModelTest LineBoundaryTotal ExpressionIdentTotal WordRoundTrip StringRoundTrip ArgumentsRoundTrip QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering CstWrapperMetadata CstWrapper TokenLowering KeywordTrace ExprIdentTrace ExprIdentCapture UnboundSequenceTotal CommentTotal ExpressionTriviaEmpty VarPathTraceModel VarPathTrace VarPathKeyword VarPathLexical VarPathCanonical; do
  "$task_lean" -o "$task_module.olean" "$task_module.lean" > "$task_module.log" || { cat "$task_module.log"; exit 1; }
done
cat > Inspect.lean <<'LEAN'
import Lean
import VarPathCanonical
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let mut aliasIndex := 0
  for (name, info) in env.constants.toList do
    let some index := env.getModuleIdxFor? name | continue
    unless [`ExpressionTriviaEmpty, `VarPathTraceModel, `VarPathTrace, `VarPathKeyword, `VarPathLexical, `VarPathCanonical].contains env.allImportedModuleNames[index.toNat]! do continue
    match info with
    | .axiomInfo ax =>
      logInfo m!"AXIOM {name} {ax.isUnsafe}"
      elabCommand (← `(#print $(mkIdent name)))
    | .defnInfo definition => logInfo m!"DEF {name} {repr definition.safety}"
    | .opaqueInfo _ => logInfo m!"OPAQUE {name}"
    | .thmInfo theoremInfo =>
      logInfo m!"TYPE {name} {theoremInfo.type}"
      let names := info.type.getUsedConstants ++ theoremInfo.value.getUsedConstants
      logInfo m!"THEOREM {name} {(toJson (names.toList.map Name.toString)).compress}"
      let direct := names.toList.filter (fun n => match env.find? n with | some (.thmInfo _) => true | _ => false)
      logInfo m!"DIRECT {name} {(toJson (direct.map Name.toString)).compress}"
      match name with
      | .num _ _ =>
        let aliasName := Name.str .anonymous ("InspectGeneratedAux" ++ toString aliasIndex)
        aliasIndex := aliasIndex + 1
        liftCoreM (addDecl (.thmDecl { name := aliasName, levelParams := theoremInfo.levelParams, type := info.type, value := mkConst name (theoremInfo.levelParams.map Level.param) }))
        logInfo m!"AXIOM_ALIAS {name} {aliasName}"
        elabCommand (← `(#print axioms $(mkIdent aliasName)))
      | _ => elabCommand (← `(#print axioms $(mkIdent name)))
    | _ => pure ()
LEAN
"$task_lean" Inspect.lean
cat > LogicalClosure.lean <<'LEAN_CLOSURE'
import Lean
import VarPathCanonical
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let targets := env.constants.toList.filterMap fun (name, info) => do
    let index ← env.getModuleIdxFor? name
    if !([`ExpressionTriviaEmpty, `VarPathTraceModel, `VarPathTrace, `VarPathKeyword, `VarPathLexical, `VarPathCanonical].contains env.allImportedModuleNames[index.toNat]!) then none else
      match info with
      | .thmInfo _ => some name
      | _ => none
  let mut pending := targets
  let mut visited : NameSet := {}
  let mut unsafeCount := 0
  let mut partialCount := 0
  let mut missingCount := 0
  let mut unsafeAxiomCount := 0
  let mut axioms : List Name := []
  while !pending.isEmpty do
    let name := pending.head!
    pending := pending.tail!
    if visited.contains name then continue
    visited := visited.insert name
    let some info := env.find? name |
      missingCount := missingCount + 1
      logInfo m!"LOGICAL_MISSING {name}"
      continue
    let mut refs := info.type.getUsedConstants.toList
    match info with
    | .thmInfo value => refs := refs ++ value.value.getUsedConstants.toList
    | .defnInfo value =>
      refs := refs ++ value.value.getUsedConstants.toList
      match value.safety with
      | .unsafe =>
        unsafeCount := unsafeCount + 1
        logInfo m!"LOGICAL_UNSAFE {name}"
      | .partial =>
        partialCount := partialCount + 1
        logInfo m!"LOGICAL_PARTIAL {name}"
      | .safe => pure ()
    | .opaqueInfo value => refs := refs ++ value.value.getUsedConstants.toList
    | .axiomInfo value =>
      axioms := name :: axioms
      if value.isUnsafe then unsafeAxiomCount := unsafeAxiomCount + 1
    | _ => pure ()
    pending := refs ++ pending
  logInfo m!"CLOSURE targets={targets.length} visited={visited.toList.length} unsafe={unsafeCount} partial={partialCount} unsafeAxiom={unsafeAxiomCount} missing={missingCount}"
  logInfo m!"AXIOMS {axioms}"
LEAN_CLOSURE
"$task_lean" LogicalClosure.lean
)
```

## 生成定理とソースの固定

生成定理の完全修飾名は次の 130 件である。
生成位置の情報はない。
名前の末尾の補助番号も、環境に現れたとおりに残す。

公理が PQC の生成定理は次の 3 件である。

```text
_private.VarPathCanonical.0.ExprIdentTrace.lower.match_1.eq_2
_private.VarPathCanonical.0.VarPathTrace.names.match_1.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_6.eq_3
```

公理が P の生成定理は次の 10 件である。

```text
VarPathLexical.Name.mk.injEq
VarPathLexical._auxLemma.1
VarPathLexical._auxLemma.2
VarPathLexical._auxLemma.3
VarPathTrace._auxLemma.1
VarPathTrace._auxLemma.2
_private.VarPathCanonical.0.VarPathTrace.readExpr._eq_1
_private.VarPathCanonical.0.VarPathTrace.readExpr._eq_2
_private.VarPathTrace.0.VarPathTrace.readExpr._eq_1
_private.VarPathTrace.0.VarPathTrace.readExpr._eq_2
```

公理が Q の生成定理は次の 3 件である。

```text
_private.ExpressionTriviaEmpty.0.List.isPrefixOf._eq_2
_private.VarPathCanonical.0.List.isPrefixOf._eq_2
_private.VarPathLexical.0.List.isPrefixOf._eq_2
```

公理なしの生成定理は次の 114 件である。

```text
VarPathLexical.Name.mk.inj
VarPathLexical.Name.mk.sizeOf_spec
VarPathTrace.Supported.brecOn
_private.ExpressionTriviaEmpty.0.List.foldlM._eq_1
_private.ExpressionTriviaEmpty.0.List.foldlM._eq_2
_private.ExpressionTriviaEmpty.0.List.foldlM.match_1.eq_1
_private.ExpressionTriviaEmpty.0.List.foldlM.match_1.eq_2
_private.ExpressionTriviaEmpty.0.List.isPrefixOf._eq_1
_private.ExpressionTriviaEmpty.0.List.isPrefixOf._eq_3
_private.ExpressionTriviaEmpty.0.List.isPrefixOf.match_1.eq_1
_private.ExpressionTriviaEmpty.0.List.isPrefixOf.match_1.eq_2
_private.ExpressionTriviaEmpty.0.List.isPrefixOf.match_1.eq_3
_private.ExpressionTriviaEmpty.0.PegModel.foldChoice.match_1.eq_1
_private.ExpressionTriviaEmpty.0.PegModel.foldChoice.match_1.eq_2
_private.ExpressionTriviaEmpty.0.PegModel.runSequence.match_3.eq_1
_private.ExpressionTriviaEmpty.0.PegModel.runSequence.match_3.eq_2
_private.ExpressionTriviaEmpty.0.PegModel.runSequence.match_3.eq_3
_private.ExpressionTriviaEmpty.0.PegModel.runSequence.match_4.eq_1
_private.ExpressionTriviaEmpty.0.PegModel.runSequence.match_4.eq_2
_private.VarPathCanonical.0.Except.map.match_1.eq_1
_private.VarPathCanonical.0.Except.map.match_1.eq_2
_private.VarPathCanonical.0.ExprIdentTrace.lower.match_1.eq_1
_private.VarPathCanonical.0.List.filterMap._eq_1
_private.VarPathCanonical.0.List.filterMap._eq_2
_private.VarPathCanonical.0.List.foldlM._eq_1
_private.VarPathCanonical.0.List.foldlM._eq_2
_private.VarPathCanonical.0.List.foldlM.match_1.eq_1
_private.VarPathCanonical.0.List.foldlM.match_1.eq_2
_private.VarPathCanonical.0.List.isEmpty.match_1.eq_1
_private.VarPathCanonical.0.List.isEmpty.match_1.eq_2
_private.VarPathCanonical.0.List.isPrefixOf._eq_1
_private.VarPathCanonical.0.List.isPrefixOf._eq_3
_private.VarPathCanonical.0.List.isPrefixOf.match_1.eq_1
_private.VarPathCanonical.0.List.isPrefixOf.match_1.eq_2
_private.VarPathCanonical.0.List.isPrefixOf.match_1.eq_3
_private.VarPathCanonical.0.PegModel.foldChoice.match_1.eq_1
_private.VarPathCanonical.0.PegModel.foldChoice.match_1.eq_2
_private.VarPathCanonical.0.PegModel.runSequence.match_2.eq_1
_private.VarPathCanonical.0.PegModel.runSequence.match_2.eq_2
_private.VarPathCanonical.0.PegModel.runSequence.match_3.eq_1
_private.VarPathCanonical.0.PegModel.runSequence.match_3.eq_2
_private.VarPathCanonical.0.PegModel.runSequence.match_3.eq_3
_private.VarPathCanonical.0.PegModel.runSequence.match_4.eq_1
_private.VarPathCanonical.0.PegModel.runSequence.match_4.eq_2
_private.VarPathCanonical.0.VarPathLexical.tailSpelling._eq_1
_private.VarPathCanonical.0.VarPathLexical.tailSpelling._eq_2
_private.VarPathCanonical.0.VarPathLexical.tailSpelling.match_1.eq_1
_private.VarPathCanonical.0.VarPathLexical.tailSpelling.match_1.eq_2
_private.VarPathCanonical.0.VarPathTrace.names.match_1.eq_1
_private.VarPathCanonical.0.VarPathTrace.readExpr.match_2.eq_1
_private.VarPathCanonical.0.VarPathTrace.readExpr.match_2.eq_2
_private.VarPathCanonical.0.VarPathTrace.sequence._eq_1
_private.VarPathCanonical.0.VarPathTrace.sequence._eq_2
_private.VarPathCanonical.0.VarPathTrace.sequence.match_2.eq_1
_private.VarPathCanonical.0.VarPathTrace.sequence.match_2.eq_2
_private.VarPathKeyword.0.PegModelTest.class_lookahead.match_1.eq_1
_private.VarPathKeyword.0.PegModelTest.class_lookahead.match_1.eq_2
_private.VarPathLexical.0.Except.map.match_1.eq_1
_private.VarPathLexical.0.Except.map.match_1.eq_2
_private.VarPathLexical.0.List.isPrefixOf._eq_1
_private.VarPathLexical.0.List.isPrefixOf._eq_3
_private.VarPathLexical.0.List.isPrefixOf.match_1.eq_1
_private.VarPathLexical.0.List.isPrefixOf.match_1.eq_2
_private.VarPathLexical.0.List.isPrefixOf.match_1.eq_3
_private.VarPathLexical.0.PegModel.BoolPayload.supported.match_3.eq_1
_private.VarPathLexical.0.PegModel.BoolPayload.supported.match_3.eq_2
_private.VarPathLexical.0.PegModel.foldChoice.match_1.eq_1
_private.VarPathLexical.0.PegModel.foldChoice.match_1.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_1.eq_1
_private.VarPathLexical.0.PegModel.interpreterStep.match_1.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_2.eq_1
_private.VarPathLexical.0.PegModel.interpreterStep.match_2.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_2.eq_3
_private.VarPathLexical.0.PegModel.interpreterStep.match_3.eq_1
_private.VarPathLexical.0.PegModel.interpreterStep.match_3.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_3.eq_3
_private.VarPathLexical.0.PegModel.interpreterStep.match_4.eq_1
_private.VarPathLexical.0.PegModel.interpreterStep.match_4.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_5.eq_1
_private.VarPathLexical.0.PegModel.interpreterStep.match_5.eq_2
_private.VarPathLexical.0.PegModel.interpreterStep.match_6.eq_1
_private.VarPathLexical.0.PegModel.interpreterStep.match_6.eq_2
_private.VarPathLexical.0.PegModel.runSequence.match_1.eq_1
_private.VarPathLexical.0.PegModel.runSequence.match_1.eq_2
_private.VarPathLexical.0.PegModel.runSequence.match_1.eq_3
_private.VarPathLexical.0.PegModel.runSequence.match_2.eq_1
_private.VarPathLexical.0.PegModel.runSequence.match_2.eq_2
_private.VarPathLexical.0.PegModel.runSequence.match_3.eq_1
_private.VarPathLexical.0.PegModel.runSequence.match_3.eq_2
_private.VarPathLexical.0.PegModel.runSequence.match_3.eq_3
_private.VarPathLexical.0.PegModel.runSequence.match_4.eq_1
_private.VarPathLexical.0.PegModel.runSequence.match_4.eq_2
_private.VarPathTrace.0.List.foldlM._eq_1
_private.VarPathTrace.0.List.foldlM._eq_2
_private.VarPathTrace.0.List.foldlM.match_1.eq_1
_private.VarPathTrace.0.List.foldlM.match_1.eq_2
_private.VarPathTrace.0.PegModel.foldChoice.match_1.eq_1
_private.VarPathTrace.0.PegModel.foldChoice.match_1.eq_2
_private.VarPathTrace.0.UnboundSequenceTotal.follow._eq_1
_private.VarPathTrace.0.UnboundSequenceTotal.follow._eq_2
_private.VarPathTrace.0.UnboundSequenceTotal.follow.match_1.eq_1
_private.VarPathTrace.0.UnboundSequenceTotal.follow.match_1.eq_2
_private.VarPathTrace.0.UnboundSequenceTotal.follow.match_1.eq_3
_private.VarPathTrace.0.UnboundSequenceTotal.follow.match_2.eq_1
_private.VarPathTrace.0.UnboundSequenceTotal.follow.match_2.eq_2
_private.VarPathTrace.0.VarPathTrace.readExpr.match_2.eq_1
_private.VarPathTrace.0.VarPathTrace.readExpr.match_2.eq_2
_private.VarPathTrace.0.VarPathTrace.sequence._eq_1
_private.VarPathTrace.0.VarPathTrace.sequence._eq_2
_private.VarPathTrace.0.VarPathTrace.sequence.match_1.eq_1
_private.VarPathTrace.0.VarPathTrace.sequence.match_1.eq_2
_private.VarPathTrace.0.VarPathTrace.sequence.match_1.eq_3
_private.VarPathTrace.0.VarPathTrace.sequence.match_2.eq_1
_private.VarPathTrace.0.VarPathTrace.sequence.match_2.eq_2
```

検証で固定した入力の SHA-256 は次のとおりである。

| ソース | SHA-256 |
| --- | --- |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaEmpty.lean` | `02c4517aad004e6a281475902cdcf407a780426aa931e349db1f5c15017c24dd` |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaEmptyBoundary.lean` | `dd6a09961d5b40ef3764b83c736eb6228f894bc0b43db27151c9a36c8b4f6e88` |
| `experiments/parser-fmt-proof/grammar/VarPathCanonical.lean` | `a46ec486fa74efee36ad2062891d24ec6fe3a390b71f8065177ca6537810d569` |
| `experiments/parser-fmt-proof/grammar/VarPathCanonicalBoundary.lean` | `04a1295e38771c726a1b396d9d7b1ae2ca2d5dac35d321ba7d0fb5d3d8ea7a8f` |
| `experiments/parser-fmt-proof/grammar/VarPathKeyword.lean` | `22cdca390dd4de2cdacdb7788f5172eb6d5a75e830b8120cab81288585d14bec` |
| `experiments/parser-fmt-proof/grammar/VarPathKeywordBoundary.lean` | `0336c39db4f7b5b73e0baaae864865d8bd1c618609ef98868bc9f12fd22426c5` |
| `experiments/parser-fmt-proof/grammar/VarPathLexical.lean` | `8203dc7fcb7dea5ce610f2b00de04f6fcafd0292d0bb13a82427332d1ca0d14e` |
| `experiments/parser-fmt-proof/grammar/VarPathLexicalBoundary.lean` | `07314aef366b2842ce0cfe936dbaead93fda6ca88ead884ca3102fbc06664343` |
| `experiments/parser-fmt-proof/grammar/VarPathTrace.lean` | `1f199d63c09ba27bd7030c939135477f4685974286e3b7486f42c82f43b4f926` |
| `experiments/parser-fmt-proof/grammar/VarPathTraceBoundary.lean` | `92a4d1a10c31cefc8af5b7dc379fc426056d0b5e9024f37acc31eff0335d34e2` |
| `experiments/parser-fmt-proof/grammar/VarPathTraceModel.lean` | `8926a751226b52091276e73c8ed9e0f4f45b1af1a3c1e25f31a8f8e061acf3c1` |
| `experiments/parser-fmt-proof/grammar/var-path-cases.mjs` | `66f2acb4ac24cf2fcc915d60c3543d6d399f9ba786f80fdfb6e75d4cfb585432` |
| `experiments/parser-fmt-proof/grammar/verify-var-path.mjs` | `614fd9bbfe152d4c6646ea23db83101e18c5ffd8c7912241fb88299f19c3f1bd` |
| `experiments/parser-fmt-proof/arguments/ident-values.native-test.mjs` | `b55451b8134ff78cd8e4cdaad10f0dd49b3bc3255a6e1759d831525a1a86ae82` |
| `experiments/parser-fmt-proof/grammar/test.mjs` | `b18c068d26ccfa18800d0d698474acf38bfe1f7483e77664492187b9b84aa500` |
| `modules/golem-parser/grammar/Golem.hpeg` | `82c0987f5952d519c27cb137c5fe31c77b5c3d7db6c36cdae902a4b9cec7eefb` |
| `experiments/parser-fmt-proof/arguments/NativeExprIdent.hs` | `df3cf7f26de92895a644946c89094a0424aaf512d0691b2f44988133800e1202` |
