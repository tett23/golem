# ADR 0898: 残した結果のキーを、作る関数の引数のすべてから作る

Status: accepted-pending

## 文脈

[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) は、前のビルドの結果をメモリに残し、キーが同じ所を次のビルドで使う。
キーに漏れがあると、古い組みが黙って出る。
原稿を見ても原因が分からず、一から組み直すまで直らないので、この誤りは見つけにくい。

試作のキーは、人がコードを読んで数え上げた。
この ADR は、漏れをコンパイルと CI で見つける作りを決める。

## 用語

- **単位**: 段落、見出し、表のように、一度に組む原稿のまとまり。
- **キー**: 結果を使い回せるかを決めるために、前と比べる入力。
- **出どころ**: 文字ごとの原稿の位置。`SrcSpan` の `spanOrigins` が持つ。

## 調査した事項

試作の枝 [`poc/resident-incremental`](https://github.com/tett23/golem/tree/2a44b8cf28c7c7555981aadeca0ffc974115b68e) で、2027-01-02 に確かめた。
スクリプトと結果は、[poc-results/resident](https://github.com/tett23/golem/tree/2a44b8cf28c7c7555981aadeca0ffc974115b68e/poc-results/resident) にある。

### 番号の付けかたで、組みが変わった

試作は、単位の番号を、原稿のファイルごとに 1,048,576 ずつ離した。
番号は、常駐するプロセスだけで離れる。

回り込む図版で終わるファイルの次に、段落で始まるファイルを置くと、状態のない最初のビルドから、出力が一から組んだものと違った。
一から組むと段落は図版の脇に入り、常駐では図版の下に置かれた。
図版の脇の段落を、番号に 1 を足して探すためである（[Figures.hs](https://github.com/tett23/golem/blob/75009d766d79c597b53d122c1c820f624cc43b39/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs#L523)、[Frames.hs](https://github.com/tett23/golem/blob/75009d766d79c597b53d122c1c820f624cc43b39/modules/golem-typeset/src/Golem/Typeset/Flow/Frames.hs#L811-L818)）。
同じ段落を図版と同じファイルに書いた本では、一致した。

番号に 1 を足し引きする所を、単位の表で次の番号を引く形に替えると、どちらの本も一致した。
4 冊の 16 の状態を組んだ 96 回のビルドも、すべて一致した。

通しの番号のまま、照合だけを、ファイルとその中の順で行う案も調べた。
組んだ結果は、単位の番号を中に持つ（[Units.hs](https://github.com/tett23/golem/blob/75009d766d79c597b53d122c1c820f624cc43b39/modules/golem-typeset/src/Golem/Typeset/Flow/Units.hs#L557-L560) の `unitSiteOf`）。
そのため、段落を一つ足すと、後ろのファイルの結果が持つ番号も古くなり、照合だけを替えても使えない。

### 手書きの等しさが、値の違いを隠した

`SrcSpan` の `Eq` は手書きで、範囲だけを比べる（[Span.hs](https://github.com/tett23/golem/blob/75009d766d79c597b53d122c1c820f624cc43b39/modules/golem-syntax/src/Golem/Syntax/Span.hs#L101-L102)）。
フィルタが作った位置（`spanMade`）、出どころ、構文木の位置（`spanSourceNode`）は比べない。

フィルタが作った段落がはみ出す本で、フィルタの `.emet` の先頭にコメントを 1 行足すと、警告 G07105 が古い位置を指した。
フィルタの位置は 4 行目だが、試作では 2 行目と出た。
残した行が、前の `spanMade` を持っていたためである。

出どころだけが違って、古い `layout-map.json` が出る例は作れなかった。
`.emet` の関数で地の文を入れ替える形と、フィルタで入れ替える形を試したが、どちらも入れ替えた文字は出どころを失った。
試作は、単位の範囲の原稿の文字も比べるので、原稿を直したときの違いは、そこで見つかる。

手書きの `Eq` は、ほかに `Exclusion`、`Notation`、`PageRuns`、`ImageRef`、`SourceEdit`、`Regex`、`SetLine` にある。

### ページのキーに絞れない値

ページを描く `drawPage` は、`DrawEnv` の `deTextEntries` を読む。
これは、フォントの字形ごとの ToUnicode の文字の表で、本の全体の字から作る。
一つのページの字が使う分は、描き終わるまで決まらない。
したがって、描く前にページへ絞ることはできない。

`LoadedFonts` は、ほぼすべての欄が関数である。
関数は、値として比べられない。

## 実装すること

### 1. キーのための比較を、`Eq` と別に作る

型クラス `SameKey` を golem-syntax に足し、残した結果のキーは、これだけで比べる。
インスタンスは `Generic` から導き、すべての構築子のすべての欄を比べる。
関数の型にはインスタンスを作らないので、キーに関数が入るとコンパイルが止まる。

`SrcSpan` の `SameKey` は、七つの欄をすべて比べる。
上の手書きの `Eq` を持つ型も、キーに入るものは `Generic` から導く。
関数の欄を持つ `Exclusion` と `Notation` は、関数の代わりに、関数を作った値を欄に足して比べる。

手書きの `SameKey` は、次の一つだけを許す。
CI の検査は、手書きのインスタンスを許可の一覧と比べ、一覧に無ければ落とす。

- `LoadedFonts`: 欄 `lfGeneration` だけを比べる。

`lfGeneration` は、フォントの段が読み直すたびに増やす番号である。
フォントの段は、役割の割り当て、軸の値、ファイルのバイト列のどれかが前と違うときに読み直す。

ポインターの一致は、`SameKey` の入り口の関数 `sameKey` の中でだけ使う。
一致すれば「同じ」と答え、一致しなければ値を比べる。

### 2. 単位のキーは、組む関数のすべての引数とする

`composeUnit`、`composeBeside`、`placeFigure`、`composeTable`、`codeBlockOfUnit` は、一つの引数 `UnitInput` を受け取る。
`UnitInput` は、本で一つの `BookInput` と、単位ごとの `UnitOwn` からなる。

| 分けかた | 比べるもの | 違うとき |
| --- | --- | --- |
| `BookInput` | フォントの番号、版面（`PageGeometry`）、`style.toml` の全体、ファイルごとのスタイル、リストの印の幅の表（`bWidths`）、言語、印刷用か、並列か、画像のハッシュの表、TikZ の図の表、文献の表、題の区切りと書式、ページごとの注番号のために取る幅と、そのときの注の一覧 | すべての単位を組み直す |
| `UnitOwn` | `Unit` のすべての欄、単位の範囲の原稿の文字、引いている文献の番号と書式、図版と表とコードの番号、図版の絵（`bookDrawings`）、参照先のページ番号、回り込むフレームが削る幅（`asCuts`） | その単位を組み直す |

図版の脇の段落は、図版、脇の段落のすべて、その次の単位のキーが、どれも同じときだけ使う。

`BookInput` と `UnitOwn` は、`PdfInput`、`Book`、`FlowEnv`、`Assumed` を受け取る一つの関数で作る。
この関数は、四つの型を構築子の位置で分解し、キーに入れない欄には「組む関数が読まない」とコメントを書く。
欄が増えると、分解の数が合わずにコンパイルが止まる。
組む関数は元の四つの型を受け取らないので、書いた判断が誤っていれば、その値を読むコードを書けない。

### 3. ページは、描く段と、文字を当てる段に分ける

1. `drawPage` は、`BookView` と、そのページに絞った `PageView` だけを受け取り、ToUnicode の表を読まずに描く。文字の置き換え（`/ActualText`）が要る恐れのある所には、フォントと字形の印を残す。
2. `applyText` は、描いた結果と、印の付いた字形の分だけに絞った ToUnicode の表を受け取り、置き換えを書く。

一つめの段のキーは `BookView` と `PageView`、二つめの段のキーは、一つめの結果と、絞った表である。
圧縮したページと対応表のページは、二つめの結果から作る。

一から組むときも、同じ二段を通る。
そのため、絞るときに値を落とすと、一から組んだ紙面が崩れ、ふだんのテストで見つかる。

### 4. 番号は順序だけを表す

単位の番号を、型 `UnitId` にする。
中身は、ファイルの番号と、ファイルの中の順の組である。
`Num` と `Enum` のインスタンスを作らないので、1 を足すコードはコンパイルできない。

行の番号は整数のままとし、ファイルごとに離れた数から始める。
一つの図版の脇の行は、ファイルをまたいでも続きの番号を持つ。

隣の単位は、単位の表から `unitAfter`、`unitBefore`、`unitsBetween` で引く。
一から組むときも同じ番号を使い、常駐だけの経路を作らない。

## 置き換える決定

[root ADR 0251](0251-reuse-the-compositions-of-unchanged-units-between-fixpoint-rounds.md) と [root ADR 0256](0256-record-what-the-implementations-of-adr-0251-and-0252-decided.md) は、前の周の単位と今の単位を、`Unit` の `Eq` とリストの印の幅で比べると決めた。
この比較を、周の間でもビルドの間でも、`UnitInput` の `SameKey` に替える。
採択するときに、二つの ADR の Status に、置き換えた部分を書く。

## 実装しないこと

- **`Eq SrcSpan` を変えること。** 中間表現の比較と、範囲をキーにする多くの表が、範囲だけの等しさを使っている。
- **`BookInput` を細かく分けること。** スタイルの定義ごと、画像ごとに分ければ、組み直す単位が減る。読む定義を漏れなく知る方法と一緒に、後の ADR で決める。

## 型とデータ構造

```haskell
class SameKey a where
  sameValue :: a -> a -> Bool
  default sameValue :: (Generic a, GSameKey (Rep a)) => a -> a -> Bool

-- ポインターの一致を見てから、値を比べる。unsafe な比較はここだけに置く。
sameKey :: (SameKey a) => a -> a -> Bool

data UnitId = UnitId !DocumentIndex !Int deriving stock (Eq, Ord)

unitAfter, unitBefore :: Map UnitId Unit -> UnitId -> Maybe UnitId
unitsBetween :: Map UnitId Unit -> UnitId -> UnitId -> [Unit]

data UnitInput = UnitInput !BookInput !UnitOwn

drawPage :: BookView -> PageView -> PageDrawn
applyText :: TextEntries -> PageDrawn -> PageFinal
```

## 不変条件

- `I1`: 残した結果を使うのは、その結果を作った関数の引数のすべてが、`SameKey` で等しいときだけである。
- `I2`: 組む関数、描く関数、文字を当てる関数は、キーに無い値を読まない。
- `I3`: 単位の番号は、順序を比べることと、表を引くことにだけ使う。隣り合うかどうかの判定に使わない。
- `I4`: 行の番号を、ファイルごとにどれだけ離しても、出力は変わらない。
- `I5`: 手書きの `SameKey` は、許可の一覧にあるものだけである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 範囲が同じで、`spanMade` だけが違う単位 | 組み直す。警告は新しい位置を指す | I1 |
| 範囲と文字が同じで、出どころだけが違う単位 | 組み直す。`layout-map.json` は新しい位置を持つ | I1 |
| 回り込む図版で終わるファイルの次に、段落で始まるファイルが続く | 段落を図版の脇に置く | I3, I4 |
| 回り込む図版で終わるファイルの次に、空のファイルがあり、その次が段落で始まる | 段落を図版の脇に置く | I3, I4 |
| 図版の脇の段落がファイルの境をまたぎ、後ろのファイルの段落だけを変える | 図版と脇の段落のすべてを組み直す | I1, I3 |
| 本の最後の単位が、回り込む図版である | 次の単位はない。エラーにならない | I3 |
| ほかの章の字で、ToUnicode の表が変わる | 描いた結果を使い、字を含むページだけに文字を当て直す | I1 |
| 同じ内容のフォントを読み直す | フォントの番号が変わらず、単位を使う | I1 |
| 中身の違うフォントに替える | すべての単位を組み直す | I1 |

## 受けいれ条件

- `A1`: 試作で違いが出た二つの本（`wrap.sh` と `made.sh`）で、出力と diagnostics が、一から組んだものと同じである。
- `A2`: `golem build` の命令数は、この ADR の前の 101% 以下である。
- `A3`: 欄を一つ足すとコンパイルが止まることを、`PdfInput`、`Book`、`FlowEnv`、`Assumed`、`DrawEnv` のそれぞれで、手で一度確かめる。

使い回しの速さの条件は、[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) の A1 で確かめる。

## テスト設計

- I1 は、キーから届くすべての型について、入れ子の型の欄まで、値を一つだけ変えると `sameKey` が偽になることを確かめる。欄の列挙は `Generic` から作り、欄を足すとテストも増えるようにする。
- I1 と I2 は、[root ADR 0896](0896-reuse-the-last-build-of-a-book-in-memory.md) の、常駐と一からを比べるテストでも確かめる。
- I3 は、型で守る。`UnitId` の中身を取り出す関数は、番号を作るモジュールからだけ公開する。
- I4 は、ファイルごとの行の番号の間隔をテストの引数にして、1 と 1,048,576 で同じ本を組んで比べる。間隔 1 は、通しの番号に当たる。
- I5 は、CI のスクリプト `scripts/ci/same-key-instances.sh` で確かめる。一覧に無いインスタンスを足した fixture で、落ちることも確かめる。

## 採らなかった案

- **`Eq` でそのまま比べる**: 手書きの `Eq` が隠す違いを拾えない。上の警告の位置のように、実際に古い値が出た。
- **手書きの `Eq` が無いことを検査する**: キーから `SrcSpan` に届くので、`Eq SrcSpan` を変えなければ通らない。変えると、範囲をキーにする表が壊れる。
- **通しの番号のまま、照合だけを替える**: 組んだ結果が番号を中に持つので、後ろのファイルの結果を使えない。結果の中の番号を付け替えれば使えるが、付け替えの漏れという別の誤りを生む。
- **ToUnicode の表の全体を、ページのキーに入れる**: 本のどこかで新しい字を使うたびに、すべてのページを描き直す。
- **入力のハッシュだけをキーにする**: メモリは減る。しかし、毎回すべての値をたどってハッシュを作る。前の値を残して比べれば、変わらない値はポインターの一致ですぐに終わる。

## トレードオフ

- 組む関数と描く関数の引数を変えるので、変更が広い範囲に及ぶ。
- `SameKey` は `Eq` より多くの欄を比べるので、比べる時間が増える。増える量は測っていない。
- 「組む関数が読まない」と書く判断は、人が行う。誤った判断は、値を読むコードを書こうとしたときに見つかる。
- 単位の番号が整数一つから組になり、表を引く時間が少し増える。

## 参考文献

- [root ADR 0034: unsafePerformIO を減らし、残すものを検査で固定する](0034-fewer-unsafe-perform-io.md)
- [root ADR 0256: ADR 0251 と 0252 の実装が決めたことを記録する](0256-record-what-the-implementations-of-adr-0251-and-0252-decided.md)
- [root ADR 0896: 前のビルドから変わらない所を使い回して、本の全体を組む](0896-reuse-the-last-build-of-a-book-in-memory.md)
- [試作の調査の記録（2027-01-02）](../research/2027-01-02-resident-incremental-build-trials.md)
