# 変数パスの全名前の字句条件を導く証明と依存関係

この記録の依存件数と入力の版は、`777f39e3a` から `c677ceb17` の全名前の字句条件の増分を指す。
数値の捕捉と生の認識の接続を合わせた検証は、[数値と名前の接続の記録](0351-number-and-name-lowering-proof-dependencies.md) に示す。
ここでの `test.mjs` の SHA-256 は元の版を保ち、組み合わせた版の登録と入力の SHA-256 は後続の記録で区別する。

## 対象と基準

この記録は、変数パスの捕捉が成功したとき、選ばれた全ての名前が既存の識別子の字句条件を満たすことを調べる。
基準は main `2109c6169c328bc8ecef183c930133a26d706810` と、この変更の `VarPathNameInvariant.lean`、`VarPathLexicalInvariant.lean` である。
Lean 4.7.0 の環境で型、証明項、公理、直接参照と論理依存を取得した。

既存の [全名前の非空性](0351-varpath-all-nonempty-proof-dependencies.md) は、名前の文字列が空でないことを示す。
この増分では、先頭文字と継続文字の条件を満たす既存の `VarPathLexical.Name` の値を、各文字列に対応させる。
`VarPathLexical.lean` の従来の定理は、字句条件を満たす名前から構成した入力を扱う。
今回の定理は、実際の `VarPathTrace.capture` の成功だけから名前の字句条件を導く。

## 前提と結論

`VarPathNameInvariant.I1_names_property` は、葉の捕捉が返す名前に任意の述語 `P` が成り立つなら、変数パス全体が返す全名前にも `P` が成り立つことを示す。
この補助定理では、葉 `ExprIdentTrace.capture` の成功に対する契約を前提に置く。
変数パス全体についての結論を前提には置かない。
元の `VarPathTraceModel` の計算は変更せず、順序付き選択、列、繰り返しと trivia に沿って葉の契約を伝播する。

`VarPathLexicalInvariant.I1_all_names_lexical` の前提は `VarPathTrace.capture fuel input = .ok (some (rest,fields))` だけである。
結論は、`VarPathTrace.names fields` の各 `name` について、`VarPathLexical.chars good = name` となる `good : VarPathLexical.Name` が存在することである。
葉の契約は既存の `ExprIdentCaptureLexical.I1_capture_lexical` から内部で導く。
`Supported`、子の捕捉成功、入力の正規形、fuel の下限、全体の字句条件を、この最終定理の前提には置かない。

`Name` は先頭文字が `ExpressionIdentTotal.starts` を満たし、残りの各文字が `ExpressionIdentTotal.continues` を満たす値である。
この型だけで予約語の除外、原稿全体の受理、実装の全 AST との一致は表さない。
内部の `Excluded P` は捕捉失敗とエラーで `True` とする部分正当性の述語であり、任意の入力が成功するという保証ではない。

## 公理と宣言

対象の環境には 40 定理と 34 定義があった。
手書きの一般定理は公開 2 本と private 10 本であり、残る 28 定理は elaboration が生成した補助と計算の等式である。
対象内で宣言した公理は 0 個である。

| 公理 | 宣言元と意味 | 対象の定理数 |
| --- | --- | --- |
| `propext` | Lean の論理的に同値な命題の等しさ | 18 |
| `Classical.choice` | Lean の非空な型からの選択関数 | 4 |
| `Quot.sound` | Lean の商の同値関係から商の等しさを導く原理 | 4 |

各定理の `#print axioms` では、三公理の全てに依存するものが 4 本、`propext` だけが 14 本、公理依存なしが 22 本だった。
`Classical.choice` 自体は値を返す関数であり、その型を命題と分類していない。
新しい公理や `sorryAx` への依存はない。

定義は safe 11 個と生成された unsafe 23 個であり、partial は 0 個だった。
対象 40 定理の型と証明項から、定義、opaque の本体と recursor の規則の右辺を再帰的に調べた論理依存は 1,182 定数だった。
その中の unsafe、partial、unsafe axiom、取得できない定数はいずれも 0 個である。
生成された実行用の unsafe 定義と、定理の論理依存は区別する。

## 手書き定理の一覧

private 名は Lean の環境で得た完全名を示す。
ソースの位置はこの増分の二つのモジュールを指す。

| 完全名と位置 | 前提と結論 |
| --- | --- |
| [`VarPathLexicalInvariant.I1_all_names_lexical`](../../experiments/parser-fmt-proof/grammar/VarPathLexicalInvariant.lean#L8) | 変数パスの捕捉成功から全名前の字句条件を導く。 |
| [`VarPathNameInvariant.I1_names_property`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L211) | 葉の契約と全体の捕捉成功から全名前に述語を伝播する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.actual_supported`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L137) | 取り込んだ実規則が対応する式から構成される。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.append_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L78) | 先行する捕捉片と後続結果の名前の述語を連結へ保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.choices_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L116) | 各選択肢の部分正当性を順序付き選択へ保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.filterMap_append`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L27) | 任意の射影の filterMap は連結を保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.lower_append`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L36) | 名前の射影は捕捉片の連結を保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.mem_append`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L15) | 連結への所属から左右いずれかへの所属を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.project_good`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L40) | 葉の契約から ExprIdent と Dot の射影の部分正当性を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.readExpr_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L157) | 対応する式の全 fuel 帰納で葉の契約を保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.sequence_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L97) | 各子の部分正当性から列全体の部分正当性を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.trivia_good`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L65) | trivia の捕捉は名前を追加しない。 |

## 依存関係

公理の図は推移的な依存を表す。
矢印は依存先から利用する定理へ向ける。

```mermaid
flowchart LR
  P[propext] --> G[I1_names_property]
  C[Classical.choice] --> G
  Q[Quot.sound] --> G
  P --> L[I1_all_names_lexical]
  C --> L
  Q --> L
```

次の図は入口に関係する主要な経路を示す。
実線は elaboration 後の型または証明項に現れた直接参照であり、図にない生成補助定理も取得対象に含む。

```mermaid
flowchart LR
  Leaf[ExprIdentCaptureLexical.I1_capture_lexical] --> Final[I1_all_names_lexical]
  Generic[I1_names_property] --> Final
  Supported[actual_supported] --> Generic
  Read[readExpr_excluded] --> Generic
  Node[CstWrapper.wrap_node] --> Generic
  Project[project_good] --> Read
  Trivia[trivia_good] --> Read
  Seq[sequence_excluded] --> Read
  Choice[choices_excluded] --> Read
  Append[append_excluded] --> Read
  Append --> Seq
  Mem[mem_append] --> Append
  Lower[lower_append] --> Append
  Filter[filterMap_append] --> Lower
  NoNames[TriviaIdentifierExclusion.I1_capture] --> Trivia
  Token[CstWrapper.wrap_token] --> Project
```

## ローカルの検査と未完了の範囲

新しい二つの API が欠けている状態で、未知の識別子だけによる失敗 2 件を先に確認した。
その後、依存 32 モジュールと新しい 3 モジュールを fresh な環境で構築し、Lean 4.7.0 の実終了コード 0 を確認した。
境界 4 件は一般定理の任意引数での適用、一つの名前、二つの名前、数字から始まる入力の捕捉失敗である。

新しい portable verifier は依存を含む 35 モジュールを fresh に構築し、実終了コード 0 で終わった。
変数パス側が返す各名前へ数字の先頭文字を付ける変更と、ハイフンの末尾文字を付ける変更を、別々の環境で検査した。
元の `VarPathTraceModel` のコピーだけを変更し、単体の `ExprIdentCaptureLexical` のソースは変更せず、両環境で再構築に成功した。
元の generic な証明は両変更で拒否され、同じ入力の計算結果も字句条件の違反を検出した。
薄い最終定理の構築不能を、追加の独立した拒否には数えない。

閉じた対照は各変更で 4 件ずつである。
単体の捕捉結果、変数パスの変更後の名前、全名前が非空のままであること、全名前の字句条件が偽になることを分けて確かめた。
既存の非空性の証明自体を変更後の計算でも再証明したとは主張しない。
最初の verifier 実行は観測用コードの import 不足で失敗したため、計算変異の拒否として数えず、明示 import の追加後に fresh な全検証をやり直した。

全ローカルハーネスは `777f39e3a` のソースで実終了コード 0 だった。
151 規則、未対応 0、正例 165 モジュール、変異 413 件、metadata の対照 16 件と実装パーサー例 167 件を検査した。
local 専用の native 104 件、引数 60 件、runner 4 件も全て成功し、失敗と skip は 0 件だった。
開始前に固定したソースと read-only な runtime の 277 入力の SHA-256 は、終了後も全て一致した。
この全実行結果は、CI での新しい測定を完了したことを示さない。

この増分はモデル上で捕捉が成功した名前の字句条件を証明する。
本体の Haskell の変換全体、全 AST、原稿位置、通常 fmt と評価の一般往復、および root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
既存の local 専用 native 観測器と既存 CI の検査範囲は保ち、CI がその観測器まで保証したとは扱わない。

## `sorry` と調査できなかった範囲

対象の二モジュールに証明の `sorry`、`admit`、`sorryAx` の直接呼び出しはない。
全 40 定理の公理依存にも `sorryAx` はなかった。
型、証明項、直接参照と 1,182 定数の論理依存は取得済みであり、生成された実行用定義の正しさや Haskell 全 AST への一般対応は、この調査で証明していない。

## 生成定理の一覧

28 定理は、分岐と再帰の計算の等式、`simp` などの elaboration で導入された補助に由来する。
全てを型、証明項、公理と論理依存の取得に含めた。

- `VarPathLexicalInvariant._auxLemma.1`
- `VarPathLexicalInvariant._auxLemma.2`
- `VarPathNameInvariant._auxLemma.1`
- `VarPathNameInvariant._auxLemma.2`
- `_private.VarPathNameInvariant.0.CstWrapper.project.match_1.eq_1`
- `_private.VarPathNameInvariant.0.CstWrapper.project.match_1.eq_2`
- `_private.VarPathNameInvariant.0.CstWrapper.project.match_1.eq_3`
- `_private.VarPathNameInvariant.0.List.filterMap._eq_1`
- `_private.VarPathNameInvariant.0.List.filterMap._eq_2`
- `_private.VarPathNameInvariant.0.List.foldlM._eq_1`
- `_private.VarPathNameInvariant.0.List.foldlM._eq_2`
- `_private.VarPathNameInvariant.0.List.foldlM.match_1.eq_1`
- `_private.VarPathNameInvariant.0.List.foldlM.match_1.eq_2`
- `_private.VarPathNameInvariant.0.List.isEmpty.match_1.eq_1`
- `_private.VarPathNameInvariant.0.List.isEmpty.match_1.eq_2`
- `_private.VarPathNameInvariant.0.PegModel.foldChoice.match_1.eq_1`
- `_private.VarPathNameInvariant.0.PegModel.foldChoice.match_1.eq_2`
- `_private.VarPathNameInvariant.0.VarPathTrace.readExpr._eq_1`
- `_private.VarPathNameInvariant.0.VarPathTrace.readExpr._eq_2`
- `_private.VarPathNameInvariant.0.VarPathTrace.readExpr.match_2.eq_1`
- `_private.VarPathNameInvariant.0.VarPathTrace.readExpr.match_2.eq_2`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence._eq_1`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence._eq_2`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence.match_1.eq_1`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence.match_1.eq_2`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence.match_1.eq_3`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence.match_2.eq_1`
- `_private.VarPathNameInvariant.0.VarPathTrace.sequence.match_2.eq_2`

## 再現する環境

試作と API の赤は `/private/tmp/golem-0351-varpath-lexical-trial-nov29` に保存した。
親の API の赤は `/private/tmp/golem-0351-all-lexical-parent-api-red-nov29.log` である。
型、証明項、公理、直接参照と論理依存の取得は `/private/tmp/golem-0351-all-lexical-survey-nov29` に保存した。

全ローカル検査はリポジトリのルートで次の環境を指定して実行する。
PEG の pin は `4b4adc7046a14d18c8eec711f18dbcaa9b059cca`、コンパイラーは GHC 9.10.3 である。
native parser のコンパイラーは PEG のバイナリーとは独立なので、`PATH` でも版を固定する。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

## 宣言と依存を取得するコード

以下は対象モジュールを構築した同じ環境で実行する。
private と生成宣言を含む全対象定理の公理と、型、証明、定義、opaque と recursor の右辺を再帰的に取得する。
この文書からコードを抽出し、実終了コード 0 と元の調査出力との byte 一致を確認した。

```lean
import Lean
import VarPathNameInvariant
import VarPathLexicalInvariant
open Lean Elab Command Meta
def handwritten : List String := ["VarPathNameInvariant.Good","VarPathNameInvariant.Excluded","VarPathNameInvariant.mem_append","VarPathNameInvariant.filterMap_append","VarPathNameInvariant.lower_append","VarPathNameInvariant.project_good","VarPathNameInvariant.trivia_good","VarPathNameInvariant.append_excluded","VarPathNameInvariant.sequence_excluded","VarPathNameInvariant.choices_excluded","VarPathNameInvariant.actual_supported","VarPathNameInvariant.readExpr_excluded","VarPathNameInvariant.I1_names_property","VarPathLexicalInvariant.I1_all_names_lexical"]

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
  let modules : List Name := [`VarPathNameInvariant,`VarPathLexicalInvariant]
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

## 調査した入力の版

| 入力 | SHA-256 |
| --- | --- |
| `VarPathNameInvariant.lean` | `59e337ae217b88ef632d937fff0438de7fa6d2e5ef823799715ff944c87c1948` |
| `VarPathLexicalInvariant.lean` | `fb3db45971252868d7a095d62fb3d6b06aa72ee132a7bc60a8abccaa8dd35ed9` |
| `VarPathLexicalInvariantBoundary.lean` | `482baa21ae4e8472df2e127662b27cf79d4881eee9e0d62672dd6c0cfed7e2dd` |
| `verify-varpath-lexical.mjs` | `40b12af411c4588bdc99a23927740b6593f4b01692e21d08548ea6d569f84a18` |
| `test.mjs` | `95a589dbf54c47510e7c0202d5fbf0b81eff5ce98f0d3524e791bf6d4847d626` |
