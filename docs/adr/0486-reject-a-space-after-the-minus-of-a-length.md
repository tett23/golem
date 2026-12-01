# ADR 0486: 寸法のマイナスの後の空白を受け付けない

Status: accepted-pending

## 文脈

`style.toml` の寸法のうち、負の値を書けるもの（`first-line-indent` など）は、先頭の `-` を一つだけ許す（[root ADR 0006](0006-paragraph-indent.md) の 76 行と 77 行）。
今の実装は、`-` の後に空白を入れた `- 5mm` も `-5mm` と同じ寸法として受け付ける。
このことは、[root ADR 0352](0352-prove-pagination-in-lean.md) の証明で寸法の読み取りを本体と比べたとき（プルリクエスト #1283）に分かった。

メンテナーは、2026-12-01 に、次のように決めた。

- `- 5mm` は受け付けない。`-` と数のあいだに空白を許さない。
- `-0` は受け付ける。
- 全角の数字は受け付けない（今のまま）。

この ADR は、一つめの決定を実装に入れる。
二つめと三つめは、今の振る舞いのままである。

## 調査した事項

origin/main（[9b913ef](https://github.com/tett23/golem/commit/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2)）で、次のことを確かめた。

- `parseSignedDim` は、前後の空白を除いてから先頭の `-` を外し、残りを `parseDim` に渡す（[Style.hs#L243-L248](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L243-L248)）。
  `parseDim` は、受け取った文字列の前後の空白をもう一度除く（[Style.hs#L222](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L222)）。
  この二度目の除去が、`-` の後の空白を許している。
- `parseDim` は、`"0"` と `"-0"` をゼロの寸法として読む（[Style.hs#L220](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L220)）。
  仕様書もそう書く（[specifications.md#L3011](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/docs/specifications.md#L3011)）。
- 数字の判定は `Data.Char.isDigit` で、ASCII の数字だけを数字とする（[Style.hs#L222](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L222)）。
  そのため、全角の数字は今も数字として読まない。
- 仕様書の「寸法の単位」の節（[specifications.md#L3008-L3017](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/docs/specifications.md#L3008-L3017)）は、空白と先頭の `-` について何も書かない。
- `parseSignedDim` の呼び出しは、Style.hs の 12 か所にある（965、1924、1974、1986、2390、2518、2539、2697、3168、3192、3476、3520 行）。
  読めないときの扱いは、呼び出しごとに違う。
  - `signedDimKey`（[Style.hs#L2694-L2697](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L2694-L2697)）で読むキー（`first-line-indent` など）は、G03006 を `長さの書き方が不正です` の文で出す。
  - 宣言の値（[Style.hs#L3476-L3478](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L3476-L3478)）は G03256 になる。
  - 罫線、`offset`、行送り、`gap`、`column-gap` などは、それぞれの文の誤りになる。
  - `zeroWritten`（[Style.hs#L964-L967](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L964-L967)）は、ゼロと読めない値を、ゼロを書いた値として数えないだけで、誤りにしない。
- 証明の側には `parseSignedDim` の書き写しがあり、`- 5mm` と、`-` の後の全角の空白を、今の読み方のとおりに受け付ける例を持つ（[StyleDimensionBoundary.lean#L139](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/experiments/pagination-proof/StyleDimensionBoundary.lean#L139)、[#L144](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/experiments/pagination-proof/StyleDimensionBoundary.lean#L144)）。
  `StyleDimensionFonts.hs` は、この書き写しを本体と比べる。
- 図版の幅の `parseFigureWidth` は負の値を読まず、前後の空白だけを除く（[FigureWidth.hs#L32-L34](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-doc/src/Golem/Doc/FigureWidth.hs#L32-L34)）。
- 調べを受け持ったエージェントが、558e77eaa で組んだ golem の `check` で、`[paragraph-styles.body]` の `first-line-indent` を試した。
  558e77eaa から 9b913ef までのあいだに、Style.hs を変えたコミットは無い（`git log 558e77eaa..9b913efa5 -- modules/golem-project/src/Golem/Project/Style.hs` が 0 件）。
  - `"-1zw"`、`"- 1zw"`、`" - 1zw "` は、どれも -1zw として読まれた。
  - `"- -0"`、`"-0"`、`"- 0"` は、誤りにならなかった。
  - `"--1zw"`、`"1 zw"`、`"+1zw"` は、G03006 になった。
  - この結果は、エージェントの報告であり、コマンドの出力は ADR に写していない（未確認）。

## 実装すること

`parseSignedDim` は、前後の空白（`Data.Char.isSpace` の文字）を除いた後、文字列が `-` で始まり、その次の文字が空白なら、寸法として読まない。
読めない値の扱いは、呼び出しごとに今のとおりとする。
`signedDimKey` で読むキーは、今の読めない寸法と同じく G03006（文は `長さの書き方が不正です`）になる。
読めない理由は今の G03006 と同じ（寸法の書き方の誤り）なので、新しいコードを足さない。

値の前後の空白は、今のとおり除く。
`-0` は、今のとおりゼロの寸法として読む。
全角の数字は、今のとおり数字として読まない。

証明の側の書き写しも、同じ変更で直す。
`StyleDimension.lean` の定義と、`StyleDimensionBoundary.lean` の 139 行と 144 行の例、`StyleDimensionFonts.hs`、`experiments/pagination-proof/README.md` の記述を、新しい読み方に合わせる。

仕様書の「寸法の単位」の節に、次のことを書く。

- 負の値は、先頭に `-` を一つ書き、その直後に数を続ける。`-` と数のあいだに空白を入れると、読めない寸法になる。
- 値の前後の空白は無視する。
- 全角の数字は数字として読まない。

## 実装しないこと

`parseDim` の振る舞い（`-0` を受け付けること）は変えない。
図版の幅など、`parseSignedDim` を通らない寸法の読み取りは変えない。
読めない値の、呼び出しごとの扱い（コードと文）は変えない。
数と単位のあいだの空白（`1 zw`）は、今のとおり受け付けない。
`+` の符号は、今のとおり受け付けない。

## 不変条件

- I1: 前後の空白を除いた文字列が `-` で始まり、その次の文字が空白なら、`parseSignedDim` はその文字列を読めない。
- I2: I1 に当たらないすべての文字列について、`parseSignedDim` の結果はこの ADR の前と同じである。
- I3: `signedDimKey` で読むキーに、`parseSignedDim` が読めない文字列を書いた `style.toml` は、そのキーについて G03006 を一つ出す。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `-5mm` | -5mm | I2 |
| `- 5mm` | 読めない | I1 |
| `-　5mm`（`-` の後が全角の空白） | 読めない | I1 |
| `-`（後にタブ）`5mm` | 読めない | I1 |
| ` - 1zw `（前後と途中の空白） | 読めない | I1 |
| `-0` | 0 | I2 |
| `- 0` | 読めない | I1 |
| `- -0` | 読めない | I1 |
| ` -1zw `（前後の空白） | -1zw | I2 |
| `-` だけ | 読めない（今と同じ） | I2 |
| `--1zw` | 読めない（今と同じ） | I2 |
| `５mm`（全角の数字） | 読めない（今と同じ） | I2 |
| `first-line-indent = "- 1zw"` | G03006 を一つ | I3 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0486 I1 から I3 を名前の先頭に置いたテストを golem-project に足す。
I1 は、`-` の後に空白の文字（ASCII の空白、タブ、全角の空白）を置いた書き方を列挙する。
I2 は、`-` の直後が空白でない書き方（前後の空白と、数と単位のあいだの空白を含む）を列挙し、変更の前の読み方（テストの中に写した関数）と比べる。
I3 は、`first-line-indent = "- 1zw"` を書いた `style.toml` を読み、G03006 が一つ出ることを確かめる。
証明の側は、`experiments/pagination-proof/check.sh` で確かめる。
テストは、実装の前に書いて落ちることを確かめる。

## トレードオフ

今 `- 5mm` と書いている `style.toml` は、この変更の後に誤りになる。
v1.0.0 の前なので、互換よりも書き方の一意さを選ぶ。
誤りの文が今と同じなので、空白が原因だと利用者が気づきにくいおそれがある。
文を変えるかは、利用者の報告を見て決める。

## 参考文献

- [root ADR 0006](0006-paragraph-indent.md)
- [root ADR 0352](0352-prove-pagination-in-lean.md)
