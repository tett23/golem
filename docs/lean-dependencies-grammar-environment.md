# 文法の環境と数式の規則の Lean の依存関係

この文書は、`experiments/parser-fmt-proof/grammar/` のうち、文法の環境（`%env`）と数式の規則に合わせて新設か組み直しをした部分の、公理、定理、定義と依存関係をまとめる。

- 調べたコミット: `34142403f9c75197d7ec3100373166f62ec24efb`
- Lean のバージョン: 4.7.0
- 範囲: `PegModel.lean` の `ParseEnv` と `PlainQuotes`、`FormulaComposition.lean` の全定理（40 個）、`FormulaCapture.lean` の全定理（14 個）、`IndentedLabelTotal.lean` の `generated_bad_indent_of` と `generated_bad_indent` およびこの二つが同じモジュールで使う補題（6 個）。加えて、`PlainQuotes` を仮定に取る 30 定理の一覧
- 更新した日付: 2026-12-25

範囲の外の定理は、この範囲の証明が直接使うものだけを名前で示す。
文法のほかの証明の依存関係は、基準のコミットを書いた `docs/research/0351-*-proof-dependencies.md` の記録にある。

## 公理の一覧

この範囲は、独自の公理を宣言しない。
三つのモジュールの 60 定理が依存する公理は、次の表の Lean の標準の公理だけである。
このうち 3 定理は、どの公理にも依存しない。

| 公理 | 概要 | なぜ必要か | 由来 | 依存する定理の数 |
| --- | --- | --- | --- | --- |
| `propext` | 同値な命題は等しい。 | `simp` と `rw` による命題の書き換えと、`omega` から入る。 | Lean の組み込み | 57 |
| `Quot.sound` | 関係にある二つの要素は、商で等しい。 | 関数の外延性 `funext` と、`omega` から入る。 | Lean の組み込み | 48 |
| `Classical.choice` | 空でない型から要素を選ぶ。 | `omega` から入る。依存する 5 定理は、どれも `omega` の補題を直接使う。 | Lean の組み込み | 5 |

依存する公理は、定理ごとに `#print axioms` を動かした出力から取った。
ほかのモジュールから名前で参照できない private の定理だけは、`#print axioms` と同じ `Lean.CollectAxioms.collect` で取った。

## モジュールの依存図

実線は、依存先のモジュールの定理を、使う側のモジュールの定理が直接使うことを表す。
`PegModel` は定義と補題を、`Generated` は文法から生成した規則をすべてのモジュールに渡すので、図では省く。

```mermaid
flowchart TB
  IndentTotal["IndentTotal"]
  PegModelTest["PegModelTest"]
  UnboundSequenceTotal["UnboundSequenceTotal"]
  FormulaComposition["FormulaComposition"]
  IndentedLabelTotal["IndentedLabelTotal"]
  FormulaComposition --> IndentedLabelTotal
  IndentTotal --> IndentedLabelTotal
  PegModelTest --> IndentedLabelTotal
  UnboundSequenceTotal --> FormulaComposition
```

範囲の外の補題のうち、この範囲の証明が直接使うものは次のとおりである。

| 補題 | モジュール | 使われる先 |
| --- | --- | --- |
| `generated_indent` | `IndentTotal` | `generated_bad_indent_of` |
| `label_of_miss` | `PegModel` | `generated_bad_indent_of` |
| `class_total` | `PegModelTest` | `generated_deeper_plain` |
| `sequence` | `UnboundSequenceTotal` | `choice` |

## PegModel の環境

`ParseEnv` と `PlainQuotes` は、文法の `%env` を定理の引数として扱うための型クラスである。
どちらも公理ではなく、定理が受け取る仮定である。

```lean
class ParseEnv where
  dollar : Bool
  display : Bool
  nested : Bool

class PlainQuotes [ParseEnv] : Prop where
  plain : ParseEnv.nested = false

@[reducible] def undeclaredEnv : ParseEnv where
  dollar := false
  display := false
  nested := false

instance : @PlainQuotes undeclaredEnv := @PlainQuotes.mk undeclaredEnv rfl
```

| 宣言 | 意味 | なぜ必要か | 行 |
| --- | --- | --- | --- |
| `ParseEnv` | `$` が区切りか（`dollar`）、`$$` が区切りか（`display`）、`caption=` の値を読んでいるか（`nested`）を表す。 | 解析の間に変わらない値なので、定理の引数にする。`[ParseEnv]` だけを取る定理は、8 通りのどの環境でも成り立つ。 | [76](../experiments/parser-fmt-proof/grammar/PegModel.lean#L76) |
| `PlainQuotes` | `nested` が偽であることを表す。 | 文字列を `"…"` と書く環境に、文字列の定理を限る。 | [84](../experiments/parser-fmt-proof/grammar/PegModel.lean#L84) |
| `undeclaredEnv` | 三つの値がすべて偽の環境である。 | 具体的な入力で確かめる例と、`peg-hs` との照合に使う。 | [88](../experiments/parser-fmt-proof/grammar/PegModel.lean#L88) |

`PlainQuotes` が成り立たないのは、`tikz` の囲みの `caption="…"` の値を読むときだけである（[root ADR 0787](adr/0787-read-quoted-arguments-in-tikz-captions.md)）。
このときは、文字列の引用符を `\"` と書く。

## FormulaComposition

- ファイル: `experiments/parser-fmt-proof/grammar/FormulaComposition.lean`
- 定理: 40 個（結論 35 個、補題 5 個）

目的は、[root ADR 0784](adr/0784-write-math-with-explicit-commands.md) から [root ADR 0787](adr/0787-read-quoted-arguments-in-tikz-captions.md) までの規則を、選択肢と並びの走査へ分解することである。
`branches` は、選択肢を順に試し、不一致のときだけ次へ進み、エラーで止まる走査である。
どの定理も、子の規則の結果を仮定しない。

### 結論の定理

結論の定理は、どれも同じ形の命題である。
規則 `X` への参照を fuel `fuel + 2` で読んだ結果が、`branches` で選択肢 `xItems` を fuel `fuel` で読んだ結果に等しいことを示す。
命題は、任意の環境、入力、fuel と、`ind` を取る規則では任意の `ind` について成り立つ。
`generate.mjs` は、これらの規則の形をこの証明があるものとして扱うので、定理が必要である。

| 定理 | 規則 | `ind` を取るか | 依存する公理 | 行 |
| --- | --- | --- | --- | --- |
| `blockStart` | `BlockStart` | 取る | `propext`、`Quot.sound` | [90](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L90) |
| `inlineCommand` | `InlineCommand` | 取る | `propext`、`Quot.sound` | [99](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L99) |
| `inlineText` | `InlineText` | 取る | `propext`、`Quot.sound` | [108](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L108) |
| `dollarText` | `DollarText` | 取らない | `propext`、`Quot.sound` | [116](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L116) |
| `mathCommand` | `MathCommand` | 取る | `propext`、`Quot.sound` | [124](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L124) |
| `mathHead` | `MathHead` | 取らない | `propext`、`Quot.sound` | [132](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L132) |
| `mathName` | `MathName` | 取らない | `propext`、`Quot.sound` | [140](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L140) |
| `mathAlt` | `MathAlt` | 取らない | `propext`、`Quot.sound` | [148](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L148) |
| `mathAltKey` | `MathAltKey` | 取らない | `propext`、`Quot.sound` | [156](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L156) |
| `mathBody` | `MathBody` | 取る | `propext`、`Quot.sound` | [164](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L164) |
| `mathGroup` | `MathGroup` | 取る | `propext`、`Quot.sound` | [172](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L172) |
| `mathText` | `MathText` | 取らない | `propext`、`Quot.sound` | [180](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L180) |
| `mathOpen` | `MathOpen` | 取らない | `propext`、`Quot.sound` | [188](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L188) |
| `mathClose` | `MathClose` | 取らない | `propext`、`Quot.sound` | [196](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L196) |
| `dollarPart` | `DollarPart` | 取る | `propext`、`Quot.sound` | [205](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L205) |
| `dollarMath` | `DollarMath` | 取る | `propext`、`Quot.sound` | [213](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L213) |
| `dollar` | `Dollar` | 取らない | `propext`、`Quot.sound` | [221](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L221) |
| `dollarTeX` | `DollarTeX` | 取らない | `propext`、`Quot.sound` | [229](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L229) |
| `displayBody` | `DisplayBody` | 取る | `propext`、`Quot.sound` | [246](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L246) |
| `displayClose` | `DisplayClose` | 取る | `propext`、`Quot.sound` | [254](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L254) |
| `displayEnd` | `DisplayEnd` | 取らない | `propext`、`Quot.sound` | [262](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L262) |
| `openDisplay` | `OpenDisplay` | 取る | `propext`、`Quot.sound` | [270](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L270) |
| `displayStart` | `DisplayStart` | 取らない | `propext`、`Quot.sound` | [278](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L278) |
| `displayMark` | `DisplayMark` | 取らない | `propext`、`Quot.sound` | [286](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L286) |
| `displayLine` | `DisplayLine` | 取らない | `propext`、`Quot.sound` | [294](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L294) |
| `displayTeX` | `DisplayTeX` | 取らない | `propext`、`Quot.sound` | [302](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L302) |
| `nestedChar` | `NestedChar` | 取らない | `propext`、`Quot.sound` | [311](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L311) |
| `stringLit` | `StringLit` | 取らない | `propext`、`Quot.sound` | [320](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L320) |
| `slotInline` | `SlotInline` | 取る | `propext`、`Quot.sound` | [339](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L339) |
| `dollarSlotText` | `DollarSlotText` | 取らない | `propext`、`Quot.sound` | [347](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L347) |
| `lineTextArgument` | `LineTextArgument` | 取る | `propext`、`Quot.sound` | [361](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L361) |
| `dollarWord` | `DollarWord` | 取らない | `propext`、`Quot.sound` | [369](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L369) |
| `cellInline` | `CellInline` | 取る | `propext`、`Quot.sound` | [385](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L385) |
| `dollarCellText` | `DollarCellText` | 取らない | `propext`、`Quot.sound` | [393](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L393) |
| `lineTextQuoted` | `LineTextQuoted` | 取らない | `propext`、`Quot.sound` | [401](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L401) |

### 補題

| 補題 | 概要 | 使われる先 | 依存する公理 | 行 |
| --- | --- | --- | --- | --- |
| `fold_congr` (private) | 各選択肢で同じ結果を返す二つの読み方は、`foldChoice` でも同じ結果を返す。（命題） | `choice` | `propext`、`Quot.sound` | [17](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L17) |
| `free_items` (private) | `free` を満たす並びは、名前付きの `.bind` を含まない。（命題） | `choice` | `propext`、`Quot.sound` | [34](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L34) |
| `choice` | 名前付きの束縛を持たない選択肢について、`.choice` の認識結果は、先頭から順に試す走査 `branches` の結果に等しい。（docstring） | `reference`、`IndentedLabelTotal.generated_deeper_plain` | `propext`、`Quot.sound` | [43](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L43) |
| `reference` | 名前付きの束縛を持たない規則への参照の認識結果は、引数を束縛した環境で選択肢を順に試す走査の結果に等しい。（docstring と命題） | 上の表の全定理と、`deeper` | `propext`、`Quot.sound` | [56](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L56) |
| `deeper` | 規則 `Deeper` を `branches` の走査へ分解する。結論の定理と同じ形である。（命題） | `IndentedLabelTotal.generated_deeper_plain` | `propext`、`Quot.sound` | [237](../experiments/parser-fmt-proof/grammar/FormulaComposition.lean#L237) |

### 定理の図

点線は公理への依存、実線は定理間の直接の参照である。
点線は、公理を最初に持ち込む定理にだけ引く。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    ax0["propext"]
    ax1["Quot.sound"]
  end
  fold_congr["fold_congr"]
  free_items["free_items"]
  choice["choice"]
  reference["reference"]
  blockStart["blockStart"]
  inlineCommand["inlineCommand"]
  inlineText["inlineText"]
  dollarText["dollarText"]
  mathCommand["mathCommand"]
  mathHead["mathHead"]
  mathName["mathName"]
  mathAlt["mathAlt"]
  mathAltKey["mathAltKey"]
  mathBody["mathBody"]
  mathGroup["mathGroup"]
  mathText["mathText"]
  mathOpen["mathOpen"]
  mathClose["mathClose"]
  dollarPart["dollarPart"]
  dollarMath["dollarMath"]
  dollar["dollar"]
  dollarTeX["dollarTeX"]
  deeper["deeper"]
  displayBody["displayBody"]
  displayClose["displayClose"]
  displayEnd["displayEnd"]
  openDisplay["openDisplay"]
  displayStart["displayStart"]
  displayMark["displayMark"]
  displayLine["displayLine"]
  displayTeX["displayTeX"]
  nestedChar["nestedChar"]
  stringLit["stringLit"]
  slotInline["slotInline"]
  dollarSlotText["dollarSlotText"]
  lineTextArgument["lineTextArgument"]
  dollarWord["dollarWord"]
  cellInline["cellInline"]
  dollarCellText["dollarCellText"]
  lineTextQuoted["lineTextQuoted"]
  ax0 -.-> fold_congr
  ax0 -.-> free_items
  ax1 -.-> fold_congr
  ax1 -.-> free_items
  fold_congr --> choice
  free_items --> choice
  choice --> reference
  reference --> blockStart
  reference --> inlineCommand
  reference --> inlineText
  reference --> dollarText
  reference --> mathCommand
  reference --> mathHead
  reference --> mathName
  reference --> mathAlt
  reference --> mathAltKey
  reference --> mathBody
  reference --> mathGroup
  reference --> mathText
  reference --> mathOpen
  reference --> mathClose
  reference --> dollarPart
  reference --> dollarMath
  reference --> dollar
  reference --> dollarTeX
  reference --> deeper
  reference --> displayBody
  reference --> displayClose
  reference --> displayEnd
  reference --> openDisplay
  reference --> displayStart
  reference --> displayMark
  reference --> displayLine
  reference --> displayTeX
  reference --> nestedChar
  reference --> stringLit
  reference --> slotInline
  reference --> dollarSlotText
  reference --> lineTextArgument
  reference --> dollarWord
  reference --> cellInline
  reference --> dollarCellText
  reference --> lineTextQuoted
```

## FormulaCapture

- ファイル: `experiments/parser-fmt-proof/grammar/FormulaCapture.lean`
- 範囲の定理: 14 個（結論 8 個、補題 6 個）

目的は、`extra:Spaces`、`symbols:SymbolCommand` と `code:CodeCommand` のように、値を束縛する規則を走査へ分解することである。
`FormulaComposition` の `reference` は束縛のある規則に使えないので、このモジュールで別に示す。

### 結論の定理

| 定理 | 概要 | なぜ必要か | 依存する公理 | 行 |
| --- | --- | --- | --- | --- |
| `spaces` | `Spaces` は、どの入力でも先頭の空白をすべて読んで成功する。（docstring） | 空白を読む規則が、失敗もエラーも起こさないことを示す。 | `propext`、`Quot.sound`、`Classical.choice` | [84](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L84) |
| `spaces_count` | 先頭の空白の字数 `leadingSpaces` と、`Spaces` が残す入力の長さの和は、入力の長さに等しい。（docstring と命題） | `leadingSpaces` が、`Spaces` の読んだ字数と一致することを示す。 | `propext`、`Quot.sound`、`Classical.choice` | [126](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L126) |
| `spaces_counted` | 生成した `Spaces` の規則は、読んだ空白の字数を値として返す形である。（命題） | モデルが `extra:Spaces` に字数を束縛する根拠になる。 | `propext` | [134](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L134) |
| `displayMath` | `DisplayMath` は、`$$` が区切りのときだけ、字下げと空白を読み、`DisplayBody` を「字下げ + 空白の字数」で読む。（docstring と命題） | 数式の本体を読む字下げが、空白の字数だけ深くなることを示す（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。 | `propext`、`Quot.sound` | [153](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L153) |
| `display_argument` | 引数の式 `ind + extra` の値は、`ind` と `extra` の和である。（命題） | `displayMath` の命題に現れる引数の値を確かめる。 | `propext` | [192](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L192) |
| `slot_argument` | `NamedCommand` の中身の引数の値は、`code` が真なら区切りのビットを除いた `ind`、偽なら `ind` である。（docstring と命題） | `[code: …]` の中身で区切りを読まないことを示す（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。 | `propext` | [196](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L196) |
| `named_shape` | 生成した `NamedCommand` の規則は、引数が `ind` だけで、選択肢が `namedItems` の一つである。（命題） | `namedCommand` が使う並びが、生成した規則と同じことを示す。 | なし | [230](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L230) |
| `namedCommand` | `NamedCommand` の結果は、`symbols` と `code` を束縛しながら `namedItems` を順に読む結果に等しい。（docstring と命題） | 束縛した値を後の引数が使う規則を、走査へ分解する。 | `propext`、`Quot.sound` | [236](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L236) |

### 補題

| 補題 | 概要 | 使われる先 | 依存する公理 | 行 |
| --- | --- | --- | --- | --- |
| `one_choice` (private) | 選択肢が一つなら、`runChoices` の結果はその並びの結果に等しい。（命題） | `displayMath`、`namedCommand` | `propext`、`Quot.sound` | [6](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L6) |
| `missed` (private) | 途中で不一致になった並びは、残りの項目を読んでも不一致のままである。（命題） | `sequence_plain`、`sequence_bound` | なし | [12](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L12) |
| `sequence_plain` | 先頭が名前付きの束縛でない並びは、先頭を読んだ後に、同じ環境で残りを読む。（docstring と命題） | `displayMath` | `propext` | [20](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L20) |
| `sequence_bound` | 先頭が名前付きの束縛の並びは、束縛した値を環境に足して残りを読む。（docstring と命題） | `displayMath` | なし | [49](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L49) |
| `space_hit` (private) | 空白で始まる入力では、空白のリテラルが一字を読む。（命題） | `spaces` | `propext` | [69](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L69) |
| `space_miss` (private) | 空白でない字で始まる入力では、空白のリテラルが不一致になる。（命題） | `spaces` | `propext` | [73](../experiments/parser-fmt-proof/grammar/FormulaCapture.lean#L73) |

### 定理の図

点線は公理への依存、実線は定理間の直接の参照である。
点線は、公理を最初に持ち込む定理にだけ引く。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    ax0["propext"]
    ax1["Quot.sound"]
    ax2["Classical.choice"]
  end
  one_choice["one_choice"]
  missed["missed"]
  sequence_plain["sequence_plain"]
  sequence_bound["sequence_bound"]
  space_hit["space_hit"]
  space_miss["space_miss"]
  spaces["spaces"]
  spaces_count["spaces_count"]
  spaces_counted["spaces_counted"]
  displayMath["displayMath"]
  display_argument["display_argument"]
  slot_argument["slot_argument"]
  named_shape["named_shape"]
  namedCommand["namedCommand"]
  ax0 -.-> one_choice
  ax0 -.-> sequence_plain
  ax0 -.-> space_hit
  ax0 -.-> space_miss
  ax0 -.-> spaces_count
  ax0 -.-> spaces_counted
  ax0 -.-> display_argument
  ax0 -.-> slot_argument
  ax1 -.-> one_choice
  ax1 -.-> spaces
  ax1 -.-> spaces_count
  ax2 -.-> spaces
  ax2 -.-> spaces_count
  missed --> sequence_plain
  missed --> sequence_bound
  space_hit --> spaces
  space_miss --> spaces
  sequence_bound --> displayMath
  sequence_plain --> displayMath
  one_choice --> displayMath
  one_choice --> namedCommand
```

## IndentedLabelTotal

- ファイル: `experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean`
- 範囲の定理: 6 個（結論 1 個、補題 5 個）

このモジュールのほかの定理（`after_indent`、`generated_indented_labels`）は、範囲に含めない。

目的は、字下げの誤りの規則 `BadIndent` が、どの入力でラベルを投げるかを決めることである。
`Deeper` は `$$` で始まる行を除くので、`BadIndent` の結果は `$$` が区切りかどうかで変わる（[root ADR 0785](adr/0785-declare-math-delimiters-in-plugins.md)）。

`generated_bad_indent` は、仮定 `n < displayBit` を取る。
この仮定は、`$$` を区切りにしない `ind` を表す。
仮定の外では、`generated_bad_indent_of` が `Deeper` の結果に応じた結果を与える。

### 結論の定理

| 定理 | 概要 | なぜ必要か | 依存する公理 | 行 |
| --- | --- | --- | --- | --- |
| `generated_bad_indent` | `$$` を区切りにしない `ind` では、`BadIndent` は、字下げの後に空白かタブが続く所でラベル `indent` を投げ、ほかでは不一致になる。（docstring と命題） | `$$` を区切りにしない `ind` では、子の結果を仮定せずに `BadIndent` の結果が決まることを示す。 | `propext`、`Quot.sound`、`Classical.choice` | [195](../experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean#L195) |

### 補題

| 補題 | 概要 | 使われる先 | 依存する公理 | 行 |
| --- | --- | --- | --- | --- |
| `and_pred` | 肯定の先読みは、子が成功すれば入力を進めずに成功する。子が投げたラベルは不一致とし、ほかのエラーは伝える。（命題） | `generated_bad_indent_of` | `propext` | [10](../experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean#L10) |
| `not_pred_of_miss` | 子が不一致なら、否定の先読みは入力を進めずに成功する。（命題） | `generated_deeper_plain` | `propext` | [22](../experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean#L22) |
| `semantic_of_false` | 値が偽の述語は不一致になる。（命題） | `generated_deeper_plain` | `propext` | [31](../experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean#L31) |
| `generated_bad_indent_of` | `BadIndent` は、字下げの後で `Deeper` が成功する所でラベル `indent` を投げる。`Deeper` が投げたラベルは不一致とし、ほかのエラーは伝える。（docstring） | `generated_bad_indent` | `propext`、`Quot.sound`、`Classical.choice` | [110](../experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean#L110) |
| `generated_deeper_plain` | `$$` を区切りにしない `ind` では、`Deeper` は空白かタブを一字だけ読む。（docstring） | `generated_bad_indent` | `propext`、`Quot.sound`、`Classical.choice` | [155](../experiments/parser-fmt-proof/grammar/IndentedLabelTotal.lean#L155) |

### 定理の図

点線は公理への依存、実線は定理間の直接の参照である。
点線は、公理を最初に持ち込む定理にだけ引く。

```mermaid
flowchart TB
  subgraph axioms["公理"]
    ax0["propext"]
    ax1["Quot.sound"]
    ax2["Classical.choice"]
  end
  choice["FormulaComposition.choice"]
  deeper["FormulaComposition.deeper"]
  and_pred["and_pred"]
  not_pred_of_miss["not_pred_of_miss"]
  semantic_of_false["semantic_of_false"]
  generated_bad_indent_of["generated_bad_indent_of"]
  generated_deeper_plain["generated_deeper_plain"]
  generated_bad_indent["generated_bad_indent"]
  ax0 -.-> and_pred
  ax0 -.-> not_pred_of_miss
  ax0 -.-> semantic_of_false
  ax1 -.-> generated_bad_indent_of
  ax2 -.-> generated_bad_indent_of
  ax2 -.-> generated_deeper_plain
  and_pred --> generated_bad_indent_of
  choice --> generated_deeper_plain
  deeper --> generated_deeper_plain
  not_pred_of_miss --> generated_deeper_plain
  semantic_of_false --> generated_deeper_plain
  generated_bad_indent_of --> generated_bad_indent
  generated_deeper_plain --> generated_bad_indent
```

## PlainQuotes を仮定に取る定理

次の 30 定理は、`PlainQuotes` を仮定に取り、`nested` が偽の環境だけで成り立つ。
どれも、`"…"` と書いた文字列を読む規則 `StringLit` の一つ目の選択肢に頼る。
依存する公理は、30 定理のうち 30 定理で未確認である。

| 定理 | ファイルと行 | 依存する公理 |
| --- | --- | --- |
| `I1_generated_quoted_round_trip` | [StringRoundTrip.lean:226](../experiments/parser-fmt-proof/grammar/StringRoundTrip.lean#L226) | 未確認 |
| `generated_string_total` | [StringRoundTrip.lean:441](../experiments/parser-fmt-proof/grammar/StringRoundTrip.lean#L441) | 未確認 |
| `I1_generated_quoted_token` | [CstWrapper.lean:60](../experiments/parser-fmt-proof/grammar/CstWrapper.lean#L60) | 未確認 |
| `I1_generated_quoted_value` | [TokenLowering.lean:35](../experiments/parser-fmt-proof/grammar/TokenLowering.lean#L35) | 未確認 |
| `I1_generated_quoted_keyword` | [QuotedKeywords.lean:85](../experiments/parser-fmt-proof/grammar/QuotedKeywords.lean#L85) | 未確認 |
| `quoted_keyword_at_budget` | [QuotedCanonical.lean:25](../experiments/parser-fmt-proof/grammar/QuotedCanonical.lean#L25) | 未確認 |
| `quoted_step` | [QuotedCanonical.lean:52](../experiments/parser-fmt-proof/grammar/QuotedCanonical.lean#L52) | 未確認 |
| `quoted_hits` | [QuotedCanonical.lean:84](../experiments/parser-fmt-proof/grammar/QuotedCanonical.lean#L84) | 未確認 |
| `quoted_keywords` | [QuotedCanonical.lean:104](../experiments/parser-fmt-proof/grammar/QuotedCanonical.lean#L104) | 未確認 |
| `I1_generated_quoted_arguments` | [QuotedCanonical.lean:152](../experiments/parser-fmt-proof/grammar/QuotedCanonical.lean#L152) | 未確認 |
| `mixed_step` | [MixedCanonical.lean:44](../experiments/parser-fmt-proof/grammar/MixedCanonical.lean#L44) | 未確認 |
| `mixed_hits` | [MixedCanonical.lean:89](../experiments/parser-fmt-proof/grammar/MixedCanonical.lean#L89) | 未確認 |
| `mixed_keywords` | [MixedCanonical.lean:117](../experiments/parser-fmt-proof/grammar/MixedCanonical.lean#L117) | 未確認 |
| `I1_generated_mixed_arguments` | [MixedCanonical.lean:166](../experiments/parser-fmt-proof/grammar/MixedCanonical.lean#L166) | 未確認 |
| `value_quoted` | [KeywordTrace.lean:15](../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L15) | 未確認 |
| `I1_quoted_keyword` | [KeywordTrace.lean:42](../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L42) | 未確認 |
| `I1_quoted_erasure` | [KeywordTrace.lean:103](../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L103) | 未確認 |
| `I1_quoted_ast` | [KeywordTrace.lean:116](../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L116) | 未確認 |
| `I1_quoted_quote_codes` | [KeywordTrace.lean:400](../experiments/parser-fmt-proof/grammar/KeywordTrace.lean#L400) | 未確認 |
| `I1_quoted_capture` | [ArgumentTrace.lean:20](../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L20) | 未確認 |
| `I1_quoted_ast` | [ArgumentTrace.lean:110](../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L110) | 未確認 |
| `quoted_value_recognizer` (private) | [ArgumentTrace.lean:142](../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L142) | 未確認 |
| `I1_quoted_erasure` | [ArgumentTrace.lean:169](../experiments/parser-fmt-proof/grammar/ArgumentTrace.lean#L169) | 未確認 |
| `I1_quoted_capture` | [KwArgTrace.lean:8](../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L8) | 未確認 |
| `I1_quoted_erasure` | [KwArgTrace.lean:71](../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L71) | 未確認 |
| `I1_quoted_ast` | [KwArgTrace.lean:120](../experiments/parser-fmt-proof/grammar/KwArgTrace.lean#L120) | 未確認 |
| `I1_quoted_capture` | [PosArgQuoted.lean:17](../experiments/parser-fmt-proof/grammar/PosArgQuoted.lean#L17) | 未確認 |
| `I1_quoted_ast` | [PosArgQuoted.lean:77](../experiments/parser-fmt-proof/grammar/PosArgQuoted.lean#L77) | 未確認 |
| `quoted_recognizer` (private) | [PosArgQuoted.lean:90](../experiments/parser-fmt-proof/grammar/PosArgQuoted.lean#L90) | 未確認 |
| `I1_quoted_erasure` | [PosArgQuoted.lean:138](../experiments/parser-fmt-proof/grammar/PosArgQuoted.lean#L138) | 未確認 |

`nested` が真の環境では、この 30 定理に当たる証明が無い。
この環境では、`StringLit` は `\"…\"` と書いた文字列を読む。
`FormulaComposition` の `stringLit` と `nestedChar` は、この環境でも規則を選択肢の走査へ分解する。
しかし、`\"…\"` の文字列を最後まで読めることと、読んだ文字列や引数を復元できることは示していない。

## sorry の位置と感染

公理を確かめた定理に、`sorryAx` に依存するものは無い。
四つのモジュールと、30 定理を含むファイルに、`sorry` と `admit` は無い。

## 未確認の範囲

依存する公理が未確認の定理は、「PlainQuotes を仮定に取る定理」の表に「未確認」と書いた 30 個である。

この文書が調べていないものは次のとおりである。

- この範囲の外の定理の、このコミットでの依存関係
- `$`、`$$`、`nested` のどれかが真の環境での、`peg-hs` の実パーサーとの照合。照合は、三つがすべて偽の環境だけで行っている（`native.mjs`）
