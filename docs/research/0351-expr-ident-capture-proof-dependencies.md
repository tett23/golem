# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 式の識別子の捕捉と綴り

## 対象と前提

この増分は、既存の `ExpressionIdentTotal` の認識の証明を、`ExprIdent` のトークンの捕捉と綴りの読み出しへ接続する。
基準は `d352f4600527caa5c4b4886788349f9a6765486c` と、この変更の `ExprIdentTrace.lean` と `ExprIdentCapture.lean` である。
[root ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了のままである。

名前は空でなく、先頭を ASCII の英字か `_`、残りを ASCII の英数字か `_` にする。
名前の後ろの入力は任意であり、空でなければ、その最初の文字は名前の続きに使えない文字とする。
たとえば `cinder7]` の末尾 `]` はこの条件を満たすが、`cinder7z` を `cinder7` と `z` に分けることは条件を満たさない。
名前の長さ、後続入力の長さ、追加の fuel は任意の自然数である。

`ExprIdentTrace.capture` は、実文法の認識結果から、既存の `CstWrapper.project` でトークンを再構成する。
実文法の `ExprIdent` がトークンであり inline ではないことも、生成したメタデータで確かめる。
同じ名前のダミーの認識器へ置き換えるものではない。
`lower` は `ExprIdent` トークンの綴りだけを列に集め、`read` は捕捉の後にこの射影を使う。

本体の [Convert.hs の 80 行](../../modules/golem-parser/src/Golem/Parser/Convert.hs#L80) は `ExprIdent` を `KIdent` に写す。
[Lower.hs の 351 行](../../modules/golem-parser/src/Golem/Parser/Lower.hs#L351) は `VarExpr` の子にある `KIdent` の綴りを集める。
今回の一般定理は、そのうち一つのトークンの綴りを読み出す段階を扱う。
`VarExpr` 全体の子の列や Haskell の関数、原稿位置を一般的に翻訳した証明ではない。
`VarExpr` の入口には先行する `!Keyword` の検査もあるので、すべての `ExprIdent` が変数の AST になるとはみなさない。

## モデルと一般定理

[ExprIdentTrace.lean](../../experiments/parser-fmt-proof/grammar/ExprIdentTrace.lean) の三定義は `capture`、`lower`、`read` である。
捕捉は残入力とトークンの列を返し、読み出しは残入力と綴りの列を返す。
`KeywordTrace.erase` は捕捉だけを消し、残入力と成功、失敗、エラーを保つ。

公開名の共通接頭辞は `ExprIdentCapture.` である。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `I1_generated_ident_token` | [9 行](../../experiments/parser-fmt-proof/grammar/ExprIdentCapture.lean#L9) | 上の文字の条件から、fuel を入力長に `4 + extra` を加えた値にすると、元の綴りのトークン一つと後続入力が得られる。 |
| `I1_generated_ident_lowering` | [28 行](../../experiments/parser-fmt-proof/grammar/ExprIdentCapture.lean#L28) | 同じ条件と fuel で、読み出した名前が元の綴り一つの列に一致する。 |
| `I1_ident_erasure` | [39 行](../../experiments/parser-fmt-proof/grammar/ExprIdentCapture.lean#L39) | 任意の入力と fuel で、捕捉だけを消した結果が実文法の認識結果と一致する。 |

最初の定理は、既存の `ExpressionIdentTotal.I1_ident_round_trip` から認識結果を導く。
消費した部分を求める `consumed_append` と、トークンのメタデータを使って、捕捉した綴りを接続する。
二本目はその捕捉の定理から導く。
三本目は既存の `KeywordTrace.project_erasure` の特殊化であり、最初の二本と違って文字の条件や十分な fuel を仮定しない。
子の認識結果や、後で示す等式を公開定理の前提には置かない。

## 公理と依存関係

公開三定理は Lean 4.7.0 で確認した。
最初の二本の `#print axioms` は標準三公理 `propext`、`Classical.choice`、`Quot.sound`、三本目は `propext` だけだった。
各公理の意味は [引用値の捕捉の記録](0351-posarg-quoted-proof-dependencies.md) に記す。
対象二モジュールの全 5 定理は、この公開三本と private 二本だけであり、生成定理はなかった。
private 名の共通接頭辞は `_private.ExprIdentCapture.0.ExprIdentCapture.` である。
`token`（6 行）と `notInline`（7 行）は実文法のメタデータを検査し、どちらも公理には依存しない。
全五定理の型、証明項、直接参照と `#print axioms` を取得し、取得できなかった証明項はない。

対象には 16 定義があり、手書きの三定義と生成された二つの `match_1` が `safe`、残る生成 11 定義が `unsafe`、`partial` は 0 件だった。
`opaque` 宣言はない。
生成された `unsafe axiom` は `List.filterMap._at.ExprIdentTrace.lower._spec_1` の一件で、型はトークンの列から綴りの列を返す実行用の関数であり、命題の仮定ではない。
全五定理の型と証明項から、定義と opaque の本体も再帰的にたどった 1,664 定数には、`unsafe` 定義と `partial` 定義への参照はなかった。
その closure の公理は標準三公理だけであり、生成された実行用公理、`sorry`、`admit`、`sorryAx` への依存はない。

```mermaid
flowchart LR
  P[propext] --> Capture[I1_generated_ident_token]
  C[Classical.choice] --> Capture
  Q[Quot.sound] --> Capture
  P --> Lower[I1_generated_ident_lowering]
  C --> Lower
  Q --> Lower
  P --> Erase[I1_ident_erasure]
  None[公理なし] --> Metadata[token と notInline]
  Runtime[実行用 unsafe axiom 1は論理closureへ参照なし]
```

次の実線は型または elaboration 後の証明項の直接参照を表し、破線は定義の展開である。
標準の等式操作と生成定理は省略する。

```mermaid
flowchart LR
  Existing[ExpressionIdentTotal.I1_ident_round_trip] --> Capture[I1_generated_ident_token]
  Metadata[token と notInline] --> Capture
  Wrap[CstWrapper.wrap_token] --> Capture
  Consumed[CstWrapper.consumed_append] --> Capture
  Capture --> Lower[I1_generated_ident_lowering]
  Erasure[KeywordTrace.project_erasure] --> Erase[I1_ident_erasure]
  CaptureDef[ExprIdentTrace.capture] -.-> Capture
  CaptureDef -.-> Erase
  Read[ExprIdentTrace.read と lower] -.-> Lower
```

## 境界と変異

一般定理を使う三つの境界を先に書き、三つの未定義の定理名で失敗することを確認した。
この赤は新しい証明の不足を示し、本体のバグを再現したという意味ではない。
[ExprIdentCaptureBoundary.lean](../../experiments/parser-fmt-proof/grammar/ExprIdentCaptureBoundary.lean) は、三つの一般適用と九つの閉じた境界を持つ。
後者は空入力、数字と Unicode の文字で始まる入力、名前を途中で区切る誤った分割、通常の後続入力、予約語と同じ綴り、fuel の不足を含む。

モデルと実 PEG 入口には、十二の名前と三つの後続入力の組合せである 36 入力を使う。
各モデル入力について、名前と後続入力が定理の文字の条件を満たすことも実行時に検査する。
元のトークンの綴り、残入力、読み出した綴り、同じ fuel での捕捉と認識の一致を確かめる。
実 PEG では、検査用の `IdentCaptureProbe` が `ExprIdent` の後ろを別のトークンで読み、入力末尾まで消費する。
36 入力の捕捉した名前がモデルと一致した。
名前を始められない六入力の拒否と、`cinder7z` 全体が一つの名前になる対照も確認した。

意味の変異は、捕捉する規則を `Word` にする、綴りを空列にする、綴りを逆順にする三件である。
変更後の `ExprIdentTrace` 自体はコンパイルできるが、同じ一般定理では拒否される。
実行時の比較も、変更後の Trace だけを import して拒否を確かめる。
古い証明の `.olean` によって変異後のモデルが正しいとみなす検査ではない。
元に戻した Trace と一般定理は、そのたびにコンパイルし直す。

source の対照は `%token ExprIdent` を除く一件である。
実 PEG はその入力を受理しても、従来の綴り付きトークンの形は失われる。
別の作業ディレクトリで実文法から `Generated` と `PegModel` を新しくコンパイルし、元の文法ではトークンのメタデータの命題が通り、変異後では拒否されることを確認した。
これは新しい一般証明全体を source 変異に対して再構築したという主張ではなく、メタデータの必要条件と有限な CST の対照である。

## 本体の AST と通常の整形

[NativeExprIdent.hs](../../experiments/parser-fmt-proof/arguments/NativeExprIdent.hs) は、通常の `Golem.Parser.parseAst` から `KIdent` の綴りと変数 AST の名前を読み出す。
十個の変数の原稿で、整形前後の両方が元の名前と一致した。
通常の `golem fmt` を二度実行し、二度目の出力のバイト列も同じだった。
これは原稿位置や AST の全体の一般証明ではない。
一般の `ExprIdent` を調べる 36 入力と、予約語を変数として使わない十個の原稿は、異なる範囲である。

この観測は `ident-values.native-test.mjs` と、九ファイルを明示するローカル runner へ接続した。
先に runner の期待を九ファイルに変えると、四回帰のうち一件が失敗し、登録後は四件すべて成功した。
追加の本体観測も、親のテストと十個の原稿の計 11 件が成功した。
ファイルが欠ける場合と、登録の外に新しい観測ファイルがある場合は、runner が失敗する。
九ファイルの本体観測は既存 CI の glob の外で実行するので、このローカルの成否を CI の保証へ含めない。
CI の workflow や予算、GHC の CI 依存は変えていない。

## 全体のローカル検証

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export GHC=/Users/tett23/.ghcup/ghc/9.10.3/bin/ghc
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

全体ハーネスは終了コード 0 になった。
文法の 151 規則に未対応の選択肢はなく、正の証明モジュール 89 件、変異 371 件、メタデータだけの対照 16 件、本体 parser の 167 例を確認した。
ローカルの本体観測 93 件、既存の引数の検査 60 件、ローカル runner の回帰 4 件もすべて成功し、失敗とスキップは 0 件だった。
実行前後で、表に挙げる 16 入力の SHA-256 が変わらなかった。
実装との照合には、製品ソースが同じ main `365b43c4ab5e01c863916504f417b0e596a0b3c6` 用の GHC 9.10.3 の plan と package DB を読み取り専用で使う。
標準の Cabal 環境を新しく構築した検証とは区別する。
モデルの CST と本体の CST を一般的に対応させること、変数の名前の列や式全体、Haskell の AST と原稿位置、整形と評価の往復は未完了である。
この増分だけで root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) を完了扱いにしない。


## 依存調査とソースの再現

次の手順は、実際のリポジトリのソースから依存モジュールと `Generated` を新しくコンパイルする。
対象二モジュールの定理の型と証明項、直接参照、公理、定義の安全性を列挙する。
同じ五定理の論理的な closure もたどり、依存した定義の安全性と、公理の名前を取得する。
標準の三公理以外の名前がないことと、`unsafe` と `partial` の定義の件数が 0 であることを確認した。
記録は `/private/tmp/golem-0351-ident-capture-doc-reproduce.log` で、終了コードは 0 だった。
上の全体検証と同じ `PATH`、`LEAN`、`PEG_HS`、`CABAL_PLAN` を指定し、リポジトリのルートで実行する。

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
task_proof=$(mktemp -d /private/tmp/golem-ident-doc-dependencies-XXXXXX)
trap 'rm -rf "$task_proof"' EXIT HUP INT TERM
node experiments/parser-fmt-proof/grammar/generate.mjs --fragment \
  modules/golem-parser/grammar/Golem.hpeg "$task_proof/Generated.lean"
for task_module in PegModel PegModelTest LineBoundaryTotal ExpressionIdentTotal WordRoundTrip StringRoundTrip ArgumentsRoundTrip QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering CstWrapperMetadata CstWrapper TokenLowering KeywordTrace ExprIdentTrace ExprIdentCapture; do
  cp "experiments/parser-fmt-proof/grammar/$task_module.lean" "$task_proof/"
done
cd "$task_proof"
export LEAN_PATH=$task_proof
for task_module in PegModel Generated PegModelTest LineBoundaryTotal ExpressionIdentTotal WordRoundTrip StringRoundTrip ArgumentsRoundTrip QuotedArgumentRules QuotedKeywords PrintedArguments QuotedCanonical MixedKeywords KeywordLowering CstWrapperMetadata CstWrapper TokenLowering KeywordTrace ExprIdentTrace ExprIdentCapture; do
  "$task_lean" -o "$task_module.olean" "$task_module.lean" > "$task_module.log" || { cat "$task_module.log"; exit 1; }
done
cat > Inspect.lean <<'LEAN'
import Lean
import ExprIdentCapture
open Lean Elab Command
run_cmd do
  let env ← getEnv
  for (name, info) in env.constants.toList do
    let some index := env.getModuleIdxFor? name | continue
    unless [`ExprIdentTrace, `ExprIdentCapture].contains env.allImportedModuleNames[index.toNat]! do continue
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
      elabCommand (← `(#print axioms $(mkIdent name)))
    | _ => pure ()
LEAN
"$task_lean" Inspect.lean
cat > LogicalClosure.lean <<'LEAN_CLOSURE'
import Lean
import ExprIdentCapture
open Lean Elab Command
run_cmd do
  let env ← getEnv
  let targets := env.constants.toList.filterMap fun (name, info) => do
    let index ← env.getModuleIdxFor? name
    if !([`ExprIdentTrace, `ExprIdentCapture].contains env.allImportedModuleNames[index.toNat]!) then none else
      match info with
      | .thmInfo _ => some name
      | _ => none
  let mut pending := targets
  let mut visited : NameSet := {}
  let mut unsafeCount := 0
  let mut partialCount := 0
  let mut axioms : List Name := []
  while !pending.isEmpty do
    let name := pending.head!
    pending := pending.tail!
    if visited.contains name then continue
    visited := visited.insert name
    let some info := env.find? name | continue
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
    | .axiomInfo _ => axioms := name :: axioms
    | _ => pure ()
    pending := refs ++ pending
  logInfo m!"CLOSURE targets={targets.length} visited={visited.toList.length} unsafe={unsafeCount} partial={partialCount}"
  logInfo m!"AXIOMS {axioms}"
LEAN_CLOSURE
"$task_lean" LogicalClosure.lean
)
```

次の SHA-256 は、この全体検証の入力である。

| ソース | SHA-256 |
| --- | --- |
| `experiments/parser-fmt-proof/grammar/ExprIdentTrace.lean` | `5e66706f4511f954500ab4ab47cf2468e40a8a389b166eb19d41f4e331de3624` |
| `experiments/parser-fmt-proof/grammar/ExprIdentCapture.lean` | `7636977af6698e2ed93c19697589fc464d071fd448962d9f032f530de20fd599` |
| `experiments/parser-fmt-proof/grammar/ExprIdentCaptureBoundary.lean` | `794418d1e79b46b2b2da6957c0c9130a4250e67ba08a34d81ed2a434ff2a1f3e` |
| `experiments/parser-fmt-proof/grammar/ident-capture-cases.mjs` | `ac092d577aba682b35db0eefbef8da201507f9c36cb43b1271711c4a2ccc6374` |
| `experiments/parser-fmt-proof/grammar/verify-ident-capture.mjs` | `d93eafd329aea3fc8a95db6146ae65e9490a07cdb0b414a9ce63a3ca952c0d43` |
| `experiments/parser-fmt-proof/grammar/test.mjs` | `7fc4ac43724499489507620e93f5b789236e04c2107c578ad756cc22804491f8` |
| `experiments/parser-fmt-proof/grammar/PegModel.lean` | `ed53cc0f53e7fac9410067115c1be025875481248841eeaf119b138684014d09` |
| `experiments/parser-fmt-proof/grammar/ExpressionIdentTotal.lean` | `63807f8d0677420b21357b162321e59531f7995f1720ce960467ea05b67355c3` |
| `experiments/parser-fmt-proof/grammar/LineBoundaryTotal.lean` | `39f76be3ed775d3545de398138e6f239e9825d938ecdb6ea88c750b0b4f65604` |
| `experiments/parser-fmt-proof/grammar/CstWrapper.lean` | `3cae7500cf580185c52a5dd064ad3fe5b22a0ff6f48c99c8b41c8d5fd4a4ddd8` |
| `experiments/parser-fmt-proof/grammar/KeywordTrace.lean` | `71a1011f1d8932b47977f1c69652193c27d4b0508fc8ade22c86dec00108f622` |
| `experiments/parser-fmt-proof/native-runner.mjs` | `e10323c70de87135fc4335cdf0826537f8682fd121f033ae413350e35901a612` |
| `experiments/parser-fmt-proof/native-runner.test.mjs` | `f85439bf6326365e8a9b124fc5a6085eb91e42a71ac62f86162fe3ffb27eee79` |
| `experiments/parser-fmt-proof/arguments/NativeExprIdent.hs` | `df3cf7f26de92895a644946c89094a0424aaf512d0691b2f44988133800e1202` |
| `experiments/parser-fmt-proof/arguments/ident-values.native-test.mjs` | `25e3b6aa0b12db0ae691e6489e66e222dd7db21b8e27b205dc3a3bd9df3e089a` |
| `modules/golem-parser/grammar/Golem.hpeg` | `82c0987f5952d519c27cb137c5fe31c77b5c3d7db6c36cdae902a4b9cec7eefb` |

この文書の全体ハーネスの件数は、checkpoint `ea5facefb6602768d37f53918f4d9051f9a80684` の検証を示す。
後続の [変数パスの捕捉と名前列](0351-var-path-capture-proof-dependencies.md) は、予約語のガードと任意長の名前列の合成を追加するが、全 AST、全診断と fmt の一般証明は引き続き未完了である。
