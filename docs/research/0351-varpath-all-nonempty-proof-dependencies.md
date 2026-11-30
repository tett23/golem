# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 変数パスの全ての名前の非空性

この記録の入力 SHA と依存調査は checkpoint `f5dc3dae1c6afdcd64200748e9ad1519f9092bb1` のソースに対するものである。
他の増分を合わせたテスト登録と全検査は、[統合の記録](0351-success-contracts-integration-checks.md) に分ける。

## 対象と範囲

基準は単一識別子の保存済み増分 `9df65f1f97da79757ae4387ba3f63bf8c05cb532` と、この変更である。
Lean 4.7.0 で変数パスの全ての名前の payload が非空であることを導き、既存の生の認識と名前の変換の定理へ接続する。
今回の一般定理は 12 本で、公開二本と private 十本である。
前段の [単一識別子](0351-exprident-payload-nonempty-proof-dependencies.md) の二本は再実装せず、その結論を再利用する。
製品の parser、公開 IR、SDK、CI の構成、予算とコミット済み ADR の本文は変えていない。

名前の列に要素があることと、各要素の文字列が空でないことは異なる。
`[[]]` や `[[],[]]` は空の列ではないが、空の payload を含む。
前段の `VarPathNonemptyNames` が扱う列の非空性だけから、今回の結論を得たとは扱わない。

## 成功から各 payload の条件を導く

private な `Good` は、直接の `ExprIdentTrace.lower` が選ぶ全ての名前の payload が非空であることを表す。
private な `Excluded` は捕捉成功時に `Good`、エラーと不一致では真となる。
公開の `I1_all_names_nonempty` は捕捉成功を明示的に前提とし、この部分正当性を無条件の認識の一致へ読み替えない。

`Dot` は名前として選ばれず、`ExprIdent` の非空性は既存の単一識別子の一般定理から得る。
式中の空白とコメントは、既存の `TriviaIdentifierExclusion.I1_capture` から直接の名前の射影が空であることを使う。
子の結果の形と非空性を新しい公開前提には置かない。

列の連結、列の計算、選択と繰り返しによる条件の保存を示し、`Supported` な式について fuel について帰納する。
`readExpr_excluded` の内部の前提は `Supported` であり、任意の未知の参照を認める一般定理ではない。
実 `VarExpr` がこの範囲に入ることは `actual_supported` で内部から導く。
最後に実際の node の包みと名前の射影を分解して、捕捉成功だけから全ての選ばれる名前の非空性を導く。

## 生の認識と変換用の名前への接続

`VarPathNonemptyLowering.I1_recognition_nonempty_lowering` の唯一の公開前提は、任意 fuel の実 PEG モデルの `VarExpr` の認識成功である。
既存の `VarPathRecognitionLowering` から同じ fuel と残入力の捕捉成功、一個の `VarExpr` node と変換用の名前の射影の一致を得る。
既存の名前の列の非空性と今回の全要素の非空性を適用し、変換用の名前の列が空でなく、各 payload も非空であることへ接続する。
認識、消去、子の捕捉や文字列の非空性を別の公開仮定として追加していない。

この変換用の射影は識別子の三タグを選ぶ既存のモデルである。
Haskell の `Convert` と `Lower` の全実行の一般的な同値、原稿位置、全 AST と評価と通常 fmt の往復は未完了である。
名前の文字が全て本体と同じ字句へ分類されることも、非空性だけから保証していない。

## 手書きの定理と定義

対象は `VarPathAllNonempty` と `VarPathNonemptyLowering` の二モジュールである。
手書きは一般定理 12 本と private な定義二個の計 14 宣言で、公開二個と private 12 個である。
境界二モジュールの八式は、対象の名前付き宣言の件数には含めない。

| 宣言 | 位置 | 前提と結論 |
| --- | --- | --- |
| `VarPathAllNonempty.I1_all_names_nonempty` | [216 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L216) | 捕捉成功だけから、選ばれる全ての名前の payload が非空であることを導く。 |
| `VarPathNonemptyLowering.I1_recognition_nonempty_lowering` | [8 行](../../experiments/parser-fmt-proof/grammar/VarPathNonemptyLowering.lean#L8) | 生の認識成功だけから捕捉形、名前の射影の一致、列と各 payload の非空性を導く。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.Excluded` | [10 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L10) | 成功した捕捉は Good を満たし、エラーと不一致では真となる。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.Good` | [8 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L8) | 直接の名前の射影で選ばれる全ての payload が非空である。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.actual_supported` | [142 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L142) | 実 VarExpr の選択肢が Supported であることを内部で導く。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.append_excluded` | [83 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L83) | 成功する前後の列の Good を連結した捕捉へ保つ。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.choices_excluded` | [121 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L121) | 選択肢の条件を順序付き選択へ保つ。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.filterMap_append` | [26 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L26) | filterMap が列の連結を保つ。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.lower_append` | [35 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L35) | 直接の名前の射影が連結を保つ。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.mem_append` | [14 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L14) | 連結した列の membership を前後の membership へ分ける。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.project_good` | [39 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L39) | Dot と ExprIdent の実参照の計算から成功時の Good を導く。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.readExpr_excluded` | [162 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L162) | Supported な式に対し fuel の帰納で成功時の Good を導く。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.sequence_excluded` | [102 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L102) | 各式の条件から列の計算に対する条件を導く。 |
| `_private.VarPathAllNonempty.0.VarPathAllNonempty.trivia_good` | [70 行](../../experiments/parser-fmt-proof/grammar/VarPathAllNonempty.lean#L70) | 既存の trivia の除外定理から名前の射影が空であることを使い Good を導く。 |

生成 58 宣言は公開二個と private 56 個で、列の計算、分岐と再帰の等式などに由来する。
全対象は 38 定理と 34 定義の計 72 宣言で、axiom 宣言はない。
接続前の一モジュールの記録は 37 定理と 34 定義であり、最後の一般定理だけが増えた。
元の調査を上書きせず、二モジュールの記録を別の保存先へ分けた。

## 公理と論理依存

全 38 定理の型、証明項、直接参照と `#print axioms` を環境から取得した。
標準三公理を使う五本、`propext` だけの 11 本、公理なしの 22 本だった。
`propext` は命題の同値から等式を得る Prop の公理である。
`Quot.sound` は商の関係から等式を得る Prop の公理である。
`Classical.choice` は非空の型から値を選び、Prop ではない。
いずれも環境では unsafe ではない。

独自の論理公理はなく、`sorry`、`admit` と `sorryAx` の使用と間接依存もない。
34 定義のうち safe は 11 個、unsafe は生成された 23 個で、partial はない。
手書きの二定義は safe であり、生成実行用の宣言を論理依存と区別する。
全定理の型と証明項から、定義と opaque の本体、recursor の規則の右辺までたどった和集合は 1,272 定数、44 モジュールだった。
論理 closure の unsafe 定義、partial 定義、unsafe axiom と欠けた参照は全てゼロだった。
接続前の 1,193 定数から 79 定数が増えた。
生成実行用の `_cstage2` の 14 宣言の Prop 分類を取得できなかったことは、論理参照の欠落とは区別する。

### 公理の依存図

矢印は公理から推移的に利用する定理群へ向ける。

```mermaid
flowchart LR
  P[propext] --> Three[標準三公理5本]
  Q[Quot.sound] --> Three
  C[Classical.choice] --> Three
  P --> OnlyP[propextだけ11本]
  None[公理なし22本]
```

### 定理と定義の依存図

実線は型か elaboration 後の証明項の、手書き宣言の直接参照である。
主な既存定理も示し、生成された全ての分岐と外部の経路は末尾のコードで取得する。

```mermaid
flowchart LR
  N0["VarPathAllNonempty.I1_all_names_nonempty"]
  N1["VarPathNonemptyLowering.I1_recognition_nonempty_lowering"]
  N2["VarPathAllNonempty.Excluded"]
  N3["VarPathAllNonempty.Good"]
  N4["VarPathAllNonempty.actual_supported"]
  N5["VarPathAllNonempty.append_excluded"]
  N6["VarPathAllNonempty.choices_excluded"]
  N7["VarPathAllNonempty.filterMap_append"]
  N8["VarPathAllNonempty.lower_append"]
  N9["VarPathAllNonempty.mem_append"]
  N10["VarPathAllNonempty.project_good"]
  N11["VarPathAllNonempty.readExpr_excluded"]
  N12["VarPathAllNonempty.sequence_excluded"]
  N13["VarPathAllNonempty.trivia_good"]
  N2 --> N0
  N11 --> N0
  N4 --> N0
  N0 --> N1
  N3 --> N2
  N3 --> N5
  N2 --> N5
  N9 --> N5
  N8 --> N5
  N2 --> N6
  N7 --> N8
  N2 --> N10
  N3 --> N10
  N2 --> N11
  N13 --> N11
  N10 --> N11
  N6 --> N11
  N12 --> N11
  N5 --> N11
  N2 --> N12
  N5 --> N12
  N2 --> N13
  Leaf["ExprIdentPayloadNonempty.I1_capture_nonempty"] --> N10
  Trivia["TriviaIdentifierExclusion.I1_capture"] --> N13
  Recognition["VarPathRecognitionLowering.I1_recognition_lowering"] --> N1
  ListNonempty["VarPathNonemptyNames.I1_names_nonempty"] --> N1
```

## 赤、fresh な構築と変異

新しい API がない環境で、全ての名前の非空性と生の認識からの接続がそれぞれ未定義になる赤を先に確認した。
既存の依存だけを import した最小の `#check` を使い、未知の API の赤と証明の意味の拒否を区別した。
最初の試作は既存の olean とソースの一致を使う局所試行だったため、fresh な全依存の検査には数えなかった。

不要な `VarPathLoweringShape` の import を、実際に使う `VarPathTraceModel` と `TriviaIdentifierExclusion` へ置き換えた。
namespace 以降の証明本文は元の版と byte 一致し、旧版の SHA も別に保存した。
元の実文法からの `Generated` と入力 SHA を照合し、全要素の非空性とその境界の最小依存 27 モジュールを旧 olean なしで構築した。
この最小依存には古い `VarPathLoweringShape`、`VarPathTrace` と `VarPathCanonical` は含まない。
最後の接続とその境界の依存 37 モジュールも、別の fresh な環境で構築した。
一般定理 12 本と、全要素の境界五式と接続の境界三式がローカル Lean で成功した。

別コピーの `VarPathTraceModel` で、`ExprIdent` 参照が返す token の payload だけを空へ置き換えた。
単一識別子の `ExprIdentTrace.capture`、元の文法と単一識別子の一般定理は変更していない。
変更した計算と元の単一識別子の定理はコンパイルが通り、原文の新しい `Good` の証明と実行対照が拒否された。
古い canonical や捕捉形の証明の先行失敗を、新しい定理の拒否には数えない。

閉じた五式では、単一識別子の正常な payload が保たれる一方、変数パスの名前が `[[],[]]` になることを示した。
その名前の列自体は空でないが、各要素の非空性は偽となる。
これは前段の名前の列の非空性の一般定理を同じ証明で再構築したという主張ではなく、閉じた計算の対照である。
未知名、import と計算の深さの失敗は、意味の拒否には数えない。

最後の接続は既存の成功と名前の定理の組み合わせであり、新しい認識の計算変異を別に一件増やしたとは扱わない。
この変異はモデルへの変更であり、製品の Haskell の変異や新しい本体の AST の一般証明には数えない。

## 検証の範囲と再現

リポジトリの最終の局所検査器は、新四モジュール、意味変異一件と実行対照一件、閉じた五式、単一識別子の定理を保つ対照一件を含み、実終了コード 0 となった。
全要素の最小依存 27 個を先に検査し、最後の接続と両境界を加えた全依存 38 個を fresh に構築する。
最初の集計では接続だけの依存 37 個と期待値を置いたが、全要素の境界を含めると 38 個になるため、対象を変えず修正して再実行した。
この集計 assertion の失敗を、証明や意味変異の拒否には数えない。
最終の出力は `/private/tmp/golem-0351-varpath-nonempty-focus-nov29/run.log` に保存した。
checkpoint `1da88077214949009098816731daa09dd92ecc03` の全ローカルハーネスは実終了コード 0 となった。
151 規則全て、未対応ゼロ、152 正例モジュール、406 変異、16 metadata 対照と 167 本体 parser 例を検査した。
ローカル専用の native 104 件、引数 60 件と runner 四件も成功し、全て skip はゼロだった。
全検査前に固定した 260 入力の SHA は、終了後も全て一致した。
新しい GHC の依存、本体観測器と CI の構成は追加していない。
既存のローカル専用の Haskell の有限比較は保持するが、その範囲を今回増やしたとは扱わない。
本体の Haskell の変換全体、全 AST、原稿位置、字句分類と評価と通常 fmt の一般往復、および root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。

| 入力 | SHA-256 |
| --- | --- |
| `VarPathAllNonempty.lean` | `b669f4ff747aed0a69da9389cfae46c56dde98145b4fa7a1fb020fd1847f4b45` |
| `VarPathAllNonemptyBoundary.lean` | `63184fedda5f4a52e15d90cb721067cb894816972f9669dac0150cc1232b3b82` |
| `VarPathNonemptyLowering.lean` | `39a27486aaa297bef836fa0499b07bcb2534ad4caed8416bcaef468767c3b4be` |
| `VarPathNonemptyLoweringBoundary.lean` | `57ebb869828e26e4fa03ec84ff4eac1e142ce27008c85ff68f2a6dcdb92cebdc` |
| `verify-varpath-nonempty.mjs` | `4f5e775de701f79d90f2deec49d009d7d80e103883fc63d47db491cac57d8d42` |
| `test.mjs` | `9ceb1d13d320d131b8d61a24b9e639d697fa136c7cc4eb851c144973232954c7` |

元の試作、変異と一モジュールの調査は `/private/tmp/golem-0351-varpath-all-nonempty-trial-nov29` に保存した。
リポジトリのソースの fresh な構築は `/private/tmp/golem-0351-varpath-all-nonempty-repo-cache-nov29` と `/private/tmp/golem-0351-nonempty-lowering-bridge-cache-nov29` に分けた。
二モジュールの型、証明項、公理と論理 closure は `/private/tmp/golem-0351-varpath-nonempty-lowering-survey-nov29` に保存した。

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
native parser のコンパイラーは PEG のバイナリーとは独立なので、`PATH` でも GHC 9.10.3 を固定する。

## 生成定理の一覧

生成 26 定理は分岐と再帰の等式、特殊化した計算の補助に由来する。
全てを型と証明項、公理と論理 closure の調査へ含めた。

- `VarPathAllNonempty._auxLemma.1`
- `VarPathAllNonempty._auxLemma.2`
- `_private.VarPathAllNonempty.0.CstWrapper.project.match_1.eq_1`
- `_private.VarPathAllNonempty.0.CstWrapper.project.match_1.eq_2`
- `_private.VarPathAllNonempty.0.CstWrapper.project.match_1.eq_3`
- `_private.VarPathAllNonempty.0.List.filterMap._eq_1`
- `_private.VarPathAllNonempty.0.List.filterMap._eq_2`
- `_private.VarPathAllNonempty.0.List.foldlM._eq_1`
- `_private.VarPathAllNonempty.0.List.foldlM._eq_2`
- `_private.VarPathAllNonempty.0.List.foldlM.match_1.eq_1`
- `_private.VarPathAllNonempty.0.List.foldlM.match_1.eq_2`
- `_private.VarPathAllNonempty.0.List.isEmpty.match_1.eq_1`
- `_private.VarPathAllNonempty.0.List.isEmpty.match_1.eq_2`
- `_private.VarPathAllNonempty.0.PegModel.foldChoice.match_1.eq_1`
- `_private.VarPathAllNonempty.0.PegModel.foldChoice.match_1.eq_2`
- `_private.VarPathAllNonempty.0.VarPathTrace.readExpr._eq_1`
- `_private.VarPathAllNonempty.0.VarPathTrace.readExpr._eq_2`
- `_private.VarPathAllNonempty.0.VarPathTrace.readExpr.match_2.eq_1`
- `_private.VarPathAllNonempty.0.VarPathTrace.readExpr.match_2.eq_2`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence._eq_1`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence._eq_2`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence.match_1.eq_1`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence.match_1.eq_2`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence.match_1.eq_3`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence.match_2.eq_1`
- `_private.VarPathAllNonempty.0.VarPathTrace.sequence.match_2.eq_2`

## 全宣言と公理取得の最小コード

同じソースから構築した環境で全対象の型、証明項、直接参照と公理を取得する。
定義と opaque の本体、recursor の規則の右辺を含む論理 closure も調べる。
この文書からコードを抽出して実行し、実終了コード 0 と元の調査出力との byte 一致を確認した。

```lean
import Lean
import VarPathAllNonempty
import VarPathNonemptyLowering
open Lean Elab Command Meta
def handwritten : List String := ["VarPathAllNonempty.Good","VarPathAllNonempty.Excluded","VarPathAllNonempty.mem_append","VarPathAllNonempty.filterMap_append","VarPathAllNonempty.lower_append","VarPathAllNonempty.project_good","VarPathAllNonempty.trivia_good","VarPathAllNonempty.append_excluded","VarPathAllNonempty.sequence_excluded","VarPathAllNonempty.choices_excluded","VarPathAllNonempty.actual_supported","VarPathAllNonempty.readExpr_excluded","VarPathAllNonempty.I1_all_names_nonempty","VarPathNonemptyLowering.I1_recognition_nonempty_lowering"]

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
  let modules : List Name := [`VarPathAllNonempty,`VarPathNonemptyLowering]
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
