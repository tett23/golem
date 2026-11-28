# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 変数の捕捉形と名前の変換

## 対象と範囲

開始時の基準は `9ed4fff8a3bff7d4e44d8a9fb52920258c6325a3` と、この変更である。
Reader の増分を含む main `c734ae0c7e1a18904c705725ac7d1f71ce5f0a88` を通常マージし、`000109220b8786f61f734a1bf556d0d14c8cbe1e` へ統合した。
新しい十ファイルと、その依存の計算はこの統合で変わっていない。
Lean 4.7.0 で一般定理 27 本と境界 28 件を確認したが、root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品の parser、公開 IR、CI の構成と予算は変えていない。

既存の [変数の捕捉](0351-var-path-capture-proof-dependencies.md) は、認識結果と捕捉した名前などを扱った。
今回は捕捉に成功した場合の子の形を計算から導き、本体の識別子の分類を表す射影と既存の名前の射影を接続する。
単一の識別子だけでなく、ドットと式中の空白やコメントを含む変数パスを扱う。

## 識別子の分類と捕捉形

`ExprIdentConvertedNames.names` は `Element` の直接の token を走査する。
`ExprIdent`、`Ident` と `SetIdent` の三タグの payload を元の順に選ぶ。
これは `Convert.kindForToken` が三タグを `KIdent` へ分類し、`Lower.expr` が `NVarExpr` の直接の `KIdent` を選ぶことに対応する。
新しい IR 型や Haskell の実行のモデル全体を作ったものではない。

一方、既存の `ExprIdentTrace.lower` は `ExprIdent` だけを選ぶ。
したがって任意の `Element` 列で二つの射影が一致するとは主張しない。
`Ident` と `SetIdent` を直接与えると差が生じる対照を残す。
一致は、実際の捕捉計算から導いた到達する子の形に依存する。

`ExprIdentLoweringShape` は、単一の識別子の捕捉成功だけから、一個の `ExprIdent` token と `consumed input rest` の payload を導く。
`ExprIdentConvertedNames` は、その成功条件から変換用の射影の payload と既存の射影との一致を導く。
字句の条件、名前の非空や子の捕捉成功を新しい公開前提には置かない。

`TriviaIdentifierExclusion.Fields` は、全要素が `Ws`、`Comment` と `ProofComment` の token だけである平坦な列を表す。
式中の空白の捕捉成功からこの形を fuel の帰納で導き、二つの名前の射影がともに空であることへ接続する。
`ES` と `ExprComment` の実際の選択肢と inline の metadata は内部で扱う。
`Excluded` はエラーと不一致で真となる内部の述語であり、公開の `I1_` の二本は明示的な捕捉成功を前提とする。

この平坦形は、単に直接の名前の射影が空であるという性質より強い。
`Convert.element` は未分類の rule node の子を再帰的に取り出すため、node の内部に隠れた識別子も区別する必要がある。
平坦形は node 自体を許さず、子の識別子を直接の射影が見落とす場合も排除する。

`VarPathLoweringShape.Fields` は、`ExprIdent`、`Dot` と上記の三つの trivia の token だけの平坦な列を表す。
`readExpr_excluded` は `Supported` な式に対する補助的な一般定理であり、この条件を省いた主張ではない。
実 `VarExpr` の選択肢が `Supported` であることは内部の `actual_supported` で導く。
そのため二つの公開 `I1_` は、捕捉成功だけから単一の `VarExpr` node と平坦な子、名前の射影の一致を得る。
子の形や欲しい名前の列を公開前提には置かない。

## 既存の認識定理との接続

`VarPathTrace.I1_erasure` は任意の fuel と入力で成立する既存の一般定理である。
正規入力と余裕の fuel を使う `VarPathCanonical` の定理とは範囲が異なる。
今回この消去の定理自体を再実装していない。

`VarPathRecognitionLowering.I1_recognition_lowering` の唯一の公開前提は、生の実 PEG モデルの `VarExpr` の認識成功である。
既存の消去の定理と捕捉結果の分岐から、同じ fuel と残入力での捕捉成功を内部で導く。
その結果へ新しい名前の定理を適用し、捕捉成功、単一の node と変換用の名前の射影を一つに接続する。
全 Haskell parser の実行や原稿全体の AST の同値を、この接続だけで保証したとは扱わない。

## 手書きの定理と定義

対象は五つの本体モジュールで、境界の五モジュールの 28 式は依存件数へ含めない。
手書きは一般定理 27 本と定義五つの計 32 宣言である。
公開 17 宣言と private 15 宣言で、公開定理は 12 本である。
表の private 名も完全名で示す。

| 宣言 | 位置 | 範囲 | 前提と結論 |
| --- | --- | --- | --- |
| `ExprIdentConvertedNames.names` | [8 行](../../experiments/parser-fmt-proof/grammar/ExprIdentConvertedNames.lean#L8) | 公開 | 三種の識別子 token の payload を順に選ぶ。 |
| `ExprIdentConvertedNames.I1_capture_names` | [14 行](../../experiments/parser-fmt-proof/grammar/ExprIdentConvertedNames.lean#L14) | 公開 | 単一識別子の捕捉成功から変換用の名前の payload を導く。 |
| `ExprIdentConvertedNames.I1_capture_lower` | [20 行](../../experiments/parser-fmt-proof/grammar/ExprIdentConvertedNames.lean#L20) | 公開 | 同じ成功から二つの名前の射影の一致を導く。 |
| `ExprIdentLoweringShape.I1_capture_shape` | [6 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLoweringShape.lean#L6) | 公開 | 単一識別子の捕捉成功から、一個の `ExprIdent` token と `consumed input rest` の payload を導く。 |
| `ExprIdentLoweringShape.I1_read_value` | [19 行](../../experiments/parser-fmt-proof/grammar/ExprIdentLoweringShape.lean#L19) | 公開 | 識別子の捕捉成功から単一の消費 payload を導く。 |
| `TriviaIdentifierExclusion.Fields` | [7 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L7) | 公開 | 成功した子の平坦な token タグの範囲を表す。 |
| `TriviaIdentifierExclusion.Excluded` | [10 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L10) | 公開 | 成功時は Fields、エラーと不一致では真となる。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.project_excluded` | [14 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L14) | private | 許された参照の捕捉から token の条件を導く。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.append_excluded` | [33 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L33) | private | 子の条件を列の連結で保つ。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.sequence_excluded` | [53 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L53) | private | 子の成功時の条件から列の計算の条件を導く。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.choices_excluded` | [72 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L72) | private | 選択肢の成功時の条件を順序付き選択へ接続する。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.finish_excluded` | [93 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L93) | private | 実 trivia の包装で子の条件を保つ。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.es_supported` | [106 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L106) | private | 実 ES の式が Supported である。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.comment_supported` | [126 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L126) | private | 実 ExprComment の式が Supported である。 |
| `TriviaIdentifierExclusion.readExpr_excluded` | [135 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L135) | 公開 | Supported な式について fuel 帰納で Excluded を導く。 |
| `TriviaIdentifierExclusion.capture_excluded` | [178 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L178) | 公開 | 任意の fuel と入力の trivia 計算が Excluded を満たす。 |
| `TriviaIdentifierExclusion.I1_token_tags` | [181 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L181) | 公開 | trivia の捕捉成功から平坦な三タグだけの列を導く。 |
| `_private.TriviaIdentifierExclusion.0.TriviaIdentifierExclusion.fields_empty` | [187 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L187) | private | 平坦な三タグの条件から両方の名前の射影が空と導く。 |
| `TriviaIdentifierExclusion.I1_capture` | [199 行](../../experiments/parser-fmt-proof/grammar/TriviaIdentifierExclusion.lean#L199) | 公開 | 同じ成功から二つの直接の名前の射影が空となることを導く。 |
| `VarPathLoweringShape.Fields` | [7 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L7) | 公開 | 成功した子の平坦な token タグの範囲を表す。 |
| `VarPathLoweringShape.Excluded` | [10 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L10) | 公開 | 成功時は Fields、エラーと不一致では真となる。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.project_excluded` | [14 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L14) | private | 許された参照の捕捉から token の条件を導く。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.trivia_excluded` | [32 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L32) | private | trivia の三タグの結果を変数パスの五タグへ接続する。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.append_excluded` | [47 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L47) | private | 子の条件を列の連結で保つ。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.sequence_excluded` | [67 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L67) | private | 子の成功時の条件から列の計算の条件を導く。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.choices_excluded` | [86 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L86) | private | 選択肢の成功時の条件を順序付き選択へ接続する。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.actual_supported` | [107 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L107) | private | 実 VarExpr の選択肢が Supported である。 |
| `VarPathLoweringShape.readExpr_excluded` | [127 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L127) | 公開 | Supported な式について fuel 帰納で Excluded を導く。 |
| `VarPathLoweringShape.I1_capture_shape` | [180 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L180) | 公開 | 変数パスの捕捉成功から、一個の `VarExpr` node と平坦な五タグの子の形を導く。 |
| `_private.VarPathLoweringShape.0.VarPathLoweringShape.fields_names` | [203 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L203) | private | 平坦な五タグの条件から二つの名前の射影の一致を導く。 |
| `VarPathLoweringShape.I1_names` | [215 行](../../experiments/parser-fmt-proof/grammar/VarPathLoweringShape.lean#L215) | 公開 | 変数の捕捉成功から VarExpr の子と二つの名前の射影を接続する。 |
| `VarPathRecognitionLowering.I1_recognition_lowering` | [7 行](../../experiments/parser-fmt-proof/grammar/VarPathRecognitionLowering.lean#L7) | 公開 | 同 fuel の実認識成功から捕捉形と名前の射影へ接続する。 |

生成 129 宣言は公開 19 個と private 110 個で、分岐、列の計算や再帰の展開などに由来する。
全対象は 80 定理、80 定義と生成実行用の axiom 一個の計 161 宣言である。
旧四モジュールの調査は 79 定理と 80 定義と axiom 一個であり、最後の接続で定理一個だけが増えた。
元の調査を上書きせず、五モジュールの記録を別に保存した。

## 公理と論理依存

全 80 定理の型、証明項、直接参照と `#print axioms` を取得した。
標準三公理を使う十本、`propext` だけの 26 本、公理なしの 44 本だった。
`propext` は命題の同値から等式を得る Prop の公理である。
`Quot.sound` は商の関係から等式を得る Prop の公理である。
`Classical.choice` は非空の型から値を選び、Prop ではない。
三つは環境では unsafe ではない。

独自の論理公理はない。
`sorry`、`admit` と `sorryAx` の使用と間接依存もない。
80 定義のうち safe は 24 個、unsafe は生成された 56 個で、partial はない。
生成実行用の `List.filterMap` の unsafe axiom 一個は関数型であり、Prop ではない。
完全名は `List.filterMap._at.ExprIdentConvertedNames.names._spec_1`、型は `(x : List CstWrapper.Element) → (fun x => (fun x => List (List Char)) x) x` である。
この宣言は論理 closure には参照されていない。

全定理の型と証明項から、定義と opaque の本体、recursor の規則の右辺までたどった和集合は 1,225 定数だった。
unsafe 定義、partial 定義、unsafe axiom と欠けた参照はすべてゼロだった。
旧四モジュールの 1,168 定数との差は 57 定数である。
生成実行用の `_cstage2` など 36 宣言の Prop 分類が取得できなかったことは、論理参照の欠落とは区別する。

### 公理の依存図

矢印は公理から、それを推移的に使う定理群へ向ける。

```mermaid
flowchart LR
  P[propext] --> Three[標準三公理10本]
  Q[Quot.sound] --> Three
  C[Classical.choice] --> Three
  P --> OnlyP[propextだけ26本]
  None[公理なし44本]
  Runtime[生成実行用unsafe axiom1は論理依存なし]
```

### 定理と定義の依存図

実線は型か elaboration 後の証明項に現れる、表の手書き宣言の直接参照である。
生成補助宣言と外部を経る全ての経路は省略し、その全参照は末尾のコードで取得する。
最後の接続が使う既存の消去定理も示す。

```mermaid
flowchart LR
  N0["ExprIdentConvertedNames.names"]
  N1["ExprIdentConvertedNames.I1_capture_names"]
  N2["ExprIdentConvertedNames.I1_capture_lower"]
  N3["ExprIdentLoweringShape.I1_capture_shape"]
  N4["ExprIdentLoweringShape.I1_read_value"]
  N5["TriviaIdentifierExclusion.Fields"]
  N6["TriviaIdentifierExclusion.Excluded"]
  N7["TriviaIdentifierExclusion.project_excluded"]
  N8["TriviaIdentifierExclusion.append_excluded"]
  N9["TriviaIdentifierExclusion.sequence_excluded"]
  N10["TriviaIdentifierExclusion.choices_excluded"]
  N11["TriviaIdentifierExclusion.finish_excluded"]
  N12["TriviaIdentifierExclusion.es_supported"]
  N13["TriviaIdentifierExclusion.comment_supported"]
  N14["TriviaIdentifierExclusion.readExpr_excluded"]
  N15["TriviaIdentifierExclusion.capture_excluded"]
  N16["TriviaIdentifierExclusion.I1_token_tags"]
  N17["TriviaIdentifierExclusion.fields_empty"]
  N18["TriviaIdentifierExclusion.I1_capture"]
  N19["VarPathLoweringShape.Fields"]
  N20["VarPathLoweringShape.Excluded"]
  N21["VarPathLoweringShape.project_excluded"]
  N22["VarPathLoweringShape.trivia_excluded"]
  N23["VarPathLoweringShape.append_excluded"]
  N24["VarPathLoweringShape.sequence_excluded"]
  N25["VarPathLoweringShape.choices_excluded"]
  N26["VarPathLoweringShape.actual_supported"]
  N27["VarPathLoweringShape.readExpr_excluded"]
  N28["VarPathLoweringShape.I1_capture_shape"]
  N29["VarPathLoweringShape.fields_names"]
  N30["VarPathLoweringShape.I1_names"]
  N31["VarPathRecognitionLowering.I1_recognition_lowering"]
  N0 --> N1
  N3 --> N1
  N0 --> N2
  N3 --> N2
  N3 --> N4
  N5 --> N6
  N6 --> N7
  N5 --> N7
  N5 --> N8
  N6 --> N8
  N6 --> N9
  N8 --> N9
  N6 --> N10
  N6 --> N11
  N5 --> N11
  N6 --> N14
  N7 --> N14
  N11 --> N14
  N12 --> N14
  N13 --> N14
  N10 --> N14
  N9 --> N14
  N8 --> N14
  N6 --> N15
  N14 --> N15
  N5 --> N16
  N6 --> N16
  N15 --> N16
  N5 --> N17
  N0 --> N17
  N0 --> N18
  N17 --> N18
  N16 --> N18
  N19 --> N20
  N20 --> N21
  N19 --> N21
  N20 --> N22
  N5 --> N22
  N16 --> N22
  N19 --> N23
  N20 --> N23
  N20 --> N24
  N23 --> N24
  N20 --> N25
  N20 --> N27
  N22 --> N27
  N21 --> N27
  N25 --> N27
  N24 --> N27
  N23 --> N27
  N19 --> N28
  N20 --> N28
  N27 --> N28
  N26 --> N28
  N19 --> N29
  N0 --> N29
  N19 --> N30
  N0 --> N30
  N28 --> N30
  N29 --> N30
  N0 --> N31
  N19 --> N31
  N30 --> N31
  Existing[VarPathTrace.I1_erasure] --> N31
```

## 赤と変異の対照

リポジトリに新しい API がない赤を先に保存した。
実 `Golem.hpeg` から生成した `Generated.sourceSha256` が入力の SHA と一致した。
十ソースを試作とリポジトリと新しい cache で byte 比較し、全依存と逆依存の 36 モジュールを旧 olean なしで構築した。
一般定理 27 本と境界 28 件はローカル Lean で成功した。

新しい検査には五つの計算変異を接続した。
単一識別子の捕捉を二重にする変異は計算のコンパイル後に捕捉形の一般定理が拒否する。
変換後の payload を空にする変異は、形が同じままでも名前の対応の一般定理が拒否する。
trivia に `Ident` token を加える場合と、`ES` node の内部へ同じ token を隠す場合は、平坦な token 列の一般定理が拒否する。
後の node の対照は二つの直接の名前の射影が空のままでも、子を展開すると識別子が見えることを区別する。

最後の変異は、捕捉を変えず名前の列だけを逆順にする。
元の捕捉形の命題と証明は通るが、名前の対応の一般定理と二つの異なる名前の実行対照が拒否する。
古い canonical の証明の失敗を新しい拒否には数えない。
既存の消去定理を使う最後の接続を、新しい parser の動作の変異として数えてもいない。

各変異は fresh な計算だけのモジュールをコンパイルしてから、原文の新しい一般証明を検査する。
未知名、import、構文と計算の深さの失敗を意味の拒否へ数えない。
局所の検査は十モジュール、五つの意味変異と五つの実行対照、閉じた 15 式を含み、実終了コード 0 となった。
全ハーネスはまだこの増分で実行していない。

## 本体との境界と再現

本体の `Convert.hs:79–81` の識別子分類と同 `129–136` の node の展開、`Lower.hs:351` の直接子の抽出を読み取りで照合した。
既存のローカル専用観測器の本体 AST と fmt の有限比較は保持するが、今回その Haskell 側の対象を増やしたとは主張しない。
新しい MJS の局所検査は Lean だけを使い、新しい GHC の依存や CI の観測器を追加していない。

名前の非空と字句妥当性、本体の Haskell の変換全体との一般一致、原稿位置、全 AST と評価と fmt の往復は未完了である。
この成功条件付きの接続だけで root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) の全受入条件を完了にしない。

| 入力 | SHA-256 |
| --- | --- |
| `ExprIdentLoweringShape.lean` | `dee33a2cfa617a73974105a3b08b6cb5f9a059fd31c24f57a85b392f46060888` |
| `ExprIdentLoweringShapeBoundary.lean` | `7d1261d99c5c2d995f1f2371550b5feb3603bee93b3b71e47cc32d4832c69682` |
| `ExprIdentConvertedNames.lean` | `22848caf484e18f4c02c83d3ec30ffbcad5d9b0125799d12317d36a38aff10df` |
| `ExprIdentConvertedNamesBoundary.lean` | `209ba95d329c0adc018c7ac4dcf1b3a4f8b43cfa69c0e3eea1f530b11fecf9f8` |
| `TriviaIdentifierExclusion.lean` | `dca936aafbb0e581d2e3d06533ddd83add0c090f1482a012492a83f9b6fca110` |
| `TriviaIdentifierExclusionBoundary.lean` | `644c326f3f5e9cd2efe556bfdeb044d680c773a758b4168741b3c3903d6c5494` |
| `VarPathLoweringShape.lean` | `03908940558f5e6aea3a3aa1ec809353341c24b97bd9376a887869931880530a` |
| `VarPathLoweringShapeBoundary.lean` | `dc1af6d2323569855af6f664ba77e5ccc0c9a0c0033e255942650333e4e6f7d9` |
| `VarPathRecognitionLowering.lean` | `08dd3310ecd6e46f67d5fd4c7340c254b5afcb8b89ee19f3ccc383903800bac1` |
| `VarPathRecognitionLoweringBoundary.lean` | `980ed650c889d7fd6a46774168cb9e7a193be6ee1ba33c24e0d5378ec0162ca2` |

新しい接続を含む fresh な構築は `/private/tmp/golem-0351-varpath-lowering-bridge-repo-cache-nov29` に保存した。
元の四モジュールの調査は `/private/tmp/golem-0351-varpath-lowering-survey-nov29`、五モジュールの調査は `/private/tmp/golem-0351-varpath-lowering-bridge-survey-nov29` に分けた。
型、証明項と公理の実出力、論理 closure、生成宣言の安全性と SHA の記録を含む。
最初の八モジュールの局所検査は `/private/tmp/golem-0351-identifier-lowering-focus-nov29`、最後の接続を含む検査は `/private/tmp/golem-0351-identifier-lowering-bridge-focus-nov29` にある。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

全検査でも、native parser のコンパイラーを `PATH` で GHC 9.10.3 に固定する。
PEG のバイナリーは pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` に対応する。
新しい証明の成否はローカルで先に確定し、CI の構成や必須検査、予算を変更しない。

## 生成定理の一覧

生成 53 定理の完全名を、分岐と再帰の等式や特殊化した計算の補助定理として環境から取得した。
型と証明項も手書きの一般定理と同じ調査に含める。

- `TriviaIdentifierExclusion._auxLemma.1`
- `TriviaIdentifierExclusion._auxLemma.2`
- `VarPathLoweringShape._auxLemma.1`
- `VarPathLoweringShape._auxLemma.2`
- `_private.ExprIdentLoweringShape.0.ExprIdentTrace.lower.match_1.eq_1`
- `_private.ExprIdentLoweringShape.0.ExprIdentTrace.lower.match_1.eq_2`
- `_private.ExprIdentLoweringShape.0.List.filterMap._eq_1`
- `_private.ExprIdentLoweringShape.0.List.filterMap._eq_2`
- `_private.ExprIdentLoweringShape.0.List.isEmpty.match_1.eq_1`
- `_private.ExprIdentLoweringShape.0.List.isEmpty.match_1.eq_2`
- `_private.TriviaIdentifierExclusion.0.CstWrapper.project.match_1.eq_1`
- `_private.TriviaIdentifierExclusion.0.CstWrapper.project.match_1.eq_2`
- `_private.TriviaIdentifierExclusion.0.CstWrapper.project.match_1.eq_3`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr._eq_1`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr._eq_2`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr.match_1.eq_1`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr.match_1.eq_2`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr.match_1.eq_3`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr.match_3.eq_1`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.readExpr.match_3.eq_2`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence._eq_1`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence._eq_2`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence.match_1.eq_1`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence.match_1.eq_2`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence.match_1.eq_3`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence.match_2.eq_1`
- `_private.TriviaIdentifierExclusion.0.ExpressionTriviaTrace.sequence.match_2.eq_2`
- `_private.TriviaIdentifierExclusion.0.List.foldlM._eq_1`
- `_private.TriviaIdentifierExclusion.0.List.foldlM._eq_2`
- `_private.TriviaIdentifierExclusion.0.List.foldlM.match_1.eq_1`
- `_private.TriviaIdentifierExclusion.0.List.foldlM.match_1.eq_2`
- `_private.TriviaIdentifierExclusion.0.PegModel.foldChoice.match_1.eq_1`
- `_private.TriviaIdentifierExclusion.0.PegModel.foldChoice.match_1.eq_2`
- `_private.VarPathLoweringShape.0.CstWrapper.project.match_1.eq_1`
- `_private.VarPathLoweringShape.0.CstWrapper.project.match_1.eq_2`
- `_private.VarPathLoweringShape.0.CstWrapper.project.match_1.eq_3`
- `_private.VarPathLoweringShape.0.List.foldlM._eq_1`
- `_private.VarPathLoweringShape.0.List.foldlM._eq_2`
- `_private.VarPathLoweringShape.0.List.foldlM.match_1.eq_1`
- `_private.VarPathLoweringShape.0.List.foldlM.match_1.eq_2`
- `_private.VarPathLoweringShape.0.PegModel.foldChoice.match_1.eq_1`
- `_private.VarPathLoweringShape.0.PegModel.foldChoice.match_1.eq_2`
- `_private.VarPathLoweringShape.0.VarPathTrace.readExpr._eq_1`
- `_private.VarPathLoweringShape.0.VarPathTrace.readExpr._eq_2`
- `_private.VarPathLoweringShape.0.VarPathTrace.readExpr.match_2.eq_1`
- `_private.VarPathLoweringShape.0.VarPathTrace.readExpr.match_2.eq_2`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence._eq_1`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence._eq_2`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence.match_1.eq_1`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence.match_1.eq_2`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence.match_1.eq_3`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence.match_2.eq_1`
- `_private.VarPathLoweringShape.0.VarPathTrace.sequence.match_2.eq_2`

## 全宣言と公理取得の最小コード

同じ入力を構築した環境で次を実行し、全対象の型、証明項、直接参照と公理を列挙する。
定義、opaque と recursor の規則を含む論理 closure も取得する。
この文書からコードを抽出して実行し、実終了コード 0 と元の調査出力との byte 一致を確認した。

```lean
import Lean
import VarPathRecognitionLowering
open Lean Elab Command Meta
def handwritten : List String := ["ExprIdentLoweringShape.I1_capture_shape","ExprIdentLoweringShape.I1_read_value","ExprIdentConvertedNames.names","ExprIdentConvertedNames.I1_capture_names","ExprIdentConvertedNames.I1_capture_lower","TriviaIdentifierExclusion.Fields","TriviaIdentifierExclusion.Excluded","TriviaIdentifierExclusion.project_excluded","TriviaIdentifierExclusion.append_excluded","TriviaIdentifierExclusion.sequence_excluded","TriviaIdentifierExclusion.choices_excluded","TriviaIdentifierExclusion.finish_excluded","TriviaIdentifierExclusion.es_supported","TriviaIdentifierExclusion.comment_supported","TriviaIdentifierExclusion.readExpr_excluded","TriviaIdentifierExclusion.capture_excluded","TriviaIdentifierExclusion.I1_token_tags","TriviaIdentifierExclusion.fields_empty","TriviaIdentifierExclusion.I1_capture","VarPathLoweringShape.Fields","VarPathLoweringShape.Excluded","VarPathLoweringShape.project_excluded","VarPathLoweringShape.trivia_excluded","VarPathLoweringShape.append_excluded","VarPathLoweringShape.sequence_excluded","VarPathLoweringShape.choices_excluded","VarPathLoweringShape.actual_supported","VarPathLoweringShape.readExpr_excluded","VarPathLoweringShape.I1_capture_shape","VarPathLoweringShape.fields_names","VarPathLoweringShape.I1_names","VarPathRecognitionLowering.I1_recognition_lowering"]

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
  let modules : List Name := [`ExprIdentLoweringShape,`ExprIdentConvertedNames,`TriviaIdentifierExclusion,`VarPathLoweringShape,`VarPathRecognitionLowering]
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
