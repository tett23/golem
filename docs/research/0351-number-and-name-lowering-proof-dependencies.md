# 数値の捕捉と変数名の字句条件をつなぐ証明

## 対象と基準

この記録は、Number の捕捉と、変数の生の認識から名前の字句条件への接続を調べる。
基準は `c677ceb17` と、この増分の `NumberCaptureShape.lean`、`VarPathRawLexicalLowering.lean` である。
先行する [全名前の字句条件](0351-varpath-all-lexical-proof-dependencies.md) の二モジュールも合わせ、全四モジュールの型、証明、公理と論理依存を Lean 4.7.0 で取得した。
ここでの全体の件数は、以前の closure の件数を足したものではなく、同じ環境で再取得した集合である。

root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
この増分で、Golem の全 AST、式の値、diagnostic、通常 fmt の一般往復を証明したとは扱わない。
新しい CI、依存の追加、予算の変更、製品と公開 IR の変更も含まない。

## Number の前提と結論

`NumberCaptureShape.I1_capture_shape` の前提は、実際の `CstWrapper.project` が Number の捕捉に成功したことだけである。
任意の fuel、入力、残入力と子の列を受け取り、結果が `consumed input rest` を持つ一個の Number token であることを示す。
`consumed` は元の入力の先頭から、入力長と残入力長の差だけを取り出す既存の関数である。
追加の正規形、子の認識成功や fuel の下限を前提に置かない。

`NumberCaptureShape.I1_capture_nonempty` は同じ前提から、その形と `consumed input rest` が空でないことを導く。
実規則の分解は既存の `LexicalTotal.I1_I2_generated_number` を使う。
コードにある `digits`、`fraction`、`exponent` は、その実規則を分解する証明の内部の略記であり、元の認識の代わりに実行する手書きの規則ではない。
`plus` の進行検査と既存の `SuffixSafety` から、残入力の長さが入力より小さいことを内部で導く。

この定理は数値の型や数学的な値への変換を主張しない。
本体の [数値の変換](../../modules/golem-parser/src/Golem/Parser/Lower.hs#L422) は、小数部も指数部もない数字列を `ENat`、小数と指数表記を `ERat` に分ける。
指数の絶対値が 1,300 を超えると、評価器の制限検査用の値へ変える経路もある。
その全入力の値との対応、先頭文字の ASCII 数字という条件、小数部と指数部の完全な字句分解は未証明である。
また、CST の原綴りと root [ADR 0478](../adr/0478-accept-rational-values-in-number-text.md) の評価後の有理数の正規化を区別する。
ここでの Number token の原綴り保存は、評価後も `0.10` をその綴りで保持するという仕様ではない。

## 生の変数認識との接続

`VarPathRawLexicalLowering.I1_recognition_lexical_lowering` の前提は、実際の VarExpr の生の認識が成功したことだけである。
同じ fuel、入力と残入力を持つ捕捉、単一の VarExpr node と子の列、変換した名前の射影の一致を結論に返す。
その全名前には、同じ文字列を返す既存の `VarPathLexical.Name` の値がある。
捕捉の成功は `VarPathRecognitionLowering.I1_recognition_lowering` から導き、名前の条件は先行する `VarPathLexicalInvariant.I1_all_names_lexical` へ渡す。

この接続で、子の成功や全体の字句条件を新しい公開前提には置かない。
一方、予約語と全原稿の受理、Haskell の全 AST の一般的な変換の一致は、この型の結論ではない。
下位の generic な証明が計算の変異を拒否したことと、この薄い接続の構築不能は、独立した二つの拒否には数えない。

## 宣言と公理

新しい二モジュールだけでは、手書き 6 定理と生成 6 定理の計 12 定理、47 定義、公理宣言 0 個を取得した。
手書きは公開 3 本と private 3 本であり、定義は safe 7 個と生成された unsafe 40 個で、partial は 0 個だった。
型、証明項、定義、opaque と recursor の右辺をたどった論理依存は 2,048 定数であり、unsafe、partial、unsafe axiom と欠落はいずれも 0 個だった。

先行する二モジュールも合わせた全四モジュールでは、52 定理と 81 定義、公理宣言 0 個だった。
手書きは公開 5 本と private 13 本の計 18 本であり、生成定理は 34 本である。
定義は safe 18 個、生成された unsafe 63 個、partial 0 個である。
全 52 定理を根にした論理依存は 2,072 定数であり、unsafe、partial、unsafe axiom と欠落はいずれも 0 個だった。
生成された実行用定義と、kernel が調べる論理依存を区別する。

| 公理 | 意味 | 全四モジュールで依存する定理数 |
| --- | --- | --- |
| `propext` | 論理的に同値な命題の等しさ | 26 |
| `Classical.choice` | 非空な型からの選択関数 | 9 |
| `Quot.sound` | 商の同値関係から得る商の等しさ | 9 |

各定理の `#print axioms` では、標準三公理の全てへ依存するものが 9 本、`propext` だけが 17 本、公理依存なしが 26 本だった。
`Classical.choice` 自体の型を命題と分類してはいない。
対象に証明の `sorry`、`admit`、`sorryAx` の呼び出しはなく、全対象定理の公理依存にも `sorryAx` はなかった。

## 手書き定理の一覧

全四モジュールの手書き 18 定理を示す。
位置は今回調べたソースであり、private は Lean の環境から得た完全名である。

| 完全名と位置 | 前提と結論 |
| --- | --- |
| [`NumberCaptureShape.I1_capture_nonempty`](../../experiments/parser-fmt-proof/grammar/NumberCaptureShape.lean#L88) | Number の捕捉成功から token の形と空でない payload を導く。 |
| [`NumberCaptureShape.I1_capture_shape`](../../experiments/parser-fmt-proof/grammar/NumberCaptureShape.lean#L75) | Number の捕捉成功から consumed の一個の token を導く。 |
| [`VarPathLexicalInvariant.I1_all_names_lexical`](../../experiments/parser-fmt-proof/grammar/VarPathLexicalInvariant.lean#L8) | 変数パスの捕捉成功から全名前の字句条件を導く。 |
| [`VarPathNameInvariant.I1_names_property`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L211) | 葉の契約と全体の捕捉成功から全名前に述語を伝播する。 |
| [`VarPathRawLexicalLowering.I1_recognition_lexical_lowering`](../../experiments/parser-fmt-proof/grammar/VarPathRawLexicalLowering.lean#L7) | VarExpr の生の認識成功から捕捉、名前の射影と字句条件を導く。 |
| [`_private.NumberCaptureShape.0.NumberCaptureShape.number_shorter`](../../experiments/parser-fmt-proof/grammar/NumberCaptureShape.lean#L42) | 実 Number の成功から残入力が短いことを導く。 |
| [`_private.NumberCaptureShape.0.NumberCaptureShape.plus_shorter`](../../experiments/parser-fmt-proof/grammar/NumberCaptureShape.lean#L15) | plus の成功から消費長が正であることを導く。 |
| [`_private.NumberCaptureShape.0.NumberCaptureShape.suffix_length`](../../experiments/parser-fmt-proof/grammar/NumberCaptureShape.lean#L8) | 実認識の成功から残入力の長さの上限を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.actual_supported`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L137) | 取り込んだ実規則が対応する式から構成される。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.append_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L78) | 先行する捕捉片と後続結果の述語を連結へ保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.choices_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L116) | 各選択肢の部分正当性を順序付き選択へ保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.filterMap_append`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L27) | 任意の射影の filterMap は連結を保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.lower_append`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L36) | 名前の射影は捕捉片の連結を保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.mem_append`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L15) | 連結への所属から左右いずれかへの所属を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.project_good`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L40) | 葉の契約から ExprIdent と Dot の射影の部分正当性を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.readExpr_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L157) | 対応する式の全 fuel 帰納で葉の契約を保存する。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.sequence_excluded`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L97) | 各子の部分正当性から列全体の部分正当性を導く。 |
| [`_private.VarPathNameInvariant.0.VarPathNameInvariant.trivia_good`](../../experiments/parser-fmt-proof/grammar/VarPathNameInvariant.lean#L65) | trivia の捕捉は名前を追加しない。 |

## 依存関係

公理の図は全四モジュールの各定理の推移的な公理依存をまとめる。
矢印は依存先から利用する定理へ向ける。

```mermaid
flowchart LR
  P[propext] --> All[三公理へ依存する9定理]
  C[Classical.choice] --> All
  Q[Quot.sound] --> All
  P --> Only[propextだけへ依存する17定理]
  None[公理に依存しない26定理]
```

次の図は新しい二つの入口の主要な経路に限る。
実線は型または elaboration 後の証明項で確認した直接参照であり、生成補助定理への経路は省く。
先行する generic な伝播の詳細は [全名前の記録](0351-varpath-all-lexical-proof-dependencies.md) に示す。

```mermaid
flowchart LR
  Suffix[SuffixSafety.I1_recognize_suffix] --> Length[suffix_length]
  Length --> Plus[plus_shorter]
  Length --> Short[number_shorter]
  Plus --> Short
  Rule[LexicalTotal.I1_I2_generated_number] --> Short
  Token[CstWrapper.wrap_token] --> Shape[I1_capture_shape]
  Shape --> Nonempty[I1_capture_nonempty]
  Short --> Nonempty
  Suffix --> Nonempty
  Consumed[CstWrapper.consumed_append] --> Nonempty
  Capture[VarPathRecognitionLowering.I1_recognition_lowering] --> Raw[I1_recognition_lexical_lowering]
  Names[VarPathLexicalInvariant.I1_all_names_lexical] --> Raw
```

## 赤とローカルの対照

Number の二つの API と、生の変数認識の接続の API は、追加前に未知の識別子だけで失敗することを確認した。
その後、Number は依存を含む 14 モジュール、変数の接続は 41 モジュールを別々の空きディレクトリで構築し、両方とも実終了コード 0 だった。
最初の外部の試作で再利用した `.olean` と、この fresh な二実行を区別する。
境界は Number 3 式と変数の接続 3 式であり、任意引数での一般定理の適用も含む。

Number では元の完全な依存を構築した後、CstWrapper の原文の先頭から `I1_generated_word_token` 直前までを抽出した対照を用意した。
元の Element、consumed、wrap、project と汎用四定理を残し、namespace を閉じる行だけを補う。
元の prefix と元の Number の証明は、この環境でも構築に成功した。

この prefix のコピーで、Number の成功結果の payload だけから先頭一文字を落とす計算の変異を作った。
元の汎用四定理はそのまま通り、その後の元の `I1_capture_shape` が最初の意味の拒否になった。
それに依存する非空性の構築不能を、別の独立した拒否とは数えない。
元の証明、完全な正対照、prefix の正対照と変異へ適用した証明の SHA-256 は全て同じだった。
独立した実行でも、元の token の綴りと異なることを検出した。

閉じた対照は元の 4 件と変異後の 12 件である。
整数、小数と指数、不完全な指数、空でない子の列を別に扱った。
変異後の四入力それぞれで、生の Number 認識の残入力は元のままであり、捕捉した文字列だけが一文字短くなることを検査した。
不完全な `12e+]` では Number の prefix `12` を捕捉するだけであり、その綴りを含む全原稿の受理を主張しない。

最初に完全な CstWrapper 全体へ変異を適用した試行は、既存の Word と StringLit の `simp` が先に失敗したため、新しい証明の拒否には数えなかった。
初回の実行コードで等値のインスタンスが不足した失敗も、意味の拒否に数えていない。
変異の focus から外す既存の五定理は次のとおりであり、元の完全な正対照では全て構築した。

- `CstWrapper.I1_generated_word_token`
- `CstWrapper.I1_generated_quoted_token`
- `CstWrapper.I1_generated_eq_token`
- `CstWrapper.I1_generated_argvalue_inline`
- `CstWrapper.I1_generated_keyword_node`

生の変数認識の接続は、三つの成功入力で raw と捕捉の残入力、名前の射影と字句条件を計算でも比較した。
この薄い合成のために、新たな独立した計算変異の拒否は加えていない。
同じハーネスで実行する下位の全名前の二つの変異を、そのまま保持する。

## 全体の検証と未完了の範囲

この組み合わせの全ローカルハーネスは `93ba6b683` のソースで実終了コード 0 だった。
151 規則、未対応 0、正例 169 モジュール、変異 414 件、metadata の対照 16 件と実装パーサー例 167 件を検査した。
local 専用の native 104 件、引数 60 件、runner 4 件も全て成功し、失敗と skip は 0 件だった。
開始前に固定したソースと読み取り専用の runtime の 283 入力の SHA-256 は、開始直前と終了後も全て一致した。

先行する全名前の版は、別の worktree で実終了コード 0 だった。
151 規則、未対応 0、正例 165 モジュール、変異 413 件、metadata の対照 16 件、実装パーサー例 167 件と、native 104 件、引数 60 件、runner 4 件が通り、失敗と skip は 0 件だった。
その開始前後の 277 入力の SHA-256 は全て一致し、新しい組み合わせの 283 入力と区別して保存した。

既存の local 専用の native 観測器と既存 CI の範囲は区別する。
本体の変数名と通常 fmt の既存の有限照合は、`ident-values.native-test.mjs:34–48` の十のパスを含むが、今回の新しい Haskell の一般証明ではない。
Number の値、全 AST、原稿位置、diagnostic、評価と通常 fmt の一般対応、および root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

## 生成定理の一覧

全四モジュールの生成 34 定理を示す。
分岐と再帰の計算の等式、`omega` や `simp` の elaboration に由来する補助であり、全てを型、証明項、公理と論理依存の取得に含めた。

- `VarPathLexicalInvariant._auxLemma.1`
- `VarPathLexicalInvariant._auxLemma.2`
- `VarPathNameInvariant._auxLemma.1`
- `VarPathNameInvariant._auxLemma.2`
- `_private.NumberCaptureShape.0.PegModel.recognizeEnv._eq_1`
- `_private.NumberCaptureShape.0.PegModel.recognizeEnv._eq_2`
- `_private.NumberCaptureShape.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.NumberCaptureShape.0.PegModel.recognizeEnv.match_1.eq_2`
- `_private.NumberCaptureShape.0._private.NumberCaptureShape.0.NumberCaptureShape.number_shorter.match_1.eq_1`
- `_private.NumberCaptureShape.0._private.NumberCaptureShape.0.NumberCaptureShape.number_shorter.match_1.eq_2`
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

## 再現と入力の版

試作は `/private/tmp/golem-0351-number-capture-trial-nov29` と `/private/tmp/golem-0351-raw-lexical-bridge-trial-nov29` に保存した。
完全な fresh 構築と対照は `/private/tmp/golem-0351-number-capture-focus-final-nov29` と `/private/tmp/golem-0351-raw-lexical-focus-nov29` に保存した。
Number の原文 prefix の範囲、元の証明と適用した証明の SHA-256 は、前者の `number-capture-wrapper-extraction.json` と `number-capture-proof-correspondence.json` に記録した。

公理と依存の取得は `/private/tmp/golem-0351-number-bridge-survey-nov29` に保存した。
新しい二モジュールだけの結果は `inspection.log`、四モジュールを合わせた結果は `combined-inspection.log` である。
二つの fresh 構築で共通に import する 9 ソースの byte 一致も確認し、別の Runtime 用ファイルを依存ソースとして数えなかった。

全ローカル検査はリポジトリのルートで次の環境を指定して実行する。
PEG は pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca`、コンパイラーは GHC 9.10.3 である。
native parser のコンパイラーは PEG のバイナリーと独立なので、`PATH` でも版を固定する。
使用する package DB と CLI は製品ソースが同じ既存のものを読み取りだけで使い、この証明のために再ビルドしない。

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

以下は、同じソースから構築した四モジュールを含む環境で実行する。
全対象の private と生成宣言を含み、型、証明項、定義と opaque の本体、recursor の規則の右辺を調べる。
この文書からコードを抽出して実行し、実終了コード 0 と、元の四モジュールの調査出力との byte 一致を確認した。

```lean
import Lean
import NumberCaptureShape
import VarPathRawLexicalLowering
open Lean Elab Command Meta
def handwritten : List String := ["NumberCaptureShape.suffix_length","NumberCaptureShape.plus_shorter","NumberCaptureShape.digits","NumberCaptureShape.fraction","NumberCaptureShape.exponent","NumberCaptureShape.number_shorter","NumberCaptureShape.I1_capture_shape","NumberCaptureShape.I1_capture_nonempty","VarPathRawLexicalLowering.I1_recognition_lexical_lowering","VarPathNameInvariant.Good","VarPathNameInvariant.Excluded","VarPathNameInvariant.mem_append","VarPathNameInvariant.filterMap_append","VarPathNameInvariant.lower_append","VarPathNameInvariant.project_good","VarPathNameInvariant.trivia_good","VarPathNameInvariant.append_excluded","VarPathNameInvariant.sequence_excluded","VarPathNameInvariant.choices_excluded","VarPathNameInvariant.actual_supported","VarPathNameInvariant.readExpr_excluded","VarPathNameInvariant.I1_names_property","VarPathLexicalInvariant.I1_all_names_lexical"]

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
  let modules : List Name := [`NumberCaptureShape,`VarPathRawLexicalLowering,`VarPathNameInvariant,`VarPathLexicalInvariant]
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

## 調査した入力の SHA-256

| 入力 | SHA-256 |
| --- | --- |
| `VarPathNameInvariant.lean` | `59e337ae217b88ef632d937fff0438de7fa6d2e5ef823799715ff944c87c1948` |
| `VarPathLexicalInvariant.lean` | `fb3db45971252868d7a095d62fb3d6b06aa72ee132a7bc60a8abccaa8dd35ed9` |
| `VarPathLexicalInvariantBoundary.lean` | `482baa21ae4e8472df2e127662b27cf79d4881eee9e0d62672dd6c0cfed7e2dd` |
| `VarPathRawLexicalLowering.lean` | `fa9c6263ac197c36c251f1aa84eed87df12f1d01d03b84c3b254630b9c289c97` |
| `VarPathRawLexicalLoweringBoundary.lean` | `2f06b9cf97ec5830b072f09b86de501c1127015b9060072157aad085fb974507` |
| `NumberCaptureShape.lean` | `4b9575d1255841440a1c655ea90613c2442e7d21b0552ec0d999d889b3d11067` |
| `NumberCaptureShapeBoundary.lean` | `8279ade6d8d68e28c250ba1b3ea253b54eafabac19f08bb74d205fa1f4a449c5` |
| `verify-varpath-lexical.mjs` | `40b12af411c4588bdc99a23927740b6593f4b01692e21d08548ea6d569f84a18` |
| `verify-varpath-raw-lexical.mjs` | `031e631e4d300e8d5d356ae2e37cd515774bd4780d423b92ae60be089e3efade` |
| `verify-number-capture.mjs` | `e82f39586318b3e04c6315fce9d0dd40381f084cd68e4f47b4532e93e8f26535` |
| `test.mjs` | `8aa2b9b815f5eaa250628e9addad7db072fcf07152e7f27f4aa99a326416e13c` |
