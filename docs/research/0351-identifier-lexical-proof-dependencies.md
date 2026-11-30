# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 識別子の成功から字句条件を導く

この記録の入力 SHA と依存調査は checkpoint `a77f4e070` のソースに対するものである。
他の増分を合わせたテスト登録と全検査は、[統合の記録](0351-success-contracts-integration-checks.md) に分ける。

## 対象と範囲

基準は変数の捕捉と変換の保存済み増分 `284b5d3e2562abf996f2492b49c10ca6c8e5eb52` と、この変更である。
Lean 4.7.0 で、実 `ExprIdent` の認識成功と捕捉成功から、先頭と後続の文字の字句条件を導く。
そのために任意の文字クラスの繰り返しについて、消費した prefix の全ての文字が指定範囲に入る一般定理も追加する。
製品の parser、公開 IR、SDK、CI の構成と予算は変えていない。

既存の `ExpressionIdentTotal` は、正規な名前と区切り、十分な fuel から成功を構成する定理を持つ。
今回の公開前提は成功だけであり、正規な名前、十分な fuel、子の成功や望む字句条件を追加前提にしない。
この三本は、全 Haskell parser、全 AST と評価と通常 fmt の往復、原稿全体の diagnostics の一般証明ではない。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

## 文字クラスの繰り返し

`CharacterClassStar.Matches ranges c` は、文字のコードポイントが指定された範囲のいずれかに入ることを表す。
`I1_consumed_characters` は任意の grammar、env と fuel における `star (charClass ranges written)` の認識成功だけを前提とする。
入力を消費した prefix と残入力へ分解し、その prefix に含まれる全ての文字が `Matches` を満たすことを導く。
prefix の非空性や残入力の先頭が一致しないことまでは、この定理の結論に含めていない。

証明は fuel の帰納と入力の分解を使う。
先頭の文字クラスが不一致なら消費した prefix は空であり、一致するなら後続の繰り返しの成功へ帰納仮定を適用する。
この分解を欲しい前提として与えたものではない。

## 実識別子の先頭と後続

`ExprIdentLexicalSuccess.I1_recognition_lexical` は、実 `ExprIdent` の認識成功だけから `consumed input rest = initial :: tail` と字句条件を導く。
必須の先頭文字クラスから `ExpressionIdentTotal.starts initial = true` を導き、後続の繰り返しには最初の一般定理を適用する。
その結果から全ての後続文字について `ExpressionIdentTotal.continues c = true` を得る。
この二つは既存の字句の定義であり、新しく条件を緩めたものではない。

既存の `PegModelTest.class_total` と `CstWrapper.consumed_append` は再利用する。
fuel が不足した場合、空の入力と先頭の不一致は、成功の前提と実際の計算から内部で排除する。
捕捉への接続は、既存の `ExprIdentLoweringShape.I1_capture_shape` から単一 token の形を得て、捕捉計算の分岐から同じ fuel と残入力の認識成功を導く。
その認識結果へ字句条件の定理を適用する。

## 手書きの定理と定義

対象は `CharacterClassStar`、`ExprIdentLexicalSuccess` と `ExprIdentCaptureLexical` の三モジュールである。
公開の一般定理三本、公開定義一個と private 定義四個の計八宣言を調べた。
境界の三モジュールの十式は、対象の名前付き宣言の件数には含めない。

| 宣言 | 位置 | 前提と結論 |
| --- | --- | --- |
| `CharacterClassStar.I1_consumed_characters` | [9 行](../../experiments/parser-fmt-proof/grammar/CharacterClassStar.lean#L9) | 任意の grammar と env の文字クラスの繰り返しの認識成功から、消費した prefix の分解と全ての文字の範囲の一致を導く。 |
| `CharacterClassStar.Matches` | [6 行](../../experiments/parser-fmt-proof/grammar/CharacterClassStar.lean#L6) | 文字のコードポイントが指定した範囲のいずれかに入ることを表す。 |
| `ExprIdentCaptureLexical.I1_capture_lexical` | [7 行](../../experiments/parser-fmt-proof/grammar/ExprIdentCaptureLexical.lean#L7) | 捕捉成功だけから一個の識別子 token と、その先頭と後続の字句条件を導く。 |
| `ExprIdentLexicalSuccess.I1_recognition_lexical` | [12 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLexicalSuccess.lean#L12) | 実 ExprIdent 認識成功だけから、消費文字列の非空の分解と先頭と後続の字句条件を導く。 |
| `_private.ExprIdentLexicalSuccess.0.ExprIdentLexicalSuccess.continuing` | [8 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLexicalSuccess.lean#L8) | 実 ExprIdent の後続文字に許す範囲を表す。 |
| `_private.ExprIdentLexicalSuccess.0.ExprIdentLexicalSuccess.first` | [9 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLexicalSuccess.lean#L9) | 実規則の必須の先頭文字クラスを表す。 |
| `_private.ExprIdentLexicalSuccess.0.ExprIdentLexicalSuccess.leading` | [7 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLexicalSuccess.lean#L7) | 実 ExprIdent の先頭文字に許す範囲を表す。 |
| `_private.ExprIdentLexicalSuccess.0.ExprIdentLexicalSuccess.next` | [10 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLexicalSuccess.lean#L10) | 実規則の後続文字クラスを表す。 |

生成 57 宣言は公開四個と private 53 個で、再帰、分岐と計算の特殊化などに由来する。
全対象は定理 18 本と定義 47 個の計 65 宣言で、axiom 宣言はない。

## 公理と論理依存

全 18 定理の型、証明項、直接参照と `#print axioms` を環境から取得した。
`propext` と `Quot.sound` を使う三本、`propext` だけの四本、公理なしの 11 本だった。
`Classical.choice` への直接と間接の依存はない。
`propext` は命題の同値から等式を得る Prop の公理である。
`Quot.sound` は商の関係から商の等式を得る Prop の公理である。
この二つは環境では unsafe ではない。

独自の論理公理はなく、`sorry`、`admit` と `sorryAx` の使用と間接依存もない。
定義 47 個の内訳は safe 11 個、生成された unsafe 36 個で、partial はない。
手書きの五定義は全て safe である。

全定理の型と証明項から、定義と opaque の本体、recursor の規則の右辺までたどった和集合は 1,019 定数、32 モジュールだった。
unsafe 定義、partial 定義、unsafe axiom と欠けた参照は全てゼロだった。
生成実行用の `_cstage2` の 26 宣言について Prop 分類を取得できなかったことは、論理参照の欠落とは区別する。

### 公理の依存図

矢印は公理から推移的に利用する定理群へ向ける。

```mermaid
flowchart LR
  P[propext] --> Public[公開の一般定理3本]
  Q[Quot.sound] --> Public
  P --> Generated[生成定理4本]
  None[公理なしの生成定理11本]
```

### 定理と定義の依存図

実線は型か elaboration 後の証明項の、手書き宣言の直接参照である。
主な既存定理も示し、生成された全ての分岐と外部の経路は末尾のコードで取得する。

```mermaid
flowchart LR
  N0["CharacterClassStar.I1_consumed_characters"]
  N1["CharacterClassStar.Matches"]
  N2["ExprIdentCaptureLexical.I1_capture_lexical"]
  N3["ExprIdentLexicalSuccess.I1_recognition_lexical"]
  N4["ExprIdentLexicalSuccess.continuing"]
  N5["ExprIdentLexicalSuccess.first"]
  N6["ExprIdentLexicalSuccess.leading"]
  N7["ExprIdentLexicalSuccess.next"]
  N1 --> N0
  N3 --> N2
  N5 --> N3
  N7 --> N3
  N6 --> N3
  N1 --> N3
  N4 --> N3
  N0 --> N3
  N6 --> N5
  N4 --> N7
  Class["PegModelTest.class_total"] --> N3
  Consumed["CstWrapper.consumed_append"] --> N3
  Shape["ExprIdentLoweringShape.I1_capture_shape"] --> N2
```

## 赤、fresh な構築と変異

既存の依存だけを import した最小の `#check` で、新しい三 API が未定義になる赤を先に確認した。
`/private/tmp/golem-0351-identifier-lexical-api-red-nov29.log` に保存した。
元の実文法からの `Generated` と入力の SHA を照合し、リポジトリに配置したソースの全依存 18 モジュールを旧 olean なしで構築した。
公開三本と境界十件がローカル Lean で成功し、二つの計算変異では原文の新しい証明と実行対照が拒否された。

元の二つの本体へ `autoImplicit false` を明示した前後で、型、証明と公理の出力が byte 一致した。
元の版の SHA と型の記録も保存し、意図しない暗黙の変数の導入を防ぐ。

変異は `Generated` の実 `ExprIdent` の先頭文字の範囲へ数字を加える場合と、後続文字の範囲へハイフンを加える場合である。
元の `PegModel`、`starts` と `continues` の定義、繰り返しの新しい一般定理、token と inline の metadata は変更していない。
元の生成物と二つの変異で、計算と必要な依存を fresh に構築した。

集中的な対照では、元の `class_total` の型と証明全文、`CstWrapper` の計算と汎用補題、`ExpressionIdentTotal` の先頭と後続の定義を原文のまま抽出する。
元の `Generated` で原文の新しい定理が成功する対照の後、変異した計算のコンパイルは通り、同じ型と証明の実識別子の定理が拒否された。
古い有限境界と canonical の証明の失敗を、新しい定理の拒否には数えない。

実行対照と閉じた八式では、`0]` と `a-]` から非空の payload を消費する一方、先頭の `starts` または後続の `continues` が偽になることを確認した。
非空性だけでは字句の条件を保証できないことを区別する。
任意の文字クラスを扱う最初の一般定理は、元の条件と二変異の条件の三つで通る。
捕捉への薄い接続を、独立した三つ目の拒否とは数えていない。
未知名、import と計算の深さの失敗は、意味の拒否には数えない。
この変異はモデルの生成物への変更であり、製品の PEG の再生成や Haskell parser の変異とは数えない。

## 本体との境界と再現

この増分は、実 PEG モデルの規則の成功から字句条件を導くものである。
原稿全体の受理、Haskell の `Convert` と `Lower` 全体、原稿位置と diagnostics、全 AST と評価と通常 fmt の一般往復は未完了である。
新しい GHC の依存、本体の観測器と CI の構成は追加していない。
checkpoint `a77f4e070d9de2af39d9f21837175642b5d16ce7` の全ローカルハーネスは実終了コード 0 となった。
151 規則全て、未対応ゼロ、152 正例モジュール、406 変異、16 metadata 対照と 167 本体 parser 例を検査した。
ローカル専用の native 104 件、引数 60 件と runner 四件も成功し、全て skip はゼロだった。
実行前に固定した 259 入力の SHA は、終了後も全て一致した。

| 入力 | SHA-256 |
| --- | --- |
| `CharacterClassStar.lean` | `15c0bf99664064006854b425b7b56ce5b4d144708ad9accea412748093c5409f` |
| `CharacterClassStarBoundary.lean` | `9a87489cb4b952049344006950d96886c083870ffa07cb5895dfada6f2d0245a` |
| `ExprIdentLexicalSuccess.lean` | `c45650893520243ba0ca7642149df1b2705dfcc836438d594729b4c302819299` |
| `ExprIdentLexicalSuccessBoundary.lean` | `27642661992a3dad4b2b5a03ba3ab59897164994bd9ff4f560b871f3e9b7e53f` |
| `ExprIdentCaptureLexical.lean` | `9c2ee8bd00fb3a9e2d2ceffbffa4de822ad78de84986054ec542d50a7a70dec9` |
| `ExprIdentCaptureLexicalBoundary.lean` | `e92c3b0f2ecfda7ff4bcbcf125193b2b14c171389b94e62b6caf5bd38739de52` |
| `verify-identifier-lexical.mjs` | `3571e007e1b835f62910eacb8e931878b227ccf6bb495700321bf416867f2459` |
| `test.mjs` | `ef72e4c4e9bd708e45a5e26ce27a0bde4da2a849c9125916e84e1a622f23b58a` |

元の試作、型の対応と変異は `/private/tmp/golem-0351-exprident-lexical-trial-nov29` に保存した。
リポジトリのソースの fresh な局所実行は `/private/tmp/golem-0351-identifier-lexical-focus-nov29`、三モジュールの調査は `/private/tmp/golem-0351-identifier-lexical-survey-nov29` に分けた。
局所検査器は六モジュール、二つの意味変異と実行対照、八つの閉対照、三条件の繰り返しの定理を含み、実終了コード 0 となった。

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
native parser のコンパイラーは PEG のバイナリーとは独立なので、GHC 9.10.3 の `PATH` も固定する。

## 生成定理の一覧

生成定理 15 本の完全名を、再帰、分岐と計算の特殊化などに由来するものとして環境から取得した。
これらも型、証明項と公理の調査へ含めた。

- `_private.CharacterClassStar.0.PegModel.recognizeEnv._eq_1`
- `_private.CharacterClassStar.0.PegModel.recognizeEnv._eq_2`
- `_private.CharacterClassStar.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.CharacterClassStar.0.PegModel.recognizeEnv.match_1.eq_2`
- `_private.CharacterClassStar.0.PegModel.runSequence.match_3.eq_1`
- `_private.CharacterClassStar.0.PegModel.runSequence.match_3.eq_2`
- `_private.CharacterClassStar.0.PegModel.runSequence.match_3.eq_3`
- `_private.ExprIdentLexicalSuccess.0.List.foldlM._eq_1`
- `_private.ExprIdentLexicalSuccess.0.List.foldlM._eq_2`
- `_private.ExprIdentLexicalSuccess.0.List.foldlM.match_1.eq_1`
- `_private.ExprIdentLexicalSuccess.0.List.foldlM.match_1.eq_2`
- `_private.ExprIdentLexicalSuccess.0.PegModel.recognizeEnv._eq_1`
- `_private.ExprIdentLexicalSuccess.0.PegModel.recognizeEnv._eq_2`
- `_private.ExprIdentLexicalSuccess.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.ExprIdentLexicalSuccess.0.PegModel.recognizeEnv.match_1.eq_2`

## 全宣言と公理取得の最小コード

同じソースから構築した環境で、全対象の型、証明項、直接参照と公理を取得する。
論理 closure は定義と opaque の本体、recursor の規則の右辺まで含む。
この文書からコードを抽出して実行し、実終了コード 0 と元の調査出力との byte 一致を確認した。

```lean
import Lean
import CharacterClassStar
import ExprIdentLexicalSuccess
import ExprIdentCaptureLexical
open Lean Elab Command Meta
def handwritten : List String := ["CharacterClassStar.Matches","CharacterClassStar.I1_consumed_characters","ExprIdentLexicalSuccess.leading","ExprIdentLexicalSuccess.continuing","ExprIdentLexicalSuccess.first","ExprIdentLexicalSuccess.next","ExprIdentLexicalSuccess.I1_recognition_lexical","ExprIdentCaptureLexical.I1_capture_lexical"]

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
  let modules : List Name := [`CharacterClassStar,`ExprIdentLexicalSuccess,`ExprIdentCaptureLexical]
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
