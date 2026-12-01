# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): style.toml の寸法の読み取り

## 対象と範囲

この文書は、style.toml に書いた寸法を長さにする読み取りを対象とする。
基準は `61816d194a939e060751d531e815471fd8038f84` と、この文書と同じ変更に含める `StyleDimension.lean` である。
Lean 4.7.0 で、公開一般定理 6 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[Style.hs の parseDim](https://github.com/tett23/golem/blob/61816d194a939e060751d531e815471fd8038f84/modules/golem-project/src/Golem/Project/Style.hs#L219) が、版面の文字の大きさ、行送り、余白などの寸法を読む。
`parseDim` は、前後の空白を除いた文字列を、数字と小数点の続きと単位に分ける。
数は、前の増分の [幅の小数の読み取り](0352-decimal-width-dependencies.md) と同じ規則で有理数にする。
単位は `pt`、`in`、`mm`、`Q`、`H`、`zw` の六つで、`zw` のほかは `toSp` で sp にし、`zw` は有理数のまま残す。
単位のない `0` と `-0` は、長さ 0 として受け付ける。
負になりうる寸法は、[parseSignedDim](https://github.com/tett23/golem/blob/61816d194a939e060751d531e815471fd8038f84/modules/golem-project/src/Golem/Project/Style.hs#L243) が先頭の `-` を一つだけ外して読み、値の符号を反転する。
`zw` の寸法は、[dimToSp](https://github.com/tett23/golem/blob/61816d194a939e060751d531e815471fd8038f84/modules/golem-project/src/Golem/Project/Style.hs#L255) が文字の大きさを掛けて [zwToSp](https://github.com/tett23/golem/blob/61816d194a939e060751d531e815471fd8038f84/modules/golem-length/src/Golem/Length.hs#L52) で丸める。
モデルは文字の列の上で書き、空白の判定は `Data.Char.isSpace` の対象の文字を列挙する。
版面の寸法の計算と、どの設定の項目にどちらの読み取りを使うかは、この増分の対象外である。

## 定理と公理

公開定理は次の六つで、完全名は次の名前に `StyleDimension.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_dim_decimal` | [155 行](../../experiments/pagination-proof/StyleDimension.lean#L155) | 数字だけの列と、小数点で区切った数字の列は、前の増分の `decimal` と同じ数になる。 |
| `root_adr0352_i5_dim_trailing_zero` | [255 行](../../experiments/pagination-proof/StyleDimension.lean#L255) | 整数部と小数部が空でなければ、小数部の末尾に 0 を足しても、六つのどの単位でも、どの文字の大きさでも、sp にした長さは変わらない。 |
| `root_adr0352_i5_dim_signed` | [321 行](../../experiments/pagination-proof/StyleDimension.lean#L321) | 前後に空白がなく、`-` が一つだけ付き、その直後が空白でない寸法は、`-` を外した寸法の sp の符号を反転した長さになる。 |
| `root_adr0352_i5_dim_double_minus` | [335 行](../../experiments/pagination-proof/StyleDimension.lean#L335) | 空白を除いた先頭に `-` が二つ続く書き方は寸法にならない。 |
| `root_adr0352_i5_dim_nonneg` | [342 行](../../experiments/pagination-proof/StyleDimension.lean#L342) | 符号を受け付けない読み取りの寸法は、どの文字の大きさでも sp で負にならない。 |
| `root_adr0352_i5_dim_unknown_unit` | [355 行](../../experiments/pagination-proof/StyleDimension.lean#L355) | 数の後に六つの単位のほかの文字列が続く書き方は、`0` と `-0` を除き、寸法にならない。 |

符号の定理は、Haskell の `round` が半分を偶数の側へ丸めるので、負の値の丸めが正の値の丸めの符号の反転になることを使う。
`#print axioms` の結果では、`root_adr0352_i5_dim_double_minus` は公理に依存しない。
`root_adr0352_i5_dim_decimal` と `root_adr0352_i5_dim_unknown_unit` は `propext` だけに依存し、ほかの三定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  DW[DecimalWidth.decimal] --> D[dim_decimal]
  D --> T[dim_trailing_zero]
  TZ[DecimalWidth.value_append] --> T
  U[UnitsFrame.toSp] --> T
  S[zwSp_neg] --> G[dim_signed]
  P[parseSignedDim] --> M[dim_double_minus]
  C[core] --> N[dim_nonneg]
  SA[span_append] --> X[dim_unknown_unit]
  SA --> T
```

## 検証と再現

[StyleDimensionBoundary.lean](../../experiments/pagination-proof/StyleDimensionBoundary.lean) は、閉じた境界 161 件と一般定理の適用 4 件を持ち、手元で 2 秒未満で終わる。
境界は、13 種類の数と 9 種類の単位の組、前後の空白と全角の空白、符号の付け方、`zw` の負の値の丸めである。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた四つの変異は、すべて検査で失敗した。
`-0` を長さ 0 として受け付けない変異、`-` が二つ続く書き方を拒まない変異、`zw` の負の値を切り捨てで丸める変異は、定理の証明が失敗し、境界だけで比べてもそれぞれ 1 件、2 件、5 件が失敗した。
小数点が二つある書き方を整数として受け付ける変異は、定理の証明が通り、境界の 6 件だけが失敗した。
六つの定理は小数点が二つある書き方を扱わず、この拒否は境界と比較だけが確かめる。

本体との比較は [StyleDimensionFonts.hs](../../experiments/pagination-proof/StyleDimensionFonts.hs) で行う。
この比較は、16 種類の数、11 種類の単位、6 種類の前後の空白、6 種類の符号を組み合わせた 6336 の書き方で本体の `parseDim` と `parseSignedDim` を呼び、モデルの結果と比べる。
数には全角の数字とアラビア文字の数字を、空白には全角の空白と、空白として扱わないゼロ幅の空白を含める。
6336 件すべてが一致し、`parseDim` は 310 件、`parseSignedDim` は 610 件を寸法として受け付けた（[root ADR 0486](../adr/0486-reject-a-space-after-the-minus-of-a-length.md) の前は 1220 件）。
受け付けた寸法は、4 種類の文字の大きさで `dimToSp` の値も一致し、`-` を付けた寸法は付けない寸法の符号の反転になった。
本体の `parseSignedDim` と `parseDim` に一時的に入れた三つの変異は、比較がすべて拒否した。
`-` が二つ続く書き方を拒まない変異、`zw` の符号を反転しない変異、小数部の分母を一桁多くする変異（同じ式を持つ 2 か所が変わった）である。
変異は golem-project をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/StyleDimension.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/StyleDimensionFonts.hs
```

## 読み取りの性質

比較と境界は、本体の次の振る舞いを確かめた。
`- 5mm` のように `-` の後に空白を置いた書き方は、寸法にならない（[root ADR 0486](../adr/0486-reject-a-space-after-the-minus-of-a-length.md)）。
この ADR の前は、`parseSignedDim` が `-` を外した後の文字列の空白を再び除くので、`-5mm` と同じ長さになっていた。
符号を受け付けない `parseDim` も `-0` を長さ 0 として受け付けるが、0 の符号は長さを変えないので、負の長さは生じない。
単位のない数のうち受け付けるのは `0` だけで、`00` と `0.0` は寸法にならない。
全角の数字は数字として読まず、全角の空白は前後の空白として除く。
`-` の後の空白のほかは、観察した振る舞いの記録であり、仕様の変更を提案するものではない。

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
六定理は、style.toml の寸法が単位ごとの正確な小数として読まれ、末尾の 0 が長さを変えず、`-` が長さの符号だけを反転することを示す。
版面の寸法の計算、設定の各項目と読み取りの対応、回した図版を置くページの選び方、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
