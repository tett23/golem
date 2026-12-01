# ADR 0489: 行送りが文字の大きさより小さいときに警告を出す

Status: accepted-pending

## 文脈

[root ADR 0397](0397-paragraph-line-pitch-and-dimensional-spacing.md) は、自由な配置で段落スタイルの `line-pitch` を寸法で書けると決め、小さい行送りによる字形の重なりを許すと決めた（0397 の 127 行）。
今は、行送りを文字の大きさより小さくしても、diagnostic が出ない。
そのため、行の字面どうしが重なっても、利用者は紙面を見るまで気づけない。

このことは、2026-12-01 に、回り込む図版の判定を調べたときに分かった。
大きさ 10pt、行送り 1pt の段落の行が、前の段落の行と重なった。
この調べの記録は、リポジトリに残していない。
メンテナーは、同じ日に、このときに warning を出すと決めた。
この ADR は、重なりを許す決定を変えずに、その warning を足す。

## 調査した事項

origin/main（[9b913ef](https://github.com/tett23/golem/commit/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2)）で、次のことを確かめた。

- 段落スタイルは、文字の大きさを `size`、行送りを `line-pitch` で書く（[Style.hs#L2553-L2555](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L2553-L2555)）。
  `line-pitch` は `"auto"` か正の寸法である（[Style.hs#L2526-L2532](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L2526-L2532)）。
  `"auto"` は版面の行送りになり、寸法の `zw` は段落の文字の大きさを一字とする（[Style.hs#L291-L298](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L291-L298)）。
  `[page.grid]` が無いと、行送りは決まらない（同 292 行）。
- 見出しは、行送りを `paragraph-style` で結び付けた段落スタイルの `line-pitch` から取り、文字の大きさを `[headings.<階層>]` の `size` から取る（[root ADR 0468](0468-paragraph-styles-for-headings-and-lists.md) の 32 行と 38 行）。
  見出しの二行目より後は、見出しの区画の行送り（`hbPitch`）ずつ下げて置く（[Flow.hs#L2175-L2178](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-typeset/src/Golem/Typeset/Flow.hs#L2175-L2178)）。
  区画の行送りが、結び付けた段落スタイルの `line-pitch` と等しいかは、確かめていない（未確認）。
- `size` と `line-pitch` を比べる検査は無い。
  段落スタイルの文字の大きさが版面の文字の大きさを超えると、G03011 のエラーになる（[Style.hs#L4207-L4219](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L4207-L4219)）。
  格子への配置で段落の `line-pitch` に寸法を書くか、`code` に `line-pitch` を書くか、行送りが sp にした後に 0 以下になると、G03006 になる（[Style.hs#L3765-L3782](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L3765-L3782)）。
  この G03006 の位置は、継承の鎖で、そのキーを書いた最も近いスタイルである（同 3785 行から 3787 行の `writtenBy`）。
  版面の行送りが版面の文字の大きさより小さいと、G07001 になる（[LayoutSpec.hs#L181](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L181)）。
- 自由な配置の行は、行送りずつ積んだ行の箱の中に、字面を置く（[Physical.hs#L938](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L938)）。
  字面の始まりは、行の箱の始まりから `faceOffset pitch face = half pitch - half face` の位置で、`half` は 2 で割って切り捨てる（[FreeGeometry.hs#L26-L31](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-layout/src/Golem/Layout/FreeGeometry.hs#L26-L31)）。
- 前の行の行送りと字面を p1 と f1、次の行のものを p2 と f2、罫線、囲み、明示的なアキ命令を挟まない境目の段落間隔を s とすると、二つの字面のあいだの距離は次の式になる（0397 の 108 行の式と同じ形、[Physical.hs#L1567](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-layout/src/Golem/Layout/Paginate/Physical.hs#L1567)）。
  - g = (p1 − floor(p1/2)) − (f1 − floor(f1/2)) + floor(p2/2) − floor(f2/2) + s
  - 同じ段落で続く行では p1 = p2、f1 = f2、s = 0 なので、g = p − f になる。
    そのため、同じ段落の中で行が重なるのは、ちょうど行送りが文字の大きさより小さいときである。
  - 段落の境目では、p1 ≥ f1、p2 ≥ f2、s ≥ 0 なら、各項が 0 以上なので g ≥ 0 になる。
- 段落間隔は負にならない。
  `space-before`、`space-after`、`space-between` は、0 以上の整数か、負でない寸法だけを受け付ける（[Style.hs#L2535-L2542](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L2535-L2542)、0397 の 69 行）。
  境目の s は、`space-between` か、`space-after` と `space-before` の大きいほうである（0397 の 115 行）。
- `style.toml` の warning の例として、G03282 があり、位置はファイルの先頭である（[Style.hs#L4585-L4587](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/modules/golem-project/src/Golem/Project/Style.hs#L4585-L4587)）。
  `styleChecks` の検査は、どれもエラーである。
- G03 の範囲で使われている最大のコードは G03307 で、[root ADR 0487](0487-warn-of-a-doubled-period-in-bibliography-entries.md) が取った。
  G03308 は、どこにも使われていない。

## 実装すること

自由な配置で、次のどちらかに当たるたびに、warning の G03308 を出す。

- 段落スタイルの、sp にした行送りが、sp にしたその段落スタイルの文字の大きさより小さい。
- 見出しの階層の、結び付けた段落スタイルの sp にした行送りが、sp にした `[headings.<階層>]` の文字の大きさより小さい。

どちらも「行送りが、その行送りで組む文字の大きさより小さい」という一つの原因なので、一つのコードにする。

比べる値は、組版で使う値とする。
`"auto"` は版面の行送りに、`zw` はその段落の文字の大きさに換算し、継承した値も含める。
本文で使わない段落スタイルと見出しの階層でも、当たれば出す。
次の入力では出さない。
格子への配置、`[page.grid]` が無く行送りが決まらない入力、すでに G03006 になる行送り（格子への配置の寸法、`code` の `line-pitch`、0 以下の行送り）である。

文は、段落スタイルでは `段落スタイル <名前> の行送り（line-pitch）が文字の大きさ（size）より小さいので、この段落スタイルの段落は行の字面が重なります` とする。
見出しでは `見出し <階層> の行送り（段落スタイル <名前> の line-pitch）が文字の大きさ（size）より小さいので、二行以上の見出しは行の字面が重なります` とする。
位置は、継承の鎖で `line-pitch` を書いた最も近い段落スタイルのキーとする（今の G03006 の `writtenBy` と同じ求め方）。
`line-pitch` を書いたスタイルが無く、`"auto"` のときは当たらない。
warning は、`styleChecks` とは別の関数で、重大度を warning にして作る。

出力は変えない。
重なりを許す決定（[root ADR 0397](0397-paragraph-line-pitch-and-dimensional-spacing.md) の 127 行）は変えない。

`docs/diagnostics.md` に G03308 を足し、直し方として、`line-pitch` を `size` 以上にすることを書く。
仕様書の段落の行送りの段落（[specifications.md#L3294-L3305](https://github.com/tett23/golem/blob/9b913efa5cdf8674e8646a9f2c9e4c9fcfb478b2/docs/specifications.md#L3294-L3305)）に、G03308 の条件を書く。
採択したら、root [ADR 0397](0397-paragraph-line-pitch-and-dimensional-spacing.md) のステータスに `{"part":"小さい行送りによる字形の重なり","by":["docs/adr/0489-warn-when-a-line-pitch-is-smaller-than-the-size.md"],"kind":"supplement"}` を足す。

## 実装しないこと

組版の後に、字面の重なりを検査することはしない。
上の式のとおり、段落間隔は負にならないので、段落の行の重なりは G03308 の条件のもとでしか起きないためである。
見出しの区画の行送り（`hbPitch`）が `line-pitch` と違う場合の重なりは、この ADR では見つけない（未確認の点）。
キャプション、注、表のセル、コードの行の重なりは扱わない。
文字スタイルで段落より大きくした文字と、ルビが隣の行に重なることは扱わない（root [ADR 0397](0397-paragraph-line-pitch-and-dimensional-spacing.md) の 126 行のとおり、行送りを広げない）。
行送りを自動で広げることはしない。

## 不変条件

- I1: 自由な配置の一つの `style.toml` で、G03308 の数は、行送りが決まり G03006 にならない段落スタイルのうち行送りが文字の大きさより小さいものの数と、見出しの階層のうち結び付けた行送りが見出しの文字の大きさより小さいものの数の和に等しい。
- I2: `faceOffset` で字面を置き、行送りずつ行の箱を積むとき、p1 ≥ f1、p2 ≥ f2、s ≥ 0 なら、続く二つの行の字面のあいだの距離 g は 0 以上である。
- I3: G03308 の有無にかかわらず、出力はこの ADR の前と同じである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 段落スタイルが一つも無い | G03308 なし | I1 |
| `size = "10pt"`、`line-pitch = "1pt"` | G03308 を一つ | I1, I3 |
| `size = "10pt"`、`line-pitch = "9.99pt"`（ちょうどの一つ下） | G03308 を一つ | I1 |
| `size = "10pt"`、`line-pitch = "10pt"`（ちょうど） | G03308 なし、字面が接する | I1, I2 |
| `size` を書かず版面の大きさ 10pt を継ぎ、`line-pitch = "9pt"` | G03308 を一つ | I1 |
| `size = "10pt"`、`line-pitch = "1zw"` | G03308 なし | I1 |
| `size = "10pt"`、`line-pitch = "0.9zw"` | G03308 を一つ | I1 |
| 親が `line-pitch = "9pt"`、子が `size = "10pt"` だけ | 子について G03308 を一つ、位置は親の `line-pitch` | I1 |
| `line-pitch = "auto"`（版面の行送りが版面の文字以上） | G03308 なし | I1 |
| 二つの段落スタイルの行送りが小さい | G03308 を二つ | I1 |
| 本文で使わない段落スタイルの行送りが小さい | G03308 を一つ | I1 |
| 段落スタイル `h` が 12pt と 14pt、`[headings.1] size = "16pt"` | 見出しについて G03308 を一つ | I1 |
| 段落スタイル `h` が 12pt と 10pt、`[headings.1] size = "8pt"` | 段落スタイルについて一つ、見出しについてなし | I1 |
| 格子への配置 | G03308 なし | I1 |
| 格子への配置で `line-pitch` に寸法（G03006） | G03308 なし | I1 |
| `[page.grid]` が無い | G03308 なし | I1 |
| 行送りが大きさ以上の段落が、大きさと行送りの違う段落に続く | 境目でも g ≥ 0 | I2 |
| 行送りの小さい段落を含む本と、含まない本 | どちらも出力は前と同じ | I3 |

## 受けいれ条件

なし。
不変条件のテストで足りるためである。

## テスト設計

root ADR 0489 I1 から I3 を名前の先頭に置いたテストを足す。
I1 は golem-project に置き、表の入力の `style.toml` を読んで G03308 の数と位置を確かめる。
I1 のテストは、実装の前に書いて落ちることを確かめる。
I2 は golem-layout に置き、`paginatePhysical` の行の箱の始まりと、`physicalPitches` と `physicalFaces` から g を求め、p と f を 1 sp から 24 sp、s を 0 sp から 4 sp の範囲で確かめる。
I3 は golem-driver に置き、行送り 1pt の段落を含む本を組み、出力が変更の前のゴールデンと同じであることを確かめる。
I2 と I3 は、今の組版の性質なので、実装の前後で通ることを確かめる。

## トレードオフ

行送りを意図して詰める組み方でも、warning が出る。
重なりは許すので、利用者は warning を読んで、意図したものなら残せる。
見出しの区画の行送りが `line-pitch` と違うときの重なりと、ルビや大きい文字の重なりは、この warning では見つからない。

## 参考文献

- [root ADR 0005](0005-character-and-paragraph-styles.md)
- [root ADR 0397](0397-paragraph-line-pitch-and-dimensional-spacing.md)
- [root ADR 0468](0468-paragraph-styles-for-headings-and-lists.md)
- [root ADR 0487](0487-warn-of-a-doubled-period-in-bibliography-entries.md)
