# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 等号の実捕捉から文字と形を導く

この記録の入力 SHA と依存調査は checkpoint `d6b97dfead45a204cc442f0a07508dd0e7b9225a` のソースに対するものである。
他の増分を合わせたテスト登録と全検査は、[統合の記録](0351-success-contracts-integration-checks.md) に分ける。

## 対象と範囲

基準は `d013e6d638751e85e9a152d86d9a9b94a21d208d` と、この増分である。
実 `CstWrapper.project` による Eq の捕捉成功だけから、元入力が等号一文字と残入力の連結であり、fields が等号一文字を持つ Eq token 一個であることを導く。
fuel、入力と渡す子の列は任意であり、正規入力、十分な fuel、子の成功や欲しい形を追加の公開前提にしない。
既存の Eq の定理は等号で始まる正規入力と十分な fuel から成功を構成するもので、今回の成功からの向きとは区別する。
製品、公開 IR、SDK、CI の構成と予算は変えていない。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

## 実認識と token への接続

private の `raw_input` は、実 Generated の Eq の認識成功だけから `input = '=' :: rest` を導く。
fuel と入力を分け、実規則の一個のリテラルを既存の `PegModelTest.literal_total` で調べる。
入力が空の場合、文字が等号でない場合や fuel の不足は、成功の前提と実計算から内部で排除する。

公開の `I1_capture` は実 project を分け、同じ残入力を持つ実認識の成功を内部で取り出す。
Eq が token であり inline でないという実 metadata は内部で計算し、`CstWrapper.wrap_token` と `consumed_append` から fields の形を導く。
任意の渡された子の列に対して成立し、その子を caller が空に制限したものではない。
消費を空にしたり、残入力も消したりして一致と扱わない。
この接続は全 CST、Haskell の Lower と原稿位置、diagnostics、全 AST と通常 fmt の一般往復を証明するものではない。

## 手書きの定理

新しい本文一モジュールの、公開一本と private 一本の計二つの一般定理を調べた。
境界の無名の四式は、名前付き宣言の件数とは別に数える。

| 完全名 | 位置 | 前提と結論 |
| --- | --- | --- |
| `_private.EqCaptureShape.0.EqCaptureShape.raw_input` | [5 行](../../experiments/parser-fmt-proof/grammar/EqCaptureShape.lean#L5) | 実 Eq の認識成功だけから、入力が等号一文字と残入力の連結であることを導く。 |
| `EqCaptureShape.I1_capture` | [33 行](../../experiments/parser-fmt-proof/grammar/EqCaptureShape.lean#L33) | 任意の子の列を持つ実 Eq の捕捉成功だけから、入力の分解と等号 token 一個の形を導く。 |

## 赤、fresh な構築と計算変異

既存の CstWrapper だけを import した環境で、新 API が unknown identifier になる赤を確認した。
最初の試行は依存の CstWrapper 自体を見つけられず、その import の失敗を新 API の赤へ数えない。
正しい依存を読める環境で再確認した `/private/tmp/golem-0351-eq-capture-api-red-parent-clean-nov29.log` には新 API 一件だけの未定義を記録した。

実文法と Generated の SHA を確かめ、元のリポジトリの全依存を含む十モジュールを旧 olean なしで構築した。
一般二本と境界四式はローカル Lean 4.7.0 で成功した。
境界は一般適用、任意の子を無視して token を作る例、等号でない入力の不一致と fuel 不足である。

集中的な変異対照では `literal_total` の型と本文、CstWrapper の計算と汎用補題を原文のまま抽出した。
元の Generated と、Eq のリテラル一個だけを `=` から `:` へ変えた Generated の双方で、四つの依存をソースから構築した。
構築は計八回であり、元の全依存十モジュールの構築とは分ける。
元の最小依存では、原文の新証明と境界および実行対照が通ることを先に確かめた。
変異した計算はコンパイルを通る一方、同じ型と本文の新証明と実行対照は拒否された。
古い有限境界や正規入力の定理が先に失敗したことを、新しい証明の拒否へ数えない。
未知名、import、コンパイル不能と計算の深さの失敗も意味の拒否へ数えない。

変異では `:λ]` の先頭を消費して Eq token にコロンを入れ、`=λ]` は不一致となる。
四つの閉対照は、認識成功、コロンの token、等号の不一致と、元の入力が等号で始まらないことを別に確かめる。
証明の拒否一件、実行対照の拒否一件と成功する閉四式は別計数である。
局所検査器の実終了コードは 0 となった。
これは Lean の Generated モデルへの変異で、製品の Haskell の変異ではない。

## 公理と宣言

全対象は 16 定理と 12 定義の計 28 宣言で、axiom 宣言はない。
手書きは二定理で、生成 26 宣言は private の 14 定理と 12 定義である。
定義は safe 三個と unsafe 九個で、partial はない。
生成実行用の六個の `_cstage2` は Prop 判定を取得できず、non-Prop と推定せずに残した。
この取得不能は論理参照の欠落とは異なる。

全 16 定理の型、証明項、直接参照と `#print axioms` を環境から取得した。
`propext` だけを使う四本、`Quot.sound` だけを使う一本、公理なしの 11 本だった。
手書きの二本は `propext` だけを使い、`Classical.choice` への直接と間接の依存はない。
`propext` は命題の同値から等式を導く Prop の公理、`Quot.sound` は商の関係から等式を導く Prop の公理である。
いずれも環境では unsafe ではない。
独自の論理公理、`sorry`、`admit` と `sorryAx` の使用と間接依存はない。

型、証明項、定義と opaque の値、recursor の規則の右辺までたどった全定理の論理 closure は、992 定数と 25 モジュールだった。
unsafe 定義、partial 定義、unsafe axiom と欠けた参照は全てゼロだった。
生成実行用の unsafe 定義と、kernel の論理参照を区別する。

### 公理の依存図

矢印は公理から、推移的に利用する定理へ向ける。

```mermaid
flowchart LR
  P[propext] --> R[raw_input]
  P --> I[I1_capture]
  P --> G[生成されたrecognizeEnvの展開等式2本]
  Q[Quot.sound] --> E[生成されたList.isPrefixOf._eq_2]
  N[公理なし11本]
```

### 定理の依存図

手書きの二本と主な既存定理の、型と証明項から得た直接参照を示す。
生成を含む全参照は末尾のコードで取得する。

```mermaid
flowchart LR
  Literal[PegModelTest.literal_total] --> Raw[raw_input]
  Raw --> Capture[I1_capture]
  Wrap[CstWrapper.wrap_token] --> Capture
  Consumed[CstWrapper.consumed_append] --> Capture
```

### 生成定理の一覧

次の 14 本も型、証明項、公理と論理 closure の取得へ含めた。
認識の再帰、List.foldlM と List.isPrefixOf の展開と分岐などに由来する。
取得したソース位置はゼロであり、実在の行番号とは解釈しない。

- `_private.EqCaptureShape.0.List.foldlM._eq_1`
- `_private.EqCaptureShape.0.List.foldlM._eq_2`
- `_private.EqCaptureShape.0.List.foldlM.match_1.eq_1`
- `_private.EqCaptureShape.0.List.foldlM.match_1.eq_2`
- `_private.EqCaptureShape.0.List.isPrefixOf._eq_1`
- `_private.EqCaptureShape.0.List.isPrefixOf._eq_2`
- `_private.EqCaptureShape.0.List.isPrefixOf._eq_3`
- `_private.EqCaptureShape.0.List.isPrefixOf.match_1.eq_1`
- `_private.EqCaptureShape.0.List.isPrefixOf.match_1.eq_2`
- `_private.EqCaptureShape.0.List.isPrefixOf.match_1.eq_3`
- `_private.EqCaptureShape.0.PegModel.recognizeEnv._eq_1`
- `_private.EqCaptureShape.0.PegModel.recognizeEnv._eq_2`
- `_private.EqCaptureShape.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.EqCaptureShape.0.PegModel.recognizeEnv.match_1.eq_2`

## 入力と再現

| 入力 | SHA-256 |
| --- | --- |
| `EqCaptureShape.lean` | `168bae08f68c04fccf45383c044c31ba7e6e46af8482451b07c9f4e45b20df5e` |
| `EqCaptureShapeBoundary.lean` | `febfab76061c891267965f495dd0c84563845b1feb70f7f111f3e750e795b5aa` |
| `verify-eq-capture.mjs` | `d3d89a7a6670030aaedd7ded6531c983e8b54e014302b6e0097485c80c1a1b34` |
| `test.mjs` | `a3ffe45e545edf33fb8870b3fcb6136a400a37e8125b808fd4563d2b9f6e29b8` |

元の試作は `/private/tmp/golem-0351-eq-capture-trial-nov29` に保存した。
全依存の構築は `/private/tmp/golem-0351-eq-capture-original-fresh-nov29`、局所の変異対照は `/private/tmp/golem-0351-eq-capture-focus-nov29`、公理の調査は `/private/tmp/golem-0351-eq-capture-survey-nov29` に分けた。
単体の checkpoint 時点では全ハーネスと CI は未実行だった。
後続の合成後の全検査は、[統合の記録](0351-success-contracts-integration-checks.md) に分ける。
全ての AST、Haskell 本体、診断と通常 fmt の一般対応、root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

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
native のコンパイラーは PEG のバイナリーとは独立なので、GHC の PATH も固定する。
新しい本体の観測器や CI の依存を追加していない。

## 全宣言と依存取得の最小コード

同じソースから構築した環境で、型、証明項、直接参照と公理を取得する。
論理 closure は recursor の右辺も含む。
保存した全依存の構築先 `/private/tmp/golem-0351-eq-capture-original-fresh-nov29` を `LEAN_PATH` に指定して実行する。
この文書からコードを抽出して実行し、実終了コード 0 と元の調査出力への byte 一致を確認した。

```lean
import Lean
import EqCaptureShape
open Lean Elab Command Meta
def handwritten : List String := ["EqCaptureShape.raw_input","EqCaptureShape.I1_capture"]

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
  let modules : List Name := [`EqCaptureShape]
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
