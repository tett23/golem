# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 引数の捕捉文字と残入力

この記録の再現手順と件数は checkpoint `60bf6ff8d86f622ea5802d7005b92dceb38cbb21` と統合版 `b60ed93a7df1730c929a318fb9a12087ec8a9a66` のものである。
後の [名前付き引数と位置引数の復元](0351-reader-prefix-lossless-proof-dependencies.md) では共有補題の import を加えたため、後の版で再現するときはその記録のビルド順と環境を使う。
以前の件数を後の版の依存取得結果として数えない。

## 対象と範囲

基準は `d6fbc27f1d1023d1defd25d74a45fd803ea3bc60` と、この変更である。
Lean 4.7.0 で、計算した引数の捕捉が成功した場合に、捕捉した文字と残入力から元の文字列を復元する。
[root ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品のパーサー、AST、公開 IR、SDK、通常 fmt と診断は変更していない。

[前段の CST 復元](0351-cst-prefix-lossless-proof-dependencies.md) は、実認識の残入力が suffix であることから、token、式の空白とコメント、変数の文字復元を接続した。
今回は、その suffix の定理を任意の引数付きの token の参照に使い、既存の `KeywordTrace.value` と `ArgumentTrace.read` の計算結果へ接続する。
文法の `Argument <- ArgValue` と ArgValue の選択肢は、従来どおり実際の `Generated.pegGrammar` から読む。
新しい手書きの代用規則を正解にはしない。

既存の計算定義は、証明から別のモジュールへ分けた。
`KeywordTraceModel` は既存の二つの型の別名と七つの定義を持ち、`ArgumentTraceModel` は既存の `read` を持つ。
元のモジュールはこれらを import し、既存の証明と後続の定義を保持する。
移した定義の本体と元の残部は、基準版の文字列とそれぞれ完全一致することを検査した。
`ArgumentTraceModel` の import だけは計算定義のモジュールへ替え、公開名と型は保つ。
この分離は、変更した計算定義に対し、古い証明の .olean を混ぜずに検査するためである。

`ArgumentLossless.read_lossless` は、任意の文法、fuel と入力の計算済みの結果を扱う。
成功した場合には、CST を文字列に戻した結果と残入力の連結が元の入力になる。
`read_lossless` の前提には、子の成功やこの連結の等値を置かない。
各 token の成功から suffix 性を導く。
列と選択肢の補題で使う子の契約は、その token の定理と値の定理から内部で与える。

この定理は部分正当性であり、全入力の受理や一般の消去一致ではない。
`Lossless` は失敗と結果なしでは `True` である。
既存の計算定義は非 token の捕捉で `unmodeled non-token capture` を返すため、式やインライン命令の成功した本体 CST 全体を、今回のモデルが捕捉するとは主張しない。
引用値と語の成功は、保持した既存の一般定理と有限の本体照合で別に確認する。
`I1_capture` は実文法の computed 成功から復元等式を取り出すものであり、成功を導く定理ではない。

全 CST のタグ、本体の全 AST、原稿位置、通常 fmt の一般往復と診断全体の保存は未完了である。
非 token をエラーにする既存の制限も、そのまま残る。
文法が許す式やインライン命令を、入力の定義から除いて全範囲を完了扱いすることはしない。

## 定理と公理

対象は `KeywordTraceModel`、`KeywordTrace`、`ArgumentTraceModel`、`ArgumentTrace` と `ArgumentLossless` の五モジュールである。
境界の八定理は検査するが、この環境の数には加えない。
公開 26 本、手書き private 5 本、生成 106 本の計 137 定理について、型、証明項、直接参照と公理を取得した。
この数は保持した既存の引用値、語、AST と診断の定理も含む。
今回の手書きの追加は五公開と三 private の八本であり、137 本をすべて新しい機能の証明とは数えない。

| 新しい定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `ArgumentLossless.leaf_lossless` | [7 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L7) | 任意の文法、名前、引数列と入力の token 参照について、計算済みの成功から文字復元を導く。 |
| `sequence_lossless` | [28 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L28) | 各子の部分正当性から参照の列の保存を導く private 補題。 |
| `choices_lossless` | [59 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L59) | 同じ契約から順序付き選択の保存を導く private 補題。 |
| `ArgumentLossless.finish_lossless` | [73 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L73) | 既に部分正当性を持つ子の結果は、分類どおりの wrap の後も元の文字を保つ。 |
| `body_lossless` | [92 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L92) | 読み出した実規則の各子の契約から、その body の計算結果の保存を導く private 補題。 |
| `ArgumentLossless.value_lossless` | [102 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L102) | 任意の文法、fuel と入力の ArgValue 計算結果について部分正当性を導く。 |
| `ArgumentLossless.read_lossless` | [109 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L109) | 任意の文法、fuel と入力の Argument 計算結果について部分正当性を導く。 |
| `ArgumentLossless.I1_capture` | [120 行](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L120) | 実文法で計算した成功から、捕捉文字と残入力の復元等式を得る。 |

新しい private 名の共通接頭辞は `_private.ArgumentLossless.0.ArgumentLossless.` である。
保持した手書きと生成の定理の完全名は、末尾の一覧と、以下の環境取得手順で調べる。
生成定理は定義の分岐、再帰、派生コンストラクターなどに由来し、独立した意味の機能を 106 個加えたものではない。

公理依存は、標準三公理 `propext`、`Classical.choice`、`Quot.sound` が 29 本、`propext` と `Quot.sound` が 2 本、`propext` だけが 6 本、公理なしが 100 本である。
新しい手書き八定理はいずれも標準三公理を使う。
`propext` は同値な命題の等値、`Classical.choice` は存在証明からの選択、`Quot.sound` は商の等値を与える標準公理である。
`sorry`、`admit`、`sorryAx` の使用と間接依存はない。

対象内には生成された実行用の unsafe axiom が四件ある。
次の関数はいずれも命題の公理ではなく、137 定理の論理依存には含まれない。
手書きの公理はない。

| 完全名 | 型の役割 |
| --- | --- |
| `List.filterMap._at.ArgumentTrace.arguments._spec_1` | CST 要素の列から引数の列を返す。 |
| `List.filterMap._at.KeywordTrace.wordTokens._spec_1` | CST 要素の列から語の文字列の列を返す。 |
| `List.mapTR.loop._at.KeywordTrace.quoteFlags._spec_1` | CST 要素の列と診断コード列の列から、診断コード列の列を返す。 |
| `List.filterMap._at.KeywordTrace.keywordQuoteCodes._spec_1` | 語の文字列の列から診断コードの列を返す。 |

定義は 258 件で、safe 73 件、unsafe 183 件、partial 2 件だった。
partial は実行用に生成された `KeywordTrace.sequence._unsafe_rec` と `KeywordTrace.choices._unsafe_rec` である。
実行用の生成定義と、論理の証明項の依存を区別する。
全 137 定理の型と証明項から、定義と opaque の本体、recursor の規則の右辺もたどった 2,366 定数で、unsafe 定義、partial 定義、unsafe axiom と見つからない参照はすべて 0 件だった。
取得できなかった型と証明項はない。
数値名の調査用の別名は不要だった。

```mermaid
flowchart LR
  P[propext] --> Three[三公理29本]
  C[Classical.choice] --> Three
  Q[Quot.sound] --> Three
  P --> Two[PQだけ2本]
  Q --> Two
  P --> OnlyP[Pだけ6本]
  None[公理なし100本]
  Runtime[実行用の関数公理4件は論理依存へ参照なし]
```

次の実線は型か elaboration 後の証明項の直接参照、破線は定義やほかの補題を経由する依存である。
標準の等式操作と生成定理の全体は省略する。

```mermaid
flowchart LR
  Suffix[SuffixSafety.I1_recognize_suffix] --> Leaf[leaf_lossless]
  Render[CstRender.render_wrap] --> Leaf
  Seq[sequence_lossless] --> Choice[choices_lossless]
  Choice --> Body[body_lossless]
  Finish[finish_lossless] --> Body
  Render --> Finish
  Body --> Value[value_lossless]
  Leaf --> Value
  Body --> Read[read_lossless]
  Leaf --> Read
  Value --> Read
  Read --> Capture[I1_capture]
```

## 回帰、変異と本体照合

新しい API を先に境界ファイルから呼び、実際に失敗させてから実装した。
実装後は、任意文法の部分正当性と実文法の成功の取り出しの一般二本、引用値、語、空の引用値、Unicode、fuel 不足と非 token の計六境界の八定理が成功した。
API が無いことの赤は、製品の不具合を示す赤とは区別する。

二つの意味の変異は、leaf の捕捉文字を逆順にすることと、Argument の捕捉した子を捨てることである。
どちらも変更した純粋な計算定義のモデル二つを fresh にコンパイルしてから、新しい一般証明と実行反対例が拒否した。
古い証明の失敗だけを新しい定理の拒否とは数えず、未知の import、名前、構文エラーや上限超過も意味の拒否には数えない。

定義の分離後も、既存の否定の検査を保つ。
KeywordTrace の十の証明変異と未対応値の実行対照一件、KwArg の三つの意味の変異と三つの実行反対例、Argument の三つの証明変異と三つの実行反対例は、局所ハーネスで従来どおり拒否した。
移した定義を変える対照は、同じ定義と元の証明を新しい場所で作り直してから検査する。
定義が見つからなくなったために変異を検査せず通過することはない。
既存の二つずつの KwArg と Argument の文法の変異とメタデータの対照も保持する。

共有八入力を、実際の Argument と ArgValue の両入口へ渡した。
モデルの成功十二件は、引用値、語、空の引用値、Unicode と残入力の非 BMP 文字、引用符のエスケープ、語の校正記号の六入力である。
各入口の CST の token 名と元の文字列の列、残入力と文字列復元が一致した。
語の校正記号は、この PEG 入口の捕捉の照合であり、原稿全体の診断の正しさを示したものではない。

残る四件は、式とインライン命令の二入力を両入口へ渡す対照である。
本体は四件とも成功するが、モデルは既存どおり非 token エラーを返す。
この四件を本体の拒否や成功の一致へ数えず、明示したモデルの制限の対照として別に数える。
既存の通常 AST と fmt のローカル観測器も保持し、今回その一般証明を完了したとは扱わない。

ローカルの新しい観測に CI の workflow や GHC 準備を加えていない。
既存 grammar ハーネスの中の証明と有限の PEG 対照、明示的なローカル runner で扱う通常 AST と fmt の観測を区別する。
全ローカルハーネスは実終了コード 0 で完了した。
認識モデルの文法規則は 151 件で取り込めない選択肢は 0 件、正例の検証モジュール 119 件、負の変異 383 件、メタデータだけの対照 16 件、本体パーサー 167 件が成功した。
この認識モデルの件数は、捕捉モデルの全域性や全 AST の保証の件数とは区別する。
ローカル観測器 104 件、引数 60 件と runner 4 件も失敗とスキップなしで完了し、検証前後で固定した十一入力の SHA-256 はすべて一致した。

## 再現手順

GHC 9.10.3 を PATH の先頭へ置く。
native parser のコンパイルに使う PATH の GHC と、PEG 実行ファイル自体のビルドに使った GHC は独立している。
peg-hs は `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` である。
以下の CLI と plan は、製品ソースが同じ main `365b43c4ab5e01c863916504f417b0e596a0b3c6` 用であり、読み取り専用で使う。
新しい標準の Cabal 環境を構築した結果とは区別する。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

依存調査では次の手順で全 73 モジュールを source から作り直し、対象五モジュールの環境を調べた。
既存の .olean を依存調査へ混ぜていない。
型、証明項、直接参照、公理、定義の安全性と論理依存の列挙を同じ環境から取得した。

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
task_proof=$(mktemp -d /private/tmp/golem-argument-lossless-doc-dependencies-XXXXXX)
trap 'rm -rf "$task_proof"' EXIT HUP INT TERM
node experiments/parser-fmt-proof/grammar/generate.mjs --fragment \
  modules/golem-parser/grammar/Golem.hpeg "$task_proof/Generated.lean"
for task_module in PegModel PegModelTest WordRoundTrip ArgumentsRoundTrip WordEof StringRoundTrip CstWrapperMetadata CstWrapper QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering TokenLowering KeywordTraceModel ArgumentMetadata ArgumentTraceModel KeywordTrace ArgumentTrace ArgumentEof CstRenderModel CstRender SuffixSafety CstTokenLossless ArgumentLossless ArgumentLosslessBoundary ArgumentTraceRegression PosArgMetadata PosArgTrace PosArgEof EofBoundary LineBoundaryTotal ExpressionIdentTotal ExprIdentTrace ExprIdentCapture ExprIdentCaptureBoundary ExpressionTriviaTraceModel ExpressionTriviaLossless ExpressionTriviaLosslessBoundary UnboundSequenceTotal CommentTotal ExpressionTriviaEmpty ExpressionTriviaTrace ExpressionTriviaTraceBoundary KeywordDiagnosticRegression KeywordTraceRegression KwArgMetadata KwArgTrace KwArgTraceRegression PosArgDelimitedMetadata PosArgBracketPrefix PosArgDelimited PosArgBracketBoundary PosArgDelimitedBoundary PosArgQuoted PosArgTraceRegression PosArgWord PosArgWordBoundary VarPathLexical VarPathTraceModel VarPathTrace VarPathKeyword VarPathCanonical VarPathCanonicalBoundary VarPathKeywordBoundary VarPathLexicalBoundary VarPathLossless VarPathLosslessBoundary VarPathRender VarPathRenderBoundary VarPathTraceBoundary; do
  cp "experiments/parser-fmt-proof/grammar/$task_module.lean" "$task_proof/"
done
cd "$task_proof"
export LEAN_PATH=$task_proof
for task_module in PegModel Generated PegModelTest WordRoundTrip ArgumentsRoundTrip WordEof StringRoundTrip CstWrapperMetadata CstWrapper QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering TokenLowering KeywordTraceModel ArgumentMetadata ArgumentTraceModel KeywordTrace ArgumentTrace ArgumentEof CstRenderModel CstRender SuffixSafety CstTokenLossless ArgumentLossless ArgumentLosslessBoundary ArgumentTraceRegression PosArgMetadata PosArgTrace PosArgEof EofBoundary LineBoundaryTotal ExpressionIdentTotal ExprIdentTrace ExprIdentCapture ExprIdentCaptureBoundary ExpressionTriviaTraceModel ExpressionTriviaLossless ExpressionTriviaLosslessBoundary UnboundSequenceTotal CommentTotal ExpressionTriviaEmpty ExpressionTriviaTrace ExpressionTriviaTraceBoundary KeywordDiagnosticRegression KeywordTraceRegression KwArgMetadata KwArgTrace KwArgTraceRegression PosArgDelimitedMetadata PosArgBracketPrefix PosArgDelimited PosArgBracketBoundary PosArgDelimitedBoundary PosArgQuoted PosArgTraceRegression PosArgWord PosArgWordBoundary VarPathLexical VarPathTraceModel VarPathTrace VarPathKeyword VarPathCanonical VarPathCanonicalBoundary VarPathKeywordBoundary VarPathLexicalBoundary VarPathLossless VarPathLosslessBoundary VarPathRender VarPathRenderBoundary VarPathTraceBoundary; do
  "$task_lean" -o "$task_module.olean" "$task_module.lean" > "$task_module.log" || { cat "$task_module.log"; exit 1; }
done
cat > Inspect.lean <<'LEAN'
import Lean
import ArgumentTrace
import ArgumentLossless
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let mut aliasIndex := 0
  for (name, info) in env.constants.toList do
    let some index := env.getModuleIdxFor? name | continue
    unless [`KeywordTraceModel, `KeywordTrace, `ArgumentTraceModel, `ArgumentTrace, `ArgumentLossless].contains env.allImportedModuleNames[index.toNat]! do continue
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
import ArgumentTrace
import ArgumentLossless
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let targets := env.constants.toList.filterMap fun (name, info) => do
    let index ← env.getModuleIdxFor? name
    if !([`KeywordTraceModel, `KeywordTrace, `ArgumentTraceModel, `ArgumentTrace, `ArgumentLossless].contains env.allImportedModuleNames[index.toNat]!) then none else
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
    | .recInfo value => refs := refs ++ (value.rules.map fun rule => rule.rhs.getUsedConstants.toList).join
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

## 手書きと生成の宣言一覧

公開名はモジュールの namespace を付ける。
private 名は `_private.<module>.0.<namespace>.<name>` である。
保持した KeywordTrace は引用値と語の捕捉、AST、消去、G01102 の契約を扱い、ArgumentTrace は位置引数の同じ契約を扱う。
各定理の前提と完全な命題は、リンク先と上の型取得手順で確認する。

| モジュール | 宣言と位置 | 種類 |
| --- | --- | --- |
| `KeywordTrace` | [`leaf_project`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L5) | 公開 |
| `KeywordTrace` | [`value_quoted`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L11) | 公開 |
| `KeywordTrace` | [`I1_quoted_keyword`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L31) | 公開 |
| `KeywordTrace` | [`project_erasure`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L80) | 公開 |
| `KeywordTrace` | [`I1_quoted_erasure`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L92) | 公開 |
| `KeywordTrace` | [`I1_quoted_ast`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L105) | 公開 |
| `KeywordTrace` | [`value_word`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L120) | 公開 |
| `KeywordTrace` | [`I1_word_keyword`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L167) | 公開 |
| `KeywordTrace` | [`I1_word_ast`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L213) | 公開 |
| `KeywordTrace` | [`value_word_recognizer`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L228) | 公開 |
| `KeywordTrace` | [`I1_word_erasure`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L265) | 公開 |
| `KeywordTrace` | [`word_quote_codes`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L326) | 公開 |
| `KeywordTrace` | [`string_quote_codes`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L332) | 公開 |
| `KeywordTrace` | [`I1_word_quote_codes`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L335) | 公開 |
| `KeywordTrace` | [`I1_quoted_quote_codes`](../../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L345) | 公開 |
| `ArgumentTrace` | [`I1_quoted_capture`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L18) | 公開 |
| `ArgumentTrace` | [`I1_word_capture`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L34) | 公開 |
| `ArgumentTrace` | [`I1_quoted_ast`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L52) | 公開 |
| `ArgumentTrace` | [`I1_word_ast`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L65) | 公開 |
| `ArgumentTrace` | [`argument_of_value`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L74) | private |
| `ArgumentTrace` | [`quoted_value_recognizer`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L83) | private |
| `ArgumentTrace` | [`I1_quoted_erasure`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L102) | 公開 |
| `ArgumentTrace` | [`I1_word_erasure`](../../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L113) | 公開 |
| `ArgumentLossless` | [`leaf_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L7) | 公開 |
| `ArgumentLossless` | [`sequence_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L28) | private |
| `ArgumentLossless` | [`choices_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L59) | private |
| `ArgumentLossless` | [`finish_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L73) | 公開 |
| `ArgumentLossless` | [`body_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L92) | private |
| `ArgumentLossless` | [`value_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L102) | 公開 |
| `ArgumentLossless` | [`read_lossless`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L109) | 公開 |
| `ArgumentLossless` | [`I1_capture`](../../experiments/parser-fmt-proof/grammar/ArgumentLossless.lean#L120) | 公開 |

次の 106 宣言は、定義の展開、再帰、コンストラクターの単射性などに由来し、手書きのソース位置は持たない。

```text
ArgumentTrace.Argument.positional.inj
ArgumentTrace.Argument.positional.injEq
ArgumentTrace.Argument.positional.sizeOf_spec
_private.ArgumentLossless.0.KeywordTrace.body.match_1.eq_1
_private.ArgumentLossless.0.KeywordTrace.body.match_1.eq_2
_private.ArgumentLossless.0.KeywordTrace.choices._eq_1
_private.ArgumentLossless.0.KeywordTrace.choices._eq_2
_private.ArgumentLossless.0.KeywordTrace.choices.match_1.eq_1
_private.ArgumentLossless.0.KeywordTrace.choices.match_1.eq_2
_private.ArgumentLossless.0.KeywordTrace.choices.match_2.eq_1
_private.ArgumentLossless.0.KeywordTrace.choices.match_2.eq_2
_private.ArgumentLossless.0.KeywordTrace.sequence._eq_1
_private.ArgumentLossless.0.KeywordTrace.sequence._eq_2
_private.ArgumentLossless.0.KeywordTrace.sequence._eq_3
_private.ArgumentLossless.0.KeywordTrace.sequence.match_1.eq_1
_private.ArgumentLossless.0.KeywordTrace.sequence.match_1.eq_2
_private.ArgumentLossless.0.KeywordTrace.sequence.match_1.eq_3
_private.ArgumentLossless.0.KeywordTrace.sequence.match_2.eq_1
_private.ArgumentLossless.0.KeywordTrace.sequence.match_2.eq_2
_private.ArgumentLossless.0.KeywordTrace.sequence.match_2.eq_3
_private.ArgumentTrace.0.Except.map.match_1.eq_1
_private.ArgumentTrace.0.Except.map.match_1.eq_2
_private.ArgumentTrace.0.KeywordTrace.choices._eq_1
_private.ArgumentTrace.0.KeywordTrace.choices._eq_2
_private.ArgumentTrace.0.KeywordTrace.choices.match_1.eq_1
_private.ArgumentTrace.0.KeywordTrace.choices.match_1.eq_2
_private.ArgumentTrace.0.KeywordTrace.choices.match_2.eq_1
_private.ArgumentTrace.0.KeywordTrace.choices.match_2.eq_2
_private.ArgumentTrace.0.KeywordTrace.sequence._eq_1
_private.ArgumentTrace.0.KeywordTrace.sequence._eq_2
_private.ArgumentTrace.0.KeywordTrace.sequence._eq_3
_private.ArgumentTrace.0.KeywordTrace.sequence.match_1.eq_1
_private.ArgumentTrace.0.KeywordTrace.sequence.match_1.eq_2
_private.ArgumentTrace.0.KeywordTrace.sequence.match_1.eq_3
_private.ArgumentTrace.0.KeywordTrace.sequence.match_2.eq_1
_private.ArgumentTrace.0.KeywordTrace.sequence.match_2.eq_2
_private.ArgumentTrace.0.KeywordTrace.sequence.match_2.eq_3
_private.ArgumentTrace.0.PegModel.BoolPayload.supported.match_3.eq_1
_private.ArgumentTrace.0.PegModel.BoolPayload.supported.match_3.eq_2
_private.ArgumentTrace.0.PegModel.foldChoice.match_1.eq_1
_private.ArgumentTrace.0.PegModel.foldChoice.match_1.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_1.eq_1
_private.ArgumentTrace.0.PegModel.interpreterStep.match_1.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_2.eq_1
_private.ArgumentTrace.0.PegModel.interpreterStep.match_2.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_2.eq_3
_private.ArgumentTrace.0.PegModel.interpreterStep.match_3.eq_1
_private.ArgumentTrace.0.PegModel.interpreterStep.match_3.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_3.eq_3
_private.ArgumentTrace.0.PegModel.interpreterStep.match_4.eq_1
_private.ArgumentTrace.0.PegModel.interpreterStep.match_4.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_5.eq_1
_private.ArgumentTrace.0.PegModel.interpreterStep.match_5.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_6.eq_1
_private.ArgumentTrace.0.PegModel.interpreterStep.match_6.eq_2
_private.ArgumentTrace.0.PegModel.interpreterStep.match_6.eq_3
_private.ArgumentTrace.0.PegModel.recognizeEnv._eq_1
_private.ArgumentTrace.0.PegModel.recognizeEnv._eq_2
_private.ArgumentTrace.0.PegModel.recognizeEnv._unfold
_private.ArgumentTrace.0.PegModel.recognizeEnv.match_1.eq_1
_private.ArgumentTrace.0.PegModel.recognizeEnv.match_1.eq_2
_private.ArgumentTrace.0.PegModel.runSequence.match_1.eq_1
_private.ArgumentTrace.0.PegModel.runSequence.match_1.eq_2
_private.ArgumentTrace.0.PegModel.runSequence.match_1.eq_3
_private.ArgumentTrace.0.PegModel.runSequence.match_2.eq_1
_private.ArgumentTrace.0.PegModel.runSequence.match_2.eq_2
_private.ArgumentTrace.0.PegModel.runSequence.match_3.eq_1
_private.ArgumentTrace.0.PegModel.runSequence.match_3.eq_2
_private.ArgumentTrace.0.PegModel.runSequence.match_3.eq_3
_private.ArgumentTrace.0.PegModel.runSequence.match_4.eq_1
_private.ArgumentTrace.0.PegModel.runSequence.match_4.eq_2
_private.KeywordTrace.0.CstWrapper.project.match_1.eq_1
_private.KeywordTrace.0.CstWrapper.project.match_1.eq_2
_private.KeywordTrace.0.CstWrapper.project.match_1.eq_3
_private.KeywordTrace.0.KeywordTrace.choices._eq_1
_private.KeywordTrace.0.KeywordTrace.choices._eq_2
_private.KeywordTrace.0.KeywordTrace.choices.match_1.eq_1
_private.KeywordTrace.0.KeywordTrace.choices.match_1.eq_2
_private.KeywordTrace.0.KeywordTrace.choices.match_2.eq_1
_private.KeywordTrace.0.KeywordTrace.choices.match_2.eq_2
_private.KeywordTrace.0.KeywordTrace.leaf.match_1.eq_1
_private.KeywordTrace.0.KeywordTrace.leaf.match_1.eq_2
_private.KeywordTrace.0.KeywordTrace.leaf.match_1.eq_3
_private.KeywordTrace.0.KeywordTrace.quoteFlags.match_1.eq_1
_private.KeywordTrace.0.KeywordTrace.quoteFlags.match_1.eq_2
_private.KeywordTrace.0.KeywordTrace.sequence._eq_1
_private.KeywordTrace.0.KeywordTrace.sequence._eq_2
_private.KeywordTrace.0.KeywordTrace.sequence._eq_3
_private.KeywordTrace.0.KeywordTrace.sequence.match_1.eq_1
_private.KeywordTrace.0.KeywordTrace.sequence.match_1.eq_2
_private.KeywordTrace.0.KeywordTrace.sequence.match_1.eq_3
_private.KeywordTrace.0.KeywordTrace.sequence.match_2.eq_1
_private.KeywordTrace.0.KeywordTrace.sequence.match_2.eq_2
_private.KeywordTrace.0.KeywordTrace.sequence.match_2.eq_3
_private.KeywordTrace.0.List.drop._eq_1
_private.KeywordTrace.0.List.drop._eq_2
_private.KeywordTrace.0.List.drop._eq_3
_private.KeywordTrace.0.List.drop.match_1.eq_1
_private.KeywordTrace.0.List.drop.match_1.eq_2
_private.KeywordTrace.0.List.drop.match_1.eq_3
_private.KeywordTrace.0.List.filterMap._eq_1
_private.KeywordTrace.0.List.filterMap._eq_2
_private.KeywordTrace.0.List.isEmpty.match_1.eq_1
_private.KeywordTrace.0.List.isEmpty.match_1.eq_2
_private.KeywordTrace.0.TokenLowering.arguments.match_1.eq_1
_private.KeywordTrace.0.TokenLowering.arguments.match_1.eq_2
```

## 全体検証の入力の版

全ローカルハーネスを始める前に、変更した次の十一入力を固定した。
README と研究文書のほかは変更していない。

| ファイル | SHA-256 |
| --- | --- |
| `experiments/parser-fmt-proof/grammar/ArgumentLossless.lean` | `3e3d380bc0bc618f8808615fb8f203672b9629ff209fdd6a5c383215db4d828e` |
| `experiments/parser-fmt-proof/grammar/ArgumentLosslessBoundary.lean` | `e9e79b8abac0b7b1fc409ad0a52ee6630370582cf6bf9da9b328c4b1ef292733` |
| `experiments/parser-fmt-proof/grammar/ArgumentTraceModel.lean` | `a16d45d5560d4ef928844a3bec7eb14a04e96f040c91add59ecbb091cbc161d0` |
| `experiments/parser-fmt-proof/grammar/KeywordTraceModel.lean` | `5042628d524e7005a1f60c4363d6e27b47366bcd0f58c3263fd36ffce207af57` |
| `experiments/parser-fmt-proof/grammar/argument-lossless-cases.mjs` | `d7489d3fad4922b993a378dc0d5511794d68f4ae16a386a2d66d16789781a7ab` |
| `experiments/parser-fmt-proof/grammar/verify-argument-lossless.mjs` | `71ee0a34c35d2b757d44eb5945537b132033e959d53d54f425dd7b84a425d778` |
| `experiments/parser-fmt-proof/grammar/ArgumentTrace.lean` | `66a97526d86c414c79a8d06146f72eaa9119941f372e4b36ef3897d7735ad373` |
| `experiments/parser-fmt-proof/grammar/KeywordTrace.lean` | `fa349e4cd67d8b1b6ab886490b1bc0130b426180a7ca05c0feb394b5a7d36b16` |
| `experiments/parser-fmt-proof/grammar/test.mjs` | `4221bd5fead8409e0113371cea3b34e2f81c3c36bca83b4c047c4a415283a611` |
| `experiments/parser-fmt-proof/grammar/verify-argument.mjs` | `f74590c57ffb4fdd415f69373cf13236e88c67306c52697a1c6fa9209d752de6` |
| `experiments/parser-fmt-proof/grammar/verify-trace.mjs` | `b0d731c4a35f9c76da02ab10e678b36292739bdf77d3cc021838a4fd33eddb24` |
