# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): CST の文字列復元と残入力

この文書は checkpoint `cb7d7ebf1046aae23a725e92ac69a1581e7f3700` と、その tree を保つ `d6fbc27f1d1023d1defd25d74a45fd803ea3bc60` の記録である。
後の [引数の文字復元](0351-argument-prefix-lossless-proof-dependencies.md) では計算定義を証明から分けた。
以下の数値と再現手順は、この文書の checkpoint に対するものである。

## 対象と範囲

基準は `12cdbea749d78b5bd312fe3755f9c5b7c97aefaa` と、この変更である。
Lean 4.7.0 で、成功した捕捉結果を文字列へ戻し、残入力と連結すると元の入力になることを調べる。
[root ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品のパーサー、公開 IR と通常の整形処理は変更していない。

CST は、名前と文字列を持つ token と、名前と子の列を持つ node からなる木である。
`CstRenderModel.lean` は token の文字を返し、node の子を順に連結する。
本体の [CST.hs](../../modules/golem-parser/src/Golem/Parser/CST.hs#L152) の `render` も、葉のトークンの文字列を順に連結する。
今回の一般定理はこのモデルの文字列復元を扱い、木の全タグや本体の Haskell AST と同型であることまでは示さない。

[前段の変数パス](0351-var-path-capture-proof-dependencies.md) は、捕捉から名前の列を取り出すことと、捕捉だけを消した認識結果の一致を示した。
しかし、そのモデルでは式中の空白とコメントを読む `ES` の子を捨てていた。
今回は実際の `ES` と `ExprComment` の規則から空白、通常コメント、校正コメントのトークンを順に捕捉する。
`VarPathTraceModel` の `ES` 参照をこの捕捉へ接続し、既存の消去、予約語除外、名前列と fuel の公開契約を保つ。

最初の一般結果は、任意の文法、環境、式、入力と fuel について、成功した実認識の残入力が元の入力の suffix であることである。
ここで suffix は、ある文字列を前に連結すると元の入力になる末尾の列を指す。
`SuffixSafety.recognize_safe` は全式の fuel 帰納で子の性質を導き、子の成功や目的の復元等式を公開前提へ置かない。
トークンの射影は、この suffix 性と実際の捕捉文字数から元の文字を復元する。

次に、`ES` と `VarExpr` の計算済みの捕捉結果について、全入力と全 fuel の文字列保存を示す。
結果が成功したとき、捕捉の文字列と残入力の連結は元の入力に一致する。
失敗や結果なしでは `Lossless` は `True` であり、この部分正当性だけで全入力の成功は主張しない。
これを、全入力の消去と実認識の一致、および許可文字からなる名前列の捕捉成功を導く既存の `VarPathCanonical.I1_capture` と組み合わせる。
成功する名前列の定理は `input.length + 25 + extra` の fuel を保つ。
一般の `VarExpr` の成功結果の保存には、名前の字句条件や空白の除外を追加しない。

`VarPathRender` は、許可された最初の名前と任意長の後続名から、ドットで区切った元の綴りを返す三つの定理を加える。
この名前列の十分条件と、空白やコメントを含む任意の成功結果の保存は別の命題である。
全 Haskell AST、原稿位置、全 CST のタグ、通常 fmt の一般往復、診断全体と評価結果の保存は未完了である。

## 定理と公理

調査対象は次の十二モジュールである。
境界ファイルは実行するが、この環境の定理数には含めない。
公開 35 本、手書き private 41 本、生成 198 本の計 274 定理の型、証明項、直接参照と公理を取得した。
この数には前段から変更せず残した補題と、新しい定義の展開により生成された補題も含む。
今回追加した公開結果だけを 274 本と数えるものではない。

| モジュール | 主な前提と結論 |
| --- | --- |
| `SuffixSafety` | 任意文法と fuel の実認識から残入力の suffix 性を導く。連結、選択、左再帰の補助結果を含む。 |
| `CstRenderModel`、`CstRender` | 任意の token、node と森林の連結を文字列へ戻し、実際の wrap の分類から文字列保存を導く。 |
| `ExpressionTriviaTraceModel`、`ExpressionTriviaTrace` | 実規則の ES 捕捉を計算し、全入力の消去一致と、空の捕捉を字句条件から導く。 |
| `CstTokenLossless` | token で inline でない分類条件と実認識から、捕捉文字と残入力の連結を導く。 |
| `ExpressionTriviaLossless` | 実 ES と ExprComment の対応形を内部で確認し、全入力の捕捉結果について部分正当性を導く。 |
| `VarPathTraceModel`、`VarPathTrace` | ES の子を残す変数捕捉を計算し、全入力と fuel の消去一致を示す。 |
| `VarPathCanonical` | 名前の字句条件と予約語除外から、同じ fuel の名前列の成功と抽出を導く。 |
| `VarPathLossless` | 実 VarExpr の対応形を内部で示し、成功した捕捉から元の入力の文字を復元する。 |
| `VarPathRender` | 許可された名前列の実捕捉を、ドット付きの綴りと残入力へ接続する。 |

公理依存は、標準三公理 `propext`、`Classical.choice`、`Quot.sound` が 63 本、`propext` だけが 36 本、`Quot.sound` だけが 2 本、公理なしが 173 本である。
`propext` は同値な命題の等値、`Classical.choice` は存在証明からの選択、`Quot.sound` は商の等値を与える標準公理である。
`sorry`、`admit`、`sorryAx` の使用と間接依存はない。

対象モジュールには、生成された実行用の unsafe axiom が一件ある。
完全名は `List.mapTR.loop._at.VarPathTrace.names._spec_1` で、型は CST 要素の列と名前列を受け取って名前列を返す関数である。
命題の公理ではなく、274 定理の論理依存からは参照されない。
定義は 441 件で、safe 129 件、unsafe 305 件、partial 7 件だった。
実行用の生成定義と、証明項が依存する定義は区別する。
全 274 定理の型と証明項から定義と opaque の本体も再帰的にたどった 2,443 定数では、unsafe 定義、partial 定義、unsafe axiom と不明な参照はすべて 0 件だった。

数値名の生成補助定理 8 本は、元の型と universe を持つ調査用の別名から `#print axioms` を実行した。
別名の証明項は元の定数だけを参照し、調査対象の定理数には加えない。
直接参照と論理依存は元の定数から取得した。
取得できなかった型や証明項はない。

```mermaid
flowchart LR
  P[propext] --> Three[三公理63本]
  C[Classical.choice] --> Three
  Q[Quot.sound] --> Three
  P --> OnlyP[propextだけ36本]
  Q --> OnlyQ[Quot.soundだけ2本]
  None[公理なし173本]
  Runtime[生成実行用unsafe axiom1件は論理依存へ参照なし]
```

次の図は依存先から利用側へ向ける。
破線は補助定理や定義を経由する依存であり、標準の等式操作と生成補題の全体は省略する。

```mermaid
flowchart LR
  Suffix[SuffixSafetyの認識suffix性] -.-> Token[CstTokenLossless]
  Render[CstRenderの連結とwrap] -.-> Token
  Token -.-> ES[ExpressionTriviaLossless]
  ES -.-> Var[VarPathLossless]
  Token -.-> Var
  ESModel[実ES捕捉モデル] -.-> Erase[ESとVarPathの消去一致]
  Empty[ESの空捕捉] -.-> Canonical[VarPathCanonicalの成功と名前]
  Canonical --> Path[VarPathRender]
  Render -.-> Path
```

## 回帰、変異と本体照合

存在しない復元 API を先に境界から呼び、失敗を確認してから実装した。
既存の VarPath モデルが ES の子を落とす対照も、捕捉文字の検査で先に失敗させた。
これらは証明機能が未実装であることの赤であり、製品に同じ不具合があるという主張ではない。

六つの意味の変異を新しいハーネスへ接続した。
各変異は変更したモデルを先にコンパイルし、そのモデルに対して証明と実行反対例が拒否されることを調べる。
構文エラー、未知の import、未知の名前や上限超過は意味の拒否として数えない。

| 変異 | 拒否する観測 |
| --- | --- |
| literal の残入力を元入力の逆順にする | 独立した PegModel と SuffixSafety の一般証明、および ab の残入力。 |
| token の文字を捨てる | CstRender の一般証明と文字列復元。 |
| token の文字を逆順にする | 同じ一般証明と文字列復元。 |
| node の子を捨てる | 同じ一般証明と文字列復元。 |
| ES の捕捉の連結順を逆にする | ES の消去一致は通るが、文字列保存の一般証明とコメント二個の復元が拒否する。 |
| VarExpr の ES を空の子だけの旧射影へ戻す | 名前と消去の有限 35 対照は通るが、新しい文字列保存の一般証明と復元例が拒否する。 |

最後の変異について、旧消去証明のスクリプト全体が変更モデルでも通るとは主張しない。
古い ES 呼び出しへの変更は、消去命題そのものとは別に、証明中の定義展開を変える。
新しい VarPathLossless は不要な VarPathTrace の証明ライブラリを import せず、モデルから必要な部分だけを参照する。
有限の弱い観測が保たれても文字列保存が必要なことを、35 対照と新しい一般証明の拒否で区別する。

共有 34 入力は、変数パス 28 例と ES 六例である。
空白、通常コメント、校正コメント、隣接コメントと Unicode を含め、モデルの token 名と元の文字列の列を、本体 PEG 入口の CST 出力と比較する。
モデル側では復元した文字と残入力の一致も検査する。
この有限照合は全 CST の一般同型を証明するものではない。

既存の九ファイルのローカル観測器では、識別子十例と変数パス十例に本体の `CST.render` の出力を追加した。
観測結果に新しい欄を要求するテストを先に失敗させてから、観測器を更新した。
正常な二十例と校正コメントの拒否二例の計 22 試験が成功した。
不正な校正コメントは本体の `G01101` と通常 fmt の拒否を保つ。
故意に成功を返す偽 CLI を渡す負の対照では拒否試験が失敗し、原入力、実入力、実出力、失敗と再現コマンドの五記録が保存された。
偽 CLI の失敗を製品の不具合とは数えない。

新しい Haskell 観測器は既存の `*.native-test.mjs` の範囲であり、明示したローカル runner が実行する。
既存の CI 用 `*.test.mjs`、workflow、GHC 準備、予算は変更しない。
CI の既存 grammar ハーネスと、ローカルだけで実行する通常 AST と fmt の観測を混同しない。
全ローカルハーネスは実終了コード 0 で完了した。
文法規則は 151 件で未対応の選択肢は 0 件、正例の証明モジュール 115 件、負の変異 381 件、メタデータだけの対照 16 件、本体パーサー 167 件が成功した。
ローカル観測器 104 件、引数の 60 件、runner の 4 件も、失敗とスキップなしで完了した。
検証前後で固定した 24 入力の SHA-256 はすべて一致した。

## 再現手順

GHC 9.10.3 を PATH で固定する。
PEG 本体のビルドに使った GHC と、native parser をコンパイルする PATH 上の GHC は独立している。
peg-hs の pin は `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` で、以下の本体 CLI と plan は製品ソースが同じ main `365b43c4ab5e01c863916504f417b0e596a0b3c6` 用である。
plan と package DB は読み取り専用で、新しい Cabal 環境を構築した結果とは区別する。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

依存調査は既存の .olean を再利用せず、文法から Generated を作り直して行う。
以下は実行した環境取得手順である。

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
task_proof=$(mktemp -d /private/tmp/golem-cst-lossless-doc-dependencies-XXXXXX)
trap 'rm -rf "$task_proof"' EXIT HUP INT TERM
node experiments/parser-fmt-proof/grammar/generate.mjs --fragment \
  modules/golem-parser/grammar/Golem.hpeg "$task_proof/Generated.lean"
for task_module in PegModel PegModelTest LineBoundaryTotal ExpressionIdentTotal WordRoundTrip StringRoundTrip ArgumentsRoundTrip QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering CstWrapperMetadata CstWrapper TokenLowering KeywordTrace ExprIdentTrace ExprIdentCapture UnboundSequenceTotal CommentTotal ExpressionTriviaEmpty SuffixSafety CstRenderModel CstRender ExpressionTriviaTraceModel ExpressionTriviaTrace CstTokenLossless ExpressionTriviaLossless VarPathTraceModel VarPathTrace VarPathKeyword VarPathLexical VarPathCanonical VarPathLossless VarPathRender; do
  cp "experiments/parser-fmt-proof/grammar/$task_module.lean" "$task_proof/"
done
cd "$task_proof"
export LEAN_PATH=$task_proof
for task_module in PegModel Generated PegModelTest LineBoundaryTotal ExpressionIdentTotal WordRoundTrip StringRoundTrip ArgumentsRoundTrip QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering CstWrapperMetadata CstWrapper TokenLowering KeywordTrace ExprIdentTrace ExprIdentCapture UnboundSequenceTotal CommentTotal ExpressionTriviaEmpty SuffixSafety CstRenderModel CstRender ExpressionTriviaTraceModel ExpressionTriviaTrace CstTokenLossless ExpressionTriviaLossless VarPathTraceModel VarPathTrace VarPathKeyword VarPathLexical VarPathCanonical VarPathLossless VarPathRender; do
  "$task_lean" -o "$task_module.olean" "$task_module.lean" > "$task_module.log" || { cat "$task_module.log"; exit 1; }
done
cat > Inspect.lean <<'LEAN'
import Lean
import VarPathRender
import VarPathLossless
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let mut aliasIndex := 0
  for (name, info) in env.constants.toList do
    let some index := env.getModuleIdxFor? name | continue
    unless [`SuffixSafety, `CstRenderModel, `CstRender, `ExpressionTriviaTraceModel, `ExpressionTriviaTrace, `CstTokenLossless, `ExpressionTriviaLossless, `VarPathTraceModel, `VarPathTrace, `VarPathCanonical, `VarPathLossless, `VarPathRender].contains env.allImportedModuleNames[index.toNat]! do continue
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
import VarPathRender
import VarPathLossless
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let targets := env.constants.toList.filterMap fun (name, info) => do
    let index ← env.getModuleIdxFor? name
    if !([`SuffixSafety, `CstRenderModel, `CstRender, `ExpressionTriviaTraceModel, `ExpressionTriviaTrace, `CstTokenLossless, `ExpressionTriviaLossless, `VarPathTraceModel, `VarPathTrace, `VarPathCanonical, `VarPathLossless, `VarPathRender].contains env.allImportedModuleNames[index.toNat]!) then none else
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

## 手書きの定理一覧

公開名は各モジュールの namespace を付ける。
private 名は `_private.<module>.0.<namespace>.<name>` である。
`ExpressionTriviaTrace.Empty` の補助宣言には `Empty` も含む。
各補題の引数と完全な命題は、リンク先の宣言と上の型取得手順で確認する。

| モジュール | 宣言と位置 | 種類 |
| --- | --- | --- |
| `SuffixSafety` | [`suffix_refl`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L13) | 公開 |
| `SuffixSafety` | [`suffix_trans`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L14) | 公開 |
| `SuffixSafety` | [`safe_trans`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L20) | 公開 |
| `SuffixSafety` | [`foldlM_safe`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L32) | 公開 |
| `SuffixSafety` | [`sequence_safe`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L69) | 公開 |
| `SuffixSafety` | [`safe_lift`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L108) | 公開 |
| `SuffixSafety` | [`choices_safe`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L114) | 公開 |
| `SuffixSafety` | [`grow_step_safe`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L125) | 公開 |
| `SuffixSafety` | [`grow_safe`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L149) | 公開 |
| `SuffixSafety` | [`recognize_safe`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L163) | 公開 |
| `SuffixSafety` | [`I1_recognize_suffix`](../../experiments/parser-fmt-proof/grammar/SuffixSafety.lean#L317) | 公開 |
| `CstRender` | [`token`](../../experiments/parser-fmt-proof/grammar/CstRender.lean#L6) | 公開 |
| `CstRender` | [`node`](../../experiments/parser-fmt-proof/grammar/CstRender.lean#L8) | 公開 |
| `CstRender` | [`render_append`](../../experiments/parser-fmt-proof/grammar/CstRender.lean#L10) | 公開 |
| `CstRender` | [`render_wrap`](../../experiments/parser-fmt-proof/grammar/CstRender.lean#L14) | 公開 |
| `ExpressionTriviaTrace` | [`append_erasure`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L8) | private |
| `ExpressionTriviaTrace` | [`sequence_erasure`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L14) | private |
| `ExpressionTriviaTrace` | [`choices_erasure`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L34) | private |
| `ExpressionTriviaTrace` | [`fold_congr`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L61) | private |
| `ExpressionTriviaTrace` | [`unbound`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L81) | private |
| `ExpressionTriviaTrace` | [`es_supported`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L85) | private |
| `ExpressionTriviaTrace` | [`comment_supported`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L105) | private |
| `ExpressionTriviaTrace` | [`finish_erasure`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L114) | private |
| `ExpressionTriviaTrace` | [`readExpr_erasure`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L120) | 公開 |
| `ExpressionTriviaTrace` | [`I1_erasure`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L184) | 公開 |
| `ExpressionTriviaTrace` | [`prefixes`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L191) | private |
| `ExpressionTriviaTrace` | [`comments`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L203) | private |
| `ExpressionTriviaTrace` | [`whitespace`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L210) | private |
| `ExpressionTriviaTrace` | [`optional_whitespace`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L217) | private |
| `ExpressionTriviaTrace` | [`expression_comment`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L226) | private |
| `ExpressionTriviaTrace` | [`optional_capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L237) | private |
| `ExpressionTriviaTrace` | [`comment_capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L252) | private |
| `ExpressionTriviaTrace` | [`item_capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L263) | private |
| `ExpressionTriviaTrace` | [`star_capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L274) | private |
| `ExpressionTriviaTrace` | [`capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L285) | 公開 |
| `ExpressionTriviaTrace` | [`empty_capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean#L300) | 公開 |
| `CstTokenLossless` | [`project_lossless`](../../experiments/parser-fmt-proof/grammar/CstTokenLossless.lean#L14) | 公開 |
| `CstTokenLossless` | [`I1_token`](../../experiments/parser-fmt-proof/grammar/CstTokenLossless.lean#L30) | 公開 |
| `ExpressionTriviaLossless` | [`append_lossless`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L7) | private |
| `ExpressionTriviaLossless` | [`sequence_lossless`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L20) | private |
| `ExpressionTriviaLossless` | [`choices_lossless`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L39) | private |
| `ExpressionTriviaLossless` | [`finish_lossless`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L60) | private |
| `ExpressionTriviaLossless` | [`es_supported`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L73) | private |
| `ExpressionTriviaLossless` | [`comment_supported`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L93) | private |
| `ExpressionTriviaLossless` | [`readExpr_lossless`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L102) | 公開 |
| `ExpressionTriviaLossless` | [`capture_lossless`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L149) | 公開 |
| `ExpressionTriviaLossless` | [`I1_capture`](../../experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean#L152) | 公開 |
| `VarPathTrace` | [`append_erasure`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L8) | private |
| `VarPathTrace` | [`sequence_erasure`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L14) | private |
| `VarPathTrace` | [`choices_erasure`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L34) | private |
| `VarPathTrace` | [`fold_congr`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L61) | private |
| `VarPathTrace` | [`unbound`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L81) | private |
| `VarPathTrace` | [`readExpr_erasure`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L85) | 公開 |
| `VarPathTrace` | [`actual_supported`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L142) | private |
| `VarPathTrace` | [`I1_erasure`](../../experiments/parser-fmt-proof/grammar/VarPathTrace.lean#L162) | 公開 |
| `VarPathCanonical` | [`es_at`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L13) | private |
| `VarPathCanonical` | [`name_at`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L23) | private |
| `VarPathCanonical` | [`dot_at`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L35) | private |
| `VarPathCanonical` | [`dot_miss`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L44) | private |
| `VarPathCanonical` | [`segment_hit`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L62) | private |
| `VarPathCanonical` | [`segment_miss`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L83) | private |
| `VarPathCanonical` | [`tail_capture`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L91) | 公開 |
| `VarPathCanonical` | [`I1_capture`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L144) | 公開 |
| `VarPathCanonical` | [`lower_fields`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L175) | private |
| `VarPathCanonical` | [`I1_names`](../../experiments/parser-fmt-proof/grammar/VarPathCanonical.lean#L183) | 公開 |
| `VarPathLossless` | [`append_lossless`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L7) | private |
| `VarPathLossless` | [`sequence_lossless`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L20) | private |
| `VarPathLossless` | [`choices_lossless`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L39) | private |
| `VarPathLossless` | [`actual_supported`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L60) | private |
| `VarPathLossless` | [`readExpr_lossless`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L80) | 公開 |
| `VarPathLossless` | [`finish_lossless`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L136) | private |
| `VarPathLossless` | [`capture_lossless`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L148) | 公開 |
| `VarPathLossless` | [`I1_capture`](../../experiments/parser-fmt-proof/grammar/VarPathLossless.lean#L153) | 公開 |
| `VarPathRender` | [`render_tail`](../../experiments/parser-fmt-proof/grammar/VarPathRender.lean#L7) | 公開 |
| `VarPathRender` | [`rendered_capture`](../../experiments/parser-fmt-proof/grammar/VarPathRender.lean#L13) | 公開 |
| `VarPathRender` | [`reconstructed_input`](../../experiments/parser-fmt-proof/grammar/VarPathRender.lean#L21) | 公開 |

## 生成定理の一覧

次の 198 宣言には手書きのソース位置がない。
定義の分岐の式、再帰の式、停止性と elaboration の補助定理であり、独立したパーサーの機能を 198 個証明した数ではない。

```text
CstRender.renderElement._mutual.proof_1
CstRender.renderElement._mutual.proof_2
CstRender.renderElement._mutual.proof_3
CstRender.renderElement._mutual.proof_4
ExpressionTriviaLossless._auxLemma.1
ExpressionTriviaLossless._auxLemma.2
ExpressionTriviaTrace.Supported.brecOn
ExpressionTriviaTrace._auxLemma.1
ExpressionTriviaTrace._auxLemma.2
VarPathLossless._auxLemma.1
VarPathLossless._auxLemma.2
VarPathTrace.Supported.brecOn
VarPathTrace._auxLemma.1
VarPathTrace._auxLemma.2
_private.CstRender.0.CstRender.render._eq_1
_private.CstRender.0.CstRender.render._eq_2
_private.CstRender.0.CstRender.render.match_1.eq_1
_private.CstRender.0.CstRender.render.match_1.eq_2
_private.CstRender.0.CstRender.renderElement._eq_1
_private.CstRender.0.CstRender.renderElement._eq_2
_private.CstRender.0.CstRender.renderElement.match_1.eq_1
_private.CstRender.0.CstRender.renderElement.match_1.eq_2
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr._eq_1
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr._eq_2
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr.match_1.eq_1
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr.match_1.eq_2
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr.match_1.eq_3
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr.match_3.eq_1
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.readExpr.match_3.eq_2
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence._eq_1
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence._eq_2
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence.match_1.eq_1
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence.match_1.eq_2
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence.match_1.eq_3
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence.match_2.eq_1
_private.ExpressionTriviaLossless.0.ExpressionTriviaTrace.sequence.match_2.eq_2
_private.ExpressionTriviaLossless.0.List.foldlM._eq_1
_private.ExpressionTriviaLossless.0.List.foldlM._eq_2
_private.ExpressionTriviaLossless.0.List.foldlM.match_1.eq_1
_private.ExpressionTriviaLossless.0.List.foldlM.match_1.eq_2
_private.ExpressionTriviaLossless.0.PegModel.foldChoice.match_1.eq_1
_private.ExpressionTriviaLossless.0.PegModel.foldChoice.match_1.eq_2
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr._eq_1
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr._eq_2
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr.match_1.eq_1
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr.match_1.eq_2
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr.match_1.eq_3
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr.match_3.eq_1
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.readExpr.match_3.eq_2
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence._eq_1
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence._eq_2
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence.match_1.eq_1
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence.match_1.eq_2
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence.match_1.eq_3
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence.match_2.eq_1
_private.ExpressionTriviaTrace.0.ExpressionTriviaTrace.sequence.match_2.eq_2
_private.ExpressionTriviaTrace.0.List.foldlM._eq_1
_private.ExpressionTriviaTrace.0.List.foldlM._eq_2
_private.ExpressionTriviaTrace.0.List.foldlM.match_1.eq_1
_private.ExpressionTriviaTrace.0.List.foldlM.match_1.eq_2
_private.ExpressionTriviaTrace.0.List.isPrefixOf._eq_1
_private.ExpressionTriviaTrace.0.List.isPrefixOf._eq_2
_private.ExpressionTriviaTrace.0.List.isPrefixOf._eq_3
_private.ExpressionTriviaTrace.0.List.isPrefixOf.match_1.eq_1
_private.ExpressionTriviaTrace.0.List.isPrefixOf.match_1.eq_2
_private.ExpressionTriviaTrace.0.List.isPrefixOf.match_1.eq_3
_private.ExpressionTriviaTrace.0.PegModel.foldChoice.match_1.eq_1
_private.ExpressionTriviaTrace.0.PegModel.foldChoice.match_1.eq_2
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow._eq_1
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow._eq_2
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow.match_1.eq_1
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow.match_1.eq_2
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow.match_1.eq_3
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow.match_2.eq_1
_private.ExpressionTriviaTrace.0.UnboundSequenceTotal.follow.match_2.eq_2
_private.SuffixSafety.0.List.foldlM._eq_1
_private.SuffixSafety.0.List.foldlM._eq_2
_private.SuffixSafety.0.List.foldlM.match_1.eq_1
_private.SuffixSafety.0.List.foldlM.match_1.eq_2
_private.SuffixSafety.0.PegModel.growLeftStep.match_1.eq_1
_private.SuffixSafety.0.PegModel.growLeftStep.match_1.eq_2
_private.SuffixSafety.0.PegModel.growLeftStep.match_1.eq_3
_private.SuffixSafety.0.PegModel.growLeftStep.match_1.eq_4
_private.SuffixSafety.0.PegModel.runSequence.match_3.eq_1
_private.SuffixSafety.0.PegModel.runSequence.match_3.eq_2
_private.SuffixSafety.0.PegModel.runSequence.match_3.eq_3
_private.SuffixSafety.0.SuffixSafety.Safe.match_1.eq_1
_private.SuffixSafety.0.SuffixSafety.Safe.match_1.eq_2
_private.SuffixSafety.0.SuffixSafety.Safe.match_1.eq_3
_private.SuffixSafety.0.SuffixSafety.recognize_safe.match_2.eq_1
_private.SuffixSafety.0.SuffixSafety.recognize_safe.match_2.eq_2
_private.SuffixSafety.0.SuffixSafety.recognize_safe.match_3.eq_1
_private.SuffixSafety.0.SuffixSafety.recognize_safe.match_3.eq_2
_private.SuffixSafety.0.SuffixSafety.recognize_safe.match_6.eq_1
_private.SuffixSafety.0.SuffixSafety.recognize_safe.match_6.eq_2
_private.SuffixSafety.0.SuffixSafety.scopeStep.match_1.eq_1
_private.SuffixSafety.0.SuffixSafety.scopeStep.match_1.eq_2
_private.SuffixSafety.0.SuffixSafety.scopeStep.match_1.eq_3
_private.SuffixSafety.0.SuffixSafety.scopeStep.match_2.eq_1
_private.SuffixSafety.0.SuffixSafety.scopeStep.match_2.eq_2
_private.VarPathCanonical.0.Except.map.match_1.eq_1
_private.VarPathCanonical.0.Except.map.match_1.eq_2
_private.VarPathCanonical.0.ExprIdentTrace.lower.match_1.eq_1
_private.VarPathCanonical.0.ExprIdentTrace.lower.match_1.eq_2
_private.VarPathCanonical.0.List.filterMap._eq_1
_private.VarPathCanonical.0.List.filterMap._eq_2
_private.VarPathCanonical.0.List.foldlM._eq_1
_private.VarPathCanonical.0.List.foldlM._eq_2
_private.VarPathCanonical.0.List.foldlM.match_1.eq_1
_private.VarPathCanonical.0.List.foldlM.match_1.eq_2
_private.VarPathCanonical.0.List.isEmpty.match_1.eq_1
_private.VarPathCanonical.0.List.isEmpty.match_1.eq_2
_private.VarPathCanonical.0.List.isPrefixOf._eq_1
_private.VarPathCanonical.0.List.isPrefixOf._eq_2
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
_private.VarPathCanonical.0.VarPathTrace.names.match_1.eq_2
_private.VarPathCanonical.0.VarPathTrace.readExpr._eq_1
_private.VarPathCanonical.0.VarPathTrace.readExpr._eq_2
_private.VarPathCanonical.0.VarPathTrace.readExpr.match_2.eq_1
_private.VarPathCanonical.0.VarPathTrace.readExpr.match_2.eq_2
_private.VarPathCanonical.0.VarPathTrace.sequence._eq_1
_private.VarPathCanonical.0.VarPathTrace.sequence._eq_2
_private.VarPathCanonical.0.VarPathTrace.sequence.match_2.eq_1
_private.VarPathCanonical.0.VarPathTrace.sequence.match_2.eq_2
_private.VarPathLossless.0.List.foldlM._eq_1
_private.VarPathLossless.0.List.foldlM._eq_2
_private.VarPathLossless.0.List.foldlM.match_1.eq_1
_private.VarPathLossless.0.List.foldlM.match_1.eq_2
_private.VarPathLossless.0.PegModel.foldChoice.match_1.eq_1
_private.VarPathLossless.0.PegModel.foldChoice.match_1.eq_2
_private.VarPathLossless.0.VarPathTrace.readExpr._eq_1
_private.VarPathLossless.0.VarPathTrace.readExpr._eq_2
_private.VarPathLossless.0.VarPathTrace.readExpr.match_2.eq_1
_private.VarPathLossless.0.VarPathTrace.readExpr.match_2.eq_2
_private.VarPathLossless.0.VarPathTrace.sequence._eq_1
_private.VarPathLossless.0.VarPathTrace.sequence._eq_2
_private.VarPathLossless.0.VarPathTrace.sequence.match_1.eq_1
_private.VarPathLossless.0.VarPathTrace.sequence.match_1.eq_2
_private.VarPathLossless.0.VarPathTrace.sequence.match_1.eq_3
_private.VarPathLossless.0.VarPathTrace.sequence.match_2.eq_1
_private.VarPathLossless.0.VarPathTrace.sequence.match_2.eq_2
_private.VarPathRender.0.CstRender.render._eq_1
_private.VarPathRender.0.CstRender.render._eq_2
_private.VarPathRender.0.CstRender.render.match_1.eq_1
_private.VarPathRender.0.CstRender.render.match_1.eq_2
_private.VarPathRender.0.CstRender.renderElement._eq_1
_private.VarPathRender.0.CstRender.renderElement._eq_2
_private.VarPathRender.0.CstRender.renderElement.match_1.eq_1
_private.VarPathRender.0.CstRender.renderElement.match_1.eq_2
_private.VarPathRender.0.VarPathCanonical.fields._eq_1
_private.VarPathRender.0.VarPathCanonical.fields._eq_2
_private.VarPathRender.0.VarPathCanonical.fields.match_1.eq_1
_private.VarPathRender.0.VarPathCanonical.fields.match_1.eq_2
_private.VarPathRender.0.VarPathLexical.tailSpelling._eq_1
_private.VarPathRender.0.VarPathLexical.tailSpelling._eq_2
_private.VarPathRender.0.VarPathLexical.tailSpelling.match_1.eq_1
_private.VarPathRender.0.VarPathLexical.tailSpelling.match_1.eq_2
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
_private.VarPathTrace.0.VarPathTrace.readExpr._eq_1
_private.VarPathTrace.0.VarPathTrace.readExpr._eq_2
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

## 対象ソースの版

全体検証を始める前に、次の 24 入力を固定した。
README と研究文書だけは全体検証と並行して更新し、証明、モデル、観測器とハーネスを変更していない。

| ファイル | SHA-256 |
| --- | --- |
| `experiments/parser-fmt-proof/grammar/CstRender.lean` | `2bf6f2e2b07c86b87f31ca7ce7749c608acd2db09cf81c105f05c2df3bf9f7f9` |
| `experiments/parser-fmt-proof/grammar/CstRenderBoundary.lean` | `b3027196c560f9a3763f21988a460170d2bbbee151b727b9b4bb9566bd97717d` |
| `experiments/parser-fmt-proof/grammar/CstRenderModel.lean` | `df59b66b1b7d85e473c268cda6b28f3675b3408de4021dc70e2b07a3a929300a` |
| `experiments/parser-fmt-proof/grammar/CstTokenLossless.lean` | `e09a4c62bf1146f75cae8eab92a5b509e12ca72aee1be22cd6ddd68907bef0dd` |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaLossless.lean` | `adaf6bba27cc0d0264b2abcd33d95fb3c27f2860ce37cab2e634de4ae7250ebd` |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaLosslessBoundary.lean` | `1afa7e174bab212539f2e18a7378cba59422e93e484c33321e0f6229306e73ba` |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaTrace.lean` | `5479186b772c57a896c81e7670ecef75ca1543e9dabbf6384634084a6b4a035e` |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaTraceBoundary.lean` | `d8f2f30aa4ded8ecca8e8644b6da7683e8cabf0b301f1aa2b71e9ba257204ce5` |
| `experiments/parser-fmt-proof/grammar/ExpressionTriviaTraceModel.lean` | `6407d3083f8111f2ac3a32043d079b54edb9a0a7be10a7bc541fdcf55235946f` |
| `experiments/parser-fmt-proof/grammar/SuffixSafety.lean` | `7d22c106afbed2109bf662b6e5be3750c038d6027add31736481c1efb7989f35` |
| `experiments/parser-fmt-proof/grammar/SuffixSafetyBoundary.lean` | `f64ae45695236798b5668d5d4cd59219142f0ff8023131fe241dc186c3158b76` |
| `experiments/parser-fmt-proof/grammar/VarPathLossless.lean` | `281879d9bdde53ec6241c7aa5dfc1a04ec54e0eb4c999b702bebfc812d1243e1` |
| `experiments/parser-fmt-proof/grammar/VarPathLosslessBoundary.lean` | `dd0aed69bdd09d50d2be812ceaf6c91e4cbb42a916ee7fbd79dd2d67156bff44` |
| `experiments/parser-fmt-proof/grammar/VarPathRender.lean` | `d7d6c47f813024deeaae9c526c55a748290806d1ce4aff0b9e929259e7a31c56` |
| `experiments/parser-fmt-proof/grammar/VarPathRenderBoundary.lean` | `7af2e2674d3186fb9304bdf3a6e30b3f899a416acecc180b10ee999d9cc1f36f` |
| `experiments/parser-fmt-proof/grammar/verify-cst-lossless.mjs` | `8bf3f5fd42886876898bf799c17635dfd8076316601c7df5c33447632f9f8494` |
| `experiments/parser-fmt-proof/arguments/NativeExprIdent.hs` | `c58cd4f0df3c4eb3cbdaac919ee4fcbee7514c2955400f4e7990da39be65415e` |
| `experiments/parser-fmt-proof/arguments/ident-values.native-test.mjs` | `4cd2cf21ce29a93d515920d1c39b97591bdf21deff620862e604bd008c5d8f3a` |
| `experiments/parser-fmt-proof/grammar/VarPathCanonical.lean` | `27ff1fe3a354dab1288f540ca1c675bd5075a830a26b7fe4e508432dad6d887e` |
| `experiments/parser-fmt-proof/grammar/VarPathTrace.lean` | `06b59b0adf782fbc92e4023ce08cae79d844eafe8a6ebe2b67f0498d74befafa` |
| `experiments/parser-fmt-proof/grammar/VarPathTraceBoundary.lean` | `50fec46ee05a71b183a1156bb1815f57b9a731d4fdbebfe934cab4c0948cc5fe` |
| `experiments/parser-fmt-proof/grammar/VarPathTraceModel.lean` | `a4cc5fb93c1b65d219cb2190fda5bd7be8bd11d6da76e411912e8618e7e779c7` |
| `experiments/parser-fmt-proof/grammar/test.mjs` | `02e97517967d61ef3f3bb3f6bebc70185699eb159f4089634697c20ed45b4e6e` |
| `experiments/parser-fmt-proof/grammar/verify-var-path.mjs` | `50aecfedc6148ff4ff36da39ec1ec1e5a816d8ba840707e8c13df8d07a14506f` |
