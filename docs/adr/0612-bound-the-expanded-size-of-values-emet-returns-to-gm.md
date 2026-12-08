# ADR 0612: Emet の関数が `.gm` に返す値の延べの大きさを、返す時点で手数の上限と比べる

Status: accepted-pending

## 文脈

Emet の関数の評価は、手数の上限で止まる。
手数は、簡約を一つずつ数えるほかに、組み込みの関数と `++` が作る値の長さを、作る前に数える（[root ADR 0223](0223-emet-sizes-before-building-values.md)）。
この仕組みは、関数が作った値の大きさを、作るのに使った手数で抑えることを狙っている。

しかし、値を共有すると、この抑えが外れる。
同じ値を指す要素をリストに百万並べると、手数はリストのセルの数だけ増えるが、要素の中身の大きさは数えない。
値が `.gm` に返ると、ホストは共有をほどいた形で値を読み、意味論 IR を作り、組版する。
そのため、ホストの仕事は、関数が使った手数でなく、共有をほどいた大きさに比例する。

0223 は、この経路を対象の外に置き、docs/roadmap.md の「未決事項」に「Emet が `.gm` に返す共有された値の大きさ」として足した（0223 の「実装しないこと」）。
その項目は、返す時点で延べの大きさを数えるか、数えるなら値を返す経路（コマンド、式、フィルタ）ごとにどう数えるかが決まっていないと書き、再現は試していないと書いている。
この ADR は、その項目を解く。
再現を試し、数え方、上限、diagnostic、検査の順序を決める。

### 用語

**延べの大きさ**は、Emet の値を、共有をほどいた木として数えた大きさである。
定義は「実装すること」の「延べの大きさ」に置く。
**呼び出しの上限**は、`.gm` からの一つの呼び出しに渡した手数の上限である。
コマンドと式の関数では 100,000,000 手（`stepLimit`）、フィルタでは `1 億 + 10000 × .gm のバイト数`（`filterFuel`）、Golem に同梱した Emet の組み込み命令の中から呼ぶときは残りの手数である。
[root ADR 0610](0610-emet-book-filters-over-the-whole-document.md) を採択したときの本のフィルタ（`pub book`）では、0610 の「手数と上限」の `1 億 + 10000 × 章の並びのファイルのバイト数の和` である。

## 調査した事項

### 手数が共有された値の中身を数えないこと

コードは、ローカルの main のコミット `d1c48f0b6469225ad47fc21ae5baec72c272a783` で読んだ。
このコミットは、この ADR を書いた時点で origin に push していない。
下のリンクは、push した後に開ける。

- `++` の大きさは、文字列では二つの字数の和、リストでは二つのリストの長さの和である（[Eval.hs の 653–658 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L653-L658)）。リストの要素の中身は数えない。
- `List.concat` の大きさは、要素のリストの長さの和である（[Prim.hs の 65–71 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Prim.hs#L65-L71)）。これも要素の中身を数えない。
- 関数が返す値（`Result`）は、文字列などの原子の値、文字、構成子の値、リスト、組の木である（[Eval.hs の 64–72 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Eval.hs#L64-L72)）。

### 値が `.gm` に返る経路

値が `.gm` に返る経路は、golem-emet の `Golem.Emet.Gm` に五つある。
どの経路も、評価を終えた値をそのまま読み戻し、大きさを比べずに検査に渡す。

| 経路 | 読み戻しと検査 | 位置 |
| --- | --- | --- |
| インラインのコマンド | `decodeInlines` の後に `validateInlines`。誤りは E06104 | [Gm.hs の 118–132 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L118-L132) |
| ブロックコマンドと図を返すブロックコマンド | `decodeBlocks` か `decodeDrawing` の後に検査。誤りは E06104 | [Gm.hs の 134–163 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L134-L163) |
| 区切りの定義 | `decodeBlocks` の後に検査。誤りは E06104 | [Gm.hs の 166–176 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L166-L176) |
| 式の関数（`pub fn`） | `fromResult` で `.gm` の値に写す。写せなければ E06101 | [Gm.hs の 187–207 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L187-L207) |
| フィルタ | `decodeFilterBlocks` の後に `validateDocument`。誤りは E06104 | [Gm.hs の 282–304 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L282-L304) |

区切りの定義は、原稿の評価でなく、文書を組み立てる `assembleResults` が、`style.toml` の区切りスタイルの `command` の値から呼ぶ（[Evaluate.hs の 655–658 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-evaluate/src/Golem/Evaluate.hs#L655-L658)）。
関数が見つからないときの G03006 は、その `command` の値の位置に出る（同じファイルの 661 行）。

草案の [root ADR 0610](0610-emet-book-filters-over-the-whole-document.md) は、本のフィルタ（`pub book`）を足し、`assembleResults` が S1 の前に呼ぶ。
0610 を採択すれば、本のフィルタは、Emet の値を意味論 IR に返す六つめの経路になる。

フィルタの上限は `filterFuel` が求める（[Gm.hs の 267–268 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-emet/src/Golem/Emet/Gm.hs#L267-L268)）。
式の関数が返した文字列の配列は、`.gm` の `join` が手数なしに一つの文字列につなぐ（[Expr.hs の 549–551 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/Expr.hs#L549-L551)）。

### 再現

インストール済みの `~/.local/bin/golem`（`golem --version` は `golem 0.1.0-rc4`、arm64 の macOS）で、`$TMPDIR` に作った小さなプロジェクトを組んだ。
この実行ファイルがどのコミットから作られたかは確かめていない。
どの計測も一度ずつで、ほかの仕事と並んで走った。
時間は `golem build --target <ターゲット> +RTS -s -RTS` の `Total time` の経過時間、メモリは同じ出力の `maximum residency` と `total memory in use` である。
120 秒で終わらない実行は、`perl -e 'alarm 120; exec @ARGV'` で止めた。

まず、入れ子で共有を倍にする関数を、インラインのコマンドとして呼んだ。

```text
pub inline big :: Int -> Int -> Inlines
big n k = [nest k (Inline.Text "a")]

nest :: Int -> Inline.Inline -> Inline.Inline
nest k t
  | k <= 0 = t
  | otherwise = nest (k - 1) (Inline.Lang "ja" [t, t])
```

返す値は 2^k 個の `"a"` を持つ。
評価の手数は、0223 の数え方から見積もると k に比例し、k = 20 でも数百手である。

| `.gm` | 結果 | 時間 | `maximum residency`、`total memory in use` | 出力（text） |
| --- | --- | --- | --- | --- |
| `[fn.big 1 16]` | 成功 | 5.6 秒 | 199 KB、682 MiB | 65,549 バイト |
| `[fn.big 1 20]` | 成功 | 107.8 秒 | 295 MB、1,363 MiB | 1,048,589 バイト |
| `[fn.big 1 22]` | 120 秒で止めた | 不明 | 不明 | 無し |

次に、同じ段落を共有して並べるブロックコマンドと、毎回作り直すブロックコマンドを比べた。

```text
pub block big :: Int -> Int -> Blocks
big n k = List.map (pick (Block.Paragraph Nothing (Inline.text (dbl k "a")))) (List.range 1 n)

pick :: Block.Block -> Int -> Block.Block
pick b i = b

dbl :: Int -> String -> String
dbl k s
  | k <= 0 = s
  | otherwise = dbl (k - 1) (s ++ s)
```

作り直す版は、`pick` の代わりに、要素ごとに `Block.Paragraph Nothing (Inline.text (dbl k "a"))` を作る `fresh k i` を使う。

| `.gm`（text） | 版 | 結果 | 時間 | 出力 |
| --- | --- | --- | --- | --- |
| `@fn.big 8 23` | 作り直す | `fn/blk.emet:10:17: error[E04100]: 関数の評価の手数が上限（100000000 手）を超えました: dbl（fn/blk.emet:7）` | 2.6 秒 | 無し |
| `@fn.big 8 23` | 共有 | 成功 | 5.1 秒 | 67,108,891 バイト |
| `@fn.big 1000 10` | 共有 | 成功 | 1.1 秒 | 1,026,011 バイト |
| `@fn.big 10000 10` | 共有 | 成功 | 11.7 秒 | 10,260,011 バイト |
| `@fn.big 100000 10` | 共有 | 120 秒で止めた | 不明 | 無し |

同じ文書を、作り直せば E04100 で止まり、共有すれば上限の手前で返せる。
PDF では、同じ共有の版の `@fn.big 100 10`（102,400 字）が 26.6 秒、1,514 MiB、`@fn.big 200 10`（204,800 字）が 31.6 秒、1,818 MiB だった。
組版の文字のフォントには Noto Serif JP を使い、`"a"` の代わりに `"あ"` を並べた。

式とフィルタでも、同じ形で手数より大きな値を返せた。

- 式：`pub fn rep :: Int -> Int -> List String` が同じ 1,024 字の文字列を n 個並べ、`.gm` の `[= join(fn.rep(10000, 10), "")]` が 10,240,013 バイトの text を出した（2.0 秒）。
- フィルタ：`dup bs = List.concat (List.map (pick bs) (List.range 1 10000))` が、見出しと 1,024 字の段落の文書を 10,000 回並べ、10,419,999 バイトの text を出した（2.9 秒）。

### 隣り合う文字列のノードをつなぐ処理の二乗

インラインのコマンドで同じ 1,024 字の文字列のノードを n 個並べると、メモリが n の二乗の程度で増えた。
この増え方は、共有によらなかった。

| `.gm`（text） | 版 | 時間 | `maximum residency` |
| --- | --- | --- | --- |
| n = 1,000 | 共有 | 1.7 秒 | 405,520,632 バイト |
| n = 3,000 | 共有 | 7.1 秒 | 3,539,053,288 バイト |
| n = 3,000 | 作り直す | 8.9 秒 | 3,542,249,400 バイト |
| n = 3,000 | 共有、html | 23.1 秒 | 3,539,057,368 バイト |
| n = 3,000 | 共有、各ノードを `Inline.ruby "x"` で包む | 1.6 秒 | 256,792 バイト |
| n = 10,000 | 共有 | 73.6 秒 | 51,207,893,704 バイト |

各ノードをルビで包んで文字列のノードを隣り合わせなくすると、増え方が消えた。
golem-eval の `mergeText` は、隣り合う文字列のノードを左から一つずつ `<>` でつなぐ（[Inline.hs の 422–428 行](https://github.com/tett23/golem/blob/d1c48f0b6469225ad47fc21ae5baec72c272a783/modules/golem-eval/src/Golem/Eval/File/Inline.hs#L422-L428)）。
これが原因だと推測するが、プロファイルで確かめていない。
作り直す版の n = 3,000 は、手数の見積もりが約 600 万で上限の中にあり、実際に E04100 にならなかったので、延べの大きさを数えても、この二乗は防げない。

## 実装すること

### 延べの大きさ

Emet の値 v の延べの大きさ spread(v) を、次のとおりに定める。

- 文字列：1 + 字数。字数は 0223 の長さと同じく `Data.Text` の `length` で数える。
- 文字列のほかの原子の値（数、真偽値、記号など）と文字：1。
- リストと組：1 + 要素の延べの大きさの和。
- 構成子の値：1 + 欄の延べの大きさの和。意味論 IR のノード（`Inline.Inline`、`Block.Block` など）もこれに当たる。

どの値も 1 以上なので、木を走査して和が上限を超えたところで止めれば、走査はおよそ上限の数のノードで終わる。
和は任意精度の整数（`Integer`）で求め、折り返さない。

### 比べる時点と上限

値を返す経路のすべて（「値が `.gm` に返る経路」の五つと、0610 を採択したときの本のフィルタ）で、評価が値を返したら、読み戻しの前に spread(v) を呼び出しの上限 L と比べる。
spread(v) ≤ L なら、今と同じく読み戻して検査する。
spread(v) > L なら、値を読み戻さず、その呼び出しを新しいエラー E04103 とし、その呼び出しは何も出力しない。

比べる相手は、残りの手数ではなく L そのものとする。
延べの大きさは、評価に使った手数に足さず、`evalCallCounted` などが返す手数も今のままにする。

比べ方は、和が L を超えた時点で走査を止める関数（たとえば `withinSpread :: Integer -> Result -> Bool`）で行う。
名前と置き場所は実装に任せるが、どの経路も同じ一つの関数を使う。

### 検査の順序

一つの呼び出しについて、検査は次の順に行う。

1. 評価の誤り（E04100、E04101、E04102 など）。評価が値を返さないので、延べの大きさは比べない。
2. 延べの大きさ（E04103）。超えたら、3 を行わない。
3. 読み戻しと検査（E06101、E06104、図版の拒否など）。

2 を 3 より前に置くのは、読み戻しと検査が延べの大きさに比例して働くためである。
E04103 は、その呼び出しの出力だけを捨て、ファイルのほかの呼び出しとほかのファイルの評価を続ける。
一度のビルドで、上限を超えた呼び出しのすべてに E04103 が出る。

### 新しい diagnostic E04103

| 項目 | 値 |
| --- | --- |
| コード | E04103（`git grep -n E04103` は、この ADR を書いた時点で何も返さなかった） |
| 重大度 | エラー |
| メッセージ | `関数が返した値の延べの大きさが上限（<上限>）を超えました: <関数の名前>（<.emet のパス>:<行>）` |
| 主の位置 | 値を返した関数の宣言の `.emet` の範囲 |
| 副の位置 | 呼び出しの元を一つ。原稿の中の呼び出しでは呼び出しの原稿の位置、フィルタでは `manifest.toml` の `[[filters]]` の項目の `filter` の値の位置、区切りの定義では `style.toml` の区切りスタイルの `command` の値の位置（G03006 と同じ位置）、0610 の本のフィルタでは `[[book-filters]]` の項目の `filter` の値の位置 |

主の位置と副の位置は、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md) が E04100 に決めた「位置を持つ段が無いときは実行中の関数の宣言」と「副の位置に呼び出しの元」に合わせる。
評価を終えた後なので、位置を持つ段は無い。
0610 の本のフィルタで E04103 が出たときは、0610 の「本のフィルタが失敗したとき」の扱い（その後の本のフィルタを当てず、S0 の結果で S1 を続ける）に従う。

E04100 を使い回さないのは、原因が違うためである。
E04100 は評価の手数が上限を超えたことを、E04103 は評価を終えた値の延べの大きさが上限を超えたことを表す。
直し方も違い、E04103 では、同じ値を並べる代わりに、`.gm` の側で繰り返すか、値の作り方を変える。

[root ADR 0547](0547-split-audited-diagnostics-by-cause-before-v1.md)（accepted-pending）は、v1 の前に、段階ごとにコードの番号を割り当て直す。
E04103 の番号は、この ADR と 0547 のどちらかを実装するときに、0547 の割り当てと突き合わせて決め直す。

### ドキュメント

- docs/golem-emet/specifications.md の「評価」に、延べの大きさの定義、比べる時点、上限、検査の順序を書き、この ADR にリンクする。
- docs/specifications.md の Emet の節の手数の上限の項に、「`.gm` に返す値の延べの大きさも呼び出しの上限と比べる」と一文で足す。
- docs/diagnostics.md に E04103 の節を足し、`scripts/gen-embedded.sh` で `Golem.Evaluate.Explain.Embedded` を作り直す。
- docs/roadmap.md の「未決事項」から「Emet が `.gm` に返す共有された値の大きさ」を消す（`roadmap` スキルの手順）。

### ステータスの記録

採択したら、[root ADR 0223](0223-emet-sizes-before-building-values.md) のステータスの配列に、次の要素を足す。
0223 は、共有された値を `.gm` に返すときの大きさを対象の外に置いただけで、この ADR はその決定を変えずに、残した経路を扱う。
そのため、補足（`supplement`）とする。

```text
{"part":"実装しないこと の .gm に返した値の延べの大きさ","by":["docs/adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md"],"kind":"supplement"}
```

## 実装しないこと

- 隣り合う文字列のノードをつなぐ処理の二乗（「調査した事項」）を直すこと。延べの大きさとは別の原因で、共有の無い値でも起きるので、この ADR では決めず、別の項目とする。
- Golem に同梱した Emet の組み込み命令（[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)）の戻り値を比べること。原稿の書き手はそのソースを変えられず、共有を作る関数を足せない。利用者が組み込み命令を上書きした関数（[root ADR 0471](0471-override-built-in-commands-except-mechanisms-and-frames.md)）は、利用者の関数としてインラインのコマンドかブロックコマンドの経路で呼ばれ、同梱の入口を通らない（[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) の「上書きの可否と名前を探す順」、[root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md) の I6）。そのため、上書きした関数にはこの ADR の規則が当たる。この ADR の規則は、利用者の `.emet` の関数が `.gm` に返す値にだけ当てる（「メンテナーが決めること」の 3）。
- 本の全体で延べの大きさの予算を一つ持つこと（「トレードオフ」）。
- `.gm` の `@set` で受けた値を、原稿の中で何度も使うことを数えること。使うたびに原稿に書くので、出力は原稿の大きさに比例する。
- 手数の上限の値と、手数の数え方を変えること。
- `golem repl emet` の値の表示。値は `.gm` に返らない。

## 不変条件

一つの呼び出しが返した値を v、その呼び出しの上限を L と書く。

- I1：spread(v) は、v を共有して作っても、共有せずに作っても同じ値になる。
- I2：spread(v) ≤ L なら、その呼び出しの出力、diagnostic、手数は、この ADR の前と同じである。
- I3：spread(v) > L なら、その呼び出しは E04103 を一つだけ出し、何も出力せず、E06101 と E06104 を出さない。
- I4：比べる処理の時間と割り当ては、spread(v) によらず、L と、走査が最後に読んだ文字列の長さに比例する量で抑えられる。
- I5：比べる処理は `Integer` で行い、spread(v) が 2^63、2^64、2^100 でも判定が変わらない。
- I6：評価が E04100、E04101、E04102 で止まった呼び出しは、E04103 を出さない。
- I7：E04103 の主の位置は値を返した関数の宣言の `.emet` の範囲で、副の位置に呼び出しの元を一つ持つ。同じ入力からは、同じ順序で同じ E04103 が出る。
- I8：E04103 は、同じファイルのほかの呼び出しの出力と diagnostic を変えない。
- I9：五つの経路（インラインのコマンド、ブロックコマンド、区切りの定義、式の関数、フィルタ）のどれでも、I2 と I3 が成り立つ。0610 を採択したときは、本のフィルタでも成り立つ。

境界の入力：

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空のリストを返すコマンド（spread = 1） | 今と同じ | I2 |
| 一つの `"a"` を返すコマンド | 今と同じ | I2 |
| spread(v) = L になる値（コマンドは小さな L、ほかの経路は本物の L） | 成功 | I2 |
| spread(v) = L + 1 になる値 | E04103 が一つ | I3 |
| 同じ文字列を共有した値と、作り直した同じ値 | spread が等しい | I1 |
| `nest 70`（spread は 2^70 を超える） | E04103、割り当て 64 MiB 以下 | I3, I4, I5 |
| 評価が E04100 で止まる関数 | E04100 だけ | I6 |
| E04103 の呼び出しと、正しい呼び出しを並べたファイル | E04103 が一つ、正しい呼び出しの出力は今と同じ | I8 |
| 同じ入力を二度組む | 同じ diagnostic の並び | I7 |
| 入力の文書をそのまま返すフィルタ | 今と同じ | I2, I9 |
| 入力の文書を共有して 2^40 回並べるフィルタ | E04103 が `filter` の値の位置を副の位置に持つ | I3, I7, I9 |
| 同じ 1,024 字の文字列を百万並べた配列を返す `pub fn` | E04103、`join` を呼ばない | I3, I9 |

## 受けいれ条件

- A1：「テスト設計」の自動テストがすべて通る。
- A2：「調査した事項」の二つの関数で延べの大きさが L を超える呼び出し、`[fn.big 1 30]`（2^30 個の `"a"` を持つ）と、共有の版の `@fn.big 200000 10`（2 億字を超える）が、E04103 で 10 秒以内に終わる。
- A3：`@fn.big 8 23` の共有の版（延べの大きさは見積もりで約 6,700 万）は、今と同じく成功する。
- A4：docs/golem-emet/specifications.md、docs/specifications.md、docs/diagnostics.md、docs/roadmap.md が、「ドキュメント」のとおりに変わっている。

## テスト設計

テストを先に書き、今の実装で失敗することを確かめてから実装する。
テストの名前は `root ADR 0612 I<n>: …` とする。
golem-emet-test は [root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md) の見張りの下で一つずつ走る。
割り当ては、0223 と同じく `System.Mem` の `setAllocationCounter` と `getAllocationCounter` で測り、64 MiB 以下を断言する。

### golem-emet

- `root ADR 0612 I1: …`：hedgehog の性質のテストで、小さな値の木を作り、同じ部分木を共有した木と、部分木を作り直した木の spread が等しいこと。
- `root ADR 0612 I1, I5: …`：spread の関数を、定義の四つの場合について小さな値で数え尽くし、手で数えた値と比べる。
- `root ADR 0612 I2, I3, I9: …`：経路ごとに、spread(v) = L のときに今と同じ出力、L + 1 のときに E04103 が一つで出力が無いこと。テストのための引数は足さない（[root ADR 0495](0495-no-src-code-only-for-tests.md)）。
  - インラインのコマンドとブロックコマンドは、製品の経路が上限を受け取る `ifCallMetered` と `bfCallMetered` に小さな L を渡して確かめる。
  - 区切りの定義と式の関数は、`stepLimit` で固定した本物の L = 100,000,000 で確かめる。式の関数では、同じ 10,000 字の文字列を共有して 9,999 個並べたリストの spread が 1 + 9,999 × 10,001 = 100,000,000 で、空の文字列を一つ足すと L + 1 になる。作る手数は数万で済む。区切りの定義では、共有した段落を並べ、同じ考え方で spread を L と L + 1 に合わせる。
  - フィルタは、テストの `.gm` のバイト数から `filterFuel` で求めた本物の L で、同じ形の値を組んで確かめる。0610 を採択したときの本のフィルタも、0610 の上限で同じく確かめる。
- `root ADR 0612 I3, I4, I5: …`：`nest 70` を返すインラインのコマンドが E04103 になり、割り当てが 64 MiB 以下であること。今の実装は時間切れになる。
- `root ADR 0612 I6: …`：止まらない末尾再帰の関数が E04100 だけを出すこと。
- `root ADR 0612 I7: …`：E04103 の主の位置が関数の宣言、副の位置が呼び出しの元であること。フィルタでは `filter` の値の位置、区切りの定義では `style.toml` の `command` の値の位置であること。二度呼んで同じ diagnostic になること。

### golem-driver

- `root ADR 0612 I8: …`：E04103 になる呼び出しと正しい呼び出しを一つずつ持つ章を組み、E04103 が一つ出て、正しい呼び出しの出力が E04103 の無い章と同じであること。

### 自動テストにしない確かめ方

- A2 と A3：実装の後に、「調査した事項」の三つの `.emet` を `$TMPDIR` で組み、結果と時間をプルリクエストに書く。

## トレードオフ

比べる相手を残りの手数でなく L にしたので、評価に手数を L の近くまで使い、さらに延べの大きさが L に近い値を返す呼び出しは通る。
その呼び出しでは、Emet の仕事とホストの仕事が、それぞれ L に比例する量まで達する。
残りの手数と比べれば合わせて L に抑えられるが、共有の無い値は、作るときに数えた大きさをもう一度数えることになる。
たとえば、上限の 6 割の手数を使って 6 割の大きさの文字列を作って返す呼び出しは、今は通るが、残りの 4 割を超えるので E04103 になる。
共有の無い値を今と同じに扱うことを優先した。

上限は一つの呼び出しごとで、本の全体の延べの大きさは呼び出しの数に比例して増える。
本の全体で予算を一つ持てば抑えられるが、ある呼び出しが E04103 になるかが、原稿の中の前の呼び出しに依存し、離れた呼び出しどうしが絡む。
原稿の大きさに比例する仕事は、Emet を使わない原稿でも起きるので、呼び出しごとの上限で足りるとした。

L は 100,000,000 で、組版の速さから見れば大きい。
「調査した事項」の PDF では 20 万字で 30 秒かかったので、L に近い延べの大きさの値は、E04103 にならなくても組み終わらない。
入れ子の `[fn.big 1 22]` は、延べの大きさがおよそ 3,400 万（定義から数えた見積もり）で L より小さいが、text でも 120 秒で終わらなかった。
この呼び出しは、この ADR の後も E04103 にならない。
この ADR が決めるのは、関数の出力の大きさを関数の仕事と同じ尺度で抑えることであり、組版の時間の上限ではない。

隣り合う文字列のノードの二乗は、この ADR では直らない。
「調査した事項」の n = 10,000 の版（延べの大きさは見積もりで約 1,000 万）は、この ADR の後も E04103 にならず、51 GB を使う。
リソースを使い果たす入力を止めるには、この ADR の外で二乗を直す必要がある。

延べの大きさの走査は、値を返すたびに木を一度たどる。
共有の無い値では、ホストが読み戻しで同じ木をたどるので、仕事はおよそ二倍になる。
速さは測っていない。

## メンテナーが決めること

1. **延べの大きさを数えるか**：推奨は、数えて、上限を超えた呼び出しをエラーにすることである。「調査した事項」のとおり、手数が k に比例する入れ子の関数が k = 20 でビルドに 107.8 秒をかけ、作り直せば E04100 で止まる文書を共有すれば返せる。
   - 退けた案は、数えずに、ホストの側の時間かメモリの上限に任せることである。時間やメモリで止めると、止まる位置がマシンによって変わり、diagnostic の決定性が崩れる。
2. **何と比べるか**：推奨は、呼び出しの上限 L と比べ、手数に足さないことである（「トレードオフ」）。
   - 退けた案の一つは、残りの手数（L − 使った手数）と比べることである。共有の無い値を二度数え、今は通る呼び出しを拒む。
   - 二つめは、`.gm` のバイト数など、上限と別の値を決めることである。尺度が二つになり、値の決め方の根拠が無い。
   - 三つめは、延べの大きさに L より小さい固定の上限を置き、[root ADR 0160](0160-emet-function-language-core.md) と同じく、正常な出力の最大の約 3 倍に決めることである。入れ子の `[fn.big 1 22]` のような呼び出しも止められるが、正常な出力の延べの大きさを測っていないので、値を決められない。測るなら、この案に変えてよい。
3. **同梱の Emet の組み込み命令を含めるか**：推奨は、含めないことである（「実装しないこと」）。
   - 退けた案は、同梱の組み込み命令の戻り値も比べることである。規則は一つになるが、原稿の書き手が共有を作れない経路に検査を足すことになる。[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md) の草案で同梱の組み込み命令が増えるなら、その採択のときに見直す。
4. **新しいコードにするか**：推奨は、E04103 を足すことである（「新しい diagnostic E04103」）。
   - 退けた案は、E04100 を使い回すことである。原因と直し方が違う二つを一つのコードにまとめる。


## 参考文献

- [root ADR 0160](0160-emet-function-language-core.md)、[root ADR 0162](0162-calling-emet-functions-from-gm.md)、[root ADR 0207](0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)、[root ADR 0223](0223-emet-sizes-before-building-values.md)、[root ADR 0236](0236-record-what-implementations-decided-found-by-the-second-review-of-2026-11-08.md)
- [root ADR 0570](0570-use-typed-driver-effects-for-emet-commands.md)、[root ADR 0603](0603-move-sugar-syntax-into-emet-filters.md)、[root ADR 0609](0609-report-filter-emet-and-manifest-diagnostics-at-their-source.md)、[root ADR 0611](0611-rewrite-built-in-commands-only-as-bundled-emet.md)
- docs/roadmap.md の「未決事項」の「Emet が `.gm` に返す共有された値の大きさ」
- GHC の `System.Mem` の文書。https://hackage.haskell.org/package/base/docs/System-Mem.html
