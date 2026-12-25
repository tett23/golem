# ADR 0807: `axis` 環境に対数目盛りの軸を足す

Status: accepted-pending

## 文脈

桁の違う値を比べる図では、軸を対数目盛りにする。
化学の本では、半減期や反応の速さが何十桁にもまたがる。

今の Golem の `axis` 環境には、対数目盛りが無い。
[root ADR 0642](0642-tikz-drawings.md) の範囲の表が、等間隔の軸だけを挙げているからである。
pgfplots では、`semilogxaxis`、`semilogyaxis`、`loglogaxis` の環境か、キー `xmode` と `ymode` で書く。

書き手は、今は対数を自分で計算している。
計算した位置に線と字を一つずつ置くか、値の対数を等間隔の軸に描いて、目盛りの字を書き換えている。
元の値が原稿に残らないので、数値の誤りを後から見つけにくい。

そこで、この ADR は、pgfplots と同じ名前で、底が 10 の対数目盛りを足すと決める。
対数をとれない値の扱いだけは pgfplots と変え、黙って捨てずにエラーにする。

## 調査した事項

確かめたのは、main のコミット `862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b` のソースと、コミット `3422a7ce4` の手元のビルド（`golem 0.1.0-rc4`）の出力である。
pgfplots は、CTAN の説明書（Version 1.18.3、2026-08-26）を読んだ。
pgfplots を動かして確かめてはいない。

### 今の振る舞い

`golem build --target pdf` の結果は次のとおりである。

| 原稿 | 結果 |
| --- | --- |
| `\begin{semilogyaxis}` | G08818（未対応の TikZ 環境です: semilogyaxis） |
| `\begin{loglogaxis}` | G08818 |
| `\begin{axis}[ymode=log]` | G08810（pgfplots のオプションを知りません: ymode） |

- 軸の値から図の位置への変換は、一次式だけである（[Plot.hs の 84 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz/Plot.hs#L84-L88)）。
- `\addplot` のほかの文は、x と y の単位ベクトルを軸に合わせた `scope` の中に、そのまま置く（[Plot.hs の 172 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz/Plot.hs#L172-L186)）。
  単位ベクトルでは、対数の変換を表せない。
- `\addplot coordinates` の NaN と無限大の点は、`unbounded coords=jump` が無ければ黙って捨てる（[Plot.hs の 369 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz/Plot.hs#L369)）。
- 図の式は、自前の `ln` を使う `log10` を持つ（[Expr.hs](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/modules/golem-tikz/src/Golem/Tikz/Expr.hs)）。

### 見本の本

- ローカルのブランチ `samples/chemistry-book`（`bf6c96eb4`）には、対数の軸を手で描いた図が 6 ある。
  13 章の 104 行め、17 章の 571 行め、20 章の 80、382、520 行め、21 章の 23 行めである。
  17 章の図の縦軸は、10⁻⁵ から 10²⁰ までを五桁ごとに区切る。
- [samples/math/stats/08-comparison.gm の 211 行め](https://github.com/tett23/golem/blob/862dbf3d10a4a75ed6889b2a8e94a48c3adf3e7b/samples/math/stats/08-comparison.gm#L211-L217) の二つの図は、横軸に指数を置き、`xticklabels` で `$10^{-2}$` などと書き換えている。
  曲線の式も `exp(2*x*ln(10))` と書き換えてある。

### pgfplots の対数目盛り

説明書で確かめた決まりは次のとおりである。

| 事柄 | 決まり | ページ |
| --- | --- | --- |
| 三つの環境 | `xmode` と `ymode` を決めた `axis` と同じ | 41 |
| `xmode`、`ymode` | `normal`、`linear`、`log`。既定は `normal` | 299 |
| 目盛りの字 | 底を 10 とした `10^{指数}` | 41、328 |
| 0 以下の座標 | 既定の `unbounded coords=discard` では自動で飛ばす | 44 |
| x が対数の軸の、式の標本 | 対数で等間隔に取る | 54 |
| 小さい目盛り | 大きい目盛りが十倍ごとでないと自動で消える | 346 |
| 小さい目盛りの長さ | 0.1 cm | 353 |

説明書の図では、十倍ごとの目盛りが二つ入らない範囲に、`10^{-1.5}` のような字が出る（328 ページ）。

## 実装すること

### 書き方

- 環境 `semilogxaxis`、`semilogyaxis`、`loglogaxis` を足す。
  それぞれ、`xmode=log`、`ymode=log`、その両方を引数の先頭に書いた `axis` と同じとする。
- `axis` のキー `xmode` と `ymode` を足す。
  値は `normal`、`linear`、`log` とし、`linear` は `normal` と同じとする。
  ほかの値は G08812 とする。
  同じキーを二度書けば、後のものを使う。
- 底は 10 だけとする。

````text
@math
```tikz alt="エネルギーが大きいほど半減期が短くなる、右下がりの三つの点"
\begin{semilogyaxis}[xlabel={エネルギー（MeV）}, ylabel={半減期（秒）}, ymin=1e-5, ymax=1e20]
\addplot[mark=*] coordinates {(4.4,3e17) (5.9,2e11) (7.7,1.6e-4)};
\end{semilogyaxis}
```
````

以下では、対数目盛りにした向きを「対数の向き」と呼ぶ。
対数の向きのどの値も、書き手は対数ではなく元の値で書く。
`xmin`、`xmax`、`ymin`、`ymax`、`xtick`、`ytick`、`domain`、`samples at`、`restrict y to domain`、座標のすべてに当てる。

### 位置と範囲

対数の向きの値 `v` は、範囲の端を `a` と `b` として、軸の長さの `(lg v − lg a) / (lg b − lg a)` の位置に置く。
lg は、0642 のとおり Golem の中の関数で計算する。

範囲を書かなければ、点の最小と最大を端とする。
端が等しければ、下の端を十分の一に、上の端を十倍にする。
点が一つも無ければ、1 から 10 とする。
`enlargelimits` は、対数をとった範囲を、書き手が端を書いていない向きで両側に一割ずつ広げる。

軸の線の位置は次のとおりとする。
`axis lines=middle` の線は 0 の位置を通るが、対数の向きには 0 が無いので、下の端を通す。
`axis equal` と `axis equal image` は、対数の向きのある軸では G08812 とする。

### 0 以下の値

対数の向きに 0 以下の値があれば、G08816 のエラーとする。
メッセージは `対数目盛りの軸に 0 以下の値は置けません: <値>` とする。
範囲の端、目盛り、標本、点、`\addplot` のほかの文の座標のすべてに当てる。

点については、書き手が選べるようにする。
`unbounded coords=discard` を書けばその点を除き、`unbounded coords=jump` を書けばそこで線を切る。
どちらも書かなければエラーとする。
等間隔の軸での `unbounded coords` の扱いは変えない。

### 式の標本

x が対数の向きなら、`domain=a:b` の標本 i の引数を a·(b/a)^(i/(n−1)) とする。
両端の引数は a と b そのものとする。

0642 の既定の区間 `[−5, 5]` は、x が対数の向きの軸では使えない。
`domain` も `samples at` も無い式の `\addplot` は、上の 0 以下の値と同じ G08816 とし、`domain を正の値で書いてください` と添える。
`coordinates` の `\addplot` には、`domain` を求めない。

### 目盛り

`xtick` と `ytick` を書かない対数の向きでは、次の順に目盛りを決める。

1. 範囲に入る 10 の整数乗が二つ以上あれば、それを目盛りとする。
   指数の間隔は、1、2、3、5 とその十倍、百倍…のうち、目盛りが 6 以下になる最も小さいものとする。
   目盛りの指数は、間隔の倍数とする。
2. 二つ未満なら、m·10^k（m は 1、2、5）を目盛りとする。
3. それも二つ未満なら、m を 1 から 9 とする。
4. それも二つ未満なら、G08816 とし、目盛りを書くように求める。

目盛りの字は、数式で次のとおりに組む。

| 目盛り | 字 |
| --- | --- |
| 10 の整数乗 | `$10^{k}$`。10⁰ も `$10^{0}$` とする |
| そのほか | `$m\cdot 10^{k}$`。m は 1 以上 10 未満 |

m は、元の値を十進で最も短く表す桁で書き、丸めて別の値にしない。
`xticklabels` と `yticklabels` は、今と同じく字を置き換える。

指数の間隔が 1 のときだけ、m が 2 から 9 の位置に小さい目盛りを引く。
小さい目盛りの長さは 0.1 cm とし、字は付けない。
大きい目盛りの長さは、今の 0.15 cm のままとする。
書き手が目盛りを書いた向きには、小さい目盛りを引かない。

`grid` の線は、今と同じく大きい目盛りだけに引く。

### ほかの文

対数の向きのある軸の中では、`\addplot` のほかの文の座標も元の値で書く。
次の表のとおりとする。

| 書き方 | 扱い |
| --- | --- |
| `(x,y)`、`(axis cs:x,y)` | 対数の位置に置く |
| 名前の座標とアンカー | そのまま |
| 点と点を結ぶ `--`、`-|`、`|-`、`rectangle`、曲線の制御点 | 変換した点のあいだに引く。途中は曲げない |
| 単位の付いた `circle` と `ellipse` の半径、`xshift` と `yshift` | そのまま |
| 相対座標 `+` と `++`、極座標、calc、単位の無い半径、`grid`、`plot`、`arc` | G08812 |

表の最後の行は、対数の向きでは長さの意味が決まらないので受けない。

### diagnostic

新しいコードは足さない。
値の誤りは G08816、受けないキーと書き方は G08812 とする。
0642 のとおり、原因ごとに一つ報告し、誤りのある図は出力しない。

### 文書

仕様書の TikZ の範囲の表と、マニュアルに、三つの環境、二つのキー、0 以下の値の扱いを書く。

### ステータスの記録

採択するときに、次の ADR のステータスの行に、この ADR を足す。

| ADR | 部分 | 種類 |
| --- | --- | --- |
| [root ADR 0642](0642-tikz-drawings.md) | 範囲のうちグラフの行と、二次元の関数の既定の区間と標本の引数 | supplement |

## 実装しないこと

- 10 のほかの底（`log basis x` など）。
- `xtickten`、`log ticks with fixed point`、`extra x ticks`、`minor xtick`、小さい目盛りの格子線。
- 等間隔の軸の目盛りの字と、今も黙って読み飛ばしているキーの直し。
  0642 の決まりに反する誤りとして、別に直す。
- 三次元の軸と、棒グラフ。
- 見本の本の図を、対数目盛りの軸に書き直すこと。

## 型とデータ構造

軸の引数の型に、向きごとの目盛りの種類を足す。
図の IR は変えない。

```text
Scale    = Linear | Log10
AxisOpts = {…, xScale: Scale, yScale: Scale, unbounded: Discard | Jump | Unwritten}
```

## 不変条件

- I1: `xmode` と `ymode` に `log` の無い `axis` の図の IR は、この ADR の前と同じである。
- I2: 三つの環境の図の IR は、対応する `xmode` と `ymode` を書いた `axis` の図の IR と等しい。
- I3: 対数の向きの正の値 `u`、`v`、`w`、`z` が `u/v = w/z` を満たせば、`u` と `v` の位置の差と、`w` と `z` の位置の差は等しい（倍精度の丸めを除く）。
- I4: 対数の向きに 0 以下の値があり、それが `unbounded coords` で除いた点でなければ、G08816 が一つ以上出て、図は出力されない。
- I5: 自動の目盛りは範囲の中にあり、二つ以上 9 以下である。
- I6: 目盛りの字を数として読むと、目盛りの値に等しい。
- I7: 同じ図の IR が、ネイティブと wasm で得られる。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `xmode=normal, ymode=linear` | キーの無い `axis` と同じ | I1 |
| 中身の無い `loglogaxis` | 1 から 10 の両軸。目盛りは 10⁰ と 10¹ | I2, I5 |
| 点が (1,1) だけの `semilogyaxis` | 縦軸は 0.1 から 10 | I5 |
| 縦軸が 1e-5 から 1e20 | 目盛りは五桁ごとに 6。小さい目盛りは無い | I5, I6 |
| 縦軸が 1 から 1e5 | 目盛りは一桁ごとに 6。小さい目盛りがある | I5 |
| 縦軸が 1 から 1e6 | 目盛りは二桁ごとに 4 | I5 |
| 縦軸が 2 から 30 | 目盛りは 2、5、10、20 | I5, I6 |
| 縦軸が 2.1 から 2.2 | G08816（目盛りを置けない） | I5 |
| 点 (1,0)、`unbounded coords` なし | G08816 が一つ | I4 |
| 点 (1,0)、`unbounded coords=discard` | その点だけを除く | I4 |
| `ymin=0` | G08816 が一つ | I4 |
| `semilogxaxis` の `\addplot {x}`、`domain` なし | G08816 が一つ | I4 |
| `\addplot[domain=1:100, samples=3] {x}` | 引数は 1、10、100 | I3 |
| `\node at (10,100) {A}` | (10,100) の点と同じ位置 | I3 |

## 受けいれ条件

- A1: I1 から I7 のテストが通る。
- A2: 化学の本の 17 章の 571 行めの図を `semilogyaxis` で書き直し、手で置いた目盛りと点に 0.1 mm 以内で重なる。
- A3: `samples/math/stats/08-comparison.gm` の 211 行めの図を `semilogxaxis` で書き直し、曲線と目盛りが今の図に重なることを、メンテナーが目で確かめる。

## テスト設計

- I1: 今ある golem-tikz のテストと、`axis` を持つ見本の図の IR を、変更の前と後で比べる。
- I2 から I6: golem-tikz のテストで、境界の表の入力の座標、目盛りの字、diagnostic を照合する。
  I5 と I6 は、端が 10^(i/4)（i は −40 から 40）の範囲をすべて試す。
- I7: golem-tikz の wasm32 のビルドで、同じテストを動かす。
- A2: 書き直した図は、テストのフィクスチャに置く。
- テストの名前は `root ADR 0807 I1: …` の形にする。

## トレードオフ

### この案の代償

- 0 以下の点を含む pgfplots の原稿は、そのままではエラーになる。
  `unbounded coords=discard` を一つ書けば、pgfplots と同じになる。
- 十倍の目盛りが二つ入らない範囲では、目盛りの字が pgfplots と違う。
  `10^{-1.5}` は値を読み取りにくいので、`$3\cdot 10^{-2}$` の形にする。
- 軸の中のほかの文に、対数の向きだけの制限が増える。

### 比べた案

| 案 | 採らない理由 |
| --- | --- |
| 今のまま、書き手が対数をとる | 実装が要らない。しかし、元の値が原稿に残らず、点と目盛りの両方を手で直す必要がある |
| 目盛りの字だけを対数にするキーを足す | 小さく済む。しかし、点と式の対数は書き手の計算のままで、pgfplots に無い書き方が一つ増える |
| 三つの環境だけを足す | 実装の差は小さい。しかし、`ymode=log` と書いた原稿がエラーのまま残る |
| 0 以下の点を pgfplots と同じく黙って捨てる | 原稿はそのまま通る。しかし、図から点が消えたことに気づけない |
| 対数の向きのある軸では、`\addplot` のほかの文をすべて受けない | 決まりが短い。しかし、点に名前を添えられない |
| 底を選べるようにする | 2 を底とする図も書ける。しかし、今の見本には無く、目盛りの決まりが底ごとに要る |

## 参考文献

- Christian Feuersänger, Manual for Package pgfplots, Version 1.18.3, 2026-08-26. https://mirrors.ctan.org/graphics/pgf/contrib/pgfplots/doc/pgfplots.pdf
