# ADR 0693: Emet のブロック命令にインラインの散文を渡す

Status: accepted-pending

## 文脈

Emet のブロック命令で、強調やリンクを含む短い題と、複数段落の本文を別の引数として渡したい。
段落列だけが必要な命令は、既存の `Blocks` の本体で書ける。
この ADR は、命令と同じ行に書く散文を `Inlines` で直接受け取る場合を扱う。

## 調査した事項

Golem の Emet の見本にある `pub block box :: (title :: String = "注意") -> Blocks -> Blocks` は、原稿の次の行に書いた散文を受け取る。
実際に見本を HTML に組み、本文が出力されることを確かめた。
公開名 `stage-direction` の `Blocks -> Blocks` の命令も、次の行に散文を書くと HTML に出力される。
同じ命令を `@stage-direction: ああするこうする` と書くと、現在のパーサーは命令行を指して G01010 を出す。

一方、同じプロジェクトに `pub block lead :: Inlines -> Blocks` を追加すると、`golem check` は型宣言を指して E06109 を出す。
[root ADR 0162](0162-calling-emet-functions-from-gm.md) の呼び出しでは、`Inlines` の散文スロットはインライン命令だけが使う。

## 実装すること

Golem の `pub block` は、型宣言で位置引数とキーワード引数の後に `Inlines` を一つ置ける。
既存の本体 `Blocks` を取る場合は、その後に `Blocks` を置く。
原稿では、命令名に続けて `:` を書き、空白の後から行末までをインラインの散文として一つ渡す。
引数があるときは、最後の引数の後ろに `:` を置く。

原稿から `functions/stage.emet` の命令を取り込み、次のように呼ぶ。

```golem
@import functions/stage.emet { stage-direction }

@stage-direction: ああするこうする
```

```haskell
import Golem.Inline
import Golem.Block

pub block "stage-direction" stageDirection :: Inlines -> Blocks
stageDirection prose = Block.paragraph prose
```

`Inlines -> Blocks -> Blocks` の命令では、同じ行の散文と次の行の本体を別々に渡す。

```golem
@recipe.box: 次の段落は [strong: 校正] の例です。
  二度目の校正で、行末を確かめます。
```

散文は本文と同じインラインの規則で解析して評価する。
既存のコマンドの位置引数に使う `:名前` や、引用した文字列の中のコロンと区別する。
旧記法で有効だったブロック命令は、関数が散文を受け取らない場合に従来の引数を使う。
`Inlines` の宣言と呼び出しの散文スロットの数が合わなければ G02122 を出す。
二つ以上の `Inlines` や引数の順序の誤りは E06108 とする。

散文と本体は、位置を持つインラインとブロックの列を、評価の境界でそれぞれ型に合わせて渡す。
名前空間の解決と diagnostic の位置の扱いには、既存の Emet のブロック命令の経路を使う。
`golem fmt` は、命令行の散文と後続のブロックの区別を保つ。

## 実装しないこと

複数の散文スロット、命令の行末をまたぐ散文、WASM プラグインの ABI の拡張は対象外とする。

## 型とデータ構造

```text
BlockCall = {arguments: List<Argument>, prose: Optional<Located<List<Inline>>>,
             body: List<Block>}
```

## 不変条件

- I1: 宣言した `Inlines` は、命令の行に書いた散文の構造と原稿位置を持つ。
- I2: `Inlines` と `Blocks` を受ける命令では、同じ行の散文と後続の本体を別々の引数に渡す。
- I3: 従来の引数と `Blocks` だけを取るブロック命令には、同じ原稿から従来の引数と本体が渡る。
- I4: 宣言が受ける散文の数に合わない呼び出しの位置を示し、命令の出力を作らない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `@stage-direction: ああするこうする` | 行末までを一つの `Inlines` として受ける | I1 |
| コロンの後に強調を含む散文を渡す | 強調を含むインラインの列を受ける | I1 |
| 同じ行に題を書き、次の行に本体を書く | 題と本体が別々に渡る | I2 |
| 既存のブロック命令に `:memo` と本体を渡す | シンボルの引数と本体を従来どおりに受ける | I3 |
| 散文が必要な命令で散文を省く | 呼び出し位置に G02122 | I4 |
| 散文を取らない命令に同じ行の散文を渡す | 呼び出し位置に G02122 | I4 |

## 受けいれ条件

- A1: I1 から I4 のテストが通る。
- A2: 仕様書とマニュアルに、散文と本体を組み合わせる例を載せる。

## テスト設計

`root ADR 0693 I1, I2: pass inline prose and a block body separately` で、構造、元の位置と順を照合する。
`root ADR 0693 I1, I2: formatting preserves prose and body` で、整形後の構文木と再度の整形結果を照合する。
`root ADR 0693 I3: preserve existing block arguments` で、シンボル、値にコロンがある引数、既存の本体を検査する。
`root ADR 0693 I4: a prose slot mismatch reports the call site` で、散文が不足する場合と余る場合の diagnostic の位置と命令の出力を検査する。

## トレードオフ

引数で受ける題と段落列の本体を分けるので、題の書式を保ったまま本体を扱える。
一つの行に散文を限定するため、長い説明を渡す場合には既存の `Blocks` を使う。

## 参考文献

- [root ADR 0162](0162-calling-emet-functions-from-gm.md)。
- [golem-emet の仕様](../golem-emet/specifications.md)。「.gm から使う関数の宣言」。
- [ブロック命令の見本](../../examples/driver/emet-samples/fn/blocks.emet) の `box` と、`modules/golem-emet/src/Golem/Emet/Check.hs` の E06109。
