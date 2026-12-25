# ADR 0812: CFF のサブルーチンを番号で直に引く

Status: accepted-pending

## 文脈

CFF のフォントを PDF に埋め込むとき、golem は、使うグリフの輪郭のプログラム（CharString）を一つずつ読む。
CharString は、共通の部分をサブルーチンとして呼び出す。
呼び出しの番号は、サブルーチンの総数で決まる値（bias）を足して、一覧の中の位置に直す。

golem は、この総数を呼び出しのたびに数え直している。
一覧がリストなので、数えるにも、目当ての項目まで進むにも、先頭からたどる必要がある。
そのため、サブルーチンの多い日本語のフォントでは、埋め込みに時間がかかる。

## 調査した事項

コミット `d173c9b29` のコードを読み、サブルーチンの引きかただけを変えた試作と比べた。
試作はマージしない。

### 数え直しの場所

数え直しは、[`run` の `call`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-font/src/Golem/Font/CidKeyed.hs#L433) にある。
この行は、`atMaybe subrs (fromInteger (numerator i) + bias (length subrs))` で項目を引く。
`length` は一覧の全体を、`atMaybe` は `drop` で目当ての項目までをたどる。

`run` を使う公開の関数は、`seacComponents`、`cidKeyedCff`、`cffGlyphTop` の三つである。
`seacComponents` は、CFF のフォントを埋め込むたびに、使うグリフのすべてを読む。
CID キーのフォントも、ここでは読む。

同じ表を別に読む [`Golem.Font.Cff`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/modules/golem-font/src/Golem/Font/Cff.hs) の検査には、この問題はない。
こちらは、項目の数を持つ INDEX から、オフセットで直に引く。

### サブルーチンの数

日本語のフォントでは、漢字の Font DICT が 2 万を超えるサブルーチンを持つ。

| フォント | グリフ | 共通のサブルーチン | Font DICT ごとのサブルーチンの最大 |
| --- | ---: | ---: | ---: |
| NotoSerifJP-Regular（『蟹工船』の見本） | 17,923 | 1,599 | 21,626 |
| HaranoAjiMincho-Regular（テスト） | 23,060 | 1,600 | 21,626 |
| SourceSansPro-Regular（テスト） | 1,942 | 611 | 611 |

### 試作の効果

試作は、サブルーチンの一覧を、数と配列の組に変えた。
起点は `9654ef2c1` で、`CidKeyed.hs` の内容は `d173c9b29` と同じである。
マシンは Apple M1 Max で、ビルドは `-N1` で動かした。

最初に、NotoSerifJP-Regular の `seacComponents` だけを、0 番から 17,000 番まで 17 番おきの 1,001 グリフで動かした。
CPU の命令数は 64.6 億から 4.4 億に減り、CPU 時間は約 1,000 ミリ秒から 38 ミリ秒に減った。

次に、本の全体を、印刷用の PDF だけを出力して組んだ。
『蟹工船』は三回の中央値、マニュアルは一回の値である。

| 本 | 指標 | 変更の前 | 試作 |
| --- | --- | ---: | ---: |
| 『蟹工船』 | 命令数の全体（十億） | 39.4 | 30.2 |
| 『蟹工船』 | CPU 時間の全体（秒） | 5.2 | 3.5 |
| 『蟹工船』 | 埋め込みの CPU 時間（秒） | 2.1 | 0.4 |
| マニュアル | 命令数の全体（十億） | 238.1 | 230.7 |
| マニュアル | CPU 時間の全体（秒） | 31.1 | 29.3 |
| マニュアル | 埋め込みの CPU 時間（秒） | 2.2 | 0.4 |

出力は変わらなかった。
『蟹工船』と数理論理学の見本の印刷用と画面用の PDF、マニュアルの印刷用の PDF を `cmp` で比べ、どれもバイト列が一致した。
さらに、SourceSansPro、SourceSerif4、STIX2Math、HaranoAjiMincho の四つのフォントで三つの公開の関数を動かし、結果が一致することを確かめた。

## 実装すること

`Golem.Font.CidKeyed` は、サブルーチンの一覧を、数と、番号で直に引ける配列の組で持つ。
数は、フォントの表を読んだときに一度だけ求める。
サブルーチンの呼び出しは、この数から bias を求め、配列から項目を引く。

公開の関数の型と結果、diagnostic、PDF のバイト列は変えない。

## 型とデータ構造

`Golem.Font.CidKeyed` の中だけで使う型を足す。

```haskell
-- | サブルーチンの数と、0 から始まる番号で引く配列。
data Subrs = Subrs !Int !(Array Int ByteString)

data Font = Font
  { fCharStrings :: ![ByteString],
    fGlobals :: !Subrs,
    fLocals :: !(Int -> Subrs),
    fGlyphOfSid :: !(Maybe (Int -> Maybe Int))
  }
```

`Array` は、golem-font がすでに依存している `array` の `Data.Array` のものを使う。
`Parts` の `pPrivate` が持つ一覧は、書きだしで先頭から順に使うので、リストのままにする。

## アルゴリズム

`readParts` は、共通のサブルーチンと、Font DICT ごとのサブルーチンを、それぞれ一度だけ `Subrs` に直す。
Font DICT ごとの `Subrs` は、表を読んだときの値として一つずつ持ち、グリフごとに作り直さない。
使わない Font DICT の分は、遅延評価のため作られない。

オペランドが整数 `v`、サブルーチンの数が `n` の呼び出しは、`v` を `Int` に直した値 `i` から、`k = i + bias n` を求める。
`Int` に入らない `v` は、今のコードと同じく `fromInteger` で折り返す。
`0 <= k < n` なら `k` 番目を引き、ほかの場合は、今と同じく、そのグリフを読めないものとして扱う。

読めないグリフの結果は、公開の関数ごとに今のまま変えない。
`seacComponents` は部品を返さず、`cffGlyphTop` は `Nothing` を返す。
`cidKeyedCff` は、そのグリフの CharString を元のまま書く。

Font DICT が決まらないグリフと、Private DICT やサブルーチンのない Font DICT には、数が 0 の `Subrs` を使う。
bias の決めかた、呼び出しの深さの上限の 10、一つのグリフで実行する演算子とオペランドの数の上限の 100,000 は変えない。

## 案の比較

総数だけを先に求め、一覧をリストのままにする案は採らない。
数え直しはなくなるが、目当ての項目まで `drop` で進む費用が残るからである。

`Data.Map` や `Data.IntMap` で引く案も採らない。
番号は 0 から隙間なく並ぶので、配列で足りる。

`Golem.Font.Cff` の INDEX の型を共有する案は、この ADR では採らない。
二つの読みかたは、壊れた表の扱いが違うので、まとめると結果が変わるおそれがある。

## 実装しないこと

グリフの番号から CharString を引く処理は変えない。
この処理もリストをたどるが、一つのグリフにつき一度だけである。

`cffGlyphTop` が、呼ばれるたびに表の全体を読み直すことも変えない。

同じフォントの表を、`seacComponents` と `cidKeyedCff` が別々に読むことも変えない。
埋め込みの並行化とキャッシュも行わない。

## 不変条件

- I1: どの CFF の表とグリフの集合でも、`seacComponents`、`cidKeyedCff`、`cffGlyphTop` の結果は、変更の前と等しい。
- I2: サブルーチンの数が `n`、オペランドを `Int` に直した値が `i` の呼び出しは、`0 <= i + bias n < n` のとき、かつそのときに限り、`i + bias n` 番目のサブルーチンを読む。
- I3: 一つの表の読み込みで、一つのサブルーチンの一覧を数える回数は、グリフと呼び出しの数によらず、多くても一度である。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| サブルーチンのないフォントでの呼び出し | 読めないグリフ | I1, I2 |
| サブルーチンが一つで、`i = -107` | 0 番目を読む | I2 |
| `n = 1239` と `n = 1240` の、最初と最後の番号 | bias が 107 と 1131 で、最初と最後を読む | I2 |
| `n = 33899` と `n = 33900` の、最初と最後の番号 | bias が 1131 と 32768 で、最初と最後を読む | I2 |
| 最初の一つ前と、最後の一つ後の番号 | 読めないグリフ | I1, I2 |
| `n = 1` で、演算で作ったオペランド 2^64 - 107 | `Int` に折り返して 0 番目を読む | I1, I2 |
| Font DICT が決まらないグリフと、Private DICT のない Font DICT のグリフでの呼び出し | 読めないグリフ | I1, I2 |
| Font DICT によってサブルーチンの数が違うフォント | グリフの Font DICT の数で bias を求める | I1, I2 |

## 受けいれ条件

- A1: 変更の前と後のバイナリで、下の「PDF が変わらないことの確かめ」の本を組み、どの PDF もバイト列が一致する。
- A2: NotoSerifJP-Regular の `seacComponents` を 0 番から 17,000 番まで 17 番おきのグリフで動かし、CPU の命令数が変更の前の 10 分の 1 以下になる。
- A3: 印刷用の『蟹工船』の PDF を `-N1` で組む CPU の命令数が、変更の前より 15% 以上減る。

## テスト設計

テストは golem-font の `CffSpec.hs` に書く。
`root ADR 0812 I2: subroutine numbers at the edges` は、サブルーチンの数を表の境界に変えた小さい CFF を作り、`cffGlyphTop` の返す高さで、どのサブルーチンを読んだかを確かめる。
サブルーチンごとに高さの違う輪郭を描かせるので、引いた番号が一つずれても失敗する。

16 ビットに入らない番号（-32769 と 32768）と 2^64 - 107 は、`sub`、`add`、`dup` の演算で作る。

`root ADR 0812 I1, I2: calls by the Font DICT of a glyph` は、Font DICT が八つある SourceHanSans のサブセットを使う。
この八つのサブルーチンの数は 114、0、11,937、180、250、13、0、156 で、bias は 107 と 1131 の両方になる。
Font DICT ごとに数グリフを選び、`cffGlyphTop` の高さを、`glyphOutline` で読んだ輪郭の高さと比べる。
全グリフを比べないのは、`cffGlyphTop` が一回ごとに表の全体を読み直すからである。
Font DICT の決まらないグリフと Private DICT のない Font DICT は、小さい CID キーの CFF を作って確かめる。

`seacComponents` と `cidKeyedCff` の結果は、`CffSpec.hs` にある [golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) と [golem-pdf ADR 0020](../golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md) のテストが、変更の後も同じ期待値で確かめる。

`root ADR 0812 I3: many calls into a large index` は、65,535 個のサブルーチンを持つ CFF を作る。
上限に近い数の呼び出しをするグリフの番号を並べて、`seacComponents` に一度に渡す。
表を読むのは一度だけなので、測る時間のほとんどは呼び出しの費用になる。
時間の上限は、CONTRIBUTING の決まりに従い、tasty の `mkTimeout` の 30 秒にする。
並べる番号の数は、変更の前のコードが 30 秒を超え、後のコードが CPU 時間で 10 秒以内に終わるように決める。
このテストは、実装の前に失敗することを確かめる。
ほかのテストは今の振る舞いを固定するものなので、実装の前から通る。

### PDF が変わらないことの確かめ

自動の確かめは、CI の今の検査を使う。
CI は、[`determinism-hashes.sh`](https://github.com/tett23/golem/blob/d173c9b29771e1ffa4852a3e08dd373e671ab964/scripts/ci/determinism-hashes.sh) で、出力のハッシュをコミット済みの `scripts/determinism/hashes.txt` と比べる。
この変更では `hashes.txt` を直さない。
したがって、`hashes.txt` に載る PDF が一バイトでも変われば CI が落ちる。
マニュアルと次の見本の本は `hashes.txt` の対象の外なので、手で確かめる。

手の確かめ（A1）は、変更の前と後のリリースビルドで行う。
次の本を、印刷用と画面用の両方で組み、`cmp` で PDF を比べる。

- 『蟹工船』: CID キーの日本語のフォント
- 数理論理学の見本（`samples/math/logic`）: 名前キーの欧文と数式のフォント
- マニュアル: 複数のフォントとウェイト

二つのバイナリは、起点のコミットの版の表示を同じにして作る。

### 命令数の確かめ

A2 は、二つの版の `CidKeyed.hs` をそれぞれリンクした小さいプログラムで測る。
このプログラムは、フォントの `CFF ` の表を取り出し、A2 のグリフの番号で `seacComponents` を一度呼ぶ。
同じプログラムで、上の四つのフォントの三つの関数の結果が、変更の前と後で一致することも確かめる（I1）。

A3 は、A1 の二つのバイナリで `golem build --target pdf +RTS -N1 -RTS` を動かして測る。
どちらも macOS の `/usr/bin/time -l` の `instructions retired` を読み、交互に三回ずつ動かした中央値を比べる。

A1 から A3 の結果は、`docs/benchmarks/` に、コミットとマシンとともに記録する。

## トレードオフ

サブルーチンの多いフォントの埋め込みが速くなる。
その代わり、使う Font DICT ごとに、項目の数に比例する配列を一つ作る。
リストも読み込みのときに作られるので、読む間のメモリは、項目ごとに一語ほど増える。

サブルーチンが少ないフォントでは、効果は小さい。

## 参考文献

- Adobe Technical Note #5176, The Compact Font Format Specification（INDEX と Subrs）
- Adobe Technical Note #5177, The Type 2 Charstring Format（サブルーチンの番号の bias）
- [golem-pdf ADR 0019](../golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md)
- [golem-pdf ADR 0020](../golem-pdf/adr/0020-report-a-missing-seac-component-once-as-g08115.md)
- [root ADR 0420](0420-validate-the-seac-components-of-embedded-cff.md)
