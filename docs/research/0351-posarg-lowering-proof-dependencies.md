# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 位置引数の成功から子と変換値を導く

この記録の入力 SHA と依存調査は checkpoint `e2c24e5299d16452e16774f28317eb46dfaa4012` のソースに対するものである。
他の増分を合わせたテスト登録と全検査は、[統合の記録](0351-success-contracts-integration-checks.md) に分ける。

## 対象と範囲

基準は `284b5d3e2562abf996f2492b49c10ca6c8e5eb52` と、この増分である。
実 `PosArgTrace.read` の捕捉成功だけから、同じ入力、残入力と fields に対する `ArgumentTrace.read` の成功と、位置引数の値を導く。
子の fuel は親より二つ小さい。
正規入力、十分な fuel、子の成功や望む値を追加の公開前提に置かない。
製品、公開 IR、SDK、CI の構成と予算は変えていない。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

## 公開結論とモデルの境界

成功は `.ok (some (rest,fields))` を指す。
`.ok none` は不一致、`.error reason` はモデルのエラーであり、成功には数えない。
最初の結論は Word または StringLit の捕捉形と値の存在だけだった。
先読みの成功時に文字を消費する変異でも、消費後の語を返せば、その弱い命題は真のままになり得る。
そこで、内部で導いた同じ入力に対する子 Argument の成功を公開結論へ加えた。
前提は変えていない。
初期の本文と型は `initial-existential/` に保全し、SHA は `42e9cbfa7d0fca603177facb4876bef7cd1de39a07ddea2f5d11149dbd0884f4` である。
局所検査器は現在の本文から初期版を復元し、この SHA を確かめる。

`guard_shape` は実際の負の先読みの成功から、残入力が元の入力に等しく fields が空であることを導く。
`strip_guard` と `single_ref` は、その結果を子の同じ入力の成功へつなぐ。
`child_success` が実分岐と inline の metadata から導いた結果を、既存の `ArgumentLoweringCorrespondence.I1_capture_lower` へ渡す。
生の StringLit token と、`KeywordLowering.unquote` 後の文字列は区別する。

このモデルは全 PosArg の捕捉を扱わない。
`PosArgTrace` は Argument だけを専用の reader へ渡し、SplatArgument には `KeywordTrace.leaf` を使う。
[`KeywordTraceModel.lean`](../../experiments/parser-fmt-proof/grammar/KeywordTraceModel.lean#L7) の leaf は、実認識が成功しても token でなければモデルのエラーを返す。
公開の成功だけの命題では、その Splat の経路は実計算から内部で排除される。
製品が Splat を拒否するという意味ではない。
Haskell の Splat、ExprArg、CommandArg の成功処理、原稿位置、回復、G01101 と G01018、全 AST と通常 fmt の往復は未証明である。

## 手書きの定理

新しい本文一モジュールの公開一本と private 四本の、計五つの一般定理を調べた。
境界の無名の五式は、この名前付きの宣言件数に含めない。

| 完全名 | 位置 | 公開範囲 | 前提と結論 | 公理 |
| --- | --- | --- | --- | --- |
| `PosArgLoweringCorrespondence.I1_capture_lower` | [107 行](../../experiments/parser-fmt-proof/grammar/PosArgLoweringCorrespondence.lean#L107) | 公開 | PosArg read の計算成功だけから 同じ入力の子の成功と、Word/StringLit 捕捉形および正確な positional 値。 | `Quot.sound`, `Classical.choice`, `propext` |
| `_private.PosArgLoweringCorrespondence.0.PosArgLoweringCorrespondence.child_success` | [56 行](../../experiments/parser-fmt-proof/grammar/PosArgLoweringCorrespondence.lean#L56) | private | PosArg read の計算成功だけから Argument read の fuel-2、元 input、同じ rest/fields の成功。 | `Quot.sound`, `Classical.choice`, `propext` |
| `_private.PosArgLoweringCorrespondence.0.PosArgLoweringCorrespondence.guard_shape` | [7 行](../../experiments/parser-fmt-proof/grammar/PosArgLoweringCorrespondence.lean#L7) | private | 任意 fuel、Reader、predicate、input/rest/fields。負の先読みの計算成功だけから rest=input と fields=[]。 | `propext` |
| `_private.PosArgLoweringCorrespondence.0.PosArgLoweringCorrespondence.single_ref` | [45 行](../../experiments/parser-fmt-proof/grammar/PosArgLoweringCorrespondence.lean#L45) | private | 任意 fuel、Reader、参照名、引数。参照1個の sequence 成功から Reader 自身の同じ input/rest/fields 成功。 | `propext` |
| `_private.PosArgLoweringCorrespondence.0.PosArgLoweringCorrespondence.strip_guard` | [25 行](../../experiments/parser-fmt-proof/grammar/PosArgLoweringCorrespondence.lean#L25) | private | 任意 fuel、Reader、predicate と残りの列。guard 付き sequence 成功から、同じ input で guard を除いた列の同じ成功。 | `propext` |


## 赤、fresh な構築と変異

既存の依存だけを import した環境で、新 API が unknown identifier になる赤を先に確認した。
その再確認は `/private/tmp/golem-0351-posarg-lowering-api-red-parent-nov29.log` に保存した。
実文法の SHA と Generated を照合し、リポジトリのソースから依存を含む 26 モジュールを旧 olean なしで構築した。
公開の一般定理と五つの境界は全てローカル Lean 4.7.0 で成功した。
境界は一般適用二式と、語、Unicode 引用値と keyword の不一致の三式である。

変異は `PosArgTrace` の計算だけを変える。
一つ目は負の先読みが成功した残入力へ `drop 1` を加え、二つ目は finish に渡す名前を PosArg から Argument へ変える。
各変異の計算をコンパイルし、未変更の ArgumentTrace と ArgumentLoweringCorrespondence が通る対照を先に置いた。
その後、同じ型と本文の新証明と、元の入力で親と子の結果を比べる実行対照の両方が拒否された。
原証明を変異に合わせて変えていない。
未知名、import と深さの失敗、既存の Argument の定理の先行失敗は意味の拒否へ数えない。

`abcde]` に対し、一つ目は語 `de`、二つ目は二重の Argument node を返す一方、元の子は語 `abcde` を単一の node で返す。
各三式の閉対照、計六式はこの不一致を成功した Lean の example として示す。
新証明の拒否二件と実行時の拒否二件とは別に数える。
元の Argument のコンパイル対照は各二件、計四件である。
全ての変異を含む局所検査器の実終了コードは 0 となった。
製品の Haskell への変異や、全 Haskell AST の一般対応を検証したとは扱わない。

## 公理と宣言

全対象は 29 定理と 34 定義の計 63 宣言で、axiom 宣言はない。
手書きは五定理であり、生成 58 宣言は private の 24 定理と 34 定義である。
定義の安全性は safe 九個と unsafe 25 個で、partial はない。
生成実行用の `_cstage2` の 16 定義は Prop 判定を取得できず、non-Prop と推定せずに記録した。
これは論理 closure の参照が欠けたという意味ではない。

全 29 定理の型、証明項、直接参照と `#print axioms` を環境から取得した。
標準三公理を使う二本、`propext` だけの九本、公理なしの 18 本だった。
`propext` は命題の同値から等式を導く Prop の公理である。
`Quot.sound` は商の関係から等式を導く Prop の公理である。
`Classical.choice` は非空の型から値を選ぶ non-Prop の公理であり、環境では unsafe ではない。
独自の論理公理、`sorry`、`admit` と `sorryAx` への直接と間接の依存はない。

型、証明項、定義と opaque の値、recursor の規則の右辺までたどった全定理の論理 closure は、1,182 定数、42 モジュールだった。
unsafe 定義、partial 定義、unsafe axiom と欠けた参照は全てゼロだった。
公開一本だけの 1,157 定数とは区別する。
生成実行用の unsafe 定義を論理参照として使ったとは扱わない。

### 公理の依存図

矢印は公理から、推移的に利用する定理へ向ける。

```mermaid
flowchart LR
  P[propext] --> C[child_success]
  Q[Quot.sound] --> C
  A[Classical.choice] --> C
  P --> I[I1_capture_lower]
  Q --> I
  A --> I
  P --> G[guard_shape / strip_guard / single_ref]
  P --> E[生成された展開等式6本]
  N[公理なしの生成match等式18本]
```

### 定理の依存図

手書きの定理と主な既存定理の、型と証明項から得た主要な直接参照を示す。
生成を含む全参照は末尾のコードで取得する。

```mermaid
flowchart LR
  G[guard_shape] --> S[strip_guard]
  S --> C[child_success]
  R[single_ref] --> C
  F[PosArgTrace.posarg_found] --> C
  M[PosArgTrace.posarg_inline] --> C
  C --> I[I1_capture_lower]
  A[ArgumentLoweringCorrespondence.I1_capture_lower] --> I
```

### 生成定理の一覧

次の 24 本も型、証明項、公理と論理 closure の取得へ含めた。
認識、列と選択、Except.map と Option.getD の展開、分岐と再帰などに由来する。
取得した環境ではソース位置を得られず、行番号ゼロを実在の行とは解釈しない。

- `_private.PosArgLoweringCorrespondence.0.Except.map.match_1.eq_1`
- `_private.PosArgLoweringCorrespondence.0.Except.map.match_1.eq_2`
- `_private.PosArgLoweringCorrespondence.0.Option.getD.match_1.eq_1`
- `_private.PosArgLoweringCorrespondence.0.Option.getD.match_1.eq_2`
- `_private.PosArgLoweringCorrespondence.0.PegModel.recognizeEnv._eq_1`
- `_private.PosArgLoweringCorrespondence.0.PegModel.recognizeEnv._eq_2`
- `_private.PosArgLoweringCorrespondence.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.PosArgLoweringCorrespondence.0.PegModel.recognizeEnv.match_1.eq_2`
- `_private.PosArgLoweringCorrespondence.0.PegModel.runSequence.match_3.eq_1`
- `_private.PosArgLoweringCorrespondence.0.PegModel.runSequence.match_3.eq_2`
- `_private.PosArgLoweringCorrespondence.0.PegModel.runSequence.match_3.eq_3`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.choices._eq_1`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.choices._eq_2`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.choices.match_1.eq_1`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.choices.match_1.eq_2`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.choices.match_2.eq_1`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.choices.match_2.eq_2`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence._eq_1`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence._eq_2`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence.match_1.eq_1`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence.match_1.eq_2`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence.match_1.eq_3`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence.match_2.eq_1`
- `_private.PosArgLoweringCorrespondence.0.PosArgTrace.sequence.match_2.eq_2`

## 入力と再現

| 入力 | SHA-256 |
| --- | --- |
| `PosArgLoweringCorrespondence.lean` | `376eab7081fc09c22b0e07f573f84dab47bb269fe6eb9e9e8e83e55abf28f2c8` |
| `PosArgLoweringCorrespondenceBoundary.lean` | `adaaf8e5d1066ebf822cd998c0b42790316ec6cb34bf93872d3959155a8b7ff9` |
| `verify-posarg-lowering.mjs` | `8f8b221b9d15d876714b66bea3ea9d5a6cd2744c26b64e1f7654892b630a2c03` |
| `test.mjs` | `844dd392749ac50a2f8aebdff0d7e016394b6eef1101e1512a5ded6862d1def3` |

外部の初期の試作は `/private/tmp/golem-0351-posarg-lowering-trial-nov29` に保存した。
リポジトリのソースでの局所実行は `/private/tmp/golem-0351-posarg-lowering-focus-nov29`、公理の再調査は `/private/tmp/golem-0351-posarg-lowering-parent-survey-nov29` に分けた。
新しいソースからの型と証明の調査結果は、初期の試作の inspection.log と summary.json に byte 一致した。
単体の checkpoint 時点では全ハーネスは未実行だった。
後続の合成後の全検査は、[統合の記録](0351-success-contracts-integration-checks.md) に分ける。
この単体の記録では、後続の CI と PR の成否や、新しい Haskell 本体の有限照合を完了扱いにしない。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

PEG は pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` に対応する。
native parser の GHC は PEG のコンパイラーとは独立なので、PATH も固定する。
新しい観測器や CI の依存を追加していない。

## 全宣言と依存取得の最小コード

同じソースから構築した環境で、全対象の型、証明項、直接参照と公理を取得する。
論理 closure は recursor の右辺も含む。
保存した fresh な baseline `/private/tmp/golem-0351-posarg-lowering-focus-nov29/work/posarg-lowering-baseline` を `LEAN_PATH` に指定して、次のコードを Lean 4.7.0 で実行する。
この文書からコードを抽出して実行し、実終了コード 0 と同じソースの調査出力との byte 一致を確認した。

```lean
import Lean
import PosArgLoweringCorrespondence
open Lean Elab Command Meta
def handwritten : List String := ["PosArgLoweringCorrespondence.guard_shape","PosArgLoweringCorrespondence.strip_guard","PosArgLoweringCorrespondence.single_ref","PosArgLoweringCorrespondence.child_success","PosArgLoweringCorrespondence.I1_capture_lower"]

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
  let modules : List Name := [`PosArgLoweringCorrespondence]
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
      elabCommand (← `(#print axioms $(mkCIdent name)))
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
