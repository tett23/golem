# ADR 0809: マスターページのフレームの中に、ノンブルと柱をインラインで並べる

Status: accepted-pending

## 文脈

指示者は、一つのフレームの中に `[nombre][aki 1zw][running-head]` のように書いて、柱とノンブルの見せ方を変えたい。
InDesign では、マスターページのテキストフレームに「現在のページ番号」の特殊文字と柱のテキスト変数を並べて、これを作る。

今の Golem では、柱とノンブルを一つの行に並べられない。
柱は `[masters.<名前>]` の `running-head` で、ノンブルは `folio` で、別々の位置に置く。
柱の書式の差し込みに、ページの番号は無い。

[golem-driver ADR 0022](../golem-driver/adr/0022-running-head-formats.md) は、InDesign のこの使い方を知ったうえで、柱の書式だけを足した。
「マスターページのフレームを持たない Golem」で同じことを書けるようにする、という前提だったからである。
同じ ADR は、柱の書式へのノンブルの差し込みを退けた。
柱とノンブルを一つの文字列にすると、ノンブルを描かないページの規則と、柱を描かないページの規則が食い違うからである。
その後、[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md) がマスターページにフレームを入れたので、この前提は無くなった。

しかし、フレームに命令を書く場所がまだ無い。
マスターページが置くフレームの中身の `text` は、記法を読まない文字列である。
そこで、この ADR は、記法を読む中身をフレームに足し、その中だけで使えるノンブルと柱の命令を決める。
値があるかどうかは命令ごとに決めるので、0022 が挙げた食い違いは起きない。

## 調査した事項

ソースと仕様書は、main のコミット `349979c28d9f19a5c72fc1bc357a01d9f0e60042` を読んだ。
動きは、手元の `golem 0.1.0-rc4` で小さな横組みの本を組んで確かめた。

### 今の Golem

| 書いたもの | 結果 |
| --- | --- |
| `[frames.header]` に `text = "[folio][aki 1zw][running-head]"` | 誤りは出ず、`[folio][aki 1zw][running-head]` という字がそのまま紙面に出る |
| `[frames.header]` に `markup = "[folio]"` | G03136（知らないキー） |
| `running-head = { position = "frame", content = "title" }` | G03018（未知の位置） |
| 本文に `[folio]`、`[nombre]`、`[running-head]` | どれも G02022（未知のコマンド） |

- フレームの `text` は、一つの `Text` のインラインとして組む（[Frames.hs の 107 行め](https://github.com/tett23/golem/blob/349979c28d9f19a5c72fc1bc357a01d9f0e60042/modules/golem-typeset/src/Golem/Typeset/Flow/Frames.hs#L107)）。
- フレームの中身は、ページの分け方が決まった後に一度だけ組む（[Build.hs の 244 行め](https://github.com/tett23/golem/blob/349979c28d9f19a5c72fc1bc357a01d9f0e60042/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs#L244)）。
  フレームの中身の長さは、本文の行にもページの分け方にも影響しない。
- 柱は、白ページと、`page-break = "recto"` の見出しが始まるページには出ない（[Heads.hs の 470 行め](https://github.com/tett23/golem/blob/349979c28d9f19a5c72fc1bc357a01d9f0e60042/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L470)）。
- マスターページに `folio` があるとき、ノンブルが出ないのは、白ページと、全面の図版が覆うページである（[Heads.hs の 653 行め](https://github.com/tett23/golem/blob/349979c28d9f19a5c72fc1bc357a01d9f0e60042/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L653)、[Draw.hs の 3069 行め](https://github.com/tett23/golem/blob/349979c28d9f19a5c72fc1bc357a01d9f0e60042/modules/golem-typeset/src/Golem/Typeset/Draw.hs#L3069)）。
  全面の図版が覆うページには、マスターページのフレームも置かない。
- 白ページにも、マスターページのフレームの `text` は出る。
  上の本に `page-break = "recto"` の見出しを二つ置くと、間の白ページにも `text` の字が出た。
- 隠しノンブルの既定（`pages = "unnumbered"`）は、マスターページに `folio` があるかで、ノンブルのあるページを見分ける（[Heads.hs の 669 行め](https://github.com/tett23/golem/blob/349979c28d9f19a5c72fc1bc357a01d9f0e60042/modules/golem-typeset/src/Golem/Typeset/Flow/Heads.hs#L669)）。
- 柱の書式は、値の無い差し込みに `?` があれば空にし、行の前後の空白（U+0020 と U+3000）を除く。
  節の題が無いときに、章の題の後の空白を残さないためである。
- フレームは、`x-from = "outside"` で左右のページに鏡に映して置け、段落スタイルの `align = "away-from-spine"` で小口の側に寄せられる（[root ADR 0624](0624-align-the-lines-of-text-frames.md)）。
  縦組みの本でも、`writing-mode = "horizontal"` のフレームは横組みになる。

### InDesign

InDesign の動きは、実機で確かめていない。
Adobe のヘルプのページは取得を拒まれた（HTTP 403）ので、次の三つは検索の結果の要約だけに基づく。

- 「現在のページ番号」は、親ページ（マスターページ）に入れる特殊文字である。
- 柱の変数は、段落スタイルか文字スタイルで拾う字を決め、ページの最初か最後を選ぶ。
- 前のページまでさかのぼっても該当する段落が無ければ、柱の変数は空になる。

変数が空のときに、隣に打った空きがどうなるかは、資料では確かめられなかった。
変数と空きは別の字なので、空きはそのまま残ると推測する。

## 実装すること

柱とノンブルの**内容**は今までどおり `[masters.<名前>]` に書き、**置く場所**をフレームの中の命令で決められるようにする。
内容の書き方を二つに増やさないためである。

```toml
[masters.body]
frames = ["header"]
folio = { position = "frame", format = "{n}", character-style = "folio" }
running-head = { position = "frame", even = "title", odd = "heading.1.numbered" }

[frames.header]
x = "17mm"
y = "10mm"
width = "98mm"
height = "5mm"
x-from = "outside"
paragraph-style = "header" # align = "away-from-spine"
markup = { even = "[folio][aki 1zw][running-head]", odd = "[running-head][aki 1zw][folio]" }
```

フレームの幅は、フレームの段落スタイルの文字の大きさの 8 字以上にする。
今のフレームは、それより狭いと何も組まず G07139 になる。
ノンブルだけのフレームも広めに取り、`align` で寄せる。

左綴じの本では、左のページ（偶数）が「ノンブル、柱」、右のページ（奇数）が「柱、ノンブル」になり、どちらもノンブルが小口の側に来る。
右綴じの本では偶数ページが右に来るので、`even` と `odd` の並びを逆に書く。

### フレームの `markup`

`[frames.<名前>]` に、原稿のインラインの記法を読む中身 `markup` を足す。
値は、両方のページに使う文字列一つか、`even`（偶数ページ）と `odd`（奇数ページ）の両方を持つ表とする。
偶数と奇数は、柱と同じくページの通し番号で決める。

`markup` の文字列一つを、段落一つとして読む。
空の文字列は、段落の無い中身とする。
`text` は今のまま記法を読まない。
`text` に `[` を書いた本の紙面を変えないためである。

`markup` に書ける組み込みのインラインのコマンドは、次の表のとおりとする。
原稿と同じエスケープと、次の節の `[folio]` と `[running-head]` も書ける。

| 種類 | コマンド | `markup` |
| --- | --- | --- |
| 字の見た目 | `style`、`strong`、`bold`、`italic`、`code`、`color`、`kenten`、`lang`、`outline`、`ot-features`、`font-axes`、`font-fallback` | 書ける。中に `[folio]` と `[running-head]` も書ける |
| 字の組み方 | `ruby`、`warichu`、`upright`、`tcy`、`number-text`、`dakuten`、`ivs`、`cid`、`q`、`shy`、`distribute` | 書ける。中に `[folio]` と `[running-head]` は書けない |
| 空き | `aki`、`fill`、`kern` | 書ける |
| 参照と注 | `ref-number`、`ref-title`、`ref-page`、`cite`、`cites`、`index`、`note`、`sidenote`、`endnote`、`link` | 書けない |
| ほか | `math`、`hide`、`br`、`join-left`、`join-up` | 書けない |

書けないものは G02356 とする。
式、ラベル、段落の区切り、プラグインと `.emet` のコマンド、チャネル項目も G02356 である。
マスターページのフレームは多くのページに繰り返し出るので、文書の中の一か所を表すものは意味を持たない。
行を重ねたいときは、フレームを二つ置くか、柱の書式を二行にする。
変数は、柱の書式の `{vars.…}`、`{set.…}`、`{meta.…}` で出せる。

フレームのほかの機能とは、次のとおりに組み合わせる。

- `@frame` で置いたフレームと、`[frame-links]` の続きのフレームでは、`text` と同じく `markup` を使わない。
- 段落スタイルが `drop-lines` を持つときは、`markup` に値を入れた後の段落の先頭で、ドロップキャップを組むかを決める。
- 左右固定モードでも、`markup` と `position = "frame"` を使える。
  `even` と `odd` は、通し番号の偶奇で選ぶ。
- 見開きに描くフレームの命令は、フレームを置いたページの値を出す。
  のどを越えて相手のページに描く行も、同じ値である（[root ADR 0492](0492-draw-text-frames-across-the-gutter-of-a-spread.md)）。

`markup` を `text` か `image` と一緒に書けば、G03436 とする。
`body-frame` のフレームに書けば、`text` と同じく G03322 とする。

### `[folio]` と `[running-head]`

二つの命令は、引数も本体も取らない。

| 命令 | 出すもの |
| --- | --- |
| `[folio]` | そのページのマスターページの `folio` の `format` で書いた、ページラベルの番号 |
| `[running-head]` | そのページのマスターページの `running-head` が、そのページに出す柱 |

柱の階層、番号の有無、短い題、ページの最初か最後か、偶数と奇数の別は、`running-head` の今の書き方で決める。
見出しの式や強調は、[root ADR 0791](0791-keep-heading-inlines-in-running-heads.md) のとおり柱に残る。
柱の書式が二行以上なら、行のあいだに強制改行を入れる。
命令を文字スタイルなどで囲んでいれば、囲みを行ごとに分けて当てる。

縦組みのフレームでは、次の二つだけを変える。

- 表記を決めていない番号は、目次のページ番号と同じく `[numbers]` の `vertical` の表記で書く。
- 見出しの正立、縦中横、数は、横書きの字に直さず、見出しのまま写す。

字の見た目は、フレームの段落スタイル、`markup` で命令を囲む文字スタイル、`folio` か `running-head` の `character-style` の順に、外から内へ当てる。
字と字の空きには、フレームの段落スタイルの `aki-set` を使う。
柱が長くて一行に収まらなければ、フレームの中で次の行へ折り返す。
フレームに収まらなければ、今のとおり G07139 になる。
フレームに置いた柱には、版面の幅と判型からのはみ出しの検査（G07051、G07052）を当てない。

### `position = "frame"`

`folio` と `running-head` の `position` に、値 `"frame"` を足す。
Golem は、`"frame"` の柱とノンブルを自分では置かず、フレームの命令の位置にだけ出す。

命令と `position` は、必ず組で書く。
検査は、`based-on` で引き継いだ後のマスターページごとに、命令一つにつき一件とし、メッセージにマスターページの名前を入れる。
親で同じ命令に同じコードを出していれば、子では出さない。
親だけでも組はそろっていなければならないので、親に `position = "frame"` だけを書き、フレームを子で足すことはできない。
柱だけを消す子は、`running-head = { position = "frame", content = "none" }` と書く。

- マスターページの `frames` のどれかの `markup` に命令があるのに、対応する `folio` か `running-head` が無いか、その `position` が `"frame"` でなければ、G03437 とする。
  柱やノンブルが二重に出ることと、何も出ないことを防ぐ。
- `position` が `"frame"` なのに、`frames` のどの `markup` にも対応する命令が無ければ、G03438 とする。
  `even` と `odd` のどちらかにあれば、あるとみなす。

ほかの `position` の値は今のまま残す。
`"top-outside"` などは、版面を基準に一行を置く短い書き方と位置づける。
フレームで書き直すには、位置と大きさと段落スタイルを自分で決めることになり、柱とノンブルを離して置くだけの本には長すぎる。

隠しノンブルの「ノンブルのあるページ」は、`position` が `"frame"` のときは、白ページでも全面の図版が覆うページでもなく、その面の `markup` に `[folio]` があるページとする。

### 値が無いページ

白ページでは、`[folio]` か `[running-head]` を含む `markup` の文字を、段落ごと組まない。
今の柱とノンブルが白ページに出ないことに合わせる。
命令を含まない `markup` は、`text` と同じく白ページにも出す。

白ページのほかで値が無くなるのは、柱だけである。
仕様書の「柱とノンブル」の節が柱を描かないと決めたページで、柱の値は無い。
`page-break = "recto"` の見出しを置いたページ、有効な見出しが無いページ、内容が `none` の面などである。
そのとき、`[running-head]` は字を出さず、次の規則で端の空きを除く。

1. 段落の文字スタイルなどの囲みを開き、中身を左から順に並べる。
   `[aki …]`、空白の字（U+0020 と U+3000）、値の無い命令を「空き」と呼ぶ。
2. 並びの先頭から続く空きの中に、値の無い命令が一つでもあれば、その空きをすべて除く。
   一つも無ければ、何も除かない。
3. 並びの末尾から続く空きにも、同じことをする。
4. 中身の無くなった囲みを除く。

残すものがなければ、段落を組まない。
並びの途中にある値の無い命令は字を出さず、両側の `[aki …]` と空白は残る。
`[fill]` と `[kern …]` は、ここでいう空きではない。
`[running-head][fill][folio]` の柱が無いときに、`[fill]` を残してノンブルを行の終わりに保つためである。

たとえば `[folio][aki 1zw][running-head]` は、章の始まりのページではノンブルだけになる。
空きを残すと、中央揃えではノンブルが半字ぶんずれる。
柱の書式が値の無いときに前後の空白を除くのと、同じ理由と結果である。
推測のとおり InDesign が空きを残すなら、ここは InDesign と違う動きになる。

柱を括弧で囲むなど、柱と一緒に消えるべき飾りは、`markup` ではなく柱の書式に書く。

### 本文に書いたとき

`[folio]` と `[running-head]` を原稿に書いたときは、今と同じく G02022 とする。
`@frame` の本体と、`@set` の内容の変数の本体も同じである。
メッセージに、フレームの `markup` で使う命令であることを添える。
プラグインか `.emet` が同じ名前のインラインのコマンドを定義していれば、原稿ではその定義を使う。
組み込みの名前を増やさないので、今の本とプラグインの名前とは衝突しない。

HTML、EPUB、プレーンテキストは、マスターページのフレームを出さない。
そのため、`markup` はこの三つの出力を変えない。

### 名前

ノンブルの命令の名前は `[folio]` とする。

| 名前 | 評価 |
| --- | --- |
| `folio`（採用） | `style.toml` の `folio` と同じ名前なので、命令と、その内容を決めるキーが対応する。`running-head` も同じ対応になる |
| `nombre` | 日本語の組版の呼び名で、指示者が例に書いた名前である。しかし、`folio` のキーと同じものに二つ目の名前が付く |
| `page`、`page-number` | `ref-page` とはそろうが、`format` の飾りが付くことと、出どころのキーが読み取れない |

### 文書

実装と同じ変更で、次の文書を直す。

- 仕様書の「柱とノンブル」「隠しノンブル」「フレーム」の節
- `docs/diagnostics` の新しいコードと、G02022 の説明
- `docs/differences-from-tex-and-indesign.md` の、値の無い柱の隣の空き
- マニュアルの柱とノンブルの説明

## 実装しないこと

- 本文で「いまのページ」を出す命令は足さない。
  フレームの中身はページが決まった後に組むが、本文の中の番号は幅が行分割を変え、番号の決まり方がページの分け方に戻ってくる。
  段落がページをまたぐときの決まりと、HTML と EPUB で何を出すかも要る。
  本文では、ラベルと `[ref-page ラベル]` で、そのラベルのあるページの番号を書ける。
- `[running-head]` に引数を足さない。
  章の題と節の題は、柱の書式で一行に並べられる。
  二つの柱に別の文字スタイルを当てることはできない。
- 総ページ数の命令は足さない。
- `text` を廃止しない。
- `style.toml` の中の `markup` に、LSP の補完と定義への移動を付けない。
- `position` の今の値と、柱の書式は変えない。

## 型とデータ構造

```haskell
-- golem-project: [frames.<名前>] の markup。読んだままの文字列
data FrameMarkup = FrameMarkup {fmOdd :: !Text, fmEven :: !Text}

-- FrameDef に足す
frMarkup :: !(Maybe FrameMarkup)

-- 柱とノンブルを置く場所。今は Text
data MasterPlace
  = PlaceAt !Text -- top-outside など
  | PlaceInFrame -- "frame"

-- golem-evaluate が返し、golem-typeset が使う
data FrameSlot = SlotFolio | SlotRunningHead

data MarkupInlines = MarkupInlines
  { miInlines :: ![Inline], -- 命令の位置には、空の Text を置く
    miSlots :: !(Map SrcSpan FrameSlot) -- その Text の位置から、命令を引く
  }
```

`markup` は、`style.toml` を読んだ後に golem-evaluate が一度だけ評価し、組版の段が、ページごとに命令の位置へ値を入れる。
意味論 IR の `InlineF` に構築子を足さないので、CBOR、Emet、プラグインの ABI は変わらない。
評価が空の `Text` を最後まで残すかは、未確認である。
残らなければ、命令の位置を別の形で持たせ、不変条件は変えない。

## CLI の呼び出しとヘルプ

コマンドもオプションも変えない。

新しいコードは次の四つであり、どれもエラーである。
`style.toml` のほかの誤りと同じく、`golem check` と、すべてのターゲットの `golem build` で出す。
番号は、実装のときに空きを確かめ直す。

| コード | 原因 | 位置 |
| --- | --- | --- |
| G02356 | `markup` に書けないものを書いた | `markup` の値 |
| G03436 | `markup` を `text` か `image` と一緒に書いた | `markup` の値 |
| G03437 | 命令があるのに、`folio` か `running-head` が無いか、`position` が `"frame"` でない | `markup` の値。`position` があれば関連する位置に添える |
| G03438 | `position` が `"frame"` なのに、命令がどのフレームにも無い | `position` の値 |

記法の誤りと未知のコマンドは、原稿と同じコードを `markup` の値の位置に出す。

## 不変条件

- I1: `markup` も `position = "frame"` も使わない本の PDF は、この ADR の前と同じバイト列である。
- I2: 誤りの無い本では、`markup` の中身を変えても、本文の行、ページの数、各ページの本文は変わらない。
- I3: `[folio]` が出す字は、横組みのフレームでは、同じ `format` を `position = "bottom-center"` で置いたときの字に等しい。
- I4: `[running-head]` が出す字は、横組みのフレームでは、同じ内容を `position = "top-center"` で置いたときの各行の字を、順につないだものに等しい。
- I5: 誤りの無い本のどのマスターページでも、そのフレームの `markup` に命令があることと、対応する `folio` か `running-head` が `position = "frame"` であることは同値である。
- I6: 端の空きに値の無い命令があるとき、組んだ段落は、その端の空きをすべて書かなかった段落に等しい。
- I7: 値の無い命令を含まない端の空きと、並びの途中の `[aki …]` と空白は、書いたとおりに残る。
- I8: 白ページが自分のマスターページから置くフレームに、命令を含む `markup` の字は出ない。
- I9: 誤りの無い本では、HTML、EPUB、プレーンテキストの出力は、`markup` の有無で変わらない。
- I10: 原稿に書いた `[folio]` と `[running-head]` は、同じ名前の定義が無ければ、必ず G02022 になる。
- I11: `pages = "unnumbered"` の隠しノンブルは、`[folio]` の字が出ないページだけに入る。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `markup` の無い今の見本 | PDF が変わらない | I1 |
| `markup = ""` | 段落を組まない。誤りは無い | I2 |
| `[folio]` だけ | 番号だけ | I3 |
| `[folio][aki 1zw][running-head]` で柱がある | 番号、一字の空き、柱 | I3, I4, I7 |
| 同じ中身で柱が無い | 番号だけ。中央揃えなら番号が中央に来る | I6 |
| `[running-head]` だけで柱が無い | 段落を組まない | I6 |
| `[aki 1zw][running-head][aki 1zw][folio]` で柱が無い | 番号だけ | I6 |
| `[style x: [running-head][aki 1zw]][folio]` で柱が無い | 番号だけ | I6 |
| `[folio][aki 1zw][running-head][aki 1zw][folio]` で柱が無い | 二つの番号のあいだに二字の空き | I7 |
| `[running-head][fill][folio]` で柱が無い | 番号が行の終わりに来る | I6 |
| `[aki 2zw][folio]` | 書き手の二字の空きが残る | I7 |
| 白ページ | 命令を含む `markup` の字は無く、隠しノンブルが入る | I8, I11 |
| `[folio]` が奇数の面だけにある | 偶数ページに隠しノンブルが入る | I11 |
| 柱がフレームの幅にちょうど収まる、一字あふれる | 本文の行とページは同じ | I2 |
| 柱が二行の書式で、`[style x: …]` の中にある | フレームの中でも二行で、どちらの行にも x が当たる | I4 |
| `position = "top-outside"` の柱と `[running-head]` | G03437 | I5 |
| `position = "frame"` で命令が無い | G03438 | I5 |

## 受けいれ条件

- A1: A5 判の左綴じの本で「実装すること」の例を組むと、見開きの左に「ノンブル、柱」、右に「柱、ノンブル」が並び、ノンブルが小口の側にそろう。
- A2: 縦組みで右綴じの本に、`writing-mode = "horizontal"` のフレームで同じものを置ける。
- A3: ノンブルと柱に、別の大きさと書体を当てられる。
- A4: 既存の見本とマニュアルの PDF が変わらない。

## テスト設計

| テストの名前 | 確かめること |
| --- | --- |
| `root ADR 0809 I1, A4: keep books without markup` | 既存の決定性の検査と golden |
| `root ADR 0809 I2: keep the pages of the body` | `markup` の長さだけを変えて、本文の行とページを比べる |
| `root ADR 0809 I3: write the folio of the page` | 表記、セクション、`format` の組み合わせを、`bottom-center` の字と比べる |
| `root ADR 0809 I4: write the running head of the page` | 語彙と書式の値ごとに、`top-center` の字と比べる |
| `root ADR 0809 I5: pair the slots with position frame` | 命令、`position`、`based-on` の組み合わせを列挙し、G03437 と G03438 を確かめる |
| `root ADR 0809 I6, I7: trim the ends beside an empty running head` | 命令、空き、字、`[fill]`、囲みの四つまでの並びを列挙する |
| `root ADR 0809 I8: leave blank pages without folios` | 白ページのある本 |
| `root ADR 0809 I9: keep the reflowable outputs` | 三つの出力を、`markup` の有無で比べる |
| `root ADR 0809 I10: reject the slots in manuscripts` | 段落、見出し、`@frame` の本体、`@set` の本体 |
| `root ADR 0809 I11: put hidden folios on pages without folios` | 白ページと、片方の面だけに `[folio]` がある本 |

A1 から A3 は、見た目の回帰テストの見本 `specimens-frames` の隣に見本の本を足し、組んだ画像を見て確かめる。

## トレードオフ

`folio` と `running-head` の表に加えて、フレームと `markup` を書くので、設定は長くなる。
InDesign で特殊文字を一つ入れるより手数が多い。
その代わり、柱の内容の書き方は一つのままで、置く場所だけが変わる。

命令だけで済ませ、`[masters.<名前>]` に何も書かない案は採らない。
柱の階層、書式、最初と最後の選び方を命令の引数でも書けるようにすると、同じ内容を決める書き方が二つになる。

柱の書式に `{folio}` の差し込みを足す案も採らない。
変更は小さいが、`[aki 1zw]` のような幅を決めた空きも、ノンブルだけの文字スタイルも書けない。

今の `position` をすべて廃止してフレームに一本化する案も採らない。
書き方は一つになるが、今ある本をすべて書き直すことになり、柱とノンブルを一か所ずつ置くだけの本が長くなる。

`style.toml` の文字列の中に原稿の記法が入る。
TOML の基本の文字列では `\` を二つ書く必要があり、エディタの補完も働かない。
原稿の `@set` の内容の変数に書いて名前で引く案なら避けられるが、マスターページの見た目を変えるのに章のファイルごとに取り込みが要るので採らない。

本文に `[folio]` を書いた人には、エラーしか返らない。
本文の「いまのページ」が要る見本が出たときに、別の ADR で決める。

## 参考文献

次の二つは、本文を取得できず、検索の結果の要約だけを読んだ。

- Adobe, [Create running headers and footers in InDesign](https://helpx.adobe.com/indesign/desktop/create-and-organize-pages/page-numbers-chapters-and-sections/create-running-headers-footers.html)
- Adobe, [Add auto-update page numbers in InDesign](https://helpx.adobe.com/indesign/desktop/create-and-organize-pages/page-numbers-chapters-and-sections/add-page-numbers-and-markers.html)
