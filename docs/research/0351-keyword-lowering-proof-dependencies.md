# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): キーワード引数の捕捉と AST の対応

## 対象と範囲

基準は `ce4d0941ef9c174ed15f4d4fd587d95904e09490` と、この変更である。
Lean 4.7.0 で、実際の文法から生成した PEG モデルの捕捉と、キーワード引数の AST への変換を接続した。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品の parser、公開 IR、CI の構成と予算は変えていない。

[位置引数の対応](0351-argument-lowering-proof-dependencies.md) は、値一つの捕捉と変換を扱う。
今回は `KeywordArgument` と `KwArg` の計算が成功した場合に、名前と値の両方が変換後に保たれることを示す。
任意の入力が成功するという全域性や、Haskell の変換関数全体との一般的な同値は主張しない。

## 前提と結論

`Fields` は、捕捉した一個の `KeywordArgument` ノードが、名前の `Word`、区切りの `Eq`、値一個を持つという述語である。
値は `Word` か `StringLit` である。
`Corresponds` は、この捕捉と変換後の名前と値の対応を表す。
`Word` の文字列はそのまま、`StringLit` の文字列は既存の `unquote` の結果へ対応する。

公開した対応定理の前提は、その入口の計算が捕捉に成功したことである。
子の捕捉の形や子の変換の成功を公開前提には置かない。
生成した文法の選択肢と token のフラグを展開して、値の形を `ArgumentLoweringShape.value_shape` から導く。
名前と区切りは `leaf_fields` が token の捕捉から導く。
区切りの捕捉文字列は常に一文字の `=` だとは主張しない。

`Valid` は計算が失敗やエラーの場合には真となる述語である。
したがって形の定理だけから受理の成功は得られない。
`KwArg` の splat など、モデルが扱わずエラーになる経路も、この定理で受理したとは扱わない。
生成文法の認識、捕捉、変換後の AST を一つの命題として混同しない。

## 定理と定義

対象は `KeywordLoweringShape` だけで、境界ファイルの六式は含めない。
手書きの一般定理は公開四本と private 二本、述語の定義は二つである。
生成 15 定理と 16 定義を加えると、21 定理と 18 定義、計 39 宣言となる。
生成 31 宣言はすべて private で、分岐の等式と計算の展開などに由来する。

| 宣言 | 位置 | 前提と結論 |
| --- | --- | --- |
| `Fields` | [7 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L7) | 捕捉した名前と区切りと値の形。 |
| `leaf_fields` | [12 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L12) | token フラグと捕捉成功から、一個の token と消費文字列を導く private 補題。 |
| `keyword_shape` | [27 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L27) | 任意の入力と fuel の計算について `Valid Fields` を示す。 |
| `kwarg_shape` | [72 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L72) | `KwArg` の計算について同じ形を示す。 |
| `Corresponds` | [105 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L105) | 捕捉した名前と値、変換後の名前と値の対応。 |
| `lower_corresponds` | [114 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L114) | 成功結果と内部で導いた形から、対応を導く private 補題。 |
| `I1_keyword` | [128 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L128) | 捕捉成功だけから、残入力も含む名前と値の対応を導く。 |
| `I1_kwarg` | [135 行](../../experiments/parser-fmt-proof/grammar/KeywordLoweringShape.lean#L135) | `KwArg` の捕捉成功だけから同じ対応を導く。 |

公開名の接頭辞は `KeywordLoweringShape.` である。
private 二本の完全名の接頭辞は `_private.KeywordLoweringShape.0.KeywordLoweringShape.` である。
生成名と全宣言の型、証明項、直接参照は末尾の取得コードで列挙する。

## 公理と論理依存

全 21 定理について `#print axioms` を取得した。
標準三公理を使う四本、`propext` だけの一本、公理なしの 16 本である。
`propext` は命題の同値から等式を、`Quot.sound` は商の関係から等式を得る。
`Classical.choice` は非空の型から値を選ぶ、Prop ではない標準公理である。
三公理はいずれも環境では unsafe ではない。

独自の公理はない。
`sorry`、`admit` と `sorryAx` の使用も間接依存もない。
18 定義のうち safe は六個、unsafe は生成された 12 個で、partial はない。
生成実行用の `_obj` の型分類が取得できなかった八件は、論理 closure の欠落とは分ける。

定理の型と証明項から、定義と opaque の本体、recursor の規則の右辺までたどった和集合は 1,170 定数だった。
unsafe 定義、partial 定義、unsafe axiom と欠けた参照はすべてゼロだった。
実行のために生成された宣言の安全性と、カーネルが確認する論理依存を区別する。

### 公理の依存図

矢印は公理から、それを推移的に使う定理へ向ける。

```mermaid
flowchart LR
  P[propext] --> Three[標準三公理4本]
  Q[Quot.sound] --> Three
  C[Classical.choice] --> Three
  P --> OnlyP[propextだけ1本]
  None[公理なし16本]
```

### 定理の依存図

実線は型か elaboration 後の証明項の直接参照である。
主要な経路を示し、標準の等式操作と生成定理の全辺は省略する。

```mermaid
flowchart LR
  Leaf[leaf_fields] --> Shape[keyword_shape]
  Value[ArgumentLoweringShape.value_shape] --> Shape
  Shape --> KwShape[kwarg_shape]
  Shape --> Keyword[I1_keyword]
  KwShape --> Kwarg[I1_kwarg]
  Lower[lower_corresponds] --> Keyword
  Lower --> Kwarg
```

## 赤と変異の対照

新しい API がない赤を先に保存し、本体と六つの境界式を fresh な依存環境で確認した。
リポジトリの文法から再生成した `Generated` と対応する依存 29 モジュールをローカル Lean で構築した。
外部の試作とリポジトリの新しい二ファイルは byte 一致し、公理調査の出力も再取得して一致した。

三つの計算変異は、捕捉の子を捨てる、変換後の名前を空にする、変換後の値を空の `Word` にする、である。
元の計算と各変異は、古い標準例の証明から分けた fresh な環境で構築する。
計算モジュールのコンパイルが通った後に、新しい対応定理が拒否することを確かめる。
未知名や import、構文や計算の深さの失敗を意味の拒否に数えない。

名前だけや値だけを変えても、捕捉の形は変わらない。
この二変異では元の形の命題と証明が通ることも別に確認する。
したがって形の保証と、名前と値が正しいという対応の保証を区別する。
元の計算には成功する同じ入力の実行対照があり、三変異ではそれぞれ異なる捕捉、名前、値のエラーで拒否する。

最初の統合試行では、実行対照のコンストラクターの修飾が足りず失敗した。
これは意味の拒否ではなく、正しい完全名へ直してから全対照を再実行した。
`verifyKeywordLowering` は二モジュール、意味変異三件、実行対照三件、形だけの対照二件で実終了コード 0 となった。
既存の `verifyKwArg` と位置引数の `verifyArgumentLowering` も同じ focused 実行で成功した。

## 本体の変換との境界

Haskell の `Lower.arguments` はキーワード引数から名前と値を取り出す。
値は `Word` の文字列を保持し、`StringLit` には既存の `unquote` を使う。
この増分はその形を Lean の捕捉モデルへ接続するが、Haskell の任意の入力との一般的な同値は未証明である。
位置情報、全 CST のタグ、全 AST、評価と整形の一般往復も未完了である。
既存の本体との有限比較を、今回の新しい一般定理の件数には加えない。

先行する Reader の増分 `4232c001a358eaa424e1fe8fef4fef1ecfaffad9` を通常マージし、統合版 `54a5e287952d41850e34b8b901621d457cf1b9b5` を保存した。
統合後に 44 モジュールを fresh に構築し、位置引数とキーワード引数、認識成功の三つの focused 検査は実終了コード 0 となった。
対象三組の依存調査も再取得し、元の調査出力とそれぞれ byte 一致した。
全ハーネスはローカルで実終了コード 0 となった。
151 規則で未対応選択肢ゼロ、正例の証明モジュール 134 個、変異 398 件、metadata 対照 16 件、本体 parser 167 例を検査した。
ローカル専用の本体 AST と fmt の 104 テスト、引数の 60 テスト、観測器を漏らさず実行する四つのテストも成功し、失敗と skip はゼロだった。
前後で形式的な検査の入力と文法、環境ファイルと CLI の計 239 個の SHA はすべて一致した。
新しい証明の成否はローカルで先に確定し、CI の構成と必須検査には手を加えない。

## 再現と保存先

再現には GHC 9.10.3、Lean 4.7.0、peg-hs pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` を使う。
native parser のコンパイラーは `PATH` 上の GHC を使うため、PEG の実行ファイルとは別に固定する。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
node /private/tmp/golem-0351-keyword-lowering-focus-retry-nov29.mjs
```

API の赤と依存の構築は `/private/tmp/golem-0351-keyword-lowering-repo-cache-nov29` に保存した。
最初の実行対照の失敗と修復後のログは `/private/tmp/golem-0351-keyword-lowering-focus-nov29.log` と `/private/tmp/golem-0351-keyword-lowering-focus-retry-nov29.log` である。
公理調査は `/private/tmp/golem-0351-keyword-lowering-survey-nov29` に取得コード、実出力、JSON と SHA を保存した。
リポジトリの依存環境での再取得は `/private/tmp/golem-0351-keyword-lowering-repo-inspect-nov29.log` で、元の出力と byte 一致した。

| 入力 | SHA-256 |
| --- | --- |
| `KeywordLoweringShape.lean` | `7a63100f984017b3d5be231427d0f478ef1766439a435cb64cecdc46f9cbebc6` |
| `KeywordLoweringShapeBoundary.lean` | `ecf789691345d91311d1e34c3571cc4783a03afa061aa6814a8be0c994b1e682` |

## 生成定理の一覧

次の 15 本は、対象モジュールをビルドした環境に生成された定理の完全名である。
分岐の等式、再帰の展開と特殊化した計算の補助定理に由来する。
手書きの一般定理と同じく型と証明項、公理依存を取得対象に含めた。

- `_private.KeywordLoweringShape.0.KeywordTrace.choices._eq_1`
- `_private.KeywordLoweringShape.0.KeywordTrace.choices._eq_2`
- `_private.KeywordLoweringShape.0.KeywordTrace.choices.match_1.eq_1`
- `_private.KeywordLoweringShape.0.KeywordTrace.choices.match_1.eq_2`
- `_private.KeywordLoweringShape.0.KeywordTrace.choices.match_2.eq_1`
- `_private.KeywordLoweringShape.0.KeywordTrace.choices.match_2.eq_2`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence._eq_1`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence._eq_2`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence._eq_3`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence.match_1.eq_1`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence.match_1.eq_2`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence.match_1.eq_3`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence.match_2.eq_1`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence.match_2.eq_2`
- `_private.KeywordLoweringShape.0.KeywordTrace.sequence.match_2.eq_3`

統合後の局所検査は `/private/tmp/golem-0351-merged-correspondence-focus-nov29/{build.log,run.log}`、全検査は `/private/tmp/golem-0351-correspondence-full-nov29.{sh,log}` に保存する。
固定した入力は `/private/tmp/golem-0351-correspondence-frozen-inputs-nov29.json` にある。

## 全宣言と公理取得の最小コード

次のコードは、同じ入力で構築した環境から全 39 宣言を列挙する。
全定理の型と証明項、直接参照、公理と論理 closure も取得する。
この文書から抽出してリポジトリの依存環境で再実行し、実終了コード 0 と元の出力との byte 一致を確認した。

```lean
import Lean
import KeywordLoweringShape
open Lean Elab Command Meta
def handwritten : List String := ["KeywordLoweringShape.Fields","KeywordLoweringShape.leaf_fields","KeywordLoweringShape.keyword_shape","KeywordLoweringShape.kwarg_shape","KeywordLoweringShape.Corresponds","KeywordLoweringShape.lower_corresponds","KeywordLoweringShape.I1_keyword","KeywordLoweringShape.I1_kwarg"]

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
  let modules : List Name := [`KeywordLoweringShape]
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
