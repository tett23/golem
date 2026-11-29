# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 単一識別子の payload の非空性

後続の [全ての名前の非空性](0351-varpath-all-nonempty-proof-dependencies.md) は、変数パスと変換用の名前へ接続する。
この記録の依存件数と入力 SHA は、単一識別子の checkpoint `9df65f1f97da79757ae4387ba3f63bf8c05cb532` に対するものである。

## 対象と範囲

基準は `9e0af3e67ed6d074395fe61cd42aa12a6a72b7c0` と、この増分である。
Lean 4.7.0 で、実 `ExprIdent` の認識成功と捕捉成功だけから payload の非空性を導く二つの一般定理を追加した。
前段の [名前の列の非空性](0351-variable-name-lowering-proof-dependencies.md) は列に要素があることを扱い、今回の単一識別子の文字列の非空性とは区別する。
変数パスの全ての名前へこの結論を接続したものではなく、全 Haskell parser、全 AST と通常 fmt の往復は未完了である。
製品、公開 IR、CI の構成、予算とコミット済み ADR の本文は変えていない。

## 成功から必須の一文字を導く

実規則の `ExprIdent` は、必須の先頭文字クラスと、後続の文字クラスの繰り返しである。
`I1_recognition_nonempty` は任意の fuel と入力の認識成功を前提とする。
fuel の不足、空の入力と先頭文字の不一致は、成功の前提と実計算から内部で排除する。
字句妥当性、正規入力、十分な fuel、子の認識成功や非空性そのものを追加前提には置かない。

必須の文字クラスが一文字を消費した後、既存の `SuffixSafety.I1_recognize_suffix` から残りの入力の suffix 関係を得る。
入力を先頭一文字と後続で消費した文字と残入力へ分け、既存の `CstWrapper.consumed_append` から消費文字列の非空性を導く。
字句 totality、suffix の一般定理や捕捉の消去を再実装していない。

`I1_capture_nonempty` は捕捉成功だけを前提とする。
既存の `ExprIdentLoweringShape.I1_capture_shape` と捕捉計算の分岐から、同 fuel の認識成功を内部で導く。
その認識結果へ最初の定理を適用し、非空の文字列を payload とする単一 token の形へ接続する。
原稿位置や本体の CST と Haskell AST の変換全体を、この定理だけで保証したとは扱わない。

## 定理と定義の一覧

対象は `ExprIdentPayloadNonempty` 一モジュールである。
境界モジュールの一般適用二式と閉じた四式は、対象の名前付き宣言の件数へ含めない。
手書きは公開定理二本と private 定義四個の計六宣言である。

| 宣言 | 位置 | 範囲 | 前提と結論 |
| --- | --- | --- | --- |
| `ExprIdentPayloadNonempty.I1_capture_nonempty` | [53 行](../../experiments/parser-fmt-proof/grammar/ExprIdentPayloadNonempty.lean#L53) | 公開 | 単一の識別子の捕捉成功だけから、非空の payload を持つ一個の識別子 token を導く。 |
| `ExprIdentPayloadNonempty.I1_recognition_nonempty` | [12 行](../../experiments/parser-fmt-proof/grammar/ExprIdentPayloadNonempty.lean#L12) | 公開 | 任意 fuel の実 ExprIdent 認識成功だけから、消費した文字列が空でないことを導く。 |
| `_private.ExprIdentPayloadNonempty.0.ExprIdentPayloadNonempty.continuing` | [8 行](../../experiments/parser-fmt-proof/grammar/ExprIdentPayloadNonempty.lean#L8) | private | 実規則の二文字目以降に使う文字範囲を表す。 |
| `_private.ExprIdentPayloadNonempty.0.ExprIdentPayloadNonempty.first` | [9 行](../../experiments/parser-fmt-proof/grammar/ExprIdentPayloadNonempty.lean#L9) | private | 実規則の必須の先頭文字クラスを表す。 |
| `_private.ExprIdentPayloadNonempty.0.ExprIdentPayloadNonempty.leading` | [7 行](../../experiments/parser-fmt-proof/grammar/ExprIdentPayloadNonempty.lean#L7) | private | 実規則の先頭に使う文字範囲を表す。 |
| `_private.ExprIdentPayloadNonempty.0.ExprIdentPayloadNonempty.next` | [10 行](../../experiments/parser-fmt-proof/grammar/ExprIdentPayloadNonempty.lean#L10) | private | 実規則の二文字目以降の文字クラスを表す。 |

生成された 40 宣言は、公開二個と private 38 個であり、計算の特殊化、分岐と再帰の等式などに由来する。
全対象は定理十本と定義 36 個の計 46 宣言で、対象内の axiom 宣言はない。

### 生成定理

環境から取得した生成定理八本の完全名を示す。
これらも型、証明項、直接参照と公理の取得対象に含めた。

- `_private.ExprIdentPayloadNonempty.0.List.foldlM._eq_1`
- `_private.ExprIdentPayloadNonempty.0.List.foldlM._eq_2`
- `_private.ExprIdentPayloadNonempty.0.List.foldlM.match_1.eq_1`
- `_private.ExprIdentPayloadNonempty.0.List.foldlM.match_1.eq_2`
- `_private.ExprIdentPayloadNonempty.0.PegModel.recognizeEnv._eq_1`
- `_private.ExprIdentPayloadNonempty.0.PegModel.recognizeEnv._eq_2`
- `_private.ExprIdentPayloadNonempty.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.ExprIdentPayloadNonempty.0.PegModel.recognizeEnv.match_1.eq_2`

## 公理と論理依存

全十定理の型、証明項、直接参照と `#print axioms` を取得した。
標準三公理を使う二本、`propext` だけの二本、公理なしの六本だった。
`propext` は命題の同値から等式を導く Prop の公理である。
`Quot.sound` は商の関係から商の等式を導く Prop の公理である。
`Classical.choice` は非空の型から値を選び、Prop ではない。
いずれも環境では unsafe ではない。

独自の論理公理と証明の穴はない。
`sorry`、`admit` と `sorryAx` の使用と間接依存はない。
36 定義のうち safe は七個、unsafe は生成された 29 個であり、partial はない。
手書きの四定義は全て safe である。

全定理の型と証明から、定義と opaque の本体、recursor の規則の右辺までたどった和集合は 1,050 定数、29 モジュールだった。
論理 closure の unsafe 定義、partial 定義、unsafe axiom と欠けた参照は全てゼロだった。
生成実行用の `_cstage2` の 22 宣言について Prop 分類を取得できなかったことは、論理参照の欠落とは区別する。

### 公理の依存図

矢印は公理から推移的に利用する定理群へ向ける。

```mermaid
flowchart LR
  P[propext] --> Public[公開の一般定理2本]
  Q[Quot.sound] --> Public
  C[Classical.choice] --> Public
  P --> Generated[生成定理2本]
  None[公理なしの生成定理6本]
```

### 定理と定義の依存図

実線は型か elaboration 後の証明項の直接参照である。
表の手書き宣言と証明に使う主な既存定理を示し、生成された全ての分岐や外部の経路は末尾の取得コードで確認する。

```mermaid
flowchart LR
  N0["ExprIdentPayloadNonempty.I1_capture_nonempty"]
  N1["ExprIdentPayloadNonempty.I1_recognition_nonempty"]
  N2["ExprIdentPayloadNonempty.continuing"]
  N3["ExprIdentPayloadNonempty.first"]
  N4["ExprIdentPayloadNonempty.leading"]
  N5["ExprIdentPayloadNonempty.next"]
  N1 --> N0
  N3 --> N1
  N5 --> N1
  N4 --> N1
  N4 --> N3
  N2 --> N5
  Class[PegModelTest.class_total] --> N1
  Suffix[SuffixSafety.I1_recognize_suffix] --> N1
  Consumed[CstWrapper.consumed_append] --> N1
  Shape[ExprIdentLoweringShape.I1_capture_shape] --> N0
```

## 赤と計算変異

既存の依存を import した環境で、新しい二 API が未定義である赤を先に確認した。
初回の境界ファイルそのものの import 失敗とは分け、既存の `ExprIdentLoweringShape` だけを import した最小の `#check` 二件で確認した。
実出力は `/private/tmp/golem-0351-ident-nonempty-api-red-clean-nov29.log` に保存した。

元の実規則から生成した `Generated` の文法 SHA を入力と照合し、旧 olean を使わず 13 モジュールを構築した。
二つの一般定理と境界六式をローカル Lean で確認した。
リポジトリに配置した検査器でも、新二モジュールと一つの計算変異、一つの実行対照、基準二式と変異五式を確認し、実終了コード 0 となった。
fuel ゼロのエラーと空入力の不一致は、成功する入力の対照と区別して残した。

先頭の文字クラスだけを空 literal へ変える計算変異を別コピーに用意した。
初回は既存 `PegModelTest` の `AddExpr` の有限境界が先に失敗したため、新しい一般定理の拒否には数えなかった。
新しい定理に必要な汎用の `class_total` と `CstWrapper` の計算と汎用補題を、元の型と証明のまま抽出した環境で対照した。
元の `Generated` と変異した `Generated` の両方で、計算と必要な依存を fresh に構築した。
元の規則で原文の新しい定理が通る対照を置き、変異では計算のコンパイルが通った後に同じ定理が拒否された。
token と inline の metadata、`SuffixSafety` と新しい証明の本文は変更していない。

実行対照では、入力 `]` が元の規則では不一致、変異では空の識別子 token を持つ成功となる。
基準の閉二式と変異の閉五式も残した。
この変異はモデルの生成物への変更であり、製品の PEG の再生成や Haskell parser の実行の変異とは数えない。
未知名、import と計算の深さの失敗は意味の拒否には数えない。
捕捉の payload だけを空にする別の変異は、まだこの増分では検査していない。

## 本体との境界と未完了範囲

元の `Golem.hpeg` の必須の先頭文字と後続の繰り返しに対応する実 PEG モデルを扱う。
名前の字句条件を公開前提にはしないが、全ての文字が本体と同じ語彙へ分類されることの一般証明へは広げていない。
変数パスの全ての名前への非空性の接続、本体の Haskell の変換全体、原稿位置、全 AST と評価と通常 fmt の往復は未完了である。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。
新しい証明の成否はローカルで先に確認し、既存 CI の構成と必須検査、予算は変えていない。

## 再現と入力の版

| 入力 | SHA-256 |
| --- | --- |
| `ExprIdentPayloadNonempty.lean` | `97b9e98f2c2337185b259bdf29a74804feba32172108ef2cfadaf306d3e99ad0` |
| `ExprIdentPayloadNonemptyBoundary.lean` | `992029e8cc9167f930f5b5fc803765958b9150090e77ce392148cd60e8cf1639` |
| `verify-identifier-nonempty.mjs` | `67671ea089492153db1e9184f21604649cb64f7bf6f1ec72d2f13ff83975a279` |
| `test.mjs` | `3bc31b3b6d336dde93a2dfaf4f86b36827707a43d60cc1dade627e8c7db2cdca` |

元の試作、赤、変異と取得結果は `/private/tmp/golem-0351-exprident-nonempty-trial-nov29` に分けた。
リポジトリのソースをコピーした fresh な構築は `/private/tmp/golem-0351-ident-nonempty-repo-cache-nov29` にある。
最終の局所検査器の出力は `/private/tmp/golem-0351-ident-nonempty-focus-nov29/run.log` に保存した。
単一識別子の checkpoint 時点では全ハーネスは未実行だった。
後続の全要素の接続を含む全検査の結果は、[全ての名前の記録](0351-varpath-all-nonempty-proof-dependencies.md#検証の範囲と再現) に分けて記す。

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
native parser のコンパイラーは PEG バイナリーのコンパイラーとは独立なので、GHC 9.10.3 の `PATH` も固定する。

## 全宣言と公理取得の最小コード

同じソースから構築した環境で、全十定理の型、証明項、直接参照と公理を取得する。
論理 closure は recursor の規則の右辺まで含む。
この文書からコードを抽出して実行し、実終了コード 0 と元の調査出力との byte 一致を確認した。

```lean
import Lean
import ExprIdentPayloadNonempty
open Lean Elab Command Meta
def handwritten : List String := ["ExprIdentPayloadNonempty.leading","ExprIdentPayloadNonempty.continuing","ExprIdentPayloadNonempty.first","ExprIdentPayloadNonempty.next","ExprIdentPayloadNonempty.I1_recognition_nonempty","ExprIdentPayloadNonempty.I1_capture_nonempty"]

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
  let modules : List Name := [`ExprIdentPayloadNonempty]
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
