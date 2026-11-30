# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 位置引数の捕捉と AST 値の対応

## 対象と範囲

開始時の基準は `b60ed93a7df1730c929a318fb9a12087ec8a9a66` と、この変更である。
Lean 4.7.0 で、計算した Argument の捕捉の成功から、その子の形とモデルの AST 値を導く。
[root ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品のパーサー、Haskell の AST、公開 IR、SDK、通常 fmt、診断と CI の構成は変えていない。

[文字列の復元](0351-argument-prefix-lossless-proof-dependencies.md) は、捕捉文字と残入力を連結して元の入力を得る部分正当性を示した。
しかし、捕捉が文字を保っても、後の変換が AST 値を捨てたり、異なる値を返したりする可能性が残る。
今回はその変換を扱い、成功した実規則の捕捉が Word か StringLit の単一 token であることを内部で導く。
その文字列に対応する位置引数の AST 値が一つ返ることへ接続する。

保証の対象は、既存の `ArgumentTrace.read` と `ArgumentTrace.lower` のモデルである。
成功の前提は `read Generated.pegGrammar fuel input = ok (some (rest,fields))` だけである。
子の成功、捕捉の形、子の個数や欲しい AST の等値は公開入口の前提へ足さない。
任意の fuel と入力を扱うが、失敗した捕捉が成功するという主張ではない。

実際の ArgValue の五つの選択肢は `QuotedArgumentRules.valueItems` と `value_found` から読む。
Word と StringLit は token の単一値として捕捉し、ExprCtx、ReservedBracket、InlineCommand の成功は、既存のモデルでは非 token のエラーになる。
その制限を外した全捕捉、一般の受理、原稿位置と本体の全 AST、通常 fmt と診断の一般的な保存は未完了である。

## 一般定理のつながり

`ArgumentLoweringShape` の `value_shape` は、実規則と token の属性から、成功した値の子が Word か StringLit の単一 token になることを導く。
負の結果やエラーでは `Valid` は `True` であり、成功した場合だけ子の性質を要求する。
列と選択肢が使う内部の契約は、これらの token と非 token の定理から証明の中で与える。
`capture_shape` はその子を Argument の非 token の node に包む。

`I1_capture_shape` は計算した成功から二つの node の形を取り出す。
`I1_lower_singleton` は、後の `filterMap` で値が消えず、位置引数を一つ返すことを示す。
さらに `ArgumentLoweringCorrespondence.I1_capture_lower` は、その値が捕捉した文字へ正確に対応することを示す。

強い対応の結論は二つのいずれかである。
Word の `chars` を捕捉した場合、AST は同じ `chars` の Word を一つ返す。
StringLit の `chars` を捕捉した場合、AST は `KeywordLowering.unquote chars` の文字列を一つ返す。
引用符を含む生の捕捉文字列と、引用符と escape を処理した AST 値を同一視しない。
残入力の `rest` はどちらでも変えない。

この強い結論は、単に値が一つ存在することより強い。
常に空の Word を一つ返す変換でも、値の個数だけを示す定理は成立し得る。
捕捉文字と AST 値を同時に結ぶ定理では、その変更を拒否する。

## 本体との対応と検証の限界

本体の [引数の変換](../../modules/golem-parser/src/Golem/Parser/Lower.hs#L284) は、Argument node の有効な子へ `argValue` を使い、Word と StringLit を値へ変換する。
同じファイルの [引用値の変換](../../modules/golem-parser/src/Golem/Parser/Lower.hs#L308) は引用符と escape を取り除く。
モデルは `TokenLowering.value` と `KeywordLowering.unquote` を使う。
ソースの分岐を読み合わせたことと、Haskell の全実行を一般証明したことは区別する。

既存の `argumentCases` 十二例は、モデルの CST と AST、本体のパースと通常 fmt で共有する。
数の原綴り、複数の Unicode の文字、引用値と escape を含む。
`verifyArgument` とローカル専用 `positional-values.native-test.mjs` の比較をそのまま保ち、新しい Haskell 観測器や CI の依存を足していない。
これらの有限例を、全 Haskell AST と fmt の一般的な同値と読み替えない。

## 赤と変異の対照

新しい API を参照する境界を先に置き、モジュールと定理がない赤を確認した。
実装後、対象と依存先の 24 モジュールを空の cache から fresh にビルドし、一般定理十本と境界九件が成功した。
既存の計算定義と証明モジュールは変えていない。
三つの新しい Lean ソースは、外部の試作、リポジトリと fresh cache で byte 一致することを確認した。

新しい変異は、Argument の fields を捨てる、lower の結果を空にする、lower が常に空の Word を一つ返す、という三つである。
既存 `ArgumentTrace` の計算定義の接頭辞は元の文字列から切り出し、古い canonical な証明を混ぜない。
変更した計算のモジュール自身は fresh にコンパイルできるが、新しい一般証明と対応する実行対照は拒否する。
未知名や import の不一致、計算の深さによる失敗はその拒否に数えない。

最初の二つは、捕捉の単一 token の形か、lower が一つ返ることを壊す。
三つ目の対照では、弱い存在定理の命題は保ち、空の Word を witness にして証明を組み直す。
ほかの形の定理は保ったまま、捕捉文字と AST 値を結ぶ強い対応だけが拒否される。
元の証明スクリプトをそのまま通したという主張ではない。

局所の `verifyArgumentLowering` は、三つの意味変異、三つの実行対照と、弱い存在定理が通る一つの対照まで実終了コード 0 となった。
強い公開定理を空のモジュールから参照する境界も先に失敗させ、元の定理に戻して九件が成功した。
先行する Reader の増分 `4232c001a358eaa424e1fe8fef4fef1ecfaffad9` を通常マージし、統合版 `54a5e287952d41850e34b8b901621d457cf1b9b5` を保存した。
統合後に 44 モジュールを fresh に構築し、位置引数とキーワード引数、認識成功の三つの focused 検査は実終了コード 0 となった。
対象三組の依存調査も再取得し、元の調査出力とそれぞれ byte 一致した。
全ハーネスはローカルで実終了コード 0 となった。
151 規則で未対応選択肢ゼロ、正例の証明モジュール 134 個、変異 398 件、metadata 対照 16 件、本体 parser 167 例を検査した。
ローカル専用の本体 AST と fmt の 104 テスト、引数の 60 テスト、観測器を漏らさず実行する四つのテストも成功し、失敗と skip はゼロだった。
前後で形式的な検査の入力と文法、環境ファイルと CLI の計 239 個の SHA はすべて一致した。

## 定理と公理の調査

対象は `ArgumentLoweringShape` と `ArgumentLoweringCorrespondence` の二つのモジュールであり、境界は件数から除く。
手書きは公開定理五本、private 定理五本、公開の述語定義三つである。
生成宣言を合わせると定理 30 本、定義 25 個の計 55 宣言となる。
生成宣言は 42 個で、公開四個と private 38 個である。

全 30 定理で型、証明項、直接参照と `#print axioms` を取得した。
19 本は公理なし、四本は `propext` だけ、二本は `propext` と `Quot.sound`、五本は標準三公理を使う。
対象内の公理宣言はゼロで、独自公理と証明の穴はない。

| 公理 | 型の概要 | 使用する定理数 |
| --- | --- | --- |
| `propext` | 命題の同値から等値 | 11 |
| `Quot.sound` | 関係のある商の値の等値 | 7 |
| `Classical.choice` | `{α : Sort u} → Nonempty α → α` | 5 |

標準三公理はいずれも safe であり、`Classical.choice` の型全体は Prop ではない。
定義 25 個は safe 九個、unsafe 16 個、partial ゼロで、unsafe は生成された実行用の定義である。
手書き定義は三つとも safe である。
`_cstage2` 十個では `_obj` の型分類ができず、この取得不能は別に記録する。

全 30 定理の型と証明項から定義、opaque の本体と recursor の RHS を再帰的に追った。
和集合の 1,139 定数に unsafe 定義、partial 定義、unsafe 公理と未解決定数はなかった。
`sorry`、`admit` と `sorryAx` の使用と間接依存も対象ではゼロだった。
対象外の証明や、未モデル化の本体の経路全体に穴がないという主張ではない。

### 公理の依存図

次は推移的な公理依存をまとめた図で、矢印は公理から利用する定理群へ向ける。

```mermaid
flowchart LR
  P[propext] --> OnlyP[4 定理]
  P --> PQ[2 定理]
  Q[Quot.sound] --> PQ
  P --> Three[5 定理]
  Q --> Three
  C[Classical.choice] --> Three
  None[19 定理は公理なし]
  Runtime[生成 unsafe 16 は論理 closure へ参照なし]
```

### 定理の依存図

実線は型か elaboration 後の証明項の直接参照、破線は補助宣言を介する依存である。
入口へ至る主要な手書きの経路を示し、生成された補助定理のすべての辺は展開しない。

```mermaid
flowchart LR
  Leaf[leaf_valid] --> Value[value_shape]
  NonToken[leaf_nontoken] --> Value
  Single[singleton_valid] --> Value
  Choices[choices_valid] --> Value
  Finish[finish_valid] --> Value
  Found[QuotedArgumentRules.value_found] --> Value
  Value --> Capture[capture_shape]
  Single --> Capture
  Choices --> Capture
  Finish --> Capture
  Capture --> Shape[I1_capture_shape]
  Shape --> Exists[I1_lower_singleton]
  Shape --> Exact[ArgumentLoweringCorrespondence.I1_capture_lower]
```

### 手書きの宣言

private 名も完全修飾名で示す。
内部の契約の前提と結論はリンク先から確認でき、公開入口には成功以外の条件を追加していない。

| 宣言 | 種類 |
| --- | --- |
| [`ArgumentLoweringCorrespondence.I1_capture_lower`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringCorrespondence.lean#L6) | 定理 |
| [`ArgumentLoweringShape.CaptureFields`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L101) | 定義 |
| [`ArgumentLoweringShape.I1_capture_shape`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L124) | 定理 |
| [`ArgumentLoweringShape.I1_lower_singleton`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L135) | 定理 |
| [`ArgumentLoweringShape.Valid`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L8) | 定義 |
| [`ArgumentLoweringShape.ValueFields`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L6) | 定義 |
| [`ArgumentLoweringShape.capture_shape`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L104) | 定理 |
| [`ArgumentLoweringShape.value_shape`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L72) | 定理 |
| [`_private.ArgumentLoweringShape.0.ArgumentLoweringShape.choices_valid`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L47) | 定理 |
| [`_private.ArgumentLoweringShape.0.ArgumentLoweringShape.finish_valid`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L62) | 定理 |
| [`_private.ArgumentLoweringShape.0.ArgumentLoweringShape.leaf_nontoken`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L26) | 定理 |
| [`_private.ArgumentLoweringShape.0.ArgumentLoweringShape.leaf_valid`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L12) | 定理 |
| [`_private.ArgumentLoweringShape.0.ArgumentLoweringShape.singleton_valid`](../../experiments/parser-fmt-proof/grammar/ArgumentLoweringShape.lean#L34) | 定理 |

### 生成された定理

20 本は再帰や分岐の展開などから生成される。
型と証明項を同じ対象に含め、完全修飾名を列挙する。

`ArgumentLoweringShape._auxLemma.1`

`ArgumentLoweringShape._auxLemma.2`

`_private.ArgumentLoweringShape.0.KeywordTrace.choices._eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.choices._eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.choices.match_1.eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.choices.match_1.eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.choices.match_2.eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.choices.match_2.eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.leaf.match_1.eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.leaf.match_1.eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.leaf.match_1.eq_3`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence._eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence._eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence._eq_3`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence.match_1.eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence.match_1.eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence.match_1.eq_3`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence.match_2.eq_1`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence.match_2.eq_2`

`_private.ArgumentLoweringShape.0.KeywordTrace.sequence.match_2.eq_3`

## 再現手順と保存した根拠

GHC 9.10.3、Lean 4.7.0 と peg-hs pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` を使う。
native のコンパイラーは peg-hs のビルド時と独立なので、PATH の GHC も固定する。
plan と package DB は読み取り専用で、登録やビルドは行わない。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
sh experiments/parser-fmt-proof/check-local.sh
```

新しい三ソースの fresh 検査と API の赤は `/private/tmp/golem-0351-argument-lowering-repo-cache-nov29/` に保存した。
局所の変異は `/private/tmp/golem-0351-argument-lowering-focus-nov29.{mjs,log}`、試作時の計算と反対例は `/private/tmp/golem-0351-argument-lowering-shape-trial-nov29/` にある。
環境調査は `/private/tmp/golem-0351-argument-lowering-survey-nov29/{run.sh,Inspect.lean,inspection.log,records.json,summary.json,details.json}` に保存した。
`sh run.sh > inspection.log 2>&1`、`node details.mjs` と `node summarize.mjs` で取得した。
生成された `_auxLemma` の公理の取得には `mkCIdent` を使い、調査用の別名や証明項の置き換えはしていない。

| ソース | SHA-256 |
| --- | --- |
| `ArgumentLoweringShape.lean` | `6d39345f02a78ea7cafbaaabb3b60c85612780bf46fdfff6b11234e8f61236fc` |
| `ArgumentLoweringShapeBoundary.lean` | `8bc775184a8b3bd1179ae4f48ab41968aae00de8151ec01452eb8ed8875dd13b` |
| `ArgumentLoweringCorrespondence.lean` | `69ef6dc8e0802604f64feabb16a5202db15e544afdde7f6040eb0ead84877da6` |

依存先を含めてビルドした同じ環境で次の Lean を実行すれば、宣言と公理、recursor の RHS を含む参照を再取得する。
既存 cache を違うソースで上書きしない。

```lean
import Lean
import ArgumentLoweringCorrespondence
open Lean Elab Command Meta
def handwritten : List String := ["ArgumentLoweringShape.ValueFields","ArgumentLoweringShape.Valid","ArgumentLoweringShape.leaf_valid","ArgumentLoweringShape.leaf_nontoken","ArgumentLoweringShape.singleton_valid","ArgumentLoweringShape.choices_valid","ArgumentLoweringShape.finish_valid","ArgumentLoweringShape.value_shape","ArgumentLoweringShape.CaptureFields","ArgumentLoweringShape.capture_shape","ArgumentLoweringShape.I1_capture_shape","ArgumentLoweringShape.I1_lower_singleton","ArgumentLoweringCorrespondence.I1_capture_lower"]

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
  let modules : List Name := [`ArgumentLoweringShape,`ArgumentLoweringCorrespondence]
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

## CI と未完了の範囲

証明の成否と反例、変異、Haskell と通常 fmt の対照はローカルで先に検査する。
既存 CI の検査は保つが、新しい専用 workflow や GHC 依存、予算の変更は加えない。
ローカル専用の AST 観測を CI でも検証したとは記録しない。

今回の一般定理はモデルでの Word と StringLit の位置引数の対応である。
非 token の全捕捉、本体の全 AST、原稿位置、全入力の受理と消去、通常 fmt と診断全体の一般保証は未完了のままである。
一つの対応を示しただけで root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体を完了にしない。
