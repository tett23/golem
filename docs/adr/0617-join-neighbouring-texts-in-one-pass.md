# ADR 0617: 隣り合う地の文を一度に結ぶ

Status: accepted

## 文脈

Golem は、インラインの並びの中で隣り合う地の文（`Text`）を一つに結ぶ。
結ぶ関数は三つあり、どれも同じ形をしている。

- golem-parser の `joinText`：構文木で、エスケープを地の文にした後に、隣り合う地の文を結ぶ（[AST.hs#L168-L172](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-parser/src/Golem/Parser/AST.hs#L168-L172)）。
- golem-eval の `mergeLocated`：段落の中のソフトな改行を落とした後に、隣り合う地の文を結ぶ（[Text.hs#L279-L283](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-eval/src/Golem/Eval/File/Text.hs#L279-L283)）。
- golem-eval の `mergeText`：評価したインラインの並びで、隣り合う地の文を結ぶ（[Inline.hs#L424-L428](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L424-L428)）。

三つとも、先頭の二つを結んだものを並びの先頭に戻し、また先頭の二つを結ぶ。
k 番目の結合は、それまでに結んだ長さ kL の地の文を写す（L は一つの地の文の長さ）。
そのため、n 個の地の文を結ぶと、写す量の合計は n²L/2 になる。
結んだ地の文の出どころの表（[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)）も、結合のたびに作り直す。

長い段落を一つ書くと、この結合が時間とメモリを使い尽くす。
同じ 1024 文字の行を数千行並べた段落で、`golem check` の最大常駐メモリが十数 GB に達した（「調査した事項」）。
この ADR は、三つの結合を、隣り合う地の文の並びを一度に結ぶ形に変える。
結んだ結果（地の文、範囲、出どころの表）は変えない。

## 調査した事項

調べたのは main の dfa398987 である。

### 結合の定義

三つの関数の定義は「文脈」に挙げたとおりである。
`mergeText` は、範囲を `mkSpan (spanFile a) (spanStart a) (spanEnd b)` で作り、出どころの表を `joinOrigins` で作る（[Inline.hs#L426](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L426)）。
`mergeLocated` と `joinText` は、範囲と表を `joinTexts` で作る。
`joinTexts` は、二つの地の文のそれぞれに `verbatimOrigins` をかけてから `joinOrigins` に渡し、範囲を `SrcSpan` のパターンで直に作る（[Span.hs#L207-L212](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L207-L212)）。
`SrcSpan` のパターンと `mkSpan` は、どちらもほかの欄を持たない範囲を作る（`spanMade` は `Unmade`、表は無し）。
そのため、三つの結合が結んだ範囲の `spanMade` は、1 番目の地の文の範囲が何であっても `Unmade` になる（[Span.hs#L61-L64](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L61-L64)）。

範囲の等しさ（`Eq`）は、ファイル、始まり、終わりだけを比べ、`spanMade` と出どころの表を比べない（[Span.hs#L44-L69](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L44-L69)）。
意味論 IR の CBOR の書き出しも、出どころの表を落としてから書く（[Cbor.hs#L56](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-doc/src/Golem/Doc/Cbor.hs#L56)）。

`mkSpan` は、始まりが負の範囲と、終わりが始まりより前の範囲で `error` を呼ぶ（[Span.hs#L235-L238](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L235-L238)）。
`mergeText` の k 番目の結合は、最初の地の文の始まりと k+1 番目の地の文の終わりで `mkSpan` を呼ぶ。
2 番目より後の地の文の始まりは見ない。
`mergeLocated` と `joinText` は `mkSpan` を通らないので、この検査をしない。

`joinOrigins` は、二つの地の文の表を `textSegments` で取り出して並べる（[Span.hs#L211-L212](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L211-L212)）。
`textSegments` は、範囲が持つ表が地の文に合うかを、地の文を `T.unpack` して確かめる（[Span.hs#L135-L145](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L135-L145)）。
合わない表は、範囲そのものを指す一つの区間に置き換える。
範囲の表の欄は `!(Maybe [Segment])` で、`Just` までしか評価しない（[Span.hs#L57](https://github.com/tett23/golem/blob/dfa398987aa533c400e53de44ca35c23c9e0149e/modules/golem-syntax/src/Golem/Syntax/Span.hs#L57)）。

### 二乗になる理由

時間は、コードから次のように読める。
k 番目の結合では、`x <> y` が長さ kL の地の文を写し、`textSegments` が同じ長さの地の文を `T.unpack` する。

メモリについては、次のように推測している（推論であり、ヒープのプロファイルは取っていない）。
表のリストは遅延したまま残り、途中の段の地の文（長さ kL）を k ごとに保持する。
保持の合計は約 n²L/2 になる。

### 計測

計測の方法は次のとおりである。

- プロジェクトは examples/driver/languages の manifest と style に、samples のフォントを入れたものである。
- 本文は、1024 文字の行（`abcdefg ` を 128 回）を n 行並べた一つの段落である。
- 入力の形は三つである。
  - body：行をふつうの改行で区切ったもの。ソフトな改行を落とすので、`mergeLocated` が働く。
  - expr：各行の末尾に `[= "x"]` を足したもの。`mergeText` が働く。
  - escape：各行の末尾に `\#` を足したもの。`joinText` が働く。
- 計測のコマンドは `/usr/bin/time -l -o t.txt <バイナリ> check` である。
- バイナリは三つを比べた。
  - base：~/.local/bin/golem を写したもの。dfa398987 から作った保証は無い。
  - fix1：`mergeText` だけを一度に結ぶ形にしたもの。
  - fix2：fix1 に `mergeLocated` の直しを足したもの。

結果は次の表のとおりである（時間と最大常駐メモリ）。

| 入力 | n | base | fix1 | fix2 |
| --- | --- | --- | --- | --- |
| body | 1000 | 0.76s、869MB | 0.57s、871MB | 0.45s、219MB |
| body | 2000 | 1.35s、2863MB | 1.30s、2868MB | 0.88s、235MB |
| body | 4000 | 3.49s、9776MB | 4.05s、9776MB | 1.89s、264MB |
| expr | 1000 | 0.83s、1535MB | 0.81s、233MB | 1.03s、233MB |
| expr | 2000 | 2.34s、5524MB | 1.16s、264MB | 1.27s、264MB |
| expr | 4000 | 6.57s、16306MB | 1.54s、334MB | 1.91s、334MB |
| escape | 1000 | 1531MB | 未計測 | 1533MB |
| escape | 2000 | 5519MB | 未計測 | 5520MB |
| escape | 4000 | 12098MB | 未計測 | 17806MB |

base のメモリは、n を二倍にするごとに約 3 倍に増える。
直した関数が働く入力では、メモリがほぼ横ばいになった。
fix2 は `joinText` を直していないので、escape の入力では二乗が残った。
escape の n=4000 で fix2 が base より多くのメモリを使った原因は、調べていない。

### 出力が変わらないこと

fix2 の出力を base と比べた。

- examples/driver と samples の `.gm` 25 本と、n=1000 の入力 2 本について、`golem inspect --as ir` と `golem inspect --as cbor` の出力を比べた。
  54 回のすべてで、出力のハッシュが一致した。
  ただし、この二つの出力は出どころの表を含まないので、表が変わらないことは確かめていない。
- fix2 で `cabal test golem-eval` を動かし、1402 件のテストがすべて通った。

一度に結んでも表が変わらない理由は、次のとおりである（推論）。
各片に `textSegments` をかけた表は、その片の文字にちょうど合い、その連結は連結した地の文に合う。
そのため、畳み込みの途中の表は、いつも `textSegments` の合う条件を満たし、各片に `textSegments`（`mergeLocated` と `joinText` では `verbatimOrigins` の後に）をかけた表を並べたものと等しい。
途中の範囲は表を持つので、`verbatimOrigins` はそれを変えない。
この推論は、「不変条件」の I1 から I3 のテストで確かめる。

### 結合のほかの二乗

結合を直した後も、`golem build` と `golem stats` には、一つの段落の長さに対して二乗になる処理が残った。

- body の入力で、n=25、50、100 の `golem build` は 2.81s、11.2s、46.0s で、最大常駐メモリは 1.27GB、3.46GB、9.9GB だった。
- 同じ文字数を 100 の段落に分けると、0.54s、755MB で終わった。

この処理は、`golem stats` と `golem build` が共有するレイアウトの経路にあると見ているが、位置は特定していない。

## 実装すること

### 一度に結ぶ

三つの関数は、並びの中の隣り合う地の文の連なりを一つずつ取り出し、それぞれを一度に結ぶ。
地の文ではないインラインは、元の位置に残す。
連なりが一つの地の文だけのときは、その地の文をそのまま返す。

二つ以上の地の文の連なり t1、…、tk（範囲 s1、…、sk）は、次の一つの地の文にする。
連なりの各地の文 ti を片と呼ぶ。

- 地の文は、t1 から tk を順に一度につないだもの（`T.concat`）である。
- 範囲のファイルは s1 のもの、始まりは s1 の始まり、終わりは sk の終わりである。
- 範囲は、ほかの欄を持たない新しい範囲（`spanMade` は `Unmade`）に、次の出どころの表だけを付けたものである。
- 出どころの表は、各片の表を順に並べたものである。
  - `mergeText` では、各片の表は `textSegments si ti` である。
  - `mergeLocated` と `joinText` では、各片の表は `textSegments (verbatimOrigins si ti) ti` である。

### 範囲の検査を残す

`mergeText` は、今と同じく範囲を検査する。
二つ以上の地の文の連なりで、s1 の始まりが負か、2 番目から k 番目までのどれかの地の文 ti の終わりが s1 の始まりより前なら、`error` を呼ぶ。
メッセージは、条件を満たす最も小さい i について、`mkSpan` が `(s1 の始まり, si の終わり)` で出すものと同じにする。
2 番目より後の地の文の始まりは見ない。
地の文が一つだけの連なりは、今と同じく検査しない。
この検査は、地の文を写さずに範囲の数だけを見るので、連なりの長さに比例する時間で済む。
`mergeLocated` と `joinText` には、今と同じく検査を足さない。

### 置き場所

一度に結ぶ処理は、三つの関数のそれぞれのモジュールの中に書く。
golem-syntax に共通の関数を足すかは、実装で決めてよい。
足すときは、golem-parser と golem-eval がすでに依存している golem-syntax の中に置き、パッケージの依存を変えない。

### 仕様書とロードマップ

`docs/specifications.md` の「地の文の出どころの表」の節に、隣り合う地の文を一度に結ぶことと、結んだ地の文の範囲と表の作り方（「一度に結ぶ」）を書く。
`docs/roadmap.md` に、結合を直した後も残る一つの段落の長さに対する二乗（「結合のほかの二乗」）を調べる項目を足す。

## 実装しないこと

- レイアウトの経路の二乗は直さない。位置を特定してから、別の ADR で決める。
- 結んだ結果は変えない。範囲、出どころの表、`mkSpan` の `error` の条件も変えない。
- 段落の長さの上限や、長い段落の diagnostic は足さない。
- 結合のほかの、地の文を写す処理（正規表現のスタイルなど）は調べていないので、この ADR では扱わない。

## 不変条件

ここで、「元の結合」とは、dfa398987 の `mergeText`、`mergeLocated`、`joinText` の定義（「文脈」の三つ）をそのまま写したテストの中の参照の関数である。
「新しい結合」とは、この ADR で直した三つの関数である。
二つの並びが「同じ」とは、長さが等しく、各要素が `==` で等しく、さらに各地の文の範囲の `spanMade` と出どころの表（`spanOrigins`）も等しいことである。
範囲の `==` は `spanMade` と表を比べないので、この二つは別に比べる。

- I1: どのインラインの並びでも、新しい `mergeText` は、元の `mergeText` と同じ並びを返す。元の `mergeText` が `error` を呼ぶ並びでは、新しい `mergeText` も同じメッセージで `error` を呼ぶ。
- I2: どのインラインの並びでも、新しい `mergeLocated` は、元の `mergeLocated` と同じ並びを返す。
- I3: どのインラインの並びでも、新しい `joinText` は、元の `joinText` と同じ並びを返す。
- I4: 三つのどの新しい結合の結果にも、隣り合う二つの地の文は無い。
- I5: 三つのどの新しい結合の結果でも、結んだ地の文の出どころの表の文字の数の合計は、その地の文の文字の数と等しい。

境界の入力は次のとおりである。
境界の入力の並びには、次の六種類の要素を混ぜる。
表が合う地の文、表が合わない地の文、表が無くバイト長が範囲の長さと等しい地の文、表が無くバイト長が範囲の長さと違う地の文、空の地の文、地の文ではないインラインである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空の並び | 空の並び | I1, I2, I3 |
| 地の文が一つ | そのまま | I1, I2, I3, I4 |
| 地の文ではないインラインが一つ | そのまま | I1, I2, I3 |
| 地の文が二つ | 一つに結ぶ。元の結合と同じ | I1, I2, I3, I4, I5 |
| 地の文が三つ | 一つに結ぶ。元の結合と同じ | I1, I2, I3, I4, I5 |
| 地の文、地の文ではないもの、地の文 | 三つのまま | I1, I2, I3, I4 |
| 空の地の文を挟む地の文の連なり | 一つに結ぶ。元の結合と同じ | I1, I2, I3, I4, I5 |
| 表の合わない地の文を含む連なり | その片の表を範囲の一区間にして並べる。元の結合と同じ | I1, I2, I3, I5 |
| 表が無く、バイト長が範囲の長さと等しい片と違う片の連なり（`mergeLocated`、`joinText`） | 前の片は一対一の区間、後の片はノードの区間。元の結合と同じ | I2, I3, I5 |
| 1 番目の範囲が借りた範囲（`Borrowed`）の連なり | 結んだ範囲の `spanMade` は `Unmade`。元の結合と同じ | I1, I2, I3 |
| 2 番目の地の文の終わりが 1 番目の始まりより前（`mergeText`） | `error` | I1 |
| 3 番目の地の文の終わりだけが 1 番目の始まりより前（`mergeText`） | `error`。メッセージは 3 番目の終わりを含む | I1 |
| 1 番目の始まりが負の、二つの地の文（`mergeText`） | `error` | I1 |
| 始まりが負の地の文が一つ（`mergeText`） | そのまま | I1 |
| 二つのファイルの地の文の連なり | 範囲のファイルは 1 番目のもの。元の結合と同じ | I1, I2, I3 |

## 受けいれ条件

- A1:「計測」の body、expr、escape の三つの入力のそれぞれで、n=4000 の `golem check` の最大常駐メモリが 1GB 以下である。
- A2: 同じ三つの入力のそれぞれで、n=2000 から n=4000 にしたときの `golem check` の最大常駐メモリの増え方が 1.5 倍以下である。
- A3: examples/driver と samples の `.gm` のすべてで、`golem inspect --as ir` と `golem inspect --as cbor` の出力が、実装のブランチと main の merge base から作った golem の出力と同じである。
  この二つの出力は出どころの表を含まないので、表が変わらないことは I1 から I3 のテストだけで確かめる。

## テスト設計

I1 から I5 は、golem-eval と golem-parser のテストで確かめる。
`mergeText` と `mergeLocated` は golem-eval のテストに、`joinText` は golem-parser のテストに置く。
元の結合は、テストの中に参照の関数として写す。
src に参照の関数を置かない（[root ADR 0495](0495-no-src-code-only-for-tests.md)）。
`mergeText` と `mergeLocated` は今は公開していない。
製品の経路で使う関数なので、定義したモジュールから公開して、テストから直に呼ぶ（同じ ADR）。
共通の関数を golem-syntax に置くときも、I1 から I3 は三つの関数のテストで確かめる。

- 小さな入力を尽くして比べる（[root ADR 0204](0204-pagination-invariants-by-exhaustive-small-inputs.md)）。
  要素の種類は、「不変条件」に挙げた六つとする。
  長さ 0 から 4 の並びのすべてについて、新しい結合と元の結合の結果を、「不変条件」の「同じ」の意味で比べる。
  範囲のファイルは二つ、始まりと終わりは {-1, 0, 1, 3} の組のすべてとする。
  1 番目の範囲の `spanMade` は、`Unmade` と `Borrowed` の二つとする。
- `mergeText` の `error` は、結果の並びの背骨と各要素の範囲を強制し（`evaluate (length xs)` の後に各範囲を `evaluate`）、`try` で `ErrorCall` を受ける。
  元の結合と同じ並びで、同じメッセージの `error` が起きることを確かめる。
- テストの名前は `root ADR 0617 I1: …` の形にする。

まず、新しい結合を元の結合の写しのまま書いたテストを通し、次に参照の関数との比べ方を確かめるため、新しい結合に誤りを一つ入れて落ちることを確かめてから戻す。
この確かめは手作業で行い、実装のコミットのメッセージに書く。

A1 と A2 は手で確かめる。
「計測」と同じ入力とコマンドで、直した golem を動かし、結果を `docs/benchmarks/` に新しい記録として書く。
A1 と A2 は一回きりの受けいれ条件なので、予算の一覧（`docs/budgets.md`）には載せない。

A3 は手で確かめる。
実装のブランチと main の merge base から作った golem と直した後の golem で、`golem inspect --as ir` と `golem inspect --as cbor` の出力のハッシュを比べ、同じ記録に書く。

## トレードオフ

- 結合を一つの共通の関数にまとめれば、三つの写しが無くなる。
  一方で、`mergeText` だけが `mkSpan` で範囲を検査し、表の取り方も違う。
  まとめるときは、この違いを引数で渡すことになる。
  まとめるかは実装で決めてよいとした（「置き場所」）。
- 長い段落の時間とメモリを CI の予算にすれば、二乗に戻ったことを毎回見つけられる。
  しかし、レイアウトの経路の二乗が残っているので、`golem build` の予算は今は決められない。
  `golem check` だけの予算にするかは、レイアウトを直すときに決める。
- `mergeText` の `error` を diagnostic に変えれば、異常終了しない。
  しかし、この条件を満たす入力を見つけていない。
  結んだ結果を変えないために、この ADR では今の `error` を残す。

## 参考文献

なし
