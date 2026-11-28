# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 捕捉成功と実 PEG 入口の認識

## 対象と範囲

基準は `ce4d0941ef9c174ed15f4d4fd587d95904e09490` と、この変更である。
Lean 4.7.0 で、生成文法を読む捕捉モデルの成功から、同じ実 PEG 入口の認識成功を導いた。
対象は `Argument`、`KeywordArgument`、`KwArg` と `PosArg` の四入口である。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体は未完了である。
製品の parser、CI の構成と予算を変更したものではない。

先行する [捕捉と文字列の復元](0351-cst-prefix-lossless-proof-dependencies.md) と [引数の変換](0351-argument-lowering-proof-dependencies.md) は、成功した捕捉の内容を扱う。
しかし、文字列を復元でき、変換後の値も捕捉と一致することだけでは、実 PEG がその入力を受け入れるとは限らない。
今回の定理は、この別の条件を捕捉の計算から導く。

## 適合という述語

`Compatible` は、捕捉モデルの結果と生の認識結果を比較する述語である。
捕捉モデルが成功なら、生の認識も同じ残入力で成功する。
捕捉モデルが不一致なら、生の認識も不一致になる。
捕捉モデルがエラーなら、この述語は真となり、生の認識へ結論を置かない。

したがって、全結果で捕捉を消せば生の認識に一致するという等式ではない。
例えば `[=1 + 2]]` では、生の `Argument` の認識は成功するが、捕捉モデルは未対応の非 token のエラーとなる。
この対照を境界へ残し、モデルの未対応を生の parser の拒否とは扱わない。
モデルで受理するすべての入力や、全文書の受理を保証する定理でもない。

公開した四つの `I1_` 定理は、入口の捕捉計算の成功だけを前提とする。
子の認識成功や欲しい残入力の認識結果を前提には置かない。
生成された文法の参照と順序付き選択を展開し、子の適合を内部で導く。
親と子の参照で減る fuel も実際の計算に合わせ、捕捉と生の入口は同じ fuel で比較する。

最初のモジュールは `ArgValue` と `Argument` を扱う。
後のモジュールは、この結果を利用して名前付きの引数と、先読みを含む `PosArg` を扱う。
`KwArg` の splat などのモデルのエラーを、認識成功の前提に置き換えない。

## 手書きの定理と定義

対象は `CaptureSoundness` と `CaptureSoundnessExtended` の二モジュールである。
境界ファイルの計 16 式は、次の依存件数には含めない。
手書きは一般定理 30 本と定義二つの計 32 宣言で、公開 11 宣言と private 21 宣言に分かれる。
一般定理の公開は十本、private は 20 本である。

| 宣言 | 位置 | 公開範囲 | 概要 |
| --- | --- | --- | --- |
| `CaptureSoundness.Compatible` | [6 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L6) | 公開 | 捕捉が成功または不一致なら、生の認識も同じ残入力または不一致になる。モデルのエラーには主張を置かない。 |
| `CaptureSoundness.leaf_compatible` | [10 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L10) | 公開 | 任意の文法と token の参照の投影から適合を導く。 |
| `_private.CaptureSoundness.0.CaptureSoundness.finish_compatible` | [22 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L22) | private | 捕捉を包む操作が適合を保つ。 |
| `_private.CaptureSoundness.0.CaptureSoundness.single_compatible` | [29 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L29) | private | 一個の参照を含む列で、子の適合から列全体の適合を導く。 |
| `_private.CaptureSoundness.0.CaptureSoundness.keep` | [39 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L39) | private | 成功後の処理と不一致時の分岐を接続する。 |
| `_private.CaptureSoundness.0.CaptureSoundness.choice_cons` | [47 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L47) | private | 順序付き選択の先頭と後続の計算を接続する。 |
| `_private.CaptureSoundness.0.CaptureSoundness.choices_compatible` | [63 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L63) | private | 各選択肢での適合から順序付き選択の適合を導く。 |
| `_private.CaptureSoundness.0.CaptureSoundness.raw_single` | [82 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L82) | private | 参照一個の生の列は、その参照を認識する計算に一致する。 |
| `CaptureSoundness.value_compatible` | [92 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L92) | 公開 | 実 ArgValue の選択肢を展開し、同じ fuel の適合を導く。 |
| `_private.CaptureSoundness.0.CaptureSoundness.argument_ref` | [119 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L119) | private | 生成文法の Argument 参照と実際の選択肢を接続する。 |
| `CaptureSoundness.argument_compatible` | [124 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L124) | 公開 | 子の ArgValue の適合を内部で導き、同じ fuel の Argument の適合を示す。 |
| `CaptureSoundness.I1_argument` | [152 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundness.lean#L152) | 公開 | Argument の捕捉成功だけから、同じ fuel と残入力の生の認識成功を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.finish_compatible` | [9 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L9) | private | 捕捉を包む操作が適合を保つ。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.single_compatible` | [16 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L16) | private | 一個の参照を含む列で、子の適合から列全体の適合を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.keep` | [26 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L26) | private | 成功後の処理と不一致時の分岐を接続する。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.choice_cons` | [34 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L34) | private | 順序付き選択の先頭と後続の計算を接続する。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.choices_compatible` | [50 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L50) | private | 各選択肢での適合から順序付き選択の適合を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.sequence_compatible` | [69 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L69) | private | 参照を読む関数の適合から、列の適合を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.choice_follow_compatible` | [98 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L98) | private | 対応した列の適合を、順序付き選択の実行へ接続する。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.choices_unbound` | [107 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L107) | private | 束縛のない選択肢について、既存の順序付き選択の実装と接続する。 |
| `CaptureSoundnessExtended.keyword_compatible` | [123 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L123) | 公開 | 名前、区切りと値を含む KeywordArgument の適合を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.kwargItems` | [159 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L159) | private | 生成文法の KwArg の二選択肢を表す private 定義。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.kwarg_ref` | [161 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L161) | private | 生の KwArg 参照を実際の選択肢へ展開する。 |
| `CaptureSoundnessExtended.kwarg_compatible` | [165 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L165) | 公開 | 先行する KeywordArgument の適合を内部で導き、KwArg の適合を示す。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.expression_compatible` | [201 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L201) | private | 参照と先読みの計算について適合を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.pos_sequence` | [215 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L215) | private | 実 PosArg の列を、先読みも含む生の列へ接続する。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.pos_choices` | [242 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L242) | private | PosArg の順序付き選択の適合を導く。 |
| `_private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.posarg_ref` | [265 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L265) | private | 生の PosArg 参照を生成文法の選択肢へ展開する。 |
| `CaptureSoundnessExtended.posarg_compatible` | [270 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L270) | 公開 | Argument の適合から PosArg の適合を導く。 |
| `CaptureSoundnessExtended.I1_keyword` | [305 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L305) | 公開 | KeywordArgument の捕捉成功だけから同じ fuel と残入力の生の認識成功を導く。 |
| `CaptureSoundnessExtended.I1_kwarg` | [312 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L312) | 公開 | KwArg の捕捉成功だけから同じ fuel と残入力の生の認識成功を導く。 |
| `CaptureSoundnessExtended.I1_posarg` | [319 行](../../experiments/parser-fmt-proof/grammar/CaptureSoundnessExtended.lean#L319) | 公開 | PosArg の捕捉成功だけから同じ fuel と残入力の生の認識成功を導く。 |

生成 196 宣言は、順序付き選択と列の分岐、再帰と計算の展開などに由来する。
公開六つと private 190 個で、定理 83 本と定義 113 個を含む。
対象全体では 113 定理と 115 定義、計 228 宣言となる。
完全名、型、証明項と直接参照を、末尾の取得コードで環境から列挙する。

## 公理と安全性

対象で新しく宣言した公理はない。
全 113 定理の `#print axioms` を取得した。
`propext` を使うものは 34 本、`Quot.sound` は 11 本、`Classical.choice` は十本、公理なしは 79 本だった。
公理を複数使う定理を含むため、この使用件数を単純には合計しない。

`propext` は命題の同値から等式を得る Prop の公理である。
`Quot.sound` は商の関係から等式を得る Prop の公理である。
`Classical.choice` は非空の型から値を選び、Prop ではない。
三つとも環境では unsafe ではない。

115 定義のうち safe は 28 個、unsafe は生成された 87 個で、partial はない。
手書きの定義に unsafe と partial はない。
生成された実行用の `_cstage2` など 60 件の型分類が取得できなかったことは、論理参照の欠落とは分けて記録する。
`sorry`、`admit` と `sorryAx` の使用と間接依存はない。

全定理の型と証明項から、定義と opaque の本体、recursor の規則の右辺までたどった和集合は 1,884 定数だった。
unsafe 定義、partial 定義、unsafe axiom と欠けた参照はすべてゼロだった。
生成実行用の宣言とカーネルが確認する論理依存を区別する。

### 公理の依存図

矢印は公理から、それを推移的に使う定理の集合へ向ける。
これらの集合には重なりがある。

```mermaid
flowchart LR
  P[propext] --> UsesP[34定理]
  Q[Quot.sound] --> UsesQ[11定理]
  C[Classical.choice] --> UsesC[10定理]
  None[公理なし79定理]
```

### 定理と定義の依存図

実線は型か elaboration 後の証明項に現れる、表の手書き宣言の直接参照である。
生成補助宣言と外部の定理を経る経路はこの図に含めず、全参照は末尾のコードで取得する。

```mermaid
flowchart LR
  N0["CaptureSoundness.Compatible"]
  N1["CaptureSoundness.leaf_compatible"]
  N2["CaptureSoundness.finish_compatible"]
  N3["CaptureSoundness.single_compatible"]
  N4["CaptureSoundness.keep"]
  N5["CaptureSoundness.choice_cons"]
  N6["CaptureSoundness.choices_compatible"]
  N7["CaptureSoundness.raw_single"]
  N8["CaptureSoundness.value_compatible"]
  N9["CaptureSoundness.argument_ref"]
  N10["CaptureSoundness.argument_compatible"]
  N11["CaptureSoundness.I1_argument"]
  N12["CaptureSoundnessExtended.finish_compatible"]
  N13["CaptureSoundnessExtended.single_compatible"]
  N14["CaptureSoundnessExtended.keep"]
  N15["CaptureSoundnessExtended.choice_cons"]
  N16["CaptureSoundnessExtended.choices_compatible"]
  N17["CaptureSoundnessExtended.sequence_compatible"]
  N18["CaptureSoundnessExtended.choice_follow_compatible"]
  N19["CaptureSoundnessExtended.choices_unbound"]
  N20["CaptureSoundnessExtended.keyword_compatible"]
  N21["CaptureSoundnessExtended.kwargItems"]
  N22["CaptureSoundnessExtended.kwarg_ref"]
  N23["CaptureSoundnessExtended.kwarg_compatible"]
  N24["CaptureSoundnessExtended.expression_compatible"]
  N25["CaptureSoundnessExtended.pos_sequence"]
  N26["CaptureSoundnessExtended.pos_choices"]
  N27["CaptureSoundnessExtended.posarg_ref"]
  N28["CaptureSoundnessExtended.posarg_compatible"]
  N29["CaptureSoundnessExtended.I1_keyword"]
  N30["CaptureSoundnessExtended.I1_kwarg"]
  N31["CaptureSoundnessExtended.I1_posarg"]
  N0 --> N1
  N0 --> N2
  N0 --> N3
  N4 --> N5
  N0 --> N6
  N5 --> N6
  N0 --> N8
  N2 --> N8
  N6 --> N8
  N7 --> N8
  N3 --> N8
  N1 --> N8
  N0 --> N10
  N2 --> N10
  N9 --> N10
  N6 --> N10
  N7 --> N10
  N3 --> N10
  N8 --> N10
  N0 --> N11
  N10 --> N11
  N0 --> N12
  N0 --> N13
  N14 --> N15
  N0 --> N16
  N15 --> N16
  N0 --> N17
  N0 --> N18
  N16 --> N18
  N17 --> N18
  N15 --> N19
  N0 --> N20
  N12 --> N20
  N19 --> N20
  N18 --> N20
  N8 --> N20
  N1 --> N20
  N21 --> N22
  N0 --> N23
  N21 --> N23
  N12 --> N23
  N22 --> N23
  N19 --> N23
  N18 --> N23
  N20 --> N23
  N1 --> N23
  N0 --> N24
  N0 --> N25
  N24 --> N25
  N0 --> N26
  N25 --> N26
  N15 --> N26
  N0 --> N28
  N12 --> N28
  N27 --> N28
  N19 --> N28
  N26 --> N28
  N10 --> N28
  N1 --> N28
  N0 --> N29
  N20 --> N29
  N0 --> N30
  N23 --> N30
  N0 --> N31
  N28 --> N31
```

## 赤と反対例

新しい API が存在しない赤を保存した後、二モジュールと境界を構築した。
実 `Golem.hpeg` から生成した `Generated.sourceSha` と、入力の SHA が一致した。
リポジトリの依存と逆依存の 29 モジュールを fresh に構築し、一般定理 30 本と境界 16 件が成功した。
試作、リポジトリと独立 cache の四ファイルは byte 一致した。

最初の計算の変異は、不一致を偽の捕捉成功へ変えるものと、成功時の残入力を元の入力へ戻すものである。
不一致から偽の空の語を作る場合、捕捉文字列の復元や単一の語という形だけは満たせる。
しかし、生の入口は不一致なので、今回の認識への接続は拒否する。
残入力を戻す変異も、成功した入口の生の残入力との違いを検出する。

後の三つの計算変異は `KeywordArgument`、`KwArg` と `PosArg` の不一致などを偽の成功へ変える。
`KwArg` では、未対応の非参照式のエラーを成功へ変える対照も含む。
古い計算例の証明と混ぜず、計算 prefix のコンパイルが通った後に新しい一般定理が拒否することを確認した。
後の三変異では、先行する `Argument` の新しい証明が通ることも先に確認した。
未知名や import、構文と計算の深さの失敗を意味の拒否には数えない。

外部の試作では、初期二変異に閉じた反対例八式と実行五件、後の三変異に閉じた反対例 12 式と実行九件を確認した。
実 PEG 入口の有限対照では、`]` は四入口のいずれでも 1:1 で拒否した。
これは入口を指定した parser の比較であり、原稿全体の拒否とは区別する。
リポジトリへ接続した focused 検査では、四モジュールと五つの変異、実行対照五件が成功した。
計算と影響する依存の計 42 モジュールを fresh に構築し、閉じた反対例 20 件も通った。
最初の実行対照の BEq の型エラーは意味の拒否に数えず、修復後に全対照を再実行した。
先行する Reader の増分 `4232c001a358eaa424e1fe8fef4fef1ecfaffad9` を通常マージし、統合版 `54a5e287952d41850e34b8b901621d457cf1b9b5` を保存した。
統合後に 44 モジュールを fresh に構築し、位置引数とキーワード引数、認識成功の三つの focused 検査は実終了コード 0 となった。
対象三組の依存調査も再取得し、元の調査出力とそれぞれ byte 一致した。
全ハーネスはローカルで実終了コード 0 となった。
151 規則で未対応選択肢ゼロ、正例の証明モジュール 134 個、変異 398 件、metadata 対照 16 件、本体 parser 167 例を検査した。
ローカル専用の本体 AST と fmt の 104 テスト、引数の 60 テスト、観測器を漏らさず実行する四つのテストも成功し、失敗と skip はゼロだった。
前後で形式的な検査の入力と文法、環境ファイルと CLI の計 239 個の SHA はすべて一致した。

## 再現と未完了の範囲

GHC 9.10.3、Lean 4.7.0 と peg-hs pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` を使う。
共有の Cabal plan、package DB と通常 CLI は読み取り専用で利用し、環境の依存を追加しない。
新しい証明の成否はローカルで先に確かめ、CI を試行錯誤の場所にはしない。
既存の CI の構成、必須検査と予算は変更しない。

API の赤と fresh な構築は `/private/tmp/golem-0351-soundness-repo-cache-nov29` に保存した。
計算変異、実行と native の対照は `/private/tmp/golem-0351-capture-soundness-trial-nov29` に保存した。
focused 検査のコマンドは `/private/tmp/golem-0351-soundness-verifier-focus-nov29/run.sh`、ログは同じ場所の `run.log` と `work/` に保存した。
公理調査は `/private/tmp/golem-0351-capture-soundness-survey-nov29` に取得コード、実出力、JSON と SHA を保存した。
リポジトリの環境で再取得した `/private/tmp/golem-0351-soundness-repo-inspect-nov29.log` は、元の出力と byte 一致した。

一般的な全域消去、全捕捉構文、全 AST の Haskell 変換、原稿位置、評価と整形の往復は未完了である。
今回の成功条件付きの接続だけで root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) の全受入条件を完了とはしない。


| 入力 | SHA-256 |
| --- | --- |
| `CaptureSoundness.lean` | `b8d686a3b4286e85a0f194b3a9bc6ad17d622980175481af11c25af00572d24b` |
| `CaptureSoundnessBoundary.lean` | `8f95a856b450da4cd589f6ac407370db3249f0203c237c19a54f651688bddfea` |
| `CaptureSoundnessExtended.lean` | `64041713a4abf6e5230af10af7ac3c540693cb983efbffd757a812b42ff8353b` |
| `CaptureSoundnessExtendedBoundary.lean` | `ee66f42d41f5022b82f194a7cc32893a3ed1444370df2959fd7fd2540cecb6da` |

## 生成定理の一覧

次の 83 本は、対象モジュールをビルドした環境に生成された定理の完全名である。
分岐の等式、再帰の展開と特殊化した計算の補助定理に由来する。
手書きの一般定理と同じく型と証明項、公理依存を取得対象に含めた。

- `CaptureSoundness._auxLemma.1`
- `CaptureSoundness._auxLemma.2`
- `CaptureSoundnessExtended._auxLemma.1`
- `CaptureSoundnessExtended._auxLemma.2`
- `_private.CaptureSoundness.0.KeywordTrace.choices._eq_1`
- `_private.CaptureSoundness.0.KeywordTrace.choices._eq_2`
- `_private.CaptureSoundness.0.KeywordTrace.choices.match_1.eq_1`
- `_private.CaptureSoundness.0.KeywordTrace.choices.match_1.eq_2`
- `_private.CaptureSoundness.0.KeywordTrace.choices.match_2.eq_1`
- `_private.CaptureSoundness.0.KeywordTrace.choices.match_2.eq_2`
- `_private.CaptureSoundness.0.KeywordTrace.sequence._eq_1`
- `_private.CaptureSoundness.0.KeywordTrace.sequence._eq_2`
- `_private.CaptureSoundness.0.KeywordTrace.sequence._eq_3`
- `_private.CaptureSoundness.0.KeywordTrace.sequence.match_1.eq_1`
- `_private.CaptureSoundness.0.KeywordTrace.sequence.match_1.eq_2`
- `_private.CaptureSoundness.0.KeywordTrace.sequence.match_1.eq_3`
- `_private.CaptureSoundness.0.KeywordTrace.sequence.match_2.eq_1`
- `_private.CaptureSoundness.0.KeywordTrace.sequence.match_2.eq_2`
- `_private.CaptureSoundness.0.KeywordTrace.sequence.match_2.eq_3`
- `_private.CaptureSoundness.0.List.foldlM._eq_1`
- `_private.CaptureSoundness.0.List.foldlM._eq_2`
- `_private.CaptureSoundness.0.List.foldlM.match_1.eq_1`
- `_private.CaptureSoundness.0.List.foldlM.match_1.eq_2`
- `_private.CaptureSoundness.0.PegModel.foldChoice.match_1.eq_1`
- `_private.CaptureSoundness.0.PegModel.foldChoice.match_1.eq_2`
- `_private.CaptureSoundness.0.PegModel.recognizeEnv._eq_1`
- `_private.CaptureSoundness.0.PegModel.recognizeEnv._eq_2`
- `_private.CaptureSoundness.0.PegModel.recognizeEnv._unfold`
- `_private.CaptureSoundness.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.CaptureSoundness.0.PegModel.recognizeEnv.match_1.eq_2`
- `_private.CaptureSoundness.0.PegModel.runSequence.match_3.eq_1`
- `_private.CaptureSoundness.0.PegModel.runSequence.match_3.eq_2`
- `_private.CaptureSoundness.0.PegModel.runSequence.match_3.eq_3`
- `_private.CaptureSoundness.0._private.CaptureSoundness.0.CaptureSoundness.choice_cons.match_1.eq_1`
- `_private.CaptureSoundness.0._private.CaptureSoundness.0.CaptureSoundness.choice_cons.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.choices._eq_1`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.choices._eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.choices.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.choices.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.choices.match_2.eq_1`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.choices.match_2.eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence._eq_1`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence._eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence._eq_3`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence.match_1.eq_3`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence.match_2.eq_1`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence.match_2.eq_2`
- `_private.CaptureSoundnessExtended.0.KeywordTrace.sequence.match_2.eq_3`
- `_private.CaptureSoundnessExtended.0.List.foldlM._eq_1`
- `_private.CaptureSoundnessExtended.0.List.foldlM._eq_2`
- `_private.CaptureSoundnessExtended.0.List.foldlM.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.List.foldlM.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.PegModel.foldChoice.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.PegModel.foldChoice.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.PegModel.recognizeEnv._eq_1`
- `_private.CaptureSoundnessExtended.0.PegModel.recognizeEnv._eq_2`
- `_private.CaptureSoundnessExtended.0.PegModel.recognizeEnv._unfold`
- `_private.CaptureSoundnessExtended.0.PegModel.recognizeEnv.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.PegModel.recognizeEnv.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.choices._eq_1`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.choices._eq_2`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.choices.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.choices.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.choices.match_2.eq_1`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.choices.match_2.eq_2`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence._eq_1`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence._eq_2`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence.match_1.eq_3`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence.match_2.eq_1`
- `_private.CaptureSoundnessExtended.0.PosArgTrace.sequence.match_2.eq_2`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow._eq_1`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow._eq_2`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow.match_1.eq_2`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow.match_1.eq_3`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow.match_2.eq_1`
- `_private.CaptureSoundnessExtended.0.UnboundSequenceTotal.follow.match_2.eq_2`
- `_private.CaptureSoundnessExtended.0._private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.choice_cons.match_1.eq_1`
- `_private.CaptureSoundnessExtended.0._private.CaptureSoundnessExtended.0.CaptureSoundnessExtended.choice_cons.match_1.eq_2`

統合後の局所検査は `/private/tmp/golem-0351-merged-correspondence-focus-nov29/{build.log,run.log}`、全検査は `/private/tmp/golem-0351-correspondence-full-nov29.{sh,log}` に保存する。
固定した入力は `/private/tmp/golem-0351-correspondence-frozen-inputs-nov29.json` にある。

## 全宣言と公理取得の最小コード

同じ入力を構築した環境で次を実行し、全対象の型、証明項、直接参照と公理を得る。
定義、opaque と recursor の規則を含む論理 closure も列挙する。
この文書からブロックを抽出して実行し、実終了コード 0 と元の調査出力との byte 一致を確認した。

```lean
import Lean
import CaptureSoundnessExtended
open Lean Elab Command Meta
def handwritten : List String := ["CaptureSoundness.Compatible","CaptureSoundness.leaf_compatible","CaptureSoundness.finish_compatible","CaptureSoundness.single_compatible","CaptureSoundness.keep","CaptureSoundness.choice_cons","CaptureSoundness.choices_compatible","CaptureSoundness.raw_single","CaptureSoundness.value_compatible","CaptureSoundness.argument_ref","CaptureSoundness.argument_compatible","CaptureSoundness.I1_argument","CaptureSoundnessExtended.finish_compatible","CaptureSoundnessExtended.single_compatible","CaptureSoundnessExtended.keep","CaptureSoundnessExtended.choice_cons","CaptureSoundnessExtended.choices_compatible","CaptureSoundnessExtended.sequence_compatible","CaptureSoundnessExtended.choice_follow_compatible","CaptureSoundnessExtended.choices_unbound","CaptureSoundnessExtended.keyword_compatible","CaptureSoundnessExtended.kwargItems","CaptureSoundnessExtended.kwarg_ref","CaptureSoundnessExtended.kwarg_compatible","CaptureSoundnessExtended.expression_compatible","CaptureSoundnessExtended.pos_sequence","CaptureSoundnessExtended.pos_choices","CaptureSoundnessExtended.posarg_ref","CaptureSoundnessExtended.posarg_compatible","CaptureSoundnessExtended.I1_keyword","CaptureSoundnessExtended.I1_kwarg","CaptureSoundnessExtended.I1_posarg"]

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
  let modules : List Name := [`CaptureSoundness,`CaptureSoundnessExtended]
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
